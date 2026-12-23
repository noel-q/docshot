import CoreGraphics
import Foundation

/// A colour as the picker shows it: hue in degrees, saturation and value from 0 to 1.
public struct HueShade: Equatable, Sendable {
    public var hue: Double
    public var saturation: Double
    public var value: Double

    public init(hue: Double, saturation: Double, value: Double) {
        self.hue = hue
        self.saturation = saturation
        self.value = value
    }

    public init(_ colour: CodableColor) {
        let (r, g, b) = (colour.red, colour.green, colour.blue)
        let top = max(r, g, b), spread = top - min(r, g, b)
        var hue = 0.0
        if spread > 0 {
            if top == r {
                hue = ((g - b) / spread + 6).truncatingRemainder(dividingBy: 6)
            } else if top == g {
                hue = (b - r) / spread + 2
            } else {
                hue = (r - g) / spread + 4
            }
        }
        self.init(hue: hue * 60, saturation: top == 0 ? 0 : spread / top, value: top)
    }

    public var colour: CodableColor {
        func part(_ n: Double) -> Double {
            let k = (n + hue / 60).truncatingRemainder(dividingBy: 6)
            return value - value * saturation * max(0, min(k, 4 - k, 1))
        }
        return CodableColor(red: part(5), green: part(3), blue: part(1))
    }
}

extension CodableColor {
    /// The colour someone typed, with or without the #, short or long. Nil when it isn't one.
    public init?(hex: String) {
        var digits = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if digits.hasPrefix("#") { digits.removeFirst() }
        guard digits.allSatisfy(\.isHexDigit) else { return nil }
        if digits.count == 3 { digits = digits.map { "\($0)\($0)" }.joined() }
        guard digits.count == 6, let value = Int(digits, radix: 16) else { return nil }
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }

    public init(_ sample: ColorSample) {
        self.init(red: Double(sample.red) / 255, green: Double(sample.green) / 255, blue: Double(sample.blue) / 255)
    }

    /// `#RRGGBB`, the nearest 8-bit colour.
    public var hexString: String {
        func byte(_ part: Double) -> Int { Int((min(max(part, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(red), byte(green), byte(blue))
    }

    /// Whether two colours look the same: equal once rounded to 8 bits.
    public func matches(_ other: CodableColor?) -> Bool {
        other.map { hexString == $0.hexString } ?? false
    }

    /// Black or white, whichever reads better on this colour.
    public var readableInk: CodableColor {
        red * 0.299 + green * 0.587 + blue * 0.114 > 0.6 ? .black : .white
    }
}
