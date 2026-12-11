import AppKit

/// A real document-less host: launching the app never creates an unsaved document.
final class WorkspaceWindowController: NSWindowController, NSWindowDelegate
{
	let splitViewController = NSSplitViewController()
	let filesSidebarController = FilesSidebarController()

	let session: DocumentSession
	private let welcomeController = NSViewController()
	let editorPanelController = EditorPanelController()
	private let shellController = TranslucentWindowShellController()
	private var themeObservation: NSKeyValueObservation?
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
		window.setFrameAutosaveName("NeoNoto.WelcomeWindow")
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
		shellController.install(splitViewController)
		window.contentViewController = shellController

		window.toolbar = toolbarController.makeToolbar()
		updateEditorToolbar()
		splitViewController.splitView.setPosition(240, ofDividerAt: 0)
		window.center()
		updateWindowAppearance()
		themeObservation = Preferences.instance.observe(\.editorThemeName, options: [.new]) { [weak self] _, _ in
			self?.updateWindowAppearance()
		}
	}

	required init?(coder: NSCoder) { return nil }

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
	}

	private func setContentController(_ controller: NSViewController)
	{
		editorPanelController.setContentController(controller)
		splitViewController.view.layoutSubtreeIfNeeded()
	}

	func windowShouldClose(_ sender: NSWindow) -> Bool
	{
		if let document = session.activeDocument { document.close(); return false }
		return true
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
