import AppKit

final class FileRowView: NSTableCellView
{
	weak var dirtyIndicator: NSImageView?
	weak var closeButton: NSButton?
	var onMiddleClick: (() -> Void)?
	var hasUnsavedIndicator: Bool = false { didSet { updateTrailingAccessoryVisibility() } }
	private(set) var isHovered: Bool = false
	var fileIconURL: URL? { didSet { updateFileIcon() } }
	var fileIconIsLight: Bool? { didSet { updateFileIcon() } }
	private var usesFileArtwork = false
	private var artworkTint: NSColor?
	private var hoverTrackingArea: NSTrackingArea?

	override init(frame frameRect: NSRect)
	{
		super.init(frame: frameRect)
		wantsLayer = true
		layer?.cornerRadius = 6
		layer?.cornerCurve = .continuous
	}

	required init?(coder: NSCoder)
	{
		super.init(coder: coder)
		wantsLayer = true
		layer?.cornerRadius = 6
		layer?.cornerCurve = .continuous
	}

	override func viewDidMoveToWindow()
	{
		super.viewDidMoveToWindow()
		updateFileIcon()
		syncHoverWithCurrentPointer()
	}

	override func viewDidChangeEffectiveAppearance()
	{
		super.viewDidChangeEffectiveAppearance()
		updateFileIcon()
		updateHoverBackground()
	}

	override func updateTrackingAreas()
	{
		super.updateTrackingAreas()
		if let area = hoverTrackingArea {
			removeTrackingArea(area)
		}
		let area = NSTrackingArea(
			rect: .zero,
			options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
			owner: self,
			userInfo: nil
		)
		addTrackingArea(area)
		hoverTrackingArea = area
		syncHoverWithCurrentPointer()
	}

	override func mouseEntered(with event: NSEvent)
	{
		super.mouseEntered(with: event)
		setHovered(true)
	}

	override func mouseExited(with event: NSEvent)
	{
		super.mouseExited(with: event)
		setHovered(false)
	}

	override func otherMouseUp(with event: NSEvent)
	{
		let point = convert(event.locationInWindow, from: nil)
		if event.buttonNumber == 2 && bounds.contains(point) {
			onMiddleClick?()
			return
		}
		super.otherMouseUp(with: event)
	}

	func setHovered(_ hovered: Bool)
	{
		guard isHovered != hovered else { return }
		isHovered = hovered
		updateTrailingAccessoryVisibility()
		updateHoverBackground()
	}

	private func syncHoverWithCurrentPointer()
	{
		guard let window = window else {
			setHovered(false)
			return
		}
		let location = convert(window.mouseLocationOutsideOfEventStream, from: nil)
		setHovered(bounds.contains(location))
	}

	private func updateHoverBackground()
	{
		effectiveAppearance.performAsCurrentDrawingAppearance {
			let showHover = isHovered && backgroundStyle != .emphasized
			layer?.backgroundColor = showHover
				? NSColor.labelColor.withAlphaComponent(0.05).cgColor
				: NSColor.clear.cgColor
		}
	}

	private func updateTrailingAccessoryVisibility()
	{
		closeButton?.isHidden = !isHovered
		dirtyIndicator?.isHidden = isHovered || !hasUnsavedIndicator
	}

	private func updateFileIcon()
	{
		let isLight = fileIconIsLight ?? (effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) != .darkAqua)
		let artwork = FileIconProvider.image(for: fileIconURL, isLight: isLight)
		usesFileArtwork = artwork != nil
		artworkTint = FileIconProvider.tintColor(for: fileIconURL, isLight: isLight)
		imageView?.image = artwork ?? NSImage(systemSymbolName: "doc.text", accessibilityDescription: nil)
		updateIconTint()
	}

	private func updateIconTint()
	{
		imageView?.contentTintColor = usesFileArtwork ? artworkTint : (backgroundStyle == .emphasized ? .alternateSelectedControlTextColor : .controlAccentColor)
	}

	override var backgroundStyle: NSView.BackgroundStyle
	{
		didSet {
			updateIconTint()
			updateHoverBackground()
			let accessoryTint: NSColor = backgroundStyle == .emphasized ? .alternateSelectedControlTextColor : .secondaryLabelColor
			dirtyIndicator?.contentTintColor = accessoryTint
			closeButton?.contentTintColor = accessoryTint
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
		let darkTints: [String: UInt]?
	}

	private static let resourceBundle = Bundle(for: FileRowView.self)
	static let mappings: Mappings = {
		guard let url = resourceBundle.url(forResource: "FileIconMappings", withExtension: "json"),
			  let data = try? Data(contentsOf: url),
			  let result = try? JSONDecoder().decode(Mappings.self, from: data) else {
			return Mappings(extensions: [:], filenames: [:], light: [:], darkTints: nil)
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
		let cacheKey = (name + (isLight ? ":light" : ":dark")) as NSString
		if let cached = images.object(forKey: cacheKey) { return cached }
		guard let resource = resourceBundle.url(forResource: name, withExtension: "icns"),
			  let image = NSImage(contentsOf: resource) else { return nil }
		image.isTemplate = tintColor(for: url, isLight: isLight) != nil
		images.setObject(image, forKey: cacheKey)
		return image
	}

	static func tintColor(for url: URL?, isLight: Bool) -> NSColor?
	{
		guard !isLight, let name = iconName(for: url, isLight: false),
			  let rgb = mappings.darkTints?[name] else { return nil }
		return NSColor(rgb: rgb)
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
