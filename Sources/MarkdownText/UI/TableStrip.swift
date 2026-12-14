//
//  Copyright (c) Microsoft Corporation. All rights reserved.
//  Licensed under the MIT License. See LICENSE in the project root for license information.
//

#if canImport(UIKit)
import os
import UIKit

/// One of `TableGridView`'s strips: a plain layer showing part of the table, and what it shows.
@MainActor
final class TableStrip {
  /// Drawings of one version and frame that may produce no image before the strip stops asking.
  static let maxDrawTries = 3

  let layer = CALayer()
  var drawnVersion = -1
  var drawnFrame = CGRect.null
  var isDrawing = false
  /// The version and frame whose drawings produced no image (no memory for the bitmap), and how
  /// often. After `maxDrawTries` the strip stops asking for that drawing, until the table changes.
  private var failed: (version: Int, frame: CGRect)?
  private(set) var failedTries = 0

  func gaveUp(version: Int, frame: CGRect) -> Bool {
    failed.map { $0.version == version && $0.frame == frame } == true && failedTries >= Self.maxDrawTries
  }

  /// Counts a drawing that produced no image. When that makes the strip give up, logs it and
  /// tells `MarkdownDiagnostics.tableStripGaveUp`, once per give-up.
  func noteFailure(version: Int, frame: CGRect, tableSize: CGSize) {
    let same = failed.map { $0.version == version && $0.frame == frame } == true
    failed = (version, frame)
    failedTries = same ? failedTries + 1 : 1
    guard failedTries == Self.maxDrawTries else { return }
    Self.log.error("Table strip at \(frame.debugDescription, privacy: .public) drew no image in \(Self.maxDrawTries) tries; blank until the table changes")
    MarkdownDiagnostics.tableStripGaveUp?(.init(stripSize: frame.size, tableSize: tableSize, tries: Self.maxDrawTries))
  }

  private static let log = Logger(subsystem: "SwiftStreamingMarkdown", category: "TableGridView")
}
#endif
