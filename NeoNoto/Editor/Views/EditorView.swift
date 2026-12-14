//
//  EditorView.swift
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
import Carbon

class EditorView: NSTextView
{
	private var fileDropController: WorkspaceWindowController? { window?.windowController as? WorkspaceWindowController }

	override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation
	{
		if WorkspaceFileDrop.containsFileURLs(sender.draggingPasteboard) { return fileDropController?.draggingEntered(sender) ?? [] }
		return super.draggingEntered(sender)
	}

	override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation
	{
		if WorkspaceFileDrop.containsFileURLs(sender.draggingPasteboard) { return fileDropController?.draggingUpdated(sender) ?? [] }
		return super.draggingUpdated(sender)
	}

	override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool
	{
		if WorkspaceFileDrop.containsFileURLs(sender.draggingPasteboard) { return fileDropController?.prepareForDragOperation(sender) ?? false }
		return super.prepareForDragOperation(sender)
	}

	override func performDragOperation(_ sender: NSDraggingInfo) -> Bool
	{
		if WorkspaceFileDrop.containsFileURLs(sender.draggingPasteboard) { return fileDropController?.performDragOperation(sender) ?? false }
		return super.performDragOperation(sender)
	}

		override func performFindPanelAction(_ sender: Any?)
		{
			if let workspace = window?.windowController as? WorkspaceWindowController {
				workspace.performWorkspaceFindAction(sender)
			} else { super.performFindPanelAction(sender) }
		}

	var highlightsCurrentLine = false { didSet { needsDisplay = true } }
	var pageGuideColumn = 0 { didSet { needsDisplay = true } }

	override func drawBackground(in rect: NSRect)
	{
		let clip = rect.intersection(bounds)
		guard !clip.isEmpty else { return }
		super.drawBackground(in: clip)
		NSGraphicsContext.saveGraphicsState()
		defer { NSGraphicsContext.restoreGraphicsState() }
		clip.clip()
		if highlightsCurrentLine, selectedRange().length == 0, let layout = layoutManager, let container = textContainer {
			let length = textStorage?.length ?? 0
			let location = min(selectedRange().location, length)
			var line: NSRect
			if location == length && !layout.extraLineFragmentRect.isEmpty {
				line = layout.extraLineFragmentRect
			} else if length > 0 {
				let charIndex = min(location, length - 1)
				layout.ensureLayout(forCharacterRange: NSRange(location: charIndex, length: 1))
				let glyph = layout.glyphIndexForCharacter(at: charIndex)
				line = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
			} else { line = .zero }
			if line.isEmpty {
				line = NSRect(x: 0, y: 0, width: container.containerSize.width,
					height: layout.defaultLineHeight(for: font ?? .systemFont(ofSize: 14)))
			}
			line.origin.y += textContainerOrigin.y
			line.origin.x = clip.minX
			line.size.width = clip.width
			(textColor ?? NSColor.labelColor).withAlphaComponent(0.06).setFill()
			line.intersection(clip).fill()
		}
		if pageGuideColumn > 0 {
			let characterWidth = ("0" as NSString).size(withAttributes: [.font: font ?? NSFont.monospacedSystemFont(ofSize: 14, weight: .regular)]).width
			let x = textContainerOrigin.x + (textContainer?.lineFragmentPadding ?? 0) + CGFloat(pageGuideColumn) * characterWidth
			NSColor.separatorColor.setFill()
			NSRect(x: x, y: clip.minY, width: 1, height: clip.height).intersection(clip).fill()
		}
		if selectedRange().length == 0, let layout = layoutManager, let container = textContainer,
		   let backingString = textStorage?.mutableString,
		   let pair = Self.matchingBracketRanges(in: backingString, cursorLocation: selectedRange().location) {
			let fill = NSColor.controlAccentColor.withAlphaComponent(0.18)
			let stroke = NSColor.controlAccentColor.withAlphaComponent(0.45)
			for charRange in [pair.0, pair.1] {
				let glyphRange = layout.glyphRange(forCharacterRange: charRange, actualCharacterRange: nil)
				var rect = layout.boundingRect(forGlyphRange: glyphRange, in: container)
				rect.origin.x += textContainerOrigin.x
				rect.origin.y += textContainerOrigin.y
				guard rect.intersects(clip) else { continue }
				let path = NSBezierPath(roundedRect: rect.insetBy(dx: -0.5, dy: 0.5), xRadius: 2.5, yRadius: 2.5)
				fill.setFill()
				path.fill()
				stroke.setStroke()
				path.lineWidth = 0.75
				path.stroke()
			}
		}
	}

	static func matchingBracketRanges(in text: NSString, cursorLocation: Int) -> (NSRange, NSRange)?
	{
		let length = text.length
		guard length >= 2 else { return nil }
		let openToClose: [unichar: unichar] = [40: 41, 91: 93, 123: 125] // (), [], {}
		let closeToOpen: [unichar: unichar] = [41: 40, 93: 91, 125: 123]
		let candidates = [cursorLocation - 1, cursorLocation]
		for pos in candidates {
			guard pos >= 0, pos < length else { continue }
			let ch = text.character(at: pos)
			if let target = openToClose[ch] {
				var depth = 0
				let limit = min(length, pos + 50_000)
				var i = pos + 1
				while i < limit {
					let c = text.character(at: i)
					if c == ch { depth += 1 }
					else if c == target {
						if depth == 0 { return (NSRange(location: pos, length: 1), NSRange(location: i, length: 1)) }
						depth -= 1
					}
					i += 1
				}
			} else if let target = closeToOpen[ch] {
				var depth = 0
				let limit = max(0, pos - 50_000)
				var i = pos - 1
				while i >= limit {
					let c = text.character(at: i)
					if c == ch { depth += 1 }
					else if c == target {
						if depth == 0 { return (NSRange(location: i, length: 1), NSRange(location: pos, length: 1)) }
						depth -= 1
					}
					i -= 1
				}
			}
		}
		return nil
	}

	weak var minimapView: EditorMinimapView? {
		didSet {
			if minimapView !== oldValue {
				minimapView?.findMatchRanges = highlightedSearchRanges
				if minimapView != nil { refreshSyntaxHighlighting() }
			}
		}
	}
	var highlightedSearchRanges: [NSRange] = [] {
		didSet { minimapView?.findMatchRanges = highlightedSearchRanges }
	}

	override var string: String
	{
		get { super.string }
		set
		{
			super.string = newValue
			refreshSyntaxHighlighting()
		}
	}

	enum ClipboardActionKind
	{
		case copy
		case cut
		case paste
	}

	var syntaxLanguage: EditorLanguage? { didSet { refreshSyntaxHighlighting(); onSyntaxLanguageDidChange?() } }
	var documentURL: URL? { didSet { refreshSyntaxHighlighting(); onSyntaxLanguageDidChange?() } }
	var onSyntaxLanguageDidChange: (() -> Void)?
	var onClipboardAction: ((ClipboardActionKind, String) -> Void)?
	var onInterceptKeyDown: ((NSEvent) -> Bool)?
	private var isHandlingPaste = false
	var effectiveLanguage: EditorLanguage { syntaxLanguage ?? EditorLanguage.detect(url: documentURL) }
	private var syntaxRevision = 0
	private var syntaxWork: DispatchWorkItem?
	private var syntaxPalette: SyntaxPalette?
	private static let syntaxQueue = DispatchQueue(label: "NeoNoto.syntax", qos: .userInitiated)

	private func selectedTextForClipboard() -> String
	{
		let ns = string as NSString
		let parts = selectedRanges.compactMap { value -> String? in
			let clamped = NSIntersectionRange(value.rangeValue, NSRange(location: 0, length: ns.length))
			return clamped.length > 0 ? ns.substring(with: clamped) : nil
		}
		return parts.joined(separator: "\n")
	}

	override func copy(_ sender: Any?)
	{
		let copied = selectedTextForClipboard()
		super.copy(sender)
		if !copied.isEmpty {
			onClipboardAction?(.copy, copied)
		}
	}

	override func cut(_ sender: Any?)
	{
		guard isEditable else { super.cut(sender); return }
		let cutText = selectedTextForClipboard()
		super.cut(sender)
		if !cutText.isEmpty {
			onClipboardAction?(.cut, cutText)
		}
	}

	override func paste(_ sender: Any?)
	{
		guard isEditable, !isHandlingPaste else { super.paste(sender); return }
		isHandlingPaste = true
		defer { isHandlingPaste = false }
		let pasted = NSPasteboard.general.string(forType: .string) ?? ""
		super.paste(sender)
		if !pasted.isEmpty {
			onClipboardAction?(.paste, pasted)
		}
	}

	override func pasteAsPlainText(_ sender: Any?)
	{
		guard isEditable, !isHandlingPaste else { super.pasteAsPlainText(sender); return }
		isHandlingPaste = true
		defer { isHandlingPaste = false }
		let pasted = NSPasteboard.general.string(forType: .string) ?? ""
		super.pasteAsPlainText(sender)
		if !pasted.isEmpty {
			onClipboardAction?(.paste, pasted)
		}
	}

	override func didChangeText()
	{
		super.didChangeText()
		refreshSyntaxHighlighting()
	}

	func configureSyntax(theme: EditorTheme)
	{
		syntaxPalette = theme.syntaxPalette
		insertionPointColor = theme.caretColor
		selectedTextAttributes = [.backgroundColor: theme.selectionBackground, .foregroundColor: theme.editorForeground]
		refreshSyntaxHighlighting()
	}

	func refreshSyntaxHighlighting()
	{
		syntaxRevision += 1
		let revision = syntaxRevision
		syntaxWork?.cancel()
		syntaxWork = nil
		guard let layout = layoutManager else { return }
		let textLength = textStorage?.length ?? 0
		let range = NSRange(location: 0, length: textLength)

		let language = effectiveLanguage
		let palette = syntaxPalette
		let currentTabWidth = Int(tabSize)
		let shouldColorSyntax = language != .plainText && palette != nil && range.length <= SyntaxHighlighter.maximumUTF16Length
		let shouldBuildMinimap = minimapView != nil && minimapView?.isHidden == false

		if !shouldColorSyntax {
			layout.removeTemporaryAttribute(.foregroundColor, forCharacterRange: range)
		}

		guard shouldColorSyntax || shouldBuildMinimap else { return }

		if shouldBuildMinimap, minimapView?.hasSnapshot == false, range.length <= 16_384 {
			minimapView?.updateSnapshot(MinimapSnapshot.build(text: string, tokens: [], language: language, tabWidth: currentTabWidth))
		}

		// Debounce on the main thread before copying the document string to avoid redundant snapshots during bursts.
		let work = DispatchWorkItem { [weak self] in
			guard let self = self, self.syntaxRevision == revision else { return }
			let snapshot = self.string
			Self.syntaxQueue.async { [weak self] in
				let tokens = shouldColorSyntax ? SyntaxHighlighter.tokens(in: snapshot, language: language) : []
				let minimapSnapshot = shouldBuildMinimap
					? MinimapSnapshot.build(text: snapshot, tokens: tokens, language: language, tabWidth: currentTabWidth)
					: nil
				DispatchQueue.main.async { [weak self] in
					guard let self = self, self.syntaxRevision == revision else { return }
					if shouldColorSyntax, let palette = palette, let layout = self.layoutManager {
						let liveLength = self.textStorage?.length ?? 0
						layout.removeTemporaryAttribute(.foregroundColor, forCharacterRange: NSRange(location: 0, length: liveLength))
						for token in tokens {
							let end = NSMaxRange(token.range)
							guard token.range.location >= 0, end <= liveLength else { continue }
							layout.addTemporaryAttributes([.foregroundColor: token.kind.color(in: palette)], forCharacterRange: token.range)
						}
					}
					if let minimapSnapshot = minimapSnapshot {
						self.minimapView?.updateSnapshot(minimapSnapshot)
					}
				}
			}
		}
		syntaxWork = work
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
	}

	func refreshMinimapSnapshot()
	{
		guard let minimap = minimapView, !minimap.isHidden else { return }
		let textLength = textStorage?.length ?? 0
		let language = effectiveLanguage
		let currentTabWidth = Int(tabSize)
		let shouldTokenize = language != .plainText && syntaxPalette != nil && textLength <= SyntaxHighlighter.maximumUTF16Length
		let snapshotText = string

		if !minimap.hasSnapshot, textLength <= 16_384 {
			minimap.updateSnapshot(MinimapSnapshot.build(text: snapshotText, tokens: [], language: language, tabWidth: currentTabWidth))
		}

		let revision = syntaxRevision
		Self.syntaxQueue.async { [weak self] in
			let tokens = shouldTokenize ? SyntaxHighlighter.tokens(in: snapshotText, language: language) : []
			let minimapSnapshot = MinimapSnapshot.build(text: snapshotText, tokens: tokens, language: language, tabWidth: currentTabWidth)
			DispatchQueue.main.async { [weak self] in
				guard let self = self, self.syntaxRevision == revision else { return }
				self.minimapView?.updateSnapshot(minimapSnapshot)
			}
		}
	}

	@MainActor
	func rebuildMinimapSnapshotNow()
	{
		guard let minimap = minimapView else { return }
		let snapshot = string
		let language = effectiveLanguage
		let shouldTokenize = language != .plainText && snapshot.utf16.count <= SyntaxHighlighter.maximumUTF16Length
		let tokens = shouldTokenize ? SyntaxHighlighter.tokens(in: snapshot, language: language) : []
		minimap.updateSnapshot(MinimapSnapshot.build(text: snapshot, tokens: tokens, language: language, tabWidth: Int(tabSize)))
	}

	func languageMenu() -> NSMenu
	{
		let menu = NSMenu(title: "Language")
		let automatic = NSMenuItem(title: "Automatic (\(EditorLanguage.detect(url: documentURL).rawValue))",
			action: #selector(selectSyntaxLanguage(_:)), keyEquivalent: "")
		automatic.target = self
		automatic.tag = -1
		automatic.state = syntaxLanguage == nil ? .on : .off
		menu.addItem(automatic)
		menu.addItem(.separator())
		for (index, language) in EditorLanguage.allCases.enumerated() {
			let item = NSMenuItem(title: language.rawValue, action: #selector(selectSyntaxLanguage(_:)), keyEquivalent: "")
			item.target = self
			item.tag = index
			item.state = syntaxLanguage == language ? .on : .off
			menu.addItem(item)
		}
		if (textStorage?.length ?? 0) > SyntaxHighlighter.maximumUTF16Length {
			menu.addItem(.separator())
			let note = NSMenuItem(title: "Coloring paused for files over 1 million characters", action: nil, keyEquivalent: "")
			note.isEnabled = false
			menu.addItem(note)
		}
		return menu
	}

	@objc func chooseSyntaxLanguage(_ sender: Any?)
	{
		guard let window = window else { return }
		let alert = NSAlert()
		alert.messageText = "Document Language"
		alert.informativeText = "Choose how to color this document. The file remains plain text."
		let popup = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 260, height: 26))
		popup.addItem(withTitle: "Automatic")
		popup.addItems(withTitles: EditorLanguage.allCases.map { $0.rawValue })
		popup.selectItem(at: syntaxLanguage.flatMap { EditorLanguage.allCases.firstIndex(of: $0) }.map { $0 + 1 } ?? 0)
		popup.setAccessibilityLabel("Document language")
		alert.accessoryView = popup
		alert.addButton(withTitle: "Apply")
		alert.addButton(withTitle: "Cancel")
		alert.beginSheetModal(for: window) { [weak self] response in
			guard response == .alertFirstButtonReturn else { return }
			let index = popup.indexOfSelectedItem - 1
			self?.syntaxLanguage = EditorLanguage.allCases.indices.contains(index) ? EditorLanguage.allCases[index] : nil
		}
	}

	@objc private func selectSyntaxLanguage(_ sender: NSMenuItem)
	{
		syntaxLanguage = EditorLanguage.allCases.indices.contains(sender.tag) ? EditorLanguage.allCases[sender.tag] : nil
	}

	override func menu(for event: NSEvent) -> NSMenu?
	{
		guard let menu = super.menu(for: event)?.copy() as? NSMenu else { return nil }
		menu.addItem(.separator())
		let language = NSMenuItem(title: "Language", action: nil, keyEquivalent: "")
		language.submenu = languageMenu()
		menu.addItem(language)
		return menu
	}

	private var tabSize: UInt = 4

	private var metricsTextStorage: MetricsTextStorage?
	{
		return self.textStorage as? MetricsTextStorage
	}

	var textMetrics: StringMetrics?
	{
		return metricsTextStorage?.metrics
	}

	var lineNumbersView: LineNumbersRulerView?
	{
		return enclosingScrollView?.verticalRulerView as? LineNumbersRulerView
	}

	var usesSpacesForTabs: Bool = false
	var keepsIndentationOnNewLines: Bool = false

	var escToLeaveFullScreenMode: WaitStatus = .none

	var invisiblesLayoutManager: EditorLayoutManager?
	{
		return layoutManager as? EditorLayoutManager
	}

	override var textContainerInset: NSSize
	{
		didSet
		{
			invisiblesLayoutManager?.textInset = textContainerInset
			
			// Re-set selected range so that the insertion point is drawn at the right location
			self.selectedRanges = self.selectedRanges
		}
	}

//	override var font: NSFont?
//	{
//		didSet
//		{
//			invisiblesLayoutManager?.updateFontInformation()
//		}
//	}

	var textStorageObserver: TextStorageObserver?
	{
		get
		{
			return metricsTextStorage?.observer
		}

		set
		{
			metricsTextStorage?.observer = newValue
		}
	}

	var showsInvisibleCharacters: Bool
	{
		get { return invisiblesLayoutManager?.drawsInvisibleCharacters ?? false }
		set
		{
			invisiblesLayoutManager?.drawsInvisibleCharacters = newValue
			needsDisplay = true
		}
	}

	var lineNumbersVisible: Bool
	{
		get
		{
			return enclosingScrollView?.rulersVisible ?? false
		}

		set
		{
			guard let scrollView = enclosingScrollView else { return }
			let wasVisible = scrollView.rulersVisible
			guard wasVisible != newValue else { return }
			let oldLeftInset = scrollView.contentView.contentInsets.left
			let oldOrigin = scrollView.contentView.bounds.origin
			let wasAtLeadingEdge = oldOrigin.x <= -oldLeftInset + 1.0

			scrollView.rulersVisible = newValue
			scrollView.tile()

			let newLeftInset = scrollView.contentView.contentInsets.left
			let newRightInset = scrollView.contentView.contentInsets.right
			if !isHorizontallyResizable {
				let usableWidth = max(1, scrollView.contentSize.width - newLeftInset - newRightInset)
				if abs(frame.width - usableWidth) > 0.5 {
					setFrameSize(NSSize(width: usableWidth, height: frame.height))
				}
				let containerWidth = max(1, bounds.width - textContainerInset.width * 2)
				if let container = textContainer, abs(container.containerSize.width - containerWidth) > 0.5 {
					container.containerSize = NSSize(width: containerWidth, height: .greatestFiniteMagnitude)
				}
			}

			let targetOriginX: CGFloat
			if wasAtLeadingEdge || !isHorizontallyResizable {
				targetOriginX = -newLeftInset
			} else {
				targetOriginX = max(-newLeftInset, oldOrigin.x - (newLeftInset - oldLeftInset))
			}

			if abs(scrollView.contentView.bounds.origin.x - targetOriginX) > 0.5 {
				let targetOrigin = NSPoint(x: targetOriginX, y: scrollView.contentView.bounds.origin.y)
				let shouldAnimate = window != nil
					&& window?.inLiveResize == false
					&& !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
					&& ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
				if shouldAnimate {
					NSAnimationContext.runAnimationGroup { context in
						context.duration = 0.16
						context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
						scrollView.contentView.animator().setBoundsOrigin(targetOrigin)
					}
				} else {
					scrollView.contentView.scroll(to: targetOrigin)
				}
				scrollView.reflectScrolledClipView(scrollView.contentView)
			}
			lineNumbersView?.needsDisplay = true
		}
	}

	override func awakeFromNib()
	{
		super.awakeFromNib()

		textContainerInset = NSSize(width: 10.0, height: 10.0)

		let text = string

		let customLayoutManager = EditorLayoutManager()
		customLayoutManager.allowsNonContiguousLayout = true
		self.textContainer?.replaceLayoutManager(customLayoutManager)
		layoutManager?.replaceTextStorage(MetricsTextStorage())

		if let scrollView = self.enclosingScrollView
		{
			let lineNumbersView = LineNumbersRulerView(scrollView: scrollView, orientation: .verticalRuler)
			lineNumbersView.clientView = self

			scrollView.horizontalRulerView = nil
			scrollView.verticalRulerView = lineNumbersView

			scrollView.hasHorizontalRuler = false
			scrollView.hasVerticalRuler = true
		}

		string = text
		setSelectedRange(NSMakeRange(0, 0))
	}

	deinit
	{
		// Break cyclic reference before the text view deallocs
		lineNumbersView?.clientView = nil

		if let scrollView = self.enclosingScrollView
		{
			scrollView.rulersVisible = false
			scrollView.hasVerticalRuler = false
			scrollView.verticalRulerView = nil
		}
	}

	override func viewWillStartLiveResize()
	{
		super.viewWillStartLiveResize()

		invisiblesLayoutManager?.isDrawingPaused = true
	}

	override func viewDidEndLiveResize()
	{
		super.viewDidEndLiveResize()

		invisiblesLayoutManager?.isDrawingPaused = false
		needsDisplay = true
	}

	override func insertTab(_ sender: Any?)
	{
		if effectiveLanguage == .markdown && handleMarkdownListIndent(outdent: false) {
			return
		}
		if usesSpacesForTabs
		{
			insertText(String.init(repeating: " ", count: Int(tabSize)), replacementRange: NSRange(location: NSNotFound, length: 0))
		}
		else
		{
			super.insertTab(sender)
		}
	}

	override func insertBacktab(_ sender: Any?)
	{
		if effectiveLanguage == .markdown && handleMarkdownListIndent(outdent: true) {
			return
		}
		super.insertBacktab(sender)
	}

	func jumpToLine(lineNumber: Int) -> Bool
	{
		var success = false

		let string = self.string as NSString
		var iteratedLines = 1

		string.enumerateSubstrings(in: string.fullRange, options: .byLines)
		{
			(substring, range, enclosingRange, stop: UnsafeMutablePointer<ObjCBool>) in

			if lineNumber == iteratedLines
			{
				self.setSelectedRange(range)
				self.scrollRangeToVisible(range)
				stop.pointee = ObjCBool(true)
				success = true
			}

			iteratedLines += 1
		}

		return success
	}

	override func performKeyEquivalent(with event: NSEvent) -> Bool
	{
		if effectiveLanguage == .markdown, window?.firstResponder === self {
			let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
			if let chars = event.charactersIgnoringModifiers?.lowercased() {
				if mods == .command {
					switch chars {
					case "b": markdownToggleBold(self); return true
					case "i": markdownToggleItalic(self); return true
					case "e": markdownToggleInlineCode(self); return true
					case "k": markdownInsertLink(self); return true
					default: break
					}
				} else if mods == [.command, .shift] {
					switch chars {
					case "x": markdownToggleStrikethrough(self); return true
					case "k": markdownInsertImage(self); return true
					default: break
					}
				}
			}
		}
		return super.performKeyEquivalent(with: event)
	}

	override func keyDown(with event: NSEvent)
	{
		if let intercept = onInterceptKeyDown, intercept(event) {
			return
		}
		let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
		if mods == .option && event.keyCode == UInt16(kVK_UpArrow) {
			moveLinesUp(self)
			return
		}
		if mods == .option && event.keyCode == UInt16(kVK_DownArrow) {
			moveLinesDown(self)
			return
		}
		if effectiveLanguage == .markdown,
		   mods.isEmpty,
		   (event.keyCode == UInt16(kVK_Return) || event.keyCode == UInt16(kVK_ANSI_KeypadEnter)),
		   handleMarkdownSmartReturn() {
			return
		}
		if event.keyCode == UInt16(kVK_Escape) && Preferences.instance.doubleEscToLeaveFullScreen
		{
			switch escToLeaveFullScreenMode
			{
			case .none:
				escToLeaveFullScreenMode = .waiting(timeout: Date().addingTimeInterval(1).timeIntervalSince1970)

			case .waiting(let timeout):
				if Date().timeIntervalSince1970 < timeout
				{
					super.keyDown(with: event)
				}

				escToLeaveFullScreenMode = .none
			}
		}
		else
		{
			super.keyDown(with: event)
		}

		if keepsIndentationOnNewLines && (event.keyCode == UInt16(kVK_Return) || event.keyCode == UInt16(kVK_ANSI_KeypadEnter))
		{
			var newRanges = [NSValue]()
			var insertedChacacters = 0

			for range in selectedRanges.map({ return $0.rangeValue })
			{
				insertedChacacters += insertIndentationMatchingPreviousLineFromLocation(range.location + insertedChacacters)

				newRanges.append(NSValue(range: NSMakeRange(range.location + insertedChacacters, range.length)))
			}

			selectedRanges = newRanges
		}
	}

	func increaseIndentation()
	{
		let mode: IndentMode = Preferences.instance.useSpacesForTabs ? .space(Int(tabSize)) : .tab
		
		undoManager?.beginUndoGrouping()
		
		let previousSelectedRanges = selectedRanges
		
		undoManager?.registerUndo(withTarget: self) { $0.selectedRanges = previousSelectedRanges }
		
		if let ranges = textStorage?.increaseIndentForSelectedRanges(previousSelectedRanges.map { $0.rangeValue },
																	 usingUndoManager: undoManager, mode: mode)
		{
			selectedRanges = ranges.map { NSValue(range: $0) }
		}
		
		undoManager?.endUndoGrouping()
	}

	func decreaseIndentation()
	{
		undoManager?.beginUndoGrouping()
		
		let previousSelectedRanges = selectedRanges
		
		undoManager?.registerUndo(withTarget: self) { $0.selectedRanges = previousSelectedRanges }
		
		if let ranges = textStorage?.decreaseIndentForSelectedRanges(previousSelectedRanges.map { $0.rangeValue },
																	 usingUndoManager: undoManager, tabWidth: Int(tabSize))
		{
			selectedRanges = ranges.map { NSValue(range: $0) }
		}
		
		undoManager?.endUndoGrouping()
	}

	private func insertIndentationMatchingPreviousLineFromLocation(_ location: Int) -> Int
	{
		if let textStorage = self.textStorage
		{
			let string: NSString = textStorage.string as NSString
			let currentLineRange = string.lineRange(for: NSMakeRange(location, 0))

			if currentLineRange.location > 0
			{
				let previousLineRange = string.lineRange(for: NSMakeRange(currentLineRange.location - 1, 0))

				var charCount = 0

				for i in previousLineRange.location ..< NSMaxRange(previousLineRange)
				{
					if string.character(at: i).isSpace() || string.character(at: i).isTab()
					{
						charCount += 1
					}
					else
					{
						break
					}
				}

				let indentationString = string.substring(with: NSMakeRange(previousLineRange.location, charCount))

				textStorage.replaceCharacters(in: NSMakeRange(currentLineRange.location, 0), with: indentationString)

				return charCount
			}
		}

		return 0
	}

	// Has to be updated when font size changes
	func setTabWidth(_ width: UInt)
	{
		tabSize = width
		// Update paragraph style
		let paragraphStyle = (defaultParagraphStyle ?? NSParagraphStyle.default).mutableCopy() as! NSMutableParagraphStyle
		let characterWidth = (font ?? NSFont.systemFont(ofSize: 14)).screenFont(with: .antialiasedRenderingMode).advancement(forGlyph: NSGlyph(" "))

		paragraphStyle.defaultTabInterval = CGFloat(width) * characterWidth.width
		paragraphStyle.tabStops = []
		paragraphStyle.lineSpacing = CGFloat(Preferences.instance.editorLineSpacing)

		defaultParagraphStyle = paragraphStyle

		// Re-render current text with new typing attributes
		var typingAttributes = self.typingAttributes
		typingAttributes[NSAttributedString.Key.paragraphStyle] = paragraphStyle
		self.typingAttributes = typingAttributes

		let textString = self.string as NSString
		let textRange = NSMakeRange(0, textString.length)
		// Layout preferences must not register a text edit or disturb the document's undo history.
		textStorage?.addAttribute(.paragraphStyle, value: paragraphStyle, range: textRange)
	}
}

extension EditorView
{
	enum WaitStatus
	{
		case none
		case waiting(timeout: TimeInterval)
	}

	private func replaceTextInRange(_ range: NSRange, with replacement: String, newSelection: NSRange, actionName: String)
	{
		guard isEditable, let storage = textStorage else { return }
		breakUndoCoalescing()
		undoManager?.beginUndoGrouping()
		defer { undoManager?.endUndoGrouping() }
		let oldSelection = selectedRange()
		undoManager?.registerUndo(withTarget: self) { $0.setSelectedRange(oldSelection) }
		guard shouldChangeText(in: range, replacementString: replacement) else { return }
		storage.replaceCharacters(in: range, with: replacement)
		didChangeText()
		let clampedLoc = min(max(0, newSelection.location), (string as NSString).length)
		let clampedLen = min(max(0, newSelection.length), (string as NSString).length - clampedLoc)
		setSelectedRange(NSRange(location: clampedLoc, length: clampedLen))
		scrollRangeToVisible(NSRange(location: clampedLoc, length: clampedLen))
		undoManager?.setActionName(actionName)
	}

	private func effectiveLineBlockRange(for range: NSRange, in text: NSString) -> NSRange
	{
		var target = range
		if target.length > 0 && NSMaxRange(target) <= text.length && NSMaxRange(target) > target.location {
			let lastChar = text.character(at: NSMaxRange(target) - 1)
			if lastChar == 10 || lastChar == 13 {
				target.length -= 1
			}
		}
		return text.lineRange(for: target)
	}

	@IBAction func moveLinesUp(_ sender: Any?)
	{
		let text = string as NSString
		guard text.length > 0 else { return }
		let sel = selectedRange()
		let blockRange = effectiveLineBlockRange(for: sel, in: text)
		guard blockRange.location > 0 else { return }
		let prevLineRange = text.lineRange(for: NSRange(location: blockRange.location - 1, length: 0))
		let prevLine = text.substring(with: prevLineRange)
		var blockText = text.substring(with: blockRange)
		let blockHadTrailingNewline = blockText.hasSuffix("\n") || blockText.hasSuffix("\r")
		let swapped: String
		if blockHadTrailingNewline {
			swapped = blockText + prevLine
		} else {
			let prevTrimmed = prevLine.replacingOccurrences(of: "\r\n", with: "").replacingOccurrences(of: "\n", with: "").replacingOccurrences(of: "\r", with: "")
			let nl = prevLine.hasSuffix("\r\n") ? "\r\n" : (prevLine.hasSuffix("\r") ? "\r" : "\n")
			blockText += nl
			swapped = blockText + prevTrimmed
		}
		let combined = NSRange(location: prevLineRange.location, length: prevLineRange.length + blockRange.length)
		let offsetInBlock = sel.location - blockRange.location
		let newSel = NSRange(location: prevLineRange.location + offsetInBlock, length: sel.length)
		replaceTextInRange(combined, with: swapped, newSelection: newSel, actionName: "Move Line Up")
	}

	@IBAction func moveLinesDown(_ sender: Any?)
	{
		let text = string as NSString
		guard text.length > 0 else { return }
		let sel = selectedRange()
		let blockRange = effectiveLineBlockRange(for: sel, in: text)
		let blockEnd = NSMaxRange(blockRange)
		guard blockEnd < text.length else { return }
		let nextLineRange = text.lineRange(for: NSRange(location: blockEnd, length: 0))
		var nextLine = text.substring(with: nextLineRange)
		let blockText = text.substring(with: blockRange)
		let nextHadNewline = nextLine.hasSuffix("\n") || nextLine.hasSuffix("\r")
		let swapped: String
		let shiftDelta: Int
		if nextHadNewline {
			swapped = nextLine + blockText
			shiftDelta = (nextLine as NSString).length
		} else {
			let nl = blockText.hasSuffix("\r\n") ? "\r\n" : (blockText.hasSuffix("\r") ? "\r" : "\n")
			let blockWithoutNL = blockText.hasSuffix(nl) ? String(blockText.dropLast(nl.count)) : blockText
			nextLine += nl
			swapped = nextLine + blockWithoutNL
			shiftDelta = (nextLine as NSString).length
		}
		let combined = NSRange(location: blockRange.location, length: blockRange.length + nextLineRange.length)
		let newSel = NSRange(location: sel.location + shiftDelta, length: sel.length)
		replaceTextInRange(combined, with: swapped, newSelection: newSel, actionName: "Move Line Down")
	}

	@IBAction func duplicateLines(_ sender: Any?)
	{
		let text = string as NSString
		let sel = selectedRange()
		let blockRange = effectiveLineBlockRange(for: sel, in: text)
		let blockText = text.substring(with: blockRange)
		let hadNewline = blockText.hasSuffix("\n") || blockText.hasSuffix("\r")
		let insertion: String
		let newSelLoc: Int
		if hadNewline {
			insertion = blockText + blockText
			newSelLoc = sel.location + blockRange.length
		} else {
			let nl = LineEnding.detect(in: string).ending.sequence
			insertion = blockText + nl + blockText
			newSelLoc = sel.location + blockRange.length + (nl as NSString).length
		}
		replaceTextInRange(blockRange, with: insertion, newSelection: NSRange(location: newSelLoc, length: sel.length), actionName: "Duplicate Line")
	}

	private static func lineCommentTokens(for language: EditorLanguage) -> (prefix: String, suffix: String?)
	{
		switch language {
		case .python, .shell, .ruby, .perl, .r, .powershell, .yaml, .toml, .ini, .dockerfile, .makefile, .terraform, .graphql:
			return ("#", nil)
		case .sql, .lua:
			return ("--", nil)
		case .assembly:
			return (";", nil)
		case .latex:
			return ("%", nil)
		case .html, .xml, .markdown:
			return ("<!--", "-->")
		case .css:
			return ("/*", "*/")
		default:
			return ("//", nil)
		}
	}

	@IBAction func toggleComment(_ sender: Any?)
	{
		let text = string as NSString
		let sel = selectedRange()
		let blockRange = effectiveLineBlockRange(for: sel, in: text)
		let blockText = text.substring(with: blockRange)
		let (prefix, suffix) = Self.lineCommentTokens(for: effectiveLanguage)

		var lineSegments: [(content: String, newline: String)] = []
		var pos = 0
		let blockNS = blockText as NSString
		while pos < blockNS.length || (blockNS.length == 0 && lineSegments.isEmpty) {
			let r = blockNS.lineRange(for: NSRange(location: pos, length: 0))
			let raw = blockNS.substring(with: r)
			let nl: String
			if raw.hasSuffix("\r\n") { nl = "\r\n" }
			else if raw.hasSuffix("\n") { nl = "\n" }
			else if raw.hasSuffix("\r") { nl = "\r" }
			else { nl = "" }
			let content = String(raw.dropLast(nl.count))
			lineSegments.append((content, nl))
			pos = NSMaxRange(r)
			if blockNS.length == 0 { break }
		}

		let nonEmpty = lineSegments.filter { !$0.content.trimmingCharacters(in: .whitespaces).isEmpty }
		let allCommented = !nonEmpty.isEmpty && nonEmpty.allSatisfy { seg in
			let trimmed = seg.content.trimmingCharacters(in: .whitespaces)
			if let suffix {
				return trimmed.hasPrefix(prefix) && trimmed.hasSuffix(suffix)
			}
			return trimmed.hasPrefix(prefix)
		}

		let transformed = lineSegments.map { seg -> String in
			let leading = String(seg.content.prefix { $0 == " " || $0 == "\t" })
			let body = String(seg.content.dropFirst(leading.count))
			if body.isEmpty { return seg.content + seg.newline }
			if allCommented {
				var updated = body
				if updated.hasPrefix(prefix + " ") { updated.removeFirst(prefix.count + 1) }
				else if updated.hasPrefix(prefix) { updated.removeFirst(prefix.count) }
				if let suffix {
					let trimmedRight = updated.replacingOccurrences(of: "[ \t]+$", with: "", options: .regularExpression)
					if trimmedRight.hasSuffix(" " + suffix) { updated = String(trimmedRight.dropLast(suffix.count + 1)) }
					else if trimmedRight.hasSuffix(suffix) { updated = String(trimmedRight.dropLast(suffix.count)) }
				}
				return leading + updated + seg.newline
			} else {
				if let suffix {
					return leading + prefix + " " + body + " " + suffix + seg.newline
				}
				return leading + prefix + " " + body + seg.newline
			}
		}.joined()

		let newRange = NSRange(location: blockRange.location, length: (transformed as NSString).length)
		replaceTextInRange(blockRange, with: transformed, newSelection: sel.length > 0 ? newRange : NSRange(location: newRange.location + newRange.length - (lineSegments.last?.newline.utf16.count ?? 0), length: 0), actionName: "Toggle Comment")
	}

	@IBAction func sortSelectedLines(_ sender: Any?)
	{
		transformTargetLines(actionName: "Sort Lines") { lines in
			lines.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
		}
	}

	@IBAction func deduplicateSelectedLines(_ sender: Any?)
	{
		transformTargetLines(actionName: "Remove Duplicate Lines") { lines in
			var seen = Set<String>()
			return lines.filter { seen.insert($0).inserted }
		}
	}

	@IBAction func trimTrailingWhitespace(_ sender: Any?)
	{
		transformTargetLines(actionName: "Trim Trailing Whitespace") { lines in
			lines.map { line in
				var end = line.endIndex
				while end > line.startIndex {
					let prev = line.index(before: end)
					if line[prev] == " " || line[prev] == "\t" { end = prev } else { break }
				}
				return String(line[..<end])
			}
		}
	}

	private func transformTargetLines(actionName: String, transform: ([String]) -> [String])
	{
		let text = string as NSString
		guard text.length > 0 else { return }
		let sel = selectedRange()
		let targetRange = sel.length > 0 ? effectiveLineBlockRange(for: sel, in: text) : NSRange(location: 0, length: text.length)
		let raw = text.substring(with: targetRange)
		let ending = LineEnding.detect(in: string).ending.sequence
		let hadTrailingNewline = raw.hasSuffix("\r\n") || raw.hasSuffix("\n") || raw.hasSuffix("\r")
		let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
		var lines = normalized.components(separatedBy: "\n")
		if hadTrailingNewline && lines.last == "" { lines.removeLast() }
		let updated = transform(lines)
		var result = updated.joined(separator: ending)
		if hadTrailingNewline { result += ending }
		guard result != raw else { return }
		let newSel = sel.length > 0 ? NSRange(location: targetRange.location, length: (result as NSString).length) : NSRange(location: min(sel.location, (result as NSString).length), length: 0)
		replaceTextInRange(targetRange, with: result, newSelection: newSel, actionName: actionName)
	}
}

// MARK: - Markdown Editing & Smart Typing

extension EditorView
{
	@IBAction func markdownToggleBold(_ sender: Any?) { toggleMarkdownInlineWrap(marker: "**", placeholder: "bold", actionName: "Bold") }
	@IBAction func markdownToggleItalic(_ sender: Any?) { toggleMarkdownInlineWrap(marker: "*", placeholder: "italic", actionName: "Italic") }
	@IBAction func markdownToggleStrikethrough(_ sender: Any?) { toggleMarkdownInlineWrap(marker: "~~", placeholder: "strikethrough", actionName: "Strikethrough") }
	@IBAction func markdownToggleInlineCode(_ sender: Any?) { toggleMarkdownInlineWrap(marker: "`", placeholder: "code", actionName: "Inline Code") }
	@IBAction func markdownToggleBulletList(_ sender: Any?) { toggleMarkdownLinePrefix(kind: .bullet) }
	@IBAction func markdownToggleNumberedList(_ sender: Any?) { toggleMarkdownLinePrefix(kind: .numbered) }
	@IBAction func markdownToggleTaskList(_ sender: Any?) { toggleMarkdownLinePrefix(kind: .task) }
	@IBAction func markdownToggleBlockquote(_ sender: Any?) { toggleMarkdownLinePrefix(kind: .blockquote) }

	func markdownDeleteRangeForSlashCommand(_ range: NSRange)
	{
		guard isEditable, let storage = textStorage else { return }
		let clamped = NSIntersectionRange(range, NSRange(location: 0, length: storage.length))
		guard clamped.length > 0 else { return }
		if shouldChangeText(in: clamped, replacementString: "") {
			storage.replaceCharacters(in: clamped, with: "")
			didChangeText()
			setSelectedRange(NSRange(location: clamped.location, length: 0))
		}
	}

	func markdownCurrentLineHeadingLevel() -> Int
	{
		let ns = string as NSString
		guard ns.length > 0 else { return 0 }
		let loc = min(max(0, selectedRange().location), ns.length)
		let lineRange = ns.lineRange(for: NSRange(location: loc, length: 0))
		let line = ns.substring(with: lineRange).trimmingCharacters(in: .whitespaces)
		let hashes = line.prefix { $0 == "#" }.count
		guard hashes >= 1 && hashes <= 6 else { return 0 }
		let after = line.dropFirst(hashes)
		return (after.isEmpty || after.first == " " || after.first == "\t") ? hashes : 0
	}

	func markdownSetHeading(level: Int)
	{
		let clamped = max(0, min(6, level))
		let ns = string as NSString
		let sel = selectedRange()
		let blockRange = effectiveLineBlockRange(for: sel, in: ns)
		let raw = ns.substring(with: blockRange)
		let ending = LineEnding.detect(in: string).ending.sequence
		let hadTrailingNewline = raw.hasSuffix("\r\n") || raw.hasSuffix("\n") || raw.hasSuffix("\r")
		let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
		var lines = normalized.components(separatedBy: "\n")
		if hadTrailingNewline && lines.last == "" { lines.removeLast() }

		let updated = lines.map { line -> String in
			let stripped = stripLeadingHeading(from: line)
			if clamped == 0 { return stripped }
			return String(repeating: "#", count: clamped) + " " + stripped
		}

		var result = updated.joined(separator: ending)
		if hadTrailingNewline { result += ending }
		let resultLen = (result as NSString).length
		let newCaret = blockRange.location + resultLen - (hadTrailingNewline ? (ending as NSString).length : 0)
		let newSel = sel.length > 0 ? NSRange(location: blockRange.location, length: resultLen) : NSRange(location: newCaret, length: 0)
		replaceTextInRange(blockRange, with: result, newSelection: newSel, actionName: clamped == 0 ? "Paragraph" : "Heading \(clamped)")
	}

	@IBAction func markdownInsertLink(_ sender: Any?)
	{
		let ns = string as NSString
		let sel = selectedRange()
		let selected = sel.length > 0 ? ns.substring(with: sel) : ""
		let clipboard = (NSPasteboard.general.string(forType: .string) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
		let clipboardIsURL = clipboard.hasPrefix("http://") || clipboard.hasPrefix("https://")

		let label = selected.isEmpty ? "link text" : selected
		let url = clipboardIsURL ? clipboard : "https://"
		let inserted = "[\(label)](\(url))"

		let newSel: NSRange
		if selected.isEmpty {
			newSel = NSRange(location: sel.location + 1, length: (label as NSString).length)
		} else if !clipboardIsURL {
			let urlStart = sel.location + 1 + (label as NSString).length + 2
			newSel = NSRange(location: urlStart, length: (url as NSString).length)
		} else {
			newSel = NSRange(location: sel.location + (inserted as NSString).length, length: 0)
		}
		replaceTextInRange(sel, with: inserted, newSelection: newSel, actionName: "Insert Link")
	}

	@IBAction func markdownInsertImage(_ sender: Any?)
	{
		let ns = string as NSString
		let sel = selectedRange()
		let selected = sel.length > 0 ? ns.substring(with: sel) : ""
		let alt = selected.isEmpty ? "alt text" : selected
		let path = "image.png"
		let inserted = "![\(alt)](\(path))"
		let newSel: NSRange
		if selected.isEmpty {
			newSel = NSRange(location: sel.location + 2, length: (alt as NSString).length)
		} else {
			let pathStart = sel.location + 2 + (alt as NSString).length + 2
			newSel = NSRange(location: pathStart, length: (path as NSString).length)
		}
		replaceTextInRange(sel, with: inserted, newSelection: newSel, actionName: "Insert Image")
	}

	@IBAction func markdownInsertCodeBlock(_ sender: Any?)
	{
		let ns = string as NSString
		let sel = selectedRange()
		let selected = sel.length > 0 ? ns.substring(with: sel) : ""
		let needsLeadingNewline = sel.location > 0 && ns.character(at: sel.location - 1) != 10
		let lead = needsLeadingNewline ? "\n" : ""
		if selected.isEmpty {
			let inserted = "\(lead)```\n\n```\n"
			let caret = sel.location + (lead as NSString).length + 4
			replaceTextInRange(sel, with: inserted, newSelection: NSRange(location: caret, length: 0), actionName: "Code Block")
		} else {
			let body = selected.hasSuffix("\n") ? selected : selected + "\n"
			let inserted = "\(lead)```\n\(body)```\n"
			let caret = sel.location + (lead as NSString).length + 3
			replaceTextInRange(sel, with: inserted, newSelection: NSRange(location: caret, length: 0), actionName: "Code Block")
		}
	}

	func markdownInsertTable(columns: Int, rows: Int)
	{
		let cols = max(1, min(10, columns))
		let dataRows = max(1, min(20, rows))
		let ns = string as NSString
		let sel = selectedRange()
		let needsLeadingNewline = sel.location > 0 && ns.character(at: sel.location - 1) != 10
		let lead = needsLeadingNewline ? "\n\n" : ""

		let header = "| " + (1...cols).map { "Header \($0)" }.joined(separator: " | ") + " |"
		let sep = "| " + (1...cols).map { _ in "---" }.joined(separator: " | ") + " |"
		let emptyRow = "| " + (1...cols).map { _ in "   " }.joined(separator: " | ") + " |"
		var lines = [header, sep]
		for _ in 0..<dataRows { lines.append(emptyRow) }
		let inserted = lead + lines.joined(separator: "\n") + "\n"

		let firstHeaderStart = sel.location + (lead as NSString).length + 2
		let firstHeaderLen = ("Header 1" as NSString).length
		replaceTextInRange(sel, with: inserted, newSelection: NSRange(location: firstHeaderStart, length: firstHeaderLen), actionName: "Insert Table")
	}

	@IBAction func markdownInsertHorizontalRule(_ sender: Any?)
	{
		let ns = string as NSString
		let sel = selectedRange()
		let needsLeadingNewline = sel.location > 0 && ns.character(at: sel.location - 1) != 10
		let inserted = (needsLeadingNewline ? "\n\n" : "\n") + "---\n\n"
		let caret = sel.location + (inserted as NSString).length
		replaceTextInRange(sel, with: inserted, newSelection: NSRange(location: caret, length: 0), actionName: "Horizontal Rule")
	}

	private func toggleMarkdownInlineWrap(marker: String, placeholder: String, actionName: String)
	{
		let ns = string as NSString
		let sel = selectedRange()
		let mLen = (marker as NSString).length

		if sel.length == 0 {
			let inserted = marker + placeholder + marker
			let newSel = NSRange(location: sel.location + mLen, length: (placeholder as NSString).length)
			replaceTextInRange(sel, with: inserted, newSelection: newSel, actionName: actionName)
			return
		}

		let selectedText = ns.substring(with: sel)
		// Case 1: selection itself starts and ends with marker -> unwrap
		if selectedText.count >= marker.count * 2 && selectedText.hasPrefix(marker) && selectedText.hasSuffix(marker) {
			let inner = String(selectedText.dropFirst(marker.count).dropLast(marker.count))
			replaceTextInRange(sel, with: inner, newSelection: NSRange(location: sel.location, length: (inner as NSString).length), actionName: actionName)
			return
		}

		// Case 2: characters immediately outside selection match marker -> unwrap
		if sel.location >= mLen && NSMaxRange(sel) + mLen <= ns.length {
			let before = ns.substring(with: NSRange(location: sel.location - mLen, length: mLen))
			let after = ns.substring(with: NSRange(location: NSMaxRange(sel), length: mLen))
			if before == marker && after == marker {
				let outerRange = NSRange(location: sel.location - mLen, length: sel.length + mLen * 2)
				replaceTextInRange(outerRange, with: selectedText, newSelection: NSRange(location: outerRange.location, length: sel.length), actionName: actionName)
				return
			}
		}

		// Wrap selection
		let wrapped = marker + selectedText + marker
		replaceTextInRange(sel, with: wrapped, newSelection: NSRange(location: sel.location + mLen, length: sel.length), actionName: actionName)
	}

	private enum MarkdownLinePrefixKind
	{
		case bullet, numbered, task, blockquote
		var actionName: String {
			switch self {
			case .bullet: return "Bullet List"
			case .numbered: return "Numbered List"
			case .task: return "Task List"
			case .blockquote: return "Blockquote"
			}
		}
	}

	private func toggleMarkdownLinePrefix(kind: MarkdownLinePrefixKind)
	{
		let ns = string as NSString
		let sel = selectedRange()
		let blockRange = effectiveLineBlockRange(for: sel, in: ns)
		let raw = ns.substring(with: blockRange)
		let ending = LineEnding.detect(in: string).ending.sequence
		let hadTrailingNewline = raw.hasSuffix("\r\n") || raw.hasSuffix("\n") || raw.hasSuffix("\r")
		let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
		var lines = normalized.components(separatedBy: "\n")
		if hadTrailingNewline && lines.last == "" { lines.removeLast() }

		let nonEmpty = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
		let allMatch = !nonEmpty.isEmpty && nonEmpty.allSatisfy { lineMatchesPrefix($0, kind: kind) }

		var numberCounter = 1
		let updated = lines.map { line -> String in
			let trimmed = line.trimmingCharacters(in: .whitespaces)
			if trimmed.isEmpty && lines.count > 1 { return line }
			let indent = String(line.prefix { $0 == " " || $0 == "\t" })
			let body = String(line.dropFirst(indent.count))
			if allMatch {
				return indent + stripMarkdownPrefix(body, kind: kind)
			}
			let cleanBody = (kind == .blockquote) ? body : stripAnyListPrefix(body)
			switch kind {
			case .bullet: return "\(indent)- \(cleanBody)"
			case .task: return "\(indent)- [ ] \(cleanBody)"
			case .blockquote: return "\(indent)> \(cleanBody)"
			case .numbered:
				let item = "\(indent)\(numberCounter). \(cleanBody)"
				numberCounter += 1
				return item
			}
		}

		var result = updated.joined(separator: ending)
		if hadTrailingNewline { result += ending }
		let resultLen = (result as NSString).length
		let newCaret = blockRange.location + resultLen - (hadTrailingNewline ? (ending as NSString).length : 0)
		let newSel = sel.length > 0 ? NSRange(location: blockRange.location, length: resultLen) : NSRange(location: newCaret, length: 0)
		replaceTextInRange(blockRange, with: result, newSelection: newSel, actionName: kind.actionName)
	}

	private func lineMatchesPrefix(_ line: String, kind: MarkdownLinePrefixKind) -> Bool
	{
		let body = line.trimmingCharacters(in: .whitespaces)
		switch kind {
		case .task:
			return body.range(of: "^[-*+] \\[[ xX]\\] ", options: .regularExpression) != nil
		case .bullet:
			if body.range(of: "^[-*+] \\[[ xX]\\] ", options: .regularExpression) != nil { return false }
			return body.range(of: "^[-*+] ", options: .regularExpression) != nil
		case .numbered:
			return body.range(of: "^\\d+[.)] ", options: .regularExpression) != nil
		case .blockquote:
			return body.hasPrefix("> ") || body == ">"
		}
	}

	private func stripMarkdownPrefix(_ body: String, kind: MarkdownLinePrefixKind) -> String
	{
		switch kind {
		case .task:
			return body.replacingOccurrences(of: "^[-*+] \\[[ xX]\\] ", with: "", options: .regularExpression)
		case .bullet:
			return body.replacingOccurrences(of: "^[-*+] ", with: "", options: .regularExpression)
		case .numbered:
			return body.replacingOccurrences(of: "^\\d+[.)] ", with: "", options: .regularExpression)
		case .blockquote:
			if body.hasPrefix("> ") { return String(body.dropFirst(2)) }
			if body.hasPrefix(">") { return String(body.dropFirst(1)) }
			return body
		}
	}

	private func stripAnyListPrefix(_ body: String) -> String
	{
		var s = body
		s = s.replacingOccurrences(of: "^[-*+] \\[[ xX]\\] ", with: "", options: .regularExpression)
		s = s.replacingOccurrences(of: "^[-*+] ", with: "", options: .regularExpression)
		s = s.replacingOccurrences(of: "^\\d+[.)] ", with: "", options: .regularExpression)
		return s
	}

	private func stripLeadingHeading(from line: String) -> String
	{
		line.replacingOccurrences(of: "^#{1,6}[ \t]+", with: "", options: .regularExpression)
	}

	private func handleMarkdownListIndent(outdent: Bool) -> Bool
	{
		let ns = string as NSString
		let sel = selectedRange()
		guard sel.length == 0 else { return false }
		let lineRange = ns.lineRange(for: NSRange(location: sel.location, length: 0))
		let line = ns.substring(with: lineRange)
		let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
		let isListLine = trimmed.range(of: "^(?:[-*+] |\\d+[.)] )", options: .regularExpression) != nil
		guard isListLine else { return false }
		if outdent { decreaseIndentation() } else { increaseIndentation() }
		return true
	}

	private func handleMarkdownSmartReturn() -> Bool
	{
		let ns = string as NSString
		let sel = selectedRange()
		guard sel.length == 0 else { return false }
		let lineRange = ns.lineRange(for: NSRange(location: sel.location, length: 0))
		var contentEnd = NSMaxRange(lineRange)
		while contentEnd > lineRange.location {
			let ch = ns.character(at: contentEnd - 1)
			if ch == 10 || ch == 13 { contentEnd -= 1 } else { break }
		}
		// Only smart-continue when caret is at end of the line
		guard sel.location == contentEnd else { return false }
		let lineText = ns.substring(with: NSRange(location: lineRange.location, length: contentEnd - lineRange.location))

		// 1. Task list item: - [ ] or - [x]
		if let match = firstRegexMatch("^([ \t]*)([-*+])[ \t]+\\[[ xX]\\][ \t]*(.*)$", in: lineText) {
			let indent = match[1]
			let bullet = match[2]
			let rest = match[3]
			if rest.trimmingCharacters(in: .whitespaces).isEmpty {
				replaceTextInRange(NSRange(location: lineRange.location, length: contentEnd - lineRange.location), with: "", newSelection: NSRange(location: lineRange.location, length: 0), actionName: "Clear List Item")
			} else {
				let next = "\n\(indent)\(bullet) [ ] "
				replaceTextInRange(sel, with: next, newSelection: NSRange(location: sel.location + (next as NSString).length, length: 0), actionName: "New Task Item")
			}
			return true
		}

		// 2. Unordered list item: - / * / +
		if let match = firstRegexMatch("^([ \t]*)([-*+])[ \t]+(.*)$", in: lineText) {
			let indent = match[1]
			let bullet = match[2]
			let rest = match[3]
			if rest.trimmingCharacters(in: .whitespaces).isEmpty {
				replaceTextInRange(NSRange(location: lineRange.location, length: contentEnd - lineRange.location), with: "", newSelection: NSRange(location: lineRange.location, length: 0), actionName: "Clear List Item")
			} else {
				let next = "\n\(indent)\(bullet) "
				replaceTextInRange(sel, with: next, newSelection: NSRange(location: sel.location + (next as NSString).length, length: 0), actionName: "New List Item")
			}
			return true
		}

		// 3. Ordered list item: 1. / 1)
		if let match = firstRegexMatch("^([ \t]*)(\\d+)([.)])[ \t]+(.*)$", in: lineText) {
			let indent = match[1]
			let number = (Int(match[2]) ?? 1) + 1
			let delim = match[3]
			let rest = match[4]
			if rest.trimmingCharacters(in: .whitespaces).isEmpty {
				replaceTextInRange(NSRange(location: lineRange.location, length: contentEnd - lineRange.location), with: "", newSelection: NSRange(location: lineRange.location, length: 0), actionName: "Clear List Item")
			} else {
				let next = "\n\(indent)\(number)\(delim) "
				replaceTextInRange(sel, with: next, newSelection: NSRange(location: sel.location + (next as NSString).length, length: 0), actionName: "New List Item")
			}
			return true
		}

		// 4. Blockquote: > ...
		if let match = firstRegexMatch("^([ \t]*>)[ \t]?(.*)$", in: lineText) {
			let prefix = match[1]
			let rest = match[2]
			if rest.trimmingCharacters(in: .whitespaces).isEmpty {
				replaceTextInRange(NSRange(location: lineRange.location, length: contentEnd - lineRange.location), with: "", newSelection: NSRange(location: lineRange.location, length: 0), actionName: "Clear Blockquote")
			} else {
				let next = "\n\(prefix) "
				replaceTextInRange(sel, with: next, newSelection: NSRange(location: sel.location + (next as NSString).length, length: 0), actionName: "Continue Blockquote")
			}
			return true
		}

		return false
	}

	private func firstRegexMatch(_ pattern: String, in text: String) -> [String]? {
		guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
		let ns = text as NSString
		guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
		return (0..<match.numberOfRanges).map { idx in
			let r = match.range(at: idx)
			return r.location != NSNotFound ? ns.substring(with: r) : ""
		}
	}
}
