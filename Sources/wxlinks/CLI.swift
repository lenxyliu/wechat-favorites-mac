import AppKit
import LinkShelf

@main struct CLI {
  static let usage = """
    wxlinks · Mac 微信收藏链接导出实验
      wxlinks demo                  离线示例，无需微信
      wxlinks merge FILE...         合并每行一个网址的文本或 hits.jsonl
      wxlinks check                 查看授权状态，不申请权限
      wxlinks scan [--pages 1] [--step 96]
                                    实验性前台采集，最多 10 屏
    输出默认位于 ~/Downloads 下的新目录。可用 WX_LINKS_OUTPUT 指定父目录。
    """
  @MainActor static func main() async {
    umask(0o077)
    var args = Array(CommandLine.arguments.dropFirst())
    guard !args.isEmpty else {
      print(usage)
      return
    }
    let command = args.removeFirst()
    do {
      var scan: Options?
      switch command {
      case "--help", "-h", "help":
        print(usage)
        return
      case "check" where args.isEmpty:
        print("辅助功能 \(AXIsProcessTrusted()) · 屏幕录制 \(CGPreflightScreenCaptureAccess())")
        return
      case "demo" where args.isEmpty, "merge" where !args.isEmpty: break
      case "scan":
        scan = try Options(args)
        guard isatty(STDIN_FILENO) == 1 else { throw Stop("请在交互式终端中执行。") }
        print(
          """
          将前置微信，模拟点击、滚动并替换剪贴板。可能漏采、误点或触发账号限制。
          请先保存剪贴板，只在自己的微信「收藏」里操作。按住 Control 可中止。
          1. 微信切到收藏后，在右侧首张完整链接卡片中间右键，静止一秒。
          2. 确认首项为「复制链接」，移到文字上停留一秒，点击并松手。
          3. 不要动鼠标，不要切换微信页面。若界面异常请立即按住 Control。
          输入 SCAN 同意本次前台操作，其他输入退出。
          """)
        guard readLine() == "SCAN" else {
          print("已取消。")
          return
        }
      default: throw Stop(usage)
      }
      let parent =
        ProcessInfo.processInfo.environment["WX_LINKS_OUTPUT"].map {
          URL(fileURLWithPath: $0, isDirectory: true)
        } ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
      let archive = try Archive(parent: parent)
      print("输出目录 \(archive.directory.path)")
      do {
        if let scan {
          try await Desktop().run(scan, into: archive)
        } else if command == "demo" {
          _ = try archive.load(
            """
            https://example.org/design
            https://mp.weixin.qq.com/s?__biz=demo&mid=10&idx=1&scene=1
            https://mp.weixin.qq.com/s?idx=1&mid=10&__biz=demo&scene=2
            https://example.org/design
            https://example.org/notes
            """)
        } else {
          for path in args {
            let invalid = try archive.load(String(contentsOfFile: path, encoding: .utf8))
            if invalid > 0 { print("已跳过 \(invalid) 条无效输入。") }
          }
        }
      } catch {
        try archive.finish()
        throw error
      }
      try archive.finish()
      print("记录 \(archive.hits) 次，去重后 \(archive.links.count) 条。请勿公开上传导出文件。")
    } catch {
      FileHandle.standardError.write(Data(("已停止 · " + error.localizedDescription + "\n").utf8))
      exit(1)
    }
  }
}
