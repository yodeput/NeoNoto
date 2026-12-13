//
//  AppDelegate.swift
//  Noto
//
//  Created by Bruno Philipe on 14/1/17.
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
import CCNPreferencesWindowController

#if SPARKLE
import Sparkle
#endif

let kNeoNotoErrorDomain = "com.neonoto.NeoNoto"

@NSApplicationMain
@MainActor
class AppDelegate: NSObject, NSApplicationDelegate
{
	private var statusBarController: StatusBarController?
	private var appearanceObservation: NSKeyValueObservation?
	private var finishedLaunching = false
	private var launchedAtLogin = false
	private var isLoginLaunch: Bool {
		launchedAtLogin = launchedAtLogin || Self.isLoginLaunch(event: NSAppleEventManager.shared().currentAppleEvent)
		return launchedAtLogin
	}

	static func isLoginLaunch(event: NSAppleEventDescriptor?) -> Bool
	{
		return event?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?
			.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
			|| event?.paramDescriptor(forKeyword: AEKeyword(keyAELaunchedAsLogInItem)) != nil
	}
	private var startsInMenuBar: Bool {
		isLoginLaunch && !Preferences.instance.showsEditorAtLogin
	}
	fileprivate lazy var preferencesController = SettingsWindowController()
	fileprivate lazy var helpWindowController = HelpWindowController(
		openShortcuts: { [weak self] in self?.showKeyboardShortcuts(nil) },
		openRepository: { [weak self] in self?.openGitHubRepository(nil) }
	)
	private(set) var workspaceWindowController: WorkspaceWindowController?
	fileprivate let aboutWindowController = TRexAboutWindowController(windowNibName: "PFAboutWindow")
	#if SPARKLE
	private let updaterController = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
	#endif

	@IBOutlet weak var disabledInfoBarMenuItem: NSMenuItem!
	@IBOutlet weak var hudInfoBarMenuItem: NSMenuItem!
	@IBOutlet weak var statusBarInfoBarMenuItem: NSMenuItem!

	static let helpBookName = Bundle.main.object(forInfoDictionaryKey: "CFBundleHelpBookName") as! String

	struct HelpAnchor
	{
		static let preferencesGeneral		= "general-prefs"
		static let preferencesEditor		= "editor-prefs"
		static let preferencesThemes		= "themes"
		static let preferencesInfoBar		= "infobar-prefs"
		static let customThemes				= "custom-themes"
		static let startDocument			= "start-a-document"
		static let saveDocument				= "save-a-document"
		static let openDocument				= "open-a-document"
		static let changeDocumentEncoding	= "change-document-encoding"
		static let hearDocumentAloud		= "hear-document-aloud"
		static let overview					= "overview"
	}

	// Cocoa Bindings

	@objc var keyDocumentCanReopen: NSNumber
	{
		return NSNumber(value: NSDocumentController.shared.currentDocument?.fileURL != nil)
	}

	@objc var hasUpdaterFeature: NSNumber
	{
		#if SPARKLE
		return true
		#else
		return false
		#endif
	}

	// App Delegate
	
	func applicationWillFinishLaunching(_ notification: Notification)
	{
		guard NSClassFromString("XCTestCase") == nil,
			ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
		do { try DocumentSession.shared.startRecovery(using: DraftStore.applicationStore()) }
		catch { NSApp.presentError(error) }
		if let sessionStore = try? SessionStateStore.applicationStore() {
			DocumentSession.shared.startSessionPersistence(using: sessionStore)
		}
	}

	func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply
	{
		let session = DocumentSession.shared
		if !session.isRecoveryEnabled && session.documents.contains(where: { $0.fileURL == nil || $0.isDocumentEdited }) {
			NSApp.presentError(NSError(domain: kNeoNotoErrorDomain, code: 2100,
				userInfo: [NSLocalizedDescriptionKey: "Local draft storage is unavailable. Save your documents before quitting."]))
			return .terminateCancel
		}
		do { try session.flushRecovery(); return .terminateNow }
		catch { NSApp.presentError(error); return .terminateCancel }
	}

	func applicationDidFinishLaunching(_ aNotification: Notification)
	{
		// Insert code here to initialize your application
		statusBarController = StatusBarController()
		makePreferencesController()
		makeAboutWindow()
		configureHelpMenu()

		updateInfoBarModeMenuItems()

		Preferences.instance.addObserver(self, forKeyPath: "infoBarMode", options: .new, context: nil)
		appearanceObservation = NSApp.observe(\.effectiveAppearance, options: [.new]) { _, _ in
			if Preferences.instance.followsSystemAppearance { Preferences.instance.refreshAutomaticTheme() }
		}
		if DocumentSession.shared.documents.isEmpty,
		   NSClassFromString("XCTestCase") == nil,
		   ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil,
		   let sessionStore = DocumentSession.shared.sessionStateStore {
			DocumentSession.shared.restoreSessionState(using: sessionStore)
		}
		if startsInMenuBar {
			statusBarController?.workspaceVisibilityChanged(isVisible: false)
			NSApp.setActivationPolicy(.accessory)
		} else if DocumentSession.shared.activeDocument == nil || !DocumentSession.shared.documents.isEmpty { showWorkspaceWindow() }
		finishedLaunching = true
	}

	func applicationWillTerminate(_ aNotification: Notification)
	{
		// Insert code here to tear down your application
		Preferences.instance.removeObserver(self, forKeyPath: "infoBarMode")
	}

	override func observeValue(forKeyPath keyPath: String?,
							   of object: Any?,
							   change: [NSKeyValueChangeKey: Any]?,
							   context: UnsafeMutableRawPointer?)
	{
		if object is Preferences && keyPath == "infoBarMode"
		{
			updateInfoBarModeMenuItems()
		}
	}

	func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool
	{
		if finishedLaunching || !startsInMenuBar { showWorkspaceWindow() }
		return false
	}

	func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

	func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
	{
		if !finishedLaunching && startsInMenuBar { return false }
		if !flag {
			showWorkspaceWindow()
			return false
		}
		return true
	}

	func workspaceDidClose()
	{
		statusBarController?.workspaceVisibilityChanged(isVisible: false)
		NSApp.setActivationPolicy(.accessory)
	}

	func workspaceWillOpen()
	{
		NSApp.setActivationPolicy(.regular)
		statusBarController?.workspaceVisibilityChanged(isVisible: true)
	}

	private func showWorkspaceWindow()
	{
		if workspaceWindowController == nil { workspaceWindowController = DocumentSession.shared.windowController }
		DocumentSession.shared.showWindow()
	}

	// Private Methods

	private func updateInfoBarModeMenuItems()
	{
		let mode = Preferences.instance.infoBarMode

		disabledInfoBarMenuItem.state	= (mode == .none ? .on : .off)
		hudInfoBarMenuItem.state		= (mode == .hud ? .on : .off)
		statusBarInfoBarMenuItem.state	= (mode == .status ? .on : .off)
	}

	private func makeAboutWindow()
	{
		let bundle = Bundle.main

		aboutWindowController.appURL = URL(string: "https://www.brunophilipe.com/software/noto")!
		aboutWindowController.appName = (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String) ?? "NeoNoto"

		if let creditsHtmlUrl = bundle.url(forResource: "acknowledgements", withExtension: "html"),
		   let creditsHtmlData: Data = try? Data(contentsOf: creditsHtmlUrl),
		   let creditsHtmlString = NSAttributedString(html: creditsHtmlData, options: [:], documentAttributes: nil)
		{
			aboutWindowController.appCredits = creditsHtmlString
		}

		let font: NSFont = NSFont(name: "HelveticaNeue", size: 11) ?? NSFont.systemFont(ofSize: 11)
		let color: NSColor = NSColor.tertiaryLabelColor
		let copyright = (bundle.object(forInfoDictionaryKey: "NSHumanReadableCopyright") as? String) ?? "Copyright © 2017 Bruno Philipe. All rights reserved."
		let attribs: [NSAttributedString.Key : AnyObject] = [.foregroundColor: color, .font: font]

		aboutWindowController.appCopyright = NSAttributedString(string: copyright, attributes: attribs)
		aboutWindowController.windowShouldHaveShadow = true
	}

	private func makePreferencesController()
	{
		_ = preferencesController
	}

	private func configureHelpMenu()
	{
		guard let helpMenu = NSApp?.mainMenu?.items.first(where: { $0.title == "Help" })?.submenu else { return }
		if let helpItem = helpMenu.items.first(where: { $0.action == #selector(NSApplication.showHelp(_:)) }) {
			helpItem.title = "NeoNoto Help"
			helpItem.action = #selector(showNeoNotoHelp(_:))
			helpItem.target = self
		}
		if !helpMenu.items.contains(where: { $0.action == #selector(showKeyboardShortcuts(_:)) }) {
			helpMenu.addItem(.separator())
			let shortcuts = NSMenuItem(title: "Keyboard Shortcuts…", action: #selector(showKeyboardShortcuts(_:)), keyEquivalent: "")
			shortcuts.target = self
			helpMenu.addItem(shortcuts)

			let palette = NSMenuItem(title: "Command Palette…", action: #selector(WorkspaceWindowController.showCommandPalette(_:)), keyEquivalent: "")
			helpMenu.addItem(palette)

			helpMenu.addItem(.separator())
			let repo = NSMenuItem(title: "GitHub Repository", action: #selector(openGitHubRepository(_:)), keyEquivalent: "")
			repo.target = self
			helpMenu.addItem(repo)

			let ack = NSMenuItem(title: "Acknowledgements…", action: #selector(openAcknowledgements(_:)), keyEquivalent: "")
			ack.target = self
			helpMenu.addItem(ack)
		}
	}
}

extension AppDelegate
{
	@IBAction func showNeoNotoHelp(_ sender: Any?)
	{
		helpWindowController.showHelpWindow()
	}

	@IBAction func showPreferences(_ sender: AnyObject)
	{
		preferencesController.showPreferencesWindow()
	}

	@IBAction func showKeyboardShortcuts(_ sender: Any?)
	{
		preferencesController.showShortcutsPage()
	}

	@IBAction func openGitHubRepository(_ sender: Any?)
	{
		guard let url = AboutSettingsController.repositoryURL else { return }
		NSWorkspace.shared.open(url)
	}

	@IBAction func openAcknowledgements(_ sender: Any?)
	{
		guard let url = Bundle.main.url(forResource: "acknowledgements", withExtension: "html") else { return }
		NSWorkspace.shared.open(url)
	}

	@IBAction func setInfoBarMode(_ sender: AnyObject)
	{
		if let menuItem = sender as? NSMenuItem,
		   let mode = Preferences.InfoBarMode(rawValue: menuItem.tag)
		{
			Preferences.instance.infoBarMode = mode
		}
	}

	@IBAction func showAboutWindow(_ sender: Any)
	{
		preferencesController.showAboutPage()
	}

	@IBAction func increaseFontSize(_ sender: Any)
	{
		Preferences.instance.increaseFontSize()
	}

	@IBAction func decreaseFontSize(_ sender: Any)
	{
		Preferences.instance.decreaseFontSize()
	}

	@IBAction func resetFontSize(_ sender: Any)
	{
		Preferences.instance.resetFontSize()
	}

	@IBAction func checkForUpdates(_ sender: Any)
	{
		#if SPARKLE
		updaterController.updater.checkForUpdates()
		#endif
	}

	@IBAction func newDocumentAndActivate(_ sender: Any)
	{
		NSDocumentController.shared.newDocument(sender)

		// Invoked from Dock, that's why ignoringOtherApps is true.
		NSApplication.shared.activate(ignoringOtherApps: true)
	}

	@IBAction func openDocumentAndActivate(_ sender: Any)
	{
		NSDocumentController.shared.openDocument(sender)

		// Invoked from Dock, that's why ignoringOtherApps is true.
		NSApplication.shared.activate(ignoringOtherApps: true)
	}
}
