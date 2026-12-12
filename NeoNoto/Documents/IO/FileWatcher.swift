//
//  FileWatcher.swift
//  Noto
//
//  Created by Bruno Philipe on 26/2/17.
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

import Foundation

/// Watches a single file URL for external writes and atomic replacements (rename/delete + recreate).
final class FileWatcher
{
	let url: URL
	private let onChange: () -> Void
	private let queue = DispatchQueue(label: "com.neonoto.filewatcher", qos: .utility)
	private var source: DispatchSourceFileSystemObject?
	private var debounceWork: DispatchWorkItem?
	private var reattachWork: DispatchWorkItem?
	private var suppressUntil: Date = .distantPast
	private var isStopped = false

	init?(url: URL, onChange: @escaping () -> Void)
	{
		guard url.isFileURL else { return nil }
		self.url = url.standardizedFileURL
		self.onChange = onChange
		guard attach() else { return nil }
	}

	deinit
	{
		stop()
	}

	func suppressEvents(for duration: TimeInterval = 0.75)
	{
		queue.sync {
			suppressUntil = Date().addingTimeInterval(duration)
		}
	}

	func stop()
	{
		queue.sync {
			isStopped = true
			debounceWork?.cancel()
			debounceWork = nil
			reattachWork?.cancel()
			reattachWork = nil
			source?.cancel()
			source = nil
		}
	}

	@discardableResult
	private func attach() -> Bool
	{
		let fd = open(url.path, O_EVTONLY)
		guard fd >= 0 else { return false }

		let newSource = DispatchSource.makeFileSystemObjectSource(
			fileDescriptor: fd,
			eventMask: [.write, .extend, .rename, .delete],
			queue: queue
		)

		newSource.setEventHandler { [weak self] in
			guard let self, !self.isStopped else { return }
			let flags = newSource.data
			let replaced = flags.contains(.rename) || flags.contains(.delete)
			if replaced {
				self.source?.cancel()
				self.source = nil
				self.scheduleReattach()
			}
			self.scheduleNotification()
		}

		newSource.setCancelHandler {
			close(fd)
		}

		source = newSource
		newSource.resume()
		return true
	}

	private func scheduleReattach()
	{
		reattachWork?.cancel()
		let work = DispatchWorkItem { [weak self] in
			guard let self, !self.isStopped, self.source == nil else { return }
			if !self.attach() {
				// Retry once more in case an atomic save is still completing.
				self.queue.asyncAfter(deadline: .now() + 0.25) { [weak self] in
					guard let self, !self.isStopped, self.source == nil else { return }
					_ = self.attach()
				}
			}
		}
		reattachWork = work
		queue.asyncAfter(deadline: .now() + 0.12, execute: work)
	}

	private func scheduleNotification()
	{
		guard Date() >= suppressUntil else { return }
		debounceWork?.cancel()
		let work = DispatchWorkItem { [weak self] in
			guard let self, !self.isStopped, Date() >= self.suppressUntil else { return }
			DispatchQueue.main.async { [weak self] in
				guard let self else { return }
				self.onChange()
			}
		}
		debounceWork = work
		queue.asyncAfter(deadline: .now() + 0.12, execute: work)
	}
}
