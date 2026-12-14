//
//  Preferences.swift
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

@objc class Preferences: UserDefaults
{
	private static let PreferenceGeneralShowMenuBarIcon = "PreferenceGeneralShowMenuBarIcon"
	private static let PreferenceGeneralDoubleEscToLeaveFullScreen = "PreferenceGeneralDoubleEscToLeaveFullScreen"

	private static let PreferenceEditorFontName = "PreferenceEditorFontName"
	private static let PreferenceEditorFontSize = "PreferenceEditorFontSize"

	private static let PreferenceLineNumbersFontName = "PreferenceLineNumbersFontName"
	private static let PreferenceLineNumbersFontSize = "PreferenceLineNumbersFontSize"

	private static let PreferenceEditorThemeName = "PreferenceEditorThemeName"
	private static let PreferenceEditorInfoBarMode = "PreferenceEditorInfoBarMode"
	private static let PreferenceEditorShowLineNumbers = "PreferenceEditorShowLineNumbers"
	
	private static let PreferenceEditorSmartSubstitutions	= "PreferenceEditorSmartSubstitutions"
	private static let PreferenceEditorSpellingChecker		= "PreferenceEditorSpellingChecker"
	private static let PreferenceEditorUseSpacesForTabs		= "PreferenceEditorUseSpacesForTabs"
	private static let PreferenceEditorTabSize				= "PreferenceEditorTabSize"
	private static let PreferenceEditorCountsWhitespaces	= "PreferenceEditorCountsWhitespaces"
	private static let PreferenceEditorShowsInvisibles		= "PreferenceEditorShowsInvisibles"
	private static let PreferenceEditorKeepIndentOnNewLines	= "PreferenceEditorKeepIndentOnNewLines"

	private static let PreferencePrintWrapContents		= "PreferencePrintWrapContents"
	private static let PreferencePrintShowDate			= "PreferencePrintShowDate"
	private static let PreferencePrintShowFileName		= "PreferencePrintShowFileName"
	private static let PreferencePrintShowPageNumber	= "PreferencePrintShowPageNumber"
	private static let PreferencePrintHideLineNumbers	= "PreferencePrintHideLineNumbers"
	private static let PreferencePrintUseCustomTheme	= "PreferencePrintUseCustomTheme"
	private static let PreferencePrintThemeName			= "PreferencePrintThemeName"

	private static var sharedInstance: Preferences! = nil

	private static let expandedPreferenceKeys = [
		"showsEditorAtLogin", "restoresDrafts", "remembersWindowFrame", "wrapsLines", "editorLineSpacing", "editorMargin",
		"highlightsCurrentLine", "pageGuideColumn", "showsMinimap", "showsActionFeedback", "showsMarkdownToolbar", "followsSystemAppearance", "lightThemeName", "darkThemeName",
		"hudAlignment"
	]

	private static let allPreferences = [
		PreferenceGeneralShowMenuBarIcon, PreferenceGeneralDoubleEscToLeaveFullScreen, PreferenceEditorFontName, PreferenceEditorFontSize, PreferenceLineNumbersFontName,
		PreferenceLineNumbersFontSize, PreferenceEditorThemeName, PreferenceEditorInfoBarMode, PreferenceEditorShowLineNumbers,
		PreferenceEditorSmartSubstitutions, PreferenceEditorSpellingChecker, PreferenceEditorUseSpacesForTabs, PreferenceEditorTabSize,
		PreferenceEditorCountsWhitespaces, PreferenceEditorShowsInvisibles, PreferenceEditorKeepIndentOnNewLines,
		PreferencePrintWrapContents, PreferencePrintShowDate, PreferencePrintShowFileName, PreferencePrintShowPageNumber,
		PreferencePrintHideLineNumbers, PreferencePrintUseCustomTheme, PreferencePrintThemeName
	]

	private static let allDynamicProperties = [
		"editorFont", "lineNumbersFont", "editorThemeName", "smartSubstitutionsOn", "spellingCheckerOn", "useSpacesForTabs", "tabSize",
		"infoBarMode", "countWhitespacesInTotalCharacters", "showsInvisibles", "keepIndentationOnNewLines", "autoshowLineNumbers",
		"showsMenuBarIcon", "doubleEscToLeaveFullScreen", "printWrapContents", "printShowDate", "printShowFileName", "printShowPageNumber",
		"printHideLineNumbers", "printUseCustomTheme", "printThemeName"
	] + expandedPreferenceKeys

	@objc static var instance: Preferences
	{
		if sharedInstance == nil
		{
			sharedInstance = Preferences()
		}

		return sharedInstance
	}

	@objc enum InfoBarMode: Int
	{
		case none = 0
		case hud = 1
		case status = 2

		init(intValue: Int?)
		{
			self = InfoBarMode(rawValue: intValue ?? 1)!
		}
	}

	@objc func resetToDefault()
	{
		Preferences.allDynamicProperties.forEach({ willChangeValue(forKey: $0) })

		(_editorTheme as? ConcreteEditorTheme)?.willDeallocate = true
		_editorTheme = nil

		(Preferences.allPreferences + Preferences.expandedPreferenceKeys).forEach({ removeObject(forKey: $0) })

		Preferences.allDynamicProperties.forEach({ didChangeValue(forKey: $0) })
	}

	// Editor Settings

	let defaultFontSize: CGFloat = 14.0

	func increaseFontSize()
	{
		let font = self.editorFont

		if let largerFont = NSFont(descriptor: font.fontDescriptor, size: (font.pointSize + 1))
		{
			self.editorFont = largerFont
		}
	}

	func decreaseFontSize()
	{
		let font = self.editorFont

		if font.pointSize > 1, let smallerFont = NSFont(descriptor: font.fontDescriptor, size: (font.pointSize - 1))
		{
			self.editorFont = smallerFont
		}
	}

	func resetFontSize()
	{
		let font = self.editorFont

		if let defaultSizeFont = NSFont(descriptor: font.fontDescriptor, size: defaultFontSize)
		{
			self.editorFont = defaultSizeFont
		}
	}

	@objc dynamic var editorFont: NSFont
	{
		get
		{
			let fontSize = double(forKey: Preferences.PreferenceEditorFontSize)

			if	let fontName = string(forKey: Preferences.PreferenceEditorFontName), fontSize > 0,
				let font = NSFont(name: fontName, size: CGFloat(fontSize))
			{
				return font
			}
			else
			{
				let fontNames = [
					"SF Mono",
					"Menlo",
					"Monaco",
					"Courier",
					"Andale Mono"
				]

				for fontName in fontNames
				{
					if let font = NSFont(name: fontName, size: defaultFontSize)
					{
						return font
					}
				}

				// NO FONTS FOUND??
				NSLog("error: could not find any default fonts!")
				return NSFont.monospacedDigitSystemFont(ofSize: defaultFontSize, weight: .light)
			}
		}

		set
		{
			set(newValue.pointSize, forKey: Preferences.PreferenceEditorFontSize)
			set(newValue.fontName, forKey: Preferences.PreferenceEditorFontName)
		}
	}

	var hasCustomLineNumbersFont: Bool
	{
		let fontSize = double(forKey: Preferences.PreferenceLineNumbersFontSize)

		if let fontName = string(forKey: Preferences.PreferenceLineNumbersFontName), fontSize > 0,
		   NSFont(name: fontName, size: CGFloat(fontSize)) != nil
		{
			return true
		}

		return false
	}

	@objc dynamic var lineNumbersFont: NSFont
	{
		get
		{
			let fontSize = double(forKey: Preferences.PreferenceLineNumbersFontSize)

			if	let fontName = string(forKey: Preferences.PreferenceLineNumbersFontName), fontSize > 0,
				let font = NSFont(name: fontName, size: CGFloat(fontSize))
			{
				return font
			}
			else
			{
				let editorPointSize = editorFont.pointSize
				let scaledSize = min(editorPointSize, max(9.0, min(13.0, round(editorPointSize * 0.8))))
				return NSFont.monospacedDigitSystemFont(ofSize: scaledSize, weight: .regular)
			}
		}

		set
		{
			set(newValue.pointSize, forKey: Preferences.PreferenceLineNumbersFontSize)
			set(newValue.fontName, forKey: Preferences.PreferenceLineNumbersFontName)
		}
	}

	@objc dynamic var editorThemeName: String
	{
		get
		{
			if followsSystemAppearance { return systemIsDark ? darkThemeName : lightThemeName }
			if let themeName = string(forKey: Preferences.PreferenceEditorThemeName)
			{
				return themeName
			}
			else
			{
				return LightEditorTheme().preferenceName!
			}
		}

		set
		{
			if followsSystemAppearance {
				set(newValue, forKey: systemIsDark ? "darkThemeName" : "lightThemeName")
			}
			set(newValue, forKey: Preferences.PreferenceEditorThemeName)
			synchronize()
		}
	}

	private var _editorTheme: EditorTheme? = nil
	var editorTheme: EditorTheme
	{
		get
		{
			if let theme = _editorTheme
			{
				return theme
			}
			else
			{
				_editorTheme = ConcreteEditorTheme.getWithPreferenceName(self.editorThemeName) ?? LightEditorTheme()
				return _editorTheme!
			}
		}

		set
		{
			_editorTheme = newValue
		}
	}
	
	@objc dynamic var smartSubstitutionsOn: Bool
	{
		get { return bool(forKey: Preferences.PreferenceEditorSmartSubstitutions) }
		set { set(newValue, forKey: Preferences.PreferenceEditorSmartSubstitutions) }
	}
	
	@objc dynamic var spellingCheckerOn: Bool
	{
		get { return bool(forKey: Preferences.PreferenceEditorSpellingChecker) }
		set { set(newValue, forKey: Preferences.PreferenceEditorSpellingChecker) }
	}
	
	@objc dynamic var useSpacesForTabs: Bool
	{
		get { return bool(forKey: Preferences.PreferenceEditorUseSpacesForTabs) }
		set { set(newValue, forKey: Preferences.PreferenceEditorUseSpacesForTabs) }
	}
	
	@objc dynamic var tabSize: UInt
	{
		get { return (value(forKey: Preferences.PreferenceEditorTabSize) as? UInt) ?? 4 }
		set { set(newValue, forKey: Preferences.PreferenceEditorTabSize) }
	}

	@objc dynamic var infoBarMode: InfoBarMode
	{
		get { return InfoBarMode(intValue: value(forKey: Preferences.PreferenceEditorInfoBarMode) as? Int) }
		set { set(newValue.rawValue, forKey: Preferences.PreferenceEditorInfoBarMode) }
	}

	/// 0 = Bottom Center (default), 1 = Bottom Right
	@objc dynamic var hudAlignment: Int
	{
		get { return integer(forKey: "hudAlignment") == 1 ? 1 : 0 }
		set { set(newValue == 1 ? 1 : 0, forKey: "hudAlignment") }
	}

	@objc dynamic var countWhitespacesInTotalCharacters: Bool
	{
		get { return bool(forKey: Preferences.PreferenceEditorCountsWhitespaces) }
		set { set(newValue, forKey: Preferences.PreferenceEditorCountsWhitespaces) }
	}

	@objc dynamic var showsInvisibles: Bool
	{
		get { return bool(forKey: Preferences.PreferenceEditorShowsInvisibles) }
		set { set(newValue, forKey: Preferences.PreferenceEditorShowsInvisibles) }
	}

	@objc dynamic var keepIndentationOnNewLines: Bool
	{
		get { return bool(forKey: Preferences.PreferenceEditorKeepIndentOnNewLines) }
		set { set(newValue, forKey: Preferences.PreferenceEditorKeepIndentOnNewLines) }
	}

	@objc dynamic var autoshowLineNumbers: Bool
	{
		get { return bool(forKey: Preferences.PreferenceEditorShowLineNumbers) }
		set { set(newValue, forKey: Preferences.PreferenceEditorShowLineNumbers) }
	}

	@objc dynamic var showsEditorAtLogin: Bool
	{
		get { object(forKey: "showsEditorAtLogin") as? Bool ?? true }
		set { set(newValue, forKey: "showsEditorAtLogin") }
	}

	@objc dynamic var restoresDrafts: Bool
	{
		get { object(forKey: "restoresDrafts") as? Bool ?? true }
		set { set(newValue, forKey: "restoresDrafts") }
	}

	@objc dynamic var remembersWindowFrame: Bool
	{
		get { object(forKey: "remembersWindowFrame") as? Bool ?? true }
		set { set(newValue, forKey: "remembersWindowFrame") }
	}

	@objc dynamic var wrapsLines: Bool
	{
		get { object(forKey: "wrapsLines") as? Bool ?? true }
		set { set(newValue, forKey: "wrapsLines") }
	}

	@objc dynamic var editorLineSpacing: Int
	{
		get { min(24, max(0, integer(forKey: "editorLineSpacing"))) }
		set { set(min(24, max(0, newValue)), forKey: "editorLineSpacing") }
	}

	@objc dynamic var editorMargin: Int
	{
		get { min(80, max(0, object(forKey: "editorMargin") as? Int ?? 0)) }
		set { set(min(80, max(0, newValue)), forKey: "editorMargin") }
	}

	@objc dynamic var highlightsCurrentLine: Bool
	{
		get { bool(forKey: "highlightsCurrentLine") }
		set { set(newValue, forKey: "highlightsCurrentLine") }
	}

	@objc dynamic var pageGuideColumn: Int
	{
		get { min(240, max(0, integer(forKey: "pageGuideColumn"))) }
		set { set(min(240, max(0, newValue)), forKey: "pageGuideColumn") }
	}

	@objc dynamic var showsMinimap: Bool
	{
		get { object(forKey: "showsMinimap") as? Bool ?? true }
		set { set(newValue, forKey: "showsMinimap") }
	}

	@objc dynamic var showsActionFeedback: Bool
	{
		get { object(forKey: "showsActionFeedback") as? Bool ?? true }
		set { set(newValue, forKey: "showsActionFeedback") }
	}

	@objc dynamic var showsMarkdownToolbar: Bool
	{
		get { object(forKey: "showsMarkdownToolbar") as? Bool ?? true }
		set { set(newValue, forKey: "showsMarkdownToolbar") }
	}

	@objc dynamic var followsSystemAppearance: Bool
	{
		get { bool(forKey: "followsSystemAppearance") }
		set { set(newValue, forKey: "followsSystemAppearance"); refreshAutomaticTheme() }
	}

	@objc dynamic var lightThemeName: String
	{
		get { string(forKey: "lightThemeName") ?? LightEditorTheme().preferenceName! }
		set { set(newValue, forKey: "lightThemeName"); refreshAutomaticTheme() }
	}

	@objc dynamic var darkThemeName: String
	{
		get { string(forKey: "darkThemeName") ?? DarkEditorTheme().preferenceName! }
		set { set(newValue, forKey: "darkThemeName"); refreshAutomaticTheme() }
	}

	private var systemIsDark: Bool
	{
		NSApp?.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
	}

	func refreshAutomaticTheme()
	{
		willChangeValue(forKey: "editorThemeName")
		(_editorTheme as? ConcreteEditorTheme)?.willDeallocate = true
		_editorTheme = nil
		didChangeValue(forKey: "editorThemeName")
	}

	// General Settings

	@objc dynamic var showsMenuBarIcon: Bool
	{
		get { return object(forKey: Preferences.PreferenceGeneralShowMenuBarIcon) as? Bool ?? true }
		set { set(newValue, forKey: Preferences.PreferenceGeneralShowMenuBarIcon) }
	}

	@objc dynamic var doubleEscToLeaveFullScreen: Bool
	{
		get { return bool(forKey: Preferences.PreferenceGeneralDoubleEscToLeaveFullScreen) }
		set { set(newValue, forKey: Preferences.PreferenceGeneralDoubleEscToLeaveFullScreen) }
	}

	// Printing Options

	@objc dynamic var printWrapContents: Bool
	{
		get { return !bool(forKey: Preferences.PreferencePrintWrapContents) }
		set { set(!newValue, forKey: Preferences.PreferencePrintWrapContents) }
	}

	@objc dynamic var printShowDate: Bool
	{
		get { return bool(forKey: Preferences.PreferencePrintShowDate) }
		set { set(newValue, forKey: Preferences.PreferencePrintShowDate) }
	}

	@objc dynamic var printShowFileName: Bool
	{
		get { return bool(forKey: Preferences.PreferencePrintShowFileName) }
		set { set(newValue, forKey: Preferences.PreferencePrintShowFileName) }
	}

	@objc dynamic var printShowPageNumber: Bool
	{
		get { return bool(forKey: Preferences.PreferencePrintShowPageNumber) }
		set { set(newValue, forKey: Preferences.PreferencePrintShowPageNumber) }
	}

	@objc dynamic var printHideLineNumbers: Bool
	{
		get { return bool(forKey: Preferences.PreferencePrintHideLineNumbers) }
		set { set(newValue, forKey: Preferences.PreferencePrintHideLineNumbers) }
	}

	@objc dynamic var printUseCustomTheme: Bool
	{
		get { return bool(forKey: Preferences.PreferencePrintUseCustomTheme) }
		set { set(newValue, forKey: Preferences.PreferencePrintUseCustomTheme) }
	}

	@objc dynamic var printThemeName: String
	{
		get
		{
			if let themeName = string(forKey: Preferences.PreferencePrintThemeName)
			{
				return themeName
			}
			else
			{
				return LightEditorTheme().preferenceName!
			}
		}

		set
		{
			set(newValue, forKey: Preferences.PreferencePrintThemeName)
			synchronize()
		}
	}
}
