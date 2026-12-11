import AppKit

/// Keep the native window frame independent of the content's preferred fitting width.
final class WindowShellView: NSView
{
	private let materialView: NSView
	private let materialWidth: NSLayoutConstraint
	private let materialHeight: NSLayoutConstraint

	init(materialView: NSView)
	{
		self.materialView = materialView
		materialWidth = materialView.widthAnchor.constraint(equalToConstant: 760)
		materialHeight = materialView.heightAnchor.constraint(equalToConstant: 480)
		super.init(frame: NSRect(x: 0, y: 0, width: 760, height: 480))
		autoresizingMask = [.width, .height]
		autoresizesSubviews = false
		materialView.translatesAutoresizingMaskIntoConstraints = false
		addSubview(materialView)
		NSLayoutConstraint.activate([materialWidth, materialHeight])
		resizeMaterial()
	}

	required init?(coder: NSCoder) { return nil }

	override func resizeSubviews(withOldSize oldSize: NSSize)
	{
		resizeMaterial()
	}

	override func layout()
	{
		resizeMaterial()
		super.layout()
	}

	private func resizeMaterial()
	{
		materialWidth.constant = bounds.width
		materialHeight.constant = bounds.height
		materialView.frame = bounds
	}
}
