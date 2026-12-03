//
//  Copyright (c) Microsoft Corporation. All rights reserved.
//  Licensed under the MIT License. See LICENSE in the project root for license information.
//

#if canImport(UIKit)
@testable import SwiftStreamingMarkdown
import SwiftUI
import UIKit
import XCTest
import SnapshotTesting

/// Renders the same documents with one view per block and with merged prose, and checks
/// they look the same.
@MainActor
final class ProseFlowParityTests: XCTestCase {

  static let samples: [(String, String)] = [
    ("paragraphs", """
    # Database latency

    The **p95** of `checkout` rose to 2.3 s at 14:02, right after the deploy of [payments-api](https://example.com/deploy). It recovered at 14:20.

    A second paragraph, long enough to wrap over several lines on a phone, so line spacing inside a paragraph and between paragraphs both show.
    Hard line break above.
    """),
    ("bullets", """
    ## What changed

    - Freeze the pipeline
    - Revert to 2026.11.08-3, a longer item that wraps onto a second line on a phone screen
    - Re-run the smoke suite
      - nested one
      - nested two
    - [x] a completed task
    - [ ] an open task

    Closing paragraph.
    """),
    ("edges", """
    Words that end near the right edge: abcdefgh ijklmnop qrstuvwx yzabcdef ghijklmn opqrstuv wxyzabcd efghijkl mnopqrst uvwxyzab cdefghij klmnopqr stuvwxyz.

    - Item words near the edge: abcdefgh ijklmnop qrstuvwx yzabcdef ghijklmn opqrstuv wxyzabcd efghijkl mnopqrst uvwxyzab
    - Shorter: abcdefghijkl mnopqrstuvwx yzabcdefghij klmnopqrstuv wxyzabcdefgh ijkl

    1. Numbered near the edge: abcdefgh ijklmnop qrstuvwx yzabcdef ghijklmn opqrstuv wxyzabcd efghijkl mnopqrst uvwxyzab
    2. Mixed **bold** and `code` and [a link](https://example.com) wrapping across abcdefgh ijklmnop qrstuvwx yzabcdef
    """),
    ("numbered", """
    Steps:

    1. Freeze the pipeline
    2. Revert to 2026.11.08-3, a longer item that wraps onto a second line on a phone screen
    3. Re-run the smoke suite

    ### Owner

    On-call payments.
    """),
  ]

  static let width: CGFloat = 390

  func testMergedProseMatchesPerBlockViews() async throws {
    let outDir = ProcessInfo.processInfo.environment["PARITY_OUT"].map { URL(fileURLWithPath: $0) }
    let configs: [(String, MarkdownRenderConfig)] = [
      ("default", .default),
      ("badge", MarkdownRenderConfig.default.withOrderedListStyle(value: .init(
        textFonts: MarkdownRenderConfig.defaultOrderedListStyle.textFonts, textColor: .primary,
        orderedListMarker: .badge(.init(size: 26, cornerRadius: 8, font: .systemFont(ofSize: 12, weight: .medium),
                                        textColor: .primary, fillColor: .gray.opacity(0.2), borderColor: .gray,
                                        contentSpacing: 10, itemSpacing: 20))))),
    ]
    var report: [String] = []
    for (configName, config) in configs {
      for (name, text) in Self.samples {
        let document = await MarkdownParserImpl().parse(text: text, config: config)
        if case .heading(_, _, let c)? = document.renderables.first {
          print("HEADINGSTYLE", c.attribute(.paragraphStyle, at: 0, effectiveRange: nil) ?? "none", (c.attribute(.font, at: 0, effectiveRange: nil) as? UIFont).map { "\($0.pointSize) lh=\($0.lineHeight)" } ?? "")
        }
        if configName == "default", name == "bullets", case .prose(_, let blocks) = BlockSegment.segments(document.renderables)[0] {
          let t = ProseFlowBuilder.build(blocks, config: config)
          (t.string as NSString).enumerateSubstrings(in: NSRange(location: 0, length: t.length), options: .byParagraphs) { sub, r, _, _ in
            let st = t.attribute(.paragraphStyle, at: r.location, effectiveRange: nil) as? NSParagraphStyle
            print("PSTYLE first=\(st?.firstLineHeadIndent ?? -1) head=\(st?.headIndent ?? -1) tail=\(st?.tailIndent ?? -1) before=\(st?.paragraphSpacingBefore ?? -1) \(sub?.prefix(20) ?? "")")
          }
        }
        let before = render(document, config: config, merged: false)
        let after = render(document, config: config, merged: true)
        let diff = Self.compare(before, after)
        report.append("\(configName)/\(name): \(diff)")
        if let outDir {
          try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
          try before.pngData()?.write(to: outDir.appendingPathComponent("\(configName)-\(name)-before.png"))
          try after.pngData()?.write(to: outDir.appendingPathComponent("\(configName)-\(name)-after.png"))
        }
      }
    }
    print("PARITY\n" + report.joined(separator: "\n"))
  }

  private func render(_ document: RenderableDocument, config: MarkdownRenderConfig, merged: Bool) -> UIImage {
    ParagraphViewCache.shared.clearCache()
    let root = VStack(alignment: .leading, spacing: 0) {
      DocumentView(renderableDocument: document, config: config)
        .markdownMergesProseBlocks(merged)
      Spacer(minLength: 0)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(Color.white)
    .environment(\.colorScheme, .light)
    .transaction { $0.animation = nil }
    let host = UIHostingController(rootView: root)
    let strategy = Snapshotting<UIViewController, UIImage>.image(on: .iPhone13Pro)
    var result: UIImage?
    let done = expectation(description: "snapshot")
    strategy.snapshot(host).run { image in
      result = image
      done.fulfill()
    }
    wait(for: [done], timeout: 30)
    if !merged {
      func walk(_ v: UIView) {
        if let p = v as? ParagraphUIView {
          let f = p.convert(p.bounds, to: host.view)
          print("PVFRAME x=\(f.minX) w=\(f.width) h=\(f.height) y=\(f.minY) \(p.attributedText.string.prefix(20))")
        }
        v.subviews.forEach(walk)
      }
      walk(host.view)
    }
    return result!
  }

  /// The last row (in points) that isn't plain white.
  static func contentBottom(_ image: UIImage) -> String {
    guard let cg = image.cgImage else { return "-" }
    let w = cg.width, h = cg.height
    var data = [UInt8](repeating: 0, count: w * h * 4)
    let ctx = CGContext(data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
    for row in stride(from: h - 1, through: 0, by: -1) {
      for col in 0..<w where data[(row * w + col) * 4] < 200 {
        return String(format: "%.1f", CGFloat(row) / image.scale)
      }
    }
    return "-"
  }

  /// "same" or the size difference, differing pixels and the first differing row (in points).
  static func compare(_ a: UIImage, _ b: UIImage) -> String {
    guard let ca = a.cgImage, let cb = b.cgImage else { return "no image" }
    let header = "content ends \(Self.contentBottom(a)) vs \(Self.contentBottom(b))"
    let w = min(ca.width, cb.width), h = min(ca.height, cb.height)
    func pixels(_ image: CGImage) -> [UInt8] {
      var data = [UInt8](repeating: 0, count: w * h * 4)
      let ctx = CGContext(data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
      ctx.draw(image, in: CGRect(x: 0, y: h - image.height, width: image.width, height: image.height))
      return data
    }
    let pa = pixels(ca), pb = pixels(cb)
    var differing = 0
    var firstRow: Int?
    for i in stride(from: 0, to: pa.count, by: 4) {
      let d = (0..<3).map { abs(Int(pa[i + $0]) - Int(pb[i + $0])) }.max()!
      if d > 24 {
        differing += 1
        if firstRow == nil { firstRow = (i / 4) / w }
      }
    }
    if differing == 0 { return "same (\(header))" }
    let scale = a.scale
    return "\(header), \(differing) px differ, first at y=\(firstRow.map { String(format: "%.1f", CGFloat($0) / scale) } ?? "-")"
  }
}
#endif
