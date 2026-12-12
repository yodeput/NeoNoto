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

	override func openDocument(withContentsOf url: URL, display displayDocument: Bool,
		completionHandler: @escaping (NSDocument?, Bool, Error?) -> Void)
	{
		if let recovered = DocumentSession.shared.recoveredDocuments.first(where: { $0.fileURL?.standardizedFileURL == url.standardizedFileURL }) {
			DocumentSession.shared.activate(recovered, show: displayDocument)
			completionHandler(recovered, false, nil)
			return
		}
		super.openDocument(withContentsOf: url, display: displayDocument, completionHandler: completionHandler)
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
