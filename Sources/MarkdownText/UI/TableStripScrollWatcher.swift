//
//  Copyright (c) Microsoft Corporation. All rights reserved.
//  Licensed under the MIT License. See LICENSE in the project root for license information.
//

#if canImport(UIKit)
import UIKit

extension OperationQueue {
  /// Where table strips are drawn, two at a time.
  static let tableStrips: OperationQueue = {
    let queue = OperationQueue()
    queue.name = "SwiftStreamingMarkdown.tableStrips"
    queue.qualityOfService = .userInitiated
    queue.maxConcurrentOperationCount = 2
    return queue
  }()
}

/// Tells the tables inside a scroll view when it scrolls or its content changes size, with one
/// observation per scroll view however many tables it holds.
final class StripScrollWatcher: NSObject {
  private static var key = 0
  private let tables = NSHashTable<TableGridUIView>.weakObjects()
  private var observations: [NSKeyValueObservation] = []

  static func watcher(for scrollView: UIScrollView, adding table: TableGridUIView) -> StripScrollWatcher {
    let watcher = objc_getAssociatedObject(scrollView, &key) as? StripScrollWatcher ?? {
      let watcher = StripScrollWatcher()
      watcher.observations = [
        scrollView.observe(\.contentOffset) { [weak watcher] scrollView, _ in
          MainActor.assumeIsolated { watcher?.moved(scrollView, contentChanged: false) }
        },
        scrollView.observe(\.contentSize) { [weak watcher] scrollView, _ in
          MainActor.assumeIsolated { watcher?.moved(scrollView, contentChanged: true) }
        }
      ]
      objc_setAssociatedObject(scrollView, &key, watcher, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
      return watcher
    }()
    watcher.tables.add(table)
    return watcher
  }

  func remove(_ table: TableGridUIView) { tables.remove(table) }

  @MainActor private func moved(_ scrollView: UIScrollView, contentChanged: Bool) {
    for table in tables.allObjects {
      // Content above a table changing size moves it within the scroll view.
      if contentChanged { table.framesInScrollViews[ObjectIdentifier(scrollView)] = nil }
      table.scrollViewDidMove(scrollView)
    }
  }
}
#endif
