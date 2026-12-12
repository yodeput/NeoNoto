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
			layout.ensureLayout(for: container)
			let length = (string as NSString).length
			let location = min(selectedRange().location, length)
			var line: NSRect
			if location == length && !layout.extraLineFragmentRect.isEmpty {
				line = layout.extraLineFragmentRect
			} else if length > 0 {
				let glyph = layout.glyphIndexForCharacter(at: min(location, length - 1))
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

	var syntaxLanguage: EditorLanguage? { didSet { refreshSyntaxHighlighting() } }
	var documentURL: URL? { didSet { refreshSyntaxHighlighting() } }
	var effectiveLanguage: EditorLanguage { syntaxLanguage ?? EditorLanguage.detect(url: documentURL) }
	private var syntaxRevision = 0
	private var syntaxWork: DispatchWorkItem?
	private var syntaxPalette: SyntaxPalette?
	private static let syntaxQueue = DispatchQueue(label: "NeoNoto.syntax", qos: .userInitiated)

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
		guard let layout = layoutManager else { return }
		let range = NSRange(location: 0, length: (string as NSString).length)
		layout.removeTemporaryAttribute(.foregroundColor, forCharacterRange: range)

		let snapshot = string
		let language = effectiveLanguage
		let palette = syntaxPalette
		let currentTabWidth = Int(tabSize)
		let shouldColorSyntax = language != .plainText && palette != nil && range.length <= SyntaxHighlighter.maximumUTF16Length
		let hasMinimap = minimapView != nil

		if hasMinimap, minimapView?.hasSnapshot == false, range.length <= 16_384 {
			minimapView?.updateSnapshot(MinimapSnapshot.build(text: snapshot, tokens: [], language: language, tabWidth: currentTabWidth))
		}

		guard shouldColorSyntax || hasMinimap else { return }
		// Swift's value snapshot is passed off-thread; AppKit stays on the main thread.
		let work = DispatchWorkItem { [weak self] in
			let tokens = shouldColorSyntax ? SyntaxHighlighter.tokens(in: snapshot, language: language) : []
			let minimapSnapshot = hasMinimap
				? MinimapSnapshot.build(text: snapshot, tokens: tokens, language: language, tabWidth: currentTabWidth)
				: nil
			DispatchQueue.main.async { [weak self] in
				guard let self = self, self.syntaxRevision == revision else { return }
				if shouldColorSyntax, let palette = palette, let layout = self.layoutManager {
					for token in tokens {
						layout.addTemporaryAttributes([.foregroundColor: token.kind.color(in: palette)], forCharacterRange: token.range)
					}
				}
				if let minimapSnapshot = minimapSnapshot {
					self.minimapView?.updateSnapshot(minimapSnapshot)
				}
			}
		}
		syntaxWork = work
		Self.syntaxQueue.asyncAfter(deadline: .now() + 0.15, execute: work)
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
		if string.utf16.count > SyntaxHighlighter.maximumUTF16Length {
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

		self.textContainer?.replaceLayoutManager(EditorLayoutManager())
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
		if usesSpacesForTabs
		{
			insertText(String.init(repeating: " ", count: Int(tabSize)), replacementRange: NSRange(location: NSNotFound, length: 0))
		}
		else
		{
			super.insertTab(sender)
		}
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

	override func keyDown(with event: NSEvent)
	{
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
}
