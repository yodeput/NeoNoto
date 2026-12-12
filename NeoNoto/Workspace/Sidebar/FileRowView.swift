import AppKit

final class FileRowView: NSTableCellView
{
	weak var dirtyIndicator: NSImageView?
	var fileIconURL: URL? { didSet { updateFileIcon() } }
	private var usesFileArtwork = false

	override func viewDidMoveToWindow()
	{
		super.viewDidMoveToWindow()
		updateFileIcon()
	}

	override func viewDidChangeEffectiveAppearance()
	{
		super.viewDidChangeEffectiveAppearance()
		updateFileIcon()
	}

	private func updateFileIcon()
	{
		let isLight = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) != .darkAqua
		let artwork = FileIconProvider.image(for: fileIconURL, isLight: isLight)
		usesFileArtwork = artwork != nil
		imageView?.image = artwork ?? NSImage(systemSymbolName: "doc.text", accessibilityDescription: nil)
		updateIconTint()
	}

	private func updateIconTint()
	{
		imageView?.contentTintColor = usesFileArtwork ? nil : (backgroundStyle == .emphasized ? .alternateSelectedControlTextColor : .systemBlue)
	}
	override var backgroundStyle: NSView.BackgroundStyle
	{
		didSet {
			updateIconTint()
			dirtyIndicator?.contentTintColor = backgroundStyle == .emphasized ? .alternateSelectedControlTextColor : .secondaryLabelColor
		}
	}
}

enum FileIconProvider
{
	struct Mappings: Decodable
	{
		let extensions: [String: String]
		let filenames: [String: String]
		let light: [String: String]
	}

	private static let resourceBundle = Bundle(for: FileRowView.self)
	static let mappings: Mappings = {
		guard let url = resourceBundle.url(forResource: "FileIconMappings", withExtension: "json"),
			  let data = try? Data(contentsOf: url),
			  let result = try? JSONDecoder().decode(Mappings.self, from: data) else {
			return Mappings(extensions: [:], filenames: [:], light: [:])
		}
		return result
	}()
	private static let images: NSCache<NSString, NSImage> = {
		let cache = NSCache<NSString, NSImage>()
		cache.countLimit = 128
		return cache
	}()

	static func iconName(for url: URL?, isLight: Bool) -> String?
	{
		guard let url = url else { return nil }
		let filename = url.lastPathComponent.lowercased()
		var icon = mappings.filenames[filename]
		if icon == nil {
			// Try the longest suffix first, so test.ts and d.ts precede ts.
			var suffix = filename[...]
			while let dot = suffix.firstIndex(of: ".") {
				suffix = suffix[suffix.index(after: dot)...]
				if let match = mappings.extensions[String(suffix)] {
					icon = match
					break
				}
			}
		}
		guard let name = icon else { return nil }
		return isLight ? (mappings.light[name] ?? name) : name
	}

	static func image(for url: URL?, isLight: Bool) -> NSImage?
	{
		guard let name = iconName(for: url, isLight: isLight) else { return nil }
		if let cached = images.object(forKey: name as NSString) { return cached }
		guard let resource = resourceBundle.url(forResource: name, withExtension: "icns"),
			  let image = NSImage(contentsOf: resource) else { return nil }
		image.isTemplate = false
		images.setObject(image, forKey: name as NSString)
		return image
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
