import AppKit

final class EditorPanelController: NSViewController
{
	let cardView = BackgroundView()
	let headerView = NSView()
	let titleField = NSTextField(labelWithString: "NeoNoto")
	let editedField = NSTextField(labelWithString: "")
	var documentProvider: () -> Document? = { nil }
	var layoutDidChange: (() -> Void)?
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
		for name in [DocumentSession.stateDidChange, FilesSidebarController.historyDidChange] {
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
		layoutDidChange?()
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
