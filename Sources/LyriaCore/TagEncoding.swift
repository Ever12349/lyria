import Foundation

/// Re-decodes tag strings that were stored after a Latin-1 / windows-1252 misread.
public enum TagEncoding {
    /// Leaves the string unchanged when it already contains CJK / kana / hangul,
    /// contains U+FFFD, cannot be mapped back to bytes, or no encoding is clearly correct.
    public static func repair(_ raw: String) -> String {
        if raw.unicodeScalars.contains(where: isReplacement) { return raw }
        if containsCJKKanaHangul(raw) { return raw }
        guard let data = recoverBytes(raw) else { return raw }

        if let utf8 = strictDecode(data, encoding: .utf8), containsCJKKanaHangul(utf8) {
            return utf8
        }

        var successes: [(kind: AsianKind, text: String)] = []
        for encoding in asianEncodings {
            guard let text = strictDecode(data, encoding: encoding.encoding) else { continue }
            guard containsCJKKanaHangul(text) else { continue }
            successes.append((encoding.kind, text))
        }

        if successes.count == 1 {
            return successes[0].text
        }
        if successes.count >= 2, let shiftJIS = successes.first(where: { $0.kind == .shiftJIS }) {
            let othersHaveKana = successes.contains { $0.kind != .shiftJIS && containsHiraganaOrKatakana($0.text) }
            if containsHiraganaOrKatakana(shiftJIS.text), !othersHaveKana {
                return shiftJIS.text
            }
        }
        return raw
    }

    private enum AsianKind {
        case gbk
        case shiftJIS
        case big5
    }

    private struct AsianEncoding {
        var kind: AsianKind
        var encoding: String.Encoding
    }

    private static var asianEncodings: [AsianEncoding] {
        #if os(macOS) || os(iOS) || os(tvOS) || os(watchOS)
        return [
            AsianEncoding(kind: .gbk, encoding: gbk95),
            AsianEncoding(kind: .shiftJIS, encoding: .shiftJIS),
            AsianEncoding(kind: .big5, encoding: big5),
        ]
        #else
        return [
            AsianEncoding(kind: .shiftJIS, encoding: .shiftJIS),
        ]
        #endif
    }

    #if os(macOS) || os(iOS) || os(tvOS) || os(watchOS)
    private static let gbk95 = String.Encoding(
        rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GBK_95.rawValue)
        )
    )
    private static let big5 = String.Encoding(
        rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.big5.rawValue)
        )
    )
    #endif

    private static func recoverBytes(_ text: String) -> Data? {
        var bytes = Data()
        bytes.reserveCapacity(text.unicodeScalars.count)
        for scalar in text.unicodeScalars {
            if scalar.value <= 0xFF {
                bytes.append(UInt8(truncatingIfNeeded: scalar.value))
            } else if let byte = windows1252Byte(for: scalar) {
                bytes.append(byte)
            } else {
                return nil
            }
        }
        return bytes
    }

    /// Official windows-1252 mappings for 0x80...0x9F printables.
    /// Verified against Foundation `String.Encoding.windowsCP1252` on macOS
    /// (undefined 0x81, 0x8D, 0x8F, 0x90, 0x9D decode as nil there).
    private static func windows1252Byte(for scalar: Unicode.Scalar) -> UInt8? {
        switch scalar.value {
        case 0x20AC: return 0x80
        case 0x201A: return 0x82
        case 0x0192: return 0x83
        case 0x201E: return 0x84
        case 0x2026: return 0x85
        case 0x2020: return 0x86
        case 0x2021: return 0x87
        case 0x02C6: return 0x88
        case 0x2030: return 0x89
        case 0x0160: return 0x8A
        case 0x2039: return 0x8B
        case 0x0152: return 0x8C
        case 0x017D: return 0x8E
        case 0x2018: return 0x91
        case 0x2019: return 0x92
        case 0x201C: return 0x93
        case 0x201D: return 0x94
        case 0x2022: return 0x95
        case 0x2013: return 0x96
        case 0x2014: return 0x97
        case 0x02DC: return 0x98
        case 0x2122: return 0x99
        case 0x0161: return 0x9A
        case 0x203A: return 0x9B
        case 0x0153: return 0x9C
        case 0x017E: return 0x9E
        case 0x0178: return 0x9F
        default: return nil
        }
    }

    private static func strictDecode(_ data: Data, encoding: String.Encoding) -> String? {
        guard let text = String(data: data, encoding: encoding) else { return nil }
        if text.unicodeScalars.contains(where: isReplacement) { return nil }
        guard let encoded = text.data(using: encoding, allowLossyConversion: false) else { return nil }
        guard encoded == data else { return nil }
        return text
    }

    private static func containsCJKKanaHangul(_ text: String) -> Bool {
        text.unicodeScalars.contains(where: isCJKKanaHangul)
    }

    private static func containsHiraganaOrKatakana(_ text: String) -> Bool {
        text.unicodeScalars.contains(where: isHiraganaOrKatakana)
    }

    /// Han, fullwidth hiragana/katakana, hangul, and bopomofo.
    /// Halfwidth katakana is excluded: Shift-JIS maps 0xA1...0xDF to those
    /// as single bytes, so GBK/Big5 text routinely "decodes" as halfwidth kana.
    private static func isCJKKanaHangul(_ scalar: Unicode.Scalar) -> Bool {
        let value = scalar.value
        return isHan(value)
            || isHiraganaOrKatakana(scalar)
            || isHangul(value)
            || isBopomofo(value)
    }

    private static func isHiraganaOrKatakana(_ scalar: Unicode.Scalar) -> Bool {
        let value = scalar.value
        return (0x3040...0x309F).contains(value)
            || (0x30A0...0x30FF).contains(value)
            || (0x31F0...0x31FF).contains(value)
    }

    private static func isHan(_ value: UInt32) -> Bool {
        (0x2E80...0x2FDF).contains(value)
            || (0x3400...0x4DBF).contains(value)
            || (0x4E00...0x9FFF).contains(value)
            || (0xF900...0xFAFF).contains(value)
            || (0x20000...0x2CEAF).contains(value)
            || (0x2F800...0x2FA1F).contains(value)
    }

    private static func isHangul(_ value: UInt32) -> Bool {
        (0x1100...0x11FF).contains(value)
            || (0x3130...0x318F).contains(value)
            || (0xAC00...0xD7AF).contains(value)
            || (0xD7B0...0xD7FF).contains(value)
    }

    private static func isBopomofo(_ value: UInt32) -> Bool {
        (0x3100...0x312F).contains(value)
            || (0x31A0...0x31BF).contains(value)
    }

    private static func isReplacement(_ scalar: Unicode.Scalar) -> Bool {
        scalar.value == 0xFFFD
    }
}
