//
// Visual appearance and code theme selectors. Distributed under GPLv3.
//
import AppKit
import SwiftUI

struct CodeThemeThumbnailItem: Identifiable
{
	let id: String
	let name: String
	let shortTitle: String
	let isLight: Bool
	let background: Color
	let foreground: Color
	let keyword: Color
	let string: Color
	let function: Color
	let type: Color
	let comment: Color

	init?(theme: EditorTheme)
	{
		guard let id = theme.preferenceName else { return nil }
		self.id = id
		self.name = theme.name
		if theme.name == "Light" || theme.name == "Dark" {
			self.shortTitle = "Default"
		} else if theme.name == "Light Owl" || theme.name == "Night Owl" {
			self.shortTitle = "Owl"
		} else {
			self.shortTitle = theme.name
				.replacingOccurrences(of: " Light", with: "")
				.replacingOccurrences(of: " Dark", with: "")
				.replacingOccurrences(of: " Bright", with: "")
		}
		self.isLight = (theme.editorBackground.usingColorSpace(.sRGB)?.brightnessComponent ?? 0) > 0.55
		let palette = theme.syntaxPalette
		self.background = Color(nsColor: theme.editorBackground)
		self.foreground = Color(nsColor: theme.editorForeground)
		self.keyword = Color(nsColor: palette.keyword)
		self.string = Color(nsColor: palette.string)
		self.function = Color(nsColor: palette.function)
		self.type = Color(nsColor: palette.type)
		self.comment = Color(nsColor: palette.comment)
	}
}

enum AppearanceMode: Int, CaseIterable
{
	case auto, light, dark

	var title: String {
		switch self {
		case .auto: return "Auto"
		case .light: return "Light"
		case .dark: return "Dark"
		}
	}
}

@available(macOS 13.0, *)
struct AppearanceModeSelectorRow: View
{
	@Binding var selection: Int

	var body: some View
	{
		HStack(alignment: .center, spacing: 16) {
			Text("Appearance")
			Spacer(minLength: 16)
			HStack(spacing: 12) {
				ForEach(AppearanceMode.allCases, id: \.rawValue) { mode in
					AppearanceModeCard(mode: mode, selected: selection == mode.rawValue) {
						selection = mode.rawValue
					}
				}
			}
		}
		.padding(.vertical, 4)
		.accessibilityIdentifier("appearanceModeSelector")
	}
}

@available(macOS 13.0, *)
private struct AppearanceModeCard: View
{
	let mode: AppearanceMode
	let selected: Bool
	let action: () -> Void
	@State private var isHovered = false
	@Environment(\.accessibilityReduceMotion) private var reduceMotion

	var body: some View
	{
		Button(action: action) {
			VStack(spacing: 6) {
				HStack(spacing: 0) {
					if mode != .dark { MiniatureDesktopWindow(dark: false) }
					if mode != .light { MiniatureDesktopWindow(dark: true) }
				}
				.frame(width: 72, height: 46)
				.clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
				.overlay {
					RoundedRectangle(cornerRadius: 8, style: .continuous)
						.strokeBorder(selected ? Color.accentColor : Color.primary.opacity(isHovered ? 0.28 : 0.14),
							lineWidth: selected ? 2.5 : 1)
				}
				.scaleEffect(isHovered && !reduceMotion ? 1.03 : 1.0)
				.shadow(color: .black.opacity(isHovered ? 0.12 : 0), radius: 4, y: 2)
				Text(mode.title)
					.font(.system(size: 12, weight: selected ? .medium : .regular))
					.foregroundStyle(selected || isHovered ? .primary : .secondary)
			}
		}
		.buttonStyle(.plain)
		.onHover { hovering in
			withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) {
				isHovered = hovering
			}
		}
		.animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.78), value: selected)
		.accessibilityLabel("\(mode.title) appearance")
		.accessibilityAddTraits(selected ? [.isSelected] : [])
	}
}

@available(macOS 13.0, *)
private struct MiniatureDesktopWindow: View
{
	let dark: Bool

	var body: some View
	{
		ZStack(alignment: .bottomTrailing) {
			LinearGradient(
				colors: dark
					? [Color(red: 0.25, green: 0.20, blue: 0.48), Color(red: 0.08, green: 0.16, blue: 0.34)]
					: [Color(red: 0.86, green: 0.91, blue: 0.99), Color(red: 0.28, green: 0.56, blue: 0.96)],
				startPoint: .topLeading,
				endPoint: .bottomTrailing
			)
			VStack(alignment: .leading, spacing: 4) {
				RoundedRectangle(cornerRadius: 2.5, style: .continuous)
					.fill(dark ? Color(red: 0.16, green: 0.45, blue: 0.96) : Color(red: 0.22, green: 0.52, blue: 0.98))
					.frame(height: 8)
				Spacer(minLength: 0)
			}
			.padding(.top, 7)
			.padding(.horizontal, 6)

			RoundedRectangle(cornerRadius: 5, style: .continuous)
				.fill(dark ? Color(white: 0.14) : Color(white: 0.98))
				.overlay(alignment: .topLeading) {
					HStack(spacing: 2.5) {
						Circle().fill(Color(red: 1.0, green: 0.37, blue: 0.34))
						Circle().fill(Color(red: 1.0, green: 0.74, blue: 0.18))
						Circle().fill(Color(red: 0.16, green: 0.78, blue: 0.25))
					}
					.frame(height: 4.5)
					.padding(.top, 5)
					.padding(.leading, 5)
				}
				.overlay {
					RoundedRectangle(cornerRadius: 5, style: .continuous)
						.strokeBorder(dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08), lineWidth: 0.5)
				}
				.frame(height: 22)
				.padding(.leading, 10)
				.padding(.trailing, 4)
				.padding(.bottom, 4)
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity)
		.accessibilityHidden(true)
	}
}

@available(macOS 13.0, *)
struct CodeThemeThumbnailStrip: View
{
	let title: String
	let themes: [CodeThemeThumbnailItem]
	let selectedID: String
	let onSelect: (String) -> Void

	var body: some View
	{
		HStack(alignment: .center, spacing: 14) {
			Text(title)
				.frame(width: 48, alignment: .leading)
			ScrollView(.horizontal, showsIndicators: false) {
				HStack(spacing: 10) {
					ForEach(themes) { item in
						CodeThemeThumbnailCard(item: item, selected: item.id == selectedID) {
							onSelect(item.id)
						}
					}
				}
				.padding(.vertical, 4)
				.padding(.horizontal, 2)
			}
		}
		.accessibilityIdentifier("codeThemeStrip-\(title.lowercased())")
	}
}

@available(macOS 13.0, *)
private struct CodeThemeThumbnailCard: View
{
	let item: CodeThemeThumbnailItem
	let selected: Bool
	let action: () -> Void
	@State private var isHovered = false
	@Environment(\.accessibilityReduceMotion) private var reduceMotion

	var body: some View
	{
		Button(action: action) {
			VStack(spacing: 6) {
				ZStack(alignment: .topLeading) {
					item.background
					VStack(alignment: .leading, spacing: 4) {
						HStack(spacing: 2.5) {
							Circle().fill(Color(red: 1.0, green: 0.37, blue: 0.34))
							Circle().fill(Color(red: 1.0, green: 0.74, blue: 0.18))
							Circle().fill(Color(red: 0.16, green: 0.78, blue: 0.25))
						}
						.frame(height: 4)

						VStack(alignment: .leading, spacing: 3) {
							HStack(spacing: 3) {
								Capsule().fill(item.keyword).frame(width: 14, height: 2.5)
								Capsule().fill(item.type).frame(width: 18, height: 2.5)
							}
							HStack(spacing: 3) {
								Spacer().frame(width: 4)
								Capsule().fill(item.function).frame(width: 22, height: 2.5)
								Capsule().fill(item.string).frame(width: 14, height: 2.5)
							}
							HStack(spacing: 3) {
								Spacer().frame(width: 4)
								Capsule().fill(item.comment).frame(width: 18, height: 2.5)
								Capsule().fill(item.foreground.opacity(0.65)).frame(width: 12, height: 2.5)
							}
							HStack(spacing: 3) {
								Capsule().fill(item.keyword).frame(width: 10, height: 2.5)
								Capsule().fill(item.string).frame(width: 16, height: 2.5)
							}
						}
					}
					.padding(6)
				}
				.frame(width: 68, height: 44)
				.clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
				.overlay {
					RoundedRectangle(cornerRadius: 7, style: .continuous)
						.strokeBorder(selected ? Color.accentColor : Color.primary.opacity(isHovered ? 0.30 : 0.16),
							lineWidth: selected ? 2.5 : 1)
				}
				.scaleEffect(isHovered && !reduceMotion ? 1.03 : 1.0)
				.shadow(color: .black.opacity(isHovered ? 0.12 : 0), radius: 4, y: 2)

				Text(item.shortTitle)
					.font(.system(size: 11.5, weight: selected ? .medium : .regular))
					.foregroundStyle(selected || isHovered ? .primary : .secondary)
					.lineLimit(1)
					.frame(maxWidth: 70)
			}
		}
		.buttonStyle(.plain)
		.onHover { hovering in
			withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) {
				isHovered = hovering
			}
		}
		.animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.78), value: selected)
		.help(item.name)
		.accessibilityLabel("\(item.name) theme")
		.accessibilityAddTraits(selected ? [.isSelected] : [])
	}
}
