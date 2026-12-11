import AppKit

/// A real document-less host: launching the app never creates an unsaved document.
final class WelcomeWindowController: NSWindowController, NSToolbarDelegate, NSWindowDelegate
{
	let splitViewController = NSSplitViewController()
	let recentFilesController = RecentFilesSidebarController()

	let session: DocumentSession
	private let welcomeController = NSViewController()
	let floatingPanelController = FloatingEditorPanelController()
	private let shellController = TranslucentWindowShellController()
	private var themeObservation: NSKeyValueObservation?

	init(session: DocumentSession)
	{
		self.session = session
		let window = DocumentWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 480),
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
		let sidebar = NSSplitViewItem(viewController: recentFilesController)
		sidebar.canCollapse = true
		sidebar.minimumThickness = 180
		sidebar.maximumThickness = 320
		sidebar.preferredThicknessFraction = 0.30
		sidebar.collapseBehavior = .preferResizingSiblingsWithFixedSplitView
		welcomeController.view = makeWelcomeView()
		floatingPanelController.documentProvider = { [weak self] in self?.session.activeDocument }
		floatingPanelController.setContentController(welcomeController)
		let content = NSSplitViewItem(viewController: floatingPanelController)
		content.minimumThickness = 304
		if #available(macOS 26.0, *) { content.automaticallyAdjustsSafeAreaInsets = true }
		splitViewController.addSplitViewItem(sidebar)
		splitViewController.addSplitViewItem(content)
		shellController.install(splitViewController)
		window.contentViewController = shellController

		let toolbar = ManagedToolbar(identifier: "Window.NativeEditorToolbar")
		toolbar.delegate = self
		toolbar.allowsUserCustomization = true
		toolbar.autosavesConfiguration = true
		toolbar.displayMode = .iconOnly
		window.toolbar = toolbar
		updateEditorToolbar()
		splitViewController.splitView.setPosition(240, ofDividerAt: 0)
		window.center()
		updateWindowAppearance()
		themeObservation = Preferences.instance.observe(\.editorThemeName, options: [.new]) { [weak self] _, _ in
			self?.updateWindowAppearance()
		}
	}

	required init?(coder: NSCoder) { return nil }

	func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier]
	{
		return [.init("Window.ToggleSidebar"), .flexibleSpace, .init("Editor.Indentation"), .init("Editor.Invisibles"), .init("Editor.GoToLine"), .print]
	}

	func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier]
	{
		return toolbarDefaultItemIdentifiers(toolbar) + [.init("Editor.LineNumbers"), .space]
	}

	func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem?
	{
		if identifier.rawValue == "Window.ToggleSidebar" {
			let item = NSToolbarItem(itemIdentifier: identifier)
			item.label = "Toggle Sidebar"
			item.toolTip = "Show or Hide Sidebar"
			item.image = NSImage(systemSymbolName: "sidebar.left", accessibilityDescription: "Toggle Sidebar")
			item.target = self
			item.action = #selector(toggleSidebar(_:))
			item.isBordered = true
			item.autovalidates = false
			return item
		}


		if identifier.rawValue == "Editor.Indentation" {
			let item = NSToolbarItem(itemIdentifier: identifier)
			item.label = "Indentation"
			let control = NSSegmentedControl()
			control.segmentCount = 2
			control.trackingMode = .momentary
			control.setImage(NSImage(systemSymbolName: "decrease.indent", accessibilityDescription: "Decrease Indentation"), forSegment: 0)
			control.setImage(NSImage(systemSymbolName: "increase.indent", accessibilityDescription: "Increase Indentation"), forSegment: 1)
			control.setToolTip("Decrease Indentation", forSegment: 0)
			control.setToolTip("Increase Indentation", forSegment: 1)
			control.target = self
			control.action = #selector(changeIndentation(_:))
			item.view = control
			item.autovalidates = false
			return item
		}
		let commands: [String: (String, String, Selector)] = [
			"Editor.Invisibles": ("eye", "Show Invisible Characters", #selector(toggleInvisibles(_:))),
			"Editor.GoToLine": ("arrow.right.to.line", "Go to Line", #selector(goToLine(_:))),
			"Editor.LineNumbers": ("list.number", "Line Numbers", #selector(toggleLineNumbers(_:)))
		]
		if let command = commands[identifier.rawValue] {
			let item = NSToolbarItem(itemIdentifier: identifier)
			item.label = command.1
			item.toolTip = command.1
			item.image = NSImage(systemSymbolName: command.0, accessibilityDescription: command.1)
			item.target = self
			item.action = command.2
			item.isBordered = true
			item.autovalidates = false
			return item
		}
		return nil
	}

	@IBAction private func changeIndentation(_ sender: NSSegmentedControl)
	{
		if sender.selectedSegment == 0 { session.activeDocument?.decreaseIndentation(sender) }
		else if sender.selectedSegment == 1 { session.activeDocument?.increaseIndentation(sender) }
	}

	@IBAction private func toggleInvisibles(_ sender: Any?) { session.activeDocument?.editorController?.toggleShowInvisibles(sender) }
	@IBAction private func goToLine(_ sender: Any?) { session.activeDocument?.editorController?.jumpToALine(sender) }
	@IBAction private func toggleLineNumbers(_ sender: Any?) { session.activeDocument?.editorController?.toggleLineNumbers(sender) }

	@IBAction func toggleSidebar(_ sender: Any?)
	{
		guard let sidebar = splitViewController.splitViewItems.first else { return }
		sidebar.isCollapsed.toggle()
		splitViewController.view.layoutSubtreeIfNeeded()
	}

	func showEditor(_ editor: DocumentEditorController)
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
		floatingPanelController.cardView.backgroundColor = theme.editorBackground
		floatingPanelController.cardView.needsDisplay = true
	}

	private func updateEditorToolbar()
	{
		floatingPanelController.refreshHeader()
		for item in window?.toolbar?.items ?? [] where item.itemIdentifier.rawValue.hasPrefix("Editor.") {
			item.isEnabled = session.activeDocument != nil
			(item.view as? NSControl)?.isEnabled = session.activeDocument != nil
		}
	}

	private func setContentController(_ controller: NSViewController)
	{
		floatingPanelController.setContentController(controller)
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

/// The split view shares one translucent surface, including the space around the editor card.
private final class TranslucentWindowShellController: NSViewController
{
	func install(_ splitController: NSSplitViewController)
	{
		let background = NSVisualEffectView()
		background.material = .sidebar
		background.blendingMode = .behindWindow
		background.autoresizingMask = [.width, .height]
		view = WindowShellView(materialView: background)
		let content: NSView
		if #available(macOS 26.0, *) {
			let glass = NSGlassEffectView()
			glass.style = .clear
			glass.cornerRadius = 0
			let glassContent = NSView()
			glass.contentView = glassContent
			background.addSubview(glass)
			pin(glass, to: background)
			pin(glassContent, to: glass)
			content = glassContent
		} else {
			content = background
		}
		addChild(splitController)
		content.addSubview(splitController.view)
		pin(splitController.view, to: content)
	}

	private func pin(_ child: NSView, to parent: NSView)
	{
		child.translatesAutoresizingMaskIntoConstraints = false
		NSLayoutConstraint.activate([
			child.leadingAnchor.constraint(equalTo: parent.leadingAnchor),
			child.trailingAnchor.constraint(equalTo: parent.trailingAnchor),
			child.topAnchor.constraint(equalTo: parent.topAnchor),
			child.bottomAnchor.constraint(equalTo: parent.bottomAnchor)
		])
	}
}

final class FloatingEditorPanelController: NSViewController
{
	let cardView = BackgroundView()
	let headerView = NSView()
	let titleField = NSTextField(labelWithString: "NeoNoto")
	let editedField = NSTextField(labelWithString: "")
	var documentProvider: () -> Document? = { nil }
	private var stateObservers: [NSObjectProtocol] = []
	private var presentedController: NSViewController?
	private var headerTopConstraint: NSLayoutConstraint?
	private var titleLeadingConstraint: NSLayoutConstraint?

	override func loadView()
	{
		view = NSView()
		cardView.wantsLayer = true
		cardView.layer?.cornerRadius = 10
		cardView.layer?.cornerCurve = .continuous
		cardView.layer?.masksToBounds = true
		cardView.translatesAutoresizingMaskIntoConstraints = false
		view.addSubview(cardView)
		configureHeader()
		NSLayoutConstraint.activate([
			cardView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 4),
			cardView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -4),
			cardView.topAnchor.constraint(equalTo: view.topAnchor, constant: 4),
			cardView.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -4)
		])
	}

	func setContentController(_ controller: NSViewController)
	{
		guard presentedController !== controller else { return }
		_ = view
		presentedController?.view.removeFromSuperview()
		presentedController?.removeFromParent()
		presentedController = controller
		addChild(controller)
		let content = controller.view
		content.translatesAutoresizingMaskIntoConstraints = false
		cardView.addSubview(content)
		NSLayoutConstraint.activate([
			content.leadingAnchor.constraint(equalTo: cardView.leadingAnchor),
			content.trailingAnchor.constraint(equalTo: cardView.trailingAnchor),
			content.topAnchor.constraint(equalTo: headerView.bottomAnchor),
			content.bottomAnchor.constraint(equalTo: cardView.bottomAnchor)
		])
		refreshHeader()
	}

	deinit { stateObservers.forEach(NotificationCenter.default.removeObserver) }

	private func configureHeader()
	{
		headerView.translatesAutoresizingMaskIntoConstraints = false
		cardView.addSubview(headerView)
		titleField.font = .systemFont(ofSize: 13, weight: .semibold)
		titleField.lineBreakMode = .byTruncatingMiddle
		titleField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
		editedField.font = .systemFont(ofSize: 10)
		editedField.textColor = .secondaryLabelColor
		let titleStack = NSStackView(views: [titleField, editedField])
		titleStack.orientation = .vertical
		titleStack.alignment = .leading
		titleStack.spacing = 1
		titleStack.translatesAutoresizingMaskIntoConstraints = false
		headerView.addSubview(titleStack)

		let headerTop = headerView.topAnchor.constraint(equalTo: cardView.topAnchor)
		let titleLeading = titleStack.leadingAnchor.constraint(equalTo: headerView.leadingAnchor, constant: 16)
		headerTopConstraint = headerTop
		titleLeadingConstraint = titleLeading
		NSLayoutConstraint.activate([
			headerView.leadingAnchor.constraint(equalTo: cardView.leadingAnchor),
			headerView.trailingAnchor.constraint(equalTo: cardView.trailingAnchor),
			headerTop,
			headerView.heightAnchor.constraint(equalToConstant: 48),
			titleLeading,
			titleStack.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),
			titleStack.trailingAnchor.constraint(lessThanOrEqualTo: headerView.trailingAnchor, constant: -16),
			titleStack.widthAnchor.constraint(lessThanOrEqualTo: headerView.widthAnchor, multiplier: 0.45),
		])
		for name in [DocumentSession.stateDidChange, RecentFilesSidebarController.historyDidChange] {
			stateObservers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
				self?.refreshHeader()
			})
		}
	}

	override func viewDidLayout()
	{
		super.viewDidLayout()
		let sharesWindowControls = cardView.convert(cardView.bounds, to: nil).minX < 168
		let needsSecondRow = sharesWindowControls && cardView.bounds.width < 440
		let top = needsSecondRow ? max(0, view.safeAreaInsets.top - 4) : 0
		let leading: CGFloat = sharesWindowControls && !needsSecondRow ? 168 : 16
		if headerTopConstraint?.constant != top { headerTopConstraint?.constant = top }
		if titleLeadingConstraint?.constant != leading { titleLeadingConstraint?.constant = leading }
	}

	func refreshHeader()
	{
		let document = documentProvider()
		titleField.stringValue = document?.displayName ?? "NeoNoto"
		titleField.toolTip = document?.fileURL?.path ?? titleField.stringValue
		editedField.stringValue = document?.isDocumentEdited == true ? "Edited" : ""
		editedField.isHidden = document?.isDocumentEdited != true
	}

}

private final class ShellSplitView: NSSplitView
{
	override var dividerColor: NSColor { .clear }
}


/// Keep the native window frame independent of the content's preferred fitting width.
private final class WindowShellView: NSView
{
	private let materialView: NSView
	private let materialWidth: NSLayoutConstraint
	private let materialHeight: NSLayoutConstraint

	init(materialView: NSView)
	{
		self.materialView = materialView
		materialWidth = materialView.widthAnchor.constraint(equalToConstant: 760)
		materialHeight = materialView.heightAnchor.constraint(equalToConstant: 480)
		super.init(frame: NSRect(x: 0, y: 0, width: 760, height: 480))
		autoresizingMask = [.width, .height]
		autoresizesSubviews = false
		materialView.translatesAutoresizingMaskIntoConstraints = false
		addSubview(materialView)
		NSLayoutConstraint.activate([materialWidth, materialHeight])
		resizeMaterial()
	}

	required init?(coder: NSCoder) { return nil }

	override func resizeSubviews(withOldSize oldSize: NSSize)
	{
		resizeMaterial()
	}

	override func layout()
	{
		resizeMaterial()
		super.layout()
	}

	private func resizeMaterial()
	{
		materialWidth.constant = bounds.width
		materialHeight.constant = bounds.height
		materialView.frame = bounds
	}
}
