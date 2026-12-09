import { describe, expect, it } from "bun:test";
import type { ExtensionDiffHunk } from "hunkdiff/extension";
import { diskLine } from "./editor";

const hunks: ExtensionDiffHunk[] = [
  { index: 0, header: "@@ -10,4 +12,3 @@", oldRange: [10, 13], newRange: [12, 14] },
  { index: 1, header: "@@ -0,0 +1,2 @@", newRange: [1, 2] },
];

describe("diskLine", () => {
  it("takes a new-side line as it is", () => {
    expect(diskLine(hunks, 0, { side: "new", line: 13 })).toBe(13);
  });

  it("maps an old-side line to the same offset into the new range, clamped to it", () => {
    expect(diskLine(hunks, 0, { side: "old", line: 11 })).toBe(13);
    expect(diskLine(hunks, 0, { side: "old", line: 13 })).toBe(14);
  });

  it("falls back to the selected hunk's start, then to line 1", () => {
    expect(diskLine(hunks, 0, null)).toBe(12);
    expect(diskLine(hunks, 1, null)).toBe(1);
    expect(diskLine([], null, null)).toBe(1);
  });
});
