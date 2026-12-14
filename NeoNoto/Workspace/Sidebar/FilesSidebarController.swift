import AppKit

/// Uses the document controller's history without reading document contents.
final class FilesSidebarController: NSViewController, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate
{
	static let historyDidChange = Notification.Name("RecentDocumentHistoryDidChange")
	var recentURLs: () -> [URL] = { NSDocumentController.shared.recentDocumentURLs }
	var openURL: (URL) -> Void = { url in
		NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
			if let error = error { NSApp.presentError(error) }
		}
	}
	var newDocument: () -> Void = { NSDocumentController.shared.newDocument(nil) }
	var draftDocuments: () -> [Document] = { DocumentSession.shared.documents.filter { $0.fileURL == nil } }
	var openDocuments: () -> [Document] = { DocumentSession.shared.documents }
	var inactiveDocuments: () -> [Document] = { DocumentSession.shared.recoveredDocuments }
	var activeDocument: () -> Document? = { DocumentSession.shared.activeDocument }
	var activateDocument: (Document) -> Void = { DocumentSession.shared.activate($0) }
	var closeDocument: (Document) -> Void = { ($0.documentSession ?? .shared).requestClose($0) }
	var deleteDraft: (Document) -> Void = { ($0.documentSession ?? .shared).requestDeleteDraft($0) }
	var removeRecentURL: (URL) -> Void = { url in
		(NSDocumentController.shared as? SessionDocumentController)?.removeRecentDocumentURL(url)
	}
	private enum Entry {
		case document(Document), recentHeader, file(URL)
		var key: String? {
			switch self {
			case .document(let document): return document.fileURL?.absoluteString ?? String(describing: ObjectIdentifier(document))
			case .file(let url): return url.absoluteString
			case .recentHeader: return nil
			}
		}
	}
	private var entries: [Entry] = []
	private(set) var urls: [URL] = []
	let headerView = NSView()
	private let headerTitleLabel = NSTextField(labelWithString: "FILES")
	let searchField = NSSearchField()
	let tableView = FilesTableView()
	var fileIconIsLight: Bool? {
		didSet {
			guard fileIconIsLight != oldValue else { return }
			for row in 0..<tableView.numberOfRows {
				(tableView.view(atColumn: 0, row: row, makeIfNecessary: false) as? FileRowView)?.fileIconIsLight = fileIconIsLight
			}
		}
	}
	let footerView = NSView()
	private let footerDivider = NSBox()
	private lazy var filterContainer = LiquidGlassInputContainer(field: searchField, symbolName: "line.3.horizontal.decrease", height: 26)
	let newDocumentButton: NSButton = SidebarHeaderButton()
	let scrollView = NSScrollView()
	private let emptyLabel = NSTextField(wrappingLabelWithString: "No Files")
	private let emptyHintLabel = NSTextField(wrappingLabelWithString: "⌘N New · ⌘O Open")
	private let emptyState = NSStackView()
	private var observers: [NSObjectProtocol] = []

	override func loadView()
	{
		let contentView = NSView()
		view = contentView

		headerTitleLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
		headerTitleLabel.textColor = .secondaryLabelColor

		newDocumentButton.title = ""
		newDocumentButton.image = NSImage(systemSymbolName: "square.and.pencil", accessibilityDescription: "New Document")?
			.withSymbolConfiguration(.init(pointSize: 13, weight: .medium))
		newDocumentButton.imagePosition = .imageOnly
		newDocumentButton.imageScaling = .scaleNone
		newDocumentButton.bezelStyle = .regularSquare
		newDocumentButton.isBordered = false
		newDocumentButton.setButtonType(.momentaryChange)
		newDocumentButton.focusRingType = .none
		newDocumentButton.refusesFirstResponder = true
		(newDocumentButton.cell as? NSButtonCell)?.highlightsBy = .contentsCellMask
		newDocumentButton.contentTintColor = .secondaryLabelColor
		newDocumentButton.target = self
		newDocumentButton.action = #selector(createDocument(_:))
		newDocumentButton.setAccessibilityLabel("New Document")
		newDocumentButton.toolTip = "New Document (⌘N)"

		for child in [headerTitleLabel, newDocumentButton] {
			child.translatesAutoresizingMaskIntoConstraints = false
			headerView.addSubview(child)
		}

		searchField.placeholderString = "Filter"
		searchField.sendsWholeSearchString = false
		searchField.sendsSearchStringImmediately = true
		searchField.controlSize = .small
		searchField.font = .systemFont(ofSize: 12)
		searchField.delegate = self
		searchField.target = self
		searchField.action = #selector(searchChanged(_:))
		searchField.setAccessibilityLabel("Filter Files")

		footerDivider.boxType = .separator
		footerDivider.alphaValue = 0.55

		for child in [footerDivider, filterContainer] {
			child.translatesAutoresizingMaskIntoConstraints = false
			footerView.addSubview(child)
		}

		let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("recentFile"))
		tableView.addTableColumn(column)
		tableView.headerView = nil
		tableView.style = .inset
		tableView.floatsGroupRows = false
		tableView.rowHeight = 26
		tableView.intercellSpacing = NSSize(width: 0, height: 0)
		tableView.backgroundColor = .clear
		tableView.dataSource = self
		tableView.delegate = self
		tableView.target = self
		tableView.action = #selector(openSelectedFile(_:))
		tableView.doubleAction = #selector(openSelectedFile(_:))
		tableView.allowsEmptySelection = true
		tableView.setAccessibilityLabel("Files")
		tableView.rowMenu = { [weak self] row in self?.contextMenu(forRow: row) }
		scrollView.documentView = tableView
		scrollView.hasVerticalScroller = true
		scrollView.autohidesScrollers = true
		scrollView.drawsBackground = false
		scrollView.contentView.drawsBackground = false
		scrollView.automaticallyAdjustsContentInsets = true

		emptyLabel.font = .systemFont(ofSize: 13, weight: .medium)
		emptyLabel.textColor = .secondaryLabelColor
		emptyLabel.alignment = .center
		emptyHintLabel.font = .systemFont(ofSize: 11)
		emptyHintLabel.textColor = .tertiaryLabelColor
		emptyHintLabel.alignment = .center
		emptyState.orientation = .vertical
		emptyState.alignment = .centerX
		emptyState.spacing = 4
		emptyState.addArrangedSubview(emptyLabel)
		emptyState.addArrangedSubview(emptyHintLabel)

		for child in [headerView, scrollView, emptyState, footerView] {
			child.translatesAutoresizingMaskIntoConstraints = false
			contentView.addSubview(child)
		}
		NSLayoutConstraint.activate([
			headerView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
			headerView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
			headerView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 6),
			headerView.heightAnchor.constraint(equalToConstant: 28),
			headerTitleLabel.leadingAnchor.constraint(equalTo: headerView.leadingAnchor, constant: 14),
			headerTitleLabel.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),
			newDocumentButton.trailingAnchor.constraint(equalTo: headerView.trailingAnchor, constant: -10),
			newDocumentButton.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),
			newDocumentButton.widthAnchor.constraint(equalToConstant: 24),
			newDocumentButton.heightAnchor.constraint(equalToConstant: 24),

			scrollView.topAnchor.constraint(equalTo: headerView.bottomAnchor, constant: 2),
			scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
			scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
			scrollView.bottomAnchor.constraint(equalTo: footerView.topAnchor),

			footerView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
			footerView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
			footerView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
			footerView.heightAnchor.constraint(equalToConstant: 38),
			footerDivider.topAnchor.constraint(equalTo: footerView.topAnchor),
			footerDivider.leadingAnchor.constraint(equalTo: footerView.leadingAnchor, constant: 10),
			footerDivider.trailingAnchor.constraint(equalTo: footerView.trailingAnchor, constant: -10),
			footerDivider.heightAnchor.constraint(equalToConstant: 1),
			filterContainer.leadingAnchor.constraint(equalTo: footerView.leadingAnchor, constant: 10),
			filterContainer.trailingAnchor.constraint(equalTo: footerView.trailingAnchor, constant: -10),
			filterContainer.centerYAnchor.constraint(equalTo: footerView.centerYAnchor, constant: 0.5),

			emptyState.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 12),
			emptyState.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -12),
			emptyState.centerXAnchor.constraint(equalTo: view.centerXAnchor),
			emptyState.centerYAnchor.constraint(equalTo: scrollView.centerYAnchor)
		])
		newDocumentButton.nextKeyView = tableView
		tableView.nextKeyView = searchField
		searchField.nextKeyView = newDocumentButton
	}

	override func viewDidLoad()
	{
		super.viewDidLoad()
		for name in [Self.historyDidChange, DocumentSession.stateDidChange, NSWindow.didBecomeKeyNotification, NSApplication.didBecomeActiveNotification, NSMenu.didEndTrackingNotification] {
			observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
				DispatchQueue.main.async { self?.refresh() }
			})
		}
		refresh()
	}

	deinit { observers.forEach(NotificationCenter.default.removeObserver) }

	func refresh()
	{
		let selectedKey = entries.indices.contains(tableView.selectedRow) ? entries[tableView.selectedRow].key : nil
		let query = searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
		var opened: [Document] = []
		var seenDocURLs = Set<URL>()
		for doc in openDocuments() + draftDocuments() + inactiveDocuments() where !doc.isSessionClosed {
			if opened.contains(where: { $0 === doc }) { continue }
			if let stdURL = doc.fileURL?.standardizedFileURL {
				guard seenDocURLs.insert(stdURL).inserted else { continue }
			}
			opened.append(doc)
		}
		let openURLs = seenDocURLs
		let visibleDocuments = opened.filter { query.isEmpty || $0.displayName.localizedStandardContains(query) }
		var seen = Set<URL>()
		let history = recentURLs().filter { url in
			let key = url.standardizedFileURL
			return !openURLs.contains(key) && seen.insert(key).inserted
		}
		urls = history.filter { query.isEmpty || $0.lastPathComponent.localizedStandardContains(query) }
		var nextEntries = visibleDocuments.map(Entry.document)
		if !urls.isEmpty {
			nextEntries.append(.recentHeader)
			nextEntries.append(contentsOf: urls.map(Entry.file))
		}
		entries = nextEntries
		tableView.reloadData()
		scrollView.tile()
		let activeKey = activeDocument().map { $0.fileURL?.absoluteString ?? String(describing: ObjectIdentifier($0)) }
		if let key = activeKey ?? selectedKey, let row = entries.firstIndex(where: { $0.key == key }) {
			tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
		} else { tableView.deselectAll(nil) }
		let isCompletelyEmpty = history.isEmpty && opened.isEmpty
		let hideFilter = isCompletelyEmpty && query.isEmpty
		filterContainer.isHidden = hideFilter
		footerDivider.isHidden = hideFilter
		emptyLabel.stringValue = isCompletelyEmpty ? "No Files" : "No Matching Files"
		emptyHintLabel.isHidden = !isCompletelyEmpty
		emptyState.isHidden = !urls.isEmpty || !visibleDocuments.isEmpty
	}

	func row(for url: URL) -> Int? {
		entries.firstIndex {
			switch $0 {
			case .file(let value): return value.standardizedFileURL == url.standardizedFileURL
			case .document(let document): return document.fileURL?.standardizedFileURL == url.standardizedFileURL
			case .recentHeader: return false
			}
		}
	}
	func row(for document: Document) -> Int? {
		entries.firstIndex { if case .document(let value) = $0 { return value === document }; return false }
	}

	func numberOfRows(in tableView: NSTableView) -> Int { entries.count }
	func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool { if case .recentHeader = entries[row] { return true }; return false }
	func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { !self.tableView(tableView, isGroupRow: row) }
	func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat { self.tableView(tableView, isGroupRow: row) ? 24 : 26 }

	func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView?
	{
		if case .recentHeader = entries[row] { return FilesHeaderRowView() }
		return nil
	}

	func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView?
	{
		let entry = entries[row]
		if case .recentHeader = entry {
			let header = NSTableCellView()
			let label = NSTextField(labelWithString: "RECENT")
			label.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
			label.textColor = .secondaryLabelColor
			label.translatesAutoresizingMaskIntoConstraints = false
			header.addSubview(label)
			header.textField = label
			NSLayoutConstraint.activate([label.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: -2), label.centerYAnchor.constraint(equalTo: header.centerYAnchor)])
			return header
		}
		let document: Document?
		let name: String
		let fileURL: URL?
		switch entry {
		case .document(let value): document = value; name = value.displayName; fileURL = value.fileURL
		case .file(let url): document = openDocuments().first { $0.fileURL == url }; name = FileManager.default.displayName(atPath: url.path); fileURL = url
		case .recentHeader: return nil
		}
		let cell = FileRowView()
		let icon = NSImageView()
		icon.image = NSImage(systemSymbolName: "doc.text", accessibilityDescription: nil)
		icon.contentTintColor = .controlAccentColor
		let label = NSTextField(labelWithString: name)
		label.lineBreakMode = .byTruncatingMiddle
		label.font = .systemFont(ofSize: NSFont.systemFontSize)
		cell.imageView = icon
		cell.fileIconIsLight = fileIconIsLight
		cell.fileIconURL = fileURL
		cell.textField = label
		cell.toolTip = document?.fileURL?.path ?? name
		let dirty = NSImageView()
		dirty.image = NSImage(systemSymbolName: "circle.fill", accessibilityDescription: "Unsaved changes")
		dirty.contentTintColor = .secondaryLabelColor
		let closeButton = NSButton()
		let closeTitle: String
		switch entry {
		case .document:
			closeTitle = "Close"
		case .file:
			closeTitle = "Remove from Recent"
		case .recentHeader:
			closeTitle = "Close"
		}
		closeButton.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: closeTitle)?
			.withSymbolConfiguration(.init(pointSize: 10, weight: .semibold))
		closeButton.imagePosition = .imageOnly
		closeButton.bezelStyle = .inline
		closeButton.isBordered = false
		closeButton.focusRingType = .none
		closeButton.refusesFirstResponder = true
		(closeButton.cell as? NSButtonCell)?.highlightsBy = .contentsCellMask
		closeButton.contentTintColor = .secondaryLabelColor
		closeButton.toolTip = closeTitle
		closeButton.setAccessibilityLabel("\(closeTitle) \(name)")
		closeButton.target = self
		closeButton.action = #selector(closeRowButtonClicked(_:))
		closeButton.isHidden = true
		cell.dirtyIndicator = dirty
		cell.closeButton = closeButton
		cell.hasUnsavedIndicator = document?.isDocumentEdited == true
		cell.onMiddleClick = { [weak self, weak cell] in
			guard let self, let cell else { return }
			let row = self.tableView.row(for: cell)
			self.closeEntry(atRow: row)
		}
		label.setAccessibilityLabel(document?.isDocumentEdited == true ? "\(name), unsaved changes" : name)
		for child in [icon, label, dirty, closeButton] {
			child.translatesAutoresizingMaskIntoConstraints = false
			cell.addSubview(child)
		}
		NSLayoutConstraint.activate([
			icon.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
			icon.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
			icon.widthAnchor.constraint(equalToConstant: 16),
			icon.heightAnchor.constraint(equalToConstant: 16),
			label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 6),
			label.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -4),
			closeButton.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
			closeButton.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
			closeButton.widthAnchor.constraint(equalToConstant: 18),
			closeButton.heightAnchor.constraint(equalToConstant: 18),
			dirty.centerXAnchor.constraint(equalTo: closeButton.centerXAnchor),
			dirty.centerYAnchor.constraint(equalTo: closeButton.centerYAnchor),
			dirty.widthAnchor.constraint(equalToConstant: 6),
			dirty.heightAnchor.constraint(equalToConstant: 6),
			label.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
		])
		return cell
	}


	func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool
	{
		if commandSelector == #selector(NSResponder.moveDown(_:)) || commandSelector == #selector(NSResponder.moveUp(_:)),
		   let first = entries.firstIndex(where: { $0.key != nil }) {
			tableView.selectRowIndexes(IndexSet(integer: first), byExtendingSelection: false)
			view.window?.makeFirstResponder(tableView)
			return true
		}
		if commandSelector == #selector(NSResponder.cancelOperation(_:)), !searchField.stringValue.isEmpty {
			searchField.stringValue = ""
			refresh()
			return true
		}
		return false
	}


	private enum FileAction: Int {
		case open, save, saveAs, duplicate, rename, printDocument, showInFinder, copyPath, close, deleteDraft, removeRecent
	}

	func contextMenu(forRow row: Int) -> NSMenu?
	{
		guard entries.indices.contains(row) else { return nil }
		let document: Document?
		let url: URL?
		switch entries[row] {
		case .document(let value): document = value; url = value.fileURL
		case .file(let value): document = nil; url = value
		case .recentHeader: return nil
		}
		let menu = NSMenu()
		menu.autoenablesItems = false
		func add(_ title: String, _ action: FileAction) {
			let item = NSMenuItem(title: title, action: #selector(performFileAction(_:)), keyEquivalent: "")
			item.target = self
			item.tag = action.rawValue
			if let document = document { item.representedObject = document }
			else { item.representedObject = url }
			menu.addItem(item)
		}
		if let document = document {
			if !openDocuments().contains(where: { $0 === document }) { add("Open", .open) }
			add("Save", .save)
			add("Save As…", .saveAs)
			add("Duplicate", .duplicate)
			if url != nil { add("Rename…", .rename) }
			menu.addItem(.separator())
			add("Print…", .printDocument)
		} else {
			add("Open", .open)
		}
		if url != nil {
			menu.addItem(.separator())
			add("Show in Finder", .showInFinder)
			add("Copy Path", .copyPath)
		}
		if document != nil {
			menu.addItem(.separator())
			add("Close", .close)
			if let document = document, document.documentSession?.isRecoveryEnabled == true, document.fileURL == nil || document.isDocumentEdited {
				add(document.fileURL == nil ? "Delete Draft…" : "Delete Recovery Copy…", .deleteDraft)
			}
		} else if url != nil {
			menu.addItem(.separator())
			add("Remove from Recent", .removeRecent)
		}
		return menu
	}

	@objc private func performFileAction(_ sender: NSMenuItem)
	{
		guard let action = FileAction(rawValue: sender.tag) else { return }
		let document = sender.representedObject as? Document
		let url = document?.fileURL ?? (sender.representedObject as? URL)
		switch action {
		case .open:
			if let document = document { activateDocument(document) }
			else if let url = url { openURL(url) }
		case .deleteDraft:
			if let document = document { deleteDraft(document) }
		case .removeRecent:
			if let url = url { removeRecentURL(url) }
		case .showInFinder:
			if let url = url { NSWorkspace.shared.activateFileViewerSelecting([url]) }
		case .copyPath:
			if let url = url {
				NSPasteboard.general.clearContents()
				NSPasteboard.general.setString(url.path, forType: .string)
			}
		default:
			guard let document = document, !document.isSessionClosed else { return }
			activateDocument(document)
			switch action {
			case .save: document.save(sender)
			case .saveAs: document.saveAs(sender)
			case .duplicate: document.duplicate(sender)
			case .rename: document.rename(sender)
			case .printDocument: document.printDocument(sender)
			case .close: closeDocument(document)
			default: break
			}
		}
	}

	@objc func closeRowButtonClicked(_ sender: NSButton)
	{
		let row = tableView.row(for: sender)
		closeEntry(atRow: row)
	}

	func closeEntry(atRow row: Int)
	{
		guard entries.indices.contains(row) else { return }
		switch entries[row] {
		case .document(let document):
			closeDocument(document)
		case .file(let url):
			removeRecentURL(url)
		case .recentHeader:
			break
		}
	}

	@objc func searchChanged(_ sender: Any?) { refresh() }
	@objc func createDocument(_ sender: Any?) { newDocument() }
	@objc private func openDocument(_ sender: Any?) { NSDocumentController.shared.openDocument(sender) }

	@objc func openSelectedFile(_ sender: Any?)
	{
		guard entries.indices.contains(tableView.selectedRow) else { return }
		switch entries[tableView.selectedRow] {
		case .document(let document): activateDocument(document)
		case .file(let url): openURL(url)
		case .recentHeader: break
		}
	}
}

private final class SidebarHeaderButton: NSButton
{
	private var isHovered = false
	private var hoverArea: NSTrackingArea?

	override init(frame frameRect: NSRect)
	{
		super.init(frame: frameRect)
		wantsLayer = true
		layer?.cornerRadius = 6
		layer?.cornerCurve = .continuous
	}

	required init?(coder: NSCoder) { fatalError() }

	override func updateTrackingAreas()
	{
		super.updateTrackingAreas()
		if let hoverArea { removeTrackingArea(hoverArea) }
		let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
		addTrackingArea(area)
		hoverArea = area
	}

	override func mouseEntered(with event: NSEvent)
	{
		isHovered = true
		updateAppearance(animated: true)
	}

	override func mouseExited(with event: NSEvent)
	{
		isHovered = false
		updateAppearance(animated: true)
	}

	override func viewDidChangeEffectiveAppearance()
	{
		super.viewDidChangeEffectiveAppearance()
		updateAppearance(animated: false)
	}

	private func updateAppearance(animated: Bool)
	{
		var background = NSColor.clear.cgColor
		effectiveAppearance.performAsCurrentDrawingAppearance {
			background = (isHovered ? NSColor.labelColor.withAlphaComponent(0.08) : NSColor.clear).cgColor
		}
		let tint: NSColor = isHovered ? .labelColor : .secondaryLabelColor
		if animated {
			NSAnimationContext.runAnimationGroup { ctx in
				ctx.duration = 0.12
				ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
				layer?.backgroundColor = background
				contentTintColor = tint
			}
		} else {
			layer?.backgroundColor = background
			contentTintColor = tint
		}
	}
}


