// HTMLRenderer.swift
// Turn an ECSVTable into a self-contained HTML page (no JavaScript: Quick Look's
// HTML previews do not run scripts, so interactivity uses <details> and a CSS-only
// checkbox toggle between formatted and raw values).

import Foundation

enum HTMLRenderer {

    static func render(_ t: ECSVTable, fileName: String) -> String {
        var h = ""
        h.reserveCapacity(64 * 1024 + t.rows.count * t.columns.count * 24)
        h += "<!DOCTYPE html><html><head><meta charset=\"utf-8\"><title>\(esc(fileName))</title><style>\(css)</style></head><body>"

        // --- Title and summary line
        let delimName = t.delimiter == " " ? "space" : (t.delimiter == "," ? "comma" : "'\(t.delimiter)'")
        h += "<header><h1>\(esc(fileName))</h1><div class=\"sub\">"
        h += "<span class=\"pill\">ECSV \(esc(t.version))</span>"
        h += "<b>\(fmtInt(t.totalRows))</b> rows &times; <b>\(t.columns.count)</b> columns"
        h += " &middot; \(delimName)-delimited"
        if let s = t.schema { h += " &middot; schema \(esc(s))" }
        h += "</div></header>"

        if let err = t.headerError {
            h += "<div class=\"warn\">Header could not be fully parsed; showing raw YAML. (\(esc(err)))</div>"
        }

        // --- Table metadata
        if let meta = t.meta, case .map(let pairs, _) = meta, !pairs.isEmpty {
            let visible = pairs.filter { $0.0 != "__serialized_columns__" }
            if !visible.isEmpty {
                h += "<details\(visible.count <= 8 ? " open" : "")><summary>Table metadata <span class=\"count\">\(visible.count)</span></summary><div class=\"meta\">"
                h += renderNode(.map(visible, tag: nil))
                h += "</div></details>"
            }
            if let ser = meta["__serialized_columns__"], case .map(let sp, _) = ser {
                h += "<details><summary>Mixin columns <span class=\"count\">\(sp.count)</span></summary><div class=\"meta\">"
                for (name, node) in sp {
                    let cls = node["__class__"]?.string ?? ""
                    h += "<div class=\"mixin\"><code>\(esc(name))</code> &rarr; <span class=\"dim\">\(esc(cls))</span></div>"
                }
                h += "</div></details>"
            }
        }

        // --- Column summary
        let anyDesc = t.columns.contains { $0.description != nil }
        h += "<details\(t.columns.count <= 8 && t.meta == nil ? " open" : "")><summary>Columns <span class=\"count\">\(t.columns.count)</span></summary>"
        h += "<table class=\"cols\"><thead><tr><th>#</th><th>name</th><th>dtype</th><th>unit</th><th>format</th>\(anyDesc ? "<th>description</th>" : "")</tr></thead><tbody>"
        for (i, c) in t.columns.enumerated() {
            let dtype = c.subtype.map { "\(c.datatype) <span class=\"dim\">(\(esc($0)))</span>" } ?? esc(c.datatype)
            h += "<tr><td class=\"dim\">\(i)</td><td><code>\(esc(c.name))</code></td><td>\(dtype)</td>"
            h += "<td>\(esc(c.unit ?? ""))</td><td><code>\(esc(c.format ?? ""))</code></td>"
            if anyDesc { h += "<td>\(esc(c.description ?? ""))</td>" }
            h += "</tr>"
        }
        h += "</tbody></table></details>"

        // --- Raw header
        h += "<details><summary>YAML header</summary><pre class=\"yaml\">\(esc(t.rawHeader))</pre></details>"

        // --- Data table
        let anyFormat = t.columns.contains { $0.format != nil && $0.isNumeric }
        if anyFormat {
            // CSS-only toggle: the checkbox must precede the table as a sibling
            h += "<input type=\"checkbox\" id=\"raw\"><label for=\"raw\" class=\"toggle\">Show raw values (ignore column formats)</label>"
        }
        if t.rowsTruncated {
            h += "<div class=\"note\">Showing the first \(fmtInt(t.rows.count)) of \(fmtInt(t.totalRows)) rows.</div>"
        }
        h += "<div class=\"scroll\"><table class=\"data\"><thead><tr><th class=\"idx\"></th>"
        for c in t.columns {
            let thClass = c.isNumeric ? "n" : "s"
            let tip = [c.datatype, c.description].compactMap { $0 }.joined(separator: " — ")
            h += "<th class=\"\(thClass)\" title=\"\(esc(tip))\"><div class=\"cn\">\(esc(c.name))</div><div class=\"cu\">\(esc(c.unit ?? "\u{00a0}"))</div></th>"
        }
        h += "</tr></thead><tbody>"

        // Per-column rendering decisions, computed once
        let numeric = t.columns.map { $0.isNumeric }
        let isBool = t.columns.map { $0.datatype == "bool" }
        let formats = t.columns.map { $0.isNumeric ? $0.format : nil }

        for (r, row) in t.rows.enumerated() {
            h += "<tr><td class=\"idx\">\(r)</td>"
            for j in 0..<t.columns.count {
                let v: String? = j < row.count ? row[j] : nil
                guard let v else { h += "<td class=\"mask\">&mdash;</td>"; continue }
                var cls = numeric[j] ? "n" : (isBool[j] ? (v == "True" ? "t" : "f") : "s")
                if numeric[j] && (v == "nan" || v == "NaN" || v.hasSuffix("inf")) { cls += " nan" }
                if let f = formats[j], let fv = PyFormat.apply(f, to: v), fv != v {
                    h += "<td class=\"\(cls)\"><span class=\"fv\">\(esc(fv))</span><span class=\"rv\">\(esc(v))</span></td>"
                } else {
                    h += "<td class=\"\(cls)\">\(esc(v))</td>"
                }
            }
            h += "</tr>"
        }
        h += "</tbody></table></div></body></html>"
        return h
    }

    static func renderError(_ message: String, fileName: String, rawText: String?) -> String {
        var h = "<!DOCTYPE html><html><head><meta charset=\"utf-8\"><style>\(css)</style></head><body>"
        h += "<header><h1>\(esc(fileName))</h1></header><div class=\"warn\">\(esc(message))</div>"
        if let rawText { h += "<pre class=\"yaml\">\(esc(rawText))</pre>" }
        return h + "</body></html>"
    }

    // MARK: - Metadata as nested definition lists

    private static func renderNode(_ n: YAMLNode, depth: Int = 0) -> String {
        if depth > 12 { return "&hellip;" }
        switch n {
        case .scalar(let s):
            return "<span class=\"val\">\(esc(s))</span>"
        case .seq(let items, let tag):
            let omap = n.normalizedOMap
            if tag == "!!omap" { return renderNode(omap, depth: depth) }
            // Short lists of scalars inline; otherwise as a bulleted list
            if items.allSatisfy({ $0.string != nil }) && items.count <= 8
                && items.reduce(0, { $0 + ($1.string?.count ?? 0) }) < 120 {
                return "<span class=\"val\">[" + items.map { esc($0.string!) }.joined(separator: ", ") + "]</span>"
            }
            return "<ul>" + items.map { "<li>\(renderNode($0, depth: depth + 1))</li>" }.joined() + "</ul>"
        case .map(let pairs, let tag):
            var s = ""
            if let tag, tag != "!!omap" { s += "<span class=\"tag\">\(esc(tag))</span>" }
            s += "<dl>"
            for (k, v) in pairs {
                s += "<dt>\(esc(k))</dt><dd>\(renderNode(v, depth: depth + 1))</dd>"
            }
            return s + "</dl>"
        }
    }

    // MARK: - Utilities

    static func esc(_ s: String) -> String {
        var o = ""
        o.reserveCapacity(s.utf8.count)
        for c in s {
            switch c {
            case "&": o += "&amp;"
            case "<": o += "&lt;"
            case ">": o += "&gt;"
            case "\"": o += "&quot;"
            default: o.append(c)
            }
        }
        return o
    }

    private static func fmtInt(_ n: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "en_US")
        return f.string(from: NSNumber(value: n)) ?? String(n)
    }

    private static let css = """
    :root { --bg:#fff; --fg:#1d1d1f; --dim:#86868b; --line:#e5e5ea; --stripe:#f7f7f9; --head:#f2f2f5;
            --accent:#0a66c2; --mask:#c7c7cc; --t:#1a7f37; --f:#b42318; --warnbg:#fff4e5; }
    @media (prefers-color-scheme: dark) {
      :root { --bg:#1e1e1e; --fg:#e8e8ed; --dim:#8e8e93; --line:#38383a; --stripe:#242426; --head:#2c2c2e;
              --accent:#64a8ff; --mask:#55555a; --t:#4cc36b; --f:#ff6b5e; --warnbg:#3a2e1a; }
    }
    * { box-sizing:border-box; }
    body { margin:0; padding:14px 18px 24px; background:var(--bg); color:var(--fg);
           font:12px/1.4 -apple-system, "Helvetica Neue", sans-serif; }
    header h1 { font-size:16px; margin:0 0 2px; font-weight:600; word-break:break-all; }
    .sub { color:var(--dim); margin-bottom:10px; }
    .sub b { color:var(--fg); font-weight:600; }
    .pill { display:inline-block; background:var(--accent); color:#fff; border-radius:4px; padding:0 6px;
            margin-right:8px; font-size:11px; font-weight:600; }
    details { border:1px solid var(--line); border-radius:6px; margin:0 0 8px; padding:0 10px; }
    details[open] { padding-bottom:8px; }
    summary { cursor:pointer; padding:6px 0; font-weight:600; }
    .count { color:var(--dim); font-weight:400; margin-left:4px; }
    .dim { color:var(--dim); }
    code, pre, .data td, .cn { font-family: "SF Mono", Menlo, monospace; font-size:11.5px; }
    pre.yaml { margin:0; white-space:pre-wrap; word-break:break-word; color:var(--fg); }
    .meta dl { margin:0; display:grid; grid-template-columns:max-content 1fr; column-gap:14px; row-gap:2px; }
    .meta dt { color:var(--dim); font-family:"SF Mono", Menlo, monospace; font-size:11.5px; }
    .meta dd { margin:0; word-break:break-word; }
    .meta dd dl { padding-left:4px; border-left:2px solid var(--line); padding-left:8px; }
    .meta ul { margin:0; padding-left:16px; }
    .tag { color:var(--dim); font-size:10.5px; display:block; }
    table { border-collapse:collapse; }
    table.cols td, table.cols th { text-align:left; padding:2px 10px 2px 0; border-bottom:1px solid var(--line); vertical-align:top; }
    table.cols th { color:var(--dim); font-weight:500; }
    .note, .warn { margin:6px 0; color:var(--dim); }
    .warn { background:var(--warnbg); color:var(--fg); padding:6px 10px; border-radius:6px; }
    #raw { margin:4px 6px 8px 0; vertical-align:middle; }
    .toggle { color:var(--dim); vertical-align:middle; }
    .scroll { overflow:auto; border:1px solid var(--line); border-radius:6px; max-height:calc(100vh - 40px); }
    table.data { width:max-content; min-width:100%; }
    table.data th { position:sticky; top:0; background:var(--head); z-index:1; text-align:right;
                    padding:4px 10px; border-bottom:1px solid var(--line); font-weight:600; }
    table.data th .cu { color:var(--dim); font-weight:400; font-size:10.5px; }
    table.data td { padding:2px 10px; white-space:nowrap; font-variant-numeric:tabular-nums; }
    table.data tbody tr:nth-child(even) { background:var(--stripe); }
    table.data td.n, table.data td.mask { text-align:right; }
    table.data td.s, table.data th.s { text-align:left; }
    table.data td.t { color:var(--t); text-align:center; }
    table.data td.f { color:var(--f); text-align:center; }
    table.data td.mask { color:var(--mask); }
    table.data td.nan { color:var(--dim); }
    .idx { color:var(--dim); text-align:right; position:sticky; left:0; background:var(--head); }
    th.idx { z-index:2; }
    .rv { display:none; }
    #raw:checked ~ .scroll .rv { display:inline; }
    #raw:checked ~ .scroll .fv { display:none; }
    """
}
