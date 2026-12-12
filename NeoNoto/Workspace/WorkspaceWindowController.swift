import AppKit

/// A real document-less host: launching the app never creates an unsaved document.
final class WorkspaceWindowController: NSWindowController, NSWindowDelegate
{
	let splitViewController = NSSplitViewController()
	let filesSidebarController = FilesSidebarController()
	let findSidebarController = FindReplaceSidebarController()
	private(set) var findSidebarItem: NSSplitViewItem!

	let session: DocumentSession
	private let welcomeController = NSViewController()
	let editorPanelController = EditorPanelController()
	private let shellController = TranslucentWindowShellController()
	private var themeObservation: NSKeyValueObservation?
	private var framePreferenceObservation: NSKeyValueObservation?
	lazy var toolbarController = WorkspaceToolbarController(workspace: self)

	init(session: DocumentSession)
	{
		self.session = session
		let window = WorkspaceWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 480),
			styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
			backing: .buffered, defer: false)
		super.init(window: window)
		window.delegate = self
		shouldCloseDocument = false
		window.tabbingMode = .disallowed
		window.title = "NeoNoto"
		window.toolbarStyle = .unified
		window.titleVisibility = .hidden
		window.titlebarAppearsTransparent = true
		window.titlebarSeparatorStyle = .none
		window.minSize = NSSize(width: 340, height: 280)
		window.isReleasedWhenClosed = false
		window.isRestorable = false
		window.isOpaque = false
		if Preferences.instance.remembersWindowFrame { window.setFrameAutosaveName("NeoNoto.WelcomeWindow") }
		splitViewController.splitView = ShellSplitView()
		splitViewController.splitView.isVertical = true
		splitViewController.splitView.dividerStyle = .thin
		let sidebar = NSSplitViewItem(viewController: filesSidebarController)
		sidebar.canCollapse = true
		sidebar.minimumThickness = 180
		sidebar.maximumThickness = 320
		sidebar.preferredThicknessFraction = 0.30
		sidebar.collapseBehavior = .preferResizingSiblingsWithFixedSplitView
		welcomeController.view = makeWelcomeView()
		editorPanelController.documentProvider = { [weak self] in self?.session.activeDocument }
		editorPanelController.setContentController(welcomeController)
		let content = NSSplitViewItem(viewController: editorPanelController)
		content.minimumThickness = 304
		if #available(macOS 26.0, *) { content.automaticallyAdjustsSafeAreaInsets = true }
		splitViewController.addSplitViewItem(sidebar)
		splitViewController.addSplitViewItem(content)
		findSidebarController.editorProvider = { [weak self] in self?.session.activeDocument?.editorController?.textView }
		findSidebarController.closeHandler = { [weak self] in self?.toggleFindSidebar(nil) }
		let findSidebar = NSSplitViewItem(viewController: findSidebarController)
		findSidebar.canCollapse = true
		findSidebar.minimumThickness = 280
		findSidebar.maximumThickness = 400
		findSidebar.holdingPriority = .defaultHigh
		findSidebar.collapseBehavior = .preferResizingSiblingsWithFixedSplitView
		findSidebar.isCollapsed = true
		findSidebarItem = findSidebar
		splitViewController.addSplitViewItem(findSidebar)
		shellController.install(splitViewController)
		window.contentViewController = shellController

		window.toolbar = toolbarController.makeToolbar()
		editorPanelController.layoutDidChange = { [weak self] in self?.toolbarController.updatePanelAlignment() }
		updateEditorToolbar()
		splitViewController.splitView.setPosition(240, ofDividerAt: 0)
		if !Preferences.instance.remembersWindowFrame || !window.setFrameUsingName("NeoNoto.WelcomeWindow") { window.center() }
		updateWindowAppearance()
		framePreferenceObservation = Preferences.instance.observe(\.remembersWindowFrame, options: [.new]) { [weak window] pref, _ in
			window?.setFrameAutosaveName(pref.remembersWindowFrame ? "NeoNoto.WelcomeWindow" : "")
		}
		themeObservation = Preferences.instance.observe(\.editorThemeName, options: [.new]) { [weak self] _, _ in
			self?.updateWindowAppearance()
		}
	}

	required init?(coder: NSCoder) { return nil }

	@IBAction func toggleFindSidebar(_ sender: Any?)
	{
		if !findSidebarItem.isCollapsed {
			window?.makeFirstResponder(session.activeDocument?.editorController?.textView)
		}
		findSidebarItem.isCollapsed.toggle()
		splitViewController.view.layoutSubtreeIfNeeded()
		toolbarController.updatePanelAlignment()
	}

	func showFindSidebar(replace: Bool = false)
	{
		findSidebarItem.isCollapsed = false
		splitViewController.view.layoutSubtreeIfNeeded()
		toolbarController.updatePanelAlignment()
		findSidebarController.focus(replace: replace)
	}

	func performWorkspaceFindAction(_ sender: Any?)
	{
		let tag = (sender as? NSMenuItem)?.tag ?? (sender as? NSControl)?.tag ?? 1
		switch tag {
		case 2: findSidebarController.findNext(nil)
		case 3: findSidebarController.findPrevious(nil)
		case 4: findSidebarController.replaceAll(nil)
		case 5: findSidebarController.replace(nil)
		case 6: findSidebarController.replaceAndFind(nil)
		case 7: findSidebarController.useSelection()
		case 8: findSidebarController.replaceAllInSelection()
		case 9: findSidebarController.selectAllMatches(nil)
		case 11: if !findSidebarItem.isCollapsed { toggleFindSidebar(sender) }
		default: showFindSidebar(replace: tag == 12)
		}
	}

	@IBAction func toggleSidebar(_ sender: Any?)
	{
		guard let sidebar = splitViewController.splitViewItems.first else { return }
		sidebar.isCollapsed.toggle()
		splitViewController.view.layoutSubtreeIfNeeded()
	}

	func showEditor(_ editor: EditorViewController)
	{
		setContentController(editor)
		editor.restoreViewState()
		window?.makeFirstResponder(editor.textView)
		updateEditorToolbar()
	}

	func showWelcome()
	{
		setContentController(welcomeController)
		window?.title = "NeoNoto"
		window?.representedURL = nil
		window?.isDocumentEdited = false
		updateWindowAppearance()
		updateEditorToolbar()
	}


	func updateWindowAppearance()
	{
		let theme = Preferences.instance.editorTheme
		let name: NSAppearance.Name = theme.editorBackground.isDarkColor ? .darkAqua : .aqua
		if window?.appearance?.name != name { window?.appearance = NSAppearance(named: name) }
		window?.backgroundColor = .clear
		editorPanelController.cardView.backgroundColor = theme.editorBackground
		editorPanelController.cardView.needsDisplay = true
	}

	private func updateEditorToolbar()
	{
		editorPanelController.refreshHeader()
		toolbarController.updateState()
		findSidebarController.updateEditor()
	}

	private func setContentController(_ controller: NSViewController)
	{
		editorPanelController.setContentController(controller)
		splitViewController.view.layoutSubtreeIfNeeded()
	}

	func windowShouldClose(_ sender: NSWindow) -> Bool
	{
		do { try session.prepareToCloseWindow() }
		catch { NSApp.presentError(error); return false }
		return true
	}

	func windowWillClose(_ notification: Notification)
	{
		if session === DocumentSession.shared { (NSApp.delegate as? AppDelegate)?.workspaceDidClose() }
	}

	private func makeWelcomeView() -> NSView
	{
		let view = NSView()
		let icon = NSImageView()
		icon.image = NSImage(systemSymbolName: "doc.text", accessibilityDescription: nil)
		icon.contentTintColor = .tertiaryLabelColor
		icon.translatesAutoresizingMaskIntoConstraints = false
		let title = NSTextField(labelWithString: "Open a Document")
		title.font = .systemFont(ofSize: 20, weight: .semibold)
		let detail = NSTextField(wrappingLabelWithString: "Open a file or create a new document.")
		detail.textColor = .secondaryLabelColor
		detail.alignment = .center
		let openButton = NSButton(title: "Open…", target: NSDocumentController.shared, action: #selector(NSDocumentController.openDocument(_:)))
		let newButton = NSButton(title: "New Document", target: NSDocumentController.shared, action: #selector(NSDocumentController.newDocument(_:)))
		openButton.bezelStyle = .rounded
		newButton.bezelStyle = .rounded
		let buttons = NSStackView(views: [openButton, newButton])
		buttons.spacing = 8
		let stack = NSStackView(views: [icon, title, detail, buttons])
		stack.orientation = .vertical
		stack.spacing = 12
		stack.translatesAutoresizingMaskIntoConstraints = false
		view.addSubview(stack)
		NSLayoutConstraint.activate([
			icon.widthAnchor.constraint(equalToConstant: 40),
			icon.heightAnchor.constraint(equalToConstant: 48),
			stack.centerXAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerXAnchor),
			stack.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerYAnchor),
			stack.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 20),
			stack.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -20)
		])
		return view
	}
}
