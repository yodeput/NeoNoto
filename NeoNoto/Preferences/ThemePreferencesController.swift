//
//  ThemePreferencesController.swift
//  Noto
//
//  Created by Bruno Philipe on 23/02/2017.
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
import SwiftUI
import CCNPreferencesWindowController

class ThemePreferencesController: NSViewController
{
	fileprivate var preferencesWindow: NSWindow? = nil

	private let lightThemePopup = NSPopUpButton()
	private let darkThemePopup = NSPopUpButton()
	private let previewLanguagePopup = NSPopUpButton()
	private var syntaxColorWells: [NSColorWell] = []

	private var appearanceMode: NSSegmentedControl!
	private var appearanceTabs: NSSegmentedControl!
	private var detailStack: NSStackView!
	private var themeDetails: NSView!
	private var fontDetails: NSView!
	private var editorDetails: NSView!
	private let fontSummary = NSTextField(labelWithString: "")
	private let themeSummary = NSTextField(labelWithString: "")
	private var previewScrollView: NSScrollView?
	private var retainedNibView: NSView?
	private var themeActionsRow: NSView?

	private func installAppearanceSettings()
	{
		retainedNibView = view
		let appearance = NSSegmentedControl(labels: ["System", "Light", "Dark"],
			trackingMode: .selectOne, target: self, action: #selector(changeAppearanceMode(_:)))
		appearance.identifier = NSUserInterfaceItemIdentifier("appearanceMode")
		appearance.setAccessibilityLabel("Appearance")
		appearanceMode = appearance
		let heading = NSTextField(labelWithString: "Appearance")
		heading.font = .systemFont(ofSize: 20, weight: .semibold)

		previewLanguagePopup.addItems(withTitles: EditorLanguage.allCases.map { $0.rawValue })
		previewLanguagePopup.selectItem(withTitle: EditorLanguage.swift.rawValue)
		previewLanguagePopup.target = self
		previewLanguagePopup.action = #selector(changePreviewLanguage(_:))
		previewLanguagePopup.setAccessibilityLabel("Preview language")

		guard let preview = editorPreviewTextView.enclosingScrollView else { return }
		preview.removeFromSuperview()
		NSLayoutConstraint.deactivate(preview.constraints.filter { $0.secondItem == nil && [.width, .height].contains($0.firstAttribute) })
		preview.translatesAutoresizingMaskIntoConstraints = true
		preview.autoresizingMask = [.width, .height]
		previewScrollView = preview
		preview.borderType = .noBorder
		preview.hasVerticalScroller = true
		preview.hasHorizontalScroller = false
		editorPreviewTextView.minSize = .zero
		editorPreviewTextView.maxSize = NSSize(width: 10_000_000, height: 10_000_000)
		editorPreviewTextView.isHorizontallyResizable = false
		editorPreviewTextView.textContainer?.widthTracksTextView = true
		editorPreviewTextView.isEditable = false
		editorPreviewTextView.isSelectable = true
		editorPreviewTextView.textContainerInset = NSSize(width: 16, height: 14)
		let previewBox = NSBox()
		previewBox.boxType = .custom
		previewBox.borderType = .lineBorder
		previewBox.borderColor = .separatorColor
		previewBox.cornerRadius = 12
		previewBox.contentViewMargins = .zero
		previewBox.contentView = preview
		previewBox.heightAnchor.constraint(equalToConstant: 280).isActive = true

		appearanceTabs = NSSegmentedControl(labels: ["Theme", "Fonts", "Editor"],
			trackingMode: .selectOne, target: self, action: #selector(changeAppearanceTab(_:)))
		appearanceTabs.identifier = NSUserInterfaceItemIdentifier("appearanceTabs")
		appearanceTabs.setAccessibilityLabel("Appearance settings section")
		appearanceTabs.selectedSegment = 0
		let tabRow = NSStackView(views: [NSView(), appearanceTabs, NSView()])
		tabRow.distribution = .equalCentering

		for (popup, identifier) in [(lightThemePopup, "light"), (darkThemePopup, "dark")] {
			popup.identifier = NSUserInterfaceItemIdentifier(identifier)
			popup.target = self
			popup.action = #selector(changeAutomaticTheme(_:))
			popup.setAccessibilityLabel(identifier == "light" ? "Light theme" : "Dark theme")
		}
		for button in [renameThemeButton, deleteThemeButton, shareThemeButton].compactMap({ $0 }) {
			button.removeFromSuperview()
			button.image = nil
			button.imagePosition = .noImage
			NSLayoutConstraint.deactivate(button.constraints.filter { $0.secondItem == nil && $0.firstAttribute == .width })
			button.bezelStyle = .rounded
			button.setButtonType(.momentaryPushIn)
		}
		renameThemeButton.title = "Rename…"
		deleteThemeButton.title = "Delete"
		shareThemeButton.title = "Export…"
		editorThemePopUpButton.removeFromSuperview()
		editorThemePopUpButton.setAccessibilityLabel("Editor theme")
		let importButton = NSButton(title: "Import…", target: self, action: #selector(didClickImportTheme(_:)))
		importButton.bezelStyle = .rounded
		importButton.setAccessibilityLabel("Import theme")
		let themeChoice = NSStackView(views: [editorThemePopUpButton, importButton])
		themeChoice.spacing = 8
		let actions = NSStackView(views: [renameThemeButton, deleteThemeButton, shareThemeButton])
		actions.spacing = 8
		themeSummary.textColor = .secondaryLabelColor
		let customActions = appearanceRow("Custom theme", actions)
		themeActionsRow = customActions
		themeDetails = SettingsForm.stack([
			appearanceGroup([
				appearanceRow("Theme", themeChoice),
				appearanceRow("Name", themeSummary),
				customActions
			]),
			appearanceGroup([
				appearanceRow("Light theme", lightThemePopup),
				appearanceRow("Dark theme", darkThemePopup)
			]),
			appearanceGroup([
				colorRow("Text", editorTextColorWell),
				colorRow("Background", editorBackgroundColorWell),
				colorRow("Line numbers", lineNumbersTextColorWell),
				colorRow("Gutter background", lineNumbersBackgroundColorWell)
			]),
			appearanceGroup(makeSyntaxColorRows())
		], spacing: 16)

		let chooseFont = NSButton(title: "Choose Font…", target: self, action: #selector(didClickChooseFont(_:)))
		chooseFont.bezelStyle = .rounded
		fontDetails = appearanceGroup([
			appearanceRow("Editor font", fontSummary),
			appearanceRow("Font", chooseFont),
			SettingsForm.choice("Line spacing:", key: \.editorLineSpacing,
				values: [("Default", 0), ("4 pt", 4), ("8 pt", 8), ("12 pt", 12), ("24 pt", 24)])
		])
		editorDetails = appearanceGroup([
			SettingsForm.checkbox("Insert spaces instead of tabs", key: \.useSpacesForTabs),
			SettingsForm.choice("Tab width:", key: \.tabSize, values: [("2", 2), ("4", 4), ("8", 8)]),
			SettingsForm.checkbox("Keep indentation on new lines", key: \.keepIndentationOnNewLines),
			SettingsForm.choice("Information bar:", key: \.infoBarMode, values: [("Hidden", 0), ("Floating", 1), ("Status bar", 2)]),
			SettingsForm.checkbox("Check spelling and correct automatically", key: \.spellingCheckerOn),
			SettingsForm.checkbox("Use smart quotes and dashes", key: \.smartSubstitutionsOn),
			SettingsForm.checkbox("Include whitespace in character counts", key: \.countWhitespacesInTotalCharacters),
			SettingsForm.checkbox("Wrap lines to fit the editor", key: \.wrapsLines),
			SettingsForm.checkbox("Show line numbers", key: \.autoshowLineNumbers),
			SettingsForm.checkbox("Show invisible characters", key: \.showsInvisibles),
			SettingsForm.checkbox("Highlight current line", key: \.highlightsCurrentLine),
			SettingsForm.choice("Horizontal margins:", key: \.editorMargin,
				values: [("Default", 0), ("8 pt", 8), ("16 pt", 16), ("24 pt", 24), ("40 pt", 40), ("80 pt", 80)]),
			SettingsForm.choice("Page guide:", key: \.pageGuideColumn,
				values: [("Off", 0), ("80 columns", 80), ("100 columns", 100), ("120 columns", 120)])
		])
		detailStack = SettingsForm.stack([themeDetails, fontDetails, editorDetails], spacing: 0)
		let content = SettingsForm.stack([
			heading,
			appearanceGroup([appearanceRow("Appearance", appearance)]),
			appearanceRow("Preview language", previewLanguagePopup),
			previewBox,
			tabRow,
			detailStack
		], spacing: 20)
		let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 620, height: 560))
		scroll.hasVerticalScroller = true
		scroll.drawsBackground = false
		let document = AppearanceDocumentView()
		document.translatesAutoresizingMaskIntoConstraints = false
		content.translatesAutoresizingMaskIntoConstraints = false
		scroll.documentView = document
		document.addSubview(content)
		NSLayoutConstraint.activate([
			document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
			content.leadingAnchor.constraint(equalTo: document.leadingAnchor, constant: 24),
			content.trailingAnchor.constraint(equalTo: document.trailingAnchor, constant: -24),
			content.topAnchor.constraint(equalTo: document.topAnchor, constant: 24),
			content.bottomAnchor.constraint(equalTo: document.bottomAnchor, constant: -24)
		])
		for child in content.arrangedSubviews {
			child.widthAnchor.constraint(equalTo: content.widthAnchor).isActive = true
		}
		for child in [themeDetails, fontDetails, editorDetails].compactMap({ $0 }) {
			child.widthAnchor.constraint(equalTo: detailStack.widthAnchor).isActive = true
		}
		if let themeStack = themeDetails as? NSStackView {
			for child in themeStack.arrangedSubviews {
				child.widthAnchor.constraint(equalTo: themeStack.widthAnchor).isActive = true
			}
		}
		view = scroll
		changeAppearanceTab(appearanceTabs)
		changePreviewLanguage(previewLanguagePopup)
		updateAppearanceMode()
		updateFontPreview()
	}

	private func appearanceRow(_ title: String, _ control: NSView) -> NSView
	{
		control.removeFromSuperview()
		let label = NSTextField(labelWithString: title)
		label.setContentCompressionResistancePriority(.required, for: .horizontal)
		let row = NSStackView(views: [label, NSView(), control])
		row.spacing = 16
		row.alignment = .centerY
		row.heightAnchor.constraint(greaterThanOrEqualToConstant: 22).isActive = true
		return row
	}

	private func colorRow(_ title: String, _ well: NSColorWell) -> NSView
	{
		NSLayoutConstraint.deactivate(well.constraints.filter { $0.secondItem == nil && [.width, .height].contains($0.firstAttribute) })
		well.widthAnchor.constraint(equalToConstant: 52).isActive = true
		well.heightAnchor.constraint(equalToConstant: 24).isActive = true
		well.setAccessibilityLabel(title)
		return appearanceRow(title, well)
	}

	private func appearanceGroup(_ rows: [NSView]) -> NSView
	{
		SettingsForm.group(rows)
	}

	@objc private func changeAppearanceTab(_ sender: NSSegmentedControl)
	{
		themeDetails.isHidden = sender.selectedSegment != 0
		fontDetails.isHidden = sender.selectedSegment != 1
		editorDetails.isHidden = sender.selectedSegment != 2
	}

	@objc private func changeAppearanceMode(_ sender: NSSegmentedControl)
	{
		let pref = Preferences.instance
		if sender.selectedSegment == 0 {
			pref.followsSystemAppearance = true
		} else {
			pref.followsSystemAppearance = false
			pref.editorThemeName = sender.selectedSegment == 1 ? pref.lightThemeName : pref.darkThemeName
		}
		updateAppearanceMode()
	}

	private func updateAppearanceMode()
	{
		guard appearanceMode != nil else { return }
		let pref = Preferences.instance
		let light = (pref.editorTheme.editorBackground.usingColorSpace(.sRGB)?.brightnessComponent ?? 0) > 0.6
		appearanceMode.selectedSegment = pref.followsSystemAppearance ? 0 : (light ? 1 : 2)
		themeSummary.stringValue = pref.editorTheme.name
	}

	@available(macOS 13.0, *)
	private func installGroupedForm()
	{
		guard let preview = previewScrollView else { return }
		let actions = AppearanceSettingsActions(
			selectTheme: { [weak self] name in
				guard let theme = ConcreteEditorTheme.getWithPreferenceName(name) else { return }
				self?.setNewPreferenceEditorTheme(theme: theme)
			},
			editorColor: { [weak self] index, color in self?.setEditorColor(color, at: index) },
			syntaxColor: { [weak self] index, color in self?.setSyntaxColor(color, at: index) },
			importTheme: { [weak self] in
				guard let self = self else { return }
				self.didClickImportTheme(self)
			},
			exportTheme: { [weak self] in
				guard let self = self else { return }
				self.didClickShareTheme(self)
			},
			renameTheme: { [weak self] name in
				guard let self = self, let theme = Preferences.instance.editorTheme as? UserEditorTheme else { return }
				guard theme.renameTheme(newName: name) else {
					self.showErrorAlert(errorMessage: "Could not rename theme.")
					return
				}
				self.setNewPreferenceEditorTheme(theme: theme)
				self.updateThemesMenu()
			},
			deleteTheme: { [weak self] in
				guard let self = self else { return }
				self.didClickDeleteTheme(self.deleteThemeButton)
			},
			chooseFont: { [weak self] in
				guard let self = self else { return }
				self.didClickChooseFont(self)
			})
		let installed = ConcreteEditorTheme.installedThemes()
		let themes = (installed.native + installed.user).compactMap { theme in
			theme.preferenceName.map { ThemeOption(id: $0, title: theme.name) }
		}
		let hosting = NSHostingController(rootView: AppearanceSettingsView(preview: preview, actions: actions, themes: themes))
		hosting.sizingOptions = []
		addChild(hosting)
		view = hosting.view
	}

	private func makeSyntaxColorRows() -> [NSView]
	{
		let names = ["Keywords", "Strings", "Comments", "Numbers", "Functions", "Types"]
		let colors = Preferences.instance.editorTheme.syntaxPalette.serialized
		return names.enumerated().map { index, title in
			let well = NSColorWell(frame: NSRect(x: 0, y: 0, width: 48, height: 24))
			well.color = NSColor(rgb: colors[index])
			well.tag = index
			well.target = self
			well.action = #selector(changeSyntaxColor(_:))
			well.setAccessibilityLabel(title)
			syntaxColorWells.append(well)
			return colorRow(title, well)
		}
	}

	@objc private func changeSyntaxColor(_ sender: NSColorWell)
	{
		setSyntaxColor(sender.color, at: sender.tag)
	}

	private func setSyntaxColor(_ color: NSColor, at index: Int)
	{
		let original = Preferences.instance.editorTheme
		let custom: UserEditorTheme
		if let existing = original as? UserEditorTheme, existing.isCustomization {
			custom = existing
		} else {
			custom = UserEditorTheme(customizingTheme: original)
		}
		var colors = custom.syntaxPalette.serialized
		guard colors.indices.contains(index), let rgb = color.usingColorSpace(.sRGB) else { return }
		colors[index] = UInt((rgb.redComponent * 255).rounded()) << 16
			| UInt((rgb.greenComponent * 255).rounded()) << 8
			| UInt((rgb.blueComponent * 255).rounded())
		custom.customSyntaxPalette = SyntaxPalette(colors)
		custom.writeToFile(immediatelly: true)
		if custom !== original { setNewPreferenceEditorTheme(theme: custom) }
		updateFontPreviewColors()
		updateThemesMenu()
	}

	@objc private func changePreviewLanguage(_ sender: NSPopUpButton)
	{
		guard let name = sender.titleOfSelectedItem, let language = EditorLanguage(rawValue: name) else { return }
		editorPreviewTextView.syntaxLanguage = language
		editorPreviewTextView.string = language.sample
		editorPreviewTextView.configureSyntax(theme: Preferences.instance.editorTheme)
	}

	private func updateAutomaticThemeMenus()
	{
		let installed = ConcreteEditorTheme.installedThemes()
		let themes: [EditorTheme] = installed.native.map { $0 as EditorTheme } + installed.user.map { $0 as EditorTheme }
		for (popup, name) in [(lightThemePopup, Preferences.instance.lightThemeName), (darkThemePopup, Preferences.instance.darkThemeName)] {
			popup.removeAllItems()
			for theme in themes {
				popup.addItem(withTitle: theme.name)
				popup.lastItem?.representedObject = theme.preferenceName
				if theme.preferenceName == name { popup.select(popup.lastItem) }
			}
		}
	}

	@objc private func changeAutomaticTheme(_ sender: NSPopUpButton)
	{
		guard let name = sender.selectedItem?.representedObject as? String else { return }
		if sender === lightThemePopup { Preferences.instance.lightThemeName = name }
		else { Preferences.instance.darkThemeName = name }
	}

	@IBOutlet var renameThemePopover: NSPopover!
	@IBOutlet var renameThemeTextField: NSTextField!

	@IBOutlet var editorThemePopUpButton: NSPopUpButton!
	@IBOutlet var renameThemeButton: NSButton!
	@IBOutlet var deleteThemeButton: NSButton!
	@IBOutlet var shareThemeButton: NSButton!
	@IBOutlet var editorPreviewTextView: EditorView!

	@IBOutlet var editorTextColorWell: NSColorWell!
	@IBOutlet var editorBackgroundColorWell: NSColorWell!
	@IBOutlet var lineNumbersTextColorWell: NSColorWell!
	@IBOutlet var lineNumbersBackgroundColorWell: NSColorWell!

    override func viewDidLoad()
	{
        super.viewDidLoad()
        // Do view setup here.
		
		editorPreviewTextView.invisiblesLayoutManager?.editorLayoutManagerDataSource = self
		
		createObservers()
		updateFontPreview()
		updateFontPreviewColors()
		updateThemeColors()

		NSColorPanel.shared.showsAlpha = false
		installAppearanceSettings()
		if #available(macOS 13.0, *) { installGroupedForm() }
    }

	deinit
	{
		removeObservers()
	}

	override func viewWillAppear()
	{
		super.viewWillAppear()

		updateThemesMenu()
		
		editorPreviewTextView.lineNumbersVisible = true
		editorPreviewTextView.showsInvisibleCharacters = false
	}

	private func createObservers()
	{
		let pref = Preferences.instance

		pref.addObserver(self, forKeyPath: "editorFont", options: .new, context: nil)
		pref.addObserver(self, forKeyPath: "editorThemeName", options: .new, context: nil)
	}

	private func removeObservers()
	{
		let pref = Preferences.instance

		pref.removeObserver(self, forKeyPath: "editorFont")
		pref.removeObserver(self, forKeyPath: "editorThemeName")
	}

	override func observeValue(forKeyPath keyPath: String?,
	                           of object: Any?,
	                           change: [NSKeyValueChangeKey : Any]?,
	                           context: UnsafeMutableRawPointer?)
	{
		if object is Preferences
		{
			switch keyPath
			{
			case .some("editorFont"):
				updateFontPreview()

			case .some("editorThemeName"):
				updateFontPreviewColors()
				updateThemeColors()
				updateThemesMenu()

			default:
				break
			}
		}
	}

	// Editor Font

	@IBAction func didClickChooseFont(_ sender: Any)
	{
		if let window = preferencesWindow
		{
			let fontPanel = NSFontPanel.shared
			fontPanel.setPanelFont(Preferences.instance.editorFont, isMultiple: false)

			fontPanel.makeKeyAndOrderFront(sender)

			window.makeFirstResponder(self)
		}
	}

	override var acceptsFirstResponder: Bool
	{
		return true
	}

	func changeFont(_ sender: Any?)
	{
		if let fontManager = sender as? NSFontManager
		{
			let pref = Preferences.instance
			pref.editorFont = fontManager.convert(pref.editorFont)
		}
	}

	private func updateFontPreview()
	{
		let pref = Preferences.instance
		let editorFont = pref.editorFont

		editorPreviewTextView.font = editorFont
		fontSummary.stringValue = "\(editorFont.displayName ?? editorFont.fontName), \(Int(editorFont.pointSize)) pt"
	}

	private func updateFontPreviewColors()
	{
		let theme = Preferences.instance.editorTheme

		editorPreviewTextView.textColor = theme.editorForeground
		editorPreviewTextView.backgroundColor = theme.editorBackground
		editorPreviewTextView.lineNumbersView?.textColor = theme.lineNumbersForeground
		editorPreviewTextView.lineNumbersView?.backgroundColor = theme.lineNumbersBackground
		editorPreviewTextView.configureSyntax(theme: theme)
		editorPreviewTextView.needsDisplay = true
		previewScrollView?.backgroundColor = theme.editorBackground
	}

	// Editor Theme

	private func updateThemeColors()
	{
		let theme = Preferences.instance.editorTheme

		editorTextColorWell.color = theme.editorForeground
		editorBackgroundColorWell.color = theme.editorBackground
		lineNumbersTextColorWell.color = theme.lineNumbersForeground
		lineNumbersBackgroundColorWell.color = theme.lineNumbersBackground
		let syntaxColors = theme.syntaxPalette.serialized
		for (index, well) in syntaxColorWells.enumerated() { well.color = NSColor(rgb: syntaxColors[index]) }
	}

	private func updateThemesMenu()
	{
		updateAutomaticThemeMenus()
		updateAppearanceMode()
		let menu = NSMenu()

		let themes = ConcreteEditorTheme.installedThemes()
		var selectedItem: NSMenuItem? = nil

		for theme in themes.native
		{
			menu.addItem(NSMenuItem.itemForEditorTheme(theme,
													   &selectedItem,
													   target: self,
													   #selector(ThemePreferencesController.didChangeEditorTheme(_:))))
		}


		if themes.user.count > 0
		{
			menu.addItem(NSMenuItem.separator())

			for theme in themes.user
			{
				menu.addItem(NSMenuItem.itemForEditorTheme(theme,
														   &selectedItem,
														   target: self,
														   #selector(ThemePreferencesController.didChangeEditorTheme(_:))))
			}
		}

		if selectedItem == nil
		{
			let theme = Preferences.instance.editorTheme

			if let userTheme = theme as? UserEditorTheme
			{
				menu.addItem(NSMenuItem.itemForEditorTheme(userTheme,
														   &selectedItem,
														   target: self,
														   #selector(ThemePreferencesController.didChangeEditorTheme(_:))))
				userTheme.writeToFile(immediatelly: true)
			}
			else
			{
				selectedItem = menu.items.first
			}
		}

		editorThemePopUpButton.menu = menu
		editorThemePopUpButton.select(selectedItem)

		let hideThemeButtons = !(selectedItem?.representedObject is UserEditorTheme)
		renameThemeButton.isHidden = hideThemeButtons
		deleteThemeButton.isHidden = hideThemeButtons
		shareThemeButton.isHidden = hideThemeButtons
		themeActionsRow?.isHidden = hideThemeButtons

		updateThemeColors()
	}

	private func updateThemesMenuItemsState()
	{
		if let menuItems = editorThemePopUpButton.menu?.items
		{
			let themeName = Preferences.instance.editorThemeName

			for menuItem in menuItems
			{
				menuItem.state = (menuItem.representedObject as? EditorTheme)?.preferenceName == themeName ? .on : .off
			}
		}
	}

	private func setRenameThemeTextFieldState(error: String?)
	{
		if let errorMessage = error
		{
			renameThemeTextField.backgroundColor = #colorLiteral(red: 1, green: 0.9478865266, blue: 0.9467069507, alpha: 1)
			renameThemeTextField.textColor = #colorLiteral(red: 1, green: 0.236114502, blue: 0.1714083254, alpha: 1)

			showErrorAlert(errorMessage: "Error renaming theme: \(errorMessage)")
			{
				() in
				self.renameThemePopover.close()
			}
		}
		else
		{
			renameThemeTextField.backgroundColor = NSColor.white
			renameThemeTextField.textColor = NSColor.black
		}
	}

	private func showErrorAlert(errorMessage: String, callback: (() -> Void)? = nil)
	{
		let alert = NSAlert()
		alert.messageText = "Error"
		alert.informativeText = errorMessage
		alert.addButton(withTitle: "OK")

		alert.runModal()

		callback?()
	}

	private func setNewPreferenceEditorTheme(theme: EditorTheme)
	{
		let pref = Preferences.instance

		(pref.editorTheme as? ConcreteEditorTheme)?.willDeallocate = true
		pref.editorTheme = theme
		pref.editorThemeName =? theme.preferenceName
	}

	@objc func didChangeEditorTheme(_ sender: NSMenuItem)
	{
		if let theme = sender.representedObject as? EditorTheme
		{
			setNewPreferenceEditorTheme(theme: theme)
		}

		let hideThemeButtons = !(sender.representedObject is UserEditorTheme)
		renameThemeButton.isHidden = hideThemeButtons
		deleteThemeButton.isHidden = hideThemeButtons
		shareThemeButton.isHidden = hideThemeButtons

		updateThemeColors()
		updateFontPreviewColors()
		updateThemesMenuItemsState()
	}

	@IBAction func didClickRenameTheme(_ sender: NSButton)
	{
		let theme = Preferences.instance.editorTheme

		if theme is UserEditorTheme
		{
			renameThemeTextField.stringValue = theme.name
			renameThemeTextField.selectText(sender)

			renameThemePopover.show(relativeTo: editorThemePopUpButton.bounds, of: editorThemePopUpButton, preferredEdge: .maxX)
		}
	}

	@IBAction func didClickDeleteTheme(_ sender: NSButton)
	{
		let theme = Preferences.instance.editorTheme

		if let userTheme = theme as? UserEditorTheme
		{
			if userTheme.deleteTheme()
			{
				setNewPreferenceEditorTheme(theme: LightEditorTheme())
				updateThemesMenu()
				updateFontPreviewColors()
			}
			else
			{
				showErrorAlert(errorMessage: "Error renaming theme: Could not delete theme file!")
			}
		}
	}

	@IBAction func didClickCommitNewThemeName(_ sender: Any)
	{
		if let theme = Preferences.instance.editorTheme as? UserEditorTheme
		{
			let newName = renameThemeTextField.stringValue

			if newName == ""
			{
				setRenameThemeTextFieldState(error: "Theme name can't be empty!")
			}
			else
			{
				if newName != theme.name
				{
					if !theme.renameTheme(newName: newName)
					{
						setRenameThemeTextFieldState(error: "Could not rename theme file...")
					}
					else
					{
						setRenameThemeTextFieldState(error: nil)
						setNewPreferenceEditorTheme(theme: theme)
						updateThemesMenu()
					}
				}
				else
				{
					setRenameThemeTextFieldState(error: nil)
				}

				renameThemePopover.close()
			}
		}
	}

	@IBAction func didClickImportTheme(_ sender: Any)
	{
		if let window = self.preferencesWindow
		{
			let panel = NSOpenPanel()
			panel.canChooseFiles = true
			panel.canChooseDirectories = false
			panel.prompt = "Import Theme"
			panel.message = "Choose a location from where to import the theme file:"
			panel.allowedFileTypes = ["plist"]
			panel.directoryURL = URL(fileURLWithPath: "~/Desktop")

			panel.beginSheetModal(for: window)
			{
				(result) in

				if result == .OK, let fileUrl = panel.url
				{
					if let theme = UserEditorTheme(fromFile: fileUrl)
					{
						theme.writeToFile(immediatelly: true)

						self.setNewPreferenceEditorTheme(theme: theme)
						self.updateThemesMenu()
					}
				}
			}
		}
	}

	@IBAction func didClickShareTheme(_ sender: Any)
	{
		if let window = self.preferencesWindow, let theme = Preferences.instance.editorTheme as? UserEditorTheme
		{
			let panel = NSSavePanel()
			panel.prompt = "Export Theme"
			panel.message = "Choose a location where to export the theme file:"
			panel.directoryURL = URL(fileURLWithPath: "~/Desktop")
			panel.nameFieldStringValue = "\(theme.name).plist"

			panel.beginSheetModal(for: window)
			{
				(result) in

				if result == .OK, let targetUrl = panel.url
				{
					theme.exportThemeTo(url: targetUrl)
				}
			}
		}
	}

	@IBAction func didChangeColor(_ sender: NSColorWell)
	{
		setEditorColor(sender.color, at: sender.tag)
	}

	private func setEditorColor(_ color: NSColor, at index: Int)
	{
		var theme = Preferences.instance.editorTheme
		var isNewTheme = false

		if theme is NativeEditorTheme || (theme is UserEditorTheme && !(theme as! UserEditorTheme).isCustomization)
		{
			theme = UserEditorTheme(customizingTheme: theme)

			isNewTheme = true
		}

		let userTheme = theme as! UserEditorTheme

		switch index
		{
		case 1: // Editor text color
			userTheme.editorForeground = color

		case 2: // Editor background color
			userTheme.editorBackground = color

		case 3: // Line counter text color
			userTheme.lineNumbersForeground = color

		case 4: // Line counter background color
			userTheme.lineNumbersBackground = color

		default:
			break
		}

		updateFontPreviewColors()

		if isNewTheme
		{
			(theme as? UserEditorTheme)?.writeToFile(immediatelly: true)
			setNewPreferenceEditorTheme(theme: theme)
			updateThemesMenu()
		}
	}

	@IBAction func didClickShowHelp(_ sender: Any)
	{
		NSHelpManager.shared.openHelpAnchor(AppDelegate.HelpAnchor.preferencesThemes, inBook: AppDelegate.helpBookName)
	}
}

extension ThemePreferencesController: EditorLayoutManagerDataSource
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

extension ThemePreferencesController: PreferencesController, CCNPreferencesWindowControllerProtocol
{
	public func preferenceIdentifier() -> String! { "theme" }
	func preferenceTitle() -> String! { "Appearance" }
	func preferenceIcon() -> NSImage! { NSImage(named: NSImage.colorPanelName) }
	static func make(preferencesWindow window: NSWindow) -> PreferencesController?
	{
		let controller = ThemePreferencesController(nibName: "ThemePreferencesController", bundle: Bundle.main)
		controller.preferencesWindow = window
		return controller
	}
}

private final class AppearanceDocumentView: NSView
{
	override var isFlipped: Bool { true }
}
