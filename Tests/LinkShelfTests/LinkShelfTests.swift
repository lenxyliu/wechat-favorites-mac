import CoreGraphics
import XCTest

@testable import LinkShelf

final class LinkShelfTests: XCTestCase {
  let long = "https://mp.weixin.qq.com/s?__biz=test&mid=10&idx=1"
  func testRejectsInvalidClipboard() {
    for bad in [
      "not a link", "file:///tmp", "javascript:alert(1)", "https://", "https://user@example.org",
      "https://x.example/a b", "https://x.example/\nhttps://other.example", "http://=2+2",
      "https://example.org/\\",
    ] {
      XCTAssertNil(Link(bad))
    }
  }
  func testWeChatArticleIdentity() {
    XCTAssertEqual(
      Link(long)?.key, Link("https://mp.weixin.qq.com/s?mid=10&idx=1&__biz=test&scene=2")?.key)
    XCTAssertNotEqual(Link(long)?.key, Link(long + "2")?.key)
    XCTAssertNotEqual(Link(long)?.key, Link(long + "&idx=2")?.key)
    XCTAssertNotEqual(
      Link(long)?.key, Link(long.replacingOccurrences(of: "/s?", with: "/other?"))?.key)
  }
  func testShortAndOtherLinks() {
    let short = "https://mp.weixin.qq.com/s/abc_D-1"
    XCTAssertEqual(Link(short)?.key, Link(short + "?scene=123")?.key)
    XCTAssertNotEqual(Link(short)?.key, Link(long)?.key)
    XCTAssertNotEqual(Link("https://example.org/#1")?.key, Link("https://example.org/#2")?.key)
  }
  func testArchiveRoundTrip() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: tmp) }
    let a = try Archive(parent: tmp)
    XCTAssertEqual(try a.load("\(long)\r\n\(long)&scene=2\nhttps://example.org/a,b\ninvalid"), 1)
    let data = try String(
      contentsOf: a.directory.appendingPathComponent("hits.jsonl"), encoding: .utf8)
    try a.finish()
    XCTAssertEqual(a.hits, 3)
    XCTAssertEqual(a.links.map(\.raw), [long, "https://example.org/a,b"])
    let csv = try String(
      contentsOf: a.directory.appendingPathComponent("links.csv"), encoding: .utf8)
    XCTAssertTrue(csv.contains("\"https://example.org/a,b\""))
    let b = try Archive(parent: tmp)
    XCTAssertNotEqual(a.directory, b.directory)
    XCTAssertEqual(try b.load(data + "{\"url\":"), 1)
    XCTAssertEqual(b.hits, 3)
    XCTAssertEqual(b.links.map(\.raw), a.links.map(\.raw))
    try b.finish()
  }
  func testHTMLKeepsURLsAsData() throws {
    let raw = "https://example.org/?a=one&b=%22%3E%3Cscript%3E"
    let page = Index.render([try XCTUnwrap(Link(raw))])
    XCTAssertTrue(page.contains("a=one&amp;b=%22%3E%3Cscript%3E"))
    XCTAssertEqual(page.components(separatedBy: "<script>").count, 2)
    XCTAssertEqual(Index.escape("<a&'>"), "&lt;a&amp;&#39;&gt;")
  }
  func testGuards() throws {
    XCTAssertEqual(try Options([]).pages, 1)
    for input in [
      ["--pages", "0"], ["--pages", "11"], ["--step", "-1"], ["--pages"],
      ["--pages", "1", "--pages", "5"], ["--any", "1"],
    ] {
      XCTAssertThrowsError(try Options(input))
    }
  }
  func testGridTracksPositionAndClipsBottom() throws {
    for x in [-1000, 0, 200] {
      let frame = CGRect(x: x, y: 100, width: 724, height: 681)
      let grid = try Grid(anchor: CGPoint(x: x + 440, y: 220), frame: frame, step: 98)
      XCTAssertEqual(grid.points.count, 6)
      XCTAssertTrue(grid.points.allSatisfy { frame.contains($0) })
      XCTAssertEqual(grid.scroll, 392)
      XCTAssertThrowsError(try Grid(anchor: CGPoint(x: x + 10, y: 220), frame: frame, step: 96))
    }
  }
  func testMenuGates() throws {
    var pixels = Array(repeating: UInt8(242), count: 420 * 486)
    func sample() -> MenuSample? { MenuSample(width: 420, height: 486, pixels: pixels) }
    XCTAssertNil(sample())
    for y in [80, 140] {
      for i in 0..<12 { for j in 80..<150 { pixels[(y + i) * 420 + j] = 5 } }
    }
    let reference = try XCTUnwrap(sample())
    XCTAssertEqual(decide(safe: true, templates: [reference], candidate: sample()), .copy)
    XCTAssertEqual(decide(safe: false, templates: [reference], candidate: sample()), .stop)
    XCTAssertEqual(decide(safe: true, templates: [reference], candidate: nil), .skip)
    pixels.replaceSubrange((80 * 420 + 80)..<(80 * 420 + 150), with: repeatElement(240, count: 70))
    XCTAssertEqual(decide(safe: true, templates: [reference], candidate: sample()), .skip)
    XCTAssertNil(MenuSample(width: 420, height: 486, pixels: []))
  }
}
