//
//  Copyright (c) Microsoft Corporation. All rights reserved.
//  Licensed under the MIT License. See LICENSE in the project root for license information.
//

#if canImport(UIKit)
@testable import SwiftStreamingMarkdown
import UIKit
import XCTest

/// Merged prose (one text view for a run of blocks) behaves as one view per block did:
/// selections stay in a block, VoiceOver reads block by block, and text keeps its line breaks.
@MainActor
final class ProseFlowBehaviourTests: XCTestCase {

  private let markdown = """
  ## Owner

  First paragraph with a [link](https://example.com/a).
  Second line after a hard break.

  - Freeze the pipeline
  - [x] Revert the deploy

  1. One
  2. Two
  """

  private func mergedView() async -> ParagraphUIView {
    let document = await MarkdownParserImpl().parse(text: markdown, config: .default)
    guard case .prose(_, let blocks) = BlockSegment.segments(document.renderables).first else {
      XCTFail("expected one prose segment"); return ParagraphUIView(frame: .zero, textContainer: nil)
    }
    XCTAssertEqual(BlockSegment.segments(document.renderables).count, 1)
    let view = ParagraphUIView(frame: CGRect(x: 0, y: 0, width: 390, height: 600), textContainer: nil)
    view.setParagraphContents(ProseFlowBuilder.build(blocks, config: .default), animatedByWord: false)
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 800))
    window.addSubview(view)
    view.layoutIfNeeded()
    return view
  }

  func testBlocksKeepTheirOwnText() async {
    let view = await mergedView()
    let text: NSAttributedString = view.attributedText
    let blocks = ProseBlocks.ranges(in: text).map { (text.string as NSString).substring(with: $0) }
    XCTAssertEqual(blocks, [
      "Owner",
      "First paragraph with a link.\nSecond line after a hard break.",
      "Freeze the pipeline",
      "Revert the deploy",
      "One",
      "Two",
    ])
    XCTAssertFalse(text.string.contains("\u{2028}"))
  }

  func testSelectionStaysInTheBlockItStartedIn() async {
    let view = await mergedView()
    let text = view.attributedText.string as NSString
    let start = text.range(of: "paragraph").location
    let end = NSMaxRange(text.range(of: "Freeze the"))
    view.selectedRange = NSRange(location: start, length: end - start)
    view.textViewDidChangeSelection(view)
    let selected = text.substring(with: view.selectedRange)
    XCTAssertEqual(selected, "paragraph with a link.\nSecond line after a hard break.")

    // Dragging the start handle up keeps the end's block.
    let freeze = text.range(of: "Freeze the pipeline")
    view.selectedRange = freeze
    view.textViewDidChangeSelection(view)
    view.selectedRange = NSRange(location: start, length: NSMaxRange(freeze) - start)
    view.textViewDidChangeSelection(view)
    XCTAssertEqual(text.substring(with: view.selectedRange), "Freeze the pipeline")
  }

  func testVoiceOverReadsBlockByBlock() async {
    let view = await mergedView()
    XCTAssertFalse(view.isAccessibilityElement)
    let elements = (view.accessibilityElements ?? []).compactMap { $0 as? UIAccessibilityElement }
    XCTAssertEqual(elements.map { $0.accessibilityLabel ?? "" }, [
      "Owner",
      "First paragraph with a link.\nSecond line after a hard break.",
      markdownListAccessibilityLabel(for: "Freeze the pipeline", at: 0, length: 2),
      markdownListAccessibilityLabel(for: "Revert the deploy", at: 1, length: 2) + ", " + String.taskListItemChecked,
      markdownListAccessibilityLabel(for: "One", at: 0, length: 2),
      markdownListAccessibilityLabel(for: "Two", at: 1, length: 2),
    ])
    XCTAssertTrue(elements[0].accessibilityTraits.contains(.header))
    XCTAssertFalse(elements[1].accessibilityTraits.contains(.header))
    // Each element sits on its own block, top to bottom.
    let frames = elements.map(\.accessibilityFrameInContainerSpace)
    XCTAssertTrue(frames.allSatisfy { $0.height > 0 })
    XCTAssertEqual(frames.map(\.minY), frames.map(\.minY).sorted())
  }
}
#endif
