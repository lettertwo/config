"""One long-lived nvim per tab, in an overlay, so its LSP servers stay warm between trips.

    kitten nvim_tab.py toggle            show the tab's nvim (launching it if needed), or from
                                         nvim, go back to the window that was in front before
    kitten nvim_tab.py open FILE [LINE]  show FILE at LINE in the tab's nvim

The overlay covers the window it was first launched from and stays there: kitty shows the most
recently focused window of an overlay stack, so focusing the covered window hides nvim without
stopping it. Showing nvim from another window in the tab raises it over its original window.
`:q` closes it, and the next use launches a fresh one. Run `open` over remote control from a
program with `kitten @ kitten --match id:$KITTY_WINDOW_ID nvim_tab.py open FILE LINE`.

The window carries user vars: `nvim_tab` (its tab id), `nvim_host` (the window it covers), and
`nvim_return` (where `toggle` goes back to).
"""

import os
import shutil
import subprocess
import tempfile


def main(args):
    pass


def _nvim():
    # kitty's own PATH, when launched from the Dock, lacks the user's bin directories.
    extra = [os.path.expanduser("~/.local/bin"), "/opt/homebrew/bin", "/usr/local/bin"]
    return shutil.which("nvim", path=os.pathsep.join([os.environ.get("PATH", ""), *extra])) or "nvim"


def _socket(tab):
    # Tab ids restart with each kitty instance, so the pid keeps instances apart.
    return os.path.join(tempfile.gettempdir(), f"kitty-nvim-{os.getpid()}-{tab.id}.sock")


def _find(boss, tab):
    for window in boss.window_id_map.values():
        if window.user_vars.get("nvim_tab") == str(tab.id):
            return window
    return None


def _vim_string(text):
    return "'" + text.replace("'", "''") + "'"


def _send(socket, path, line):
    expr = f"execute(['edit +{line} ' .. fnameescape({_vim_string(path)}), 'normal! zz'])"
    try:
        result = subprocess.run(
            [_nvim(), "--server", socket, "--remote-expr", expr],
            stdin=subprocess.DEVNULL,
            capture_output=True,
            timeout=2,
        )
    except (OSError, subprocess.TimeoutExpired) as error:
        return str(error)
    return result.stderr.decode(errors="replace").strip() if result.returncode else None


def _launch(boss, caller, tab, argv):
    socket = _socket(tab)
    # An nvim that died without cleaning up leaves its socket behind, and `--listen` refuses a taken path.
    if os.path.exists(socket):
        os.unlink(socket)
    # An overlay covers its tab's active window, which is the caller when a key ran this, but not
    # always when a program did.
    boss.call_remote_control(caller, ("focus-window", f"--match=id:{caller.id}"))
    boss.call_remote_control(caller, (
        "launch", "--type=overlay", f"--match=id:{caller.id}", f"--source-window=id:{caller.id}",
        "--cwd=current", "--copy-env",
        "--var", f"nvim_tab={tab.id}", "--var", f"nvim_host={caller.id}", "--var", f"nvim_return={caller.id}",
        _nvim(), "--listen", socket, *argv,
    ))


def _show(boss, caller, nvim):
    if nvim.id != caller.id:
        boss.call_remote_control(caller, ("set-user-vars", f"--match=id:{nvim.id}", f"nvim_return={caller.id}"))
    # nvim's own spacing, which it set on VimEnter and `_back` reset.
    boss.call_remote_control(caller, ("set-spacing", f"--match=id:{nvim.id}", "padding=0", "margin=0"))
    boss.call_remote_control(caller, ("focus-window", f"--match=id:{nvim.id}"))


def _back(boss, nvim):
    # Focusing the covered window lowers nvim to the bottom of the overlay group, where kitty lays the
    # group out with nvim's spacing but hit-tests the shown window with its own. With nvim's zero
    # padding there, the shown window's left edge goes negative and wraps, so it gets no clicks.
    boss.call_remote_control(nvim, ("set-spacing", f"--match=id:{nvim.id}", "padding=default", "margin=default"))
    # The return window may be elsewhere in the tab.
    for key in ("nvim_host", "nvim_return"):
        target = boss.window_id_map.get(int(nvim.user_vars.get(key, "0") or 0))
        if target is not None and target.id != nvim.id:
            boss.call_remote_control(nvim, ("focus-window", f"--match=id:{target.id}"))


def handle_result(args, answer, target_window_id, boss):
    caller = boss.window_id_map.get(target_window_id)
    tab = caller.tabref() if caller else None
    if caller is None or tab is None:
        return "nvim_tab: no window to act on"
    command, rest = (args[1], args[2:]) if len(args) > 1 else ("toggle", [])
    nvim = _find(boss, tab)

    if command == "toggle":
        if nvim is None:
            _launch(boss, caller, tab, [])
        elif nvim.id == caller.id:
            _back(boss, nvim)
        else:
            _show(boss, caller, nvim)
        return None

    if command == "open" and rest:
        path = os.path.abspath(os.path.join(caller.child.foreground_cwd or "", os.path.expanduser(rest[0])))
        line = int(rest[1]) if len(rest) > 1 and rest[1].isdigit() else 1
        if nvim is None:
            _launch(boss, caller, tab, [f"+{line}", path])
            return None
        error = _send(_socket(tab), path, line)
        _show(boss, caller, nvim)
        return f"nvim_tab: {error}" if error else None

    return f"nvim_tab: unknown command {' '.join(args[1:])!r}"


handle_result.no_ui = True
