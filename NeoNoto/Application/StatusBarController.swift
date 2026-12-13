import AppKit

@MainActor
final class StatusBarController: NSObject, NSMenuDelegate
{
	private let session: DocumentSession
	private var keepsVisibleWithoutWindow = false
	private var preferenceObservation: NSKeyValueObservation?
	private(set) var statusItem: NSStatusItem?
	let menu = NSMenu(title: "NeoNoto")
	var recentURLs: () -> [URL] = { NSDocumentController.shared.recentDocumentURLs }

	init(session: DocumentSession = .shared, installsStatusItem: Bool = true)
	{
		self.session = session
		super.init()
		menu.delegate = self
		if installsStatusItem {
			preferenceObservation = Preferences.instance.observe(\.showsMenuBarIcon, options: [.initial, .new]) { [weak self] _, _ in
				self?.updateVisibility()
			}
		}
	}

	func workspaceVisibilityChanged(isVisible: Bool)
	{
		keepsVisibleWithoutWindow = !isVisible
		updateVisibility()
	}

	private func updateVisibility()
	{
		if Preferences.instance.showsMenuBarIcon || keepsVisibleWithoutWindow {
			guard statusItem == nil else { return }
			let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
			let icon = NSImage(named: "statusBarTemplate")?.copy() as? NSImage
			icon?.isTemplate = true
			icon?.size = NSSize(width: 18, height: 18)
			item.button?.image = icon
			item.button?.toolTip = "NeoNoto"
			item.button?.setAccessibilityLabel("NeoNoto")
			item.menu = menu
			statusItem = item
		} else if let item = statusItem {
			NSStatusBar.system.removeStatusItem(item)
			statusItem = nil
		}
	}

	func menuNeedsUpdate(_ menu: NSMenu)
	{
		menu.removeAllItems()
		add("New Document", action: #selector(newDocument(_:)), key: "n", to: menu)
		add("Open File…", action: #selector(openFile(_:)), key: "o", to: menu)
		menu.addItem(.separator())

		let documents = session.documents + session.recoveredDocuments
		let drafts = NSMenu(title: "Drafts")
		drafts.autoenablesItems = false
		for document in documents where document.fileURL == nil && !document.isSessionClosed {
			let item = add(document.displayName ?? "Untitled", action: #selector(openDraft(_:)), to: drafts)
			item.representedObject = document
			item.state = session.activeDocument === document ? .on : .off
		}
		if drafts.items.isEmpty { addEmpty("No Drafts", to: drafts) }
		let draftsItem = NSMenuItem(title: "Drafts", action: nil, keyEquivalent: "")
		draftsItem.submenu = drafts
		menu.addItem(draftsItem)

		let openURLs = Set(documents.compactMap { $0.fileURL?.standardizedFileURL })
		var seen = Set<URL>()
		let recent = NSMenu(title: "Recent Files")
		recent.autoenablesItems = false
		for url in recentURLs() where !openURLs.contains(url.standardizedFileURL) && seen.insert(url.standardizedFileURL).inserted {
			let item = add(url.lastPathComponent, action: #selector(openRecent(_:)), to: recent)
			item.representedObject = url
			item.toolTip = url.path
		}
		if recent.items.isEmpty { addEmpty("No Recent Files", to: recent) }
		let recentItem = NSMenuItem(title: "Recent Files", action: nil, keyEquivalent: "")
		recentItem.submenu = recent
		menu.addItem(recentItem)

		menu.addItem(.separator())
		add("Show NeoNoto", action: #selector(showWorkspace(_:)), to: menu)
		add("Settings…", action: #selector(showSettings(_:)), key: ",", to: menu)

		let helpMenu = NSMenu(title: "Help")
		add("Keyboard Shortcuts…", action: #selector(showShortcuts(_:)), to: helpMenu)
		add("NeoNoto Help", action: #selector(showHelp(_:)), to: helpMenu)
		helpMenu.addItem(.separator())
		add("GitHub Repository", action: #selector(openRepository(_:)), to: helpMenu)
		add("Acknowledgements…", action: #selector(openAcknowledgements(_:)), to: helpMenu)
		add("About NeoNoto", action: #selector(showAbout(_:)), to: helpMenu)
		let helpItem = NSMenuItem(title: "Help", action: nil, keyEquivalent: "")
		helpItem.submenu = helpMenu
		menu.addItem(helpItem)

		menu.addItem(.separator())
		add("Quit NeoNoto", action: #selector(quit(_:)), key: "q", to: menu)
	}

	@discardableResult
	private func add(_ title: String, action: Selector, key: String = "", to menu: NSMenu) -> NSMenuItem
	{
		let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
		item.target = self
		menu.addItem(item)
		return item
	}

	private func addEmpty(_ title: String, to menu: NSMenu)
	{
		let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
		item.isEnabled = false
		menu.addItem(item)
	}

	@objc private func newDocument(_ sender: Any?)
	{
		showWorkspace(sender)
		NSDocumentController.shared.newDocument(sender)
	}

	@objc private func openFile(_ sender: Any?)
	{
		showWorkspace(sender)
		NSDocumentController.shared.openDocument(sender)
	}

	@objc private func openDraft(_ sender: NSMenuItem)
	{
		guard let document = sender.representedObject as? Document, !document.isSessionClosed else { return }
		session.activate(document)
	}

	@objc private func openRecent(_ sender: NSMenuItem)
	{
		guard let url = sender.representedObject as? URL else { return }
		showWorkspace(sender)
		NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
			if let error = error { NSApp.presentError(error) }
		}
	}

	@objc private func showWorkspace(_ sender: Any?)
	{
		session.showWindow()
	}

	@objc private func showSettings(_ sender: Any?)
	{
		NSApp.activate(ignoringOtherApps: true)
		NSApp.sendAction(#selector(AppDelegate.showPreferences(_:)), to: NSApp.delegate, from: sender)
	}

	@objc private func showShortcuts(_ sender: Any?)
	{
		NSApp.activate(ignoringOtherApps: true)
		NSApp.sendAction(#selector(AppDelegate.showKeyboardShortcuts(_:)), to: NSApp.delegate, from: sender)
	}

	@objc private func showHelp(_ sender: Any?)
	{
		NSApp.activate(ignoringOtherApps: true)
		NSApp.sendAction(#selector(AppDelegate.showNeoNotoHelp(_:)), to: NSApp.delegate, from: sender)
	}

	@objc private func openRepository(_ sender: Any?)
	{
		NSApp.sendAction(#selector(AppDelegate.openGitHubRepository(_:)), to: NSApp.delegate, from: sender)
	}

	@objc private func openAcknowledgements(_ sender: Any?)
	{
		NSApp.sendAction(#selector(AppDelegate.openAcknowledgements(_:)), to: NSApp.delegate, from: sender)
	}

	@objc private func showAbout(_ sender: Any?)
	{
		NSApp.activate(ignoringOtherApps: true)
		NSApp.sendAction(#selector(AppDelegate.showAboutWindow(_:)), to: NSApp.delegate, from: sender)
	}

	@objc private func quit(_ sender: Any?) { NSApp.terminate(sender) }
}
