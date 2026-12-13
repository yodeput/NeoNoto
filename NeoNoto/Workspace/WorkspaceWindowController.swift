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

	weak var session: DocumentSession?
	let welcomeController = WelcomeViewController()
	let editorPanelController = EditorPanelController()
	private let shellController = TranslucentWindowShellController()
	private var themeObservation: NSKeyValueObservation?
	private var framePreferenceObservation: NSKeyValueObservation?
	private var filesSidebarCollapseObservation: NSKeyValueObservation?
	private weak var activeExpandedEditor: EditorViewController?
	private var userManuallyResizedHeight = false
	private var liveResizeInitialHeight: CGFloat?
	lazy var toolbarController = WorkspaceToolbarController(workspace: self)
	lazy var quickOpenController = QuickOpenPanelController(workspace: self)

	init(session: DocumentSession)
	{
		self.session = session
		let window = WorkspaceWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 700),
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
		window.minSize = NSSize(width: 800, height: 700)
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
		sidebar.preferredThicknessFraction = 0.22
		sidebar.collapseBehavior = .preferResizingSiblingsWithFixedSplitView
		filesSidebarItem = sidebar
		welcomeController.recentURLs = { [weak self] in
			self?.filesSidebarController.recentURLs() ?? NSDocumentController.shared.recentDocumentURLs
		}
		welcomeController.openURL = { [weak self] url in
			self?.filesSidebarController.openURL(url)
		}
		welcomeController.newDocument = {
			NSDocumentController.shared.newDocument(nil)
		}
		welcomeController.openDocument = {
			NSDocumentController.shared.openDocument(nil)
		}
		welcomeController.newMarkdownDocument = { [weak self] in
			self?.createNewMarkdownDocument()
		}
		welcomeController.newFromClipboard = { [weak self] in
			self?.createNewDocumentFromClipboard()
		}
		editorPanelController.documentProvider = { [weak self] in self?.session?.activeDocument }
		editorPanelController.tabDocumentsProvider = { [weak self] in
			guard let self, let session = self.session else { return [] }
			var result = session.documents.filter { !$0.isSessionClosed }
			for draft in session.recoveredDocuments where draft.fileURL == nil && !draft.isSessionClosed && !result.contains(where: { $0 === draft }) {
				result.append(draft)
			}
			return result
		}
		editorPanelController.activateDocument = { [weak self] document in
			self?.session?.activate(document)
		}
		editorPanelController.closeDocument = { [weak self] document in
			self?.session?.requestClose(document)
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
		rightInspectorController.documentProvider = { [weak self] in self?.session?.activeDocument }
		rightInspectorController.editorProvider = { [weak self] in self?.session?.activeDocument?.editorController?.textView }
		rightInspectorController.documentsProvider = { [weak self] in
			guard let self, let session = self.session else { return [] }
			var result = session.documents.filter { !$0.isSessionClosed }
			for draft in session.recoveredDocuments where draft.fileURL == nil && !draft.isSessionClosed && !result.contains(where: { $0 === draft }) {
				result.append(draft)
			}
			return result
		}
		rightInspectorController.activateDocumentHandler = { [weak self] document in
			self?.session?.activate(document)
		}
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
		installQuickOpenMenuItemsIfNeeded()
		updateEditorToolbar()
		splitViewController.splitView.setPosition(208, ofDividerAt: 0)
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
		let valid = !urls.isEmpty && sender.draggingSourceOperationMask.contains(.copy)
		if session?.activeDocument == nil { welcomeController.setDropHighlighted(valid) }
		return valid ? .copy : []
	}

	func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { draggingEntered(sender) }
	func draggingExited(_ sender: NSDraggingInfo?) { welcomeController.setDropHighlighted(false) }
	func draggingEnded(_ sender: NSDraggingInfo) { welcomeController.setDropHighlighted(false) }
	func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { !draggingEntered(sender).isEmpty }
	func performDragOperation(_ sender: NSDraggingInfo) -> Bool
	{
		welcomeController.setDropHighlighted(false)
		return openDroppedFiles(from: sender.draggingPasteboard)
	}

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
		let minWidth = max(800, editorSplitItem?.minimumThickness ?? 400)
		return NSSize(width: max(frameSize.width, minWidth), height: max(frameSize.height, 700))
	}

	func windowWillStartLiveResize(_ notification: Notification)
	{
		liveResizeInitialHeight = window?.frame.height
	}

	func windowDidEndLiveResize(_ notification: Notification)
	{
		if let initialHeight = liveResizeInitialHeight,
		   let currentHeight = window?.frame.height,
		   abs(currentHeight - initialHeight) > 1
		{
			userManuallyResizedHeight = true
		}
		liveResizeInitialHeight = nil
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
			window.makeFirstResponder(session?.activeDocument?.editorController?.textView)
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
			window?.makeFirstResponder(session?.activeDocument?.editorController?.textView)
		}
		setSidebarCollapsed(findSidebarItem, collapsed: !findSidebarItem.isCollapsed)
	}

	func showFindSidebar(replace: Bool = false)
	{
		rightInspectorController.selectTab(.find)
		setSidebarCollapsed(findSidebarItem, collapsed: false)
		findSidebarController.focus(replace: replace)
	}

	@IBAction func showQuickOpen(_ sender: Any?)
	{
		quickOpenController.present(initialQuery: "", relativeTo: window)
	}

	@IBAction func showCommandPalette(_ sender: Any?)
	{
		quickOpenController.present(initialQuery: ">", relativeTo: window)
	}

	private func installQuickOpenMenuItemsIfNeeded()
	{
		guard let mainMenu = NSApp?.mainMenu else { return }
		if let fileMenu = mainMenu.items.first(where: { $0.title == "File" })?.submenu,
		   !fileMenu.items.contains(where: { $0.action == #selector(showQuickOpen(_:)) })
		{
			// Move Print… off ⌘P to ⌥⌘P so ⌘P opens Quick Open cleanly.
			if let printItem = fileMenu.items.first(where: { $0.action == #selector(NSDocument.printDocument(_:)) }),
			   printItem.keyEquivalent.lowercased() == "p" && printItem.keyEquivalentModifierMask == [.command]
			{
				printItem.keyEquivalentModifierMask = [.command, .option]
			}
			let quickOpen = NSMenuItem(title: "Quick Open…", action: #selector(showQuickOpen(_:)), keyEquivalent: "p")
			quickOpen.keyEquivalentModifierMask = [.command]
			let insertIndex = fileMenu.items.firstIndex(where: { $0.action == #selector(NSDocumentController.openDocument(_:)) }).map { $0 + 1 } ?? 0
			fileMenu.insertItem(quickOpen, at: insertIndex)
		}
		if let viewMenu = mainMenu.items.first(where: { $0.title == "View" })?.submenu,
		   !viewMenu.items.contains(where: { $0.action == #selector(showCommandPalette(_:)) })
		{
			let palette = NSMenuItem(title: "Command Palette…", action: #selector(showCommandPalette(_:)), keyEquivalent: "P")
			palette.keyEquivalentModifierMask = [.command, .shift]
			viewMenu.insertItem(NSMenuItem.separator(), at: 0)
			viewMenu.insertItem(palette, at: 0)
		}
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
		if activeExpandedEditor !== editor {
			activeExpandedEditor = editor
			userManuallyResizedHeight = false
		}
		editor.onContentDidGrow = { [weak self, weak editor] in
			guard let self, let editor,
			      self.activeExpandedEditor === editor,
			      !self.userManuallyResizedHeight else { return }
			self.expandWindowHeightToFitIfNeeded(editor, animated: false)
		}
		setContentController(editor)
		editor.restoreViewState()
		expandWindowHeightToFitIfNeeded(editor, animated: shouldAnimateTransitions)
		window?.makeFirstResponder(editor.textView)
		updateEditorToolbar()
	}

	func expandWindowHeightToFitIfNeeded(_ editor: EditorViewController, animated: Bool = false)
	{
		guard let window,
		      !window.styleMask.contains(.fullScreen),
		      !window.isZoomed,
		      !window.inLiveResize,
		      !userManuallyResizedHeight,
		      let textView = editor.textView,
		      let scrollView = textView.enclosingScrollView,
		      let layoutManager = textView.layoutManager,
		      let textContainer = textView.textContainer else { return }

		let visibleViewportHeight = scrollView.contentView.bounds.height
			- scrollView.contentView.contentInsets.top
			- scrollView.contentView.contentInsets.bottom
		guard visibleViewportHeight > 0 else { return }

		let visibleFrame = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame
		let screenMargin: CGFloat = 24
		let maxHeight: CGFloat
		if let visibleFrame {
			maxHeight = max(window.minSize.height, visibleFrame.height - screenMargin)
		} else {
			maxHeight = 1400
		}

		let delta: CGFloat
		let textLength = (textView.string as NSString).length
		if textLength > 20_000 {
			delta = maxHeight - window.frame.height
		} else {
			layoutManager.ensureLayout(for: textContainer)
			let usedHeight = layoutManager.usedRect(for: textContainer).height
			let neededHeight = usedHeight + textView.textContainerInset.height * 2 + 24
			delta = ceil(neededHeight - visibleViewportHeight)
		}

		guard delta > 2 else { return }

		let targetHeight = min(maxHeight, window.frame.height + delta)
		guard targetHeight > window.frame.height + 1 else { return }

		var frame = window.frame
		let topY = frame.maxY
		frame.size.height = targetHeight
		frame.origin.y = topY - targetHeight

		if let visibleFrame {
			let edgeInset: CGFloat = 12
			if frame.minY < visibleFrame.minY + edgeInset {
				frame.origin.y = visibleFrame.minY + edgeInset
			}
			if frame.maxY > visibleFrame.maxY - edgeInset {
				frame.origin.y = max(visibleFrame.minY + edgeInset, visibleFrame.maxY - edgeInset - frame.size.height)
			}
		}

		window.setFrame(frame, display: true, animate: animated && shouldAnimateTransitions)
	}

	func showWelcome()
	{
		activeExpandedEditor = nil
		userManuallyResizedHeight = false
		setContentController(welcomeController)
		welcomeController.refreshRecentFiles()
		if !findSidebarItem.isCollapsed {
			setSidebarCollapsed(findSidebarItem, collapsed: true)
		}
		window?.title = "NeoNoto"
		window?.representedURL = nil
		window?.isDocumentEdited = false
		updateWindowAppearance()
		updateEditorToolbar()
	}

	private func createNewMarkdownDocument()
	{
		guard let doc = (try? NSDocumentController.shared.openUntitledDocumentAndDisplay(true)) as? Document else { return }
		let editor = doc.prepareEditor().textView
		editor?.insertText("# Untitled\n\n", replacementRange: NSRange(location: 0, length: 0))
		editor?.setSelectedRange(NSRange(location: 2, length: 8))
	}

	private func createNewDocumentFromClipboard()
	{
		guard let doc = (try? NSDocumentController.shared.openUntitledDocumentAndDisplay(true)) as? Document else { return }
		if let text = NSPasteboard.general.string(forType: .string), !text.isEmpty {
			doc.prepareEditor().textView?.insertText(text, replacementRange: NSRange(location: 0, length: 0))
		}
	}

	func updateWindowAppearance()
	{
		let theme = Preferences.instance.editorTheme
		let name: NSAppearance.Name = theme.editorBackground.isDarkColor ? .darkAqua : .aqua
		filesSidebarController.fileIconIsLight = name == .aqua
		editorPanelController.fileIconIsLight = name == .aqua
		welcomeController.fileIconIsLight = name == .aqua
		if window?.appearance?.name != name { window?.appearance = NSAppearance(named: name) }
		window?.backgroundColor = .clear
		shellController.applyThemeTint(theme)
		editorPanelController.applyThemeTint(theme)
		editorPanelController.cardView.backgroundColor = theme.editorBackground
		editorPanelController.syncFloatingCardElevation()
		editorPanelController.cardView.needsDisplay = true
		welcomeController.refreshAppearance()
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
		do { try session?.prepareToCloseWindow() }
		catch { NSApp.presentError(error); return false }
		return true
	}

	func windowWillClose(_ notification: Notification)
	{
		if session === DocumentSession.shared { (NSApp.delegate as? AppDelegate)?.workspaceDidClose() }
	}
}

@MainActor
final class WelcomeViewController: NSViewController
{
	var recentURLs: () -> [URL] = { NSDocumentController.shared.recentDocumentURLs }
	var openURL: (URL) -> Void = { _ in }
	var newDocument: () -> Void = {}
	var openDocument: () -> Void = {}
	var newMarkdownDocument: () -> Void = {}
	var newFromClipboard: () -> Void = {}
	var fileIconIsLight: Bool? {
		didSet {
			guard fileIconIsLight != oldValue else { return }
			refreshRecentFiles()
		}
	}

	private let dropOverlay = NSView()
	private let recentSection = NSStackView()
	private let recentListStack = NSStackView()
	private var observers: [NSObjectProtocol] = []

	override func loadView()
	{
		view = NSView()

		dropOverlay.wantsLayer = true
		dropOverlay.layer?.cornerRadius = 10
		dropOverlay.layer?.cornerCurve = .continuous
		dropOverlay.layer?.borderWidth = 1.5
		dropOverlay.isHidden = true
		dropOverlay.translatesAutoresizingMaskIntoConstraints = false
		view.addSubview(dropOverlay)

		let appIconView = NSImageView()
		appIconView.image = NSImage(named: NSImage.applicationIconName) ?? NSApp.applicationIconImage
		appIconView.imageScaling = .scaleProportionallyUpOrDown
		appIconView.translatesAutoresizingMaskIntoConstraints = false

		let title = NSTextField(labelWithString: "Welcome to NeoNoto")
		title.font = .systemFont(ofSize: 21, weight: .semibold)
		title.alignment = .center

		let detail = NSTextField(wrappingLabelWithString: "Create a new document, or drop a text file here.")
		detail.font = .systemFont(ofSize: 13)
		detail.textColor = .secondaryLabelColor
		detail.alignment = .center

		let newButton = NSButton(title: "New Document", target: self, action: #selector(newDocumentClicked(_:)))
		newButton.image = NSImage(systemSymbolName: "doc.badge.plus", accessibilityDescription: nil)?
			.withSymbolConfiguration(.init(pointSize: 13, weight: .medium))
		newButton.imagePosition = .imageLeading
		newButton.bezelStyle = .rounded
		newButton.controlSize = .large
		newButton.bezelColor = .controlAccentColor
		newButton.toolTip = "New Document (⌘N)"

		let openButton = NSButton(title: "Open…", target: self, action: #selector(openDocumentClicked(_:)))
		openButton.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)?
			.withSymbolConfiguration(.init(pointSize: 13, weight: .medium))
		openButton.imagePosition = .imageLeading
		openButton.bezelStyle = .rounded
		openButton.controlSize = .large
		openButton.toolTip = "Open… (⌘O)"

		let primaryButtons = NSStackView(views: [newButton, openButton])
		primaryButtons.orientation = .horizontal
		primaryButtons.spacing = 10

		let markdownBtn = quickActionButton(title: "New Markdown", symbol: "text.document", action: #selector(newMarkdownClicked(_:)))
		let clipboardBtn = quickActionButton(title: "New from Clipboard", symbol: "doc.on.clipboard", action: #selector(newFromClipboardClicked(_:)))
		let quickRow = NSStackView(views: [markdownBtn, clipboardBtn])
		quickRow.orientation = .horizontal
		quickRow.spacing = 8

		let recentHeader = NSTextField(labelWithString: "RECENT")
		recentHeader.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
		recentHeader.textColor = .secondaryLabelColor

		recentListStack.orientation = .vertical
		recentListStack.alignment = .leading
		recentListStack.spacing = 2

		recentSection.orientation = .vertical
		recentSection.alignment = .leading
		recentSection.spacing = 6
		recentSection.addArrangedSubview(recentHeader)
		recentSection.addArrangedSubview(recentListStack)
		recentSection.isHidden = true
		recentSection.translatesAutoresizingMaskIntoConstraints = false

		let hints = NSTextField(labelWithString: "⌘N New   ·   ⌘O Open   ·   Drop files anywhere")
		hints.font = .systemFont(ofSize: 11)
		hints.textColor = .tertiaryLabelColor
		hints.alignment = .center

		let stack = NSStackView(views: [appIconView, title, detail, primaryButtons, quickRow, recentSection, hints])
		stack.orientation = .vertical
		stack.alignment = .centerX
		stack.spacing = 10
		stack.setCustomSpacing(12, after: appIconView)
		stack.setCustomSpacing(4, after: title)
		stack.setCustomSpacing(18, after: detail)
		stack.setCustomSpacing(10, after: primaryButtons)
		stack.setCustomSpacing(18, after: quickRow)
		stack.setCustomSpacing(18, after: recentSection)
		stack.translatesAutoresizingMaskIntoConstraints = false
		view.addSubview(stack)

		NSLayoutConstraint.activate([
			dropOverlay.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
			dropOverlay.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
			dropOverlay.topAnchor.constraint(equalTo: view.topAnchor, constant: 14),
			dropOverlay.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -14),
			appIconView.widthAnchor.constraint(equalToConstant: 64),
			appIconView.heightAnchor.constraint(equalToConstant: 64),
			recentSection.widthAnchor.constraint(equalToConstant: 300),
			recentListStack.widthAnchor.constraint(equalTo: recentSection.widthAnchor),
			stack.centerXAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerXAnchor),
			stack.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerYAnchor),
			stack.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 24),
			stack.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -24),
		])

		refreshAppearance()
		refreshRecentFiles()
	}

	override func viewDidLoad()
	{
		super.viewDidLoad()
		for name in [FilesSidebarController.historyDidChange, NSWindow.didBecomeKeyNotification] {
			observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
				Task { @MainActor [weak self] in self?.refreshRecentFiles() }
			})
		}
	}

	deinit { observers.forEach(NotificationCenter.default.removeObserver) }

	private func quickActionButton(title: String, symbol: String, action: Selector) -> NSButton
	{
		let button = NSButton(title: title, target: self, action: action)
		button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)?
			.withSymbolConfiguration(.init(pointSize: 11, weight: .medium))
		button.imagePosition = .imageLeading
		button.bezelStyle = .recessed
		button.controlSize = .small
		button.font = .systemFont(ofSize: 12, weight: .medium)
		button.contentTintColor = .secondaryLabelColor
		return button
	}

	func setDropHighlighted(_ highlighted: Bool)
	{
		guard isViewLoaded else { return }
		dropOverlay.isHidden = !highlighted
		if highlighted { refreshAppearance() }
	}

	func refreshAppearance()
	{
		guard isViewLoaded else { return }
		view.effectiveAppearance.performAsCurrentDrawingAppearance {
			dropOverlay.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.06).cgColor
			dropOverlay.layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.55).cgColor
		}
	}

	func refreshRecentFiles()
	{
		guard isViewLoaded else { return }
		for arranged in recentListStack.arrangedSubviews {
			recentListStack.removeArrangedSubview(arranged)
			arranged.removeFromSuperview()
		}
		let urls = Array(recentURLs().prefix(4))
		recentSection.isHidden = urls.isEmpty
		let isLight = fileIconIsLight ?? (view.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) != .darkAqua)
		for url in urls {
			let row = WelcomeRecentFileButton(url: url, isLight: isLight) { [weak self] in
				self?.openURL(url)
			}
			recentListStack.addArrangedSubview(row)
			row.widthAnchor.constraint(equalTo: recentListStack.widthAnchor).isActive = true
		}
	}

	@objc private func newDocumentClicked(_ sender: Any?) { newDocument() }
	@objc private func openDocumentClicked(_ sender: Any?) { openDocument() }
	@objc private func newMarkdownClicked(_ sender: Any?) { newMarkdownDocument() }
	@objc private func newFromClipboardClicked(_ sender: Any?) { newFromClipboard() }
}

@MainActor
private final class WelcomeRecentFileButton: NSView
{
	private let onOpen: () -> Void
	private var isHovered = false
	private var trackingArea: NSTrackingArea?

	init(url: URL, isLight: Bool, onOpen: @escaping () -> Void)
	{
		self.onOpen = onOpen
		super.init(frame: .zero)
		wantsLayer = true
		layer?.cornerRadius = 6
		layer?.cornerCurve = .continuous
		translatesAutoresizingMaskIntoConstraints = false
		toolTip = url.path

		let icon = NSImageView()
		let artwork = FileIconProvider.image(for: url, isLight: isLight)
		icon.image = artwork ?? NSImage(systemSymbolName: "doc.text", accessibilityDescription: nil)
		icon.contentTintColor = artwork != nil ? FileIconProvider.tintColor(for: url, isLight: isLight) : .controlAccentColor
		icon.translatesAutoresizingMaskIntoConstraints = false

		let name = NSTextField(labelWithString: FileManager.default.displayName(atPath: url.path))
		name.font = .systemFont(ofSize: 12, weight: .medium)
		name.lineBreakMode = .byTruncatingMiddle
		name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
		name.translatesAutoresizingMaskIntoConstraints = false

		let folderPath = (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
		let folder = NSTextField(labelWithString: folderPath)
		folder.font = .systemFont(ofSize: 11)
		folder.textColor = .tertiaryLabelColor
		folder.lineBreakMode = .byTruncatingHead
		folder.setContentCompressionResistancePriority(.fittingSizeCompression, for: .horizontal)
		folder.translatesAutoresizingMaskIntoConstraints = false

		addSubview(icon)
		addSubview(name)
		addSubview(folder)
		NSLayoutConstraint.activate([
			heightAnchor.constraint(equalToConstant: 26),
			icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
			icon.centerYAnchor.constraint(equalTo: centerYAnchor),
			icon.widthAnchor.constraint(equalToConstant: 15),
			icon.heightAnchor.constraint(equalToConstant: 15),
			name.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 7),
			name.centerYAnchor.constraint(equalTo: centerYAnchor),
			folder.leadingAnchor.constraint(greaterThanOrEqualTo: name.trailingAnchor, constant: 10),
			folder.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
			folder.centerYAnchor.constraint(equalTo: centerYAnchor),
		])
	}

	required init?(coder: NSCoder) { return nil }

	override func updateTrackingAreas()
	{
		super.updateTrackingAreas()
		if let area = trackingArea { removeTrackingArea(area) }
		let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
		addTrackingArea(area)
		trackingArea = area
	}

	override func mouseEntered(with event: NSEvent)
	{
		super.mouseEntered(with: event)
		isHovered = true
		updateHoverBackground()
	}

	override func mouseExited(with event: NSEvent)
	{
		super.mouseExited(with: event)
		isHovered = false
		updateHoverBackground()
	}

	override func mouseUp(with event: NSEvent)
	{
		let point = convert(event.locationInWindow, from: nil)
		if bounds.contains(point) { onOpen() }
	}

	private func updateHoverBackground()
	{
		effectiveAppearance.performAsCurrentDrawingAppearance {
			layer?.backgroundColor = isHovered ? NSColor.labelColor.withAlphaComponent(0.08).cgColor : NSColor.clear.cgColor
		}
	}
}

struct QuickOpenItem
{
	enum Kind
	{
		case openDocument(Document)
		case recentFile(URL)
		case outlineSymbol(OutlineItem, Document)
		case goToLine(Int)
		case command(() -> Void)
	}

	let title: String
	let subtitle: String
	let symbolName: String
	let shortcut: String
	let kind: Kind

	/// Case-insensitive subsequence fuzzy scorer. Returns nil when query does not match target.
	static func fuzzyScore(query: String, target: String) -> Int?
	{
		let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !trimmed.isEmpty else { return 0 }
		let q = Array(trimmed.lowercased())
		let t = Array(target.lowercased())
		guard q.count <= t.count else { return nil }
		if q == t { return 1000 }

		var score = 0
		var tIndex = 0
		var consecutive = 0
		for qChar in q {
			var matched = false
			while tIndex < t.count {
				if t[tIndex] == qChar {
					score += 10
					if tIndex == 0 {
						score += 60
					} else {
						let prev = t[tIndex - 1]
						if prev == " " || prev == "/" || prev == "_" || prev == "-" || prev == "." {
							score += 40
						}
					}
					consecutive += 1
					score += consecutive * 15
					tIndex += 1
					matched = true
					break
				} else {
					consecutive = 0
					score -= 1
					tIndex += 1
				}
			}
			if !matched { return nil }
		}
		if target.lowercased().hasPrefix(trimmed.lowercased()) {
			score += 200
		}
		return score - (t.count - q.count)
	}
}

private final class QuickOpenPanel: NSPanel
{
	override var canBecomeKey: Bool { true }
	override var canBecomeMain: Bool { false }
}

@MainActor
final class QuickOpenPanelController: NSWindowController, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate
{
	private unowned let workspace: WorkspaceWindowController
	let searchField = NSTextField()
	let tableView = NSTableView()
	private let emptyLabel = NSTextField(labelWithString: "No matching items")
	private(set) var items: [QuickOpenItem] = []

	init(workspace: WorkspaceWindowController)
	{
		self.workspace = workspace
		let panel = QuickOpenPanel(
			contentRect: NSRect(x: 0, y: 0, width: 520, height: 340),
			styleMask: [.borderless, .nonactivatingPanel],
			backing: .buffered,
			defer: true
		)
		panel.level = .floating
		panel.isOpaque = false
		panel.backgroundColor = .clear
		panel.hasShadow = true
		panel.isMovableByWindowBackground = false
		super.init(window: panel)
		panel.delegate = self
		buildUI(in: panel)
	}

	required init?(coder: NSCoder) { return nil }

	private func buildUI(in panel: NSPanel)
	{
		let container = NSVisualEffectView(frame: panel.contentRect(forFrameRect: panel.frame))
		container.material = .popover
		container.blendingMode = .behindWindow
		container.state = .active
		container.wantsLayer = true
		container.layer?.cornerRadius = 12
		container.layer?.cornerCurve = .continuous
		container.layer?.borderWidth = 1
		container.layer?.borderColor = NSColor.separatorColor.cgColor
		container.layer?.masksToBounds = true

		let icon = NSImageView()
		icon.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)?
			.withSymbolConfiguration(.init(pointSize: 15, weight: .medium))
		icon.contentTintColor = .secondaryLabelColor
		icon.translatesAutoresizingMaskIntoConstraints = false

		searchField.placeholderString = "Quick Open — files, @symbols, :line, >commands"
		searchField.font = .systemFont(ofSize: 15)
		searchField.isBordered = false
		searchField.drawsBackground = false
		searchField.focusRingType = .none
		searchField.delegate = self
		searchField.setAccessibilityLabel("Quick Open Search")
		searchField.translatesAutoresizingMaskIntoConstraints = false

		let divider = NSBox()
		divider.boxType = .separator
		divider.translatesAutoresizingMaskIntoConstraints = false

		let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("quickOpenItem"))
		tableView.addTableColumn(column)
		tableView.headerView = nil
		tableView.style = .inset
		tableView.rowHeight = 32
		tableView.intercellSpacing = NSSize(width: 0, height: 2)
		tableView.backgroundColor = .clear
		tableView.dataSource = self
		tableView.delegate = self
		tableView.target = self
		tableView.doubleAction = #selector(executeSelectedRow(_:))
		tableView.action = #selector(executeSelectedRow(_:))

		let scrollView = NSScrollView()
		scrollView.documentView = tableView
		scrollView.drawsBackground = false
		scrollView.contentView.drawsBackground = false
		scrollView.hasVerticalScroller = true
		scrollView.autohidesScrollers = true
		scrollView.borderType = .noBorder
		scrollView.translatesAutoresizingMaskIntoConstraints = false

		emptyLabel.font = .systemFont(ofSize: 12)
		emptyLabel.textColor = .tertiaryLabelColor
		emptyLabel.alignment = .center
		emptyLabel.isHidden = true
		emptyLabel.translatesAutoresizingMaskIntoConstraints = false

		container.addSubview(icon)
		container.addSubview(searchField)
		container.addSubview(divider)
		container.addSubview(scrollView)
		container.addSubview(emptyLabel)

		NSLayoutConstraint.activate([
			icon.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 14),
			icon.centerYAnchor.constraint(equalTo: searchField.centerYAnchor),
			icon.widthAnchor.constraint(equalToConstant: 18),
			icon.heightAnchor.constraint(equalToConstant: 18),
			searchField.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 10),
			searchField.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -14),
			searchField.topAnchor.constraint(equalTo: container.topAnchor, constant: 12),
			searchField.heightAnchor.constraint(equalToConstant: 24),
			divider.leadingAnchor.constraint(equalTo: container.leadingAnchor),
			divider.trailingAnchor.constraint(equalTo: container.trailingAnchor),
			divider.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: 10),
			divider.heightAnchor.constraint(equalToConstant: 1),
			scrollView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
			scrollView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
			scrollView.topAnchor.constraint(equalTo: divider.bottomAnchor, constant: 4),
			scrollView.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -6),
			emptyLabel.centerXAnchor.constraint(equalTo: scrollView.centerXAnchor),
			emptyLabel.centerYAnchor.constraint(equalTo: scrollView.centerYAnchor),
		])

		panel.contentView = container
	}

	func present(initialQuery: String, relativeTo parentWindow: NSWindow?)
	{
		guard let panel = window else { return }
		panel.appearance = parentWindow?.appearance
		if let parentFrame = parentWindow?.frame {
			let x = parentFrame.midX - panel.frame.width / 2
			let y = parentFrame.maxY - panel.frame.height - 72
			panel.setFrameOrigin(NSPoint(x: x, y: max(parentFrame.minY + 40, y)))
		} else {
			panel.center()
		}
		searchField.stringValue = initialQuery
		reloadItems()
		panel.makeKeyAndOrderFront(nil)
		panel.makeFirstResponder(searchField)
		if let editor = searchField.currentEditor() {
			editor.selectedRange = NSRange(location: (initialQuery as NSString).length, length: 0)
		}
	}

	func dismiss()
	{
		window?.orderOut(nil)
		workspace.window?.makeKeyAndOrderFront(nil)
	}

	func windowDidResignKey(_ notification: Notification)
	{
		window?.orderOut(nil)
	}

	func reloadItems()
	{
		let raw = searchField.stringValue
		if raw.hasPrefix(">") {
			let query = String(raw.dropFirst())
			items = rankItems(commandItems(), query: query)
		} else if raw.hasPrefix("@") {
			let query = String(raw.dropFirst())
			items = rankItems(symbolItems(), query: query)
		} else if raw.hasPrefix(":") {
			let numText = raw.dropFirst().trimmingCharacters(in: .whitespaces)
			if let line = Int(numText), line > 0 {
				items = [QuickOpenItem(title: "Go to Line \(line)", subtitle: "Jump in active document", symbolName: "arrow.right.to.line", shortcut: "", kind: .goToLine(line))]
			} else {
				items = []
			}
		} else {
			items = rankItems(fileItems(), query: raw)
		}
		tableView.reloadData()
		emptyLabel.isHidden = !items.isEmpty
		if !items.isEmpty {
			tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
			tableView.scrollRowToVisible(0)
		}
	}

	private func rankItems(_ candidates: [QuickOpenItem], query: String) -> [QuickOpenItem]
	{
		let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !trimmed.isEmpty else { return candidates }
		return candidates.compactMap { item -> (QuickOpenItem, Int)? in
			let titleScore = QuickOpenItem.fuzzyScore(query: trimmed, target: item.title)
			let subScore = QuickOpenItem.fuzzyScore(query: trimmed, target: item.subtitle).map { $0 - 40 }
			guard let best = [titleScore, subScore].compactMap({ $0 }).max() else { return nil }
			return (item, best)
		}
		.sorted { $0.1 > $1.1 }
		.map { $0.0 }
	}

	private func fileItems() -> [QuickOpenItem]
	{
		var result: [QuickOpenItem] = []
		var seenURLs = Set<URL>()
		let openDocs = (workspace.session?.documents ?? []).filter { !$0.isSessionClosed }
		for doc in openDocs {
			let title = doc.fileURL?.lastPathComponent ?? doc.displayName ?? "Untitled"
			let subtitle: String
			if let url = doc.fileURL {
				seenURLs.insert(url.standardizedFileURL)
				subtitle = (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
			} else {
				subtitle = "Open Draft"
			}
			result.append(QuickOpenItem(title: title, subtitle: subtitle, symbolName: "doc.text", shortcut: "Open", kind: .openDocument(doc)))
		}
		for url in workspace.filesSidebarController.recentURLs() {
			let standardized = url.standardizedFileURL
			guard !seenURLs.contains(standardized) else { continue }
			seenURLs.insert(standardized)
			let title = FileManager.default.displayName(atPath: url.path)
			let subtitle = (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
			result.append(QuickOpenItem(title: title, subtitle: subtitle, symbolName: "clock", shortcut: "", kind: .recentFile(url)))
		}
		return result
	}

	private func symbolItems() -> [QuickOpenItem]
	{
		guard let doc = workspace.session?.activeDocument,
		      let editor = doc.editorController?.textView else { return [] }
		let language = editor.syntaxLanguage ?? EditorLanguage.detect(url: doc.fileURL ?? editor.documentURL)
		return DocumentOutlineScanner.scan(text: editor.string, language: language).map { item in
			QuickOpenItem(title: item.title, subtitle: "Line \(item.lineNumber)", symbolName: "number", shortcut: "L\(item.lineNumber)", kind: .outlineSymbol(item, doc))
		}
	}

	private func commandItems() -> [QuickOpenItem]
	{
		let doc = workspace.session?.activeDocument
		let editor = doc?.editorController?.textView
		var list: [QuickOpenItem] = [
			QuickOpenItem(title: "New Document", subtitle: "File", symbolName: "doc.badge.plus", shortcut: "⌘N", kind: .command { NSDocumentController.shared.newDocument(nil) }),
			QuickOpenItem(title: "Open…", subtitle: "File", symbolName: "folder", shortcut: "⌘O", kind: .command { NSDocumentController.shared.openDocument(nil) }),
			QuickOpenItem(title: "Toggle Left Sidebar", subtitle: "View", symbolName: "sidebar.left", shortcut: "", kind: .command { [weak self] in self?.workspace.toggleSidebar(nil) }),
			QuickOpenItem(title: "Toggle Right Sidebar", subtitle: "View", symbolName: "sidebar.right", shortcut: "", kind: .command { [weak self] in self?.workspace.toggleFindSidebar(nil) }),
			QuickOpenItem(title: "Find in Document", subtitle: "Find", symbolName: "magnifyingglass", shortcut: "⌘F", kind: .command { [weak self] in
				self?.workspace.findSidebarController.setSearchScope(.currentFile)
				self?.workspace.showFindSidebar(replace: false)
			}),
			QuickOpenItem(title: "Find in Open Files", subtitle: "Find", symbolName: "doc.text.magnifyingglass", shortcut: "", kind: .command { [weak self] in
				self?.workspace.findSidebarController.setSearchScope(.openFiles)
				self?.workspace.showFindSidebar(replace: false)
			}),
		]
		if let doc, let editor {
			list.append(contentsOf: [
				QuickOpenItem(title: "Save", subtitle: "File", symbolName: "square.and.arrow.down", shortcut: "⌘S", kind: .command { doc.save(nil) }),
				QuickOpenItem(title: "Go to Line…", subtitle: "Navigate", symbolName: "arrow.right.to.line", shortcut: "⌘L", kind: .command { doc.editorController?.jumpToALine(nil) }),
				QuickOpenItem(title: "Move Line Up", subtitle: "Edit > Lines", symbolName: "arrow.up", shortcut: "⌥↑", kind: .command { editor.moveLinesUp(nil) }),
				QuickOpenItem(title: "Move Line Down", subtitle: "Edit > Lines", symbolName: "arrow.down", shortcut: "⌥↓", kind: .command { editor.moveLinesDown(nil) }),
				QuickOpenItem(title: "Duplicate Line", subtitle: "Edit > Lines", symbolName: "plus.square.on.square", shortcut: "⇧⌘D", kind: .command { editor.duplicateLines(nil) }),
				QuickOpenItem(title: "Toggle Comment", subtitle: "Edit > Lines", symbolName: "text.quote", shortcut: "⌘/", kind: .command { editor.toggleComment(nil) }),
				QuickOpenItem(title: "Sort Selected Lines", subtitle: "Edit > Lines", symbolName: "arrow.up.arrow.down", shortcut: "", kind: .command { editor.sortSelectedLines(nil) }),
				QuickOpenItem(title: "Deduplicate Selected Lines", subtitle: "Edit > Lines", symbolName: "line.3.horizontal.decrease", shortcut: "", kind: .command { editor.deduplicateSelectedLines(nil) }),
				QuickOpenItem(title: "Trim Trailing Whitespace", subtitle: "Edit > Lines", symbolName: "scissors", shortcut: "", kind: .command { editor.trimTrailingWhitespace(nil) }),
				QuickOpenItem(title: "Toggle Line Numbers", subtitle: "View", symbolName: "list.number", shortcut: "", kind: .command { doc.editorController?.toggleLineNumbers(nil) }),
				QuickOpenItem(title: "Toggle Invisible Characters", subtitle: "View", symbolName: "eye", shortcut: "", kind: .command { doc.editorController?.toggleShowInvisibles(nil) }),
				QuickOpenItem(title: "Toggle Minimap", subtitle: "View", symbolName: "chart.bar.doc.horizontal", shortcut: "", kind: .command { doc.editorController?.toggleMinimap(nil) }),
				QuickOpenItem(title: "Toggle Word Wrap", subtitle: "View", symbolName: "text.word.spacing", shortcut: "", kind: .command { Preferences.instance.wrapsLines.toggle() }),
			])
		}
		return list
	}

	func controlTextDidChange(_ obj: Notification)
	{
		reloadItems()
	}

	func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool
	{
		switch commandSelector {
		case #selector(NSResponder.moveDown(_:)):
			guard !items.isEmpty else { return true }
			let next = min(items.count - 1, max(0, tableView.selectedRow + 1))
			tableView.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
			tableView.scrollRowToVisible(next)
			return true
		case #selector(NSResponder.moveUp(_:)):
			guard !items.isEmpty else { return true }
			let prev = max(0, tableView.selectedRow - 1)
			tableView.selectRowIndexes(IndexSet(integer: prev), byExtendingSelection: false)
			tableView.scrollRowToVisible(prev)
			return true
		case #selector(NSResponder.insertNewline(_:)):
			executeSelectedRow(nil)
			return true
		case #selector(NSResponder.cancelOperation(_:)):
			dismiss()
			return true
		default:
			return false
		}
	}

	@objc private func executeSelectedRow(_ sender: Any?)
	{
		let row = tableView.selectedRow >= 0 ? tableView.selectedRow : 0
		guard items.indices.contains(row) else { dismiss(); return }
		let item = items[row]
		dismiss()
		switch item.kind {
		case let .openDocument(doc):
			workspace.session?.activate(doc)
		case let .recentFile(url):
			workspace.filesSidebarController.openURL(url)
		case let .outlineSymbol(outline, doc):
			workspace.session?.activate(doc)
			if let editor = doc.editorController?.textView,
			   NSMaxRange(outline.range) <= (editor.string as NSString).length {
				editor.setSelectedRange(outline.range)
				editor.scrollRangeToVisible(outline.range)
				editor.showFindIndicator(for: outline.range)
			}
		case let .goToLine(line):
			if let editor = workspace.session?.activeDocument?.editorController?.textView {
				let ns = editor.string as NSString
				var currentLine = 1
				var loc = 0
				while currentLine < line && loc < ns.length {
					loc = NSMaxRange(ns.lineRange(for: NSRange(location: loc, length: 0)))
					currentLine += 1
				}
				let range = NSRange(location: min(loc, ns.length), length: 0)
				editor.setSelectedRange(range)
				editor.scrollRangeToVisible(range)
			}
		case let .command(action):
			action()
		}
	}

	func numberOfRows(in tableView: NSTableView) -> Int { items.count }

	func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView?
	{
		guard items.indices.contains(row) else { return nil }
		let item = items[row]
		let cell = NSTableCellView()

		let icon = NSImageView()
		icon.image = NSImage(systemSymbolName: item.symbolName, accessibilityDescription: nil)?
			.withSymbolConfiguration(.init(pointSize: 12, weight: .medium))
		icon.contentTintColor = .secondaryLabelColor
		icon.translatesAutoresizingMaskIntoConstraints = false

		let title = NSTextField(labelWithString: item.title)
		title.font = .systemFont(ofSize: 13, weight: .medium)
		title.lineBreakMode = .byTruncatingMiddle
		title.translatesAutoresizingMaskIntoConstraints = false

		let subtitle = NSTextField(labelWithString: item.subtitle)
		subtitle.font = .systemFont(ofSize: 11)
		subtitle.textColor = .tertiaryLabelColor
		subtitle.lineBreakMode = .byTruncatingHead
		subtitle.translatesAutoresizingMaskIntoConstraints = false

		let shortcut = NSTextField(labelWithString: item.shortcut)
		shortcut.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
		shortcut.textColor = .secondaryLabelColor
		shortcut.alignment = .right
		shortcut.setContentHuggingPriority(.required, for: .horizontal)
		shortcut.translatesAutoresizingMaskIntoConstraints = false

		cell.addSubview(icon)
		cell.addSubview(title)
		cell.addSubview(subtitle)
		cell.addSubview(shortcut)
		NSLayoutConstraint.activate([
			icon.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 8),
			icon.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
			icon.widthAnchor.constraint(equalToConstant: 16),
			icon.heightAnchor.constraint(equalToConstant: 16),
			title.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8),
			title.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
			subtitle.leadingAnchor.constraint(equalTo: title.trailingAnchor, constant: 8),
			subtitle.trailingAnchor.constraint(lessThanOrEqualTo: shortcut.leadingAnchor, constant: -8),
			subtitle.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
			shortcut.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -10),
			shortcut.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
		])
		return cell
	}
}
