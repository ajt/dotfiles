#!/usr/bin/env bash
# `open` in a Rex pane (.functions): when the Rex app that owns the pane is on
# another machine, files and URLs go to it with `rex open`; everything else,
# and every case of doubt, goes to the real `open`. Stub `rex`, `ps` and
# `open` on PATH record what would have run.
set -u
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
. "$here/lib.sh"

command -v zsh >/dev/null 2>&1 || { echo "skip: zsh not installed"; exit 0; }
command -v jq >/dev/null 2>&1 || { echo "skip: jq not installed"; exit 0; }

tmp=$(mktemp -d "${TMPDIR:-/tmp}/rex-open.XXXXXX")
trap 'command rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/dir"
: > "$tmp/file.pdf"
calls="$tmp/calls.log"
block=block:1

# rex: the pane's owner is client:app; APP_TRANSPORT and APP_PID describe its
# connection. REX_OPEN_FAILS makes `rex open` fail.
cat > "$tmp/bin/rex" <<STUB
#!/bin/sh
[ "\$1" = -C ] && { client=\$2; shift 2; }
case "\$1 \$2" in
  'block ls')  echo '{"blocks":[{"block_id":"block:0","owner":"client:other"},{"block_id":"$block","owner":"client:app"}]}' ;;
  'client ls') echo '{"clients":[{"client_id":"client:other","principal":{"transport":"unix","pid":7}},{"client_id":"client:app","principal":{"transport":"'"\${APP_TRANSPORT:-unix}"'","pid":'"\${APP_PID:-100}"'}}]}' ;;
  open\ *) [ -n "\${REX_OPEN_FAILS:-}" ] && { echo "Error: remote control is off" >&2; exit 1; }
           printf 'rex -C %s %s\n' "\$client" "\$*" >> "$calls" ;;
esac
STUB
# ps -o comm= -p PID: 100 is the app itself, 200 an sshd holding its socket
cat > "$tmp/bin/ps" <<'STUB'
#!/bin/sh
for a; do pid=$a; done
case $pid in 100) echo /Applications/Rex.app/Contents/MacOS/Rex ;; 200) echo 'sshd-session: me' ;; *) exit 1 ;; esac
STUB
cat > "$tmp/bin/open" <<STUB
#!/bin/sh
printf 'open %s\n' "\$*" >> "$calls"
STUB
chmod +x "$tmp/bin/"*

# z <env assignments...> -- <open args...>: what ran, then stderr
z() {
  local -a envs=()
  while [ "$1" != -- ]; do envs+=("$1"); shift; done; shift
  : > "$calls"
  local err
  err=$(env -u TMUX -u REX_BLOCK PATH="$tmp/bin:$PATH" ${envs[@]+"${envs[@]}"} \
    zsh -f -c 'source "$1"; shift; open "$@"' _ "$here/../.functions" "$@" 2>&1 >/dev/null)
  printf '%s%s' "$(cat "$calls")" "${err:+ | $err}"
}
remote=(REX_BLOCK=$block APP_PID=200)
f="$tmp/file.pdf"

assert_eq "$(z "${remote[@]}" -- "$f")" "rex -C client:app open $f" "remote app: a file goes to rex open, to the pane's app"
assert_eq "$(z "${remote[@]}" -- https://example.com "$f")" "rex -C client:app open https://example.com $f" "remote app: URLs and files together"
assert_eq "$(z REX_BLOCK=$block APP_TRANSPORT=tcp -- "$f")" "rex -C client:app open $f" "an app over the network is remote"

assert_eq "$(z REX_BLOCK=$block APP_PID=100 -- "$f")" "open $f" "the app's own Mac: the real open"
assert_eq "$(z -- "$f")" "open $f" "outside Rex: the real open"
assert_eq "$(z "${remote[@]}" TMUX=x -- "$f")" "open $f" "tmux inside Rex: the real open"
assert_eq "$(z REX_BLOCK=block:gone APP_PID=200 -- "$f")" "open $f" "unknown pane: the real open"
assert_eq "$(z REX_BLOCK=$block APP_PID=300 -- "$f")" "open $f" "unknown app process: the real open"

assert_eq "$(z "${remote[@]}" -- -a Preview "$f")" "open -a Preview $f" "flags: the real open"
assert_eq "$(z "${remote[@]}" -- "$tmp/nope.txt")" "open $tmp/nope.txt" "a missing file: the real open"
assert_eq "$(z "${remote[@]}" --)" "open " "no arguments: the real open"
r=$(z "${remote[@]}" -- "$tmp/dir")
assert_contains "$r" "open $tmp/dir | open: a directory can't be sent" "a directory: the real open, and a note"
assert_eq "$(z REX_BLOCK=$block APP_PID=100 -- "$tmp/dir")" "open $tmp/dir" "a directory on the app's Mac: no note"

assert_eq "$(z "${remote[@]}" REX_CLIENT=client:other -- "$f")" "rex -C client:app open $f" "REX_CLIENT doesn't redirect it"

r=$(z "${remote[@]}" REX_OPEN_FAILS=1 -- "$f")
assert_eq "$r" "open $f | open: opening on this machine instead: remote control is off" "rex open failing falls back, with the reason"

pass
