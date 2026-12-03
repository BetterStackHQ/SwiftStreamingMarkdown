//
//  Copyright (c) Microsoft Corporation. All rights reserved.
//  Licensed under the MIT License. See LICENSE in the project root for license information.
//

import Foundation
import SwiftUI

/// Aggregate styling and behavior configuration applied to a `MarkdownView`.
///
/// `MarkdownRenderConfig` bundles fonts, colors, citation behavior, and the
/// optional context-menu definition into a single value passed to the view.
/// Use `MarkdownRenderConfig.default` or the `with…` builders on the type for
/// incremental overrides.
public struct MarkdownRenderConfig: Hashable, Sendable {
  /// When `true`, newly appended text fades in instead of appearing instantly.
  public let shouldAnimateText: Bool
  /// Disables cmark's smart-quote/dash substitution during parsing; upstream-escaped literal text can otherwise still be rewritten by it.
  public let disableSmartTypography: Bool
  /// Styling applied to block-quote content.
  public let blockQuoteStyle: MarkdownTextStyle
  /// Per-level heading styling.
  public let headingStyle: MarkdownHeadingTextStyle
  /// Styling applied to ordered list items.
  public let orderedListStyle: MarkdownTextStyle
  /// Styling applied to paragraph text.
  public let paragraphStyle: MarkdownTextStyle
  /// Styling applied to tables.
  public let tableStyle: MarkdownTableTextStyle
  /// Styling applied to inline runs such as bold, links, and inline code.
  public let inlineStyle: MarkdownInlineTextStyle
  /// Optional context-menu provider invoked on text selection. `nil` disables
  /// the custom menu and falls back to the system menu.
  public let textContextMenu: TextContextMenu?
  /// Configuration that controls inline citation parsing and rendering.
  public let citationConfig: CitationConfig
  /// Configuration that controls how inline images (`![alt](source)` inside a paragraph) render.
  public let inlineImageConfig: InlineImageConfig
  /// Configuration that controls code-block syntax-highlighting styling.
  public let codeBlockConfig: CodeBlockConfig
  /// Vertical spacing between adjacent blocks (paragraphs, headings,
  /// code blocks, lists, etc.). Defaults to 30.
  public let blockSpacing: CGFloat
  /// Configuration for the built-in "Select more text" edit-menu action and the
  /// modal it presents. Enabled by default.
  public let textSelectionConfig: TextSelectionConfig
  /// Color of the horizontal rule rendered for a thematic break (`---`).
  public let thematicBreakColor: Color

  /// Configuration controlling whether and how Markdown images are rendered as
  /// block-level content.
  ///
  /// When enabled, image-only paragraphs are rendered as block images (loaded
  /// asynchronously). Pair with `MarkdownParseOption.imageSupport` so that
  /// images embedded alongside text are split out into their own blocks.
  ///
  /// - Important: Image support is **experimental**. The behavior, API, and
  ///   rendering output may change in future releases. Defaults to `.disabled`.
  public let imageConfig: ImageConfig

  /// Font and color style for a uniformly-styled run of markdown text.
  public struct MarkdownTextStyle: Hashable, Sendable {
    /// Font set used for normal, bold, and italic variants.
    public let textFonts: TextFonts
    /// Foreground color applied to the text.
    public let textColor: Color
    /// How an ordered list draws its item numbers. Read only when this style is the
    /// `orderedListStyle`; every other style ignores it. Defaults to `.plain`.
    public let orderedListMarker: OrderedListMarker
    /// The number the document's first top-level ordered list starts at, for a host that
    /// renders the later items of a list on their own; every other list starts at 1, as
    /// the source's own numbers are ignored. Read only when this style is the
    /// `orderedListStyle`. Defaults to 1.
    public let firstListNumber: Int

    /// Create a text style with the given fonts and foreground color.
    public init(textFonts: TextFonts, textColor: Color, orderedListMarker: OrderedListMarker = .plain, firstListNumber: Int = 1) {
      self.textFonts = textFonts
      self.textColor = textColor
      self.orderedListMarker = orderedListMarker
      self.firstListNumber = firstListNumber
    }
  }

  /// How an ordered list draws its item numbers.
  public enum OrderedListMarker: Hashable, Sendable {
    /// "1." in the style's bold face, beside the item.
    case plain
    /// The number centred in a filled, bordered, rounded square beside the item; the
    /// item's nested blocks are indented to the item text.
    case badge(OrderedListBadgeStyle)
  }

  /// The square an `OrderedListMarker.badge` draws its number in.
  public struct OrderedListBadgeStyle: Hashable, Sendable {
    /// Width and height of the square.
    public let size: CGFloat
    public let cornerRadius: CGFloat
    /// The number's font.
    public let font: MDFont
    /// The number's color.
    public let textColor: Color
    public let fillColor: Color
    public let borderColor: Color
    public let borderWidth: CGFloat
    /// Horizontal gap between the square and the item text.
    public let contentSpacing: CGFloat
    /// Vertical gap between items.
    public let itemSpacing: CGFloat

    public init(
      size: CGFloat,
      cornerRadius: CGFloat,
      font: MDFont,
      textColor: Color,
      fillColor: Color,
      borderColor: Color,
      borderWidth: CGFloat = 1,
      contentSpacing: CGFloat,
      itemSpacing: CGFloat
    ) {
      self.size = size
      self.cornerRadius = cornerRadius
      self.font = font
      self.textColor = textColor
      self.fillColor = fillColor
      self.borderColor = borderColor
      self.borderWidth = borderWidth
      self.contentSpacing = contentSpacing
      self.itemSpacing = itemSpacing
    }
  }

  /// Styling applied to markdown tables, covering both header and body cells
  /// plus chrome such as borders and the "view full table" action button.
  public struct MarkdownTableTextStyle: Hashable, Sendable {
    /// Font set used in both header and body cells.
    public let textFonts: TextFonts
    /// Foreground color applied to header cell text.
    public let headerTextColor: Color
    /// Foreground color applied to body cell text.
    public let regularTextColor: Color
    /// Background color of the header row.
    public let headerBackgroundColor: Color
    /// Color used for table borders and dividers.
    public let borderColor: Color
    /// Tint color of the action button shown in the table footer.
    public let actionButtonColor: Color
    /// Whether tapping a table expands it to reveal the copy/download action buttons.
    /// Off by default: the buttons are chat chrome most hosts don't want.
    public let showsActionButtons: Bool
    /// Whether a vertical divider separates neighbouring columns. Off gives the
    /// row-separators-only look of an HTML `prose` table.
    public let showsColumnDividers: Bool
    /// Whether the table is outlined by a rounded border.
    public let showsOuterBorder: Bool
    /// Whether header cells render in `textFonts.bold`, like an HTML `th`.
    public let boldsHeader: Bool
    /// Whether a table narrower than its viewport stretches to fill the available
    /// width, with the last column taking the remainder. Off by default, keeping the
    /// content-hugging layout; a full-width host (a phone sheet) turns it on so a
    /// short key/value table doesn't leave the right half of the screen empty.
    public let stretchesToAvailableWidth: Bool

    /// Create a table style with the supplied fonts and color palette.
    public init(
      textFonts: TextFonts,
      headerTextColor: Color,
      regularTextColor: Color,
      headerBackgroundColor: Color,
      borderColor: Color,
      actionButtonColor: Color,
      showsActionButtons: Bool = false,
      showsColumnDividers: Bool = true,
      showsOuterBorder: Bool = true,
      boldsHeader: Bool = false,
      stretchesToAvailableWidth: Bool = false
    ) {
      self.textFonts = textFonts
      self.headerTextColor = headerTextColor
      self.regularTextColor = regularTextColor
      self.headerBackgroundColor = headerBackgroundColor
      self.borderColor = borderColor
      self.actionButtonColor = actionButtonColor
      self.showsActionButtons = showsActionButtons
      self.showsColumnDividers = showsColumnDividers
      self.showsOuterBorder = showsOuterBorder
      self.boldsHeader = boldsHeader
      self.stretchesToAvailableWidth = stretchesToAvailableWidth
    }
  }

  /// Per-level fonts and shared foreground color for markdown headings.
  public struct MarkdownHeadingTextStyle: Hashable, Sendable {
    /// Font set for level-1 headings.
    public let h1Font: TextFonts
    /// Font set for level-2 headings.
    public let h2Font: TextFonts
    /// Font set for level-3 headings.
    public let h3Font: TextFonts
    /// Font set for level-4 headings.
    public let h4Font: TextFonts
    /// Font set for level-5 headings.
    public let h5Font: TextFonts
    /// Font set for level-6 headings.
    public let h6Font: TextFonts
    /// Foreground color shared by every heading level.
    public let textColor: Color

    /// Create a heading style with explicit fonts per level and a shared color.
    public init(h1Font: TextFonts, h2Font: TextFonts, h3Font: TextFonts, h4Font: TextFonts, h5Font: TextFonts, h6Font: TextFonts, textColor: Color) {
      self.h1Font = h1Font
      self.h2Font = h2Font
      self.h3Font = h3Font
      self.h4Font = h4Font
      self.h5Font = h5Font
      self.h6Font = h6Font
      self.textColor = textColor
    }
  }

  /// Styling for inline runs: bold emphasis, links, and inline code spans.
  public struct MarkdownInlineTextStyle: Hashable, Sendable {
    /// Foreground color applied to bold-emphasis runs.
    public let boldTextColor: Color
    /// Font used for link runs.
    public let linkTextFont: MDFont
    /// Foreground color applied to link runs.
    public let linkTextColor: Color
    /// Underline style applied to link runs. Defaults to no underline, matching upstream behavior.
    public let linkUnderlineStyle: NSUnderlineStyle
    /// Font used for inline code spans.
    public let codeTextFont: MDFont
    /// Foreground color applied to inline code spans.
    public let codeTextColor: Color
    /// Background fill behind inline code spans.
    public let codeBackgroundColor: Color
    /// Underline color drawn beneath inline code spans.
    public let codeUnderlineColor: Color
    /// Border drawn around an inline code chip. `.clear` (the default) draws none.
    public let codeBorderColor: Color
    /// Corner radius of an inline code chip. With a radius or a visible border the
    /// span is drawn as one rounded, bordered chip behind the run (`codeBackgroundColor`
    /// as its fill) instead of TextKit's square per-glyph background.
    public let codeCornerRadius: CGFloat

    /// Link runs whose destination uses one of these URL schemes (lowercase, no `:`)
    /// take that scheme's font/colour/underline instead of the shared `linkText*` slots.
    /// Lets a host render one link kind (an inert `@mention` on a private scheme) apart
    /// from real `https` links inside the same document.
    public let linkSchemeStyles: [String: LinkRunStyle]

    /// The font, colour and underline of one link run — see `linkSchemeStyles`.
    public struct LinkRunStyle: Hashable, Sendable {
      public let font: MDFont
      public let color: Color
      public let underlineStyle: NSUnderlineStyle

      public init(font: MDFont, color: Color, underlineStyle: NSUnderlineStyle = []) {
        self.font = font
        self.color = color
        self.underlineStyle = underlineStyle
      }
    }

    /// The style a link to `url` renders with: its scheme's override when one is
    /// registered, otherwise the shared link slots.
    func linkRunStyle(for url: URL) -> LinkRunStyle {
      if let scheme = url.scheme?.lowercased(), let override = linkSchemeStyles[scheme] {
        return override
      }
      return LinkRunStyle(font: linkTextFont, color: linkTextColor, underlineStyle: linkUnderlineStyle)
    }

    /// Whether inline code renders as a rounded/bordered chip rather than a plain run background.
    var drawsCodeChip: Bool { codeCornerRadius > 0 || codeBorderColor != .clear }

    /// Create an inline text style with the supplied fonts and color palette. Inline code
    /// renders as a rounded, bordered chip when `codeCornerRadius` or `codeBorderColor` is
    /// set (see `drawsCodeChip`); by default it keeps TextKit's plain run background.
    public init(boldTextColor: Color, linkTextFont: MDFont, linkTextColor: Color, linkUnderlineStyle: NSUnderlineStyle = [], codeTextFont: MDFont, codeTextColor: Color, codeBackgroundColor: Color, codeUnderlineColor: Color, codeBorderColor: Color = .clear, codeCornerRadius: CGFloat = 0, linkSchemeStyles: [String: LinkRunStyle] = [:]) {
      self.linkSchemeStyles = linkSchemeStyles
      self.codeBorderColor = codeBorderColor
      self.codeCornerRadius = codeCornerRadius
      self.boldTextColor = boldTextColor
      self.linkTextFont = linkTextFont
      self.linkTextColor = linkTextColor
      self.linkUnderlineStyle = linkUnderlineStyle
      self.codeTextFont = codeTextFont
      self.codeTextColor = codeTextColor
      self.codeBackgroundColor = codeBackgroundColor
      self.codeUnderlineColor = codeUnderlineColor
    }
  }

  /// Controls whether inline citations are parsed and how they are rendered.
  public struct CitationConfig: Hashable, Sendable {
    /// When `false`, citation markers are left as plain text.
    public let isEnabled: Bool
    /// Encoder/decoder used to embed citation payloads into the markdown.
    public let coder: CitationCoder
    /// Font applied to the rendered citation chip.
    public let font: MDFont
    /// Foreground color of the citation chip text.
    public let textColor: Color
    /// Background fill of the citation chip.
    public let backgroundColor: Color
    /// Optional leading icon resolved per citation from its link destination (the
    /// decoded `betterstack-mention://type/id?…` URL, as an absolute-string). Return
    /// `nil` to render that citation without an icon. The image is composited at the
    /// chip's font size and tinted to match `textColor` in each appearance, so a
    /// template/alpha-mask image (no baked-in color) gives the cleanest result.
    ///
    /// `@MainActor`: the chip is rasterized on the main thread (see
    /// `InlineCitationAttachment`), and this closure is invoked as part of that pass, so a
    /// host may read its main-actor-owned image caches here without hopping actors.
    public let citationImage: (@MainActor @Sendable (_ destination: String) -> MDImage?)?
    /// Points added to the citation attachment's `.baselineOffset`, on top of the
    /// existing `font.descender` correction. The descender alone only accounts for the
    /// glyph descender space, not for a chip taller than the surrounding line box — a
    /// host whose chip is noticeably taller than its line can pull it back down toward
    /// the line's vertical center with a negative value here. Defaults to `0`, which
    /// keeps today's `font.descender`-only behavior unchanged.
    public let citationBaselineAdjustment: CGFloat

    /// Create a citation configuration.
    /// - Parameters:
    ///   - isEnabled: See `isEnabled`. Defaults to `true`.
    ///   - coder: See `coder`. Defaults to `CitationCoder.default`.
    ///   - font: See `font`.
    ///   - textColor: See `textColor`.
    ///   - backgroundColor: See `backgroundColor`.
    ///   - citationImage: See `citationImage`. Defaults to `nil` (no icon).
    ///   - citationBaselineAdjustment: See `citationBaselineAdjustment`. Defaults to `0`.
    public init(
      isEnabled: Bool = true,
      coder: CitationCoder = .default,
      font: MDFont,
      textColor: Color,
      backgroundColor: Color,
      citationImage: (@MainActor @Sendable (_ destination: String) -> MDImage?)? = nil,
      citationBaselineAdjustment: CGFloat = 0
    ) {
      self.isEnabled = isEnabled
      self.coder = coder
      self.font = font
      self.textColor = textColor
      self.backgroundColor = backgroundColor
      self.citationImage = citationImage
      self.citationBaselineAdjustment = citationBaselineAdjustment
    }

    /// Default citation styling derived from the bundled `Typography` and `Color.Theme` palette.
    public static let `default` = CitationConfig(
      font: Typography.tripleExtraSmallCustom450.mdFont,
      textColor: Color.Theme.Foreground.Primary.Primary750,
      backgroundColor: Color.Theme.Overlay.Black.Black5
    )

    /// Equality compares every field except `citationImage` (a function value can't be
    /// compared), matching how `TextContextMenuItem` treats its own image field.
    public static func == (lhs: CitationConfig, rhs: CitationConfig) -> Bool {
      lhs.isEnabled == rhs.isEnabled &&
        lhs.coder == rhs.coder &&
        lhs.font == rhs.font &&
        lhs.textColor == rhs.textColor &&
        lhs.backgroundColor == rhs.backgroundColor &&
        lhs.citationBaselineAdjustment == rhs.citationBaselineAdjustment
    }

    /// Hash mirrors `==`: `citationImage` is excluded.
    public func hash(into hasher: inout Hasher) {
      hasher.combine(isEnabled)
      hasher.combine(coder)
      hasher.combine(font)
      hasher.combine(textColor)
      hasher.combine(backgroundColor)
      hasher.combine(citationBaselineAdjustment)
    }
  }

  /// Default inter-block spacing.
  public static let defaultBlockSpacing: CGFloat = 30
  /// Default color for `thematicBreakColor`.
  public static let defaultThematicBreakColor: Color = Color.Theme.Stroke.Default.Default300
  /// Default styling for `blockQuoteStyle`.
  public static let defaultBlockQuoteStyle = MarkdownTextStyle(
    textFonts: Typography.baseTextFonts,
    textColor: Color.Theme.Foreground.Primary.Primary750
  )

  /// Default styling for `headingStyle`.
  public static let defaultHeadingStyle = MarkdownHeadingTextStyle(
    h1Font: Typography.extraLargeTextFonts,
    h2Font: Typography.largeTextFonts,
    h3Font: Typography.mediumTextFonts,
    h4Font: Typography.mediumTextFonts,
    h5Font: Typography.mediumTextFonts,
    h6Font: Typography.mediumTextFonts,
    textColor: Color.Theme.Foreground.Primary.Primary750
  )

  /// Default styling for `orderedListStyle`.
  public static let defaultOrderedListStyle = MarkdownTextStyle(
    textFonts: Typography.baseTextFonts,
    textColor: Color.Theme.Foreground.Primary.Primary450
  )

  /// Default styling for `paragraphStyle`.
  public static let defaultParagraphStyle = MarkdownTextStyle(
    textFonts: Typography.baseTextFonts,
    textColor: Color.Theme.Foreground.Primary.Primary750
  )

  /// Default styling for `tableStyle`.
  public static let defaultTableStyle = MarkdownTableTextStyle(
    textFonts: Typography.smallTextFonts,
    headerTextColor: Color.Theme.Foreground.Primary.Primary750,
    regularTextColor: Color.Theme.Foreground.Primary.Primary800,
    headerBackgroundColor: Color.Theme.Component.Table.Background.Header,
    borderColor: Color.Theme.Stroke.Default.Default250,
    actionButtonColor: Color.Theme.Component.Button.Foreground.Rest
  )

  /// Default styling for `inlineStyle`.
  public static let defaultInlineStyle = MarkdownInlineTextStyle(
    boldTextColor: Color.Theme.Foreground.Primary.Primary750,
    linkTextFont: Typography.baseTextFonts.normal,
    linkTextColor: Color.Theme.Accent.Accent600,
    codeTextFont: Typography.codeTextFonts.normal,
    codeTextColor: Color.Theme.Foreground.Primary.Primary750,
    codeBackgroundColor: Color.Theme.Component.Table.Background.Header,
    codeUnderlineColor: Color.Theme.Component.CodeBlock.Foreground.Header
  )

  /// Create a render config. Every parameter has a sensible default that
  /// matches the bundled `Typography`/`Color.Theme` palette, so callers can
  /// override only the fields they care about.
  public init(
    shouldAnimateText: Bool = false,
    disableSmartTypography: Bool = false,
    blockQuoteStyle: MarkdownTextStyle = MarkdownRenderConfig.defaultBlockQuoteStyle,
    headingStyle: MarkdownHeadingTextStyle = MarkdownRenderConfig.defaultHeadingStyle,
    orderedListStyle: MarkdownTextStyle = MarkdownRenderConfig.defaultOrderedListStyle,
    paragraphStyle: MarkdownTextStyle = MarkdownRenderConfig.defaultParagraphStyle,
    tableStyle: MarkdownTableTextStyle = MarkdownRenderConfig.defaultTableStyle,
    inlineStyle: MarkdownInlineTextStyle = MarkdownRenderConfig.defaultInlineStyle,
    textContextMenu: TextContextMenu? = nil,
    citationConfig: CitationConfig = .default,
    inlineImageConfig: InlineImageConfig = .default,
    codeBlockConfig: CodeBlockConfig = .default,
    blockSpacing: CGFloat = MarkdownRenderConfig.defaultBlockSpacing,
    textSelectionConfig: TextSelectionConfig = .default,
    thematicBreakColor: Color = MarkdownRenderConfig.defaultThematicBreakColor,
    imageConfig: ImageConfig = .disabled
  ) {
    self.shouldAnimateText = shouldAnimateText
    self.disableSmartTypography = disableSmartTypography
    self.blockQuoteStyle = blockQuoteStyle
    self.headingStyle = headingStyle
    self.orderedListStyle = orderedListStyle
    self.paragraphStyle = paragraphStyle
    self.tableStyle = tableStyle
    self.inlineStyle = inlineStyle
    self.textContextMenu = textContextMenu
    self.citationConfig = citationConfig
    self.inlineImageConfig = inlineImageConfig
    self.codeBlockConfig = codeBlockConfig
    self.blockSpacing = blockSpacing
    self.textSelectionConfig = textSelectionConfig
    self.thematicBreakColor = thematicBreakColor
    self.imageConfig = imageConfig
  }

  /// The default render config, equivalent to calling `init()` with no
  /// arguments.
  public static let `default` = MarkdownRenderConfig(shouldAnimateText: false)

  /// The context menu actually rendered on text selection: the consumer-supplied
  /// `textContextMenu` with the built-in "Select more text" group prepended (so
  /// it sits right after the system Copy group) when
  /// `textSelectionConfig.isEnabled` is `true`. Returns the raw `textContextMenu`
  /// unchanged when text selection is disabled.
  var resolvedTextContextMenu: TextContextMenu? {
    guard textSelectionConfig.isEnabled else { return textContextMenu }
    let selectMoreGroup = TextContextMenuGroup(
      title: nil,
      image: nil,
      displayInline: true,
      items: [
        TextContextMenuItem(
          id: TextSelectionConfig.selectMoreItemID,
          title: String.selectMoreTextLabel
        )
      ]
    )
    return TextContextMenu(menuGroups: [selectMoreGroup] + (textContextMenu?.menuGroups ?? []))
  }
}
