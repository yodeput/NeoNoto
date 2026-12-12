import AppKit

@MainActor
private final class PanelAlignmentSpacerView: NSView
{
	private(set) var widthConstraint: NSLayoutConstraint!

	init()
	{
		super.init(frame: .zero)
		translatesAutoresizingMaskIntoConstraints = false
		widthConstraint = widthAnchor.constraint(equalToConstant: 0)
		NSLayoutConstraint.activate([widthConstraint, heightAnchor.constraint(equalToConstant: 1)])
	}

	required init?(coder: NSCoder) { return nil }

	override var intrinsicContentSize: NSSize
	{
		NSSize(width: widthConstraint?.constant ?? 0, height: 1)
	}
}

@MainActor
final class WorkspaceToolbarController: NSObject, NSToolbarDelegate, NSSearchFieldDelegate
{
	private unowned let workspace: WorkspaceWindowController
	private weak var searchItem: NSToolbarItem?
	private weak var overflowItem: NSMenuToolbarItem?
	private weak var searchedDocument: Document?
	let searchField = NSSearchField()
	let searchPopover = NSPopover()
	private var panelSpaceWidth: NSLayoutConstraint?
	private weak var panelSpaceItem: NSToolbarItem?
	private var customizationObservation: NSKeyValueObservation?
	private var isNormalizingToolbar = false
	private var collapsedToolbarItemIDs: Set<String> = []
	private var session: DocumentSession { workspace.session }

	init(workspace: WorkspaceWindowController)
	{
		self.workspace = workspace
		super.init()
		searchField.placeholderString = "Find in Document"
		searchField.setAccessibilityLabel("Find in Document")
		searchField.delegate = self
		searchField.target = self
		searchField.action = #selector(findNext(_:))
		searchField.sendsWholeSearchString = true
		searchField.sendsSearchStringImmediately = false
		let controller = NSViewController()
		controller.view = NSView(frame: NSRect(x: 0, y: 0, width: 340, height: 60))
		let navigation = NSSegmentedControl()
		navigation.segmentCount = 2
		navigation.trackingMode = .momentary
		for (index, symbol) in ["chevron.up", "chevron.down"].enumerated() {
			let title = index == 0 ? "Previous Match" : "Next Match"
			navigation.setImage(NSImage(systemSymbolName: symbol, accessibilityDescription: title), forSegment: index)
			navigation.setToolTip(title, forSegment: index)
			navigation.setWidth(24, forSegment: index)
		}
		navigation.target = self
		navigation.action = #selector(navigateSearch(_:))
		for view in [searchField, navigation] {
			view.translatesAutoresizingMaskIntoConstraints = false
			controller.view.addSubview(view)
		}
		NSLayoutConstraint.activate([
			searchField.leadingAnchor.constraint(equalTo: controller.view.leadingAnchor, constant: 16),
			searchField.trailingAnchor.constraint(equalTo: navigation.leadingAnchor, constant: -6),
			navigation.trailingAnchor.constraint(equalTo: controller.view.trailingAnchor, constant: -16),
			navigation.centerYAnchor.constraint(equalTo: searchField.centerYAnchor),
			searchField.centerYAnchor.constraint(equalTo: controller.view.centerYAnchor)
		])
		searchPopover.contentViewController = controller
		searchPopover.contentSize = NSSize(width: 340, height: 60)
		searchPopover.behavior = .transient
	}

	private func resolveActiveSpacerItem(in toolbar: NSToolbar) -> (NSToolbarItem, NSLayoutConstraint)?
	{
		if let item = panelSpaceItem, item.toolbar === toolbar, let width = panelSpaceWidth {
			return (item, width)
		}
		guard let item = toolbar.items.first(where: { $0.itemIdentifier.rawValue == "Window.EditorTrailingSpace" }) else {
			return nil
		}
		panelSpaceItem = item
		if let spacer = item.view as? PanelAlignmentSpacerView, let width = spacer.widthConstraint {
			panelSpaceWidth = width
			return (item, width)
		}
		return nil
	}

	private func resolveOverflowItem(in toolbar: NSToolbar) -> NSMenuToolbarItem?
	{
		if let item = overflowItem, item.toolbar === toolbar { return item }
		let found = toolbar.items.first(where: { $0.itemIdentifier.rawValue == "Window.EditorOverflow" }) as? NSMenuToolbarItem
		overflowItem = found
		return found
	}

	private func normalizeToolbarAlignmentSpacer()
	{
		guard !isNormalizingToolbar,
			  let toolbar = workspace.window?.toolbar,
			  !toolbar.customizationPaletteIsRunning else { return }
		let items = toolbar.items
		guard let rightToggleIndex = items.firstIndex(where: { $0.itemIdentifier.rawValue == "Window.ToggleFindSidebar" }) else {
			return
		}
		let spacerID = NSToolbarItem.Identifier("Window.EditorTrailingSpace")
		isNormalizingToolbar = true
		defer { isNormalizingToolbar = false }

		if let spacerIndex = items.firstIndex(where: { $0.itemIdentifier == spacerID }) {
			if spacerIndex != rightToggleIndex - 1 {
				toolbar.removeItem(at: spacerIndex)
				let updatedRightIndex = toolbar.items.firstIndex(where: { $0.itemIdentifier.rawValue == "Window.ToggleFindSidebar" }) ?? toolbar.items.count
				toolbar.insertItem(withItemIdentifier: spacerID, at: updatedRightIndex)
			}
		} else {
			toolbar.insertItem(withItemIdentifier: spacerID, at: rightToggleIndex)
		}
	}

	private func scheduleToolbarNormalization()
	{
		DispatchQueue.main.async { [weak self] in
			guard let self else { return }
			self.normalizeToolbarAlignmentSpacer()
			self.updateState()
			self.updatePanelAlignment()
		}
	}

	private func estimatedWidth(for identifier: NSToolbarItem.Identifier) -> CGFloat
	{
		switch identifier.rawValue {
		case "Editor.Indentation": return 74
		case "Editor.Search", "Window.EditorOverflow": return 40
		default: return 40
		}
	}

	private func isCollapsibleEditorItem(_ item: NSToolbarItem) -> Bool
	{
		let raw = item.itemIdentifier.rawValue
		return raw.hasPrefix("Editor.") || item.itemIdentifier == .print
	}

	private func collapsePriority(for identifier: NSToolbarItem.Identifier) -> Int
	{
		// Lower value collapses first when the editor panel gets narrower.
		switch identifier {
		case .print: return 0
		default:
			switch identifier.rawValue {
			case "Editor.Minimap": return 1
			case "Editor.LineNumbers": return 2
			case "Editor.GoToLine": return 3
			case "Editor.Invisibles": return 4
			case "Editor.Indentation": return 5
			case "Editor.Search": return 6
			default: return 3
			}
		}
	}

	private func rebuildOverflowMenu(for overflow: NSMenuToolbarItem, collapsedItems: [NSToolbarItem])
	{
		let menu = NSMenu(title: "More Editor Tools")
		menu.autoenablesItems = false
		let hasDocument = session.activeDocument != nil
		for item in collapsedItems {
			let raw = item.itemIdentifier.rawValue
			if raw == "Editor.Indentation" {
				let decrease = NSMenuItem(title: "Decrease Indentation", action: #selector(decreaseIndentationFromMenu(_:)), keyEquivalent: "")
				decrease.target = self
				decrease.image = NSImage(systemSymbolName: "decrease.indent", accessibilityDescription: "Decrease Indentation")
				decrease.isEnabled = hasDocument
				menu.addItem(decrease)
				let increase = NSMenuItem(title: "Increase Indentation", action: #selector(increaseIndentationFromMenu(_:)), keyEquivalent: "")
				increase.target = self
				increase.image = NSImage(systemSymbolName: "increase.indent", accessibilityDescription: "Increase Indentation")
				increase.isEnabled = hasDocument
				menu.addItem(increase)
			} else if item.itemIdentifier == .print {
				let printItem = NSMenuItem(title: "Print…", action: #selector(NSDocument.printDocument(_:)), keyEquivalent: "")
				printItem.image = NSImage(systemSymbolName: "printer", accessibilityDescription: "Print")
				printItem.isEnabled = hasDocument
				menu.addItem(printItem)
			} else {
				let title = item.toolTip ?? item.label
				let menuItem = NSMenuItem(title: title, action: item.action, keyEquivalent: "")
				menuItem.target = item.target
				menuItem.image = item.image ?? (item.view as? NSButton)?.image
				menuItem.isEnabled = raw.hasPrefix("Editor.") ? hasDocument : true
				menu.addItem(menuItem)
			}
		}
		overflow.menu = menu
	}

	private func updateResponsiveToolbarCollapse(editorFrame: NSRect, in toolbar: NSToolbar)
	{
		guard #available(macOS 15.0, *), !toolbar.customizationPaletteIsRunning else { return }
		let items = toolbar.items
		let collapsible = items.filter { isCollapsibleEditorItem($0) }
		guard !collapsible.isEmpty else {
			if let overflow = resolveOverflowItem(in: toolbar) { overflow.isHidden = true }
			collapsedToolbarItemIDs.removeAll()
			return
		}

		let sharesWindowControls = editorFrame.minX < 132
		let titleMovesToSecondRow = sharesWindowControls && editorFrame.width < 440
		let leadingReserve: CGFloat = titleMovesToSecondRow ? 132 : (sharesWindowControls ? 230 : 148)
		let rightSidebarClosed = workspace.findSidebarItem.isCollapsed
		let trailingReserve: CGFloat = rightSidebarClosed ? 56 : 16
		let availableWidth = max(0, editorFrame.width - leadingReserve - trailingReserve)

		let totalNeeded = collapsible.reduce(CGFloat(0)) { $0 + estimatedWidth(for: $1.itemIdentifier) }
			+ CGFloat(max(0, collapsible.count - 1)) * 6

		var hiddenIDs: Set<String> = []
		if totalNeeded > availableWidth {
			let overflowWidth: CGFloat = 44
			var currentWidth = totalNeeded + overflowWidth
			let sortedByCollapseOrder = collapsible.sorted {
				collapsePriority(for: $0.itemIdentifier) < collapsePriority(for: $1.itemIdentifier)
			}
			for item in sortedByCollapseOrder where currentWidth > availableWidth {
				hiddenIDs.insert(item.itemIdentifier.rawValue)
				currentWidth -= (estimatedWidth(for: item.itemIdentifier) + 6)
			}
		}

		collapsedToolbarItemIDs = hiddenIDs
		for item in collapsible {
			let shouldHide = hiddenIDs.contains(item.itemIdentifier.rawValue)
			if item.isHidden != shouldHide { item.isHidden = shouldHide }
		}

		// Hide redundant fixed .space separators between collapsed editor items.
		let spacerIndex = items.firstIndex(where: { $0.itemIdentifier.rawValue == "Window.EditorTrailingSpace" })
		for (index, item) in items.enumerated() where item.itemIdentifier == .space {
			if let spacerIndex, index == spacerIndex - 1 {
				if item.isHidden { item.isHidden = false }
				continue
			}
			let prevHidden = index > 0 && isCollapsibleEditorItem(items[index - 1]) && items[index - 1].isHidden
			let nextHidden = index + 1 < items.count && isCollapsibleEditorItem(items[index + 1]) && items[index + 1].isHidden
			let shouldHideSpace = prevHidden && nextHidden
			if item.isHidden != shouldHideSpace { item.isHidden = shouldHideSpace }
		}

		if let overflow = resolveOverflowItem(in: toolbar) {
			let collapsedInOrder = collapsible.filter { hiddenIDs.contains($0.itemIdentifier.rawValue) }
			let shouldHideOverflow = collapsedInOrder.isEmpty
			if overflow.isHidden != shouldHideOverflow { overflow.isHidden = shouldHideOverflow }
			if !shouldHideOverflow {
				rebuildOverflowMenu(for: overflow, collapsedItems: collapsedInOrder)
			}
		}
	}

	func updatePanelAlignment()
	{
		guard let window = workspace.window,
			  let content = window.contentView,
			  let toolbar = window.toolbar else { return }
		let card = workspace.editorPanelController.cardView
		let editorFrame = card.convert(card.bounds, to: nil)
		updateResponsiveToolbarCollapse(editorFrame: editorFrame, in: toolbar)

		guard let (spacerItem, widthConstraint) = resolveActiveSpacerItem(in: toolbar) else { return }
		let referenceView: NSView? = {
			if let button = searchItem?.view, button.window === window, !button.isHiddenOrHasHiddenAncestor { return button }
			return toolbar.items.last(where: { $0.itemIdentifier.rawValue.hasPrefix("Editor.") && $0.view?.window === window && $0.view?.isHiddenOrHasHiddenAncestor == false })?.view
		}()
		let topMargin: CGFloat
		if let button = referenceView {
			topMargin = max(0, editorFrame.maxY - button.convert(button.bounds, to: nil).maxY)
		} else { topMargin = 4 }

		let items = toolbar.items
		let spacerIndex = items.firstIndex(where: { $0 === spacerItem })
		let hasLeadingSpace = spacerIndex.map { $0 > 0 && items[$0 - 1].itemIdentifier == .space } ?? true
		// The trailing toggle and native inter-item spacing occupy 60 points (44 without a preceding .space).
		// Leave the same inset beside the trailing editor control as above the editor's toolbar buttons.
		let trailingOffset: CGFloat = hasLeadingSpace ? 60 : 44
		let targetWidth = max(0, content.bounds.width - editorFrame.maxX - trailingOffset + topMargin)
		let shouldHide = workspace.findSidebarItem.isCollapsed && targetWidth <= 0.5
		if #available(macOS 15.0, *) {
			if spacerItem.isHidden != shouldHide { spacerItem.isHidden = shouldHide }
		}
		let width = shouldHide ? 0 : targetWidth
		if abs(widthConstraint.constant - width) > 0.25 {
			widthConstraint.constant = width
			spacerItem.view?.invalidateIntrinsicContentSize()
			spacerItem.minSize = NSSize(width: width, height: 1)
			spacerItem.maxSize = NSSize(width: width, height: 1)
		}
	}

	func makeToolbar() -> ManagedToolbar
	{
		// A new configuration adopts the revised default once; subsequent customization persists.
		let toolbar = ManagedToolbar(identifier: "Window.NativeEditorToolbar.EditorTrailingControls.v10")
		toolbar.delegate = self
		toolbar.allowsUserCustomization = true
		toolbar.autosavesConfiguration = true
		toolbar.displayMode = .iconOnly
		customizationObservation = toolbar.observe(\.customizationPaletteIsRunning, options: [.old, .new]) { [weak self] _, change in
			guard change.oldValue == true, change.newValue == false else { return }
			Task { @MainActor [weak self] in
				self?.normalizeToolbarAlignmentSpacer()
				self?.updateState()
				self?.updatePanelAlignment()
			}
		}
		DispatchQueue.main.async { [weak self] in
			self?.normalizeToolbarAlignmentSpacer()
			self?.updatePanelAlignment()
		}
		return toolbar
	}

	func updateState()
	{
		if searchedDocument !== session.activeDocument {
			collapseSearch()
			searchedDocument = session.activeDocument
		}
		let hasDocument = session.activeDocument != nil
		for item in workspace.window?.toolbar?.items ?? [] where item.itemIdentifier.rawValue.hasPrefix("Editor.") {
			item.isEnabled = hasDocument
			(item.view as? NSControl)?.isEnabled = hasDocument
		}
		if let toolbar = workspace.window?.toolbar,
		   let overflow = resolveOverflowItem(in: toolbar),
		   !collapsedToolbarItemIDs.isEmpty {
			let collapsed = toolbar.items.filter { collapsedToolbarItemIDs.contains($0.itemIdentifier.rawValue) }
			rebuildOverflowMenu(for: overflow, collapsedItems: collapsed)
		}
	}

	func toolbarWillAddItem(_ notification: Notification)
	{
		guard let item = notification.userInfo?["item"] as? NSToolbarItem else { return }
		if item.itemIdentifier.rawValue == "Window.EditorTrailingSpace" {
			panelSpaceItem = item
			if let spacer = item.view as? PanelAlignmentSpacerView {
				panelSpaceWidth = spacer.widthConstraint
			}
		} else if item.itemIdentifier.rawValue == "Editor.Search" {
			searchItem = item
		} else if let menuItem = item as? NSMenuToolbarItem, item.itemIdentifier.rawValue == "Window.EditorOverflow" {
			overflowItem = menuItem
		}
		if item.itemIdentifier.rawValue.hasPrefix("Editor.") {
			let hasDocument = session.activeDocument != nil
			item.isEnabled = hasDocument
			(item.view as? NSControl)?.isEnabled = hasDocument
		}
		scheduleToolbarNormalization()
	}

	func toolbarDidRemoveItem(_ notification: Notification)
	{
		guard let item = notification.userInfo?["item"] as? NSToolbarItem else { return }
		if item === panelSpaceItem {
			panelSpaceItem = nil
			panelSpaceWidth = nil
		}
		if item === searchItem {
			searchItem = nil
		}
		if item === overflowItem {
			overflowItem = nil
		}
		scheduleToolbarNormalization()
	}

	func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier]
	{
		return [.init("Window.ToggleSidebar"), .flexibleSpace, .init("Editor.Indentation"), .space,
				.init("Editor.Invisibles"), .init("Editor.GoToLine"), .space, .init("Window.EditorOverflow"),
				.init("Editor.Search"), .space, .init("Window.EditorTrailingSpace"), .init("Window.ToggleFindSidebar")]
	}

	func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier]
	{
		return Array(Set(toolbarDefaultItemIdentifiers(toolbar) + [.init("Editor.LineNumbers"), .init("Editor.Minimap"), .print]))
	}

	func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem?
	{
		if identifier.rawValue == "Window.EditorOverflow" {
			let item = NSMenuToolbarItem(itemIdentifier: identifier)
			item.label = "More Tools"
			item.toolTip = "More Editor Tools"
			item.image = NSImage(systemSymbolName: "ellipsis.circle", accessibilityDescription: "More Editor Tools")
			item.showsIndicator = false
			item.isBordered = true
			item.visibilityPriority = .standard
			if #available(macOS 15.0, *), flag {
				item.isHidden = true
			}
			if flag {
				overflowItem = item
			}
			return item
		}
		if identifier.rawValue == "Window.EditorTrailingSpace" {
			let item = NSToolbarItem(itemIdentifier: identifier)
			item.label = "Editor Panel Alignment"
			item.isBordered = false
			item.visibilityPriority = .high
			let space = PanelAlignmentSpacerView()
			item.view = space
			if flag {
				panelSpaceItem = item
				panelSpaceWidth = space.widthConstraint
			}
			return item
		}
		if identifier.rawValue == "Editor.Search" {
			let item = NSToolbarItem(itemIdentifier: identifier)
			item.label = "Search"
			item.toolTip = "Find in Document"
			let button = NSButton(image: NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "Find in Document") ?? NSImage(),
				target: self, action: #selector(expandSearch(_:)))
			button.bezelStyle = .texturedRounded
			button.setAccessibilityLabel("Find in Document")
			button.toolTip = item.toolTip
			item.view = button
			item.target = self
			item.action = #selector(expandSearch(_:))
			item.autovalidates = false
			item.visibilityPriority = .standard
			let menuRep = NSMenuItem(title: "Find in Document", action: #selector(expandSearch(_:)), keyEquivalent: "")
			menuRep.target = self
			item.menuFormRepresentation = menuRep
			if flag {
				let hasDocument = session.activeDocument != nil
				item.isEnabled = hasDocument
				button.isEnabled = hasDocument
				searchItem = item
			}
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
			item.visibilityPriority = .low
			let menuRep = NSMenuItem(title: "Indentation", action: nil, keyEquivalent: "")
			let submenu = NSMenu(title: "Indentation")
			let dec = NSMenuItem(title: "Decrease Indentation", action: #selector(decreaseIndentationFromMenu(_:)), keyEquivalent: "")
			dec.target = self
			let inc = NSMenuItem(title: "Increase Indentation", action: #selector(increaseIndentationFromMenu(_:)), keyEquivalent: "")
			inc.target = self
			submenu.addItem(dec)
			submenu.addItem(inc)
			menuRep.submenu = submenu
			item.menuFormRepresentation = menuRep
			if flag {
				let hasDocument = session.activeDocument != nil
				item.isEnabled = hasDocument
				control.isEnabled = hasDocument
			}
			return item
		}
		let commands: [String: (String, String, Selector)] = [
			"Window.ToggleSidebar": ("sidebar.left", "Toggle Left Sidebar", #selector(toggleSidebar(_:))),
			"Window.ToggleFindSidebar": ("sidebar.right", "Toggle Right Sidebar", #selector(toggleFindSidebar(_:))),
			"Editor.Invisibles": ("eye", "Show Invisible Characters", #selector(toggleInvisibles(_:))),
			"Editor.GoToLine": ("arrow.right.to.line", "Go to Line", #selector(goToLine(_:))),
			"Editor.LineNumbers": ("list.number", "Line Numbers", #selector(toggleLineNumbers(_:))),
			"Editor.Minimap": ("chart.bar.doc.horizontal", "Minimap", #selector(toggleMinimap(_:)))
		]
		guard let command = commands[identifier.rawValue] else { return nil }
		let item = NSToolbarItem(itemIdentifier: identifier)
		item.label = command.1
		item.toolTip = command.1
		item.image = NSImage(systemSymbolName: command.0, accessibilityDescription: command.1)
			?? NSImage(systemSymbolName: "sidebar.right", accessibilityDescription: command.1)
		item.target = self
		item.action = command.2
		item.isBordered = true
		item.autovalidates = false
		item.visibilityPriority = identifier.rawValue.hasPrefix("Window.") ? .high : .low
		if flag && identifier.rawValue.hasPrefix("Editor.") {
			item.isEnabled = session.activeDocument != nil
		}
		return item
	}

	@IBAction private func toggleSidebar(_ sender: Any?) { workspace.toggleSidebar(sender) }
	@IBAction private func toggleFindSidebar(_ sender: Any?)
	{
		workspace.toggleFindSidebar(sender)
		if workspace.findSidebarItem.isCollapsed && searchField.stringValue.isEmpty {
			session.activeDocument?.editorController?.textView?.highlightedSearchRanges = []
		}
	}
	@IBAction private func expandSearch(_ sender: Any?)
	{
		guard session.activeDocument != nil, let anchor = (sender as? NSView) ?? searchItem?.view, anchor.window != nil else { return }
		if searchPopover.isShown { searchPopover.performClose(sender); return }
		searchPopover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
		searchPopover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: anchor.isFlipped ? .maxY : .minY)
		searchField.window?.makeFirstResponder(searchField)
	}

	private func collapseSearch()
	{
		searchPopover.performClose(nil)
		searchField.stringValue = ""
		searchedDocument?.editorController?.textView?.highlightedSearchRanges = []
		if workspace.findSidebarItem.isCollapsed {
			session.activeDocument?.editorController?.textView?.highlightedSearchRanges = []
		}
	}

	func controlTextDidChange(_ notification: Notification) { findMatch(advance: false) }
	@IBAction private func findNext(_ sender: Any?)
	{
		if searchField.stringValue.isEmpty {
			collapseSearch()
			workspace.window?.makeFirstResponder(session.activeDocument?.editorController?.textView)
		} else { findMatch(advance: true) }
	}
	@IBAction private func navigateSearch(_ sender: NSSegmentedControl) { findMatch(advance: true, backwards: sender.selectedSegment == 0) }
	private func findMatch(advance: Bool, backwards: Bool = false)
	{
		guard let editor = session.activeDocument?.editorController?.textView else { return }
		guard !searchField.stringValue.isEmpty else {
			if workspace.findSidebarItem.isCollapsed { editor.highlightedSearchRanges = [] }
			return
		}
		let text = editor.string as NSString
		if text.length <= SyntaxHighlighter.maximumUTF16Length {
			var allMatches: [NSRange] = []
			var cursor = 0
			while cursor < text.length {
				let found = text.range(of: searchField.stringValue, options: [.caseInsensitive], range: NSRange(location: cursor, length: text.length - cursor))
				if found.location == NSNotFound { break }
				allMatches.append(found)
				cursor = max(found.location + 1, NSMaxRange(found))
			}
			editor.highlightedSearchRanges = allMatches
		}
		let selection = editor.selectedRange()
		let start = advance ? min(backwards ? selection.location : NSMaxRange(selection), text.length) : 0
		let options: NSString.CompareOptions = backwards ? [.caseInsensitive, .backwards] : [.caseInsensitive]
		let range = backwards ? NSRange(location: 0, length: start) : NSRange(location: start, length: text.length - start)
		var match = text.range(of: searchField.stringValue, options: options, range: range)
		if match.location == NSNotFound {
			let wrapped = backwards ? NSRange(location: start, length: text.length - start) : NSRange(location: 0, length: start)
			match = text.range(of: searchField.stringValue, options: options, range: wrapped)
		}
		guard match.location != NSNotFound else { return }
		editor.setSelectedRange(match)
		editor.scrollRangeToVisible(match)
	}
	func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool
	{
		guard commandSelector == #selector(NSResponder.cancelOperation(_:)) else { return false }
		collapseSearch()
		workspace.window?.makeFirstResponder(session.activeDocument?.editorController?.textView)
		return true
	}
	@IBAction private func changeIndentation(_ sender: NSSegmentedControl)
	{
		if sender.selectedSegment == 0 { session.activeDocument?.decreaseIndentation(sender) }
		else if sender.selectedSegment == 1 { session.activeDocument?.increaseIndentation(sender) }
	}
	@IBAction private func decreaseIndentationFromMenu(_ sender: Any?) { session.activeDocument?.decreaseIndentation(sender) }
	@IBAction private func increaseIndentationFromMenu(_ sender: Any?) { session.activeDocument?.increaseIndentation(sender) }
	@IBAction private func toggleInvisibles(_ sender: Any?) { session.activeDocument?.editorController?.toggleShowInvisibles(sender) }
	@IBAction private func goToLine(_ sender: Any?) { session.activeDocument?.editorController?.jumpToALine(sender) }
	@IBAction private func toggleLineNumbers(_ sender: Any?) { session.activeDocument?.editorController?.toggleLineNumbers(sender) }
	@IBAction private func toggleMinimap(_ sender: Any?) { session.activeDocument?.editorController?.toggleMinimap(sender) }
}

/// Search operates on immutable UTF-16 snapshots; replacements go through NSTextView's undo system.
struct DocumentSearch
{
	var query: String
	var matchCase = false
	var wholeWord = false
	var regularExpression = false

	func expression() throws -> NSRegularExpression
	{
		var pattern = regularExpression ? query : NSRegularExpression.escapedPattern(for: query)
		if wholeWord { pattern = "(?<![\\p{L}\\p{N}_])(?:" + pattern + ")(?![\\p{L}\\p{N}_])" }
		return try NSRegularExpression(pattern: pattern, options: matchCase ? [] : [.caseInsensitive])
	}

	func matches(in text: String, range: NSRange) throws -> [NSTextCheckingResult]
	{
		guard !query.isEmpty else { return [] }
		return try expression().matches(in: text, range: range)
	}
}

@MainActor
private final class FindReplaceStackView: NSStackView
{
	override var isFlipped: Bool { true }
}

@MainActor
final class FindReplaceSidebarController: NSViewController, NSSearchFieldDelegate
{
	var editorProvider: (() -> EditorView?)?
	var closeHandler: (() -> Void)?
	let findField = NSSearchField()
	let replaceField = NSTextField()
	let matchCase = NSButton(checkboxWithTitle: "Match Case", target: nil, action: nil)
	let wholeWord = NSButton(checkboxWithTitle: "Whole Words", target: nil, action: nil)
	let regex = NSButton(checkboxWithTitle: "Regular Expression", target: nil, action: nil)
	let wrap = NSButton(checkboxWithTitle: "Wrap Around", target: nil, action: nil)
	let selectionOnly = NSButton(checkboxWithTitle: "In Selection", target: nil, action: nil)
	private let status = NSTextField(wrappingLabelWithString: "Enter text to find in this document.")
	private var actionButtons: [NSButton] = []
	private weak var observedEditor: EditorView?
	private var scope: NSRange?
	private var textObservation: NSObjectProtocol?
	private var selectionObservation: NSObjectProtocol?
	private var isReplacing = false
	private var lastMatch: NSRange?

	var search: DocumentSearch {
		DocumentSearch(query: findField.stringValue, matchCase: matchCase.state == .on,
					   wholeWord: wholeWord.state == .on, regularExpression: regex.state == .on)
	}

	override func loadView()
	{
		view = NSView()
		let title = NSTextField(labelWithString: "Find and Replace")
		title.font = .systemFont(ofSize: 13, weight: .semibold)
		let close = NSButton(image: NSImage(systemSymbolName: "xmark", accessibilityDescription: "Close Find and Replace") ?? NSImage(),
							 target: self, action: #selector(closePanel(_:)))
		close.bezelStyle = .inline
		close.setAccessibilityLabel("Close Find and Replace")
		let spacer = NSView()
		let header = NSStackView(views: [title, spacer, close])
		header.distribution = .fill
		findField.placeholderString = "Find"
		findField.setAccessibilityLabel("Find")
		findField.delegate = self
		findField.target = self
		findField.action = #selector(findNext(_:))
		findField.sendsSearchStringImmediately = true
		findField.sendsWholeSearchString = true
		replaceField.placeholderString = "Replace with"
		replaceField.setAccessibilityLabel("Replace with")
		replaceField.delegate = self
		replaceField.isAutomaticTextCompletionEnabled = false
		wrap.state = .on
		for option in [matchCase, wholeWord, regex, wrap, selectionOnly] {
			option.target = self
			option.action = #selector(optionsChanged(_:))
		}
		regex.toolTip = "Use regular expressions. Replacement supports capture groups such as $1."
		selectionOnly.toolTip = "Search within the current editor selection."
		let navigation = NSStackView(views: [button("Previous", #selector(findPrevious(_:))), button("Next", #selector(findNext(_:)))])
		navigation.distribution = .fillEqually
		let replacements = NSStackView(views: [button("Replace", #selector(replace(_:))), button("Replace & Find", #selector(replaceAndFind(_:)))])
		replacements.distribution = .fillEqually
		status.textColor = .secondaryLabelColor
		status.setAccessibilityLabel("Search Results")
		let stack = FindReplaceStackView(views: [header, NSTextField(labelWithString: "Find"), findField,
									  navigation, NSTextField(labelWithString: "Replace with"), replaceField,
									  replacements, button("Replace All", #selector(replaceAll(_:))),
									  matchCase, wholeWord, regex, wrap, selectionOnly,
									  button("Select All Matches", #selector(selectAllMatches(_:))), status])
		stack.orientation = .vertical
		stack.alignment = .leading
		stack.spacing = 10
		stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
		stack.translatesAutoresizingMaskIntoConstraints = false
		let scroll = NSScrollView()
		scroll.drawsBackground = false
		scroll.hasVerticalScroller = true
		scroll.autohidesScrollers = true
		scroll.documentView = stack
		scroll.translatesAutoresizingMaskIntoConstraints = false
		view.addSubview(scroll)
		NSLayoutConstraint.activate([
			scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
			scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
			scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
			scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
			stack.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
			stack.trailingAnchor.constraint(equalTo: scroll.contentView.trailingAnchor),
			stack.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
			stack.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor)
		])
		for child in [header, findField, replaceField, navigation, replacements, status] {
			child.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32).isActive = true
		}
		updateEditor()
	}

	private func button(_ title: String, _ action: Selector) -> NSButton
	{
		let button = NSButton(title: title, target: self, action: action)
		button.bezelStyle = .rounded
		actionButtons.append(button)
		return button
	}

	func focus(replace: Bool)
	{
		_ = view
		updateEditor()
		view.window?.makeFirstResponder(replace ? replaceField : findField)
	}

	func updateEditor()
	{
		guard isViewLoaded else { return }
		let editor = editorProvider?()
		if observedEditor !== editor {
			observedEditor?.highlightedSearchRanges = []
			if let observer = textObservation { NotificationCenter.default.removeObserver(observer) }
			if let observer = selectionObservation { NotificationCenter.default.removeObserver(observer) }
			observedEditor = editor
			scope = nil
			lastMatch = nil
			selectionOnly.state = .off
			if let editor = editor {
				textObservation = NotificationCenter.default.addObserver(forName: NSText.didChangeNotification, object: editor, queue: .main) { [weak self] _ in
					guard let self = self, !self.isReplacing else { return }
					// A text edit invalidates the captured selection scope.
					self.scope = nil
					self.selectionOnly.state = .off
					self.lastMatch = nil
					self.refresh()
				}
				selectionObservation = NotificationCenter.default.addObserver(forName: NSTextView.didChangeSelectionNotification, object: editor, queue: .main) { [weak self] _ in
					self?.refresh()
				}
			}
		}
		findField.isEnabled = editor != nil
		replaceField.isEnabled = editor?.isEditable == true
		for option in [matchCase, wholeWord, regex, wrap, selectionOnly] { option.isEnabled = editor != nil }
		refresh()
	}

	deinit
	{
		if let observer = textObservation { NotificationCenter.default.removeObserver(observer) }
		if let observer = selectionObservation { NotificationCenter.default.removeObserver(observer) }
	}

	private func results() throws -> (EditorView, String, [NSTextCheckingResult])?
	{
		guard let editor = editorProvider?() else { return nil }
		let snapshot = editor.string
		let length = snapshot.utf16.count
		let range = scope.map { NSIntersectionRange($0, NSRange(location: 0, length: length)) } ?? NSRange(location: 0, length: length)
		return (editor, snapshot, try search.matches(in: snapshot, range: range))
	}

	private func refresh()
	{
		do {
			guard let (editor, _, matches) = try results() else {
				status.stringValue = "Open a document to find and replace text."
				actionButtons.forEach { $0.isEnabled = false }
				return
			}
			editor.highlightedSearchRanges = findField.stringValue.isEmpty ? [] : matches.map { $0.range }
			let hasMatches = !matches.isEmpty
			for button in actionButtons {
				button.isEnabled = hasMatches && (!button.title.hasPrefix("Replace") || editor.isEditable)
				if button.action == #selector(replace(_:)) {
					button.isEnabled = editor.isEditable && matches.contains { $0.range == editor.selectedRange() }
				}
			}
			if findField.stringValue.isEmpty { status.stringValue = "Enter text to find in this document." }
			else if let index = matches.firstIndex(where: { $0.range == editor.selectedRange() }) {
				status.stringValue = "Match \(index + 1) of \(matches.count)"
			} else { status.stringValue = matches.isEmpty ? "No matches." : "\(matches.count) matches" }
		} catch {
			editorProvider?()?.highlightedSearchRanges = []
			status.stringValue = "Invalid regular expression: \(error.localizedDescription)"
			actionButtons.forEach { $0.isEnabled = false }
		}
	}

	func controlTextDidChange(_ notification: Notification)
	{
		lastMatch = nil
		refresh()
	}

	@objc private func optionsChanged(_ sender: NSButton)
	{
		if sender === selectionOnly {
			if sender.state == .on, let range = editorProvider?()?.selectedRange(), range.length > 0 { scope = range }
			else { scope = nil; selectionOnly.state = .off }
		}
		lastMatch = nil
		refresh()
	}

	@objc func findNext(_ sender: Any?) { navigate(backwards: false) }
	@objc func findPrevious(_ sender: Any?) { navigate(backwards: true) }

	private func navigate(backwards: Bool)
	{
		do {
			guard let (editor, _, matches) = try results(), !matches.isEmpty else { refresh(); return }
			let selection = editor.selectedRange()
			let match: NSTextCheckingResult?
			if backwards {
				match = matches.last(where: { NSMaxRange($0.range) <= selection.location && $0.range != lastMatch })
					?? (wrap.state == .on ? matches.last : nil)
			} else {
				match = matches.first(where: { $0.range.location >= NSMaxRange(selection) && $0.range != lastMatch })
					?? (wrap.state == .on ? matches.first : nil)
			}
			guard let match = match else { status.stringValue = backwards ? "Beginning of document reached." : "End of document reached."; return }
			lastMatch = match.range
			editor.setSelectedRange(match.range)
			editor.scrollRangeToVisible(match.range)
			editor.showFindIndicator(for: match.range)
			refresh()
		} catch { refresh() }
	}

	func useSelection()
	{
		guard let editor = editorProvider?(), editor.selectedRange().length > 0 else { return }
		findField.stringValue = (editor.string as NSString).substring(with: editor.selectedRange())
		lastMatch = nil
		refresh()
	}

	@objc func replace(_ sender: Any?)
	{
		do {
			guard let (editor, snapshot, matches) = try results(), editor.isEditable,
				let match = matches.first(where: { $0.range == editor.selectedRange() }) else { return }
			let replacement = try replacementString(match: match, snapshot: snapshot)
			apply(editor: editor, ranges: [match.range], replacements: [replacement])
		} catch { refresh() }
	}

	@objc func replaceAndFind(_ sender: Any?) { replace(sender); findNext(sender) }

	@objc func replaceAll(_ sender: Any?)
	{
		do {
			guard let (editor, snapshot, matches) = try results(), editor.isEditable, !matches.isEmpty else { return }
			let replacements = try matches.map { try replacementString(match: $0, snapshot: snapshot) }
			apply(editor: editor, ranges: matches.map { $0.range }, replacements: replacements)
			status.stringValue = "Replaced \(matches.count) matches."
		} catch { refresh() }
	}

	func replaceAllInSelection()
	{
		guard let range = editorProvider?()?.selectedRange(), range.length > 0 else { return }
		let previous = scope
		scope = range
		replaceAll(nil)
		scope = previous
		refresh()
	}

	private func replacementString(match: NSTextCheckingResult, snapshot: String) throws -> String
	{
		if !search.regularExpression { return replaceField.stringValue }
		return try search.expression().replacementString(for: match, in: snapshot, offset: 0, template: replaceField.stringValue)
	}

	private func apply(editor: EditorView, ranges: [NSRange], replacements: [String])
	{
		guard let first = ranges.first, let last = ranges.last, let storage = editor.textStorage else { return }
		let affectedRange = NSRange(location: first.location, length: NSMaxRange(last) - first.location)
		let replacement = NSMutableString(string: (editor.string as NSString).substring(with: affectedRange))
		for (range, string) in zip(ranges, replacements).reversed() {
			replacement.replaceCharacters(in: NSRange(location: range.location - affectedRange.location, length: range.length), with: string)
		}
		isReplacing = true
		defer { isReplacing = false }
		editor.breakUndoCoalescing()
		editor.undoManager?.beginUndoGrouping()
		defer { editor.undoManager?.endUndoGrouping() }
		guard editor.shouldChangeText(in: affectedRange, replacementString: replacement as String) else { return }
		storage.replaceCharacters(in: affectedRange, with: replacement as String)
		editor.didChangeText()
		if let range = ranges.first, let string = replacements.first {
			editor.setSelectedRange(NSRange(location: range.location + string.utf16.count, length: 0))
		}
		editor.undoManager?.setActionName("Replace")
		if let scope = scope {
			let delta = zip(ranges, replacements).reduce(0) { $0 + $1.1.utf16.count - $1.0.length }
			self.scope = NSRange(location: scope.location, length: max(0, scope.length + delta))
		}
		lastMatch = nil
		refresh()
	}

	@objc func selectAllMatches(_ sender: Any?)
	{
		do {
			guard let (editor, _, matches) = try results(), !matches.isEmpty else { return }
			editor.selectedRanges = matches.map { NSValue(range: $0.range) }
			editor.scrollRangeToVisible(matches[0].range)
			refresh()
		} catch { refresh() }
	}

	@objc private func closePanel(_ sender: Any?)
	{
		observedEditor?.highlightedSearchRanges = []
		closeHandler?()
	}

	func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool
	{
		if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
			observedEditor?.highlightedSearchRanges = []
			closeHandler?()
			return true
		}
		return false
	}
}
