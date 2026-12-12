//
//  StatusInfoBarController.swift
//  Noto
//
//  Created by Bruno Philipe on 10/3/17.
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

class StatusInfoBarController: NSViewController, InteractiveInfoBar
{
	@IBOutlet private var labelCharacters: NSTextField!
	@IBOutlet private var labelWords: NSTextField!
	@IBOutlet private var labelLines: NSTextField!
	@IBOutlet private var labelEncoding: NSTextField!

	// Interactive callbacks wired by EditorViewController
	var onJumpToLine: ((Int) -> Bool)?
	var totalLinesProvider: (() -> Int)?
	var languageMenuProvider: (() -> NSMenu?)?
	var detailedStatsProvider: (() -> DocumentDetailedStats?)?
	var hasFileURLProvider: (() -> Bool)?
	var onReopenWithEncoding: (() -> Void)?
	var onSaveAsWithEncoding: (() -> Void)?
	var onRestoreEditorFocus: (() -> Void)?

	private let topHairline = HUDHairlineView()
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

	private let goToLinePopover = NSPopover()
	private let statsPopover = NSPopover()

	private var currentTextColor: NSColor = .labelColor
	private var isShowingSelection = false
	private var lastAppliedAvailableWidth: CGFloat = -1

	var animatedViews: [NSView]
	{
		return [labelCharacters, labelWords, labelLines]
	}

	override func viewDidLoad()
	{
		super.viewDidLoad()

		view.wantsLayer = true
		configureLabels()
		rebuildLayout()

		labelCharacters.menu = makeCopyContextMenuForView(labelCharacters)
		labelWords.menu = makeCopyContextMenuForView(labelWords)
		labelLines.menu = makeCopyContextMenuForView(labelLines)
		view.menu = makeModeContextMenu()

		goToLinePopover.behavior = .transient
		statsPopover.behavior = .transient

		setCursorPosition(line: 1, column: 1)
		setLanguage("Plain Text")
		setIndentation(useSpaces: Preferences.instance.useSpacesForTabs, tabSize: Preferences.instance.tabSize)
	}

	override func viewDidLayout()
	{
		super.viewDidLayout()
		if view.bounds.width > 0 {
			updateResponsiveVisibility(forAvailableWidth: view.bounds.width - 20.0)
		}
	}

	func setTextColor(_ color: NSColor)
	{
		currentTextColor = color
		labelCharacters.textColor = isShowingSelection ? .controlAccentColor : color
		labelWords.textColor = color
		labelLines.textColor = color
		labelEncoding.textColor = color.withAlphaComponent(0.85)
		cursorPill.baseTextColor = color
		languagePill.baseTextColor = color
		indentPill.baseTextColor = color
	}

	func setBackgroundColor(_ color: NSColor)
	{
		self.view.layer?.backgroundColor = color.cgColor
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

	// MARK: - InteractiveInfoBar

	func setCursorPosition(line: Int, column: Int)
	{
		let l = HUDInfoBarController.formattedCount(max(1, line))
		let c = HUDInfoBarController.formattedCount(max(1, column))
		cursorPill.title = "Ln \(l), Col \(c)"
	}

	func setSelectionActive(_ active: Bool)
	{
		guard isShowingSelection != active else { return }
		isShowingSelection = active
		selectionDot.isHidden = !active
		selectionDotWidthConstraint?.constant = active ? 5.0 : 0.0
		selectionDotSpacingConstraint?.constant = active ? 6.0 : 0.0
		labelCharacters.textColor = active ? .controlAccentColor : currentTextColor
	}

	func setLanguage(_ name: String)
	{
		languagePill.title = name
	}

	func setIndentation(useSpaces: Bool, tabSize: UInt)
	{
		indentPill.title = useSpaces ? "Spaces: \(tabSize)" : "Tabs: \(tabSize)"
	}

	func updateResponsiveVisibility(forAvailableWidth availableWidth: CGFloat)
	{
		guard availableWidth > 0, abs(availableWidth - lastAppliedAvailableWidth) > 1.0 else { return }
		lastAppliedAvailableWidth = availableWidth
		collapsibleIndent?.setCollapsed(availableWidth < 560.0)
		collapsibleLanguage?.setCollapsed(availableWidth < 470.0)
		collapsibleCursor?.setCollapsed(availableWidth < 380.0)
	}

	static func make() -> StatusInfoBarController
	{
		return StatusInfoBarController(nibName: "StatusInfoBarController", bundle: Bundle.main)
	}

	// MARK: - Private Layout

	private func configureLabels()
	{
		let countFont = NSFont.monospacedDigitSystemFont(ofSize: 11.0, weight: .medium)
		let encodingFont = NSFont.monospacedDigitSystemFont(ofSize: 11.0, weight: .regular)

		for label in [labelCharacters, labelWords, labelLines] {
			guard let label else { continue }
			label.font = countFont
			label.lineBreakMode = .byTruncatingTail
			label.usesSingleLineMode = true
			label.cell?.isScrollable = false
			label.allowsDefaultTighteningForTruncation = true
			label.setContentHuggingPriority(.defaultHigh, for: .horizontal)
			label.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(760), for: .horizontal)
		}

		labelEncoding.font = encodingFont
		labelEncoding.lineBreakMode = .byTruncatingTail
		labelEncoding.usesSingleLineMode = true
		labelEncoding.cell?.isScrollable = false
		labelEncoding.allowsDefaultTighteningForTruncation = true
		labelEncoding.setContentHuggingPriority(.defaultHigh, for: .horizontal)
		labelEncoding.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(748), for: .horizontal)
	}

	private func rebuildLayout()
	{
		NSLayoutConstraint.deactivate(view.constraints)
		NSLayoutConstraint.deactivate(labelEncoding.constraints)

		selectionDot.wantsLayer = true
		selectionDot.layer?.cornerRadius = 2.5
		selectionDot.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
		selectionDot.isHidden = true

		statsHoverView.toolTip = "Click for detailed document statistics"
		statsHoverView.onClick = { [weak self] in self?.toggleStatsPopover() }
		encodingHoverView.onClick = { [weak self] in self?.showEncodingMenu() }
		cursorPill.onClick = { [weak self] in self?.toggleGoToLinePopover() }
		languagePill.onClick = { [weak self] in self?.showLanguageMenu() }
		indentPill.onClick = { [weak self] in self?.showIndentationMenu() }

		let sepBeforeCursor = NSView()
		let sepAfterCursor = HUDHairlineView()
		let sepAfterLanguage = HUDHairlineView()

		for extra in [topHairline, statsHoverView, encodingHoverView, selectionDot, sepBeforeCursor, cursorPill, sepAfterCursor, languagePill, sepAfterLanguage, indentPill, sepBeforeEncoding] {
			extra.translatesAutoresizingMaskIntoConstraints = false
		}

		view.addSubview(topHairline)
		view.addSubview(statsHoverView, positioned: .below, relativeTo: labelCharacters)
		view.addSubview(encodingHoverView, positioned: .below, relativeTo: labelEncoding)
		view.addSubview(selectionDot)
		view.addSubview(sepBeforeCursor)
		view.addSubview(cursorPill)
		view.addSubview(sepAfterCursor)
		view.addSubview(languagePill)
		view.addSubview(sepAfterLanguage)
		view.addSubview(indentPill)
		view.addSubview(sepBeforeEncoding)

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

		let cursorSeg = CollapsibleHUDSegment(separator: sepBeforeCursor, pill: cursorPill, previousTrailing: sepBeforeCursor.leadingAnchor)
		let langSeg = CollapsibleHUDSegment(separator: sepAfterCursor, pill: languagePill, previousTrailing: cursorPill.trailingAnchor)
		let indentSeg = CollapsibleHUDSegment(separator: sepAfterLanguage, pill: indentPill, previousTrailing: languagePill.trailingAnchor)
		collapsibleCursor = cursorSeg
		collapsibleLanguage = langSeg
		collapsibleIndent = indentSeg

		NSLayoutConstraint.activate([
			view.heightAnchor.constraint(equalToConstant: 26.0),

			// Top hairline divider
			topHairline.leadingAnchor.constraint(equalTo: view.leadingAnchor),
			topHairline.trailingAnchor.constraint(equalTo: view.trailingAnchor),
			topHairline.topAnchor.constraint(equalTo: view.topAnchor),
			topHairline.heightAnchor.constraint(equalToConstant: 1.0),

			// Left cluster: Selection dot + Stats
			selectionDot.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
			selectionDot.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: 0.5),
			selectionDot.heightAnchor.constraint(equalToConstant: 5),
			dotWidth,
			dotSpacing,

			labelCharacters.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: 0.5),
			labelWords.leadingAnchor.constraint(equalTo: labelCharacters.trailingAnchor, constant: 10),
			labelWords.firstBaselineAnchor.constraint(equalTo: labelCharacters.firstBaselineAnchor),
			labelLines.leadingAnchor.constraint(equalTo: labelWords.trailingAnchor, constant: 10),
			labelLines.firstBaselineAnchor.constraint(equalTo: labelCharacters.firstBaselineAnchor),

			statsHoverView.leadingAnchor.constraint(equalTo: selectionDot.leadingAnchor, constant: -5),
			statsHoverView.trailingAnchor.constraint(equalTo: labelLines.trailingAnchor, constant: 5),
			statsHoverView.topAnchor.constraint(equalTo: view.topAnchor, constant: 3),
			statsHoverView.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -2),

			// Flexible gap between left stats and right controls
			sepBeforeCursor.leadingAnchor.constraint(greaterThanOrEqualTo: labelLines.trailingAnchor, constant: 12),
			sepBeforeCursor.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: 0.5),

			// Right cluster: Cursor -> Language -> Indentation -> Encoding
			cursorPill.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: 0.5),
			sepAfterCursor.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: 0.5),
			languagePill.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: 0.5),
			sepAfterLanguage.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: 0.5),
			indentPill.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: 0.5),

			sepBeforeEncoding.leadingAnchor.constraint(equalTo: indentPill.trailingAnchor, constant: 6),
			sepBeforeEncoding.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: 0.5),
			sepBeforeEncoding.widthAnchor.constraint(equalToConstant: 1),
			sepBeforeEncoding.heightAnchor.constraint(equalToConstant: 12),

			labelEncoding.leadingAnchor.constraint(equalTo: sepBeforeEncoding.trailingAnchor, constant: 8),
			labelEncoding.firstBaselineAnchor.constraint(equalTo: labelCharacters.firstBaselineAnchor),
			view.trailingAnchor.constraint(equalTo: labelEncoding.trailingAnchor, constant: 12),

			encodingHoverView.leadingAnchor.constraint(equalTo: labelEncoding.leadingAnchor, constant: -5),
			encodingHoverView.trailingAnchor.constraint(equalTo: labelEncoding.trailingAnchor, constant: 5),
			encodingHoverView.topAnchor.constraint(equalTo: view.topAnchor, constant: 3),
			encodingHoverView.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -2),
		])

		cursorSeg.activate()
		langSeg.activate()
		indentSeg.activate()
	}

	// MARK: - Interactive Actions

	@objc private func handleStatsLabelClick(_ sender: Any?) { toggleStatsPopover() }
	@objc private func handleEncodingLabelClick(_ sender: Any?) { showEncodingMenu() }

	private func toggleStatsPopover()
	{
		if statsPopover.isShown {
			statsPopover.performClose(nil)
			return
		}
		goToLinePopover.performClose(nil)
		guard let stats = detailedStatsProvider?() else { return }
		statsPopover.contentViewController = HUDStatsPopoverController(stats: stats)
		statsPopover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
		statsPopover.show(relativeTo: statsHoverView.bounds, of: statsHoverView, preferredEdge: .maxY)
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
		let header = NSMenuItem(title: labelEncoding.stringValue, action: nil, keyEquivalent: "")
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

	private func makeModeContextMenu() -> NSMenu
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
}
