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
	private var userManuallyResizedWidth = false
	private var liveResizeInitialSize: NSSize?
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
		sidebar.maximumThickness = 250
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
		liveResizeInitialSize = window?.frame.size
	}

	func windowDidEndLiveResize(_ notification: Notification)
	{
		if let initialSize = liveResizeInitialSize,
		   let currentSize = window?.frame.size
		{
			if abs(currentSize.height - initialSize.height) > 1 {
				userManuallyResizedHeight = true
			}
			if abs(currentSize.width - initialSize.width) > 1 {
				userManuallyResizedWidth = true
			}
		}
		liveResizeInitialSize = nil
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

	@IBAction func findInOpenFiles(_ sender: Any?)
	{
		findSidebarController.setSearchScope(.openFiles)
		showFindSidebar(replace: false)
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
		if let fileMenu = mainMenu.items.first(where: { $0.title == "File" })?.submenu
		{
			// Move Page Setup… off ⇧⌘P to ⌥⇧⌘P so ⇧⌘P opens Command Palette cleanly.
			if let pageSetupItem = fileMenu.items.first(where: { $0.action == #selector(NSApplication.runPageLayout(_:)) }),
			   pageSetupItem.keyEquivalent.lowercased() == "p"
			{
				pageSetupItem.keyEquivalent = "p"
				pageSetupItem.keyEquivalentModifierMask = [.command, .option, .shift]
			}
			// Move Print… off ⌘P to ⌥⌘P so ⌘P opens Quick Open cleanly.
			if let printItem = fileMenu.items.first(where: { $0.action == #selector(NSDocument.printDocument(_:)) }),
			   printItem.keyEquivalent.lowercased() == "p" && printItem.keyEquivalentModifierMask == [.command]
			{
				printItem.keyEquivalentModifierMask = [.command, .option]
			}
			if !fileMenu.items.contains(where: { $0.action == #selector(showQuickOpen(_:)) })
			{
				let quickOpen = NSMenuItem(title: "Quick Open…", action: #selector(showQuickOpen(_:)), keyEquivalent: "p")
				quickOpen.keyEquivalentModifierMask = [.command]
				let insertIndex = fileMenu.items.firstIndex(where: { $0.action == #selector(NSDocumentController.openDocument(_:)) }).map { $0 + 1 } ?? 0
				fileMenu.insertItem(quickOpen, at: insertIndex)
			}
			if !fileMenu.items.contains(where: { $0.action == #selector(WorkspaceWindow.exportMarkdownAsHTML(_:)) })
			{
				let exportHTML = NSMenuItem(title: "Export Markdown as HTML…", action: #selector(WorkspaceWindow.exportMarkdownAsHTML(_:)), keyEquivalent: "")
				let exportPDF = NSMenuItem(title: "Export Markdown as PDF…", action: #selector(WorkspaceWindow.exportMarkdownAsPDF(_:)), keyEquivalent: "")
				let insertIndex = fileMenu.items.firstIndex(where: { $0.action == #selector(NSApplication.runPageLayout(_:)) })
					?? fileMenu.items.firstIndex(where: { $0.action == #selector(NSDocument.printDocument(_:)) })
					?? fileMenu.items.count
				fileMenu.insertItem(NSMenuItem.separator(), at: insertIndex)
				fileMenu.insertItem(exportPDF, at: insertIndex)
				fileMenu.insertItem(exportHTML, at: insertIndex)
			}
		}
		if let editMenu = mainMenu.items.first(where: { $0.title == "Edit" })?.submenu,
		   let findMenu = editMenu.items.first(where: { $0.title == "Find" })?.submenu,
		   !findMenu.items.contains(where: { $0.action == #selector(findInOpenFiles(_:)) })
		{
			let findInFiles = NSMenuItem(title: "Find in Open Files…", action: #selector(findInOpenFiles(_:)), keyEquivalent: "f")
			findInFiles.keyEquivalentModifierMask = [.command, .shift]
			let insertIndex = findMenu.items.firstIndex(where: { $0.tag == 12 }).map { $0 + 1 } ?? min(2, findMenu.items.count)
			findMenu.insertItem(findInFiles, at: insertIndex)
		}
		if let viewMenu = mainMenu.items.first(where: { $0.title == "View" })?.submenu
		{
			if !viewMenu.items.contains(where: { $0.action == #selector(showCommandPalette(_:)) })
			{
				let palette = NSMenuItem(title: "Command Palette…", action: #selector(showCommandPalette(_:)), keyEquivalent: "p")
				palette.keyEquivalentModifierMask = [.command, .shift]
				viewMenu.insertItem(NSMenuItem.separator(), at: 0)
				viewMenu.insertItem(palette, at: 0)
			}
			if !viewMenu.items.contains(where: { $0.action == #selector(toggleFindSidebar(_:)) })
			{
				let rightSidebar = NSMenuItem(title: "Show Right Sidebar", action: #selector(toggleFindSidebar(_:)), keyEquivalent: "i")
				rightSidebar.keyEquivalentModifierMask = [.command, .option]
				let insertIndex = viewMenu.items.firstIndex(where: { $0.action == #selector(toggleSidebar(_:)) }).map { $0 + 1 } ?? min(2, viewMenu.items.count)
				viewMenu.insertItem(rightSidebar, at: insertIndex)
			}
			if let invisiblesItem = viewMenu.items.first(where: { $0.action == #selector(EditorViewController.toggleShowInvisibles(_:)) }),
			   invisiblesItem.keyEquivalent.isEmpty
			{
				invisiblesItem.keyEquivalent = "i"
				invisiblesItem.keyEquivalentModifierMask = [.command, .shift]
			}
			if !viewMenu.items.contains(where: { $0.action == #selector(WorkspaceWindow.toggleWordWrap(_:)) })
			{
				let wordWrap = NSMenuItem(title: "Word Wrap", action: #selector(WorkspaceWindow.toggleWordWrap(_:)), keyEquivalent: "w")
				wordWrap.keyEquivalentModifierMask = [.command, .control]
				let insertIndex = viewMenu.items.firstIndex(where: { $0.action == #selector(EditorViewController.toggleMinimap(_:)) }).map { $0 + 1 } ?? viewMenu.items.count
				viewMenu.insertItem(wordWrap, at: insertIndex)
			}
			if !viewMenu.items.contains(where: { $0.action == #selector(WorkspaceWindow.toggleMarkdownPreview(_:)) })
			{
				let togglePreview = NSMenuItem(title: "Show Markdown Preview", action: #selector(WorkspaceWindow.toggleMarkdownPreview(_:)), keyEquivalent: "p")
				togglePreview.keyEquivalentModifierMask = [.command, .control]
				let modeSubmenuItem = NSMenuItem(title: "Markdown View", action: nil, keyEquivalent: "")
				let modeMenu = NSMenu(title: "Markdown View")
				modeMenu.addItem(NSMenuItem(title: "Editor", action: #selector(WorkspaceWindow.setMarkdownEditorMode(_:)), keyEquivalent: ""))
				modeMenu.addItem(NSMenuItem(title: "Split View", action: #selector(WorkspaceWindow.setMarkdownSplitMode(_:)), keyEquivalent: ""))
				modeMenu.addItem(NSMenuItem(title: "Preview", action: #selector(WorkspaceWindow.setMarkdownPreviewOnlyMode(_:)), keyEquivalent: ""))
				modeSubmenuItem.submenu = modeMenu
				let toggleFormatBar = NSMenuItem(title: "Hide Markdown Formatting Bar", action: #selector(WorkspaceWindow.toggleMarkdownToolbar(_:)), keyEquivalent: "")
				let insertIndex = viewMenu.items.firstIndex(where: { $0.action == #selector(WorkspaceWindow.toggleWordWrap(_:)) }).map { $0 + 1 } ?? viewMenu.items.count
				viewMenu.insertItem(toggleFormatBar, at: insertIndex)
				viewMenu.insertItem(modeSubmenuItem, at: insertIndex)
				viewMenu.insertItem(togglePreview, at: insertIndex)
			}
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
			userManuallyResizedWidth = false
		}
		editor.onContentDidGrow = { [weak self, weak editor] in
			guard let self, let editor,
			      self.activeExpandedEditor === editor,
			      (!self.userManuallyResizedHeight || !self.userManuallyResizedWidth) else { return }
			self.expandWindowToFitIfNeeded(editor, animated: false)
		}
		editor.onMarkdownModeDidChange = { [weak self] in
			self?.updateEditorToolbar()
		}
		editor.onSyntaxLanguageUpdated = { [weak self] in
			self?.updateEditorToolbar()
		}
		setContentController(editor)
		editor.restoreViewState()
		expandWindowToFitIfNeeded(editor, animated: shouldAnimateTransitions)
		window?.makeFirstResponder(editor.textView)
		updateEditorToolbar()
	}

	func expandWindowHeightToFitIfNeeded(_ editor: EditorViewController, animated: Bool = false)
	{
		expandWindowToFitIfNeeded(editor, animated: animated)
	}

	func expandWindowToFitIfNeeded(_ editor: EditorViewController, animated: Bool = false)
	{
		guard let window,
		      !window.styleMask.contains(.fullScreen),
		      !window.isZoomed,
		      !window.inLiveResize,
		      (!userManuallyResizedHeight || !userManuallyResizedWidth),
		      let textView = editor.textView,
		      let scrollView = textView.enclosingScrollView,
		      let layoutManager = textView.layoutManager,
		      let textContainer = textView.textContainer else { return }

		let contentInsets = scrollView.contentView.contentInsets
		let visibleViewportHeight = scrollView.contentView.bounds.height - contentInsets.top - contentInsets.bottom
		let visibleViewportWidth = scrollView.contentView.bounds.width - contentInsets.left - contentInsets.right
		guard visibleViewportHeight > 0, visibleViewportWidth > 0 else { return }

		let visibleFrame = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame
		let screenMargin: CGFloat = 24
		let maxHeight: CGFloat = visibleFrame.map { max(window.minSize.height, $0.height - screenMargin) } ?? 1400
		let maxWidth: CGFloat = visibleFrame.map { max(window.minSize.width, $0.width - screenMargin) } ?? 1600

		let text = textView.string
		let nsText = text as NSString
		let textLength = nsText.length

		var targetWidth = window.frame.width
		if !userManuallyResizedWidth && textLength > 0 {
			let font = textView.font ?? NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
			let attributes: [NSAttributedString.Key: Any] = [.font: font]
			let tabSpaces = String(repeating: " ", count: max(1, Int(Preferences.instance.tabSize)))
			let scanLimit = min(textLength, 40_000)
			var location = 0
			var scannedLines = 0
			var longestCharCount = 0
			var longestLineWidth: CGFloat = 0

			while location < scanLimit && scannedLines < 400 {
				let lineRange = nsText.lineRange(for: NSRange(location: location, length: 0))
				var contentLength = lineRange.length
				while contentLength > 0 {
					let ch = nsText.character(at: lineRange.location + contentLength - 1)
					if ch == 10 || ch == 13 { contentLength -= 1 } else { break }
				}
				if contentLength > 0 {
					let rawLine = nsText.substring(with: NSRange(location: lineRange.location, length: contentLength))
					let expandedLine = rawLine.contains("\t") ? rawLine.replacingOccurrences(of: "\t", with: tabSpaces) : rawLine
					let count = expandedLine.count
					if count * 2 >= longestCharCount {
						if count > longestCharCount { longestCharCount = count }
						let lineWidth = (expandedLine as NSString).size(withAttributes: attributes).width
						if lineWidth > longestLineWidth { longestLineWidth = lineWidth }
					}
				}
				location = NSMaxRange(lineRange)
				scannedLines += 1
			}

			let neededWidth = ceil(longestLineWidth + textView.textContainerInset.width * 2 + 32)
			let widthDelta = ceil(neededWidth - visibleViewportWidth)
			if widthDelta > 2 {
				targetWidth = min(maxWidth, window.frame.width + widthDelta)
			}
		}

		var targetHeight = window.frame.height
		if !userManuallyResizedHeight {
			let heightDelta: CGFloat
			if textLength > 20_000 {
				heightDelta = maxHeight - window.frame.height
			} else {
				layoutManager.ensureLayout(for: textContainer)
				let usedHeight = layoutManager.usedRect(for: textContainer).height
				let neededHeight = usedHeight + textView.textContainerInset.height * 2 + 24
				heightDelta = ceil(neededHeight - visibleViewportHeight)
			}
			if heightDelta > 2 {
				targetHeight = min(maxHeight, window.frame.height + heightDelta)
			}
		}

		let shouldGrowWidth = targetWidth > window.frame.width + 1
		let shouldGrowHeight = targetHeight > window.frame.height + 1
		guard shouldGrowWidth || shouldGrowHeight else { return }

		var frame = window.frame
		if shouldGrowWidth {
			let midX = frame.midX
			frame.size.width = targetWidth
			frame.origin.x = round(midX - targetWidth / 2)
		}
		if shouldGrowHeight {
			let topY = frame.maxY
			frame.size.height = targetHeight
			frame.origin.y = topY - targetHeight
		}

		if let visibleFrame {
			let edgeInset: CGFloat = 12
			if frame.minX < visibleFrame.minX + edgeInset {
				frame.origin.x = visibleFrame.minX + edgeInset
			}
			if frame.maxX > visibleFrame.maxX - edgeInset {
				frame.origin.x = max(visibleFrame.minX + edgeInset, visibleFrame.maxX - edgeInset - frame.size.width)
			}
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
		userManuallyResizedWidth = false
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
		editor?.syntaxLanguage = .markdown
		editor?.insertText("# Untitled\n\n", replacementRange: NSRange(location: 0, length: 0))
		editor?.setSelectedRange(NSRange(location: 2, length: 8))
		updateEditorToolbar()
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

		let newButton = primaryActionButton(
			title: "New Document",
			symbol: "doc.badge.plus",
			isPrimary: true,
			toolTip: "New Document (⌘N)",
			action: #selector(newDocumentClicked(_:))
		)
		let openButton = primaryActionButton(
			title: "Open…",
			symbol: "folder",
			isPrimary: false,
			toolTip: "Open… (⌘O)",
			action: #selector(openDocumentClicked(_:))
		)

		let primaryButtons = NSStackView(views: [newButton, openButton])
		primaryButtons.orientation = .horizontal
		primaryButtons.alignment = .centerY
		primaryButtons.distribution = .fillEqually
		primaryButtons.spacing = 10
		primaryButtons.translatesAutoresizingMaskIntoConstraints = false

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
			primaryButtons.widthAnchor.constraint(equalToConstant: 300),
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

	private func primaryActionButton(
		title: String,
		symbol: String,
		isPrimary: Bool,
		toolTip: String,
		action: Selector
	) -> NSButton
	{
		let button = NSButton(title: title, target: self, action: action)
		button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)?
			.withSymbolConfiguration(.init(pointSize: 12.5, weight: .medium))
		button.imagePosition = .imageLeading
		button.imageHugsTitle = true
		button.imageScaling = .scaleProportionallyDown
		button.bezelStyle = .push
		button.controlSize = .large
		button.font = .systemFont(ofSize: 13, weight: .medium)
		if isPrimary {
			button.bezelColor = .controlAccentColor
			button.keyEquivalent = "\r"
		}
		button.toolTip = toolTip
		button.setContentHuggingPriority(.defaultLow, for: .horizontal)
		return button
	}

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
		button.focusRingType = .none
		button.refusesFirstResponder = true
		return button
	}

	func setDropHighlighted(_ highlighted: Bool)
	{
		guard isViewLoaded else { return }
		let shouldAnimate = view.window != nil
			&& !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
			&& ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
		if highlighted { refreshAppearance() }
		if shouldAnimate {
			if highlighted, dropOverlay.isHidden {
				dropOverlay.alphaValue = 0
				dropOverlay.isHidden = false
			}
			NSAnimationContext.runAnimationGroup({ context in
				context.duration = 0.14
				context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
				dropOverlay.animator().alphaValue = highlighted ? 1 : 0
			}, completionHandler: { [weak self] in
				Task { @MainActor [weak self] in
					guard let self else { return }
					if !highlighted && self.dropOverlay.alphaValue <= 0.01 {
						self.dropOverlay.isHidden = true
					}
				}
			})
		} else {
			dropOverlay.alphaValue = highlighted ? 1 : 0
			dropOverlay.isHidden = !highlighted
		}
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
	private let chevronView = NSImageView()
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

		chevronView.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)?
			.withSymbolConfiguration(.init(pointSize: 9.5, weight: .semibold))
		chevronView.contentTintColor = .tertiaryLabelColor
		chevronView.alphaValue = 0
		chevronView.translatesAutoresizingMaskIntoConstraints = false

		addSubview(icon)
		addSubview(name)
		addSubview(folder)
		addSubview(chevronView)
		NSLayoutConstraint.activate([
			heightAnchor.constraint(equalToConstant: 28),
			icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
			icon.centerYAnchor.constraint(equalTo: centerYAnchor),
			icon.widthAnchor.constraint(equalToConstant: 15),
			icon.heightAnchor.constraint(equalToConstant: 15),
			name.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 7),
			name.centerYAnchor.constraint(equalTo: centerYAnchor),
			folder.leadingAnchor.constraint(greaterThanOrEqualTo: name.trailingAnchor, constant: 10),
			folder.trailingAnchor.constraint(equalTo: chevronView.leadingAnchor, constant: -6),
			folder.centerYAnchor.constraint(equalTo: centerYAnchor),
			chevronView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
			chevronView.centerYAnchor.constraint(equalTo: centerYAnchor),
			chevronView.widthAnchor.constraint(equalToConstant: 10),
			chevronView.heightAnchor.constraint(equalToConstant: 10),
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
		updateHoverBackground(animated: true)
	}

	override func mouseExited(with event: NSEvent)
	{
		super.mouseExited(with: event)
		isHovered = false
		updateHoverBackground(animated: true)
	}

	override func mouseUp(with event: NSEvent)
	{
		let point = convert(event.locationInWindow, from: nil)
		if bounds.contains(point) { onOpen() }
	}

	private func updateHoverBackground(animated: Bool = false)
	{
		let targetColor: CGColor = {
			var resolved = NSColor.clear.cgColor
			effectiveAppearance.performAsCurrentDrawingAppearance {
				resolved = isHovered ? NSColor.labelColor.withAlphaComponent(0.08).cgColor : NSColor.clear.cgColor
			}
			return resolved
		}()
		let shouldAnimate = animated
			&& window != nil
			&& !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
			&& ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
		if shouldAnimate {
			if let layer {
				let anim = CABasicAnimation(keyPath: "backgroundColor")
				anim.fromValue = layer.presentation()?.backgroundColor ?? layer.backgroundColor
				anim.toValue = targetColor
				anim.duration = 0.12
				anim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
				layer.add(anim, forKey: "hoverBackground")
			}
			NSAnimationContext.runAnimationGroup { context in
				context.duration = 0.12
				context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
				chevronView.animator().alphaValue = isHovered ? 1 : 0
			}
		} else {
			chevronView.alphaValue = isHovered ? 1 : 0
		}
		layer?.backgroundColor = targetColor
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

private final class QuickOpenRoundedShadowView: NSView
{
	let cornerRadius: CGFloat

	init(cornerRadius: CGFloat)
	{
		self.cornerRadius = cornerRadius
		super.init(frame: .zero)
		wantsLayer = true
		layer?.masksToBounds = false
		layer?.backgroundColor = NSColor.clear.cgColor
		layer?.shadowColor = NSColor.black.cgColor
		layer?.shadowOpacity = 0.28
		layer?.shadowRadius = 14
		layer?.shadowOffset = CGSize(width: 0, height: -5)
	}

	required init?(coder: NSCoder) { return nil }

	override func layout()
	{
		super.layout()
		layer?.shadowPath = CGPath(roundedRect: bounds, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
	}
}

@MainActor
final class QuickOpenPanelController: NSWindowController, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate
{
	private static let glassShadowInset: CGFloat = 20
	private unowned let workspace: WorkspaceWindowController
	let searchField = NSTextField()
	let tableView = NSTableView()
	private let emptyLabel = NSTextField(labelWithString: "No matching items")
	private(set) var items: [QuickOpenItem] = []

	init(workspace: WorkspaceWindowController)
	{
		self.workspace = workspace
		let usesLiquidGlassShadowWrapper: Bool
		if #available(macOS 26.0, *) {
			usesLiquidGlassShadowWrapper = true
		} else {
			usesLiquidGlassShadowWrapper = false
		}
		let extra = usesLiquidGlassShadowWrapper ? Self.glassShadowInset * 2 : 0
		let panel = QuickOpenPanel(
			contentRect: NSRect(x: 0, y: 0, width: 520 + extra, height: 340 + extra),
			styleMask: [.borderless, .nonactivatingPanel],
			backing: .buffered,
			defer: true
		)
		panel.level = .floating
		panel.isOpaque = false
		panel.backgroundColor = .clear
		// Disable the square window-server shadow when wrapping NSGlassEffectView with a rounded shadow layer.
		panel.hasShadow = !usesLiquidGlassShadowWrapper
		panel.isMovableByWindowBackground = false
		super.init(window: panel)
		panel.delegate = self
		buildUI(in: panel)
	}

	required init?(coder: NSCoder) { return nil }

	private func buildUI(in panel: NSPanel)
	{
		let frame = panel.contentRect(forFrameRect: panel.frame)
		let contentHost: NSView
		let rootView: NSView
		if #available(macOS 26.0, *) {
			let wrapper = NSView(frame: frame)
			wrapper.wantsLayer = true
			wrapper.layer?.backgroundColor = NSColor.clear.cgColor

			let shadowView = QuickOpenRoundedShadowView(cornerRadius: 16)
			shadowView.translatesAutoresizingMaskIntoConstraints = false

			let glass = NSGlassEffectView()
			glass.translatesAutoresizingMaskIntoConstraints = false
			glass.style = .regular
			glass.cornerRadius = 16
			glass.wantsLayer = true
			glass.layer?.cornerRadius = 16
			glass.layer?.cornerCurve = .continuous
			glass.layer?.masksToBounds = true

			let inner = NSView()
			inner.translatesAutoresizingMaskIntoConstraints = false
			inner.wantsLayer = true
			inner.layer?.cornerRadius = 16
			inner.layer?.cornerCurve = .continuous
			inner.layer?.masksToBounds = true
			glass.contentView = inner

			wrapper.addSubview(shadowView)
			wrapper.addSubview(glass)
			let inset = Self.glassShadowInset
			NSLayoutConstraint.activate([
				glass.leadingAnchor.constraint(equalTo: wrapper.leadingAnchor, constant: inset),
				glass.trailingAnchor.constraint(equalTo: wrapper.trailingAnchor, constant: -inset),
				glass.topAnchor.constraint(equalTo: wrapper.topAnchor, constant: inset),
				glass.bottomAnchor.constraint(equalTo: wrapper.bottomAnchor, constant: -inset),
				shadowView.leadingAnchor.constraint(equalTo: glass.leadingAnchor),
				shadowView.trailingAnchor.constraint(equalTo: glass.trailingAnchor),
				shadowView.topAnchor.constraint(equalTo: glass.topAnchor),
				shadowView.bottomAnchor.constraint(equalTo: glass.bottomAnchor),
				inner.leadingAnchor.constraint(equalTo: glass.leadingAnchor),
				inner.trailingAnchor.constraint(equalTo: glass.trailingAnchor),
				inner.topAnchor.constraint(equalTo: glass.topAnchor),
				inner.bottomAnchor.constraint(equalTo: glass.bottomAnchor),
			])
			rootView = wrapper
			contentHost = inner
		} else {
			let effect = NSVisualEffectView(frame: frame)
			effect.material = .popover
			effect.blendingMode = .behindWindow
			effect.state = .active
			effect.wantsLayer = true
			effect.layer?.cornerRadius = 12
			effect.layer?.cornerCurve = .continuous
			effect.layer?.borderWidth = 1
			effect.layer?.borderColor = NSColor.separatorColor.cgColor
			effect.layer?.masksToBounds = true
			rootView = effect
			contentHost = effect
		}

		searchField.placeholderString = "Quick Open — files, @symbols, :line, >commands"
		searchField.font = .systemFont(ofSize: 15)
		searchField.delegate = self
		searchField.setAccessibilityLabel("Quick Open Search")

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

		contentHost.addSubview(divider)
		contentHost.addSubview(scrollView)
		contentHost.addSubview(emptyLabel)

		if #available(macOS 26.0, *) {
			let searchContainer = LiquidGlassInputContainer(field: searchField, symbolName: "magnifyingglass", height: 34)
			contentHost.addSubview(searchContainer)
			NSLayoutConstraint.activate([
				searchContainer.leadingAnchor.constraint(equalTo: contentHost.leadingAnchor, constant: 12),
				searchContainer.trailingAnchor.constraint(equalTo: contentHost.trailingAnchor, constant: -12),
				searchContainer.topAnchor.constraint(equalTo: contentHost.topAnchor, constant: 12),
				divider.topAnchor.constraint(equalTo: searchContainer.bottomAnchor, constant: 10),
			])
		} else {
			let icon = NSImageView()
			icon.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)?
				.withSymbolConfiguration(.init(pointSize: 15, weight: .medium))
			icon.contentTintColor = .secondaryLabelColor
			icon.translatesAutoresizingMaskIntoConstraints = false

			searchField.isBordered = false
			searchField.drawsBackground = false
			searchField.focusRingType = .none
			searchField.translatesAutoresizingMaskIntoConstraints = false

			contentHost.addSubview(icon)
			contentHost.addSubview(searchField)
			NSLayoutConstraint.activate([
				icon.leadingAnchor.constraint(equalTo: contentHost.leadingAnchor, constant: 14),
				icon.centerYAnchor.constraint(equalTo: searchField.centerYAnchor),
				icon.widthAnchor.constraint(equalToConstant: 18),
				icon.heightAnchor.constraint(equalToConstant: 18),
				searchField.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 10),
				searchField.trailingAnchor.constraint(equalTo: contentHost.trailingAnchor, constant: -14),
				searchField.topAnchor.constraint(equalTo: contentHost.topAnchor, constant: 12),
				searchField.heightAnchor.constraint(equalToConstant: 24),
				divider.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: 10),
			])
		}

		NSLayoutConstraint.activate([
			divider.leadingAnchor.constraint(equalTo: contentHost.leadingAnchor),
			divider.trailingAnchor.constraint(equalTo: contentHost.trailingAnchor),
			divider.heightAnchor.constraint(equalToConstant: 1),
			scrollView.leadingAnchor.constraint(equalTo: contentHost.leadingAnchor),
			scrollView.trailingAnchor.constraint(equalTo: contentHost.trailingAnchor),
			scrollView.topAnchor.constraint(equalTo: divider.bottomAnchor, constant: 4),
			scrollView.bottomAnchor.constraint(equalTo: contentHost.bottomAnchor, constant: -6),
			emptyLabel.centerXAnchor.constraint(equalTo: scrollView.centerXAnchor),
			emptyLabel.centerYAnchor.constraint(equalTo: scrollView.centerYAnchor),
		])

		panel.contentView = rootView
	}

	private var isDismissing = false

	private var shouldAnimatePanel: Bool
	{
		!NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
			&& ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
	}

	@IBAction func showQuickOpen(_ sender: Any?)
	{
		if window?.isVisible == true && !searchField.stringValue.hasPrefix(">") {
			dismiss()
		} else {
			present(initialQuery: "", relativeTo: workspace.window)
		}
	}

	@IBAction func showCommandPalette(_ sender: Any?)
	{
		if window?.isVisible == true && searchField.stringValue.hasPrefix(">") {
			dismiss()
		} else {
			present(initialQuery: ">", relativeTo: workspace.window)
		}
	}

	func present(initialQuery: String, relativeTo parentWindow: NSWindow?)
	{
		guard let panel = window else { return }
		isDismissing = false
		panel.appearance = parentWindow?.appearance
		let topOffset: CGFloat
		if #available(macOS 26.0, *) {
			topOffset = max(0, 72 - Self.glassShadowInset)
		} else {
			topOffset = 72
		}
		let targetOrigin: NSPoint
		if let parentFrame = parentWindow?.frame {
			let x = parentFrame.midX - panel.frame.width / 2
			let y = parentFrame.maxY - panel.frame.height - topOffset
			targetOrigin = NSPoint(x: x, y: max(parentFrame.minY + 40, y))
		} else {
			panel.center()
			targetOrigin = panel.frame.origin
		}
		searchField.stringValue = initialQuery
		reloadItems()
		if shouldAnimatePanel {
			panel.alphaValue = 0
			panel.setFrameOrigin(NSPoint(x: targetOrigin.x, y: targetOrigin.y + 8))
			panel.makeKeyAndOrderFront(nil)
			if panel.hasShadow { panel.invalidateShadow() }
			panel.makeFirstResponder(searchField)
			if let editor = searchField.currentEditor() {
				editor.selectedRange = NSRange(location: (initialQuery as NSString).length, length: 0)
			}
			NSAnimationContext.runAnimationGroup { context in
				context.duration = 0.15
				context.timingFunction = CAMediaTimingFunction(name: .easeOut)
				panel.animator().alphaValue = 1
				panel.animator().setFrameOrigin(targetOrigin)
			}
		} else {
			panel.alphaValue = 1
			panel.setFrameOrigin(targetOrigin)
			panel.makeKeyAndOrderFront(nil)
			if panel.hasShadow { panel.invalidateShadow() }
			panel.makeFirstResponder(searchField)
			if let editor = searchField.currentEditor() {
				editor.selectedRange = NSRange(location: (initialQuery as NSString).length, length: 0)
			}
		}
	}

	private func animateOut(restoreParentKey: Bool)
	{
		guard let panel = window, !isDismissing else { return }
		guard shouldAnimatePanel && panel.isVisible else {
			panel.orderOut(nil)
			if restoreParentKey { workspace.window?.makeKeyAndOrderFront(nil) }
			return
		}
		isDismissing = true
		let exitOrigin = NSPoint(x: panel.frame.origin.x, y: panel.frame.origin.y + 6)
		NSAnimationContext.runAnimationGroup({ context in
			context.duration = 0.11
			context.timingFunction = CAMediaTimingFunction(name: .easeIn)
			panel.animator().alphaValue = 0
			panel.animator().setFrameOrigin(exitOrigin)
		}, completionHandler: { [weak self] in
			Task { @MainActor [weak self] in
				guard let self else { return }
				if self.isDismissing {
					self.window?.orderOut(nil)
					self.window?.alphaValue = 1
					self.isDismissing = false
					if restoreParentKey { self.workspace.window?.makeKeyAndOrderFront(nil) }
				}
			}
		})
	}

	func dismiss()
	{
		animateOut(restoreParentKey: true)
	}

	func windowDidResignKey(_ notification: Notification)
	{
		animateOut(restoreParentKey: false)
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
			QuickOpenItem(title: "Quick Open…", subtitle: "File", symbolName: "magnifyingglass.circle", shortcut: "⌘P", kind: .command { [weak self] in self?.workspace.showQuickOpen(nil) }),
			QuickOpenItem(title: "Toggle Left Sidebar", subtitle: "View", symbolName: "sidebar.left", shortcut: "⌃⌘S", kind: .command { [weak self] in self?.workspace.toggleSidebar(nil) }),
			QuickOpenItem(title: "Toggle Right Sidebar", subtitle: "View", symbolName: "sidebar.right", shortcut: "⌥⌘I", kind: .command { [weak self] in self?.workspace.toggleFindSidebar(nil) }),
			QuickOpenItem(title: "Find in Document", subtitle: "Find", symbolName: "magnifyingglass", shortcut: "⌘F", kind: .command { [weak self] in
				self?.workspace.findSidebarController.setSearchScope(.currentFile)
				self?.workspace.showFindSidebar(replace: false)
			}),
			QuickOpenItem(title: "Find in Open Files", subtitle: "Find", symbolName: "doc.text.magnifyingglass", shortcut: "⇧⌘F", kind: .command { [weak self] in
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
				QuickOpenItem(title: "Toggle Line Numbers", subtitle: "View", symbolName: "list.number", shortcut: "⌥⌘L", kind: .command { doc.editorController?.toggleLineNumbers(nil) }),
				QuickOpenItem(title: "Toggle Invisible Characters", subtitle: "View", symbolName: "eye", shortcut: "⇧⌘I", kind: .command { doc.editorController?.toggleShowInvisibles(nil) }),
				QuickOpenItem(title: "Toggle Minimap", subtitle: "View", symbolName: "chart.bar.doc.horizontal", shortcut: "⌃⇧⌘M", kind: .command { doc.editorController?.toggleMinimap(nil) }),
				QuickOpenItem(title: "Toggle Word Wrap", subtitle: "View", symbolName: "text.word.spacing", shortcut: "⌃⌘W", kind: .command { Preferences.instance.wrapsLines.toggle() }),
			])
			if doc.editorController?.isMarkdownDocument == true {
				list.append(contentsOf: [
					QuickOpenItem(title: "Toggle Markdown Preview", subtitle: "Markdown", symbolName: "rectangle.split.2x1", shortcut: "⌃⌘P", kind: .command { doc.editorController?.toggleMarkdownPreview(nil) }),
					QuickOpenItem(title: "Toggle Markdown Formatting Bar", subtitle: "Markdown", symbolName: "bold", shortcut: "", kind: .command { doc.editorController?.toggleMarkdownToolbar(nil) }),
					QuickOpenItem(title: "Markdown: Editor Only", subtitle: "Markdown", symbolName: "doc.plaintext", shortcut: "", kind: .command { doc.editorController?.setMarkdownPreviewMode(.editor) }),
					QuickOpenItem(title: "Markdown: Split View", subtitle: "Markdown", symbolName: "rectangle.split.2x1", shortcut: "", kind: .command { doc.editorController?.setMarkdownPreviewMode(.split) }),
					QuickOpenItem(title: "Markdown: Preview Only", subtitle: "Markdown", symbolName: "doc.richtext", shortcut: "", kind: .command { doc.editorController?.setMarkdownPreviewMode(.preview) }),
					QuickOpenItem(title: "Export Markdown as HTML…", subtitle: "File", symbolName: "doc.badge.arrow.up", shortcut: "", kind: .command { doc.editorController?.exportMarkdownAsHTML(nil) }),
					QuickOpenItem(title: "Export Markdown as PDF…", subtitle: "File", symbolName: "doc.richtext", shortcut: "", kind: .command { doc.editorController?.exportMarkdownAsPDF(nil) }),
				])
			}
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
