//
// Permanent Settings sidebar and navigation. Distributed under GPLv3.
//
import AppKit
import Observation
import SwiftUI

enum SettingsPane: Int, CaseIterable, Identifiable
{
	case general, editor, appearance, about
	var id: Int { rawValue }
	var title: String {
		switch self {
		case .general: return "General"
		case .editor: return "Editor"
		case .appearance: return "Appearance"
		case .about: return "About"
		}
	}
	var symbol: String {
		switch self {
		case .general: return "gearshape"
		case .editor: return "doc.text"
		case .appearance: return "circle.lefthalf.filled"
		case .about: return "info.circle"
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

	var body: some View
	{
		NavigationSplitView(columnVisibility: .constant(.doubleColumn)) {
			List(SettingsPane.allCases, selection: Binding<SettingsPane?>(get: {
				navigation.currentPane
			}, set: {
				if let pane = $0 { navigation.select(pane) }
			})) { pane in
				Label(pane.title, systemImage: pane.symbol).tag(pane)
			}
			.listStyle(.sidebar)
			.frame(width: 200)
			.navigationSplitViewColumnWidth(min: 200, ideal: 200, max: 200)
			.toolbar(removing: .sidebarToggle)
			.accessibilityLabel("Settings sections")
		} detail: {
			SettingsPaneController(controller: panes[navigation.currentPane.rawValue])
				.id(navigation.currentPane)
				.frame(maxWidth: .infinity, maxHeight: .infinity)
				.navigationTitle(navigation.currentPane.title)
		}
		.frame(minWidth: 700, minHeight: 520)
	}
}

@available(macOS 14.0, *)
private struct SettingsPaneController: NSViewControllerRepresentable
{
	let controller: NSViewController

	func makeNSViewController(context: Context) -> NSViewController { controller }
	func updateNSViewController(_ controller: NSViewController, context: Context) {}
}
