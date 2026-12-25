#if os(macOS)
import AppKit
import SwiftUI

/// One line in the backing string. The range includes its paragraph separator, which has no visible glyph.
struct MarkdownLine {
    var rect: CGRect
    var range: NSRange
    var glyphs: [MarkdownGlyph]
}

struct MarkdownGlyph {
    let offset: Int
    let rect: CGRect
    let link: Bool
}

extension MarkdownSelectionSource {
    var lines: [MarkdownLine] {
        var result: [MarkdownLine] = []
        var offset = 0
        var texts = layouts[...]
        for block in passage.blocks {
            if let index = result.indices.last {
                result[index].range.length += 1
                offset += 1
            }
            if case .listItem(let marker, _) = block.kind {
                guard let layout = texts.popFirst() else { return [] }
                let prefix = layout.lines(for: AttributedString(marker), at: offset)
                result.append(contentsOf: prefix)
                offset += marker.utf16.count + 1
            }
            guard let layout = texts.popFirst() else { return [] }
            var words = layout.lines(for: block.content, at: offset)
            if case .listItem = block.kind, !words.isEmpty, let marker = result.popLast() {
                words[0].rect = marker.rect.union(words[0].rect)
                words[0].glyphs.insert(contentsOf: marker.glyphs, at: 0)
                words[0].range = NSRange(location: marker.range.location, length: NSMaxRange(words[0].range) - marker.range.location)
            }
            result.append(contentsOf: words)
            offset += String(block.content.characters).utf16.count
        }
        guard texts.isEmpty else { return [] }
        return result
    }
}

private extension MarkdownTextLayout {
    func lines(for content: AttributedString, at start: Int) -> [MarkdownLine] {
        let count = String(content.characters).utf16.count
        var links: [Range<Int>] = []
        var position = 0
        for run in content.runs {
            let end = position + String(content[run.range].characters).utf16.count
            if run.link != nil { links.append(position ..< end) }
            position = end
        }
        guard let first = layout.lazy.flatMap({ $0.lazy.flatMap(\.characterIndices) }).min() else { return [] }
        var result: [MarkdownLine] = []
        for line in layout {
            let rect = line.typographicBounds.rect.offsetBy(dx: origin.x, dy: origin.y)
            var glyphs: [MarkdownGlyph] = []
            for run in line {
                for slice in run {
                    guard let index = slice.characterIndices.first else { continue }
                    let offset = first.distance(to: index)
                    guard offset >= 0, offset < count else { continue }
                    let box = slice.typographicBounds.rect.offsetBy(dx: origin.x, dy: origin.y)
                    let linked = links.contains { $0.contains(offset) }
                    glyphs.append(MarkdownGlyph(offset: start + offset, rect: box, link: linked))
                }
            }
            let location = glyphs.map(\.offset).min() ?? start
            if let previous = result.indices.last {
                result[previous].range.length = max(0, location - result[previous].range.location)
            }
            let range = NSRange(location: location, length: max(0, start + count - location))
            result.append(MarkdownLine(rect: rect, range: range, glyphs: glyphs))
        }
        return result
    }
}

/// TextKit owns the selection, word and paragraph boundaries and responder actions. Use the line fragments
/// SwiftUI actually displayed, including their wrapped positions, rather than typesetting a second document.
final class MarkdownTypesetter: NSTypesetter {
    let lines: [MarkdownLine]

    init(lines: [MarkdownLine]) {
        self.lines = lines
        super.init()
    }

    override func layoutCharacters(
        in characterRange: NSRange, for manager: NSLayoutManager, maximumNumberOfLineFragments limit: Int
    ) -> NSRange {
        let empty = NSRange(location: characterRange.location, length: 0)
        guard let container = manager.textContainers.first, let storage = manager.textStorage else { return empty }
        let glyphCount = manager.numberOfGlyphs
        var end = characterRange.location
        for line in lines.lazy.filter({ NSMaxRange($0.range) > characterRange.location }).prefix(limit) {
            let characters = NSIntersectionRange(line.range, NSRange(location: 0, length: storage.length))
            guard characters.length > 0 else { continue }
            let range = manager.glyphRange(forCharacterRange: characters, actualCharacterRange: nil)
            guard range.length > 0, NSMaxRange(range) <= glyphCount else { continue }
            manager.setTextContainer(container, forGlyphRange: range)
            manager.setLineFragmentRect(line.rect, forGlyphRange: range, usedRect: line.rect)
            for glyph in line.glyphs where NSLocationInRange(glyph.offset, characters) {
                let index = manager.glyphIndexForCharacter(at: glyph.offset)
                guard index < glyphCount else { continue }
                let point = CGPoint(x: glyph.rect.minX - line.rect.minX, y: line.rect.height)
                manager.setLocation(point, forStartOfGlyphRange: NSRange(location: index, length: 1))
            }
            end = NSMaxRange(characters)
            if end >= NSMaxRange(characterRange) { break }
        }
        return NSRange(location: characterRange.location, length: end - characterRange.location)
    }
}
#endif
