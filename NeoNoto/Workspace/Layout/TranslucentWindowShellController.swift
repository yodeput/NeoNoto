import AppKit

extension EditorTheme
{
	/// Subtle translucent wash derived from the selected theme so glass and vibrant window surfaces carry its hue.
	func translucentWindowTint(intensity: CGFloat? = nil) -> NSColor
	{
		let isDark = editorBackground.isDarkColor
		let alpha = intensity ?? (isDark ? 0.28 : 0.32)
		let base = editorBackground.usingColorSpace(.sRGB) ?? editorBackground
		return base.withAlphaComponent(alpha)
	}
}

/// The split view shares one translucent surface, including the space around the editor card.
final class TranslucentWindowShellController: NSViewController
{
	private var glassSurfaceView: NSView?
	private var fallbackTintView: NSView?

	func install(_ splitController: NSSplitViewController)
	{
		let background = NSVisualEffectView()
		background.material = .sidebar
		background.blendingMode = .behindWindow
		background.autoresizingMask = [.width, .height]
		view = WindowShellView(materialView: background)
		let content: NSView
		if #available(macOS 26.0, *) {
			let glass = NSGlassEffectView()
			glass.style = .clear
			glass.cornerRadius = 0
			let glassContent = NSView()
			glass.contentView = glassContent
			background.addSubview(glass)
			pin(glass, to: background)
			pin(glassContent, to: glass)
			glassSurfaceView = glass
			content = glassContent
		} else {
			let tintOverlay = NSView()
			tintOverlay.wantsLayer = true
			background.addSubview(tintOverlay)
			pin(tintOverlay, to: background)
			fallbackTintView = tintOverlay
			content = background
		}
		addChild(splitController)
		content.addSubview(splitController.view)
		pin(splitController.view, to: content)
		applyThemeTint(Preferences.instance.editorTheme)
	}

	func applyThemeTint(_ theme: EditorTheme)
	{
		let isDark = theme.editorBackground.isDarkColor
		if #available(macOS 26.0, *), let glass = glassSurfaceView as? NSGlassEffectView {
			glass.tintColor = theme.translucentWindowTint(intensity: isDark ? 0.30 : 0.34)
		}
		if let tintView = fallbackTintView {
			tintView.layer?.backgroundColor = theme.translucentWindowTint(intensity: isDark ? 0.22 : 0.26).cgColor
		}
	}

	private func pin(_ child: NSView, to parent: NSView)
	{
		child.translatesAutoresizingMaskIntoConstraints = false
		NSLayoutConstraint.activate([
			child.leadingAnchor.constraint(equalTo: parent.leadingAnchor),
			child.trailingAnchor.constraint(equalTo: parent.trailingAnchor),
			child.topAnchor.constraint(equalTo: parent.topAnchor),
			child.bottomAnchor.constraint(equalTo: parent.bottomAnchor)
		])
	}
}
