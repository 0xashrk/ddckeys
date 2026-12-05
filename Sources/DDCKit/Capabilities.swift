import Foundation

/// A parsed MCCS capabilities string, e.g. `(prot(monitor)model(X)vcp(10 12 14(01 05))mccs_ver(2.1))`.
public struct Capabilities: Sendable, Equatable {
    public let raw: String
    public let model: String?
    public let mccsVersion: String?
    /// Supported VCP codes; an empty array means continuous or no value list.
    public let codes: [UInt8: [UInt16]]

    public static func parse(_ raw: String) -> Capabilities {
        let fields = topLevelFields(raw)
        func field(_ key: String) -> String? {
            fields.first { $0.key.lowercased() == key }?.value.trimmingCharacters(in: .whitespaces)
        }
        return Capabilities(
            raw: raw,
            model: field("model"),
            mccsVersion: field("mccs_ver"),
            codes: field("vcp").map(parseVCP) ?? [:]
        )
    }

    /// `key(value)` pairs at the top level, with an optional outer pair of parentheses removed.
    static func topLevelFields(_ raw: String) -> [(key: String, value: String)] {
        var text = Substring(raw.trimmingCharacters(in: .whitespacesAndNewlines))
        if text.first == "(", let end = matchingParen(in: text, from: text.startIndex), text.index(after: end) == text.endIndex {
            text = text[text.index(after: text.startIndex)..<end]
        }
        var fields: [(String, String)] = []
        var index = text.startIndex
        while index < text.endIndex {
            guard let open = text[index...].firstIndex(of: "(") else { break }
            guard let close = matchingParen(in: text, from: open) else { break }
            let key = text[index..<open].trimmingCharacters(in: .whitespaces)
            fields.append((key, String(text[text.index(after: open)..<close])))
            index = text.index(after: close)
        }
        return fields
    }

    /// Index of the `)` matching the `(` at `open`, or nil if unbalanced.
    static func matchingParen(in text: Substring, from open: Substring.Index) -> Substring.Index? {
        var depth = 0
        var index = open
        while index < text.endIndex {
            switch text[index] {
            case "(": depth += 1
            case ")":
                depth -= 1
                if depth == 0 { return index }
            default: break
            }
            index = text.index(after: index)
        }
        return nil
    }

    /// Parses `10 12 14(01 05 08) 60(0F 11 )`. Codes are hex; values are hex.
    static func parseVCP(_ text: String) -> [UInt8: [UInt16]] {
        var codes: [UInt8: [UInt16]] = [:]
        let text = Substring(text)
        var index = text.startIndex
        var lastCode: UInt8?
        while index < text.endIndex {
            let char = text[index]
            if char == "(" {
                guard let close = matchingParen(in: text, from: index) else { break }
                if let lastCode {
                    codes[lastCode] = text[text.index(after: index)..<close]
                        .split(whereSeparator: { $0 == " " || $0 == "(" || $0 == ")" })
                        .compactMap { UInt16($0, radix: 16) }
                }
                lastCode = nil
                index = text.index(after: close)
            } else if char.isHexDigit {
                var end = index
                while end < text.endIndex, text[end].isHexDigit { end = text.index(after: end) }
                if let code = UInt8(text[index..<end], radix: 16) {
                    codes[code] = codes[code] ?? []
                    lastCode = code
                } else {
                    lastCode = nil
                }
                index = end
            } else {
                index = text.index(after: index)
            }
        }
        return codes
    }
}
