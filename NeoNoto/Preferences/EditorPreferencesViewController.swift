//
//  EditorPreferencesViewController.swift
//  Noto
//
//  Created by Bruno Philipe on 28/02/2017.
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

class EditorPreferencesViewController: NSViewController
{
	fileprivate var preferencesWindow: NSWindow? = nil
	
	@IBOutlet var chooseFontButton: NSButton!
	@IBOutlet var fontNameLabel: NSTextField!
	@IBOutlet var infoBarModeSegmentedControl: NSSegmentedControl!
	
	@objc var smartSubstitutionsOn: NSNumber
	{
		get { return NSNumber(booleanLiteral: Preferences.instance.smartSubstitutionsOn) }
		set { Preferences.instance.smartSubstitutionsOn = newValue.boolValue }
	}
	
	@objc var spellingCheckerOn: NSNumber
	{
		get { return NSNumber(booleanLiteral: Preferences.instance.spellingCheckerOn) }
		set { Preferences.instance.spellingCheckerOn = newValue.boolValue }
	}

	@objc var useSpacesForTabs: NSNumber
	{
		get { return NSNumber(booleanLiteral: Preferences.instance.useSpacesForTabs) }
		set { Preferences.instance.useSpacesForTabs = newValue.boolValue }
	}

	@objc var tabSize: NSNumber
	{
		get { return NSNumber(value: Preferences.instance.tabSize) }
		set { Preferences.instance.tabSize = newValue.uintValue }
	}

	@objc var infoBarMode: NSNumber
	{
		get { return  NSNumber(value: Preferences.instance.infoBarMode.rawValue) }
		set { Preferences.instance.infoBarMode = Preferences.InfoBarMode(rawValue: newValue.intValue) ?? .hud }
	}

	@objc var countsWhitespaces: NSNumber
	{
		get { return NSNumber(booleanLiteral: Preferences.instance.countWhitespacesInTotalCharacters) }
		set { Preferences.instance.countWhitespacesInTotalCharacters = newValue.boolValue }
	}

	@objc var keepIndentation: NSNumber
	{
		get { return NSNumber(booleanLiteral: Preferences.instance.keepIndentationOnNewLines) }
		set { Preferences.instance.keepIndentationOnNewLines = newValue.boolValue }
	}
	
	override func loadView()
	{
		fontNameLabel = NSTextField(labelWithString: "")
		chooseFontButton = NSButton(title: "Choose Font…", target: self, action: #selector(didClickChooseFont(_:)))
		chooseFontButton.bezelStyle = .rounded
		if #available(macOS 13.0, *) {
			let hosting = NSHostingController(rootView: EditorSettingsView(chooseFont: { [weak self] in
				guard let self = self else { return }
				self.didClickChooseFont(self)
			}))
			hosting.sizingOptions = []
			addChild(hosting)
			view = hosting.view
			return
		}
		let fontControls = NSStackView(views: [fontNameLabel, chooseFontButton])
		fontControls.spacing = 12
		let fontRow = SettingsForm.row("Editor font", fontControls)
		view = SettingsForm.page([
			SettingsForm.section("Text", [fontRow,
				SettingsForm.checkbox("Wrap lines to fit the editor", key: \.wrapsLines),
				SettingsForm.choice("Line spacing:", key: \.editorLineSpacing, values: [("Default", 0), ("4 pt", 4), ("8 pt", 8), ("12 pt", 12), ("24 pt", 24)]),
				SettingsForm.choice("Horizontal margins:", key: \.editorMargin, values: [("Default", 0), ("8 pt", 8), ("16 pt", 16), ("24 pt", 24), ("40 pt", 40), ("80 pt", 80)])]),
			SettingsForm.section("Indentation", [
				SettingsForm.checkbox("Insert spaces instead of tabs", key: \.useSpacesForTabs),
				SettingsForm.choice("Tab width:", key: \.tabSize, values: [("2", 2), ("4", 4), ("8", 8)]),
				SettingsForm.checkbox("Keep indentation on new lines", key: \.keepIndentationOnNewLines)]),
			SettingsForm.section("Display", [
				SettingsForm.checkbox("Show line numbers", key: \.autoshowLineNumbers),
				SettingsForm.checkbox("Show invisible characters", key: \.showsInvisibles),
				SettingsForm.checkbox("Highlight current line", key: \.highlightsCurrentLine),
				SettingsForm.choice("Page guide:", key: \.pageGuideColumn, values: [("Off", 0), ("80 columns", 80), ("100 columns", 100), ("120 columns", 120)]),
				SettingsForm.choice("Information bar:", key: \.infoBarMode, values: [("Hidden", 0), ("Floating", 1), ("Status bar", 2)])]),
			SettingsForm.section("Writing", [
				SettingsForm.checkbox("Check spelling and correct automatically", key: \.spellingCheckerOn),
				SettingsForm.checkbox("Use smart quotes and dashes", key: \.smartSubstitutionsOn),
				SettingsForm.checkbox("Include whitespace in character counts", key: \.countWhitespacesInTotalCharacters)])
		])
	}

	override func viewDidLoad()
	{
        super.viewDidLoad()
		
		createObservers()
		updateFontPreview()
    }
	
	deinit
	{
		removeObservers()
	}
	
	override func viewDidDisappear()
	{
		super.viewDidDisappear()
		
		NSFontPanel.shared.close()
	}
	
	private func createObservers()
	{
		let pref = Preferences.instance
		
		pref.addObserver(self, forKeyPath: "editorFont", options: .new, context: nil)
		pref.addObserver(self, forKeyPath: "infoBarMode", options: .new, context: nil)
	}
	
	private func removeObservers()
	{
		let pref = Preferences.instance
		
		pref.removeObserver(self, forKeyPath: "editorFont")
		pref.removeObserver(self, forKeyPath: "infoBarMode")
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

			case .some("infoBarMode"):
				infoBarModeSegmentedControl?.selectedSegment = infoBarMode.intValue

			default:
				break
			}
		}
	}

	@IBAction func didClickShowHelp(_ sender: Any)
	{
		NSHelpManager.shared.openHelpAnchor(AppDelegate.HelpAnchor.preferencesEditor, inBook: AppDelegate.helpBookName)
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
		
		fontNameLabel.stringValue = "\(editorFont.displayName ?? editorFont.fontName) \(Int(editorFont.pointSize))pt"
	}
}

extension EditorPreferencesViewController: PreferencesController, CCNPreferencesWindowControllerProtocol
{
	public func preferenceIdentifier() -> String!
	{
		return "editor"
	}
	
	func preferenceTitle() -> String!
	{
		return "Editor"
	}
	
	func preferenceIcon() -> NSImage!
	{
		return NSImage(named: NSImage.fontPanelName)
	}
	
	static func make(preferencesWindow window: NSWindow) -> PreferencesController?
	{
		let controller = EditorPreferencesViewController(nibName: nil, bundle: nil)
		controller.preferencesWindow = window
		return controller
	}
}
