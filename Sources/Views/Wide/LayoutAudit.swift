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

    static func schedule() {
        guard enabled else { return }
        Task {
            try? await Task.sleep(for: .seconds(4))
            guard let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { return }
            capture(window)
        }
    }

    /// All coordinates are in the same window, including scrolled cells. Insets are top,left,bottom,right.
    private static func capture(_ window: UIWindow) {
        var lines = [String]()
        var panel: CGRect?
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
                if id == "layout.panel" { panel = f }
            }
            line += " frame=\(numbers(f.minX, f.minY, f.width, f.height)) safe=\(edges(v.safeAreaInsets)) margins=\(edges(v.layoutMargins))"
            if let c = v.next as? UIViewController {
                line += " controller=\(type(of: c)) additional=\(edges(c.additionalSafeAreaInsets))"
            }
            if let s = v as? UIScrollView {
                line += " content=\(edges(s.contentInset)) adjusted=\(edges(s.adjustedContentInset)) size=\(numbers(s.contentSize.width, s.contentSize.height))"
            }
            if let list = v as? UICollectionView { lists.append(list) }
            lines.append(line)
            for child in v.subviews { walk(child, depth: depth + 1) }
        }
        walk(window, depth: 0)
        let root = window.bounds
        let box = panel ?? root
        lines.insert("LAYOUT window=\(numbers(root.width, root.height)) panel=\(panel != nil) box=\(numbers(box.minX, box.width))", at: 0)
        for list in lists where rect(list).intersects(box) {
            let frame = rect(list)
            for cell in list.visibleCells {
                let row = rect(cell), content = rect(cell.contentView)
                lines.append("ROW list=\(numbers(frame.minX, frame.width)) cell=\(numbers(row.minX, row.width)) body=\(numbers(content.minX, content.width)) gaps=\(numbers(row.minX - box.minX, box.maxX - row.maxX))")
            }
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("layout.txt")
        try? lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
    }
}
#endif
