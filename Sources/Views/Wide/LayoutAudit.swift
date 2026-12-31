// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

#if DEBUG
import SwiftUI
import UIKit

/// A passive ruler at the *outside* of the panel. Don't infer its size from the list under test.
struct LayoutMarker: UIViewRepresentable {
    let name: String
    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.accessibilityIdentifier = "layout." + name
        v.isUserInteractionEnabled = false
        v.isAccessibilityElement = false
        return v
    }
    func updateUIView(_ uiView: UIView, context: Context) {}
}

@MainActor
enum LayoutAudit {
    static let enabled = ProcessInfo.processInfo.environment["PUBLIT_LAYOUT"] == "1"

    static let screen = ProcessInfo.processInfo.environment["PUBLIT_LAYOUT_SCREEN"] ?? "plan"
    static let split = ProcessInfo.processInfo.environment["PUBLIT_LAYOUT_SPLIT"] == "1"

    /// All coordinates are in the same window, including scrolled cells. Insets are top,left,bottom,right.
    static func capture(final: Bool) -> Bool {
        guard let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { return false }
        var lines = [String]()
        var markers: [String: CGRect] = [:]
        var lists = [UICollectionView]()
        func rect(_ view: UIView) -> CGRect { view.convert(view.bounds, to: window) }
        func numbers(_ values: CGFloat...) -> String {
            values.map { String(format: "%.1f", Double($0)) }.joined(separator: ",")
        }
        func edges(_ e: UIEdgeInsets) -> String { numbers(e.top, e.left, e.bottom, e.right) }
        func walk(_ v: UIView, depth: Int) {
            guard !v.isHidden, v.alpha > 0 else { return }
            let f = rect(v)
            var line = String(repeating: " ", count: depth) + String(describing: type(of: v))
            if let id = v.accessibilityIdentifier, id.hasPrefix("layout.") {
                line += " " + id
                if f.intersects(window.bounds) { markers[String(id.dropFirst(7))] = f }
            }
            line += " frame=\(numbers(f.minX, f.minY, f.width, f.height)) safe=\(edges(v.safeAreaInsets)) margins=\(edges(v.layoutMargins))"
            if let c = v.next as? UIViewController {
                line += " controller=\(type(of: c)) additional=\(edges(c.additionalSafeAreaInsets))"
            }
            if let s = v as? UIScrollView {
                line += " content=\(edges(s.contentInset)) adjusted=\(edges(s.adjustedContentInset)) size=\(numbers(s.contentSize.width, s.contentSize.height))"
            }
            if let list = v as? UICollectionView {
                if let layout = list.collectionViewLayout as? UICollectionViewCompositionalLayout {
                    line += " reference=\(layout.configuration.contentInsetsReference.rawValue)"
                }
                lists.append(list)
            }
            lines.append(line)
            for child in v.subviews { walk(child, depth: depth + 1) }
        }
        walk(window, depth: 0)
        if let presented = window.rootViewController?.presentedViewController?.view,
           screen == "settings" || screen == "live" {
            lists = lists.filter { $0.isDescendant(of: presented) }
        }
        // A slow first push can still be building the detail at the first sample.
        // Wait for that surface. Always retain a final report if it never appears.
        let expected = ["plan": "journey", "route": "actions", "settings": "settings"]
        if !final, let key = expected[screen], markers[key] == nil { return false }
        let root = window.bounds
        let panel = markers["panel"]
        let column = markers["column"] ?? markers["root"] ?? root
        let box = markers["settings"] ?? markers["guide"] ?? panel ?? column
        var gaps = [[CGFloat]]()
        lines.insert("LAYOUT window=\(numbers(root.width, root.height)) panel=\(panel != nil) box=\(numbers(box.minX, box.width))", at: 0)
        for list in lists where rect(list).intersects(box) {
            let frame = rect(list)
            guard frame.width > box.width / 2, frame.height > box.height / 3 else { continue }

            for cell in list.visibleCells {
                let row = rect(cell), content = rect(cell.contentView)
                if row.height > 8, row.intersects(box), row.width > box.width / 3 {
                    gaps.append([row.minX - box.minX, box.maxX - row.maxX])
                    gaps.append([content.minX - box.minX, box.maxX - content.maxX])
                }
                lines.append("ROW list=\(numbers(frame.minX, frame.width)) cell=\(numbers(row.minX, row.width)) body=\(numbers(content.minX, content.width)) gaps=\(numbers(row.minX - box.minX, box.maxX - row.maxX))")
            }
        }
        let name = ProcessInfo.processInfo.environment["PUBLIT_LAYOUT_ID"] ?? screen
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("layout-\(name).txt")
        try? lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)

        // Publish only numbers to XCTest. Keep the full hierarchy in the simulator artifact.
        let text = LayoutLines.shared.snapshot()
        // The view hierarchy can settle before the first post-transition text draw.
        // Reuse the bounded capture loop. A blank final sample must still fail XCTest.
        if !final && text.count == 0 { return false }
        let report: [String: Any] = [
            "window": [root.width, root.height], "gaps": gaps,
            "frames": markers.mapValues { [$0.minX, $0.minY, $0.width, $0.height] },
            "textCount": text.count, "wraps": text.wraps,
            "rtl": window.effectiveUserInterfaceLayoutDirection == .rightToLeft,
            "ax5": window.traitCollection.preferredContentSizeCategory == .accessibilityExtraExtraExtraLarge
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: report) else { return false }
        let status = UIView(frame: CGRect(x: root.midX, y: root.midY, width: 1, height: 1))
        status.isUserInteractionEnabled = false
        status.isAccessibilityElement = true
        status.accessibilityIdentifier = "layout.ready"
        status.accessibilityLabel = String(decoding: data, as: UTF8.self)
        let host = window.rootViewController?.presentedViewController?.view ?? window
        status.center = CGPoint(x: host.bounds.midX, y: host.bounds.midY)
        host.addSubview(status)
        return true
    }
}

/// Count the glyphs SwiftUI actually draws. Unlike height/width heuristics this also
/// detects a narrow caption next to a large title, and works in right-to-left runs.
private final class LayoutLines: @unchecked Sendable {
    static let shared = LayoutLines()
    private let lock = NSLock()
    private var count = 0
    private var wraps = Set<[Int]>()

    func record(_ lengths: [Int]) {
        lock.lock()
        defer { lock.unlock() }
        count += 1
        var short = 0, singles = 0
        for n in lengths {
            singles = n == 1 ? singles + 1 : 0
            short = (1...2).contains(n) ? short + 1 : 0
            if singles >= 3 || short >= 4 { wraps.insert(lengths) }
        }
    }

    func snapshot() -> (count: Int, wraps: [[Int]]) {
        lock.lock()
        defer { lock.unlock() }
        return (count, Array(wraps))
    }
}

@available(iOS 18, *)
struct AuditRendering: ViewModifier {
    var guide = false
    @State private var settled = false
    func body(content: Content) -> some View {
        content.textRenderer(AuditTextRenderer(record: settled))
            .task {
                guard (LayoutAudit.screen == "live") == guide else { return }
                // Ignore the splash and intermediate frames during the initial push.
                do {
                    try await Task.sleep(for: .milliseconds(2400))
                    settled = true
                    try await Task.sleep(for: .milliseconds(600))
                    for attempt in 0...10 {
                        if LayoutAudit.capture(final: attempt == 10) { return }
                        try await Task.sleep(for: .milliseconds(500))
                    }
                } catch { return }
            }
    }
}

struct GuideAudit: ViewModifier {
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 18, *), LayoutAudit.enabled, LayoutAudit.screen == "live" {
            content.modifier(AuditRendering(guide: true))
        } else {
            content
        }
    }
}

@available(iOS 18, *)
private struct AuditTextRenderer: TextRenderer {
    let record: Bool
    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        if record { LayoutLines.shared.record(layout.map { $0.reduce(0) { $0 + $1.count } }) }
        for line in layout { context.draw(line) }
    }
}
#endif
