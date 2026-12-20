// ThumbnailProvider.swift
// Finder icon / gallery thumbnail for ECSV files: a white "page" with a miniature table
// (column names, units, the first rows) and an "ECSV" badge.

import AppKit
import QuickLookThumbnailing

@objc(ECSVThumbnailProvider)
final class ECSVThumbnailProvider: QLThumbnailProvider {

    override func provideThumbnail(for request: QLFileThumbnailRequest,
                                   _ handler: @escaping (QLThumbnailReply?, Error?) -> Void) {
        // Page with the US-letter-ish aspect used by document icons, fit inside maximumSize
        let maxSize = request.maximumSize
        let aspect: CGFloat = 0.78
        var size = CGSize(width: maxSize.height * aspect, height: maxSize.height)
        if size.width > maxSize.width { size = CGSize(width: maxSize.width, height: maxSize.width / aspect) }

        // Only a handful of rows can ever be visible, so read very few
        let table = try? ECSVReader.read(url: request.fileURL, maxRows: 40)

        let reply = QLThumbnailReply(contextSize: size, currentContextDrawing: { () -> Bool in
            ThumbnailDrawer.draw(table: table, in: CGRect(origin: .zero, size: size))
            return true
        })
        handler(reply, nil)
    }
}

enum ThumbnailDrawer {

    static func draw(table: ECSVTable?, in rect: CGRect) {
        let w = rect.width, h = rect.height
        let s = w / 256.0                       // design units: drawn for a 256-px-wide page
        let margin = 14 * s

        // Page background
        NSColor.white.setFill()
        NSBezierPath(rect: rect).fill()

        // Header band with "ECSV" badge
        let bandH = 30 * s
        let accent = NSColor(srgbRed: 0.04, green: 0.40, blue: 0.76, alpha: 1)
        accent.setFill()
        NSBezierPath(rect: CGRect(x: 0, y: h - bandH, width: w, height: bandH)).fill()
        let badgeAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 17 * s, weight: .heavy),
            .foregroundColor: NSColor.white,
        ]
        let badge = NSAttributedString(string: "ECSV", attributes: badgeAttrs)
        badge.draw(at: CGPoint(x: margin, y: h - bandH + (bandH - badge.size().height) / 2))

        guard let table, !table.columns.isEmpty else { return }

        // Row/column count, right-aligned in the band
        let nf = NumberFormatter()
        nf.numberStyle = .decimal
        nf.locale = Locale(identifier: "en_US")
        let nRows = nf.string(from: NSNumber(value: table.totalRows)) ?? String(table.totalRows)
        let dims = NSAttributedString(string: "\(nRows) × \(table.columns.count)", attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11 * s, weight: .semibold),
            .foregroundColor: NSColor.white.withAlphaComponent(0.85),
        ])
        dims.draw(at: CGPoint(x: w - margin - dims.size().width, y: h - bandH + (bandH - dims.size().height) / 2))

        // Miniature table: as many columns as fit, each sized to its content
        let fontSize = 8.5 * s
        let mono = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        let monoBold = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .bold)
        let unitFont = NSFont.systemFont(ofSize: fontSize * 0.85)
        let charW = ("0" as NSString).size(withAttributes: [.font: mono]).width
        let lineH = fontSize * 1.45
        let gap = 7 * s
        let maxChars = 11

        func shorten(_ v: String, _ n: Int) -> String {
            v.count <= n ? v : String(v.prefix(max(1, n - 1))) + "…"
        }
        // Display value: apply column format so numbers stay compact
        func display(_ v: String?, _ c: ECSVColumn) -> String {
            guard let v else { return "—" }
            if c.isNumeric, let f = c.format, let fv = PyFormat.apply(f, to: v) { return fv }
            if c.isNumeric, v.count > 8, let d = Double(v) { return String(format: "%.4g", d) }
            return v
        }

        var x = margin
        var cols: [(ECSVColumn, Int, CGFloat)] = []   // column, index, width
        for (j, c) in table.columns.enumerated() {
            var chars = c.name.count
            for row in table.rows.prefix(20) where j < row.count {
                chars = max(chars, display(row[j], c).count)
            }
            chars = min(max(chars, 3), maxChars)
            let cw = CGFloat(chars) * charW
            if x + cw > w - margin && !cols.isEmpty { break }
            cols.append((c, j, cw))
            x += cw + gap
        }

        let tableTop = h - bandH - 8 * s
        let hdrH = lineH * 2

        // Header background and rule
        NSColor(white: 0.93, alpha: 1).setFill()
        NSBezierPath(rect: CGRect(x: 0, y: tableTop - hdrH, width: w, height: hdrH)).fill()

        x = margin
        let dark = NSColor(white: 0.12, alpha: 1)
        let dim = NSColor(white: 0.5, alpha: 1)
        for (c, j, cw) in cols {
            let alignRight = c.isNumeric
            func put(_ text: String, font: NSFont, color: NSColor, y: CGFloat) {
                let a = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
                let tx = alignRight ? x + cw - a.size().width : x
                a.draw(at: CGPoint(x: tx, y: y))
            }
            put(shorten(c.name, maxChars), font: monoBold, color: dark, y: tableTop - lineH)
            if let u = c.unit { put(shorten(u, maxChars + 2), font: unitFont, color: dim, y: tableTop - 2 * lineH + 1 * s) }

            // Data rows until the page bottom
            var y = tableTop - hdrH - lineH
            for (r, row) in table.rows.enumerated() {
                if y < margin * 0.5 { break }
                if r % 2 == 1 && j == cols.first!.1 {
                    NSColor(white: 0.965, alpha: 1).setFill()
                    NSBezierPath(rect: CGRect(x: 0, y: y - 1 * s, width: w, height: lineH)).fill()
                }
                let v: String? = j < row.count ? row[j] : nil
                put(shorten(display(v, c), maxChars), font: mono, color: v == nil ? dim : dark, y: y)
                y -= lineH
            }
            x += cw + gap
        }
    }
}

