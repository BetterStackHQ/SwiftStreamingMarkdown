//
//  Copyright (c) Microsoft Corporation. All rights reserved.
//  Licensed under the MIT License. See LICENSE in the project root for license information.
//

import Foundation
import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

enum RowContent: Equatable {
  case text(string: AttributedString)
  case containsAttachment(string: NSAttributedString)
}

struct TableView: View {
  @Environment(\.markdownConfig) var config: MarkdownRenderConfig
  @Environment(\.markdownController) var controller: MarkdownController?

  let headings: [AttributedString]
  let rows: [[RowContent]]
  let columnMaxWidths: [Int: CGFloat]

  private let defaultMaxColumnWidth: CGFloat = 200
  @State private var scrollWidth: CGFloat = 0
  @State private var isExpanded: Bool = false
  @State private var isCopyPressed: Bool = false
  @State private var isCopyScaled: Bool = false

  private let rawMarkdown: String
  #if canImport(UIKit)
  /// The cell strings as parsed, header row first, for the one-view grid.
  private let cellSources: [[NSAttributedString]]
  @State private var measurer = TableGridMeasurer()
  @Environment(\.layoutDirection) private var layoutDirection
  #endif

  init(headings: [NSMutableAttributedString], rows: [[NSMutableAttributedString]], columnMaxWidths: [Int: CGFloat] = [:], rawMarkdown: String = "") {
    self.headings = headings.map { AttributedString($0) }
    self.rows = rows.map { row in
      row.map { content in
        if content.containsAttachments(in: NSRange(location: 0, length: content.length)) {
          return .containsAttachment(string: content)
        } else {
          return .text(string: AttributedString(content))
        }
      }
    }

    self.columnMaxWidths = columnMaxWidths
    self.rawMarkdown = rawMarkdown
    #if canImport(UIKit)
    self.cellSources = [headings] + rows
    #endif
  }

  private var numOfRows: Int {
    return rows.count
  }

  private func headerView(colIdx: Int) -> some View {
    HStack(spacing: 0) {
      Text(config.tableStyle.boldsHeader ? Self.emboldened(headings[colIdx], with: config.tableStyle.textFonts) : headings[colIdx])
        .foregroundStyle(config.tableStyle.headerTextColor)
        .lineLimit(nil)
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .if(config.shouldAnimateText) { view in
          view.fadeInTextTransition(attributedString: headings[colIdx])
        }
        .accessibilityValue(String.itemPositionInTable(rowIndex: 1, totalRow: numOfRows + 1, columnIndex: colIdx + 1, totalColumn: headings.count))
      Spacer()
    }
    .padding(12)
    .id("\(colIdx)-heading")
    .background(config.tableStyle.headerBackgroundColor)
    .applyHeaderBorder(colIndex: colIdx, colCount: headings.count, color: config.tableStyle.borderColor, columnDividers: config.tableStyle.showsColumnDividers)
  }

  /// `heading` with every run set in the style's bold face, so a header reads like an
  /// HTML `th` whatever font the parser assigned it. Unchanged when the style has no bold face.
  static func emboldened(_ heading: AttributedString, with fonts: TextFonts) -> AttributedString {
    guard let bold = fonts.bold else { return heading }
    let mutable = NSMutableAttributedString(heading)
    mutable.addAttribute(.font, value: bold, range: NSRange(location: 0, length: mutable.length))
    return AttributedString(mutable)
  }

  #if canImport(UIKit)
  /// The whole table drawn by one view, measured once (`TableGrid`), instead of one view per
  /// cell. A table with an attachment in a cell (LaTeX, a mention chip) keeps the per-cell
  /// grid, which sizes those cells by their `ParagraphView`.
  @ViewBuilder
  var gridView: some View {
    if cellSources.joined().contains(where: { $0.containsAttachments(in: NSRange(location: 0, length: $0.length)) }) {
      perCellGridView
    } else {
      oneViewGrid
    }
  }

  @ViewBuilder
  private var oneViewGrid: some View {
    let style = config.tableStyle
    let cells = cellSources.enumerated().map { rowIndex, row in
      row.map { source -> NSAttributedString in
        if rowIndex == 0 {
          let heading = style.boldsHeader ? Self.emboldened(source, with: style.textFonts) : source
          return Self.colored(heading, MDColor(style.headerTextColor))
        }
        return Self.colored(source, MDColor(style.regularTextColor))
      }
    }
    let attachments = cellSources.map { row in row.map { _ in false } }
    let grid = measurer.grid(
      cells: cells,
      attachments: attachments,
      columnMaxWidths: actualColumnMaxWidths(),
      // Stretch to the viewport only once its width is known (`scrollWidth` starts at 0).
      fillWidth: style.stretchesToAvailableWidth ? scrollWidth : 0,
      showsColumnDividers: style.showsColumnDividers,
      rightToLeft: layoutDirection == .rightToLeft
    )
    TableGridView(grid: grid, borderColor: style.borderColor, headerBackgroundColor: style.headerBackgroundColor, fadesInNewCells: config.shouldAnimateText)
      .frame(width: grid.size.width, height: grid.size.height)
  }

  /// `text` with `color` on every run that has no colour of its own (the per-cell `Text`'s
  /// `foregroundStyle`).
  static func colored(_ text: NSAttributedString, _ color: MDColor) -> NSAttributedString {
    let result = NSMutableAttributedString(attributedString: text)
    result.enumerateAttribute(.foregroundColor, in: NSRange(location: 0, length: result.length)) { value, range, _ in
      if value == nil { result.addAttribute(.foregroundColor, value: color, range: range) }
    }
    return result
  }

  /// `emboldened` for the drawn string.
  static func emboldened(_ heading: NSAttributedString, with fonts: TextFonts) -> NSAttributedString {
    guard let bold = fonts.bold else { return heading }
    let mutable = NSMutableAttributedString(attributedString: heading)
    mutable.addAttribute(.font, value: bold, range: NSRange(location: 0, length: mutable.length))
    return mutable
  }
  #else
  var gridView: some View { perCellGridView }
  #endif

  @ViewBuilder
  private var perCellGridView: some View {
    VStack(alignment: .leading, spacing: 0) {
      TableLayout(
        columnCount: headings.count,
        columnMaxWidths: self.actualColumnMaxWidths(),
        // Stretch to the viewport only once its width is known (`scrollWidth` starts at 0).
        fillWidth: config.tableStyle.stretchesToAvailableWidth ? scrollWidth : 0
      ) {
        ForEach(0..<headings.count, id: \.self) { colIdx in
          headerView(colIdx: colIdx)
        }

        ForEach(0..<numOfRows, id: \.self) { rowIdx in
          ForEach(0..<headings.count, id: \.self) { colIdx in
            gridCellViewFor(rowIdx: rowIdx, colIdx: colIdx)
          }
        }
      }
    }
  }

  private func actualColumnMaxWidths() -> [CGFloat] {
    let averageWidth = scrollWidth / CGFloat(headings.count)
    var actualColumnMaxWidths = Array(repeating: CGFloat(0), count: headings.count)
    for idx in 0..<headings.count {
      let maxColumnWidth = columnMaxWidths[idx] ?? defaultMaxColumnWidth
      actualColumnMaxWidths[idx] = max(averageWidth, maxColumnWidth)
    }

    return actualColumnMaxWidths
  }

  @ViewBuilder
  private func gridCellViewFor(rowIdx: Int, colIdx: Int) -> some View {
    let content = rows[rowIdx][colIdx]
    switch content {
    case .containsAttachment(let nsAttributedString):
      HStack(spacing: 0) {
        ParagraphView(contents: applyTypographyThemingAndGetContent(nsAttributedString))
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
          .accessibilityValue(String.itemPositionInTable(rowIndex: rowIdx + 2, totalRow: numOfRows + 1, columnIndex: colIdx + 1, totalColumn: headings.count))
        Spacer()
      }
      .frame(maxHeight: .infinity)
      .padding(12)
      .id("\(colIdx)-\(rowIdx)")
      .applyCellBorder(colIndex: colIdx, colCount: headings.count, rowIndex: rowIdx, rowCount: numOfRows, color: config.tableStyle.borderColor, columnDividers: config.tableStyle.showsColumnDividers)
    case .text(let attributedString):
      HStack(spacing: 0) {
        Text(attributedString)
          .foregroundStyle(config.tableStyle.regularTextColor)
          .lineLimit(nil)
          .multilineTextAlignment(.leading)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
          .if(config.shouldAnimateText) { view in
            view.fadeInTextTransition(attributedString: attributedString)
          }
          .accessibilityValue(String.itemPositionInTable(rowIndex: rowIdx + 2, totalRow: numOfRows + 1, columnIndex: colIdx + 1, totalColumn: headings.count))
        Spacer()
      }
      .frame(maxHeight: .infinity)
      .padding(12)
      .id("\(colIdx)-\(rowIdx)")
      .applyCellBorder(colIndex: colIdx, colCount: headings.count, rowIndex: rowIdx, rowCount: numOfRows, color: config.tableStyle.borderColor, columnDividers: config.tableStyle.showsColumnDividers)
    }
  }

  var body: some View {
    // Tap-to-expand and the copy/download buttons only exist when the host opts in.
    let showsActions = controller != nil && config.tableStyle.showsActionButtons
    return VStack(alignment: .leading, spacing: 0) {
      if showsActions {
        scrollView.onTapGesture {
          withAnimation(.easeInOut(duration: 0.2)) {
            isExpanded.toggle()
          }
        }
      } else {
        scrollView
      }

      if showsActions && isExpanded {
        HStack(spacing: 0) {
          tableCopyButton
          tableDownloadButton
        }
        .padding(.top, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .transition(.opacity)
      }
    }
  }

  var scrollView: some View {
    ScrollView([.horizontal]) {
      gridView
        .overlay(
          RoundedRectangle(cornerRadius: 12)
            .inset(by: 0.5)
            .stroke(config.tableStyle.showsOuterBorder ? config.tableStyle.borderColor : .clear, lineWidth: 1)
        )
        .cornerRadius(config.tableStyle.showsOuterBorder ? 12 : 0)
        .onWidthChange { newWidth in
          scrollWidth = newWidth
        }
    }
    .background {
      GeometryReader { geo in
        Color.clear
          .onAppear {
            scrollWidth = geo.size.width
          }
          .onChange(of: geo.size.width) { newValue in
            scrollWidth = newValue
          }
      }
    }
    .scrollIndicators(.hidden)
    .contentShape(Rectangle())
  }

  private var tableCopyButton: some View {
    Button(action: {
      controller?.onTableCopyTap(content: rawMarkdown)
      isCopyPressed = true
      withAnimation(.easeInOut(duration: 0.2)) {
        isCopyScaled = true
      }
      Task { @MainActor in
        try? await Task.sleep(nanoseconds: 200_000_000)
        withAnimation(.easeInOut(duration: 0.25)) {
          isCopyPressed = false
          isCopyScaled = false
        }
      }
    }, label: {
      ZStack {
        Image("Copy", bundle: .module)
          .renderingMode(.template)
          .foregroundStyle(config.tableStyle.actionButtonColor)
          .frame(width: 20, height: 20)
          .opacity(isCopyPressed ? 0.0 : 1.0)

        Image("CopyFilled", bundle: .module)
          .renderingMode(.template)
          .foregroundStyle(config.tableStyle.actionButtonColor)
          .frame(width: 20, height: 20)
          .opacity(isCopyPressed ? 1.0 : 0.0)
      }
      .scaleEffect(isCopyScaled ? 1.3 : 1.0)
    })
    .frame(width: 32, height: 32)
    .contentShape(Rectangle())
  }

  private var tableDownloadButton: some View {
    Button(action: {
      controller?.onTableDownloadTap(content: rawMarkdown)
    }, label: {
      Image("downloadArrow", bundle: .module)
        .renderingMode(.template)
        .foregroundStyle(config.tableStyle.actionButtonColor)
        .frame(width: 20, height: 20)
        .padding(2)
    })
    .frame(width: 32, height: 32)
    .contentShape(Rectangle())
  }
}

extension View {

  func applyHeaderBorder(colIndex: Int, colCount: Int, color: Color, columnDividers: Bool = true) -> some View {
    var edges: [Edge] = [.bottom]
    if columnDividers && colIndex != colCount - 1 {
      edges.append(.trailing)
    }
    return border(width: 1, edges: edges, color: color)
  }

  func applyCellBorder(colIndex: Int, colCount: Int, rowIndex: Int, rowCount: Int, color: Color, columnDividers: Bool = true) -> some View {
    var edges: [Edge] = []
    if rowIndex < rowCount - 1 {
      edges.append(.bottom)
    }
    if columnDividers && colIndex < colCount - 1 {
      edges.append(.trailing)
    }
    return border(width: 1, edges: edges, color: color)
  }

  @ViewBuilder
  func fadeInTextTransition(attributedString: AttributedString) -> some View {
    self.fadeInTextTransition(config: .variableDuration(
      glyphCount: attributedString.characters.count,
      glyphDelay: 0.02,
      glyphDuration: 0.2))
  }
}

struct TableLayout: Layout {
  struct CacheData {
    let columnWidths: [CGFloat]
    let rowHeights: [CGFloat]
  }

  let columnCount: Int
  let columnMaxWidths: [CGFloat]
  /// Viewport width to fill when the table is narrower than it. 0 disables filling, keeping
  /// the natural content-hugging widths (the table then hugs the left, scrolling if wider).
  var fillWidth: CGFloat = 0

  private let defaultRowHeight: CGFloat = 44

  /// Widths after filling the viewport: when the columns' natural total is narrower than
  /// `fillWidth`, the remainder is added to the last column (the "value" column of a
  /// key/value table). A `fillWidth` of 0, or a table already at least that wide, is
  /// returned unchanged so a wide table still scrolls horizontally.
  static func filledColumnWidths(_ widths: [CGFloat], fillWidth: CGFloat) -> [CGFloat] {
    guard let last = widths.indices.last else { return widths }
    let naturalWidth = widths.reduce(0, +)
    guard fillWidth > naturalWidth else { return widths }
    var filled = widths
    filled[last] += fillWidth - naturalWidth
    return filled
  }

  func makeCache(subviews: Subviews) -> CacheData {
    guard columnCount > 0 else { return CacheData(columnWidths: [], rowHeights: []) }
    let rowCount = subviews.count / columnCount

    var columnWidths = Array(repeating: CGFloat(0), count: columnCount)
    for row in 0..<rowCount {
      for col in 0..<columnCount {
        let index = row * columnCount + col
        let size = subviews[index].sizeThatFits(.unspecified)
        columnWidths[col] = min(max(columnWidths[col], size.width), columnMaxWidths[col])
      }
    }

    // Grow the last column so a narrow table fills the viewport instead of leaving the
    // right side empty; row heights below are then measured against the grown width.
    columnWidths = Self.filledColumnWidths(columnWidths, fillWidth: fillWidth)

    var rowHeights = Array(repeating: CGFloat(0), count: rowCount)
    for row in 0..<rowCount {
      var rowHeight: CGFloat = 0
      for col in 0..<columnCount {
        let index = row * columnCount + col
        let height = subviews[index].sizeThatFits(.init(width: columnWidths[col], height: nil)).height
        let cellHeight = height.isFinite ? height : defaultRowHeight
        rowHeight = max(rowHeight, cellHeight)
      }
      rowHeights[row] = rowHeight
    }

    return CacheData(columnWidths: columnWidths, rowHeights: rowHeights)
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout CacheData) -> CGSize {
    let totalWidth = cache.columnWidths.reduce(0, +)
    let totalHeight = cache.rowHeights.reduce(0, +)
    return CGSize(width: totalWidth, height: totalHeight)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout CacheData) {
    guard bounds.origin.y.isFinite else {
      return
    }
    let rowCount = subviews.count / columnCount
    var y: CGFloat = bounds.origin.y

    for row in 0..<rowCount {
      var x: CGFloat = bounds.minX.isNaN ? 0 : bounds.minX
      let rowHeight = cache.rowHeights[row]

      for col in 0..<columnCount {
        let index = row * columnCount + col
        subviews[index].place(at: CGPoint(x: x, y: y), proposal: .init(width: cache.columnWidths[col], height: rowHeight))
        x += cache.columnWidths[col]
      }

      y += rowHeight
    }
  }
}

// MARK: - Helper Functions
extension TableView {
  /// Apply typography theming and return themed content for use with ParagraphView.
  /// Internal rather than `private` so `citationBaselineAdjustment` can be tested directly.
  func applyTypographyThemingAndGetContent(_ attributedString: NSAttributedString) -> NSMutableAttributedString {
    // Apply typography theming for table cells
    let mutableAttributedString = NSMutableAttributedString(attributedString: attributedString)
    let fullRange = NSRange(location: 0, length: mutableAttributedString.length)
    let themeColor = MDColor(config.tableStyle.regularTextColor)

    // Apply theme color to text that doesn't already have a foreground color
    mutableAttributedString.enumerateAttribute(.foregroundColor, in: fullRange, options: []) { existingColor, range, _ in
      if existingColor == nil {
        mutableAttributedString.addAttribute(.foregroundColor, value: themeColor, range: range)
      }
    }

    // Apply citation baseline offset for proper alignment
    // This is needed because table cells bypass Paragraph+ parsing where baseline offset is normally applied
    var containsCitationAttachments = false
    var containsNonAttachmentContent = false
    var citationRanges: [NSRange] = []

    // One pass: detect & collect citation ranges
    mutableAttributedString.enumerateAttributes(in: fullRange, options: []) { attributes, range, _ in
      guard range.length > 0 else { return }

      // Check if it's a citation attachment
      if let citationAttachment = attributes[.attachment] as? InlineCitationAttachment,
         citationAttachment.citationData != nil {
        containsCitationAttachments = true
        citationRanges.append(range)
        return
      }

      if attributes[.link] != nil {
        containsNonAttachmentContent = true
        return
      }

      // Plain text (non-attachment content)
      containsNonAttachmentContent = true
    }

    // Apply baseline offset only when we have both citations and non-attachment content
    let shouldApplyBaselineOffset = containsCitationAttachments && containsNonAttachmentContent
    if shouldApplyBaselineOffset {
      let baselineOffsetValue = Typography.base.mdFont.descender + config.citationConfig.citationBaselineAdjustment
      for range in citationRanges {
        mutableAttributedString.addAttribute(.baselineOffset, value: baselineOffsetValue, range: range)
      }
    }

    // Since citations are now already NSTextAttachment in the attributed string during parsing,
    // we can return the themed string directly
    return mutableAttributedString
  }
}

#if DEBUG

let tableViewHeadingMock: [NSMutableAttributedString] = [
  NSMutableAttributedString(string: "Table Heading"),

  NSMutableAttributedString(string: "heading2"),
  NSMutableAttributedString(string: "heading3"),
  NSMutableAttributedString(string: "heading4"),
  NSMutableAttributedString(string: "heading5")
]

let tableviewRowsMock: [[NSMutableAttributedString]] =  [
  [
    NSMutableAttributedString(string: "row1-1 cell Dragon"),
    NSMutableAttributedString(string: "Table body"),
    NSMutableAttributedString(string: "row1-3 cell"),
    NSMutableAttributedString(string: "row1-4 cell"),
    NSMutableAttributedString(string: "row1-5 cell")
  ],
  [
    NSMutableAttributedString(string: "row2-1 cell"),
    NSMutableAttributedString(string: "row2-2 cell"),
    NSMutableAttributedString(string: "row2-3 cell"),
    NSMutableAttributedString(string: "row2-4 cell"),
    NSMutableAttributedString(string: "row2-5 cell")
  ],
  [
    NSMutableAttributedString(string: "row3-1 cell"),
    NSMutableAttributedString(string: "row3-2 cell"),
    NSMutableAttributedString(string: "row3-3 cell"),
    NSMutableAttributedString(string: "row3-4 cell"),
    NSMutableAttributedString(string: "row3-5 cell")
  ]
]

#Preview("Full Table", body: {
  return VStack {
    Spacer()
      .frame(maxHeight: .infinity)
    TableView(
      headings: tableViewHeadingMock,
      rows: tableviewRowsMock
    )
    Spacer()
      .frame(maxHeight: .infinity)
  }
})

#Preview("Header Only", body: {
  return VStack {
    Spacer()
      .frame(maxHeight: .infinity)
    TableView(
      headings: tableViewHeadingMock,
      rows: []
    )
    Spacer()
      .frame(maxHeight: .infinity)
  }
})

#Preview("Table with Citations", body: {
  // Create citation attachments safely
  guard let citationData1 = CitationCoder.default.decode(
    linkDestination: "http://example.com?citationMarker=9F742443&citationTitle=Research&citationA11yValue=Research%20Study"
  ),
    let citation1 = InlineCitationAttachment(citationData: citationData1, citationConfig: .default),
    let citationData2 = CitationCoder.default.decode(
      linkDestination: "http://example.com?citationMarker=9F742443&citationTitle=Analysis&citationA11yValue=Data%20Analysis"
    ),
    let citation2 = InlineCitationAttachment(citationData: citationData2, citationConfig: .default) else {
    return Text(verbatim: "Preview unavailable: Citation creation failed")
  }

  // Create rows with citations
  let rowWithCitation1 = NSMutableAttributedString(string: "Study shows ")
  rowWithCitation1.append(NSAttributedString(attachment: citation1))
  rowWithCitation1.append(NSAttributedString(string: " significant results"))

  let rowWithCitation2 = NSMutableAttributedString(string: "According to ")
  rowWithCitation2.append(NSAttributedString(attachment: citation2))
  rowWithCitation2.append(NSAttributedString(string: ", data confirms trends"))

  let headings = [
    NSMutableAttributedString(string: "Finding"),
    NSMutableAttributedString(string: "Source")
  ]

  let rows = [
    [rowWithCitation1, NSMutableAttributedString(string: "Primary research")],
    [rowWithCitation2, NSMutableAttributedString(string: "Secondary analysis")]
  ]

  return VStack {
    TableView(
      headings: headings,
      rows: rows
    )
    Spacer()
  }
})

#Preview("Citation Only Cells", body: {
  // Create citation with NFL (known rendering issue case)
  guard let nflCitationData = CitationCoder.default.decode(
    linkDestination: "http://example.com?citationMarker=9F742443&citationTitle=NFL&citationA11yValue=National%20Football%20League"
  ),
    let nflCitation = InlineCitationAttachment(citationData: nflCitationData, citationConfig: .default),
    let espnCitationData = CitationCoder.default.decode(
      linkDestination: "http://example.com?citationMarker=9F742443&citationTitle=ESPN&citationA11yValue=ESPN%20Sports"
    ),
    let espnCitation = InlineCitationAttachment(citationData: espnCitationData, citationConfig: .default) else {
    return Text(verbatim: "Preview unavailable: Citation creation failed")
  }

  // Create cells with ONLY citations (no other text) to test alignment
  let nflOnlyCell = NSMutableAttributedString(attachment: nflCitation)
  let espnOnlyCell = NSMutableAttributedString(attachment: espnCitation)

  let headings = [
    NSMutableAttributedString(string: "Citation Only"),
    NSMutableAttributedString(string: "Status")
  ]

  let rows = [
    [nflOnlyCell, NSMutableAttributedString(string: "NFL citation alignment test")],
    [espnOnlyCell, NSMutableAttributedString(string: "ESPN citation alignment test")],
    [NSMutableAttributedString(string: "Regular text"), NSMutableAttributedString(string: "Standard text alignment")]
  ]

  return VStack {
    TableView(
      headings: headings,
      rows: rows
    )
    Spacer()
  }
})

#Preview("Citation Only - Dark Mode", body: {
  // Create citation with NFL (known rendering issue case)
  guard let nflCitationData = CitationCoder.default.decode(
    linkDestination: "http://example.com?citationMarker=9F742443&citationTitle=NFL&citationA11yValue=National%20Football%20League"
  ),
    let nflCitation = InlineCitationAttachment(citationData: nflCitationData, citationConfig: .default),
    let espnCitationData = CitationCoder.default.decode(
      linkDestination: "http://example.com?citationMarker=9F742443&citationTitle=ESPN&citationA11yValue=ESPN%20Sports"
    ),
    let espnCitation = InlineCitationAttachment(citationData: espnCitationData, citationConfig: .default) else {
    return Text(verbatim: "Preview unavailable: Citation creation failed")
      .preferredColorScheme(.dark)
  }

  // Create cells with ONLY citations (no other text) to test alignment
  let nflOnlyCell = NSMutableAttributedString(attachment: nflCitation)
  let espnOnlyCell = NSMutableAttributedString(attachment: espnCitation)

  let headings = [
    NSMutableAttributedString(string: "Citation Only"),
    NSMutableAttributedString(string: "Status")
  ]

  let rows = [
    [nflOnlyCell, NSMutableAttributedString(string: "NFL citation alignment test")],
    [espnOnlyCell, NSMutableAttributedString(string: "ESPN citation alignment test")],
    [NSMutableAttributedString(string: "Regular text"), NSMutableAttributedString(string: "Standard text alignment")]
  ]

  return VStack {
    TableView(
      headings: headings,
      rows: rows
    )
    Spacer()
  }
  .preferredColorScheme(.dark)
})

#Preview("Table with Mixed Content", body: {
  // Create citation safely (NO LaTeX to avoid iosMath bundle issues)
  guard let citationData = CitationCoder.default.decode(
    linkDestination: "http://example.com?citationMarker=9F742443&citationTitle=Source&citationA11yValue=Primary%20Source"
  ),
    let citation = InlineCitationAttachment(citationData: citationData, citationConfig: .default) else {
    return Text(verbatim: "Preview unavailable: Citation creation failed")
  }

  // Create content with citation, bold text, and links (NO LaTeX)
  let complexContent = NSMutableAttributedString(string: "Results from ")
  complexContent.append(NSAttributedString(attachment: citation))
  complexContent.append(NSAttributedString(string: " show "))

  let boldText = NSAttributedString(string: "significant improvement", attributes: [
    .font: MDFont.boldSystemFont(ofSize: 14)
  ])
  complexContent.append(boldText)

  // Add regular link instead of LaTeX
  if let docURL = URL(string: "https://example.com") {
    complexContent.append(NSAttributedString(string: " and see "))
    let linkText = NSAttributedString(string: "documentation", attributes: [
      .link: docURL,
      .foregroundColor: MDColor.systemBlue
    ])
    complexContent.append(linkText)
    complexContent.append(NSAttributedString(string: " for details."))
  }

  let headings = [
    NSMutableAttributedString(string: "Summary"),
    NSMutableAttributedString(string: "Status")
  ]

  let rows = [
    [complexContent, NSMutableAttributedString(string: "Complete")],
    [NSMutableAttributedString(string: "Standard text only"), NSMutableAttributedString(string: "Pending")]
  ]

  return VStack {
    TableView(
      headings: headings,
      rows: rows
    )
    Spacer()
  }
})

#Preview("Mixed Content - Dark Mode", body: {
  // Create citation safely (NO LaTeX to avoid iosMath bundle issues)
  guard let citationData = CitationCoder.default.decode(
    linkDestination: "http://example.com?citationMarker=9F742443&citationTitle=Source&citationA11yValue=Primary%20Source"
  ),
    let citation = InlineCitationAttachment(citationData: citationData, citationConfig: .default) else {
    return Text(verbatim: "Preview unavailable: Citation creation failed")
      .preferredColorScheme(.dark)
  }

  // Create content with citation, bold text, and links (NO LaTeX)
  let complexContent = NSMutableAttributedString(string: "Results from ")
  complexContent.append(NSAttributedString(attachment: citation))
  complexContent.append(NSAttributedString(string: " show "))

  let boldText = NSAttributedString(string: "significant improvement", attributes: [
    .font: MDFont.boldSystemFont(ofSize: 14)
  ])
  complexContent.append(boldText)

  // Add regular link instead of LaTeX
  if let docURL = URL(string: "https://example.com") {
    complexContent.append(NSAttributedString(string: " and see "))
    let linkText = NSAttributedString(string: "documentation", attributes: [
      .link: docURL,
      .foregroundColor: MDColor.systemBlue
    ])
    complexContent.append(linkText)
    complexContent.append(NSAttributedString(string: " for details."))
  }

  let headings = [
    NSMutableAttributedString(string: "Summary"),
    NSMutableAttributedString(string: "Status")
  ]

  let rows = [
    [complexContent, NSMutableAttributedString(string: "Complete")],
    [NSMutableAttributedString(string: "Standard text only"), NSMutableAttributedString(string: "Pending")]
  ]

  return VStack {
    TableView(
      headings: headings,
      rows: rows
    )
    Spacer()
  }
  .preferredColorScheme(.dark)
})

#Preview("Compact Table", body: {
  let headings = [
    NSMutableAttributedString(string: "Item"),
    NSMutableAttributedString(string: "Value")
  ]

  let rows = [
    [NSMutableAttributedString(string: "Price"), NSMutableAttributedString(string: "$29.99")],
    [NSMutableAttributedString(string: "Tax"), NSMutableAttributedString(string: "$2.40")],
    [NSMutableAttributedString(string: "Total"), NSMutableAttributedString(string: "$32.39")]
  ]

  return VStack {
    TableView(
      headings: headings,
      rows: rows
    )
    Spacer()
  }
})

#endif
