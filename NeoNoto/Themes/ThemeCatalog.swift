//
// NeoNoto theme palette adaptations. Distributed under GPLv3.
// These editor palettes are independent adaptations, not bundled upstream themes.
//
import AppKit

struct SyntaxPalette
{
	let keyword: NSColor
	let string: NSColor
	let comment: NSColor
	let number: NSColor
	let function: NSColor
	let type: NSColor

	init(_ values: [UInt])
	{
		keyword = NSColor(rgb: values[0])
		string = NSColor(rgb: values[1])
		comment = NSColor(rgb: values[2])
		number = NSColor(rgb: values[3])
		function = NSColor(rgb: values[4])
		type = NSColor(rgb: values[5])
	}

	var serialized: [UInt]
	{
		[keyword, string, comment, number, function, type].map { color in
			let rgb = color.usingColorSpace(.sRGB) ?? color
			return UInt((rgb.redComponent * 255).rounded()) << 16
				| UInt((rgb.greenComponent * 255).rounded()) << 8
				| UInt((rgb.blueComponent * 255).rounded())
		}
	}
}

extension EditorTheme
{
	var syntaxPalette: SyntaxPalette
	{
		if let concrete = self as? ConcreteEditorTheme, let palette = concrete.customSyntaxPalette { return palette }
		let light = (editorBackground.usingColorSpace(.sRGB)?.brightnessComponent ?? 0) > 0.6
		return light
			? SyntaxPalette([0xA626A4, 0x507A14, 0x696C77, 0x986801, 0x0366D6, 0x007C91])
			: SyntaxPalette([0xC678DD, 0x98C379, 0x7F8897, 0xD19A66, 0x61AFEF, 0x56B6C2])
	}

	var selectionBackground: NSColor { syntaxPalette.function.withAlphaComponent(0.28) }
	var caretColor: NSColor { editorForeground }
}

enum ThemeCatalog
{
	// Order: background, foreground, gutter text, keyword, string, comment, number, function, type.
	private static let definitions: [(String, [UInt])] = [
		("Monokai Pro", [0x2D2A2E, 0xFCFCFA, 0x939293, 0xFF6188, 0xFFD866, 0x939293, 0xAB9DF2, 0xA9DC76, 0x78DCE8]),
		("Dracula", [0x282A36, 0xF8F8F2, 0x8995BA, 0xFF79C6, 0xF1FA8C, 0x8995BA, 0xBD93F9, 0x50FA7B, 0x8BE9FD]),
		("GitHub", [0xFFFFFF, 0x24292E, 0x6A737D, 0xD73A49, 0x032F62, 0x6A737D, 0x005CC5, 0x6F42C1, 0x22863A]),
		("GitHub Dark", [0x0D1117, 0xC9D1D9, 0x8B949E, 0xFF7B72, 0xA5D6FF, 0x8B949E, 0x79C0FF, 0xD2A8FF, 0x7EE787]),
		("Arc Dark", [0x2F343F, 0xD3DAE3, 0x919BAA, 0xC678DD, 0x98C379, 0x919BAA, 0xD19A66, 0x61AFEF, 0x56B6C2]),
		("One Dark", [0x282C34, 0xABB2BF, 0x828997, 0xC678DD, 0x98C379, 0x828997, 0xD19A66, 0x61AFEF, 0x56B6C2]),
		("One Light", [0xFAFAFA, 0x383A42, 0x696C77, 0xA626A4, 0x507A14, 0x696C77, 0x986801, 0x4078F2, 0x0184BC]),
		("Solarized Dark", [0x002B36, 0x93A1A1, 0x839496, 0x859900, 0x2AA198, 0x839496, 0xD33682, 0x268BD2, 0xB58900]),
		("Solarized Light", [0xFDF6E3, 0x586E75, 0x657B83, 0x667600, 0x167D75, 0x657B83, 0xB52D70, 0x2176A5, 0x876A00]),
		("Night Owl", [0x011627, 0xD6DEEB, 0x7A96A3, 0xC792EA, 0xECC48D, 0x7A96A3, 0xF78C6C, 0x82AAFF, 0x7FDBCA]),
		("Light Owl", [0xFBFBFB, 0x403F53, 0x697989, 0x994CC3, 0x966000, 0x697989, 0xAA0982, 0x4876D6, 0x007F85]),
		("Moonlight", [0x222436, 0xC8D3F5, 0x828BB8, 0xC099FF, 0xC3E88D, 0x828BB8, 0xFF966C, 0x82AAFF, 0x86E1FC]),
		("SynthWave '84", [0x262335, 0xFFFFFF, 0x9690B0, 0xF92AAD, 0xF1FA8C, 0x9690B0, 0xF97E72, 0x36F9F6, 0xFFCC00]),
		("Cobalt2", [0x193549, 0xFFFFFF, 0x89A5B8, 0xFF9D00, 0xA5FF90, 0x89A5B8, 0xFF628C, 0xFFC600, 0x80FFBB]),
		("Prism", [0x1B1D23, 0xD7DAE0, 0x8E95A5, 0xC792EA, 0xC3E88D, 0x8E95A5, 0xF78C6C, 0x82AAFF, 0x89DDFF]),
		("Prism Light", [0xFAFAFA, 0x3B3D46, 0x707582, 0x9055A2, 0x527A16, 0x707582, 0xAA5D00, 0x2868B0, 0x007C91]),
		("Horizon", [0x1C1E26, 0xD5D8DA, 0x9295A3, 0xB877DB, 0xEFAF8E, 0x9295A3, 0xF09383, 0x25B0BC, 0xFAC29A]),
		("Horizon Bright", [0xFDF0ED, 0x403C3D, 0x756568, 0x8931B9, 0xA14B23, 0x756568, 0xA43E47, 0x087E8B, 0x955000]),
		("Omni", [0x191622, 0xE1E1E6, 0x9290A0, 0xFF79C6, 0xE7DE79, 0x9290A0, 0x988BC7, 0x67E480, 0x78D1E1]),
		("Noctis", [0x052529, 0xB2CACD, 0x7B9B9C, 0xC488E8, 0xE4B781, 0x7B9B9C, 0xF4A3AD, 0x16B0B0, 0x49E9A6]),
		("Winter is Coming", [0x011627, 0xD6DEEB, 0x8298AC, 0xC792EA, 0xADDB67, 0x8298AC, 0xF78C6C, 0x82AAFF, 0x7FDBCA]),
		("Shades of Purple", [0x2D2B55, 0xFFFFFF, 0xAAA7CD, 0xFF9D00, 0xA5FF90, 0xAAA7CD, 0xFF628C, 0xFAD000, 0x9EFFFF])
	]

	static var themes: [NativeEditorTheme]
	{
		definitions.map { name, colors in
			let theme = NativeEditorTheme(name: name, editorForeground: NSColor(rgb: colors[1]),
				editorBackground: NSColor(rgb: colors[0]), lineNumbersForeground: NSColor(rgb: colors[2]),
				lineNumbersBackground: NSColor(rgb: colors[0]))
			theme.customSyntaxPalette = SyntaxPalette(Array(colors[3...]))
			return theme
		}
	}
}
