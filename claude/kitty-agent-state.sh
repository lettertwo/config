#!/usr/bin/env bash
# kitty-agent-state.sh — show a Claude Code session's state in its terminal: an OSC 9;4
# progress bar (kitty, ghostty), and in kitty a tab color, a bell, and desktop alerts.
#
#   session-start  (SessionStart)                tag the window, print kitty context for Claude
#   running        (UserPromptSubmit, PreToolUse, PostToolUse)
#                                                bar on, tab "running"
#   needs          (Notification)                tab "needs", alert
#   stop           (Stop)                        bar off, tab cleared, alert
#   failed         (StopFailure)                 bar off, tab "failed", alert
#   clear          (Interrupt, SessionEnd)       bar off, tab cleared
#
# The state lives in the window's `agent_state` user var. The tab takes the color of the
# most urgent state among all of its windows (needs > failed > running), so a tab holding
# Claude next to Hunk, or two Claude sessions, still shows the one that wants attention.
# SessionStart also sets `claude_cwd` (the worktree toplevel) and `claude_session`, which
# tools outside Claude use to find its window.
#
# Alerts are a bell plus an OSC 99 desktop notification with `o=unfocused`, so kitty only
# shows them when this window isn't the one in front; the bell marks the tab through the
# `{bell_symbol}` in kitty's tab title template.
#
# The hooks run synchronously so their events land in order, which async hooks don't
# guarantee (a late PostToolUse could repaint a tab that Stop just cleared). The kitty
# calls go to the background and get at most a second, so a slow kitty never holds up a
# turn. PreToolUse and PostToolUse fire on every tool call, so a per-window cache file
# skips the kitty calls while the state is already "running".
#
# Claude's native progress bar stays off ("terminalProgressBarEnabled": false): kitty isn't
# on its allowlist, and its indeterminate sequence `9;4;3;` has a trailing field kitty
# rejects. Writes go to the terminal device, never stdout, except the SessionStart context.
# Always exits 0.

event=$1
input=$(cat 2>/dev/null)
field() { jq -r "$1 // empty" <<<"$input" 2>/dev/null; }

in_kitty=0
[ -n "$KITTY_WINDOW_ID" ] && [ -n "$KITTY_LISTEN_ON" ] && in_kitty=1

# /dev/<tty> of the first ancestor with a real controlling terminal (the hook and its
# shell wrappers have none: "??"). That ancestor is Claude or its login shell. Found in
# the foreground, while the hook's parent is still there.
dev=""; pid=$PPID
for _ in 1 2 3 4 5 6 7 8; do
  { [ -n "$pid" ] && [ "$pid" != 1 ]; } || break
  t=$(ps -o tty= -p "$pid" 2>/dev/null | tr -d ' ')
  if [ -n "$t" ] && [ "$t" != "?" ] && [ "$t" != "??" ]; then dev="/dev/$t"; break; fi
  pid=$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ')
done

progress() { # on | off, in terminals that render OSC 9;4
  local ok=$in_kitty
  [ -n "$KITTY_WINDOW_ID" ] || [ -n "$GHOSTTY_RESOURCES_DIR" ] && ok=1
  case "$TERM:$TERM_PROGRAM" in *kitty*|*ghostty*) ok=1 ;; esac
  [ "$ok" = 1 ] && [ -n "$dev" ] || return 0
  case $1 in
    on)  printf '\033]9;4;3\007' >"$dev" 2>/dev/null ;;  # indeterminate
    off) printf '\033]9;4;0\007' >"$dev" 2>/dev/null ;;
  esac
}

case $event in
  running) progress on ;;
  stop | failed | clear) progress off ;;
esac

W=$KITTY_WINDOW_ID
cache="${TMPDIR:-/tmp}/claude-agent-state/${KITTY_PID:-0}-$W"

set_state() { # running | needs | failed | "" (clear)
  if [ -n "$1" ]; then kitten @ set-user-vars --match "id:$W" "agent_state=$1"
  else kitten @ set-user-vars --match "id:$W" agent_state; fi >/dev/null 2>&1
  mkdir -p "${cache%/*}" && printf '%s' "$1" >"$cache"
  local states bg fg='#27212E'
  states=$(kitten @ ls --match-tab "window_id:$W" 2>/dev/null |
    jq -r '[.[].tabs[].windows[].user_vars.agent_state // empty] | join(" ")')
  case " $states " in   # laserwave: color11, color9, color4
    *" needs "*)   bg='#FFB85B' ;;
    *" failed "*)  bg='#FF3E7B' ;;
    *" running "*) bg='#40B4C4' ;;
    *)             bg=NONE fg=NONE ;;
  esac
  kitten @ set-tab-color --match "window_id:$W" \
    active_bg="$bg" inactive_bg="$bg" active_fg="$fg" inactive_fg="$fg" >/dev/null 2>&1
}

alert() { # title body
  [ -n "$dev" ] || return 0
  local id="claude-${KITTY_PID:-0}-$W" t b
  t=$(printf '%s' "$1" | base64 | tr -d '\n')
  b=$(printf '%s' "$2" | tr '\n' ' ' | tr -d '\000-\010\013-\037' | cut -c1-200 | base64 | tr -d '\n')
  printf '\a\033]99;i=%s:d=0:e=1:o=unfocused:p=title;%s\033\\\033]99;i=%s:d=1:e=1:p=body;%s\033\\' \
    "$id" "$t" "$id" "$b" >"$dev" 2>/dev/null
}

kitty_work() {
  local project; project=$(basename "$(field .cwd)")
  case $event in
    session-start)
      local cwd top
      cwd=$(field .cwd); top=$(git -C "$cwd" rev-parse --show-toplevel 2>/dev/null) || top=$cwd
      kitten @ set-user-vars --match "id:$W" claude_cwd="$top" claude_session="$(field .session_id)" >/dev/null 2>&1
      # A compact or resume can come mid-turn; keep "running" through it.
      [ "$(cat "$cache" 2>/dev/null)" = running ] || set_state "" ;;
    running)
      set_state running ;;
    needs)
      set_state needs
      alert "Claude · Needs input in $project" "$(field .message)" ;;
    stop)
      set_state ""
      alert "Claude · Done in $project" "$(field .last_assistant_message)" ;;
    failed)
      set_state failed
      alert "Claude · Failed in $project" "$(field .error)" ;;
    clear)
      set_state ""
      [ "$(field .hook_event_name)" = SessionEnd ] && {
        rm -f "$cache"
        kitten @ set-user-vars --match "id:$W" claude_cwd claude_session >/dev/null 2>&1
      } ;;
  esac
}

# Checked here rather than in kitty_work, so a cached "running" costs no background job.
if [ "$in_kitty" = 1 ] && ! { [ "$event" = running ] && [ "$(cat "$cache" 2>/dev/null)" = running ]; }; then
  kitty_work </dev/null >/dev/null 2>&1 &
  job=$! i=0
  while [ $i -lt 50 ] && kill -0 "$job" 2>/dev/null; do sleep 0.02; i=$((i + 1)); done
fi

if [ "$event" = session-start ] && [ "$in_kitty" = 1 ]; then
  cat <<EOF
# kitty

This session runs in kitty window $W, in a tab it shares with windows the user owns (usually a Hunk diff viewer, and an nvim overlay).

- Never focus, resize, rearrange, or close a window you didn't open, and never act outside this tab, unless the user names the target.
- Never \`kitten @ send-text\` into another window: the text lands in whatever the user is typing there.
- If a \`kitten @\` command fails, report it and stop. Don't work around it by moving focus.
- \`~/.claude/bin/hunk-tab\` prints the session id of each Hunk session running in this tab, and nothing when there is none. When \`hunk session list\` shows more than one session, pass that id to \`hunk session\` commands instead of \`--repo\`.
EOF
fi
exit 0
