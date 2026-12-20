// ECSVTable.swift
// Reads an ECSV file: splits the "# " YAML header from the data, interprets the column
// definitions, and tokenizes the first `maxRows` data rows. The file is memory-mapped
// so that very large tables can be previewed without reading them fully.

import Foundation

struct ECSVColumn {
    var name: String
    var datatype: String = "string"
    var subtype: String? = nil
    var unit: String? = nil
    var format: String? = nil
    var description: String? = nil
    var meta: YAMLNode? = nil

    var isNumeric: Bool {
        datatype.hasPrefix("float") || datatype.hasPrefix("int") || datatype.hasPrefix("uint")
    }
}

struct ECSVTable {
    var version: String = "?"
    var delimiter: Character = " "
    var columns: [ECSVColumn] = []
    var meta: YAMLNode? = nil          // table-level metadata (omap normalized to map)
    var schema: String? = nil
    var rawHeader: String = ""         // header text with "# " prefixes removed
    var headerError: String? = nil     // set if YAML parsing failed (we still show data)
    var rows: [[String?]] = []         // nil = masked (empty) value
    var totalRows: Int = 0
    var rowsTruncated: Bool { totalRows > rows.count }
}

enum ECSVReadError: Error, CustomStringConvertible {
    case notECSV, unreadable
    var description: String {
        switch self {
        case .notECSV: return "File does not start with '# %ECSV' and is not an ECSV table."
        case .unreadable: return "Could not read file."
        }
    }
}

enum ECSVReader {

    static func read(url: URL, maxRows: Int) throws -> ECSVTable {
        guard let data = try? Data(contentsOf: url, options: .alwaysMapped) else { throw ECSVReadError.unreadable }
        return try read(data: data, maxRows: maxRows)
    }

    static func read(data: Data, maxRows: Int) throws -> ECSVTable {
        var table = ECSVTable()
        var headerLines: [String] = []
        var dataLines: [String] = []
        var namesLine: String? = nil
        var nData = 0

        data.withUnsafeBytes { (buf: UnsafeRawBufferPointer) in
            let bytes = buf.bindMemory(to: UInt8.self)
            let n = bytes.count
            var start = 0
            // Walk line by line. Only lines we need are decoded to String; beyond maxRows
            // we just count newlines (fast, no allocation).
            while start < n {
                var end = start
                while end < n && bytes[end] != 0x0A { end += 1 }
                var lineEnd = end
                if lineEnd > start && bytes[lineEnd - 1] == 0x0D { lineEnd -= 1 } // CRLF
                let isComment = lineEnd > start && bytes[start] == 0x23 // '#'
                if isComment {
                    if namesLine == nil {
                        headerLines.append(String(decoding: UnsafeRawBufferPointer(rebasing: buf[start..<lineEnd]), as: UTF8.self))
                    }
                } else if lineEnd > start {
                    if namesLine == nil {
                        namesLine = String(decoding: UnsafeRawBufferPointer(rebasing: buf[start..<lineEnd]), as: UTF8.self)
                    } else {
                        if nData < maxRows {
                            dataLines.append(String(decoding: UnsafeRawBufferPointer(rebasing: buf[start..<lineEnd]), as: UTF8.self))
                        }
                        nData += 1
                    }
                }
                start = end + 1
            }
        }

        guard let first = headerLines.first, first.hasPrefix("# %ECSV") else { throw ECSVReadError.notECSV }
        table.version = first.replacingOccurrences(of: "# %ECSV", with: "").trimmingCharacters(in: .whitespaces)

        // Strip the leading "# " (or bare "#") from each header line to recover the YAML
        let yamlLines = headerLines.dropFirst().map { line -> String in
            if line.hasPrefix("# ") { return String(line.dropFirst(2)) }
            return String(line.dropFirst(1))
        }
        table.rawHeader = yamlLines.joined(separator: "\n")

        do {
            let root = try MiniYAMLParser.parse(table.rawHeader)
            if let d = root["delimiter"]?.string, let c = d.first { table.delimiter = c }
            table.schema = root["schema"]?.string
            if let m = root["meta"] { table.meta = m.normalizedOMap }
            for item in root["datatype"]?.items ?? [] {
                guard let name = item["name"]?.string else { continue }
                var col = ECSVColumn(name: name)
                col.datatype = item["datatype"]?.string ?? "string"
                col.subtype = item["subtype"]?.string
                col.unit = item["unit"]?.string
                col.format = item["format"]?.string
                col.description = item["description"]?.string
                col.meta = item["meta"]?.normalizedOMap
                table.columns.append(col)
            }
        } catch {
            table.headerError = String(describing: error)
            // Fall back: guess the delimiter from the raw header text
            if table.rawHeader.contains("delimiter: ','") { table.delimiter = "," }
        }

        // The first non-comment line holds the column names; trust it over the header
        // for the column count/order (they must agree in a valid file).
        let names = tokenize(namesLine ?? "", delimiter: table.delimiter).map { $0 ?? "" }
        if table.columns.count != names.count || zip(table.columns, names).contains(where: { $0.name != $1 }) {
            let byName = Dictionary(table.columns.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
            table.columns = names.map { byName[$0] ?? ECSVColumn(name: $0) }
        }

        table.rows = dataLines.map { tokenize($0, delimiter: table.delimiter) }
        table.totalRows = nData
        return table
    }

    /// Split one data line. Quotes follow CSV conventions ("" inside quotes is a literal ").
    /// For the space delimiter, runs of whitespace separate fields. An empty field
    /// (unquoted empty or "") is returned as nil, which ECSV uses for masked values.
    static func tokenize(_ line: String, delimiter: Character) -> [String?] {
        var fields: [String?] = []
        var cur = ""
        var inQuotes = false
        var fieldStarted = false
        let chars = Array(line)
        let spaceDelim = delimiter == " "
        var i = 0

        func finish() {
            fields.append(cur.isEmpty ? nil : cur)
            cur = ""; fieldStarted = false
        }

        while i < chars.count {
            let c = chars[i]
            if inQuotes {
                if c == "\"" {
                    if i + 1 < chars.count && chars[i + 1] == "\"" { cur.append("\""); i += 1 }
                    else { inQuotes = false }
                } else {
                    cur.append(c)
                }
            } else if spaceDelim && (c == " " || c == "\t") {
                if fieldStarted { finish() }
            } else if !spaceDelim && c == delimiter {
                finish()
                fieldStarted = false
            } else if c == "\"" && !fieldStarted {
                inQuotes = true; fieldStarted = true
            } else {
                cur.append(c); fieldStarted = true
            }
            i += 1
        }
        if fieldStarted || !spaceDelim { finish() }
        return fields
    }
}
