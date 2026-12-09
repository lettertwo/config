import { spawn } from "node:child_process";
import type { ExtensionDiffHunk, ExtensionFileSide } from "hunkdiff/extension";

/**
 * Shows the file at `path` (absolute) on `line` in a long-lived editor; resolves to an error
 * message, null once the editor has it, or "unavailable" when this terminal can't host one, so the
 * caller falls back to Hunk's own editor.
 */
export type OpenInEditor = (path: string, line: number) => Promise<string | null | "unavailable">;

/**
 * The on-disk line for the diff's current line. An old-side line has no place in the file on
 * disk, so it maps to the same offset into the hunk's new range, clamped to that range.
 */
export function diskLine(
  hunks: readonly ExtensionDiffHunk[],
  hunkIndex: number | null,
  current: { side: ExtensionFileSide; line: number } | null,
): number {
  const hunk = hunkIndex === null ? undefined : hunks[hunkIndex];
  if (current?.side === "new") {
    return current.line;
  }
  const newRange = hunk?.newRange;
  if (!newRange) {
    return Math.max(1, current?.line ?? 1);
  }
  if (!current || !hunk.oldRange) {
    return Math.max(1, newRange[0]);
  }
  const offset = current.line - hunk.oldRange[0];
  return Math.max(1, Math.min(newRange[0] + offset, newRange[1]));
}

/**
 * Hands the file to the kitty config's `nvim_tab.py` kitten, which keeps one nvim per kitty tab in
 * an overlay and focuses it; its `cmd+e` toggle comes back to hunk with nvim still running.
 */
export function kittyOpenInEditor(env: NodeJS.ProcessEnv = process.env): OpenInEditor {
  return (path, line) =>
    new Promise((resolve) => {
      // Without KITTY_LISTEN_ON, `kitten @` talks over the tty, which the renderer owns.
      if (!env.KITTY_WINDOW_ID || !env.KITTY_LISTEN_ON) {
        resolve("unavailable");
        return;
      }
      const child = spawn(
        "kitten",
        ["@", "kitten", "--match", `id:${env.KITTY_WINDOW_ID}`, "nvim_tab.py", "open", path, String(line)],
        { stdio: ["ignore", "pipe", "pipe"] },
      );
      // The kitten reports its own failures on stdout; `kitten @` reports its own on stderr.
      let output = "";
      child.stdout.on("data", (chunk) => (output += chunk));
      child.stderr.on("data", (chunk) => (output += chunk));
      child.on("error", (error) => resolve(`stack: kitten @ kitten failed: ${error.message}`));
      child.on("close", (code) => {
        const message = output.trim();
        resolve(code === 0 && !message ? null : message || `stack: kitten @ kitten failed: exit ${code}`);
      });
    });
}
