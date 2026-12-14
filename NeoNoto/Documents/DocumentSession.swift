import AppKit

struct WorkspaceSessionState: Codable, Equatable
{
	struct OpenFileEntry: Codable, Equatable
	{
		let path: String
		let selectionLocation: Int
		let selectionLength: Int
		let scrollX: Double
		let scrollY: Double
	}

	let version: Int
	let openFiles: [OpenFileEntry]
	let activeFilePath: String?
	let activeDraftID: UUID?
	let leftSidebarCollapsed: Bool
	let rightInspectorCollapsed: Bool
}

final class SessionStateStore
{
	let fileURL: URL

	init(fileURL: URL)
	{
		self.fileURL = fileURL
	}

	static func applicationStore() throws -> SessionStateStore
	{
		let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
		let dir = base.appendingPathComponent("NeoNoto", isDirectory: true)
		try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
		return SessionStateStore(fileURL: dir.appendingPathComponent("session-state.json"))
	}

	func save(_ state: WorkspaceSessionState) throws
	{
		let data = try JSONEncoder().encode(state)
		try data.write(to: fileURL, options: .atomic)
	}

	func load() -> WorkspaceSessionState?
	{
		guard let data = try? Data(contentsOf: fileURL) else { return nil }
		return try? JSONDecoder().decode(WorkspaceSessionState.self, from: data)
	}
}

/// Owns independent NSDocuments while presenting their persistent editors in one window.
@MainActor
final class DocumentSession: NSObject
{
	static let shared = DocumentSession()
	static let stateDidChange = Notification.Name("DocumentSessionStateDidChange")
	private(set) var documents: [Document] = []
	private(set) var activeDocument: Document?
	lazy var windowController = WorkspaceWindowController(session: self)
	private var nextDraftNumber = 1
	private(set) var recoveredDocuments: [Document] = []
	private(set) var recoveryStore: DraftStore?
	private(set) var sessionStateStore: SessionStateStore?
	private var recoveryTask: Task<Void, Never>?
	private var recoveryObservers: [NSObjectProtocol] = []
	private var closingRecords: [UUID: DraftRecord] = [:]
	private var deletedDrafts = Set<UUID>()
	private var lastRecoveryError: String?
	var isRecoveryEnabled: Bool { recoveryStore != nil }

	override init()
	{
		super.init()
		recoveryObservers.append(NotificationCenter.default.addObserver(forName: Self.stateDidChange, object: nil, queue: .main) { [weak self] note in
			guard let self = self, let document = note.object as? Document,
				self.documents.contains(where: { $0 === document }), !document.isSessionClosed else { return }
			self.scheduleRecovery()
		})
		recoveryObservers.append(NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: nil, queue: .main) { [weak self] note in
			guard let self = self, let clip = note.object as? NSClipView,
				self.documents.contains(where: { $0.editorController?.textView.enclosingScrollView?.contentView === clip }) else { return }
			self.scheduleRecovery()
		})
	}

	deinit
	{
		recoveryTask?.cancel()
		recoveryObservers.forEach(NotificationCenter.default.removeObserver)
	}

	func startRecovery(using store: DraftStore) throws
	{
		guard recoveryStore == nil else { return }
		let records = try store.load()
		recoveryStore = store

		// Deduplicate file-backed recovery records by standardized fileURL (keep newest updatedAt)
		// and purge stale duplicate records from disk.
		var newestByURL: [URL: DraftRecord] = [:]
		var staleDuplicateIDs: [UUID] = []
		for record in records {
			guard let url = record.fileURL?.standardizedFileURL else { continue }
			if let existing = newestByURL[url] {
				if record.updatedAt > existing.updatedAt {
					staleDuplicateIDs.append(existing.id)
					newestByURL[url] = record
				} else {
					staleDuplicateIDs.append(record.id)
				}
			} else {
				newestByURL[url] = record
			}
		}
		if !staleDuplicateIDs.isEmpty {
			try? store.write([], removing: staleDuplicateIDs)
		}
		let staleIDSet = Set(staleDuplicateIDs)
		let dedupedRecords = records.filter { !staleIDSet.contains($0.id) }

		recoveredDocuments = (Preferences.instance.restoresDrafts ? dedupedRecords : []).filter { record in
			!documents.contains { $0.recoveryID == record.id || (record.fileURL != nil && $0.fileURL?.standardizedFileURL == record.fileURL?.standardizedFileURL) }
		}.map { Document.recover($0, in: self) }
		for record in dedupedRecords {
			let number = record.placeholderTitle == "Untitled" ? 1 : Int(record.placeholderTitle.replacingOccurrences(of: "Untitled ", with: "")) ?? 0
			nextDraftNumber = max(nextDraftNumber, number + 1)
		}
		NotificationCenter.default.post(name: FilesSidebarController.historyDidChange, object: nil)
	}

	func stopRecovery()
	{
		recoveryTask?.cancel()
		recoveryStore = nil
	}

	func scheduleRecovery()
	{
		guard isRecoveryEnabled, !documents.isEmpty else { return }
		recoveryTask?.cancel()
		recoveryTask = Task { @MainActor [weak self] in
			do { try await Task.sleep(nanoseconds: 500_000_000) }
			catch { return }
			guard let self = self, let store = self.recoveryStore else { return }
			let batch = self.recoveryBatch()
			self.persistSessionState()
			store.writeInBackground(batch.records, removing: batch.removing) { [weak self] error in
				guard let self = self else { return }
				if let error = error {
					if self.lastRecoveryError != error.localizedDescription { NSApp.presentError(error) }
					self.lastRecoveryError = error.localizedDescription
				} else { self.lastRecoveryError = nil }
			}
		}
	}

	func flushRecovery() throws
	{
		recoveryTask?.cancel()
		persistSessionState()
		guard let store = recoveryStore else { return }
		let batch = recoveryBatch()
		try store.write(batch.records, removing: batch.removing)
	}

	func startSessionPersistence(using store: SessionStateStore)
	{
		sessionStateStore = store
	}

	func captureSessionState() -> WorkspaceSessionState
	{
		let openFiles: [WorkspaceSessionState.OpenFileEntry] = documents.compactMap { doc in
			guard !doc.isSessionClosed, let url = doc.fileURL?.standardizedFileURL else { return nil }
			if let editor = doc.editorController {
				let sel = editor.textView.selectedRange()
				let origin = editor.textView.enclosingScrollView?.contentView.bounds.origin ?? .zero
				return WorkspaceSessionState.OpenFileEntry(
					path: url.path,
					selectionLocation: sel.location,
					selectionLength: sel.length,
					scrollX: Double(origin.x),
					scrollY: Double(origin.y)
				)
			}
			let pending = doc.pendingSessionViewState
			return WorkspaceSessionState.OpenFileEntry(
				path: url.path,
				selectionLocation: pending?.selectionLocation ?? 0,
				selectionLength: pending?.selectionLength ?? 0,
				scrollX: pending?.scrollX ?? 0,
				scrollY: pending?.scrollY ?? 0
			)
		}
		let activePath = activeDocument?.fileURL?.standardizedFileURL.path
		let activeDraftID = activeDocument?.fileURL == nil ? activeDocument?.recoveryID : nil
		return WorkspaceSessionState(
			version: 1,
			openFiles: openFiles,
			activeFilePath: activePath,
			activeDraftID: activeDraftID,
			leftSidebarCollapsed: windowController.filesSidebarItem?.isCollapsed ?? false,
			rightInspectorCollapsed: windowController.findSidebarItem?.isCollapsed ?? true
		)
	}

	func persistSessionState()
	{
		guard let store = sessionStateStore else { return }
		try? store.save(captureSessionState())
	}

	func restoreSessionState(using store: SessionStateStore, openDocument: ((URL) -> Document?)? = nil)
	{
		sessionStateStore = store
		guard Preferences.instance.restoresDrafts, let state = store.load() else { return }
		var activeTarget: Document?
		for entry in state.openFiles {
			let url = URL(fileURLWithPath: entry.path).standardizedFileURL
			guard FileManager.default.isReadableFile(atPath: url.path) else { continue }
			if let existing = documents.first(where: { $0.fileURL?.standardizedFileURL == url }) {
				if entry.path == state.activeFilePath { activeTarget = existing }
				continue
			}
			if let recovered = recoveredDocuments.first(where: { $0.fileURL?.standardizedFileURL == url }) {
				registerBackgroundDocument(recovered)
				if entry.path == state.activeFilePath { activeTarget = recovered }
				continue
			}
			let opened: Document?
			if let openDocument {
				opened = openDocument(url)
			} else {
				let doc = Document()
				do {
					try doc.read(from: url, ofType: "public.plain-text")
					doc.fileURL = url
					doc.fileType = "public.plain-text"
					doc.documentSession = self
					opened = doc
				} catch {
					opened = nil
				}
			}
			if let doc = opened {
				doc.setPendingSessionViewState(
					selectionLocation: entry.selectionLocation,
					selectionLength: entry.selectionLength,
					scrollX: entry.scrollX,
					scrollY: entry.scrollY
				)
				registerBackgroundDocument(doc)
				if entry.path == state.activeFilePath { activeTarget = doc }
			}
		}
		if activeTarget == nil, let draftID = state.activeDraftID,
		   let draft = recoveredDocuments.first(where: { $0.recoveryID == draftID }) {
			activeTarget = draft
		}
		if activeTarget == nil {
			activeTarget = documents.first
		}
		if let activeTarget {
			activate(activeTarget, show: false)
		} else {
			windowController.filesSidebarController.refresh()
		}
		if let left = windowController.filesSidebarItem { left.isCollapsed = state.leftSidebarCollapsed }
		if let right = windowController.findSidebarItem { right.isCollapsed = state.rightInspectorCollapsed }
	}

	private func recoveryBatch() -> (records: [DraftRecord], removing: [UUID])
	{
		let current = documents.filter { !$0.isSessionClosed && !deletedDrafts.contains($0.recoveryID) }
		return (current.filter { $0.fileURL == nil || $0.isDocumentEdited }.map { $0.recoveryRecord() },
			current.filter { $0.fileURL != nil && !$0.isDocumentEdited }.map { $0.recoveryID })
	}

	func persistForClose(_ document: Document) throws
	{
		guard let store = recoveryStore, documents.contains(where: { $0 === document }), !deletedDrafts.contains(document.recoveryID) else { return }
		recoveryTask?.cancel()
		if document.fileURL == nil {
			let record = document.recoveryRecord()
			try store.write([record])
			closingRecords[record.id] = record
		} else {
			try store.write([], removing: [document.recoveryID])
		}
	}

	func deleteDraft(_ document: Document) throws
	{
		guard let store = recoveryStore else { throw CocoaError(.fileWriteUnknown) }
		recoveryTask?.cancel()
		try store.write([], removing: [document.recoveryID])
		deletedDrafts.insert(document.recoveryID)
		closingRecords.removeValue(forKey: document.recoveryID)
		recoveredDocuments.removeAll { $0.recoveryID == document.recoveryID }
		document.close()
		NotificationCenter.default.post(name: FilesSidebarController.historyDidChange, object: nil)
	}

	func requestDeleteDraft(_ document: Document)
	{
		guard isRecoveryEnabled else { return }
		let alert = NSAlert()
		alert.messageText = "Delete local draft “\(document.displayName ?? "Untitled")”?"
		alert.informativeText = document.fileURL == nil ? "This permanently removes the locally stored text." : "This removes the recovery copy and unsaved edits. The original file stays on disk."
		alert.addButton(withTitle: "Delete")
		alert.addButton(withTitle: "Cancel")
		guard let window = windowController.window else { return }
		alert.beginSheetModal(for: window) { [weak self] response in
			guard response == .alertFirstButtonReturn else { return }
			do { try self?.deleteDraft(document) }
			catch { NSApp.presentError(error) }
		}
	}

	private func registerBackgroundDocument(_ document: Document)
	{
		guard !document.isSessionClosed else { return }
		document.documentSession = self
		let stdURL = document.fileURL?.standardizedFileURL
		recoveredDocuments.removeAll {
			$0.recoveryID == document.recoveryID || (stdURL != nil && $0.fileURL?.standardizedFileURL == stdURL)
		}
		if let stdURL, documents.contains(where: { $0 !== document && $0.fileURL?.standardizedFileURL == stdURL }) {
			return
		}
		if !documents.contains(where: { $0 === document }) {
			if document.fileURL != nil { documents.insert(document, at: 0) }
			else { documents.append(document) }
			if !NSDocumentController.shared.documents.contains(where: { $0 === document }) {
				NSDocumentController.shared.addDocument(document)
			}
		}
	}

	func activate(_ document: Document, show: Bool = true)
	{
		guard !document.isSessionClosed else { return }
		document.documentSession = self
		let stdURL = document.fileURL?.standardizedFileURL
		recoveredDocuments.removeAll {
			$0.recoveryID == document.recoveryID || (stdURL != nil && $0.fileURL?.standardizedFileURL == stdURL)
		}
		if let stdURL, let existing = documents.first(where: { $0 !== document && $0.fileURL?.standardizedFileURL == stdURL }) {
			if activeDocument !== existing {
				activeDocument?.editorController?.preserveViewState()
				activeDocument = existing
				existing.addWindowController(windowController)
				windowController.showEditor(existing.prepareEditor())
			}
			windowController.filesSidebarController.refresh()
			scheduleRecovery()
			if show { showWindow() }
			return
		}
		if !documents.contains(where: { $0 === document }) {
			if document.fileURL != nil { documents.insert(document, at: 0) }
			else { documents.append(document) }
			if document.fileURL == nil && !document.wasRecovered {
				document.setDraftPlaceholderTitle(nextDraftNumber == 1 ? "Untitled" : "Untitled \(nextDraftNumber)")
				nextDraftNumber += 1
			}
			if !NSDocumentController.shared.documents.contains(where: { $0 === document }) {
				NSDocumentController.shared.addDocument(document)
			}
		}
		if activeDocument !== document {
			activeDocument?.editorController?.preserveViewState()
			activeDocument = document
			document.addWindowController(windowController)
			windowController.showEditor(document.prepareEditor())
		}
		windowController.filesSidebarController.refresh()
		scheduleRecovery()
		if show { showWindow() }
	}

	func prepareToCloseWindow() throws
	{
		activeDocument?.editorController?.preserveViewState()
		try flushRecovery()
		// Detach before AppKit treats closing the shared window as closing its documents.
		for document in documents where document.windowControllers.contains(where: { $0 === windowController }) {
			document.removeWindowController(windowController)
		}
	}

	func showWindow()
	{
		if self === Self.shared { (NSApp.delegate as? AppDelegate)?.workspaceWillOpen() }
		if let document = activeDocument, !document.windowControllers.contains(where: { $0 === windowController }) {
			document.addWindowController(windowController)
		}
		windowController.showWindow(nil)
		windowController.window?.deminiaturize(nil)
		NSApp.activate(ignoringOtherApps: true)
		windowController.window?.makeKeyAndOrderFront(nil)
		if let editor = activeDocument?.editorController { windowController.window?.makeFirstResponder(editor.textView) }
		// Finish activation after the status menu closes and the Dock policy change takes effect.
		DispatchQueue.main.async { [weak self] in
			guard self?.windowController.window?.isVisible == true else { return }
			NSApp.activate(ignoringOtherApps: true)
		}
	}

	func remove(_ document: Document)
	{
		guard documents.contains(where: { $0 === document }) else { return }
		let wasActive = activeDocument === document
		if let url = document.fileURL {
			NSDocumentController.shared.noteNewRecentDocumentURL(url)
		}
		if document.windowControllers.contains(where: { $0 === windowController }) { document.removeWindowController(windowController) }
		documents.removeAll { $0 === document }
		if let record = closingRecords.removeValue(forKey: document.recoveryID), record.fileURL == nil {
			recoveredDocuments.insert(Document.recover(record, in: self), at: 0)
		}
		if wasActive {
			activeDocument = nil
			if let next = documents.last { activate(next, show: false) }
			else { windowController.showWelcome() }
		}
		windowController.filesSidebarController.refresh()
		NotificationCenter.default.post(name: FilesSidebarController.historyDidChange, object: nil)
	}

	enum DraftCloseChoice
	{
		case save, delete, cancel
	}

	func discardDraft(_ document: Document) throws
	{
		recoveryTask?.cancel()
		if let store = recoveryStore {
			try store.write([], removing: [document.recoveryID])
		}
		deletedDrafts.insert(document.recoveryID)
		closingRecords.removeValue(forKey: document.recoveryID)
		recoveredDocuments.removeAll { $0.recoveryID == document.recoveryID }
		document.updateChangeCount(.changeCleared)
		document.close()
		NotificationCenter.default.post(name: FilesSidebarController.historyDidChange, object: nil)
	}

	func resolveDraftClose(_ document: Document, choice: DraftCloseChoice)
	{
		switch choice {
		case .save:
			activate(document)
			document.save(withDelegate: self, didSave: #selector(DocumentSession.document(_:didSave:contextInfo:)), contextInfo: nil)
		case .delete:
			do { try discardDraft(document) }
			catch { NSApp.presentError(error) }
		case .cancel:
			break
		}
	}

	func requestClose(_ document: Document)
	{
		if document.fileURL == nil {
			if document.isDraftEmpty {
				do { try discardDraft(document) }
				catch { NSApp.presentError(error) }
				return
			}
			guard let window = windowController.window else { return }
			let alert = NSAlert()
			alert.messageText = "Do you want to save the changes made to “\(document.displayName ?? "Untitled")”?"
			alert.informativeText = "Your changes will be lost if you don’t save them."
			alert.addButton(withTitle: "Save…")
			let deleteButton = alert.addButton(withTitle: "Delete")
			deleteButton.hasDestructiveAction = true
			alert.addButton(withTitle: "Cancel")
			alert.beginSheetModal(for: window) { [weak self] response in
				guard let self else { return }
				switch response {
				case .alertFirstButtonReturn:
					self.resolveDraftClose(document, choice: .save)
				case .alertSecondButtonReturn:
					self.resolveDraftClose(document, choice: .delete)
				default:
					self.resolveDraftClose(document, choice: .cancel)
				}
			}
			return
		}
		if isRecoveryEnabled { document.close(); return }
		activate(document)
		document.canClose(withDelegate: self, shouldClose: #selector(DocumentSession.document(_:shouldClose:contextInfo:)), contextInfo: nil)
	}

	@objc private func document(_ document: NSDocument, shouldClose: Bool, contextInfo: UnsafeMutableRawPointer?)
	{
		if shouldClose { document.close() }
	}

	@objc private func document(_ document: NSDocument, didSave: Bool, contextInfo: UnsafeMutableRawPointer?)
	{
		if didSave { document.close() }
	}
}
