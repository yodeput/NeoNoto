//
// Interactive theme tint controls. Distributed under GPLv3.
//
import AppKit
import SwiftUI

enum ThemeTintColor
{
	static func brightness(of color: NSColor) -> Double
	{
		Double(color.usingColorSpace(.sRGB)?.brightnessComponent ?? 0)
	}

	static func settingBrightness(_ value: Double, of color: NSColor) -> NSColor
	{
		guard let rgb = color.usingColorSpace(.sRGB) else { return color }
		return NSColor(hue: rgb.hueComponent, saturation: rgb.saturationComponent,
			brightness: CGFloat(min(1, max(0, value))), alpha: rgb.alphaComponent)
	}
}

@available(macOS 13.0, *)
struct ThemeTintSettingsSection: View
{
	let theme: EditorTheme
	let actions: AppearanceSettingsActions
	let changed: () -> Void

	var body: some View
	{
		Section {
			ThemeTintRow(title: "Primary tint", color: tintBinding(index: 0))
			ThemeTintRow(title: "Secondary tint", color: tintBinding(index: 4))
			LabeledContent("Background") {
				ThemeColorCapsule(title: "Editor background", color: Binding(
					get: { Color(nsColor: theme.editorBackground) },
					set: { actions.editorColor(2, NSColor($0)); changed() }))
			}
		} footer: {
			Text("Primary tint colors keywords; secondary tint colors functions. The sliders adjust brightness.")
		}
	}

	private func tintBinding(index: Int) -> Binding<Color>
	{
		Binding(get: { Color(nsColor: NSColor(rgb: theme.syntaxPalette.serialized[index])) },
			set: { actions.syntaxColor(index, NSColor($0)); changed() })
	}
}

@available(macOS 13.0, *)
private struct ThemeTintRow: View
{
	let title: String
	@Binding var color: Color

	var body: some View
	{
		LabeledContent(title) {
			HStack(spacing: 12) {
				ThemeGradientSlider(title: title, color: $color)
					.frame(width: 220, height: 28)
				ThemeColorCapsule(title: title, color: $color)
			}
		}
	}
}

@available(macOS 13.0, *)
private struct ThemeGradientSlider: View
{
	let title: String
	@Binding var color: Color
	@FocusState private var focused: Bool

	var body: some View
	{
		let current = NSColor(color)
		let value = ThemeTintColor.brightness(of: current)
		GeometryReader { geometry in
			let travel = max(1, geometry.size.width - 24)
			ZStack(alignment: .leading) {
				Capsule()
					.fill(LinearGradient(colors: [
						Color(nsColor: ThemeTintColor.settingBrightness(0, of: current)),
						Color(nsColor: ThemeTintColor.settingBrightness(1, of: current))
					], startPoint: .leading, endPoint: .trailing))
					.frame(height: 12)
					.overlay { Capsule().strokeBorder(.white.opacity(0.35), lineWidth: 1) }
					.padding(.horizontal, 12)
				Circle()
					.fill(color)
					.frame(width: 24, height: 24)
					.overlay { Circle().strokeBorder(.white.opacity(0.9), lineWidth: 1.5) }
					.position(x: 12 + travel * value, y: geometry.size.height / 2)
			}
			.frame(height: geometry.size.height)
			.contentShape(Rectangle())
			.gesture(DragGesture(minimumDistance: 0).onChanged { drag in
				focused = true
				setValue((drag.location.x - 12) / travel)
			})
		}
		.focusable()
		.focused($focused)
		.overlay {
			RoundedRectangle(cornerRadius: 8).strokeBorder(focused ? Color.accentColor : .clear, lineWidth: 2)
		}
		.onMoveCommand { direction in
			switch direction {
			case .left, .down: setValue(value - 0.02)
			case .right, .up: setValue(value + 0.02)
			default: break
			}
		}
		.accessibilityRepresentation {
			Slider(value: Binding(get: { value }, set: setValue), in: 0...1) {
				Text("\(title) brightness")
			}
			.accessibilityValue(Text(value.formatted(.percent.precision(.fractionLength(0)))))
		}
	}

	private func setValue(_ value: Double)
	{
		color = Color(nsColor: ThemeTintColor.settingBrightness(value, of: NSColor(color)))
	}
}

@available(macOS 13.0, *)
private struct ThemeColorCapsule: View
{
	let title: String
	@Binding var color: Color
	@State private var showingPicker = false

	var body: some View
	{
		Button { showingPicker = true } label: {
			Capsule()
				.fill(color)
				.frame(width: 40, height: 24)
				.overlay { Capsule().strokeBorder(.secondary.opacity(0.5), lineWidth: 1) }
		}
		.buttonStyle(.plain)
		.accessibilityLabel("Choose \(title) color")
		.popover(isPresented: $showingPicker) {
			ColorPicker(title, selection: $color, supportsOpacity: false)
				.padding(16)
				.frame(minWidth: 240)
		}
	}
}
