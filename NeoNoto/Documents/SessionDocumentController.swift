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

	var recordsRecentDocuments = true
	override func noteNewRecentDocument(_ document: NSDocument)
	{
		if recordsRecentDocuments { super.noteNewRecentDocument(document) }
	}
	override func noteNewRecentDocumentURL(_ url: URL)
	{
		if recordsRecentDocuments { super.noteNewRecentDocumentURL(url) }
	}
}
