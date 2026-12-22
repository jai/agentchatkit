#if os(iOS)
@testable import AgentChatKit
import SwiftUI
import Testing
import UIKit

@MainActor
struct SelectableTextAttributesTests {
    @Test func issue184NativeMarkdownPreservesInlineStylesAndLayout() throws {
        let source = "Plain **bold** *italic* `code` ~~strike~~ [link](https://example.test) 🧪"
        let block = try #require(MarkdownBlocks.parse(source).first)
        let native = NativeSelectableText.attributedContent(
            block.content, font: .system(size: 20), fontContext: EnvironmentValues().fontResolutionContext,
            color: .red, lineSpacing: 4, alignment: .right
        )
        #expect(native.string == "Plain bold italic code strike link 🧪")

        let text = native.string as NSString
        func attributes(_ word: String) -> [NSAttributedString.Key: Any] {
            native.attributes(at: text.range(of: word).location, effectiveRange: nil)
        }
        let regular = try #require(attributes("Plain")[.font] as? UIFont)
        let bold = try #require(attributes("bold")[.font] as? UIFont)
        let italic = try #require(attributes("italic")[.font] as? UIFont)
        let code = try #require(attributes("code")[.font] as? UIFont)
        #expect(regular.pointSize == 20)
        #expect(bold.fontDescriptor.symbolicTraits.contains(.traitBold))
        #expect(italic.fontDescriptor.symbolicTraits.contains(.traitItalic))
        #expect(code.fontDescriptor.symbolicTraits.contains(.traitMonoSpace))
        #expect(attributes("strike")[.strikethroughStyle] as? Int == NSUnderlineStyle.single.rawValue)
        #expect(attributes("link")[.link] as? URL == URL(string: "https://example.test"))
        #expect(attributes("Plain")[.foregroundColor] as? UIColor == UIColor(Color.red))
        let style = try #require(attributes("Plain")[.paragraphStyle] as? NSParagraphStyle)
        #expect(style.alignment == .right)
        #expect(style.lineSpacing == 4)
    }
}
#endif
