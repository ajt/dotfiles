#!/usr/bin/env bash
# tmux never runs inside Rex: both use ctrl+b, so tmux nested in a Rex pane
# loses its prefix to Rex. .functions wraps `tmux` to refuse, in a Rex pane,
# only the invocations that would start or attach a tmux client (the same
# ones tmux refuses when nested in itself); `tmux ls`, `tmux kill-server` and
# the like still work. (cwork and cpull, now bin/cwork, open a Rex tab in Rex:
# see tests/cwork.test.sh.)
#
# A stub `tmux` and `gh` on PATH record whether the real command would have
# run, so no tmux server or GitHub call is involved.
set -u
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
. "$here/lib.sh"

command -v zsh >/dev/null 2>&1 || { echo "skip: zsh not installed"; exit 0; }

functions="$here/../.functions"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/tmux-rex-guard.XXXXXX")
trap 'command rm -rf "$tmp"' EXIT

mkdir -p "$tmp/bin"
calls="$tmp/calls.log"
# Each stub logs its call (cwork hides gh's output); tmux also prints it.
cat > "$tmp/bin/tmux" <<STUB
#!/bin/sh
printf 'tmux %s\n' "\$*" >> "$calls"
printf 'REAL tmux %s\n' "\$*"
STUB
cat > "$tmp/bin/gh" <<STUB
#!/bin/sh
printf 'gh %s\n' "\$*" >> "$calls"
exit 1
STUB
chmod +x "$tmp/bin/tmux" "$tmp/bin/gh"

# Run zsh code with .functions loaded; print its output, then "rc=N".
# where: rex (a Rex pane, no tmux), plain (neither), rex+tmux (tmux inside Rex)
z() {
  local where=$1 code=$2 out rc
  local -a envs=(env -u TMUX -u REX_BLOCK PATH="$tmp/bin:$PATH")
  case $where in
    rex)      envs+=(REX_BLOCK=block:test) ;;
    rex+tmux) envs+=(REX_BLOCK=block:test TMUX=/tmp/tmux-test,1,0) ;;
  esac
  out=$(cd "$tmp/repo" 2>/dev/null || cd "$tmp"; "${envs[@]}" zsh -fc ". '$functions'; $code" 2>&1)
  rc=$?
  printf '%s\nrc=%s' "$out" "$rc"
}

blocked() { # <zsh code> — refused in a Rex pane, real tmux never runs
  local r; r=$(z rex "$1")
  assert_contains "$r" "rc=1" "blocked exit status: $1"
  assert_contains "$r" "inside Rex" "blocked message: $1"
  case $r in *"REAL tmux"*) fail "real tmux ran for: $1 -> [$r]" ;; esac
}

allowed() { # <where> <zsh code> — passed through to the real tmux
  local r; r=$(z "$1" "$2")
  assert_contains "$r" "REAL tmux" "passed through ($1): $2"
  assert_contains "$r" "rc=0" "pass-through exit status ($1): $2"
}

# --- starting or attaching a client: refused in Rex ---
blocked 'tmux'
blocked 'tmux attach'
blocked 'tmux a'
blocked 'tmux at -t work'
blocked 'tmux attach-session -d -t work'   # -d here detaches *other* clients
blocked 'tmux new'
blocked 'tmux new-session -s work'
blocked 'tmux new -sdev'                    # the d is the session name, not -d
blocked 'tmux new -s work zsh -d'           # -d after the command is zsh's
blocked 'tmux -u2'
blocked 'tmux -L sock'
blocked 'tmux -Lsock new'
blocked 'tmux -f ~/.tmux.conf new -s work'
blocked "tmux new -d -s work ';' attach"   # a later command in the list attaches
blocked 'tmux ls\; attach'                  # a trailing ; also ends a command
blocked 'tmux new -d -s work\; attach'
blocked 'tmux new-session -Ad -s work'      # -A attaches to an existing session, -d or not
blocked 'tmux new -A -d -s work'

# --- everything else still reaches tmux ---
allowed rex 'tmux ls'
allowed rex 'tmux kill-server'
allowed rex 'tmux has-session -t work'
allowed rex 'tmux new-window'
allowed rex 'tmux new -d -s work'
allowed rex 'tmux new -s work -d'
allowed rex 'tmux new -d -s work\\\;'       # an escaped trailing ; is literal (name "work;")
allowed rex 'tmux -L sock new -d'
allowed rex 'tmux -V'
allowed rex 'tmux -c true'
allowed rex 'command tmux attach'           # the documented way to force it

# --- the guard is only for Rex panes ---
allowed plain 'tmux attach'
allowed plain 'tmux'
allowed rex+tmux 'tmux attach'              # inside tmux, tmux's own nesting check applies

pass
