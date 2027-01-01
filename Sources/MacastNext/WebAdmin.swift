import Foundation

/// Advanced settings page served on `http://127.0.0.1:<port>/` (Macast's "Advanced Setting"):
/// JSON config editor + log viewer + /api endpoints, same query names Macast uses:
///   GET  /api?query=log            → {"logs": "..."}     (tail of the app log)
///   GET  /api?query=launch-param   → settings JSON object
///   GET  /api?query=plugin-info    → {"platform","version","plugins":[...]}  (built-in players/protocols)
///   POST /   save-launch-param=<json> → {"code":0,"message":"success"} | {"code":1,...}
enum WebAdmin {
    static var version: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "0.8.33"
    }

    // MARK: - helpers

    static func jsonResponse(_ obj: [String: Any], status: Int = 200) -> HTTPResponse {
        let data = (try? JSONSerialization.data(withJSONObject: obj, options: [])) ?? Data("{}".utf8)
        return HTTPResponse(status: status, headers: ["Content-Type": "application/json;charset=utf-8"], body: data)
    }

    static func queryValue(_ query: String, _ key: String) -> String {
        for part in query.split(separator: "&") {
            let kv = part.split(separator: "=", maxSplits: 1).map(String.init)
            guard kv.count >= 1 else { continue }
            if kv[0] == key {
                let raw = kv.count > 1 ? kv[1] : ""
                return raw.replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? raw
            }
        }
        return ""
    }

    static func tailLog(maxBytes: Int = 65536) -> String {
        let path = Log.shared.logPath
        guard let fh = FileHandle(forReadingAtPath: path) else { return "" }
        defer { try? fh.close() }
        let size = (try? fh.seekToEnd()) ?? 0
        let start = size > UInt64(maxBytes) ? size - UInt64(maxBytes) : 0
        try? fh.seek(toOffset: start)
        let data = (try? fh.readToEnd()) ?? Data()
        return String(data: data, encoding: .utf8) ?? ""
    }

    static func settingsJSONString() -> String {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? enc.encode(SettingsStore.shared.settings) else { return "{}" }
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    // MARK: - /api

    static func api(query: String) -> HTTPResponse {
        switch queryValue(query, "query") {
        case "log":
            return jsonResponse(["logs": tailLog()])

        case "launch-param", "settings":
            let s = settingsJSONString()
            if let obj = try? JSONSerialization.jsonObject(with: Data(s.utf8)) as? [String: Any] {
                return jsonResponse(obj)
            }
            return jsonResponse([:])

        case "plugin-info":
            return jsonResponse([
                "platform": "darwin",
                "version": version,
                "plugins": pluginInfo(),
            ])

        default:
            return jsonResponse([
                "api?query=log": "get logs of 幕投",
                "api?query=launch-param": "get settings of 幕投",
                "api?query=plugin-info": "built-in players / protocols",
            ])
        }
    }

    /// Built-in "plugins" (Macast listed its renderer/protocol plugins here; we have no plugin
    /// loader, so this reports the native capabilities instead).
    static func pluginInfo() -> [[String: Any]] {
        [
            ["type": "renderer", "title": "内嵌 MPV (libmpv)", "desc": "内嵌 libmpv + 自绘 HUD 播放窗", "author": "幕投", "version": version, "platform": "darwin"],
            ["type": "renderer", "title": "外部 mpv", "desc": "系统 mpv 子进程 + IPC", "author": "幕投", "version": version, "platform": "darwin"],
            ["type": "renderer", "title": "IINA", "desc": "iina-cli + mpv IPC", "author": "幕投", "version": version, "platform": "darwin"],
            ["type": "renderer", "title": "浏览器", "desc": "系统默认浏览器打开（可选复制链接）", "author": "幕投", "version": version, "platform": "darwin"],
            ["type": "renderer", "title": "直播列表", "desc": "M3U8 直播频道列表", "author": "幕投", "version": version, "platform": "darwin"],
            ["type": "protocol", "title": "DLNA", "desc": "UPnP/DLNA MediaRenderer (AVTransport/RenderingControl/ConnectionManager)", "author": "幕投", "version": version, "platform": "darwin"],
            ["type": "protocol", "title": "NVA 哔哩必连", "desc": "云视听小电视 NirvanaControl 协议 + 弹幕", "author": "幕投", "version": version, "platform": "darwin"],
            ["type": "protocol", "title": "Google Cast", "desc": "外挂 cast-receiver (v2)", "author": "幕投", "version": version, "platform": "darwin"],

        ]
    }

    // MARK: - page

    static func page() -> HTTPResponse {
        HTTPResponse(status: 200, contentType: "text/html; charset=utf-8", body: html)
    }

    private static let html = #"""
    <!doctype html>
    <html lang="zh-CN"><head><meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title>幕投 · 高级设置</title>
    <style>
      body{font:14px/1.5 -apple-system,BlinkMacSystemFont,"PingFang SC",sans-serif;max-width:860px;margin:24px auto;padding:0 16px;color:#222}
      h1{font-size:22px;margin:0 0 4px} h2{font-size:16px;margin:26px 0 8px}
      .sub{color:#777;font-size:12px} .row{display:flex;gap:8px;align-items:center;flex-wrap:wrap}
      textarea{width:100%;box-sizing:border-box;font:12px/1.45 ui-monospace,Menlo,monospace;border:1px solid #ccc;border-radius:6px;padding:10px;background:#fafafa}
      #cfg{height:300px} #log{height:220px;white-space:pre;overflow:auto}
      button{font:13px -apple-system,sans-serif;padding:6px 14px;border-radius:6px;border:1px solid #bbb;background:#fff;cursor:pointer}
      button.primary{background:#0a7cff;border-color:#0a7cff;color:#fff}
      button:hover{opacity:.85} .msg{color:#0a7cff;font-size:12px} .err{color:#d33}
      code{background:#f1f1f1;padding:1px 4px;border-radius:3px}
      .faq li{margin:6px 0} .tags span{display:inline-block;background:#eef4ff;border-radius:4px;padding:1px 6px;margin:2px 4px 2px 0;font-size:12px}
      hr{border:0;border-top:1px solid #eee;margin:22px 0}
      @media (prefers-color-scheme: dark){
        body{color:#e6e6e6;background:#111}
        .sub{color:#9a9a9a}
        textarea{border-color:#3a3a3a;background:#1b1b1b;color:#e6e6e6}
        button{border-color:#444;background:#222;color:#e6e6e6}
        button.primary{background:#0a7cff;border-color:#0a7cff;color:#fff}
        .msg{color:#4da3ff} .err{color:#ff6b6b}
        code{background:#2a2a2a}
        .tags span{background:#1e2a44}
        hr{border-top-color:#2a2a2a}
      }
    </style></head><body>
    <h1>幕投 <span class="sub">高级设置 · v<span id="ver">–</span></span></h1>
    <div class="sub">DLNA / NVA（哔哩必连）/ Google Cast 投屏接收 · <span id="host"></span></div>
    <hr>
    <h2>配置（JSON，等同 settings.json）</h2>
    <div class="row"><button class="primary" onclick="saveCfg()">保存并重启服务</button>
      <button onclick="loadCfg()">重新载入</button><span id="msg" class="msg"></span></div>
    <textarea id="cfg" spellcheck="false"></textarea>
    <div class="sub">常用键：<code>friendlyName</code> 设备名 · <code>port</code> HTTP 端口（0=自动）· <code>player</code> embedded/mpv/iina/browser/live ·
      <code>playerWindowSize</code> small/standard/large/auto/fullscreen · <code>playerWindowPosition</code> center/topRight/topLeft/bottomRight/bottomLeft ·
      <code>ontop</code> · <code>hwdecEnabled</code> · <code>forceDedicatedGPU</code> · <code>defaultVolume</code> · <code>language</code> system/zh/en ·
      <code>nvaEnabled</code> · <code>castEnabled</code> · <code>blockedInterfaces</code> / <code>additionalInterfaces</code>（网卡名数组）· <code>autoCheckUpdate</code> · <code>startAtLogin</code></div>
    <h2>内置播放器 / 协议</h2>
    <div id="plugins" class="tags"></div>
    <h2>日志（最近 64 KB）</h2>
    <div class="row"><button onclick="loadLog()">刷新日志</button><span class="sub" id="logpath"></span></div>
    <textarea id="log" readonly spellcheck="false"></textarea>
    <hr>
    <h2>FAQ</h2>
    <ul class="faq">
      <li><b>怎么用？</b> 打开 幕投，菜单栏出现图标；手机/电视上的投屏按钮选择本机设备即可（DLNA、云视听小电视、Google Cast）。</li>
      <li><b>找不到设备？</b> 确认手机与电脑在同一 Wi-Fi；路由器关闭 AP 隔离；检查 macOS 防火墙是否拦截；有线+无线混用时可在 <code>blockedInterfaces</code> 里屏蔽多余网卡（如 <code>["en1"]</code>，<code>ifconfig</code> 可查网卡名）。</li>
      <li><b>改完配置没生效？</b> 这个页面保存后会自动重启服务；修改 <code>port</code> 若端口被占用会自动换一个空闲端口并写回。</li>
      <li><b>配置文件在哪？</b> <code>~/Library/Application Support/MacastNext/settings.json</code>；直播列表 <code>live.m3u8</code> 同目录；日志 <code>~/Library/Logs/MacastNext.log</code>。</li>
      <li><b>网卡过滤：</b> <code>blockedInterfaces</code> 排除（如 VPN 的 utun、桥接接口），<code>additionalInterfaces</code> 额外加入。</li>
    </ul>
    <script>
    const $ = id => document.getElementById(id);
    $('host').textContent = location.host;
    async function loadCfg(){ try{ const r = await fetch('/api?query=launch-param'); $('cfg').value = JSON.stringify(await r.json(), null, 4); }catch(e){ $('msg').textContent='加载失败：'+e; } }
    async function saveCfg(){
      const v = $('cfg').value;
      try { JSON.parse(v); } catch(e) { $('msg').className='msg err'; $('msg').textContent='json format error'; return; }
      try {
        const r = await fetch('/', {method:'POST', headers:{'Content-Type':'application/x-www-form-urlencoded'}, body:'save-launch-param='+encodeURIComponent(v)});
        const j = await r.json();
        if (j.code === 0) { $('msg').className='msg'; $('msg').textContent='已保存，服务正在重启…'; }
        else { $('msg').className='msg err'; $('msg').textContent='保存失败：'+j.message; }
      } catch(e) { $('msg').className='msg err'; $('msg').textContent='保存失败：'+e; }
    }
    async function loadLog(){
      try { const r = await fetch('/api?query=log'); const j = await r.json();
        const el = $('log'); el.textContent = j.logs || ''; el.scrollTop = el.scrollHeight;
      } catch(e) {}
    }
    async function loadInfo(){
      $('logpath').textContent = '~/Library/Logs/MacastNext.log';
      try { const r = await fetch('/api?query=plugin-info'); const j = await r.json();
        $('ver').textContent = j.version || '';
        $('plugins').innerHTML = (j.plugins||[]).map(p => '<span title="'+p.desc+'">'+(p.type==='protocol'?'协议 · ':'播放器 · ')+p.title+'</span>').join('');
      } catch(e) {}
    }
    loadCfg(); loadInfo(); loadLog();
    </script>
    </body></html>
    """#
    // MARK: - 文件传送网页（手机浏览器上传，配合 LocalSend）

    /// GET /files — mobile-friendly upload page (browser → ~/Downloads/幕投/).
    static func filesPage() -> HTTPResponse {
        let html = """
<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<title>幕投 · 文件传送</title>
<style>
:root{color-scheme:dark}
*{box-sizing:border-box}
body{margin:0;font-family:-apple-system,BlinkMacSystemFont,"PingFang SC","HarmonyOS Sans SC","Noto Sans SC",sans-serif;background:#0e0f13;color:#f2f4f8;padding:20px 16px 48px;-webkit-tap-highlight-color:transparent}
header{display:flex;align-items:center;gap:10px;margin:6px 0 18px}
header .logo{font-size:22px}
header h1{font-size:20px;margin:0}
.muted{color:#8b93a3;font-size:13px}
section{background:#171a21;border:1px solid #262b36;border-radius:14px;padding:14px;margin-bottom:14px}
h2{font-size:15px;margin:0 0 10px;color:#b9c2d0;font-weight:600}
#pick{display:block;text-align:center;font-size:17px;font-weight:600;background:#2f6bff;color:#fff;border-radius:12px;padding:16px;cursor:pointer}
#file{display:none}
.row{padding:10px 0;border-top:1px solid #232833}
.row:first-child{border-top:0}
.row .name{font-size:14px;word-break:break-all}
.bar{height:6px;background:#262b36;border-radius:4px;overflow:hidden;margin-top:6px}
.bar>i{display:block;height:100%;width:0;background:#2f6bff;transition:width .15s}
.stat{font-size:12px;color:#8b93a3;margin-top:4px}
.ok{color:#46d17a}
.err{color:#ff6b6b}
.file{display:flex;align-items:center;justify-content:space-between;gap:10px;padding:10px 0;border-top:1px solid #232833}
.file:first-child{border-top:0}
.file .nm{font-size:14px;word-break:break-all}
.file .meta{font-size:12px;color:#8b93a3;margin-top:2px}
.file a{color:#7fb1ff;text-decoration:none;font-size:14px;white-space:nowrap;padding:6px 2px}
textarea{width:100%;box-sizing:border-box;background:#0e0f13;color:#f2f4f8;border:1px solid #2b3240;border-radius:10px;padding:10px;font:inherit;font-size:14px;resize:vertical;min-height:76px}
textarea:focus{outline:none;border-color:#2f6bff}
.msgrow{display:flex;align-items:center;gap:10px;margin-top:8px}
#sendmsg{background:#2f6bff;color:#fff;border:0;border-radius:10px;padding:10px 16px;font-size:14px;font-weight:600;cursor:pointer}
#sendmsg:disabled{opacity:.5}
</style>
</head>
<body>
<header><span class="logo">🎬</span><div><h1>幕投</h1><div class="muted">传到这台 Mac · 保存到「下载/幕投」</div></div></header>
<section>
  <label id="pick" for="file">选择文件（可多选）</label>
  <input id="file" type="file" multiple>
  <div id="uploads"></div>
</section>
<section>
  <h2>发消息到电脑</h2>
  <textarea id="msg" rows="3" placeholder="输入文字，发送后显示在 Mac 的「幕投 · 消息」窗口…"></textarea>
  <div class="msgrow"><button id="sendmsg" type="button">发送消息</button><span id="mst" class="stat"></span></div>
</section>
<section>
  <h2>Mac 上的文件</h2>
  <div id="files" class="muted">加载中…</div>
</section>
<script>
const uploads = document.getElementById('uploads');
const filesEl = document.getElementById('files');
function fmt(n){
  if(n < 1024) return n + ' B';
  if(n < 1048576) return (n / 1024).toFixed(1) + ' KB';
  if(n < 1073741824) return (n / 1048576).toFixed(1) + ' MB';
  return (n / 1073741824).toFixed(2) + ' GB';
}
function uploadOne(file){
  return new Promise(function(resolve){
    const row = document.createElement('div'); row.className = 'row';
    const name = document.createElement('div'); name.className = 'name'; name.textContent = file.name;
    const bar = document.createElement('div'); bar.className = 'bar'; const fill = document.createElement('i');
    const stat = document.createElement('div'); stat.className = 'stat'; stat.textContent = '准备上传…';
    bar.appendChild(fill); row.append(name, bar, stat); uploads.prepend(row);
    const xhr = new XMLHttpRequest();
    xhr.open('POST', '/api/files/upload?name=' + encodeURIComponent(file.name));
    xhr.upload.onprogress = function(e){
      if(e.lengthComputable){
        const p = e.loaded / e.total;
        fill.style.width = (p * 100) + '%';
        stat.textContent = fmt(e.loaded) + ' / ' + fmt(e.total) + ' · ' + Math.round(p * 100) + '%';
      }
    };
    xhr.onload = function(){
      if(xhr.status === 200){ fill.style.width = '100%'; stat.className = 'stat ok'; stat.textContent = '已传到 Mac ✓'; }
      else { stat.className = 'stat err'; stat.textContent = '失败（' + xhr.status + '）'; }
      resolve();
    };
    xhr.onerror = function(){ stat.className = 'stat err'; stat.textContent = '网络错误，重试一下'; resolve(); };
    xhr.send(file);
  });
}
document.getElementById('file').addEventListener('change', async function(e){
  const fs = Array.from(e.target.files || []);
  e.target.value = '';
  if(!fs.length) return;
  for(const f of fs){ await uploadOne(f); }
  loadFiles();
});
async function loadFiles(){
  try{
    const r = await fetch('/api/files');
    if(!r.ok){ filesEl.textContent = '无法获取文件列表（' + r.status + '）'; return; }
    const d = await r.json();
    const items = d.files || [];
    filesEl.className = '';
    filesEl.innerHTML = '';
    if(!items.length){ filesEl.className = 'muted'; filesEl.textContent = 'Mac 上暂时没有可下载的文件'; return; }
    for(const f of items){
      const row = document.createElement('div'); row.className = 'file';
      const l = document.createElement('div');
      const nm = document.createElement('div'); nm.className = 'nm'; nm.textContent = f.name;
      const meta = document.createElement('div'); meta.className = 'meta'; meta.textContent = fmt(f.size);
      l.append(nm, meta);
      const a = document.createElement('a');
      a.href = '/api/download/' + encodeURIComponent(f.id);
      a.textContent = '下载';
      a.setAttribute('download', f.name);
      row.append(l, a);
      filesEl.appendChild(row);
    }
  }catch(err){ filesEl.textContent = '无法获取文件列表'; }
}
const mbtn = document.getElementById('sendmsg');
mbtn.addEventListener('click', async function(){
  const ta = document.getElementById('msg');
  const txt = ta.value.trim();
  if(!txt) return;
  const st = document.getElementById('mst');
  st.textContent = '发送中…'; st.className = 'stat'; mbtn.disabled = true;
  try{
    const r = await fetch('/api/message', { method:'POST', headers:{'Content-Type':'text/plain; charset=utf-8'}, body: txt });
    if(r.ok){ ta.value = ''; st.className = 'stat ok'; st.textContent = '已发送 ✓'; }
    else { st.className = 'stat err'; st.textContent = '失败 ' + r.status; }
  }catch(err){ st.className = 'stat err'; st.textContent = '网络错误'; }
  finally{ mbtn.disabled = false; setTimeout(function(){ if(st.textContent !== '已发送 ✓') return; st.textContent = ''; }, 2400); }
});
loadFiles();
setInterval(loadFiles, 5000);
</script>
</body>
</html>
"""
        return HTTPResponse(status: 200, contentType: "text/html; charset=utf-8", body: html)
    }

}
