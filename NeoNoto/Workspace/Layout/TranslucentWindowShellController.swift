import AppKit

/// The split view shares one translucent surface, including the space around the editor card.
final class TranslucentWindowShellController: NSViewController
{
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
			content = glassContent
		} else {
			content = background
		}
		addChild(splitController)
		content.addSubview(splitController.view)
		pin(splitController.view, to: content)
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
