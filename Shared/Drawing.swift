import SwiftUI

extension Color {
    /// `#rrggbb`, as the hub sends every colour.
    init(hex: String?) {
        var v: UInt64 = 0x8b96a5
        if let h = hex, h.hasPrefix("#"), let n = UInt64(h.dropFirst(), radix: 16) { v = n }
        self.init(red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255)
    }
}

/// Rounded whole, for a figure where a decimal is noise.
func whole(_ v: Double?) -> String {
    guard let v else { return "—" }
    return String(Int(v.rounded()))
}

/// One decimal, and no ".0".
func trim(_ v: Double?) -> String {
    guard let v else { return "—" }
    return v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v)
}
