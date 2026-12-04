//
//  Copyright (c) Microsoft Corporation. All rights reserved.
//  Licensed under the MIT License. See LICENSE in the project root for license information.
//

import SwiftUI

/// The list markers, drawn by the lists' own views and by merged prose alike.
enum ListMarkerViews {
  static func symbol(_ name: String, size: CGFloat) -> some View {
    Image(systemName: name)
      .resizable()
      .frame(width: size, height: size)
      .foregroundStyle(Color.Theme.Foreground.Primary.Primary450)
  }

  static func badge(_ number: String, _ badge: MarkdownRenderConfig.OrderedListBadgeStyle) -> some View {
    let shape = RoundedRectangle(cornerRadius: badge.cornerRadius, style: .continuous)
    return Text(verbatim: number)
      .font(Font(badge.font))
      .foregroundStyle(badge.textColor)
      .lineLimit(1)
      .minimumScaleFactor(0.5)
      .frame(width: badge.size, height: badge.size)
      .background(shape.fill(badge.fillColor))
      .overlay(shape.strokeBorder(badge.borderColor, lineWidth: badge.borderWidth))
  }
}
