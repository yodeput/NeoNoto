import AppKit

@MainActor
final class WorkspaceToolbarController: NSObject, NSToolbarDelegate, NSSearchFieldDelegate
{
	private unowned let workspace: WorkspaceWindowController
	private weak var searchItem: NSToolbarItem?
	private weak var searchedDocument: Document?
	let searchField = NSSearchField()
	let searchPopover = NSPopover()
	private var panelSpaceWidth: NSLayoutConstraint?
	private weak var panelSpaceItem: NSToolbarItem?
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

	func updatePanelAlignment()
	{
		guard let window = workspace.window, let content = window.contentView else { return }
		let card = workspace.editorPanelController.cardView
		let editorFrame = card.convert(card.bounds, to: nil)
		let topMargin: CGFloat
		if let button = searchItem?.view, button.window === window {
			topMargin = max(0, editorFrame.maxY - button.convert(button.bounds, to: nil).maxY)
		} else { topMargin = 4 }
		// The trailing toggle and native inter-item spacing occupy 60 points.
		// Leave the same inset beside Search as above the editor's toolbar buttons.
		let collapsed = workspace.findSidebarItem.isCollapsed
		if #available(macOS 15.0, *) { panelSpaceItem?.isHidden = collapsed }
		let width = collapsed ? 0 : max(0, content.bounds.width - editorFrame.maxX - 60 + topMargin)
		if panelSpaceWidth?.constant != width {
			panelSpaceWidth?.constant = width
			panelSpaceItem?.view?.invalidateIntrinsicContentSize()
			panelSpaceItem?.minSize = NSSize(width: width, height: 1)
			panelSpaceItem?.maxSize = NSSize(width: width, height: 1)
		}
	}

	func makeToolbar() -> ManagedToolbar
	{
		// A new configuration adopts the revised default once; subsequent customization persists.
		let toolbar = ManagedToolbar(identifier: "Window.NativeEditorToolbar.EditorTrailingControls.v9")
		toolbar.delegate = self
		toolbar.allowsUserCustomization = true
		toolbar.autosavesConfiguration = true
		toolbar.displayMode = .iconOnly
		DispatchQueue.main.async { [weak self] in self?.updatePanelAlignment() }
		return toolbar
	}

	func updateState()
	{
		if searchedDocument !== session.activeDocument {
			collapseSearch()
			searchedDocument = session.activeDocument
		}
		for item in workspace.window?.toolbar?.items ?? [] where item.itemIdentifier.rawValue.hasPrefix("Editor.") {
			item.isEnabled = session.activeDocument != nil
			(item.view as? NSControl)?.isEnabled = session.activeDocument != nil
		}
	}

	func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier]
	{
		return [.init("Window.ToggleSidebar"), .flexibleSpace, .init("Editor.Indentation"), .space,
				.init("Editor.Invisibles"), .init("Editor.GoToLine"), .space, .init("Editor.Search"),
				.space, .init("Window.EditorTrailingSpace"), .init("Window.ToggleFindSidebar")]
	}

	func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier]
	{
		return Array(Set(toolbarDefaultItemIdentifiers(toolbar) + [.init("Editor.LineNumbers"), .print]))
	}

	func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem?
	{
		if identifier.rawValue == "Window.EditorTrailingSpace" {
			let item = NSToolbarItem(itemIdentifier: identifier)
			item.label = "Editor Panel Alignment"
			panelSpaceItem = item
			item.isBordered = false
			let space = NSView()
			space.translatesAutoresizingMaskIntoConstraints = false
			let width = space.widthAnchor.constraint(equalToConstant: 0)
			panelSpaceWidth = width
			NSLayoutConstraint.activate([width, space.heightAnchor.constraint(equalToConstant: 1)])
			item.view = space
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
			searchItem = item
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
			"Window.ToggleSidebar": ("sidebar.left", "Toggle Left Sidebar", #selector(toggleSidebar(_:))),
			"Window.ToggleFindSidebar": ("sidebar.right", "Toggle Right Sidebar", #selector(toggleFindSidebar(_:))),
			"Editor.Invisibles": ("eye", "Show Invisible Characters", #selector(toggleInvisibles(_:))),
			"Editor.GoToLine": ("arrow.right.to.line", "Go to Line", #selector(goToLine(_:))),
			"Editor.LineNumbers": ("list.number", "Line Numbers", #selector(toggleLineNumbers(_:)))
		]
		guard let command = commands[identifier.rawValue] else { return nil }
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

	@IBAction private func toggleSidebar(_ sender: Any?) { workspace.toggleSidebar(sender) }
	@IBAction private func toggleFindSidebar(_ sender: Any?) { workspace.toggleFindSidebar(sender) }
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
		guard let editor = session.activeDocument?.editorController?.textView, !searchField.stringValue.isEmpty else { return }
		let text = editor.string as NSString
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
	@IBAction private func toggleInvisibles(_ sender: Any?) { session.activeDocument?.editorController?.toggleShowInvisibles(sender) }
	@IBAction private func goToLine(_ sender: Any?) { session.activeDocument?.editorController?.jumpToALine(sender) }
	@IBAction private func toggleLineNumbers(_ sender: Any?) { session.activeDocument?.editorController?.toggleLineNumbers(sender) }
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

	@objc private func closePanel(_ sender: Any?) { closeHandler?() }

	func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool
	{
		if commandSelector == #selector(NSResponder.cancelOperation(_:)) { closeHandler?(); return true }
		return false
	}
}
