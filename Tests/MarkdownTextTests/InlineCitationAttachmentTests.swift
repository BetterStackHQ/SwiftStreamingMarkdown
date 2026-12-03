//
//  Copyright (c) Microsoft Corporation. All rights reserved.
//  Licensed under the MIT License. See LICENSE in the project root for license information.
//

#if canImport(UIKit)
import Foundation
@testable import SwiftStreamingMarkdown
import SwiftUI
import Testing
import UIKit

/// Covers `CitationConfig.citationImage`: the optional per-citation leading icon a host
/// app can composite into the rendered chip. Structural (image geometry), not a snapshot
/// golden — the fork ships no icon assets of its own to snapshot against.
///
/// `@MainActor`: reading `attachment.image`/`.icon` rasterizes the chip, which is confined
/// to the main actor (see `InlineCitationAttachment`), so these tests read it there.
@MainActor
@Suite("InlineCitationAttachment citation-image Tests")
struct InlineCitationAttachmentTests {

  /// Same citation-URL construction `ParagraphViewTests`/`TableViewSnapshotTests` use.
  private func makeCitationData(title: String = "ESPN", destination: String = "http://example.com") -> InlineAttachmentData? {
    let citationURL = "\(destination)?citationMarker=9F742443&citationTitle=\(title)&citationA11yValue=\(title)"
    return CitationCoder.default.decode(linkDestination: citationURL)
  }

  /// A small solid square standing in for a real host-app icon asset.
  private func testIcon(side: CGFloat = 20) -> UIImage {
    UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { _ in
      UIColor.black.setFill()
      UIBezierPath(rect: CGRect(x: 0, y: 0, width: side, height: side)).fill()
    }
  }

  private func makeConfig(
    citationImage: (@MainActor @Sendable (String) -> UIImage?)? = nil
  ) -> MarkdownRenderConfig.CitationConfig {
    .init(font: .systemFont(ofSize: 15), textColor: .black, backgroundColor: .gray, citationImage: citationImage)
  }

  @Test("No citationImage closure leaves the attachment's icon nil")
  func noClosureLeavesIconNil() {
    guard let data = makeCitationData(),
          let attachment = InlineCitationAttachment(citationData: data, citationConfig: makeConfig()) else {
      Issue.record("Failed to build a citation attachment")
      return
    }
    // Rasterize (main thread) so `icon` is resolved; with no closure it stays nil.
    _ = attachment.image
    #expect(attachment.icon == nil)
  }

  @Test("A citationImage closure returning an icon widens the rendered chip without changing its height")
  func iconWidensTheChip() {
    guard let plainData = makeCitationData(), let iconData = makeCitationData(),
          let plain = InlineCitationAttachment(citationData: plainData, citationConfig: makeConfig()),
          let iconized = InlineCitationAttachment(
            citationData: iconData,
            citationConfig: makeConfig(citationImage: { [icon = testIcon()] _ in icon })
          ),
          let plainImage = plain.image, let iconizedImage = iconized.image
    else {
      Issue.record("Failed to build citation attachments")
      return
    }

    #expect(iconized.icon != nil)
    #expect(iconizedImage.size.width > plainImage.size.width, "icon should widen the chip")
    #expect(iconizedImage.size.height == plainImage.size.height, "icon must fit inside the existing line height")
  }

  /// The icon hugs the capsule: its inset from the chip's leading edge equals its inset
  /// from the top and bottom edges, so a round mark sits concentric with the capsule end.
  @Test("A leading icon is inset from the chip's left edge exactly as far as from its top and bottom")
  func iconHugsTheCapsuleEqually() {
    guard let data = makeCitationData(),
          let iconized = InlineCitationAttachment(
            citationData: data,
            citationConfig: makeConfig(citationImage: { [icon = testIcon()] _ in icon })
          ),
          let image = iconized.image, let cg = image.cgImage
    else {
      Issue.record("Failed to build citation attachment")
      return
    }
    // The test icon is a solid black square on a grey chip: its opaque-black bounds are
    // the icon rect, in pixels.
    let width = cg.width, height = cg.height
    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    let space = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
      data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { Issue.record("no bitmap context"); return }
    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
    var minX = width, maxX = -1, minY = height, maxY = -1
    for y in 0..<height {
      for x in 0..<width {
        let i = (y * width + x) * 4
        let isBlack = pixels[i] < 30 && pixels[i + 1] < 30 && pixels[i + 2] < 30 && pixels[i + 3] > 200
        if isBlack {
          minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
        }
      }
    }
    #expect(maxX >= 0, "the black test icon was not drawn")
    let left = minX
    let top = minY
    let bottom = height - 1 - maxY
    // Bitmap rows are top-down here (CGContext.draw flips), so top/bottom are symmetric
    // either way; the leading inset must match them within a pixel of rounding.
    #expect(abs(left - top) <= 1, "left inset \(left)px vs top inset \(top)px")
    #expect(abs(left - bottom) <= 1, "left inset \(left)px vs bottom inset \(bottom)px")
  }

  @Test("A citationImage closure that declines a specific citation renders it exactly like no closure at all")
  func closureReturningNilOptsOutPerCitation() {
    guard let plainData = makeCitationData(), let declinedData = makeCitationData(),
          let plain = InlineCitationAttachment(citationData: plainData, citationConfig: makeConfig()),
          let declined = InlineCitationAttachment(
            citationData: declinedData,
            citationConfig: makeConfig(citationImage: { _ in nil })
          ),
          let plainImage = plain.image, let declinedImage = declined.image
    else {
      Issue.record("Failed to build citation attachments")
      return
    }

    #expect(declined.icon == nil)
    #expect(declinedImage.size == plainImage.size)
  }

  @Test("The citationImage closure receives the citation's decoded destination URL")
  func closureReceivesTheDecodedDestination() {
    guard let data = makeCitationData(title: "Runbook", destination: "https://runbooks.test/incident-42") else {
      Issue.record("Failed to build citation data")
      return
    }
    var received: String?
    let attachment = InlineCitationAttachment(
      citationData: data,
      citationConfig: makeConfig(citationImage: { destination in
        received = destination
        return nil
      })
    )
    // The closure runs as part of the (main-thread) rasterization, on first image access.
    _ = attachment?.image
    #expect(received == data.url.absoluteString)
  }

  // MARK: - Main-thread rasterization invariant

  /// Records how often, and on which thread, the host icon closure ran. `@unchecked
  /// Sendable` because it guards its own state with a lock, so it survives the actor hop
  /// in `buildingOffMainDoesNoRasterization`.
  private final class ThreadRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    private var main: Bool?
    func record() { lock.lock(); count += 1; main = Thread.isMainThread; lock.unlock() }
    var callCount: Int { lock.lock(); defer { lock.unlock() }; return count }
    var ranOnMain: Bool? { lock.lock(); defer { lock.unlock() }; return main }
  }

  /// The crash this fixes came from rasterizing the chip on the parser's background
  /// executor. Building the attachment off the main actor (exactly what `convert` does)
  /// must create no image and must not invoke the host icon closure.
  @Test("Building a citation attachment off the main actor rasterizes nothing")
  func buildingOffMainDoesNoRasterization() async {
    let recorder = ThreadRecorder()
    let citationURL = "http://example.com?citationMarker=9F742443&citationTitle=ESPN&citationA11yValue=ESPN"
    let config = makeConfig(citationImage: { _ in recorder.record(); return nil })

    let attachment = await Task.detached {
      guard let data = CitationCoder.default.decode(linkDestination: citationURL) else {
        return nil as InlineCitationAttachment?
      }
      return InlineCitationAttachment(citationData: data, citationConfig: config)
    }.value

    #expect(attachment != nil)
    #expect(recorder.callCount == 0, "init must not invoke the host icon closure off the main actor")
    #expect(attachment?.icon == nil, "no icon is resolved before the first main-thread draw")
  }

  /// A chip nobody prepared, read on the main thread, still draws (the safety net for hosts
  /// that build a `DocumentView` themselves), and the host icon closure runs on main.
  @Test("Reading the image resolves the icon on the main thread")
  func readingImageRasterizesOnMain() {
    let recorder = ThreadRecorder()
    guard let data = makeCitationData(),
          let attachment = InlineCitationAttachment(
            citationData: data,
            citationConfig: makeConfig(citationImage: { _ in recorder.record(); return nil })
          ) else {
      Issue.record("Failed to build a citation attachment")
      return
    }
    #expect(recorder.callCount == 0, "no rasterization until the image is asked for")

    _ = attachment.image

    #expect(recorder.callCount == 1, "the chip is rasterized exactly once")
    #expect(recorder.ranOnMain == true, "the host icon closure must run on the main thread")
  }

  /// SwiftUI can run layout on a background thread. The chip's image getter used to draw
  /// there behind a main-queue assertion and trapped (iOS app crash 7239187e). Reading an
  /// unprepared chip off the main thread must return no image, draw nothing, and not trap.
  @Test("Reading an unprepared chip off the main thread draws nothing and does not trap")
  func readingUnpreparedOffMainDoesNotTrap() async {
    let recorder = ThreadRecorder()
    guard let data = makeCitationData(),
          let attachment = InlineCitationAttachment(
            citationData: data,
            citationConfig: makeConfig(citationImage: { _ in recorder.record(); return nil })
          ) else {
      Issue.record("Failed to build a citation attachment")
      return
    }
    let box = UncheckedBox(attachment)

    let hadImage = await Task.detached { box.value.image != nil }.value

    #expect(hadImage == false)
    #expect(recorder.callCount == 0, "nothing is drawn off the main thread")
  }

  /// The fix: every chip of a parsed document is drawn on the main actor before the document
  /// is published, so a later layout pass (on any thread) only reads finished bitmaps. Covers
  /// chips in a paragraph, a list item and a table cell.
  @Test("Preparing a parsed document draws every chip, so off-main layout reads finished images")
  func preparedDocumentChipsReadOffMain() async {
    let recorder = ThreadRecorder()
    let chip = { (title: String) in
      "[9F742443](http://example.com?citationMarker=9F742443&citationTitle=\(title)&citationA11yValue=\(title))"
    }
    let text = """
    Prose with \(chip("ESPN")) inline.

    - A list item with \(chip("NFL"))

    | Source | Link |
    | --- | --- |
    | Sports | \(chip("BBC")) |
    """
    let config = MarkdownRenderConfig(
      citationConfig: makeConfig(citationImage: { _ in recorder.record(); return nil })
    )
    let document = await MarkdownParserImpl().parse(text: text, config: config)
    let chips = UncheckedBox(document.citationAttachments)
    #expect(chips.value.count == 3, "one chip each in the paragraph, the list item and the table")
    #expect(recorder.callCount == 0, "parsing draws nothing")

    document.prepareAttachmentsForDisplay()
    #expect(recorder.callCount == 3, "each chip is drawn once, on the main actor")
    #expect(recorder.ranOnMain == true)

    let imagesOffMain = await Task.detached { chips.value.map { $0.image != nil } }.value
    #expect(imagesOffMain == [true, true, true])
    #expect(recorder.callCount == 3, "reading after preparing draws nothing more")
  }

  /// `MarkdownView`'s controller prepares the chips in the same main-actor step that
  /// publishes the parse, so the view never receives an unprepared chip.
  @Test("MarkdownView publishes a parse with its chips already drawn")
  func markdownViewPublishesPreparedChips() async {
    let config = MarkdownRenderConfig(citationConfig: makeConfig())
    let controller = MarkdownViewController(config: config)
    await controller.parse(text: "See [9F742443](http://example.com?citationMarker=9F742443&citationTitle=ESPN&citationA11yValue=ESPN).")

    let chips = UncheckedBox(controller.renderable?.citationAttachments ?? [])
    #expect(chips.value.count == 1)
    let imagesOffMain = await Task.detached { chips.value.map { $0.image != nil } }.value
    #expect(imagesOffMain == [true])
  }

  // MARK: - citationBaselineAdjustment

  @Test("citationBaselineAdjustment defaults to zero")
  func citationBaselineAdjustmentDefaultsToZero() {
    #expect(makeConfig().citationBaselineAdjustment == 0)
    #expect(MarkdownRenderConfig.CitationConfig.default.citationBaselineAdjustment == 0)
  }

  @Test("citationBaselineAdjustment participates in CitationConfig equality and hashing")
  func citationBaselineAdjustmentParticipatesInEquality() {
    let base = makeConfig()
    let adjusted = MarkdownRenderConfig.CitationConfig(
      font: base.font, textColor: base.textColor, backgroundColor: base.backgroundColor,
      citationBaselineAdjustment: -3
    )
    #expect(base != adjusted)
  }
}

/// Carries a non-Sendable test object into a detached task, standing in for SwiftUI handing
/// a view's text to a background layout pass.
private struct UncheckedBox<Value>: @unchecked Sendable {
  let value: Value
  init(_ value: Value) { self.value = value }
}

private extension RenderableDocument {
  /// Every citation chip in the document, in reading order.
  var citationAttachments: [InlineCitationAttachment] {
    renderables.flatMap(\.citationAttachments)
  }
}

private extension MarkdownRenderable {
  var citationAttachments: [InlineCitationAttachment] {
    switch self {
    case .paragraph(_, let content), .heading(_, _, let content):
      return Self.attachments(in: content)
    case .orderedList(_, let items, _), .unorderedList(_, let items, _):
      return items.flatMap { $0.children.flatMap(\.citationAttachments) }
    case .table(_, let headers, let rows, _):
      return (headers + rows.flatMap { $0 }).flatMap(Self.attachments(in:))
    default:
      return []
    }
  }

  static func attachments(in text: NSAttributedString) -> [InlineCitationAttachment] {
    var found: [InlineCitationAttachment] = []
    text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, _, _ in
      if let chip = value as? InlineCitationAttachment { found.append(chip) }
    }
    return found
  }
}
#endif
