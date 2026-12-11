import Foundation

final class DraftStore
{
	let directoryURL: URL
	private let queue = DispatchQueue(label: "NeoNoto.DraftStore", qos: .utility)

	init(directoryURL: URL)
	{
		self.directoryURL = directoryURL
	}

	static func applicationStore() throws -> DraftStore
	{
		let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
			appropriateFor: nil, create: true)
		return DraftStore(directoryURL: support.appendingPathComponent("NeoNoto/Drafts", isDirectory: true))
	}

	func load() throws -> [DraftRecord]
	{
		try queue.sync {
			guard FileManager.default.fileExists(atPath: directoryURL.path) else { return [] }
			return try FileManager.default.contentsOfDirectory(at: directoryURL, includingPropertiesForKeys: nil,
				options: [.skipsHiddenFiles]).filter { $0.pathExtension == "json" }.map { url in
				let record = try JSONDecoder().decode(DraftRecord.self, from: Data(contentsOf: url))
				guard record.version == 1, url.lastPathComponent == record.id.uuidString + ".json" else {
					throw CocoaError(.fileReadCorruptFile)
				}
				return record
			}.sorted { $0.updatedAt > $1.updatedAt }
		}
	}

	func write(_ records: [DraftRecord], removing ids: [UUID] = []) throws
	{
		try queue.sync { try writeRecords(records, removing: ids) }
	}

	func writeInBackground(_ records: [DraftRecord], removing ids: [UUID], completion: @escaping (Error?) -> Void)
	{
		queue.async {
			let error: Error?
			do { try self.writeRecords(records, removing: ids); error = nil }
			catch let failure { error = failure }
			DispatchQueue.main.async { completion(error) }
		}
	}

	private func writeRecords(_ records: [DraftRecord], removing ids: [UUID]) throws
	{
		if !records.isEmpty {
			try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true,
				attributes: [.posixPermissions: 0o700])
			for record in records {
				let data = try JSONEncoder().encode(record)
				try data.write(to: recordURL(record.id), options: .atomic)
			}
		}
		for id in ids {
			let url = recordURL(id)
			if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
		}
	}

	private func recordURL(_ id: UUID) -> URL { directoryURL.appendingPathComponent(id.uuidString + ".json") }
}
