//
//  BackgroundView.swift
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

class BackgroundView: NSView
{
	@objc var backgroundColor: NSColor = NSColor.clear
	var showsFloatingBorder: Bool = false {
		didSet {
			guard showsFloatingBorder != oldValue else { return }
			applyFloatingBorder()
		}
	}
	var matchesContainerCornerRadius: Bool = false {
		didSet {
			guard matchesContainerCornerRadius != oldValue else { return }
			#if compiler(>=6.4)
			if #available(macOS 27.0, *) {
				invalidateCornerConfiguration()
			}
			#endif
			applyResolvedCornerRadius()
		}
	}

	#if compiler(>=6.4)
	@available(macOS 27.0, *)
	override var cornerConfiguration: NSViewCornerConfiguration?
	{
		guard matchesContainerCornerRadius else { return super.cornerConfiguration }
		return .uniformCorners(radius: .containerConcentric(10))
	}

	@available(macOS 27.0, *)
	override func viewDidChangeEffectiveCornerRadii()
	{
		super.viewDidChangeEffectiveCornerRadii()
		applyResolvedCornerRadius()
	}
	#endif

	override func viewDidChangeEffectiveAppearance()
	{
		super.viewDidChangeEffectiveAppearance()
		applyFloatingBorder()
	}

	override func viewDidMoveToWindow()
	{
		super.viewDidMoveToWindow()
		applyResolvedCornerRadius()
		applyFloatingBorder()
	}

	override func layout()
	{
		super.layout()
		if matchesContainerCornerRadius {
			applyResolvedCornerRadius()
		}
	}

	func applyFloatingBorder()
	{
		guard showsFloatingBorder else {
			layer?.borderWidth = 0
			layer?.borderColor = nil
			return
		}
		wantsLayer = true
		effectiveAppearance.performAsCurrentDrawingAppearance {
			let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
			layer?.borderWidth = 0.5
			layer?.borderColor = isDark
				? NSColor.white.withAlphaComponent(0.11).cgColor
				: NSColor.black.withAlphaComponent(0.08).cgColor
		}
	}

	func applyResolvedCornerRadius()
	{
		guard matchesContainerCornerRadius else { return }
		wantsLayer = true
		layer?.cornerCurve = .continuous
		layer?.masksToBounds = true
		applyFloatingBorder()
		#if compiler(>=6.4)
		if #available(macOS 27.0, *), let radii = effectiveCornerRadii {
			let resolved = max(radii.topLeft, radii.topRight, radii.bottomLeft, radii.bottomRight)
			if resolved > 0 {
				layer?.cornerRadius = resolved
				return
			}
		}
		#endif
		if #available(macOS 26.0, *) {
			layer?.cornerRadius = 16
		} else {
			layer?.cornerRadius = 10
		}
	}

	override var isOpaque: Bool
	{
		return false
	}

    override func draw(_ dirtyRect: NSRect)
	{
        backgroundColor.setFill()
		dirtyRect.intersection(bounds).fill()
    }
}
