#!/usr/bin/env bash
# Regression test for the prefix-v binding in .tmux.conf.
#
# The current pane's path MUST reach the popup via display-popup's -d flag,
# which tmux format-expands at RUN time. tmux does NOT format-expand the
# display-popup *shell-command*, so passing '#{pane_current_path}' as an
# argument to the launcher sends it the literal string "#{pane_current_path}"
# (the bug that made the popup print `cannot enter #{pane_current_path}`).
set -u
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
. "$here/lib.sh"

# Requires tmux >= 3.2 for the if-shell `{ }` block syntax in .tmux.conf. On an
# older tmux the config load below fails (swallowed), $binding is empty, and the
# assertions fail loudly — which is the correct signal on an unsupported host.
command -v tmux >/dev/null 2>&1 || { echo "skip: tmux not installed"; exit 0; }

conf="$here/../.tmux.conf"

# Load the real config into a throwaway server on a private socket — this does
# NOT touch any live tmux session — and read back the parsed prefix-v binding.
sock="vlv-bind-$$"
tmux -L "$sock" -f "$conf" new-session -d -x 200 -y 50 2>/dev/null
keys=$(tmux -L "$sock" list-keys -T prefix 2>/dev/null | grep -- 'tmux-valvonta-popup' || true)
# prefix-v (per repo) and prefix-V (workspace) both call the launcher.
binding=$(printf '%s\n' "$keys" | grep -v -- '--workspace' || true)
ws_binding=$(printf '%s\n' "$keys" | grep -- '--workspace' || true)
tmux -L "$sock" kill-server 2>/dev/null || true

assert_contains "$binding" "if-shell" "prefix-v is a toggle (if-shell)"
assert_contains "$binding" "m:vlv-*" "toggle matches the vlv-* session name"
assert_contains "$binding" "detach-client" "inside the float -> detach (hide)"
assert_contains "$binding" "display-popup" "outside the float -> open the popup"
assert_contains "$binding" "-d " "the popup sets its working dir via -d"
assert_contains "$binding" "pane_current_path" "the -d dir is #{pane_current_path}"

# The launcher must still NOT be handed a #{...} format (the original -d bug).
# tmux renders the shell-command last, so any "#{" appearing AFTER the script
# name would mean a format was wrongly passed as a launcher argument.
case "$binding" in
  *"tmux-valvonta-popup"*"#{"*) launcher_format="present" ;;
  *) launcher_format="absent" ;;
esac
assert_eq "$launcher_format" "absent" "launcher receives no #{...} argument"

# prefix-V: the workspace popup, same hide/show toggle, no format handed over.
assert_contains "$ws_binding" " V " "prefix-V is bound"
assert_contains "$ws_binding" "detach-client" "inside the float -> detach (hide)"
assert_contains "$ws_binding" "tmux-valvonta-popup --workspace" "opens the workspace popup"
case "$ws_binding" in
  *"tmux-valvonta-popup"*"#{"*) ws_format="present" ;;
  *) ws_format="absent" ;;
esac
assert_eq "$ws_format" "absent" "workspace launcher receives no #{...} argument"

pass
