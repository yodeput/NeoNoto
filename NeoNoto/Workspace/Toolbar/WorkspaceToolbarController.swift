import AppKit

@MainActor
final class WorkspaceToolbarController: NSObject, NSToolbarDelegate
{
	private unowned let workspace: WorkspaceWindowController
	private var session: DocumentSession { workspace.session }

	init(workspace: WorkspaceWindowController)
	{
		self.workspace = workspace
	}

	func makeToolbar() -> ManagedToolbar
	{
		let toolbar = ManagedToolbar(identifier: "Window.NativeEditorToolbar")
		toolbar.delegate = self
		toolbar.allowsUserCustomization = true
		toolbar.autosavesConfiguration = true
		toolbar.displayMode = .iconOnly
		return toolbar
	}

	func updateState()
	{
		for item in workspace.window?.toolbar?.items ?? [] where item.itemIdentifier.rawValue.hasPrefix("Editor.") {
			item.isEnabled = session.activeDocument != nil
			(item.view as? NSControl)?.isEnabled = session.activeDocument != nil
		}
	}

	@IBAction private func toggleSidebar(_ sender: Any?) { workspace.toggleSidebar(sender) }

	func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier]
	{
		return [.init("Window.ToggleSidebar"), .flexibleSpace, .init("Editor.Indentation"), .init("Editor.Invisibles"), .init("Editor.GoToLine"), .print]
	}

	func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier]
	{
		return toolbarDefaultItemIdentifiers(toolbar) + [.init("Editor.LineNumbers"), .space]
	}

	func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem?
	{
		if identifier.rawValue == "Window.ToggleSidebar" {
			let item = NSToolbarItem(itemIdentifier: identifier)
			item.label = "Toggle Sidebar"
			item.toolTip = "Show or Hide Sidebar"
			item.image = NSImage(systemSymbolName: "sidebar.left", accessibilityDescription: "Toggle Sidebar")
			item.target = self
			item.action = #selector(toggleSidebar(_:))
			item.isBordered = true
			item.autovalidates = false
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
			"Editor.Invisibles": ("eye", "Show Invisible Characters", #selector(toggleInvisibles(_:))),
			"Editor.GoToLine": ("arrow.right.to.line", "Go to Line", #selector(goToLine(_:))),
			"Editor.LineNumbers": ("list.number", "Line Numbers", #selector(toggleLineNumbers(_:)))
		]
		if let command = commands[identifier.rawValue] {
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
		return nil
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
