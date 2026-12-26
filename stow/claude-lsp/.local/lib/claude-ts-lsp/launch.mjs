// Starts typescript-language-server for Claude Code with its "quick answers" server turned off.
// That server replies while the project is still loading and reports "1 reference" for everything.
// Only the first message (initialize) is changed; everything after it passes straight through.
import { spawn } from "node:child_process";
import { homedir } from "node:os";
const cli = `${homedir()}/.local/lib/claude-ts-lsp/server/node_modules/typescript-language-server/lib/cli.mjs`;
const child = spawn(process.execPath, [cli, ...process.argv.slice(2)], { stdio: ["pipe", "inherit", "inherit"] });
child.on("exit", (code) => process.exit(code ?? 1));
child.stdin.on("error", () => {});
for (const s of ["SIGTERM", "SIGINT", "SIGHUP"]) process.on(s, () => child.kill(s));
let buf = Buffer.alloc(0);
process.stdin.on("end", () => child.stdin.end());
process.stdin.on("data", function first(chunk) {
  buf = Buffer.concat([buf, chunk]);
  const head = buf.indexOf("\r\n\r\n");
  if (head < 0) return;
  const len = Number(/content-length: *(\d+)/i.exec(buf.subarray(0, head).toString())?.[1]);
  if (buf.length < head + 4 + len) return;
  const msg = JSON.parse(buf.subarray(head + 4, head + 4 + len).toString());
  if (msg.method === "initialize") {
    const o = (msg.params.initializationOptions ??= {});
    o.tsserver = { useSyntaxServer: "never", ...o.tsserver };
  }
  const body = Buffer.from(JSON.stringify(msg));
  child.stdin.write(`Content-Length: ${body.length}\r\n\r\n`);
  child.stdin.write(body);
  child.stdin.write(buf.subarray(head + 4 + len));
  process.stdin.off("data", first);
  process.stdin.pipe(child.stdin);
});
