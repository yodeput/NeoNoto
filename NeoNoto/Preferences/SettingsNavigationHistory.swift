//
// Settings pane history. Distributed under GPLv3.
//
import Foundation

struct SettingsNavigationHistory
{
	private(set) var current = 0
	private var previous: [Int] = []
	private var upcoming: [Int] = []
	var canGoBack: Bool { !previous.isEmpty }
	var canGoForward: Bool { !upcoming.isEmpty }

	mutating func visit(_ pane: Int)
	{
		guard pane != current else { return }
		previous.append(current)
		current = pane
		upcoming.removeAll()
	}

	mutating func back() -> Int?
	{
		guard let pane = previous.popLast() else { return nil }
		upcoming.append(current)
		current = pane
		return pane
	}

	mutating func forward() -> Int?
	{
		guard let pane = upcoming.popLast() else { return nil }
		previous.append(current)
		current = pane
		return pane
	}
}
