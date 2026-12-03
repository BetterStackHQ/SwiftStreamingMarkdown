//
//  Copyright (c) Microsoft Corporation. All rights reserved.
//  Licensed under the MIT License. See LICENSE in the project root for license information.
//

import Foundation
import SwiftUI

struct BlockView: View {

  @Environment(\.markdownConfig) var config: MarkdownRenderConfig

  let renderables: [MarkdownRenderable]

  init(renderables: [MarkdownRenderable]) {
    self.renderables = renderables
  }

  #if canImport(UIKit)
  @Environment(\.markdownMergesProseBlocks) var mergesProseBlocks: Bool
  #endif

  var body: some View {
    VStack(alignment: .leading, spacing: config.blockSpacing) {
      #if canImport(UIKit)
      if mergesProseBlocks && !config.shouldAnimateText {
        ForEach(BlockSegment.segments(renderables)) { segment in
          switch segment {
          case .single(let renderable):
            SingleBlockView(renderable: renderable)
          case .prose(_, let blocks):
            ProseFlowView(blocks: blocks)
          }
        }
      } else {
        perBlock
      }
      #else
      perBlock
      #endif
    }
  }

  private var perBlock: some View {
    ForEach(renderables) { renderable in
      SingleBlockView(renderable: renderable)
    }
  }
}

struct SingleBlockView: View {

  @Environment(\.markdownConfig) var config: MarkdownRenderConfig

  let renderable: MarkdownRenderable

  init(renderable: MarkdownRenderable) {
    self.renderable = renderable
  }

  var body: some View {
    Group {
      switch renderable {
      // Each block fills the row: the trailing Spacer keeps the layout the Better Stack
      // apps are tuned to. Upstream #162 dropped it so blocks hug their text; adopting
      // that changes wrapping and placement in the apps, so it waits for a product call.
      case .heading(_, _, let contents):
        HStack(spacing: 0) {
          ParagraphView(contents: contents)
            .transition(.opacity)
            .accessibilityAddTraits(.isHeader)
          Spacer()
        }
      case .paragraph(_, let contents):
        HStack(spacing: 0) {
          ParagraphView(contents: contents, lineSpacing: 5)
            .fixedSize(horizontal: false, vertical: true)
            .transition(.opacity)
          Spacer()
        }
      case .latex(_, let latexString):
        ScrollView(.horizontal) {
          HStack(spacing: 0) {
            BlockMathView(latex: latexString, color: config.paragraphStyle.textColor)
            Spacer()
          }
        }.scrollIndicators(.hidden)
      case .orderedList(_, let items, let start):
        OrderedListView(items: items, start: start)
      case .unorderedList(_, let items, let nestedLevel):
        UnorderedListView(items: items, nestedLevel: nestedLevel)
      case .codeBlock(_, let language, let code):
        CodeBlockView(language: language ?? "",
                      code: code)
      case .thematicBreak:
        ThematicBreakView()
      case .table(_, let headers, let rows, let rawMarkdown):
        TableView(headings: headers,
                  rows: rows,
                  rawMarkdown: rawMarkdown)
      case .blockQuote(_, let item):
        BlockQuoteView(item: item)
      case .image(let id, let data):
        BlockImageView(data: data)
          .id(id)
      }
    }
  }
}
