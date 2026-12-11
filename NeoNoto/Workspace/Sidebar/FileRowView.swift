import AppKit

final class FileRowView: NSTableCellView
{
	weak var dirtyIndicator: NSImageView?
	override var backgroundStyle: NSView.BackgroundStyle
	{
		didSet {
			imageView?.contentTintColor = backgroundStyle == .emphasized ? .alternateSelectedControlTextColor : .systemBlue
			dirtyIndicator?.contentTintColor = backgroundStyle == .emphasized ? .alternateSelectedControlTextColor : .secondaryLabelColor
		}
	}
}

final class FilesHeaderRowView: NSTableRowView
{
	override func drawSeparator(in dirtyRect: NSRect) {}
}

final class FilesTableView: NSTableView
{
	var rowMenu: ((Int) -> NSMenu?)?

	override func menu(for event: NSEvent) -> NSMenu?
	{
		let row = self.row(at: convert(event.locationInWindow, from: nil))
		return rowMenu?(row)
	}
}
