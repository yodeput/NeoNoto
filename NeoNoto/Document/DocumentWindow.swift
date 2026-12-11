//
//  DocumentWindow.swift
//  Noto
//
//  Created by Bruno Philipe on 21/2/17.
//  Copyright © 2017 Bruno Philipe. All rights reserved.
//  
//  This program is free software: you can redistribute it and/or modify
//  it under the terms of the GNU General Public License as published by
//  the Free Software Foundation, either version 3 of the License, or
//  (at your option) any later version.
//
//  This program is distributed in the hope that it will be useful,
//  but WITHOUT ANY WARRANTY; without even the implied warranty of
//  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
//  GNU General Public License for more details.
//
//  You should have received a copy of the GNU General Public License
//  along with this program.  If not, see <http://www.gnu.org/licenses/>.
//

import Cocoa

class DocumentEditorController: NSViewController
{
	fileprivate var infoBarController: InfoBar? = nil

	private var infoBarConstraints: [NSLayoutConstraint]? = nil
	internal var currentInfoBarController: InfoBar?
	{
		return infoBarController
	}

	private let hudBottomClearance: CGFloat = 52.0
	weak var document: Document?
	private var savedScrollOrigin: NSPoint?
	private var savedSelection: [NSValue]?
	private var editorPane: NSView { view }

	@IBOutlet var textView: EditorView!
	@IBOutlet var textEditorBottomConstraint: NSLayoutConstraint!

	fileprivate var characterCount: Int = 0
	{
		didSet
		{
			infoBarController?.setCharactersCount("\(characterCount) Character\(characterCount == 1 ? "" : "s")")
		}
	}

	fileprivate var wordsCount: Int = 0
	{
		didSet
		{
			infoBarController?.setWordsCount("\(wordsCount) Word\(wordsCount == 1 ? "" : "s")")
		}
	}

	fileprivate var linesCount: Int = 1
	{
		didSet
		{
			infoBarController?.setLinesCount("\(linesCount) Line\(linesCount == 1 ? "" : "s")")
		}
	}

	private let observedPreferences = [
			"editorFont", "editorThemeName", "smartSubstitutionsOn", "spellingCheckerOn", "tabSize", "useSpacesForTabs",
			"infoBarMode", "countWhitespacesInTotalCharacters", "showsInvisibles", "keepIndentationOnNewLines"
	]

	private let observedThemeSettings = [
			"editorBackground", "editorForeground", "lineNumbersBackground", "lineNumbersForeground", "willDeallocate"
	]

	var text: String
	{
		get
		{
			return textView.string
		}

		set
		{
			textView.string = newValue
		}
	}

	internal func setup(_ document: Document)
	{
		self.document = document
		_ = view
		for observedPreference in observedPreferences
		{
			Preferences.instance.addObserver(self, forKeyPath: observedPreference, options: .new, context: nil)
		}

		textView.minSize = .zero

		self.setupInfoBar()

		updateEditorFont()
		updateEditorColors()
		updateEditorSubstitutions()
		updateEditorSpellingCheck()
		updateEditorInvisibles()
		updateEditorTabSize()
		updateEditorSpacesForTabsOption()
		updateEditorKeepIndentsSetting()
		setupThemeObserver()

		textView.invisiblesLayoutManager?.editorLayoutManagerDataSource = self
		textView.lineNumbersVisible = Preferences.instance.autoshowLineNumbers
		textView.delegate = self
		textView.undoManager?.removeAllActions()
		textView.textStorageObserver = self
	}

	deinit
	{

		for observedPreference in observedPreferences
		{
			Preferences.instance.removeObserver(self, forKeyPath: observedPreference)
		}

		removeThemeObserver()
	}

	@IBAction func jumpToALine(_ sender: Any?)
	{
		let alert = NSAlert()
		alert.alertStyle = .informational
		alert.messageText = "Go to line:"
		alert.addButton(withTitle: "Go")
		alert.addButton(withTitle: "Cancel")

		let textField = NSTextField()
		textField.frame = NSMakeRect(0, 0, 90, 22)
		alert.accessoryView = textField

		alert.beginSheetModal(for: view.window!)
		{
			response in

			if response == .alertFirstButtonReturn
			{
				if !self.textView.jumpToLine(lineNumber: textField.integerValue)
				{
					let warning = NSAlert()
					warning.alertStyle = .warning
					warning.messageText = "No such line “\(textField.stringValue)”."
					warning.addButton(withTitle: "OK")

					warning.beginSheetModal(for: self.view.window!)
				}
			}
		}

		alert.window.makeFirstResponder(textField)
	}

	@IBAction func toggleShowInvisibles(_ sender: Any?)
	{
		Preferences.instance.showsInvisibles.flip()
	}

	@IBAction func toggleLineNumbers(_ sender: Any?)
	{
		textView.lineNumbersVisible.flip()

		Preferences.instance.autoshowLineNumbers = textView.lineNumbersVisible
	}

	@IBAction func copyDocumentStatToPasteboard(_ sender: Any?)
	{
		let pasteboard = NSPasteboard.general

		switch (sender as? NSMenuItem)?.tag
		{
		case .some(1):
			pasteboard.clearContents()
			pasteboard.writeObjects([NSString(string: "\(characterCount)")])

		case .some(2):
			pasteboard.clearContents()
			pasteboard.writeObjects([NSString(string: "\(wordsCount)")])

		case .some(3):
			pasteboard.clearContents()
			pasteboard.writeObjects([NSString(string: "\(linesCount)")])

		default:
			break
		}
	}

	private func setupThemeObserver()
	{
		let theme = Preferences.instance.editorTheme

		if let themeObject = theme as? ConcreteEditorTheme
		{
			for themeSetting in observedThemeSettings
			{
				themeObject.addObserver(self, forKeyPath: themeSetting, options: .new, context: nil)
			}
		}
	}

	private func removeThemeObserver()
	{
		let theme = Preferences.instance.editorTheme

		if let themeObject = theme as? ConcreteEditorTheme
		{
			for themeSetting in observedThemeSettings
			{
				themeObject.removeObserver(self, forKeyPath: themeSetting)
			}
		}
	}

	private func setupInfoBar()
	{
		if let infoBarConstraints = self.infoBarConstraints
		{
			NSLayoutConstraint.deactivate(infoBarConstraints)
			self.infoBarConstraints = nil
		}

		if let viewController = infoBarController as? NSViewController
		{
			viewController.view.removeFromSuperview()
			self.infoBarController = nil
		}

		switch Preferences.instance.infoBarMode
		{
		case .hud:
			let infoBarController = HUDInfoBarController.make()
			let infoBar = infoBarController.view

			if let contentView = Optional(self.editorPane)
			{
				infoBar.translatesAutoresizingMaskIntoConstraints = false
				contentView.addSubview(infoBar)

				let constraints: [NSLayoutConstraint] = [
					infoBar.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -16.0),
					infoBar.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
					infoBar.leadingAnchor.constraint(greaterThanOrEqualTo: contentView.leadingAnchor, constant: 16.0),
					infoBar.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -16.0)
				]

				infoBarConstraints = constraints

				NSLayoutConstraint.activate(constraints)

				self.infoBarController = infoBarController

				textEditorBottomConstraint.constant = 0
			}

		case .status:
			let infoBarController = StatusInfoBarController.make()
			let infoBar = infoBarController.view

			if let contentView = Optional(self.editorPane)
			{
				infoBar.translatesAutoresizingMaskIntoConstraints = false
				contentView.addSubview(infoBar)

				var constraints = NSLayoutConstraint.constraints(withVisualFormat: "V:[infoBar]-0-|",
																 metrics: nil,
																 views: ["infoBar": infoBar])

				constraints.append(contentsOf: NSLayoutConstraint.constraints(withVisualFormat: "H:|-0-[infoBar]-0-|",
																			  metrics: nil,
																			  views: ["infoBar": infoBar]))

				infoBarConstraints = constraints

				NSLayoutConstraint.activate(constraints)

				self.infoBarController = infoBarController

				textEditorBottomConstraint.constant = infoBar.bounds.height
			}

		default:
			textEditorBottomConstraint.constant = 0
			break
		}

		updateEditorInsets()
		updateEditorColors()
		updateDocumentMetrics()

		infoBarController?.setEncoding(document?.encoding.description ?? "<error>")
	}

	fileprivate func updateDocumentMetrics()
	{
		let string = textView.string
		let metrics = string.metrics

		self.wordsCount = metrics.words
		self.characterCount = Preferences.instance.countWhitespacesInTotalCharacters ? metrics.allCharacters : metrics.chars
		self.linesCount = metrics.lines
	}

	override func observeValue(forKeyPath keyPath: String?,
							   of object: Any?,
							   change: [NSKeyValueChangeKey: Any]?,
							   context: UnsafeMutableRawPointer?)
	{
		textView.undoManager?.disableUndoRegistration()

		if object is Preferences
		{
			switch keyPath
			{
			case .some("editorFont"):
				updateEditorFont()

			case .some("editorThemeName"):
				updateEditorColors()
				setupThemeObserver()

			case .some("smartSubstitutionsOn"):
				updateEditorSubstitutions()

			case .some("spellingCheckerOn"):
				updateEditorSpellingCheck()

			case .some("tabSize"):
				updateEditorTabSize()

			case .some("useSpacesForTabs"):
				updateEditorSpacesForTabsOption()

			case .some("infoBarMode"):
				setupInfoBar()

			case .some("countWhitespacesInTotalCharacters"):
				updateDocumentMetrics()

			case .some("showsInvisibles"):
				updateEditorInvisibles()

			case .some("keepIndentationOnNewLines"):
				updateEditorKeepIndentsSetting()

			default:
				break
			}
		}
		else if object is EditorTheme
		{
			switch keyPath
			{
			case .some("willDeallocate"):
				removeThemeObserver()

			case .some(_):
				updateEditorColors()

			default:
				break
			}
		}
		textView.undoManager?.enableUndoRegistration()
	}

	private func updateEditorInsets()
	{
		textView.textContainerInset = NSSize(width: textView.textContainerInset.width, height: 10.0)

		if let scrollView = textView.enclosingScrollView
		{
			scrollView.automaticallyAdjustsContentInsets = true
			let bottomSafeInset: CGFloat = (infoBarController is HUDInfoBarController) ? hudBottomClearance : 0.0
			scrollView.additionalSafeAreaInsets = NSEdgeInsets(top: 0.0, left: 0.0, bottom: bottomSafeInset, right: 0.0)
			textView.lineNumbersView?.needsDisplay = true
		}
	}

	private func updateEditorFont()
	{
		textView.font = Preferences.instance.editorFont

		updateEditorTabSize()
	}

	private func updateEditorColors()
	{
		let theme = Preferences.instance.editorTheme
		(view.window?.windowController as? WelcomeWindowController)?.updateWindowAppearance()
		view.window?.isOpaque = false

		if let statusController = infoBarController as? StatusInfoBarController
		{
			statusController.setTextColor(theme.lineNumbersForeground)
			statusController.setBackgroundColor(theme.lineNumbersBackground)
		}

		textView.setColorsFromTheme(theme: theme)
	}
	
	private func updateEditorSubstitutions()
	{
		let enabled = Preferences.instance.smartSubstitutionsOn
		
		textView.isAutomaticDashSubstitutionEnabled = enabled
		textView.isAutomaticQuoteSubstitutionEnabled = enabled
		textView.smartInsertDeleteEnabled = enabled
	}
	
	private func updateEditorSpellingCheck()
	{
		let enabled = Preferences.instance.spellingCheckerOn
		
		textView.isContinuousSpellCheckingEnabled = enabled
		textView.isAutomaticSpellingCorrectionEnabled = enabled
	}

	private func updateEditorInvisibles()
	{
		let enabled = Preferences.instance.showsInvisibles

		textView.showsInvisibleCharacters = enabled
	}

	private func updateEditorTabSize()
	{
		textView.setTabWidth(Preferences.instance.tabSize)
	}

	private func updateEditorSpacesForTabsOption()
	{
		textView.usesSpacesForTabs = Preferences.instance.useSpacesForTabs
	}

	private func updateEditorKeepIndentsSetting()
	{
		textView.keepsIndentationOnNewLines = Preferences.instance.keepIndentationOnNewLines
	}
}

extension DocumentEditorController: NSTextViewDelegate
{
	func undoManager(for view: NSTextView) -> UndoManager? { document?.undoManager }

	func textDidChange(_ notification: Notification)
	{
		document?.updateDraftDisplayName()
	}

	func textViewDidChangeSelection(_ notification: Notification)
	{
		textView.lineNumbersView?.needsDisplay = true
	}
}

extension DocumentEditorController: TextStorageObserver
{
	func textStorageWillUpdateMetrics(_ textStorage: MetricsTextStorage)
	{
		DispatchQueue.main.asyncAfter(deadline: .now()+0.25)
		{
			if textStorage.isUpdatingMetrics
			{
				self.infoBarController?.setIntermitentState(true)
			}
		}
	}

	func textStorage(_ textStorage: MetricsTextStorage, didUpdateMetrics metrics: StringMetrics, fromOldMetrics oldMetrics: StringMetrics)
	{
		let countsWhitespaces = Preferences.instance.countWhitespacesInTotalCharacters

		infoBarController?.setIntermitentState(false)

		characterCount = countsWhitespaces ? metrics.allCharacters : metrics.chars
		linesCount = metrics.lines
		wordsCount = metrics.words

		if oldMetrics.lineCountDigitsCount != metrics.lineCountDigitsCount
		{
			textView.lineNumbersView?.invalidateRequiredThickness()
		}
	}
}

extension DocumentEditorController: EditorLayoutManagerDataSource
{
	func invisiblesColor() -> NSColor
	{
		return Preferences.instance.editorTheme.invisiblesForeground
	}

	func invisiblesPointSize() -> CGFloat
	{
		return Preferences.instance.editorFont.pointSize
	}
}

private extension NSRulerView
{
	func invalidateRequiredThickness()
	{
		ruleThickness = requiredThickness
	}
}

private extension StringMetrics
{
	var lineCountDigitsCount: Int
	{
		return Int(log10(Double(max(lines, 1)))) + 1
	}
}

extension CGRect
{
	func expandingSize(width: CGFloat, height: CGFloat) -> CGRect
	{
		return CGRect(x: origin.x, y: origin.y, width: size.width + width, height: size.height + height)
	}
}

extension DocumentEditorController
{
	func encodingDidChange(document: Document, newEncoding: String.Encoding)
	{
		infoBarController?.setEncoding(document.encoding.description)
	}
}


extension DocumentEditorController
{
	func preserveViewState()
	{
		textView.breakUndoCoalescing()
		savedScrollOrigin = textView.enclosingScrollView?.contentView.bounds.origin
		savedSelection = textView.selectedRanges
	}

	func restoreViewState()
	{
		updateEditorColors()
		view.layoutSubtreeIfNeeded()
		if let selection = savedSelection { textView.selectedRanges = selection }
		if let origin = savedScrollOrigin, let scroll = textView.enclosingScrollView {
			scroll.contentView.scroll(to: origin)
			scroll.reflectScrolledClipView(scroll.contentView)
		}
	}
}

/// The single native window forwards editor commands to its active document's editor.
final class DocumentWindow: NSWindow
{
	var session: DocumentSession { (windowController as! WelcomeWindowController).session }
	var editorController: DocumentEditorController? { session.activeDocument?.editorController }
	var textView: EditorView! { editorController?.textView }
	var editorPane: NSView? { editorController?.view }
	var currentInfoBarController: InfoBar? { editorController?.currentInfoBarController }
	var documentSplitViewController: NSSplitViewController? { (windowController as? WelcomeWindowController)?.splitViewController }
	var recentFilesController: RecentFilesSidebarController? { (windowController as? WelcomeWindowController)?.recentFilesController }
	var text: String {
		get { textView?.string ?? "" }
		set { textView?.string = newValue }
	}

	override func performClose(_ sender: Any?)
	{
		if let document = session.activeDocument { session.requestClose(document) }
		else { super.performClose(sender) }
	}

	override func validateMenuItem(_ item: NSMenuItem) -> Bool
	{
		if item.action == #selector(toggleSidebar(_:)) {
			item.title = documentSplitViewController?.splitViewItems.first?.isCollapsed == true ? "Show Sidebar" : "Hide Sidebar"
			return true
		}
		if item.action == #selector(toggleLineNumbers(_:)) { item.title = textView?.lineNumbersVisible == true ? "Hide Line Numbers" : "Show Line Numbers" }
		if item.action == #selector(toggleShowInvisibles(_:)) { item.title = textView?.showsInvisibleCharacters == true ? "Hide Invisible Characters" : "Show Invisible Characters" }
		if [#selector(toggleLineNumbers(_:)), #selector(toggleShowInvisibles(_:)), #selector(jumpToALine(_:)), #selector(copyDocumentStatToPasteboard(_:))].contains(where: { $0 == item.action }) { return editorController != nil }
		return super.validateMenuItem(item)
	}

	@IBAction func toggleSidebar(_ sender: Any?) { (windowController as? WelcomeWindowController)?.toggleSidebar(sender) }
	@IBAction func toggleLineNumbers(_ sender: Any?) { editorController?.toggleLineNumbers(sender) }
	@IBAction func toggleShowInvisibles(_ sender: Any?) { editorController?.toggleShowInvisibles(sender) }
	@IBAction func jumpToALine(_ sender: Any?) { editorController?.jumpToALine(sender) }
	@IBAction func copyDocumentStatToPasteboard(_ sender: Any?) { editorController?.copyDocumentStatToPasteboard(sender) }
	func encodingDidChange(document: Document, newEncoding: String.Encoding) { editorController?.encodingDidChange(document: document, newEncoding: newEncoding) }
}

extension DocumentEditorController: NSMenuItemValidation
{
	func validateMenuItem(_ item: NSMenuItem) -> Bool
	{
		if item.action == #selector(toggleLineNumbers(_:)) { item.title = textView.lineNumbersVisible ? "Hide Line Numbers" : "Show Line Numbers" }
		if item.action == #selector(toggleShowInvisibles(_:)) { item.title = textView.showsInvisibleCharacters ? "Hide Invisible Characters" : "Show Invisible Characters" }
		return true
	}
}
