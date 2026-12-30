#if os(macOS)
@testable import AgentChatKit
import AppKit
import SwiftUI
import Testing

/// The arrow in the header of a table with more columns than there is room for: it says that the table goes on, and goes
/// there.
@MainActor
@Suite(.serialized)
struct MarkdownTableArrowTests {
    private let width: CGFloat = 318

    @Test func itTurnsPageAfterPageAndThenBackToTheFirst() async throws {
        let window = show(columns: 8)
        defer { window.close() }
        let scroll = try #require(window.contentView.flatMap(scrollView(in:)))
        let pages = try Int((#require(scroll.documentView).frame.width / width).rounded())
        #expect(pages > 2)
        for page in 1..<pages {
            try await press("More columns", in: window)
            #expect(await settles(scroll, at: CGFloat(page) * width), "page \(page): \(scroll.documentVisibleRect)")
        }
        try await press("First columns", in: window)
        #expect(await settles(scroll, at: 0), "\(scroll.documentVisibleRect)")
    }

    @Test func aTableThatFitsHasNone() async {
        let window = show(columns: 2)
        defer { window.close() }
        let labels = await soon { self.elements(in: window).isEmpty ? nil : self.elements(in: window).map(\.label) }
        #expect(labels?.contains { $0.contains("150,339") } == true, "\(labels ?? [])")
        #expect(labels?.contains { $0.hasSuffix("columns") } == false, "\(labels ?? [])")
    }

    private func show(columns: Int) -> NSWindow {
        func row(_ cell: String) -> String { "|" + String(repeating: " \(cell) |", count: columns) }
        let source = [row("Requests"), row("---:"), row("150,339"), row("445,299")].joined(separator: "\n")
        let window = NSWindow(
            contentRect: NSRect(x: -3000, y: -3000, width: width, height: 200),
            styleMask: [.borderless], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: MarkdownText(source, isSelectable: false).frame(width: width))
        window.orderFrontRegardless()
        window.contentView?.layoutSubtreeIfNeeded()
        return window
    }

    private func press(_ label: String, in window: NSWindow) async throws {
        let arrow = await soon { self.elements(in: window).first { $0.label == label }?.element }
        _ = try #require(arrow, "no arrow \"\(label)\"").perform(NSSelectorFromString("accessibilityPerformPress"))
    }

    private func settles(_ scroll: NSScrollView, at x: CGFloat) async -> Bool {
        await soon { abs(scroll.documentVisibleRect.minX - x) < 0.5 ? true : nil } ?? false
    }

    /// What `look` finds within three seconds.
    private func soon<Found>(_ look: () -> Found?) async -> Found? {
        let until = ContinuousClock.now + .seconds(3)
        while ContinuousClock.now < until {
            if let found = look() {
                return found
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return look()
    }

    private func scrollView(in view: NSView) -> NSScrollView? {
        view as? NSScrollView ?? view.subviews.lazy.compactMap { self.scrollView(in: $0) }.first
    }

    /// SwiftUI makes its accessibility tree once someone asks the application for it.
    private func elements(in window: NSWindow) -> [(label: String, element: NSObject)] {
        let set = NSSelectorFromString("accessibilitySetValue:forAttribute:")
        _ = NSApplication.shared.perform(set, with: true, with: "AXEnhancedUserInterface")
        return window.contentView.map { elements(in: $0) } ?? []
    }

    private func elements(in element: NSObject) -> [(label: String, element: NSObject)] {
        func value(_ name: String, of object: NSObject) -> Any? {
            let selector = NSSelectorFromString(name)
            return object.responds(to: selector) ? object.perform(selector)?.takeUnretainedValue() : nil
        }
        let children = value("accessibilityChildren", of: element) as? [NSObject] ?? []
        return children.flatMap { child in
            [["accessibilityLabel", "accessibilityValue"].compactMap { value($0, of: child) as? String }.first { !$0.isEmpty }]
                .compactMap(\.self).map { ($0, child) } + elements(in: child)
        }
    }
}
#endif
