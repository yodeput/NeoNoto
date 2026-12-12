//
// Pinned live appearance preview. Distributed under GPLv3.
//
import AppKit
import SwiftUI

@available(macOS 13.0, *)
struct AppearancePreviewHeader: View
{
	let preview: NSScrollView
	let theme: EditorTheme
	let font: NSFont
	@Binding var language: EditorLanguage
	@Binding var selection: Int

	var body: some View
	{
		VStack(spacing: 14) {
			AppearanceModeCard(selection: $selection)
				.frame(maxWidth: 520)
			HStack {
				Text("Preview language")
				Spacer()
				Picker("Preview language", selection: $language) {
					ForEach(EditorLanguage.allCases, id: \.rawValue) { language in
						Text(language.rawValue).tag(language)
					}
				}
				.pickerStyle(.menu)
				.labelsHidden()
			}
			.frame(maxWidth: 520)
			SettingsEditorPreview(scrollView: preview, language: language, theme: theme, font: font)
				.frame(maxWidth: .infinity)
				.frame(height: 215)
				.clipShape(RoundedRectangle(cornerRadius: 10))
				.overlay {
					RoundedRectangle(cornerRadius: 10).strokeBorder(.separator, lineWidth: 1)
				}
		}
		.padding(.horizontal, 24)
		.padding(.vertical, 16)
		.accessibilityIdentifier("appearancePreviewHeader")
	}
}

@available(macOS 13.0, *)
private struct AppearanceModeCard: View
{
	@Binding var selection: Int

	var body: some View
	{
		HStack {
			Text("Appearance")
			Spacer(minLength: 20)
			HStack(spacing: 10) {
				ForEach(AppearanceMode.allCases, id: \.rawValue) { mode in
					AppearanceThumbnail(mode: mode, selected: selection == mode.rawValue) {
						selection = mode.rawValue
					}
				}
			}
		}
		.padding(.horizontal, 14)
		.padding(.vertical, 10)
		.background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
	}
}

private enum AppearanceMode: Int, CaseIterable
{
	case system, light, dark
	var title: String {
		switch self {
		case .system: return "System"
		case .light: return "Light"
		case .dark: return "Dark"
		}
	}
}

@available(macOS 13.0, *)
private struct AppearanceThumbnail: View
{
	let mode: AppearanceMode
	let selected: Bool
	let action: () -> Void

	var body: some View
	{
		Button(action: action) {
			VStack(spacing: 5) {
				HStack(spacing: 0) {
					if mode != .dark { MiniatureEditor(dark: false) }
					if mode != .light { MiniatureEditor(dark: true) }
				}
				.frame(width: 62, height: 40)
				.clipShape(RoundedRectangle(cornerRadius: 6))
				.padding(3)
				.overlay {
					RoundedRectangle(cornerRadius: 9)
						.strokeBorder(selected ? Color.accentColor : Color.secondary.opacity(0.3), lineWidth: selected ? 2 : 1)
				}
				Text(mode.title)
					.font(.caption)
					.foregroundStyle(selected ? .primary : .secondary)
			}
		}
		.buttonStyle(.plain)
		.accessibilityLabel("\(mode.title) appearance")
		.accessibilityAddTraits(selected ? [.isSelected] : [])
	}
}

@available(macOS 13.0, *)
private struct MiniatureEditor: View
{
	let dark: Bool

	var body: some View
	{
		VStack(alignment: .leading, spacing: 4) {
			HStack(spacing: 2) {
				Circle().fill(.red)
				Circle().fill(.yellow)
				Circle().fill(.green)
			}
			.frame(width: 18, height: 4)
			HStack(alignment: .top, spacing: 4) {
				RoundedRectangle(cornerRadius: 1).fill(dark ? Color.white.opacity(0.12) : Color.black.opacity(0.08))
					.frame(width: 7)
				VStack(alignment: .leading, spacing: 3) {
					Capsule().fill(dark ? Color.pink : Color.purple).frame(height: 2)
					Capsule().fill(dark ? Color.cyan : Color.blue).frame(height: 2)
					Capsule().fill(dark ? Color.white.opacity(0.6) : Color.black.opacity(0.4)).frame(height: 2)
				}
			}
		}
		.padding(5)
		.frame(maxWidth: .infinity, maxHeight: .infinity)
		.background(dark ? Color(white: 0.14) : Color(white: 0.94))
		.accessibilityHidden(true)
	}
}
