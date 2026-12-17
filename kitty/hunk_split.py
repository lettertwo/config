"""Open Hunk as the wide left pane of the caller's tab, and focus it.

    kitten @ kitten --match id:$KITTY_WINDOW_ID hunk_split.py CWD HUNK [ARGS...]

HUNK is the path to the hunk binary, resolved by the caller: kitty's own PATH, when launched
from the Dock, lacks the user's bin directories. The window carries the user var `hunk_for`,
the id of the window that opened it. Prints the new window's id.
"""

from worklayout import _build, _get_leaves


def main(args):
    pass


def _prepend(tab, group_id):
    """Rebuild the work layout with one window in the top-left slot, the rest in their order."""
    if tab.current_layout.name != "splits":
        return
    root = tab.current_layout.pairs_root
    if root is None:
        ids = sorted(g.id for g in tab.windows.iter_all_layoutable_groups())
    elif root.horizontal:
        ids = _get_leaves(root)
    else:
        ids = _get_leaves(root.one) + _get_leaves(root.two)
    tab.current_layout.pairs_root = _build([group_id] + [i for i in ids if i != group_id])
    tab.relayout()


def handle_result(args, answer, target_window_id, boss):
    caller = boss.window_id_map.get(target_window_id)
    tab = caller.tabref() if caller else None
    if tab is None or len(args) < 3:
        return "hunk_split: needs a caller window, a working directory, and the hunk binary"
    cwd, argv = args[1], args[2:]
    new_id = boss.call_remote_control(caller, (
        "launch", "--type=window", f"--match=id:{caller.id}", f"--cwd={cwd}", "--copy-env",
        "--var", f"hunk_for={caller.id}", *argv,
    ))
    window = boss.window_id_map.get(int(new_id)) if str(new_id).isdigit() else None
    if window is None:
        return f"hunk_split: launch returned {new_id!r}"
    group = tab.windows.group_for_window(window)
    if group is not None:
        _prepend(tab, group.id)
    return str(window.id)


handle_result.no_ui = True
