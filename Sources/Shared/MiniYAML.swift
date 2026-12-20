// MiniYAML.swift
// A small YAML-subset parser, sufficient for the headers astropy writes into ECSV files.
//
// Supported: block mappings and sequences (incl. "- key: value" compact items and
// sequences at the same indent as their parent key), flow mappings/sequences that may
// wrap over several lines, plain / single-quoted / double-quoted scalars (incl. folded
// continuation lines), literal/folded block scalars (| and >), tags (!!omap,
// !astropy.units.Unit, ...) and anchors/aliases (&id001 / *id001).
//
// Anything outside this subset throws; callers fall back to showing the raw header.

import Foundation

indirect enum YAMLNode {
    case scalar(String)
    case seq([YAMLNode], tag: String?)
    case map([(String, YAMLNode)], tag: String?)

    /// Look up a key in a mapping node.
    subscript(key: String) -> YAMLNode? {
        if case .map(let pairs, _) = self { return pairs.first { $0.0 == key }?.1 }
        return nil
    }

    var string: String? {
        if case .scalar(let s) = self { return s }
        return nil
    }

    var items: [YAMLNode]? {
        if case .seq(let a, _) = self { return a }
        return nil
    }

    var tag: String? {
        switch self {
        case .scalar: return nil
        case .seq(_, let t), .map(_, let t): return t
        }
    }

    /// Convert an `!!omap` (sequence of single-key mappings) into an ordered mapping.
    var normalizedOMap: YAMLNode {
        guard case .seq(let items, let tag) = self, tag == "!!omap" else { return self }
        var pairs: [(String, YAMLNode)] = []
        for it in items {
            if case .map(let p, _) = it { pairs.append(contentsOf: p) }
        }
        return .map(pairs, tag: nil)
    }
}

struct YAMLError: Error, CustomStringConvertible {
    let message: String
    let line: Int
    var description: String { "YAML parse error (header line \(line + 1)): \(message)" }
}

final class MiniYAMLParser {
    private var lines: [String]
    private var pos = 0
    private var anchors: [String: YAMLNode] = [:]

    init(text: String) {
        // Drop blank lines and the document start marker
        lines = text.components(separatedBy: "\n").filter {
            let t = $0.trimmingCharacters(in: .whitespaces)
            return !t.isEmpty && t != "---"
        }
    }

    static func parse(_ text: String) throws -> YAMLNode {
        let p = MiniYAMLParser(text: text)
        guard !p.lines.isEmpty else { return .map([], tag: nil) }
        let node = try p.parseBlock(indent: p.indentOf(p.lines[0]))
        if p.pos < p.lines.count { throw YAMLError(message: "unexpected content", line: p.pos) }
        return node
    }

    // MARK: - Helpers

    private func indentOf(_ s: String) -> Int {
        var n = 0
        for c in s { if c == " " { n += 1 } else { break } }
        return n
    }

    private func content(_ s: String) -> Substring { s.drop { $0 == " " } }

    private func isSeqItem(_ c: Substring) -> Bool { c == "-" || c.hasPrefix("- ") }

    /// Find the position of a mapping "key: " separator outside quotes/brackets, if any.
    private func findKeySeparator(_ s: Substring) -> Substring.Index? {
        var inSingle = false, inDouble = false, depth = 0
        var i = s.startIndex
        // A key cannot start with a flow indicator
        if let f = s.first, f == "[" || f == "{" { return nil }
        while i < s.endIndex {
            let c = s[i]
            if inSingle { if c == "'" { inSingle = false } }
            else if inDouble { if c == "\\" { i = s.index(after: i) } else if c == "\"" { inDouble = false } }
            else {
                switch c {
                case "'" where i == s.startIndex: inSingle = true
                case "\"" where i == s.startIndex: inDouble = true
                case "[", "{": depth += 1
                case "]", "}": depth -= 1
                case ":" where depth == 0:
                    let next = s.index(after: i)
                    if next == s.endIndex || s[next] == " " { return i }
                case "#" where i > s.startIndex && s[s.index(before: i)] == " ":
                    return nil // comment begins
                default: break
                }
            }
            if i < s.endIndex { i = s.index(after: i) }
        }
        return nil
    }

    // MARK: - Block structure

    private func parseBlock(indent: Int) throws -> YAMLNode {
        guard pos < lines.count else { return .scalar("") }
        let c = content(lines[pos])
        if isSeqItem(c) { return try parseSeq(indent: indent, tag: nil) }
        if findKeySeparator(c) != nil { return try parseMap(indent: indent, tag: nil) }
        // A bare scalar (possibly multi-line) or flow collection
        let text = String(c)
        pos += 1
        return try parseInlineValue(text, parentIndent: indent - 1)
    }

    private func parseSeq(indent: Int, tag: String?) throws -> YAMLNode {
        var items: [YAMLNode] = []
        while pos < lines.count {
            let line = lines[pos]
            let ind = indentOf(line)
            let c = content(line)
            guard ind == indent, isSeqItem(c) else {
                if ind > indent { throw YAMLError(message: "bad sequence indentation", line: pos) }
                break
            }
            let rest = c.dropFirst(1).drop { $0 == " " }
            if rest.isEmpty {
                // Item value is the following, more-indented block
                pos += 1
                if pos < lines.count, indentOf(lines[pos]) > indent {
                    items.append(try parseBlock(indent: indentOf(lines[pos])))
                } else {
                    items.append(.scalar(""))
                }
            } else if findKeySeparator(rest) != nil {
                // Compact mapping "- key: value": rewrite the dash as spaces and parse a mapping
                let newIndent = line.count - rest.count
                lines[pos] = String(repeating: " ", count: newIndent) + rest
                items.append(try parseMap(indent: newIndent, tag: nil))
            } else {
                pos += 1
                items.append(try parseInlineValue(String(rest), parentIndent: indent))
            }
        }
        return .seq(items, tag: tag)
    }

    private func parseMap(indent: Int, tag: String?) throws -> YAMLNode {
        var pairs: [(String, YAMLNode)] = []
        while pos < lines.count {
            let line = lines[pos]
            let ind = indentOf(line)
            guard ind == indent else {
                if ind > indent { throw YAMLError(message: "bad mapping indentation", line: pos) }
                break
            }
            let c = content(line)
            guard let sep = findKeySeparator(c) else {
                if isSeqItem(c) { break } // belongs to an enclosing same-indent sequence
                throw YAMLError(message: "expected 'key: value'", line: pos)
            }
            let key = unquote(String(c[c.startIndex..<sep]).trimmingCharacters(in: .whitespaces))
            let rest = String(c[c.index(after: sep)...]).trimmingCharacters(in: .whitespaces)
            pos += 1
            pairs.append((key, try parseValue(rest, keyIndent: indent)))
        }
        return .map(pairs, tag: tag)
    }

    /// Parse the value following "key:" (or a tag-only item), which may continue on later lines.
    private func parseValue(_ restIn: String, keyIndent: Int) throws -> YAMLNode {
        var rest = restIn
        var tag: String? = nil
        var anchor: String? = nil
        // Strip leading anchor and tag properties (order may vary)
        while let f = rest.first, f == "&" || f == "!" {
            let word = rest.prefix { $0 != " " }
            if f == "&" { anchor = String(word.dropFirst()) } else { tag = String(word) }
            rest = String(rest.dropFirst(word.count)).trimmingCharacters(in: .whitespaces)
        }
        var node: YAMLNode
        if rest.isEmpty || rest.hasPrefix("#") {
            // Nested block (more indented), or a sequence at the same indent as the key
            if pos < lines.count {
                let ind = indentOf(lines[pos])
                let c = content(lines[pos])
                if ind > keyIndent {
                    node = try parseBlock(indent: ind)
                    if case .seq(let a, _) = node { node = .seq(a, tag: tag) }
                    if case .map(let p, _) = node { node = .map(p, tag: tag) }
                } else if ind == keyIndent && isSeqItem(c) {
                    node = try parseSeq(indent: ind, tag: tag)
                } else {
                    node = .scalar("")
                }
            } else {
                node = .scalar("")
            }
        } else {
            node = try parseInlineValue(rest, parentIndent: keyIndent)
            if let tag {
                if case .seq(let a, _) = node { node = .seq(a, tag: tag) }
                if case .map(let p, _) = node { node = .map(p, tag: tag) }
            }
        }
        if let anchor { anchors[anchor] = node }
        return node
    }

    /// Parse a value that started on an already-consumed line, gathering continuation lines
    /// (more indented than `parentIndent`) for flow collections and wrapped scalars.
    private func parseInlineValue(_ first: String, parentIndent: Int) throws -> YAMLNode {
        var text = first
        if text.hasPrefix("*") {
            let name = String(text.dropFirst()).trimmingCharacters(in: .whitespaces)
            return anchors[name] ?? .scalar("*" + name)
        }
        if text == "|" || text == ">" || text.hasPrefix("|") || text.hasPrefix(">") {
            return .scalar(gatherBlockScalar(folded: text.hasPrefix(">"), parentIndent: parentIndent))
        }
        if text.hasPrefix("{") || text.hasPrefix("[") {
            while !flowBalanced(text) && pos < lines.count && indentOf(lines[pos]) > parentIndent {
                text += " " + lines[pos].trimmingCharacters(in: .whitespaces)
                pos += 1
            }
            var fp = FlowParser(text: text, anchors: anchors)
            return try fp.parseAll(line: pos - 1)
        }
        // Plain or quoted scalar, possibly folded across continuation lines
        if text.hasPrefix("'") || text.hasPrefix("\"") {
            while !quoteClosed(text) && pos < lines.count {
                text += " " + lines[pos].trimmingCharacters(in: .whitespaces)
                pos += 1
            }
            return .scalar(unquote(text))
        }
        while pos < lines.count && indentOf(lines[pos]) > parentIndent {
            let c = content(lines[pos])
            if isSeqItem(c) || findKeySeparator(c) != nil { break }
            text += " " + c.trimmingCharacters(in: .whitespaces)
            pos += 1
        }
        return .scalar(stripComment(text))
    }

    private func gatherBlockScalar(folded: Bool, parentIndent: Int) -> String {
        var out: [String] = []
        var blockIndent: Int? = nil
        while pos < lines.count && indentOf(lines[pos]) > parentIndent {
            let ind = indentOf(lines[pos])
            if blockIndent == nil { blockIndent = ind }
            out.append(String(lines[pos].dropFirst(min(ind, blockIndent!))))
            pos += 1
        }
        return out.joined(separator: folded ? " " : "\n")
    }

    private func flowBalanced(_ s: String) -> Bool {
        var depth = 0, inS = false, inD = false
        var prev: Character = " "
        for c in s {
            if inS { if c == "'" { inS = false } }
            else if inD { if c == "\"" && prev != "\\" { inD = false } }
            else if c == "'" { inS = true }
            else if c == "\"" { inD = true }
            else if c == "[" || c == "{" { depth += 1 }
            else if c == "]" || c == "}" { depth -= 1 }
            prev = c
        }
        return depth <= 0 && !inS && !inD
    }

    private func quoteClosed(_ s: String) -> Bool {
        guard let q = s.first, s.count >= 2 else { return false }
        let body = Array(s.dropFirst())
        var i = 0
        while i < body.count {
            if q == "\"" && body[i] == "\\" { i += 2; continue }
            if body[i] == q {
                if q == "'" && i + 1 < body.count && body[i + 1] == "'" { i += 2; continue }
                return true
            }
            i += 1
        }
        return false
    }

    private func stripComment(_ s: String) -> String {
        if let r = s.range(of: " #") { return String(s[..<r.lowerBound]).trimmingCharacters(in: .whitespaces) }
        return s.trimmingCharacters(in: .whitespaces)
    }
}

/// Remove YAML quoting from a scalar, handling '' and backslash escapes.
func unquote(_ s: String) -> String {
    let t = s.trimmingCharacters(in: .whitespaces)
    guard t.count >= 2, let f = t.first, let l = t.last, f == l, f == "'" || f == "\"" else { return t }
    let body = String(t.dropFirst().dropLast())
    if f == "'" { return body.replacingOccurrences(of: "''", with: "'") }
    var out = ""
    var it = body.makeIterator()
    while let c = it.next() {
        guard c == "\\", let n = it.next() else { out.append(c); continue }
        switch n {
        case "n": out.append("\n")
        case "t": out.append("\t")
        case "\"": out.append("\"")
        case "\\": out.append("\\")
        case " ": out.append(" ")
        default: out.append(n)
        }
    }
    return out
}

/// Recursive-descent parser for single-line YAML flow collections: {a: b, c: [1, 2]}.
struct FlowParser {
    let chars: [Character]
    var i = 0
    let anchors: [String: YAMLNode]

    init(text: String, anchors: [String: YAMLNode]) {
        chars = Array(text)
        self.anchors = anchors
    }

    mutating func parseAll(line: Int) throws -> YAMLNode {
        let n = try parseNode(line: line)
        skipWS()
        if i < chars.count && chars[i] != "#" { throw YAMLError(message: "trailing text after flow collection", line: line) }
        return n
    }

    private mutating func skipWS() { while i < chars.count && chars[i] == " " { i += 1 } }

    private mutating func parseNode(line: Int) throws -> YAMLNode {
        skipWS()
        var tag: String? = nil
        while i < chars.count && (chars[i] == "!" || chars[i] == "&") {
            let start = i
            while i < chars.count && chars[i] != " " && chars[i] != "{" && chars[i] != "[" { i += 1 }
            if chars[start] == "!" { tag = String(chars[start..<i]) }
            skipWS()
        }
        guard i < chars.count else { return .scalar("") }
        switch chars[i] {
        case "{":
            i += 1
            var pairs: [(String, YAMLNode)] = []
            while true {
                skipWS()
                guard i < chars.count else { throw YAMLError(message: "unterminated {", line: line) }
                if chars[i] == "}" { i += 1; break }
                let key = scalarText(stopAt: [":", ",", "}"], isKey: true)
                skipWS()
                var value: YAMLNode = .scalar("")
                if i < chars.count && chars[i] == ":" { i += 1; value = try parseNode(line: line) }
                pairs.append((key, value))
                skipWS()
                if i < chars.count && chars[i] == "," { i += 1 }
            }
            return .map(pairs, tag: tag)
        case "[":
            i += 1
            var items: [YAMLNode] = []
            while true {
                skipWS()
                guard i < chars.count else { throw YAMLError(message: "unterminated [", line: line) }
                if chars[i] == "]" { i += 1; break }
                items.append(try parseNode(line: line))
                skipWS()
                if i < chars.count && chars[i] == "," { i += 1 }
            }
            return .seq(items, tag: tag)
        case "*":
            i += 1
            let name = scalarText(stopAt: [",", "}", "]"], isKey: false)
            return anchors[name] ?? .scalar("*" + name)
        default:
            return .scalar(scalarText(stopAt: [",", "}", "]"], isKey: false))
        }
    }

    /// Read a plain or quoted scalar inside a flow collection.
    private mutating func scalarText(stopAt: Set<Character>, isKey: Bool) -> String {
        skipWS()
        guard i < chars.count else { return "" }
        let q = chars[i]
        if q == "'" || q == "\"" {
            let start = i
            i += 1
            while i < chars.count {
                if q == "\"" && chars[i] == "\\" { i += 2; continue }
                if chars[i] == q {
                    if q == "'" && i + 1 < chars.count && chars[i + 1] == "'" { i += 2; continue }
                    i += 1
                    break
                }
                i += 1
            }
            return unquote(String(chars[start..<min(i, chars.count)]))
        }
        let start = i
        while i < chars.count {
            let c = chars[i]
            // In flow context ':' only separates when followed by space/end (or for keys, any ':')
            if c == ":" {
                let next = i + 1 < chars.count ? chars[i + 1] : " "
                if next == " " || next == "," || next == "}" || next == "]" { break }
            } else if stopAt.contains(c) && c != ":" {
                break
            }
            i += 1
        }
        return String(chars[start..<i]).trimmingCharacters(in: .whitespaces)
    }
}
