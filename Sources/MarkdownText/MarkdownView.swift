//
//  Copyright (c) Microsoft Corporation. All rights reserved.
//  Licensed under the MIT License. See LICENSE in the project root for license information.
//

import Foundation
import SwiftUI
import Equatable

/// This is a view that is able to both parse and render markdown with default configuration.
/// Use this view instead of `DocumentView` if you don't want to perform the parsing yourself.
@Equatable
public struct MarkdownView: View {

  private let text: String
  private let config: MarkdownRenderConfig
  @StateObject var controller: MarkdownViewController

  /// Create a `MarkdownView`.
  /// - Parameters:
  ///   - text: The raw Markdown source to parse and render.
  ///   - config: Render configuration. Defaults to `.default`.
  ///   - listener: Optional listener that receives render and interaction events.
  ///   - parsesBeforeFirstLayout: Parse `text` when the view is first created, on the main thread,
  ///     so its first layout already has its full height. By default the view parses in a task and
  ///     is laid out empty until that finishes, then grows. Turn it on inside a lazy stack, where a
  ///     row that grows after it appears moves the rows around it under the reader. Later changes
  ///     to `text` are parsed in the task either way.
  public init(
    text: String,
    config: MarkdownRenderConfig = .default,
    listener: MarkdownListener? = nil,
    parsesBeforeFirstLayout: Bool = false
  ) {
    self.text = text
    self.config = config
    _controller = StateObject(wrappedValue: MarkdownViewController(
      config: config,
      listener: listener,
      parsingNow: parsesBeforeFirstLayout ? text : nil
    ))
  }

  public var body: some View {
    Group {
      if let renderable = controller.renderable {
        DocumentView(renderableDocument: renderable, config: config, listener: controller.listener)
      } else {
        DocumentView(renderableDocument: .empty, config: config, listener: controller.listener)
      }
    }
    .task(id: text) {
      await controller.parse(text: text)
    }
  }
}

final class MarkdownViewController: ObservableObject {

  @Published var renderable: RenderableDocument?

  private let config: MarkdownRenderConfig
  private let parser = MarkdownParserImpl()

  let listener: MarkdownListener?

  /// The text `renderable` was parsed from by `init(parsingNow:)`, so the view's first task
  /// doesn't parse the same text again.
  private var parsedNow: String?

  init(config: MarkdownRenderConfig = .default, listener: MarkdownListener? = nil, parsingNow text: String? = nil) {
    self.config = config
    self.listener = listener
    guard let text else { return }
    let option = MarkdownParseOption(
      speculativeRewrite: false,
      disableSmartTypography: config.disableSmartTypography,
      imageSupport: config.imageConfig.enabled
    )
    let document = parser.parseNow(text: text, option: option).document
    let renderable = RenderableDocument(converting: document, config: config)
    // A view's `StateObject` is created on the main thread, where chips must be drawn.
    MainActor.assumeIsolated { renderable.prepareAttachmentsForDisplay() }
    self.renderable = renderable
    parsedNow = text
  }

  func parse(text: String) async {
    if let parsedNow {
      self.parsedNow = nil
      if parsedNow == text { return }
    }
    let renderable = await parser.parse(text: text, config: config)
    await MainActor.run {
      renderable.prepareAttachmentsForDisplay()
      self.renderable = renderable
    }
  }
}
