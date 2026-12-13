//
//  HUDInfoBarController.swift
//  Noto
//
//  Created by Bruno Philipe on 5/3/17.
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

class HUDInfoBarController: NSViewController, InteractiveInfoBar, NSPopoverDelegate
{
	@IBOutlet private var labelCharacters: NSTextField!
	@IBOutlet private var labelWords: NSTextField!
	@IBOutlet private var labelLines: NSTextField!
	@IBOutlet private var labelEncoding: NSTextField!

	private(set) var contentContainerView: NSView?
	private var materialSurfaceView: NSView?
	private var fallbackTintView: NSView?
	private var themeObservation: NSKeyValueObservation?

	// Interactive callbacks wired by EditorViewController
	var onJumpToLine: ((Int) -> Bool)?
	var totalLinesProvider: (() -> Int)?
	var languageMenuProvider: (() -> NSMenu?)?
	var detailedStatsProvider: (() -> DocumentDetailedStats?)?
	var hasFileURLProvider: (() -> Bool)?
	var onReopenWithEncoding: (() -> Void)?
	var onSaveAsWithEncoding: (() -> Void)?
	var onRestoreEditorFocus: (() -> Void)?

	// Interactive segments & hover visuals
	private let selectionDot = NSView()
	private var selectionDotWidthConstraint: NSLayoutConstraint?
	private var selectionDotSpacingConstraint: NSLayoutConstraint?

	private let statsHoverView = HUDHoverBackdropView()
	private let encodingHoverView = HUDHoverBackdropView()

	private let cursorPill = HUDInteractivePillView(accessibilityTitle: "Cursor Position", toolTip: "Click to jump to a line")
	private let languagePill = HUDInteractivePillView(accessibilityTitle: "Syntax Language", toolTip: "Click to change syntax language")
	private let indentPill = HUDInteractivePillView(accessibilityTitle: "Indentation", toolTip: "Click to configure indentation and wrap")

	private var collapsibleCursor: CollapsibleHUDSegment?
	private var collapsibleLanguage: CollapsibleHUDSegment?
	private var collapsibleIndent: CollapsibleHUDSegment?
	private let sepBeforeEncoding = HUDHairlineView()

	// Popovers
	private let goToLinePopover = NSPopover()
	private let statsPopover = NSPopover()

	// Visibility & auto-fade state
	private var isCaretNearHUD = false
	private var isMouseInsideHUD = false
	private var lastAppliedAvailableWidth: CGFloat = -1
	private var isShowingSelection = false

	var animatedViews: [NSView]
	{
		return [labelCharacters, labelWords, labelLines]
	}

	override func viewDidLoad()
	{
		super.viewDidLoad()

		let contentContainer = self.view
		contentContainer.translatesAutoresizingMaskIntoConstraints = false
		contentContainerView = contentContainer

		configureLabels()
		rebuildContentLayout(in: contentContainer)
		installMaterialContainer(around: contentContainer)
		applyThemeTint(Preferences.instance.editorTheme)
		themeObservation = Preferences.instance.observe(\.editorThemeName, options: [.new]) { [weak self] _, _ in
			DispatchQueue.main.async {
				self?.applyThemeTint(Preferences.instance.editorTheme)
			}
		}

		labelCharacters.menu = makeCopyContextMenuForView(labelCharacters)
		labelWords.menu = makeCopyContextMenuForView(labelWords)
		labelLines.menu = makeCopyContextMenuForView(labelLines)

		goToLinePopover.behavior = .transient
		goToLinePopover.delegate = self
		statsPopover.behavior = .transient
		statsPopover.delegate = self

		setCursorPosition(line: 1, column: 1)
		setLanguage("Plain Text")
		setIndentation(useSpaces: Preferences.instance.useSpacesForTabs, tabSize: Preferences.instance.tabSize)
	}

	override func viewDidLayout()
	{
		super.viewDidLayout()
		if let superviewWidth = view.superview?.bounds.width, superviewWidth > 0 {
			updateResponsiveVisibility(forAvailableWidth: superviewWidth - 32.0)
		}
	}

	func applyThemeTint(_ theme: EditorTheme)
	{
		let isDark = theme.editorBackground.isDarkColor
		if #available(macOS 26.0, *), let glass = materialSurfaceView as? NSGlassEffectView {
			glass.tintColor = theme.translucentWindowTint(intensity: isDark ? 0.28 : 0.32)
		}
		if let tintView = fallbackTintView {
			tintView.layer?.backgroundColor = theme.translucentWindowTint(intensity: isDark ? 0.22 : 0.26).cgColor
		}
	}

	// MARK: - InfoBar Protocol

	func setLinesCount(_ string: String)
	{
		labelLines.stringValue = string
	}

	func setWordsCount(_ string: String)
	{
		labelWords.stringValue = string
	}

	func setCharactersCount(_ string: String)
	{
		labelCharacters.stringValue = string
	}

	func setEncoding(_ string: String)
	{
		labelEncoding.stringValue = string
		labelEncoding.toolTip = string
	}

	// MARK: - Extended Interactive HUD Updates

	func setCursorPosition(line: Int, column: Int)
	{
		let l = Self.formattedCount(max(1, line))
		let c = Self.formattedCount(max(1, column))
		cursorPill.title = "Ln \(l), Col \(c)"
	}

	func setSelectionActive(_ active: Bool)
	{
		guard isShowingSelection != active else { return }
		isShowingSelection = active
		let shouldAnimate = view.window != nil
			&& !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
			&& ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
		labelCharacters.textColor = active ? .controlAccentColor : .labelColor
		if shouldAnimate {
			if active, selectionDot.isHidden {
				selectionDot.alphaValue = 0
				selectionDot.isHidden = false
			}
			NSAnimationContext.runAnimationGroup({ context in
				context.duration = 0.16
				context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
				context.allowsImplicitAnimation = true
				selectionDotWidthConstraint?.animator().constant = active ? 5.0 : 0.0
				selectionDotSpacingConstraint?.animator().constant = active ? 6.0 : 0.0
				selectionDot.animator().alphaValue = active ? 1 : 0
				view.layoutSubtreeIfNeeded()
			}, completionHandler: { [weak self] in
				DispatchQueue.main.async {
					guard let self else { return }
					self.selectionDot.isHidden = !self.isShowingSelection
				}
			})
		} else {
			selectionDot.alphaValue = active ? 1 : 0
			selectionDot.isHidden = !active
			selectionDotWidthConstraint?.constant = active ? 5.0 : 0.0
			selectionDotSpacingConstraint?.constant = active ? 6.0 : 0.0
		}
	}

	func setLanguage(_ name: String)
	{
		languagePill.title = name
	}

	func setIndentation(useSpaces: Bool, tabSize: UInt)
	{
		indentPill.title = useSpaces ? "Spaces: \(tabSize)" : "Tabs: \(tabSize)"
	}

	func setCaretProximityDimmed(_ dimmed: Bool)
	{
		guard isCaretNearHUD != dimmed else { return }
		isCaretNearHUD = dimmed
		updateEffectiveOpacity(animated: true)
	}

	func updateResponsiveVisibility(forAvailableWidth availableWidth: CGFloat)
	{
		guard availableWidth > 0, abs(availableWidth - lastAppliedAvailableWidth) > 1.0 else { return }
		lastAppliedAvailableWidth = availableWidth
		collapsibleIndent?.setCollapsed(availableWidth < 600.0)
		collapsibleLanguage?.setCollapsed(availableWidth < 510.0)
		collapsibleCursor?.setCollapsed(availableWidth < 420.0)
	}

	static func formattedCount(_ value: Int) -> String
	{
		return NumberFormatter.localizedString(from: NSNumber(value: value), number: .decimal)
	}

	static func make() -> HUDInfoBarController
	{
		return HUDInfoBarController(nibName: "HUDInfoBarController", bundle: Bundle.main)
	}

	// MARK: - Popover Delegate

	func popoverDidClose(_ notification: Notification)
	{
		updateEffectiveOpacity(animated: true)
	}

	// MARK: - Private Layout

	private func configureLabels()
	{
		let countFont = NSFont.monospacedDigitSystemFont(ofSize: 11.0, weight: .medium)
		let encodingFont = NSFont.monospacedDigitSystemFont(ofSize: 11.0, weight: .regular)

		for label in [labelCharacters, labelWords, labelLines]
		{
			guard let label = label else { continue }
			label.font = countFont
			label.textColor = .labelColor
			label.lineBreakMode = .byTruncatingTail
			label.usesSingleLineMode = true
			label.cell?.isScrollable = false
			label.allowsDefaultTighteningForTruncation = true
			label.setContentHuggingPriority(.defaultHigh, for: .horizontal)
			label.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(760), for: .horizontal)
		}

		labelEncoding.font = encodingFont
		labelEncoding.textColor = .secondaryLabelColor
		labelEncoding.lineBreakMode = .byTruncatingTail
		labelEncoding.usesSingleLineMode = true
		labelEncoding.cell?.isScrollable = false
		labelEncoding.allowsDefaultTighteningForTruncation = true
		labelEncoding.setContentHuggingPriority(.defaultHigh, for: .horizontal)
		// Let the capsule grow to fit encoding before compressing it on narrow editors.
		labelEncoding.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(748), for: .horizontal)
	}

	private func rebuildContentLayout(in container: NSView)
	{
		// Remove legacy XIB separator and constraints while preserving the 4 NSTextField outlets as direct subviews.
		NSLayoutConstraint.deactivate(container.constraints)
		for subview in container.subviews where subview is NSBox {
			subview.removeFromSuperview()
		}

		selectionDot.wantsLayer = true
		selectionDot.layer?.cornerRadius = 2.5
		selectionDot.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
		selectionDot.isHidden = true
		selectionDot.translatesAutoresizingMaskIntoConstraints = false

		statsHoverView.translatesAutoresizingMaskIntoConstraints = false
		statsHoverView.toolTip = "Click for detailed document statistics"
		statsHoverView.onClick = { [weak self] in self?.toggleStatsPopover() }

		encodingHoverView.translatesAutoresizingMaskIntoConstraints = false
		encodingHoverView.onClick = { [weak self] in self?.showEncodingMenu() }

		cursorPill.onClick = { [weak self] in self?.toggleGoToLinePopover() }
		languagePill.onClick = { [weak self] in self?.showLanguageMenu() }
		indentPill.onClick = { [weak self] in self?.showIndentationMenu() }

		let sepAfterStats = HUDHairlineView()
		let sepAfterCursor = HUDHairlineView()
		let sepAfterLanguage = HUDHairlineView()

		for extraView in [statsHoverView, encodingHoverView, selectionDot, sepAfterStats, cursorPill, sepAfterCursor, languagePill, sepAfterLanguage, indentPill, sepBeforeEncoding] {
			extraView.translatesAutoresizingMaskIntoConstraints = false
		}

		// Place hover backdrops behind the NSTextField labels.
		container.addSubview(statsHoverView, positioned: .below, relativeTo: labelCharacters)
		container.addSubview(encodingHoverView, positioned: .below, relativeTo: labelEncoding)
		container.addSubview(selectionDot)
		container.addSubview(sepAfterStats)
		container.addSubview(cursorPill)
		container.addSubview(sepAfterCursor)
		container.addSubview(languagePill)
		container.addSubview(sepAfterLanguage)
		container.addSubview(indentPill)
		container.addSubview(sepBeforeEncoding)

		// Click gesture recognizers on the stat labels and encoding label so clicking directly on text triggers popovers/menus.
		for label in [labelCharacters, labelWords, labelLines] {
			let click = NSClickGestureRecognizer(target: self, action: #selector(handleStatsLabelClick(_:)))
			label?.addGestureRecognizer(click)
		}
		let encodingClick = NSClickGestureRecognizer(target: self, action: #selector(handleEncodingLabelClick(_:)))
		labelEncoding.addGestureRecognizer(encodingClick)

		let dotWidth = selectionDot.widthAnchor.constraint(equalToConstant: 0)
		let dotSpacing = labelCharacters.leadingAnchor.constraint(equalTo: selectionDot.trailingAnchor, constant: 0)
		selectionDotWidthConstraint = dotWidth
		selectionDotSpacingConstraint = dotSpacing

		let cursorSeg = CollapsibleHUDSegment(separator: sepAfterStats, pill: cursorPill, previousTrailing: labelLines.trailingAnchor)
		let langSeg = CollapsibleHUDSegment(separator: sepAfterCursor, pill: languagePill, previousTrailing: cursorPill.trailingAnchor)
		let indentSeg = CollapsibleHUDSegment(separator: sepAfterLanguage, pill: indentPill, previousTrailing: languagePill.trailingAnchor)
		collapsibleCursor = cursorSeg
		collapsibleLanguage = langSeg
		collapsibleIndent = indentSeg

		NSLayoutConstraint.activate([
			// Container vertical padding around text baseline
			labelCharacters.topAnchor.constraint(equalTo: container.topAnchor, constant: 7),
			container.bottomAnchor.constraint(equalTo: labelCharacters.bottomAnchor, constant: 7),

			// Selection dot + Stats group
			selectionDot.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12),
			selectionDot.centerYAnchor.constraint(equalTo: container.centerYAnchor),
			selectionDot.heightAnchor.constraint(equalToConstant: 5),
			dotWidth,
			dotSpacing,

			labelWords.leadingAnchor.constraint(equalTo: labelCharacters.trailingAnchor, constant: 10),
			labelWords.firstBaselineAnchor.constraint(equalTo: labelCharacters.firstBaselineAnchor),

			labelLines.leadingAnchor.constraint(equalTo: labelWords.trailingAnchor, constant: 10),
			labelLines.firstBaselineAnchor.constraint(equalTo: labelCharacters.firstBaselineAnchor),

			// Stats hover backdrop wraps selection dot + 3 count labels
			statsHoverView.leadingAnchor.constraint(equalTo: selectionDot.leadingAnchor, constant: -5),
			statsHoverView.trailingAnchor.constraint(equalTo: labelLines.trailingAnchor, constant: 5),
			statsHoverView.topAnchor.constraint(equalTo: container.topAnchor, constant: 3),
			statsHoverView.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -3),

			// Optional collapsible segments: Cursor -> Language -> Indentation
			cursorPill.centerYAnchor.constraint(equalTo: container.centerYAnchor),
			sepAfterStats.centerYAnchor.constraint(equalTo: container.centerYAnchor),

			languagePill.centerYAnchor.constraint(equalTo: container.centerYAnchor),
			sepAfterCursor.centerYAnchor.constraint(equalTo: container.centerYAnchor),

			indentPill.centerYAnchor.constraint(equalTo: container.centerYAnchor),
			sepAfterLanguage.centerYAnchor.constraint(equalTo: container.centerYAnchor),

			// Encoding separator + Encoding label
			sepBeforeEncoding.leadingAnchor.constraint(equalTo: indentPill.trailingAnchor, constant: 6),
			sepBeforeEncoding.centerYAnchor.constraint(equalTo: container.centerYAnchor),
			sepBeforeEncoding.widthAnchor.constraint(equalToConstant: 1),
			sepBeforeEncoding.heightAnchor.constraint(equalToConstant: 12),

			labelEncoding.leadingAnchor.constraint(equalTo: sepBeforeEncoding.trailingAnchor, constant: 8),
			labelEncoding.firstBaselineAnchor.constraint(equalTo: labelCharacters.firstBaselineAnchor),
			container.trailingAnchor.constraint(equalTo: labelEncoding.trailingAnchor, constant: 12),

			// Encoding hover backdrop
			encodingHoverView.leadingAnchor.constraint(equalTo: labelEncoding.leadingAnchor, constant: -5),
			encodingHoverView.trailingAnchor.constraint(equalTo: labelEncoding.trailingAnchor, constant: 5),
			encodingHoverView.topAnchor.constraint(equalTo: container.topAnchor, constant: 3),
			encodingHoverView.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -3),
		])

		cursorSeg.activate()
		langSeg.activate()
		indentSeg.activate()
	}

	private func installLayoutContainer(around materialView: NSView)
	{
		// Keep editor-relative positioning on an ordinary view, outside glass compositing.
		let container = HUDOuterContainerView()
		container.translatesAutoresizingMaskIntoConstraints = false
		container.onHoverChanged = { [weak self] hovering in
			self?.isMouseInsideHUD = hovering
			self?.updateEffectiveOpacity(animated: true)
		}
		container.contextMenuProvider = { [weak self] in
			self?.makeHUDContextMenu()
		}
		container.addSubview(materialView)
		NSLayoutConstraint.activate([
			materialView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
			materialView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
			materialView.topAnchor.constraint(equalTo: container.topAnchor),
			materialView.bottomAnchor.constraint(equalTo: container.bottomAnchor)
		])
		self.view = container
	}

	private func installMaterialContainer(around contentContainer: NSView)
	{
		if #available(macOS 26.0, *)
		{
			let glassView = HUDGlassEffectView(frame: contentContainer.bounds)
			glassView.translatesAutoresizingMaskIntoConstraints = false
			glassView.style = .regular
			glassView.contentView = contentContainer
			materialSurfaceView = glassView
			NSLayoutConstraint.activate([
				contentContainer.leadingAnchor.constraint(equalTo: glassView.leadingAnchor),
				contentContainer.trailingAnchor.constraint(equalTo: glassView.trailingAnchor),
				contentContainer.topAnchor.constraint(equalTo: glassView.topAnchor),
				contentContainer.bottomAnchor.constraint(equalTo: glassView.bottomAnchor)
			])
			installLayoutContainer(around: glassView)
		}
		else
		{
			let effectView = HUDVisualEffectFallbackView(frame: contentContainer.bounds)
			effectView.translatesAutoresizingMaskIntoConstraints = false
			let tintOverlay = NSView()
			tintOverlay.wantsLayer = true
			tintOverlay.translatesAutoresizingMaskIntoConstraints = false
			effectView.addSubview(tintOverlay)
			effectView.addSubview(contentContainer)
			fallbackTintView = tintOverlay
			materialSurfaceView = effectView
			NSLayoutConstraint.activate([
				tintOverlay.leadingAnchor.constraint(equalTo: effectView.leadingAnchor),
				tintOverlay.trailingAnchor.constraint(equalTo: effectView.trailingAnchor),
				tintOverlay.topAnchor.constraint(equalTo: effectView.topAnchor),
				tintOverlay.bottomAnchor.constraint(equalTo: effectView.bottomAnchor),
				contentContainer.leadingAnchor.constraint(equalTo: effectView.leadingAnchor),
				contentContainer.trailingAnchor.constraint(equalTo: effectView.trailingAnchor),
				contentContainer.topAnchor.constraint(equalTo: effectView.topAnchor),
				contentContainer.bottomAnchor.constraint(equalTo: effectView.bottomAnchor),
			])
			installLayoutContainer(around: effectView)
		}
	}

	private func updateEffectiveOpacity(animated: Bool)
	{
		let hasPopover = goToLinePopover.isShown || statsPopover.isShown
		let targetAlpha: CGFloat = (isCaretNearHUD && !isMouseInsideHUD && !hasPopover) ? 0.24 : 1.0
		guard abs(view.alphaValue - targetAlpha) > 0.01 else { return }

		let shouldAnimate = animated
			&& view.window != nil
			&& !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
			&& ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil

		if shouldAnimate {
			NSAnimationContext.runAnimationGroup { context in
				context.duration = 0.18
				context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
				view.animator().alphaValue = targetAlpha
			}
		} else {
			view.alphaValue = targetAlpha
		}
	}

	// MARK: - Interactive Actions

	@objc private func handleStatsLabelClick(_ sender: Any?)
	{
		toggleStatsPopover()
	}

	@objc private func handleEncodingLabelClick(_ sender: Any?)
	{
		showEncodingMenu()
	}

	private func toggleStatsPopover()
	{
		if statsPopover.isShown {
			statsPopover.performClose(nil)
			return
		}
		goToLinePopover.performClose(nil)
		guard let stats = detailedStatsProvider?() else { return }
		let controller = HUDStatsPopoverController(stats: stats)
		statsPopover.contentViewController = controller
		statsPopover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
		statsPopover.show(relativeTo: statsHoverView.bounds, of: statsHoverView, preferredEdge: .maxY)
		updateEffectiveOpacity(animated: false)
	}

	private func toggleGoToLinePopover()
	{
		if goToLinePopover.isShown {
			goToLinePopover.performClose(nil)
			return
		}
		statsPopover.performClose(nil)
		let totalLines = max(1, totalLinesProvider?() ?? 1)
		let controller = HUDGoToLinePopoverController(totalLines: totalLines)
		controller.onSubmit = { [weak self] line in
			guard let self else { return false }
			let ok = self.onJumpToLine?(line) ?? false
			if ok {
				self.goToLinePopover.performClose(nil)
				self.onRestoreEditorFocus?()
			}
			return ok
		}
		controller.onCancel = { [weak self] in
			self?.goToLinePopover.performClose(nil)
			self?.onRestoreEditorFocus?()
		}
		goToLinePopover.contentViewController = controller
		goToLinePopover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
		goToLinePopover.show(relativeTo: cursorPill.bounds, of: cursorPill, preferredEdge: .maxY)
		controller.focusInput()
		updateEffectiveOpacity(animated: false)
	}

	private func showLanguageMenu()
	{
		guard let menu = languageMenuProvider?() else { return }
		menu.popUp(positioning: nil, at: NSPoint(x: 0, y: languagePill.bounds.maxY + 4), in: languagePill)
	}

	private func showIndentationMenu()
	{
		let prefs = Preferences.instance
		let menu = NSMenu(title: "Indentation")

		let spacesItem = NSMenuItem(title: "Indent Using Spaces", action: #selector(selectIndentSpaces(_:)), keyEquivalent: "")
		spacesItem.target = self
		spacesItem.state = prefs.useSpacesForTabs ? .on : .off
		menu.addItem(spacesItem)

		let tabsItem = NSMenuItem(title: "Indent Using Tabs", action: #selector(selectIndentTabs(_:)), keyEquivalent: "")
		tabsItem.target = self
		tabsItem.state = prefs.useSpacesForTabs ? .off : .on
		menu.addItem(tabsItem)

		menu.addItem(.separator())

		for width in [2, 4, 8] {
			let item = NSMenuItem(title: "Tab Width: \(width)", action: #selector(selectTabWidth(_:)), keyEquivalent: "")
			item.target = self
			item.tag = width
			item.state = Int(prefs.tabSize) == width ? .on : .off
			menu.addItem(item)
		}

		menu.addItem(.separator())

		let wrapItem = NSMenuItem(title: "Word Wrap", action: #selector(toggleWordWrap(_:)), keyEquivalent: "")
		wrapItem.target = self
		wrapItem.state = prefs.wrapsLines ? .on : .off
		menu.addItem(wrapItem)

		let invisiblesItem = NSMenuItem(title: "Show Invisible Characters", action: #selector(toggleInvisibles(_:)), keyEquivalent: "")
		invisiblesItem.target = self
		invisiblesItem.state = prefs.showsInvisibles ? .on : .off
		menu.addItem(invisiblesItem)

		menu.popUp(positioning: nil, at: NSPoint(x: 0, y: indentPill.bounds.maxY + 4), in: indentPill)
	}

	private func showEncodingMenu()
	{
		let menu = NSMenu(title: "Encoding")
		let currentTitle = labelEncoding.stringValue
		let header = NSMenuItem(title: currentTitle, action: nil, keyEquivalent: "")
		header.isEnabled = false
		menu.addItem(header)
		menu.addItem(.separator())

		let reopen = NSMenuItem(title: "Reopen with Encoding…", action: #selector(triggerReopenWithEncoding(_:)), keyEquivalent: "")
		reopen.target = self
		reopen.isEnabled = hasFileURLProvider?() ?? false
		menu.addItem(reopen)

		let saveAs = NSMenuItem(title: "Save As with Encoding…", action: #selector(triggerSaveAsWithEncoding(_:)), keyEquivalent: "")
		saveAs.target = self
		menu.addItem(saveAs)

		menu.addItem(.separator())

		let copyItem = NSMenuItem(title: "Copy Encoding Name", action: #selector(copyEncodingName(_:)), keyEquivalent: "")
		copyItem.target = self
		menu.addItem(copyItem)

		menu.popUp(positioning: nil, at: NSPoint(x: 0, y: encodingHoverView.bounds.maxY + 4), in: encodingHoverView)
	}

	private func makeHUDContextMenu() -> NSMenu
	{
		let prefs = Preferences.instance
		let menu = NSMenu(title: "Info Bar")

		let modes: [(String, Preferences.InfoBarMode)] = [
			("Floating HUD", .hud),
			("Status Bar", .status),
			("Hide Info Bar", .none),
		]
		for (title, mode) in modes {
			let item = NSMenuItem(title: title, action: #selector(selectInfoBarMode(_:)), keyEquivalent: "")
			item.target = self
			item.tag = mode.rawValue
			item.state = prefs.infoBarMode == mode ? .on : .off
			menu.addItem(item)
		}

		menu.addItem(.separator())

		let centerItem = NSMenuItem(title: "Position: Bottom Center", action: #selector(selectHUDAlignment(_:)), keyEquivalent: "")
		centerItem.target = self
		centerItem.tag = 0
		centerItem.state = prefs.hudAlignment == 0 ? .on : .off
		menu.addItem(centerItem)

		let rightItem = NSMenuItem(title: "Position: Bottom Right", action: #selector(selectHUDAlignment(_:)), keyEquivalent: "")
		rightItem.target = self
		rightItem.tag = 1
		rightItem.state = prefs.hudAlignment == 1 ? .on : .off
		menu.addItem(rightItem)

		return menu
	}

	@objc private func selectIndentSpaces(_ sender: Any?) { Preferences.instance.useSpacesForTabs = true }
	@objc private func selectIndentTabs(_ sender: Any?) { Preferences.instance.useSpacesForTabs = false }
	@objc private func selectTabWidth(_ sender: NSMenuItem)
	{
		if sender.tag > 0 { Preferences.instance.tabSize = UInt(sender.tag) }
	}
	@objc private func toggleWordWrap(_ sender: Any?) { Preferences.instance.wrapsLines.toggle() }
	@objc private func toggleInvisibles(_ sender: Any?) { Preferences.instance.showsInvisibles.toggle() }
	@objc private func triggerReopenWithEncoding(_ sender: Any?) { onReopenWithEncoding?() }
	@objc private func triggerSaveAsWithEncoding(_ sender: Any?) { onSaveAsWithEncoding?() }
	@objc private func copyEncodingName(_ sender: Any?)
	{
		NSPasteboard.general.clearContents()
		NSPasteboard.general.setString(labelEncoding.stringValue, forType: .string)
	}
	@objc private func selectInfoBarMode(_ sender: NSMenuItem)
	{
		if let mode = Preferences.InfoBarMode(rawValue: sender.tag) {
			Preferences.instance.infoBarMode = mode
		}
	}
	@objc private func selectHUDAlignment(_ sender: NSMenuItem)
	{
		Preferences.instance.hudAlignment = sender.tag
	}
}

// MARK: - Supporting HUD Views

final class HUDHairlineView: NSView
{
	override init(frame frameRect: NSRect)
	{
		super.init(frame: frameRect)
		wantsLayer = true
		layer?.backgroundColor = NSColor.separatorColor.cgColor
	}

	required init?(coder: NSCoder) { return nil }

	override func viewDidChangeEffectiveAppearance()
	{
		super.viewDidChangeEffectiveAppearance()
		layer?.backgroundColor = NSColor.separatorColor.cgColor
	}
}

final class CollapsibleHUDSegment
{
	let separator: NSView
	let pill: HUDInteractivePillView
	private let sepLeading: NSLayoutConstraint
	private let sepWidth: NSLayoutConstraint
	private let sepHeight: NSLayoutConstraint
	private let pillLeading: NSLayoutConstraint
	private let pillCollapseWidth: NSLayoutConstraint
	private var isCollapsed = false

	init(separator: NSView, pill: HUDInteractivePillView, previousTrailing: NSLayoutXAxisAnchor)
	{
		self.separator = separator
		self.pill = pill
		self.sepLeading = separator.leadingAnchor.constraint(equalTo: previousTrailing, constant: 6)
		self.sepWidth = separator.widthAnchor.constraint(equalToConstant: 1)
		self.sepHeight = separator.heightAnchor.constraint(equalToConstant: 12)
		self.pillLeading = pill.leadingAnchor.constraint(equalTo: separator.trailingAnchor, constant: 6)
		self.pillCollapseWidth = pill.widthAnchor.constraint(equalToConstant: 0)
		self.pillCollapseWidth.priority = .required
	}

	func activate()
	{
		NSLayoutConstraint.activate([sepLeading, sepWidth, sepHeight, pillLeading])
	}

	func setCollapsed(_ collapsed: Bool)
	{
		guard isCollapsed != collapsed else { return }
		isCollapsed = collapsed
		separator.isHidden = collapsed
		pill.isHidden = collapsed
		sepLeading.constant = collapsed ? 0 : 6
		sepWidth.constant = collapsed ? 0 : 1
		pillLeading.constant = collapsed ? 0 : 6
		pillCollapseWidth.isActive = collapsed
	}
}

final class HUDHoverBackdropView: NSView
{
	var onClick: (() -> Void)?
	private var trackingArea: NSTrackingArea?
	private var isHovered = false {
		didSet {
			guard oldValue != isHovered else { return }
			updateAppearance()
		}
	}

	override init(frame frameRect: NSRect)
	{
		super.init(frame: frameRect)
		wantsLayer = true
		layer?.cornerRadius = 6
		layer?.cornerCurve = .continuous
		updateAppearance()
	}

	required init?(coder: NSCoder) { return nil }

	override func updateTrackingAreas()
	{
		super.updateTrackingAreas()
		if let existing = trackingArea { removeTrackingArea(existing) }
		let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
		addTrackingArea(area)
		trackingArea = area
	}

	override func mouseEntered(with event: NSEvent)
	{
		isHovered = true
		NSCursor.pointingHand.push()
	}

	override func mouseExited(with event: NSEvent)
	{
		isHovered = false
		NSCursor.pop()
	}

	override func mouseUp(with event: NSEvent)
	{
		let pt = convert(event.locationInWindow, from: nil)
		if bounds.contains(pt) {
			onClick?()
		}
	}

	override func viewDidChangeEffectiveAppearance()
	{
		super.viewDidChangeEffectiveAppearance()
		updateAppearance()
	}

	private func updateAppearance()
	{
		let targetColor = isHovered ? NSColor.labelColor.withAlphaComponent(0.09).cgColor : NSColor.clear.cgColor
		if window != nil,
		   !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
		   ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil,
		   let layer {
			let anim = CABasicAnimation(keyPath: "backgroundColor")
			anim.fromValue = layer.presentation()?.backgroundColor ?? layer.backgroundColor
			anim.toValue = targetColor
			anim.duration = 0.12
			anim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
			layer.add(anim, forKey: "hoverBackground")
		}
		layer?.backgroundColor = targetColor
	}
}

final class HUDInteractivePillView: NSView
{
	var onClick: (() -> Void)?
	var baseTextColor: NSColor? {
		didSet { updateHoverAppearance() }
	}
	private let label = NSTextField(labelWithString: "")
	private var trackingArea: NSTrackingArea?
	private var isHovered = false {
		didSet {
			guard oldValue != isHovered else { return }
			updateHoverAppearance()
		}
	}

	var title: String {
		get { label.stringValue }
		set {
			guard label.stringValue != newValue else { return }
			label.stringValue = newValue
			invalidateIntrinsicContentSize()
		}
	}

	init(accessibilityTitle: String, toolTip: String)
	{
		super.init(frame: .zero)
		wantsLayer = true
		layer?.cornerRadius = 6
		layer?.cornerCurve = .continuous
		self.toolTip = toolTip

		setAccessibilityElement(true)
		setAccessibilityRole(.button)
		setAccessibilityLabel(accessibilityTitle)

		label.font = NSFont.monospacedDigitSystemFont(ofSize: 11.0, weight: .regular)
		label.textColor = .secondaryLabelColor
		label.lineBreakMode = .byTruncatingTail
		label.usesSingleLineMode = true
		label.setContentHuggingPriority(.required, for: .horizontal)
		label.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(752), for: .horizontal)
		label.translatesAutoresizingMaskIntoConstraints = false
		addSubview(label)

		let trailingConstraint = label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -5)
		trailingConstraint.priority = NSLayoutConstraint.Priority(999)
		NSLayoutConstraint.activate([
			label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 5),
			trailingConstraint,
			label.topAnchor.constraint(equalTo: topAnchor, constant: 2),
			label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
		])
		updateHoverAppearance()
	}

	required init?(coder: NSCoder) { return nil }

	override func updateTrackingAreas()
	{
		super.updateTrackingAreas()
		if let existing = trackingArea { removeTrackingArea(existing) }
		let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
		addTrackingArea(area)
		trackingArea = area
	}

	override func mouseEntered(with event: NSEvent)
	{
		isHovered = true
		NSCursor.pointingHand.push()
	}

	override func mouseExited(with event: NSEvent)
	{
		isHovered = false
		NSCursor.pop()
	}

	override func mouseUp(with event: NSEvent)
	{
		let pt = convert(event.locationInWindow, from: nil)
		if bounds.contains(pt) {
			onClick?()
		}
	}

	override func accessibilityPerformPress() -> Bool
	{
		onClick?()
		return true
	}

	override func viewDidChangeEffectiveAppearance()
	{
		super.viewDidChangeEffectiveAppearance()
		updateHoverAppearance()
	}

	private func updateHoverAppearance()
	{
		let hoverBase = baseTextColor ?? NSColor.labelColor
		let targetColor = isHovered ? hoverBase.withAlphaComponent(0.10).cgColor : NSColor.clear.cgColor
		if window != nil,
		   !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
		   ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil,
		   let layer {
			let anim = CABasicAnimation(keyPath: "backgroundColor")
			anim.fromValue = layer.presentation()?.backgroundColor ?? layer.backgroundColor
			anim.toValue = targetColor
			anim.duration = 0.12
			anim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
			layer.add(anim, forKey: "hoverBackground")
		}
		layer?.backgroundColor = targetColor
		if let baseTextColor {
			label.textColor = isHovered ? baseTextColor : baseTextColor.withAlphaComponent(0.85)
		} else {
			label.textColor = isHovered ? .labelColor : .secondaryLabelColor
		}
	}
}

private final class HUDOuterContainerView: NSView
{
	var onHoverChanged: ((Bool) -> Void)?
	var contextMenuProvider: (() -> NSMenu?)?
	private var trackingArea: NSTrackingArea?

	override func updateTrackingAreas()
	{
		super.updateTrackingAreas()
		if let existing = trackingArea { removeTrackingArea(existing) }
		let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
		addTrackingArea(area)
		trackingArea = area
	}

	override func mouseEntered(with event: NSEvent)
	{
		onHoverChanged?(true)
	}

	override func mouseExited(with event: NSEvent)
	{
		onHoverChanged?(false)
	}

	override func menu(for event: NSEvent) -> NSMenu?
	{
		return contextMenuProvider?()
	}
}

// MARK: - Inline Go-to-Line Popover

final class HUDGoToLinePopoverController: NSViewController, NSTextFieldDelegate
{
	private let totalLines: Int
	private let lineField = NSTextField()
	private lazy var lineContainer = LiquidGlassInputContainer(field: lineField, symbolName: "number", height: 28)
	private let hintLabel = NSTextField(labelWithString: "")
	var onSubmit: ((Int) -> Bool)?
	var onCancel: (() -> Void)?

	init(totalLines: Int)
	{
		self.totalLines = totalLines
		super.init(nibName: nil, bundle: nil)
	}

	required init?(coder: NSCoder) { return nil }

	override func loadView()
	{
		let container = NSView(frame: NSRect(x: 0, y: 0, width: 224, height: 74))

		let title = NSTextField(labelWithString: "Go to Line")
		title.font = .systemFont(ofSize: 11, weight: .semibold)
		title.textColor = .secondaryLabelColor
		title.translatesAutoresizingMaskIntoConstraints = false

		hintLabel.stringValue = "1–\(HUDInfoBarController.formattedCount(totalLines))"
		hintLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
		hintLabel.textColor = .tertiaryLabelColor
		hintLabel.alignment = .right
		hintLabel.translatesAutoresizingMaskIntoConstraints = false

		lineField.placeholderString = "Line number"
		lineField.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
		lineField.bezelStyle = .roundedBezel
		lineField.delegate = self
		lineField.target = self
		lineField.action = #selector(submit(_:))
		lineField.setAccessibilityLabel("Line number")

		let goButton = NSButton(title: "Go", target: self, action: #selector(submit(_:)))
		goButton.bezelStyle = .rounded
		goButton.controlSize = .small
		goButton.keyEquivalent = "\r"
		goButton.setContentHuggingPriority(.required, for: .horizontal)
		goButton.setContentCompressionResistancePriority(.required, for: .horizontal)
		goButton.translatesAutoresizingMaskIntoConstraints = false

		container.addSubview(title)
		container.addSubview(hintLabel)
		container.addSubview(lineContainer)
		container.addSubview(goButton)

		NSLayoutConstraint.activate([
			container.widthAnchor.constraint(equalToConstant: 224),
			title.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12),
			title.topAnchor.constraint(equalTo: container.topAnchor, constant: 10),
			hintLabel.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -12),
			hintLabel.centerYAnchor.constraint(equalTo: title.centerYAnchor),
			lineContainer.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12),
			lineContainer.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 6),
			lineContainer.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -12),
			goButton.leadingAnchor.constraint(equalTo: lineContainer.trailingAnchor, constant: 6),
			goButton.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -12),
			goButton.centerYAnchor.constraint(equalTo: lineContainer.centerYAnchor),
		])

		self.view = container
	}

	func focusInput()
	{
		view.window?.makeFirstResponder(lineField)
	}

	@objc private func submit(_ sender: Any?)
	{
		let trimmed = lineField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
		guard let line = Int(trimmed), line >= 1, onSubmit?(line) == true else {
			hintLabel.stringValue = "Out of range"
			hintLabel.textColor = .systemRed
			NSSound.beep()
			if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
			   ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
				let shakeTarget: NSView = lineContainer
				shakeTarget.wantsLayer = true
				let shake = CAKeyframeAnimation(keyPath: "transform.translation.x")
				shake.timingFunction = CAMediaTimingFunction(name: .linear)
				shake.duration = 0.24
				shake.values = [0, -5, 5, -3.5, 3.5, -1.5, 0]
				shakeTarget.layer?.add(shake, forKey: "invalidShake")
			}
			return
		}
	}

	func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool
	{
		if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
			onCancel?()
			return true
		}
		return false
	}
}

// MARK: - Detailed Stats Popover

final class HUDStatsPopoverController: NSViewController
{
	private let stats: DocumentDetailedStats

	init(stats: DocumentDetailedStats)
	{
		self.stats = stats
		super.init(nibName: nil, bundle: nil)
	}

	required init?(coder: NSCoder) { return nil }

	override func loadView()
	{
		let fmt = HUDInfoBarController.formattedCount
		var rows: [(String, String)] = [
			("Characters (no spaces)", fmt(stats.charactersWithoutSpaces)),
			("Characters (with spaces)", fmt(stats.charactersWithSpaces)),
			("Words", fmt(stats.words)),
			("Lines", fmt(stats.lines)),
			("Paragraphs", fmt(stats.paragraphs)),
			("Reading Time", stats.readingTimeDescription),
			("Line Endings", stats.lineEnding),
		]
		if stats.selectionCharacters > 0 {
			rows.append(("Selection", "\(fmt(stats.selectionCharacters)) chars · \(fmt(stats.selectionWords)) words"))
		}

		let stack = NSStackView()
		stack.orientation = .vertical
		stack.alignment = .leading
		stack.spacing = 6
		stack.edgeInsets = NSEdgeInsets(top: 12, left: 14, bottom: 12, right: 14)
		stack.translatesAutoresizingMaskIntoConstraints = false

		let header = NSTextField(labelWithString: "DOCUMENT STATISTICS")
		header.font = .systemFont(ofSize: 10, weight: .semibold)
		header.textColor = .secondaryLabelColor
		stack.addArrangedSubview(header)

		for (title, value) in rows {
			let left = NSTextField(labelWithString: title)
			left.font = .systemFont(ofSize: 11.5)
			left.textColor = .secondaryLabelColor
			left.setContentHuggingPriority(.required, for: .horizontal)

			let right = NSTextField(labelWithString: value)
			right.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
			right.textColor = .labelColor
			right.alignment = .right

			let row = NSStackView(views: [left, NSView(), right])
			row.orientation = .horizontal
			row.alignment = .centerY
			stack.addArrangedSubview(row)
			row.widthAnchor.constraint(equalToConstant: 232).isActive = true
		}

		let sep = NSBox()
		sep.boxType = .separator
		sep.translatesAutoresizingMaskIntoConstraints = false
		stack.addArrangedSubview(sep)
		sep.widthAnchor.constraint(equalToConstant: 232).isActive = true
		sep.heightAnchor.constraint(equalToConstant: 1).isActive = true

		let copyButton = NSButton(title: "Copy All Stats", target: self, action: #selector(copyAllStats(_:)))
		copyButton.bezelStyle = .rounded
		copyButton.controlSize = .small
		stack.addArrangedSubview(copyButton)

		let container = NSView()
		container.addSubview(stack)
		NSLayoutConstraint.activate([
			stack.leadingAnchor.constraint(equalTo: container.leadingAnchor),
			stack.trailingAnchor.constraint(equalTo: container.trailingAnchor),
			stack.topAnchor.constraint(equalTo: container.topAnchor),
			stack.bottomAnchor.constraint(equalTo: container.bottomAnchor),
		])
		self.view = container
	}

	@objc private func copyAllStats(_ sender: Any?)
	{
		let fmt = HUDInfoBarController.formattedCount
		let summary = [
			"Characters (no spaces): \(fmt(stats.charactersWithoutSpaces))",
			"Characters (with spaces): \(fmt(stats.charactersWithSpaces))",
			"Words: \(fmt(stats.words))",
			"Lines: \(fmt(stats.lines))",
			"Paragraphs: \(fmt(stats.paragraphs))",
			"Reading Time: \(stats.readingTimeDescription)",
			"Line Endings: \(stats.lineEnding)",
		].joined(separator: "\n")
		NSPasteboard.general.clearContents()
		NSPasteboard.general.setString(summary, forType: .string)
		if let button = sender as? NSButton {
			button.title = "Copied"
			DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak button] in
				button?.title = "Copy All Stats"
			}
		}
	}
}

@available(macOS 26.0, *)
final class HUDGlassEffectView: NSGlassEffectView
{
	override init(frame frameRect: NSRect)
	{
		super.init(frame: frameRect)
		style = .regular
		cornerRadius = 14.0
	}

	required init?(coder: NSCoder)
	{
		super.init(coder: coder)
		style = .regular
		cornerRadius = 14.0
	}

	override func layout()
	{
		super.layout()
		let capsuleRadius = bounds.height / 2.0
		if capsuleRadius > 0, abs(cornerRadius - capsuleRadius) > 0.25
		{
			cornerRadius = capsuleRadius
		}
	}
}

final class HUDVisualEffectFallbackView: NSVisualEffectView
{
	override init(frame frameRect: NSRect)
	{
		super.init(frame: frameRect)
		configure()
	}

	required init?(coder: NSCoder)
	{
		super.init(coder: coder)
		configure()
	}

	private func configure()
	{
		material = .popover
		blendingMode = .withinWindow
		state = .followsWindowActiveState
		wantsLayer = true
		layer?.masksToBounds = true
		layer?.cornerCurve = .continuous
	}

	override func layout()
	{
		super.layout()
		layer?.cornerRadius = bounds.height / 2.0
	}
}
