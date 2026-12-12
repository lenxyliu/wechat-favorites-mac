import AppKit
import ApplicationServices
import LinkShelf
import ScreenCaptureKit

struct Popup: Equatable {
  let id: CGWindowID
  let frame: CGRect
}

func attr(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
  var ref: CFTypeRef?
  guard AXUIElementCopyAttributeValue(element, name as CFString, &ref) == .success else {
    return nil
  }
  return ref
}

func frameOf(_ win: AXUIElement) -> CGRect? {
  guard let p = attr(win, "AXPosition"), let s = attr(win, "AXSize"),
    CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID()
  else { return nil }
  var point = CGPoint.zero
  var size = CGSize.zero
  guard AXValueGetValue(p as! AXValue, .cgPoint, &point),
    AXValueGetValue(s as! AXValue, .cgSize, &size)
  else { return nil }
  return CGRect(origin: point, size: size)
}

func menuItem(_ element: AXUIElement, depth: Int = 0) -> AXUIElement? {
  if depth > 5 { return nil }
  if attr(element, "AXRole") as? String == "AXMenuItem", attr(element, "AXTitle") as? String == "收藏"
  {
    return element
  }
  for child in attr(element, "AXChildren") as? [AXUIElement] ?? [] {
    if let found = menuItem(child, depth: depth + 1) { return found }
  }
  return nil
}

func wait(_ ms: UInt64) async throws { try await Task.sleep(nanoseconds: ms * 1_000_000) }

@MainActor final class Desktop {
  let app: NSRunningApplication
  let ax: AXUIElement
  let window: AXUIElement
  let frame: CGRect
  let board = NSPasteboard.general
  var version: Int
  var manual: String?
  var written: String?
  var samples: [MenuSample] = []

  init() throws {
    _ = NSApplication.shared
    guard AXIsProcessTrusted(), CGPreflightScreenCaptureAccess() else {
      throw Stop("缺少辅助功能或屏幕录制权限。请先运行 wxlinks check 并参阅 README。")
    }
    let running = NSRunningApplication.runningApplications(
      withBundleIdentifier: "com.tencent.xinWeChat")
    guard running.count == 1, let wx = running.first else { throw Stop("请只打开一个 Mac 微信。") }
    let root = AXUIElementCreateApplication(wx.processIdentifier)
    AXUIElementSetMessagingTimeout(root, 1)
    let windows = (attr(root, "AXWindows") as? [AXUIElement] ?? []).filter {
      ["微信", "收藏"].contains(attr($0, "AXTitle") as? String ?? "")
    }
    guard windows.count == 1, let win = windows.first, let bounds = frameOf(win) else {
      throw Stop("请打开简体中文微信主窗口，并关闭单独的收藏窗口。")
    }
    app = wx
    ax = root
    window = win
    frame = bounds
    version = board.changeCount
  }

  var front: Bool {
    guard app.isActive, let focus = attr(ax, "AXFocusedWindow"), CFEqual(window, focus),
      frameOf(window) == frame
    else { return false }
    return !CGEventSource.flagsState(.combinedSessionState).contains(.maskControl)
  }

  func check() throws {
    guard front, board.changeCount == version else {
      throw Stop("已中止。请检查窗口位置、焦点、Control 键和剪贴板。")
    }
  }

  func openFavorites() async throws {
    guard let bar = attr(ax, "AXMenuBar"),
      let menus = attr(bar as! AXUIElement, "AXChildren") as? [AXUIElement],
      let menu = menus.first(where: { attr($0, "AXTitle") as? String == "窗口" }),
      let item = menuItem(menu)
    else { throw Stop("找不到微信「窗口 → 收藏」。") }
    guard app.activate(options: []),
      AXUIElementPerformAction(window, "AXRaise" as CFString) == .success
    else { throw Stop("无法前置微信。") }
    try await wait(300)
    try check()
    guard AXUIElementPerformAction(item, "AXPress" as CFString) == .success else {
      throw Stop("打开收藏失败。")
    }
    try await wait(450)
    try check()
    guard try popup() == nil else { throw Stop("请先关闭弹出菜单。") }
  }

  func popup() throws -> Popup? {
    guard
      let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], 0)
        as? [[String: Any]]
    else { throw Stop("无法读取窗口列表。") }
    let menus = list.filter {
      $0[kCGWindowOwnerPID as String] as? pid_t == app.processIdentifier
        && $0[kCGWindowLayer as String] as? Int == 21
    }
    if menus.isEmpty { return nil }
    guard menus.count == 1, let info = menus.first,
      let id = info[kCGWindowNumber as String] as? CGWindowID,
      let rect = info[kCGWindowBounds as String] as? NSDictionary,
      let bounds = CGRect(dictionaryRepresentation: rect),
      frame.intersects(bounds), (140...400).contains(bounds.width),
      (105...550).contains(bounds.height)
    else { throw Stop("发现陌生的弹窗布局。") }
    return Popup(id: id, frame: bounds)
  }

  func snapshot(_ p: Popup) async throws -> MenuSample? {
    let shareable = try await SCShareableContent.excludingDesktopWindows(
      true, onScreenWindowsOnly: true)
    guard
      let menu = shareable.windows.first(where: {
        $0.windowID == p.id && $0.owningApplication?.processID == app.processIdentifier
          && $0.frame == p.frame
      })
    else { throw Stop("无法定位菜单窗口。") }
    let config = SCStreamConfiguration()
    config.width = Int(p.frame.width * 2)
    config.height = Int(p.frame.height * 2)
    config.showsCursor = false
    let image = try await SCScreenshotManager.captureImage(
      contentFilter: SCContentFilter(desktopIndependentWindow: menu), configuration: config)
    let w = image.width
    let h = image.height
    guard w == config.width, h == config.height else { return nil }
    var pixels = [UInt8](repeating: 0, count: w * h)
    let ok = pixels.withUnsafeMutableBytes { buf -> Bool in
      guard
        let context = CGContext(
          data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
      else { return false }
      context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
      return true
    }
    return ok ? MenuSample(width: w, height: h, pixels: pixels) : nil
  }

  func copied() async throws -> Link {
    for _ in 0..<30 {
      guard front else { throw Stop("微信失去焦点或已收到停止请求。") }
      let change = board.changeCount
      if change != version, let s = board.string(forType: .string), let link = Link(s),
        change == board.changeCount
      {
        version = change
        return link
      }
      try await wait(25)
    }
    throw Stop("未收到有效的 HTTP(S) 链接。")
  }

  func restore() {
    // Restore only the user's manual first URL, never inspect the previous clipboard.
    if let manual, let written, version == board.changeCount,
      board.string(forType: .string) == written,
      version == board.changeCount
    {
      board.clearContents()
      board.setString(manual, forType: .string)
    }
  }

  func cursor() throws -> CGPoint {
    guard let p = CGEvent(source: nil)?.location else { throw Stop("无法读取指针位置。") }
    return p
  }

  func firstRow(_ p: Popup, _ point: CGPoint) -> Bool {
    (35...135).contains(point.x - p.frame.minX) && (34...57).contains(point.y - p.frame.minY)
  }

  // A person demonstrates one copy. No image files or previous clipboard values are loaded.
  func learn(step: Int, into archive: Archive) async throws -> Grid {
    let timeout = ContinuousClock.now.advanced(by: .seconds(60))
    while ContinuousClock.now < timeout {
      try check()
      guard let p = try popup() else {
        try await wait(60)
        continue
      }
      let anchor = try cursor()
      let grid = try Grid(anchor: anchor, frame: frame, step: step)
      guard p.frame.insetBy(dx: -35, dy: -35).contains(anchor), !firstRow(p, anchor) else {
        throw Stop("右键后请先停留一秒，再移到「复制链接」。")
      }
      try await wait(250)
      guard let normal = try await snapshot(p), try popup() == p,
        !firstRow(p, try cursor())
      else { throw Stop("未取得常态菜单，请右键后停留一秒。") }
      samples = [normal]
      while ContinuousClock.now < timeout {
        guard front else { throw Stop("校准中止。") }
        if try board.changeCount != version || popup() == nil { break }
        guard try popup() == p else { throw Stop("菜单发生变化。") }
        if samples.count == 1, firstRow(p, try cursor()) {
          try await wait(180)
          if try popup() == p, firstRow(p, try cursor()), let hover = try await snapshot(p) {
            if try popup() == p, firstRow(p, try cursor()) { samples.append(hover) }
          }
        }
        try await wait(50)
      }
      guard ContinuousClock.now < timeout, firstRow(p, try cursor()) else {
        throw Stop("请只点击菜单第一行「复制链接」，并保持鼠标不动。")
      }
      let first = try await copied()
      try await wait(350)
      try check()
      guard try popup() == nil else { throw Stop("菜单没有关闭。") }
      manual = first.raw
      try archive.add(first, page: 1)
      print("首条链接已保存。即将开始，请勿操作鼠标或剪贴板。")
      try await wait(1200)
      return grid
    }
    throw Stop("等待首次手动复制超时。")
  }
}
