//
// NeoNoto lexical syntax highlighting. Distributed under GPLv3.
//
import AppKit

enum EditorLanguage: String, CaseIterable
{
	case plainText = "Plain Text"
	case markdown = "Markdown"
	case json = "JSON"
	case javascript = "JavaScript"
	case typescript = "TypeScript"
	case html = "HTML"
	case css = "CSS"
	case python = "Python"
	case swift = "Swift"
	case shell = "Shell"
	case go = "Go"
	case yaml = "YAML"
	case rust = "Rust"
	case toml = "TOML"
	case sql = "SQL"
	case xml = "XML"
	case java = "Java"
	case c = "C"
	case cpp = "C++"
	case csharp = "C#"
	case objectiveC = "Objective-C"
	case php = "PHP"
	case ruby = "Ruby"
	case kotlin = "Kotlin"
	case dart = "Dart"
	case lua = "Lua"
	case perl = "Perl"
	case r = "R"
	case scala = "Scala"
	case powershell = "PowerShell"
	case dockerfile = "Dockerfile"
	case makefile = "Makefile"
	case ini = "INI / Properties"
	case diff = "Diff / Patch"
	case csv = "CSV / TSV"
	case graphql = "GraphQL"
	case protobuf = "Protocol Buffers"
	case terraform = "Terraform"
	case assembly = "Assembly"
	case latex = "LaTeX"

	static func detect(url: URL?) -> EditorLanguage
	{
		let name = url?.lastPathComponent.lowercased() ?? ""
		if name == "dockerfile" || name.hasPrefix("dockerfile.") || name.hasSuffix(".dockerfile") { return .dockerfile }
		if ["makefile", "gnumakefile", "bsdmakefile"].contains(name) { return .makefile }
		if ["gemfile", "rakefile", "podfile", "fastfile", "brewfile"].contains(name) { return .ruby }
		if [".bashrc", ".zshrc", ".profile", ".bash_profile", ".zprofile", ".zshenv", ".bash_aliases"].contains(name) { return .shell }
		if name == ".env" || name.hasPrefix(".env.") || name == ".gitconfig" || name == ".editorconfig" { return .ini }
		switch url?.pathExtension.lowercased() {
		case "md", "markdown", "mdown": return .markdown
		case "json", "jsonl", "jsonc", "json5", "ipynb", "geojson", "webmanifest": return .json
		case "js", "mjs", "cjs", "jsx": return .javascript
		case "ts", "tsx", "mts", "cts": return .typescript
		case "html", "htm", "xhtml", "vue", "svelte", "astro": return .html
		case "css", "scss", "sass", "less": return .css
		case "py", "pyw": return .python
		case "swift": return .swift
		case "sh", "bash", "zsh", "fish": return .shell
		case "go", "mod", "sum": return .go
		case "yaml", "yml": return .yaml
		case "rs": return .rust
		case "toml": return .toml
		case "sql", "psql": return .sql
		case "xml", "svg", "xsl", "xslt", "xsd", "plist", "storyboard", "xib", "csproj", "fsproj": return .xml
		case "java": return .java
		case "c", "h": return .c
		case "cc", "cpp", "cxx", "hpp", "hh", "hxx", "ino": return .cpp
		case "cs", "csx": return .csharp
		case "m", "mm": return .objectiveC
		case "php", "phtml", "php8": return .php
		case "rb", "rake", "gemspec": return .ruby
		case "kt", "kts": return .kotlin
		case "dart": return .dart
		case "lua": return .lua
		case "pl", "pm": return .perl
		case "r", "rscript": return .r
		case "scala", "sc", "sbt": return .scala
		case "ps1", "psm1", "psd1": return .powershell
		case "mk", "mak": return .makefile
		case "ini", "cfg", "conf", "properties", "env", "gitconfig": return .ini
		case "diff", "patch": return .diff
		case "csv", "tsv": return .csv
		case "graphql", "gql": return .graphql
		case "proto": return .protobuf
		case "tf", "tfvars", "hcl": return .terraform
		case "asm", "s": return .assembly
		case "tex", "sty", "cls", "bib": return .latex
		default: return .plainText
		}
	}

	var sample: String
	{
		switch self {
		case .plainText: return "Welcome to NeoNoto.\nYour words, in your favorite colors.\nPlain text stays plain."
		case .markdown: return "# A new idea\n\nWrite **something useful** and add a [link](https://example.com).\n\n`inline code`"
		case .json: return "{\n  \"title\": \"NeoNoto\",\n  \"count\": 42,\n  \"enabled\": true\n}"
		case .javascript: return "// A small greeting\nfunction greet(name) {\n  const message = \"Hello, \" + name;\n  return message;\n}\ngreet(\"world\");"
		case .typescript: return "// A typed greeting\nfunction greet(name: string): string {\n  const count: number = 42;\n  return \"Hello, \" + name;\n}"
		case .html: return "<!-- A simple page -->\n<main class=\"note\">\n  <h1>Hello, world</h1>\n</main>"
		case .css: return "/* A simple style */\n.note {\n  color: #82aaff;\n  padding: 16px;\n  display: block;\n}"
		case .python: return "# A small greeting\ndef greet(name: str):\n    count = 42\n    return \"Hello, \" + name\n\nprint(greet(\"world\"))"
		case .swift: return "// A small greeting\nstruct Greeting {\n    let count: Int = 42\n    func greet(name: String) -> String {\n        return \"Hello, \" + name\n    }\n}"
		case .go: return "package main\n\nfunc main() {\n    message := \"Hello\"\n    fmt.Println(message)\n}"
		case .yaml: return "# Application settings\nname: NeoNoto\nenabled: true\nports:\n  - 8080"
		case .rust: return "fn main() {\n    let message = \"Hello\";\n    println!(\"{}\", message);\n}"
		case .toml: return "# Application settings\n[package]\nname = \"NeoNoto\"\nversion = 1"
		case .sql: return "-- Active notes\nSELECT title, count FROM notes WHERE active = true LIMIT 42;"
		case .xml: return "<?xml version=\"1.0\"?>\n<!-- A note -->\n<note title=\"Hello\">World</note>"
		case .java: return "public class Greeting {\n    public static void main(String[] args) {\n        System.out.println(\"Hello\");\n    }\n}"
		case .c: return "#include <stdio.h>\nint main(void) {\n    printf(\"Hello\\n\");\n    return 0;\n}"
		case .cpp: return "#include <iostream>\nint main() {\n    std::cout << \"Hello\";\n    return 0;\n}"
		case .csharp: return "using System;\nclass Greeting {\n    static void Main() { Console.WriteLine(\"Hello\"); }\n}"
		case .objectiveC: return "#import <Foundation/Foundation.h>\n@interface Greeting : NSObject\n@end"
		case .php: return "<?php\nfunction greet($name) {\n    return \"Hello, \" . $name;\n}"
		case .ruby: return "# A greeting\ndef greet(name)\n  puts \"Hello, #{name}\"\nend"
		case .kotlin: return "fun main() {\n    val message: String = \"Hello\"\n    println(message)\n}"
		case .dart: return "void main() {\n  final message = \"Hello\";\n  print(message);\n}"
		case .lua: return "-- A greeting\nlocal function greet(name)\n  print(\"Hello, \" .. name)\nend"
		case .perl: return "# A greeting\nmy $name = \"world\";\nprint \"Hello, $name\";"
		case .r: return "# A small data set\nvalues <- c(1, 2, 3)\nprint(mean(values))"
		case .scala: return "object Greeting {\n  def main(args: Array[String]): Unit = {\n    println(\"Hello\")\n  }\n}"
		case .powershell: return "# A greeting\n$name = \"world\"\nWrite-Host \"Hello, $name\""
		case .dockerfile: return "# Build a service\nFROM alpine:3\nWORKDIR /app\nCOPY . .\nCMD [\"sh\"]"
		case .makefile: return "# Build the app\n.PHONY: build\nbuild:\n\techo \"Hello\""
		case .ini: return "# Application settings\n[editor]\ntheme=Dracula\ntab_size=4"
		case .diff: return "diff --git a/note.txt b/note.txt\n--- a/note.txt\n+++ b/note.txt\n@@ -1 +1 @@\n-old\n+new"
		case .csv: return "name,count\n\"NeoNoto\",42"
		case .graphql: return "# Fetch notes\nquery Notes {\n  notes(limit: 42) { title }\n}"
		case .protobuf: return "syntax = \"proto3\";\nmessage Note {\n  string title = 1;\n}"
		case .terraform: return "# A local setting\nvariable \"name\" {\n  type = string\n  default = \"NeoNoto\"\n}"
		case .assembly: return "; A register value\nsection .text\nmov eax, 42\nret"
		case .latex: return "% A short document\n\\documentclass{article}\n\\begin{document}\nHello\n\\end{document}"
		case .shell: return "# A small greeting\nname=\"world\"\nif [ -n \"$name\" ]; then\n  echo \"Hello, $name\"\nfi"
		}
	}
}

enum SyntaxTokenKind: String, CaseIterable
{
	case comment, string, keyword, number, function, type

	func color(in palette: SyntaxPalette) -> NSColor
	{
		switch self {
		case .comment: return palette.comment
		case .string: return palette.string
		case .keyword: return palette.keyword
		case .number: return palette.number
		case .function: return palette.function
		case .type: return palette.type
		}
	}
}

struct SyntaxToken
{
	let range: NSRange
	let kind: SyntaxTokenKind
}

enum SyntaxHighlighter
{
	// Bound the background work and temporary-attribute count for very large plain-text files.
	static let maximumUTF16Length = 1_000_000

	static func tokens(in text: String, language: EditorLanguage) -> [SyntaxToken]
	{
		guard language != .plainText, text.utf16.count <= maximumUTF16Length,
			let expression = expression(for: language) else { return [] }
		let range = NSRange(text.startIndex..., in: text)
		var tokens: [SyntaxToken] = []
		autoreleasepool {
			expression.enumerateMatches(in: text, options: [], range: range) { match, _, _ in
				guard let match = match else { return }
				for kind in SyntaxTokenKind.allCases {
					let matchedRange = match.range(withName: kind.rawValue)
					if matchedRange.location != NSNotFound {
						tokens.append(SyntaxToken(range: matchedRange, kind: kind))
						return
					}
				}
			}
		}
		return tokens
	}

	private static let expressionsLock = NSLock()
	private static var cachedExpressions: [EditorLanguage: NSRegularExpression] = [:]

	private static func expression(for language: EditorLanguage) -> NSRegularExpression?
	{
		guard language != .plainText else { return nil }
		expressionsLock.lock()
		if let existing = cachedExpressions[language] {
			expressionsLock.unlock()
			return existing
		}
		expressionsLock.unlock()

		let rules = patterns(for: language)
		let branches = SyntaxTokenKind.allCases.compactMap { kind -> String? in
			let alternatives = rules.filter { $0.0 == kind }.map { $0.1 }
			guard !alternatives.isEmpty else { return nil }
			return "(?<\(kind.rawValue)>" + alternatives.joined(separator: "|") + ")"
		}
		let insensitive: Set<EditorLanguage> = [.sql, .powershell, .assembly, .yaml, .ini]
		guard let compiled = try? NSRegularExpression(
			pattern: branches.joined(separator: "|"),
			options: insensitive.contains(language) ? [.caseInsensitive] : []
		) else { return nil }

		expressionsLock.lock()
		cachedExpressions[language] = compiled
		expressionsLock.unlock()
		return compiled
	}

	private static func patterns(for language: EditorLanguage) -> [(SyntaxTokenKind, String)]
	{
		if language == .diff {
			return [
				(.keyword, #"(?m)^(?:diff |index |@@)[^\n]*"#),
				(.string, #"(?m)^\+[^\n]*"#),
				(.comment, #"(?m)^-[^\n]*"#)
			]
		}
		if language == .markdown {
			return [
				(.string, #"(?m)^\s*```[^\n]*\n(?s:.*?)^\s*```[^\n]*$|`[^`\n]+`"#),
				(.keyword, #"(?m)^ {0,3}#{1,6}\s+[^\n]+|\*\*[^*\n]+\*\*|__[^_\n]+__"#),
				(.function, #"\[[^\]\n]+\]\([^\)\n]+\)"#),
				(.comment, #"(?m)^\s*>[^\n]*"#)
			]
		}
		if language == .html || language == .xml {
			return [
				(.comment, #"<!--(?s:.*?)-->"#),
				(.string, #""[^"]*"|'[^']*'"#),
				(.keyword, #"</?[A-Za-z][\w:-]*|/?>"#),
				(.type, #"[\w:-]+(?=\s*=)"#)
			]
		}
		var patterns: [(SyntaxTokenKind, String)] = []
		switch language {
		case .python, .shell, .ruby, .perl, .r, .powershell, .yaml, .toml, .ini, .dockerfile, .makefile, .terraform, .graphql:
			patterns.append((.comment, #"#[^\n]*"#))
		case .sql, .lua:
			patterns.append((.comment, language == .lua ? #"--\[\[(?s:.*?)\]\]|--[^\n]*"# : #"--[^\n]*|/\*(?s:.*?)\*/"#))
		case .assembly:
			patterns.append((.comment, #";[^\n]*"#))
		case .latex:
			patterns.append((.comment, #"(?<!\\)%[^\n]*"#))
		case .csv: break
		default:
			patterns.append((.comment, #"/\*(?s:.*?)\*/|//[^\n]*"#))
		}
		if language == .python {
			patterns.append((.string, "\"\"\"(?s:.*?)\"\"\"|'''(?s:.*?)'''"))
		}
		patterns.append((.string, #""(?:\\[\s\S]|[^"\\])*"|'(?:\\[\s\S]|[^'\\])*'|`(?:\\[\s\S]|[^`\\])*`"#))
		let keywords: String
		switch language {
		case .go: keywords = "break case chan const continue default defer else fallthrough for func go goto if import interface map package range return select struct switch type var true false nil"
		case .rust: keywords = "as async await break const continue crate dyn else enum extern false fn for if impl in let loop match mod move mut pub ref return self Self static struct super trait true type unsafe use where while"
		case .yaml: keywords = "true false null yes no on off"
		case .toml, .ini, .terraform: keywords = "true false null variable resource data module output provider terraform locals string number bool"
		case .sql: keywords = "select from where join inner outer left right on as and or not null true false insert into values update set delete create table drop alter index primary key group by order having limit distinct union all case when then else end begin commit rollback"
		case .java: keywords = "abstract assert boolean break byte case catch char class const continue default do double else enum extends final finally float for if implements import instanceof int interface long native new null package private protected public return short static strictfp super switch synchronized this throw throws transient try void volatile while true false"
		case .c, .cpp, .objectiveC: keywords = "alignas auto bool break case catch char class const constexpr continue default delete do double else enum explicit extern false float for friend goto if inline int long namespace new nullptr operator private protected public register return short signed sizeof static struct switch template this throw true try typedef typename union unsigned using virtual void volatile while"
		case .csharp: keywords = "abstract as async await base bool break case catch char checked class const continue decimal default delegate do double else enum event explicit extern false finally fixed float for foreach if implicit in int interface internal is lock long namespace new null object operator out override params private protected public readonly ref return sealed short sizeof stackalloc static string struct switch this throw true try typeof uint ulong unchecked unsafe ushort using var virtual void volatile while yield"
		case .php: keywords = "abstract and array as break callable case catch class clone const continue declare default die do echo else elseif empty endfor endforeach endif endwhile eval exit extends final finally fn for foreach function global if implements include instanceof interface isset list namespace new null or print private protected public require return static switch throw trait true false try unset use var while xor yield"
		case .ruby: keywords = "alias and begin break case class def defined do else elsif end ensure false for if in module next nil not or redo rescue retry return self super then true undef unless until when while yield"
		case .kotlin: keywords = "as break class continue do else false for fun if in interface is null object package return super this throw true try typealias typeof val var when while by catch constructor delegate dynamic field file finally get import init param property receiver set setparam where actual abstract annotation companion const crossinline data enum expect external final infix inline inner internal lateinit noinline open operator out override private protected public reified sealed suspend tailrec vararg"
		case .dart: keywords = "abstract as assert async await break case catch class const continue covariant default deferred do dynamic else enum export extends extension external factory false final finally for Function get hide if implements import in interface is late library mixin new null on operator part required rethrow return set show static super switch sync this throw true try typedef var void while with yield"
		case .lua: keywords = "and break do else elseif end false for function goto if in local nil not or repeat return then true until while"
		case .perl: keywords = "my our local sub use package require if else elsif unless while until for foreach return last next redo eval die print say undef"
		case .r: keywords = "if else repeat while function for in next break TRUE FALSE NULL NA NaN Inf"
		case .scala: keywords = "abstract case catch class def do else enum export extends false final finally for given if implicit import lazy match new null object opaque override package private protected return sealed super then this throw trait transparent true try type val var while with yield"
		case .powershell: keywords = "begin break catch class continue data do dynamicparam else elseif end enum exit filter finally for foreach from function if in param process return switch throw trap try until using var while"
		case .dockerfile: keywords = "FROM RUN CMD LABEL MAINTAINER EXPOSE ENV ADD COPY ENTRYPOINT VOLUME USER WORKDIR ARG ONBUILD STOPSIGNAL HEALTHCHECK SHELL"
		case .makefile: keywords = "include define endef ifdef ifndef ifeq ifneq else endif override export unexport private vpath"
		case .graphql: keywords = "query mutation subscription fragment on schema scalar type interface union enum input extend directive implements true false null"
		case .protobuf: keywords = "syntax package import option message enum service rpc returns stream repeated optional required oneof reserved map string bytes bool double float int32 int64 uint32 uint64"
		case .assembly: keywords = "mov lea add sub mul div push pop call ret jmp je jne cmp test xor and or nop section global extern db dw dd dq"
		case .latex: keywords = "document article book chapter section"
		case .csv: keywords = "true false"
		case .json: keywords = "true false null"
		case .python: keywords = "and as assert async await break class continue def del elif else except False finally for from global if import in is lambda None nonlocal not or pass raise return True try while with yield"
		case .swift: keywords = "actor any as associatedtype async await break case catch class continue default defer deinit didSet do else enum extension fallthrough false fileprivate final for func get guard if import in indirect init inout internal is isolated lazy let mutating nil nonisolated open operator override private protocol public rethrows return self Self set some static struct subscript super switch throw throws true try typealias var weak where while willSet"
		case .shell: keywords = "if then else elif fi for while in do done case esac function select until time export local readonly return exit break continue"
		case .css: keywords = "important inherit initial unset auto none block flex grid relative absolute fixed solid"
		default: keywords = "abstract as async await break case catch class const constructor continue debugger declare default delete do else enum export extends false finally for from function get if implements import in instanceof interface keyof let namespace new null of private protected public readonly return set static super switch this throw true try type typeof undefined var void while with yield"
		}
		patterns.append((.keyword, "\\b(?:" + keywords.components(separatedBy: " ").joined(separator: "|") + ")\\b"))
		if [.yaml, .toml, .ini, .terraform, .makefile].contains(language) {
			patterns.append((.type, #"(?m)^[ \t]*[\w.\-]+(?=[ \t]*[:=])|\[[^\]\n]+\]"#))
		}
		if language == .latex {
			patterns.append((.function, #"\\[A-Za-z]+\*?"#))
		}
		if language == .powershell || language == .shell || language == .php || language == .perl {
			patterns.append((.type, #"\$\{?\w+\}?"#))
		}
		if language == .c || language == .cpp || language == .objectiveC {
			patterns.append((.keyword, #"(?m)^[ \t]*#[ \t]*\w+|@[A-Za-z]+"#))
		}
		if language == .css {
			patterns.append((.type, #"--?[\w-]+|[\w-]+(?=\s*:)|#[0-9a-fA-F]{3,8}\b"#))
		}
		patterns.append((.number, #"\b(?:0[xX][\da-fA-F]+|\d+(?:\.\d+)?(?:[eE][+-]?\d+)?)\b"#))
		if language != .json {
			patterns.append((.function, #"\b[A-Za-z_$][\w$]*(?=\s*\()"#))
			patterns.append((.type, #"\b[A-Z][\w]*\b"#))
		}
		return patterns
	}
}
