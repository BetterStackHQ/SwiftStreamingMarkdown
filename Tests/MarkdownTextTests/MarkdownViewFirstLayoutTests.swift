//
//  Copyright (c) Microsoft Corporation. All rights reserved.
//  Licensed under the MIT License. See LICENSE in the project root for license information.
//

#if canImport(UIKit)
@testable import SwiftStreamingMarkdown
import SwiftUI
import XCTest

/// `MarkdownView`'s first layout, measured before any task has run: with
/// `parsesBeforeFirstLayout` the view has its full height at once; without it, it is laid out
/// empty and grows once its parse task finishes.
@MainActor
final class MarkdownViewFirstLayoutTests: XCTestCase {

  private let markdown = """
  # Checkout latency

  The checkout service returned **500** for 3.1% of requests between 10:02 and 10:09.

  - The pool was full
  - Retries made it worse

  | Host | Region | p95 |
  |---|---|---|
  | checkout-01 | eu-west-1a | 812 ms |
  """

  /// The height a hosting controller gives the view in its first layout pass, with no run
  /// loop turn in between, so no `.task` can have run.
  private func firstLayoutHeight(_ view: MarkdownView) -> CGFloat {
    let host = UIHostingController(rootView: view.frame(width: 320))
    return host.sizeThatFits(in: CGSize(width: 320, height: CGFloat.greatestFiniteMagnitude)).height
  }

  func testParsesBeforeFirstLayoutHasItsFullHeightAtOnce() {
    let height = firstLayoutHeight(MarkdownView(text: markdown, parsesBeforeFirstLayout: true))
    XCTAssertGreaterThan(height, 100, "the heading, paragraph, list and table are all there in the first layout")
  }

  func testByDefaultTheFirstLayoutIsEmpty() {
    // What `parsesBeforeFirstLayout` exists for: the default view grows later.
    let height = firstLayoutHeight(MarkdownView(text: markdown))
    XCTAssertLessThan(height, 10)
  }

  func testTheDocumentIsThereAtCreationAndTheFirstTaskKeepsIt() async {
    let controller = MarkdownViewController(parsingNow: markdown)
    let first = controller.renderable
    XCTAssertNotNil(first)
    await controller.parse(text: markdown)
    XCTAssertEqual(controller.renderable, first)
  }

  func testAChangedTextIsStillParsed() async {
    let controller = MarkdownViewController(parsingNow: markdown)
    await controller.parse(text: "Just one line.")
    XCTAssertEqual(controller.renderable?.plainText, "Just one line.")
  }
}
#endif
