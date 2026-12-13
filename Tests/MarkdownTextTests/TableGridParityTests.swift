//
//  Copyright (c) Microsoft Corporation. All rights reserved.
//  Licensed under the MIT License. See LICENSE in the project root for license information.
//

#if canImport(UIKit)
@testable import SwiftStreamingMarkdown
import SwiftUI
import XCTest

/// The one-view grid (`TableGridMeasurer`) must size every cell as the per-cell grid did: a
/// `Text` in `HStack { Text.frame(maxWidth: .infinity); Spacer() }.padding(12)`, measured by
/// `TableLayout` at its ideal width and at the column's width.
final class TableGridParityTests: XCTestCase {
  private final class Box { var ideal: CGSize = .zero; var heights: [CGFloat: CGFloat] = [:] }

  private struct Probe: Layout {
    let box: Box
    let widths: [CGFloat]
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
      box.ideal = subviews[0].sizeThatFits(.unspecified)
      for width in widths { box.heights[width] = subviews[0].sizeThatFits(.init(width: width, height: nil)).height }
      return box.ideal
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
      subviews[0].place(at: bounds.origin, proposal: .unspecified)
    }
  }

  /// Today's body cell, as `TableView.gridCellViewFor` builds it for a text cell.
  private func cell(_ text: NSAttributedString) -> some View {
    HStack(spacing: 0) {
      Text(AttributedString(text))
        .lineLimit(nil)
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      Spacer()
    }
    .frame(maxHeight: .infinity)
    .padding(12)
  }

  private func strings(size: CGFloat) -> [NSAttributedString] {
    let regular = UIFont.systemFont(ofSize: size)
    let bold = UIFont.systemFont(ofSize: size, weight: .semibold)
    let code = UIFont.monospacedSystemFont(ofSize: size, weight: .regular)
    func s(_ parts: [(String, [NSAttributedString.Key: Any])]) -> NSAttributedString {
      let r = NSMutableAttributedString()
      for (t, a) in parts { r.append(NSAttributedString(string: t, attributes: [.font: regular].merging(a) { $1 })) }
      return r
    }
    return [
      s([("edge-01", [:])]),
      s([("Push Platform", [:])]),
      s([("—", [:])]),
      s([("Pool size", [.font: bold])]),
      s([("max_conns", [.font: code, .foregroundColor: UIColor.systemIndigo])]),
      s([("See the ", [:]), ("runbook", [.link: URL(string: "https://example.com")!, .underlineStyle: NSUnderlineStyle.single.rawValue]), (" for the retry limits", [:])]),
      s([("The connection pool on ", [:]), ("checkout-db", [.font: code]), (" was full for 7 minutes, so new requests waited until the 30 s timeout and then failed with a 500", [:])]),
      s([("ap-southeast-1a", [:])]),
      // As the app's parser builds it: the code run carries a clear dotted underline.
      s([("The connection pool on ", [:]), ("checkout-db", [.font: code, .underlineStyle: NSUnderlineStyle.patternDot.rawValue, .underlineColor: UIColor.clear]), (" was full for 7 minutes, so new requests waited until the 30 s timeout and then failed with a 500", [:])]),
      s([("See the ", [:]), ("runbook", [.font: UIFont.systemFont(ofSize: size + 1), .link: URL(string: "https://example.com")!, .underlineStyle: NSUnderlineStyle.single.rawValue]), (" for the retry limits", [:])]),
      s([("steady after the morning deploy", [:])]),
      s([("41,200", [:])])
    ]
  }

  @MainActor
  func testCellSizesMatchThePerCellGrid() throws {
    let widths: [CGFloat] = [60, 90, 120, 160, 200, 260]
    var report: [String] = []
    var worst: CGFloat = 0
    for size in [13.0, 20.0] as [CGFloat] {
      for text in strings(size: size) {
        let box = Box()
        let renderer = ImageRenderer(content: Probe(box: box, widths: widths) { cell(text) })
        renderer.scale = UIScreen.main.scale
        _ = renderer.uiImage
        for width in widths {
          let measurer = TableGridMeasurer()
          let grid = measurer.grid(cells: [[text]], attachments: [[false]], columnMaxWidths: [width], fillWidth: 0, showsColumnDividers: false)
          let oldWidth = min(box.ideal.width, width)
          let oldHeight = try XCTUnwrap(box.heights[min(oldWidth, width)] ?? box.heights[width])
          // The column is min(ideal, cap); heights are measured at that column width.
          let measuredOld = oldWidth < width ? box.ideal.height : oldHeight
          let dw = abs(grid.size.width - oldWidth), dh = abs(grid.size.height - measuredOld)
          worst = max(worst, dw, dh)
          if dw > 0.5 || dh > 0.5 {
            report.append("\(size)pt '\(text.string.prefix(24))' cap \(width): old \(oldWidth)x\(measuredOld) new \(grid.size.width)x\(grid.size.height)")
          }
        }
      }
    }
    print("PARITY worst \(worst)\n" + report.joined(separator: "\n"))
    XCTAssert(report.isEmpty, report.joined(separator: "\n"))
  }
}
#endif

#if canImport(UIKit)
final class TableGridMeasurerCacheTests: XCTestCase {
  func testStreamingACellKeepsTheCachesBounded() {
    let measurer = TableGridMeasurer()
    let font = UIFont.systemFont(ofSize: 13)
    let header = [NSAttributedString(string: "Check", attributes: [.font: font]), NSAttributedString(string: "Finding", attributes: [.font: font])]
    let finding = "The connection pool on checkout-db was full for 7 minutes, so new requests waited until the 30 s timeout and then failed"
    var largest = 0
    for end in finding.indices {
      let partial = NSAttributedString(string: String(finding[...end]), attributes: [.font: font])
      let row = [NSAttributedString(string: "Pool size", attributes: [.font: font]), partial]
      _ = measurer.grid(cells: [header, row], attachments: [[false, false], [false, false]], columnMaxWidths: [200, 200], fillWidth: 342, showsColumnDividers: false)
      largest = max(largest, measurer.cachedCount)
    }
    // Four cells, each with a natural size and at most one wrapped height, over two generations.
    XCTAssertLessThanOrEqual(largest, 16)
  }

  func testAValueUsedEveryOtherGenerationStays() {
    var cache = TwoGenerationCache<String, Int>()
    var made = 0
    _ = cache.value(for: "a") { made += 1; return 1 }
    cache.endGeneration()
    _ = cache.value(for: "a") { made += 1; return 1 }
    cache.endGeneration()
    cache.endGeneration()
    XCTAssertEqual(made, 1)
    XCTAssertEqual(cache.count, 0)
  }
}
#endif
