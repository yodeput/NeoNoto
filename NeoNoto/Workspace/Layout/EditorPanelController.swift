import AppKit

final class EditorPanelController: NSViewController
{
	static let cardInset: CGFloat = 5
	let cardShadowView = FloatingCardShadowView()
	let cardView = BackgroundView()
	let headerView = NSView()
	let tabBarView = NSView()
	private(set) var topBarBackgroundView: NSView?
	let titleIconView = NSImageView()
	let titleField = NSTextField(labelWithString: "NeoNoto")
	let editedField = NSTextField(labelWithString: "")
	private let titleChevronView = NSImageView()
	private let titleHeaderView = EditorTitleHeaderView()
	var documentProvider: () -> Document? = { nil }
	var tabDocumentsProvider: () -> [Document] = { [] }
	var activateDocument: (Document) -> Void = { _ in }
	var closeDocument: (Document) -> Void = { _ in }
	var newDocumentHandler: (() -> Void)?
	var fileIconIsLight: Bool? {
		didSet {
			guard fileIconIsLight != oldValue else { return }
			updateTitleIcon(for: documentProvider())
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
	private let newTabButton = NSButton()
	private var tabBarHeightConstraint: NSLayoutConstraint?
	let externalChangeBanner = NSView()
	private var externalChangeBannerHeightConstraint: NSLayoutConstraint?
	private var scrollThumbLeadingConstraint: NSLayoutConstraint?
	private var scrollThumbWidthConstraint: NSLayoutConstraint?
	private var stateObservers: [NSObjectProtocol] = []
	private var presentedController: NSViewController?
	private var headerTopConstraint: NSLayoutConstraint?
	private var headerHeightConstraint: NSLayoutConstraint?
	private var titleLeadingConstraint: NSLayoutConstraint?
	private var topBarTintView: NSView?

	override func loadView()
	{
		view = NSView()
		cardShadowView.translatesAutoresizingMaskIntoConstraints = false
		view.addSubview(cardShadowView)
		cardView.wantsLayer = true
		cardView.matchesContainerCornerRadius = true
		cardView.showsFloatingBorder = true
		cardView.translatesAutoresizingMaskIntoConstraints = false
		cardShadowView.addSubview(cardView)
		configureHeader()
		let inset = Self.cardInset
		NSLayoutConstraint.activate([
			cardShadowView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: inset),
			cardShadowView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -inset),
			cardShadowView.topAnchor.constraint(equalTo: view.topAnchor, constant: inset),
			cardShadowView.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -inset),
			cardView.leadingAnchor.constraint(equalTo: cardShadowView.leadingAnchor),
			cardView.trailingAnchor.constraint(equalTo: cardShadowView.trailingAnchor),
			cardView.topAnchor.constraint(equalTo: cardShadowView.topAnchor),
			cardView.bottomAnchor.constraint(equalTo: cardShadowView.bottomAnchor)
		])
	}

	func syncFloatingCardElevation()
	{
		cardView.applyResolvedCornerRadius()
		cardView.applyFloatingBorder()
		cardShadowView.cardCornerRadius = cardView.layer?.cornerRadius ?? 10
		cardShadowView.updateShadow()
	}

	func setContentController(_ controller: NSViewController)
	{
		guard presentedController !== controller else { return }
		_ = view
		let previous = presentedController
		let shouldCrossfade = previous != nil
			&& ((previous is WelcomeViewController) != (controller is WelcomeViewController))
			&& shouldAnimateLayout

		if !shouldCrossfade {
			previous?.view.removeFromSuperview()
			previous?.removeFromParent()
		}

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

		if shouldCrossfade, let previous {
			content.alphaValue = 0
			cardView.layoutSubtreeIfNeeded()
			NSAnimationContext.runAnimationGroup({ context in
				context.duration = 0.14
				context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
				content.animator().alphaValue = 1
				previous.view.animator().alphaValue = 0
			}, completionHandler: { [weak self, weak previous] in
				Task { @MainActor [weak self, weak previous] in
					guard let self, let previous, self.presentedController !== previous else { return }
					previous.view.alphaValue = 1
					previous.view.removeFromSuperview()
					previous.removeFromParent()
				}
			})
		} else {
			content.alphaValue = 1
		}

		refreshHeader()
	}

	deinit { stateObservers.forEach(NotificationCenter.default.removeObserver) }

	func applyThemeTint(_ theme: EditorTheme)
	{
		if let tintView = topBarTintView {
			tintView.layer?.backgroundColor = theme.translucentWindowTint(intensity: 0.50).cgColor
		}
	}

	private func configureHeader()
	{
		// Use NSVisualEffectView rather than NSGlassEffectView behind the unified NSToolbar
		// to avoid glass-over-glass compositing flashes when Liquid Glass toolbar buttons are clicked.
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
		let surface: NSView = material
		let surfaceContent: NSView = material
		topBarBackgroundView = surface
		applyThemeTint(Preferences.instance.editorTheme)
		surface.translatesAutoresizingMaskIntoConstraints = false
		cardView.addSubview(surface)
		headerView.translatesAutoresizingMaskIntoConstraints = false
		surfaceContent.addSubview(headerView)

		titleIconView.imageScaling = .scaleProportionallyUpOrDown
		titleIconView.translatesAutoresizingMaskIntoConstraints = false

		titleField.font = .systemFont(ofSize: 13, weight: .semibold)
		titleField.lineBreakMode = .byTruncatingMiddle
		titleField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

		titleChevronView.image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: "Document actions")?
			.withSymbolConfiguration(.init(pointSize: 9, weight: .semibold))
		titleChevronView.contentTintColor = .tertiaryLabelColor
		titleChevronView.setContentHuggingPriority(.required, for: .horizontal)
		titleChevronView.setContentCompressionResistancePriority(.required, for: .horizontal)
		titleChevronView.translatesAutoresizingMaskIntoConstraints = false

		let titleRow = NSStackView(views: [titleField, titleChevronView])
		titleRow.orientation = .horizontal
		titleRow.alignment = .centerY
		titleRow.spacing = 4

		editedField.font = .systemFont(ofSize: 10)
		editedField.textColor = .secondaryLabelColor
		editedField.lineBreakMode = .byTruncatingHead
		editedField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

		let titleTextStack = NSStackView(views: [titleRow, editedField])
		titleTextStack.orientation = .vertical
		titleTextStack.alignment = .leading
		titleTextStack.spacing = 0
		titleTextStack.translatesAutoresizingMaskIntoConstraints = false

		let titleContentStack = NSStackView(views: [titleIconView, titleTextStack])
		titleContentStack.orientation = .horizontal
		titleContentStack.alignment = .centerY
		titleContentStack.spacing = 7
		titleContentStack.edgeInsets = NSEdgeInsets(top: 3, left: 6, bottom: 3, right: 6)
		titleContentStack.translatesAutoresizingMaskIntoConstraints = false

		titleHeaderView.translatesAutoresizingMaskIntoConstraints = false
		titleHeaderView.addSubview(titleContentStack)
		titleHeaderView.onClick = { [weak self] anchor in
			self?.presentTitleMenu(from: anchor)
		}
		titleHeaderView.onAppearanceChanged = { [weak self] in
			guard let self else { return }
			self.updateTitleIcon(for: self.documentProvider())
		}
		headerView.addSubview(titleHeaderView)

		configureTabBar(in: surfaceContent)
		configureExternalChangeBanner(in: surfaceContent)

		let headerTop = headerView.topAnchor.constraint(equalTo: surfaceContent.topAnchor)
		let headerHeight = headerView.heightAnchor.constraint(equalToConstant: 42)
		let titleLeading = titleHeaderView.leadingAnchor.constraint(equalTo: headerView.leadingAnchor, constant: 16)
		let tabHeight = tabBarView.heightAnchor.constraint(equalToConstant: 0)
		let bannerHeight = externalChangeBanner.heightAnchor.constraint(equalToConstant: 0)
		headerTopConstraint = headerTop
		headerHeightConstraint = headerHeight
		titleLeadingConstraint = titleLeading
		tabBarHeightConstraint = tabHeight
		externalChangeBannerHeightConstraint = bannerHeight
		NSLayoutConstraint.activate([
			surface.leadingAnchor.constraint(equalTo: cardView.leadingAnchor),
			surface.trailingAnchor.constraint(equalTo: cardView.trailingAnchor),
			surface.topAnchor.constraint(equalTo: cardView.topAnchor),
			headerView.leadingAnchor.constraint(equalTo: surfaceContent.leadingAnchor),
			headerView.trailingAnchor.constraint(equalTo: surfaceContent.trailingAnchor),
			headerTop,
			headerHeight,
			tabBarView.leadingAnchor.constraint(equalTo: surfaceContent.leadingAnchor),
			tabBarView.trailingAnchor.constraint(equalTo: surfaceContent.trailingAnchor),
			tabBarView.topAnchor.constraint(equalTo: headerView.bottomAnchor),
			tabHeight,
			externalChangeBanner.leadingAnchor.constraint(equalTo: surfaceContent.leadingAnchor),
			externalChangeBanner.trailingAnchor.constraint(equalTo: surfaceContent.trailingAnchor),
			externalChangeBanner.topAnchor.constraint(equalTo: tabBarView.bottomAnchor),
			externalChangeBanner.bottomAnchor.constraint(equalTo: surfaceContent.bottomAnchor),
			bannerHeight,
			titleIconView.widthAnchor.constraint(equalToConstant: 16),
			titleIconView.heightAnchor.constraint(equalToConstant: 16),
			titleContentStack.leadingAnchor.constraint(equalTo: titleHeaderView.leadingAnchor),
			titleContentStack.trailingAnchor.constraint(equalTo: titleHeaderView.trailingAnchor),
			titleContentStack.topAnchor.constraint(equalTo: titleHeaderView.topAnchor),
			titleContentStack.bottomAnchor.constraint(equalTo: titleHeaderView.bottomAnchor),
			titleLeading,
			titleHeaderView.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),
			titleHeaderView.trailingAnchor.constraint(lessThanOrEqualTo: headerView.trailingAnchor, constant: -16),
			titleHeaderView.widthAnchor.constraint(lessThanOrEqualTo: headerView.widthAnchor, multiplier: 0.45),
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
		newTabButton.focusRingType = .none
		newTabButton.refusesFirstResponder = true
		(newTabButton.cell as? NSButtonCell)?.highlightsBy = .contentsCellMask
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
			tabScrollView.leadingAnchor.constraint(equalTo: tabBarView.leadingAnchor),
			tabScrollView.trailingAnchor.constraint(equalTo: newTabButton.leadingAnchor, constant: -2),
			tabScrollView.topAnchor.constraint(equalTo: tabBarView.topAnchor),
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

	private func configureExternalChangeBanner(in surfaceContent: NSView)
	{
		externalChangeBanner.translatesAutoresizingMaskIntoConstraints = false
		externalChangeBanner.isHidden = true
		externalChangeBanner.wantsLayer = true
		surfaceContent.addSubview(externalChangeBanner)

		let separator = NSBox()
		separator.boxType = .custom
		separator.borderWidth = 0
		separator.fillColor = NSColor.separatorColor.withAlphaComponent(0.35)
		separator.translatesAutoresizingMaskIntoConstraints = false
		externalChangeBanner.addSubview(separator)

		let icon = NSImageView()
		icon.image = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: "Warning")?
			.withSymbolConfiguration(.init(pointSize: 12, weight: .medium))
		icon.contentTintColor = .systemOrange
		icon.setContentHuggingPriority(.required, for: .horizontal)

		let label = NSTextField(labelWithString: "This file was modified on disk.")
		label.font = .systemFont(ofSize: 12, weight: .medium)
		label.textColor = .labelColor
		label.lineBreakMode = .byTruncatingTail

		let reloadButton = NSButton(title: "Reload", target: self, action: #selector(reloadModifiedDocument(_:)))
		reloadButton.bezelStyle = .rounded
		reloadButton.controlSize = .small
		reloadButton.setContentHuggingPriority(.required, for: .horizontal)

		let keepButton = NSButton(title: "Keep Mine", target: self, action: #selector(keepModifiedDocument(_:)))
		keepButton.bezelStyle = .rounded
		keepButton.controlSize = .small
		keepButton.setContentHuggingPriority(.required, for: .horizontal)

		let row = NSStackView(views: [icon, label, NSView(), reloadButton, keepButton])
		row.orientation = .horizontal
		row.alignment = .centerY
		row.spacing = 8
		row.translatesAutoresizingMaskIntoConstraints = false
		externalChangeBanner.addSubview(row)

		NSLayoutConstraint.activate([
			separator.leadingAnchor.constraint(equalTo: externalChangeBanner.leadingAnchor),
			separator.trailingAnchor.constraint(equalTo: externalChangeBanner.trailingAnchor),
			separator.topAnchor.constraint(equalTo: externalChangeBanner.topAnchor),
			separator.heightAnchor.constraint(equalToConstant: 1),
			row.leadingAnchor.constraint(equalTo: externalChangeBanner.leadingAnchor, constant: 12),
			row.trailingAnchor.constraint(equalTo: externalChangeBanner.trailingAnchor, constant: -12),
			row.centerYAnchor.constraint(equalTo: externalChangeBanner.centerYAnchor),
		])
	}

	private func updateExternalChangeBanner(for document: Document?)
	{
		let show = document?.hasExternalDiskChanges == true
		let targetHeight: CGFloat = show ? 34 : 0
		guard externalChangeBannerHeightConstraint?.constant != targetHeight else {
			externalChangeBanner.isHidden = !show
			externalChangeBanner.alphaValue = show ? 1 : 0
			return
		}
		if shouldAnimateLayout {
			if show {
				externalChangeBanner.alphaValue = 0
				externalChangeBanner.isHidden = false
			}
			NSAnimationContext.runAnimationGroup({ context in
				context.duration = 0.20
				context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
				context.allowsImplicitAnimation = true
				externalChangeBannerHeightConstraint?.animator().constant = targetHeight
				externalChangeBanner.animator().alphaValue = show ? 1 : 0
				cardView.layoutSubtreeIfNeeded()
				updateEditorTopBarOverlay()
			}, completionHandler: { [weak self] in
				Task { @MainActor [weak self] in
					guard let self else { return }
					let stillShown = self.documentProvider()?.hasExternalDiskChanges == true
					self.externalChangeBanner.isHidden = !stillShown
					self.externalChangeBanner.alphaValue = stillShown ? 1 : 0
					self.updateEditorTopBarOverlay()
				}
			})
		} else {
			externalChangeBanner.isHidden = !show
			externalChangeBanner.alphaValue = show ? 1 : 0
			externalChangeBannerHeightConstraint?.constant = targetHeight
			cardView.layoutSubtreeIfNeeded()
			updateEditorTopBarOverlay()
		}
	}

	@objc private func reloadModifiedDocument(_ sender: Any?)
	{
		documentProvider()?.reloadFromDisk()
	}

	@objc private func keepModifiedDocument(_ sender: Any?)
	{
		documentProvider()?.dismissExternalDiskChanges()
	}

	private func configureScrollIndicatorButton(_ button: NSButton, symbol: String, label: String, action: Selector)
	{
		button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)?
			.withSymbolConfiguration(.init(pointSize: 9, weight: .bold))
		button.imagePosition = .imageOnly
		button.bezelStyle = .inline
		button.isBordered = false
		button.focusRingType = .none
		button.refusesFirstResponder = true
		(button.cell as? NSButtonCell)?.highlightsBy = .contentsCellMask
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
		let targetOrigin = NSPoint(x: targetX, y: clip.bounds.origin.y)
		if shouldAnimateLayout {
			NSAnimationContext.runAnimationGroup({ context in
				context.duration = 0.18
				context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
				clip.animator().setBoundsOrigin(targetOrigin)
			}, completionHandler: { [weak self] in
				Task { @MainActor [weak self] in
					guard let self else { return }
					self.tabScrollView.reflectScrolledClipView(self.tabScrollView.contentView)
					self.updateTabScrollIndicators()
				}
			})
		} else {
			clip.scroll(to: targetOrigin)
			tabScrollView.reflectScrolledClipView(clip)
			updateTabScrollIndicators()
		}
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

		scrollIndicatorThumb.isHidden = true
		view.effectiveAppearance.performAsCurrentDrawingAppearance {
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
		let titlebarHeight = view.safeAreaInsets.top > 0 ? view.safeAreaInsets.top : 52
		let top = needsSecondRow ? max(0, titlebarHeight - Self.cardInset) : 0
		let headerHeight: CGFloat = needsSecondRow ? 36 : max(42, titlebarHeight - Self.cardInset * 2)
		let leading: CGFloat = sharesWindowControls && !needsSecondRow ? max(16, windowControlsClearance - cardMinX) : 16
		let topChanged = headerTopConstraint?.constant != top
		let heightChanged = headerHeightConstraint?.constant != headerHeight
		let leadingChanged = titleLeadingConstraint?.constant != leading
		if topChanged || heightChanged || leadingChanged {
			if shouldAnimateLayout {
				NSAnimationContext.runAnimationGroup { context in
					context.duration = 0.22
					context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
					if topChanged { headerTopConstraint?.animator().constant = top }
					if heightChanged { headerHeightConstraint?.animator().constant = headerHeight }
					if leadingChanged { titleLeadingConstraint?.animator().constant = leading }
				}
			} else {
				if topChanged { headerTopConstraint?.constant = top }
				if heightChanged { headerHeightConstraint?.constant = headerHeight }
				if leadingChanged { titleLeadingConstraint?.constant = leading }
			}
		}
		hasLaidOutHeader = true
		syncFloatingCardElevation()
		updateEditorTopBarOverlay()
		updateTabScrollIndicators()
		layoutDidChange?()
	}

	func refreshHeader()
	{
		let document = documentProvider()
		titleField.stringValue = document?.displayName ?? "NeoNoto"
		let tooltip = document?.fileURL?.path ?? titleField.stringValue
		titleField.toolTip = tooltip
		titleHeaderView.toolTip = tooltip
		titleHeaderView.isInteractive = document != nil
		titleChevronView.isHidden = document == nil
		updateTitleIcon(for: document)
		updateTitleSubtitle(for: document)
		updateExternalChangeBanner(for: document)
		refreshTabs(animated: false)
	}

	private func updateTitleIcon(for document: Document?)
	{
		guard let document else {
			titleIconView.image = NSImage(named: NSImage.applicationIconName) ?? NSApp.applicationIconImage
			titleIconView.contentTintColor = nil
			return
		}
		let isLight = fileIconIsLight ?? (view.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) != .darkAqua)
		if let url = document.fileURL,
		   let artwork = FileIconProvider.image(for: url, isLight: isLight) {
			titleIconView.image = artwork
			titleIconView.contentTintColor = FileIconProvider.tintColor(for: url, isLight: isLight)
		} else {
			titleIconView.image = NSImage(systemSymbolName: "doc.text", accessibilityDescription: nil)?
				.withSymbolConfiguration(.init(pointSize: 13, weight: .regular))
			titleIconView.contentTintColor = .controlAccentColor
		}
	}

	private func updateTitleSubtitle(for document: Document?)
	{
		guard let document else {
			editedField.stringValue = ""
			editedField.isHidden = true
			return
		}
		var parts: [String] = []
		if let url = document.fileURL {
			let folderPath = (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
			if !folderPath.isEmpty { parts.append(folderPath) }
			if !FileManager.default.isWritableFile(atPath: url.path) {
				parts.append("Read-Only")
			}
		} else {
			parts.append("Unsaved Draft")
		}
		if document.isDocumentEdited {
			parts.append("Edited")
		}
		editedField.stringValue = parts.joined(separator: "  •  ")
		editedField.isHidden = parts.isEmpty
	}

	private func presentTitleMenu(from anchor: NSView)
	{
		guard let document = documentProvider() else { return }
		let menu = buildTitleMenu(for: document)
		menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -4), in: anchor)
	}

	func buildTitleMenu(for document: Document) -> NSMenu
	{
		let menu = NSMenu(title: document.displayName ?? "Document")
		menu.autoenablesItems = false

		if let url = document.fileURL {
			let renameItem = NSMenuItem(title: "Rename…", action: #selector(renameActiveDocument(_:)), keyEquivalent: "")
			renameItem.target = self
			renameItem.image = NSImage(systemSymbolName: "pencil", accessibilityDescription: nil)
			renameItem.isEnabled = FileManager.default.isWritableFile(atPath: url.deletingLastPathComponent().path)
			menu.addItem(renameItem)

			let duplicateItem = NSMenuItem(title: "Duplicate", action: #selector(duplicateActiveDocument(_:)), keyEquivalent: "")
			duplicateItem.target = self
			duplicateItem.image = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: nil)
			menu.addItem(duplicateItem)

			let revertItem = NSMenuItem(title: "Revert to Saved", action: #selector(revertActiveDocument(_:)), keyEquivalent: "")
			revertItem.target = self
			revertItem.image = NSImage(systemSymbolName: "arrow.uturn.backward", accessibilityDescription: nil)
			revertItem.isEnabled = document.isDocumentEdited
			menu.addItem(revertItem)

			menu.addItem(.separator())

			let revealItem = NSMenuItem(title: "Show in Finder", action: #selector(revealActiveDocumentInFinder(_:)), keyEquivalent: "")
			revealItem.target = self
			revealItem.image = NSImage(systemSymbolName: "finder", accessibilityDescription: nil)
				?? NSImage(systemSymbolName: "folder", accessibilityDescription: nil)
			menu.addItem(revealItem)

			let copyPathItem = NSMenuItem(title: "Copy Path", action: #selector(copyActiveDocumentPath(_:)), keyEquivalent: "")
			copyPathItem.target = self
			copyPathItem.image = NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: nil)
			menu.addItem(copyPathItem)

			let copyNameItem = NSMenuItem(title: "Copy Filename", action: #selector(copyActiveDocumentName(_:)), keyEquivalent: "")
			copyNameItem.target = self
			copyNameItem.image = NSImage(systemSymbolName: "textformat", accessibilityDescription: nil)
			menu.addItem(copyNameItem)

			let ancestors = ancestorFolderURLs(for: url)
			if !ancestors.isEmpty {
				menu.addItem(.separator())
				for folderURL in ancestors {
					let displayName = FileManager.default.displayName(atPath: folderURL.path)
					let item = NSMenuItem(title: displayName, action: #selector(openAncestorFolder(_:)), keyEquivalent: "")
					item.target = self
					item.representedObject = folderURL
					let icon = NSWorkspace.shared.icon(forFile: folderURL.path)
					icon.size = NSSize(width: 16, height: 16)
					item.image = icon
					menu.addItem(item)
				}
			}
		} else {
			let saveItem = NSMenuItem(title: "Save…", action: #selector(saveActiveDocument(_:)), keyEquivalent: "")
			saveItem.target = self
			saveItem.image = NSImage(systemSymbolName: "square.and.arrow.down", accessibilityDescription: nil)
			menu.addItem(saveItem)

			let duplicateItem = NSMenuItem(title: "Duplicate", action: #selector(duplicateActiveDocument(_:)), keyEquivalent: "")
			duplicateItem.target = self
			duplicateItem.image = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: nil)
			menu.addItem(duplicateItem)

			menu.addItem(.separator())

			let copyNameItem = NSMenuItem(title: "Copy Title", action: #selector(copyActiveDocumentName(_:)), keyEquivalent: "")
			copyNameItem.target = self
			copyNameItem.image = NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: nil)
			menu.addItem(copyNameItem)
		}

		return menu
	}

	private func ancestorFolderURLs(for fileURL: URL) -> [URL]
	{
		var folders: [URL] = []
		var current = fileURL.standardizedFileURL.deletingLastPathComponent()
		while folders.count < 6 {
			folders.append(current)
			let parent = current.deletingLastPathComponent()
			if parent.path == current.path { break }
			current = parent
		}
		return folders
	}

	@objc private func renameActiveDocument(_ sender: Any?)
	{
		guard let document = documentProvider(), let oldURL = document.fileURL, let window = view.window else { return }
		let alert = NSAlert()
		alert.messageText = "Rename “\(oldURL.lastPathComponent)”"
		alert.informativeText = "Enter a new name for this file."
		alert.addButton(withTitle: "Rename")
		alert.addButton(withTitle: "Cancel")

		let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
		input.stringValue = oldURL.lastPathComponent
		alert.accessoryView = input
		alert.window.initialFirstResponder = input

		alert.beginSheetModal(for: window) { [weak self] response in
			guard let self, response == .alertFirstButtonReturn else { return }
			let newName = input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
			guard !newName.isEmpty, !newName.contains("/"), newName != oldURL.lastPathComponent else { return }
			let newURL = oldURL.deletingLastPathComponent().appendingPathComponent(newName)
			do {
				try FileManager.default.moveItem(at: oldURL, to: newURL)
				document.fileURL = newURL
				document.displayName = newURL.lastPathComponent
				self.refreshHeader()
				NotificationCenter.default.post(name: DocumentSession.stateDidChange, object: document)
			} catch {
				NSApp.presentError(error)
			}
		}
	}

	@objc private func saveActiveDocument(_ sender: Any?)
	{
		documentProvider()?.save(sender)
	}

	@objc private func duplicateActiveDocument(_ sender: Any?)
	{
		documentProvider()?.duplicate(sender)
	}

	@objc private func revertActiveDocument(_ sender: Any?)
	{
		documentProvider()?.revertToSaved(sender)
	}

	@objc private func revealActiveDocumentInFinder(_ sender: Any?)
	{
		guard let url = documentProvider()?.fileURL else { return }
		NSWorkspace.shared.activateFileViewerSelecting([url])
	}

	@objc private func copyActiveDocumentPath(_ sender: Any?)
	{
		guard let path = documentProvider()?.fileURL?.path else { return }
		NSPasteboard.general.clearContents()
		NSPasteboard.general.setString(path, forType: .string)
	}

	@objc private func copyActiveDocumentName(_ sender: Any?)
	{
		guard let document = documentProvider() else { return }
		let name = document.fileURL?.lastPathComponent ?? document.displayName ?? "Untitled"
		NSPasteboard.general.clearContents()
		NSPasteboard.general.setString(name, forType: .string)
	}

	@objc private func openAncestorFolder(_ sender: NSMenuItem)
	{
		guard let folderURL = sender.representedObject as? URL else { return }
		NSWorkspace.shared.open(folderURL)
	}
}

@MainActor
private final class EditorTitleHeaderView: NSView
{
	var isInteractive: Bool = false
	var onClick: ((NSView) -> Void)?
	var onAppearanceChanged: (() -> Void)?

	override init(frame frameRect: NSRect)
	{
		super.init(frame: frameRect)
	}

	required init?(coder: NSCoder) { return nil }

	override func viewDidChangeEffectiveAppearance()
	{
		super.viewDidChangeEffectiveAppearance()
		onAppearanceChanged?()
	}

	override func mouseUp(with event: NSEvent)
	{
		guard isInteractive else { super.mouseUp(with: event); return }
		let point = convert(event.locationInWindow, from: nil)
		if bounds.contains(point) {
			onClick?(self)
		}
	}

	override func rightMouseDown(with event: NSEvent)
	{
		guard isInteractive else { super.rightMouseDown(with: event); return }
		onClick?(self)
	}
}

final class FloatingCardShadowView: NSView
{
	var cardCornerRadius: CGFloat = 10 { didSet { updateShadow() } }

	override init(frame frameRect: NSRect)
	{
		super.init(frame: frameRect)
		wantsLayer = true
		layer?.masksToBounds = false
		updateShadow()
	}

	required init?(coder: NSCoder) { return nil }

	override func layout()
	{
		super.layout()
		updateShadow()
	}

	override func viewDidChangeEffectiveAppearance()
	{
		super.viewDidChangeEffectiveAppearance()
		updateShadow()
	}

	func updateShadow()
	{
		guard let layer else { return }
		effectiveAppearance.performAsCurrentDrawingAppearance {
			let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
			layer.masksToBounds = false
			layer.shadowColor = NSColor.black.cgColor
			layer.shadowOpacity = isDark ? 0.26 : 0.14
			layer.shadowRadius = isDark ? 2.2 : 2.0
			layer.shadowOffset = CGSize(width: 0, height: -0.5)
			let radius = min(cardCornerRadius, min(bounds.width, bounds.height) / 2)
			layer.shadowPath = CGPath(roundedRect: bounds, cornerWidth: radius, cornerHeight: radius, transform: nil)
		}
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
		closeButton.focusRingType = .none
		closeButton.refusesFirstResponder = true
		(closeButton.cell as? NSButtonCell)?.highlightsBy = .contentsCellMask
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
		let shouldAnimate = window != nil
			&& !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
			&& ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
		updateAppearance(animated: shouldAnimate)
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
		iconView.contentTintColor = usesFileArtwork ? artworkTint : .controlAccentColor
	}

	private func updateAppearance(animated: Bool = false)
	{
		let targetBackground: CGColor
		let targetBorderWidth: CGFloat
		let targetBorderColor: CGColor?
		let targetTitleColor: NSColor
		let targetFont: NSFont

		var bg: CGColor = NSColor.clear.cgColor
		var borderWidth: CGFloat = 0
		var borderColor: CGColor?
		effectiveAppearance.performAsCurrentDrawingAppearance {
			if isActive {
				bg = NSColor.labelColor.withAlphaComponent(0.11).cgColor
				borderWidth = 0.5
				borderColor = NSColor.separatorColor.withAlphaComponent(0.45).cgColor
			} else if isHovered {
				bg = NSColor.labelColor.withAlphaComponent(0.05).cgColor
			}
		}
		targetBackground = bg
		targetBorderWidth = borderWidth
		targetBorderColor = borderColor
		if isActive {
			targetTitleColor = .labelColor
			targetFont = .systemFont(ofSize: 12, weight: .medium)
		} else if isHovered {
			targetTitleColor = .labelColor
			targetFont = .systemFont(ofSize: 12, weight: .regular)
		} else {
			targetTitleColor = .secondaryLabelColor
			targetFont = .systemFont(ofSize: 12, weight: .regular)
		}

		titleLabel.textColor = targetTitleColor
		titleLabel.font = targetFont
		layer?.borderWidth = targetBorderWidth
		layer?.borderColor = targetBorderColor

		let showClose = isHovered
		let showDirty = !isHovered && document.isDocumentEdited

		if animated {
			if showClose { closeButton.isHidden = false }
			if showDirty { dirtyIndicator.isHidden = false }
			NSAnimationContext.runAnimationGroup({ context in
				context.duration = 0.12
				context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
				context.allowsImplicitAnimation = true
				layer?.backgroundColor = targetBackground
				closeButton.animator().alphaValue = showClose ? 1 : 0
				dirtyIndicator.animator().alphaValue = showDirty ? 1 : 0
			}, completionHandler: { [weak self] in
				Task { @MainActor [weak self] in
					guard let self else { return }
					self.closeButton.isHidden = !self.isHovered
					self.dirtyIndicator.isHidden = self.isHovered || !self.document.isDocumentEdited
				}
			})
		} else {
			CATransaction.begin()
			CATransaction.setDisableActions(true)
			layer?.backgroundColor = targetBackground
			CATransaction.commit()
			closeButton.isHidden = !showClose
			closeButton.alphaValue = showClose ? 1 : 0
			dirtyIndicator.isHidden = !showDirty
			dirtyIndicator.alphaValue = showDirty ? 1 : 0
		}
	}
}
