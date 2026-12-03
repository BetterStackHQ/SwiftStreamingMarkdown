//
//  Copyright (c) Microsoft Corporation. All rights reserved.
//  Licensed under the MIT License. See LICENSE in the project root for license information.
//

#if canImport(UIKit)
import SwiftUI
import UIKit

// MARK: - Opt-in

private struct MergesProseBlocksKey: EnvironmentKey {
  static let defaultValue = false
}

extension EnvironmentValues {
  /// Whether runs of prose blocks (paragraphs, headings and lists of them) are drawn as one
  /// text view instead of one view per block. See `View.markdownMergesProseBlocks(_:)`.
  var markdownMergesProseBlocks: Bool {
    get { self[MergesProseBlocksKey.self] }
    set { self[MergesProseBlocksKey.self] = newValue }
  }
}

extension View {
  /// Draw each run of consecutive paragraphs, headings and lists as one text view, laid out to
  /// match the per-block views. A long document then builds a handful of text views instead of
  /// one per paragraph and list item, which is what made long documents slow to lay out.
  /// Code blocks, tables, quotes, math and images keep their own views. Streaming documents
  /// (`shouldAnimateText`) keep one view per block, since they animate per block.
  public func markdownMergesProseBlocks(_ merges: Bool = true) -> some View {
    environment(\.markdownMergesProseBlocks, merges)
  }
}

// MARK: - Grouping

/// A block of a document as `BlockView` draws it: one block on its own, or a run of prose
/// blocks drawn into one text view.
enum BlockSegment: Identifiable {
  case single(MarkdownRenderable)
  case prose(id: String, blocks: [MarkdownRenderable])

  var id: String {
    switch self {
    case .single(let renderable): renderable.id
    case .prose(let id, _): id
    }
  }

  /// Consecutive prose blocks become one `.prose` segment; everything else stays `.single`.
  static func segments(_ renderables: [MarkdownRenderable]) -> [BlockSegment] {
    var segments: [BlockSegment] = []
    var run: [MarkdownRenderable] = []
    func flush() {
      guard let first = run.first else { return }
      segments.append(.prose(id: "prose-" + first.id, blocks: run))
      run = []
    }
    for renderable in renderables {
      if renderable.isProse {
        run.append(renderable)
      } else {
        flush()
        segments.append(.single(renderable))
      }
    }
    flush()
    return segments
  }
}

extension MarkdownRenderable {
  /// Text-only blocks a single text view can lay out exactly like the per-block views:
  /// paragraphs, headings, and lists whose items hold only such blocks.
  var isProse: Bool {
    switch self {
    case .paragraph, .heading:
      return true
    case .orderedList(_, let items, _), .unorderedList(_, let items, _):
      return items.allSatisfy { !$0.children.isEmpty && $0.children.allSatisfy(\.isProse) }
    default:
      return false
    }
  }
}

// MARK: - Markers

/// A list marker drawn beside the text by `ParagraphUIView` (as a layer, like the inline code
/// chip), so it never changes the line's height. Stored on the first character of a list
/// item's first line.
final class ProseListMarker: NSObject {
  enum Kind {
    case bullet(filled: Bool)
    case checkbox(checked: Bool)
    case number(String, font: MDFont, color: UIColor)
    case badge(String, MarkdownRenderConfig.OrderedListBadgeStyle)
  }

  let kind: Kind
  /// Leading edge of the marker's column, in text container coordinates.
  let x: CGFloat
  /// Width of the marker's column (the marker is drawn at its leading edge for numbers, and
  /// centred for bullets, as the per-block list views do).
  let width: CGFloat
  /// The font of the item's first line: the marker is centred on that line.
  let lineFont: MDFont

  /// The marker's height, as the per-block list row lays it out.
  var height: CGFloat {
    switch kind {
    case .bullet: ProseListMetrics.bulletSize
    case .checkbox: ProseListMetrics.checkboxSize
    case .number(_, let font, _): font.lineHeight
    case .badge(_, let badge): badge.size
    }
  }

  init(kind: Kind, x: CGFloat, width: CGFloat, lineFont: MDFont) {
    self.kind = kind
    self.x = x
    self.width = width
    self.lineFont = lineFont
  }
}

extension NSAttributedString.Key {
  static let proseListMarker = NSAttributedString.Key("SwiftStreamingMarkdown.proseListMarker")
  /// Marks the range of one source block (paragraph, heading or list item line) inside a
  /// merged prose text, for selection and accessibility. Value: `ProseBlockInfo`.
  static let proseBlock = NSAttributedString.Key("SwiftStreamingMarkdown.proseBlock")
  /// The gap above a block before `ProseBlockRounding` adds the previous block's rounding.
  static let proseBaseSpacing = NSAttributedString.Key("SwiftStreamingMarkdown.proseBaseSpacing")
}

/// What a range of merged prose text was before merging, so the text view can keep selection
/// and VoiceOver per block.
final class ProseBlockInfo: NSObject {
  let isHeader: Bool
  /// VoiceOver label of a list item ("List with 3 items, item 1: …"), nil for other blocks.
  let itemLabel: String?

  init(isHeader: Bool, itemLabel: String?) {
    self.isHeader = isHeader
    self.itemLabel = itemLabel
  }
}

// MARK: - Layout constants shared with the per-block views

/// The per-block list views' geometry, in one place so the merged layout matches it.
enum ProseListMetrics {
  /// `UnorderedListView`: the marker column is 22 pt, then 1 pt before the text.
  static let bulletColumn: CGFloat = 22
  static let bulletGap: CGFloat = 1
  static let bulletItemSpacing: CGFloat = 8
  static let bulletNestingIndent: CGFloat = 8
  static let bulletSize: CGFloat = 4
  static let checkboxSize: CGFloat = 12
  /// A `Spacer()`'s minimum length in an `HStack`: `SingleBlockView` puts one after every
  /// paragraph and heading, and each list row another after its content.
  static let spacerMinimum: CGFloat = 8
}

// MARK: - Builder

/// Builds the one attributed string a `.prose` segment draws, with paragraph styles that
/// reproduce the per-block views' indents and gaps.
struct ProseFlowBuilder {
  let config: MarkdownRenderConfig
  /// The screen's pixels per point, which SwiftUI rounds view sizes to.
  let displayScale: CGFloat

  /// The paragraph line spacing `SingleBlockView` gives a `.paragraph` (headings get none).
  static let paragraphLineSpacing: CGFloat = 5

  private var output = NSMutableAttributedString()
  /// Gap owed before the next emitted line block.
  private var pendingGap: CGFloat = 0

  init(config: MarkdownRenderConfig, displayScale: CGFloat) {
    self.config = config
    self.displayScale = displayScale
  }

  static func build(_ blocks: [MarkdownRenderable], config: MarkdownRenderConfig, displayScale: CGFloat = 3) -> NSMutableAttributedString {
    var builder = ProseFlowBuilder(config: config, displayScale: displayScale)
    builder.appendBlocks(blocks, indent: 0, spacing: config.blockSpacing)
    return builder.output
  }

  /// `BlockView`: blocks stacked with `spacing` between them.
  private mutating func appendBlocks(_ blocks: [MarkdownRenderable], indent: CGFloat, spacing: CGFloat) {
    for (index, block) in blocks.enumerated() {
      if index > 0 { pendingGap = spacing }
      appendBlock(block, indent: indent)
    }
  }

  /// `tailReserve`: the width the per-block views keep free right of the text (their spacers).
  private mutating func appendBlock(_ block: MarkdownRenderable, indent: CGFloat, marker: ProseListMarker? = nil, itemLabel: String? = nil,
                                    textIndent: CGFloat? = nil, tailReserve: CGFloat = ProseListMetrics.spacerMinimum) {
    switch block {
    case .paragraph(_, let content):
      appendLine(content, lineSpacing: Self.paragraphLineSpacing, firstLineIndent: textIndent ?? indent, indent: textIndent ?? indent, tailReserve: tailReserve, marker: marker, info: ProseBlockInfo(isHeader: false, itemLabel: itemLabel))
    case .heading(_, _, let content):
      appendLine(content, lineSpacing: nil, firstLineIndent: textIndent ?? indent, indent: textIndent ?? indent, tailReserve: tailReserve, marker: marker, info: ProseBlockInfo(isHeader: true, itemLabel: itemLabel))
    case .unorderedList(_, let items, let nestedLevel):
      appendUnorderedList(items, nestedLevel: nestedLevel, indent: indent)
    case .orderedList(_, let items, let start):
      appendOrderedList(items, start: start, indent: indent)
    default:
      assertionFailure("Only prose blocks reach ProseFlowBuilder")
    }
  }

  private mutating func appendUnorderedList(_ items: [MarkdownListItem], nestedLevel: Int, indent: CGFloat) {
    let listIndent = indent + CGFloat(nestedLevel) * ProseListMetrics.bulletNestingIndent
    let textIndent = listIndent + ProseListMetrics.bulletColumn + ProseListMetrics.bulletGap
    for (index, item) in items.enumerated() {
      if index > 0 { pendingGap = ProseListMetrics.bulletItemSpacing }
      let kind: ProseListMarker.Kind = item.checkbox.map { .checkbox(checked: $0 == .checked) }
        ?? .bullet(filled: nestedLevel % 2 == 0)
      appendItem(item, kind: kind, markerX: listIndent, markerWidth: ProseListMetrics.bulletColumn, textIndent: textIndent,
                 contentSpacing: ProseListMetrics.bulletGap,
                 label: unorderedLabel(item, index: index, count: items.count),
                 nestedIndent: listIndent, spacing: ProseListMetrics.bulletItemSpacing)
    }
  }

  private mutating func appendOrderedList(_ items: [MarkdownListItem], start: Int, indent: CGFloat) {
    let marker = config.orderedListStyle.orderedListMarker
    for (index, item) in items.enumerated() {
      if index > 0 { pendingGap = marker.itemSpacing }
      let number = start + index
      let kind: ProseListMarker.Kind
      let markerWidth: CGFloat
      switch marker {
      case .plain:
        let font = config.orderedListStyle.textFonts.bold ?? config.orderedListStyle.textFonts.normal
        let text = "\(number)."
        kind = .number(text, font: font, color: MDColor(config.orderedListStyle.textColor))
        markerWidth = Self.textWidth(text, font: font, kerning: config.orderedListStyle.textFonts.preferredLetterSpacing, scale: displayScale)
      case .badge(let badge):
        kind = .badge("\(number)", badge)
        markerWidth = badge.size
      }
      let label: String? = item.children.first.flatMap { child -> String? in
        guard case .paragraph(_, let contents) = child else { return nil }
        return markdownListAccessibilityLabel(for: contents.string, at: index, length: items.count)
      }
      appendItem(item, kind: kind, markerX: indent, markerWidth: markerWidth,
                 textIndent: indent + markerWidth + marker.contentSpacing, contentSpacing: marker.contentSpacing,
                 label: label, nestedIndent: indent + marker.nestedIndent, spacing: marker.itemSpacing)
    }
  }

  /// One list item: its first block beside the marker, the rest stacked below it.
  private mutating func appendItem(_ item: MarkdownListItem, kind: ProseListMarker.Kind, markerX: CGFloat, markerWidth: CGFloat,
                                   textIndent: CGFloat, contentSpacing: CGFloat, label: String?, nestedIndent: CGFloat, spacing: CGFloat) {
    // The row's spacing before its trailing Spacer, that Spacer, and the block's own Spacer.
    let rowReserve = contentSpacing + 2 * ProseListMetrics.spacerMinimum
    guard let first = item.children.first else { return }
    let marker = ProseListMarker(kind: kind, x: markerX, width: markerWidth, lineFont: Self.firstFont(of: first))
    switch first {
    case .paragraph, .heading:
      appendBlock(first, indent: markerX, marker: marker, itemLabel: label, textIndent: textIndent, tailReserve: rowReserve)
    default:
      // A list as an item's first block: the marker sits beside its first line.
      pendingMarker = marker
      appendBlock(first, indent: textIndent)
    }
    if item.children.count > 1 {
      pendingGap = spacing
      appendBlocks(Array(item.children.dropFirst()), indent: nestedIndent, spacing: config.blockSpacing)
    }
  }

  private var pendingMarker: ProseListMarker?

  private mutating func appendLine(_ content: NSAttributedString, lineSpacing: CGFloat?, firstLineIndent: CGFloat, indent: CGFloat, tailReserve: CGFloat,
                                   marker: ProseListMarker?, info: ProseBlockInfo) {
    let line = NSMutableAttributedString(attributedString: content)
    let style = NSMutableParagraphStyle()
    style.alignment = .left
    style.lineSpacing = lineSpacing ?? 0
    style.firstLineHeadIndent = firstLineIndent
    style.headIndent = indent
    style.tailIndent = -tailReserve
    style.paragraphSpacingBefore = output.length == 0 ? 0 : pendingGap
    if lineSpacing == nil, line.length > 0,
       let existing = line.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle {
      // Headings keep their own paragraph style apart from indent and gap.
      style.setParagraphStyle(existing)
      style.firstLineHeadIndent = firstLineIndent
      style.headIndent = indent
      style.tailIndent = -tailReserve
      style.paragraphSpacingBefore = output.length == 0 ? 0 : pendingGap
    }
    if output.length > 0 {
      // In one text view TextKit also puts a paragraph's line spacing above its first line,
      // where a text view of its own adds nothing, so the gap gives that much back.
      style.paragraphSpacingBefore = max(0, pendingGap - style.lineSpacing)
    }
    pendingGap = 0
    let range = NSRange(location: 0, length: line.length)
    // A hard line break inside a block starts a paragraph with no gap above it, as it does in
    // the block's own text view; only the block's first paragraph carries the gap.
    let continuation = style.mutableCopy() as! NSMutableParagraphStyle
    continuation.paragraphSpacingBefore = 0
    line.addAttribute(.paragraphStyle, value: continuation, range: range)
    let first = (line.string as NSString).paragraphRange(for: NSRange(location: 0, length: 0))
    line.addAttribute(.paragraphStyle, value: style, range: first)
    line.addAttribute(.proseBlock, value: info, range: range)
    if line.length > 0 {
      line.addAttribute(.proseBaseSpacing, value: style.paragraphSpacingBefore, range: NSRange(location: 0, length: 1))
    }
    if let marker = marker ?? pendingMarker, line.length > 0 {
      line.addAttribute(.proseListMarker, value: marker, range: NSRange(location: 0, length: 1))
      pendingMarker = nil
    }
    if output.length > 0 {
      // The break ends the previous block, so it carries that block's attributes.
      var attributes = output.attributes(at: output.length - 1, effectiveRange: nil)
      attributes[.proseListMarker] = nil
      attributes[.proseBaseSpacing] = nil
      attributes[.attachment] = nil
      attributes[.link] = nil
      output.append(NSAttributedString(string: "\n", attributes: attributes))
    }
    output.append(line)
  }

  private func unorderedLabel(_ item: MarkdownListItem, index: Int, count: Int) -> String? {
    guard case .paragraph(_, let contents) = item.children.first else { return nil }
    let label = markdownListAccessibilityLabel(for: contents.string, at: index, length: count)
    switch item.checkbox {
    case .checked: return "\(label), \(String.taskListItemChecked)"
    case .unchecked: return "\(label), \(String.taskListItemUnchecked)"
    case .none: return label
    }
  }

  private static func firstFont(of block: MarkdownRenderable) -> MDFont {
    switch block {
    case .paragraph(_, let content), .heading(_, _, let content):
      if content.length > 0, let citation = content.attribute(.attachment, at: 0, effectiveRange: nil) as? InlineCitationAttachment {
        return citation.font
      }
      var found: MDFont?
      content.enumerateAttribute(.font, in: NSRange(location: 0, length: content.length)) { value, _, stop in
        if let font = value as? MDFont { found = font; stop.pointee = true }
      }
      return found ?? Typography.base.mdFont
    default:
      return Typography.base.mdFont
    }
  }

  /// The width SwiftUI gives `Text(verbatim:)` in this font (`OrderedListView`'s marker).
  static func textWidth(_ text: String, font: MDFont, kerning: CGFloat?, scale: CGFloat) -> CGFloat {
    var attributes: [NSAttributedString.Key: Any] = [.font: font]
    // SwiftUI keeps the font's own pair kerning under `.kerning(0)`; `.kern: 0` would turn it off.
    if let kerning, kerning != 0 { attributes[.kern] = kerning }
    // SwiftUI sizes the marker's `Text` up to a whole screen pixel, not a whole point.
    return ceil((text as NSString).size(withAttributes: attributes).width * scale) / scale
  }
}

// MARK: - View

/// A `.prose` segment: its blocks drawn into one `ParagraphView`.
struct ProseFlowView: View {
  @Environment(\.markdownConfig) var config: MarkdownRenderConfig
  @Environment(\.displayScale) var displayScale: CGFloat
  let blocks: [MarkdownRenderable]

  var body: some View {
    // Full width: each block's paragraph style keeps the room its own row's spacers kept.
    ParagraphView(contents: ProseFlowCache.shared.text(for: blocks, config: config, displayScale: displayScale))
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// Builds each segment's text once per document and config: SwiftUI evaluates `body` often,
/// and the text is compared by value on every update. An entry is reused only for the very same
/// parsed blocks (the same text objects, held by the entry) and an equal config.
@MainActor
final class ProseFlowCache {
  static let shared = ProseFlowCache()

  private final class Entry {
    let sources: [NSAttributedString]
    let config: MarkdownRenderConfig
    let displayScale: CGFloat
    let text: NSMutableAttributedString
    init(sources: [NSAttributedString], config: MarkdownRenderConfig, displayScale: CGFloat, text: NSMutableAttributedString) {
      self.sources = sources
      self.config = config
      self.displayScale = displayScale
      self.text = text
    }
  }

  private let cache = NSCache<NSString, Entry>()

  init() {
    cache.countLimit = 500
  }

  func text(for blocks: [MarkdownRenderable], config: MarkdownRenderConfig, displayScale: CGFloat) -> NSMutableAttributedString {
    let sources = Self.sources(of: blocks)
    let key = blocks.map(\.id).joined(separator: "|") as NSString
    if let entry = cache.object(forKey: key), entry.config == config, entry.displayScale == displayScale, entry.sources.count == sources.count,
       zip(entry.sources, sources).allSatisfy({ $0 === $1 }) {
      return entry.text
    }
    let text = ProseFlowBuilder.build(blocks, config: config, displayScale: displayScale)
    cache.setObject(Entry(sources: sources, config: config, displayScale: displayScale, text: text), forKey: key)
    return text
  }

  /// Every text object the blocks are built from, in order.
  private static func sources(of blocks: [MarkdownRenderable]) -> [NSAttributedString] {
    blocks.flatMap { block -> [NSAttributedString] in
      switch block {
      case .paragraph(_, let content), .heading(_, _, let content):
        return [content]
      case .orderedList(_, let items, _), .unorderedList(_, let items, _):
        return items.flatMap { sources(of: $0.children) }
      default:
        return []
      }
    }
  }
}
#endif

#if canImport(UIKit)
// MARK: - Marker drawing

/// Draws a list marker as the per-block list views do (`UnorderedListView.bulletView`,
/// `OrderedListView.markerView`).
@MainActor
enum ProseListMarkerRenderer {
  private static let cache = NSCache<NSString, UIImage>()

  static func image(for marker: ProseListMarker, traits: UITraitCollection) -> UIImage {
    let scale = traits.displayScale > 0 ? traits.displayScale : 1
    let scheme: ColorScheme = traits.userInterfaceStyle == .dark ? .dark : .light
    switch marker.kind {
    case .bullet(let filled):
      return rendered(ListMarkerViews.symbol(filled ? "circle.fill" : "circle", size: ProseListMetrics.bulletSize),
                      key: "bullet \(filled)", scheme: scheme, scale: scale)
    case .checkbox(let checked):
      return rendered(ListMarkerViews.symbol(checked ? "checkmark.square.fill" : "square", size: ProseListMetrics.checkboxSize),
                      key: "checkbox \(checked)", scheme: scheme, scale: scale)
    case .number(let text, let font, let color):
      let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color.resolvedColor(with: traits)]
      let string = NSAttributedString(string: text, attributes: attributes)
      let size = CGSize(width: ceil(string.size().width), height: ceil(font.lineHeight))
      return UIGraphicsImageRenderer(size: size, format: UIGraphicsImageRendererFormat(for: traits)).image { _ in
        string.draw(at: .zero)
      }
    case .badge(let text, let badge):
      return rendered(ListMarkerViews.badge(text, badge),
                      key: "badge \(text) \(badge.hashValue)",
                      scheme: scheme, scale: scale)
    }
  }

  /// The marker as SwiftUI draws it in a list row.
  private static func rendered(_ view: some View, key: String, scheme: ColorScheme, scale: CGFloat) -> UIImage {
    let cacheKey = "\(key) \(scheme) \(scale)" as NSString
    if let image = cache.object(forKey: cacheKey) { return image }
    let renderer = ImageRenderer(content: view.environment(\.colorScheme, scheme))
    renderer.scale = scale
    let image = renderer.uiImage ?? UIImage()
    cache.setObject(image, forKey: cacheKey)
    return image
  }
}
#endif

#if canImport(UIKit)
/// A block drawn in a text view of its own is as tall as its text rounded up to a whole point
/// (`ParagraphView.sizeThatFits`). In merged prose each block's rounding is added to the gap
/// above the next block, so every block starts where it did with one view per block.
@MainActor
enum ProseBlockRounding {
  struct Result {
    var changed = false
    /// Room a list marker taller than its line needs above the first block and below the
    /// last, which a text's paragraph spacing can't give: the view's insets do.
    var top: CGFloat = 0
    var bottom: CGFloat = 0
  }

  private static func setSpacing(after spacing: CGFloat, in storage: NSMutableAttributedString, paragraph: NSRange) -> Bool {
    guard paragraph.length > 0,
          let style = storage.attribute(.paragraphStyle, at: paragraph.location, effectiveRange: nil) as? NSParagraphStyle,
          abs(style.paragraphSpacing - spacing) > 0.001 else { return false }
    storage.enumerateAttribute(.paragraphStyle, in: paragraph) { value, range, _ in
      guard let current = value as? NSParagraphStyle else { return }
      let updated = current.mutableCopy() as! NSMutableParagraphStyle
      updated.paragraphSpacing = spacing
      storage.addAttribute(.paragraphStyle, value: updated, range: range)
    }
    return true
  }

  /// Updates the gaps for `width`. Each block's text lands where its own view's text did:
  /// SwiftUI stacks the views at exact positions and snaps each to the screen's pixel grid
  /// (`scale` pixels per point), so a block starts at that snapped position here too.
  @discardableResult
  static func apply(to storage: NSMutableAttributedString, width: CGFloat, scale: CGFloat) -> Result {
    var result = Result()
    guard width > 0, width.isFinite, storage.length > 0 else { return result }
    let scale = scale > 0 ? scale : 1
    func snapped(_ y: CGFloat) -> CGFloat { (y * scale - 0.001).rounded(.up) / scale }
    var changed = false
    // Where the previous block's own view would have ended (`exactEnd`), and where its text
    // ends here (`mergedEnd`); nil before the first block or after a block without gaps.
    var exactEnd: CGFloat?
    var mergedEnd: CGFloat = 0
    var end: CGFloat = 0
    var previousLast: NSRange?
    storage.beginEditing()
    for block in ProseBlocks.ranges(in: storage) {
      guard let base = storage.attribute(.proseBaseSpacing, at: block.location, effectiveRange: nil) as? CGFloat,
            let style = storage.attribute(.paragraphStyle, at: block.location, effectiveRange: nil) as? NSParagraphStyle else {
        exactEnd = nil
        previousLast = nil
        continue
      }
      // A list row centres its marker on the item's first line; a marker taller than that
      // line makes the row reach above the text (and below a short item).
      let marker = storage.attribute(.proseListMarker, at: block.location, effectiveRange: nil) as? ProseListMarker
      let lineHalf = marker.map { $0.lineFont.lineHeight / 2 } ?? 0
      let markerHalf = (marker?.height ?? 0) / 2
      let above = max(0, markerHalf - lineHalf)
      let exactTop: CGFloat
      let spacing: CGFloat
      if block.location == 0 {
        exactTop = above
        result.top = snapped(above)
        spacing = 0
      } else if let previous = exactEnd {
        exactTop = previous + base + above
        spacing = max(0, snapped(exactTop) - mergedEnd)
      } else {
        exactTop = mergedEnd + base + above
        spacing = base + above
      }
      let text = storage.string as NSString
      let first = text.paragraphRange(for: NSRange(location: block.location, length: 0))
      let firstInBlock = NSIntersectionRange(first, block)
      // The gap ends the previous paragraph rather than starting this one: TextKit draws each
      // paragraph in its own layer from the paragraph's top, so this block's layer starts on
      // the whole point its own view started on, and its glyphs fall on the same pixels.
      if let previous = previousLast {
        changed = setSpacing(after: spacing, in: storage, paragraph: previous) || changed
      }
      if style.paragraphSpacingBefore != 0 {
        let updated = style.mutableCopy() as! NSMutableParagraphStyle
        updated.paragraphSpacingBefore = 0
        storage.addAttribute(.paragraphStyle, value: updated, range: firstInBlock)
        changed = true
      }
      previousLast = text.paragraphRange(for: NSRange(location: NSMaxRange(block) - (block.length > 0 ? 1 : 0), length: 0))
      // The block measured on its own, as its own text view would be.
      let alone = NSMutableAttributedString(attributedString: storage.attributedSubstring(from: block))
      let firstStyle = style.mutableCopy() as! NSMutableParagraphStyle
      firstStyle.paragraphSpacingBefore = 0
      alone.addAttribute(.paragraphStyle, value: firstStyle, range: NSRange(location: 0, length: firstInBlock.length))
      let height = ProseBlockMeasurer.height(of: alone, width: width)
      let rounded = height.rounded(.up)
      let below = max(0, lineHalf + markerHalf - rounded)
      let mergedTop = block.location == 0 ? result.top : mergedEnd + spacing
      mergedEnd = mergedTop + height
      exactEnd = exactTop + rounded + below
      end = exactTop + rounded + below
    }
    if let previous = previousLast {
      changed = setSpacing(after: 0, in: storage, paragraph: previous) || changed
    }
    storage.endEditing()
    result.changed = changed
    result.bottom = max(0, end - mergedEnd)
    return result
  }
}
#endif

#if canImport(UIKit)
/// Measures a block as its own text view would be measured: the same text system and
/// settings as `ParagraphUIView`, so merged blocks land exactly where their views did.
@MainActor
enum ProseBlockMeasurer {

  static func height(of text: NSAttributedString, width: CGFloat) -> CGFloat {
    text.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                      options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil).height
  }
}

/// The blocks of a merged prose text: each block's range, without the break that ends it.
enum ProseBlocks {
  static func ranges(in text: NSAttributedString) -> [NSRange] {
    var ranges: [NSRange] = []
    let string = text.string as NSString
    text.enumerateAttribute(.proseBlock, in: NSRange(location: 0, length: text.length)) { value, range, _ in
      guard value != nil else { return }
      var block = range
      if block.length > 0, NSMaxRange(block) < text.length, string.character(at: NSMaxRange(block) - 1) == 0x0A {
        block.length -= 1
      }
      ranges.append(block)
    }
    return ranges
  }
}
#endif
