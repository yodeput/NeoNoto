//
//  MinimapModel.swift
//  NeoNoto
//
//  Distributed under the GNU General Public License v3.0.
//

import Foundation

struct MinimapRun: Equatable
{
	let column: Int
	let length: Int
	let tokenKind: SyntaxTokenKind?
}

enum MinimapLandmarkKind: Equatable
{
	case mark(hasSeparator: Bool)
	case heading(level: Int)
	case annotation

	var hasTopSeparator: Bool
	{
		if case .mark(let hasSeparator) = self { return hasSeparator }
		return false
	}
}

struct MinimapLandmark: Equatable
{
	let title: String
	let kind: MinimapLandmarkKind
}

struct MinimapLine: Equatable
{
	let index: Int
	let range: NSRange
	let fullRange: NSRange
	let runs: [MinimapRun]
	let landmark: MinimapLandmark?
}

struct MinimapSnapshot: Equatable
{
	static let maxTrackedColumns = 128

	let utf16Length: Int
	let lines: [MinimapLine]
	let landmarks: [(lineIndex: Int, landmark: MinimapLandmark)]

	static let empty = MinimapSnapshot(
		utf16Length: 0,
		lines: [MinimapLine(index: 0, range: NSRange(location: 0, length: 0), fullRange: NSRange(location: 0, length: 0), runs: [], landmark: nil)],
		landmarks: []
	)

	static func == (lhs: MinimapSnapshot, rhs: MinimapSnapshot) -> Bool
	{
		guard lhs.utf16Length == rhs.utf16Length,
			  lhs.lines == rhs.lines,
			  lhs.landmarks.count == rhs.landmarks.count else { return false }
		for (left, right) in zip(lhs.landmarks, rhs.landmarks) {
			if left.lineIndex != right.lineIndex || left.landmark != right.landmark { return false }
		}
		return true
	}

	static func build(text: String, tokens: [SyntaxToken], language: EditorLanguage, tabWidth: Int = 4) -> MinimapSnapshot
	{
		let nsText = text as NSString
		let totalLength = nsText.length
		guard totalLength > 0 else { return .empty }

		let effectiveTabWidth = max(1, tabWidth)
		var lines: [MinimapLine] = []
		var landmarks: [(lineIndex: Int, landmark: MinimapLandmark)] = []
		var tokenCursor = 0
		let tokenCount = tokens.count

		var lineStart = 0
		var lineIndex = 0
		var inMarkdownFence = false

		while lineStart < totalLength
		{
			var lineEnd = 0
			var contentsEnd = 0
			nsText.getLineStart(nil, end: &lineEnd, contentsEnd: &contentsEnd, for: NSRange(location: lineStart, length: 0))

			let contentRange = NSRange(location: lineStart, length: max(0, contentsEnd - lineStart))
			let fullRange = NSRange(location: lineStart, length: max(0, lineEnd - lineStart))

			while tokenCursor < tokenCount && NSMaxRange(tokens[tokenCursor].range) <= lineStart
			{
				tokenCursor += 1
			}

			let runs = buildRuns(
				in: nsText,
				contentRange: contentRange,
				tokens: tokens,
				startingTokenCursor: tokenCursor,
				tabWidth: effectiveTabWidth
			)

			let landmark = parseLandmark(
				in: nsText,
				contentRange: contentRange,
				language: language,
				inMarkdownFence: &inMarkdownFence
			)

			if let landmark = landmark
			{
				landmarks.append((lineIndex: lineIndex, landmark: landmark))
			}

			lines.append(MinimapLine(
				index: lineIndex,
				range: contentRange,
				fullRange: fullRange,
				runs: runs,
				landmark: landmark
			))

			lineIndex += 1
			if lineEnd <= lineStart { break }
			lineStart = lineEnd
		}

		// Preserve trailing empty line when the document ends with a line break.
		let lastChar = nsText.character(at: totalLength - 1)
		if lastChar == 0x0A || lastChar == 0x0D
		{
			let trailingRange = NSRange(location: totalLength, length: 0)
			lines.append(MinimapLine(
				index: lineIndex,
				range: trailingRange,
				fullRange: trailingRange,
				runs: [],
				landmark: nil
			))
		}

		return MinimapSnapshot(utf16Length: totalLength, lines: lines, landmarks: landmarks)
	}

	func lineIndex(forCharacterIndex location: Int) -> Int
	{
		guard !lines.isEmpty else { return 0 }
		let clamped = min(max(0, location), utf16Length)
		if clamped == utf16Length
		{
			return lines.count - 1
		}

		var low = 0
		var high = lines.count - 1
		while low <= high
		{
			let mid = (low + high) / 2
			let range = lines[mid].fullRange
			if clamped < range.location
			{
				high = mid - 1
			}
			else if range.length > 0 && clamped >= NSMaxRange(range)
			{
				low = mid + 1
			}
			else
			{
				return mid
			}
		}

		return min(max(0, low), lines.count - 1)
	}

	func landmarkForHover(atLine lineIndex: Int, includeEnclosingSection: Bool, tolerance: Int = 2) -> (lineIndex: Int, landmark: MinimapLandmark)?
	{
		guard !landmarks.isEmpty, lines.indices.contains(lineIndex) else { return nil }

		var bestDirect: (distance: Int, entry: (lineIndex: Int, landmark: MinimapLandmark))?
		for entry in landmarks where !entry.landmark.title.isEmpty
		{
			let distance = abs(entry.lineIndex - lineIndex)
			if distance <= tolerance
			{
				if bestDirect == nil || distance < bestDirect!.distance
				{
					bestDirect = (distance, entry)
				}
			}
		}

		if let direct = bestDirect
		{
			return direct.entry
		}

		if includeEnclosingSection
		{
			return landmarks.last { $0.lineIndex <= lineIndex && !$0.landmark.title.isEmpty }
		}

		return nil
	}

	// MARK: - Private Builders

	private static func buildRuns(
		in text: NSString,
		contentRange: NSRange,
		tokens: [SyntaxToken],
		startingTokenCursor: Int,
		tabWidth: Int
	) -> [MinimapRun]
	{
		guard contentRange.length > 0 else { return [] }

		var runs: [MinimapRun] = []
		var cursor = startingTokenCursor
		let tokenCount = tokens.count

		var visualColumn = 0
		var activeRunStart: Int?
		var activeRunKind: SyntaxTokenKind?

		let endLocation = NSMaxRange(contentRange)
		var index = contentRange.location

		func flushRun()
		{
			if let start = activeRunStart, visualColumn > start
			{
				runs.append(MinimapRun(column: start, length: visualColumn - start, tokenKind: activeRunKind))
			}
			activeRunStart = nil
			activeRunKind = nil
		}

		while index < endLocation && visualColumn < maxTrackedColumns
		{
			let unit = text.character(at: index)
			if unit == 0x20 || unit == 0x09
			{
				flushRun()
				if unit == 0x09
				{
					visualColumn += tabWidth - (visualColumn % tabWidth)
				}
				else
				{
					visualColumn += 1
				}
				index += 1
				continue
			}

			while cursor < tokenCount && NSMaxRange(tokens[cursor].range) <= index
			{
				cursor += 1
			}

			let kind: SyntaxTokenKind?
			if cursor < tokenCount,
			   tokens[cursor].range.location <= index,
			   index < NSMaxRange(tokens[cursor].range)
			{
				kind = tokens[cursor].kind
			}
			else
			{
				kind = nil
			}

			// Advance across surrogate pairs as a single visual column.
			let charStep: Int
			if (0xD800...0xDBFF).contains(unit),
			   index + 1 < endLocation,
			   (0xDC00...0xDFFF).contains(text.character(at: index + 1))
			{
				charStep = 2
			}
			else
			{
				charStep = 1
			}

			if let start = activeRunStart
			{
				if activeRunKind != kind
				{
					runs.append(MinimapRun(column: start, length: visualColumn - start, tokenKind: activeRunKind))
					activeRunStart = visualColumn
					activeRunKind = kind
				}
			}
			else
			{
				activeRunStart = visualColumn
				activeRunKind = kind
			}

			visualColumn += 1
			index += charStep
		}

		flushRun()
		return runs
	}

	private static func parseLandmark(
		in text: NSString,
		contentRange: NSRange,
		language: EditorLanguage,
		inMarkdownFence: inout Bool
	) -> MinimapLandmark?
	{
		guard contentRange.length > 0 else { return nil }
		// Limit substring extraction to the leading prefix of the line for fast scanning.
		let scanLength = min(contentRange.length, 200)
		let raw = text.substring(with: NSRange(location: contentRange.location, length: scanLength))
		let trimmed = raw.trimmingCharacters(in: .whitespaces)
		guard !trimmed.isEmpty else { return nil }

		if language == .markdown
		{
			if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~")
			{
				inMarkdownFence.toggle()
				return nil
			}
			if !inMarkdownFence, trimmed.hasPrefix("#")
			{
				let hashes = trimmed.prefix { $0 == "#" }.count
				if (1...3).contains(hashes)
				{
					let rest = trimmed.dropFirst(hashes)
					if rest.first == " " || rest.first == "\t"
					{
						var heading = rest.trimmingCharacters(in: .whitespaces)
						while heading.hasSuffix("#") { heading.removeLast() }
						heading = heading.trimmingCharacters(in: .whitespaces)
						if !heading.isEmpty
						{
							return MinimapLandmark(title: heading, kind: .heading(level: hashes))
						}
					}
				}
			}
		}

		// Check C / Objective-C #pragma mark
		if [.c, .cpp, .objectiveC].contains(language), trimmed.hasPrefix("#pragma")
		{
			let afterPragma = trimmed.dropFirst("#pragma".count).trimmingCharacters(in: .whitespaces)
			if afterPragma.hasPrefix("mark")
			{
				let payload = afterPragma.dropFirst("mark".count).trimmingCharacters(in: .whitespaces)
				return parseMarkPayload(payload)
			}
		}

		guard let commentBody = extractCommentBody(from: trimmed) else { return nil }

		if commentBody.hasPrefix("MARK:")
		{
			let payload = commentBody.dropFirst("MARK:".count).trimmingCharacters(in: .whitespaces)
			return parseMarkPayload(payload)
		}

		for tag in ["TODO:", "FIXME:"]
		{
			if commentBody.hasPrefix(tag)
			{
				let detail = commentBody.dropFirst(tag.count).trimmingCharacters(in: .whitespaces)
				let label = detail.isEmpty ? String(tag.dropLast()) : "\(tag) \(detail)"
				return MinimapLandmark(title: label, kind: .annotation)
			}
		}

		return nil
	}

	private static func extractCommentBody(from trimmedLine: String) -> String?
	{
		for prefix in ["///", "//", "/*", "#", "--", ";", "%"]
		{
			if trimmedLine.hasPrefix(prefix)
			{
				var body = String(trimmedLine.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
				if prefix == "/*", let closeRange = body.range(of: "*/")
				{
					body = String(body[..<closeRange.lowerBound]).trimmingCharacters(in: .whitespaces)
				}
				return body
			}
		}
		return nil
	}

	private static func parseMarkPayload(_ payload: String) -> MinimapLandmark
	{
		if payload.hasPrefix("-")
		{
			let title = payload.dropFirst().trimmingCharacters(in: .whitespaces)
			return MinimapLandmark(title: title, kind: .mark(hasSeparator: true))
		}
		return MinimapLandmark(title: payload, kind: .mark(hasSeparator: false))
	}
}
