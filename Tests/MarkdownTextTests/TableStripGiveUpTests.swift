//
//  Copyright (c) Microsoft Corporation. All rights reserved.
//  Licensed under the MIT License. See LICENSE in the project root for license information.
//

#if canImport(UIKit)
@testable import SwiftStreamingMarkdown
import Testing
import UIKit

/// `MarkdownDiagnostics.tableStripGaveUp` hears once from each strip that gives up drawing.
@MainActor
@Suite(.serialized)
struct TableStripGiveUpTests {
  private let frame = CGRect(x: 0, y: 512, width: 512, height: 300)
  private let tableSize = CGSize(width: 700, height: 812)

  @Test func theHookIsCalledOncePerGiveUp() {
    var reports: [MarkdownDiagnostics.TableStripGiveUp] = []
    MarkdownDiagnostics.tableStripGaveUp = { reports.append($0) }
    defer { MarkdownDiagnostics.tableStripGaveUp = nil }
    let strip = TableStrip()

    strip.noteFailure(version: 1, frame: frame, tableSize: tableSize)
    strip.noteFailure(version: 1, frame: frame, tableSize: tableSize)
    #expect(reports.isEmpty, "not before the strip gives up")
    strip.noteFailure(version: 1, frame: frame, tableSize: tableSize)
    #expect(reports == [.init(stripSize: frame.size, tableSize: tableSize, tries: 3)])
    #expect(strip.gaveUp(version: 1, frame: frame))

    strip.noteFailure(version: 1, frame: frame, tableSize: tableSize)
    #expect(reports.count == 1, "a further failure of the same drawing isn't a new give-up")

    for _ in 0..<3 { strip.noteFailure(version: 2, frame: frame, tableSize: tableSize) }
    #expect(reports.count == 2, "a changed table that also can't be drawn gives up again")
  }

  @Test func withoutAHookNothingIsCalled() {
    let strip = TableStrip()
    for _ in 0..<3 { strip.noteFailure(version: 1, frame: frame, tableSize: tableSize) }
    #expect(strip.gaveUp(version: 1, frame: frame))
  }
}
#endif
