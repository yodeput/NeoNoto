import XCTest
@testable import NeoNoto

@MainActor
final class DraftPersistenceTests: XCTestCase
{
	private func makeStore() throws -> DraftStore
	{
		let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
		addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
		return DraftStore(directoryURL: directory.appendingPathComponent("Drafts", isDirectory: true))
	}

	private func draft(in session: DocumentSession, text: String) -> Document
	{
		let document = Document()
		document.fileType = "public.plain-text"
		session.activate(document, show: false)
		insert(text, into: document, replacing: NSRange(location: 0, length: 0))
		return document
	}

	private func insert(_ text: String, into document: Document, replacing range: NSRange)
	{
		document.undoManager?.groupsByEvent = false
		document.undoManager?.beginUndoGrouping()
		document.prepareEditor().textView.insertText(text, replacementRange: range)
		document.prepareEditor().textView.breakUndoCoalescing()
		document.undoManager?.endUndoGrouping()
	}

	private func cleanUp(_ session: DocumentSession)
	{
		try? session.flushRecovery()
		session.stopRecovery()
		for document in session.documents { document.updateChangeCount(.changeCleared); document.close() }
		session.windowController.window?.orderOut(nil)
	}

	func testEditsPersistAutomaticallyWithoutSaveOrClose() async throws
	{
		let store = try makeStore()
		let session = DocumentSession()
		try session.startRecovery(using: store)
		defer { cleanUp(session) }
		let document = draft(in: session, text: "Automatic\nrecovery")
		var record: DraftRecord?
		for _ in 0..<30 {
			try await Task.sleep(nanoseconds: 100_000_000)
			record = try store.load().first
			if record != nil { break }
		}
		XCTAssertEqual(record?.id, document.recoveryID)
		XCTAssertEqual(record?.text, "Automatic\nrecovery")
	}

	func testRoundTripRestoresDraftsWithoutOpeningAnEditor() throws
	{
		let store = try makeStore()
		let firstSession = DocumentSession()
		try firstSession.startRecovery(using: store)
		defer { cleanUp(firstSession) }
		let first = draft(in: firstSession, text: "First\nsecond line 📝")
		let second = draft(in: firstSession, text: "Independent text")
		first.prepareEditor().textView.setSelectedRange(NSRange(location: 6, length: 6))
		try firstSession.flushRecovery()
		let restoredSession = DocumentSession()
		try restoredSession.startRecovery(using: store)
		defer { cleanUp(restoredSession) }
		XCTAssertNil(restoredSession.activeDocument)
		XCTAssertTrue(restoredSession.documents.isEmpty)
		XCTAssertEqual(restoredSession.recoveredDocuments.count, 2)
		let restored = try XCTUnwrap(restoredSession.recoveredDocuments.first { $0.recoveryID == first.recoveryID })
		XCTAssertEqual(String(data: try restored.data(ofType: "public.plain-text"), encoding: .utf8), "First\nsecond line 📝")
		XCTAssertTrue(restored.isDocumentEdited)
		XCTAssertNil(restored.fileURL)
		XCTAssertEqual(restored.displayName, "First second li")
		restoredSession.activate(restored, show: false)
		XCTAssertEqual(restored.prepareEditor().textView.selectedRange(), NSRange(location: 6, length: 6))
		XCTAssertEqual(restoredSession.recoveredDocuments.count, 1)
		XCTAssertNotEqual(first.recoveryID, second.recoveryID)
	}

	func testClosingEmptyDraftDiscardsImmediatelyAndNonEmptyDraftResolvesInOneStep() throws
	{
		let store = try makeStore()
		let session = DocumentSession()
		try session.startRecovery(using: store)
		defer { cleanUp(session) }

		// Empty draft closes and discards immediately without leaving a ghost row.
		let emptyDraft = Document()
		emptyDraft.fileType = "public.plain-text"
		session.activate(emptyDraft, show: false)
		session.requestClose(emptyDraft)
		XCTAssertTrue(emptyDraft.isSessionClosed)
		XCTAssertTrue(session.documents.isEmpty)
		XCTAssertTrue(session.recoveredDocuments.isEmpty)
		XCTAssertTrue(try store.load().isEmpty)

		// Non-empty draft: Cancel keeps it open, Delete Draft removes it in one step.
		let document = draft(in: session, text: "Keep or delete")
		try session.flushRecovery()
		XCTAssertEqual(try store.load().count, 1)

		session.resolveDraftClose(document, choice: .cancel)
		XCTAssertFalse(document.isSessionClosed)
		XCTAssertEqual(session.documents.count, 1)
		XCTAssertEqual(document.prepareEditor().textView.string, "Keep or delete")

		session.resolveDraftClose(document, choice: .delete)
		XCTAssertTrue(document.isSessionClosed)
		XCTAssertTrue(session.documents.isEmpty)
		XCTAssertTrue(session.recoveredDocuments.isEmpty)
		XCTAssertTrue(try store.load().isEmpty)
	}

	func testSavedFileRecoveryDoesNotOverwriteOriginalAndDeleteKeepsFile() throws
	{
		let store = try makeStore()
		let source = store.directoryURL.deletingLastPathComponent().appendingPathComponent("original.txt")
		try "Original".write(to: source, atomically: true, encoding: .utf16)
		let session = DocumentSession()
		try session.startRecovery(using: store)
		defer { cleanUp(session) }
		let document = Document()
		try document.read(from: source, ofType: "public.plain-text")
		document.fileURL = source
		document.fileType = "public.plain-text"
		session.activate(document, show: false)
		insert("Recovered edits", into: document, replacing: NSRange(location: 0, length: 8))
		try session.flushRecovery()
		XCTAssertEqual(try String(contentsOf: source, encoding: .utf16), "Original")
		let record = try XCTUnwrap(store.load().first)
		XCTAssertEqual(record.fileURL, source)
		XCTAssertEqual(record.encoding, document.encoding.rawValue)
		let restored = Document.recover(record, in: session)
		XCTAssertEqual(restored.encoding, document.encoding)
		XCTAssertEqual(String(data: try restored.data(ofType: "public.plain-text"), encoding: restored.encoding), "Recovered edits")
		try session.deleteDraft(document)
		XCTAssertEqual(try String(contentsOf: source, encoding: .utf16), "Original")
		XCTAssertTrue(try store.load().isEmpty)
	}

	func testSuccessfulSaveClearsRecoveryWhileFailedPersistenceKeepsText() throws
	{
		let store = try makeStore()
		let session = DocumentSession()
		try session.startRecovery(using: store)
		defer { cleanUp(session) }
		let document = draft(in: session, text: "Saved text")
		try session.flushRecovery()
		XCTAssertEqual(try store.load().count, 1)
		let url = store.directoryURL.deletingLastPathComponent().appendingPathComponent("saved.txt")
		try document.data(ofType: "public.plain-text").write(to: url)
		document.fileURL = url
		document.updateChangeCount(.changeCleared)
		try session.flushRecovery()
		XCTAssertTrue(try store.load().isEmpty)
		insert("More", into: document, replacing: NSRange(location: 0, length: 0))
		let blocked = store.directoryURL.deletingLastPathComponent().appendingPathComponent("not-a-directory")
		try Data().write(to: blocked)
		let failing = DocumentSession()
		try failing.startRecovery(using: DraftStore(directoryURL: blocked.appendingPathComponent("Drafts")))
		defer { cleanUp(failing) }
		let unsaved = draft(in: failing, text: "Do not lose me")
		XCTAssertThrowsError(try failing.persistForClose(unsaved))
		XCTAssertFalse(unsaved.isSessionClosed)
		XCTAssertTrue(unsaved.isDocumentEdited)
		XCTAssertEqual(unsaved.prepareEditor().textView.string, "Do not lose me")
	}

	func testClosingOpenedFileMovesItToRecentFilesInsteadOfDraft() throws
	{
		let store = try makeStore()
		let source = store.directoryURL.deletingLastPathComponent().appendingPathComponent("closed-file.txt")
		try "Saved content".write(to: source, atomically: true, encoding: .utf8)
		let session = DocumentSession()
		try session.startRecovery(using: store)
		defer { cleanUp(session) }
		let document = Document()
		try document.read(from: source, ofType: "public.plain-text")
		document.fileURL = source
		document.fileType = "public.plain-text"
		session.activate(document, show: false)
		insert("Edited before close", into: document, replacing: NSRange(location: 0, length: 5))
		session.requestClose(document)
		XCTAssertTrue(document.isSessionClosed)
		XCTAssertTrue(session.documents.isEmpty)
		XCTAssertTrue(session.recoveredDocuments.isEmpty, "Closing a previously opened file must not keep it as a draft.")
		XCTAssertTrue(try store.load().isEmpty)
	}

	func testDraftTitlesReplaceLineBreaksInFirstFifteenCharacters() throws
	{
		let session = DocumentSession()
		defer { cleanUp(session) }
		for text in ["Hello\nworld\r\nend", "A\u{2028}B\u{2029}C", "one\n\ntwo and a longer tail"] {
			let document = draft(in: session, text: text)
			let expected = text.prefix(15).map { $0.isNewline ? " " : String($0) }.joined()
			XCTAssertEqual(document.displayName, expected)
			XCTAssertFalse(document.displayName.contains("\n"))
			XCTAssertEqual(document.prepareEditor().textView.string, text)
		}
	}
}
