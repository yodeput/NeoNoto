import AppKit

/// Keeps normal document-controller behavior; tests can suppress persistent recent history.
final class SessionDocumentController: NSDocumentController
{
	// A normal launch starts at the welcome screen; explicit Open still uses openDocument.
	override class func restoreWindow(withIdentifier identifier: NSUserInterfaceItemIdentifier, state: NSCoder,
		completionHandler: @escaping (NSWindow?, Error?) -> Void)
	{
		completionHandler(nil, nil)
	}

	/// Files at or above this size prompt for confirmation before loading into memory.
	static let defaultLargeFileWarningThreshold: Int64 = 10 * 1024 * 1024 // 10 MB
	var largeFileWarningThreshold: Int64 = SessionDocumentController.defaultLargeFileWarningThreshold
	/// Optional override for unit tests; defaults to presenting a native warning alert.
	var largeFileConfirmationHandler: ((URL, Int64) -> Bool)?

	override func openDocument(withContentsOf url: URL, display displayDocument: Bool,
		completionHandler: @escaping (NSDocument?, Bool, Error?) -> Void)
	{
		if let recovered = DocumentSession.shared.recoveredDocuments.first(where: { $0.fileURL?.standardizedFileURL == url.standardizedFileURL }) {
			DocumentSession.shared.activate(recovered, show: displayDocument)
			completionHandler(recovered, false, nil)
			return
		}
		if document(for: url) == nil,
		   let fileSize = Self.fileSizeInBytes(for: url),
		   fileSize >= largeFileWarningThreshold,
		   !confirmOpeningLargeFile(at: url, byteCount: fileSize) {
			completionHandler(nil, false, NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError))
			return
		}
		super.openDocument(withContentsOf: url, display: displayDocument, completionHandler: completionHandler)
	}

	static func fileSizeInBytes(for url: URL) -> Int64?
	{
		guard url.isFileURL else { return nil }
		if let values = try? url.resourceValues(forKeys: [.fileSizeKey]), let size = values.fileSize {
			return Int64(size)
		}
		if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
		   let size = (attrs[.size] as? NSNumber)?.int64Value {
			return size
		}
		return nil
	}

	private func confirmOpeningLargeFile(at url: URL, byteCount: Int64) -> Bool
	{
		if let handler = largeFileConfirmationHandler {
			return handler(url, byteCount)
		}
		let runAlert: () -> Bool = {
			let formattedSize = ByteCountFormatter.string(fromByteCount: byteCount, countStyle: .file)
			let alert = NSAlert()
			alert.alertStyle = .warning
			alert.messageText = "Open large file “\(url.lastPathComponent)”?"
			alert.informativeText = "This file is \(formattedSize). Opening very large files may slow down NeoNoto or use significant memory, and syntax highlighting will be disabled."
			alert.addButton(withTitle: "Cancel")
			alert.addButton(withTitle: "Open Anyway")
			return alert.runModal() == .alertSecondButtonReturn
		}
		if Thread.isMainThread {
			return runAlert()
		}
		return DispatchQueue.main.sync(execute: runAlert)
	}

	private static let removedRecentURLsKey = "NeoNoto.RemovedRecentDocumentURLs"
	var recordsRecentDocuments = true

	private var removedRecentPaths: [String]
	{
		get { UserDefaults.standard.stringArray(forKey: Self.removedRecentURLsKey) ?? [] }
		set { UserDefaults.standard.set(Array(newValue.prefix(200)), forKey: Self.removedRecentURLsKey) }
	}

	override var recentDocumentURLs: [URL]
	{
		let removed = Set(removedRecentPaths)
		guard !removed.isEmpty else { return super.recentDocumentURLs }
		return super.recentDocumentURLs.filter { !removed.contains($0.standardizedFileURL.path) }
	}

	func removeRecentDocumentURL(_ url: URL)
	{
		let path = url.standardizedFileURL.path
		var paths = removedRecentPaths
		if !paths.contains(path) {
			paths.insert(path, at: 0)
			removedRecentPaths = paths
		}
		NotificationCenter.default.post(name: FilesSidebarController.historyDidChange, object: nil)
	}

	override func clearRecentDocuments(_ sender: Any?)
	{
		removedRecentPaths = []
		super.clearRecentDocuments(sender)
		NotificationCenter.default.post(name: FilesSidebarController.historyDidChange, object: nil)
	}

	override func noteNewRecentDocument(_ document: NSDocument)
	{
		if let url = document.fileURL { unhideRecentDocumentURL(url) }
		if recordsRecentDocuments { super.noteNewRecentDocument(document) }
	}

	override func noteNewRecentDocumentURL(_ url: URL)
	{
		unhideRecentDocumentURL(url)
		if recordsRecentDocuments { super.noteNewRecentDocumentURL(url) }
	}

	private func unhideRecentDocumentURL(_ url: URL)
	{
		let path = url.standardizedFileURL.path
		var paths = removedRecentPaths
		guard let index = paths.firstIndex(of: path) else { return }
		paths.remove(at: index)
		removedRecentPaths = paths
	}
}
