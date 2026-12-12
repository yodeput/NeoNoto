import AppKit

final class EditorPanelController: NSViewController
{
	let cardView = BackgroundView()
	let headerView = NSView()
	let tabBarView = NSView()
	private(set) var topBarBackgroundView: NSView?
	let titleField = NSTextField(labelWithString: "NeoNoto")
	let editedField = NSTextField(labelWithString: "")
	var documentProvider: () -> Document? = { nil }
	var tabDocumentsProvider: () -> [Document] = { [] }
	var activateDocument: (Document) -> Void = { _ in }
	var closeDocument: (Document) -> Void = { _ in }
	var newDocumentHandler: (() -> Void)?
	var fileIconIsLight: Bool? {
		didSet {
			guard fileIconIsLight != oldValue else { return }
			for tab in tabItemViews { tab.fileIconIsLight = fileIconIsLight }
		}
	}
	private(set) var isTabBarModeActive: Bool = false
	private(set) var tabItemViews: [EditorTabItemView] = []
	var isTabBarVisible: Bool { isTabBarModeActive && !tabItemViews.isEmpty }
	var layoutDidChange: (() -> Void)?

	private static let tabBarHeight: CGFloat = 32
	let tabScrollView = EditorTabBarScrollView()
	let leadingScrollIndicator = NSButton()
	let trailingScrollIndicator = NSButton()
	let scrollIndicatorThumb = NSView()
	private let tabStackView = NSStackView()
	private let tabSeparator = NSBox()
	private let newTabButton = NSButton()
	private var tabBarHeightConstraint: NSLayoutConstraint?
	private var scrollThumbLeadingConstraint: NSLayoutConstraint?
	private var scrollThumbWidthConstraint: NSLayoutConstraint?
	private var stateObservers: [NSObjectProtocol] = []
	private var presentedController: NSViewController?
	private var headerTopConstraint: NSLayoutConstraint?
	private var titleLeadingConstraint: NSLayoutConstraint?
	private var topBarTintView: NSView?

	override func loadView()
	{
		view = NSView()
		cardView.wantsLayer = true
		cardView.matchesContainerCornerRadius = true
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
		cardView.addSubview(content, positioned: .below, relativeTo: topBarBackgroundView)
		let topAnchor = controller is EditorViewController
			? cardView.topAnchor
			: (topBarBackgroundView?.bottomAnchor ?? headerView.bottomAnchor)
		NSLayoutConstraint.activate([
			content.leadingAnchor.constraint(equalTo: cardView.leadingAnchor),
			content.trailingAnchor.constraint(equalTo: cardView.trailingAnchor),
			content.topAnchor.constraint(equalTo: topAnchor),
			content.bottomAnchor.constraint(equalTo: cardView.bottomAnchor)
		])
		refreshHeader()
	}

	deinit { stateObservers.forEach(NotificationCenter.default.removeObserver) }

	func applyThemeTint(_ theme: EditorTheme)
	{
		let isDark = theme.editorBackground.isDarkColor
		if #available(macOS 26.0, *), let glass = topBarBackgroundView as? NSGlassEffectView {
			glass.tintColor = theme.translucentWindowTint(intensity: isDark ? 0.26 : 0.30)
		}
		if let tintView = topBarTintView {
			tintView.layer?.backgroundColor = theme.translucentWindowTint(intensity: isDark ? 0.20 : 0.24).cgColor
		}
	}

	private func configureHeader()
	{
		let surface: NSView
		let surfaceContent: NSView
		if #available(macOS 26.0, *) {
			let glass = NSGlassEffectView()
			glass.style = .regular
			glass.cornerRadius = 0
			let content = NSView()
			glass.contentView = content
			surface = glass
			surfaceContent = content
		} else {
			let material = NSVisualEffectView()
			material.material = .headerView
			material.blendingMode = .withinWindow
			material.state = .followsWindowActiveState
			let tintOverlay = NSView()
			tintOverlay.wantsLayer = true
			tintOverlay.translatesAutoresizingMaskIntoConstraints = false
			material.addSubview(tintOverlay)
			NSLayoutConstraint.activate([
				tintOverlay.leadingAnchor.constraint(equalTo: material.leadingAnchor),
				tintOverlay.trailingAnchor.constraint(equalTo: material.trailingAnchor),
				tintOverlay.topAnchor.constraint(equalTo: material.topAnchor),
				tintOverlay.bottomAnchor.constraint(equalTo: material.bottomAnchor)
			])
			topBarTintView = tintOverlay
			surface = material
			surfaceContent = material
		}
		topBarBackgroundView = surface
		applyThemeTint(Preferences.instance.editorTheme)
		surface.translatesAutoresizingMaskIntoConstraints = false
		cardView.addSubview(surface)
		if surfaceContent !== surface {
			surfaceContent.translatesAutoresizingMaskIntoConstraints = false
			NSLayoutConstraint.activate([
				surfaceContent.leadingAnchor.constraint(equalTo: surface.leadingAnchor),
				surfaceContent.trailingAnchor.constraint(equalTo: surface.trailingAnchor),
				surfaceContent.topAnchor.constraint(equalTo: surface.topAnchor),
				surfaceContent.bottomAnchor.constraint(equalTo: surface.bottomAnchor)
			])
		}
		headerView.translatesAutoresizingMaskIntoConstraints = false
		surfaceContent.addSubview(headerView)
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

		configureTabBar(in: surfaceContent)

		let headerTop = headerView.topAnchor.constraint(equalTo: surfaceContent.topAnchor)
		let titleLeading = titleStack.leadingAnchor.constraint(equalTo: headerView.leadingAnchor, constant: 16)
		let tabHeight = tabBarView.heightAnchor.constraint(equalToConstant: 0)
		headerTopConstraint = headerTop
		titleLeadingConstraint = titleLeading
		tabBarHeightConstraint = tabHeight
		NSLayoutConstraint.activate([
			surface.leadingAnchor.constraint(equalTo: cardView.leadingAnchor),
			surface.trailingAnchor.constraint(equalTo: cardView.trailingAnchor),
			surface.topAnchor.constraint(equalTo: cardView.topAnchor),
			headerView.leadingAnchor.constraint(equalTo: surfaceContent.leadingAnchor),
			headerView.trailingAnchor.constraint(equalTo: surfaceContent.trailingAnchor),
			headerTop,
			headerView.heightAnchor.constraint(equalToConstant: 48),
			tabBarView.leadingAnchor.constraint(equalTo: surfaceContent.leadingAnchor),
			tabBarView.trailingAnchor.constraint(equalTo: surfaceContent.trailingAnchor),
			tabBarView.topAnchor.constraint(equalTo: headerView.bottomAnchor),
			tabBarView.bottomAnchor.constraint(equalTo: surfaceContent.bottomAnchor),
			tabHeight,
			titleLeading,
			titleStack.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),
			titleStack.trailingAnchor.constraint(lessThanOrEqualTo: headerView.trailingAnchor, constant: -16),
			titleStack.widthAnchor.constraint(lessThanOrEqualTo: headerView.widthAnchor, multiplier: 0.45),
		])
		for name in [DocumentSession.stateDidChange, FilesSidebarController.historyDidChange] {
			stateObservers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
				self?.refreshHeader()
			})
		}
	}

	private func configureTabBar(in surfaceContent: NSView)
	{
		tabBarView.translatesAutoresizingMaskIntoConstraints = false
		tabBarView.isHidden = true
		surfaceContent.addSubview(tabBarView)

		tabSeparator.boxType = .custom
		tabSeparator.borderWidth = 0
		tabSeparator.fillColor = NSColor.separatorColor.withAlphaComponent(0.35)
		tabSeparator.translatesAutoresizingMaskIntoConstraints = false
		tabBarView.addSubview(tabSeparator)

		tabStackView.orientation = .horizontal
		tabStackView.alignment = .centerY
		tabStackView.spacing = 4
		tabStackView.edgeInsets = NSEdgeInsets(top: 3, left: 8, bottom: 3, right: 6)
		tabStackView.translatesAutoresizingMaskIntoConstraints = false

		let documentContainer = FlippedTabContainerView()
		documentContainer.translatesAutoresizingMaskIntoConstraints = false
		documentContainer.addSubview(tabStackView)
		NSLayoutConstraint.activate([
			tabStackView.leadingAnchor.constraint(equalTo: documentContainer.leadingAnchor),
			tabStackView.trailingAnchor.constraint(equalTo: documentContainer.trailingAnchor),
			tabStackView.topAnchor.constraint(equalTo: documentContainer.topAnchor),
			tabStackView.bottomAnchor.constraint(equalTo: documentContainer.bottomAnchor),
		])

		tabScrollView.documentView = documentContainer
		tabScrollView.drawsBackground = false
		tabScrollView.contentView.drawsBackground = false
		tabScrollView.contentView.postsBoundsChangedNotifications = true
		tabScrollView.borderType = .noBorder
		tabScrollView.hasHorizontalScroller = false
		tabScrollView.hasVerticalScroller = false
		tabScrollView.translatesAutoresizingMaskIntoConstraints = false
		tabBarView.addSubview(tabScrollView)

		configureScrollIndicatorButton(leadingScrollIndicator, symbol: "chevron.left", label: "Scroll Tabs Left", action: #selector(scrollTabsLeft(_:)))
		configureScrollIndicatorButton(trailingScrollIndicator, symbol: "chevron.right", label: "Scroll Tabs Right", action: #selector(scrollTabsRight(_:)))
		tabBarView.addSubview(leadingScrollIndicator)
		tabBarView.addSubview(trailingScrollIndicator)

		scrollIndicatorThumb.wantsLayer = true
		scrollIndicatorThumb.layer?.cornerRadius = 1
		scrollIndicatorThumb.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.28).cgColor
		scrollIndicatorThumb.isHidden = true
		scrollIndicatorThumb.translatesAutoresizingMaskIntoConstraints = false
		tabBarView.addSubview(scrollIndicatorThumb)

		newTabButton.image = NSImage(systemSymbolName: "plus", accessibilityDescription: "New Document")?
			.withSymbolConfiguration(.init(pointSize: 11, weight: .medium))
		newTabButton.imagePosition = .imageOnly
		newTabButton.bezelStyle = .inline
		newTabButton.isBordered = false
		newTabButton.contentTintColor = .secondaryLabelColor
		newTabButton.toolTip = "New Document (⌘N)"
		newTabButton.setAccessibilityLabel("New Document")
		newTabButton.target = self
		newTabButton.action = #selector(createNewTabDocument(_:))
		newTabButton.translatesAutoresizingMaskIntoConstraints = false
		tabBarView.addSubview(newTabButton)

		let thumbLeading = scrollIndicatorThumb.leadingAnchor.constraint(equalTo: tabScrollView.leadingAnchor)
		let thumbWidth = scrollIndicatorThumb.widthAnchor.constraint(equalToConstant: 0)
		scrollThumbLeadingConstraint = thumbLeading
		scrollThumbWidthConstraint = thumbWidth

		NSLayoutConstraint.activate([
			tabSeparator.leadingAnchor.constraint(equalTo: tabBarView.leadingAnchor),
			tabSeparator.trailingAnchor.constraint(equalTo: tabBarView.trailingAnchor),
			tabSeparator.topAnchor.constraint(equalTo: tabBarView.topAnchor),
			tabSeparator.heightAnchor.constraint(equalToConstant: 1),
			tabScrollView.leadingAnchor.constraint(equalTo: tabBarView.leadingAnchor),
			tabScrollView.trailingAnchor.constraint(equalTo: newTabButton.leadingAnchor, constant: -2),
			tabScrollView.topAnchor.constraint(equalTo: tabSeparator.bottomAnchor),
			tabScrollView.bottomAnchor.constraint(equalTo: tabBarView.bottomAnchor),
			documentContainer.heightAnchor.constraint(equalTo: tabScrollView.contentView.heightAnchor),
			leadingScrollIndicator.leadingAnchor.constraint(equalTo: tabScrollView.leadingAnchor, constant: 2),
			leadingScrollIndicator.centerYAnchor.constraint(equalTo: tabScrollView.centerYAnchor),
			leadingScrollIndicator.widthAnchor.constraint(equalToConstant: 18),
			leadingScrollIndicator.heightAnchor.constraint(equalToConstant: 22),
			trailingScrollIndicator.trailingAnchor.constraint(equalTo: tabScrollView.trailingAnchor, constant: -2),
			trailingScrollIndicator.centerYAnchor.constraint(equalTo: tabScrollView.centerYAnchor),
			trailingScrollIndicator.widthAnchor.constraint(equalToConstant: 18),
			trailingScrollIndicator.heightAnchor.constraint(equalToConstant: 22),
			thumbLeading,
			thumbWidth,
			scrollIndicatorThumb.bottomAnchor.constraint(equalTo: tabBarView.bottomAnchor, constant: -1),
			scrollIndicatorThumb.heightAnchor.constraint(equalToConstant: 2),
			newTabButton.trailingAnchor.constraint(equalTo: tabBarView.trailingAnchor, constant: -8),
			newTabButton.centerYAnchor.constraint(equalTo: tabScrollView.centerYAnchor),
			newTabButton.widthAnchor.constraint(equalToConstant: 24),
			newTabButton.heightAnchor.constraint(equalToConstant: 24),
		])

		stateObservers.append(NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: tabScrollView.contentView, queue: .main) { [weak self] _ in
			self?.updateTabScrollIndicators()
		})
	}

	private func configureScrollIndicatorButton(_ button: NSButton, symbol: String, label: String, action: Selector)
	{
		button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)?
			.withSymbolConfiguration(.init(pointSize: 9, weight: .bold))
		button.imagePosition = .imageOnly
		button.bezelStyle = .inline
		button.isBordered = false
		button.wantsLayer = true
		button.layer?.cornerRadius = 5
		button.layer?.backgroundColor = NSColor.controlBackgroundColor.withAlphaComponent(0.85).cgColor
		button.contentTintColor = .secondaryLabelColor
		button.toolTip = label
		button.setAccessibilityLabel(label)
		button.target = self
		button.action = action
		button.isHidden = true
		button.translatesAutoresizingMaskIntoConstraints = false
	}

	@objc private func scrollTabsLeft(_ sender: Any?) { scrollTabs(by: -140) }
	@objc private func scrollTabsRight(_ sender: Any?) { scrollTabs(by: 140) }

	private func scrollTabs(by delta: CGFloat)
	{
		let clip = tabScrollView.contentView
		let maxX = max(0, (tabScrollView.documentView?.bounds.width ?? 0) - clip.bounds.width)
		let targetX = min(max(0, clip.bounds.origin.x + delta), maxX)
		clip.scroll(to: NSPoint(x: targetX, y: clip.bounds.origin.y))
		tabScrollView.reflectScrolledClipView(clip)
		updateTabScrollIndicators()
	}

	func updateTabScrollIndicators()
	{
		guard isTabBarVisible else {
			leadingScrollIndicator.isHidden = true
			trailingScrollIndicator.isHidden = true
			scrollIndicatorThumb.isHidden = true
			return
		}
		let visibleWidth = tabScrollView.contentView.bounds.width
		let contentWidth = tabScrollView.documentView?.bounds.width ?? 0
		let overflow = contentWidth - visibleWidth
		guard visibleWidth > 0, overflow > 1 else {
			leadingScrollIndicator.isHidden = true
			trailingScrollIndicator.isHidden = true
			scrollIndicatorThumb.isHidden = true
			return
		}
		let originX = max(0, min(tabScrollView.contentView.bounds.origin.x, overflow))
		leadingScrollIndicator.isHidden = originX <= 1
		trailingScrollIndicator.isHidden = originX >= overflow - 1

		let trackWidth = max(0, visibleWidth - 8)
		let thumbWidth = min(trackWidth, max(24, trackWidth * (visibleWidth / contentWidth)))
		let progress = overflow > 0 ? originX / overflow : 0
		let thumbLeading = 4 + progress * max(0, trackWidth - thumbWidth)
		scrollThumbLeadingConstraint?.constant = thumbLeading
		scrollThumbWidthConstraint?.constant = thumbWidth
		scrollIndicatorThumb.isHidden = false
		view.effectiveAppearance.performAsCurrentDrawingAppearance {
			scrollIndicatorThumb.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.28).cgColor
			let pillBG = NSColor.controlBackgroundColor.withAlphaComponent(0.85).cgColor
			leadingScrollIndicator.layer?.backgroundColor = pillBG
			trailingScrollIndicator.layer?.backgroundColor = pillBG
		}
	}

	@objc private func createNewTabDocument(_ sender: Any?)
	{
		if let handler = newDocumentHandler {
			handler()
		} else {
			NSDocumentController.shared.newDocument(sender)
		}
	}

	private var hasLaidOutHeader = false

	private var shouldAnimateLayout: Bool
	{
		hasLaidOutHeader
			&& view.window != nil
			&& view.window?.inLiveResize == false
			&& !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
			&& ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
	}

	func setTabBarMode(_ active: Bool, animated: Bool = true)
	{
		guard isTabBarModeActive != active else {
			refreshTabs(animated: animated)
			return
		}
		isTabBarModeActive = active
		refreshTabs(animated: animated)
	}

	func refreshTabs(animated: Bool = false)
	{
		let documents = tabDocumentsProvider().filter { !$0.isSessionClosed }
		let active = documentProvider()

		for view in tabStackView.arrangedSubviews {
			tabStackView.removeArrangedSubview(view)
			view.removeFromSuperview()
		}
		tabItemViews.removeAll()

		if isTabBarModeActive && !documents.isEmpty {
			for document in documents {
				let item = EditorTabItemView(
					document: document,
					isActive: document === active,
					fileIconIsLight: fileIconIsLight
				)
				item.onSelect = { [weak self] in self?.activateDocument(document) }
				item.onClose = { [weak self] in self?.closeDocument(document) }
				tabStackView.addArrangedSubview(item)
				tabItemViews.append(item)
			}
		}

		updateTabBarVisibility(animated: animated)
		if let activeItem = tabItemViews.first(where: { $0.isActive }) {
			tabStackView.layoutSubtreeIfNeeded()
			activeItem.scrollToVisible(activeItem.bounds)
		}
		updateTabScrollIndicators()
	}

	private func updateTabBarVisibility(animated: Bool)
	{
		let show = isTabBarVisible
		let targetHeight: CGFloat = show ? Self.tabBarHeight : 0
		let heightChanged = tabBarHeightConstraint?.constant != targetHeight

		if show {
			tabBarView.isHidden = false
		}
		if heightChanged {
			if animated && shouldAnimateLayout {
				NSAnimationContext.runAnimationGroup({ context in
					context.duration = 0.22
					context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
					context.allowsImplicitAnimation = true
					tabBarHeightConstraint?.animator().constant = targetHeight
					cardView.layoutSubtreeIfNeeded()
					updateEditorTopBarOverlay()
				}, completionHandler: { [weak self] in
					Task { @MainActor in
						guard let self else { return }
						self.tabBarView.isHidden = !self.isTabBarVisible
						self.cardView.layoutSubtreeIfNeeded()
						self.updateEditorTopBarOverlay()
					}
				})
			} else {
				tabBarHeightConstraint?.constant = targetHeight
				tabBarView.isHidden = !show
				cardView.layoutSubtreeIfNeeded()
				updateEditorTopBarOverlay()
			}
		} else {
			tabBarView.isHidden = !show
			updateEditorTopBarOverlay()
		}
	}

	private func updateEditorTopBarOverlay()
	{
		guard let editor = presentedController as? EditorViewController else { return }
		let topBar = topBarBackgroundView ?? headerView
		let topBarFrame = topBar.convert(topBar.bounds, to: editor.view)
		editor.setTopBarOverlayHeight(max(0, editor.view.bounds.maxY - topBarFrame.minY))
	}

	override func viewDidLayout()
	{
		super.viewDidLayout()
		let cardMinX = cardView.convert(cardView.bounds, to: nil).minX
		let windowControlsClearance: CGFloat = {
			if let zoom = view.window?.standardWindowButton(.zoomButton) {
				let zoomMaxX = zoom.convert(zoom.bounds, to: nil).maxX
				return ceil(zoomMaxX + 58)
			}
			return 128
		}()
		let sharesWindowControls = cardMinX < windowControlsClearance
		let needsSecondRow = sharesWindowControls && cardView.bounds.width < 440
		let top = needsSecondRow ? max(0, view.safeAreaInsets.top - 4) : 0
		let leading: CGFloat = sharesWindowControls && !needsSecondRow ? max(16, windowControlsClearance - cardMinX) : 16
		let topChanged = headerTopConstraint?.constant != top
		let leadingChanged = titleLeadingConstraint?.constant != leading
		if topChanged || leadingChanged {
			if shouldAnimateLayout {
				NSAnimationContext.runAnimationGroup { context in
					context.duration = 0.22
					context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
					if topChanged { headerTopConstraint?.animator().constant = top }
					if leadingChanged { titleLeadingConstraint?.animator().constant = leading }
				}
			} else {
				if topChanged { headerTopConstraint?.constant = top }
				if leadingChanged { titleLeadingConstraint?.constant = leading }
			}
		}
		hasLaidOutHeader = true
		updateEditorTopBarOverlay()
		updateTabScrollIndicators()
		layoutDidChange?()
	}

	func refreshHeader()
	{
		let document = documentProvider()
		titleField.stringValue = document?.displayName ?? "NeoNoto"
		titleField.toolTip = document?.fileURL?.path ?? titleField.stringValue
		editedField.stringValue = document?.isDocumentEdited == true ? "Edited" : ""
		editedField.isHidden = document?.isDocumentEdited != true
		refreshTabs(animated: false)
	}
}

private final class FlippedTabContainerView: NSView
{
	override var isFlipped: Bool { true }
}

final class EditorTabBarScrollView: NSScrollView
{
	override func scrollWheel(with event: NSEvent)
	{
		if abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX) {
			let clip = contentView
			let maxX = max(0, (documentView?.bounds.width ?? 0) - clip.bounds.width)
			let nextX = min(max(0, clip.bounds.origin.x - event.scrollingDeltaY), maxX)
			clip.scroll(to: NSPoint(x: nextX, y: clip.bounds.origin.y))
			reflectScrolledClipView(clip)
			return
		}
		super.scrollWheel(with: event)
	}
}

final class EditorTabItemView: NSView
{
	let document: Document
	let isActive: Bool
	var fileIconIsLight: Bool? { didSet { updateFileIcon() } }
	var onSelect: (() -> Void)?
	var onClose: (() -> Void)?

	let iconView = NSImageView()
	let titleLabel = NSTextField(labelWithString: "")
	let dirtyIndicator = NSImageView()
	let closeButton = NSButton()
	private(set) var isHovered: Bool = false
	private var hoverTrackingArea: NSTrackingArea?
	private var usesFileArtwork = false
	private var artworkTint: NSColor?

	init(document: Document, isActive: Bool, fileIconIsLight: Bool?)
	{
		self.document = document
		self.isActive = isActive
		self.fileIconIsLight = fileIconIsLight
		super.init(frame: .zero)
		wantsLayer = true
		translatesAutoresizingMaskIntoConstraints = false
		layer?.cornerRadius = 6
		layer?.cornerCurve = .continuous
		toolTip = document.fileURL?.path ?? document.displayName

		iconView.translatesAutoresizingMaskIntoConstraints = false
		titleLabel.stringValue = document.displayName ?? "Untitled"
		titleLabel.lineBreakMode = .byTruncatingMiddle
		titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
		titleLabel.translatesAutoresizingMaskIntoConstraints = false

		dirtyIndicator.image = NSImage(systemSymbolName: "circle.fill", accessibilityDescription: "Unsaved changes")
		dirtyIndicator.contentTintColor = .secondaryLabelColor
		dirtyIndicator.translatesAutoresizingMaskIntoConstraints = false

		closeButton.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Close")?
			.withSymbolConfiguration(.init(pointSize: 9, weight: .semibold))
		closeButton.imagePosition = .imageOnly
		closeButton.bezelStyle = .inline
		closeButton.isBordered = false
		closeButton.contentTintColor = .secondaryLabelColor
		closeButton.toolTip = "Close"
		closeButton.setAccessibilityLabel("Close \(titleLabel.stringValue)")
		closeButton.target = self
		closeButton.action = #selector(closeClicked(_:))
		closeButton.translatesAutoresizingMaskIntoConstraints = false

		addSubview(iconView)
		addSubview(titleLabel)
		addSubview(dirtyIndicator)
		addSubview(closeButton)

		NSLayoutConstraint.activate([
			heightAnchor.constraint(equalToConstant: 24),
			widthAnchor.constraint(greaterThanOrEqualToConstant: 88),
			widthAnchor.constraint(lessThanOrEqualToConstant: 180),
			iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
			iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
			iconView.widthAnchor.constraint(equalToConstant: 14),
			iconView.heightAnchor.constraint(equalToConstant: 14),
			titleLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 5),
			titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
			titleLabel.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -4),
			closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
			closeButton.centerYAnchor.constraint(equalTo: centerYAnchor),
			closeButton.widthAnchor.constraint(equalToConstant: 16),
			closeButton.heightAnchor.constraint(equalToConstant: 16),
			dirtyIndicator.centerXAnchor.constraint(equalTo: closeButton.centerXAnchor),
			dirtyIndicator.centerYAnchor.constraint(equalTo: closeButton.centerYAnchor),
			dirtyIndicator.widthAnchor.constraint(equalToConstant: 6),
			dirtyIndicator.heightAnchor.constraint(equalToConstant: 6),
		])

		updateFileIcon()
		updateAppearance()
	}

	required init?(coder: NSCoder) { return nil }

	override func viewDidChangeEffectiveAppearance()
	{
		super.viewDidChangeEffectiveAppearance()
		updateFileIcon()
		updateAppearance()
	}

	override func updateTrackingAreas()
	{
		super.updateTrackingAreas()
		if let area = hoverTrackingArea {
			removeTrackingArea(area)
		}
		let area = NSTrackingArea(
			rect: .zero,
			options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
			owner: self,
			userInfo: nil
		)
		addTrackingArea(area)
		hoverTrackingArea = area
		if let window = window {
			let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
			setHovered(bounds.contains(point))
		}
	}

	override func mouseEntered(with event: NSEvent)
	{
		super.mouseEntered(with: event)
		setHovered(true)
	}

	override func mouseExited(with event: NSEvent)
	{
		super.mouseExited(with: event)
		setHovered(false)
	}

	override func mouseUp(with event: NSEvent)
	{
		let point = convert(event.locationInWindow, from: nil)
		if bounds.contains(point) && !closeButton.frame.contains(point) {
			onSelect?()
		}
	}

	override func otherMouseUp(with event: NSEvent)
	{
		let point = convert(event.locationInWindow, from: nil)
		if event.buttonNumber == 2 && bounds.contains(point) {
			onClose?()
			return
		}
		super.otherMouseUp(with: event)
	}

	func setHovered(_ hovered: Bool)
	{
		guard isHovered != hovered else { return }
		isHovered = hovered
		updateAppearance()
	}

	@objc private func closeClicked(_ sender: Any?)
	{
		onClose?()
	}

	private func updateFileIcon()
	{
		let isLight = fileIconIsLight ?? (effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) != .darkAqua)
		let artwork = FileIconProvider.image(for: document.fileURL, isLight: isLight)
		usesFileArtwork = artwork != nil
		artworkTint = FileIconProvider.tintColor(for: document.fileURL, isLight: isLight)
		iconView.image = artwork ?? NSImage(systemSymbolName: "doc.text", accessibilityDescription: nil)
		iconView.contentTintColor = usesFileArtwork ? artworkTint : .systemBlue
	}

	private func updateAppearance()
	{
		effectiveAppearance.performAsCurrentDrawingAppearance {
			if isActive {
				layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.11).cgColor
				layer?.borderWidth = 0.5
				layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.45).cgColor
				titleLabel.textColor = .labelColor
				titleLabel.font = .systemFont(ofSize: 12, weight: .medium)
			} else if isHovered {
				layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.05).cgColor
				layer?.borderWidth = 0
				layer?.borderColor = nil
				titleLabel.textColor = .labelColor
				titleLabel.font = .systemFont(ofSize: 12, weight: .regular)
			} else {
				layer?.backgroundColor = NSColor.clear.cgColor
				layer?.borderWidth = 0
				layer?.borderColor = nil
				titleLabel.textColor = .secondaryLabelColor
				titleLabel.font = .systemFont(ofSize: 12, weight: .regular)
			}
		}
		closeButton.isHidden = !isHovered
		dirtyIndicator.isHidden = isHovered || !document.isDocumentEdited
	}
}
