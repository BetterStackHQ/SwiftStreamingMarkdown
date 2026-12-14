//
//  Copyright (c) Microsoft Corporation. All rights reserved.
//  Licensed under the MIT License. See LICENSE in the project root for license information.
//

#if canImport(UIKit)
import os
import SwiftUI
import UIKit

/// Measures cell strings with TextKit, the way the per-cell grid's `Text` views size
/// themselves, and keeps the measurements of the last two `grid` calls: a re-render (the
/// viewport width arriving, another streamed row) only measures what is new, and a string
/// no longer in the table (a streamed cell's earlier, shorter text) is dropped two calls later,
/// so streaming a long table can't grow the caches past two tables' worth of cells.
final class TableGridMeasurer {
  /// The cell's padding on every side (`.padding(12)` in the per-cell grid).
  static let padding: CGFloat = 12
  /// The trailing `Spacer()` each cell's `HStack` ends with keeps this much room.
  static let spacerMinimum: CGFloat = 8

  private struct WrapKey: Hashable {
    let text: NSAttributedString
    let width: CGFloat
  }
  private var natural = TwoGenerationCache<NSAttributedString, CGSize>()
  private var wrapped = TwoGenerationCache<WrapKey, CGFloat>()
  private var scale: CGFloat { UIScreen.main.scale }
  /// How many measurements the caches hold, for tests.
  var cachedCount: Int { natural.count + wrapped.count }

  /// SwiftUI `Text` lays out with word wrapping and the standard line break strategy, and
  /// ignores paragraph styles; the drawn string is given the same.
  static let paragraphStyle: NSParagraphStyle = {
    let style = NSMutableParagraphStyle()
    style.lineBreakMode = .byWordWrapping
    style.lineBreakStrategy = .standard
    return style
  }()

  /// `paragraphStyle` for right-to-left layout, where the cell's leading edge is its right.
  static let rightToLeftParagraphStyle: NSParagraphStyle = {
    let style = NSMutableParagraphStyle()
    style.setParagraphStyle(paragraphStyle)
    style.alignment = .right
    return style
  }()

  private func ceilPixel(_ value: CGFloat) -> CGFloat { (value * scale).rounded(.up) / scale }

  private func measure(_ text: NSAttributedString, width: CGFloat) -> CGSize {
    guard text.length > 0 else { return .zero }
    let rect = text.boundingRect(
      with: CGSize(width: width, height: .greatestFiniteMagnitude),
      options: [.usesLineFragmentOrigin, .usesFontLeading],
      context: nil
    )
    return CGSize(width: ceilPixel(rect.width), height: ceilPixel(rect.height))
  }

  private func naturalSize(_ text: NSAttributedString) -> CGSize {
    natural.value(for: text) { measure(text, width: .greatestFiniteMagnitude) }
  }

  private func height(_ text: NSAttributedString, width: CGFloat) -> CGFloat {
    let size = naturalSize(text)
    if size.width <= width { return size.height }
    return wrapped.value(for: WrapKey(text: text, width: width)) { measure(text, width: width).height }
  }

  /// `cells[0]` is the header row. `columnMaxWidths` and `fillWidth` mean what they mean
  /// for `TableLayout`.
  func grid(
    cells: [[NSAttributedString]],
    columnMaxWidths: [CGFloat],
    fillWidth: CGFloat,
    showsColumnDividers: Bool,
    rightToLeft: Bool = false
  ) -> TableGrid {
    defer {
      natural.endGeneration()
      wrapped.endGeneration()
    }
    guard let columnCount = cells.first?.count, columnCount > 0 else { return .empty }
    let inset = 2 * Self.padding + Self.spacerMinimum

    var columnWidths = Array(repeating: CGFloat(0), count: columnCount)
    for row in cells {
      for (col, text) in row.enumerated() {
        columnWidths[col] = min(max(columnWidths[col], naturalSize(text).width + inset), columnMaxWidths[col])
      }
    }
    columnWidths = TableLayout.filledColumnWidths(columnWidths, fillWidth: fillWidth)
    let totalWidth = columnWidths.reduce(0, +)

    var rows: [[TableGrid.Cell]] = []
    var rowFrames: [CGRect] = []
    var borders: [CGRect] = []
    var y: CGFloat = 0
    let rowCount = cells.count
    for (rowIndex, row) in cells.enumerated() {
      var rowHeight: CGFloat = 0
      for (col, text) in row.enumerated() {
        rowHeight = max(rowHeight, height(text, width: max(0, columnWidths[col] - inset)) + 2 * Self.padding)
      }
      var x: CGFloat = 0
      var drawn: [TableGrid.Cell] = []
      for (col, text) in row.enumerated() {
        let frame = CGRect(x: x, y: y, width: columnWidths[col], height: rowHeight)
        let textWidth = max(0, frame.width - inset)
        var textFrame = CGRect(x: x + Self.padding, y: y + Self.padding, width: textWidth, height: rowHeight - 2 * Self.padding)
        if rowIndex == 0 {
          // The header's text is centred in the row (`alignment: .leading`); body cells sit at the top.
          let textHeight = height(text, width: textWidth)
          textFrame.origin.y += ((textFrame.height - textHeight) / 2 * scale).rounded() / scale
          textFrame.size.height = textHeight
        }
        drawn.append(TableGrid.Cell(
          text: text,
          textFrame: textFrame,
          frame: frame,
          position: String.itemPositionInTable(rowIndex: rowIndex + 1, totalRow: rowCount, columnIndex: col + 1, totalColumn: columnCount)
        ))
        // The header has a rule under every cell; a body row under all but the last row.
        if rowIndex == 0 || rowIndex < rowCount - 1 {
          borders.append(CGRect(x: frame.minX, y: frame.maxY - 1, width: frame.width, height: 1))
        }
        if showsColumnDividers && col < columnCount - 1 {
          borders.append(CGRect(x: frame.maxX - 1, y: frame.minY, width: 1, height: frame.height))
        }
        x += columnWidths[col]
      }
      rows.append(drawn)
      rowFrames.append(CGRect(x: 0, y: y, width: totalWidth, height: rowHeight))
      y += rowHeight
    }
    if rightToLeft {
      // Mirror the columns: the first column, and each cell's padding before its text, on the right.
      func mirrored(_ rect: CGRect) -> CGRect { CGRect(x: totalWidth - rect.maxX, y: rect.minY, width: rect.width, height: rect.height) }
      rows = rows.map { row in
        row.map { TableGrid.Cell(text: $0.text, textFrame: mirrored($0.textFrame), frame: mirrored($0.frame), position: $0.position) }
      }
      borders = borders.map(mirrored)
    }
    return TableGrid(
      size: CGSize(width: totalWidth, height: y),
      rows: rows,
      rowFrames: rowFrames,
      borders: borders,
      headerFrame: rowFrames.first ?? .zero,
      rightToLeft: rightToLeft
    )
  }
}

private let tableLinkKey = NSAttributedString.Key("SwiftStreamingMarkdown.tableLink")

/// Draws a whole table in one view.
struct TableGridView: UIViewRepresentable {
  let grid: TableGrid
  let borderColor: Color
  let headerBackgroundColor: Color
  /// While streaming, a new cell's text fades in glyph by glyph, as `fadeInTextTransition`
  /// does on a cell's `Text`.
  var fadesInNewCells = false
  @Environment(\.openURL) private var openURL

  func makeUIView(context: Context) -> TableGridUIView { TableGridUIView() }

  func updateUIView(_ view: TableGridUIView, context: Context) {
    let open = openURL
    view.openURL = { open($0) }
    view.update(grid: grid, borderColor: UIColor(borderColor), headerBackgroundColor: UIColor(headerBackgroundColor), fadesInNewCells: fadesInNewCells)
  }

  @available(iOS 16.0, *)
  func sizeThatFits(_ proposal: ProposedViewSize, uiView: TableGridUIView, context: Context) -> CGSize? {
    grid.size
  }
}

/// One view per table. Its pixels are drawn in strips on a background queue, from an
/// immutable snapshot taken on the main thread (layout, resolved colours, scale), and shown by
/// plain layers. Only strips on screen or within `stripMargin` of it keep an image, so a long
/// chat of tables keeps no bitmap for what is scrolled away; strips that scroll back in are
/// drawn again.
///
/// It is not a `CATiledLayer`: text drawn in a tiled layer's tiles let Core Animation's tile
/// thread commit, and that commit laid out the keyboard's window (`UITextEffectsWindow`) off the
/// main thread, which crashes. A plain tiled view drawing text with Core Text alone did the same.
final class TableGridUIView: UIView, UIGestureRecognizerDelegate {
  private struct Snapshot {
    var grid: TableGrid = .empty
    var drawn: [[NSAttributedString]] = []
    var borderColor: UIColor = .clear
    var headerBackgroundColor: UIColor = .clear
    /// When each cell first showed while new cells fade in (media time), else nil.
    var appeared: [[CFTimeInterval?]] = []
    /// The view's scale and the underline colour for text without its own, read on the main
    /// thread: strips draw on a background queue, where UIKit must not be asked.
    var scale: CGFloat = 1
    var underlineFallback: UIColor = .black
  }

  /// A strip's place in the grid of `stripSize` rectangles.
  private struct StripKey: Hashable {
    let column: Int
    let row: Int
  }

  /// What the main thread and the drawing queue share, behind one lock: the snapshot strips are
  /// drawn from, each strip's version (bumped whenever its pixels change) and the strips still
  /// wanted, so a strip that scrolled away before its turn isn't drawn.
  private final class Shared: @unchecked Sendable {
    private let lock = NSLock()
    private var _snapshot = Snapshot()
    private var versions: [StripKey: Int] = [:]
    private var wanted: Set<StripKey> = []

    var snapshot: Snapshot {
      get { lock.withLock { _snapshot } }
      set { lock.withLock { _snapshot = newValue } }
    }
    func version(of key: StripKey) -> Int { lock.withLock { versions[key, default: 0] } }
    func bump(_ keys: [StripKey]) {
      lock.withLock { for key in keys { versions[key, default: 0] += 1 } }
    }
    func setWanted(_ keys: Set<StripKey>) { lock.withLock { wanted = keys } }
    /// The snapshot and the strip's version, or nil when the strip is no longer wanted.
    func work(for key: StripKey) -> (Snapshot, Int)? {
      lock.withLock { wanted.contains(key) ? (_snapshot, versions[key, default: 0]) : nil }
    }
  }

  /// Tests only: replaces the strip drawing, to make a strip that produces no image.
  nonisolated(unsafe) static var renderStripForTests: (@Sendable (CGRect) -> CGImage?)?
  private static let log = Logger(subsystem: "SwiftStreamingMarkdown", category: "TableGridView")

  /// Strip size in points; strips within `stripMargin` of the screen keep their images. Strips
  /// sit where the tiled layer's 512-point tiles sat: text drawn into a bitmap that starts
  /// elsewhere (256 pt in, across or down) came out a fraction of a pixel off the tiled layer's.
  static let stripSize = CGSize(width: 512, height: 512), stripMargin: CGFloat = 256
  private static let drawingQueue = OperationQueue.tableStrips
  private let shared = Shared()
  private var strips: [StripKey: TableStrip] = [:]
  private var watchers: [StripScrollWatcher] = []
  /// This view's frame in each watched scroll view's coordinates, worked out when first needed.
  var framesInScrollViews: [ObjectIdentifier: CGRect] = [:]

  /// The fade of `fadeInTextTransition(attributedString:)`: glyph i eases in over 0.2 s,
  /// starting 0.02 s after glyph i - 1, from the moment the cell appears.
  nonisolated static let glyphDelay: CFTimeInterval = 0.02, glyphDuration: CFTimeInterval = 0.2
  private var appeared: [[CFTimeInterval?]] = []
  private var fadeLink: CADisplayLink?

  private struct Source {
    var grid: TableGrid
    var borderColor: UIColor
    var headerBackgroundColor: UIColor
  }
  private var source: Source?
  /// What the last update marked for redrawing, in the view's coordinates (tests read it).
  private(set) var lastInvalidated = CGRect.null
  /// The table's size from its grid. Strips are placed from it, not from the view's bounds:
  /// `update` runs before SwiftUI gives the view its new frame, and strips drawn for the old
  /// size left a growing table blank or a shrinking one overhanging until the next round.
  private var tableRect = CGRect.zero
  /// When each cell started fading in, or nil for a cell that never fades (shown before fading
  /// started); a start time stays after the fade ends (tests read it).
  var fadeStarts: [[CFTimeInterval?]] { appeared }
  /// How often a strip has been marked for redrawing (tests read it).
  func stripVersion(column: Int, row: Int) -> Int { shared.version(of: StripKey(column: column, row: row)) }
  var openURL: ((URL) -> Void)?
  private lazy var tap: UITapGestureRecognizer = {
    let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
    tap.delegate = self
    return tap
  }()

  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = .clear
    isOpaque = false
    // A strip that still shows the old, larger table is cut at the view's edge.
    layer.masksToBounds = true
    addGestureRecognizer(tap)
    isAccessibilityElement = false
  }

  // SwiftUI can hand the view a size a hair under a whole pixel (292.66666666666663 pt for
  // 878 px at 3x). A bitmap one pixel row or column short of the view is stretched over it,
  // which moved every row below the first by a pixel. Snapping the size to whole pixels keeps
  // the strips' bitmaps the size of what they cover.
  override var frame: CGRect { didSet { snapSizeToPixels(); framesInScrollViews = [:] } }
  override var bounds: CGRect { didSet { snapSizeToPixels(); framesInScrollViews = [:] } }

  private func snapSizeToPixels() {
    let scale = contentScaleFactor
    let size = CGSize(width: (bounds.width * scale).rounded() / scale, height: (bounds.height * scale).rounded() / scale)
    if size != bounds.size { bounds.size = size }
  }

  override func traitCollectionDidChange(_ previous: UITraitCollection?) {
    super.traitCollectionDidChange(previous)
    if traitCollection.hasDifferentColorAppearance(comparedTo: previous) { rebuild() }
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  func update(grid: TableGrid, borderColor: UIColor, headerBackgroundColor: UIColor, fadesInNewCells: Bool = false) {
    let old = shared.snapshot
    source = Source(grid: grid, borderColor: borderColor, headerBackgroundColor: headerBackgroundColor)
    var fades = fadesInNewCells
    if #unavailable(iOS 18) { fades = false }  // the transition fades only from iOS 18
    let wasFading = !appeared.isEmpty
    if fades {
      // Cells already shown before fading switched on (a finished reply that streams again)
      // stay shown; only cells new since then fade in.
      let now = CACurrentMediaTime(), shown = wasFading ? [] : old.grid.rows
      appeared = grid.rows.enumerated().map { r, row in
        row.indices.map { c -> CFTimeInterval? in
          if r < appeared.count && c < appeared[r].count { return appeared[r][c] }
          return r < shown.count && c < shown[r].count ? nil : now
        }
      }
    } else {
      appeared = []
    }
    // When streaming ends, `Text` shows every cell fully at once.
    rebuild(changedFrom: wasFading && !fades ? nil : old)
    updateFadeLink()
  }

  /// Fading cells, by frame; empty once every glyph is fully shown.
  private func fadingFrames(at now: CFTimeInterval) -> [CGRect] {
    let grid = shared.snapshot.grid
    var frames: [CGRect] = []
    for (r, row) in appeared.enumerated() where r < grid.rows.count {
      for (c, start) in row.enumerated() where c < grid.rows[r].count {
        guard let start else { continue }
        let cell = grid.rows[r][c]
        let total = Double(max(cell.text.length - 1, 0)) * Self.glyphDelay + Self.glyphDuration
        if now - start < total { frames.append(cell.textFrame) }
      }
    }
    return frames
  }

  private func updateFadeLink() {
    let fading = !fadingFrames(at: CACurrentMediaTime()).isEmpty
    if fading, fadeLink == nil {
      let link = CADisplayLink(target: self, selector: #selector(fadeStep))
      link.add(to: .main, forMode: .common)
      fadeLink = link
    } else if !fading, let link = fadeLink {
      link.invalidate(); fadeLink = nil
    }
  }

  @objc private func fadeStep() {
    let frames = fadingFrames(at: CACurrentMediaTime())
    for frame in frames { setNeedsDisplay(frame.insetBy(dx: -1, dy: -1)) }
    if frames.isEmpty {
      // One last pass draws the final glyphs fully.
      setNeedsDisplay()
      fadeLink?.invalidate(); fadeLink = nil
    }
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    if window == nil { fadeLink?.invalidate(); fadeLink = nil } else { updateFadeLink() }
    for watcher in watchers { watcher.remove(self) }
    watchers = []
    framesInScrollViews = [:]
    if window != nil {
      var ancestor = superview
      while let view = ancestor {
        if let scrollView = view as? UIScrollView { watchers.append(StripScrollWatcher.watcher(for: scrollView, adding: self)) }
        ancestor = view.superview
      }
    }
    if shared.snapshot.scale != contentScaleFactor { rebuild() }
    drawWholeTableOffScreen()
    updateStrips()
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    framesInScrollViews = [:]
    drawWholeTableOffScreen()
    updateStrips()
  }

  // MARK: Strips

  /// The view's own layer draws nothing: its strips' layers show the table.
  override func display(_ layer: CALayer) {}

  override func setNeedsDisplay() { invalidate(tableRect) }
  override func setNeedsDisplay(_ rect: CGRect) { invalidate(rect) }

  private func stripKeys(in rect: CGRect) -> [StripKey] {
    let area = rect.intersection(tableRect)
    guard !area.isNull, !area.isEmpty else { return [] }
    let size = Self.stripSize
    let columns = Int((area.minX / size.width).rounded(.down))...Int(((area.maxX / size.width).rounded(.up)) - 1)
    let rows = Int((area.minY / size.height).rounded(.down))...Int(((area.maxY / size.height).rounded(.up)) - 1)
    return rows.flatMap { row in columns.map { StripKey(column: $0, row: row) } }
  }

  private func stripFrame(_ key: StripKey) -> CGRect {
    // Cut at the table's edges, rounded up to a whole point, so a short table keeps a short
    // image. A strip cut at a fraction of a point (162.333 pt for 487 px at 3x) had its image
    // filtered as if scaled by a hair, which softened text edges.
    let size = Self.stripSize, edge = CGRect(x: 0, y: 0, width: tableRect.width.rounded(.up), height: tableRect.height.rounded(.up))
    return CGRect(x: CGFloat(key.column) * size.width, y: CGFloat(key.row) * size.height, width: size.width, height: size.height)
      .intersection(edge)
  }

  /// Marks what changed in `rect` for redrawing; strips keep showing their old image until the
  /// new one is drawn, so nothing goes blank in between.
  private func invalidate(_ rect: CGRect) {
    lastInvalidated = lastInvalidated.union(rect)
    shared.bump(stripKeys(in: rect))
    updateStrips()
  }

  /// Called by a watched scroll view as it scrolls: strips are made and dropped only when this
  /// view is near the screen or holds strips.
  func scrollViewDidMove(_ scrollView: UIScrollView) {
    let id = ObjectIdentifier(scrollView)
    let frame = framesInScrollViews[id] ?? convert(bounds, to: scrollView)
    framesInScrollViews[id] = frame
    let near = frame.intersects(scrollView.bounds.insetBy(dx: -Self.stripMargin, dy: -Self.stripMargin))
    if near || !strips.isEmpty { updateStrips() }
  }

  /// Keeps a strip for each part of the grid on screen or within `stripMargin` of it, drops the others
  /// and draws those whose image is missing or out of date.
  private func updateStrips() {
    // Not before the view has a frame: what is on screen can't be known, and strips drawn
    // then on the main thread were wasted work for tables SwiftUI hadn't placed yet.
    guard let window, offScreenLayer == nil, tableRect.width > 0, tableRect.height > 0, bounds.width > 0, bounds.height > 0 else {
      dropStrips()
      return
    }
    let onScreen = convert(window.bounds, from: window)
    let wanted = Set(stripKeys(in: onScreen.insetBy(dx: -Self.stripMargin, dy: -Self.stripMargin)))
    shared.setWanted(wanted)
    for (key, strip) in strips where !wanted.contains(key) {
      strip.layer.removeFromSuperlayer()
      strips[key] = nil
    }
    for key in wanted {
      let strip = strips[key] ?? {
        let strip = TableStrip()
        strip.layer.contentsScale = contentScaleFactor
        strip.layer.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
        layer.addSublayer(strip.layer)
        strips[key] = strip
        return strip
      }()
      guard strip.drawnVersion != shared.version(of: key) || strip.drawnFrame != stripFrame(key) else { continue }
      guard !strip.gaveUp(version: shared.version(of: key), frame: stripFrame(key)) else { continue }
      // A strip on screen with nothing drawn yet (after a jump, or as the chat opens) is drawn
      // at once, else it shows blank; strips with an older image or in the margin wait.
      if strip.drawnVersion < 0, stripFrame(key).intersects(onScreen) {
        let version = shared.version(of: key), frame = stripFrame(key)
        if let image = Self.renderStrip(shared.snapshot, frame: frame) {
          show(image, version: version, frame: frame, on: strip)
        } else {
          noteFailure(of: strip, version: version, frame: frame)
          draw(key, strip)
        }
      } else { draw(key, strip) }
    }
  }

  private func dropStrips() {
    shared.setWanted([])
    for strip in strips.values { strip.layer.removeFromSuperlayer() }
    strips = [:]
  }

  /// Draws a strip on the drawing queue from the shared snapshot; the image is shown only if
  /// the strip still covers the same frame and nothing newer is showing.
  private func draw(_ key: StripKey, _ strip: TableStrip) {
    guard !strip.isDrawing else { return }
    strip.isDrawing = true
    let frame = stripFrame(key), shared = shared
    Self.drawingQueue.addOperation { [weak self] in
      guard let (snap, version) = shared.work(for: key) else {
        DispatchQueue.main.async { MainActor.assumeIsolated { self?.finish(key, frame: frame, version: nil, image: nil) } }
        return
      }
      let image = Self.renderStrip(snap, frame: frame)
      DispatchQueue.main.async { MainActor.assumeIsolated { self?.finish(key, frame: frame, version: version, image: image) } }
    }
  }

  /// One strip's pixels, from values captured on the main thread only.
  private nonisolated static func renderStrip(_ snap: Snapshot, frame: CGRect) -> CGImage? {
    if let renderStripForTests { return renderStripForTests(frame) }
    let format = UIGraphicsImageRendererFormat()
    format.scale = snap.scale
    format.opaque = false
    format.preferredRange = .standard
    return UIGraphicsImageRenderer(bounds: frame, format: format).image { context in
      drawTable(snap, in: frame, context: context.cgContext)
    }.cgImage
  }

  private func show(_ image: CGImage?, version: Int, frame: CGRect, on strip: TableStrip) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    strip.layer.frame = frame
    strip.layer.contentsScale = contentScaleFactor
    strip.layer.contents = image
    CATransaction.commit()
    strip.drawnVersion = version
    strip.drawnFrame = frame
  }

  private func finish(_ key: StripKey, frame: CGRect, version: Int?, image: CGImage?) {
    guard let strip = strips[key] else { return }
    strip.isDrawing = false
    // A newer drawing shows even if the table has grown since: it is right for the part it
    // covers, and the strip is drawn again below until it covers the whole of it.
    let current = frame == stripFrame(key)
    if let version, let image, version > strip.drawnVersion || (current && frame != strip.drawnFrame) {
      show(image, version: version, frame: frame, on: strip)
    } else if let version, image == nil {
      noteFailure(of: strip, version: version, frame: frame)
    }
    let version = shared.version(of: key)
    if strip.drawnVersion != version || strip.drawnFrame != stripFrame(key), !strip.gaveUp(version: version, frame: stripFrame(key)) {
      draw(key, strip)
    }
  }

  private func noteFailure(of strip: TableStrip, version: Int, frame: CGRect) {
    guard strip.noteFailure(version: version, frame: frame) else { return }
    Self.log.error("Table strip at \(frame.debugDescription, privacy: .public) drew no image in \(TableStrip.maxDrawTries) tries; blank until the table changes")
  }

  /// A window without a scene, such as a snapshot test's, is never drawn by the render server.
  /// `drawHierarchy(in:afterScreenUpdates:)` captures it by moving the views into a window of
  /// its own for a moment, too briefly for strips drawn on the drawing queue to arrive, so the
  /// table came out blank. A view that has been in such a window draws the whole table at once
  /// into a plain layer instead of strips, and keeps it current from then on. In the app every
  /// window has a scene, so this layer is never made there.
  private var offScreenLayer: CALayer?

  private func drawWholeTableOffScreen() {
    guard offScreenLayer != nil || (window != nil && window?.windowScene == nil) else { return }
    guard bounds.width > 0, bounds.height > 0 else { return }
    let format = UIGraphicsImageRendererFormat()
    format.scale = contentScaleFactor
    format.opaque = false
    let image = UIGraphicsImageRenderer(bounds: bounds, format: format).image { _ in draw(bounds) }
    let overlay = offScreenLayer ?? CALayer()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    overlay.frame = bounds
    overlay.contentsScale = contentScaleFactor
    overlay.contents = image.cgImage
    if offScreenLayer == nil {
      layer.addSublayer(overlay)
      offScreenLayer = overlay
      dropStrips()
    }
    CATransaction.commit()
  }

  private func rebuild(changedFrom old: Snapshot? = nil) {
    guard let source else { return }
    let traits = traitCollection
    let drawn = source.grid.rows.map { $0.map { Self.resolved($0.text, with: traits, rightToLeft: source.grid.rightToLeft) } }
    let next = Snapshot(
      grid: source.grid,
      drawn: drawn,
      borderColor: source.borderColor.resolvedColor(with: traits),
      headerBackgroundColor: source.headerBackgroundColor.resolvedColor(with: traits),
      appeared: appeared,
      scale: contentScaleFactor,
      underlineFallback: UIColor.label.resolvedColor(with: traits)
    )
    shared.snapshot = next
    accessibilityElements = nil
    lastInvalidated = .null
    tableRect = CGRect(origin: .zero, size: source.grid.size)
    if let old, let dirty = Self.changedRect(from: old, to: next) {
      if !dirty.isEmpty { setNeedsDisplay(dirty) }
    } else {
      setNeedsDisplay()
    }
    drawWholeTableOffScreen()
  }

  /// The part of the table that differs, so a streamed row redraws only itself and the rule
  /// above it; nil means redraw everything. An empty rect means nothing changed. Anything
  /// drawn across the whole table (direction, colours, scale, header) redraws everything;
  /// cells compare as drawn, after colours are resolved.
  private static func changedRect(from oldSnap: Snapshot, to newSnap: Snapshot) -> CGRect? {
    let old = oldSnap.grid, new = newSnap.grid
    guard old.size.width == new.size.width, old.rows.count <= new.rows.count, old.rightToLeft == new.rightToLeft,
      old.headerFrame == new.headerFrame, oldSnap.scale == newSnap.scale,
      oldSnap.borderColor == newSnap.borderColor, oldSnap.headerBackgroundColor == newSnap.headerBackgroundColor,
      oldSnap.underlineFallback == newSnap.underlineFallback, oldSnap.drawn.count == old.rows.count
    else { return nil }
    var dirty = CGRect.null
    for (index, row) in new.rows.enumerated() {
      guard index < old.rows.count else {
        dirty = dirty.union(new.rowFrames[index]); continue
      }
      let before = old.rows[index], drawnBefore = oldSnap.drawn[index], drawnNow = newSnap.drawn[index]
      let same = old.rowFrames[index] == new.rowFrames[index] && before.count == row.count
        && drawnBefore.count == drawnNow.count && zip(drawnBefore, drawnNow).allSatisfy { $0.isEqual(to: $1) }
        && zip(before, row).allSatisfy { $0.textFrame == $1.textFrame && $0.frame == $1.frame }
      if !same { dirty = dirty.union(new.rowFrames[index].union(old.rowFrames[index])) }
    }
    // Rules and dividers that appeared or went away (column dividers switched on or off).
    let oldBorders = Set(old.borders.map { [$0.minX, $0.minY, $0.width, $0.height] })
    let newBorders = Set(new.borders.map { [$0.minX, $0.minY, $0.width, $0.height] })
    for border in oldBorders.symmetricDifference(newBorders) {
      dirty = dirty.union(CGRect(x: border[0], y: border[1], width: border[2], height: border[3]))
    }
    if old.rows.count != new.rows.count, let last = old.rowFrames.last {
      dirty = dirty.union(last)  // the old last row gains its bottom rule
    }
    return dirty.isNull ? .zero : dirty.insetBy(dx: 0, dy: -1)
  }

  /// Dynamic colours are fixed for the appearance here, since strips draw off the main thread.
  private static func resolved(_ text: NSAttributedString, with traits: UITraitCollection, rightToLeft: Bool) -> NSAttributedString {
    let result = NSMutableAttributedString(attributedString: text)
    let range = NSRange(location: 0, length: result.length)
    for key in [NSAttributedString.Key.foregroundColor, .underlineColor, .strikethroughColor, .backgroundColor] {
      result.enumerateAttribute(key, in: range) { value, sub, _ in
        if let color = value as? UIColor { result.addAttribute(key, value: color.resolvedColor(with: traits), range: sub) }
      }
    }
    // TextKit paints `.link` runs in the system link colour; `Text` keeps the run's own
    // colour. The URL moves to a key TextKit doesn't style, where the tap handler reads it.
    result.enumerateAttribute(.link, in: range) { value, sub, _ in
      if let value { result.addAttribute(tableLinkKey, value: value, range: sub) }
    }
    result.removeAttribute(.link, range: range)
    result.removeAttribute(.paragraphStyle, range: range)
    result.addAttribute(.paragraphStyle, value: rightToLeft ? TableGridMeasurer.rightToLeftParagraphStyle : TableGridMeasurer.paragraphStyle, range: range)
    return result
  }

  /// The whole table drawn at once into the current context: what the strips show.
  override func draw(_ rect: CGRect) {
    guard let context = UIGraphicsGetCurrentContext() else { return }
    Self.drawTable(shared.snapshot, in: rect, context: context)
  }

  /// Draws the part of the table in `rect` from `snap` alone, on any thread.
  private nonisolated static func drawTable(_ snap: Snapshot, in rect: CGRect, context: CGContext) {
    let grid = snap.grid
    if snap.headerBackgroundColor.cgColor.alpha > 0, rect.intersects(grid.headerFrame) {
      context.setFillColor(snap.headerBackgroundColor.cgColor)
      context.fill(grid.headerFrame)
    }
    for (index, frame) in grid.rowFrames.enumerated() where frame.intersects(rect) {
      for (col, cell) in grid.rows[index].enumerated() where cell.textFrame.intersects(rect) {
        var text = snap.drawn[index][col]
        if index < snap.appeared.count, col < snap.appeared[index].count, let start = snap.appeared[index][col] {
          text = Self.faded(text, elapsed: CACurrentMediaTime() - start)
        }
        Self.draw(text, in: cell.textFrame, scale: snap.scale, underlineFallback: snap.underlineFallback)
      }
    }
    context.setFillColor(snap.borderColor.cgColor)
    for border in grid.borders where border.intersects(rect) {
      context.fill(border)
    }
  }

  /// `text` with each glyph's colours at the fade's opacity `elapsed` seconds after it appeared
  /// (SwiftUI's ease-out curve), or `text` itself once fully shown.
  nonisolated static func faded(_ text: NSAttributedString, elapsed: CFTimeInterval) -> NSAttributedString {
    let total = Double(max(text.length - 1, 0)) * glyphDelay + glyphDuration
    guard elapsed < total else { return text }
    let result = NSMutableAttributedString(attributedString: text)
    let string = text.string as NSString
    var index = 0, location = 0
    while location < string.length {
      let range = string.rangeOfComposedCharacterSequence(at: location)
      let x = min(max(0, elapsed - Double(index) * glyphDelay) / glyphDuration, 1)
      let opacity = easeOut(x)
      if opacity < 1 {
        for key in [NSAttributedString.Key.foregroundColor, .underlineColor, .backgroundColor] {
          if let color = text.attribute(key, at: range.location, effectiveRange: nil) as? UIColor {
            result.addAttribute(key, value: color.withAlphaComponent(color.cgColor.alpha * opacity), range: range)
          }
        }
      }
      index += 1; location = NSMaxRange(range)
    }
    return result
  }

  /// `UnitCurve.easeOut`: the cubic Bézier (0, 0) (0.58, 1) (1, 1), y for x.
  nonisolated static func easeOut(_ x: Double) -> Double {
    guard x > 0 else { return 0 }
    guard x < 1 else { return 1 }
    let (x1, y1, x2, y2) = (0.0, 0.0, 0.58, 1.0)
    func bez(_ t: Double, _ a: Double, _ b: Double) -> Double { 3 * (1 - t) * (1 - t) * t * a + 3 * (1 - t) * t * t * b + t * t * t }
    var lo = 0.0, hi = 1.0, t = x
    for _ in 0..<30 {
      t = (lo + hi) / 2
      if bez(t, x1, x2) < x { lo = t } else { hi = t }
    }
    return bez(t, y1, y2)
  }

  /// Draws `text` where `Text` puts it: `Text` sets its first baseline on a whole pixel,
  /// `draw(with:)` leaves it fractional, so the text is moved by the difference. Underlines are
  /// drawn here from the font's own underline metrics, as `Text` draws them; TextKit's sit lower.
  nonisolated static func draw(_ text: NSAttributedString, in frame: CGRect, scale: CGFloat, underlineFallback: UIColor) {
    guard text.length > 0 else { return }
    let all = NSRange(location: 0, length: text.length)
    var ascender: CGFloat = 0
    var underlined: [NSRange] = []
    text.enumerateAttributes(in: all) { attributes, range, _ in
      if let font = attributes[.font] as? UIFont { ascender = max(ascender, font.ascender) }
      if let style = attributes[.underlineStyle] as? Int, style != 0 { underlined.append(range) }
    }
    let baseline = frame.minY + ascender
    let origin = CGPoint(x: frame.minX, y: frame.minY + (baseline * scale).rounded() / scale - baseline)
    guard !underlined.isEmpty else {
      text.draw(with: CGRect(origin: origin, size: frame.size), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
      return
    }
    let plain = NSMutableAttributedString(attributedString: text)
    plain.removeAttribute(.underlineStyle, range: all)
    let storage = NSTextStorage(attributedString: plain)
    let manager = NSLayoutManager()
    manager.usesFontLeading = true
    let container = NSTextContainer(size: CGSize(width: frame.width, height: .greatestFiniteMagnitude))
    container.lineFragmentPadding = 0
    manager.addTextContainer(container)
    storage.addLayoutManager(manager)
    let glyphs = manager.glyphRange(for: container)
    manager.drawBackground(forGlyphRange: glyphs, at: origin)
    manager.drawGlyphs(forGlyphRange: glyphs, at: origin)
    guard let context = UIGraphicsGetCurrentContext() else { return }
    for range in underlined {
      let attributes = text.attributes(at: range.location, effectiveRange: nil)
      let color = (attributes[.underlineColor] ?? attributes[.foregroundColor]) as? UIColor ?? underlineFallback
      let glyphRange = manager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
      manager.enumerateLineFragments(forGlyphRange: glyphRange) { line, _, _, lineGlyphs, _ in
        let part = NSIntersectionRange(lineGlyphs, glyphRange)
        // `Text` takes the underline's metrics from the font the text starts in (a 14pt link in
        // 13pt cell text is underlined at the 13pt font's position and weight).
        guard part.length > 0, let font = text.attribute(.font, at: 0, effectiveRange: nil) as? UIFont else { return }
        let position = CTFontGetUnderlinePosition(font as CTFont), thickness = CTFontGetUnderlineThickness(font as CTFont)
        let start = manager.location(forGlyphAt: part.location)
        let endX: CGFloat = {
          let next = NSMaxRange(part)
          if next < NSMaxRange(lineGlyphs) { return manager.location(forGlyphAt: next).x }
          return manager.boundingRect(forGlyphRange: part, in: container).maxX - line.minX
        }()
        // `Text` draws the line in whole points: as thick as the font's line rounded up, its
        // bottom edge the font's underline centre below the baseline, rounded.
        let height = thickness.rounded(.up)
        let bottom = origin.y + line.minY + start.y + (-position + thickness / 2).rounded()
        context.setFillColor(color.cgColor)
        if part.length > 1, manager.location(forGlyphAt: NSMaxRange(part) - 1).x < start.x {
          // Right-to-left text runs from right to left: underline where the glyphs are shown.
          manager.enumerateEnclosingRects(forGlyphRange: part, withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0), in: container) { box, _ in
            context.fill(CGRect(x: origin.x + box.minX, y: bottom - height, width: box.width, height: height))
          }
        } else {
          context.fill(CGRect(x: origin.x + line.minX + start.x, y: bottom - height, width: endX - start.x, height: height))
        }
      }
    }
  }

  // MARK: Links

  private func link(at point: CGPoint) -> URL? {
    let snap = shared.snapshot
    for (index, frame) in snap.grid.rowFrames.enumerated() where frame.contains(point) {
      for (col, cell) in snap.grid.rows[index].enumerated() where cell.frame.contains(point) {
        let text = snap.drawn[index][col]
        guard text.length > 0, cell.textFrame.contains(point) else { return nil }
        let storage = NSTextStorage(attributedString: text)
        let manager = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: cell.textFrame.width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        manager.usesFontLeading = true
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        let local = CGPoint(x: point.x - cell.textFrame.minX, y: point.y - cell.textFrame.minY)
        var fraction: CGFloat = 0
        let glyph = manager.glyphIndex(for: local, in: container, fractionOfDistanceThroughGlyph: &fraction)
        guard manager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container).contains(local) else { return nil }
        let index = manager.characterIndexForGlyph(at: glyph)
        switch text.attribute(tableLinkKey, at: index, effectiveRange: nil) {
        case let url as URL: return url
        case let string as String: return URL(string: string)
        default: return nil
        }
      }
    }
    return nil
  }

  override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
    guard gestureRecognizer === tap else { return super.gestureRecognizerShouldBegin(gestureRecognizer) }
    return link(at: gestureRecognizer.location(in: self)) != nil
  }

  @objc private func tapped(_ recognizer: UITapGestureRecognizer) {
    if let url = link(at: recognizer.location(in: self)) { openURL?(url) }
  }

  // MARK: Accessibility

  /// One element per cell, framed to its text as `Text`'s is, in header-then-rows order; each
  /// link in a cell is a child element, as `Text` exposes its links.
  override var accessibilityElements: [Any]? {
    get {
      if let cached = super.accessibilityElements { return cached }
      let snap = shared.snapshot
      let scale = contentScaleFactor
      func ceiled(_ v: CGFloat) -> CGFloat { (v * scale).rounded(.up) / scale }
      var elements: [Any] = []
      for (index, row) in snap.grid.rows.enumerated() {
        for (col, cell) in row.enumerated() {
          let text = snap.drawn[index][col]
          guard text.length > 0 else { continue }
          let element = UIAccessibilityElement(accessibilityContainer: self)
          element.accessibilityLabel = text.string
          element.accessibilityValue = cell.position
          element.accessibilityTraits = .staticText
          let used = text.boundingRect(with: CGSize(width: cell.textFrame.width, height: .greatestFiniteMagnitude),
                                       options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
          let width = min(ceiled(used.width), cell.textFrame.width)
          // Right-aligned text hugs the frame's right edge.
          let offset = snap.grid.rightToLeft ? cell.textFrame.width - width : 0
          element.accessibilityFrameInContainerSpace = CGRect(
            x: cell.textFrame.minX + offset, y: cell.textFrame.minY,
            width: width, height: ceiled(used.height))
          let links = linkElements(in: text, frame: cell.textFrame, offset: offset, container: element)
          if !links.isEmpty { element.accessibilityElements = links }
          elements.append(element)
        }
      }
      super.accessibilityElements = elements
      return elements
    }
    set { super.accessibilityElements = newValue }
  }

  private final class LinkElement: UIAccessibilityElement {
    var url: URL?
    weak var view: TableGridUIView?
    override func accessibilityActivate() -> Bool {
      guard let url, let open = view?.openURL else { return false }
      open(url); return true
    }
  }

  private func linkElements(in text: NSAttributedString, frame: CGRect, offset: CGFloat, container: UIAccessibilityElement) -> [UIAccessibilityElement] {
    var ranges: [(NSRange, URL)] = []
    text.enumerateAttribute(tableLinkKey, in: NSRange(location: 0, length: text.length)) { value, range, _ in
      if let url = (value as? URL) ?? (value as? String).flatMap(URL.init(string:)) { ranges.append((range, url)) }
    }
    guard !ranges.isEmpty else { return [] }
    let storage = NSTextStorage(attributedString: text)
    let manager = NSLayoutManager()
    manager.usesFontLeading = true
    let textContainer = NSTextContainer(size: CGSize(width: frame.width, height: .greatestFiniteMagnitude))
    textContainer.lineFragmentPadding = 0
    manager.addTextContainer(textContainer)
    storage.addLayoutManager(manager)
    return ranges.map { range, url in
      let element = LinkElement(accessibilityContainer: container)
      element.url = url; element.view = self
      element.accessibilityLabel = text.attributedSubstring(from: range).string
      element.accessibilityIdentifier = url.absoluteString
      element.accessibilityTraits = .link
      let glyphs = manager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
      let rect = manager.boundingRect(forGlyphRange: glyphs, in: textContainer)
      element.accessibilityFrameInContainerSpace = rect.offsetBy(dx: -offset, dy: 0)  // its container is the cell's element
      return element
    }
  }
}
#endif
