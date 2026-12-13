//
//  PreferencesController.swift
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

private final class SettingsDocumentView: NSView
{
	override var isFlipped: Bool { true }
}

/// UserDefaults overrides string-based KVC to access raw storage keys. Bind through
/// an NSObject so controls use the same typed accessors and defaults as the app.
private final class SettingsValueBinding: NSObject
{
	private let readValue: () -> NSNumber
	private let writeValue: (NSNumber) -> Void
	private var observation: NSKeyValueObservation?

	@objc dynamic var value: NSNumber
	{
		get { readValue() }
		set { writeValue(newValue) }
	}

	init<Value>(preferences: Preferences, keyPath: ReferenceWritableKeyPath<Preferences, Value>,
		read: @escaping (Value) -> NSNumber, write: @escaping (NSNumber) -> Value)
	{
		readValue = { read(preferences[keyPath: keyPath]) }
		writeValue = { preferences[keyPath: keyPath] = write($0) }
		super.init()
		observation = preferences.observe(keyPath, options: [.new]) { [weak self] _, _ in
			self?.willChangeValue(forKey: "value")
			self?.didChangeValue(forKey: "value")
		}
	}
}

private final class SettingsCheckbox: NSSwitch
{
	var preferenceBinding: SettingsValueBinding?
}

private final class SettingsChoice: NSPopUpButton
{
	var preferenceBinding: SettingsValueBinding?
}

private final class SettingsGroupBox: NSBox
{
	var rowItems: [(control: NSView, container: NSView, separator: NSBox?)] = []
	var visibilityObservers: [NSKeyValueObservation] = []

	func updateRowVisibility()
	{
		var hasVisibleRow = false
		for item in rowItems {
			item.container.isHidden = item.control.isHidden
			item.separator?.isHidden = item.control.isHidden || !hasVisibleRow
			hasVisibleRow = hasVisibleRow || !item.control.isHidden
		}
	}
}

/// Shared native form layout for Settings pages.
enum SettingsForm
{
	static func stack(_ views: [NSView], spacing: CGFloat = 10) -> NSStackView
	{
		let stack = NSStackView(views: views)
		stack.orientation = .vertical
		stack.alignment = .leading
		stack.spacing = spacing
		return stack
	}

	static func row(_ title: String, _ control: NSView, detail: String? = nil) -> NSView
	{
		let titleLabel = NSTextField(wrappingLabelWithString: title.trimmingCharacters(in: CharacterSet(charactersIn: ":")))
		let labels: NSView
		if let detail = detail {
			let subtitle = NSTextField(wrappingLabelWithString: detail)
			subtitle.font = .systemFont(ofSize: 12)
			subtitle.textColor = .secondaryLabelColor
			labels = stack([titleLabel, subtitle], spacing: 4)
		} else { labels = titleLabel }
		let row = NSStackView(views: [labels, NSView(), control])
		row.spacing = 20
		row.alignment = .centerY
		row.heightAnchor.constraint(greaterThanOrEqualToConstant: 22).isActive = true
		control.setContentHuggingPriority(.required, for: .horizontal)
		return row
	}

	static func group(_ controls: [NSView]) -> NSView
	{
		var rows: [NSView] = []
		let box = SettingsGroupBox()
		for (index, control) in controls.enumerated() {
			var precedingSeparator: NSBox?
			if index > 0 {
				let separator = NSBox()
				precedingSeparator = separator
				separator.boxType = .separator
				rows.append(separator)
			}
			let container = NSView()
			control.translatesAutoresizingMaskIntoConstraints = false
			container.addSubview(control)
			NSLayoutConstraint.activate([
				control.leadingAnchor.constraint(equalTo: container.leadingAnchor),
				control.trailingAnchor.constraint(equalTo: container.trailingAnchor),
				control.topAnchor.constraint(equalTo: container.topAnchor, constant: 7),
				control.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -7),
				container.heightAnchor.constraint(greaterThanOrEqualToConstant: 38)
			])
			rows.append(container)
			box.rowItems.append((control, container, precedingSeparator))
		}
		let content = stack(rows, spacing: 0)
		content.setContentHuggingPriority(.required, for: .vertical)
		box.boxType = .custom
		box.borderType = .noBorder
		box.fillColor = .controlBackgroundColor
		box.cornerRadius = 12
		box.contentView = content
		content.translatesAutoresizingMaskIntoConstraints = false
		NSLayoutConstraint.activate([
			content.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 10),
			content.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -10),
			content.topAnchor.constraint(equalTo: box.topAnchor),
			content.bottomAnchor.constraint(equalTo: box.bottomAnchor)
		])
		for row in rows { row.widthAnchor.constraint(equalTo: content.widthAnchor).isActive = true }
		box.visibilityObservers = controls.map { control in
			control.observe(\.isHidden, options: [.new]) { [weak box] _, _ in box?.updateRowVisibility() }
		}
		box.updateRowVisibility()
		return box
	}

	static func section(_ title: String, _ controls: [NSView]) -> NSView
	{
		let label = NSTextField(labelWithString: title)
		label.font = .systemFont(ofSize: 13, weight: .semibold)
		let header = NSView()
		label.translatesAutoresizingMaskIntoConstraints = false
		header.addSubview(label)
		NSLayoutConstraint.activate([
			label.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 10),
			label.trailingAnchor.constraint(lessThanOrEqualTo: header.trailingAnchor, constant: -10),
			label.topAnchor.constraint(equalTo: header.topAnchor),
			label.bottomAnchor.constraint(equalTo: header.bottomAnchor)
		])
		let group = group(controls)
		let section = stack([header, group], spacing: 8)
		header.widthAnchor.constraint(equalTo: section.widthAnchor).isActive = true
		group.widthAnchor.constraint(equalTo: section.widthAnchor).isActive = true
		return section
	}

	static func checkbox(_ title: String, key: ReferenceWritableKeyPath<Preferences, Bool>,
		preferences: Preferences = .instance) -> SettingsToggleRow
	{
		let binding = SettingsValueBinding(preferences: preferences, keyPath: key,
			read: { NSNumber(value: $0) }, write: { $0.boolValue })
		let toggle = SettingsCheckbox()
		toggle.controlSize = .mini
		toggle.preferenceBinding = binding
		toggle.setAccessibilityLabel(title)
		toggle.bind(.value, to: binding, withKeyPath: "value", options: nil)
		return SettingsToggleRow(title: title, toggle: toggle)
	}

	static func choice<Value: BinaryInteger>(_ title: String, key: ReferenceWritableKeyPath<Preferences, Value>,
		values: [(String, Int)], preferences: Preferences = .instance) -> NSView
	{
		let binding = SettingsValueBinding(preferences: preferences, keyPath: key,
			read: { NSNumber(value: Int($0)) }, write: { Value(exactly: $0.intValue) ?? preferences[keyPath: key] })
		return choice(title, binding: binding, values: values)
	}

	static func choice(_ title: String, key: ReferenceWritableKeyPath<Preferences, Preferences.InfoBarMode>,
		values: [(String, Int)], preferences: Preferences = .instance) -> NSView
	{
		let binding = SettingsValueBinding(preferences: preferences, keyPath: key,
			read: { NSNumber(value: $0.rawValue) }, write: { Preferences.InfoBarMode(rawValue: $0.intValue) ?? .hud })
		return choice(title, binding: binding, values: values)
	}

	private static func choice(_ title: String, binding: SettingsValueBinding, values: [(String, Int)]) -> NSView
	{
		let popup = SettingsChoice()
		popup.isBordered = false
		popup.alignment = .right
		popup.preferenceBinding = binding
		for (name, value) in values {
			popup.addItem(withTitle: name)
			popup.lastItem?.tag = value
		}
		// Keep valid existing values visible even if they aren't one of the presets.
		let currentValue = binding.value.intValue
		if !values.contains(where: { $0.1 == currentValue }) {
			popup.addItem(withTitle: String(currentValue))
			popup.lastItem?.tag = currentValue
		}
		popup.setAccessibilityLabel(title)
		popup.bind(.selectedTag, to: binding, withKeyPath: "value", options: nil)
		return row(title, popup)
	}

	static func page(_ sections: [NSView]) -> NSView
	{
		let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 620, height: 560))
		scroll.hasVerticalScroller = true
		scroll.drawsBackground = false
		scroll.contentView.copiesOnScroll = false
		let document = SettingsDocumentView()
		scroll.documentView = document
		document.translatesAutoresizingMaskIntoConstraints = false
		let content = stack(sections, spacing: 32)
		content.translatesAutoresizingMaskIntoConstraints = false
		document.addSubview(content)
		NSLayoutConstraint.activate([
			document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
			content.topAnchor.constraint(equalTo: document.topAnchor, constant: 16),
			content.leadingAnchor.constraint(equalTo: document.leadingAnchor, constant: 24),
			content.trailingAnchor.constraint(equalTo: document.trailingAnchor, constant: -24),
			content.bottomAnchor.constraint(equalTo: document.bottomAnchor, constant: -24)
		])
		for section in sections { section.widthAnchor.constraint(equalTo: content.widthAnchor).isActive = true }
		return scroll
	}
}

final class AboutSettingsController: NSViewController
{
	static let repositoryURL = URL(string: "https://github.com/yodeput/NeoNoto")

	override func loadView()
	{
		if #available(macOS 13.0, *) {
			let hosting = NSHostingController(rootView: AboutSettingsView(
				openRepository: { [weak self] in self?.openRepository(nil) },
				openAcknowledgements: { [weak self] in self?.openAcknowledgements(nil) }
			))
			hosting.sizingOptions = []
			addChild(hosting)
			view = hosting.view
			return
		}
		let bundle = Bundle.main
		let icon = NSImageView()
		icon.image = NSApp.applicationIconImage
		icon.imageScaling = .scaleProportionallyUpOrDown
		icon.setAccessibilityElement(false)
		NSLayoutConstraint.activate([
			icon.widthAnchor.constraint(equalToConstant: 96),
			icon.heightAnchor.constraint(equalToConstant: 96)
		])
		let title = aboutLabel("NeoNoto")
		title.font = .systemFont(ofSize: 28, weight: .semibold)
		let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
		let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
		let versionLabel = aboutLabel("Version \(version) · Build \(build)")
		versionLabel.textColor = .secondaryLabelColor
		let author = aboutLabel("Yogi Dewansyah")
		author.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
		let description = aboutLabel("A plain-text editor for macOS.\nBased on Noto.")
		description.textColor = .secondaryLabelColor
		let repository = NSButton(title: "GitHub Repository", target: self, action: #selector(openRepository(_:)))
		repository.bezelStyle = .rounded
		repository.toolTip = Self.repositoryURL?.absoluteString
		let acknowledgements = NSButton(title: "Acknowledgements…", target: self, action: #selector(openAcknowledgements(_:)))
		acknowledgements.bezelStyle = .rounded
		let license = aboutLabel("Licensed under GNU GPL v3 or later.")
		license.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
		license.textColor = .secondaryLabelColor

		let content = SettingsForm.stack([icon, title, versionLabel, author, description, repository, acknowledgements, license], spacing: 16)
		content.alignment = .centerX
		content.translatesAutoresizingMaskIntoConstraints = false
		let root = NSView(frame: NSRect(x: 0, y: 0, width: 620, height: 560))
		root.addSubview(content)
		NSLayoutConstraint.activate([
			content.centerXAnchor.constraint(equalTo: root.centerXAnchor),
			content.centerYAnchor.constraint(equalTo: root.centerYAnchor),
			content.leadingAnchor.constraint(greaterThanOrEqualTo: root.leadingAnchor, constant: 24),
			content.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -24)
		])
		view = root
	}

	private func aboutLabel(_ text: String) -> NSTextField
	{
		let label = NSTextField(wrappingLabelWithString: text)
		label.alignment = .center
		label.isSelectable = true
		return label
	}

	@objc private func openRepository(_ sender: Any?)
	{
		guard let url = Self.repositoryURL else { return }
		NSWorkspace.shared.open(url)
	}

	@objc private func openAcknowledgements(_ sender: Any?)
	{
		guard let url = Bundle.main.url(forResource: "acknowledgements", withExtension: "html") else { return }
		NSWorkspace.shared.open(url)
	}
}

final class ShortcutsSettingsController: NSViewController
{
	static let keyboardSettingsURL = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")

	override func loadView()
	{
		if #available(macOS 13.0, *) {
			let hosting = NSHostingController(rootView: ShortcutsSettingsView(
				openSystemKeyboardSettings: { [weak self] in self?.openSystemKeyboardSettings(nil) }
			))
			hosting.sizingOptions = []
			addChild(hosting)
			view = hosting.view
			return
		}
		let sections = KeyboardShortcutCategory.all.map { category in
			let rows = category.items.map { item -> NSView in
				let badge = NSTextField(labelWithString: item.keys.joined(separator: " "))
				badge.font = .monospacedSystemFont(ofSize: 12, weight: .medium)
				badge.textColor = .secondaryLabelColor
				return SettingsForm.row(item.title, badge)
			}
			return SettingsForm.section(category.title, rows)
		}
		view = SettingsForm.page(sections)
	}

	@objc private func openSystemKeyboardSettings(_ sender: Any?)
	{
		guard let url = Self.keyboardSettingsURL else { return }
		NSWorkspace.shared.open(url)
	}
}

final class SettingsToggleRow: NSStackView
{
	let toggle: NSSwitch
	var isEnabled: Bool {
		get { toggle.isEnabled }
		set { toggle.isEnabled = newValue }
	}

	init(title: String, toggle: NSSwitch)
	{
		self.toggle = toggle
		super.init(frame: .zero)
		let label = NSTextField(wrappingLabelWithString: title)
		orientation = .horizontal
		alignment = .centerY
		spacing = 20
		addArrangedSubview(label)
		addArrangedSubview(NSView())
		addArrangedSubview(toggle)
		heightAnchor.constraint(greaterThanOrEqualToConstant: 22).isActive = true
	}

	required init?(coder: NSCoder) { nil }
}

final class SettingsWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate, NSToolbarDelegate
{
	private let names = ["General", "Editor", "Appearance", "Shortcuts", "About"]
	private let symbols = ["gearshape", "doc.text", "circle.lefthalf.filled", "command", "info.circle"]
	private let list = NSTableView()
	private let detail = NSView()
	private let detailController = NSViewController()
	private var pages: [NSViewController] = []
	private var selectedPage: NSViewController?
	private var navigation = SettingsNavigationHistory()
	private var isTraversingHistory = false
	private var settingsSplitView: NSSplitView?
	private var backItem: NSToolbarItem?
	private var forwardItem: NSToolbarItem?
	private var selectModernPane: ((SettingsPane) -> Void)?

	init()
	{
		let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 560),
			styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
		super.init(window: window)
		window.title = "Settings"
		window.minSize = NSSize(width: 700, height: 520)
		window.isReleasedWhenClosed = false
		window.standardWindowButton(.zoomButton)?.isEnabled = false
		if #available(macOS 14.0, *) {
			pages = [
				GeneralPreferencesController.make(preferencesWindow: window),
				EditorPreferencesViewController.make(preferencesWindow: window),
				ThemePreferencesController.make(preferencesWindow: window)
			].compactMap { $0 as? NSViewController }
			pages.append(ShortcutsSettingsController(nibName: nil, bundle: nil))
			pages.append(AboutSettingsController(nibName: nil, bundle: nil))
			let navigation = SettingsNavigationModel()
			selectModernPane = { navigation.select($0) }
			let hosting = NSHostingController(rootView: SettingsRootView(navigation: navigation, panes: pages))
			hosting.sizingOptions = []
			window.styleMask.insert(.fullSizeContentView)
			window.titlebarAppearsTransparent = true
			window.titleVisibility = .hidden
			window.titlebarSeparatorStyle = .none
			window.toolbarStyle = .unified
			window.minSize = NSSize(width: 700, height: 520)
			window.contentViewController = hosting
			window.setContentSize(NSSize(width: 760, height: 560))
			window.center()
			return
		}
		let split = NSSplitViewController()
		settingsSplitView = split.splitView
		let sidebar = NSViewController()
		let scroll = NSScrollView()
		scroll.hasVerticalScroller = true
		list.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("section")))
		list.headerView = nil
		list.style = .sourceList
		list.allowsEmptySelection = false
		list.allowsMultipleSelection = false
		list.setAccessibilityLabel("Settings sections")
		list.rowHeight = 36
		list.dataSource = self
		list.delegate = self
		scroll.documentView = list
		sidebar.view = scroll
		detailController.view = detail
		let item = NSSplitViewItem(sidebarWithViewController: sidebar)
		item.minimumThickness = 160
		item.maximumThickness = 200
		item.canCollapse = false
		split.addSplitViewItem(item)
		split.addSplitViewItem(NSSplitViewItem(viewController: detailController))
		window.contentViewController = split
		let toolbar = NSToolbar(identifier: "NeoNoto.Settings")
		toolbar.delegate = self
		toolbar.allowsUserCustomization = false
		toolbar.displayMode = .iconOnly
		window.toolbarStyle = .unified
		window.toolbar = toolbar
		pages = [
			GeneralPreferencesController.make(preferencesWindow: window),
			EditorPreferencesViewController.make(preferencesWindow: window),
			ThemePreferencesController.make(preferencesWindow: window)
		].compactMap { $0 as? NSViewController }
		pages.append(ShortcutsSettingsController(nibName: nil, bundle: nil))
		pages.append(AboutSettingsController(nibName: nil, bundle: nil))
		list.reloadData()
		list.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
		window.center()
	}

	required init?(coder: NSCoder) { nil }

	func showAboutPage()
	{
		if let selectPane = selectModernPane {
			selectPane(.about)
			showPreferencesWindow()
			return
		}
		if let index = names.firstIndex(of: "About") {
			list.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
		}
		showPreferencesWindow()
	}

	func showShortcutsPage()
	{
		if let selectPane = selectModernPane {
			selectPane(.shortcuts)
			showPreferencesWindow()
			return
		}
		if let index = names.firstIndex(of: "Shortcuts") {
			list.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
		}
		showPreferencesWindow()
	}

	private var shouldAnimateSettingsWindow: Bool
	{
		!NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
			&& ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
	}

	func showPreferencesWindow()
	{
		let wasVisible = window?.isVisible == true
		if !wasVisible, shouldAnimateSettingsWindow, let window {
			window.alphaValue = 0
			showWindow(nil)
			window.makeKeyAndOrderFront(nil)
			NSApp.activate(ignoringOtherApps: true)
			NSAnimationContext.runAnimationGroup { context in
				context.duration = 0.16
				context.timingFunction = CAMediaTimingFunction(name: .easeOut)
				window.animator().alphaValue = 1
			}
		} else {
			window?.alphaValue = 1
			showWindow(nil)
			window?.makeKeyAndOrderFront(nil)
			NSApp.activate(ignoringOtherApps: true)
		}
	}

	func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier]
	{
		[.init("Settings.Separator"), .init("Settings.Navigation"), .flexibleSpace]
	}

	func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier]
	{
		toolbarDefaultItemIdentifiers(toolbar)
	}

	func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
		willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem?
	{
		if itemIdentifier.rawValue == "Settings.Separator", let split = settingsSplitView {
			return NSTrackingSeparatorToolbarItem(identifier: itemIdentifier, splitView: split, dividerIndex: 0)
		}
		guard itemIdentifier.rawValue == "Settings.Navigation" else { return nil }
		let group = NSToolbarItemGroup(itemIdentifier: itemIdentifier)
		group.label = "Navigation"
		group.isNavigational = true
		group.selectionMode = .momentary
		let back = NSToolbarItem(itemIdentifier: .init("Settings.Back"))
		back.label = "Back"
		back.toolTip = "Previous settings pane"
		back.image = NSImage(systemSymbolName: "chevron.left", accessibilityDescription: "Back")
		back.target = self
		back.action = #selector(goBack(_:))
		back.autovalidates = false
		let forward = NSToolbarItem(itemIdentifier: .init("Settings.Forward"))
		forward.label = "Forward"
		forward.toolTip = "Next settings pane"
		forward.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: "Forward")
		forward.target = self
		forward.action = #selector(goForward(_:))
		forward.autovalidates = false
		backItem = back
		forwardItem = forward
		group.subitems = [back, forward]
		updateNavigationItems()
		return group
	}

	@objc private func goBack(_ sender: Any?)
	{
		guard let row = navigation.back() else { return }
		selectHistoryPane(row)
	}

	@objc private func goForward(_ sender: Any?)
	{
		guard let row = navigation.forward() else { return }
		selectHistoryPane(row)
	}

	private func selectHistoryPane(_ row: Int)
	{
		isTraversingHistory = true
		list.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
		isTraversingHistory = false
		updateNavigationItems()
	}

	private func updateNavigationItems()
	{
		backItem?.isEnabled = navigation.canGoBack
		forwardItem?.isEnabled = navigation.canGoForward
	}

	func numberOfRows(in tableView: NSTableView) -> Int { names.count }

	func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView?
	{
		let cell = NSTableCellView()
		let text = NSTextField(labelWithString: names[row])
		text.lineBreakMode = .byTruncatingTail
		text.maximumNumberOfLines = 1
		cell.setAccessibilityLabel(names[row])
		let icon = NSImageView()
		icon.image = NSImage(systemSymbolName: symbols[row], accessibilityDescription: nil)
		icon.setAccessibilityElement(false)
		cell.textField = text
		cell.imageView = icon
		for view in [text, icon] { view.translatesAutoresizingMaskIntoConstraints = false; cell.addSubview(view) }
		NSLayoutConstraint.activate([
			icon.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 8),
			icon.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
			icon.widthAnchor.constraint(equalToConstant: 20),
			text.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8),
			text.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
			text.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -8)
		])
		return cell
	}

	func tableViewSelectionDidChange(_ notification: Notification)
	{
		let row = list.selectedRow
		guard pages.indices.contains(row) else { return }
		if !isTraversingHistory { navigation.visit(row) }
		updateNavigationItems()
		let previous = selectedPage
		let page = pages[row]
		guard previous !== page else { return }
		let shouldAnimate = previous != nil && window?.isVisible == true && shouldAnimateSettingsWindow
		if !shouldAnimate {
			previous?.view.removeFromSuperview()
			previous?.removeFromParent()
		}
		detailController.addChild(page)
		let view = page.view
		view.translatesAutoresizingMaskIntoConstraints = false
		detail.addSubview(view)
		NSLayoutConstraint.activate([
			view.topAnchor.constraint(equalTo: detail.topAnchor),
			view.bottomAnchor.constraint(equalTo: detail.bottomAnchor),
			view.leadingAnchor.constraint(equalTo: detail.leadingAnchor),
			view.trailingAnchor.constraint(equalTo: detail.trailingAnchor)
		])
		selectedPage = page
		window?.title = names[row]
		if shouldAnimate, let previous {
			view.alphaValue = 0
			detail.layoutSubtreeIfNeeded()
			NSAnimationContext.runAnimationGroup({ context in
				context.duration = 0.14
				context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
				view.animator().alphaValue = 1
				previous.view.animator().alphaValue = 0
			}, completionHandler: { [weak self, weak previous] in
				DispatchQueue.main.async {
					guard let self, let previous, self.selectedPage !== previous else { return }
					previous.view.alphaValue = 1
					previous.view.removeFromSuperview()
					previous.removeFromParent()
				}
			})
		} else {
			view.alphaValue = 1
		}
	}
}

protocol PreferencesController: CCNPreferencesWindowControllerProtocol
{
	static func make(preferencesWindow: NSWindow) -> PreferencesController?
}
