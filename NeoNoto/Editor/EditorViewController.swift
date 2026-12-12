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
		updateMinimapLayout()
		updateScrollViewInsets()
		updateHUDResponsiveLayout()
		updateHUDCaretProximity()
	}
	weak var document: Document?
	var onContentDidGrow: (() -> Void)?
	private var savedScrollOrigin: NSPoint?
	private var savedSelection: [NSValue]?
	private var scrollBoundsObserver: NSObjectProtocol?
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
			"wrapsLines", "editorLineSpacing", "editorMargin", "highlightsCurrentLine", "pageGuideColumn", "autoshowLineNumbers", "showsMinimap"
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
			guard let self, let bar = self.infoBarController as? InteractiveInfoBar else { return }
			bar.setLanguage(self.textView.effectiveLanguage.rawValue)
		}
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

		if let clipView = textView.enclosingScrollView?.contentView {
			clipView.postsBoundsChangedNotifications = true
			scrollBoundsObserver = NotificationCenter.default.addObserver(
				forName: NSView.boundsDidChangeNotification,
				object: clipView,
				queue: .main
			) { [weak self] _ in
				self?.updateHUDCaretProximity()
			}
		}

		updateEditorFont()
		updateEditorColors()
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
		if let observer = scrollBoundsObserver {
			NotificationCenter.default.removeObserver(observer)
		}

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

		let trailing = view.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor, constant: 0)
		trailing.isActive = true
		scrollViewTrailingConstraint = trailing

		let minimap = EditorMinimapView()
		minimap.translatesAutoresizingMaskIntoConstraints = false
		view.addSubview(minimap, positioned: .above, relativeTo: scrollView)
		NSLayoutConstraint.activate([
			minimap.topAnchor.constraint(equalTo: view.topAnchor),
			minimap.trailingAnchor.constraint(equalTo: view.trailingAnchor),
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
		let targetConstant: CGFloat = shouldShow ? EditorMinimapView.preferredWidth : 0.0
		let shouldAnimate = animated
			&& view.window != nil
			&& view.window?.inLiveResize == false
			&& !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
			&& ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil

		if shouldAnimate {
			if shouldShow {
				minimap.alphaValue = 0
				minimap.isHidden = false
				if !minimap.hasSnapshot { textView.refreshSyntaxHighlighting() }
			} else {
				minimapCalloutView?.isHidden = true
			}
			NSAnimationContext.runAnimationGroup({ context in
				context.duration = 0.18
				context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
				context.allowsImplicitAnimation = true
				if let trailing = scrollViewTrailingConstraint, abs(trailing.constant - targetConstant) > 0.5 {
					trailing.animator().constant = targetConstant
				}
				minimap.animator().alphaValue = shouldShow ? 1 : 0
				view.layoutSubtreeIfNeeded()
			}, completionHandler: { [weak self, weak minimap] in
				Task { @MainActor in
					guard let self, let minimap else { return }
					if !self.shouldShowMinimapForCurrentWidth {
						minimap.isHidden = true
						minimap.alphaValue = 1
						minimap.releaseMemoryForHiddenState()
					}
					self.syncWrappedTextContainerWidth()
				}
			})
		} else {
			minimap.alphaValue = 1
			if minimap.isHidden != !shouldShow
			{
				minimap.isHidden = !shouldShow
				if !shouldShow {
					minimapCalloutView?.isHidden = true
					minimap.releaseMemoryForHiddenState()
				} else if !minimap.hasSnapshot {
					textView.refreshSyntaxHighlighting()
				}
			}

			if let trailing = scrollViewTrailingConstraint, abs(trailing.constant - targetConstant) > 0.5
			{
				trailing.constant = targetConstant
				view.layoutSubtreeIfNeeded()
			}
		}

		syncWrappedTextContainerWidth()

		if let callout = minimapCalloutView, callout.superview === view, view.subviews.last !== callout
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
		let effectiveTopOverlay = max(topBarOverlayHeight, view.safeAreaInsets.top)
		minimapView?.topOverlayInset = effectiveTopOverlay
		if let textView = textView, let scrollView = textView.enclosingScrollView
		{
			if !scrollView.automaticallyAdjustsContentInsets { scrollView.automaticallyAdjustsContentInsets = true }
			let bottomSafeInset: CGFloat = (infoBarController is HUDInfoBarController) ? hudBottomClearance : 0.0
			// Account only for the glass header beyond the window's native titlebar safe area.
			let topInset = max(0, topBarOverlayHeight - view.safeAreaInsets.top)
			let current = scrollView.additionalSafeAreaInsets
			if current.top != topInset || current.bottom != bottomSafeInset {
				scrollView.additionalSafeAreaInsets = NSEdgeInsets(top: topInset, left: 0, bottom: bottomSafeInset, right: 0)
			}
			// Keep the HUD's text clearance without lifting the native scrollbars above it.
			if scrollView.scrollerInsets.bottom != -bottomSafeInset {
				var scrollerInsets = scrollView.scrollerInsets
				scrollerInsets.bottom = -bottomSafeInset
				scrollView.scrollerInsets = scrollerInsets
			}
			textView.lineNumbersView?.needsDisplay = true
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
		onContentDidGrow?()
	}

	func textViewDidChangeSelection(_ notification: Notification)
	{
		textView.lineNumbersView?.needsDisplay = true
		textView.needsDisplay = true
		updateHUDCursorAndSelection()
		updateHUDCaretProximity()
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
		return true
	}
}
