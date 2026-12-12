import AppKit
import LinkShelf

extension Desktop {
  func click(_ point: CGPoint, right: Bool) async throws {
    let button: CGMouseButton = right ? .right : .left
    guard
      let down = CGEvent(
        mouseEventSource: nil, mouseType: right ? .rightMouseDown : .leftMouseDown,
        mouseCursorPosition: point, mouseButton: button),
      let up = CGEvent(
        mouseEventSource: nil, mouseType: right ? .rightMouseUp : .leftMouseUp,
        mouseCursorPosition: point, mouseButton: button)
    else { throw Stop("无法生成鼠标事件。") }
    try check()
    down.post(tap: .cghidEventTap)
    defer { up.post(tap: .cghidEventTap) }
    try await wait(25)
  }

  func dismiss(_ menu: Popup) async throws {
    try check()
    guard try popup() == menu else { throw Stop("菜单已变化。") }
    for down in [true, false] {
      CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: down)?.postToPid(
        app.processIdentifier)
    }
    try await wait(180)
    guard try popup() == nil else { throw Stop("无法关闭菜单。") }
  }

  func read(at point: CGPoint) async throws -> Link? {
    try check()
    guard try popup() == nil else { throw Stop("有其他弹窗。") }
    try await click(point, right: true)
    try await wait(350)
    try check()
    guard let p = try popup() else { return nil }
    guard p.frame.insetBy(dx: -35, dy: -35).contains(point) else { throw Stop("菜单与右键位置不一致。") }
    let sample = try await snapshot(p)
    let safe = try popup() == p && front && board.changeCount == version
    switch decide(safe: safe, templates: samples, candidate: sample) {
    case .stop: throw Stop("菜单、窗口或剪贴板已经变化。")
    case .skip:
      try await dismiss(p)
      return nil
    case .copy:
      let target = CGPoint(x: p.frame.minX + 70, y: p.frame.minY + 46)
      guard try popup() == p else { throw Stop("菜单已消失。") }
      try await click(target, right: false)
      let link = try await copied()
      written = link.raw
      try await wait(190)
      return link
    }
  }

  func run(_ options: Options, into archive: Archive) async throws {
    try await openFavorites()
    defer { restore() }
    let grid = try await learn(step: options.step, into: archive)
    var stale = 0
    for page in 1...options.pages {
      let before = archive.links.count
      var skipped = 0
      for point in grid.points.dropFirst(page == 1 ? 1 : 0) {
        if let link = try await read(at: point) {
          try archive.add(link, page: page)
        } else {
          skipped += 1
        }
      }
      print("第 \(page) 屏，累计 \(archive.links.count) 条，跳过 \(skipped) 个位置。")
      stale = archive.links.count == before ? stale + 1 : 0
      if page == options.pages || stale >= 2 { break }
      try check()
      guard try popup() == nil,
        let event = CGEvent(
          scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -grid.scroll,
          wheel2: 0, wheel3: 0)
      else { throw Stop("无法安全滚动。") }
      event.location = grid.anchor
      event.post(tap: .cghidEventTap)
      try await wait(550)
    }
  }
}
