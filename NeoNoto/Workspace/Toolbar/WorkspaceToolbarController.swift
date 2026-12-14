import AppKit

@available(macOS 26.0, *)
private final class LiquidGlassCapsuleView: NSGlassEffectView
{
	override init(frame frameRect: NSRect)
	{
		super.init(frame: frameRect)
		style = .regular
		cornerRadius = 14.0
	}

	required init?(coder: NSCoder)
	{
		super.init(coder: coder)
		style = .regular
		cornerRadius = 14.0
	}

	override func layout()
	{
		super.layout()
		let capsuleRadius = bounds.height / 2.0
		if capsuleRadius > 0, abs(cornerRadius - capsuleRadius) > 0.25 {
			cornerRadius = capsuleRadius
		}
	}
}

private final class NonInteractiveOverlayView: NSView
{
	override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// Wraps an NSTextField or NSSearchField in a native macOS 26+ Liquid Glass capsule,
/// falling back to the standard native AppKit field appearance on earlier macOS versions.
@MainActor
final class LiquidGlassInputContainer: NSView
{
	let field: NSTextField
	private let usesLiquidGlass: Bool
	private var focusRingView: NonInteractiveOverlayView?
	private var observers: [NSObjectProtocol] = []
	private var isFocused = false {
		didSet {
			guard isFocused != oldValue else { return }
			updateFocusRing(animated: true)
		}
	}

	init(field: NSTextField, symbolName: String? = nil, height: CGFloat = 28)
	{
		self.field = field
		if #available(macOS 26.0, *) {
			self.usesLiquidGlass = true
		} else {
			self.usesLiquidGlass = false
		}
		super.init(frame: .zero)
		translatesAutoresizingMaskIntoConstraints = false
		field.translatesAutoresizingMaskIntoConstraints = false
		setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
		setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
		field.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
		field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

		if #available(macOS 26.0, *) {
			configureLiquidGlass(symbolName: symbolName, height: height)
		} else {
			configureNativeFallback()
		}
	}

	required init?(coder: NSCoder) { fatalError() }

	deinit
	{
		observers.forEach(NotificationCenter.default.removeObserver)
	}

	@available(macOS 26.0, *)
	private func configureLiquidGlass(symbolName: String?, height: CGFloat)
	{
		field.isBezeled = false
		field.isBordered = false
		field.drawsBackground = false
		field.focusRingType = .none
		field.usesSingleLineMode = true
		field.cell?.isScrollable = true
		if let searchCell = field.cell as? NSSearchFieldCell {
			// Prevent AppKit from drawing a built-in search icon over the placeholder text.
			searchCell.searchButtonCell = nil
		}

		let glassView = LiquidGlassCapsuleView()
		glassView.translatesAutoresizingMaskIntoConstraints = false

		let innerContent = NSView()
		innerContent.translatesAutoresizingMaskIntoConstraints = false
		glassView.contentView = innerContent

		let ring = NonInteractiveOverlayView()
		ring.wantsLayer = true
		ring.layer?.borderWidth = 1.5
		ring.layer?.cornerCurve = .continuous
		ring.layer?.masksToBounds = true
		ring.translatesAutoresizingMaskIntoConstraints = false
		focusRingView = ring

		addSubview(glassView)
		addSubview(ring)

		innerContent.addSubview(field)
		var constraints: [NSLayoutConstraint] = [
			heightAnchor.constraint(equalToConstant: height),
			glassView.leadingAnchor.constraint(equalTo: leadingAnchor),
			glassView.trailingAnchor.constraint(equalTo: trailingAnchor),
			glassView.topAnchor.constraint(equalTo: topAnchor),
			glassView.bottomAnchor.constraint(equalTo: bottomAnchor),
			innerContent.leadingAnchor.constraint(equalTo: glassView.leadingAnchor),
			innerContent.trailingAnchor.constraint(equalTo: glassView.trailingAnchor),
			innerContent.topAnchor.constraint(equalTo: glassView.topAnchor),
			innerContent.bottomAnchor.constraint(equalTo: glassView.bottomAnchor),
			ring.leadingAnchor.constraint(equalTo: leadingAnchor),
			ring.trailingAnchor.constraint(equalTo: trailingAnchor),
			ring.topAnchor.constraint(equalTo: topAnchor),
			ring.bottomAnchor.constraint(equalTo: bottomAnchor),
			field.trailingAnchor.constraint(equalTo: innerContent.trailingAnchor, constant: -8),
			field.centerYAnchor.constraint(equalTo: innerContent.centerYAnchor),
		]

		if let symbolName {
			let iconSize: CGFloat = height >= 32 ? 14 : 11.5
			let iconView = NSImageView()
			iconView.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
				.withSymbolConfiguration(.init(pointSize: iconSize, weight: .medium))
			iconView.contentTintColor = .secondaryLabelColor
			iconView.translatesAutoresizingMaskIntoConstraints = false
			innerContent.addSubview(iconView)
			let iconBox: CGFloat = height >= 32 ? 16 : 14
			constraints.append(contentsOf: [
				iconView.leadingAnchor.constraint(equalTo: innerContent.leadingAnchor, constant: height >= 32 ? 12 : 9),
				iconView.centerYAnchor.constraint(equalTo: innerContent.centerYAnchor),
				iconView.widthAnchor.constraint(equalToConstant: iconBox),
				iconView.heightAnchor.constraint(equalToConstant: iconBox),
				field.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 6),
			])
		} else {
			constraints.append(field.leadingAnchor.constraint(equalTo: innerContent.leadingAnchor, constant: 10))
		}

		NSLayoutConstraint.activate(constraints)

		let center = NotificationCenter.default
		observers.append(center.addObserver(forName: NSControl.textDidBeginEditingNotification, object: field, queue: .main) { [weak self] _ in
			Task { @MainActor [weak self] in self?.isFocused = true }
		})
		observers.append(center.addObserver(forName: NSControl.textDidEndEditingNotification, object: field, queue: .main) { [weak self] _ in
			Task { @MainActor [weak self] in self?.isFocused = false }
		})
		updateFocusRing(animated: false)
	}

	private func configureNativeFallback()
	{
		field.isBezeled = true
		if !(field is NSSearchField) {
			field.bezelStyle = .roundedBezel
		}
		addSubview(field)
		NSLayoutConstraint.activate([
			field.leadingAnchor.constraint(equalTo: leadingAnchor),
			field.trailingAnchor.constraint(equalTo: trailingAnchor),
			field.topAnchor.constraint(equalTo: topAnchor),
			field.bottomAnchor.constraint(equalTo: bottomAnchor),
		])
	}

	override func layout()
	{
		super.layout()
		if let focusRingView {
			focusRingView.layer?.cornerRadius = bounds.height / 2.0
		}
	}

	override func mouseDown(with event: NSEvent)
	{
		if usesLiquidGlass && field.isEnabled {
			window?.makeFirstResponder(field)
		}
		super.mouseDown(with: event)
	}

	override func viewDidChangeEffectiveAppearance()
	{
		super.viewDidChangeEffectiveAppearance()
		updateFocusRing(animated: false)
	}

	private func updateFocusRing(animated: Bool)
	{
		guard let ringLayer = focusRingView?.layer else { return }
		var borderColor = NSColor.clear.cgColor
		effectiveAppearance.performAsCurrentDrawingAppearance {
			borderColor = isFocused ? NSColor.controlAccentColor.withAlphaComponent(0.65).cgColor : NSColor.clear.cgColor
		}
		let shouldAnimate = animated
			&& window != nil
			&& !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
			&& ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
		if shouldAnimate {
			let anim = CABasicAnimation(keyPath: "borderColor")
			anim.fromValue = ringLayer.presentation()?.borderColor ?? ringLayer.borderColor
			anim.toValue = borderColor
			anim.duration = 0.14
			anim.timingFunction = CAMediaTimingFunction(name: .easeOut)
			ringLayer.add(anim, forKey: "focusBorder")
		}
		ringLayer.borderColor = borderColor
	}
}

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
private func makeInspectorEmptyState(title: String, detail: String) -> (stack: NSStackView, titleLabel: NSTextField, detailLabel: NSTextField)
{
	let titleLabel = NSTextField(wrappingLabelWithString: title)
	titleLabel.font = .systemFont(ofSize: 13, weight: .medium)
	titleLabel.textColor = .secondaryLabelColor
	titleLabel.alignment = .center

	let detailLabel = NSTextField(wrappingLabelWithString: detail)
	detailLabel.font = .systemFont(ofSize: 11)
	detailLabel.textColor = .tertiaryLabelColor
	detailLabel.alignment = .center

	let stack = NSStackView(views: [titleLabel, detailLabel])
	stack.orientation = .vertical
	stack.alignment = .centerX
	stack.spacing = 4
	stack.translatesAutoresizingMaskIntoConstraints = false
	return (stack, titleLabel, detailLabel)
}

@MainActor
final class WorkspaceToolbarController: NSObject, NSToolbarDelegate, NSSearchFieldDelegate
{
	private unowned let workspace: WorkspaceWindowController
	private weak var searchItem: NSToolbarItem?
	private weak var overflowItem: NSMenuToolbarItem?
	private weak var searchedDocument: Document?
	private var displayModeObservation: NSKeyValueObservation?
	let searchField = NSSearchField()
	let searchPopover = NSPopover()
	private let searchMatchLabel = NSTextField(labelWithString: "")
	private var panelSpaceWidth: NSLayoutConstraint?
	private weak var panelSpaceItem: NSToolbarItem?
	private var customizationObservation: NSKeyValueObservation?
	private var isNormalizingToolbar = false
	private var pendingToolbarNormalization = false
	private var collapsedToolbarItemIDs: Set<String> = []
	private var session: DocumentSession? { workspace.session }

	init(workspace: WorkspaceWindowController)
	{
		self.workspace = workspace
		super.init()
		searchField.placeholderString = "Find"
		searchField.setAccessibilityLabel("Find in Document")
		searchField.controlSize = .regular
		searchField.delegate = self
		searchField.target = self
		searchField.action = #selector(findNext(_:))
		searchField.sendsWholeSearchString = true
		searchField.sendsSearchStringImmediately = true

		searchMatchLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
		searchMatchLabel.textColor = .secondaryLabelColor
		searchMatchLabel.setContentHuggingPriority(.required, for: .horizontal)
		searchMatchLabel.isHidden = true

		let controller = NSViewController()
		controller.view = NSView(frame: NSRect(x: 0, y: 0, width: 380, height: 52))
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
		navigation.setContentHuggingPriority(.required, for: .horizontal)
		navigation.setContentCompressionResistancePriority(.required, for: .horizontal)

		let replaceButton = NSButton(title: "Replace…", target: self, action: #selector(openReplaceInSidebar(_:)))
		replaceButton.bezelStyle = .rounded
		replaceButton.controlSize = .small
		replaceButton.toolTip = "Open Find & Replace"
		replaceButton.setContentHuggingPriority(.required, for: .horizontal)
		replaceButton.setContentCompressionResistancePriority(.required, for: .horizontal)

		let searchContainer = LiquidGlassInputContainer(field: searchField, symbolName: "magnifyingglass", height: 28)
		let row = NSStackView(views: [searchContainer, searchMatchLabel, navigation, replaceButton])
		row.orientation = .horizontal
		row.distribution = .fill
		row.alignment = .centerY
		row.spacing = 6
		row.translatesAutoresizingMaskIntoConstraints = false
		controller.view.addSubview(row)
		NSLayoutConstraint.activate([
			row.leadingAnchor.constraint(equalTo: controller.view.leadingAnchor, constant: 12),
			row.trailingAnchor.constraint(equalTo: controller.view.trailingAnchor, constant: -12),
			row.centerYAnchor.constraint(equalTo: controller.view.centerYAnchor)
		])
		searchPopover.contentViewController = controller
		searchPopover.contentSize = NSSize(width: 380, height: 52)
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
		guard !isNormalizingToolbar, !pendingToolbarNormalization else { return }
		pendingToolbarNormalization = true
		DispatchQueue.main.async { [weak self] in
			guard let self else { return }
			self.pendingToolbarNormalization = false
			self.normalizeToolbarAlignmentSpacer()
			self.updateState()
			self.updatePanelAlignment()
		}
	}

	private func estimatedWidth(for identifier: NSToolbarItem.Identifier) -> CGFloat
	{
		switch identifier.rawValue {
		case "Editor.MarkdownMode": return 104
		case "Editor.Indentation": return 74
		case "Editor.Search", "Window.EditorOverflow": return 40
		default: return 40
		}
	}

	private func isCollapsibleEditorItem(_ item: NSToolbarItem) -> Bool
	{
		let raw = item.itemIdentifier.rawValue
		if raw == "Editor.MarkdownMode" {
			return session?.activeDocument?.editorController?.isMarkdownDocument == true
		}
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
			case "Editor.MarkdownMode": return 6
			case "Editor.Search": return 7
			default: return 3
			}
		}
	}

	private func rebuildOverflowMenu(for overflow: NSMenuToolbarItem, collapsedItems: [NSToolbarItem])
	{
		let menu = NSMenu(title: "More Editor Tools")
		menu.autoenablesItems = false
		let hasDocument = session?.activeDocument != nil
		let isMarkdown = session?.activeDocument?.editorController?.isMarkdownDocument == true
		let currentMode = session?.activeDocument?.editorController?.markdownPreviewMode ?? .editor
		for item in collapsedItems {
			let raw = item.itemIdentifier.rawValue
			if raw == "Editor.MarkdownMode" {
				guard isMarkdown else { continue }
				let modes: [(String, String, MarkdownPreviewMode, Selector)] = [
					("Markdown: Editor", "doc.plaintext", .editor, #selector(setMarkdownEditorModeFromMenu(_:))),
					("Markdown: Split View", "rectangle.split.2x1", .split, #selector(setMarkdownSplitModeFromMenu(_:))),
					("Markdown: Preview", "doc.richtext", .preview, #selector(setMarkdownPreviewModeFromMenu(_:)))
				]
				for (title, symbol, mode, sel) in modes {
					let m = NSMenuItem(title: title, action: sel, keyEquivalent: "")
					m.target = self
					m.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
					m.state = currentMode == mode ? .on : .off
					m.isEnabled = true
					menu.addItem(m)
				}
			} else if raw == "Editor.Indentation" {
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
		// The trailing toggle button, its bezel padding and the native inter-item spacing up to the window edge
		// occupy 64 points (48 without a preceding .space). Leave the same inset beside the trailing editor
		// control as above the editor's toolbar buttons so it tracks the card's right edge exactly.
		let trailingOffset: CGFloat = hasLeadingSpace ? 64 : 48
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
		let toolbar = ManagedToolbar(identifier: "Window.NativeEditorToolbar.EditorTrailingControls.v11")
		toolbar.delegate = self
		toolbar.allowsUserCustomization = true
		toolbar.autosavesConfiguration = true
		toolbar.displayMode = .iconOnly
		displayModeObservation = toolbar.observe(\.displayMode, options: [.new]) { [weak self] _, _ in
			Task { @MainActor [weak self] in
				self?.updateToolbarTooltips()
			}
		}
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
			self?.updateToolbarTooltips()
			self?.updatePanelAlignment()
		}
		return toolbar
	}

	func updateState()
	{
		if searchedDocument !== session?.activeDocument {
			collapseSearch()
			searchedDocument = session?.activeDocument
		}
		let editorController = session?.activeDocument?.editorController
		let hasDocument = session?.activeDocument != nil
		let isMarkdown = editorController?.isMarkdownDocument == true
		let markdownMode = editorController?.markdownPreviewMode ?? .editor
		var markdownVisibilityChanged = false
		for item in workspace.window?.toolbar?.items ?? [] where item.itemIdentifier.rawValue.hasPrefix("Editor.") {
			if item.itemIdentifier.rawValue == "Editor.MarkdownMode" {
				item.isEnabled = isMarkdown
				if let seg = item.view as? NSSegmentedControl {
					seg.isEnabled = isMarkdown
					seg.selectedSegment = markdownMode.rawValue
				}
				item.view?.alphaValue = isMarkdown ? 1.0 : 0.32
				if #available(macOS 15.0, *) {
					if !isMarkdown && !item.isHidden {
						item.isHidden = true
						markdownVisibilityChanged = true
					} else if isMarkdown && item.isHidden && !collapsedToolbarItemIDs.contains("Editor.MarkdownMode") {
						item.isHidden = false
						markdownVisibilityChanged = true
					}
				}
				continue
			}
			item.isEnabled = hasDocument
			if let group = item as? NSToolbarItemGroup {
				for subitem in group.subitems { subitem.isEnabled = hasDocument }
			}
			(item.view as? NSControl)?.isEnabled = hasDocument
			item.view?.alphaValue = hasDocument ? 1.0 : 0.32
		}
		updateToolbarTooltips()
		if let toolbar = workspace.window?.toolbar,
		   let overflow = resolveOverflowItem(in: toolbar),
		   !collapsedToolbarItemIDs.isEmpty {
			let collapsed = toolbar.items.filter { collapsedToolbarItemIDs.contains($0.itemIdentifier.rawValue) }
			rebuildOverflowMenu(for: overflow, collapsedItems: collapsed)
		}
		if markdownVisibilityChanged {
			updatePanelAlignment()
		}
	}

	private func updateToolbarTooltips()
	{
		guard let toolbar = workspace.window?.toolbar else { return }
		let isIconOnly = toolbar.displayMode == .iconOnly
		let leftCollapsed = workspace.splitViewController.splitViewItems.first?.isCollapsed == true
		let rightCollapsed = workspace.findSidebarItem?.isCollapsed ?? true
		let textView = session?.activeDocument?.editorController?.textView
		let invisiblesOn = textView?.showsInvisibleCharacters == true
		let lineNumbersOn = textView?.lineNumbersVisible == true
		let minimapOn = Preferences.instance.showsMinimap

		for item in toolbar.items {
			switch item.itemIdentifier.rawValue {
			case "Window.ToggleSidebar":
				let tip = leftCollapsed ? "Show Left Sidebar (⌃⌘S)" : "Hide Left Sidebar (⌃⌘S)"
				item.toolTip = isIconOnly ? tip : "Toggle Left Sidebar"
			case "Window.ToggleFindSidebar":
				let tip = rightCollapsed ? "Show Right Sidebar (⌥⌘I)" : "Hide Right Sidebar (⌥⌘I)"
				item.toolTip = isIconOnly ? tip : "Toggle Right Sidebar"
			case "Window.EditorOverflow":
				item.toolTip = "More Editor Tools"
			case "Editor.Search":
				let tip = "Find in Document (⌘F)"
				item.toolTip = tip
				(item.view as? NSControl)?.toolTip = tip
			case "Editor.Invisibles":
				item.toolTip = invisiblesOn ? "Hide Invisible Characters (⇧⌘I)" : "Show Invisible Characters (⇧⌘I)"
			case "Editor.GoToLine":
				item.toolTip = "Go to Line… (⌘L)"
			case "Editor.LineNumbers":
				item.toolTip = lineNumbersOn ? "Hide Line Numbers (⌥⌘L)" : "Show Line Numbers (⌥⌘L)"
			case "Editor.Minimap":
				item.toolTip = minimapOn ? "Hide Minimap (⌃⇧⌘M)" : "Show Minimap (⌃⇧⌘M)"
			case "Editor.MarkdownMode":
				item.toolTip = "Markdown View Mode (⌃⌘P)"
				if let seg = item.view as? NSSegmentedControl {
					seg.setToolTip("Editor Only", forSegment: 0)
					seg.setToolTip("Split View (⌃⌘P)", forSegment: 1)
					seg.setToolTip("Preview Only", forSegment: 2)
				}
			case "Editor.Indentation":
				item.toolTip = "Adjust Indentation"
				if let seg = item.view as? NSSegmentedControl {
					seg.setToolTip("Decrease Indentation (⌘[)", forSegment: 0)
					seg.setToolTip("Increase Indentation (⌘])", forSegment: 1)
				}
			default:
				if item.itemIdentifier == .print {
					item.toolTip = "Print… (⌥⌘P)"
				}
			}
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
			let hasDocument = session?.activeDocument != nil
			item.isEnabled = hasDocument
			if let group = item as? NSToolbarItemGroup {
				for subitem in group.subitems { subitem.isEnabled = hasDocument }
			}
			(item.view as? NSControl)?.isEnabled = hasDocument
			item.view?.alphaValue = hasDocument ? 1.0 : 0.32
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
		return [.init("Window.ToggleSidebar"), .flexibleSpace, .init("Editor.MarkdownMode"), .init("Editor.Indentation"), .space,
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
			item.toolTip = "Find in Document (⌘F)"
			let searchImage = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "Find in Document") ?? NSImage()
			if #available(macOS 14.0, *) {
				item.image = searchImage
				item.isBordered = true
			} else {
				let button = NSButton(image: searchImage, target: self, action: #selector(expandSearch(_:)))
				button.bezelStyle = .texturedRounded
				button.focusRingType = .none
				button.refusesFirstResponder = true
				button.setAccessibilityLabel("Find in Document")
				button.toolTip = item.toolTip
				item.view = button
			}
			item.target = self
			item.action = #selector(expandSearch(_:))
			item.autovalidates = false
			item.visibilityPriority = .standard
			let menuRep = NSMenuItem(title: "Find in Document", action: #selector(expandSearch(_:)), keyEquivalent: "")
			menuRep.target = self
			item.menuFormRepresentation = menuRep
			if flag {
				let hasDocument = session?.activeDocument != nil
				item.isEnabled = hasDocument
				(item.view as? NSControl)?.isEnabled = hasDocument
				searchItem = item
			}
			return item
		}
		if identifier.rawValue == "Editor.MarkdownMode" {
			let item = NSToolbarItem(itemIdentifier: identifier)
			item.label = "Markdown View"
			item.toolTip = "Switch Markdown View Mode (⌃⌘P)"
			let control = NSSegmentedControl()
			control.segmentCount = 3
			control.trackingMode = .selectOne
			control.focusRingType = .none
			control.refusesFirstResponder = true
			control.setImage(NSImage(systemSymbolName: "doc.plaintext", accessibilityDescription: "Editor"), forSegment: 0)
			control.setImage(NSImage(systemSymbolName: "rectangle.split.2x1", accessibilityDescription: "Split View"), forSegment: 1)
			control.setImage(NSImage(systemSymbolName: "doc.richtext", accessibilityDescription: "Preview"), forSegment: 2)
			control.setToolTip("Editor Only", forSegment: 0)
			control.setToolTip("Split View (Editor + Preview)", forSegment: 1)
			control.setToolTip("Preview Only", forSegment: 2)
			control.selectedSegment = session?.activeDocument?.editorController?.markdownPreviewMode.rawValue ?? 0
			control.target = self
			control.action = #selector(changeMarkdownMode(_:))
			item.view = control
			item.autovalidates = false
			item.visibilityPriority = .standard
			let menuRep = NSMenuItem(title: "Markdown View", action: nil, keyEquivalent: "")
			let submenu = NSMenu(title: "Markdown View")
			let m0 = NSMenuItem(title: "Editor", action: #selector(setMarkdownEditorModeFromMenu(_:)), keyEquivalent: "")
			m0.target = self
			let m1 = NSMenuItem(title: "Split View", action: #selector(setMarkdownSplitModeFromMenu(_:)), keyEquivalent: "")
			m1.target = self
			let m2 = NSMenuItem(title: "Preview", action: #selector(setMarkdownPreviewModeFromMenu(_:)), keyEquivalent: "")
			m2.target = self
			submenu.addItem(m0)
			submenu.addItem(m1)
			submenu.addItem(m2)
			menuRep.submenu = submenu
			item.menuFormRepresentation = menuRep
			if flag {
				let isMarkdown = session?.activeDocument?.editorController?.isMarkdownDocument == true
				item.isEnabled = isMarkdown
				control.isEnabled = isMarkdown
				if #available(macOS 15.0, *) {
					item.isHidden = !isMarkdown
				}
			}
			return item
		}
		if identifier.rawValue == "Editor.Indentation" {
			let item = NSToolbarItem(itemIdentifier: identifier)
			item.label = "Indentation"
			item.toolTip = "Adjust Indentation"
			let control = NSSegmentedControl()
			control.segmentCount = 2
			control.trackingMode = .momentary
			control.focusRingType = .none
			control.refusesFirstResponder = true
			control.setImage(NSImage(systemSymbolName: "decrease.indent", accessibilityDescription: "Decrease Indentation"), forSegment: 0)
			control.setImage(NSImage(systemSymbolName: "increase.indent", accessibilityDescription: "Increase Indentation"), forSegment: 1)
			control.setToolTip("Decrease Indentation (⌘[)", forSegment: 0)
			control.setToolTip("Increase Indentation (⌘])", forSegment: 1)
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
				let hasDocument = session?.activeDocument != nil
				item.isEnabled = hasDocument
				control.isEnabled = hasDocument
			}
			return item
		}
		let commands: [String: (symbol: String, label: String, toolTip: String, action: Selector)] = [
			"Window.ToggleSidebar": ("sidebar.left", "Toggle Left Sidebar", "Toggle Left Sidebar (⌃⌘S)", #selector(toggleSidebar(_:))),
			"Window.ToggleFindSidebar": ("sidebar.right", "Toggle Right Sidebar", "Toggle Right Sidebar (⌥⌘I)", #selector(toggleFindSidebar(_:))),
			"Editor.Invisibles": ("eye", "Show Invisible Characters", "Show Invisible Characters (⇧⌘I)", #selector(toggleInvisibles(_:))),
			"Editor.GoToLine": ("arrow.right.to.line", "Go to Line", "Go to Line… (⌘L)", #selector(goToLine(_:))),
			"Editor.LineNumbers": ("list.number", "Line Numbers", "Toggle Line Numbers (⌥⌘L)", #selector(toggleLineNumbers(_:))),
			"Editor.Minimap": ("chart.bar.doc.horizontal", "Minimap", "Toggle Minimap (⌃⇧⌘M)", #selector(toggleMinimap(_:)))
		]
		guard let command = commands[identifier.rawValue] else { return nil }
		let item = NSToolbarItem(itemIdentifier: identifier)
		item.label = command.label
		item.toolTip = command.toolTip
		item.image = NSImage(systemSymbolName: command.symbol, accessibilityDescription: command.label)
			?? NSImage(systemSymbolName: "sidebar.right", accessibilityDescription: command.label)
		item.target = self
		item.action = command.action
		item.isBordered = true
		item.autovalidates = false
		item.visibilityPriority = identifier.rawValue.hasPrefix("Window.") ? .high : .low
		if flag && identifier.rawValue.hasPrefix("Editor.") {
			item.isEnabled = session?.activeDocument != nil
		}
		return item
	}

	@IBAction private func toggleSidebar(_ sender: Any?)
	{
		workspace.toggleSidebar(sender)
		updateToolbarTooltips()
	}
	@IBAction private func toggleFindSidebar(_ sender: Any?)
	{
		workspace.toggleFindSidebar(sender)
		if workspace.findSidebarItem.isCollapsed && searchField.stringValue.isEmpty {
			session?.activeDocument?.editorController?.textView?.highlightedSearchRanges = []
		}
		updateToolbarTooltips()
	}
	@IBAction private func expandSearch(_ sender: Any?)
	{
		guard session?.activeDocument != nil else { return }
		if searchPopover.isShown { searchPopover.performClose(sender); return }
		searchPopover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
		if #available(macOS 14.0, *),
		   let item = (sender as? NSToolbarItem) ?? searchItem,
		   item.toolbar === workspace.window?.toolbar {
			searchPopover.show(relativeTo: item)
			searchField.window?.makeFirstResponder(searchField)
			return
		}
		guard let anchor = (sender as? NSView) ?? searchItem?.view, anchor.window != nil else { return }
		searchPopover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: anchor.isFlipped ? .maxY : .minY)
		searchField.window?.makeFirstResponder(searchField)
	}

	private func collapseSearch()
	{
		searchPopover.performClose(nil)
		searchField.stringValue = ""
		searchMatchLabel.stringValue = ""
		searchMatchLabel.isHidden = true
		searchedDocument?.editorController?.textView?.highlightedSearchRanges = []
		if workspace.findSidebarItem.isCollapsed {
			session?.activeDocument?.editorController?.textView?.highlightedSearchRanges = []
		}
	}

	@objc private func openReplaceInSidebar(_ sender: Any?)
	{
		let query = searchField.stringValue
		searchPopover.performClose(sender)
		workspace.showFindSidebar(replace: !query.isEmpty)
		if !query.isEmpty {
			workspace.findSidebarController.findField.stringValue = query
			workspace.findSidebarController.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: workspace.findSidebarController.findField))
		}
	}

	func controlTextDidChange(_ notification: Notification) { findMatch(advance: false) }
	@IBAction private func findNext(_ sender: Any?)
	{
		if searchField.stringValue.isEmpty {
			collapseSearch()
			workspace.window?.makeFirstResponder(session?.activeDocument?.editorController?.textView)
		} else { findMatch(advance: true) }
	}
	@IBAction private func navigateSearch(_ sender: NSSegmentedControl) { findMatch(advance: true, backwards: sender.selectedSegment == 0) }
	private func findMatch(advance: Bool, backwards: Bool = false)
	{
		guard let editor = session?.activeDocument?.editorController?.textView else { return }
		guard !searchField.stringValue.isEmpty else {
			searchMatchLabel.stringValue = ""
			searchMatchLabel.isHidden = true
			if workspace.findSidebarItem.isCollapsed { editor.highlightedSearchRanges = [] }
			return
		}
		let text = editor.string as NSString
		var allMatches: [NSRange] = []
		if text.length <= SyntaxHighlighter.maximumUTF16Length {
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
		guard match.location != NSNotFound else {
			searchMatchLabel.stringValue = "No Matches"
			searchMatchLabel.isHidden = false
			return
		}
		editor.setSelectedRange(match)
		editor.scrollRangeToVisible(match)
		if let index = allMatches.firstIndex(of: match) {
			searchMatchLabel.stringValue = "\(index + 1) of \(allMatches.count)"
			searchMatchLabel.isHidden = false
		} else {
			searchMatchLabel.isHidden = true
		}
	}
	func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool
	{
		guard commandSelector == #selector(NSResponder.cancelOperation(_:)) else { return false }
		collapseSearch()
		workspace.window?.makeFirstResponder(session?.activeDocument?.editorController?.textView)
		return true
	}
	@IBAction private func changeMarkdownMode(_ sender: Any?)
	{
		guard let control = sender as? NSSegmentedControl,
		      let mode = MarkdownPreviewMode(rawValue: control.selectedSegment) else { return }
		session?.activeDocument?.editorController?.setMarkdownPreviewMode(mode)
	}
	@objc private func setMarkdownEditorModeFromMenu(_ sender: Any?) { session?.activeDocument?.editorController?.setMarkdownPreviewMode(.editor) }
	@objc private func setMarkdownSplitModeFromMenu(_ sender: Any?) { session?.activeDocument?.editorController?.setMarkdownPreviewMode(.split) }
	@objc private func setMarkdownPreviewModeFromMenu(_ sender: Any?) { session?.activeDocument?.editorController?.setMarkdownPreviewMode(.preview) }
	@IBAction private func changeIndentation(_ sender: Any?)
	{
		if let group = sender as? NSToolbarItemGroup {
			if group.selectedIndex == 0 { session?.activeDocument?.decreaseIndentation(sender) }
			else if group.selectedIndex == 1 { session?.activeDocument?.increaseIndentation(sender) }
		} else if let control = sender as? NSSegmentedControl {
			if control.selectedSegment == 0 { session?.activeDocument?.decreaseIndentation(sender) }
			else if control.selectedSegment == 1 { session?.activeDocument?.increaseIndentation(sender) }
		}
	}
	@IBAction private func decreaseIndentationFromMenu(_ sender: Any?) { session?.activeDocument?.decreaseIndentation(sender) }
	@IBAction private func increaseIndentationFromMenu(_ sender: Any?) { session?.activeDocument?.increaseIndentation(sender) }
	@IBAction private func toggleInvisibles(_ sender: Any?)
	{
		session?.activeDocument?.editorController?.toggleShowInvisibles(sender)
		updateToolbarTooltips()
	}
	@IBAction private func goToLine(_ sender: Any?) { session?.activeDocument?.editorController?.jumpToALine(sender) }
	@IBAction private func toggleLineNumbers(_ sender: Any?)
	{
		session?.activeDocument?.editorController?.toggleLineNumbers(sender)
		updateToolbarTooltips()
	}
	@IBAction private func toggleMinimap(_ sender: Any?)
	{
		session?.activeDocument?.editorController?.toggleMinimap(sender)
		updateToolbarTooltips()
	}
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

struct FindMatchItem: Equatable
{
	let lineNumber: Int
	let preview: String
	let range: NSRange
}

@MainActor
final class FindReplaceSidebarController: NSViewController, NSSearchFieldDelegate, NSTableViewDataSource, NSTableViewDelegate
{
	enum FindScope: Int
	{
		case currentFile = 0
		case openFiles = 1
	}

	enum FindResultRow
	{
		case fileHeader(title: String, matchCount: Int, document: Document)
		case match(FindMatchItem, document: Document?)
	}

	var editorProvider: (() -> EditorView?)?
	var documentsProvider: (() -> [Document])?
	var activateDocumentHandler: ((Document) -> Void)?
	var closeHandler: (() -> Void)?
	var showsHeader: Bool = true
	let scopeControl = NSSegmentedControl()
	let findField = NSSearchField()
	let replaceField = NSTextField()
	let matchCase = NSButton()
	let wholeWord = NSButton()
	let regex = NSButton()
	let wrap: NSButton = {
		let button = NSButton()
		button.state = .on
		return button
	}()
	let selectionOnly = NSButton()
	let resultsTableView = NSTableView()
	private(set) var searchScope: FindScope = .currentFile
	private(set) var matchItems: [FindMatchItem] = []
	private(set) var resultRows: [FindResultRow] = []
	private let formStack = NSStackView()
	private lazy var findContainer = LiquidGlassInputContainer(field: findField, symbolName: "magnifyingglass", height: 28)
	private lazy var replaceContainer = LiquidGlassInputContainer(field: replaceField, symbolName: "arrow.2.squarepath", height: 28)
	private var replaceActionsRow = NSStackView()
	private let separator = NSBox()
	private let resultsScrollView = NSScrollView()
	private let navigationControl = NSSegmentedControl()
	private let status = NSTextField(wrappingLabelWithString: "Type to search")
	private let emptyState = makeInspectorEmptyState(title: "No Document Open", detail: "Open or create a file to search its text.")
	private var actionButtons: [NSButton] = []
	private weak var observedEditor: EditorView?
	private var scope: NSRange?
	private var textObservation: NSObjectProtocol?
	private var selectionObservation: NSObjectProtocol?
	private var scrollerStyleObserver: NSObjectProtocol?
	private var lineNumberColumnWidth: CGFloat = 26
	private var isReplacing = false
	private var lastMatch: NSRange?

	var search: DocumentSearch {
		DocumentSearch(query: findField.stringValue, matchCase: matchCase.state == .on,
					   wholeWord: wholeWord.state == .on, regularExpression: regex.state == .on)
	}

	override func loadView()
	{
		view = NSView()

		scopeControl.segmentCount = 2
		scopeControl.trackingMode = .selectOne
		scopeControl.controlSize = .small
		scopeControl.segmentDistribution = .fillEqually
		scopeControl.setLabel("Current File", forSegment: FindScope.currentFile.rawValue)
		scopeControl.setLabel("Open Files", forSegment: FindScope.openFiles.rawValue)
		scopeControl.selectedSegment = searchScope.rawValue
		scopeControl.target = self
		scopeControl.action = #selector(scopeChanged(_:))
		scopeControl.setAccessibilityLabel("Search Scope")
		scopeControl.translatesAutoresizingMaskIntoConstraints = false

		findField.placeholderString = "Find"
		findField.setAccessibilityLabel("Find")
		findField.delegate = self
		findField.target = self
		findField.action = #selector(findNext(_:))
		findField.sendsSearchStringImmediately = true
		findField.sendsWholeSearchString = true

		navigationControl.segmentCount = 2
		navigationControl.trackingMode = .momentary
		navigationControl.controlSize = .regular
		for (index, symbol) in ["chevron.up", "chevron.down"].enumerated() {
			let label = index == 0 ? "Previous Match" : "Next Match"
			navigationControl.setImage(NSImage(systemSymbolName: symbol, accessibilityDescription: label), forSegment: index)
			navigationControl.setToolTip(label, forSegment: index)
			navigationControl.setWidth(24, forSegment: index)
		}
		navigationControl.target = self
		navigationControl.action = #selector(navigateSegment(_:))
		navigationControl.setContentHuggingPriority(.required, for: .horizontal)
		navigationControl.setContentCompressionResistancePriority(.required, for: .horizontal)
		navigationControl.translatesAutoresizingMaskIntoConstraints = false

		let findRow = NSStackView(views: [findContainer, navigationControl])
		findRow.orientation = .horizontal
		findRow.distribution = .fill
		findRow.alignment = .centerY
		findRow.spacing = 6

		configureOptionButton(matchCase, title: "Aa", symbol: nil, toolTip: "Match Case")
		configureOptionButton(wholeWord, title: "W", symbol: "text.word.spacing", toolTip: "Whole Words")
		configureOptionButton(regex, title: ".*", symbol: nil, toolTip: "Regular Expression (supports $1 capture groups)")
		configureOptionButton(wrap, title: "Wrap", symbol: "repeat", toolTip: "Wrap Around")
		configureOptionButton(selectionOnly, title: "Sel", symbol: "selection.pin.in.out", toolTip: "Search in Selection")
		wrap.state = .on

		let optionsRow = NSStackView(views: [matchCase, wholeWord, regex, wrap, selectionOnly, NSView()])
		optionsRow.orientation = .horizontal
		optionsRow.alignment = .centerY
		optionsRow.spacing = 4

		replaceField.placeholderString = "Replace"
		replaceField.bezelStyle = .roundedBezel
		replaceField.setAccessibilityLabel("Replace with")
		replaceField.delegate = self
		replaceField.isAutomaticTextCompletionEnabled = false

		let replaceBtn = compactButton(title: "Replace", toolTip: "Replace Selected Match", action: #selector(replace(_:)))
		let replaceAllBtn = compactButton(title: "All", toolTip: "Replace All Matches", action: #selector(replaceAll(_:)))
		let replaceNextBtn = compactIconButton(symbol: "arrow.forward.to.line", toolTip: "Replace & Find", action: #selector(replaceAndFind(_:)))
		let selectAllBtn = compactIconButton(symbol: "checklist", toolTip: "Select All Matches", action: #selector(selectAllMatches(_:)))
		replaceActionsRow = NSStackView(views: [replaceBtn, replaceAllBtn, NSView(), replaceNextBtn, selectAllBtn])
		replaceActionsRow.orientation = .horizontal
		replaceActionsRow.alignment = .centerY
		replaceActionsRow.spacing = 6

		for item in [scopeControl, findRow, optionsRow, replaceContainer, replaceActionsRow] {
			formStack.addArrangedSubview(item)
		}
		formStack.orientation = .vertical
		formStack.alignment = .leading
		formStack.spacing = 8
		formStack.translatesAutoresizingMaskIntoConstraints = false

		separator.boxType = .separator
		separator.translatesAutoresizingMaskIntoConstraints = false

		status.font = .systemFont(ofSize: 11)
		status.textColor = .secondaryLabelColor
		status.setAccessibilityLabel("Search Results")
		status.translatesAutoresizingMaskIntoConstraints = false

		emptyState.stack.isHidden = true

		let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("findMatch"))
		resultsTableView.addTableColumn(column)
		resultsTableView.headerView = nil
		resultsTableView.style = .inset
		resultsTableView.rowHeight = 26
		resultsTableView.intercellSpacing = NSSize(width: 0, height: 0)
		resultsTableView.backgroundColor = .clear
		resultsTableView.dataSource = self
		resultsTableView.delegate = self
		resultsTableView.target = self
		resultsTableView.action = #selector(selectMatchRow(_:))
		resultsTableView.setAccessibilityLabel("Find Matches")
		resultsScrollView.documentView = resultsTableView
		resultsScrollView.drawsBackground = false
		resultsScrollView.contentView.drawsBackground = false
		resultsScrollView.hasVerticalScroller = true
		resultsScrollView.scrollerStyle = .overlay
		resultsScrollView.autohidesScrollers = true
		resultsScrollView.borderType = .noBorder
		resultsScrollView.isHidden = true
		resultsScrollView.translatesAutoresizingMaskIntoConstraints = false
		scrollerStyleObserver = NotificationCenter.default.addObserver(
			forName: NSScroller.preferredScrollerStyleDidChangeNotification,
			object: nil,
			queue: .main
		) { [weak resultsScrollView] _ in
			resultsScrollView?.scrollerStyle = .overlay
			resultsScrollView?.autohidesScrollers = true
		}

		view.addSubview(formStack)
		view.addSubview(separator)
		view.addSubview(status)
		view.addSubview(resultsScrollView)
		view.addSubview(emptyState.stack)

		NSLayoutConstraint.activate([
			formStack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
			formStack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
			formStack.topAnchor.constraint(equalTo: showsHeader ? view.safeAreaLayoutGuide.topAnchor : view.topAnchor, constant: 12),
			scopeControl.widthAnchor.constraint(equalTo: formStack.widthAnchor),
			findRow.widthAnchor.constraint(equalTo: formStack.widthAnchor),
			optionsRow.widthAnchor.constraint(equalTo: formStack.widthAnchor),
			replaceContainer.widthAnchor.constraint(equalTo: formStack.widthAnchor),
			replaceActionsRow.widthAnchor.constraint(equalTo: formStack.widthAnchor),
			separator.leadingAnchor.constraint(equalTo: view.leadingAnchor),
			separator.trailingAnchor.constraint(equalTo: view.trailingAnchor),
			separator.topAnchor.constraint(equalTo: formStack.bottomAnchor, constant: 10),
			separator.heightAnchor.constraint(equalToConstant: 1),
			status.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
			status.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
			status.topAnchor.constraint(equalTo: separator.bottomAnchor, constant: 8),
			resultsScrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
			resultsScrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
			resultsScrollView.topAnchor.constraint(equalTo: status.bottomAnchor, constant: 4),
			resultsScrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
			emptyState.stack.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 16),
			emptyState.stack.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -16),
			emptyState.stack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
			emptyState.stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
		])
		updateEditor()
	}

	override func viewDidLayout()
	{
		super.viewDidLayout()
		if resultsScrollView.scrollerStyle != .overlay { resultsScrollView.scrollerStyle = .overlay }
		if !resultsScrollView.autohidesScrollers { resultsScrollView.autohidesScrollers = true }
	}

	private func configureOptionButton(_ button: NSButton, title: String, symbol: String?, toolTip: String)
	{
		button.setButtonType(.pushOnPushOff)
		button.isBordered = false
		button.wantsLayer = true
		button.layer?.cornerRadius = 6
		button.layer?.cornerCurve = .continuous
		button.focusRingType = .none
		button.refusesFirstResponder = true
		(button.cell as? NSButtonCell)?.highlightsBy = .contentsCellMask
		button.font = .systemFont(ofSize: 11, weight: .semibold)
		if let symbol, let image = NSImage(systemSymbolName: symbol, accessibilityDescription: toolTip)?.withSymbolConfiguration(.init(pointSize: 11, weight: .medium)) {
			button.image = image
			button.imagePosition = .imageOnly
		} else {
			button.title = title
		}
		button.toolTip = toolTip
		button.setAccessibilityLabel(toolTip)
		button.target = self
		button.action = #selector(optionsChanged(_:))
		button.translatesAutoresizingMaskIntoConstraints = false
		NSLayoutConstraint.activate([
			button.heightAnchor.constraint(equalToConstant: 22),
			button.widthAnchor.constraint(greaterThanOrEqualToConstant: 26),
		])
		updateOptionButtonAppearance(button, animated: false)
	}

	private func updateOptionButtonAppearance(_ button: NSButton, animated: Bool = false)
	{
		let isActive = button.state == .on && button.isEnabled
		let targetBG: CGColor = {
			var resolved = NSColor.clear.cgColor
			view.effectiveAppearance.performAsCurrentDrawingAppearance {
				if isActive {
					resolved = NSColor.controlAccentColor.withAlphaComponent(0.18).cgColor
				} else {
					resolved = NSColor.labelColor.withAlphaComponent(0.05).cgColor
				}
			}
			return resolved
		}()
		let tint: NSColor = isActive ? .controlAccentColor : (button.isEnabled ? .secondaryLabelColor : .tertiaryLabelColor)
		button.contentTintColor = tint
		if button.image == nil {
			button.attributedTitle = NSAttributedString(string: button.title, attributes: [
				.font: NSFont.systemFont(ofSize: 11, weight: isActive ? .semibold : .medium),
				.foregroundColor: tint,
			])
		}
		let shouldAnimate = animated
			&& view.window != nil
			&& !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
			&& ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
		if shouldAnimate, let layer = button.layer {
			let anim = CABasicAnimation(keyPath: "backgroundColor")
			anim.fromValue = layer.presentation()?.backgroundColor ?? layer.backgroundColor
			anim.toValue = targetBG
			anim.duration = 0.14
			anim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
			layer.add(anim, forKey: "optionBG")
		}
		button.layer?.backgroundColor = targetBG
	}

	private func syncAllOptionButtons(animated: Bool = false)
	{
		for option in [matchCase, wholeWord, regex, wrap, selectionOnly] {
			updateOptionButtonAppearance(option, animated: animated)
		}
	}

	private func compactButton(title: String, toolTip: String, action: Selector) -> NSButton
	{
		let button = NSButton(title: title, target: self, action: action)
		button.bezelStyle = .rounded
		button.controlSize = .small
		button.focusRingType = .none
		button.refusesFirstResponder = true
		button.toolTip = toolTip
		button.setAccessibilityLabel(toolTip)
		actionButtons.append(button)
		return button
	}

	private func compactIconButton(symbol: String, toolTip: String, action: Selector) -> NSButton
	{
		let image = NSImage(systemSymbolName: symbol, accessibilityDescription: toolTip)?
			.withSymbolConfiguration(.init(pointSize: 11, weight: .medium)) ?? NSImage()
		let button = NSButton(image: image, target: self, action: action)
		button.bezelStyle = .rounded
		button.controlSize = .small
		button.focusRingType = .none
		button.refusesFirstResponder = true
		button.toolTip = toolTip
		button.setAccessibilityLabel(toolTip)
		actionButtons.append(button)
		return button
	}

	@objc private func navigateSegment(_ sender: NSSegmentedControl)
	{
		if sender.selectedSegment == 0 { findPrevious(sender) }
		else { findNext(sender) }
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
					Task { @MainActor [weak self] in
						guard let self = self, !self.isReplacing else { return }
						// A text edit invalidates the captured selection scope.
						self.scope = nil
						self.selectionOnly.state = .off
						self.lastMatch = nil
						self.refresh()
					}
				}
				selectionObservation = NotificationCenter.default.addObserver(forName: NSTextView.didChangeSelectionNotification, object: editor, queue: .main) { [weak self] _ in
					Task { @MainActor [weak self] in
						self?.refresh()
					}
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
		if let observer = scrollerStyleObserver { NotificationCenter.default.removeObserver(observer) }
	}

	private func results() throws -> (EditorView, String, [NSTextCheckingResult])?
	{
		guard let editor = editorProvider?() else { return nil }
		let snapshot = editor.string
		let length = snapshot.utf16.count
		let range = scope.map { NSIntersectionRange($0, NSRange(location: 0, length: length)) } ?? NSRange(location: 0, length: length)
		return (editor, snapshot, try search.matches(in: snapshot, range: range))
	}

	private func buildMatchItems(from matches: [NSTextCheckingResult], in snapshot: String) -> [FindMatchItem]
	{
		guard !matches.isEmpty else { return [] }
		let ns = snapshot as NSString
		let maxItems = 500
		var items: [FindMatchItem] = []
		items.reserveCapacity(min(matches.count, maxItems))
		var currentLine = 1
		var cursor = 0
		for match in matches.prefix(maxItems) {
			let loc = min(match.range.location, ns.length)
			if loc > cursor {
				let chunk = ns.substring(with: NSRange(location: cursor, length: loc - cursor))
				currentLine += chunk.unicodeScalars.reduce(0) { $0 + ($1 == "\n" ? 1 : 0) }
				cursor = loc
			}
			let lineRange = ns.lineRange(for: NSRange(location: loc, length: 0))
			let rawLine = ns.substring(with: lineRange).trimmingCharacters(in: .whitespacesAndNewlines)
			let preview = rawLine.count > 120 ? String(rawLine.prefix(120)) + "…" : rawLine
			items.append(FindMatchItem(lineNumber: currentLine, preview: preview, range: match.range))
		}
		return items
	}

	func setSearchScope(_ newScope: FindScope)
	{
		searchScope = newScope
		if isViewLoaded {
			scopeControl.selectedSegment = newScope.rawValue
			refresh()
		}
	}

	@objc private func scopeChanged(_ sender: NSSegmentedControl)
	{
		guard let next = FindScope(rawValue: sender.selectedSegment), next != searchScope else { return }
		searchScope = next
		let shouldAnimate = view.window != nil
			&& !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
			&& ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
		if shouldAnimate {
			NSAnimationContext.runAnimationGroup { context in
				context.duration = 0.18
				context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
				context.allowsImplicitAnimation = true
				self.refresh()
				self.view.layoutSubtreeIfNeeded()
			}
		} else {
			refresh()
		}
	}

	private func updateLineNumberColumnWidth()
	{
		let maxLine = matchItems.lazy.map(\.lineNumber).max() ?? 1
		let digits = max(2, String(maxLine).count)
		let sample = "L" + String(repeating: "8", count: digits)
		let font = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular)
		lineNumberColumnWidth = ceil(NSAttributedString(string: sample, attributes: [.font: font]).size().width) + 2
	}

	private func updateMatchList(_ items: [FindMatchItem], selectedRange: NSRange?)
	{
		matchItems = items
		resultRows = items.map { .match($0, document: nil) }
		updateLineNumberColumnWidth()
		resultsTableView.reloadData()
		let visible = !resultRows.isEmpty && !findField.stringValue.isEmpty
		resultsScrollView.isHidden = !visible
		if visible, let selectedRange, let row = items.firstIndex(where: { $0.range == selectedRange }) {
			resultsTableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
		} else {
			resultsTableView.deselectAll(nil)
		}
	}

	private func refreshOpenFiles()
	{
		let docs = documentsProvider?() ?? []
		guard !docs.isEmpty else {
			formStack.isHidden = true
			separator.isHidden = true
			status.isHidden = true
			emptyState.stack.isHidden = false
			navigationControl.isEnabled = false
			actionButtons.forEach { $0.isEnabled = false }
			matchItems = []
			resultRows = []
			resultsTableView.reloadData()
			resultsScrollView.isHidden = true
			return
		}
		formStack.isHidden = false
		separator.isHidden = false
		status.isHidden = false
		emptyState.stack.isHidden = true
		replaceContainer.isHidden = true
		replaceField.isHidden = true
		replaceActionsRow.isHidden = true
		wrap.isEnabled = false
		selectionOnly.isEnabled = false
		syncAllOptionButtons(animated: false)
		navigationControl.isEnabled = false
		actionButtons.forEach { $0.isEnabled = false }

		guard !findField.stringValue.isEmpty else {
			status.stringValue = "Search across \(docs.count) open \(docs.count == 1 ? "file" : "files")"
			matchItems = []
			resultRows = []
			resultsTableView.reloadData()
			resultsScrollView.isHidden = true
			return
		}

		do {
			let regex = try search.expression()
			var allMatchItems: [FindMatchItem] = []
			var rows: [FindResultRow] = []
			var matchingFileCount = 0
			let maxTotalMatches = 500

			for doc in docs {
				let snapshot = doc.currentText
				let fullRange = NSRange(location: 0, length: snapshot.utf16.count)
				let matches = regex.matches(in: snapshot, range: fullRange)
				guard !matches.isEmpty else { continue }
				matchingFileCount += 1
				let title = doc.fileURL?.lastPathComponent ?? doc.displayName ?? "Untitled"
				rows.append(.fileHeader(title: title, matchCount: matches.count, document: doc))
				let remaining = max(0, maxTotalMatches - allMatchItems.count)
				let docItems = buildMatchItems(from: Array(matches.prefix(remaining)), in: snapshot)
				allMatchItems.append(contentsOf: docItems)
				for item in docItems {
					rows.append(.match(item, document: doc))
				}
				if allMatchItems.count >= maxTotalMatches { break }
			}

			matchItems = allMatchItems
			resultRows = rows
			updateLineNumberColumnWidth()
			resultsTableView.reloadData()
			resultsScrollView.isHidden = rows.isEmpty
			if allMatchItems.isEmpty {
				status.stringValue = "No Matches"
			} else {
				let matchWord = allMatchItems.count == 1 ? "Match" : "Matches"
				let fileWord = matchingFileCount == 1 ? "File" : "Files"
				status.stringValue = "\(allMatchItems.count) \(matchWord) in \(matchingFileCount) \(fileWord)"
			}
		} catch {
			status.stringValue = "Invalid Regular Expression"
			matchItems = []
			resultRows = []
			resultsTableView.reloadData()
			resultsScrollView.isHidden = true
		}
	}

	private func refresh()
	{
		if searchScope == .openFiles {
			refreshOpenFiles()
			return
		}
		replaceContainer.isHidden = false
		replaceField.isHidden = false
		replaceActionsRow.isHidden = false
		do {
			guard let (editor, snapshot, matches) = try results() else {
				formStack.isHidden = true
				separator.isHidden = true
				status.isHidden = true
				emptyState.stack.isHidden = false
				navigationControl.isEnabled = false
				actionButtons.forEach { $0.isEnabled = false }
				updateMatchList([], selectedRange: nil)
				return
			}
			formStack.isHidden = false
			separator.isHidden = false
			status.isHidden = false
			emptyState.stack.isHidden = true
			wrap.isEnabled = true
			selectionOnly.isEnabled = true
			syncAllOptionButtons(animated: false)
			editor.highlightedSearchRanges = findField.stringValue.isEmpty ? [] : matches.map { $0.range }
			let hasMatches = !matches.isEmpty
			navigationControl.isEnabled = hasMatches
			for button in actionButtons {
				let isReplaceAction = button.action == #selector(replace(_:))
					|| button.action == #selector(replaceAndFind(_:))
					|| button.action == #selector(replaceAll(_:))
				button.isEnabled = hasMatches && (!isReplaceAction || editor.isEditable)
				if button.action == #selector(replace(_:)) {
					button.isEnabled = editor.isEditable && matches.contains { $0.range == editor.selectedRange() }
				}
			}
			if findField.stringValue.isEmpty {
				status.stringValue = "Type to search"
				updateMatchList([], selectedRange: nil)
			} else if let index = matches.firstIndex(where: { $0.range == editor.selectedRange() }) {
				status.stringValue = "\(index + 1) of \(matches.count)"
				updateMatchList(buildMatchItems(from: matches, in: snapshot), selectedRange: editor.selectedRange())
			} else {
				status.stringValue = matches.isEmpty ? "No Matches" : "\(matches.count) \(matches.count == 1 ? "Match" : "Matches")"
				updateMatchList(buildMatchItems(from: matches, in: snapshot), selectedRange: nil)
			}
		} catch {
			editorProvider?()?.highlightedSearchRanges = []
			status.stringValue = "Invalid Regular Expression"
			navigationControl.isEnabled = false
			actionButtons.forEach { $0.isEnabled = false }
			updateMatchList([], selectedRange: nil)
		}
	}

	func numberOfRows(in tableView: NSTableView) -> Int { resultRows.count }

	func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool
	{
		guard resultRows.indices.contains(row) else { return false }
		if case .fileHeader = resultRows[row] { return true }
		return false
	}

	func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView?
	{
		guard resultRows.indices.contains(row) else { return nil }
		switch resultRows[row] {
		case let .fileHeader(title, matchCount, _):
			let cell = NSTableCellView()
			let titleLabel = NSTextField(labelWithString: title)
			titleLabel.font = .systemFont(ofSize: 11, weight: .semibold)
			titleLabel.textColor = .secondaryLabelColor
			titleLabel.lineBreakMode = .byTruncatingMiddle
			titleLabel.translatesAutoresizingMaskIntoConstraints = false
			let countLabel = NSTextField(labelWithString: "\(matchCount)")
			countLabel.font = .monospacedDigitSystemFont(ofSize: 10, weight: .medium)
			countLabel.textColor = .tertiaryLabelColor
			countLabel.alignment = .right
			countLabel.setContentHuggingPriority(.required, for: .horizontal)
			countLabel.translatesAutoresizingMaskIntoConstraints = false
			cell.textField = titleLabel
			cell.addSubview(titleLabel)
			cell.addSubview(countLabel)
			NSLayoutConstraint.activate([
				titleLabel.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
				titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: countLabel.leadingAnchor, constant: -6),
				titleLabel.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
				countLabel.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -6),
				countLabel.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
			])
			return cell
		case let .match(item, doc):
			let cell = NSTableCellView()
			let lineLabel = NSTextField(labelWithString: "L\(item.lineNumber)")
			lineLabel.font = .monospacedDigitSystemFont(ofSize: 10, weight: .regular)
			lineLabel.textColor = .tertiaryLabelColor
			lineLabel.alignment = .right
			lineLabel.setContentHuggingPriority(.required, for: .horizontal)
			lineLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
			lineLabel.translatesAutoresizingMaskIntoConstraints = false
			let previewLabel = NSTextField(labelWithString: item.preview)
			previewLabel.font = .systemFont(ofSize: 12)
			previewLabel.usesSingleLineMode = true
			previewLabel.lineBreakMode = .byTruncatingTail
			previewLabel.textColor = .labelColor
			previewLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
			previewLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
			previewLabel.translatesAutoresizingMaskIntoConstraints = false
			cell.textField = previewLabel
			cell.addSubview(lineLabel)
			cell.addSubview(previewLabel)
			let leadingInset: CGFloat = doc != nil ? 12 : 4
			NSLayoutConstraint.activate([
				lineLabel.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: leadingInset),
				lineLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: lineNumberColumnWidth),
				lineLabel.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
				previewLabel.leadingAnchor.constraint(equalTo: lineLabel.trailingAnchor, constant: 6),
				previewLabel.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -6),
				previewLabel.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
			])
			return cell
		}
	}

	@objc func selectMatchRow(_ sender: Any?)
	{
		let row = resultsTableView.selectedRow
		guard resultRows.indices.contains(row) else { return }
		switch resultRows[row] {
		case let .fileHeader(_, _, document):
			activateDocumentHandler?(document)
		case let .match(item, document):
			if let document {
				activateDocumentHandler?(document)
			}
			guard let editor = document?.editorController?.textView ?? editorProvider?() else { return }
			let length = (editor.string as NSString).length
			guard NSMaxRange(item.range) <= length else { return }
			lastMatch = item.range
			editor.setSelectedRange(item.range)
			editor.scrollRangeToVisible(item.range)
			editor.showFindIndicator(for: item.range)
			if searchScope == .currentFile { refresh() }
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
		updateOptionButtonAppearance(sender, animated: true)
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
			guard let match = match else { status.stringValue = backwards ? "Beginning of Document" : "End of Document"; return }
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
			status.stringValue = "Replaced \(matches.count) \(matches.count == 1 ? "Match" : "Matches")"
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

struct OutlineItem: Equatable
{
	enum Kind: Equatable {
		case heading, type, function, key, marker
	}
	let title: String
	let kind: Kind
	let level: Int
	let lineNumber: Int
	let range: NSRange
}

enum DocumentOutlineScanner
{
	private static let markdownHeadingRegex = try! NSRegularExpression(pattern: #"^ {0,3}(#{1,6})\s+(.+?)\s*#*\s*$"#)
	private static let jsonKeyRegex = try! NSRegularExpression(pattern: #"^([ \t]*)"([^"]+)"\s*:"#)
	private static let sectionRegex = try! NSRegularExpression(pattern: #"^\s*\[([^\]]+)\]\s*$"#)
	private static let yamlKeyRegex = try! NSRegularExpression(pattern: #"^([A-Za-z0-9_.\-]+)\s*:"#)
	private static let typeRegex = try! NSRegularExpression(pattern: #"^\s*(?:(?:public|private|fileprivate|internal|open|final|abstract|export|default|declare|static|async|sealed|data|case|pub(?:\([^)]*\))?)\s+)*(?:class|struct|enum|protocol|interface|trait|extension|actor|object|namespace|module|type|@interface|@implementation)\s+([A-Za-z_][A-Za-z0-9_.]*)"#)
	private static let funcRegex = try! NSRegularExpression(pattern: #"^\s*(?:(?:public|private|fileprivate|internal|open|final|override|static|class|mutating|nonmutating|async|export|default|pub(?:\([^)]*\))?|local|suspend|inline)\s+)*(?:func|function|def|fn|sub)\s+([A-Za-z_][A-Za-z0-9_]*)"#)
	private static let markerRegex = try! NSRegularExpression(pattern: #"(?:MARK|TODO|FIXME)\s*:\s*(.+)$"#)

	static func scan(text: String, language: EditorLanguage) -> [OutlineItem]
	{
		guard !text.isEmpty, text.utf16.count <= SyntaxHighlighter.maximumUTF16Length else { return [] }
		let ns = text as NSString
		var items: [OutlineItem] = []
		var location = 0
		var lineNumber = 1
		var inCodeFence = false

		while location < ns.length {
			let lineRange = ns.lineRange(for: NSRange(location: location, length: 0))
			var contentLength = lineRange.length
			while contentLength > 0 {
				let ch = ns.character(at: lineRange.location + contentLength - 1)
				if ch == 10 || ch == 13 { contentLength -= 1 } else { break }
			}
			let contentRange = NSRange(location: lineRange.location, length: contentLength)
			let line = ns.substring(with: contentRange)
			let fullLineRange = NSRange(location: 0, length: (line as NSString).length)

			if language == .markdown {
				let trimmed = line.trimmingCharacters(in: .whitespaces)
				if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
					inCodeFence.toggle()
				} else if !inCodeFence, let match = markdownHeadingRegex.firstMatch(in: line, range: fullLineRange) {
					let hashes = (line as NSString).substring(with: match.range(at: 1))
					let title = (line as NSString).substring(with: match.range(at: 2)).trimmingCharacters(in: .whitespaces)
					if !title.isEmpty {
						items.append(OutlineItem(title: title, kind: .heading, level: min(3, max(0, hashes.count - 1)), lineNumber: lineNumber, range: contentRange))
					}
				}
			} else if language == .json {
				if let match = jsonKeyRegex.firstMatch(in: line, range: fullLineRange) {
					let indent = (line as NSString).substring(with: match.range(at: 1))
					let spaces = indent.reduce(0) { $0 + ($1 == "\t" ? 2 : 1) }
					if spaces <= 4 {
						let key = (line as NSString).substring(with: match.range(at: 2))
						items.append(OutlineItem(title: key, kind: .key, level: spaces <= 2 ? 0 : 1, lineNumber: lineNumber, range: contentRange))
					}
				}
			} else if language == .yaml || language == .toml || language == .ini {
				if let match = sectionRegex.firstMatch(in: line, range: fullLineRange) {
					let section = (line as NSString).substring(with: match.range(at: 1))
					items.append(OutlineItem(title: section, kind: .heading, level: 0, lineNumber: lineNumber, range: contentRange))
				} else if language == .yaml, let match = yamlKeyRegex.firstMatch(in: line, range: fullLineRange) {
					let key = (line as NSString).substring(with: match.range(at: 1))
					items.append(OutlineItem(title: key, kind: .key, level: 0, lineNumber: lineNumber, range: contentRange))
				}
			} else if language != .plainText {
				if let match = typeRegex.firstMatch(in: line, range: fullLineRange) {
					let name = (line as NSString).substring(with: match.range(at: 1))
					items.append(OutlineItem(title: name, kind: .type, level: 0, lineNumber: lineNumber, range: contentRange))
				} else if let match = funcRegex.firstMatch(in: line, range: fullLineRange) {
					let name = (line as NSString).substring(with: match.range(at: 1))
					let leadingWhitespace = line.prefix { $0 == " " || $0 == "\t" }.count
					items.append(OutlineItem(title: name + "()", kind: .function, level: leadingWhitespace > 0 ? 1 : 0, lineNumber: lineNumber, range: contentRange))
				}
			}

			if let markerMatch = markerRegex.firstMatch(in: line, range: fullLineRange) {
				let markerText = (line as NSString).substring(with: markerMatch.range(at: 0)).trimmingCharacters(in: .whitespaces)
				items.append(OutlineItem(title: markerText, kind: .marker, level: 0, lineNumber: lineNumber, range: contentRange))
			}

			location = NSMaxRange(lineRange)
			lineNumber += 1
		}
		return items
	}
}

@MainActor
final class OutlineSidebarController: NSViewController, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate
{
	var documentProvider: (() -> Document?)?
	var editorProvider: (() -> EditorView?)?
	let filterField = NSSearchField()
	let tableView = NSTableView()
	private(set) var allItems: [OutlineItem] = []
	private(set) var filteredItems: [OutlineItem] = []
	private lazy var filterContainer = LiquidGlassInputContainer(field: filterField, symbolName: "line.3.horizontal.decrease", height: 28)
	private let scrollView = NSScrollView()
	private let emptyState = makeInspectorEmptyState(title: "No Outline Items", detail: "Headings, symbols, and markers appear here.")
	private weak var observedEditor: EditorView?
	private var textObservation: NSObjectProtocol?
	private var refreshTask: Task<Void, Never>?

	override func loadView()
	{
		view = NSView()
		filterField.placeholderString = "Filter"
		filterField.controlSize = .regular
		filterField.setAccessibilityLabel("Filter Outline")
		filterField.sendsSearchStringImmediately = true
		filterField.delegate = self
		filterField.target = self
		filterField.action = #selector(filterChanged(_:))

		let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("outlineItem"))
		tableView.addTableColumn(column)
		tableView.headerView = nil
		tableView.style = .inset
		tableView.rowHeight = 26
		tableView.intercellSpacing = NSSize(width: 0, height: 0)
		tableView.backgroundColor = .clear
		tableView.dataSource = self
		tableView.delegate = self
		tableView.target = self
		tableView.action = #selector(jumpToSelectedItem(_:))
		tableView.setAccessibilityLabel("Document Outline")

		scrollView.documentView = tableView
		scrollView.drawsBackground = false
		scrollView.contentView.drawsBackground = false
		scrollView.hasVerticalScroller = true
		scrollView.autohidesScrollers = true
		scrollView.borderType = .noBorder
		scrollView.translatesAutoresizingMaskIntoConstraints = false

		view.addSubview(filterContainer)
		view.addSubview(scrollView)
		view.addSubview(emptyState.stack)

		NSLayoutConstraint.activate([
			filterContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
			filterContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
			filterContainer.topAnchor.constraint(equalTo: view.topAnchor, constant: 10),
			scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
			scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
			scrollView.topAnchor.constraint(equalTo: filterContainer.bottomAnchor, constant: 8),
			scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
			emptyState.stack.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 16),
			emptyState.stack.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -16),
			emptyState.stack.centerXAnchor.constraint(equalTo: scrollView.centerXAnchor),
			emptyState.stack.centerYAnchor.constraint(equalTo: scrollView.centerYAnchor),
		])
		updateEditor()
	}

	deinit
	{
		refreshTask?.cancel()
		if let observer = textObservation { NotificationCenter.default.removeObserver(observer) }
	}

	func updateEditor()
	{
		guard isViewLoaded else { return }
		let editor = editorProvider?()
		if observedEditor !== editor {
			if let observer = textObservation { NotificationCenter.default.removeObserver(observer) }
			observedEditor = editor
			if let editor {
				textObservation = NotificationCenter.default.addObserver(forName: NSText.didChangeNotification, object: editor, queue: .main) { [weak self] _ in
					Task { @MainActor [weak self] in
						self?.scheduleRefresh()
					}
				}
			}
		}
		refreshNow()
	}

	private func scheduleRefresh()
	{
		refreshTask?.cancel()
		refreshTask = Task { @MainActor [weak self] in
			try? await Task.sleep(nanoseconds: 180_000_000)
			guard !Task.isCancelled else { return }
			self?.refreshNow()
		}
	}

	func refreshNow()
	{
		guard isViewLoaded else { return }
		guard let editor = editorProvider?() else {
			allItems = []
			filteredItems = []
			tableView.reloadData()
			filterContainer.isHidden = true
			filterField.isHidden = true
			emptyState.titleLabel.stringValue = "No Document Open"
			emptyState.detailLabel.stringValue = "Open or create a file to view its outline."
			emptyState.stack.isHidden = false
			return
		}
		filterContainer.isHidden = false
		filterField.isHidden = false
		let language = editor.syntaxLanguage ?? EditorLanguage.detect(url: documentProvider?()?.fileURL ?? editor.documentURL)
		allItems = DocumentOutlineScanner.scan(text: editor.string, language: language)
		applyFilter()
	}

	private func applyFilter()
	{
		let query = filterField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
		filteredItems = query.isEmpty ? allItems : allItems.filter { $0.title.localizedStandardContains(query) }
		tableView.reloadData()
		if filteredItems.isEmpty {
			if allItems.isEmpty {
				emptyState.titleLabel.stringValue = "No Outline Items"
				emptyState.detailLabel.stringValue = "Headings, symbols, and markers appear here."
			} else {
				emptyState.titleLabel.stringValue = "No Matching Items"
				emptyState.detailLabel.stringValue = "Try a different filter."
			}
			emptyState.stack.isHidden = false
		} else {
			emptyState.stack.isHidden = true
		}
	}

	@objc func filterChanged(_ sender: Any?) { applyFilter() }
	func controlTextDidChange(_ notification: Notification) { applyFilter() }

	func numberOfRows(in tableView: NSTableView) -> Int { filteredItems.count }

	func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView?
	{
		guard filteredItems.indices.contains(row) else { return nil }
		let item = filteredItems[row]
		let cell = NSTableCellView()
		let iconName: String
		let iconTint: NSColor
		switch item.kind {
		case .heading: iconName = "number"; iconTint = .systemBlue
		case .type: iconName = "cube"; iconTint = .systemPurple
		case .function: iconName = "function"; iconTint = .systemTeal
		case .key: iconName = "key"; iconTint = .systemOrange
		case .marker: iconName = "bookmark"; iconTint = .systemYellow
		}
		let icon = NSImageView()
		icon.image = NSImage(systemSymbolName: iconName, accessibilityDescription: nil)?
			.withSymbolConfiguration(.init(pointSize: 11, weight: .medium))
		icon.contentTintColor = iconTint
		icon.translatesAutoresizingMaskIntoConstraints = false

		let title = NSTextField(labelWithString: item.title)
		title.font = .systemFont(ofSize: 12, weight: item.kind == .heading && item.level == 0 ? .medium : .regular)
		title.lineBreakMode = .byTruncatingTail
		title.translatesAutoresizingMaskIntoConstraints = false

		let lineLabel = NSTextField(labelWithString: "L\(item.lineNumber)")
		lineLabel.font = .monospacedDigitSystemFont(ofSize: 10, weight: .regular)
		lineLabel.textColor = .tertiaryLabelColor
		lineLabel.alignment = .right
		lineLabel.setContentHuggingPriority(.required, for: .horizontal)
		lineLabel.translatesAutoresizingMaskIntoConstraints = false

		cell.imageView = icon
		cell.textField = title
		cell.addSubview(icon)
		cell.addSubview(title)
		cell.addSubview(lineLabel)

		let indent = CGFloat(item.level) * 12 + 4
		NSLayoutConstraint.activate([
			icon.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: indent),
			icon.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
			icon.widthAnchor.constraint(equalToConstant: 14),
			icon.heightAnchor.constraint(equalToConstant: 14),
			title.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 6),
			title.trailingAnchor.constraint(lessThanOrEqualTo: lineLabel.leadingAnchor, constant: -6),
			title.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
			lineLabel.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -6),
			lineLabel.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
		])
		return cell
	}

	@objc func jumpToSelectedItem(_ sender: Any?)
	{
		let row = tableView.selectedRow
		guard filteredItems.indices.contains(row), let editor = editorProvider?() else { return }
		let item = filteredItems[row]
		let length = (editor.string as NSString).length
		guard NSMaxRange(item.range) <= length else { return }
		editor.setSelectedRange(item.range)
		editor.scrollRangeToVisible(item.range)
		editor.showFindIndicator(for: item.range)
		view.window?.makeFirstResponder(editor)
	}
}

@MainActor
final class DocumentInfoSidebarController: NSViewController
{
	var documentProvider: (() -> Document?)?
	var editorProvider: (() -> EditorView?)?

	let nameValue = NSTextField(labelWithString: "No Document")
	let pathValue = NSTextField(wrappingLabelWithString: "—")
	let sizeValue = NSTextField(labelWithString: "—")
	let modifiedValue = NSTextField(labelWithString: "—")
	let linesValue = NSTextField(labelWithString: "0")
	let wordsValue = NSTextField(labelWithString: "0")
	let charsValue = NSTextField(labelWithString: "0")
	let selectionValue = NSTextField(labelWithString: "—")
	let languageValue = NSTextField(labelWithString: "Plain Text")
	let encodingValue = NSTextField(labelWithString: "—")
	let languagePopup = NSPopUpButton()
	let encodingPopup = NSPopUpButton()
	let lineEndingPopup = NSPopUpButton()

	let revealButton = NSButton(title: "Show in Finder", target: nil, action: nil)
	let copyPathButton = NSButton(title: "Copy Path", target: nil, action: nil)
	let wrapCheckbox = NSButton(checkboxWithTitle: "Wrap Lines", target: nil, action: nil)
	let lineNumbersCheckbox = NSButton(checkboxWithTitle: "Line Numbers", target: nil, action: nil)
	let invisiblesCheckbox = NSButton(checkboxWithTitle: "Invisible Characters", target: nil, action: nil)
	let minimapCheckbox = NSButton(checkboxWithTitle: "Minimap", target: nil, action: nil)
	let spacesCheckbox = NSButton(checkboxWithTitle: "Use Spaces for Tabs", target: nil, action: nil)
	let tabWidthPopup = NSPopUpButton()

	private let scrollView = NSScrollView()
	private let emptyState = makeInspectorEmptyState(title: "No Document Open", detail: "Open or create a file to inspect its details.")
	private weak var observedEditor: EditorView?
	private var textObservation: NSObjectProtocol?
	private var selectionObservation: NSObjectProtocol?
	private var prefObservations: [NSKeyValueObservation] = []

	override func loadView()
	{
		view = NSView()
		nameValue.font = .systemFont(ofSize: 13, weight: .semibold)
		nameValue.lineBreakMode = .byTruncatingMiddle
		pathValue.font = .systemFont(ofSize: 11)
		pathValue.textColor = .secondaryLabelColor
		pathValue.isSelectable = true

		revealButton.bezelStyle = .rounded
		revealButton.controlSize = .small
		revealButton.target = self
		revealButton.action = #selector(revealInFinder(_:))
		copyPathButton.bezelStyle = .rounded
		copyPathButton.controlSize = .small
		copyPathButton.target = self
		copyPathButton.action = #selector(copyPath(_:))
		let pathActions = NSStackView(views: [revealButton, copyPathButton])
		pathActions.spacing = 6

		wrapCheckbox.target = self
		wrapCheckbox.action = #selector(toggleWrap(_:))
		lineNumbersCheckbox.target = self
		lineNumbersCheckbox.action = #selector(toggleLineNumbers(_:))
		invisiblesCheckbox.target = self
		invisiblesCheckbox.action = #selector(toggleInvisibles(_:))
		minimapCheckbox.target = self
		minimapCheckbox.action = #selector(toggleMinimap(_:))
		spacesCheckbox.target = self
		spacesCheckbox.action = #selector(toggleSpaces(_:))

		languagePopup.controlSize = .small
		languagePopup.addItem(withTitle: "Automatic")
		languagePopup.lastItem?.tag = -1
		for (index, language) in EditorLanguage.allCases.enumerated() {
			languagePopup.addItem(withTitle: language.rawValue)
			languagePopup.lastItem?.tag = index
		}
		languagePopup.target = self
		languagePopup.action = #selector(languageChanged(_:))
		languagePopup.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

		encodingPopup.controlSize = .small
		for encoding in EncodingTool.supportedEncodings {
			encodingPopup.addItem(withTitle: encoding.description)
			encodingPopup.lastItem?.representedObject = encoding
		}
		encodingPopup.target = self
		encodingPopup.action = #selector(encodingChanged(_:))
		encodingPopup.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

		lineEndingPopup.controlSize = .small
		for ending in LineEnding.allCases {
			lineEndingPopup.addItem(withTitle: ending.displayName)
			lineEndingPopup.lastItem?.representedObject = ending
		}
		lineEndingPopup.target = self
		lineEndingPopup.action = #selector(lineEndingChanged(_:))
		lineEndingPopup.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

		tabWidthPopup.controlSize = .small
		for size in [2, 4, 8] {
			tabWidthPopup.addItem(withTitle: "\(size) spaces")
			tabWidthPopup.lastItem?.tag = size
		}
		tabWidthPopup.target = self
		tabWidthPopup.action = #selector(tabWidthChanged(_:))

		let stack = FindReplaceStackView(views: [
			sectionHeader("DOCUMENT"),
			nameValue,
			pathValue,
			pathActions,
			infoRow("Size", sizeValue),
			infoRow("Modified", modifiedValue),
			divider(),
			sectionHeader("STATISTICS"),
			infoRow("Lines", linesValue),
			infoRow("Words", wordsValue),
			infoRow("Characters", charsValue),
			infoRow("Selection", selectionValue),
			divider(),
			sectionHeader("FORMAT"),
			infoRow("Language", languagePopup),
			infoRow("Encoding", encodingPopup),
			infoRow("Line Endings", lineEndingPopup),
			divider(),
			sectionHeader("EDITOR"),
			wrapCheckbox,
			lineNumbersCheckbox,
			invisiblesCheckbox,
			minimapCheckbox,
			spacesCheckbox,
			infoRow("Tab Width", tabWidthPopup),
		])
		stack.orientation = .vertical
		stack.alignment = .leading
		stack.spacing = 8
		stack.edgeInsets = NSEdgeInsets(top: 12, left: 16, bottom: 16, right: 16)
		stack.translatesAutoresizingMaskIntoConstraints = false

		scrollView.drawsBackground = false
		scrollView.contentView.drawsBackground = false
		scrollView.hasVerticalScroller = true
		scrollView.autohidesScrollers = true
		scrollView.borderType = .noBorder
		scrollView.documentView = stack
		scrollView.translatesAutoresizingMaskIntoConstraints = false
		view.addSubview(scrollView)

		emptyState.stack.isHidden = true
		view.addSubview(emptyState.stack)

		NSLayoutConstraint.activate([
			scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
			scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
			scrollView.topAnchor.constraint(equalTo: view.topAnchor),
			scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
			stack.leadingAnchor.constraint(equalTo: scrollView.contentView.leadingAnchor),
			stack.trailingAnchor.constraint(equalTo: scrollView.contentView.trailingAnchor),
			stack.topAnchor.constraint(equalTo: scrollView.contentView.topAnchor),
			stack.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor),
			emptyState.stack.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 16),
			emptyState.stack.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -16),
			emptyState.stack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
			emptyState.stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
		])
		for child in stack.arrangedSubviews {
			if child is NSBox || child === pathValue || child === nameValue || child is NSStackView {
				child.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32).isActive = true
			}
		}

		let prefs = Preferences.instance
		prefObservations = [
			prefs.observe(\.wrapsLines, options: [.new]) { [weak self] _, _ in Task { @MainActor in self?.syncPreferences() } },
			prefs.observe(\.autoshowLineNumbers, options: [.new]) { [weak self] _, _ in Task { @MainActor in self?.syncPreferences() } },
			prefs.observe(\.showsInvisibles, options: [.new]) { [weak self] _, _ in Task { @MainActor in self?.syncPreferences() } },
			prefs.observe(\.showsMinimap, options: [.new]) { [weak self] _, _ in Task { @MainActor in self?.syncPreferences() } },
			prefs.observe(\.useSpacesForTabs, options: [.new]) { [weak self] _, _ in Task { @MainActor in self?.syncPreferences() } },
			prefs.observe(\.tabSize, options: [.new]) { [weak self] _, _ in Task { @MainActor in self?.syncPreferences() } },
		]
		updateDocument()
	}

	deinit
	{
		if let observer = textObservation { NotificationCenter.default.removeObserver(observer) }
		if let observer = selectionObservation { NotificationCenter.default.removeObserver(observer) }
	}

	private func sectionHeader(_ text: String) -> NSTextField
	{
		let label = NSTextField(labelWithString: text)
		label.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
		label.textColor = .secondaryLabelColor
		return label
	}

	private func divider() -> NSBox
	{
		let box = NSBox()
		box.boxType = .separator
		return box
	}

	private func infoRow(_ title: String, _ valueView: NSView) -> NSStackView
	{
		let label = NSTextField(labelWithString: title)
		label.font = .systemFont(ofSize: 12)
		label.textColor = .secondaryLabelColor
		label.setContentHuggingPriority(.required, for: .horizontal)
		if let field = valueView as? NSTextField {
			field.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
			field.alignment = .right
			field.lineBreakMode = .byTruncatingMiddle
		}
		let row = NSStackView(views: [label, NSView(), valueView])
		row.orientation = .horizontal
		row.alignment = .centerY
		return row
	}

	func updateDocument()
	{
		guard isViewLoaded else { return }
		let editor = editorProvider?()
		if observedEditor !== editor {
			if let observer = textObservation { NotificationCenter.default.removeObserver(observer) }
			if let observer = selectionObservation { NotificationCenter.default.removeObserver(observer) }
			observedEditor = editor
			if let editor {
				textObservation = NotificationCenter.default.addObserver(forName: NSText.didChangeNotification, object: editor, queue: .main) { [weak self] _ in
					Task { @MainActor [weak self] in self?.refreshStats() }
				}
				selectionObservation = NotificationCenter.default.addObserver(forName: NSTextView.didChangeSelectionNotification, object: editor, queue: .main) { [weak self] _ in
					Task { @MainActor [weak self] in self?.refreshStats() }
				}
			}
		}

		let document = documentProvider?()
		let hasDocument = document != nil
		scrollView.isHidden = !hasDocument
		emptyState.stack.isHidden = hasDocument
		nameValue.stringValue = document?.displayName ?? "No Document"
		if let url = document?.fileURL {
			pathValue.stringValue = url.path
			revealButton.isEnabled = true
			copyPathButton.isEnabled = true
			if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path) {
				if let size = attrs[.size] as? NSNumber {
					sizeValue.stringValue = ByteCountFormatter.string(fromByteCount: size.int64Value, countStyle: .file)
				} else {
					sizeValue.stringValue = "—"
				}
				if let date = attrs[.modificationDate] as? Date {
					let formatter = DateFormatter()
					formatter.dateStyle = .medium
					formatter.timeStyle = .short
					modifiedValue.stringValue = formatter.string(from: date)
				} else {
					modifiedValue.stringValue = "—"
				}
			} else {
				sizeValue.stringValue = "—"
				modifiedValue.stringValue = "—"
			}
		} else {
			pathValue.stringValue = document == nil ? "Open or create a document." : "Unsaved Draft"
			revealButton.isEnabled = false
			copyPathButton.isEnabled = false
			sizeValue.stringValue = "—"
			modifiedValue.stringValue = "—"
		}
		let detected = EditorLanguage.detect(url: document?.fileURL ?? editor?.documentURL)
		let effective = editor?.syntaxLanguage ?? detected
		languageValue.stringValue = effective.rawValue
		languagePopup.item(at: 0)?.title = "Automatic (\(detected.rawValue))"
		if let manual = editor?.syntaxLanguage, let index = EditorLanguage.allCases.firstIndex(of: manual) {
			languagePopup.selectItem(withTag: index)
		} else {
			languagePopup.selectItem(withTag: -1)
		}
		languagePopup.isEnabled = editor != nil

		encodingValue.stringValue = document?.encoding.description ?? "—"
		if let enc = document?.encoding,
		   let item = encodingPopup.itemArray.first(where: { ($0.representedObject as? String.Encoding) == enc }) {
			encodingPopup.select(item)
		}
		encodingPopup.isEnabled = document != nil
		lineEndingPopup.isEnabled = editor?.isEditable == true
		refreshStats()
		syncPreferences()
	}

	func refreshStats()
	{
		guard isViewLoaded else { return }
		guard let editor = editorProvider?() else {
			linesValue.stringValue = "0"
			wordsValue.stringValue = "0"
			charsValue.stringValue = "0"
			selectionValue.stringValue = "—"
			return
		}
		let text = editor.string
		let metrics = text.metrics
		let fmt = HUDInfoBarController.formattedCount
		linesValue.stringValue = fmt(metrics.lines)
		wordsValue.stringValue = fmt(metrics.words)
		charsValue.stringValue = fmt(metrics.allCharacters)
		let selected = editor.selectedRange()
		if selected.length > 0 {
			let selectedString = (text as NSString).substring(with: selected)
			let selectedLines = selectedString.reduce(1) { $0 + ($1 == "\n" ? 1 : 0) }
			selectionValue.stringValue = selectedLines > 1 ? "\(fmt(selected.length)) chars (\(fmt(selectedLines)) lines)" : "\(fmt(selected.length)) chars"
		} else {
			selectionValue.stringValue = "None"
		}
		let (ending, isMixed) = LineEnding.detect(in: text)
		if let mixedIndex = lineEndingPopup.itemArray.firstIndex(where: { $0.tag == -99 }) {
			lineEndingPopup.removeItem(at: mixedIndex)
		}
		if isMixed {
			lineEndingPopup.insertItem(withTitle: "Mixed", at: 0)
			lineEndingPopup.item(at: 0)?.tag = -99
			lineEndingPopup.item(at: 0)?.isEnabled = false
			lineEndingPopup.selectItem(at: 0)
		} else if let item = lineEndingPopup.itemArray.first(where: { ($0.representedObject as? LineEnding) == ending }) {
			lineEndingPopup.select(item)
		}
	}

	private func syncPreferences()
	{
		let prefs = Preferences.instance
		wrapCheckbox.state = prefs.wrapsLines ? .on : .off
		lineNumbersCheckbox.state = (editorProvider?()?.lineNumbersVisible ?? prefs.autoshowLineNumbers) ? .on : .off
		invisiblesCheckbox.state = prefs.showsInvisibles ? .on : .off
		minimapCheckbox.state = prefs.showsMinimap ? .on : .off
		spacesCheckbox.state = prefs.useSpacesForTabs ? .on : .off
		let tabSize = Int(prefs.tabSize)
		if !tabWidthPopup.selectItem(withTag: tabSize) {
			tabWidthPopup.selectItem(withTag: 4)
		}
	}

	@objc private func languageChanged(_ sender: NSPopUpButton)
	{
		guard let editor = editorProvider?() else { return }
		let tag = sender.selectedTag()
		editor.syntaxLanguage = EditorLanguage.allCases.indices.contains(tag) ? EditorLanguage.allCases[tag] : nil
		updateDocument()
		(parent as? RightInspectorController)?.outlineController.refreshNow()
	}

	@objc private func encodingChanged(_ sender: NSPopUpButton)
	{
		guard let document = documentProvider?(),
		      let encoding = sender.selectedItem?.representedObject as? String.Encoding else { return }
		document.setEncoding(encoding)
		updateDocument()
	}

	@objc private func lineEndingChanged(_ sender: NSPopUpButton)
	{
		guard let document = documentProvider?(),
		      let target = sender.selectedItem?.representedObject as? LineEnding else { return }
		document.convertLineEndings(to: target)
		refreshStats()
	}

	@objc private func revealInFinder(_ sender: Any?)
	{
		guard let url = documentProvider?()?.fileURL else { return }
		NSWorkspace.shared.activateFileViewerSelecting([url])
	}

	@objc private func copyPath(_ sender: Any?)
	{
		guard let path = documentProvider?()?.fileURL?.path else { return }
		NSPasteboard.general.clearContents()
		NSPasteboard.general.setString(path, forType: .string)
	}

	@objc private func toggleWrap(_ sender: NSButton) { Preferences.instance.wrapsLines = sender.state == .on }
	@objc private func toggleLineNumbers(_ sender: NSButton)
	{
		if let controller = documentProvider?()?.editorController {
			controller.toggleLineNumbers(sender)
		} else {
			Preferences.instance.autoshowLineNumbers = sender.state == .on
		}
	}
	@objc private func toggleInvisibles(_ sender: NSButton) { Preferences.instance.showsInvisibles = sender.state == .on }
	@objc private func toggleMinimap(_ sender: NSButton) { Preferences.instance.showsMinimap = sender.state == .on }
	@objc private func toggleSpaces(_ sender: NSButton) { Preferences.instance.useSpacesForTabs = sender.state == .on }
	@objc private func tabWidthChanged(_ sender: NSPopUpButton)
	{
		let tag = sender.selectedTag()
		if tag > 0 { Preferences.instance.tabSize = UInt(tag) }
	}
}

@MainActor
final class RightInspectorController: NSViewController
{
	enum Tab: Int, CaseIterable
	{
		case info = 0
		case outline = 1
		case find = 2
	}

	let findController = FindReplaceSidebarController()
	let outlineController = OutlineSidebarController()
	let infoController = DocumentInfoSidebarController()
	let tabControl = NSSegmentedControl()
	private(set) var selectedTab: Tab = .info
	var documentProvider: (() -> Document?)? {
		didSet {
			outlineController.documentProvider = documentProvider
			infoController.documentProvider = documentProvider
		}
	}
	var editorProvider: (() -> EditorView?)? {
		didSet {
			findController.editorProvider = editorProvider
			outlineController.editorProvider = editorProvider
			infoController.editorProvider = editorProvider
		}
	}
	var documentsProvider: (() -> [Document])? {
		didSet {
			findController.documentsProvider = documentsProvider
		}
	}
	var activateDocumentHandler: ((Document) -> Void)? {
		didSet {
			findController.activateDocumentHandler = activateDocumentHandler
		}
	}
	var closeHandler: (() -> Void)? {
		didSet {
			findController.closeHandler = closeHandler
		}
	}

	private let headerBar = NSView()
	private let separator = NSBox()
	private let contentContainer = NSView()
	private var activeChild: NSViewController?

	override func loadView()
	{
		view = NSView()
		findController.showsHeader = false

		headerBar.translatesAutoresizingMaskIntoConstraints = false
		tabControl.segmentCount = Tab.allCases.count
		tabControl.trackingMode = .selectOne
		tabControl.segmentStyle = .automatic
		let icons: [(Tab, String, String)] = [
			(.info, "info.circle", "Document Info"),
			(.outline, "list.bullet.indent", "Document Outline"),
			(.find, "magnifyingglass", "Find and Replace"),
		]
		for (tab, symbol, label) in icons {
			tabControl.setImage(NSImage(systemSymbolName: symbol, accessibilityDescription: label), forSegment: tab.rawValue)
			tabControl.setToolTip(label, forSegment: tab.rawValue)
			tabControl.setWidth(36, forSegment: tab.rawValue)
		}
		tabControl.selectedSegment = selectedTab.rawValue
		tabControl.target = self
		tabControl.action = #selector(tabChanged(_:))
		tabControl.translatesAutoresizingMaskIntoConstraints = false

		headerBar.addSubview(tabControl)

		separator.boxType = .separator
		separator.translatesAutoresizingMaskIntoConstraints = false

		contentContainer.translatesAutoresizingMaskIntoConstraints = false

		view.addSubview(headerBar)
		view.addSubview(separator)
		view.addSubview(contentContainer)

		NSLayoutConstraint.activate([
			headerBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
			headerBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
			headerBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
			headerBar.heightAnchor.constraint(equalToConstant: 36),
			tabControl.centerXAnchor.constraint(equalTo: headerBar.centerXAnchor),
			tabControl.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),
			separator.leadingAnchor.constraint(equalTo: view.leadingAnchor),
			separator.trailingAnchor.constraint(equalTo: view.trailingAnchor),
			separator.topAnchor.constraint(equalTo: headerBar.bottomAnchor),
			separator.heightAnchor.constraint(equalToConstant: 1),
			contentContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
			contentContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
			contentContainer.topAnchor.constraint(equalTo: separator.bottomAnchor),
			contentContainer.bottomAnchor.constraint(equalTo: view.bottomAnchor),
		])

		showChild(for: selectedTab)
	}

	func selectTab(_ tab: Tab)
	{
		_ = view
		selectedTab = tab
		tabControl.selectedSegment = tab.rawValue
		showChild(for: tab)
		updateContext()
	}

	func updateContext()
	{
		findController.updateEditor()
		outlineController.updateEditor()
		infoController.updateDocument()
	}

	private func showChild(for tab: Tab)
	{
		let next: NSViewController
		switch tab {
		case .info: next = infoController
		case .outline: next = outlineController
		case .find: next = findController
		}
		guard activeChild !== next else { return }
		let previous = activeChild
		let shouldAnimate = previous != nil
			&& view.window != nil
			&& !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
			&& ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil

		if !shouldAnimate {
			previous?.view.removeFromSuperview()
			previous?.removeFromParent()
		}

		activeChild = next
		addChild(next)
		let childView = next.view
		childView.translatesAutoresizingMaskIntoConstraints = false
		contentContainer.addSubview(childView)
		NSLayoutConstraint.activate([
			childView.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
			childView.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
			childView.topAnchor.constraint(equalTo: contentContainer.topAnchor),
			childView.bottomAnchor.constraint(equalTo: contentContainer.bottomAnchor),
		])

		if shouldAnimate, let previous {
			childView.alphaValue = 0
			contentContainer.layoutSubtreeIfNeeded()
			NSAnimationContext.runAnimationGroup({ context in
				context.duration = 0.14
				context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
				childView.animator().alphaValue = 1
				previous.view.animator().alphaValue = 0
			}, completionHandler: { [weak self, weak previous] in
				Task { @MainActor [weak self, weak previous] in
					guard let self, let previous, self.activeChild !== previous else { return }
					previous.view.alphaValue = 1
					previous.view.removeFromSuperview()
					previous.removeFromParent()
				}
			})
		} else {
			childView.alphaValue = 1
		}
	}

	@objc private func tabChanged(_ sender: NSSegmentedControl)
	{
		guard let tab = Tab(rawValue: sender.selectedSegment) else { return }
		selectTab(tab)
	}
}
