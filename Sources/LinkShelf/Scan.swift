import CoreGraphics
import Foundation

/// Fixed-size luminance comparison. Unknown layouts and uniform (blank) captures fail closed.
public struct MenuSample {
  public let width: Int
  public let height: Int
  private let pixels: [UInt8]
  public init?(width: Int, height: Int, pixels: [UInt8]) {
    guard (280...800).contains(width), (210...1100).contains(height),
      pixels.count == width * height
    else { return nil }
    // Both first rows must have real contrast. Ignore shadows and the pointer.
    var crop: [UInt8] = []
    for yRange in [68..<117, 134..<183] {
      var row: [UInt8] = []
      for y in yRange { row += pixels[(y * width + 64)..<(y * width + 238)] }
      let bg = Int(row[0])
      guard row.filter({ abs(Int($0) - bg) > 65 }).count > 140 else { return nil }
      crop += row
    }
    self.width = width
    self.height = height
    self.pixels = crop
  }

  public func matches(_ other: MenuSample) -> Bool {
    guard width == other.width, height == other.height else { return false }
    var changes = 0
    for (a, b) in zip(pixels, other.pixels) where abs(Int(a) - Int(b)) > 28 {
      changes += 1
      if changes >= 40 { return false }
    }
    return true
  }
}

public struct Grid {
  public let anchor: CGPoint
  public let frame: CGRect
  public let step: Int
  public init(anchor: CGPoint, frame: CGRect, step: Int) throws {
    guard (50...125).contains(step), frame.width >= 500, frame.height >= 360,
      anchor.x > frame.minX + 250, anchor.x < frame.maxX - 30,
      anchor.y > frame.minY + 75, anchor.y < frame.maxY - 35
    else { throw Stop("采样位置离列表边缘太近，请在右侧第一张完整的链接卡片中部右键。") }
    self.anchor = anchor
    self.frame = frame
    self.step = step
  }
  public var points: [CGPoint] {
    stride(from: anchor.y, to: frame.maxY - 34, by: CGFloat(step)).map {
      CGPoint(x: anchor.x, y: $0)
    }
  }
  public var scroll: Int32 { Int32(max(1, points.count - 2) * step) }
}

public enum Action { case stop, skip, copy }
public func decide(safe: Bool, templates: [MenuSample], candidate: MenuSample?) -> Action {
  guard safe else { return .stop }
  guard let candidate, templates.contains(where: { $0.matches(candidate) }) else { return .skip }
  return .copy
}

public struct Options {
  public var pages = 1
  public var step = 96
  public init(_ args: [String]) throws {
    var rest = args[...]
    var seen = Set<String>()
    while let flag = rest.popFirst() {
      guard seen.insert(flag).inserted, let raw = rest.popFirst(), let n = Int(raw)
      else { throw Stop("参数重复或缺少数值") }
      switch flag {
      case "--pages" where (1...10).contains(n): pages = n
      case "--step" where (50...125).contains(n): step = n
      default: throw Stop("仅接受 --pages 1…10 和 --step 50…125")
      }
    }
  }
}
