import CoreFoundation
import Foundation

struct RubyCell: Identifiable {
    let id: Int
    let base: String
    let ruby: String?
}

/// Cells that must stay on one line, e.g. a word plus its closing punctuation.
struct RubyUnit: Identifiable {
    let id: Int
    var cells: [RubyCell]
}

struct JapaneseReading {
    let lines: [[RubyUnit]]
    let romaji: String
    let hasKanji: Bool
}

/// Readings come from macOS's built-in Japanese tokenizer, so this works offline with every engine.
enum Japanese {
    private static let maxLength = 2000

    static func isKanji(_ c: Character) -> Bool {
        c.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) || (0x3400...0x4DBF).contains($0.value) || $0.value == 0x3005 }
    }

    static func isKana(_ c: Character) -> Bool {
        c.unicodeScalars.allSatisfy { (0x3040...0x30FF).contains($0.value) }
    }

    static func containsKana(_ text: String) -> Bool { text.contains(where: isKana) }

    static func analyze(_ raw: String) -> JapaneseReading? {
        let text = String(raw.prefix(maxLength))
        guard text.contains(where: { isKanji($0) || isKana($0) }) else { return nil }
        var builder = Builder()
        var romajiLines: [String] = []
        for line in text.components(separatedBy: .newlines) {
            romajiLines.append(builder.addLine(line))
        }
        return JapaneseReading(lines: builder.lines,
                               romaji: romajiLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines),
                               hasKanji: text.contains(where: isKanji))
    }

    private static func hiragana(_ s: String) -> String {
        s.applyingTransform(.hiraganaToKatakana, reverse: true) ?? s
    }

    /// Splits a word so furigana sits only above kanji: 食べ物 + たべもの gives 食(た) べ 物(もの).
    static func align(surface: String, reading: String) -> [(String, String?)] {
        var runs: [(text: String, kanji: Bool)] = []
        for c in surface {
            let kanji = !isKana(c)
            if let last = runs.last, last.kanji == kanji { runs[runs.count - 1].text.append(c) } else { runs.append((String(c), kanji)) }
        }
        var rest = Substring(reading)
        var out: [(String, String?)] = []
        for (i, run) in runs.enumerated() {
            if !run.kanji {
                let kana = hiragana(run.text)
                guard rest.hasPrefix(kana) else { return [(surface, reading)] }
                rest = rest.dropFirst(kana.count)
                out.append((run.text, nil))
            } else if i + 1 < runs.count {
                let next = hiragana(runs[i + 1].text)
                let searchStart = rest.index(rest.startIndex, offsetBy: 1, limitedBy: rest.endIndex) ?? rest.endIndex
                guard let found = rest[searchStart...].range(of: next) else { return [(surface, reading)] }
                out.append((run.text, String(rest[..<found.lowerBound])))
                rest = rest[found.lowerBound...]
            } else {
                guard !rest.isEmpty else { return [(surface, reading)] }
                out.append((run.text, String(rest)))
                rest = ""
            }
        }
        return rest.isEmpty ? out : [(surface, reading)]
    }

    private struct Builder {
        var lines: [[RubyUnit]] = []
        private var units: [RubyUnit] = []
        private var nextID = 0
        private static let closing: Set<Character> = ["。", "、", "！", "？", "」", "』", "）", "ー", "ゃ", "ゅ", "ょ", "っ", "ャ", "ュ", "ョ", "ッ", ".", ",", "!", "?", ")"]
        private static let romajiPunctuation: [Character: String] = [
            "。": ".", "、": ",", "！": "!", "？": "?", "：": ":", "（": "(", "）": ")",
            "「": "\"", "」": "\"", "『": "\"", "』": "\"", "・": " ", "　": " ", "〜": "~",
        ]
        private static let particles = ["は": "wa", "へ": "e", "を": "o"]
        /// The tokenizer picks the rarer reading of these everyday words.
        private static let readingOverrides = ["日本": "nihon", "明日": "ashita"]
        private var afterOpeningQuote = false

        mutating func addLine(_ line: String) -> String {
            units = []
            var romaji = ""
            let ns = line as NSString
            let locale = CFLocaleCreate(nil, CFLocaleIdentifier("ja" as CFString))
            let full = CFRange(location: 0, length: ns.length)
            let tokenizer = CFStringTokenizerCreate(nil, line as CFString, full, kCFStringTokenizerUnitWord, locale)
            var position = 0

            while CFStringTokenizerAdvanceToNextToken(tokenizer) != [] {
                let range = CFStringTokenizerGetCurrentTokenRange(tokenizer)
                if range.location > position {
                    addGap(ns.substring(with: NSRange(location: position, length: range.location - position)), romaji: &romaji)
                }
                position = range.location + range.length
                let surface = ns.substring(with: NSRange(location: range.location, length: range.length))
                let latin = CFStringTokenizerCopyCurrentTokenAttribute(tokenizer, kCFStringTokenizerAttributeLatinTranscription) as? String
                addToken(surface, latin: latin, romaji: &romaji)
            }
            if position < ns.length {
                addGap(ns.substring(from: position), romaji: &romaji)
            }
            lines.append(units)
            return romaji
        }

        private mutating func addToken(_ surface: String, latin tokenLatin: String?, romaji: inout String) {
            let latin = Self.readingOverrides[surface] ?? tokenLatin
            let japanese = surface.contains { Japanese.isKanji($0) || Japanese.isKana($0) }
            var word = surface
            if japanese, let latin, !latin.isEmpty {
                word = Self.particles[surface] ?? latin
            }
            if !romaji.isEmpty, !afterOpeningQuote, !romaji.hasSuffix(" "), !romaji.hasSuffix("(") { romaji += " " }
            afterOpeningQuote = false
            romaji += word

            if surface.contains(where: Japanese.isKanji), let latin,
               let reading = latin.applyingTransform(.latinToHiragana, reverse: false), !reading.isEmpty {
                var cells: [RubyCell] = []
                for (base, ruby) in Japanese.align(surface: surface, reading: reading) {
                    if ruby == nil {
                        for chunk in Self.chunks(base) { cells.append(cell(chunk, nil)) }
                    } else {
                        cells.append(cell(base, ruby))
                    }
                }
                units.append(RubyUnit(id: nextUnitID(), cells: cells))
            } else {
                addPlain(surface)
            }
        }

        private mutating func addGap(_ gap: String, romaji: inout String) {
            addPlain(gap)
            for c in gap {
                if c == "「" || c == "『" {
                    if !romaji.isEmpty, !romaji.hasSuffix(" ") { romaji += " " }
                    romaji += "\""
                    afterOpeningQuote = true
                } else if let mapped = Self.romajiPunctuation[c] { romaji += mapped }
                else { romaji.append(c) }
            }
        }

        private mutating func addPlain(_ text: String) {
            for chunk in Self.chunks(text) {
                let c = cell(chunk, nil)
                if let first = chunk.first, Self.closing.contains(first), !units.isEmpty {
                    units[units.count - 1].cells.append(c)
                } else {
                    units.append(RubyUnit(id: nextUnitID(), cells: [c]))
                }
            }
        }

        private mutating func cell(_ base: String, _ ruby: String?) -> RubyCell {
            nextID += 1
            return RubyCell(id: nextID, base: base, ruby: ruby)
        }

        private mutating func nextUnitID() -> Int {
            nextID += 1
            return nextID
        }

        /// Japanese can wrap between any two characters; Latin text wraps between words.
        private static func chunks(_ text: String) -> [String] {
            var out: [String] = []
            var latin = ""
            for c in text {
                if c.isASCII, c != " " {
                    latin.append(c)
                } else if c == " " {
                    latin.append(c)
                    out.append(latin)
                    latin = ""
                } else {
                    if !latin.isEmpty { out.append(latin); latin = "" }
                    out.append(String(c))
                }
            }
            if !latin.isEmpty { out.append(latin) }
            return out
        }
    }
}
