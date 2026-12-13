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
	private var tintOverlayView: NSView?

	func install(_ splitController: NSSplitViewController)
	{
		let background = NSVisualEffectView()
		background.material = .sidebar
		background.blendingMode = .behindWindow
		background.autoresizingMask = [.width, .height]
		view = WindowShellView(materialView: background)
		// Avoid layering a full-window NSGlassEffectView behind the unified NSToolbar,
		// which causes glass-over-glass square compositing outlines when toolbar buttons are clicked.
		let tintOverlay = NSView()
		tintOverlay.wantsLayer = true
		background.addSubview(tintOverlay)
		pin(tintOverlay, to: background)
		tintOverlayView = tintOverlay
		addChild(splitController)
		background.addSubview(splitController.view)
		pin(splitController.view, to: background)
		applyThemeTint(Preferences.instance.editorTheme)
	}

	func applyThemeTint(_ theme: EditorTheme)
	{
		let isDark = theme.editorBackground.isDarkColor
		if let tintView = tintOverlayView {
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
