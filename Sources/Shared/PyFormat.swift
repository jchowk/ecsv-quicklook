// PyFormat.swift
// Apply the common subset of Python format specs used as astropy column formats
// (".3e", "8.2f", "{:.4g}", "%.1f", "d", "+.2f", ",d") to a numeric string.
// Returns nil when the spec is not understood, so the raw value is shown instead.

import Foundation

enum PyFormat {
    private static let specRegex = try! NSRegularExpression(
        pattern: #"^([<>^=]?)([+\- ]?)(0?)(\d*)(,?)(?:\.(\d+))?([eEfFgGd%]?)$"#)

    static func apply(_ spec: String, to raw: String) -> String? {
        var s = spec.trimmingCharacters(in: .whitespaces)
        // Accept "{:...}", "{0:...}" and "%..." styles
        if s.hasPrefix("{") && s.hasSuffix("}") {
            s = String(s.dropFirst().dropLast())
            if let colon = s.firstIndex(of: ":") { s = String(s[s.index(after: colon)...]) } else { s = "" }
        } else if s.hasPrefix("%") {
            s = String(s.dropFirst())
            if s.hasSuffix("i") { s = String(s.dropLast()) + "d" }
        }
        let ns = s as NSString
        guard let m = specRegex.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) else { return nil }
        func g(_ i: Int) -> String {
            let r = m.range(at: i)
            return r.location == NSNotFound ? "" : ns.substring(with: r)
        }
        let sign = g(2), zero = g(3), width = g(4), comma = g(5), prec = g(6)
        var type = g(7)
        guard let value = Double(raw.trimmingCharacters(in: .whitespaces)) else { return nil }
        if type.isEmpty { type = prec.isEmpty ? "" : "g" }
        if type.isEmpty && width.isEmpty { return nil }

        var out: String
        switch type {
        case "d":
            guard value.rounded() == value, abs(value) < 9.2e18 else { return nil }
            out = String(Int64(value))
            if comma == "," { out = groupThousands(out) }
        case "%":
            out = String(format: "%.\(prec.isEmpty ? "6" : prec)f%%", value * 100)
        case "":
            out = raw
        default:
            // C printf e/f/g match Python's for finite values (2-digit minimum exponent)
            let p = prec.isEmpty ? "6" : prec
            out = String(format: "%.\(p)\(type)", value)
            if comma == "," && (type == "f" || type == "F") { out = groupThousands(out) }
        }
        if sign == "+" && value >= 0 && !out.hasPrefix("+") { out = "+" + out }
        if sign == " " && value >= 0 { out = " " + out }
        if let w = Int(width), out.count < w {
            out = String(repeating: zero == "0" ? "0" : " ", count: w - out.count) + out
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    private static func groupThousands(_ s: String) -> String {
        let neg = s.hasPrefix("-")
        let body = neg ? String(s.dropFirst()) : s
        let parts = body.split(separator: ".", maxSplits: 1)
        var intPart = String(parts[0])
        var grouped = ""
        while intPart.count > 3 {
            grouped = "," + intPart.suffix(3) + grouped
            intPart = String(intPart.dropLast(3))
        }
        grouped = intPart + grouped
        if parts.count > 1 { grouped += "." + parts[1] }
        return (neg ? "-" : "") + grouped
    }
}
