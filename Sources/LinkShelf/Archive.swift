import Foundation

public struct Stop: LocalizedError {
  public let errorDescription: String?
  public init(_ message: String) { errorDescription = message }
}

public struct Link {
  public let raw: String
  public let host: String
  public let key: String

  public init?(_ input: String) {
    let raw = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard raw.utf8.count <= 32768, !raw.contains("\\"),
      raw.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil,
      let url = URLComponents(string: raw, encodingInvalidCharacters: false),
      let scheme = url.scheme?.lowercased(), ["https", "http"].contains(scheme),
      url.user == nil, url.password == nil, let host = url.host?.lowercased(), !host.isEmpty,
      host.first?.isLetter == true || host.first?.isNumber == true || host.first == "[",
      host.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil
    else { return nil }
    self.raw = raw
    self.host = host
    // Preserve fragments for other sites. Some single-page apps route entirely by hash.
    var key = raw
    if host == "mp.weixin.qq.com", url.port == nil {
      let query = url.queryItems ?? []
      let ids = ["__biz", "mid", "idx"].compactMap { name -> String? in
        let matches = query.filter { $0.name == name }
        guard matches.count == 1, let value = matches[0].value, !value.isEmpty else { return nil }
        return value
      }
      if url.path == "/s", ids.count == 3 {
        key = "article:" + ids.map { String($0.utf8.count) + ":" + $0 }.joined()
      } else if url.percentEncodedPath.range(
        of: #"^/s/[a-zA-Z0-9_-]+$"#, options: .regularExpression) != nil
      {
        key = "short:" + url.percentEncodedPath
      }
    }
    self.key = key
  }
}

public struct Entry: Codable {
  public let url: String
  public let page: Int?
  public init(url: String, page: Int? = nil) {
    self.url = url
    self.page = page
  }
}

public final class Archive {
  public let directory: URL
  public private(set) var hits = 0
  public private(set) var links: [Link] = []
  private var seen: Set<String> = []
  private let journal: FileHandle

  public init(parent: URL) throws {
    directory = parent.appendingPathComponent("wxlinks-" + UUID().uuidString, isDirectory: true)
    let fm = FileManager.default
    try fm.createDirectory(
      at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let file = directory.appendingPathComponent("hits.jsonl")
    guard fm.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600])
    else { throw Stop("无法创建采集记录") }
    journal = try FileHandle(forWritingTo: file)
  }

  @discardableResult public func add(_ link: Link, page: Int? = nil) throws -> Bool {
    let row = try JSONEncoder().encode(Entry(url: link.raw, page: page))
    try journal.write(contentsOf: row + Data([10]))
    try journal.synchronize()
    hits += 1
    guard seen.insert(link.key).inserted else { return false }
    links.append(link)
    return true
  }

  // Accept one plain URL per line, or a JSON object with a "url" field per line.
  public func load(_ text: String) throws -> Int {
    var invalid = 0
    for row in text.split(whereSeparator: { $0.isNewline }) {
      let line = row.trimmingCharacters(in: .whitespaces)
      if line.isEmpty { continue }
      let decoded = try? JSONDecoder().decode(Entry.self, from: Data(line.utf8))
      guard let link = Link(decoded?.url ?? line) else {
        invalid += 1
        continue
      }
      try add(link, page: decoded?.page)
    }
    return invalid
  }

  public func finish() throws {
    try journal.close()
    func quote(_ value: String) -> String {
      "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
    let csv = links.map { quote($0.host) + "," + quote($0.raw) + "\r\n" }.joined()
    try ("\u{FEFF}host,url\r\n" + csv).write(
      to: directory.appendingPathComponent("links.csv"), atomically: true, encoding: .utf8)
    try Index.render(links).write(
      to: directory.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)
    let markdown = links.enumerated().map { i, item in
      let name = item.host.replacingOccurrences(of: "[", with: "").replacingOccurrences(
        of: "]", with: "")
      return "\(i+1). [\(name)](<\(item.raw)>)"
    }.joined(separator: "\n")
    try ("# 收藏链接\n\n" + markdown + "\n").write(
      to: directory.appendingPathComponent("links.md"), atomically: true, encoding: .utf8)
  }
}
