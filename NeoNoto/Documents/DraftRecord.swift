import Foundation

struct DraftRecord: Codable
{
	let version: Int
	let id: UUID
	let text: String
	let placeholderTitle: String
	let encoding: UInt
	let fileURL: URL?
	let isEdited: Bool
	let selectionLocation: Int
	let selectionLength: Int
	let scrollX: Double
	let scrollY: Double
	let updatedAt: Date
}
