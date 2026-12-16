// 在真机 WebView 里执行一段 JS 并打印结果（主控验收用，见云盘「书笺 项目备份/文档/01-开发手册.md」第四节）
// 用法：node tools/cdp-eval.mjs <ws 地址> "<JS 表达式>"
// ws 地址：adb forward tcp:9333 localabstract:webview_devtools_remote_<pid> 之后 curl -s localhost:9333/json
const [, , url, expr] = process.argv;
const ws = new WebSocket(url);
ws.onopen = () => ws.send(JSON.stringify({ id: 1, method: 'Runtime.evaluate', params: { expression: expr, awaitPromise: true, returnByValue: true } }));
ws.onmessage = (m) => {
  const d = JSON.parse(m.data);
  if (d.id === 1) {
    console.log(JSON.stringify(d.result, null, 1));
    ws.close();
  }
};
