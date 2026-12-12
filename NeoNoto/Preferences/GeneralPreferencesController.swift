//
//  GeneralPreferencesController.swift
//  Noto
//
//  Created by Bruno Philipe on 24/3/17.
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
import ServiceManagement
import CCNPreferencesWindowController

class GeneralPreferencesController: NSViewController
{
	private let loginButton = NSSwitch()
	private let showEditorButton = SettingsForm.checkbox("Show editor window", key: \.showsEditorAtLogin)
	private let loginStatus = NSTextField(wrappingLabelWithString: "")
	private let loginSettingsButton = NSButton(title: "Open Login Items…", target: nil, action: nil)
	private var activationObserver: NSObjectProtocol?

	override func loadView()
	{
		if #available(macOS 13.0, *) {
			let hosting = NSHostingController(rootView: GeneralSettingsView())
			hosting.sizingOptions = []
			addChild(hosting)
			view = hosting.view
			return
		}
		loginButton.setAccessibilityLabel("Start at login")
		loginButton.controlSize = .regular
		loginButton.target = self
		loginButton.action = #selector(changeLoginItem(_:))
		loginSettingsButton.target = self
		loginSettingsButton.action = #selector(openLoginItems(_:))
		loginSettingsButton.bezelStyle = .rounded
		loginStatus.textColor = .secondaryLabelColor
		loginStatus.font = .systemFont(ofSize: 12)
		loginStatus.setContentHuggingPriority(.required, for: .vertical)
		loginStatus.maximumNumberOfLines = 3
		let loginOptions = NSView()
		showEditorButton.translatesAutoresizingMaskIntoConstraints = false
		loginOptions.addSubview(showEditorButton)
		NSLayoutConstraint.activate([
			showEditorButton.leadingAnchor.constraint(equalTo: loginOptions.leadingAnchor),
			showEditorButton.trailingAnchor.constraint(equalTo: loginOptions.trailingAnchor),
			showEditorButton.topAnchor.constraint(equalTo: loginOptions.topAnchor),
			showEditorButton.bottomAnchor.constraint(equalTo: loginOptions.bottomAnchor)
		])
		showEditorButton.toolTip = "When off, login launches run only in the menu bar. Opening NeoNoto normally still shows the editor."
		let loginToggle = SettingsForm.row("Start at login", loginButton)
		let loginDetails = SettingsForm.stack([loginToggle, loginStatus, loginSettingsButton], spacing: 3)
		loginToggle.widthAnchor.constraint(equalTo: loginDetails.widthAnchor).isActive = true
		loginStatus.widthAnchor.constraint(equalTo: loginDetails.widthAnchor).isActive = true
		view = SettingsForm.page([
			SettingsForm.section("Startup", [loginDetails, loginOptions,
				SettingsForm.checkbox("Restore local drafts in the sidebar at next launch", key: \.restoresDrafts)]),
			SettingsForm.section("Window", [
				SettingsForm.checkbox("Show menu bar icon", key: \.showsMenuBarIcon),
				SettingsForm.checkbox("Remember window size and position", key: \.remembersWindowFrame),
				SettingsForm.checkbox("Press Escape twice to leave full screen", key: \.doubleEscToLeaveFullScreen)])
		])
		updateLoginStatus()
		activationObserver = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification,
			object: nil, queue: .main) { [weak self] _ in self?.updateLoginStatus() }
	}

	deinit
	{
		if let observer = activationObserver { NotificationCenter.default.removeObserver(observer) }
	}

	private func updateLoginStatus()
	{
		if #available(macOS 13.0, *) {
			let status = SMAppService.mainApp.status
			loginButton.state = status == .enabled ? .on : (status == .requiresApproval ? .mixed : .off)
			loginButton.isEnabled = status != .notFound
			showEditorButton.isEnabled = status == .enabled || status == .requiresApproval
			loginSettingsButton.isHidden = status != .requiresApproval
			switch status {
			case .enabled: loginStatus.stringValue = "NeoNoto will open when you log in."
			case .requiresApproval: loginStatus.stringValue = "Allow NeoNoto in System Settings → General → Login Items."
			case .notFound: loginStatus.stringValue = "Login registration is unavailable for this copy of NeoNoto."
			default: loginStatus.stringValue = "Open NeoNoto automatically when you log in."
			}
		} else {
			loginButton.isEnabled = false
			showEditorButton.isEnabled = false
			loginSettingsButton.isHidden = true
			loginStatus.stringValue = "Start at login requires macOS 13 or later."
		}
	}

	@objc private func changeLoginItem(_ sender: NSSwitch)
	{
		guard #available(macOS 13.0, *) else { return }
		do {
			if sender.state == .on { try SMAppService.mainApp.register() }
			else { try SMAppService.mainApp.unregister() }
		} catch { NSApp.presentError(error) }
		updateLoginStatus()
	}

	@objc private func openLoginItems(_ sender: Any?)
	{
		if #available(macOS 13.0, *) { SMAppService.openSystemSettingsLoginItems() }
	}

	fileprivate var preferencesWindow: NSWindow? = nil

	@objc var doubleEscToLeaveFullScreen: NSNumber
	{
		get { return NSNumber(booleanLiteral: Preferences.instance.doubleEscToLeaveFullScreen) }
		set { Preferences.instance.doubleEscToLeaveFullScreen = newValue.boolValue }
	}

	@objc var showsMenuBarIcon: NSNumber
	{
		get { NSNumber(value: Preferences.instance.showsMenuBarIcon) }
		set { Preferences.instance.showsMenuBarIcon = newValue.boolValue }
	}

	@IBAction func didClickResetPreferences(_ sender: Any)
	{
		willChangeValue(forKey: "doubleEscToLeaveFullScreen")
		willChangeValue(forKey: "showsMenuBarIcon")

		Preferences.instance.resetToDefault()

		didChangeValue(forKey: "doubleEscToLeaveFullScreen")
		didChangeValue(forKey: "showsMenuBarIcon")
	}

	@IBAction func didClickShowHelp(_ sender: Any)
	{
		NSHelpManager.shared.openHelpAnchor(AppDelegate.HelpAnchor.preferencesGeneral, inBook: AppDelegate.helpBookName)
	}
}

extension GeneralPreferencesController: PreferencesController, CCNPreferencesWindowControllerProtocol
{
	public func preferenceIdentifier() -> String!
	{
		return "general"
	}

	func preferenceTitle() -> String!
	{
		return "General"
	}

	func preferenceIcon() -> NSImage!
	{
		return NSImage(named: NSImage.preferencesGeneralName)
	}

	static func make(preferencesWindow window: NSWindow) -> PreferencesController?
	{
		let controller = GeneralPreferencesController(nibName: nil, bundle: nil)
		controller.preferencesWindow = window
		return controller
	}
}
