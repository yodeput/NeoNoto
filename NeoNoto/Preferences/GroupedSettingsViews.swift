//
// Native grouped Settings forms. Distributed under GPLv3.
//
import AppKit
import ServiceManagement
import SwiftUI

@MainActor
struct SettingsBindings
{
	let preferences: Preferences
	let changed: () -> Void

	func bool(_ key: ReferenceWritableKeyPath<Preferences, Bool>) -> Binding<Bool>
	{
		Binding(get: { preferences[keyPath: key] }, set: { preferences[keyPath: key] = $0; changed() })
	}

	func integer<Value: BinaryInteger>(_ key: ReferenceWritableKeyPath<Preferences, Value>) -> Binding<Int>
	{
		Binding(get: { Int(preferences[keyPath: key]) }, set: {
			guard let value = Value(exactly: $0) else { return }
			preferences[keyPath: key] = value
			changed()
		})
	}

	func string(_ key: ReferenceWritableKeyPath<Preferences, String>) -> Binding<String>
	{
		Binding(get: { preferences[keyPath: key] }, set: { preferences[keyPath: key] = $0; changed() })
	}
}

@available(macOS 13.0, *)
private struct PreferencesUpdates: ViewModifier
{
	@Binding var revision: Int
	@State private var themeObservation: NSKeyValueObservation?
	@State private var fontObservation: NSKeyValueObservation?

	func body(content: Content) -> some View
	{
		content
		.onAppear {
			themeObservation = Preferences.instance.observe(\.editorThemeName, options: [.new]) { _, _ in revision &+= 1 }
			fontObservation = Preferences.instance.observe(\.editorFont, options: [.new]) { _, _ in revision &+= 1 }
		}
		.onDisappear {
			themeObservation = nil
			fontObservation = nil
		}
		.task {
			for await _ in NotificationCenter.default.notifications(named: UserDefaults.didChangeNotification, object: Preferences.instance) {
				revision &+= 1
			}
		}
	}
}

struct SettingsChoiceValue: Identifiable
{
	let title: String
	let value: Int
	var id: Int { value }
}

@available(macOS 13.0, *)
struct SettingsIntegerPicker: View
{
	let title: String
	@Binding var selection: Int
	let choices: [SettingsChoiceValue]

	var body: some View
	{
		let options = choices.contains(where: { $0.value == selection }) ? choices : choices + [SettingsChoiceValue(title: String(selection), value: selection)]
		Picker(title, selection: $selection) {
			ForEach(options) { choice in Text(choice.title).tag(choice.value) }
		}
	}
}

@available(macOS 13.0, *)
struct GeneralSettingsView: View
{
	@State private var revision = 0
	@State private var loginStatus: SMAppService.Status = .notRegistered
	@State private var confirmingReset = false

	var body: some View
	{
		let _ = revision
		let settings = SettingsBindings(preferences: .instance, changed: { revision &+= 1 })
		Form {
			StartupSettingsSection(settings: settings, loginStatus: loginStatus, setLogin: setLogin)
			WindowSettingsSection(settings: settings)
			Section {
				HStack {
					VStack(alignment: .leading, spacing: 2) {
						Text("Reset settings")
						Text("Restore all NeoNoto preferences to their default values.")
							.font(.caption)
							.foregroundStyle(.secondary)
					}
					Spacer()
					Button("Reset to Defaults…", role: .destructive) { confirmingReset = true }
				}
			}
		}
		.formStyle(.grouped)
		.modifier(PreferencesUpdates(revision: $revision))
		.alert("Reset All Settings?", isPresented: $confirmingReset) {
			Button("Reset", role: .destructive) {
				Preferences.instance.resetToDefault()
				revision &+= 1
			}
			Button("Cancel", role: .cancel) {}
		} message: {
			Text("All General, Editor, and Appearance settings will return to their defaults.")
		}
		.task {
			loginStatus = SMAppService.mainApp.status
			for await _ in NotificationCenter.default.notifications(named: NSApplication.didBecomeActiveNotification) {
				loginStatus = SMAppService.mainApp.status
			}
		}
	}

	private func setLogin(_ enabled: Bool)
	{
		do {
			if enabled { try SMAppService.mainApp.register() }
			else { try SMAppService.mainApp.unregister() }
		} catch { NSApp.presentError(error) }
		loginStatus = SMAppService.mainApp.status
	}
}

@available(macOS 13.0, *)
private struct StartupSettingsSection: View
{
	let settings: SettingsBindings
	let loginStatus: SMAppService.Status
	let setLogin: (Bool) -> Void

	private var statusDescription: String
	{
		switch loginStatus {
		case .enabled: return "NeoNoto will open when you log in."
		case .requiresApproval: return "Allow NeoNoto in System Settings → General → Login Items."
		case .notFound: return "Login registration is unavailable for this copy of NeoNoto."
		default: return "Open NeoNoto automatically when you log in."
		}
	}

	var body: some View
	{
		Section("Startup") {
			Toggle(isOn: Binding(get: { loginStatus == .enabled || loginStatus == .requiresApproval }, set: setLogin)) {
				Text("Start at login")
				Text(statusDescription)
			}
			.disabled(loginStatus == .notFound)
			if loginStatus == .requiresApproval {
				Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
			}
			Toggle(isOn: settings.bool(\.showsEditorAtLogin)) {
				Text("Show editor window")
				Text("Show the editor when NeoNoto starts at login. When off, NeoNoto runs in the menu bar.")
			}
			.controlSize(.mini)
			.disabled(loginStatus != .enabled && loginStatus != .requiresApproval)
			Toggle(isOn: settings.bool(\.restoresDrafts)) {
				Text("Restore local drafts")
				Text("Keep drafts available in the sidebar at the next launch.")
			}
		}
	}
}

@available(macOS 13.0, *)
private struct WindowSettingsSection: View
{
	let settings: SettingsBindings

	var body: some View
	{
		Section("Window") {
			Toggle("Show menu bar icon", isOn: settings.bool(\.showsMenuBarIcon))
			Toggle("Remember window size and position", isOn: settings.bool(\.remembersWindowFrame))
			Toggle("Press Escape twice to leave full screen", isOn: settings.bool(\.doubleEscToLeaveFullScreen))
		}
	}
}

@available(macOS 13.0, *)
struct EditorSettingsView: View
{
	let chooseFont: () -> Void
	@State private var revision = 0

	var body: some View
	{
		let _ = revision
		let settings = SettingsBindings(preferences: .instance, changed: { revision &+= 1 })
		Form {
			EditorTextSettingsSection(settings: settings, chooseFont: chooseFont)
			EditorIndentationSettingsSection(settings: settings)
			EditorDisplaySettingsSection(settings: settings)
			EditorWritingSettingsSection(settings: settings)
		}
		.formStyle(.grouped)
		.modifier(PreferencesUpdates(revision: $revision))
	}
}

@available(macOS 13.0, *)
struct EditorTextSettingsSection: View
{
	let settings: SettingsBindings
	let chooseFont: () -> Void

	var body: some View
	{
		Section("Text") {
			LabeledContent("Editor font") {
				HStack {
					Text(settings.preferences.editorFont.displayName ?? settings.preferences.editorFont.fontName)
					Text("\(Int(settings.preferences.editorFont.pointSize)) pt").foregroundStyle(.secondary)
					Button("Choose…", action: chooseFont)
				}
			}
			Toggle("Wrap lines to fit the editor", isOn: settings.bool(\.wrapsLines))
			SettingsIntegerPicker(title: "Line spacing", selection: settings.integer(\.editorLineSpacing), choices: [
				.init(title: "Default", value: 0), .init(title: "4 pt", value: 4), .init(title: "8 pt", value: 8),
				.init(title: "12 pt", value: 12), .init(title: "24 pt", value: 24)
			])
			SettingsIntegerPicker(title: "Horizontal margins", selection: settings.integer(\.editorMargin), choices: [
				.init(title: "Default", value: 0), .init(title: "8 pt", value: 8), .init(title: "16 pt", value: 16),
				.init(title: "24 pt", value: 24), .init(title: "40 pt", value: 40), .init(title: "80 pt", value: 80)
			])
		}
	}
}

@available(macOS 13.0, *)
private struct EditorIndentationSettingsSection: View
{
	let settings: SettingsBindings

	var body: some View
	{
		Section("Indentation") {
			Toggle("Insert spaces instead of tabs", isOn: settings.bool(\.useSpacesForTabs))
			SettingsIntegerPicker(title: "Tab width", selection: settings.integer(\.tabSize), choices: [
				.init(title: "2", value: 2), .init(title: "4", value: 4), .init(title: "8", value: 8)
			])
			Toggle("Keep indentation on new lines", isOn: settings.bool(\.keepIndentationOnNewLines))
		}
	}
}

@available(macOS 13.0, *)
struct EditorDisplaySettingsSection: View
{
	let settings: SettingsBindings

	var body: some View
	{
		Section("Display") {
			Toggle("Show line numbers", isOn: settings.bool(\.autoshowLineNumbers))
			Toggle("Show minimap", isOn: settings.bool(\.showsMinimap))
			Toggle("Show invisible characters", isOn: settings.bool(\.showsInvisibles))
			Toggle("Highlight current line", isOn: settings.bool(\.highlightsCurrentLine))
			SettingsIntegerPicker(title: "Page guide", selection: settings.integer(\.pageGuideColumn), choices: [
				.init(title: "Off", value: 0), .init(title: "80 columns", value: 80),
				.init(title: "100 columns", value: 100), .init(title: "120 columns", value: 120)
			])
			Picker("Information bar", selection: Binding(get: { settings.preferences.infoBarMode.rawValue }, set: {
				settings.preferences.infoBarMode = Preferences.InfoBarMode(rawValue: $0) ?? .hud
				settings.changed()
			})) {
				Text("Hidden").tag(0)
				Text("Floating").tag(1)
				Text("Status bar").tag(2)
			}
			Toggle("Show action feedback", isOn: settings.bool(\.showsActionFeedback))
		}
	}
}

@available(macOS 13.0, *)
private struct EditorWritingSettingsSection: View
{
	let settings: SettingsBindings

	var body: some View
	{
		Section("Writing") {
			Toggle("Check spelling and correct automatically", isOn: settings.bool(\.spellingCheckerOn))
			Toggle("Use smart quotes and dashes", isOn: settings.bool(\.smartSubstitutionsOn))
			Toggle("Include whitespace in character counts", isOn: settings.bool(\.countWhitespacesInTotalCharacters))
		}
	}
}

struct AppearanceSettingsActions
{
	let selectTheme: (String) -> Void
	let editorColor: (Int, NSColor) -> Void
	let syntaxColor: (Int, NSColor) -> Void
	let importTheme: () -> Void
	let exportTheme: () -> Void
	let renameTheme: (String) -> Void
	let deleteTheme: () -> Void
}

@available(macOS 13.0, *)
struct AppearanceSettingsView: View
{
	let actions: AppearanceSettingsActions
	@State private var revision = 0
	@State private var lightThemes: [CodeThemeThumbnailItem] = []
	@State private var darkThemes: [CodeThemeThumbnailItem] = []
	@State private var showCustomize = false
	@State private var renaming = false
	@State private var customName = ""
	@Environment(\.accessibilityReduceMotion) private var reduceMotion

	private static let featuredLightOrder = ["Light", "GitHub", "One Light", "Solarized Light", "Light Owl", "Prism Light", "Horizon Bright"]
	private static let featuredDarkOrder = ["Dark", "GitHub Dark", "One Dark", "Solarized Dark", "Night Owl", "Prism", "Horizon"]

	var body: some View
	{
		let _ = revision
		let settings = SettingsBindings(preferences: .instance, changed: { revision &+= 1 })
		let theme = settings.preferences.editorTheme
		let currentIsLight = (theme.editorBackground.usingColorSpace(.sRGB)?.brightnessComponent ?? 0) > 0.55

		Form {
			Section("Theme") {
				AppearanceModeSelectorRow(selection: Binding(get: {
					if settings.preferences.followsSystemAppearance { return AppearanceMode.auto.rawValue }
					return currentIsLight ? AppearanceMode.light.rawValue : AppearanceMode.dark.rawValue
				}, set: { mode in
					settings.preferences.followsSystemAppearance = mode == AppearanceMode.auto.rawValue
					if mode == AppearanceMode.light.rawValue {
						actions.selectTheme(settings.preferences.lightThemeName)
					} else if mode == AppearanceMode.dark.rawValue {
						actions.selectTheme(settings.preferences.darkThemeName)
					}
					revision &+= 1
				}))
			}

			Section("Code theme") {
				CodeThemeThumbnailStrip(
					title: "Light",
					themes: lightThemes,
					selectedID: settings.preferences.lightThemeName,
					onSelect: { id in
						settings.preferences.lightThemeName = id
						if !settings.preferences.followsSystemAppearance && currentIsLight {
							actions.selectTheme(id)
						}
						revision &+= 1
					}
				)
				CodeThemeThumbnailStrip(
					title: "Dark",
					themes: darkThemes,
					selectedID: settings.preferences.darkThemeName,
					onSelect: { id in
						settings.preferences.darkThemeName = id
						if !settings.preferences.followsSystemAppearance && !currentIsLight {
							actions.selectTheme(id)
						}
						revision &+= 1
					}
				)
			}

			Section {
				DisclosureGroup("Customize & Import Themes", isExpanded: Binding(get: { showCustomize }, set: { expanded in
					withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.20)) {
						showCustomize = expanded
					}
				})) {
					LabeledContent("Active theme", value: theme.name)
					HStack(spacing: 8) {
						Button("Import…", action: actions.importTheme)
						if theme is UserEditorTheme {
							Button("Rename…") {
								customName = theme.name
								renaming = true
							}
							Button("Export…", action: actions.exportTheme)
							Button("Delete", role: .destructive, action: actions.deleteTheme)
						}
					}
					ForEach(ThemeEditorColor.allCases, id: \.rawValue) { field in
						ColorPicker(field.title, selection: Binding(get: { Color(nsColor: field.color(in: theme)) }, set: {
							actions.editorColor(field.rawValue, NSColor($0))
							revision &+= 1
						}), supportsOpacity: false)
					}
					ForEach(ThemeSyntaxColor.allCases, id: \.rawValue) { field in
						ColorPicker(field.title, selection: Binding(get: {
							Color(nsColor: NSColor(rgb: theme.syntaxPalette.serialized[field.rawValue]))
						}, set: {
							actions.syntaxColor(field.rawValue, NSColor($0))
							revision &+= 1
						}), supportsOpacity: false)
					}
				}
			}
		}
		.formStyle(.grouped)
		.modifier(PreferencesUpdates(revision: $revision))
		.alert("Rename Theme", isPresented: $renaming) {
			TextField("Name", text: $customName)
			Button("Rename") { actions.renameTheme(customName) }
				.disabled(customName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
			Button("Cancel", role: .cancel) {}
		}
		.task(id: revision) { reloadThemes() }
	}

	private func reloadThemes()
	{
		let installed = ConcreteEditorTheme.installedThemes()
		let items = (installed.native + installed.user).compactMap(CodeThemeThumbnailItem.init)
		lightThemes = sortThemes(items.filter(\.isLight), featured: Self.featuredLightOrder)
		darkThemes = sortThemes(items.filter { !$0.isLight }, featured: Self.featuredDarkOrder)
	}

	private func sortThemes(_ items: [CodeThemeThumbnailItem], featured: [String]) -> [CodeThemeThumbnailItem]
	{
		items.sorted { lhs, rhs in
			let leftIndex = featured.firstIndex(of: lhs.name) ?? Int.max
			let rightIndex = featured.firstIndex(of: rhs.name) ?? Int.max
			if leftIndex != rightIndex { return leftIndex < rightIndex }
			return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
		}
	}
}

private enum ThemeEditorColor: Int, CaseIterable
{
	case text = 1, background, lineNumbers, gutter
	var title: String {
		switch self {
		case .text: return "Text"
		case .background: return "Background"
		case .lineNumbers: return "Line numbers"
		case .gutter: return "Gutter background"
		}
	}
	func color(in theme: EditorTheme) -> NSColor {
		switch self {
		case .text: return theme.editorForeground
		case .background: return theme.editorBackground
		case .lineNumbers: return theme.lineNumbersForeground
		case .gutter: return theme.lineNumbersBackground
		}
	}
}

private enum ThemeSyntaxColor: Int, CaseIterable
{
	case keywords, strings, comments, numbers, functions, types
	var title: String {
		switch self {
		case .keywords: return "Keywords"
		case .strings: return "Strings"
		case .comments: return "Comments"
		case .numbers: return "Numbers"
		case .functions: return "Functions"
		case .types: return "Types"
		}
	}
}

@available(macOS 13.0, *)
struct AboutSettingsView: View
{
	let openRepository: () -> Void
	let openAcknowledgements: () -> Void

	@State private var copiedVersion = false
	@State private var isHoveringBadge = false
	@Environment(\.accessibilityReduceMotion) private var reduceMotion

	private var versionString: String
	{
		Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
	}

	private var buildString: String
	{
		Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
	}

	private var fullVersionBadge: String
	{
		"Version \(versionString) (Build \(buildString))"
	}

	var body: some View
	{
		Form {
			Section {
				VStack(spacing: 12) {
					Image(nsImage: NSApp.applicationIconImage)
						.resizable()
						.interpolation(.high)
						.frame(width: 84, height: 84)
						.shadow(color: .black.opacity(0.18), radius: 8, y: 4)
						.accessibilityHidden(true)

					VStack(spacing: 4) {
						Text("NeoNoto")
							.font(.system(size: 24, weight: .bold))
						Text("A fast, native plain-text editor for macOS. Based on Noto.")
							.font(.subheadline)
							.foregroundStyle(.secondary)
							.multilineTextAlignment(.center)
					}

					Button(action: copyVersionInfo) {
						HStack(spacing: 6) {
							Text(copiedVersion ? "Copied Version Info" : fullVersionBadge)
								.font(.caption.monospacedDigit())
								.contentTransition(.opacity)
							Image(systemName: copiedVersion ? "checkmark" : "doc.on.doc")
								.font(.caption2)
								.contentTransition(.opacity)
						}
						.foregroundStyle(copiedVersion ? Color.accentColor : (isHoveringBadge ? .primary : .secondary))
						.padding(.horizontal, 12)
						.padding(.vertical, 5)
						.modifier(LiquidGlassCapsulePillStyle(isHighlighted: copiedVersion, isHovered: isHoveringBadge))
					}
					.buttonStyle(.plain)
					.onHover { hovering in
						withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.12)) {
							isHoveringBadge = hovering
						}
					}
					.animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.8), value: copiedVersion)
					.help("Copy version and macOS details")
				}
				.frame(maxWidth: .infinity)
				.padding(.vertical, 12)
			}

			Section("Details") {
				LabeledContent("Maintainer", value: "Yogi Dewansyah")
				LabeledContent("License", value: "GNU GPL v3 or later")
			}

			Section("Resources") {
				AboutLinkRow(
					title: "GitHub Repository",
					subtitle: "github.com/yodeput/NeoNoto",
					symbol: "chevron.left.forwardslash.chevron.right",
					trailingSymbol: "arrow.up.right",
					action: openRepository
				)
				AboutLinkRow(
					title: "Acknowledgements",
					subtitle: "Open-source libraries and credits",
					symbol: "doc.text",
					trailingSymbol: "chevron.right",
					action: openAcknowledgements
				)
			}
		}
		.formStyle(.grouped)
	}

	private func copyVersionInfo()
	{
		let osVersion = ProcessInfo.processInfo.operatingSystemVersionString
		let info = "NeoNoto \(versionString) (Build \(buildString)) · macOS \(osVersion)"
		NSPasteboard.general.clearContents()
		NSPasteboard.general.setString(info, forType: .string)
		withAnimation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.8)) {
			copiedVersion = true
		}
		DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
			withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.16)) {
				copiedVersion = false
			}
		}
	}
}

@available(macOS 13.0, *)
private struct AboutLinkRow: View
{
	let title: String
	let subtitle: String
	let symbol: String
	let trailingSymbol: String
	let action: () -> Void
	@State private var isHovered = false
	@Environment(\.accessibilityReduceMotion) private var reduceMotion

	var body: some View
	{
		Button(action: action) {
			HStack(spacing: 12) {
				Image(systemName: symbol)
					.font(.system(size: 14, weight: .medium))
					.foregroundStyle(Color.accentColor)
					.frame(width: 24, height: 24)
					.background(Color.accentColor.opacity(isHovered ? 0.18 : 0.12), in: RoundedRectangle(cornerRadius: 6, style: .continuous))

				VStack(alignment: .leading, spacing: 1) {
					Text(title)
						.foregroundStyle(.primary)
					Text(subtitle)
						.font(.caption)
						.foregroundStyle(.secondary)
				}

				Spacer()

				Image(systemName: trailingSymbol)
					.font(.system(size: 11, weight: .semibold))
					.foregroundStyle(isHovered ? .secondary : .tertiary)
					.offset(x: isHovered && !reduceMotion ? 2 : 0)
			}
			.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
		.onHover { hovering in
			withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.14)) {
				isHovered = hovering
			}
		}
	}
}

struct KeyboardShortcutEntry: Identifiable, Hashable
{
	let id: String
	let title: String
	let keys: [String]

	init(_ title: String, keys: [String])
	{
		self.id = title
		self.title = title
		self.keys = keys
	}

	var searchableKeys: String { keys.joined(separator: " ") }
}

struct KeyboardShortcutCategory: Identifiable
{
	let id: String
	let title: String
	let items: [KeyboardShortcutEntry]

	static let all: [KeyboardShortcutCategory] = [
		KeyboardShortcutCategory(id: "documents", title: "Documents", items: [
			.init("New Document", keys: ["⌘", "N"]),
			.init("Open…", keys: ["⌘", "O"]),
			.init("Reopen with Encoding…", keys: ["⌥", "⌘", "O"]),
			.init("Close Document", keys: ["⌘", "W"]),
			.init("Save", keys: ["⌘", "S"]),
			.init("Save As…", keys: ["⇧", "⌘", "S"]),
			.init("Save with Encoding…", keys: ["⌥", "⌘", "S"]),
			.init("Revert to Saved", keys: ["⌘", "R"]),
			.init("Page Setup…", keys: ["⌥", "⇧", "⌘", "P"]),
			.init("Print…", keys: ["⌥", "⌘", "P"])
		]),
		KeyboardShortcutCategory(id: "editing", title: "Editing", items: [
			.init("Undo", keys: ["⌘", "Z"]),
			.init("Redo", keys: ["⇧", "⌘", "Z"]),
			.init("Increase Indentation", keys: ["⌘", "]"]),
			.init("Decrease Indentation", keys: ["⌘", "["]),
			.init("Move Line Up", keys: ["⌥", "↑"]),
			.init("Move Line Down", keys: ["⌥", "↓"]),
			.init("Duplicate Line", keys: ["⇧", "⌘", "D"]),
			.init("Toggle Comment", keys: ["⌘", "/"]),
			.init("Capitalize", keys: ["⌃", "⌥", "⌘", "C"]),
			.init("Show Spelling & Grammar", keys: ["⌘", ":"]),
			.init("Check Document Now", keys: ["⌘", ";"])
		]),
		KeyboardShortcutCategory(id: "markdown", title: "Markdown", items: [
			.init("Toggle Markdown Preview", keys: ["⌃", "⌘", "P"]),
			.init("Bold", keys: ["⌘", "B"]),
			.init("Italic", keys: ["⌘", "I"]),
			.init("Strikethrough", keys: ["⇧", "⌘", "X"]),
			.init("Inline Code", keys: ["⌘", "E"]),
			.init("Insert Link", keys: ["⌘", "K"]),
			.init("Insert Image", keys: ["⇧", "⌘", "K"])
		]),
		KeyboardShortcutCategory(id: "find", title: "Find & Navigation", items: [
			.init("Command Palette…", keys: ["⇧", "⌘", "P"]),
			.init("Quick Open…", keys: ["⌘", "P"]),
			.init("Find…", keys: ["⌘", "F"]),
			.init("Find and Replace…", keys: ["⌥", "⌘", "F"]),
			.init("Find in Open Files…", keys: ["⇧", "⌘", "F"]),
			.init("Find Next", keys: ["⌘", "G"]),
			.init("Find Previous", keys: ["⇧", "⌘", "G"]),
			.init("Use Selection for Find", keys: ["⌘", "E"]),
			.init("Jump to Selection", keys: ["⌘", "J"]),
			.init("Go to Line…", keys: ["⌘", "L"])
		]),
		KeyboardShortcutCategory(id: "view", title: "View", items: [
			.init("Toggle Left Sidebar", keys: ["⌃", "⌘", "S"]),
			.init("Toggle Right Sidebar", keys: ["⌥", "⌘", "I"]),
			.init("Toggle Toolbar", keys: ["⌥", "⌘", "T"]),
			.init("Toggle Line Numbers", keys: ["⌥", "⌘", "L"]),
			.init("Toggle Invisible Characters", keys: ["⇧", "⌘", "I"]),
			.init("Toggle Minimap", keys: ["⌃", "⇧", "⌘", "M"]),
			.init("Toggle Word Wrap", keys: ["⌃", "⌘", "W"]),
			.init("Toggle Markdown Preview", keys: ["⌃", "⌘", "P"]),
			.init("Info Bar: Hidden", keys: ["⌃", "⇧", "1"]),
			.init("Info Bar: Floating HUD", keys: ["⌃", "⇧", "2"]),
			.init("Info Bar: Status Bar", keys: ["⌃", "⇧", "3"]),
			.init("Increase Font Size", keys: ["⌘", "+"]),
			.init("Decrease Font Size", keys: ["⌘", "-"]),
			.init("Reset Font Size", keys: ["⌘", "0"]),
			.init("Toggle Full Screen", keys: ["⌃", "⌘", "F"])
		]),
		KeyboardShortcutCategory(id: "app", title: "Application", items: [
			.init("Settings…", keys: ["⌘", ","]),
			.init("Minimize Window", keys: ["⌘", "M"]),
			.init("Hide NeoNoto", keys: ["⌘", "H"]),
			.init("Hide Others", keys: ["⌥", "⌘", "H"]),
			.init("Quit NeoNoto", keys: ["⌘", "Q"])
		])
	]

	static func filtered(by query: String) -> [KeyboardShortcutCategory]
	{
		let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !trimmed.isEmpty else { return all }
		return all.compactMap { category in
			let matched = category.items.filter {
				$0.title.localizedCaseInsensitiveContains(trimmed)
					|| $0.searchableKeys.localizedCaseInsensitiveContains(trimmed)
					|| category.title.localizedCaseInsensitiveContains(trimmed)
			}
			return matched.isEmpty ? nil : KeyboardShortcutCategory(id: category.id, title: category.title, items: matched)
		}
	}
}

@available(macOS 13.0, *)
struct ShortcutsSettingsView: View
{
	let openSystemKeyboardSettings: () -> Void
	@State private var searchText = ""
	@Environment(\.accessibilityReduceMotion) private var reduceMotion

	private var categories: [KeyboardShortcutCategory]
	{
		KeyboardShortcutCategory.filtered(by: searchText)
	}

	var body: some View
	{
		VStack(spacing: 0) {
			HStack(spacing: 8) {
				Image(systemName: "magnifyingglass")
					.foregroundStyle(.secondary)
				TextField("Filter shortcuts…", text: $searchText)
					.textFieldStyle(.plain)
				if !searchText.isEmpty {
					Button {
						withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.14)) {
							searchText = ""
						}
					} label: {
						Image(systemName: "xmark.circle.fill")
							.foregroundStyle(.secondary)
					}
					.buttonStyle(.plain)
					.transition(.opacity.combined(with: .scale(scale: 0.85)))
					.accessibilityLabel("Clear filter")
				}
			}
			.animation(reduceMotion ? nil : .easeInOut(duration: 0.14), value: searchText.isEmpty)
			.modifier(LiquidGlassSearchInputStyle())
			.padding(.horizontal, 20)
			.padding(.top, 14)
			.padding(.bottom, 6)

			Form {
				if categories.isEmpty {
					Section {
						Text("No matching shortcuts.")
							.foregroundStyle(.secondary)
							.frame(maxWidth: .infinity, alignment: .center)
							.padding(.vertical, 12)
					}
				} else {
					ForEach(categories) { category in
						Section(category.title) {
							ForEach(category.items) { entry in
								HStack {
									Text(entry.title)
									Spacer(minLength: 16)
									HStack(spacing: 4) {
										ForEach(Array(entry.keys.enumerated()), id: \.offset) { _, key in
											ShortcutKeycap(label: key)
										}
									}
								}
							}
						}
					}
				}

				Section {
					HStack {
						VStack(alignment: .leading, spacing: 2) {
							Text("Customize menu shortcuts")
							Text("Override any NeoNoto menu shortcut in macOS System Settings → Keyboard → App Shortcuts.")
								.font(.caption)
								.foregroundStyle(.secondary)
						}
						Spacer(minLength: 12)
						Button("Keyboard Settings…", action: openSystemKeyboardSettings)
					}
				}
			}
			.formStyle(.grouped)
		}
	}
}

@available(macOS 13.0, *)
struct ShortcutKeycap: View
{
	let label: String

	var body: some View
	{
		Text(label)
			.font(.system(size: 11.5, weight: .medium, design: .rounded))
			.foregroundStyle(.secondary)
			.frame(minWidth: 22, minHeight: 20)
			.padding(.horizontal, 4)
			.background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
			.overlay {
				RoundedRectangle(cornerRadius: 5, style: .continuous)
					.strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
			}
	}
}

@available(macOS 13.0, *)
struct LiquidGlassSearchInputStyle: ViewModifier
{
	func body(content: Content) -> some View
	{
		if #available(macOS 26.0, *) {
			content
				.padding(.horizontal, 12)
				.padding(.vertical, 7)
				.glassEffect(.regular, in: .capsule)
		} else {
			content
				.padding(.horizontal, 10)
				.padding(.vertical, 7)
				.background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
				.overlay {
					RoundedRectangle(cornerRadius: 8, style: .continuous)
						.strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
				}
		}
	}
}

@available(macOS 13.0, *)
private struct LiquidGlassCapsulePillStyle: ViewModifier
{
	let isHighlighted: Bool
	let isHovered: Bool

	func body(content: Content) -> some View
	{
		if #available(macOS 26.0, *) {
			content
				.glassEffect(.regular.interactive(), in: .capsule)
		} else {
			content
				.background(
					(isHighlighted ? Color.accentColor.opacity(0.14) : Color.primary.opacity(isHovered ? 0.10 : 0.06)),
					in: Capsule()
				)
		}
	}
}

// MARK: - Built-in Native Help Window

struct HelpTopicItem: Identifiable, Hashable
{
	struct Tip: Identifiable, Hashable
	{
		let id: String
		let heading: String
		let detail: String
		let keys: [String]

		init(_ heading: String, detail: String, keys: [String] = [])
		{
			self.id = heading
			self.heading = heading
			self.detail = detail
			self.keys = keys
		}
	}

	let id: String
	let title: String
	let subtitle: String
	let symbol: String
	let tips: [Tip]

	static let all: [HelpTopicItem] = [
		HelpTopicItem(
			id: "overview",
			title: "Overview",
			subtitle: "Fast, native plain-text and code editing for macOS.",
			symbol: "sparkles",
			tips: [
				.init("Drafts & Documents", detail: "Start typing immediately in a local draft or open any plain-text or code file. Drafts are automatically recovered between launches."),
				.init("Menu Bar Companion", detail: "Keep NeoNoto in the menu bar to quickly create documents, switch drafts, or reopen recent files even when the main window is closed."),
				.init("Command Palette", detail: "Jump to any command, file, symbol, or line number without leaving the keyboard.", keys: ["⇧", "⌘", "P"])
			]
		),
		HelpTopicItem(
			id: "documents",
			title: "Documents & Drafts",
			subtitle: "Manage files, encodings, and local drafts.",
			symbol: "doc.text",
			tips: [
				.init("New & Open", detail: "Create a new document or open existing files from Finder, drag-and-drop, or the sidebar.", keys: ["⌘", "N"]),
				.init("Quick Open", detail: "Fuzzy-search open documents and recent files, or prefix with @ for symbols and : for line numbers.", keys: ["⌘", "P"]),
				.init("Text Encodings", detail: "Reopen a file with a different encoding (⌥⌘O) or save a copy with a chosen encoding (⌥⌘S).", keys: ["⌥", "⌘", "O"]),
				.init("Save & Revert", detail: "Save changes with ⌘S, Save As with ⇧⌘S, or revert to the last saved version with ⌘R.", keys: ["⌘", "S"])
			]
		),
		HelpTopicItem(
			id: "editing",
			title: "Editing & Lines",
			subtitle: "Syntax highlighting, indentation, and line operations.",
			symbol: "text.alignleft",
			tips: [
				.init("Syntax Highlighting", detail: "NeoNoto automatically detects the language from the file extension. Change it anytime via View → Document Language… or the info bar."),
				.init("Move & Duplicate Lines", detail: "Reorder lines with ⌥↑ / ⌥↓ or duplicate the current line or selection with ⇧⌘D.", keys: ["⌥", "↑"]),
				.init("Toggle Comment", detail: "Comment or uncomment the current line or selection using the active language's comment syntax.", keys: ["⌘", "/"]),
				.init("Indentation", detail: "Indent or outdent selected lines with ⌘] and ⌘[, and configure spaces vs. tabs in Settings → Editor.", keys: ["⌘", "]"]),
				.init("Line Utilities", detail: "Sort lines, remove duplicate lines, or trim trailing whitespace from Edit → Lines or the Command Palette.")
			]
		),
		HelpTopicItem(
			id: "find",
			title: "Find & Navigation",
			subtitle: "Search within a file or across all open files.",
			symbol: "magnifyingglass",
			tips: [
				.init("Find in Document", detail: "Open Find in the right inspector with match highlighting, case sensitivity, whole-word, and regular expression options.", keys: ["⌘", "F"]),
				.init("Find & Replace", detail: "Reveal the Replace field to replace individual matches or all occurrences at once.", keys: ["⌥", "⌘", "F"]),
				.init("Find in Open Files", detail: "Search across every currently open document and jump straight to any match.", keys: ["⇧", "⌘", "F"]),
				.init("Go to Line", detail: "Jump directly to a specific line number via ⌘L or by typing :line in Quick Open.", keys: ["⌘", "L"])
			]
		),
		HelpTopicItem(
			id: "panels",
			title: "Panels, Minimap & View",
			subtitle: "Customize your workspace layout and visual guides.",
			symbol: "sidebar.left",
			tips: [
				.init("Left Sidebar", detail: "Toggle the files and drafts navigator on the left.", keys: ["⌃", "⌘", "S"]),
				.init("Right Inspector", detail: "Toggle the right inspector for Find & Replace and Document Outline.", keys: ["⌥", "⌘", "I"]),
				.init("Minimap", detail: "Show or hide the code overview minimap on the trailing edge of the editor.", keys: ["⌃", "⇧", "⌘", "M"]),
				.init("Line Numbers & Invisibles", detail: "Toggle line numbers (⌥⌘L), invisible characters (⇧⌘I), and word wrap (⌃⌘W).", keys: ["⌥", "⌘", "L"]),
				.init("Info Bar Modes", detail: "Switch between Hidden (⌃⇧1), Floating HUD (⌃⇧2), and Status Bar (⌃⇧3).", keys: ["⌃", "⇧", "2"])
			]
		),
		HelpTopicItem(
			id: "themes",
			title: "Themes & Appearance",
			subtitle: "Match macOS appearance or customize code themes.",
			symbol: "circle.lefthalf.filled",
			tips: [
				.init("Auto, Light & Dark", detail: "Follow macOS system appearance automatically or pick dedicated Light and Dark code themes in Settings → Appearance."),
				.init("Custom Themes", detail: "Expand Customize & Import Themes to edit editor and syntax colors, or import and export custom themes."),
				.init("Font Size", detail: "Zoom text quickly with ⌘+, ⌘-, and reset to default with ⌘0.", keys: ["⌘", "+"])
			]
		)
	]
}

@available(macOS 13.0, *)
struct NeoNotoHelpView: View
{
	let openShortcuts: () -> Void
	let openRepository: () -> Void

	@State private var selectedTopicID: String = HelpTopicItem.all[0].id
	@State private var searchText = ""

	private var filteredTopics: [HelpTopicItem]
	{
		let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !query.isEmpty else { return HelpTopicItem.all }
		return HelpTopicItem.all.filter { topic in
			topic.title.localizedCaseInsensitiveContains(query)
				|| topic.subtitle.localizedCaseInsensitiveContains(query)
				|| topic.tips.contains {
					$0.heading.localizedCaseInsensitiveContains(query)
						|| $0.detail.localizedCaseInsensitiveContains(query)
				}
		}
	}

	private var activeTopic: HelpTopicItem
	{
		filteredTopics.first(where: { $0.id == selectedTopicID })
			?? filteredTopics.first
			?? HelpTopicItem.all[0]
	}

	var body: some View
	{
		NavigationSplitView {
			VStack(spacing: 8) {
				HStack(spacing: 8) {
					Image(systemName: "magnifyingglass")
						.foregroundStyle(.secondary)
					TextField("Search help…", text: $searchText)
						.textFieldStyle(.plain)
					if !searchText.isEmpty {
						Button { searchText = "" } label: {
							Image(systemName: "xmark.circle.fill")
								.foregroundStyle(.secondary)
						}
						.buttonStyle(.plain)
					}
				}
				.modifier(LiquidGlassSearchInputStyle())
				.padding(.horizontal, 12)
				.padding(.top, 8)

				List(filteredTopics, selection: $selectedTopicID) { topic in
					Label(topic.title, systemImage: topic.symbol)
						.tag(topic.id)
				}
				.listStyle(.sidebar)
			}
			.navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 240)
		} detail: {
			Form {
				Section {
					HStack(spacing: 12) {
						Image(systemName: activeTopic.symbol)
							.font(.system(size: 20, weight: .semibold))
							.foregroundStyle(Color.accentColor)
							.frame(width: 36, height: 36)
							.background(Color.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
						VStack(alignment: .leading, spacing: 2) {
							Text(activeTopic.title)
								.font(.title3.weight(.semibold))
							Text(activeTopic.subtitle)
								.font(.subheadline)
								.foregroundStyle(.secondary)
						}
					}
					.padding(.vertical, 4)
				}

				Section {
					ForEach(activeTopic.tips) { tip in
						HStack(alignment: .top, spacing: 12) {
							VStack(alignment: .leading, spacing: 3) {
								Text(tip.heading)
									.font(.body.weight(.medium))
								Text(tip.detail)
									.font(.callout)
									.foregroundStyle(.secondary)
									.fixedSize(horizontal: false, vertical: true)
							}
							Spacer(minLength: 8)
							if !tip.keys.isEmpty {
								HStack(spacing: 4) {
									ForEach(Array(tip.keys.enumerated()), id: \.offset) { _, key in
										ShortcutKeycap(label: key)
									}
								}
							}
						}
						.padding(.vertical, 2)
					}
				}

				Section {
					HStack(spacing: 10) {
						Button("Keyboard Shortcuts…", action: openShortcuts)
						Button("GitHub Repository", action: openRepository)
					}
				}
			}
			.formStyle(.grouped)
		}
	}
}

@MainActor
final class HelpWindowController: NSWindowController
{
	init(openShortcuts: @escaping () -> Void, openRepository: @escaping () -> Void)
	{
		let window = NSWindow(
			contentRect: NSRect(x: 0, y: 0, width: 740, height: 520),
			styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
			backing: .buffered,
			defer: false
		)
		super.init(window: window)
		window.title = "NeoNoto Help"
		window.minSize = NSSize(width: 620, height: 440)
		window.isReleasedWhenClosed = false
		window.toolbarStyle = .unified
		window.titlebarAppearsTransparent = true
		if #available(macOS 13.0, *) {
			let hosting = NSHostingController(rootView: NeoNotoHelpView(
				openShortcuts: openShortcuts,
				openRepository: openRepository
			))
			hosting.sizingOptions = []
			window.contentViewController = hosting
		}
		window.center()
	}

	required init?(coder: NSCoder) { nil }

	func showHelpWindow()
	{
		guard let window else { return }
		let shouldAnimate = !window.isVisible
			&& !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
			&& ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
		if shouldAnimate {
			window.alphaValue = 0
			showWindow(nil)
			window.makeKeyAndOrderFront(nil)
			NSApp.activate(ignoringOtherApps: true)
			NSAnimationContext.runAnimationGroup { context in
				context.duration = 0.16
				context.timingFunction = CAMediaTimingFunction(name: .easeOut)
				window.animator().alphaValue = 1
			}
		} else {
			window.alphaValue = 1
			showWindow(nil)
			window.makeKeyAndOrderFront(nil)
			NSApp.activate(ignoringOtherApps: true)
		}
	}
}
