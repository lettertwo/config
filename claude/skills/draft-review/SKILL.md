---
name: draft-review
description: >-
  Review changes to a document outside version control in Hunk: a diff beside this kitty window
  against the last finished review pass, the start of the current turn, or nothing (the whole draft),
  with the notes saved for any session to read. Use when the user wants to review a draft that isn't in git, or
  says they left notes on a draft in Hunk.
---

# Draft review

`~/.claude/bin/draft-review` keeps numbered snapshots of a file and opens Hunk on the difference.
Load `hunk-review` for the `hunk session` commands. A file-compare session has no repo, so select
it by id (`~/.claude/bin/hunk-tab` prints it), never `--repo`.

- **Open:** `draft-review open <file> [mark|turn|full]` opens Hunk as the left pane of this tab,
  moves focus to it, and prints the session id. The first open records a mark. If the file is
  already open in this tab (`hunk-tab` prints a session whose title ends in `↔ <file name>`),
  don't open a second one.
- **What the diff compares against:** `mark` (default) is the last finished review pass, so the
  diff collects every change since. `turn` is the file right before your first edit in the
  current turn, taken by a hook on Edit and Write; edits through Bash take no snapshot, so edit
  drafts with Edit or Write. `full` compares against an empty file, so the whole document shows
  and every line takes a note: use it when the user wants to review the draft as it stands.
  Switch with `draft-review since <file> mark|turn|full`. Hunk reloads on its own.
- **Notes:** `draft-review notes <file>` prints the notes of the latest review as markdown, each
  under the text it was left on, with replies after it. It works from any session and after Hunk
  has closed, since a saver copies the notes every 2 seconds while Hunk runs (a note written in
  the last 2 seconds before closing can be missed). For replying in a live session, use
  `hunk session comment list <id> --type all --json` and `comment add --reply-to`. Make the
  edits, and say which notes each edit answers.
- **Mark:** when the user says a pass is done, run `draft-review mark <file>`. Don't mark on your
  own: the mark decides what the user sees as changed.
- `draft-review list <file>` shows the snapshots, if the user wants an older version back.
