import Foundation

enum Index {
  static func escape(_ text: String) -> String {
    text.replacingOccurrences(of: "&", with: "&amp;")
      .replacingOccurrences(of: "<", with: "&lt;")
      .replacingOccurrences(of: ">", with: "&gt;")
      .replacingOccurrences(of: "\"", with: "&quot;")
      .replacingOccurrences(of: "'", with: "&#39;")
  }

  static func render(_ links: [Link]) -> String {
    let rows = links.enumerated().map { index, link in
      let url = escape(link.raw)
      return """
        <li><span>\(index+1)</span><a href="\(url)" target="_blank" rel="noopener noreferrer"><strong>\(escape(link.host))</strong><small>\(url)</small></a></li>
        """
    }.joined(separator: "\n")
    return """
      <!doctype html>
      <html lang="zh-CN"><head>
      <meta charset="utf-8">
      <meta name="viewport" content="width=device-width,initial-scale=1">
      <meta name="referrer" content="no-referrer">
      <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; base-uri 'none'; form-action 'none'">
      <title>我的收藏链接</title>
      <style>
      *{box-sizing:border-box}
      body{background:#f8f8f4;color:#1f342f;font:16px/1.6 system-ui,sans-serif;margin:0 auto;padding:4vh 6vw;max-width:1000px}
      header{border-top:5px solid #226454;padding-top:1rem}
      h1{font:600 clamp(28px,5vw,42px)/1.25 Georgia,"Songti SC",serif;margin:.6rem 0}
      p,small,li span{color:#566760;font-size:14px}
      div{display:flex;gap:16px;align-items:center;position:sticky;top:0;background:#f8f8f4;padding:14px 0;border-bottom:1px solid #b4c1ba}
      input{min-width:0;flex:1;border:1px solid #9caaa2;border-radius:4px;padding:12px 14px;color:inherit;background:white;font:inherit}
      output,span{font-variant-numeric:tabular-nums}
      ol{margin:0;padding:0}
      li:not([hidden]){display:flex;align-items:baseline;gap:12px;border-bottom:1px solid #dce1dd;padding:14px 0}
      li span{min-width:3em}
      a{min-width:0;color:#165b48;text-decoration:none;overflow-wrap:anywhere}
      small{display:block;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
      a:hover strong,a:focus strong{text-decoration:underline}
      </style></head><body>
      <header><h1>我的收藏链接</h1><p>按首次收录顺序排列。搜索在本地完成，点击链接会访问原网站。</p></header>
      <div><input type="search" id="query" aria-label="搜索域名或网址" placeholder="搜索域名或网址"><output id="count" aria-live="polite">\(links.count) 条</output></div>
      <ol>\(rows)</ol>
      <p id="empty" \(links.isEmpty ? "" : "hidden")>没有匹配的链接。</p>
      <script>
      const rows = Array.from(document.querySelectorAll("li"), el => [el, el.querySelector("a").textContent.toLowerCase()]);
      document.querySelector("#query").addEventListener("input", event => {
        const term = event.target.value.trim().toLowerCase();
        let count = 0;
        for (const [row, text] of rows) {
          row.hidden = !text.includes(term);
          if (!row.hidden) count++;
        }
        document.querySelector("#count").textContent = count + " 条";
        document.querySelector("#empty").hidden = count !== 0;
      });
      </script></body></html>
      """
  }
}
