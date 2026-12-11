import Cocoa

extension CGRect
{
	func expandingSize(width: CGFloat, height: CGFloat) -> CGRect
	{
		return CGRect(x: origin.x, y: origin.y, width: size.width + width, height: size.height + height)
	}
}
