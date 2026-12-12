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

	var body: some View
	{
		let _ = revision
		let settings = SettingsBindings(preferences: .instance, changed: { revision &+= 1 })
		Form {
			StartupSettingsSection(settings: settings, loginStatus: loginStatus, setLogin: setLogin)
			WindowSettingsSection(settings: settings)
		}
		.formStyle(.grouped)
		.modifier(PreferencesUpdates(revision: $revision))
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
		Section("Starting Points") {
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

struct ThemeOption: Identifiable
{
	let id: String
	let title: String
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
	let chooseFont: () -> Void
}

enum AppearanceSettingsTab: String, CaseIterable
{
	case theme = "Theme", fonts = "Fonts", editor = "Editor"
}

@available(macOS 13.0, *)
struct AppearanceSettingsView: View
{
	let preview: NSScrollView
	let actions: AppearanceSettingsActions
	@State private var revision = 0
	@State private var themes: [ThemeOption]
	@State private var language = EditorLanguage.swift
	@State private var tab = AppearanceSettingsTab.theme

	init(preview: NSScrollView, actions: AppearanceSettingsActions, themes: [ThemeOption])
	{
		self.preview = preview
		self.actions = actions
		_themes = State(initialValue: themes)
	}

	var body: some View
	{
		let _ = revision
		let settings = SettingsBindings(preferences: .instance, changed: { revision &+= 1 })
		let theme = settings.preferences.editorTheme
		VStack(spacing: 0) {
			AppearancePreviewHeader(preview: preview, theme: theme, font: settings.preferences.editorFont,
				language: $language, selection: Binding(get: {
					if settings.preferences.followsSystemAppearance { return 0 }
					return (theme.editorBackground.usingColorSpace(.sRGB)?.brightnessComponent ?? 0) > 0.6 ? 1 : 2
				}, set: { mode in
					settings.preferences.followsSystemAppearance = mode == 0
					if mode != 0 {
						actions.selectTheme(mode == 1 ? settings.preferences.lightThemeName : settings.preferences.darkThemeName)
					}
					revision &+= 1
				}))
			Divider()
			Picker("Configuration", selection: $tab) {
				ForEach(AppearanceSettingsTab.allCases, id: \.rawValue) { tab in Text(tab.rawValue).tag(tab) }
			}
			.pickerStyle(.segmented)
			.labelsHidden()
			.frame(width: 230)
			.padding(.top, 14)
			.padding(.bottom, 4)
			.accessibilityIdentifier("appearanceTabs")
			Form {
				switch tab {
				case .theme:
					ThemeSettingsSection(settings: settings, themes: themes, actions: actions)
					ThemeTintSettingsSection(theme: theme, actions: actions, changed: { revision &+= 1 })
					AutomaticThemeSettingsSection(settings: settings, themes: themes)
					ThemeColorSettingsSection(theme: theme, actions: actions, changed: { revision &+= 1 })
				case .fonts:
					EditorTextSettingsSection(settings: settings, chooseFont: actions.chooseFont)
				case .editor:
					EditorIndentationSettingsSection(settings: settings)
					EditorDisplaySettingsSection(settings: settings)
					EditorWritingSettingsSection(settings: settings)
				}
			}
			.formStyle(.grouped)
		}
		.modifier(PreferencesUpdates(revision: $revision))
		.task(id: revision) { reloadThemes() }
	}

	private func reloadThemes()
	{
		let installed = ConcreteEditorTheme.installedThemes()
		themes = (installed.native + installed.user).compactMap { theme in
			theme.preferenceName.map { ThemeOption(id: $0, title: theme.name) }
		}
	}
}

@available(macOS 13.0, *)
private struct ThemeSettingsSection: View
{
	let settings: SettingsBindings
	let themes: [ThemeOption]
	let actions: AppearanceSettingsActions
	@State private var renaming = false
	@State private var name = ""

	var body: some View
	{
		Section("Theme") {
			Picker("Theme", selection: Binding(get: { settings.preferences.editorThemeName }, set: {
				actions.selectTheme($0)
				settings.changed()
			})) {
				ForEach(themes) { theme in Text(theme.title).tag(theme.id) }
			}
			LabeledContent("Name", value: settings.preferences.editorTheme.name)
			HStack {
				Button("Import…", action: actions.importTheme)
				if settings.preferences.editorTheme is UserEditorTheme {
					Button("Rename…") { name = settings.preferences.editorTheme.name; renaming = true }
					Button("Export…", action: actions.exportTheme)
					Button("Delete", role: .destructive, action: actions.deleteTheme)
				}
			}
		}
		.alert("Rename Theme", isPresented: $renaming) {
			TextField("Name", text: $name)
			Button("Rename") { actions.renameTheme(name) }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
			Button("Cancel", role: .cancel) {}
		}
	}
}

@available(macOS 13.0, *)
private struct AutomaticThemeSettingsSection: View
{
	let settings: SettingsBindings
	let themes: [ThemeOption]

	var body: some View
	{
		Section("Automatic Appearance") {
			Picker("Light theme", selection: settings.string(\.lightThemeName)) {
				ForEach(themes) { theme in Text(theme.title).tag(theme.id) }
			}
			Picker("Dark theme", selection: settings.string(\.darkThemeName)) {
				ForEach(themes) { theme in Text(theme.title).tag(theme.id) }
			}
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
private struct ThemeColorSettingsSection: View
{
	let theme: EditorTheme
	let actions: AppearanceSettingsActions
	let changed: () -> Void

	var body: some View
	{
		Section("Editor Colors") {
			ForEach(ThemeEditorColor.allCases, id: \.rawValue) { field in
				ColorPicker(field.title, selection: Binding(get: { Color(nsColor: field.color(in: theme)) }, set: {
					actions.editorColor(field.rawValue, NSColor($0))
					changed()
				}), supportsOpacity: false)
			}
		}
		Section("Syntax Colors") {
			ForEach(ThemeSyntaxColor.allCases, id: \.rawValue) { field in
				ColorPicker(field.title, selection: Binding(get: {
					Color(nsColor: NSColor(rgb: theme.syntaxPalette.serialized[field.rawValue]))
				}, set: {
					actions.syntaxColor(field.rawValue, NSColor($0))
					changed()
				}), supportsOpacity: false)
			}
		}
	}
}

@available(macOS 13.0, *)
struct SettingsEditorPreview: NSViewRepresentable
{
	let scrollView: NSScrollView
	let language: EditorLanguage
	let theme: EditorTheme
	let font: NSFont

	func makeNSView(context: Context) -> NSScrollView
	{
		scrollView.removeFromSuperview()
		scrollView.translatesAutoresizingMaskIntoConstraints = true
		return scrollView
	}

	func updateNSView(_ nsView: NSScrollView, context: Context)
	{
		guard let editor = nsView.documentView as? EditorView else { return }
		if editor.syntaxLanguage != language || editor.string.isEmpty {
			editor.syntaxLanguage = language
			editor.string = language.sample
		}
		editor.font = font
		editor.setColorsFromTheme(theme: theme)
	}
}
