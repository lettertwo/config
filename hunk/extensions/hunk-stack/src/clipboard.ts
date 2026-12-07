import { spawn } from "node:child_process";

/**
 * Puts text on the macOS clipboard through `pbcopy`; resolves to an error message, or null.
 * Commands get no clipboard from the extension API (only a mounted pane's actions carry
 * `copyText`), and the renderer owns the tty, so an OSC 52 write of our own could land mid-frame.
 */
export function copyToClipboard(text: string): Promise<string | null> {
  return new Promise((resolve) => {
    const child = spawn("pbcopy", [], { stdio: ["pipe", "ignore", "pipe"] });
    let stderr = "";
    child.stderr.on("data", (chunk) => (stderr += chunk));
    child.on("error", (error) => resolve(`stack: pbcopy failed: ${error.message}`));
    child.on("close", (code) => resolve(code === 0 ? null : `stack: pbcopy failed: ${stderr.trim() || `exit ${code}`}`));
    child.stdin.end(text);
  });
}
