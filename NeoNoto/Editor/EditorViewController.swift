//
//  EditorViewController.swift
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
import WebKit
import UniformTypeIdentifiers

class EditorViewController: NSViewController
{
	fileprivate var infoBarController: InfoBar? = nil

	private var infoBarConstraints: [NSLayoutConstraint]? = nil
	internal var currentInfoBarController: InfoBar?
	{
		return infoBarController
	}

	private let hudBottomClearance: CGFloat = 52.0
	private var topBarOverlayHeight: CGFloat = 0
	private(set) var minimapView: EditorMinimapView?
	private(set) var minimapCalloutView: MinimapCalloutView?
	private var scrollViewTrailingConstraint: NSLayoutConstraint?
	private var minimapTrailingConstraint: NSLayoutConstraint?
	private var isAnimatingMinimap = false
	private var minimapAnimationGeneration = 0

	var isMinimapVisible: Bool
	{
		guard let minimap = minimapView else { return false }
		return !minimap.isHidden
	}

	func setTopBarOverlayHeight(_ height: CGFloat)
	{
		guard topBarOverlayHeight != height else { return }
		topBarOverlayHeight = height
		updateScrollViewInsets()
	}

	override func viewDidLayout()
	{
		super.viewDidLayout()
		if markdownPreviewMode == .editor {
			if !isAnimatingMinimap {
				updateMinimapLayout()
			}
		} else {
			updateMarkdownLayout()
		}
		updateScrollViewInsets()
		updateHUDResponsiveLayout()
		updateHUDCaretProximity()
	}
	weak var document: Document?
	var onContentDidGrow: (() -> Void)?
	var onMarkdownModeDidChange: (() -> Void)?
	var onSyntaxLanguageUpdated: (() -> Void)?
	private(set) var markdownPreviewMode: MarkdownPreviewMode = .editor
	var isMarkdownDocument: Bool { textView?.effectiveLanguage == .markdown }
	private var markdownSplitRatio: CGFloat = 0.5
	private var markdownPreviewContainer: MarkdownPreviewContainerView?
	private var markdownSplitDivider: MarkdownSplitDividerView?
	private var markdownPreviewLeadingConstraint: NSLayoutConstraint?
	private var markdownRenderWorkItem: DispatchWorkItem?
	private var markdownScrollSyncWorkItem: DispatchWorkItem?
	private var markdownLineStartOffsets: [Int] = [0]
	private var markdownLineOffsetsDirty = true
	private var lastEditorScrollSyncTime: CFAbsoluteTime = 0
	private var lastPreviewDrivenScrollTime: CFAbsoluteTime = 0
	private var isApplyingPreviewScrollToEditor = false
	private var markdownFormatBar: MarkdownFormatBarView?
	private var markdownFormatBarTopConstraint: NSLayoutConstraint?
	private var markdownSlashMenu: MarkdownSlashMenuView?
	private var markdownSlashTriggerRange: NSRange?
	private var markdownSelectionPill: MarkdownSelectionPillView?
	private var markdownSelectionPillWorkItem: DispatchWorkItem?
	private var markdownPDFExporter: MarkdownPDFExportRunner?
	private var contentGrowWorkItem: DispatchWorkItem?
	private var lastAppliedPreviewTopInset: CGFloat = -1
	private var lastAppliedPreviewBottomInset: CGFloat = -1
	private var savedScrollOrigin: NSPoint?
	private var savedSelection: [NSValue]?
	private var scrollBoundsObserver: NSObjectProtocol?
	private var scrollerStyleObserver: NSObjectProtocol?
	private var undoObservers: [NSObjectProtocol] = []
	private var pendingUndoActionName: String = ""
	private var pendingRedoActionName: String = ""
	private var actionToastView: EditorActionToastView?
	private var actionToastBottomConstraint: NSLayoutConstraint?
	private var toastDismissWorkItem: DispatchWorkItem?
	private var toastGeneration = 0
	private var lastToastCoalesceKey: String?
	private var lastToastRepeatCount = 0
	private var lastToastTimestamp: CFAbsoluteTime = 0
	private var editorPane: NSView { view }

	@IBOutlet var textView: EditorView!
	@IBOutlet var textEditorBottomConstraint: NSLayoutConstraint!

	fileprivate var characterCount: Int = 0
	{
		didSet { refreshDisplayedMetrics() }
	}

	fileprivate var wordsCount: Int = 0
	{
		didSet { refreshDisplayedMetrics() }
	}

	fileprivate var linesCount: Int = 1
	{
		didSet { refreshDisplayedMetrics() }
	}

	private let observedPreferences = [
			"editorFont", "editorThemeName", "smartSubstitutionsOn", "spellingCheckerOn", "tabSize", "useSpacesForTabs",
			"infoBarMode", "hudAlignment", "countWhitespacesInTotalCharacters", "showsInvisibles", "keepIndentationOnNewLines",
			"wrapsLines", "editorLineSpacing", "editorMargin", "highlightsCurrentLine", "pageGuideColumn", "autoshowLineNumbers", "showsMinimap", "showsMarkdownToolbar"
	]

	private var observedTheme: ConcreteEditorTheme?

	private let observedThemeSettings = [
			"editorBackground", "editorForeground", "lineNumbersBackground", "lineNumbersForeground", "syntaxPaletteVersion", "willDeallocate"
	]

	var text: String
	{
		get
		{
			return textView.string
		}

		set
		{
			textView.string = newValue
			textView.refreshSyntaxHighlighting()
		}
	}

	internal func setup(_ document: Document)
	{
		self.document = document
		_ = view
		for observedPreference in observedPreferences
		{
			Preferences.instance.addObserver(self, forKeyPath: observedPreference, options: .new, context: nil)
		}

		textView.minSize = .zero
		textView.documentURL = document.fileURL
		textView.onSyntaxLanguageDidChange = { [weak self] in
			guard let self else { return }
			if let bar = self.infoBarController as? InteractiveInfoBar {
				bar.setLanguage(self.textView.effectiveLanguage.rawValue)
			}
			if !self.isMarkdownDocument && self.markdownPreviewMode != .editor {
				self.setMarkdownPreviewMode(.editor)
			}
			if !self.isMarkdownDocument {
				self.dismissMarkdownPopups()
			}
			self.updateMarkdownFormatBarVisibility()
			self.onSyntaxLanguageUpdated?()
		}
		textView.onInterceptKeyDown = { [weak self] event in
			self?.handleMarkdownSlashMenuKeyDown(event) ?? false
		}
		textView.onClipboardAction = { [weak self] kind, text in
			switch kind {
			case .copy: self?.showActionFeedback(.copy(text: text))
			case .cut: self?.showActionFeedback(.cut(text: text))
			case .paste: self?.showActionFeedback(.paste(text: text))
			}
		}
		setupUndoFeedbackObservers(for: document)
		if let menu = NSApp.mainMenu?.items.first(where: { $0.title == "View" })?.submenu,
			!menu.items.contains(where: { $0.action == #selector(EditorView.chooseSyntaxLanguage(_:)) }) {
			menu.addItem(.separator())
			menu.addItem(NSMenuItem(title: "Document Language…", action: #selector(EditorView.chooseSyntaxLanguage(_:)), keyEquivalent: ""))
		}
		if let editMenu = NSApp.mainMenu?.items.first(where: { $0.title == "Edit" })?.submenu,
			!editMenu.items.contains(where: { $0.title == "Lines" }) {
			editMenu.addItem(.separator())
			let linesMenuItem = NSMenuItem(title: "Lines", action: nil, keyEquivalent: "")
			let linesMenu = NSMenu(title: "Lines")

			let moveUp = NSMenuItem(title: "Move Line Up", action: #selector(EditorView.moveLinesUp(_:)), keyEquivalent: String(UnicodeScalar(NSUpArrowFunctionKey)!))
			moveUp.keyEquivalentModifierMask = [.option]
			linesMenu.addItem(moveUp)

			let moveDown = NSMenuItem(title: "Move Line Down", action: #selector(EditorView.moveLinesDown(_:)), keyEquivalent: String(UnicodeScalar(NSDownArrowFunctionKey)!))
			moveDown.keyEquivalentModifierMask = [.option]
			linesMenu.addItem(moveDown)

			let duplicate = NSMenuItem(title: "Duplicate Line", action: #selector(EditorView.duplicateLines(_:)), keyEquivalent: "d")
			duplicate.keyEquivalentModifierMask = [.command, .shift]
			linesMenu.addItem(duplicate)

			let comment = NSMenuItem(title: "Toggle Comment", action: #selector(EditorView.toggleComment(_:)), keyEquivalent: "/")
			comment.keyEquivalentModifierMask = [.command]
			linesMenu.addItem(comment)

			linesMenu.addItem(.separator())
			linesMenu.addItem(NSMenuItem(title: "Sort Lines", action: #selector(EditorView.sortSelectedLines(_:)), keyEquivalent: ""))
			linesMenu.addItem(NSMenuItem(title: "Remove Duplicate Lines", action: #selector(EditorView.deduplicateSelectedLines(_:)), keyEquivalent: ""))
			linesMenu.addItem(NSMenuItem(title: "Trim Trailing Whitespace", action: #selector(EditorView.trimTrailingWhitespace(_:)), keyEquivalent: ""))

			linesMenuItem.submenu = linesMenu
			editMenu.addItem(linesMenuItem)
		}

		self.setupMinimap()
		self.setupInfoBar()

		if let scrollView = textView.enclosingScrollView {
			scrollView.scrollerStyle = .overlay
			scrollView.autohidesScrollers = true
			scrollerStyleObserver = NotificationCenter.default.addObserver(
				forName: NSScroller.preferredScrollerStyleDidChangeNotification,
				object: nil,
				queue: .main
			) { [weak scrollView] _ in
				scrollView?.scrollerStyle = .overlay
				scrollView?.autohidesScrollers = true
			}
			let clipView = scrollView.contentView
			clipView.postsBoundsChangedNotifications = true
			scrollBoundsObserver = NotificationCenter.default.addObserver(
				forName: NSView.boundsDidChangeNotification,
				object: clipView,
				queue: .main
			) { [weak self] _ in
				self?.updateHUDCaretProximity()
				self?.scheduleMarkdownScrollSync()
				self?.dismissMarkdownPopups()
			}
		}

		updateEditorFont()
		updateEditorColors()
		updateMarkdownFormatBarVisibility()
		updateEditorSubstitutions()
		updateEditorSpellingCheck()
		updateEditorInvisibles()
		updateEditorTabSize()
		updateEditorSpacesForTabsOption()
		updateEditorKeepIndentsSetting()
		setupThemeObserver()
		updateEditorLayout()

		textView.invisiblesLayoutManager?.editorLayoutManagerDataSource = self
		textView.lineNumbersVisible = Preferences.instance.autoshowLineNumbers
		textView.delegate = self
		textView.undoManager?.removeAllActions()
		textView.textStorageObserver = self
	}

	deinit
	{
		toastDismissWorkItem?.cancel()
		contentGrowWorkItem?.cancel()
		markdownRenderWorkItem?.cancel()
		markdownScrollSyncWorkItem?.cancel()
		markdownSelectionPillWorkItem?.cancel()
		if let observer = scrollBoundsObserver {
			NotificationCenter.default.removeObserver(observer)
		}
		if let observer = scrollerStyleObserver {
			NotificationCenter.default.removeObserver(observer)
		}
		undoObservers.forEach(NotificationCenter.default.removeObserver)

		for observedPreference in observedPreferences
		{
			Preferences.instance.removeObserver(self, forKeyPath: observedPreference)
		}

		removeThemeObserver()
	}

	@IBAction func jumpToALine(_ sender: Any?)
	{
		let alert = NSAlert()
		alert.alertStyle = .informational
		alert.messageText = "Go to line:"
		alert.addButton(withTitle: "Go")
		alert.addButton(withTitle: "Cancel")

		let textField = NSTextField()
		textField.frame = NSMakeRect(0, 0, 90, 22)
		alert.accessoryView = textField

		alert.beginSheetModal(for: view.window!)
		{
			response in

			if response == .alertFirstButtonReturn
			{
				if !self.textView.jumpToLine(lineNumber: textField.integerValue)
				{
					let warning = NSAlert()
					warning.alertStyle = .warning
					warning.messageText = "No such line “\(textField.stringValue)”."
					warning.addButton(withTitle: "OK")

					warning.beginSheetModal(for: self.view.window!)
				}
			}
		}

		alert.window.makeFirstResponder(textField)
	}

	@IBAction func toggleShowInvisibles(_ sender: Any?)
	{
		Preferences.instance.showsInvisibles.flip()
	}

	@IBAction func toggleLineNumbers(_ sender: Any?)
	{
		textView.lineNumbersVisible.flip()

		Preferences.instance.autoshowLineNumbers = textView.lineNumbersVisible
	}

	@IBAction func toggleMinimap(_ sender: Any?)
	{
		Preferences.instance.showsMinimap.flip()
	}

	@IBAction func copyDocumentStatToPasteboard(_ sender: Any?)
	{
		let pasteboard = NSPasteboard.general

		switch (sender as? NSMenuItem)?.tag
		{
		case .some(1):
			pasteboard.clearContents()
			pasteboard.writeObjects([NSString(string: "\(characterCount)")])

		case .some(2):
			pasteboard.clearContents()
			pasteboard.writeObjects([NSString(string: "\(wordsCount)")])

		case .some(3):
			pasteboard.clearContents()
			pasteboard.writeObjects([NSString(string: "\(linesCount)")])

		default:
			break
		}
	}

	private func setupThemeObserver()
	{
		let theme = Preferences.instance.editorTheme as? ConcreteEditorTheme
		guard observedTheme !== theme else { return }
		removeThemeObserver()
		observedTheme = theme
		for themeSetting in observedThemeSettings {
			theme?.addObserver(self, forKeyPath: themeSetting, options: .new, context: nil)
		}
	}

	private func removeThemeObserver()
	{
		guard let theme = observedTheme else { return }
		observedTheme = nil
		for themeSetting in observedThemeSettings {
			theme.removeObserver(self, forKeyPath: themeSetting)
		}
	}

	private func setupInfoBar()
	{
		if let infoBarConstraints = self.infoBarConstraints
		{
			NSLayoutConstraint.deactivate(infoBarConstraints)
			self.infoBarConstraints = nil
		}

		if let viewController = infoBarController as? NSViewController
		{
			viewController.view.removeFromSuperview()
			self.infoBarController = nil
		}

		switch Preferences.instance.infoBarMode
		{
		case .hud:
			let hudController = HUDInfoBarController.make()
			let infoBar = hudController.view

			if let contentView = Optional(self.editorPane)
			{
				infoBar.translatesAutoresizingMaskIntoConstraints = false
				contentView.addSubview(infoBar)

				let alignTrailing = Preferences.instance.hudAlignment == 1
				let constraints: [NSLayoutConstraint]
				if alignTrailing {
					constraints = [
						infoBar.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -16.0),
						infoBar.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16.0),
						infoBar.leadingAnchor.constraint(greaterThanOrEqualTo: contentView.leadingAnchor, constant: 16.0)
					]
				} else {
					constraints = [
						infoBar.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -16.0),
						infoBar.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
						infoBar.leadingAnchor.constraint(greaterThanOrEqualTo: contentView.leadingAnchor, constant: 16.0),
						infoBar.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -16.0)
					]
				}

				infoBarConstraints = constraints

				NSLayoutConstraint.activate(constraints)

				configureInteractiveInfoBar(hudController)
				self.infoBarController = hudController

				textEditorBottomConstraint.constant = 0
			}

		case .status:
			let statusController = StatusInfoBarController.make()
			let infoBar = statusController.view

			if let contentView = Optional(self.editorPane)
			{
				infoBar.translatesAutoresizingMaskIntoConstraints = false
				contentView.addSubview(infoBar)

				var constraints = NSLayoutConstraint.constraints(withVisualFormat: "V:[infoBar]-0-|",
																 metrics: nil,
																 views: ["infoBar": infoBar])

				constraints.append(contentsOf: NSLayoutConstraint.constraints(withVisualFormat: "H:|-0-[infoBar]-0-|",
																			  metrics: nil,
																			  views: ["infoBar": infoBar]))

				infoBarConstraints = constraints

				NSLayoutConstraint.activate(constraints)

				configureInteractiveInfoBar(statusController)
				self.infoBarController = statusController

				textEditorBottomConstraint.constant = 26.0
			}

		default:
			textEditorBottomConstraint.constant = 0
			break
		}

		updateEditorInsets()
		updateEditorColors()
		updateDocumentMetrics()
		updateHUDCursorAndSelection()
		updateHUDResponsiveLayout()
		updateHUDCaretProximity()
		actionToastBottomConstraint?.constant = -actionToastBaseBottomOffset

		infoBarController?.setEncoding(document?.encoding.description ?? "<error>")
	}

	fileprivate func updateDocumentMetrics()
	{
		let string = textView.string
		let metrics = string.metrics

		self.wordsCount = metrics.words
		self.characterCount = Preferences.instance.countWhitespacesInTotalCharacters ? metrics.allCharacters : metrics.chars
		self.linesCount = metrics.lines
	}

	override func observeValue(forKeyPath keyPath: String?,
							   of object: Any?,
							   change: [NSKeyValueChangeKey: Any]?,
							   context: UnsafeMutableRawPointer?)
	{
		textView.undoManager?.disableUndoRegistration()

		if object is Preferences
		{
			switch keyPath
			{
			case .some("editorFont"):
				updateEditorFont()

			case .some("editorThemeName"):
				updateEditorColors()
				setupThemeObserver()

			case .some("wrapsLines"), .some("editorLineSpacing"), .some("editorMargin"),
				.some("highlightsCurrentLine"), .some("pageGuideColumn"):
				updateEditorLayout()

			case .some("autoshowLineNumbers"):
				textView.lineNumbersVisible = Preferences.instance.autoshowLineNumbers

			case .some("showsMinimap"):
				updateMinimapLayout(animated: true)

			case .some("showsMarkdownToolbar"):
				updateMarkdownFormatBarVisibility()

			case .some("smartSubstitutionsOn"):
				updateEditorSubstitutions()

			case .some("spellingCheckerOn"):
				updateEditorSpellingCheck()

			case .some("tabSize"):
				updateEditorTabSize()

			case .some("useSpacesForTabs"):
				updateEditorSpacesForTabsOption()

			case .some("infoBarMode"), .some("hudAlignment"):
				setupInfoBar()

			case .some("countWhitespacesInTotalCharacters"):
				updateDocumentMetrics()

			case .some("showsInvisibles"):
				updateEditorInvisibles()

			case .some("keepIndentationOnNewLines"):
				updateEditorKeepIndentsSetting()

			default:
				break
			}
		}
		else if object is EditorTheme
		{
			switch keyPath
			{
			case .some("willDeallocate"):
				removeThemeObserver()

			case .some(_):
				updateEditorColors()

			default:
				break
			}
		}
		textView.undoManager?.enableUndoRegistration()
	}

	private func updateEditorInsets()
	{
		textView.textContainerInset = NSSize(width: CGFloat(Preferences.instance.editorMargin), height: 10.0)
		textView.lineNumbersView?.invalidateRequiredThickness()
		textView.lineNumbersView?.needsDisplay = true
		updateScrollViewInsets()
	}

	private func setupMinimap()
	{
		guard minimapView == nil, let scrollView = textView.enclosingScrollView else { return }

		for constraint in view.constraints where
			(constraint.firstItem as? NSView === view && constraint.secondItem as? NSView === scrollView
				&& constraint.firstAttribute == .trailing && constraint.secondAttribute == .trailing)
			|| (constraint.firstItem as? NSView === scrollView && constraint.secondItem as? NSView === view
				&& constraint.firstAttribute == .trailing && constraint.secondAttribute == .trailing)
		{
			constraint.isActive = false
		}

		view.wantsLayer = true
		view.clipsToBounds = true

		let trailing = view.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor, constant: 0)
		trailing.isActive = true
		scrollViewTrailingConstraint = trailing

		let minimap = EditorMinimapView()
		minimap.translatesAutoresizingMaskIntoConstraints = false
		view.addSubview(minimap, positioned: .above, relativeTo: scrollView)
		let minimapTrailing = minimap.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: 0)
		minimapTrailingConstraint = minimapTrailing
		NSLayoutConstraint.activate([
			minimap.topAnchor.constraint(equalTo: view.topAnchor),
			minimapTrailing,
			minimap.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor),
			minimap.widthAnchor.constraint(equalToConstant: EditorMinimapView.preferredWidth)
		])

		let callout = MinimapCalloutView(frame: NSRect(x: 0, y: 0, width: 120, height: 22))
		view.addSubview(callout)

		minimap.calloutView = callout
		minimap.textView = textView
		textView.minimapView = minimap
		minimapView = minimap
		minimapCalloutView = callout
		updateMinimapLayout()
	}

	private var shouldShowMinimapForCurrentWidth: Bool
	{
		guard markdownPreviewMode == .editor else { return false }
		guard Preferences.instance.showsMinimap else { return false }
		if view.bounds.width > 0 && view.bounds.width < EditorMinimapView.autoCollapseThreshold
		{
			return false
		}
		return true
	}

	private func updateMinimapLayout(animated: Bool = false)
	{
		guard let minimap = minimapView else { return }
		let shouldShow = shouldShowMinimapForCurrentWidth
		let targetScrollConstant: CGFloat = shouldShow ? EditorMinimapView.preferredWidth : 0.0
		let targetMinimapConstant: CGFloat = shouldShow ? 0.0 : EditorMinimapView.preferredWidth
		let shouldAnimate = animated
			&& view.window != nil
			&& view.window?.inLiveResize == false
			&& !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
			&& ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil

		minimapAnimationGeneration += 1
		let generation = minimapAnimationGeneration

		if shouldAnimate {
			isAnimatingMinimap = true
			if shouldShow {
				let wasHidden = minimap.isHidden
				minimap.isHidden = false
				if wasHidden {
					minimapTrailingConstraint?.constant = EditorMinimapView.preferredWidth
					minimap.alphaValue = 0
					view.layoutSubtreeIfNeeded()
				}
				if !minimap.hasSnapshot { textView.refreshMinimapSnapshot() }
			} else {
				minimapCalloutView?.isHidden = true
				if minimap.isHidden {
					isAnimatingMinimap = false
					minimapTrailingConstraint?.constant = targetMinimapConstant
					scrollViewTrailingConstraint?.constant = targetScrollConstant
					syncWrappedTextContainerWidth()
					return
				}
				// Expand the scroll view once underneath the minimap before sliding out so there is no gap or per-frame reflow.
				if let trailing = scrollViewTrailingConstraint, abs(trailing.constant - targetScrollConstant) > 0.5 {
					trailing.constant = targetScrollConstant
					view.layoutSubtreeIfNeeded()
					syncWrappedTextContainerWidth()
				}
			}

			NSAnimationContext.runAnimationGroup({ context in
				context.duration = shouldShow ? 0.22 : 0.20
				context.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
				context.allowsImplicitAnimation = true
				minimapTrailingConstraint?.animator().constant = targetMinimapConstant
				minimap.animator().alphaValue = shouldShow ? 1 : 0
			}, completionHandler: { [weak self, weak minimap] in
				Task { @MainActor in
					guard let self, let minimap, self.minimapAnimationGeneration == generation else { return }
					self.isAnimatingMinimap = false
					if self.shouldShowMinimapForCurrentWidth {
						minimap.alphaValue = 1
						self.minimapTrailingConstraint?.constant = 0
						if let trailing = self.scrollViewTrailingConstraint, abs(trailing.constant - EditorMinimapView.preferredWidth) > 0.5 {
							trailing.constant = EditorMinimapView.preferredWidth
							self.view.layoutSubtreeIfNeeded()
						}
						self.syncWrappedTextContainerWidth()
					} else {
						minimap.isHidden = true
						minimap.alphaValue = 1
						self.minimapTrailingConstraint?.constant = EditorMinimapView.preferredWidth
						minimap.releaseMemoryForHiddenState()
						if let trailing = self.scrollViewTrailingConstraint, abs(trailing.constant) > 0.5 {
							trailing.constant = 0
							self.view.layoutSubtreeIfNeeded()
						}
						self.syncWrappedTextContainerWidth()
					}
				}
			})
		} else {
			isAnimatingMinimap = false
			if minimap.alphaValue != 1 { minimap.alphaValue = 1 }
			if let trailing = minimapTrailingConstraint, abs(trailing.constant - targetMinimapConstant) > 0.5 {
				trailing.constant = targetMinimapConstant
			}
			if minimap.isHidden != !shouldShow
			{
				minimap.isHidden = !shouldShow
				if !shouldShow {
					minimapCalloutView?.isHidden = true
					minimap.releaseMemoryForHiddenState()
				} else if !minimap.hasSnapshot {
					textView.refreshMinimapSnapshot()
				}
			}

			if let trailing = scrollViewTrailingConstraint, abs(trailing.constant - targetScrollConstant) > 0.5
			{
				trailing.constant = targetScrollConstant
				view.layoutSubtreeIfNeeded()
			}
			syncWrappedTextContainerWidth()
		}

		if let callout = minimapCalloutView, !callout.isHidden, callout.superview === view, view.subviews.last !== callout
		{
			callout.removeFromSuperview()
			view.addSubview(callout)
		}
	}

	private func usableScrollContentWidth(for scroll: NSScrollView) -> CGFloat
	{
		let insets = scroll.contentView.contentInsets
		return max(1, scroll.contentSize.width - insets.left - insets.right)
	}

	private func syncWrappedTextContainerWidth()
	{
		guard let scroll = textView?.enclosingScrollView else { return }
		if Preferences.instance.wrapsLines
		{
			let targetWidth = usableScrollContentWidth(for: scroll)
			if targetWidth > 0, abs(textView.frame.width - targetWidth) > 0.5
			{
				textView.setFrameSize(NSSize(width: targetWidth, height: textView.frame.height))
			}
			let containerWidth = max(1, textView.bounds.width - textView.textContainerInset.width * 2)
			if let container = textView.textContainer, abs(container.containerSize.width - containerWidth) > 0.5
			{
				container.containerSize = NSSize(width: containerWidth, height: .greatestFiniteMagnitude)
			}
			let expectedOriginX = -scroll.contentView.contentInsets.left
			if abs(scroll.contentView.bounds.origin.x - expectedOriginX) > 0.5
			{
				scroll.contentView.scroll(to: NSPoint(x: expectedOriginX, y: scroll.contentView.bounds.origin.y))
				scroll.reflectScrolledClipView(scroll.contentView)
			}
		}
	}

	private func updateScrollViewInsets()
	{
		let headerTopOverlay = topBarOverlayHeight > 0 ? topBarOverlayHeight : view.safeAreaInsets.top
		let formatBarHeight: CGFloat = shouldShowMarkdownFormatBar ? MarkdownFormatBarView.preferredHeight : 0.0
		if let topConstraint = markdownFormatBarTopConstraint, abs(topConstraint.constant - headerTopOverlay) > 0.5 {
			topConstraint.constant = headerTopOverlay
		}
		minimapView?.topOverlayInset = headerTopOverlay + formatBarHeight
		if let textView = textView, let scrollView = textView.enclosingScrollView
		{
			if scrollView.scrollerStyle != .overlay { scrollView.scrollerStyle = .overlay }
			if !scrollView.autohidesScrollers { scrollView.autohidesScrollers = true }
			if !scrollView.automaticallyAdjustsContentInsets { scrollView.automaticallyAdjustsContentInsets = true }
			let bottomSafeInset: CGFloat = (infoBarController is HUDInfoBarController) ? hudBottomClearance : 0.0
			// Keep the total top content inset aligned with the bottom edge of the header + optional formatting bar.
			let topInset = max(0, headerTopOverlay + formatBarHeight - view.safeAreaInsets.top)
			let current = scrollView.additionalSafeAreaInsets
			let insetsChanged = abs(current.top - topInset) > 0.5 || abs(current.bottom - bottomSafeInset) > 0.5
			if insetsChanged {
				scrollView.additionalSafeAreaInsets = NSEdgeInsets(top: topInset, left: 0, bottom: bottomSafeInset, right: 0)
			}
			// Keep the HUD's text clearance without lifting the native scrollbars above it.
			if abs(scrollView.scrollerInsets.bottom - (-bottomSafeInset)) > 0.5 {
				var scrollerInsets = scrollView.scrollerInsets
				scrollerInsets.bottom = -bottomSafeInset
				scrollView.scrollerInsets = scrollerInsets
			}
			if insetsChanged {
				textView.lineNumbersView?.needsDisplay = true
			}
		}
		if markdownPreviewMode != .editor {
			let targetTop = markdownPreviewTopInset
			let targetBottom = markdownPreviewBottomInset
			if abs(lastAppliedPreviewTopInset - targetTop) > 0.5 || abs(lastAppliedPreviewBottomInset - targetBottom) > 0.5 {
				updateMarkdownPreviewThemeAndInsets()
			}
		}
	}

	private func updateEditorLayout()
	{
		let pref = Preferences.instance
		let wraps = pref.wrapsLines
		textView.maxSize = NSSize(width: 10_000_000, height: 10_000_000)
		textView.isHorizontallyResizable = !wraps
		textView.autoresizingMask = wraps ? [.width] : []
		textView.enclosingScrollView?.hasHorizontalScroller = !wraps
		textView.textContainer?.widthTracksTextView = wraps
		if wraps, let scroll = textView.enclosingScrollView {
			let targetWidth = usableScrollContentWidth(for: scroll)
			textView.setFrameSize(NSSize(width: targetWidth, height: textView.frame.height))
			let expectedOriginX = -scroll.contentView.contentInsets.left
			if abs(scroll.contentView.bounds.origin.x - expectedOriginX) > 0.5 {
				scroll.contentView.scroll(to: NSPoint(x: expectedOriginX, y: scroll.contentView.bounds.origin.y))
				scroll.reflectScrolledClipView(scroll.contentView)
			}
		}
		textView.textContainer?.containerSize = NSSize(
			width: wraps ? max(1, textView.bounds.width - textView.textContainerInset.width * 2) : CGFloat.greatestFiniteMagnitude,
			height: CGFloat.greatestFiniteMagnitude)
		textView.highlightsCurrentLine = pref.highlightsCurrentLine
		textView.pageGuideColumn = pref.pageGuideColumn
		updateEditorInsets()
		updateEditorTabSize()
		textView.needsDisplay = true
	}

	private func updateEditorFont()
	{
		textView.font = Preferences.instance.editorFont

		updateEditorTabSize()
	}

	private func updateEditorColors()
	{
		let theme = Preferences.instance.editorTheme
		(view.window?.windowController as? WorkspaceWindowController)?.updateWindowAppearance()
		view.window?.isOpaque = false

		if let statusController = infoBarController as? StatusInfoBarController
		{
			statusController.setTextColor(theme.lineNumbersForeground)
			statusController.setBackgroundColor(theme.lineNumbersBackground)
		}

		textView.setColorsFromTheme(theme: theme)
		markdownFormatBar?.applyTheme(theme)
		markdownSlashMenu?.applyTheme(theme)
		markdownSelectionPill?.applyTheme(theme)
		if markdownPreviewMode != .editor {
			updateMarkdownPreviewThemeAndInsets()
		}
	}
	
	private func updateEditorSubstitutions()
	{
		let enabled = Preferences.instance.smartSubstitutionsOn
		
		textView.isAutomaticDashSubstitutionEnabled = enabled
		textView.isAutomaticQuoteSubstitutionEnabled = enabled
		textView.smartInsertDeleteEnabled = enabled
	}
	
	private func updateEditorSpellingCheck()
	{
		let enabled = Preferences.instance.spellingCheckerOn
		
		textView.isContinuousSpellCheckingEnabled = enabled
		textView.isAutomaticSpellingCorrectionEnabled = enabled
	}

	private func updateEditorInvisibles()
	{
		let enabled = Preferences.instance.showsInvisibles

		textView.showsInvisibleCharacters = enabled
	}

	private func configureInteractiveInfoBar(_ bar: InteractiveInfoBar)
	{
		bar.onJumpToLine = { [weak self] line in
			self?.textView.jumpToLine(lineNumber: line) ?? false
		}
		bar.totalLinesProvider = { [weak self] in
			max(1, self?.linesCount ?? 1)
		}
		bar.languageMenuProvider = { [weak self] in
			self?.textView.languageMenu()
		}
		bar.detailedStatsProvider = { [weak self] in
			self?.computeDetailedStats()
		}
		bar.hasFileURLProvider = { [weak self] in
			self?.document?.fileURL != nil
		}
		bar.onReopenWithEncoding = { [weak self] in
			self?.document?.reopenWithEncoding(nil)
		}
		bar.onSaveAsWithEncoding = { [weak self] in
			self?.document?.saveAsWithEncoding(nil)
		}
		bar.onRestoreEditorFocus = { [weak self] in
			guard let self else { return }
			self.view.window?.makeFirstResponder(self.textView)
		}
		bar.setLanguage(textView.effectiveLanguage.rawValue)
		bar.setIndentation(useSpaces: Preferences.instance.useSpacesForTabs, tabSize: Preferences.instance.tabSize)
	}

	private func updateEditorTabSize()
	{
		textView.setTabWidth(Preferences.instance.tabSize)
		(infoBarController as? InteractiveInfoBar)?.setIndentation(
			useSpaces: Preferences.instance.useSpacesForTabs,
			tabSize: Preferences.instance.tabSize
		)
	}

	private func updateEditorSpacesForTabsOption()
	{
		textView.usesSpacesForTabs = Preferences.instance.useSpacesForTabs
		(infoBarController as? InteractiveInfoBar)?.setIndentation(
			useSpaces: Preferences.instance.useSpacesForTabs,
			tabSize: Preferences.instance.tabSize
		)
	}

	private func updateEditorKeepIndentsSetting()
	{
		textView.keepsIndentationOnNewLines = Preferences.instance.keepIndentationOnNewLines
	}

	private func refreshDisplayedMetrics()
	{
		guard let infoBarController else { return }
		let fmt = HUDInfoBarController.formattedCount
		if let bar = infoBarController as? InteractiveInfoBar,
		   let textView = textView,
		   let ns = textView.textStorage?.mutableString,
		   textView.selectedRange().length > 0
		{
			let clamped = NSIntersectionRange(textView.selectedRange(), NSRange(location: 0, length: ns.length))
			if clamped.length > 0 {
				let selectedText = ns.substring(with: clamped)
				let selMetrics = selectedText.metrics
				let selChars = Preferences.instance.countWhitespacesInTotalCharacters ? selMetrics.allCharacters : selMetrics.chars
				bar.setSelectionActive(true)
				bar.setCharactersCount("\(fmt(selChars)) / \(fmt(characterCount)) Chars")
				bar.setWordsCount("\(fmt(selMetrics.words)) Word\(selMetrics.words == 1 ? "" : "s")")
				bar.setLinesCount("\(fmt(selMetrics.lines)) Line\(selMetrics.lines == 1 ? "" : "s") sel.")
				return
			}
		}

		(infoBarController as? InteractiveInfoBar)?.setSelectionActive(false)
		infoBarController.setCharactersCount("\(fmt(characterCount)) Character\(characterCount == 1 ? "" : "s")")
		infoBarController.setWordsCount("\(fmt(wordsCount)) Word\(wordsCount == 1 ? "" : "s")")
		infoBarController.setLinesCount("\(fmt(linesCount)) Line\(linesCount == 1 ? "" : "s")")
	}

	private func updateHUDResponsiveLayout()
	{
		guard let bar = infoBarController as? InteractiveInfoBar, editorPane.bounds.width > 0 else { return }
		let inset: CGFloat = (infoBarController is HUDInfoBarController) ? 32.0 : 20.0
		bar.updateResponsiveVisibility(forAvailableWidth: editorPane.bounds.width - inset)
	}

	private func updateHUDCursorAndSelection()
	{
		guard let textView else { return }
		refreshDisplayedMetrics()
		guard let hud = infoBarController as? InteractiveInfoBar,
		      let ns = textView.textStorage?.mutableString else { return }
		let loc = min(max(0, textView.selectedRange().location), ns.length)
		var line = 1
		var lastNewline = -1
		var index = 0
		while index < loc {
			if ns.character(at: index) == 10 {
				line += 1
				lastNewline = index
			}
			index += 1
		}
		let column = loc - lastNewline
		hud.setCursorPosition(line: line, column: column)
	}

	private func updateHUDCaretProximity()
	{
		guard let hud = infoBarController as? HUDInfoBarController,
		      let textView,
		      let window = view.window else { return }
		let range = textView.selectedRange()
		let length = textView.textStorage?.length ?? 0
		let caretLoc = min(max(0, range.location), length)
		let caretScreen = textView.firstRect(forCharacterRange: NSRange(location: caretLoc, length: 0), actualRange: nil)
		guard !caretScreen.isEmpty else {
			hud.setCaretProximityDimmed(false)
			return
		}
		let caretWindow = window.convertFromScreen(caretScreen)
		let caretInPane = editorPane.convert(caretWindow, from: nil)
		let nearBottom = caretInPane.minY >= 0 && caretInPane.minY < 72.0 && caretInPane.maxY > 0
		hud.setCaretProximityDimmed(nearBottom)
	}

	private func computeDetailedStats() -> DocumentDetailedStats
	{
		let text = textView?.string ?? ""
		let metrics = text.metrics
		let paragraphs = text.components(separatedBy: CharacterSet.newlines)
			.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
			.count
		let readingMinutes = Double(metrics.words) / 225.0
		let readingDesc: String
		if metrics.words == 0 {
			readingDesc = "0 min"
		} else if readingMinutes < 1.0 {
			readingDesc = "< 1 min"
		} else {
			readingDesc = "~\(Int(ceil(readingMinutes))) min"
		}

		let hasCRLF = text.contains("\r\n")
		let strippedCRLF = hasCRLF ? text.replacingOccurrences(of: "\r\n", with: "") : text
		let hasLF = strippedCRLF.contains("\n")
		let hasCR = strippedCRLF.contains("\r")
		let endingCount = (hasCRLF ? 1 : 0) + (hasLF ? 1 : 0) + (hasCR ? 1 : 0)
		let lineEnding: String
		if endingCount > 1 { lineEnding = "Mixed" }
		else if hasCRLF { lineEnding = "CRLF" }
		else if hasCR { lineEnding = "CR" }
		else { lineEnding = "LF" }

		var selChars = 0
		var selWords = 0
		var selLines = 0
		if let textView, textView.selectedRange().length > 0 {
			let ns = text as NSString
			let clamped = NSIntersectionRange(textView.selectedRange(), NSRange(location: 0, length: ns.length))
			if clamped.length > 0 {
				let selMetrics = ns.substring(with: clamped).metrics
				selChars = Preferences.instance.countWhitespacesInTotalCharacters ? selMetrics.allCharacters : selMetrics.chars
				selWords = selMetrics.words
				selLines = selMetrics.lines
			}
		}

		return DocumentDetailedStats(
			charactersWithSpaces: metrics.allCharacters,
			charactersWithoutSpaces: metrics.chars,
			words: metrics.words,
			lines: metrics.lines,
			paragraphs: paragraphs,
			readingTimeDescription: readingDesc,
			lineEnding: lineEnding,
			selectionCharacters: selChars,
			selectionWords: selWords,
			selectionLines: selLines
		)
	}
}

extension EditorViewController: NSTextViewDelegate
{
	func undoManager(for view: NSTextView) -> UndoManager? { document?.undoManager }

	func textDidChange(_ notification: Notification)
	{
		document?.updateDraftDisplayName()
		document?.documentSession?.scheduleRecovery()
		scheduleContentDidGrow()
		markdownLineOffsetsDirty = true
		hideMarkdownSelectionPill()
		updateMarkdownSlashMenuForCurrentText()
		if markdownPreviewMode != .editor {
			scheduleMarkdownPreviewRender()
		}
	}

	private func scheduleContentDidGrow()
	{
		contentGrowWorkItem?.cancel()
		let work = DispatchWorkItem { [weak self] in
			self?.onContentDidGrow?()
		}
		contentGrowWorkItem = work
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: work)
	}

	func textViewDidChangeSelection(_ notification: Notification)
	{
		textView.lineNumbersView?.needsDisplay = true
		textView.setNeedsDisplay(textView.visibleRect)
		updateHUDCursorAndSelection()
		updateHUDCaretProximity()
		if shouldShowMarkdownFormatBar {
			markdownFormatBar?.updateHeadingIndicator(level: textView.markdownCurrentLineHeadingLevel())
		}
		if markdownSlashMenu?.isHidden == false {
			updateMarkdownSlashMenuForCurrentText()
		}
		scheduleMarkdownSelectionPillUpdate()
		document?.documentSession?.scheduleRecovery()
	}
}

extension EditorViewController: TextStorageObserver
{
	func textStorageWillUpdateMetrics(_ textStorage: MetricsTextStorage)
	{
		DispatchQueue.main.asyncAfter(deadline: .now()+0.25)
		{
			if textStorage.isUpdatingMetrics
			{
				self.infoBarController?.setIntermitentState(true)
			}
		}
	}

	func textStorage(_ textStorage: MetricsTextStorage, didUpdateMetrics metrics: StringMetrics, fromOldMetrics oldMetrics: StringMetrics)
	{
		let countsWhitespaces = Preferences.instance.countWhitespacesInTotalCharacters

		infoBarController?.setIntermitentState(false)

		characterCount = countsWhitespaces ? metrics.allCharacters : metrics.chars
		linesCount = metrics.lines
		wordsCount = metrics.words

		if oldMetrics.lineCountDigitsCount != metrics.lineCountDigitsCount
		{
			textView.lineNumbersView?.invalidateRequiredThickness()
		}

		if metrics.lines > oldMetrics.lines
		{
			onContentDidGrow?()
		}
	}
}

extension EditorViewController: EditorLayoutManagerDataSource
{
	func invisiblesColor() -> NSColor
	{
		return Preferences.instance.editorTheme.invisiblesForeground
	}

	func invisiblesPointSize() -> CGFloat
	{
		return Preferences.instance.editorFont.pointSize
	}
}

private extension NSRulerView
{
	func invalidateRequiredThickness()
	{
		ruleThickness = requiredThickness
	}
}

private extension StringMetrics
{
	var lineCountDigitsCount: Int
	{
		return Int(log10(Double(max(lines, 1)))) + 1
	}
}

extension EditorViewController
{
	func encodingDidChange(document: Document, newEncoding: String.Encoding)
	{
		infoBarController?.setEncoding(document.encoding.description)
	}
}


extension EditorViewController
{
	func restoreRecoveryViewState(_ record: DraftRecord)
	{
		restoreSessionViewState(
			selectionLocation: record.selectionLocation,
			selectionLength: record.selectionLength,
			scrollX: record.scrollX,
			scrollY: record.scrollY
		)
	}

	func restoreSessionViewState(selectionLocation: Int, selectionLength: Int, scrollX: Double, scrollY: Double)
	{
		let length = textView.textStorage?.length ?? 0
		let location = min(max(0, selectionLocation), length)
		let clampedSelectionLength = min(max(0, selectionLength), length - location)
		savedSelection = [NSValue(range: NSRange(location: location, length: clampedSelectionLength))]
		savedScrollOrigin = NSPoint(x: scrollX.isFinite ? scrollX : 0, y: scrollY.isFinite ? scrollY : 0)
	}

	func preserveViewState()
	{
		textView.breakUndoCoalescing()
		savedScrollOrigin = textView.enclosingScrollView?.contentView.bounds.origin
		savedSelection = textView.selectedRanges
	}

	func restoreViewState()
	{
		updateEditorColors()
		view.layoutSubtreeIfNeeded()
		if let selection = savedSelection { textView.selectedRanges = selection }
		if let origin = savedScrollOrigin, let scroll = textView.enclosingScrollView {
			scroll.contentView.scroll(to: origin)
			scroll.reflectScrolledClipView(scroll.contentView)
		}
	}
}

extension EditorViewController: NSMenuItemValidation
{
	func validateMenuItem(_ item: NSMenuItem) -> Bool
	{
		if item.action == #selector(toggleLineNumbers(_:)) { item.title = textView.lineNumbersVisible ? "Hide Line Numbers" : "Show Line Numbers" }
		if item.action == #selector(toggleShowInvisibles(_:)) { item.title = textView.showsInvisibleCharacters ? "Hide Invisible Characters" : "Show Invisible Characters" }
		if item.action == #selector(toggleMinimap(_:)) { item.title = Preferences.instance.showsMinimap ? "Hide Minimap" : "Show Minimap" }
		if item.action == #selector(toggleMarkdownPreview(_:)) {
			item.title = markdownPreviewMode == .editor ? "Show Markdown Preview" : "Hide Markdown Preview"
			return isMarkdownDocument
		}
		if item.action == #selector(setMarkdownEditorMode(_:)) {
			item.state = markdownPreviewMode == .editor ? .on : .off
			return isMarkdownDocument
		}
		if item.action == #selector(setMarkdownSplitMode(_:)) {
			item.state = markdownPreviewMode == .split ? .on : .off
			return isMarkdownDocument
		}
		if item.action == #selector(setMarkdownPreviewOnlyMode(_:)) {
			item.state = markdownPreviewMode == .preview ? .on : .off
			return isMarkdownDocument
		}
		if item.action == #selector(toggleMarkdownToolbar(_:)) {
			item.title = Preferences.instance.showsMarkdownToolbar ? "Hide Markdown Formatting Bar" : "Show Markdown Formatting Bar"
			return isMarkdownDocument
		}
		if item.action == #selector(exportMarkdownAsHTML(_:)) || item.action == #selector(exportMarkdownAsPDF(_:)) {
			return isMarkdownDocument
		}
		return true
	}
}

// MARK: - Editor Action Feedback Toast

enum EditorActionFeedback
{
	case saved
	case saveFailed
	case exported(format: String)
	case exportFailed
	case undo(actionName: String)
	case redo(actionName: String)
	case copy(text: String)
	case cut(text: String)
	case paste(text: String)

	var symbolName: String {
		switch self {
		case .saved, .exported: return "checkmark.circle.fill"
		case .saveFailed, .exportFailed: return "exclamationmark.triangle.fill"
		case .undo: return "arrow.uturn.backward"
		case .redo: return "arrow.uturn.forward"
		case .copy: return "doc.on.doc"
		case .cut: return "scissors"
		case .paste: return "doc.on.clipboard"
		}
	}

	var symbolTint: NSColor {
		switch self {
		case .saved, .exported: return .systemGreen
		case .saveFailed, .exportFailed: return .systemRed
		default: return .secondaryLabelColor
		}
	}

	var duration: TimeInterval {
		switch self {
		case .saved, .exported: return 1.5
		case .saveFailed, .exportFailed: return 2.2
		case .undo, .redo: return 1.2
		case .copy, .cut, .paste: return 1.1
		}
	}

	var coalesceKey: String? {
		switch self {
		case .undo(let name): return "undo:\(name)"
		case .redo(let name): return "redo:\(name)"
		default: return nil
		}
	}

	func message(repeatCount: Int) -> String {
		let suffix = repeatCount > 1 ? " ×\(repeatCount)" : ""
		switch self {
		case .saved:
			return "Saved"
		case .saveFailed:
			return "Save Failed"
		case .exported(let format):
			return "Exported \(format)"
		case .exportFailed:
			return "Export Failed"
		case .undo(let name):
			let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
			return (trimmed.isEmpty ? "Undone" : "Undid \(trimmed)") + suffix
		case .redo(let name):
			let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
			return (trimmed.isEmpty ? "Redone" : "Redid \(trimmed)") + suffix
		case .copy(let text):
			return "Copied \(Self.describeClipboardText(text))"
		case .cut(let text):
			return "Cut \(Self.describeClipboardText(text))"
		case .paste(let text):
			return "Pasted \(Self.describeClipboardText(text))"
		}
	}

	private static func describeClipboardText(_ text: String) -> String {
		if text.contains("\n") || text.contains("\r") {
			var normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
			if normalized.hasSuffix("\n") { normalized.removeLast() }
			let lines = max(1, normalized.components(separatedBy: "\n").count)
			return lines == 1 ? "1 line" : "\(HUDInfoBarController.formattedCount(lines)) lines"
		}
		let chars = text.count
		return chars == 1 ? "1 char" : "\(HUDInfoBarController.formattedCount(chars)) chars"
	}
}

private final class EditorActionToastView: NSView
{
	private let iconView = NSImageView()
	private let label = NSTextField(labelWithString: "")

	override init(frame frameRect: NSRect)
	{
		super.init(frame: frameRect)
		translatesAutoresizingMaskIntoConstraints = false
		wantsLayer = true
		configureContent()
	}

	required init?(coder: NSCoder) { fatalError() }

	override func hitTest(_ point: NSPoint) -> NSView? { nil }

	private func configureContent()
	{
		iconView.translatesAutoresizingMaskIntoConstraints = false
		iconView.setContentHuggingPriority(.required, for: .horizontal)

		label.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
		label.textColor = .labelColor
		label.lineBreakMode = .byTruncatingTail
		label.usesSingleLineMode = true
		label.translatesAutoresizingMaskIntoConstraints = false

		let stack = NSStackView(views: [iconView, label])
		stack.orientation = .horizontal
		stack.alignment = .centerY
		stack.spacing = 6
		stack.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
		stack.translatesAutoresizingMaskIntoConstraints = false

		if #available(macOS 26.0, *) {
			let glass = NSGlassEffectView()
			glass.style = .regular
			glass.cornerRadius = 14
			glass.translatesAutoresizingMaskIntoConstraints = false
			glass.contentView = stack
			addSubview(glass)
			NSLayoutConstraint.activate([
				glass.leadingAnchor.constraint(equalTo: leadingAnchor),
				glass.trailingAnchor.constraint(equalTo: trailingAnchor),
				glass.topAnchor.constraint(equalTo: topAnchor),
				glass.bottomAnchor.constraint(equalTo: bottomAnchor),
			])
		} else {
			let effect = NSVisualEffectView()
			effect.material = .hudWindow
			effect.blendingMode = .withinWindow
			effect.state = .active
			effect.wantsLayer = true
			effect.layer?.cornerRadius = 14
			effect.layer?.cornerCurve = .continuous
			effect.layer?.borderWidth = 0.5
			effect.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.35).cgColor
			effect.translatesAutoresizingMaskIntoConstraints = false
			effect.addSubview(stack)
			addSubview(effect)
			NSLayoutConstraint.activate([
				effect.leadingAnchor.constraint(equalTo: leadingAnchor),
				effect.trailingAnchor.constraint(equalTo: trailingAnchor),
				effect.topAnchor.constraint(equalTo: topAnchor),
				effect.bottomAnchor.constraint(equalTo: bottomAnchor),
				stack.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
				stack.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
				stack.topAnchor.constraint(equalTo: effect.topAnchor),
				stack.bottomAnchor.constraint(equalTo: effect.bottomAnchor),
			])
		}

		NSLayoutConstraint.activate([
			heightAnchor.constraint(equalToConstant: 28),
			widthAnchor.constraint(lessThanOrEqualToConstant: 280),
		])
	}

	func update(symbolName: String, tint: NSColor, text: String)
	{
		let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
		iconView.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?.withSymbolConfiguration(config)
		iconView.contentTintColor = tint
		label.stringValue = text
	}
}

extension EditorViewController
{
	private var actionToastBaseBottomOffset: CGFloat {
		switch Preferences.instance.infoBarMode {
		case .hud: return 56.0
		case .status: return 36.0
		case .none: return 16.0
		}
	}

	private func setupUndoFeedbackObservers(for document: Document)
	{
		undoObservers.forEach(NotificationCenter.default.removeObserver)
		undoObservers.removeAll()
		guard let undoManager = document.undoManager else { return }
		let center = NotificationCenter.default
		undoObservers.append(center.addObserver(forName: .NSUndoManagerWillUndoChange, object: undoManager, queue: .main) { [weak self, weak undoManager] _ in
			self?.pendingUndoActionName = undoManager?.undoActionName ?? ""
		})
		undoObservers.append(center.addObserver(forName: .NSUndoManagerDidUndoChange, object: undoManager, queue: .main) { [weak self] _ in
			guard let self else { return }
			let name = self.pendingUndoActionName
			self.pendingUndoActionName = ""
			self.showActionFeedback(.undo(actionName: name))
		})
		undoObservers.append(center.addObserver(forName: .NSUndoManagerWillRedoChange, object: undoManager, queue: .main) { [weak self, weak undoManager] _ in
			self?.pendingRedoActionName = undoManager?.redoActionName ?? ""
		})
		undoObservers.append(center.addObserver(forName: .NSUndoManagerDidRedoChange, object: undoManager, queue: .main) { [weak self] _ in
			guard let self else { return }
			let name = self.pendingRedoActionName
			self.pendingRedoActionName = ""
			self.showActionFeedback(.redo(actionName: name))
		})
	}

	private func ensureActionToastView() -> EditorActionToastView
	{
		if let existing = actionToastView { return existing }
		let toast = EditorActionToastView()
		toast.isHidden = true
		toast.alphaValue = 0
		editorPane.addSubview(toast)
		let bottom = toast.bottomAnchor.constraint(equalTo: editorPane.bottomAnchor, constant: -actionToastBaseBottomOffset)
		actionToastBottomConstraint = bottom
		NSLayoutConstraint.activate([
			toast.centerXAnchor.constraint(equalTo: editorPane.centerXAnchor),
			bottom,
			toast.leadingAnchor.constraint(greaterThanOrEqualTo: editorPane.leadingAnchor, constant: 16),
			toast.trailingAnchor.constraint(lessThanOrEqualTo: editorPane.trailingAnchor, constant: -16),
		])
		actionToastView = toast
		return toast
	}

	func showActionFeedback(_ feedback: EditorActionFeedback)
	{
		guard Preferences.instance.showsActionFeedback else { return }
		guard isViewLoaded else { return }

		let now = CFAbsoluteTimeGetCurrent()
		let toast = ensureActionToastView()
		let isAlreadyVisible = !toast.isHidden && toast.alphaValue > 0.05
		if let key = feedback.coalesceKey, key == lastToastCoalesceKey, (isAlreadyVisible || now - lastToastTimestamp < 1.5) {
			lastToastRepeatCount += 1
		} else {
			lastToastCoalesceKey = feedback.coalesceKey
			lastToastRepeatCount = 1
		}
		lastToastTimestamp = now

		let message = feedback.message(repeatCount: lastToastRepeatCount)
		toast.update(symbolName: feedback.symbolName, tint: feedback.symbolTint, text: message)
		if toast.superview === editorPane, editorPane.subviews.last !== toast {
			toast.removeFromSuperview()
			editorPane.addSubview(toast)
			if let bottom = actionToastBottomConstraint {
				NSLayoutConstraint.activate([
					toast.centerXAnchor.constraint(equalTo: editorPane.centerXAnchor),
					bottom,
					toast.leadingAnchor.constraint(greaterThanOrEqualTo: editorPane.leadingAnchor, constant: 16),
					toast.trailingAnchor.constraint(lessThanOrEqualTo: editorPane.trailingAnchor, constant: -16),
				])
			}
		}

		toastGeneration += 1
		let generation = toastGeneration
		toastDismissWorkItem?.cancel()

		let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
		let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
		let shouldAnimate = view.window != nil && !isTesting
		let baseOffset = actionToastBaseBottomOffset

		if !isAlreadyVisible {
			toast.isHidden = false
			if shouldAnimate {
				toast.alphaValue = 0
				actionToastBottomConstraint?.constant = -(baseOffset - (reduceMotion ? 0 : 6))
				editorPane.layoutSubtreeIfNeeded()
				NSAnimationContext.runAnimationGroup { context in
					context.duration = 0.14
					context.timingFunction = CAMediaTimingFunction(name: .easeOut)
					context.allowsImplicitAnimation = true
					toast.animator().alphaValue = 1
					self.actionToastBottomConstraint?.animator().constant = -baseOffset
				}
			} else {
				toast.alphaValue = 1
				actionToastBottomConstraint?.constant = -baseOffset
			}
		} else {
			toast.alphaValue = 1
			actionToastBottomConstraint?.constant = -baseOffset
		}

		if !isTesting, let app = NSApp {
			NSAccessibility.post(
				element: app,
				notification: .announcementRequested,
				userInfo: [
					.announcement: message,
					.priority: NSAccessibilityPriorityLevel.low.rawValue
				]
			)
		}

		let dismissWork = DispatchWorkItem { [weak self, weak toast] in
			guard let self, let toast, self.toastGeneration == generation else { return }
			let shouldFade = self.view.window != nil && ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
			if shouldFade {
				let slideOffset = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? baseOffset : max(0, baseOffset - 4)
				NSAnimationContext.runAnimationGroup({
					context in
					context.duration = 0.22
					context.timingFunction = CAMediaTimingFunction(name: .easeIn)
					context.allowsImplicitAnimation = true
					toast.animator().alphaValue = 0
					self.actionToastBottomConstraint?.animator().constant = -slideOffset
				}, completionHandler: {
					DispatchQueue.main.async {
						guard self.toastGeneration == generation else { return }
						toast.isHidden = true
						self.actionToastBottomConstraint?.constant = -self.actionToastBaseBottomOffset
						self.lastToastCoalesceKey = nil
						self.lastToastRepeatCount = 0
					}
				})
			} else {
				toast.alphaValue = 0
				toast.isHidden = true
				self.lastToastCoalesceKey = nil
				self.lastToastRepeatCount = 0
			}
		}
		toastDismissWorkItem = dismissWork
		DispatchQueue.main.asyncAfter(deadline: .now() + feedback.duration, execute: dismissWork)
	}
}

// MARK: - Markdown Live Preview, Split View & Export

enum MarkdownPreviewMode: Int
{
	case editor = 0
	case split = 1
	case preview = 2
}

extension EditorViewController
{
	@IBAction func toggleMarkdownPreview(_ sender: Any?)
	{
		guard isMarkdownDocument else { return }
		setMarkdownPreviewMode(markdownPreviewMode == .editor ? .split : .editor)
	}

	@IBAction func setMarkdownEditorMode(_ sender: Any?)
	{
		setMarkdownPreviewMode(.editor)
	}

	@IBAction func setMarkdownSplitMode(_ sender: Any?)
	{
		guard isMarkdownDocument else { return }
		setMarkdownPreviewMode(.split)
	}

	@IBAction func setMarkdownPreviewOnlyMode(_ sender: Any?)
	{
		guard isMarkdownDocument else { return }
		setMarkdownPreviewMode(.preview)
	}

	func setMarkdownPreviewMode(_ mode: MarkdownPreviewMode)
	{
		let targetMode: MarkdownPreviewMode = isMarkdownDocument ? mode : .editor
		guard markdownPreviewMode != targetMode else { return }
		markdownPreviewMode = targetMode

		if targetMode != .editor {
			ensureMarkdownPreviewViews()
		}

		updateMinimapLayout(animated: false)
		updateMarkdownLayout()
		updateMarkdownFormatBarVisibility()

		if targetMode != .editor {
			renderMarkdownPreview(forceReload: false)
			scheduleMarkdownScrollSync()
		} else {
			markdownRenderWorkItem?.cancel()
			markdownScrollSyncWorkItem?.cancel()
			if let window = view.window {
				window.makeFirstResponder(textView)
			}
		}

		onMarkdownModeDidChange?()
	}

	private func ensureMarkdownPreviewViews()
	{
		guard markdownPreviewContainer == nil, let scrollView = textView.enclosingScrollView else { return }

		let container = MarkdownPreviewContainerView()
		container.translatesAutoresizingMaskIntoConstraints = false
		container.isHidden = true
		container.onToggleTaskLine = { [weak self] line in
			self?.toggleMarkdownTaskCheckbox(atLine: line)
		}
		container.onPreviewScroll = { [weak self] line, fraction in
			self?.syncEditorScrollFromPreview(line: line, fraction: fraction)
		}
		container.onSelectSourceLine = { [weak self] line in
			self?.jumpEditorToPreviewLine(line)
		}
		container.onCopyCode = { [weak self] code in
			let pb = NSPasteboard.general
			pb.clearContents()
			pb.setString(code, forType: .string)
			self?.showActionFeedback(.copy(text: code))
		}
		view.addSubview(container, positioned: .above, relativeTo: scrollView)

		let leading = container.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 0)
		markdownPreviewLeadingConstraint = leading
		NSLayoutConstraint.activate([
			leading,
			container.trailingAnchor.constraint(equalTo: view.trailingAnchor),
			container.topAnchor.constraint(equalTo: view.topAnchor),
			container.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor),
		])

		let divider = MarkdownSplitDividerView()
		divider.translatesAutoresizingMaskIntoConstraints = false
		divider.isHidden = true
		divider.onDragDelta = { [weak self] pointInSuperview in
			guard let self, self.markdownPreviewMode == .split else { return }
			let width = max(1, self.view.bounds.width)
			let clampedRatio = min(0.75, max(0.25, pointInSuperview.x / width))
			if abs(clampedRatio - self.markdownSplitRatio) > 0.002 {
				self.markdownSplitRatio = clampedRatio
				self.updateMarkdownLayout()
			}
		}
		divider.onDoubleClick = { [weak self] in
			guard let self, self.markdownPreviewMode == .split else { return }
			self.markdownSplitRatio = 0.5
			self.updateMarkdownLayout()
		}
		view.addSubview(divider, positioned: .above, relativeTo: container)
		NSLayoutConstraint.activate([
			divider.centerXAnchor.constraint(equalTo: container.leadingAnchor),
			divider.topAnchor.constraint(equalTo: view.topAnchor),
			divider.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor),
			divider.widthAnchor.constraint(equalToConstant: 9),
		])

		markdownPreviewContainer = container
		markdownSplitDivider = divider
		updateMarkdownPreviewThemeAndInsets()
	}

	private func updateMarkdownLayout()
	{
		guard let scrollView = textView?.enclosingScrollView else { return }
		let totalWidth = max(1, view.bounds.width)

		switch markdownPreviewMode {
		case .editor:
			scrollView.isHidden = false
			markdownPreviewContainer?.isHidden = true
			markdownSplitDivider?.isHidden = true
			updateMinimapLayout(animated: false)

		case .split:
			ensureMarkdownPreviewViews()
			scrollView.isHidden = false
			markdownPreviewContainer?.isHidden = false
			markdownSplitDivider?.isHidden = false

			let splitX = round(totalWidth * markdownSplitRatio)
			let trailingConst = max(0, totalWidth - splitX)
			if let trailing = scrollViewTrailingConstraint, abs(trailing.constant - trailingConst) > 0.5 {
				trailing.constant = trailingConst
			}
			if let leading = markdownPreviewLeadingConstraint, abs(leading.constant - splitX) > 0.5 {
				leading.constant = splitX
			}
			syncWrappedTextContainerWidth()

		case .preview:
			dismissMarkdownPopups()
			ensureMarkdownPreviewViews()
			scrollView.isHidden = true
			markdownPreviewContainer?.isHidden = false
			markdownSplitDivider?.isHidden = true

			if let leading = markdownPreviewLeadingConstraint, abs(leading.constant) > 0.5 {
				leading.constant = 0
			}
		}
	}

	private var markdownPreviewTopInset: CGFloat
	{
		(topBarOverlayHeight > 0 ? topBarOverlayHeight : view.safeAreaInsets.top) + 18.0
	}

	private var markdownPreviewBottomInset: CGFloat
	{
		let bottomSafe: CGFloat = (infoBarController is HUDInfoBarController) ? hudBottomClearance : 0.0
		return bottomSafe + 32.0
	}

	private func updateMarkdownPreviewThemeAndInsets()
	{
		let theme = Preferences.instance.editorTheme
		markdownSplitDivider?.updateColor(for: theme)
		guard let container = markdownPreviewContainer else { return }
		let topPad = markdownPreviewTopInset
		let bottomPad = markdownPreviewBottomInset
		lastAppliedPreviewTopInset = topPad
		lastAppliedPreviewBottomInset = bottomPad
		let css = MarkdownHTMLRenderer.themeCSS(
			theme: theme,
			topPadding: topPad,
			bottomPadding: bottomPad
		)
		container.updateThemeCSS(css, backgroundColor: theme.editorBackground)
	}

	private func scheduleMarkdownPreviewRender()
	{
		markdownRenderWorkItem?.cancel()
		let work = DispatchWorkItem { [weak self] in
			self?.renderMarkdownPreview(forceReload: false)
		}
		markdownRenderWorkItem = work
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
	}

	private func renderMarkdownPreview(forceReload: Bool)
	{
		guard markdownPreviewMode != .editor, let container = markdownPreviewContainer else { return }
		let theme = Preferences.instance.editorTheme
		let markdown = textView?.string ?? ""
		let bodyHTML = MarkdownHTMLRenderer.renderBodyHTML(markdown)
		let css = MarkdownHTMLRenderer.themeCSS(
			theme: theme,
			topPadding: markdownPreviewTopInset,
			bottomPadding: markdownPreviewBottomInset
		)
		let baseURL = document?.fileURL?.deletingLastPathComponent()
		container.render(
			bodyHTML: bodyHTML,
			css: css,
			backgroundColor: theme.editorBackground,
			baseURL: baseURL,
			forceReload: forceReload
		)
	}

	private func ensureMarkdownLineStartOffsets()
	{
		guard markdownLineOffsetsDirty else { return }
		markdownLineOffsetsDirty = false
		let ns = (textView?.string ?? "") as NSString
		let length = ns.length
		var offsets: [Int] = [0]
		offsets.reserveCapacity(max(16, length / 40))
		var idx = 0
		while idx < length {
			if ns.character(at: idx) == 10 {
				offsets.append(idx + 1)
			}
			idx += 1
		}
		markdownLineStartOffsets = offsets
	}

	private func markdownLineNumber(forUTF16Offset offset: Int) -> Int
	{
		ensureMarkdownLineStartOffsets()
		var low = 0
		var high = markdownLineStartOffsets.count - 1
		while low < high {
			let mid = (low + high + 1) >> 1
			if markdownLineStartOffsets[mid] <= offset {
				low = mid
			} else {
				high = mid - 1
			}
		}
		return low + 1
	}

	private func scheduleMarkdownScrollSync()
	{
		guard markdownPreviewMode == .split,
		      let container = markdownPreviewContainer,
		      !container.isHidden else { return }
		if isApplyingPreviewScrollToEditor { return }
		let now = CFAbsoluteTimeGetCurrent()
		if now - lastPreviewDrivenScrollTime < 0.14 { return }

		// Leading-edge 60fps sync: execute immediately when a frame budget has elapsed,
		// and schedule one trailing sync so the final resting scroll position never drops.
		if now - lastEditorScrollSyncTime >= 0.014 {
			markdownScrollSyncWorkItem?.cancel()
			markdownScrollSyncWorkItem = nil
			lastEditorScrollSyncTime = now
			syncMarkdownPreviewScroll()
		} else {
			markdownScrollSyncWorkItem?.cancel()
			let work = DispatchWorkItem { [weak self] in
				guard let self else { return }
				self.markdownScrollSyncWorkItem = nil
				self.lastEditorScrollSyncTime = CFAbsoluteTimeGetCurrent()
				self.syncMarkdownPreviewScroll()
			}
			markdownScrollSyncWorkItem = work
			DispatchQueue.main.asyncAfter(deadline: .now() + 0.016, execute: work)
		}
	}

	private func syncMarkdownPreviewScroll()
	{
		guard markdownPreviewMode == .split,
			  let container = markdownPreviewContainer,
			  !container.isHidden,
			  let scrollView = textView?.enclosingScrollView,
			  let layoutManager = textView?.layoutManager,
			  let textContainer = textView?.textContainer else { return }

		ensureMarkdownLineStartOffsets()
		let totalLines = max(1, markdownLineStartOffsets.count)

		let insets = scrollView.contentView.contentInsets
		let visibleRect = scrollView.documentVisibleRect
		let minY = -insets.top
		let maxY = max(minY, textView.bounds.height - visibleRect.height + insets.bottom)
		let scrollableRange = max(1, maxY - minY)
		let fraction = max(0, min(1, (visibleRect.origin.y - minY) / scrollableRange))

		let contentTopY = max(0, visibleRect.origin.y + insets.top - textView.textContainerInset.height)
		let point = NSPoint(x: textView.textContainerInset.width, y: contentTopY)
		let glyphIndex = layoutManager.glyphIndex(for: point, in: textContainer)
		let charIndex = layoutManager.characterIndexForGlyph(at: glyphIndex)
		let line = markdownLineNumber(forUTF16Offset: charIndex)

		var subLine: CGFloat = 0
		if glyphIndex < layoutManager.numberOfGlyphs {
			let fragRect = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: nil)
			if fragRect.height > 0 {
				subLine = max(0, min(1, (contentTopY - fragRect.minY) / fragRect.height))
			}
		}

		let exactLine = Double(line) + Double(subLine)
		container.syncScroll(toLine: exactLine, totalLines: totalLines, fraction: Double(fraction))
	}

	private func syncEditorScrollFromPreview(line: Double, fraction: Double)
	{
		guard markdownPreviewMode == .split,
			  let scrollView = textView?.enclosingScrollView,
			  let layoutManager = textView?.layoutManager else { return }

		ensureMarkdownLineStartOffsets()
		let insets = scrollView.contentView.contentInsets
		let visibleRect = scrollView.documentVisibleRect
		let minY = -insets.top
		let maxY = max(minY, textView.bounds.height - visibleRect.height + insets.bottom)
		guard maxY > minY else { return }

		let targetY: CGFloat
		if fraction <= 0.002 {
			targetY = minY
		} else if fraction >= 0.995 {
			targetY = maxY
		} else {
			let totalLines = markdownLineStartOffsets.count
			let clampedLine = max(1.0, min(Double(totalLines), line))
			let baseLine = Int(floor(clampedLine))
			let subFrac = CGFloat(clampedLine - Double(baseLine))

			func editorY(forOneBasedLine l: Int) -> CGFloat? {
				let idx = min(max(0, l - 1), totalLines - 1)
				let utf16 = markdownLineStartOffsets[idx]
				let nsLen = (textView.string as NSString).length
				guard nsLen > 0 else { return 0 }
				let safeChar = min(max(0, utf16), max(0, nsLen - 1))
				let glyphRange = layoutManager.glyphRange(forCharacterRange: NSRange(location: safeChar, length: 0), actualCharacterRange: nil)
				guard glyphRange.location < layoutManager.numberOfGlyphs else {
					return layoutManager.extraLineFragmentRect.minY
				}
				return layoutManager.lineFragmentRect(forGlyphAt: glyphRange.location, effectiveRange: nil).minY
			}

			if let y0 = editorY(forOneBasedLine: baseLine) {
				let y1 = (baseLine < totalLines ? editorY(forOneBasedLine: baseLine + 1) : nil) ?? (y0 + (textView.font?.pointSize ?? 14) * 1.4)
				let docY = y0 + (y1 - y0) * subFrac + textView.textContainerInset.height
				targetY = max(minY, min(maxY, docY - insets.top))
			} else {
				targetY = minY + (maxY - minY) * CGFloat(fraction)
			}
		}

		let clipView = scrollView.contentView
		if abs(clipView.bounds.origin.y - targetY) < 0.5 { return }

		lastPreviewDrivenScrollTime = CFAbsoluteTimeGetCurrent()
		isApplyingPreviewScrollToEditor = true
		defer { isApplyingPreviewScrollToEditor = false }

		clipView.setBoundsOrigin(NSPoint(x: clipView.bounds.origin.x, y: targetY))
		scrollView.reflectScrolledClipView(clipView)
		updateHUDCaretProximity()
	}

	private func toggleMarkdownTaskCheckbox(atLine targetLine: Int)
	{
		guard targetLine >= 1, let textView, let storage = textView.textStorage else { return }
		let ns = storage.string as NSString
		guard ns.length > 0 else { return }

		var currentLine = 1
		var location = 0
		var foundRange: NSRange?
		while location < ns.length {
			let lineRange = ns.lineRange(for: NSRange(location: location, length: 0))
			if currentLine == targetLine {
				foundRange = lineRange
				break
			}
			location = NSMaxRange(lineRange)
			currentLine += 1
		}
		guard let lineRange = foundRange else { return }
		let lineText = ns.substring(with: lineRange)

		guard let regex = try? NSRegularExpression(pattern: "^([ \\t]*(?:[-*+]|\\d+[.)])[ \\t]+\\[)([ xX])(\\])"),
			  let match = regex.firstMatch(in: lineText, range: NSRange(location: 0, length: (lineText as NSString).length)) else { return }

		let stateRangeInLine = match.range(at: 2)
		let currentChar = (lineText as NSString).substring(with: stateRangeInLine)
		let replacement = (currentChar == " ") ? "x" : " "
		let docRange = NSRange(location: lineRange.location + stateRangeInLine.location, length: stateRangeInLine.length)

		if textView.shouldChangeText(in: docRange, replacementString: replacement) {
			storage.replaceCharacters(in: docRange, with: replacement)
			textView.didChangeText()
		}
	}

	private func jumpEditorToPreviewLine(_ line: Int)
	{
		guard markdownPreviewMode == .split, line >= 1, let textView else { return }
		_ = textView.jumpToLine(lineNumber: line)
	}

	@IBAction func exportMarkdownAsHTML(_ sender: Any?)
	{
		guard isMarkdownDocument else { return }
		let panel = NSSavePanel()
		panel.title = "Export Markdown as HTML"
		panel.allowedContentTypes = [.html]
		panel.canCreateDirectories = true
		panel.nameFieldStringValue = defaultExportBaseName + ".html"

		let completion: (NSApplication.ModalResponse) -> Void = { [weak self] response in
			guard let self, response == .OK, let url = panel.url else { return }
			let title = self.defaultExportBaseName
			let html = MarkdownHTMLRenderer.renderStandaloneHTML(
				markdown: self.textView?.string ?? "",
				title: title,
				theme: Preferences.instance.editorTheme
			)
			do {
				try html.write(to: url, atomically: true, encoding: .utf8)
				self.showActionFeedback(.exported(format: "HTML"))
			} catch {
				self.showActionFeedback(.exportFailed)
			}
		}

		if let window = view.window {
			panel.beginSheetModal(for: window, completionHandler: completion)
		} else {
			completion(panel.runModal())
		}
	}

	@IBAction func exportMarkdownAsPDF(_ sender: Any?)
	{
		guard isMarkdownDocument else { return }
		let panel = NSSavePanel()
		panel.title = "Export Markdown as PDF"
		panel.allowedContentTypes = [.pdf]
		panel.canCreateDirectories = true
		panel.nameFieldStringValue = defaultExportBaseName + ".pdf"

		let completion: (NSApplication.ModalResponse) -> Void = { [weak self] response in
			guard let self, response == .OK, let url = panel.url else { return }
			let title = self.defaultExportBaseName
			let html = MarkdownHTMLRenderer.renderStandaloneHTML(
				markdown: self.textView?.string ?? "",
				title: title,
				theme: PrintingEditorTheme(),
				forPrint: true
			)
			let baseURL = self.document?.fileURL?.deletingLastPathComponent()
			let exporter = MarkdownPDFExportRunner()
			self.markdownPDFExporter = exporter
			exporter.export(html: html, baseURL: baseURL, to: url) { [weak self] success in
				guard let self else { return }
				self.markdownPDFExporter = nil
				self.showActionFeedback(success ? .exported(format: "PDF") : .exportFailed)
			}
		}

		if let window = view.window {
			panel.beginSheetModal(for: window, completionHandler: completion)
		} else {
			completion(panel.runModal())
		}
	}

	private var defaultExportBaseName: String
	{
		if let url = document?.fileURL {
			let base = url.deletingPathExtension().lastPathComponent
			if !base.isEmpty { return base }
		}
		let display = document?.displayName ?? "Untitled"
		let stripped = (display as NSString).deletingPathExtension
		return stripped.isEmpty ? "Untitled" : stripped
	}
}

private final class MarkdownSplitDividerView: NSView
{
	var onDragDelta: ((NSPoint) -> Void)?
	var onDoubleClick: (() -> Void)?
	private let lineLayer = CALayer()
	private var trackingAreaRef: NSTrackingArea?
	private var isHovered = false
	private var isDragging = false
	private var baseColor: NSColor = .separatorColor

	override init(frame frameRect: NSRect)
	{
		super.init(frame: frameRect)
		wantsLayer = true
		layer?.addSublayer(lineLayer)
	}

	required init?(coder: NSCoder) { fatalError() }

	override func layout()
	{
		super.layout()
		let width: CGFloat = (isHovered || isDragging) ? 2.0 : 1.0
		CATransaction.begin()
		CATransaction.setDisableActions(true)
		lineLayer.frame = NSRect(x: round((bounds.width - width) * 0.5), y: 0, width: width, height: bounds.height)
		CATransaction.commit()
	}

	override func updateTrackingAreas()
	{
		super.updateTrackingAreas()
		if let existing = trackingAreaRef { removeTrackingArea(existing) }
		let area = NSTrackingArea(
			rect: bounds,
			options: [.mouseEnteredAndExited, .cursorUpdate, .activeInKeyWindow, .inVisibleRect],
			owner: self,
			userInfo: nil
		)
		addTrackingArea(area)
		trackingAreaRef = area
	}

	func updateColor(for theme: EditorTheme)
	{
		let isDark = theme.editorBackground.isDarkColor
		baseColor = isDark
			? NSColor.white.withAlphaComponent(0.12)
			: NSColor.black.withAlphaComponent(0.10)
		refreshLineAppearance()
	}

	private func refreshLineAppearance()
	{
		lineLayer.backgroundColor = (isHovered || isDragging)
			? NSColor.controlAccentColor.withAlphaComponent(0.65).cgColor
			: baseColor.cgColor
		needsLayout = true
	}

	override func cursorUpdate(with event: NSEvent)
	{
		NSCursor.resizeLeftRight.set()
	}

	override func mouseEntered(with event: NSEvent)
	{
		isHovered = true
		NSCursor.resizeLeftRight.set()
		refreshLineAppearance()
	}

	override func mouseExited(with event: NSEvent)
	{
		isHovered = false
		if !isDragging { NSCursor.arrow.set() }
		refreshLineAppearance()
	}

	override func mouseDown(with event: NSEvent)
	{
		if event.clickCount == 2 {
			onDoubleClick?()
			return
		}
		isDragging = true
		refreshLineAppearance()
		NSCursor.resizeLeftRight.push()
		defer {
			isDragging = false
			NSCursor.pop()
			refreshLineAppearance()
		}

		guard let window else { return }
		while let nextEvent = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
			if nextEvent.type == .leftMouseUp { break }
			if let superview {
				let pt = superview.convert(nextEvent.locationInWindow, from: nil)
				onDragDelta?(pt)
			}
		}
	}
}

private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler
{
	weak var delegate: WKScriptMessageHandler?
	init(delegate: WKScriptMessageHandler) { self.delegate = delegate }
	func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage)
	{
		delegate?.userContentController(userContentController, didReceive: message)
	}
}

private final class MarkdownPreviewContainerView: NSView, WKNavigationDelegate, WKScriptMessageHandler
{
	var onToggleTaskLine: ((Int) -> Void)?
	var onPreviewScroll: ((Double, Double) -> Void)?
	var onSelectSourceLine: ((Int) -> Void)?
	var onCopyCode: ((String) -> Void)?
	private let webView: WKWebView
	private var isDocumentLoaded = false
	private var loadedBaseURL: URL?
	private var pendingBodyHTML: String?
	private var pendingCSS: String?
	private var pendingScrollTarget: (line: Double, totalLines: Int, fraction: Double)?

	override init(frame frameRect: NSRect)
	{
		let controller = WKUserContentController()
		let config = WKWebViewConfiguration()
		config.userContentController = controller
		webView = WKWebView(frame: .zero, configuration: config)
		super.init(frame: frameRect)

		wantsLayer = true
		let proxy = WeakScriptMessageHandler(delegate: self)
		controller.add(proxy, name: "toggleTask")
		controller.add(proxy, name: "previewScroll")
		controller.add(proxy, name: "previewSelectLine")
		controller.add(proxy, name: "copyCode")

		webView.translatesAutoresizingMaskIntoConstraints = false
		webView.navigationDelegate = self
		webView.setValue(false, forKey: "drawsBackground")
		addSubview(webView)

		NSLayoutConstraint.activate([
			webView.leadingAnchor.constraint(equalTo: leadingAnchor),
			webView.trailingAnchor.constraint(equalTo: trailingAnchor),
			webView.topAnchor.constraint(equalTo: topAnchor),
			webView.bottomAnchor.constraint(equalTo: bottomAnchor),
		])
	}

	required init?(coder: NSCoder) { fatalError() }

	deinit
	{
		let uc = webView.configuration.userContentController
		uc.removeScriptMessageHandler(forName: "toggleTask")
		uc.removeScriptMessageHandler(forName: "previewScroll")
		uc.removeScriptMessageHandler(forName: "previewSelectLine")
		uc.removeScriptMessageHandler(forName: "copyCode")
	}

	func render(bodyHTML: String, css: String, backgroundColor: NSColor, baseURL: URL?, forceReload: Bool)
	{
		layer?.backgroundColor = backgroundColor.cgColor

		if !isDocumentLoaded || forceReload || loadedBaseURL != baseURL {
			isDocumentLoaded = false
			loadedBaseURL = baseURL
			pendingBodyHTML = nil
			pendingCSS = nil
			let fullHTML = MarkdownHTMLRenderer.wrapLiveShell(bodyHTML: bodyHTML, css: css)
			webView.loadHTMLString(fullHTML, baseURL: baseURL)
		} else {
			applyLiveUpdate(bodyHTML: bodyHTML, css: css)
		}
	}

	func updateThemeCSS(_ css: String, backgroundColor: NSColor)
	{
		layer?.backgroundColor = backgroundColor.cgColor
		guard isDocumentLoaded else {
			pendingCSS = css
			return
		}
		guard let json = jsonEncodedString(css) else { return }
		webView.evaluateJavaScript("window.__neonotoSetCSS && window.__neonotoSetCSS(\(json));", completionHandler: nil)
	}

	func syncScroll(toLine line: Double, totalLines: Int, fraction: Double)
	{
		guard isDocumentLoaded else {
			pendingScrollTarget = (line, totalLines, fraction)
			return
		}
		let safeFraction = max(0, min(1, fraction))
		webView.evaluateJavaScript("window.__neonotoSyncScroll && window.__neonotoSyncScroll(\(line), \(max(1, totalLines)), \(safeFraction));", completionHandler: nil)
	}

	private func applyLiveUpdate(bodyHTML: String, css: String)
	{
		guard let bodyJSON = jsonEncodedString(bodyHTML),
			  let cssJSON = jsonEncodedString(css) else { return }
		webView.evaluateJavaScript("window.__neonotoUpdate && window.__neonotoUpdate(\(bodyJSON), \(cssJSON));", completionHandler: nil)
	}

	private func jsonEncodedString(_ string: String) -> String?
	{
		guard let data = try? JSONSerialization.data(withJSONObject: [string], options: []),
			  let arrayString = String(data: data, encoding: .utf8),
			  arrayString.count >= 2 else { return nil }
		return String(arrayString.dropFirst().dropLast())
	}

	func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!)
	{
		isDocumentLoaded = true
		if let css = pendingCSS {
			pendingCSS = nil
			if let json = jsonEncodedString(css) {
				webView.evaluateJavaScript("window.__neonotoSetCSS && window.__neonotoSetCSS(\(json));", completionHandler: nil)
			}
		}
		if let body = pendingBodyHTML {
			pendingBodyHTML = nil
			if let json = jsonEncodedString(body) {
				webView.evaluateJavaScript("window.__neonotoSetBody && window.__neonotoSetBody(\(json));", completionHandler: nil)
			}
		}
		if let scroll = pendingScrollTarget {
			pendingScrollTarget = nil
			syncScroll(toLine: scroll.line, totalLines: scroll.totalLines, fraction: scroll.fraction)
		}
	}

	func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void)
	{
		if navigationAction.navigationType == .linkActivated, let url = navigationAction.request.url {
			if let scheme = url.scheme?.lowercased(), ["http", "https", "mailto"].contains(scheme) {
				NSWorkspace.shared.open(url)
				decisionHandler(.cancel)
				return
			}
			if url.fragment != nil, url.path == webView.url?.path {
				decisionHandler(.allow)
				return
			}
			if url.isFileURL {
				NSWorkspace.shared.open(url)
				decisionHandler(.cancel)
				return
			}
		}
		decisionHandler(.allow)
	}

	func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage)
	{
		switch message.name {
		case "toggleTask":
			if let line = message.body as? Int {
				onToggleTaskLine?(line)
			} else if let num = message.body as? NSNumber {
				onToggleTaskLine?(num.intValue)
			}
		case "previewScroll":
			if let dict = message.body as? [String: Any] {
				let line = (dict["line"] as? Double) ?? (dict["line"] as? NSNumber)?.doubleValue ?? 1.0
				let fraction = (dict["fraction"] as? Double) ?? (dict["fraction"] as? NSNumber)?.doubleValue ?? 0.0
				onPreviewScroll?(line, fraction)
			}
		case "previewSelectLine":
			if let line = message.body as? Int {
				onSelectSourceLine?(line)
			} else if let num = message.body as? NSNumber {
				onSelectSourceLine?(num.intValue)
			}
		case "copyCode":
			if let code = message.body as? String {
				onCopyCode?(code)
			}
		default:
			break
		}
	}
}

private final class MarkdownPDFExportRunner: NSObject, WKNavigationDelegate
{
	private let webView: WKWebView
	private var targetURL: URL?
	private var completion: ((Bool) -> Void)?

	override init()
	{
		let config = WKWebViewConfiguration()
		webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 612, height: 792), configuration: config)
		super.init()
		webView.navigationDelegate = self
	}

	func export(html: String, baseURL: URL?, to url: URL, completion: @escaping (Bool) -> Void)
	{
		self.targetURL = url
		self.completion = completion
		webView.loadHTMLString(html, baseURL: baseURL)
	}

	func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!)
	{
		guard let targetURL else {
			finish(false)
			return
		}
		let pdfConfig = WKPDFConfiguration()
		webView.createPDF(configuration: pdfConfig) { [weak self] result in
			DispatchQueue.main.async {
				guard let self else { return }
				switch result {
				case .success(let data):
					do {
						try data.write(to: targetURL, options: .atomic)
						self.finish(true)
					} catch {
						self.finish(false)
					}
				case .failure:
					self.finish(false)
				}
			}
		}
	}

	func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error)
	{
		finish(false)
	}

	private func finish(_ success: Bool)
	{
		let handler = completion
		completion = nil
		targetURL = nil
		handler?(success)
	}
}

enum MarkdownHTMLRenderer
{
	static func renderStandaloneHTML(markdown: String, title: String, theme: EditorTheme, forPrint: Bool = false) -> String
	{
		let body = renderBodyHTML(markdown)
		let css = themeCSS(theme: theme, topPadding: forPrint ? 28 : 40, bottomPadding: forPrint ? 28 : 48, forPrint: forPrint)
		return """
		<!DOCTYPE html>
		<html lang="en">
		<head>
		<meta charset="utf-8">
		<meta name="viewport" content="width=device-width, initial-scale=1">
		<title>\(escapeHTML(title))</title>
		<style>
		\(css)
		</style>
		</head>
		<body>
		<article class="md-body">\(body)</article>
		</body>
		</html>
		"""
	}

	static func wrapLiveShell(bodyHTML: String, css: String) -> String
	{
		return """
		<!DOCTYPE html>
		<html lang="en">
		<head>
		<meta charset="utf-8">
		<meta name="viewport" content="width=device-width, initial-scale=1">
		<style id="md-theme-style">
		\(css)
		</style>
		</head>
		<body>
		<article id="md-root" class="md-body">\(bodyHTML)</article>
		<script>
		(function() {
			const root = document.getElementById('md-root');
			const styleEl = document.getElementById('md-theme-style');
			let anchors = [];
			let anchorsDirty = true;
			let totalSourceLines = 1;
			let programmaticScrollUntil = 0;
			let scrollRafPending = false;

			function rebuildAnchors() {
				anchorsDirty = false;
				anchors = [];
				if (!root) { return; }
				const paddingTop = parseFloat(getComputedStyle(root).paddingTop) || 0;
				const scrollY = window.scrollY;
				const nodes = root.querySelectorAll('[data-line]');
				let lastLine = -1;
				for (let i = 0; i < nodes.length; i++) {
					const l = parseInt(nodes[i].getAttribute('data-line'), 10);
					if (isNaN(l) || l <= lastLine) { continue; }
					const top = Math.max(0, nodes[i].getBoundingClientRect().top + scrollY - paddingTop);
					anchors.push({ line: l, top: top });
					lastLine = l;
				}
			}

			function markAnchorsDirty() { anchorsDirty = true; }
			if (typeof ResizeObserver !== 'undefined' && root) {
				new ResizeObserver(markAnchorsDirty).observe(root);
			}
			window.addEventListener('resize', markAnchorsDirty, { passive: true });

			document.addEventListener('change', function(e) {
				const target = e.target;
				if (target && target.classList && target.classList.contains('md-task-checkbox')) {
					const line = parseInt(target.getAttribute('data-task-line'), 10);
					if (!isNaN(line) && window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.toggleTask) {
						window.webkit.messageHandlers.toggleTask.postMessage(line);
					}
				}
			});

			window.addEventListener('scroll', function() {
				if (performance.now() < programmaticScrollUntil) { return; }
				if (scrollRafPending) { return; }
				scrollRafPending = true;
				requestAnimationFrame(function() {
					scrollRafPending = false;
					if (performance.now() < programmaticScrollUntil) { return; }
					if (!window.webkit || !window.webkit.messageHandlers || !window.webkit.messageHandlers.previewScroll) { return; }
					const doc = document.documentElement;
					const maxScroll = Math.max(0, doc.scrollHeight - window.innerHeight);
					if (maxScroll <= 0) { return; }
					const y = Math.max(0, Math.min(maxScroll, window.scrollY));
					const fraction = y / maxScroll;

					if (anchorsDirty) { rebuildAnchors(); }
					let sourceLine = 1 + fraction * Math.max(0, totalSourceLines - 1);
					if (anchors.length > 0) {
						if (y <= anchors[0].top) {
							const t = anchors[0].top > 0 ? y / anchors[0].top : 1;
							sourceLine = 1 + (anchors[0].line - 1) * t;
						} else {
							let lo = 0, hi = anchors.length - 1;
							while (lo < hi) {
								const mid = (lo + hi + 1) >> 1;
								if (anchors[mid].top <= y) { lo = mid; } else { hi = mid - 1; }
							}
							const prev = anchors[lo];
							const next = (lo + 1 < anchors.length) ? anchors[lo + 1] : null;
							if (next && next.top > prev.top) {
								const ratio = (y - prev.top) / (next.top - prev.top);
								sourceLine = prev.line + (next.line - prev.line) * ratio;
							} else {
								const rem = Math.max(1, maxScroll - prev.top);
								const ratio = Math.max(0, Math.min(1, (y - prev.top) / rem));
								const endLine = Math.max(prev.line + 1, totalSourceLines);
								sourceLine = prev.line + (endLine - prev.line) * ratio;
							}
						}
					}
					window.webkit.messageHandlers.previewScroll.postMessage({ line: sourceLine, fraction: fraction });
				});
			}, { passive: true });

			function decorateCodeCopyButtons() {
				if (!root) { return; }
				const pres = root.querySelectorAll('pre');
				for (let i = 0; i < pres.length; i++) {
					const pre = pres[i];
					if (pre.querySelector('.md-code-copy-btn')) { continue; }
					const btn = document.createElement('button');
					btn.type = 'button';
					btn.className = 'md-code-copy-btn';
					btn.textContent = 'Copy';
					btn.addEventListener('click', function(ev) {
						ev.stopPropagation();
						ev.preventDefault();
						const codeEl = pre.querySelector('code');
						const text = codeEl ? codeEl.textContent : '';
						if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.copyCode) {
							window.webkit.messageHandlers.copyCode.postMessage(text);
						}
						btn.textContent = 'Copied';
						setTimeout(function() { btn.textContent = 'Copy'; }, 1200);
					});
					pre.appendChild(btn);
				}
			}

			root && root.addEventListener('click', function(e) {
				const target = e.target;
				if (!target) { return; }
				if (target.closest('a, input, button')) { return; }
				const sel = window.getSelection();
				if (sel && sel.toString().length > 0) { return; }
				const block = target.closest('[data-line]');
				if (!block) { return; }
				const line = parseInt(block.getAttribute('data-line'), 10);
				if (!isNaN(line) && window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.previewSelectLine) {
					window.webkit.messageHandlers.previewSelectLine.postMessage(line);
				}
			});

			decorateCodeCopyButtons();

			window.__neonotoSetCSS = function(css) {
				if (styleEl) { styleEl.textContent = css; }
				markAnchorsDirty();
			};
			window.__neonotoSetBody = function(html) {
				if (root) { root.innerHTML = html; decorateCodeCopyButtons(); }
				markAnchorsDirty();
			};
			window.__neonotoUpdate = function(html, css) {
				if (styleEl) { styleEl.textContent = css; }
				if (root) { root.innerHTML = html; decorateCodeCopyButtons(); }
				markAnchorsDirty();
			};
			window.__neonotoSyncScroll = function(line, totalLines, fraction) {
				totalSourceLines = Math.max(1, totalLines || 1);
				const doc = document.documentElement;
				const maxScroll = Math.max(0, doc.scrollHeight - window.innerHeight);
				if (maxScroll <= 0) { return; }

				let targetY = maxScroll * fraction;
				if (fraction <= 0.002) {
					targetY = 0;
				} else if (fraction >= 0.995) {
					targetY = maxScroll;
				} else {
					if (anchorsDirty) { rebuildAnchors(); }
					if (anchors.length > 0) {
						if (line <= anchors[0].line) {
							const denom = Math.max(1, anchors[0].line - 1);
							const t = Math.max(0, Math.min(1, (line - 1) / denom));
							targetY = anchors[0].top * t;
						} else {
							let lo = 0, hi = anchors.length - 1;
							while (lo < hi) {
								const mid = (lo + hi + 1) >> 1;
								if (anchors[mid].line <= line) { lo = mid; } else { hi = mid - 1; }
							}
							const prev = anchors[lo];
							const next = (lo + 1 < anchors.length) ? anchors[lo + 1] : null;
							if (next && next.line > prev.line) {
								const ratio = (line - prev.line) / (next.line - prev.line);
								targetY = prev.top + (next.top - prev.top) * ratio;
							} else {
								const span = Math.max(1, totalSourceLines - prev.line);
								const ratio = Math.max(0, Math.min(1, (line - prev.line) / span));
								targetY = prev.top + (maxScroll - prev.top) * ratio;
							}
						}
					}
				}
				targetY = Math.max(0, Math.min(maxScroll, targetY));
				if (Math.abs(window.scrollY - targetY) < 0.5) { return; }
				programmaticScrollUntil = performance.now() + 90;
				window.scrollTo(0, targetY);
			};
		})();
		</script>
		</body>
		</html>
		"""
	}

	static func themeCSS(theme: EditorTheme, topPadding: CGFloat, bottomPadding: CGFloat, forPrint: Bool = false) -> String
	{
		let isDark = !forPrint && theme.editorBackground.isDarkColor
		let bg = cssHex(theme.editorBackground)
		let fg = cssHex(theme.editorForeground)
		let muted = cssHex(theme.lineNumbersForeground)
		let accent = cssHex(NSColor.controlAccentColor)
		let surface = isDark ? "rgba(255,255,255,0.06)" : "rgba(0,0,0,0.04)"
		let surfaceStrong = isDark ? "rgba(255,255,255,0.09)" : "rgba(0,0,0,0.065)"
		let border = isDark ? "rgba(255,255,255,0.13)" : "rgba(0,0,0,0.11)"
		let quoteBar = isDark ? "rgba(255,255,255,0.24)" : "rgba(0,0,0,0.20)"
		let scrollbarThumb = isDark ? "rgba(255,255,255,0.24)" : "rgba(0,0,0,0.22)"
		let scrollbarHover = isDark ? "rgba(255,255,255,0.38)" : "rgba(0,0,0,0.38)"
		let colorScheme = isDark ? "dark" : "light"

		return """
		:root {
			color-scheme: \(colorScheme);
			--md-bg: \(bg);
			--md-fg: \(fg);
			--md-muted: \(muted);
			--md-accent: \(accent);
			--md-surface: \(surface);
			--md-surface-strong: \(surfaceStrong);
			--md-border: \(border);
			--md-quote: \(quoteBar);
		}
		* { box-sizing: border-box; }
		html, body {
			margin: 0;
			padding: 0;
			background: var(--md-bg);
			color: var(--md-fg);
			font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Helvetica Neue", sans-serif;
			font-size: 14.5px;
			line-height: 1.65;
			-webkit-font-smoothing: antialiased;
		}
		::-webkit-scrollbar { width: 8px; height: 8px; }
		::-webkit-scrollbar-track { background: transparent; }
		::-webkit-scrollbar-thumb {
			background: \(scrollbarThumb);
			border-radius: 4px;
			border: 2px solid transparent;
			background-clip: content-box;
		}
		::-webkit-scrollbar-thumb:hover { background: \(scrollbarHover); background-clip: content-box; }
		.md-body {
			width: 100%;
			margin: 0;
			padding: \(Int(round(topPadding)))px 32px \(Int(round(bottomPadding)))px 32px;
			word-wrap: break-word;
		}
		.md-body > *:first-child { margin-top: 0; }
		h1, h2, h3, h4, h5, h6 {
			font-family: -apple-system, BlinkMacSystemFont, "SF Pro Display", "Helvetica Neue", sans-serif;
			font-weight: 650;
			line-height: 1.28;
			margin: 1.45em 0 0.55em 0;
			letter-spacing: -0.015em;
		}
		h1 { font-size: 1.9em; padding-bottom: 0.28em; border-bottom: 1px solid var(--md-border); }
		h2 { font-size: 1.48em; padding-bottom: 0.22em; border-bottom: 1px solid var(--md-border); }
		h3 { font-size: 1.22em; }
		h4 { font-size: 1.05em; }
		h5 { font-size: 0.94em; color: var(--md-muted); }
		h6 { font-size: 0.88em; color: var(--md-muted); }
		p { margin: 0 0 0.95em 0; }
		a { color: var(--md-accent); text-decoration: none; }
		a:hover { text-decoration: underline; }
		strong { font-weight: 650; }
		del { opacity: 0.68; }
		hr {
			border: 0;
			border-top: 1px solid var(--md-border);
			margin: 1.75em 0;
		}
		blockquote {
			margin: 0 0 1em 0;
			padding: 0.15em 0 0.15em 1em;
			border-left: 3px solid var(--md-quote);
			color: var(--md-muted);
		}
		blockquote > *:last-child { margin-bottom: 0; }
		ul, ol {
			margin: 0 0 1em 0;
			padding-left: 1.6em;
		}
		li { margin: 0.24em 0; }
		li > ul, li > ol { margin: 0.22em 0 0.22em 0; }
		ul.md-task-list { list-style: none; padding-left: 0.2em; }
		li.md-task-item { display: flex; align-items: baseline; gap: 0.52em; }
		input.md-task-checkbox {
			accent-color: var(--md-accent);
			width: 14px;
			height: 14px;
			margin: 0;
			transform: translateY(2px);
			cursor: pointer;
			flex-shrink: 0;
		}
		li.md-task-done > .md-task-label { opacity: 0.62; text-decoration: line-through; }
		code {
			font-family: "SF Mono", ui-monospace, Menlo, Monaco, monospace;
			font-size: 0.87em;
			background: var(--md-surface);
			padding: 0.15em 0.4em;
			border-radius: 5px;
		}
		pre {
			position: relative;
			background: var(--md-surface);
			border: 1px solid var(--md-border);
			border-radius: 8px;
			padding: 13px 15px;
			overflow-x: auto;
			margin: 0 0 1.1em 0;
			line-height: 1.5;
		}
		pre code {
			background: transparent;
			padding: 0;
			border-radius: 0;
			font-size: 0.86em;
		}
		.md-code-lang {
			position: absolute;
			top: 6px;
			right: 10px;
			font-family: -apple-system, BlinkMacSystemFont, sans-serif;
			font-size: 10px;
			font-weight: 600;
			text-transform: uppercase;
			letter-spacing: 0.04em;
			color: var(--md-muted);
			user-select: none;
		}
		table {
			border-collapse: collapse;
			width: 100%;
			margin: 0 0 1.2em 0;
			font-size: 0.94em;
		}
		th, td {
			border: 1px solid var(--md-border);
			padding: 7px 11px;
			text-align: left;
		}
		th {
			background: var(--md-surface-strong);
			font-weight: 600;
		}
		tr:nth-child(even) td { background: var(--md-surface); }
		img {
			max-width: 100%;
			height: auto;
			border-radius: 6px;
		}
		\(forPrint ? "" : """
		.md-code-copy-btn {
			position: absolute;
			top: 6px;
			right: 8px;
			font-size: 11px;
			font-family: -apple-system, BlinkMacSystemFont, sans-serif;
			padding: 2px 8px;
			border-radius: 5px;
			border: 1px solid var(--md-border);
			background: var(--md-bg);
			color: var(--md-muted);
			cursor: pointer;
			opacity: 0;
			transition: opacity 0.14s ease, color 0.14s ease;
		}
		pre:hover .md-code-copy-btn { opacity: 1; }
		.md-code-copy-btn:hover { color: var(--md-fg); border-color: var(--md-accent); }
		pre:hover .md-code-lang { opacity: 0; }
		""")
		@media print {
			body { background: #ffffff; color: #111111; }
			.md-body { max-width: none; padding: 0; }
			pre, blockquote, table, img { break-inside: avoid; }
		}
		"""
	}

	private static func cssHex(_ color: NSColor) -> String
	{
		let rgb = color.usingColorSpace(.sRGB) ?? color
		let r = Int(round(max(0, min(1, rgb.redComponent)) * 255))
		let g = Int(round(max(0, min(1, rgb.greenComponent)) * 255))
		let b = Int(round(max(0, min(1, rgb.blueComponent)) * 255))
		return String(format: "#%02x%02x%02x", r, g, b)
	}

	static func renderBodyHTML(_ markdown: String) -> String
	{
		let normalized = markdown
			.replacingOccurrences(of: "\r\n", with: "\n")
			.replacingOccurrences(of: "\r", with: "\n")
		let lines = normalized.components(separatedBy: "\n")
		return renderBlocks(lines, startLineOffset: 1)
	}

	private static func renderBlocks(_ lines: [String], startLineOffset: Int) -> String
	{
		var out: [String] = []
		var i = 0
		let count = lines.count

		while i < count {
			let line = lines[i]
			let trimmed = line.trimmingCharacters(in: .whitespaces)
			let lineNum = startLineOffset + i

			if trimmed.isEmpty {
				i += 1
				continue
			}

			// Fenced code block (``` or ~~~)
			if let fence = parseFenceOpen(trimmed) {
				let startNum = lineNum
				i += 1
				var codeLines: [String] = []
				while i < count {
					let candidate = lines[i].trimmingCharacters(in: .whitespaces)
					if isFenceClose(candidate, marker: fence.marker, minLength: fence.length) {
						i += 1
						break
					}
					codeLines.append(lines[i])
					i += 1
				}
				let endNum = startLineOffset + i - 1
				let langBadge = fence.language.isEmpty ? "" : "<span class=\"md-code-lang\">\(escapeHTML(fence.language))</span>"
				let codeClass = fence.language.isEmpty ? "" : " class=\"language-\(escapeHTML(fence.language))\""
				out.append("<pre data-line=\"\(startNum)\" data-line-end=\"\(max(startNum, endNum))\">\(langBadge)<code\(codeClass)>\(escapeHTML(codeLines.joined(separator: "\n")))</code></pre>")
				continue
			}

			// ATX Heading (# .. ######)
			if let heading = parseHeading(trimmed) {
				let slug = slugify(heading.text)
				out.append("<h\(heading.level) id=\"\(slug)\" data-line=\"\(lineNum)\" data-line-end=\"\(lineNum)\">\(renderInline(heading.text))</h\(heading.level)>")
				i += 1
				continue
			}

			// Horizontal rule
			if isHorizontalRule(trimmed) {
				out.append("<hr data-line=\"\(lineNum)\" data-line-end=\"\(lineNum)\">")
				i += 1
				continue
			}

			// GFM Table (header row + separator row)
			if i + 1 < count,
			   trimmed.contains("|"),
			   let alignments = parseTableSeparator(lines[i + 1]) {
				let startNum = lineNum
				let headers = splitTableRow(line)
				i += 2
				var rows: [[String]] = []
				while i < count {
					let rowTrimmed = lines[i].trimmingCharacters(in: .whitespaces)
					if rowTrimmed.isEmpty || !rowTrimmed.contains("|") { break }
					rows.append(splitTableRow(lines[i]))
					i += 1
				}
				let endNum = startLineOffset + i - 1
				var tableHTML = "<table data-line=\"\(startNum)\" data-line-end=\"\(max(startNum, endNum))\"><thead><tr>"
				for (colIdx, cell) in headers.enumerated() {
					let align = colIdx < alignments.count ? alignments[colIdx] : ""
					let style = align.isEmpty ? "" : " style=\"text-align:\(align)\""
					tableHTML += "<th data-row=\"-1\" data-col=\"\(colIdx)\"\(style)>\(renderInline(cell))</th>"
				}
				tableHTML += "</tr></thead>"
				if !rows.isEmpty {
					tableHTML += "<tbody>"
					for (rowIdx, row) in rows.enumerated() {
						tableHTML += "<tr>"
						for colIdx in 0..<max(headers.count, row.count) {
							let cell = colIdx < row.count ? row[colIdx] : ""
							let align = colIdx < alignments.count ? alignments[colIdx] : ""
							let style = align.isEmpty ? "" : " style=\"text-align:\(align)\""
							tableHTML += "<td data-row=\"\(rowIdx)\" data-col=\"\(colIdx)\"\(style)>\(renderInline(cell))</td>"
						}
						tableHTML += "</tr>"
					}
					tableHTML += "</tbody>"
				}
				tableHTML += "</table>"
				out.append(tableHTML)
				continue
			}

			// Blockquote
			if trimmed.hasPrefix(">") {
				let startNum = lineNum
				var quoteLines: [String] = []
				while i < count {
					let qTrimmed = lines[i].trimmingCharacters(in: .whitespaces)
					if qTrimmed.hasPrefix(">") {
						var stripped = String(qTrimmed.dropFirst())
						if stripped.hasPrefix(" ") { stripped.removeFirst() }
						quoteLines.append(stripped)
						i += 1
					} else {
						break
					}
				}
				let endNum = startLineOffset + i - 1
				let inner = renderBlocks(quoteLines, startLineOffset: startNum)
				out.append("<blockquote data-line=\"\(startNum)\" data-line-end=\"\(max(startNum, endNum))\">\(inner)</blockquote>")
				continue
			}

			// List (unordered / ordered / task list)
			if parseListItem(line) != nil {
				let (listHTML, nextIndex) = parseList(lines, startIndex: i, startLineOffset: startLineOffset)
				out.append(listHTML)
				i = nextIndex
				continue
			}

			// Paragraph
			let startNum = lineNum
			var paraLines: [String] = []
			while i < count {
				let cur = lines[i]
				let curTrim = cur.trimmingCharacters(in: .whitespaces)
				if curTrim.isEmpty { break }
				if !paraLines.isEmpty {
					if parseFenceOpen(curTrim) != nil
						|| parseHeading(curTrim) != nil
						|| isHorizontalRule(curTrim)
						|| curTrim.hasPrefix(">")
						|| parseListItem(cur) != nil {
						break
					}
					if i + 1 < count && curTrim.contains("|") && parseTableSeparator(lines[i + 1]) != nil {
						break
					}
				}
				paraLines.append(curTrim)
				i += 1
			}
			let endNum = startLineOffset + i - 1
			let joined = paraLines.map { renderInline($0) }.joined(separator: "<br>")
			out.append("<p data-line=\"\(startNum)\" data-line-end=\"\(max(startNum, endNum))\">\(joined)</p>")
		}

		return out.joined(separator: "\n")
	}

	private struct FenceOpen { let marker: Character; let length: Int; let language: String }

	private static func parseFenceOpen(_ trimmed: String) -> FenceOpen?
	{
		guard let first = trimmed.first, first == "`" || first == "~" else { return nil }
		let count = trimmed.prefix { $0 == first }.count
		guard count >= 3 else { return nil }
		let rest = trimmed.dropFirst(count).trimmingCharacters(in: .whitespaces)
		if first == "`" && rest.contains("`") { return nil }
		let lang = rest.components(separatedBy: .whitespaces).first ?? ""
		return FenceOpen(marker: first, length: count, language: lang)
	}

	private static func isFenceClose(_ trimmed: String, marker: Character, minLength: Int) -> Bool
	{
		let count = trimmed.prefix { $0 == marker }.count
		guard count >= minLength else { return false }
		return trimmed.dropFirst(count).trimmingCharacters(in: .whitespaces).isEmpty
	}

	private static func parseHeading(_ trimmed: String) -> (level: Int, text: String)?
	{
		let hashes = trimmed.prefix { $0 == "#" }.count
		guard hashes >= 1 && hashes <= 6 else { return nil }
		let after = trimmed.dropFirst(hashes)
		guard after.isEmpty || after.first == " " || after.first == "\t" else { return nil }
		var text = after.trimmingCharacters(in: .whitespaces)
		while text.hasSuffix("#") {
			let withoutHash = text.dropLast()
			if withoutHash.isEmpty || withoutHash.last == " " || withoutHash.last == "#" {
				text = String(withoutHash)
			} else {
				break
			}
		}
		text = text.trimmingCharacters(in: .whitespaces)
		return (hashes, text)
	}

	private static func isHorizontalRule(_ trimmed: String) -> Bool
	{
		let stripped = trimmed.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "\t", with: "")
		guard stripped.count >= 3, let first = stripped.first, first == "-" || first == "*" || first == "_" else { return false }
		return stripped.allSatisfy { $0 == first }
	}

	private static func parseTableSeparator(_ line: String) -> [String]?
	{
		let trimmed = line.trimmingCharacters(in: .whitespaces)
		guard trimmed.contains("|") || trimmed.contains("-") else { return nil }
		let cells = splitTableRow(trimmed)
		guard !cells.isEmpty else { return nil }
		var alignments: [String] = []
		for cell in cells {
			let c = cell.trimmingCharacters(in: .whitespaces)
			guard c.count >= 3 else { return nil }
			let leftColon = c.hasPrefix(":")
			let rightColon = c.hasSuffix(":")
			let core = c.trimmingCharacters(in: CharacterSet(charactersIn: ":"))
			guard !core.isEmpty, core.allSatisfy({ $0 == "-" }) else { return nil }
			if leftColon && rightColon { alignments.append("center") }
			else if rightColon { alignments.append("right") }
			else if leftColon { alignments.append("left") }
			else { alignments.append("") }
		}
		return alignments
	}

	private static func splitTableRow(_ line: String) -> [String]
	{
		var s = line.trimmingCharacters(in: .whitespaces)
		if s.hasPrefix("|") { s.removeFirst() }
		if s.hasSuffix("|") { s.removeLast() }
		return s.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
	}

	private struct ListItemInfo
	{
		let indent: Int
		let isOrdered: Bool
		let taskChecked: Bool?
		let content: String
	}

	private static func parseListItem(_ line: String) -> ListItemInfo?
	{
		var indent = 0
		var idx = line.startIndex
		while idx < line.endIndex {
			if line[idx] == " " { indent += 1 }
			else if line[idx] == "\t" { indent += 4 }
			else { break }
			idx = line.index(after: idx)
		}
		let rest = line[idx...]
		guard !rest.isEmpty else { return nil }

		var isOrdered = false
		var afterMarker: Substring?

		if let first = rest.first, first == "-" || first == "*" || first == "+" {
			let next = rest.dropFirst()
			if next.first == " " || next.first == "\t" {
				afterMarker = next.dropFirst()
			}
		} else {
			let digits = rest.prefix { $0.isNumber }
			if !digits.isEmpty {
				let afterDigits = rest.dropFirst(digits.count)
				if let delim = afterDigits.first, delim == "." || delim == ")" {
					let afterDelim = afterDigits.dropFirst()
					if afterDelim.first == " " || afterDelim.first == "\t" {
						isOrdered = true
						afterMarker = afterDelim.dropFirst()
					}
				}
			}
		}

		guard let contentSub = afterMarker else { return nil }
		let contentTrimmed = contentSub.trimmingCharacters(in: .whitespaces)

		if contentTrimmed.hasPrefix("[ ] ") || contentTrimmed == "[ ]" {
			let text = String(contentTrimmed.dropFirst(min(4, contentTrimmed.count)))
			return ListItemInfo(indent: indent, isOrdered: isOrdered, taskChecked: false, content: text)
		}
		if contentTrimmed.hasPrefix("[x] ") || contentTrimmed.hasPrefix("[X] ") || contentTrimmed == "[x]" || contentTrimmed == "[X]" {
			let text = String(contentTrimmed.dropFirst(min(4, contentTrimmed.count)))
			return ListItemInfo(indent: indent, isOrdered: isOrdered, taskChecked: true, content: text)
		}
		return ListItemInfo(indent: indent, isOrdered: isOrdered, taskChecked: nil, content: contentTrimmed)
	}

	private static func parseList(_ lines: [String], startIndex: Int, startLineOffset: Int) -> (String, Int)
	{
		guard let firstItem = parseListItem(lines[startIndex]) else { return ("", startIndex) }
		let baseIndent = firstItem.indent
		let isOrdered = firstItem.isOrdered
		let isTaskList = firstItem.taskChecked != nil
		let tag = isOrdered ? "ol" : "ul"
		let listClass = (!isOrdered && isTaskList) ? " class=\"md-task-list\"" : ""
		var html = "<\(tag)\(listClass) data-line=\"\(startLineOffset + startIndex)\">"

		var i = startIndex
		while i < lines.count {
			guard let item = parseListItem(lines[i]) else { break }
			if item.indent < baseIndent { break }
			if item.indent == baseIndent && item.isOrdered != isOrdered { break }

			if item.indent > baseIndent {
				let (nested, nextIdx) = parseList(lines, startIndex: i, startLineOffset: startLineOffset)
				html += nested
				i = nextIdx
				continue
			}

			let lineNum = startLineOffset + i
			i += 1
			var nestedHTML = ""
			if i < lines.count, let nextItem = parseListItem(lines[i]), nextItem.indent > baseIndent {
				let (sub, nextIdx) = parseList(lines, startIndex: i, startLineOffset: startLineOffset)
				nestedHTML = sub
				i = nextIdx
			}

			if let checked = item.taskChecked {
				let checkedAttr = checked ? " checked" : ""
				let doneClass = checked ? " md-task-done" : ""
				html += "<li class=\"md-task-item\(doneClass)\" data-line=\"\(lineNum)\" data-line-end=\"\(lineNum)\"><input type=\"checkbox\" class=\"md-task-checkbox\" data-task-line=\"\(lineNum)\"\(checkedAttr)><span class=\"md-task-label\">\(renderInline(item.content))</span>\(nestedHTML)</li>"
			} else {
				html += "<li data-line=\"\(lineNum)\" data-line-end=\"\(lineNum)\">\(renderInline(item.content))\(nestedHTML)</li>"
			}
		}

		html += "</\(tag)>"
		return (html, i)
	}

	private static func renderInline(_ text: String) -> String
	{
		var placeholders: [String] = []
		func stash(_ html: String) -> String {
			let token = "\u{E000}\(placeholders.count)\u{E001}"
			placeholders.append(html)
			return token
		}

		var s = text

		// 1. Inline code spans (`...`)
		s = replaceRegex(s, pattern: "`([^`]+)`") { match in
			stash("<code>\(escapeHTML(match[1]))</code>")
		}

		// 2. Images ![alt](url)
		s = replaceRegex(s, pattern: "!\\[([^\\]]*)\\]\\(([^\\)\\s]+)(?:\\s+\"([^\"]*)\")?\\)") { match in
			let alt = escapeHTML(match[1])
			let src = escapeHTML(match[2])
			let titleAttr = match.count > 3 && !match[3].isEmpty ? " title=\"\(escapeHTML(match[3]))\"" : ""
			return stash("<img src=\"\(src)\" alt=\"\(alt)\"\(titleAttr)>")
		}

		// 3. Links [text](url)
		s = replaceRegex(s, pattern: "\\[([^\\]]+)\\]\\(([^\\)\\s]+)(?:\\s+\"([^\"]*)\")?\\)") { match in
			let href = escapeHTML(match[2])
			let titleAttr = match.count > 3 && !match[3].isEmpty ? " title=\"\(escapeHTML(match[3]))\"" : ""
			let inner = renderInlineFormattingOnly(escapeHTML(match[1]))
			return stash("<a href=\"\(href)\"\(titleAttr)>\(inner)</a>")
		}

		// 4. Autolinks <https://...>
		s = replaceRegex(s, pattern: "<(https?://[^>\\s]+)>") { match in
			let url = escapeHTML(match[1])
			return stash("<a href=\"\(url)\">\(url)</a>")
		}

		// 5. Escape remaining HTML and apply inline emphasis
		s = escapeHTML(s)
		s = renderInlineFormattingOnly(s)

		// 6. Restore stashed HTML tokens
		for (index, html) in placeholders.enumerated() {
			s = s.replacingOccurrences(of: "\u{E000}\(index)\u{E001}", with: html)
		}
		return s
	}

	private static func renderInlineFormattingOnly(_ escapedText: String) -> String
	{
		var s = escapedText
		// Strikethrough ~~text~~
		s = replaceRegex(s, pattern: "~~([^~]+)~~") { "<s>\($0[1])</s>" }
		// Bold + Italic ***text***
		s = replaceRegex(s, pattern: "\\*\\*\\*([^*]+)\\*\\*\\*") { "<strong><em>\($0[1])</em></strong>" }
		// Bold **text** or __text__
		s = replaceRegex(s, pattern: "\\*\\*([^*]+)\\*\\*") { "<strong>\($0[1])</strong>" }
		s = replaceRegex(s, pattern: "(?<![\\w])__([^_]+)__(?![\\w])") { "<strong>\($0[1])</strong>" }
		// Italic *text* or _text_
		s = replaceRegex(s, pattern: "\\*([^*]+)\\*") { "<em>\($0[1])</em>" }
		s = replaceRegex(s, pattern: "(?<![\\w])_([^_]+)_(?![\\w])") { "<em>\($0[1])</em>" }
		return s
	}

	private static func replaceRegex(_ input: String, pattern: String, transform: ([String]) -> String) -> String
	{
		guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return input }
		let ns = input as NSString
		let matches = regex.matches(in: input, range: NSRange(location: 0, length: ns.length))
		guard !matches.isEmpty else { return input }
		let result = NSMutableString(string: input)
		for match in matches.reversed() {
			var groups: [String] = []
			for idx in 0..<match.numberOfRanges {
				let r = match.range(at: idx)
				groups.append(r.location != NSNotFound ? ns.substring(with: r) : "")
			}
			result.replaceCharacters(in: match.range, with: transform(groups))
		}
		return result as String
	}

	private static func slugify(_ text: String) -> String
	{
		let lowered = text.lowercased()
		let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "- "))
		let filtered = lowered.unicodeScalars.filter { allowed.contains($0) }
		return String(String.UnicodeScalarView(filtered))
			.trimmingCharacters(in: .whitespaces)
			.replacingOccurrences(of: " ", with: "-")
	}

	private static func escapeHTML(_ string: String) -> String
	{
		string
			.replacingOccurrences(of: "&", with: "&amp;")
			.replacingOccurrences(of: "<", with: "&lt;")
			.replacingOccurrences(of: ">", with: "&gt;")
			.replacingOccurrences(of: "\"", with: "&quot;")
	}
}

// MARK: - Markdown Editor Formatting Toolbar

extension EditorViewController
{
	private var shouldShowMarkdownFormatBar: Bool
	{
		isMarkdownDocument && markdownPreviewMode != .preview && Preferences.instance.showsMarkdownToolbar
	}

	@IBAction func toggleMarkdownToolbar(_ sender: Any?)
	{
		guard isMarkdownDocument else { return }
		Preferences.instance.showsMarkdownToolbar.flip()
	}

	private func updateMarkdownFormatBarVisibility()
	{
		let show = shouldShowMarkdownFormatBar
		if show && markdownFormatBar == nil {
			ensureMarkdownFormatBar()
		}
		if let bar = markdownFormatBar {
			bar.isHidden = !show
			if show {
				bar.applyTheme(Preferences.instance.editorTheme)
				bar.updateHeadingIndicator(level: textView?.markdownCurrentLineHeadingLevel() ?? 0)
			}
		}
		updateScrollViewInsets()
	}

	private func ensureMarkdownFormatBar()
	{
		guard markdownFormatBar == nil, let scrollView = textView?.enclosingScrollView else { return }
		let bar = MarkdownFormatBarView()
		bar.translatesAutoresizingMaskIntoConstraints = false
		bar.onAction = { [weak self] action in
			self?.performMarkdownFormatAction(action)
		}
		view.addSubview(bar, positioned: .above, relativeTo: scrollView)
		let initialTop = topBarOverlayHeight > 0 ? topBarOverlayHeight : view.safeAreaInsets.top
		let top = bar.topAnchor.constraint(equalTo: view.topAnchor, constant: initialTop)
		markdownFormatBarTopConstraint = top
		NSLayoutConstraint.activate([
			bar.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor),
			bar.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor),
			top,
			bar.heightAnchor.constraint(equalToConstant: MarkdownFormatBarView.preferredHeight),
		])
		bar.applyTheme(Preferences.instance.editorTheme)
		markdownFormatBar = bar
	}

	private func performMarkdownFormatAction(_ action: MarkdownFormatAction)
	{
		guard let textView else { return }
		view.window?.makeFirstResponder(textView)
		switch action {
		case .heading(let level): textView.markdownSetHeading(level: level)
		case .bold: textView.markdownToggleBold(nil)
		case .italic: textView.markdownToggleItalic(nil)
		case .strikethrough: textView.markdownToggleStrikethrough(nil)
		case .inlineCode: textView.markdownToggleInlineCode(nil)
		case .link: textView.markdownInsertLink(nil)
		case .image: textView.markdownInsertImage(nil)
		case .bulletList: textView.markdownToggleBulletList(nil)
		case .numberedList: textView.markdownToggleNumberedList(nil)
		case .taskList: textView.markdownToggleTaskList(nil)
		case .blockquote: textView.markdownToggleBlockquote(nil)
		case .codeBlock: textView.markdownInsertCodeBlock(nil)
		case .table(let cols, let rows): textView.markdownInsertTable(columns: cols, rows: rows)
		case .horizontalRule: textView.markdownInsertHorizontalRule(nil)
		}
		markdownFormatBar?.updateHeadingIndicator(level: textView.markdownCurrentLineHeadingLevel())
	}
}

private enum MarkdownFormatAction
{
	case heading(Int)
	case bold
	case italic
	case strikethrough
	case inlineCode
	case link
	case image
	case bulletList
	case numberedList
	case taskList
	case blockquote
	case codeBlock
	case table(columns: Int, rows: Int)
	case horizontalRule
}

private final class MarkdownFormatIconButton: NSButton
{
	private var isHovered = false
	private var trackingAreaRef: NSTrackingArea?
	var hoverFillColor: NSColor = NSColor.labelColor.withAlphaComponent(0.08)

	override init(frame frameRect: NSRect)
	{
		super.init(frame: frameRect)
		isBordered = false
		bezelStyle = .regularSquare
		focusRingType = .none
		refusesFirstResponder = true
		wantsLayer = true
		layer?.cornerRadius = 6
		layer?.cornerCurve = .continuous
	}

	required init?(coder: NSCoder) { fatalError() }

	override func updateTrackingAreas()
	{
		super.updateTrackingAreas()
		if let existing = trackingAreaRef { removeTrackingArea(existing) }
		let area = NSTrackingArea(
			rect: bounds,
			options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
			owner: self,
			userInfo: nil
		)
		addTrackingArea(area)
		trackingAreaRef = area
	}

	override func mouseEntered(with event: NSEvent)
	{
		isHovered = true
		layer?.backgroundColor = hoverFillColor.cgColor
	}

	override func mouseExited(with event: NSEvent)
	{
		isHovered = false
		layer?.backgroundColor = NSColor.clear.cgColor
	}
}

private final class MarkdownFormatBarView: NSView
{
	static let preferredHeight: CGFloat = 34.0
	var onAction: ((MarkdownFormatAction) -> Void)?

	private let bottomBorder = CALayer()
	private let headingButton = MarkdownFormatIconButton()
	private var iconButtons: [MarkdownFormatIconButton] = []
	private var dividerViews: [NSView] = []
	private var currentHeadingLevel: Int = 0
	private var tablePopover: NSPopover?

	override init(frame frameRect: NSRect)
	{
		super.init(frame: frameRect)
		wantsLayer = true
		layer?.addSublayer(bottomBorder)
		configureUI()
	}

	required init?(coder: NSCoder) { fatalError() }

	override func layout()
	{
		super.layout()
		CATransaction.begin()
		CATransaction.setDisableActions(true)
		bottomBorder.frame = NSRect(x: 0, y: 0, width: bounds.width, height: 1)
		CATransaction.commit()
	}

	private func configureUI()
	{
		let scroll = NSScrollView()
		scroll.drawsBackground = false
		scroll.hasVerticalScroller = false
		scroll.hasHorizontalScroller = false
		scroll.borderType = .noBorder
		scroll.translatesAutoresizingMaskIntoConstraints = false
		addSubview(scroll)
		NSLayoutConstraint.activate([
			scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
			scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
			scroll.topAnchor.constraint(equalTo: topAnchor),
			scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
		])

		let stack = NSStackView()
		stack.orientation = .horizontal
		stack.alignment = .centerY
		stack.spacing = 2
		stack.edgeInsets = NSEdgeInsets(top: 0, left: 10, bottom: 0, right: 10)
		stack.translatesAutoresizingMaskIntoConstraints = false

		// Heading dropdown button (standard editor icon: textformat.size)
		let symConfig = NSImage.SymbolConfiguration(pointSize: 12.5, weight: .medium)
		headingButton.image = NSImage(systemSymbolName: "textformat.size", accessibilityDescription: "Heading")?.withSymbolConfiguration(symConfig)
		headingButton.toolTip = "Heading Level"
		headingButton.target = self
		headingButton.action = #selector(showHeadingMenu(_:))
		headingButton.translatesAutoresizingMaskIntoConstraints = false
		NSLayoutConstraint.activate([
			headingButton.widthAnchor.constraint(equalToConstant: 28),
			headingButton.heightAnchor.constraint(equalToConstant: 24),
		])
		iconButtons.append(headingButton)
		stack.addArrangedSubview(headingButton)
		stack.addArrangedSubview(makeSeparator())

		let groups: [[(symbol: String, tip: String, selector: Selector)]] = [
			[
				("bold", "Bold (⌘B)", #selector(tapBold)),
				("italic", "Italic (⌘I)", #selector(tapItalic)),
				("strikethrough", "Strikethrough (⇧⌘X)", #selector(tapStrikethrough)),
				("chevron.left.forwardslash.chevron.right", "Inline Code (⌘E)", #selector(tapInlineCode)),
			],
			[
				("link", "Insert Link (⌘K)", #selector(tapLink)),
				("photo", "Insert Image (⇧⌘K)", #selector(tapImage)),
			],
			[
				("list.bullet", "Bullet List", #selector(tapBulletList)),
				("list.number", "Numbered List", #selector(tapNumberedList)),
				("checklist", "Task List", #selector(tapTaskList)),
				("text.quote", "Blockquote", #selector(tapBlockquote)),
				("curlybraces", "Code Block", #selector(tapCodeBlock)),
				("tablecells", "Insert Table…", #selector(showTablePicker(_:))),
				("minus", "Horizontal Rule", #selector(tapHorizontalRule)),
			]
		]

		for (groupIdx, group) in groups.enumerated() {
			if groupIdx > 0 { stack.addArrangedSubview(makeSeparator()) }
			for item in group {
				let btn = MarkdownFormatIconButton()
				btn.image = NSImage(systemSymbolName: item.symbol, accessibilityDescription: item.tip)?.withSymbolConfiguration(symConfig)
				btn.toolTip = item.tip
				btn.target = self
				btn.action = item.selector
				btn.translatesAutoresizingMaskIntoConstraints = false
				NSLayoutConstraint.activate([
					btn.widthAnchor.constraint(equalToConstant: 26),
					btn.heightAnchor.constraint(equalToConstant: 24),
				])
				iconButtons.append(btn)
				stack.addArrangedSubview(btn)
			}
		}

		let docView = NSView()
		docView.translatesAutoresizingMaskIntoConstraints = false
		docView.addSubview(stack)
		scroll.documentView = docView
		NSLayoutConstraint.activate([
			stack.leadingAnchor.constraint(equalTo: docView.leadingAnchor),
			stack.trailingAnchor.constraint(equalTo: docView.trailingAnchor),
			stack.topAnchor.constraint(equalTo: docView.topAnchor),
			stack.bottomAnchor.constraint(equalTo: docView.bottomAnchor),
			docView.heightAnchor.constraint(equalTo: scroll.heightAnchor),
		])
	}

	private func makeSeparator() -> NSView
	{
		let sep = NSView()
		sep.wantsLayer = true
		sep.translatesAutoresizingMaskIntoConstraints = false
		NSLayoutConstraint.activate([
			sep.widthAnchor.constraint(equalToConstant: 1),
			sep.heightAnchor.constraint(equalToConstant: 14),
		])
		dividerViews.append(sep)
		return sep
	}

	func applyTheme(_ theme: EditorTheme)
	{
		let isDark = theme.editorBackground.isDarkColor
		layer?.backgroundColor = theme.editorBackground.withAlphaComponent(0.94).cgColor
		let borderColor = isDark ? NSColor.white.withAlphaComponent(0.09) : NSColor.black.withAlphaComponent(0.08)
		bottomBorder.backgroundColor = borderColor.cgColor
		let tint = theme.editorForeground.withAlphaComponent(0.80)
		let hover = isDark ? NSColor.white.withAlphaComponent(0.10) : NSColor.black.withAlphaComponent(0.07)
		for btn in iconButtons {
			btn.contentTintColor = tint
			btn.hoverFillColor = hover
		}
		for sep in dividerViews {
			sep.layer?.backgroundColor = borderColor.cgColor
		}
	}

	func updateHeadingIndicator(level: Int)
	{
		currentHeadingLevel = level
		headingButton.toolTip = level > 0 ? "Heading \(level)" : "Paragraph / Heading"
	}

	@objc private func showHeadingMenu(_ sender: NSButton)
	{
		let menu = NSMenu(title: "Heading")
		let entries: [(String, Int)] = [
			("Paragraph", 0),
			("Heading 1", 1),
			("Heading 2", 2),
			("Heading 3", 3),
			("Heading 4", 4),
			("Heading 5", 5),
			("Heading 6", 6),
		]
		for (title, level) in entries {
			let item = NSMenuItem(title: title, action: #selector(selectHeadingLevel(_:)), keyEquivalent: "")
			item.target = self
			item.tag = level
			item.state = (currentHeadingLevel == level) ? .on : .off
			menu.addItem(item)
		}
		menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 2), in: sender)
	}

	@objc private func selectHeadingLevel(_ sender: NSMenuItem) { onAction?(.heading(sender.tag)) }
	@objc private func tapBold() { onAction?(.bold) }
	@objc private func tapItalic() { onAction?(.italic) }
	@objc private func tapStrikethrough() { onAction?(.strikethrough) }
	@objc private func tapInlineCode() { onAction?(.inlineCode) }
	@objc private func tapLink() { onAction?(.link) }
	@objc private func tapImage() { onAction?(.image) }
	@objc private func tapBulletList() { onAction?(.bulletList) }
	@objc private func tapNumberedList() { onAction?(.numberedList) }
	@objc private func tapTaskList() { onAction?(.taskList) }
	@objc private func tapBlockquote() { onAction?(.blockquote) }
	@objc private func tapCodeBlock() { onAction?(.codeBlock) }
	@objc private func tapHorizontalRule() { onAction?(.horizontalRule) }

	@objc private func showTablePicker(_ sender: NSButton)
	{
		if let existing = tablePopover, existing.isShown {
			existing.performClose(sender)
			return
		}
		let popover = NSPopover()
		popover.behavior = .transient
		popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
		let vc = NSViewController()
		let picker = MarkdownTablePickerView(frame: NSRect(x: 0, y: 0, width: 162, height: 184))
		picker.onSelect = { [weak self, weak popover] cols, rows in
			popover?.performClose(nil)
			self?.onAction?(.table(columns: cols, rows: rows))
		}
		vc.view = picker
		popover.contentViewController = vc
		tablePopover = popover
		popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .maxY)
	}
}

private final class MarkdownTablePickerView: NSView
{
	var onSelect: ((Int, Int) -> Void)?
	private let maxCols = 6
	private let maxRows = 6
	private let cellSize: CGFloat = 20
	private let spacing: CGFloat = 4
	private let inset: CGFloat = 11
	private var hoveredCols = 3
	private var hoveredRows = 2
	private let statusLabel = NSTextField(labelWithString: "3 × 2 Table")
	private var trackingAreaRef: NSTrackingArea?

	override var isFlipped: Bool { true }

	override init(frame frameRect: NSRect)
	{
		super.init(frame: frameRect)
		statusLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
		statusLabel.textColor = .secondaryLabelColor
		statusLabel.alignment = .center
		statusLabel.frame = NSRect(x: inset, y: inset + CGFloat(maxRows) * (cellSize + spacing) + 4, width: frameRect.width - inset * 2, height: 16)
		addSubview(statusLabel)
	}

	required init?(coder: NSCoder) { fatalError() }

	override func updateTrackingAreas()
	{
		super.updateTrackingAreas()
		if let existing = trackingAreaRef { removeTrackingArea(existing) }
		let area = NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
		addTrackingArea(area)
		trackingAreaRef = area
	}

	override func mouseMoved(with event: NSEvent)
	{
		let pt = convert(event.locationInWindow, from: nil)
		let col = Int(floor((pt.x - inset) / (cellSize + spacing))) + 1
		let row = Int(floor((pt.y - inset) / (cellSize + spacing))) + 1
		if col >= 1 && col <= maxCols && row >= 1 && row <= maxRows {
			if col != hoveredCols || row != hoveredRows {
				hoveredCols = col
				hoveredRows = row
				statusLabel.stringValue = "\(col) × \(row) Table"
				needsDisplay = true
			}
		}
	}

	override func mouseDown(with event: NSEvent)
	{
		mouseMoved(with: event)
		onSelect?(hoveredCols, hoveredRows)
	}

	override func draw(_ dirtyRect: NSRect)
	{
		super.draw(dirtyRect)
		for r in 0..<maxRows {
			for c in 0..<maxCols {
				let rect = NSRect(
					x: inset + CGFloat(c) * (cellSize + spacing),
					y: inset + CGFloat(r) * (cellSize + spacing),
					width: cellSize,
					height: cellSize
				)
				let path = NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4)
				let active = (c < hoveredCols && r < hoveredRows)
				if active {
					NSColor.controlAccentColor.withAlphaComponent(0.28).setFill()
					NSColor.controlAccentColor.withAlphaComponent(0.85).setStroke()
				} else {
					NSColor.labelColor.withAlphaComponent(0.06).setFill()
					NSColor.separatorColor.withAlphaComponent(0.45).setStroke()
				}
				path.fill()
				path.lineWidth = 1
				path.stroke()
			}
		}
	}
}

// MARK: - Markdown Block Popups (/ Slash Menu & Floating Selection Pill)

private struct MarkdownSlashCommand
{
	let id: String
	let title: String
	let hint: String
	let symbol: String
	let aliases: [String]
	let action: MarkdownFormatAction

	static let all: [MarkdownSlashCommand] = [
		MarkdownSlashCommand(id: "h1", title: "Heading 1", hint: "#", symbol: "textformat.size.larger", aliases: ["h1", "heading1", "title"], action: .heading(1)),
		MarkdownSlashCommand(id: "h2", title: "Heading 2", hint: "##", symbol: "textformat.size", aliases: ["h2", "heading2", "subtitle"], action: .heading(2)),
		MarkdownSlashCommand(id: "h3", title: "Heading 3", hint: "###", symbol: "textformat.size.smaller", aliases: ["h3", "heading3"], action: .heading(3)),
		MarkdownSlashCommand(id: "h4", title: "Heading 4", hint: "####", symbol: "textformat.size.smaller", aliases: ["h4", "heading4"], action: .heading(4)),
		MarkdownSlashCommand(id: "bullet", title: "Bullet List", hint: "-", symbol: "list.bullet", aliases: ["ul", "list", "bullet"], action: .bulletList),
		MarkdownSlashCommand(id: "numbered", title: "Numbered List", hint: "1.", symbol: "list.number", aliases: ["ol", "numbered", "ordered"], action: .numberedList),
		MarkdownSlashCommand(id: "task", title: "Task List", hint: "- [ ]", symbol: "checklist", aliases: ["todo", "check", "checklist", "task"], action: .taskList),
		MarkdownSlashCommand(id: "quote", title: "Blockquote", hint: ">", symbol: "text.quote", aliases: ["quote", "blockquote", "callout"], action: .blockquote),
		MarkdownSlashCommand(id: "code", title: "Code Block", hint: "```", symbol: "curlybraces", aliases: ["code", "fence", "codeblock", "pre"], action: .codeBlock),
		MarkdownSlashCommand(id: "table", title: "Table (3 × 2)", hint: "| |", symbol: "tablecells", aliases: ["table", "grid"], action: .table(columns: 3, rows: 2)),
		MarkdownSlashCommand(id: "hr", title: "Horizontal Rule", hint: "---", symbol: "minus", aliases: ["hr", "divider", "line", "rule"], action: .horizontalRule),
		MarkdownSlashCommand(id: "link", title: "Link", hint: "[text](url)", symbol: "link", aliases: ["link", "url", "href"], action: .link),
		MarkdownSlashCommand(id: "image", title: "Image", hint: "![](img)", symbol: "photo", aliases: ["image", "img", "photo", "pic"], action: .image),
	]

	func matches(_ query: String) -> Bool
	{
		let q = query.trimmingCharacters(in: .whitespaces).lowercased()
		if q.isEmpty { return true }
		if title.lowercased().contains(q) { return true }
		if hint.lowercased().contains(q) { return true }
		return aliases.contains { $0.contains(q) }
	}
}

extension EditorViewController
{
	private var canShowMarkdownPopups: Bool
	{
		isMarkdownDocument && markdownPreviewMode != .preview && textView?.isEditable == true
	}

	func dismissMarkdownPopups()
	{
		hideMarkdownSlashMenu()
		hideMarkdownSelectionPill()
	}

	private func hideMarkdownSlashMenu()
	{
		markdownSlashTriggerRange = nil
		markdownSlashMenu?.isHidden = true
	}

	private func hideMarkdownSelectionPill()
	{
		markdownSelectionPillWorkItem?.cancel()
		markdownSelectionPillWorkItem = nil
		markdownSelectionPill?.isHidden = true
	}

	private func ensureMarkdownSlashMenu() -> MarkdownSlashMenuView
	{
		if let existing = markdownSlashMenu { return existing }
		let menu = MarkdownSlashMenuView(frame: .zero)
		menu.isHidden = true
		menu.onSelect = { [weak self] command in
			self?.executeMarkdownSlashCommand(command)
		}
		menu.applyTheme(Preferences.instance.editorTheme)
		view.addSubview(menu)
		markdownSlashMenu = menu
		return menu
	}

	private func ensureMarkdownSelectionPill() -> MarkdownSelectionPillView
	{
		if let existing = markdownSelectionPill { return existing }
		let pill = MarkdownSelectionPillView(frame: .zero)
		pill.isHidden = true
		pill.onAction = { [weak self] action in
			self?.performMarkdownFormatAction(action)
			self?.scheduleMarkdownSelectionPillUpdate()
		}
		pill.applyTheme(Preferences.instance.editorTheme)
		view.addSubview(pill)
		markdownSelectionPill = pill
		return pill
	}

	private func detectSlashQueryAtCaret() -> (range: NSRange, query: String)?
	{
		guard canShowMarkdownPopups, let textView else { return nil }
		let sel = textView.selectedRange()
		guard sel.length == 0 else { return nil }
		let ns = textView.string as NSString
		guard sel.location > 0, sel.location <= ns.length else { return nil }

		let lineRange = ns.lineRange(for: NSRange(location: sel.location, length: 0))
		let prefixLen = sel.location - lineRange.location
		guard prefixLen >= 1 else { return nil }
		let linePrefix = ns.substring(with: NSRange(location: lineRange.location, length: prefixLen))
		guard let slashIdx = linePrefix.lastIndex(of: "/") else { return nil }

		// Only trigger when '/' is at line start or immediately preceded by whitespace.
		if slashIdx > linePrefix.startIndex {
			let before = linePrefix[linePrefix.index(before: slashIdx)]
			guard before == " " || before == "\t" else { return nil }
		}

		let query = String(linePrefix[linePrefix.index(after: slashIdx)...])
		guard query.count <= 20 else { return nil }
		for ch in query {
			guard ch.isLetter || ch.isNumber || ch == "-" || ch == "_" else { return nil }
		}

		let utf16OffsetInLine = linePrefix[..<slashIdx].utf16.count
		let triggerLoc = lineRange.location + utf16OffsetInLine
		let triggerLen = sel.location - triggerLoc
		return (NSRange(location: triggerLoc, length: triggerLen), query)
	}

	private func updateMarkdownSlashMenuForCurrentText()
	{
		guard let (range, query) = detectSlashQueryAtCaret(),
		      let textView,
		      let window = view.window else {
			hideMarkdownSlashMenu()
			return
		}

		let filtered = MarkdownSlashCommand.all.filter { $0.matches(query) }
		guard !filtered.isEmpty else {
			hideMarkdownSlashMenu()
			return
		}

		hideMarkdownSelectionPill()
		markdownSlashTriggerRange = range
		let menu = ensureMarkdownSlashMenu()
		menu.update(commands: filtered)

		let caretScreen = textView.firstRect(forCharacterRange: NSRange(location: range.location, length: 0), actualRange: nil)
		guard !caretScreen.isEmpty else {
			hideMarkdownSlashMenu()
			return
		}
		let caretInWindow = window.convertFromScreen(caretScreen)
		let caretInView = view.convert(caretInWindow, from: nil)

		let menuSize = menu.preferredSize
		let editorBounds = textView.enclosingScrollView?.frame ?? view.bounds
		let margin: CGFloat = 10
		let minTopClearance = (topBarOverlayHeight > 0 ? topBarOverlayHeight : view.safeAreaInsets.top)
			+ (shouldShowMarkdownFormatBar ? MarkdownFormatBarView.preferredHeight : 0) + 6

		var x = caretInView.minX
		let maxX = max(editorBounds.minX + margin, editorBounds.maxX - menuSize.width - margin)
		x = min(max(x, editorBounds.minX + margin), maxX)

		// NSView is non-flipped: y increases upward. Prefer placing menu below caret.
		let belowY = caretInView.minY - menuSize.height - 4
		let aboveY = caretInView.maxY + 4
		let maxAllowedTop = view.bounds.maxY - minTopClearance
		let y: CGFloat
		if belowY >= margin {
			y = belowY
		} else if aboveY + menuSize.height <= maxAllowedTop {
			y = aboveY
		} else {
			y = max(margin, min(belowY, maxAllowedTop - menuSize.height))
		}

		menu.frame = NSRect(x: round(x), y: round(y), width: menuSize.width, height: menuSize.height)
		menu.isHidden = false
	}

	private func handleMarkdownSlashMenuKeyDown(_ event: NSEvent) -> Bool
	{
		guard let menu = markdownSlashMenu, !menu.isHidden else { return false }
		let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
		guard mods.isEmpty else {
			if event.keyCode == 53 { // Escape
				hideMarkdownSlashMenu()
				return true
			}
			return false
		}
		switch event.keyCode {
		case 125: // Down Arrow
			menu.moveSelection(delta: 1)
			return true
		case 126: // Up Arrow
			menu.moveSelection(delta: -1)
			return true
		case 36, 76, 48: // Return, Keypad Enter, Tab
			if let cmd = menu.selectedCommand {
				executeMarkdownSlashCommand(cmd)
				return true
			}
			return false
		case 53: // Escape
			hideMarkdownSlashMenu()
			return true
		default:
			return false
		}
	}

	private func executeMarkdownSlashCommand(_ command: MarkdownSlashCommand)
	{
		guard let textView, let range = markdownSlashTriggerRange else {
			hideMarkdownSlashMenu()
			return
		}
		hideMarkdownSlashMenu()
		let undo = textView.undoManager
		undo?.beginUndoGrouping()
		textView.markdownDeleteRangeForSlashCommand(range)
		performMarkdownFormatAction(command.action)
		undo?.endUndoGrouping()
	}

	private func scheduleMarkdownSelectionPillUpdate()
	{
		markdownSelectionPillWorkItem?.cancel()
		markdownSelectionPillWorkItem = nil
		guard canShowMarkdownPopups,
		      markdownSlashMenu?.isHidden != false,
		      let textView,
		      textView.selectedRange().length > 0 else {
			markdownSelectionPill?.isHidden = true
			return
		}

		let work = DispatchWorkItem { [weak self] in
			self?.showMarkdownSelectionPillIfNeeded()
		}
		markdownSelectionPillWorkItem = work
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.14, execute: work)
	}

	private func showMarkdownSelectionPillIfNeeded()
	{
		guard canShowMarkdownPopups,
		      markdownSlashMenu?.isHidden != false,
		      let textView,
		      let window = view.window,
		      window.isKeyWindow,
		      window.firstResponder === textView else {
			markdownSelectionPill?.isHidden = true
			return
		}
		let sel = textView.selectedRange()
		guard sel.length > 0 else {
			markdownSelectionPill?.isHidden = true
			return
		}

		let selScreen = textView.firstRect(forCharacterRange: sel, actualRange: nil)
		guard !selScreen.isEmpty else {
			markdownSelectionPill?.isHidden = true
			return
		}
		let selInWindow = window.convertFromScreen(selScreen)
		let selInView = view.convert(selInWindow, from: nil)

		let editorBounds = textView.enclosingScrollView?.frame ?? view.bounds
		guard selInView.intersects(editorBounds) else {
			markdownSelectionPill?.isHidden = true
			return
		}

		let pill = ensureMarkdownSelectionPill()
		let pillSize = pill.preferredSize
		let margin: CGFloat = 10
		let minTopClearance = (topBarOverlayHeight > 0 ? topBarOverlayHeight : view.safeAreaInsets.top)
			+ (shouldShowMarkdownFormatBar ? MarkdownFormatBarView.preferredHeight : 0) + 6

		var x = selInView.midX - pillSize.width / 2
		let maxX = max(editorBounds.minX + margin, editorBounds.maxX - pillSize.width - margin)
		x = min(max(x, editorBounds.minX + margin), maxX)

		let aboveY = selInView.maxY + 8
		let belowY = selInView.minY - pillSize.height - 8
		let maxAllowedTop = view.bounds.maxY - minTopClearance
		let y: CGFloat
		if aboveY + pillSize.height <= maxAllowedTop {
			y = aboveY
		} else if belowY >= margin {
			y = belowY
		} else {
			y = max(margin, min(aboveY, maxAllowedTop - pillSize.height))
		}

		pill.frame = NSRect(x: round(x), y: round(y), width: pillSize.width, height: pillSize.height)
		pill.isHidden = false
	}
}

private final class MarkdownSlashMenuView: NSView
{
	var onSelect: ((MarkdownSlashCommand) -> Void)?
	private let scrollView = NSScrollView()
	private let listContainer = FlippedSlashListView()
	private var rowViews: [MarkdownSlashRowView] = []
	private var commands: [MarkdownSlashCommand] = []
	private(set) var selectedIndex: Int = 0
	private var currentTheme: EditorTheme = Preferences.instance.editorTheme

	private let rowHeight: CGFloat = 30
	private let verticalPadding: CGFloat = 6
	private let menuWidth: CGFloat = 248
	private let maxMenuHeight: CGFloat = 276

	var selectedCommand: MarkdownSlashCommand? {
		guard selectedIndex >= 0 && selectedIndex < commands.count else { return nil }
		return commands[selectedIndex]
	}

	var preferredSize: NSSize {
		let contentHeight = CGFloat(commands.count) * rowHeight + verticalPadding * 2
		return NSSize(width: menuWidth, height: min(maxMenuHeight, max(42, contentHeight)))
	}

	override init(frame frameRect: NSRect)
	{
		super.init(frame: frameRect)
		wantsLayer = true
		layer?.cornerRadius = 10
		layer?.borderWidth = 1
		shadow = NSShadow()
		shadow?.shadowColor = NSColor.black.withAlphaComponent(0.24)
		shadow?.shadowOffset = NSSize(width: 0, height: -4)
		shadow?.shadowBlurRadius = 14

		scrollView.drawsBackground = false
		scrollView.hasVerticalScroller = true
		scrollView.autohidesScrollers = true
		scrollView.scrollerStyle = .overlay
		scrollView.borderType = .noBorder
		scrollView.documentView = listContainer
		addSubview(scrollView)
	}

	required init?(coder: NSCoder) { fatalError() }

	override func layout()
	{
		super.layout()
		scrollView.frame = bounds.insetBy(dx: 0, dy: verticalPadding)
		layoutRows()
	}

	func applyTheme(_ theme: EditorTheme)
	{
		currentTheme = theme
		let isDark = theme.editorBackground.isDarkColor
		let bg = isDark
			? theme.editorBackground.blended(withFraction: 0.14, of: .white) ?? theme.editorBackground
			: theme.editorBackground.blended(withFraction: 0.02, of: .black) ?? theme.editorBackground
		layer?.backgroundColor = bg.withAlphaComponent(0.97).cgColor
		layer?.borderColor = theme.editorForeground.withAlphaComponent(isDark ? 0.16 : 0.14).cgColor
		for row in rowViews {
			row.applyTheme(theme)
		}
	}

	func update(commands: [MarkdownSlashCommand])
	{
		self.commands = commands
		selectedIndex = 0
		rowViews.forEach { $0.removeFromSuperview() }
		rowViews = commands.enumerated().map { idx, cmd in
			let row = MarkdownSlashRowView(command: cmd)
			row.applyTheme(currentTheme)
			row.isSelectedRow = (idx == 0)
			row.onHover = { [weak self] in
				self?.setSelectedIndex(idx, scroll: false)
			}
			row.onClick = { [weak self] in
				self?.onSelect?(cmd)
			}
			listContainer.addSubview(row)
			return row
		}
		layoutRows()
	}

	func moveSelection(delta: Int)
	{
		guard !commands.isEmpty else { return }
		let next = (selectedIndex + delta + commands.count) % commands.count
		setSelectedIndex(next, scroll: true)
	}

	private func setSelectedIndex(_ idx: Int, scroll: Bool)
	{
		guard idx >= 0 && idx < rowViews.count else { return }
		if selectedIndex >= 0 && selectedIndex < rowViews.count {
			rowViews[selectedIndex].isSelectedRow = false
		}
		selectedIndex = idx
		rowViews[idx].isSelectedRow = true
		if scroll {
			listContainer.scrollToVisible(rowViews[idx].frame)
		}
	}

	private func layoutRows()
	{
		let width = scrollView.contentSize.width > 0 ? scrollView.contentSize.width : menuWidth
		let totalHeight = CGFloat(rowViews.count) * rowHeight
		listContainer.frame = NSRect(x: 0, y: 0, width: width, height: totalHeight)
		for (i, row) in rowViews.enumerated() {
			row.frame = NSRect(x: 6, y: CGFloat(i) * rowHeight, width: max(0, width - 12), height: rowHeight)
		}
	}
}

private final class FlippedSlashListView: NSView
{
	override var isFlipped: Bool { true }
}

private final class MarkdownSlashRowView: NSView
{
	var onHover: (() -> Void)?
	var onClick: (() -> Void)?
	var isSelectedRow: Bool = false { didSet { if oldValue != isSelectedRow { needsDisplay = true } } }

	private let iconView = NSImageView()
	private let titleField = NSTextField(labelWithString: "")
	private let hintField = NSTextField(labelWithString: "")
	private var trackingAreaRef: NSTrackingArea?
	private var accentFill = NSColor.controlAccentColor.withAlphaComponent(0.18)

	init(command: MarkdownSlashCommand)
	{
		super.init(frame: .zero)
		let cfg = NSImage.SymbolConfiguration(pointSize: 12.5, weight: .medium)
		iconView.image = NSImage(systemSymbolName: command.symbol, accessibilityDescription: command.title)?.withSymbolConfiguration(cfg)
		iconView.imageScaling = .scaleProportionallyDown
		addSubview(iconView)

		titleField.stringValue = command.title
		titleField.font = .systemFont(ofSize: 12.5, weight: .medium)
		titleField.lineBreakMode = .byTruncatingTail
		addSubview(titleField)

		hintField.stringValue = command.hint
		hintField.font = .monospacedSystemFont(ofSize: 10.5, weight: .regular)
		hintField.alignment = .right
		addSubview(hintField)
	}

	required init?(coder: NSCoder) { fatalError() }

	func applyTheme(_ theme: EditorTheme)
	{
		iconView.contentTintColor = theme.editorForeground.withAlphaComponent(0.85)
		titleField.textColor = theme.editorForeground
		hintField.textColor = theme.editorForeground.withAlphaComponent(0.45)
		accentFill = NSColor.controlAccentColor.withAlphaComponent(theme.editorBackground.isDarkColor ? 0.28 : 0.16)
		needsDisplay = true
	}

	override func layout()
	{
		super.layout()
		let h = bounds.height
		iconView.frame = NSRect(x: 8, y: round((h - 16) / 2), width: 16, height: 16)
		let hintW: CGFloat = 68
		hintField.frame = NSRect(x: bounds.width - hintW - 8, y: round((h - 15) / 2), width: hintW, height: 15)
		titleField.frame = NSRect(x: 30, y: round((h - 16) / 2), width: max(0, bounds.width - 30 - hintW - 12), height: 16)
	}

	override func updateTrackingAreas()
	{
		super.updateTrackingAreas()
		if let existing = trackingAreaRef { removeTrackingArea(existing) }
		let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
		addTrackingArea(area)
		trackingAreaRef = area
	}

	override func mouseEntered(with event: NSEvent)
	{
		onHover?()
	}

	override func mouseDown(with event: NSEvent)
	{
		onClick?()
	}

	override func draw(_ dirtyRect: NSRect)
	{
		if isSelectedRow {
			let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0, dy: 1), xRadius: 6, yRadius: 6)
			accentFill.setFill()
			path.fill()
		}
	}
}

private final class MarkdownSelectionPillView: NSView
{
	var onAction: ((MarkdownFormatAction) -> Void)?
	private let stack = NSStackView()
	private var iconButtons: [MarkdownFormatIconButton] = []
	private var dividers: [NSView] = []

	var preferredSize: NSSize {
		NSSize(width: 244, height: 32)
	}

	override init(frame frameRect: NSRect)
	{
		super.init(frame: frameRect)
		wantsLayer = true
		layer?.cornerRadius = 8
		layer?.borderWidth = 1
		shadow = NSShadow()
		shadow?.shadowColor = NSColor.black.withAlphaComponent(0.22)
		shadow?.shadowOffset = NSSize(width: 0, height: -3)
		shadow?.shadowBlurRadius = 10

		stack.orientation = .horizontal
		stack.alignment = .centerY
		stack.spacing = 2
		stack.translatesAutoresizingMaskIntoConstraints = false
		addSubview(stack)
		NSLayoutConstraint.activate([
			stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
			stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
			stack.centerYAnchor.constraint(equalTo: centerYAnchor),
		])

		addButton(symbol: "bold", tip: "Bold (⌘B)", action: #selector(tapBold))
		addButton(symbol: "italic", tip: "Italic (⌘I)", action: #selector(tapItalic))
		addButton(symbol: "strikethrough", tip: "Strikethrough (⇧⌘X)", action: #selector(tapStrike))
		addButton(symbol: "chevron.left.forwardslash.chevron.right", tip: "Inline Code (⌘E)", action: #selector(tapCode))
		addButton(symbol: "link", tip: "Insert Link (⌘K)", action: #selector(tapLink))
		addDivider()
		addButton(symbol: "textformat.size", tip: "Heading", action: #selector(showHeadingMenu(_:)))
		addButton(symbol: "text.quote", tip: "Blockquote", action: #selector(tapQuote))
		addButton(symbol: "list.bullet", tip: "Bullet List", action: #selector(tapList))
	}

	required init?(coder: NSCoder) { fatalError() }

	private func addButton(symbol: String, tip: String, action: Selector)
	{
		let btn = MarkdownFormatIconButton()
		let cfg = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
		btn.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tip)?.withSymbolConfiguration(cfg)
		btn.toolTip = tip
		btn.target = self
		btn.action = action
		btn.translatesAutoresizingMaskIntoConstraints = false
		NSLayoutConstraint.activate([
			btn.widthAnchor.constraint(equalToConstant: 26),
			btn.heightAnchor.constraint(equalToConstant: 24),
		])
		iconButtons.append(btn)
		stack.addArrangedSubview(btn)
	}

	private func addDivider()
	{
		let div = NSView()
		div.wantsLayer = true
		div.translatesAutoresizingMaskIntoConstraints = false
		NSLayoutConstraint.activate([
			div.widthAnchor.constraint(equalToConstant: 1),
			div.heightAnchor.constraint(equalToConstant: 14),
		])
		dividers.append(div)
		stack.addArrangedSubview(div)
	}

	func applyTheme(_ theme: EditorTheme)
	{
		let isDark = theme.editorBackground.isDarkColor
		let bg = isDark
			? theme.editorBackground.blended(withFraction: 0.14, of: .white) ?? theme.editorBackground
			: theme.editorBackground.blended(withFraction: 0.02, of: .black) ?? theme.editorBackground
		layer?.backgroundColor = bg.withAlphaComponent(0.97).cgColor
		layer?.borderColor = theme.editorForeground.withAlphaComponent(isDark ? 0.16 : 0.14).cgColor
		let tint = theme.editorForeground.withAlphaComponent(0.88)
		let hover = theme.editorForeground.withAlphaComponent(isDark ? 0.14 : 0.09)
		for btn in iconButtons {
			btn.contentTintColor = tint
			btn.hoverFillColor = hover
		}
		let divColor = theme.editorForeground.withAlphaComponent(0.16).cgColor
		for div in dividers {
			div.layer?.backgroundColor = divColor
		}
	}

	@objc private func tapBold() { onAction?(.bold) }
	@objc private func tapItalic() { onAction?(.italic) }
	@objc private func tapStrike() { onAction?(.strikethrough) }
	@objc private func tapCode() { onAction?(.inlineCode) }
	@objc private func tapLink() { onAction?(.link) }
	@objc private func tapQuote() { onAction?(.blockquote) }
	@objc private func tapList() { onAction?(.bulletList) }

	@objc private func showHeadingMenu(_ sender: NSButton)
	{
		let menu = NSMenu(title: "Heading")
		let entries: [(String, Int)] = [
			("Paragraph", 0),
			("Heading 1", 1),
			("Heading 2", 2),
			("Heading 3", 3),
			("Heading 4", 4),
		]
		for (title, level) in entries {
			let item = NSMenuItem(title: title, action: #selector(selectHeading(_:)), keyEquivalent: "")
			item.target = self
			item.tag = level
			menu.addItem(item)
		}
		menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 2), in: sender)
	}

	@objc private func selectHeading(_ sender: NSMenuItem)
	{
		onAction?(.heading(sender.tag))
	}
}
