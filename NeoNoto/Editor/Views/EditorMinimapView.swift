//
//  EditorMinimapView.swift
//  NeoNoto
//
//  Distributed under the GNU General Public License v3.0.
//

import AppKit

@MainActor
final class MinimapCalloutView: NSView
{
	private let label = NSTextField(labelWithString: "")
	private var backgroundColor: NSColor = NSColor.windowBackgroundColor.withAlphaComponent(0.94)
	private var borderColor: NSColor = NSColor.separatorColor

	override var isFlipped: Bool { true }

	override init(frame frameRect: NSRect)
	{
		super.init(frame: frameRect)
		wantsLayer = true
		isHidden = true
		label.font = .systemFont(ofSize: 11, weight: .medium)
		label.lineBreakMode = .byTruncatingTail
		label.maximumNumberOfLines = 1
		addSubview(label)
		setAccessibilityElement(false)
	}

	required init?(coder: NSCoder) { nil }

	override func hitTest(_ point: NSPoint) -> NSView? { nil }

	var title: String
	{
		get { label.stringValue }
		set { label.stringValue = newValue }
	}

	func applyTheme(_ theme: EditorTheme)
	{
		let isDark = theme.editorBackground.isDarkColor
		backgroundColor = theme.editorBackground.blended(
			withFraction: isDark ? 0.14 : 0.06,
			of: theme.editorForeground
		)?.withAlphaComponent(0.95) ?? theme.editorBackground.withAlphaComponent(0.95)
		borderColor = theme.editorForeground.withAlphaComponent(isDark ? 0.24 : 0.18)
		label.textColor = theme.editorForeground
		needsDisplay = true
	}

	func preferredSize(maxWidth: CGFloat = 240) -> NSSize
	{
		let fitting = label.sizeThatFits(NSSize(width: maxWidth - 18, height: 24))
		let width = min(maxWidth, max(44, ceil(fitting.width) + 18))
		let height = max(22, ceil(fitting.height) + 8)
		return NSSize(width: width, height: height)
	}

	override func layout()
	{
		super.layout()
		let fitting = label.sizeThatFits(NSSize(width: max(0, bounds.width - 18), height: bounds.height))
		let labelHeight = min(bounds.height, ceil(fitting.height))
		label.frame = NSRect(
			x: 9,
			y: floor((bounds.height - labelHeight) * 0.5),
			width: max(0, bounds.width - 18),
			height: labelHeight
		)
	}

	override func draw(_ dirtyRect: NSRect)
	{
		let clip = dirtyRect.intersection(bounds)
		guard !clip.isEmpty else { return }
		NSGraphicsContext.saveGraphicsState()
		defer { NSGraphicsContext.restoreGraphicsState() }
		clip.clip()

		let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 6, yRadius: 6)
		backgroundColor.setFill()
		path.fill()
		borderColor.setStroke()
		path.lineWidth = 1.0
		path.stroke()
	}
}

@MainActor
final class EditorMinimapView: NSView
{
	static let preferredWidth: CGFloat = 96.0
	static let autoCollapseThreshold: CGFloat = 420.0
	static let linePitch: CGFloat = 3.0
	static let barHeight: CGFloat = 2.0
	static let horizontalPadding: CGFloat = 7.0
	static let columnWidth: CGFloat = 0.65
	static let tileLineCount: Int = 512

	override var isFlipped: Bool { true }

	override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

	weak var textView: EditorView?
	{
		didSet
		{
			if oldValue !== textView
			{
				bindScrollAndSelectionNotifications()
				needsDisplay = true
			}
		}
	}

	weak var calloutView: MinimapCalloutView?

	private(set) var snapshot: MinimapSnapshot = .empty
	private(set) var hasSnapshot = false

	var topOverlayInset: CGFloat = 0
	{
		didSet
		{
			if abs(oldValue - topOverlayInset) > 0.5
			{
				hideHoverState()
				needsDisplay = true
			}
		}
	}

	var bottomOverlayInset: CGFloat = 0
	{
		didSet
		{
			if abs(oldValue - bottomOverlayInset) > 0.5
			{
				hideHoverState()
				needsDisplay = true
			}
		}
	}

	var findMatchRanges: [NSRange] = []
	{
		didSet
		{
			if oldValue != findMatchRanges
			{
				recomputeFindMatchLines()
				needsDisplay = true
			}
		}
	}

	private(set) var findMatchLines: [Int] = []

	private var editorBackground: NSColor = LightEditorTheme().editorBackground
	private var editorForeground: NSColor = LightEditorTheme().editorForeground
	private var selectionColor: NSColor = LightEditorTheme().selectionBackground
	private var caretColor: NSColor = LightEditorTheme().caretColor
	private var syntaxPalette: SyntaxPalette = LightEditorTheme().syntaxPalette
	private var isDarkTheme = false

	private let tileCache: NSCache<NSNumber, NSImage> = {
		let cache = NSCache<NSNumber, NSImage>()
		cache.countLimit = 12
		cache.totalCostLimit = 16 * 1024 * 1024
		return cache
	}()
	private var cachedTileWidthPoints: CGFloat = 0
	private var cachedBackingScale: CGFloat = 0

	private var trackingAreaRef: NSTrackingArea?
	private var notificationObservers: [NSObjectProtocol] = []
	private var flagsMonitor: Any?

	private enum DragMode
	{
		case none
		case lens(grabOffsetFromLensTop: CGFloat)
		case scrub
	}

	private var dragMode: DragMode = .none
	private var isHoveringMinimap = false
	private var isHoveringLens = false
	private(set) var hoveredLandmarkLine: Int?
	private var isCommandHighlightingLandmarks = false

	override init(frame frameRect: NSRect)
	{
		super.init(frame: frameRect)
		wantsLayer = true
		setAccessibilityRole(.group)
		setAccessibilityLabel("Minimap")
	}

	required init?(coder: NSCoder) { nil }

	deinit
	{
		notificationObservers.forEach(NotificationCenter.default.removeObserver)
		if let monitor = flagsMonitor
		{
			NSEvent.removeMonitor(monitor)
		}
	}

	override func viewDidMoveToWindow()
	{
		super.viewDidMoveToWindow()
		if let monitor = flagsMonitor
		{
			NSEvent.removeMonitor(monitor)
			flagsMonitor = nil
		}
		if window != nil
		{
			flagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
				self?.handleModifierFlagsChanged(event)
				return event
			}
			if !isHidden && !hasSnapshot
			{
				textView?.refreshSyntaxHighlighting()
			}
		}
		else
		{
			releaseMemoryForHiddenState()
		}
	}

	override func viewDidChangeBackingProperties()
	{
		super.viewDidChangeBackingProperties()
		invalidateTiles()
		needsDisplay = true
	}

	override func setFrameSize(_ newSize: NSSize)
	{
		let widthChanged = abs(bounds.width - newSize.width) > 0.5
		super.setFrameSize(newSize)
		if widthChanged
		{
			invalidateTiles()
		}
		needsDisplay = true
	}

	override func updateTrackingAreas()
	{
		super.updateTrackingAreas()
		if let existing = trackingAreaRef
		{
			removeTrackingArea(existing)
		}
		let area = NSTrackingArea(
			rect: bounds,
			options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect],
			owner: self,
			userInfo: nil
		)
		addTrackingArea(area)
		trackingAreaRef = area
	}

	func applyTheme(_ theme: EditorTheme)
	{
		isDarkTheme = theme.editorBackground.isDarkColor
		editorBackground = theme.editorBackground
		editorForeground = theme.editorForeground
		selectionColor = theme.selectionBackground
		caretColor = theme.caretColor
		syntaxPalette = theme.syntaxPalette
		calloutView?.applyTheme(theme)
		invalidateTiles()
		needsDisplay = true
	}

	func updateSnapshot(_ newSnapshot: MinimapSnapshot)
	{
		hasSnapshot = true
		guard snapshot != newSnapshot else { return }
		snapshot = newSnapshot
		recomputeFindMatchLines()
		invalidateTiles()
		if let hovered = hoveredLandmarkLine, !newSnapshot.lines.indices.contains(hovered)
		{
			hideCallout()
		}
		needsDisplay = true
	}

	func invalidateTiles()
	{
		tileCache.removeAllObjects()
	}

	func releaseMemoryForHiddenState()
	{
		hideHoverState()
		invalidateTiles()
		if hasSnapshot || !snapshot.lines.isEmpty {
			snapshot = .empty
			hasSnapshot = false
			findMatchLines = []
		}
	}

	// MARK: - Geometry & Scroll Mapping

	var trackRect: NSRect
	{
		let top = max(0, topOverlayInset) + 4.0
		let bottom = max(0, bottomOverlayInset) + 4.0
		return NSRect(
			x: bounds.minX,
			y: top,
			width: bounds.width,
			height: max(1.0, bounds.height - top - bottom)
		)
	}

	var totalContentHeight: CGFloat
	{
		CGFloat(max(1, snapshot.lines.count)) * Self.linePitch
	}

	private struct EditorScrollMetrics
	{
		let scrollView: NSScrollView
		let topInset: CGFloat
		let viewportHeight: CGFloat
		let documentHeight: CGFloat
		let maxScrollOffset: CGFloat
		let scrollFraction: CGFloat
	}

	private func currentScrollMetrics() -> EditorScrollMetrics?
	{
		guard let editor = textView, let scrollView = editor.enclosingScrollView else { return nil }
		let clipView = scrollView.contentView
		let insets = scrollView.contentInsets
		let viewportHeight = max(1.0, clipView.bounds.height - insets.top - insets.bottom)
		let documentHeight = max(1.0, editor.frame.height)
		let maxScrollOffset = max(0.0, documentHeight - viewportHeight)
		let rawOffset = clipView.bounds.origin.y + insets.top
		let fraction: CGFloat
		if maxScrollOffset <= 0.5
		{
			fraction = 0.0
		}
		else
		{
			fraction = min(1.0, max(0.0, rawOffset / maxScrollOffset))
		}
		return EditorScrollMetrics(
			scrollView: scrollView,
			topInset: insets.top,
			viewportHeight: viewportHeight,
			documentHeight: documentHeight,
			maxScrollOffset: maxScrollOffset,
			scrollFraction: fraction
		)
	}

	func minimapScrollOffset() -> CGFloat
	{
		let track = trackRect
		let contentHeight = totalContentHeight
		guard contentHeight > track.height, let metrics = currentScrollMetrics() else { return 0.0 }
		return metrics.scrollFraction * (contentHeight - track.height)
	}

	func viewportLensRect() -> NSRect
	{
		let track = trackRect
		let contentHeight = totalContentHeight
		let effectiveSpan = min(track.height, max(Self.linePitch, contentHeight))
		guard let metrics = currentScrollMetrics() else
		{
			return NSRect(x: 2.0, y: track.minY, width: max(0, bounds.width - 4.0), height: min(24.0, effectiveSpan))
		}

		if metrics.maxScrollOffset <= 0.5
		{
			let fullHeight = min(track.height, max(14.0, contentHeight))
			return NSRect(x: 2.0, y: track.minY, width: max(0, bounds.width - 4.0), height: fullHeight)
		}

		let visibleRatio = min(1.0, max(0.01, metrics.viewportHeight / metrics.documentHeight))
		let rawLensHeight = visibleRatio * contentHeight
		let minLensHeight = min(20.0, effectiveSpan)
		let lensHeight = min(effectiveSpan, max(minLensHeight, rawLensHeight))
		let travel = max(0.0, effectiveSpan - lensHeight)
		let lensY = track.minY + metrics.scrollFraction * travel
		return NSRect(x: 2.0, y: lensY, width: max(0, bounds.width - 4.0), height: lensHeight)
	}

	func lineIndex(at point: NSPoint) -> Int
	{
		let track = trackRect
		let docY = minimapScrollOffset() + (point.y - track.minY)
		let index = Int(floor(docY / Self.linePitch))
		return min(max(0, index), max(0, snapshot.lines.count - 1))
	}

	func yPosition(forLine lineIndex: Int) -> CGFloat
	{
		trackRect.minY + CGFloat(lineIndex) * Self.linePitch - minimapScrollOffset()
	}

	// MARK: - Drawing

	override func draw(_ dirtyRect: NSRect)
	{
		let clip = dirtyRect.intersection(bounds)
		guard !clip.isEmpty else { return }

		NSGraphicsContext.saveGraphicsState()
		defer { NSGraphicsContext.restoreGraphicsState() }
		clip.clip()

		let stripTint = editorBackground.blended(
			withFraction: isDarkTheme ? 0.035 : 0.025,
			of: editorForeground
		) ?? editorBackground
		stripTint.setFill()
		clip.fill()

		// Subtle leading divider separating the editor canvas from the docked minimap.
		let dividerRect = NSRect(x: bounds.minX, y: clip.minY, width: 1.0, height: clip.height).intersection(clip)
		if !dividerRect.isEmpty
		{
			editorForeground.withAlphaComponent(isDarkTheme ? 0.10 : 0.08).setFill()
			dividerRect.fill()
		}

		let visibleTrackZone = NSRect(
			x: bounds.minX,
			y: max(0, topOverlayInset),
			width: bounds.width,
			height: max(0, bounds.height - max(0, topOverlayInset) - max(0, bottomOverlayInset))
		)
		let trackClip = clip.intersection(visibleTrackZone)
		guard !trackClip.isEmpty else { return }

		NSGraphicsContext.saveGraphicsState()
		defer { NSGraphicsContext.restoreGraphicsState() }
		trackClip.clip()

		let track = trackRect
		let scrollOffset = minimapScrollOffset()

		drawTiles(in: trackClip, track: track, scrollOffset: scrollOffset)
		drawCommandLandmarkGuides(in: trackClip, track: track, scrollOffset: scrollOffset)
		drawSelectionIndicators(in: trackClip, track: track, scrollOffset: scrollOffset)
		drawFindMatchIndicators(in: trackClip, track: track, scrollOffset: scrollOffset)
		drawHoveredLandmarkHighlight(in: trackClip, track: track, scrollOffset: scrollOffset)
		drawViewportLens(in: trackClip)
	}

	private func drawTiles(in trackClip: NSRect, track: NSRect, scrollOffset: CGFloat)
	{
		guard !snapshot.lines.isEmpty else { return }
		let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
		if abs(cachedBackingScale - scale) > 0.01 || abs(cachedTileWidthPoints - bounds.width) > 0.5
		{
			invalidateTiles()
			cachedBackingScale = scale
			cachedTileWidthPoints = bounds.width
		}

		let firstLine = max(0, Int(floor((trackClip.minY - track.minY + scrollOffset) / Self.linePitch)))
		let lastLine = min(snapshot.lines.count - 1, Int(ceil((trackClip.maxY - track.minY + scrollOffset) / Self.linePitch)))
		guard firstLine <= lastLine else { return }

		let firstTile = firstLine / Self.tileLineCount
		let lastTile = lastLine / Self.tileLineCount

		for tileIndex in firstTile...lastTile
		{
			let tileStartLine = tileIndex * Self.tileLineCount
			let tileY = track.minY + CGFloat(tileStartLine) * Self.linePitch - scrollOffset
			let linesInTile = min(Self.tileLineCount, snapshot.lines.count - tileStartLine)
			guard linesInTile > 0 else { continue }
			let tileHeight = CGFloat(linesInTile) * Self.linePitch
			let destRect = NSRect(x: bounds.minX, y: tileY, width: bounds.width, height: tileHeight)
			guard destRect.intersects(trackClip) else { continue }

			let cacheKey = NSNumber(value: tileIndex)
			let image: NSImage
			if let cached = tileCache.object(forKey: cacheKey) {
				image = cached
			} else {
				let rendered = renderTile(tileIndex: tileIndex, scale: scale)
				let pixelCost = max(1, Int(ceil(bounds.width * scale))) * max(1, Int(ceil(tileHeight * scale))) * 4
				tileCache.setObject(rendered, forKey: cacheKey, cost: pixelCost)
				image = rendered
			}
			image.draw(in: destRect, from: .zero, operation: .sourceOver, fraction: 1.0, respectFlipped: true, hints: nil)
		}
	}

	private func renderTile(tileIndex: Int, scale: CGFloat) -> NSImage
	{
		let tileStartLine = tileIndex * Self.tileLineCount
		let linesInTile = max(1, min(Self.tileLineCount, snapshot.lines.count - tileStartLine))
		let widthPoints = max(1.0, bounds.width)
		let heightPoints = CGFloat(linesInTile) * Self.linePitch

		let pixelWidth = max(1, Int(ceil(widthPoints * scale)))
		let pixelHeight = max(1, Int(ceil(heightPoints * scale)))
		let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

		guard let context = CGContext(
			data: nil,
			width: pixelWidth,
			height: pixelHeight,
			bitsPerComponent: 8,
			bytesPerRow: 0,
			space: colorSpace,
			bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
		) else
		{
			return NSImage(size: NSSize(width: widthPoints, height: heightPoints))
		}

		// Flip into top-left point coordinates matching EditorMinimapView.
		context.translateBy(x: 0, y: CGFloat(pixelHeight))
		context.scaleBy(x: scale, y: -scale)

		let tokenAlpha: CGFloat = isDarkTheme ? 0.72 : 0.65
		let plainColor = editorForeground.withAlphaComponent(isDarkTheme ? 0.48 : 0.42).cgColor
		let markColor = editorForeground.withAlphaComponent(isDarkTheme ? 0.88 : 0.82).cgColor
		let headingColor = syntaxPalette.keyword.withAlphaComponent(isDarkTheme ? 0.90 : 0.85).cgColor
		let annotationColor = syntaxPalette.number.withAlphaComponent(0.90).cgColor
		let separatorColor = editorForeground.withAlphaComponent(isDarkTheme ? 0.24 : 0.18).cgColor

		var tokenCGColors: [SyntaxTokenKind: CGColor] = [:]
		for kind in SyntaxTokenKind.allCases
		{
			tokenCGColors[kind] = kind.color(in: syntaxPalette).withAlphaComponent(tokenAlpha).cgColor
		}

		let maxBarRight = max(Self.horizontalPadding + 2.0, widthPoints - 5.0)

		for offset in 0..<linesInTile
		{
			let line = snapshot.lines[tileStartLine + offset]
			let localY = CGFloat(offset) * Self.linePitch

			if let landmark = line.landmark, landmark.kind.hasTopSeparator
			{
				context.setFillColor(separatorColor)
				context.fill(CGRect(x: 4.0, y: localY, width: max(0, widthPoints - 8.0), height: 1.0))
			}

			guard !line.runs.isEmpty else { continue }

			let landmarkOverrideColor: CGColor?
			let barH: CGFloat
			if let landmark = line.landmark
			{
				barH = 2.2
				switch landmark.kind
				{
				case .mark:
					landmarkOverrideColor = markColor
				case .heading:
					landmarkOverrideColor = headingColor
				case .annotation:
					landmarkOverrideColor = annotationColor
				}
			}
			else
			{
				barH = Self.barHeight
				landmarkOverrideColor = nil
			}

			for run in line.runs
			{
				let x = Self.horizontalPadding + CGFloat(run.column) * Self.columnWidth
				guard x < maxBarRight else { break }
				let w = min(maxBarRight - x, max(1.2, CGFloat(run.length) * Self.columnWidth))
				if let overrideColor = landmarkOverrideColor
				{
					context.setFillColor(overrideColor)
				}
				else if let kind = run.tokenKind, let cgColor = tokenCGColors[kind]
				{
					context.setFillColor(cgColor)
				}
				else
				{
					context.setFillColor(plainColor)
				}
				context.fill(CGRect(x: x, y: localY + 0.5, width: w, height: barH))
			}
		}

		guard let cgImage = context.makeImage() else
		{
			return NSImage(size: NSSize(width: widthPoints, height: heightPoints))
		}
		return NSImage(cgImage: cgImage, size: NSSize(width: widthPoints, height: heightPoints))
	}

	private func drawCommandLandmarkGuides(in trackClip: NSRect, track: NSRect, scrollOffset: CGFloat)
	{
		guard isCommandHighlightingLandmarks, !snapshot.landmarks.isEmpty else { return }
		let guideFill = editorForeground.withAlphaComponent(isDarkTheme ? 0.11 : 0.08)
		let tickFill = syntaxPalette.function.withAlphaComponent(0.85)

		for entry in snapshot.landmarks
		{
			let y = track.minY + CGFloat(entry.lineIndex) * Self.linePitch - scrollOffset
			let rowRect = NSRect(x: 2.0, y: y - 0.5, width: max(0, bounds.width - 4.0), height: Self.linePitch + 1.0)
			if rowRect.intersects(trackClip)
			{
				guideFill.setFill()
				rowRect.intersection(trackClip).fill()
				let tick = NSRect(x: 2.0, y: y, width: 2.5, height: Self.linePitch)
				tickFill.setFill()
				tick.intersection(trackClip).fill()
			}
		}
	}

	private func drawSelectionIndicators(in trackClip: NSRect, track: NSRect, scrollOffset: CGFloat)
	{
		guard let editor = textView, !snapshot.lines.isEmpty else { return }
		for value in editor.selectedRanges
		{
			let range = value.rangeValue
			let startLine = snapshot.lineIndex(forCharacterIndex: range.location)
			let endLine = range.length > 0
				? snapshot.lineIndex(forCharacterIndex: max(range.location, NSMaxRange(range) - 1))
				: startLine
			let y = track.minY + CGFloat(startLine) * Self.linePitch - scrollOffset
			let height = max(2.5, CGFloat(max(1, endLine - startLine + 1)) * Self.linePitch)

			if range.length > 0
			{
				let band = NSRect(x: 2.0, y: y, width: max(0, bounds.width - 4.0), height: height).intersection(trackClip)
				if !band.isEmpty
				{
					selectionColor.withAlphaComponent(isDarkTheme ? 0.35 : 0.28).setFill()
					band.fill()
				}
				let edge = NSRect(x: bounds.maxX - 3.5, y: y, width: 2.5, height: height).intersection(trackClip)
				if !edge.isEmpty
				{
					syntaxPalette.function.withAlphaComponent(0.90).setFill()
					edge.fill()
				}
			}
			else
			{
				let caretTick = NSRect(x: bounds.maxX - 3.5, y: y, width: 2.5, height: 2.5).intersection(trackClip)
				if !caretTick.isEmpty
				{
					caretColor.withAlphaComponent(0.65).setFill()
					caretTick.fill()
				}
			}
		}
	}

	private func drawFindMatchIndicators(in trackClip: NSRect, track: NSRect, scrollOffset: CGFloat)
	{
		guard !findMatchLines.isEmpty else { return }
		let matchColor = NSColor(srgbRed: 0.96, green: 0.72, blue: 0.14, alpha: 0.95)
		matchColor.setFill()

		for lineIndex in findMatchLines
		{
			let y = track.minY + CGFloat(lineIndex) * Self.linePitch - scrollOffset
			if y + 3.0 < trackClip.minY { continue }
			if y > trackClip.maxY { break }
			let tick = NSRect(x: bounds.maxX - 6.5, y: y, width: 5.0, height: 2.4).intersection(trackClip)
			if !tick.isEmpty
			{
				tick.fill()
			}
		}
	}

	private func drawHoveredLandmarkHighlight(in trackClip: NSRect, track: NSRect, scrollOffset: CGFloat)
	{
		guard let lineIndex = hoveredLandmarkLine, snapshot.lines.indices.contains(lineIndex) else { return }
		let y = track.minY + CGFloat(lineIndex) * Self.linePitch - scrollOffset
		let highlightRect = NSRect(x: 2.0, y: y - 1.0, width: max(0, bounds.width - 4.0), height: Self.linePitch + 2.0)
		guard highlightRect.intersects(trackClip) else { return }
		syntaxPalette.function.withAlphaComponent(isDarkTheme ? 0.26 : 0.20).setFill()
		highlightRect.intersection(trackClip).fill()
	}

	private func drawViewportLens(in trackClip: NSRect)
	{
		let lens = viewportLensRect()
		guard lens.intersects(trackClip), lens.width > 2, lens.height > 2 else { return }

		let isActive: Bool
		if case .none = dragMode { isActive = isHoveringLens }
		else { isActive = true }

		let fillAlpha: CGFloat
		if isDarkTheme
		{
			fillAlpha = isActive ? 0.17 : (isHoveringMinimap ? 0.12 : 0.09)
		}
		else
		{
			fillAlpha = isActive ? 0.13 : (isHoveringMinimap ? 0.09 : 0.065)
		}
		let strokeAlpha: CGFloat = isDarkTheme ? (isActive ? 0.28 : 0.18) : (isActive ? 0.22 : 0.14)

		let path = NSBezierPath(roundedRect: lens.insetBy(dx: 0.5, dy: 0.5), xRadius: 4.0, yRadius: 4.0)
		editorForeground.withAlphaComponent(fillAlpha).setFill()
		path.fill()
		editorForeground.withAlphaComponent(strokeAlpha).setStroke()
		path.lineWidth = 1.0
		path.stroke()
	}

	// MARK: - Mouse, Scrubbing & Scroll Interaction

	override func mouseDown(with event: NSEvent)
	{
		let point = convert(event.locationInWindow, from: nil)
		handlePointerDown(at: point, modifiers: event.modifierFlags)
	}

	override func mouseDragged(with event: NSEvent)
	{
		let point = convert(event.locationInWindow, from: nil)
		handlePointerDragged(at: point)
	}

	override func mouseUp(with event: NSEvent)
	{
		let point = convert(event.locationInWindow, from: nil)
		handlePointerUp(at: point, modifiers: event.modifierFlags)
	}

	override func scrollWheel(with event: NSEvent)
	{
		textView?.enclosingScrollView?.scrollWheel(with: event)
	}

	override func mouseEntered(with event: NSEvent)
	{
		isHoveringMinimap = true
		let point = convert(event.locationInWindow, from: nil)
		updateHoverState(at: point, modifiers: event.modifierFlags)
	}

	override func mouseMoved(with event: NSEvent)
	{
		isHoveringMinimap = true
		let point = convert(event.locationInWindow, from: nil)
		updateHoverState(at: point, modifiers: event.modifierFlags)
	}

	override func mouseExited(with event: NSEvent)
	{
		hideHoverState()
	}

	func handlePointerDown(at point: NSPoint, modifiers: NSEvent.ModifierFlags = [])
	{
		// Clicking a highlighted landmark jumps directly to that landmark line.
		if modifiers.contains(.command),
		   let entry = snapshot.landmarkForHover(atLine: lineIndex(at: point), includeEnclosingSection: true, tolerance: 3)
		{
			dragMode = .scrub
			scrollEditorToCenter(lineIndex: entry.lineIndex)
			return
		}

		let lens = viewportLensRect()
		if lens.contains(point)
		{
			dragMode = .lens(grabOffsetFromLensTop: point.y - lens.minY)
			needsDisplay = true
		}
		else
		{
			dragMode = .scrub
			if let entry = snapshot.landmarkForHover(atLine: lineIndex(at: point), includeEnclosingSection: false, tolerance: 1)
			{
				scrollEditorToCenter(lineIndex: entry.lineIndex)
			}
			else
			{
				scrollEditorToPoint(point)
			}
			needsDisplay = true
		}
	}

	func handlePointerDragged(at point: NSPoint)
	{
		switch dragMode
		{
		case .none:
			return
		case .lens(let grabOffset):
			let lens = viewportLensRect()
			let track = trackRect
			let effectiveSpan = min(track.height, max(Self.linePitch, totalContentHeight))
			let travel = max(1.0, effectiveSpan - lens.height)
			let desiredLensTop = point.y - grabOffset
			let fraction = min(1.0, max(0.0, (desiredLensTop - track.minY) / travel))
			scrollEditor(toFraction: fraction)
		case .scrub:
			scrollEditorToPoint(point)
		}
		hideCallout()
		needsDisplay = true
	}

	func handlePointerUp(at point: NSPoint, modifiers: NSEvent.ModifierFlags = [])
	{
		dragMode = .none
		if bounds.contains(point)
		{
			updateHoverState(at: point, modifiers: modifiers)
		}
		else
		{
			hideHoverState()
		}
		needsDisplay = true
	}

	func updateHoverState(at point: NSPoint, modifiers: NSEvent.ModifierFlags)
	{
		let lens = viewportLensRect()
		let nowHoveringLens = lens.contains(point)
		let commandHeld = modifiers.contains(.command)
		let line = lineIndex(at: point)

		let landmarkEntry: (lineIndex: Int, landmark: MinimapLandmark)?
		if trackRect.insetBy(dx: 0, dy: -4).contains(point)
		{
			landmarkEntry = snapshot.landmarkForHover(
				atLine: line,
				includeEnclosingSection: commandHeld,
				tolerance: commandHeld ? 3 : 2
			)
		}
		else
		{
			landmarkEntry = nil
		}

		let newHoveredLandmarkLine = landmarkEntry?.lineIndex
		if nowHoveringLens != isHoveringLens
			|| commandHeld != isCommandHighlightingLandmarks
			|| newHoveredLandmarkLine != hoveredLandmarkLine
		{
			isHoveringLens = nowHoveringLens
			isCommandHighlightingLandmarks = commandHeld
			hoveredLandmarkLine = newHoveredLandmarkLine
			needsDisplay = true
		}

		if let entry = landmarkEntry
		{
			showCallout(for: entry.landmark, atLine: entry.lineIndex)
		}
		else
		{
			hideCallout()
		}
	}

	private func handleModifierFlagsChanged(_ event: NSEvent)
	{
		guard isHoveringMinimap, let window = window else { return }
		let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
		if bounds.contains(point)
		{
			updateHoverState(at: point, modifiers: event.modifierFlags)
		}
		else
		{
			hideHoverState()
		}
	}

	private func hideHoverState()
	{
		let changed = isHoveringMinimap || isHoveringLens || isCommandHighlightingLandmarks || hoveredLandmarkLine != nil
		isHoveringMinimap = false
		isHoveringLens = false
		isCommandHighlightingLandmarks = false
		hoveredLandmarkLine = nil
		hideCallout()
		if changed { needsDisplay = true }
	}

	private func showCallout(for landmark: MinimapLandmark, atLine lineIndex: Int)
	{
		guard let callout = calloutView, let host = superview, !isHidden, !landmark.title.isEmpty else
		{
			hideCallout()
			return
		}

		callout.title = landmark.title
		let maxAvailableWidth = min(240.0, max(80.0, frame.minX - 16.0))
		let size = callout.preferredSize(maxWidth: maxAvailableWidth)

		let linePointInSelf = NSPoint(x: 0, y: yPosition(forLine: lineIndex) + Self.linePitch * 0.5)
		let linePointInHost = host.convert(linePointInSelf, from: self)

		let minYInHost: CGFloat
		let maxYInHost: CGFloat
		if host.isFlipped
		{
			minYInHost = frame.minY + max(0, topOverlayInset) + 4.0
			maxYInHost = max(minYInHost, frame.maxY - max(0, bottomOverlayInset) - size.height - 6.0)
		}
		else
		{
			minYInHost = frame.minY + max(0, bottomOverlayInset) + 6.0
			maxYInHost = max(minYInHost, frame.maxY - max(0, topOverlayInset) - size.height - 4.0)
		}

		let calloutX = max(8.0, frame.minX - size.width - 8.0)
		let calloutY = min(maxYInHost, max(minYInHost, round(linePointInHost.y - size.height * 0.5)))

		callout.frame = NSRect(origin: NSPoint(x: round(calloutX), y: calloutY), size: size)
		callout.needsLayout = true
		callout.isHidden = false
	}

	private func hideCallout()
	{
		calloutView?.isHidden = true
	}

	private func scrollEditorToPoint(_ point: NSPoint)
	{
		let track = trackRect
		let contentHeight = totalContentHeight
		let lens = viewportLensRect()
		let clickedMinimapDocY = minimapScrollOffset() + (point.y - track.minY)

		// For normal-sized documents during click-to-jump, use exact TextKit line geometry so wrapped paragraphs align accurately.
		if case .scrub = dragMode,
		   snapshot.utf16Length <= 200_000,
		   snapshot.lines.count > 1
		{
			let targetLine = lineIndex(at: point)
			scrollEditorToCenter(lineIndex: targetLine)
			return
		}

		let targetTopDocY = clickedMinimapDocY - lens.height * 0.5
		let maxDocTop = max(1.0, contentHeight - lens.height)
		let fraction = min(1.0, max(0.0, targetTopDocY / maxDocTop))
		scrollEditor(toFraction: fraction)
	}

	func scrollEditorToCenter(lineIndex: Int)
	{
		guard let editor = textView,
			  let metrics = currentScrollMetrics(),
			  snapshot.lines.indices.contains(lineIndex) else { return }

		if snapshot.utf16Length <= 200_000,
		   let layout = editor.layoutManager,
		   let container = editor.textContainer
		{
			let charRange = snapshot.lines[lineIndex].range
			editor.forceLayoutToCharacterIndex(NSMaxRange(charRange))
			let glyphRange = layout.glyphRange(forCharacterRange: charRange, actualCharacterRange: nil)
			var lineRect = layout.boundingRect(forGlyphRange: glyphRange, in: container)
			if lineRect.height <= 0
			{
				lineRect.size.height = layout.defaultLineHeight(for: editor.font ?? .monospacedSystemFont(ofSize: 14, weight: .regular))
			}
			let lineMidY = lineRect.midY + editor.textContainerOrigin.y
			let desiredOffset = min(metrics.maxScrollOffset, max(0.0, lineMidY - metrics.viewportHeight * 0.5))
			let targetOriginY = desiredOffset - metrics.topInset
			let clipView = metrics.scrollView.contentView
			clipView.scroll(to: NSPoint(x: clipView.bounds.origin.x, y: targetOriginY))
			metrics.scrollView.reflectScrolledClipView(clipView)
			needsDisplay = true
			return
		}

		let fraction = snapshot.lines.count > 1
			? CGFloat(lineIndex) / CGFloat(snapshot.lines.count - 1)
			: 0.0
		scrollEditor(toFraction: fraction)
	}

	func scrollEditor(toFraction fraction: CGFloat)
	{
		guard let metrics = currentScrollMetrics() else { return }
		let clamped = min(1.0, max(0.0, fraction))
		let targetOriginY = clamped * metrics.maxScrollOffset - metrics.topInset
		let clipView = metrics.scrollView.contentView
		clipView.scroll(to: NSPoint(x: clipView.bounds.origin.x, y: targetOriginY))
		metrics.scrollView.reflectScrolledClipView(clipView)
		needsDisplay = true
	}

	// MARK: - Notifications & Match Caching

	private func bindScrollAndSelectionNotifications()
	{
		notificationObservers.forEach(NotificationCenter.default.removeObserver)
		notificationObservers.removeAll()

		guard let editor = textView else { return }
		editor.postsFrameChangedNotifications = true

		notificationObservers.append(
			NotificationCenter.default.addObserver(
				forName: NSView.frameDidChangeNotification,
				object: editor,
				queue: .main
			) { [weak self] _ in
				self?.needsDisplay = true
			}
		)

		notificationObservers.append(
			NotificationCenter.default.addObserver(
				forName: NSTextView.didChangeSelectionNotification,
				object: editor,
				queue: .main
			) { [weak self] _ in
				self?.needsDisplay = true
			}
		)

		if let clipView = editor.enclosingScrollView?.contentView
		{
			clipView.postsBoundsChangedNotifications = true
			clipView.postsFrameChangedNotifications = true

			notificationObservers.append(
				NotificationCenter.default.addObserver(
					forName: NSView.boundsDidChangeNotification,
					object: clipView,
					queue: .main
				) { [weak self] _ in
					self?.needsDisplay = true
				}
			)

			notificationObservers.append(
				NotificationCenter.default.addObserver(
					forName: NSView.frameDidChangeNotification,
					object: clipView,
					queue: .main
				) { [weak self] _ in
					self?.needsDisplay = true
				}
			)
		}
	}

	private func recomputeFindMatchLines()
	{
		guard !findMatchRanges.isEmpty, !snapshot.lines.isEmpty else
		{
			findMatchLines = []
			return
		}

		var uniqueLines: [Int] = []
		uniqueLines.reserveCapacity(min(findMatchRanges.count, snapshot.lines.count))
		var lastLine = -1

		for range in findMatchRanges where range.location != NSNotFound
		{
			let line = snapshot.lineIndex(forCharacterIndex: range.location)
			if line != lastLine
			{
				uniqueLines.append(line)
				lastLine = line
			}
		}

		// Ensure sorted unique lines even if caller supplied unsorted ranges.
		if uniqueLines.count > 1
		{
			var isSortedUnique = true
			for idx in 1..<uniqueLines.count where uniqueLines[idx] <= uniqueLines[idx - 1]
			{
				isSortedUnique = false
				break
			}
			if !isSortedUnique
			{
				uniqueLines = Array(Set(uniqueLines)).sorted()
			}
		}

		findMatchLines = uniqueLines
	}
}
