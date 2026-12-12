import AppKit

/// A real document-less host: launching the app never creates an unsaved document.
final class WorkspaceWindowController: NSWindowController, NSWindowDelegate, NSDraggingDestination
{
	let splitViewController = NSSplitViewController()
	let filesSidebarController = FilesSidebarController()
	let rightInspectorController = RightInspectorController()
	var findSidebarController: FindReplaceSidebarController { rightInspectorController.findController }
	private(set) var filesSidebarItem: NSSplitViewItem!
	private(set) var editorSplitItem: NSSplitViewItem!
	private(set) var findSidebarItem: NSSplitViewItem!

	let session: DocumentSession
	private let welcomeController = NSViewController()
	let editorPanelController = EditorPanelController()
	private let shellController = TranslucentWindowShellController()
	private var themeObservation: NSKeyValueObservation?
	private var framePreferenceObservation: NSKeyValueObservation?
	private var filesSidebarCollapseObservation: NSKeyValueObservation?
	lazy var toolbarController = WorkspaceToolbarController(workspace: self)

	init(session: DocumentSession)
	{
		self.session = session
		let window = WorkspaceWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 480),
			styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
			backing: .buffered, defer: false)
		super.init(window: window)
		window.delegate = self
		window.registerForDraggedTypes([.fileURL])
		shouldCloseDocument = false
		window.tabbingMode = .disallowed
		window.title = "NeoNoto"
		window.toolbarStyle = .unified
		window.titleVisibility = .hidden
		window.titlebarAppearsTransparent = true
		window.titlebarSeparatorStyle = .none
		window.minSize = NSSize(width: 400, height: 300)
		window.isReleasedWhenClosed = false
		window.isRestorable = false
		window.isOpaque = false
		if Preferences.instance.remembersWindowFrame { window.setFrameAutosaveName("NeoNoto.WelcomeWindow") }
		splitViewController.splitView = ShellSplitView()
		splitViewController.splitView.isVertical = true
		splitViewController.splitView.dividerStyle = .thin
		let sidebar = NSSplitViewItem(viewController: filesSidebarController)
		sidebar.canCollapse = true
		sidebar.minimumThickness = 200
		sidebar.maximumThickness = 320
		sidebar.preferredThicknessFraction = 0.30
		sidebar.collapseBehavior = .preferResizingSiblingsWithFixedSplitView
		filesSidebarItem = sidebar
		welcomeController.view = makeWelcomeView()
		editorPanelController.documentProvider = { [weak self] in self?.session.activeDocument }
		editorPanelController.tabDocumentsProvider = { [weak self] in
			guard let self else { return [] }
			var result = self.session.documents.filter { !$0.isSessionClosed }
			for draft in self.session.recoveredDocuments where !draft.isSessionClosed && !result.contains(where: { $0 === draft }) {
				result.append(draft)
			}
			return result
		}
		editorPanelController.activateDocument = { [weak self] document in
			self?.session.activate(document)
		}
		editorPanelController.closeDocument = { [weak self] document in
			guard let self else { return }
			if self.session.documents.contains(where: { $0 === document }) {
				self.session.requestClose(document)
			} else {
				self.session.requestDeleteDraft(document)
			}
		}
		editorPanelController.newDocumentHandler = {
			NSDocumentController.shared.newDocument(nil)
		}
		editorPanelController.setContentController(welcomeController)
		let content = NSSplitViewItem(viewController: editorPanelController)
		content.minimumThickness = 400
		editorSplitItem = content
		if #available(macOS 26.0, *) { content.automaticallyAdjustsSafeAreaInsets = true }
		splitViewController.addSplitViewItem(sidebar)
		splitViewController.addSplitViewItem(content)
		rightInspectorController.documentProvider = { [weak self] in self?.session.activeDocument }
		rightInspectorController.editorProvider = { [weak self] in self?.session.activeDocument?.editorController?.textView }
		rightInspectorController.closeHandler = { [weak self] in self?.toggleFindSidebar(nil) }
		let findSidebar = NSSplitViewItem(viewController: rightInspectorController)
		findSidebar.canCollapse = true
		findSidebar.minimumThickness = 260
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
		autoCollapseSidebarsIfNeeded(animated: false)
		updateWindowAppearance()
		filesSidebarCollapseObservation = sidebar.observe(\.isCollapsed, options: [.initial, .new]) { [weak self] item, _ in
			let collapsed = item.isCollapsed
			if Thread.isMainThread {
				MainActor.assumeIsolated {
					guard let self else { return }
					self.editorPanelController.setTabBarMode(collapsed, animated: self.shouldAnimateTransitions)
				}
			} else {
				Task { @MainActor [weak self] in
					guard let self else { return }
					self.editorPanelController.setTabBarMode(collapsed, animated: self.shouldAnimateTransitions)
				}
			}
		}
		framePreferenceObservation = Preferences.instance.observe(\.remembersWindowFrame, options: [.new]) { [weak window] pref, _ in
			window?.setFrameAutosaveName(pref.remembersWindowFrame ? "NeoNoto.WelcomeWindow" : "")
		}
		themeObservation = Preferences.instance.observe(\.editorThemeName, options: [.new]) { [weak self] _, _ in
			self?.updateWindowAppearance()
		}
	}

	required init?(coder: NSCoder) { return nil }

	func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation
	{
		let urls = WorkspaceFileDrop.supportedURLs(sender.draggingPasteboard)
		sender.numberOfValidItemsForDrop = urls.count
		return !urls.isEmpty && sender.draggingSourceOperationMask.contains(.copy) ? .copy : []
	}

	func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { draggingEntered(sender) }
	func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { !draggingEntered(sender).isEmpty }
	func performDragOperation(_ sender: NSDraggingInfo) -> Bool { openDroppedFiles(from: sender.draggingPasteboard) }

	@discardableResult
	func openDroppedFiles(from pasteboard: NSPasteboard) -> Bool
	{
		let urls = WorkspaceFileDrop.supportedURLs(pasteboard)
		guard !urls.isEmpty else { return false }
		openDroppedURLs(urls[...])
		return true
	}

	private func openDroppedURLs(_ urls: ArraySlice<URL>)
	{
		guard let url = urls.first else { return }
		// Use the native document controller for encoding, errors, recent history, and URL reuse.
		NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { [weak self] _, _, error in
			if let error = error { NSApp.presentError(error) }
			self?.openDroppedURLs(urls.dropFirst())
		}
	}

	func minimumWidthForOpenPanels(leftCollapsed: Bool? = nil, rightCollapsed: Bool? = nil) -> CGFloat
	{
		guard let filesSidebarItem, let editorSplitItem, let findSidebarItem else { return 400 }
		let leftIsCollapsed = leftCollapsed ?? filesSidebarItem.isCollapsed
		let rightIsCollapsed = rightCollapsed ?? findSidebarItem.isCollapsed
		let left = leftIsCollapsed ? 0 : filesSidebarItem.minimumThickness
		let center = editorSplitItem.minimumThickness
		let right = rightIsCollapsed ? 0 : findSidebarItem.minimumThickness
		let dividerCount = (leftIsCollapsed ? 0 : 1) + (rightIsCollapsed ? 0 : 1)
		let dividers = CGFloat(dividerCount) * splitViewController.splitView.dividerThickness
		return max(400, left + center + right + dividers)
	}

	func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize
	{
		let minEditorWidth = editorSplitItem?.minimumThickness ?? 400
		return NSSize(width: max(frameSize.width, minEditorWidth), height: max(frameSize.height, 300))
	}

	func windowDidResize(_ notification: Notification)
	{
		autoCollapseSidebarsIfNeeded(animated: false)
		toolbarController.updatePanelAlignment()
	}

	private var isAutoCollapsingSidebars = false

	func autoCollapseSidebarsIfNeeded(animated: Bool = false)
	{
		guard !isAutoCollapsingSidebars,
			  let window,
			  let filesSidebarItem,
			  let findSidebarItem else { return }
		let availableWidth = window.contentView?.bounds.width ?? window.frame.width
		guard availableWidth > 0 else { return }

		var collapseRight = false
		var collapseLeft = false

		if !findSidebarItem.isCollapsed && availableWidth < minimumWidthForOpenPanels() {
			collapseRight = true
		}
		let rightAfterStep = collapseRight ? true : findSidebarItem.isCollapsed
		if !filesSidebarItem.isCollapsed && availableWidth < minimumWidthForOpenPanels(leftCollapsed: false, rightCollapsed: rightAfterStep) {
			collapseLeft = true
		}

		guard collapseRight || collapseLeft else { return }
		isAutoCollapsingSidebars = true
		defer { isAutoCollapsingSidebars = false }

		if collapseRight {
			window.makeFirstResponder(session.activeDocument?.editorController?.textView)
		}
		if animated && shouldAnimateTransitions {
			NSAnimationContext.runAnimationGroup { context in
				context.duration = 0.22
				context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
				context.allowsImplicitAnimation = true
				if collapseRight { findSidebarItem.animator().isCollapsed = true }
				if collapseLeft { filesSidebarItem.animator().isCollapsed = true }
				splitViewController.view.layoutSubtreeIfNeeded()
				toolbarController.updatePanelAlignment()
			}
		} else {
			if collapseRight { findSidebarItem.isCollapsed = true }
			if collapseLeft { filesSidebarItem.isCollapsed = true }
			splitViewController.view.layoutSubtreeIfNeeded()
			toolbarController.updatePanelAlignment()
		}
	}

	private var shouldAnimateTransitions: Bool
	{
		!NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
			&& ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
	}

	private func setSidebarCollapsed(_ item: NSSplitViewItem, collapsed: Bool)
	{
		guard item.isCollapsed != collapsed else { return }
		let isOpening = !collapsed
		let otherSidebar: NSSplitViewItem? = (item === filesSidebarItem) ? findSidebarItem : (item === findSidebarItem ? filesSidebarItem : nil)
		var shouldCollapseOther = false
		var targetWindowFrame: NSRect?

		if isOpening, let window = window {
			let neededWidth = minimumWidthForOpenPanels(
				leftCollapsed: item === filesSidebarItem ? false : filesSidebarItem.isCollapsed,
				rightCollapsed: item === findSidebarItem ? false : findSidebarItem.isCollapsed
			)
			if window.frame.width < neededWidth {
				if let other = otherSidebar, !other.isCollapsed {
					shouldCollapseOther = true
				}
				let widthAfterSwap = minimumWidthForOpenPanels(
					leftCollapsed: item === filesSidebarItem ? false : (shouldCollapseOther ? true : filesSidebarItem.isCollapsed),
					rightCollapsed: item === findSidebarItem ? false : (shouldCollapseOther ? true : findSidebarItem.isCollapsed)
				)
				if window.frame.width < widthAfterSwap {
					var frame = window.frame
					let maxScreenWidth = window.screen?.visibleFrame.width ?? widthAfterSwap
					frame.size.width = min(max(frame.size.width, widthAfterSwap), maxScreenWidth)
					if let visible = window.screen?.visibleFrame, frame.maxX > visible.maxX {
						frame.origin.x = max(visible.minX, visible.maxX - frame.size.width)
					}
					targetWindowFrame = frame
				}
			}
		}

		if shouldAnimateTransitions {
			NSAnimationContext.runAnimationGroup({ context in
				context.duration = 0.22
				context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
				context.allowsImplicitAnimation = true
				if let frame = targetWindowFrame {
					window?.animator().setFrame(frame, display: true)
				}
				if shouldCollapseOther, let other = otherSidebar {
					other.animator().isCollapsed = true
				}
				item.animator().isCollapsed = collapsed
				splitViewController.view.layoutSubtreeIfNeeded()
				toolbarController.updatePanelAlignment()
			}, completionHandler: { [weak self] in
				Task { @MainActor in
					self?.splitViewController.view.layoutSubtreeIfNeeded()
					self?.toolbarController.updatePanelAlignment()
				}
			})
		} else {
			if let frame = targetWindowFrame {
				window?.setFrame(frame, display: true)
			}
			if shouldCollapseOther, let other = otherSidebar {
				other.isCollapsed = true
			}
			item.isCollapsed = collapsed
			splitViewController.view.layoutSubtreeIfNeeded()
			toolbarController.updatePanelAlignment()
		}
	}

	@IBAction func toggleFindSidebar(_ sender: Any?)
	{
		if !findSidebarItem.isCollapsed {
			window?.makeFirstResponder(session.activeDocument?.editorController?.textView)
		}
		setSidebarCollapsed(findSidebarItem, collapsed: !findSidebarItem.isCollapsed)
	}

	func showFindSidebar(replace: Bool = false)
	{
		rightInspectorController.selectTab(.find)
		setSidebarCollapsed(findSidebarItem, collapsed: false)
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
		setSidebarCollapsed(sidebar, collapsed: !sidebar.isCollapsed)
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
		filesSidebarController.fileIconIsLight = name == .aqua
		editorPanelController.fileIconIsLight = name == .aqua
		if window?.appearance?.name != name { window?.appearance = NSAppearance(named: name) }
		window?.backgroundColor = .clear
		shellController.applyThemeTint(theme)
		editorPanelController.applyThemeTint(theme)
		editorPanelController.cardView.backgroundColor = theme.editorBackground
		editorPanelController.cardView.applyResolvedCornerRadius()
		editorPanelController.cardView.needsDisplay = true
	}

	private func updateEditorToolbar()
	{
		editorPanelController.refreshHeader()
		toolbarController.updateState()
		rightInspectorController.updateContext()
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
