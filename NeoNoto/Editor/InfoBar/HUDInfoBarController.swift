//
//  HUDInfoBarController.swift
//  Noto
//
//  Created by Bruno Philipe on 5/3/17.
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

class HUDInfoBarController: NSViewController, InfoBar
{
	@IBOutlet private var labelCharacters: NSTextField!
	@IBOutlet private var labelWords: NSTextField!
	@IBOutlet private var labelLines: NSTextField!
	@IBOutlet private var labelEncoding: NSTextField!

	private(set) var contentContainerView: NSView?
	private var materialSurfaceView: NSView?
	private var fallbackTintView: NSView?
	private var themeObservation: NSKeyValueObservation?

	var animatedViews: [NSView]
	{
		return [labelCharacters, labelWords, labelLines]
	}

	override func viewDidLoad()
	{
		super.viewDidLoad()

		let contentContainer = self.view
		contentContainer.translatesAutoresizingMaskIntoConstraints = false
		contentContainerView = contentContainer

		configureLabels()
		installMaterialContainer(around: contentContainer)
		applyThemeTint(Preferences.instance.editorTheme)
		themeObservation = Preferences.instance.observe(\.editorThemeName, options: [.new]) { [weak self] _, _ in
			DispatchQueue.main.async {
				self?.applyThemeTint(Preferences.instance.editorTheme)
			}
		}

		labelCharacters.menu = makeCopyContextMenuForView(labelCharacters)
		labelWords.menu = makeCopyContextMenuForView(labelWords)
		labelLines.menu = makeCopyContextMenuForView(labelLines)
	}

	func applyThemeTint(_ theme: EditorTheme)
	{
		let isDark = theme.editorBackground.isDarkColor
		if #available(macOS 26.0, *), let glass = materialSurfaceView as? NSGlassEffectView {
			glass.tintColor = theme.translucentWindowTint(intensity: isDark ? 0.28 : 0.32)
		}
		if let tintView = fallbackTintView {
			tintView.layer?.backgroundColor = theme.translucentWindowTint(intensity: isDark ? 0.22 : 0.26).cgColor
		}
	}

	func setLinesCount(_ string: String)
	{
		labelLines.stringValue = string
	}

	func setWordsCount(_ string: String)
	{
		labelWords.stringValue = string
	}

	func setCharactersCount(_ string: String)
	{
		labelCharacters.stringValue = string
	}

	func setEncoding(_ string: String)
	{
		labelEncoding.stringValue = string
		labelEncoding.toolTip = string
	}

	static func make() -> HUDInfoBarController
	{
		return HUDInfoBarController(nibName: "HUDInfoBarController", bundle: Bundle.main)
	}

	// MARK: - Private

	private func configureLabels()
	{
		let countFont = NSFont.monospacedDigitSystemFont(ofSize: 11.0, weight: .medium)
		let encodingFont = NSFont.monospacedDigitSystemFont(ofSize: 11.0, weight: .regular)

		for label in [labelCharacters, labelWords, labelLines]
		{
			guard let label = label else { continue }
			label.font = countFont
			label.textColor = .labelColor
			label.lineBreakMode = .byTruncatingTail
			label.usesSingleLineMode = true
			label.cell?.isScrollable = false
			label.allowsDefaultTighteningForTruncation = true
			label.setContentHuggingPriority(.defaultHigh, for: .horizontal)
			label.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(760), for: .horizontal)
		}

		labelEncoding.font = encodingFont
		labelEncoding.textColor = .secondaryLabelColor
		labelEncoding.lineBreakMode = .byTruncatingTail
		labelEncoding.usesSingleLineMode = true
		labelEncoding.cell?.isScrollable = false
		labelEncoding.allowsDefaultTighteningForTruncation = true
		labelEncoding.setContentHuggingPriority(.defaultHigh, for: .horizontal)
		// Let the capsule grow to fit encoding before compressing it on narrow editors.
		labelEncoding.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(748), for: .horizontal)
	}

	private func installLayoutContainer(around materialView: NSView)
	{
		// Keep editor-relative positioning on an ordinary view, outside glass compositing.
		let container = NSView()
		container.translatesAutoresizingMaskIntoConstraints = false
		container.addSubview(materialView)
		NSLayoutConstraint.activate([
			materialView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
			materialView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
			materialView.topAnchor.constraint(equalTo: container.topAnchor),
			materialView.bottomAnchor.constraint(equalTo: container.bottomAnchor)
		])
		self.view = container
	}

	private func installMaterialContainer(around contentContainer: NSView)
	{
		if #available(macOS 26.0, *)
		{
			let glassView = HUDGlassEffectView(frame: contentContainer.bounds)
			glassView.translatesAutoresizingMaskIntoConstraints = false
			glassView.style = .regular
			glassView.contentView = contentContainer
			materialSurfaceView = glassView
			NSLayoutConstraint.activate([
				contentContainer.leadingAnchor.constraint(equalTo: glassView.leadingAnchor),
				contentContainer.trailingAnchor.constraint(equalTo: glassView.trailingAnchor),
				contentContainer.topAnchor.constraint(equalTo: glassView.topAnchor),
				contentContainer.bottomAnchor.constraint(equalTo: glassView.bottomAnchor)
			])
			installLayoutContainer(around: glassView)
		}
		else
		{
			let effectView = HUDVisualEffectFallbackView(frame: contentContainer.bounds)
			effectView.translatesAutoresizingMaskIntoConstraints = false
			let tintOverlay = NSView()
			tintOverlay.wantsLayer = true
			tintOverlay.translatesAutoresizingMaskIntoConstraints = false
			effectView.addSubview(tintOverlay)
			effectView.addSubview(contentContainer)
			fallbackTintView = tintOverlay
			materialSurfaceView = effectView
			NSLayoutConstraint.activate([
				tintOverlay.leadingAnchor.constraint(equalTo: effectView.leadingAnchor),
				tintOverlay.trailingAnchor.constraint(equalTo: effectView.trailingAnchor),
				tintOverlay.topAnchor.constraint(equalTo: effectView.topAnchor),
				tintOverlay.bottomAnchor.constraint(equalTo: effectView.bottomAnchor),
				contentContainer.leadingAnchor.constraint(equalTo: effectView.leadingAnchor),
				contentContainer.trailingAnchor.constraint(equalTo: effectView.trailingAnchor),
				contentContainer.topAnchor.constraint(equalTo: effectView.topAnchor),
				contentContainer.bottomAnchor.constraint(equalTo: effectView.bottomAnchor),
			])
			installLayoutContainer(around: effectView)
		}
	}
}

@available(macOS 26.0, *)
final class HUDGlassEffectView: NSGlassEffectView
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
		if capsuleRadius > 0, abs(cornerRadius - capsuleRadius) > 0.25
		{
			cornerRadius = capsuleRadius
		}
	}
}

final class HUDVisualEffectFallbackView: NSVisualEffectView
{
	override init(frame frameRect: NSRect)
	{
		super.init(frame: frameRect)
		configure()
	}

	required init?(coder: NSCoder)
	{
		super.init(coder: coder)
		configure()
	}

	private func configure()
	{
		material = .popover
		blendingMode = .withinWindow
		state = .followsWindowActiveState
		wantsLayer = true
		layer?.masksToBounds = true
		layer?.cornerCurve = .continuous
	}

	override func layout()
	{
		super.layout()
		layer?.cornerRadius = bounds.height / 2.0
	}
}
