//
//  Copyright (c) Microsoft Corporation. All rights reserved.
//  Licensed under the MIT License. See LICENSE in the project root for license information.
//

import CoreGraphics

/// Hooks a host app can set to hear about rendering problems that users would otherwise only
/// see as blank space, for example to report them to its error tracking.
public enum MarkdownDiagnostics {
  /// Called on the main thread when part of a table can't be drawn: a 512-point strip of it
  /// produced no image (no memory for its bitmap) `tries` times in a row and is left blank
  /// until the table changes. Called once per give-up. The package also logs it through
  /// `os.Logger` (subsystem `SwiftStreamingMarkdown`). `nil` by default; set it once at launch.
  @MainActor public static var tableStripGaveUp: (@MainActor (TableStripGiveUp) -> Void)?

  /// A table strip that gave up drawing. Sizes only, no table content.
  public struct TableStripGiveUp: Sendable, Equatable {
    /// The strip's size in points.
    public let stripSize: CGSize
    /// The whole table's size in points.
    public let tableSize: CGSize
    /// How many drawings in a row produced no image.
    public let tries: Int
  }
}
