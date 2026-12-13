//
// Permanent Settings sidebar, search, and navigation. Distributed under GPLv3.
//
import AppKit
import Observation
import SwiftUI

enum SettingsPane: Int, CaseIterable, Identifiable
{
	case general, editor, appearance, shortcuts, about
	var id: Int { rawValue }
	var title: String {
		switch self {
		case .general: return "General"
		case .editor: return "Editor"
		case .appearance: return "Appearance"
		case .shortcuts: return "Shortcuts"
		case .about: return "About"
		}
	}
	var symbol: String {
		switch self {
		case .general: return "gearshape"
		case .editor: return "doc.text"
		case .appearance: return "circle.lefthalf.filled"
		case .shortcuts: return "command"
		case .about: return "info.circle"
		}
	}
}

struct SettingsSearchEntry: Identifiable, Hashable
{
	let id: String
	let title: String
	let pane: SettingsPane
	let keywords: [String]

	init(_ title: String, pane: SettingsPane, keywords: [String] = [])
	{
		self.id = "\(pane.rawValue):\(title)"
		self.title = title
		self.pane = pane
		self.keywords = keywords
	}
}

enum SettingsSearchIndex
{
	static let entries: [SettingsSearchEntry] = [
		// General
		.init("Start at login", pane: .general, keywords: ["startup", "launch", "login items"]),
		.init("Show editor window at login", pane: .general, keywords: ["startup", "menu bar"]),
		.init("Restore local drafts", pane: .general, keywords: ["startup", "sidebar", "recovery"]),
		.init("Show menu bar icon", pane: .general, keywords: ["window", "status bar"]),
		.init("Remember window size and position", pane: .general, keywords: ["window", "frame"]),
		.init("Press Escape twice to leave full screen", pane: .general, keywords: ["window", "esc", "fullscreen"]),
		.init("Reset settings to defaults", pane: .general, keywords: ["restore", "clear"]),

		// Editor
		.init("Editor font", pane: .editor, keywords: ["typography", "text", "size", "monospaced"]),
		.init("Wrap lines to fit the editor", pane: .editor, keywords: ["word wrap", "text"]),
		.init("Line spacing", pane: .editor, keywords: ["leading", "text"]),
		.init("Horizontal margins", pane: .editor, keywords: ["padding", "inset", "text"]),
		.init("Insert spaces instead of tabs", pane: .editor, keywords: ["indentation", "soft tabs"]),
		.init("Tab width", pane: .editor, keywords: ["indentation", "spaces"]),
		.init("Keep indentation on new lines", pane: .editor, keywords: ["auto indent"]),
		.init("Show line numbers", pane: .editor, keywords: ["gutter", "display"]),
		.init("Show minimap", pane: .editor, keywords: ["overview", "display"]),
		.init("Show invisible characters", pane: .editor, keywords: ["whitespace", "display"]),
		.init("Highlight current line", pane: .editor, keywords: ["cursor", "display"]),
		.init("Page guide", pane: .editor, keywords: ["column", "80", "100", "120", "display"]),
		.init("Information bar", pane: .editor, keywords: ["hud", "status bar", "display"]),
		.init("Check spelling and correct automatically", pane: .editor, keywords: ["writing", "spellcheck"]),
		.init("Use smart quotes and dashes", pane: .editor, keywords: ["writing", "substitutions"]),
		.init("Include whitespace in character counts", pane: .editor, keywords: ["writing", "count"]),

		// Appearance
		.init("Appearance mode (Auto, Light, Dark)", pane: .appearance, keywords: ["theme", "system"]),
		.init("Light code theme", pane: .appearance, keywords: ["theme", "github", "one light", "solarized", "owl", "prism", "horizon"]),
		.init("Dark code theme", pane: .appearance, keywords: ["theme", "github dark", "one dark", "solarized", "owl", "prism", "horizon"]),
		.init("Customize & import themes", pane: .appearance, keywords: ["colors", "syntax", "export", "plist"]),

		// Shortcuts
		.init("Keyboard shortcuts", pane: .shortcuts, keywords: ["hotkeys", "keybindings", "commands"]),

		// About
		.init("Version & build info", pane: .about, keywords: ["about", "copy"]),
		.init("GitHub Repository", pane: .about, keywords: ["about", "source", "open source"]),
		.init("Acknowledgements & License", pane: .about, keywords: ["about", "gpl", "credits"])
	]

	static func search(_ query: String) -> [SettingsSearchEntry]
	{
		let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !trimmed.isEmpty else { return [] }
		return entries.filter { entry in
			entry.title.localizedCaseInsensitiveContains(trimmed)
				|| entry.pane.title.localizedCaseInsensitiveContains(trimmed)
				|| entry.keywords.contains { $0.localizedCaseInsensitiveContains(trimmed) }
		}
	}
}

@available(macOS 14.0, *)
@MainActor @Observable
final class SettingsNavigationModel
{
	private var history = SettingsNavigationHistory()
	var currentPane: SettingsPane { SettingsPane(rawValue: history.current) ?? .general }
	var canGoBack: Bool { history.canGoBack }
	var canGoForward: Bool { history.canGoForward }

	func select(_ pane: SettingsPane) { history.visit(pane.rawValue) }
	func goBack() { _ = history.back() }
	func goForward() { _ = history.forward() }
}

@available(macOS 14.0, *)
struct SettingsRootView: View
{
	let navigation: SettingsNavigationModel
	let panes: [NSViewController]
	@State private var searchText = ""
	@Environment(\.accessibilityReduceMotion) private var reduceMotion

	private var isSearching: Bool
	{
		!searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
	}

	private var searchResults: [SettingsSearchEntry]
	{
		SettingsSearchIndex.search(searchText)
	}

	private var transitionAnimation: Animation?
	{
		reduceMotion ? nil : .easeInOut(duration: 0.16)
	}

	var body: some View
	{
		NavigationSplitView(columnVisibility: .constant(.doubleColumn)) {
			Group {
				if isSearching {
					if searchResults.isEmpty {
						Text("No Results")
							.foregroundStyle(.secondary)
							.frame(maxWidth: .infinity, maxHeight: .infinity)
							.transition(.opacity)
					} else {
						List(searchResults) { entry in
							SettingsSearchResultRow(entry: entry) {
								withAnimation(transitionAnimation) {
									navigation.select(entry.pane)
								}
							}
						}
						.listStyle(.sidebar)
						.transition(.opacity)
					}
				} else {
					List(SettingsPane.allCases, selection: Binding<SettingsPane?>(get: {
						navigation.currentPane
					}, set: {
						if let pane = $0 {
							withAnimation(transitionAnimation) {
								navigation.select(pane)
							}
						}
					})) { pane in
						Label(pane.title, systemImage: pane.symbol).tag(pane)
					}
					.listStyle(.sidebar)
					.transition(.opacity)
				}
			}
			.animation(reduceMotion ? nil : .easeInOut(duration: 0.14), value: isSearching)
			.animation(reduceMotion ? nil : .easeInOut(duration: 0.14), value: searchResults)
			.frame(width: 215)
			.navigationSplitViewColumnWidth(min: 215, ideal: 215, max: 215)
			.toolbar(removing: .sidebarToggle)
			.accessibilityLabel("Settings sections")
		} detail: {
			VStack(spacing: 0) {
				SettingsDetailHeader(
					title: navigation.currentPane.title,
					canGoBack: navigation.canGoBack,
					canGoForward: navigation.canGoForward,
					onBack: { withAnimation(transitionAnimation) { navigation.goBack() } },
					onForward: { withAnimation(transitionAnimation) { navigation.goForward() } }
				)
				ZStack {
					SettingsPaneController(controller: panes[navigation.currentPane.rawValue])
						.id(navigation.currentPane)
						.transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 4)))
				}
				.animation(transitionAnimation, value: navigation.currentPane)
				.frame(maxWidth: .infinity, maxHeight: .infinity)
			}
			.ignoresSafeArea(.container, edges: .top)
			.frame(maxWidth: .infinity, maxHeight: .infinity)
			.navigationTitle("")
			.toolbar {
				if #available(macOS 26.0, *) {
					ToolbarItem(placement: .automatic) {
						Color.clear
							.frame(width: 1, height: 28)
							.allowsHitTesting(false)
							.accessibilityHidden(true)
					}
					.sharedBackgroundVisibility(.hidden)
				} else {
					ToolbarItem(placement: .automatic) {
						Color.clear
							.frame(width: 1, height: 28)
							.allowsHitTesting(false)
							.accessibilityHidden(true)
					}
				}
			}
		}
		.searchable(text: $searchText, placement: .sidebar, prompt: "Search")
		.frame(minWidth: 700, minHeight: 520)
	}
}

@available(macOS 14.0, *)
private struct SettingsDetailHeader: View
{
	let title: String
	let canGoBack: Bool
	let canGoForward: Bool
	let onBack: () -> Void
	let onForward: () -> Void

	@State private var hoveredSegment: Int? = nil
	@Environment(\.accessibilityReduceMotion) private var reduceMotion

	var body: some View
	{
		HStack(spacing: 12) {
			navigationPill
			Text(title)
				.font(.system(size: 15, weight: .semibold))
				.foregroundStyle(.primary)
				.lineLimit(1)
				.contentTransition(.opacity)
			Spacer(minLength: 0)
		}
		.padding(.leading, 20)
		.padding(.trailing, 20)
		.frame(height: 52)
		.frame(maxWidth: .infinity, alignment: .leading)
	}

	@ViewBuilder
	private var navigationPill: some View
	{
		let buttons = HStack(spacing: 0) {
			Button(action: onBack) {
				Image(systemName: "chevron.left")
					.font(.system(size: 12, weight: .semibold))
					.foregroundStyle(canGoBack ? .primary : .tertiary)
					.frame(width: 30, height: 28)
					.background(
						Capsule()
							.fill(hoveredSegment == 0 && canGoBack ? Color.primary.opacity(0.08) : Color.clear)
							.padding(2)
					)
					.contentShape(Rectangle())
			}
			.buttonStyle(.plain)
			.disabled(!canGoBack)
			.accessibilityLabel("Back")
			.onHover { hovering in
				withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.12)) {
					hoveredSegment = hovering ? 0 : (hoveredSegment == 0 ? nil : hoveredSegment)
				}
			}

			Rectangle()
				.fill(Color.primary.opacity(0.14))
				.frame(width: 1, height: 14)

			Button(action: onForward) {
				Image(systemName: "chevron.right")
					.font(.system(size: 12, weight: .semibold))
					.foregroundStyle(canGoForward ? .primary : .tertiary)
					.frame(width: 30, height: 28)
					.background(
						Capsule()
							.fill(hoveredSegment == 1 && canGoForward ? Color.primary.opacity(0.08) : Color.clear)
							.padding(2)
					)
					.contentShape(Rectangle())
			}
			.buttonStyle(.plain)
			.disabled(!canGoForward)
			.accessibilityLabel("Forward")
			.onHover { hovering in
				withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.12)) {
					hoveredSegment = hovering ? 1 : (hoveredSegment == 1 ? nil : hoveredSegment)
				}
			}
		}

		if #available(macOS 26.0, *) {
			buttons
				.glassEffect(.regular, in: .capsule)
		} else {
			buttons
				.background(.regularMaterial, in: Capsule())
				.overlay {
					Capsule()
						.strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.75)
				}
		}
	}
}

@available(macOS 14.0, *)
private struct SettingsSearchResultRow: View
{
	let entry: SettingsSearchEntry
	let action: () -> Void
	@State private var isHovered = false
	@Environment(\.accessibilityReduceMotion) private var reduceMotion

	var body: some View
	{
		Button(action: action) {
			HStack(spacing: 8) {
				Image(systemName: entry.pane.symbol)
					.foregroundStyle(isHovered ? Color.accentColor : .secondary)
					.frame(width: 18)
				VStack(alignment: .leading, spacing: 1) {
					Text(entry.title)
						.lineLimit(1)
					Text(entry.pane.title)
						.font(.caption)
						.foregroundStyle(.secondary)
				}
			}
			.padding(.vertical, 2)
			.padding(.horizontal, 4)
			.frame(maxWidth: .infinity, alignment: .leading)
			.background(
				RoundedRectangle(cornerRadius: 6, style: .continuous)
					.fill(isHovered ? Color.primary.opacity(0.06) : Color.clear)
			)
			.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
		.onHover { hovering in
			withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.12)) {
				isHovered = hovering
			}
		}
	}
}

@available(macOS 14.0, *)
private struct SettingsPaneController: NSViewControllerRepresentable
{
	let controller: NSViewController

	func makeNSViewController(context: Context) -> NSViewController { controller }
	func updateNSViewController(_ controller: NSViewController, context: Context) {}
}
