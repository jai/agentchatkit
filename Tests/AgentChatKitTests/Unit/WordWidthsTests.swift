@testable import AgentChatKit
import CoreText
import Foundation
import Testing

/// A column is at least as wide as its widest word, so that no number breaks over two lines.
struct WordWidthsTests {
    private let font = CTFontCreateWithName("Helvetica" as CFString, 17, nil)

    @Test func theWidestWordIsNotAlwaysTheLongest() {
        let words = WordWidths(font)
        #expect(words.widest(in: "iiiiiiii WWW lll") == words.width(of: "WWW"))
        #expect(words.widest(in: "") == 0 && words.widest(in: " \n ") == 0)
    }

    @Test(arguments: ["150,339", "2026-12-30", "AVATAR", "Größe", "日本語", "🙂", "naïve/path.swift"])
    func aWordIsAtLeastAsWideAsItIsDrawn(word: String) {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: word, attributes: [.font: font]))
        let drawn = CTLineGetTypographicBounds(line, nil, nil, nil)
        let width = WordWidths(font).width(of: word[...])
        #expect(width >= drawn - 0.01 && width < drawn * 1.2, "\(width) for \(drawn)")
    }
}
