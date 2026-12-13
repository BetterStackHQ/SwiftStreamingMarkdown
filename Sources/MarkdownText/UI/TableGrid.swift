//
//  Copyright (c) Microsoft Corporation. All rights reserved.
//  Licensed under the MIT License. See LICENSE in the project root for license information.
//

#if canImport(UIKit)
import UIKit

/// A table's geometry, worked out once from its cell strings: the same column widths, row
/// heights and text frames the per-cell SwiftUI grid (`TableLayout` with one `Text` per cell)
/// arrives at, so the table can be drawn by a single view (`TableGridView`).
struct TableGrid {
  struct Cell {
    /// The string as drawn: the cell's runs with the table's text colour where a run has none.
    let text: NSAttributedString
    /// Where the text sits (the cell minus its padding), in the grid's coordinates.
    let textFrame: CGRect
    /// The whole cell, padding included.
    let frame: CGRect
    /// Cells holding attachments (citation chips, LaTeX, images) are not drawn by the grid:
    /// `TableView` places today's `ParagraphView` over them.
    let isAttachment: Bool
    /// "Row r of R, Column c of C", what VoiceOver reads after the text.
    let position: String
  }

  let size: CGSize
  /// Row 0 is the header row.
  let rows: [[Cell]]
  let rowFrames: [CGRect]
  /// Rules between rows and, when the style has them, between columns.
  let borders: [CGRect]
  let headerFrame: CGRect
  /// Right-to-left layout: the first column on the right and text aligned right, as the
  /// per-cell grid lays out under `layoutDirection == .rightToLeft`.
  var rightToLeft = false

  static let empty = TableGrid(size: .zero, rows: [], rowFrames: [], borders: [], headerFrame: .zero)
}
#endif
