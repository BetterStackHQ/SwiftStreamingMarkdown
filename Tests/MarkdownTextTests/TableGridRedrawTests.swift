//
//  Copyright (c) Microsoft Corporation. All rights reserved.
//  Licensed under the MIT License. See LICENSE in the project root for license information.
//

#if canImport(UIKit)
@testable import SwiftStreamingMarkdown
import UIKit
import XCTest

/// Every change to what a table draws must mark its strips for redrawing; a change that draws
/// nothing new must not.
@MainActor
final class TableGridRedrawTests: XCTestCase {
  private let font = UIFont.systemFont(ofSize: 13)

  private func text(_ string: String, color: UIColor = .label) -> NSAttributedString {
    NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color])
  }

  private func grid(_ rows: [[NSAttributedString]], measurer: TableGridMeasurer = TableGridMeasurer(), dividers: Bool = true) -> TableGrid {
    measurer.grid(
      cells: rows, attachments: rows.map { $0.map { _ in false } }, columnMaxWidths: rows[0].map { _ in 200 },
      fillWidth: 342, showsColumnDividers: dividers
    )
  }

  private func view(showing grid: TableGrid, border: UIColor = .separator, header: UIColor = .secondarySystemBackground) -> TableGridUIView {
    let view = TableGridUIView(frame: CGRect(origin: .zero, size: grid.size))
    view.update(grid: grid, borderColor: border, headerBackgroundColor: header)
    return view
  }

  private var rows: [[NSAttributedString]] {
    [[text("Service"), text("p99")], [text("checkout"), text("813 ms")], [text("search"), text("120 ms")]]
  }

  func testTheSameTableRedrawsNothing() {
    let table = grid(rows)
    let view = view(showing: table)
    view.update(grid: table, borderColor: .separator, headerBackgroundColor: .secondarySystemBackground)
    XCTAssertTrue(view.lastInvalidated.isNull)
  }

  func testRightToLeftWithTheSameFramesRedrawsTheWholeTable() {
    let table = grid(rows)
    let view = view(showing: table)
    var flipped = table
    flipped.rightToLeft = true
    view.update(grid: flipped, borderColor: .separator, headerBackgroundColor: .secondarySystemBackground)
    XCTAssertEqual(view.lastInvalidated, CGRect(origin: .zero, size: table.size))
  }

  func testABorderColourChangeRedrawsTheWholeTable() {
    let table = grid(rows)
    let view = view(showing: table)
    view.update(grid: table, borderColor: .systemRed, headerBackgroundColor: .secondarySystemBackground)
    XCTAssertEqual(view.lastInvalidated, CGRect(origin: .zero, size: table.size))
  }

  func testAHeaderColourChangeRedrawsTheWholeTable() {
    let table = grid(rows)
    let view = view(showing: table)
    view.update(grid: table, borderColor: .separator, headerBackgroundColor: .systemYellow)
    XCTAssertEqual(view.lastInvalidated, CGRect(origin: .zero, size: table.size))
  }

  func testATextColourChangeRedrawsItsRow() {
    let table = grid(rows)
    let view = view(showing: table)
    var recoloured = rows
    recoloured[2][1] = text("120 ms", color: .systemRed)
    let next = grid(recoloured)
    XCTAssertEqual(next.rowFrames, table.rowFrames)
    view.update(grid: next, borderColor: .separator, headerBackgroundColor: .secondarySystemBackground)
    XCTAssertTrue(view.lastInvalidated.contains(next.rowFrames[2].insetBy(dx: 0, dy: 1)))
    XCTAssertFalse(view.lastInvalidated.intersects(next.rowFrames[0]))
  }

  func testAStreamedRowRedrawsOnlyTheEndOfTheTable() {
    let measurer = TableGridMeasurer()
    let table = grid(rows, measurer: measurer)
    let view = view(showing: table)
    let longer = grid(rows + [[text("db"), text("9 ms")]], measurer: measurer)
    XCTAssertEqual(Array(longer.rowFrames.prefix(3)), table.rowFrames)
    view.frame = CGRect(origin: .zero, size: longer.size)
    view.update(grid: longer, borderColor: .separator, headerBackgroundColor: .secondarySystemBackground)
    XCTAssertTrue(view.lastInvalidated.contains(longer.rowFrames[3].insetBy(dx: 0, dy: 1)))
    XCTAssertFalse(view.lastInvalidated.intersects(longer.rowFrames[0]))
  }

  func testColumnDividersSwitchedOffRedrawWhereTheyWere() {
    let table = grid(rows)
    let view = view(showing: table)
    let plain = grid(rows, dividers: false)
    XCTAssertEqual(plain.rowFrames, table.rowFrames)
    view.update(grid: plain, borderColor: .separator, headerBackgroundColor: .secondarySystemBackground)
    let divider = try? XCTUnwrap(table.borders.first { $0.width < $0.height })
    XCTAssertTrue(view.lastInvalidated.contains(divider ?? .null))
  }

  func testAStreamedRowMarksItsStripsBeforeTheViewIsResized() {
    let measurer = TableGridMeasurer()
    let short = grid(rows, measurer: measurer)
    let view = view(showing: short)
    let many = rows + (1...40).map { [text("host-\($0)"), text("\($0) ms")] }
    let tall = grid(many, measurer: measurer)
    XCTAssertGreaterThan(tall.size.height, 512)
    // SwiftUI resizes the view after `update`; the new rows' strips must be marked already.
    view.update(grid: tall, borderColor: .separator, headerBackgroundColor: .secondarySystemBackground)
    XCTAssertGreaterThan(view.stripVersion(column: 0, row: 1), 0)
  }

  func testFadingSwitchedOnLeavesShownCellsShown() throws {
    guard #available(iOS 18, *) else { throw XCTSkip("cells fade in only from iOS 18") }
    let measurer = TableGridMeasurer()
    let table = grid(rows, measurer: measurer)
    let view = view(showing: table)
    let longer = grid(rows + [[text("db"), text("9 ms")]], measurer: measurer)
    view.update(grid: longer, borderColor: .separator, headerBackgroundColor: .secondarySystemBackground, fadesInNewCells: true)
    XCTAssertTrue(view.fadeStarts.prefix(3).allSatisfy { $0.allSatisfy { $0 == nil } }, "cells shown before fading switched on")
    XCTAssertTrue(view.fadeStarts[3].allSatisfy { $0 != nil }, "the new row fades in")
  }
}
#endif
