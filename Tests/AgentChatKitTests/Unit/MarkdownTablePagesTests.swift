@testable import AgentChatKit
import CoreGraphics
import Testing

/// A page of a wide table holds whole columns only. On Jai's phone an edge cut "150,339" to "150,33", and nothing said
/// that the table went on (Agent Pager 2.7.2, 30 Dec 2026).
struct MarkdownTablePagesTests {
    private typealias Column = MarkdownTablePages.Column

    private static let phone: CGFloat = 326

    @Test func withRoomForAllEachColumnGetsWhatItWants() {
        let pages = MarkdownTablePages([Column(wanted: 120, needed: 80), Column(wanted: 60, needed: 60)], room: Self.phone)
        #expect(pages.count == 1)
        #expect(pages.places == [.init(start: 0, width: 120), .init(start: 120, width: 60)])
    }

    /// Names that take as much as a cell may, and the numbers beside them: 13 points more than the phone has.
    @Test func wordsWrapEarlierSoThatTheNumbersBesideThemFit() {
        let pages = MarkdownTablePages([Column(wanted: 256, needed: 110), Column(wanted: 83, needed: 83)], room: Self.phone)
        #expect(pages.count == 1)
        #expect(pages.places == [.init(start: 0, width: 243), .init(start: 243, width: 83)])
    }

    /// A table gets back the width it asked for, and that can come out a hair smaller.
    @Test func roundingMakesNoSecondPage() {
        let columns = [CGFloat(100.1), 100.1, 100.1].map { Column(wanted: $0, needed: $0) }
        let pages = MarkdownTablePages(columns, room: 300.2)
        #expect(pages.count == 1 && pages.places.map(\.width) == [100.1, 100.1, 100.1])
    }

    @Test func columnsWithoutRoomGoOnTheNextPage() {
        let columns = [CGFloat(110), 90, 90, 90, 60].map { Column(wanted: $0, needed: $0) }
        let pages = MarkdownTablePages(columns, room: Self.phone)
        #expect(pages.count == 2)
        #expect(pages.places.map(\.start) == [0, 110, 200, 326, 416])
        #expect(pages.width == 476)
    }

    @Test func ofAPageSentencesShareWhatTheNumbersLeave() {
        let columns = [Column(wanted: 256, needed: 110), Column(wanted: 256, needed: 110), Column(wanted: 256, needed: 110)]
        let pages = MarkdownTablePages(columns, room: Self.phone)
        #expect(pages.count == 2)
        #expect(pages.places == [
            .init(start: 0, width: 151), .init(start: 151, width: 151), .init(start: 326, width: 256),
        ])
    }

    /// Where a cell may be wider than the place, as in a list in a list, its words wrap to the place.
    @Test func aColumnThatNeedsMoreThanAPageGetsAPage() {
        let columns = [Column(wanted: 256, needed: 256), Column(wanted: 50, needed: 50)]
        let pages = MarkdownTablePages(columns, room: 180)
        #expect(pages.places == [.init(start: 0, width: 156), .init(start: 180, width: 50)])
    }

    @Test func askedWithoutALimitItIsOnePage() {
        let columns = (0..<9).map { _ in Column(wanted: 256, needed: 110) }
        let pages = MarkdownTablePages(columns, room: .infinity)
        #expect(pages.count == 1 && pages.width == 9 * 256)
    }

    @Test(arguments: [CGFloat(200), 326, 398, 700], 1...8)
    func noEdgeCutsAColumn(room: CGFloat, count: Int) {
        var numbers = SystemRandomNumberGenerator()
        for _ in 0..<200 {
            let columns = (0..<count).map { _ in
                let wanted = CGFloat.random(in: 24...256, using: &numbers)
                return Column(wanted: wanted, needed: min(wanted, CGFloat.random(in: 24...170, using: &numbers)))
            }
            let pages = MarkdownTablePages(columns, room: room)
            var end: CGFloat = 0
            for (column, place) in zip(columns, pages.places) {
                let page = (place.start / room).rounded(.down)
                let edge = (page + 1) * room - (pages.count > 1 ? MarkdownTablePages.margin : 0)
                #expect(place.start >= end - 0.01 && place.start + place.width <= edge + 0.51, "\(columns) in \(room)")
                #expect(place.width >= column.needed - 0.01 && place.width <= column.wanted + 0.01, "\(columns) in \(room)")
                end = place.start + place.width
            }
            #expect(pages.places.count == count, "\(columns) in \(room)")
            #expect(pages.count == Int(((end - 0.51) / room).rounded(.up)), "\(columns) in \(room)")
        }
    }
}
