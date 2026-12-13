//
//  LineNumbersRulerView.swift
//  Noto
//
//  Created by Bruno Philipe on 21/2/17.
//  Copyright © 2017 Bruno Philipe. All rights reserved.
//  
//  This program is free software: you can redistribute it and/or modify
//  it under the terms of the GNU General Public License as published by
//  the Free Software Foundation, either version 3 of the License, or
//  (at your option) any later version.
//
//  This program is distributed in the hope that it will be useful,
//  but WITHOUT ANY WARRANTY; without even the implied warranty of
//  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
//  GNU General Public License for more details.
//
//  You should have received a copy of the GNU General Public License
//  along with this program.  If not, see <http://www.gnu.org/licenses/>.
//

import Cocoa

let kRulerMargin: CGFloat = 10.0

class LineNumbersRulerView: NSRulerView
{
	private let trailingTextInset: CGFloat = 9.0
	private let pillTrailingInset: CGFloat = 5.0

	private var effectiveLeadingInset: CGFloat
	{
		let margin = textView?.textContainerInset.width ?? CGFloat(Preferences.instance.editorMargin)
		let fragmentPadding = textView?.textContainer?.lineFragmentPadding ?? 5.0
		return margin + fragmentPadding
	}

	private var usesDefaultSystemFont: Bool = !Preferences.instance.hasCustomLineNumbersFont

	// MARK: - Initializers and Deinitializer

	override init(scrollView: NSScrollView?, orientation: NSRulerView.Orientation)
	{
		super.init(scrollView: scrollView, orientation: orientation)

		configureDefaults()
		setupStateObservers()
	}

	required init(coder: NSCoder)
	{
		super.init(coder: coder)

		configureDefaults()
		setupStateObservers()
	}

	deinit
	{
		clientView = nil
		NotificationCenter.default.removeObserver(self)
		Preferences.instance.removeObserver(self, forKeyPath: "lineNumbersFont")
		Preferences.instance.removeObserver(self, forKeyPath: "editorFont")
	}

	override var mouseDownCanMoveWindow: Bool
	{
		return true
	}

	var font = Preferences.instance.lineNumbersFont
	{
		didSet
		{
			invalidateHashMarks()
			ruleThickness = requiredThickness
			needsDisplay = true
		}
	}

	var backgroundColor = #colorLiteral(red: 0.9688121676, green: 0.9688346982, blue: 0.9688225389, alpha: 1)
	{
		didSet
		{
			invalidateHashMarks()
			needsDisplay = true
		}
	}

	var textColor = #colorLiteral(red: 0.6642242074, green: 0.6642400622, blue: 0.6642315388, alpha: 1)
	{
		didSet
		{
			invalidateHashMarks()
			needsDisplay = true
		}
	}

	// MARK: - Notifications

	override func observeValue(forKeyPath keyPath: String?,
	                           of object: Any?,
	                           change: [NSKeyValueChangeKey : Any]?,
	                           context: UnsafeMutableRawPointer?)
	{
		if let keyPath = keyPath, ["lineNumbersFont", "editorFont"].contains(keyPath) && object is Preferences
		{
			applyPreferredFont()
		}
	}

	@objc func textDidChange(notification: Notification)
	{
		needsDisplay = true
		needsLayout = true
	}

	@objc func scrollViewDidScroll(notification: Notification)
	{
		needsDisplay = true
	}

	@objc func textViewFrameDidChange(notification: Notification)
	{
		needsDisplay = true
	}

	@objc func windowKeyStateDidChange(notification: Notification)
	{
		needsDisplay = true
	}

	// MARK: - Override Methods

	override func viewWillMove(toWindow newWindow: NSWindow?)
	{
		if let oldWindow = window
		{
			NotificationCenter.default.removeObserver(self, name: NSWindow.didBecomeKeyNotification, object: oldWindow)
			NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: oldWindow)
		}

		super.viewWillMove(toWindow: newWindow)
	}

	override func viewDidMoveToWindow()
	{
		super.viewDidMoveToWindow()

		if let window = window
		{
			NotificationCenter.default.addObserver(self,
			                                       selector: #selector(LineNumbersRulerView.windowKeyStateDidChange(notification:)),
			                                       name: NSWindow.didBecomeKeyNotification,
			                                       object: window)
			NotificationCenter.default.addObserver(self,
			                                       selector: #selector(LineNumbersRulerView.windowKeyStateDidChange(notification:)),
			                                       name: NSWindow.didResignKeyNotification,
			                                       object: window)
		}

		needsDisplay = true
	}

	override var clientView: NSView?
	{
		didSet
		{
			if let oldTextView = oldValue as? EditorView
			{
				NotificationCenter.default.removeObserver(self, name: NSTextStorage.didProcessEditingNotification, object: oldTextView.textStorage)
				NotificationCenter.default.removeObserver(self, name: NSView.frameDidChangeNotification, object: oldTextView)
			}

			if let contentView = scrollView?.contentView
			{
				NotificationCenter.default.removeObserver(self, name: NSView.boundsDidChangeNotification, object: contentView)
				NotificationCenter.default.removeObserver(self, name: NSView.frameDidChangeNotification, object: contentView)
			}

			if clientView == nil
			{
				return
			}

			if let textView = self.textView
			{
				textView.postsFrameChangedNotifications = true
				NotificationCenter.default.addObserver(self,
				                                       selector: #selector(LineNumbersRulerView.textDidChange(notification:)),
				                                       name: NSTextStorage.didProcessEditingNotification,
				                                       object: textView.textStorage)
				NotificationCenter.default.addObserver(self,
				                                       selector: #selector(LineNumbersRulerView.textViewFrameDidChange(notification:)),
				                                       name: NSView.frameDidChangeNotification,
				                                       object: textView)
			}

			if let contentView = scrollView?.contentView
			{
				contentView.postsBoundsChangedNotifications = true
				contentView.postsFrameChangedNotifications = true
				NotificationCenter.default.addObserver(self,
				                                       selector: #selector(LineNumbersRulerView.scrollViewDidScroll(notification:)),
				                                       name: NSView.boundsDidChangeNotification,
				                                       object: contentView)
				NotificationCenter.default.addObserver(self,
				                                       selector: #selector(LineNumbersRulerView.scrollViewDidScroll(notification:)),
				                                       name: NSView.frameDidChangeNotification,
				                                       object: contentView)
			}

			ruleThickness = requiredThickness
		}
	}

	// The scroll view sits in a layer-backed window (Editor.xib). A ruler that is neither
	// opaque nor layer-backed is not reliably composited there: its numbers can be dropped
	// or, conversely, painted over the text view. Match the text view so both composite.
	override var isOpaque: Bool
	{
		return true
	}

	override func draw(_ dirtyRect: NSRect)
	{
		let clipRect = dirtyRect.intersection(bounds)
		guard !clipRect.isEmpty, let background = textView?.backgroundColor else { return }
		background.setFill()
		clipRect.fill()
		drawHashMarksAndLabels(in: clipRect)
	}

	override func drawHashMarksAndLabels(in rect: NSRect)
	{
		guard let textView				= textView,
			  let textString: NSString	= textView.textStorage?.mutableString,
			  let layoutManager			= textView.layoutManager as? EditorLayoutManager,
			  let textContainer			= textView.textContainer,
			  let selectedRange			= textView.selectedRanges.first?.rangeValue
		else
		{
			return
		}

		// AppKit can request drawing outside the ruler's bounds on macOS 14 and later.
		let clipRect = rect.intersection(bounds)
		guard !clipRect.isEmpty else
		{
			return
		}

		NSGraphicsContext.saveGraphicsState()
		defer { NSGraphicsContext.restoreGraphicsState() }
		NSBezierPath.clip(clipRect)


		let emptyText			= textString.length == 0
		let lastCharIndex		= emptyText ? 0 : textString.length - 1
		let lastCharIsNewLine	= emptyText ? false : textString.character(at: lastCharIndex) == unichar(0x0A)
		let textOrigin			= textView.textContainerOrigin
		let rulerInTextView		= textView.convert(bounds, from: self)
		let visibleContainerRect = CGRect(x: 0,
		                                  y: rulerInTextView.origin.y - textOrigin.y,
		                                  width: max(textView.bounds.width, 1.0),
		                                  height: rulerInTextView.height)
		let visibleRange		= layoutManager.glyphRange(forBoundingRect: visibleContainerRect, in: textContainer)

		layoutManager.enumerateLineFragments(forGlyphRange: visibleRange)
		{
			(lineFragmentRect, _, _, glyphRange, _) in

			let charRange = layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
			let paraRange = textString.paragraphRange(for: charRange)

			if charRange.location == paraRange.location
			{
				let isSelected = self.isParagraphSelected(paraRange: paraRange,
				                                          selectedRange: selectedRange,
				                                          textLength: textString.length,
				                                          lastCharIsNewLine: lastCharIsNewLine)
				let lineInTextView = lineFragmentRect.offsetBy(dx: textOrigin.x, dy: textOrigin.y)
				let lineInRuler = self.convert(lineInTextView, from: textView)
				let lineNumber = layoutManager.lineNumber(for: charRange) + 1

				self.drawLineNumber(lineNumber, inLineBand: lineInRuler, isSelected: isSelected)
			}
		}

		// Special case: Draw line number for empty trailing lines and for the empty string text.
		if emptyText || lastCharIsNewLine
		{
			let extraFragmentRect = layoutManager.extraLineFragmentRect
			let extraInTextView: CGRect

			if !extraFragmentRect.isEmpty
			{
				extraInTextView = extraFragmentRect.offsetBy(dx: textOrigin.x, dy: textOrigin.y)
			}
			else
			{
				let editorFont = textView.font ?? Preferences.instance.editorFont
				let lineHeight = layoutManager.defaultLineHeight(for: editorFont)
				extraInTextView = CGRect(x: textOrigin.x, y: textOrigin.y, width: max(textView.bounds.width, 1.0), height: lineHeight)
			}

			let extraInRuler = convert(extraInTextView, from: textView)
			if extraInRuler.intersects(clipRect)
			{
				let extraLineNumber: UInt
				if emptyText
				{
					extraLineNumber = 1
				}
				else
				{
					let lastParaRange = textString.paragraphRange(for: NSRange(location: lastCharIndex, length: 0))
					extraLineNumber = layoutManager.lineNumber(for: lastParaRange) + 2
				}

				let isSelected = isTrailingEmptyLineSelected(selectedRange: selectedRange,
				                                             textLength: textString.length,
				                                             emptyText: emptyText)

				drawLineNumber(extraLineNumber, inLineBand: extraInRuler, isSelected: isSelected)
			}
		}

	}

	override var requiredThickness: CGFloat
	{
		var lineCount = 1

		if let textLineCount = textView?.textMetrics?.lines, textLineCount > 0
		{
			lineCount = textLineCount
		}

		let digits = max(1, Int(log10(Double(lineCount))) + 1)
		let sampleString = String(repeating: "8", count: digits) as NSString
		let regularWidth = sampleString.size(withAttributes: numberTextAttributes).width
		let selectedWidth = sampleString.size(withAttributes: selectedNumberTextAttributes).width
		let digitsWidth = max(regularWidth, selectedWidth)

		return ceil(effectiveLeadingInset + digitsWidth + trailingTextInset)
	}

	// MARK: - Internal Helpers (Testable)

	internal func isParagraphSelected(paraRange: NSRange,
	                                  selectedRange: NSRange,
	                                  textLength: Int,
	                                  lastCharIsNewLine: Bool) -> Bool
	{
		if selectedRange.length == 0
		{
			if NSLocationInRange(selectedRange.location, paraRange)
			{
				return true
			}

			if !lastCharIsNewLine && selectedRange.location == textLength && NSMaxRange(paraRange) == textLength
			{
				return true
			}

			return false
		}

		return NSIntersectionRange(paraRange, selectedRange).length > 0
	}

	internal func isTrailingEmptyLineSelected(selectedRange: NSRange,
	                                          textLength: Int,
	                                          emptyText: Bool) -> Bool
	{
		if emptyText
		{
			return true
		}

		if selectedRange.length == 0
		{
			return selectedRange.location == textLength
		}

		return NSMaxRange(selectedRange) >= textLength
	}

	// MARK: - Private Methods

	private func configureDefaults()
	{
		reservedThicknessForMarkers = 0
		reservedThicknessForAccessoryView = 0
		applyPreferredFont()
		ruleThickness = requiredThickness
	}

	private func applyPreferredFont()
	{
		let pref = Preferences.instance
		let hasCustomFont = pref.hasCustomLineNumbersFont
		usesDefaultSystemFont = !hasCustomFont
		self.font = pref.lineNumbersFont
	}

	private func setupStateObservers()
	{
		Preferences.instance.addObserver(self, forKeyPath: "lineNumbersFont", options: .new, context: nil)
		Preferences.instance.addObserver(self, forKeyPath: "editorFont", options: .new, context: nil)
	}

	private func drawLineNumber(_ lineNumber: UInt, inLineBand lineBandRect: NSRect, isSelected: Bool)
	{
		let drawingToScreen = NSGraphicsContext.currentContextDrawingToScreen()
		let attributes = (isSelected && drawingToScreen) ? selectedNumberTextAttributes : numberTextAttributes
		let numberString = NSString(string: "\(lineNumber)")
		let numberSize = numberString.size(withAttributes: attributes)

		if isSelected && drawingToScreen
		{
			drawCurrentLineHighlight(in: lineBandRect, numberHeight: numberSize.height)
		}

		let leadingInset = effectiveLeadingInset
		let textMinX = usesRTL ? trailingTextInset : leadingInset
		let textWidth = max(0, bounds.width - leadingInset - trailingTextInset)
		let drawY = lineBandRect.minY + (lineBandRect.height - numberSize.height) / 2.0
		let drawRect = CGRect(x: textMinX, y: drawY, width: textWidth, height: numberSize.height)

		numberString.draw(in: drawRect, withAttributes: attributes)
	}

	private func drawCurrentLineHighlight(in lineBandRect: NSRect, numberHeight: CGFloat)
	{
		let pillHeight = min(lineBandRect.height, max(numberHeight + 3.0, lineBandRect.height - 2.0))
		let pillLeading = max(2.0, effectiveLeadingInset - 4.0)
		let pillMinX = usesRTL ? pillTrailingInset : pillLeading
		let pillMaxX = bounds.width - (usesRTL ? pillLeading : pillTrailingInset)
		let pillWidth = max(0, pillMaxX - pillMinX)

		guard pillWidth > 0, pillHeight > 0 else
		{
			return
		}

		let pillY = lineBandRect.midY - pillHeight / 2.0
		let pillRect = CGRect(x: pillMinX, y: pillY, width: pillWidth, height: pillHeight).intersection(bounds)

		guard !pillRect.isEmpty else
		{
			return
		}

		let cornerRadius = min(4.5, pillRect.height / 2.0)
		let highlightPath = NSBezierPath(roundedRect: pillRect, xRadius: cornerRadius, yRadius: cornerRadius)

		currentLineHighlightColor.setFill()
		highlightPath.fill()
	}

	private var textView: EditorView?
	{
		return clientView as? EditorView
	}

	private var usesRTL: Bool
	{
		return NSApplication.shared.userInterfaceLayoutDirection == .rightToLeft
	}

	private var isWindowFocused: Bool
	{
		return window?.isKeyWindow ?? true
	}

	private var currentLineHighlightColor: NSColor
	{
		let isDark = backgroundColor.isDarkColor

		if isWindowFocused
		{
			return NSColor.controlAccentColor.withAlphaComponent(isDark ? 0.22 : 0.13)
		}

		return (isDark ? NSColor.white : NSColor.black).withAlphaComponent(isDark ? 0.10 : 0.06)
	}

	private var selectedTextColor: NSColor
	{
		let isDark = backgroundColor.isDarkColor

		if isWindowFocused
		{
			return isDark ? NSColor.white.withAlphaComponent(0.92) : NSColor.black.withAlphaComponent(0.84)
		}

		return isDark ? NSColor.white.withAlphaComponent(0.72) : NSColor.black.withAlphaComponent(0.65)
	}

	private var selectedNumberFont: NSFont
	{
		if usesDefaultSystemFont
		{
			return NSFont.monospacedDigitSystemFont(ofSize: font.pointSize, weight: .medium)
		}

		return font
	}

	private var numberParagraphStyle: NSParagraphStyle
	{
		let style = NSParagraphStyle.default.mutableCopy() as! NSMutableParagraphStyle

		style.alignment = usesRTL ? .left : .right

		return style
	}

	private var numberTextAttributes: [NSAttributedString.Key : Any]
	{
		return [
			.font: font,
			.foregroundColor: textColor,
			.paragraphStyle: numberParagraphStyle
		]
	}

	private var selectedNumberTextAttributes: [NSAttributedString.Key : Any]
	{
		return [
			.font: selectedNumberFont,
			.foregroundColor: selectedTextColor,
			.paragraphStyle: numberParagraphStyle
		]
	}
}
