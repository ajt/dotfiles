#!/usr/bin/env bash
# bin/cwork is one zsh script run as cwork, cpull or cprompt (bin/cpull and
# bin/cprompt are symlinks to it). Stubs for gh, tmux, rex, make and claude log
# each call, one line per call, to $calls; real git works in throwaway repos.
set -u
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
. "$here/lib.sh"

command -v zsh >/dev/null 2>&1 || { echo "skip: zsh not installed"; exit 0; }

bin="$here/../bin"
tmp=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cwork-test.XXXXXX")" && pwd -P)   # git reports resolved paths
trap 'command rm -rf "$tmp"' EXIT
calls="$tmp/calls.log"
mkdir -p "$tmp/stubs" "$tmp/home"

stub() { # <name> [exit status]
  cat > "$tmp/stubs/$1" <<STUB
#!/bin/sh
printf '%s %s\n' "$1" "\$*" >> "$calls"
exit ${2:-0}
STUB
  chmod +x "$tmp/stubs/$1"
}
stub gh 1
stub tmux
# claude also logs where it ran; rex answers `ls --json` from $REX_SESSIONS and
# saves each other call's argv, NUL-separated, to $tmp/rex.args
cat > "$tmp/stubs/claude" <<STUB
#!/bin/sh
printf 'claude %s @%s\n' "\$*" "\$PWD" >> "$calls"
exit \${CLAUDE_RC:-0}
STUB
cat > "$tmp/stubs/rex" <<STUB
#!/bin/sh
printf 'rex %s\n' "\$*" >> "$calls"
if [ "\$1 \$2" = "ls --json" ]; then
  if [ -n "\${REX_SESSIONS:-}" ]; then printf '%s\n' "\$REX_SESSIONS"; else echo '{"sessions":[]}'; fi
  exit 0
fi
printf '%s\0' "\$@" > "$tmp/rex.args"
echo '{}'
STUB
chmod +x "$tmp/stubs/claude" "$tmp/stubs/rex"

# Run a cwork-family command with a clean environment: no tmux, no Rex, then
# any NAME=value given before the command.
run() { # [NAME=value...] <cmd> [args...] — prints output then "rc=N"
  local -a envs=()
  while [[ $1 == [A-Z_]*=* ]]; do envs+=("$1"); shift; done
  local cmd=$1 out rc; shift
  out=$(env -u TMUX -u TMUX_PANE -u REX_BLOCK -u REX_SESSIONS -u CWORK_LAUNCH -u CWORK_TEMPLATE -u CWORK_SUFFIX \
        HOME="$tmp/home" PATH="$tmp/stubs:$PATH" ${envs[@]+"${envs[@]}"} "$bin/$cmd" "$@" 2>&1)
  rc=$?
  printf '%s\nrc=%s' "$out" "$rc"
}

git init -q "$tmp/repo"
cd "$tmp/repo" || exit 1

# --- the three names reach the right function ---
r=$(run cwork -h)
assert_contains "$r" "rc=0" "cwork -h exits 0"
assert_contains "$r" "cwork" "cwork -h describes cwork"
r=$(run cpull -h)
assert_contains "$r" "usage: cpull" "cpull -h is cpull's usage"
r=$(run cprompt -h)
assert_contains "$r" "usage: cprompt" "cprompt -h is cprompt's usage"

# --- cprompt names: repo library shadows global, deduped, sorted ---
mkdir -p "$tmp/home/.cwork/prompts" "$tmp/repo/.cwork/prompts"
: > "$tmp/home/.cwork/prompts/a.md"; : > "$tmp/home/.cwork/prompts/b.md"
: > "$tmp/repo/.cwork/prompts/b.md"; : > "$tmp/repo/.cwork/prompts/c.md"
r=$(run cprompt names)
assert_eq "$r" "$(printf 'a\nb\nc\nrc=0')" "cprompt names lists each name once, sorted"

git init -q "$tmp/bare-repo"
r=$(cd "$tmp/bare-repo" && HOME="$tmp/nohome" "$bin/cprompt" names 2>&1; echo "rc=$?")
assert_eq "$r" "rc=0" "cprompt names with no prompts anywhere prints nothing and succeeds"

# --- cwork still works as before: it reaches gh for the issue ---
: > "$calls"
r=$(run cwork 123)
assert_contains "$(cat "$calls")" "gh issue view 123" "cwork 123 asks gh for the issue"
assert_contains "$r" "couldn't read issue #123" "gh failure is reported as before"

# --- worktrees: the repo's `make worktree-add` if it has one, else plain git ---
# origin has main, dev (one commit ahead) and two existing feature branches.
git_q() { git -c init.defaultBranch=main -c user.name=t -c user.email=t@t "$@" >/dev/null 2>&1; }
origin="$tmp/origin.git"
git_q init --bare "$origin"
git_q clone "$origin" "$tmp/seed"
( cd "$tmp/seed" && git_q commit --allow-empty -m base && git_q push origin HEAD:main \
  && git_q commit --allow-empty -m on-dev && git_q push origin HEAD:dev \
  && git_q push origin HEAD:feature/7-old HEAD:feature/8-other )
git -C "$origin" symbolic-ref HEAD refs/heads/main
mkdir -p "$tmp/repos"
git_q clone "$origin" "$tmp/repos/app"
rev() { git -C "$1" rev-parse "$2" 2>/dev/null; }
launched() { grep -E '^(tmux (new-window|new-session|attach)|rex )' "$calls"; }

cd "$tmp/repos/app" || exit 1
: > "$calls"
r=$(run cwork -y -B feature/1-x)
assert_contains "$r" "rc=0" "cwork creates a worktree with git when there is no make target"
wt="$tmp/repos/app-worktrees/1-x"
assert_eq "$(rev "$wt" HEAD)" "$(rev "$origin" dev)" "the worktree is at <repo>-worktrees/<tail>, branched from origin/dev"
assert_contains "$(launched)" "tmux" "then claude is launched"
assert_empty "$(git -C "$wt" rev-parse --abbrev-ref '@{upstream}' 2>/dev/null)" \
  "the new branch doesn't track its base (a plain git push would otherwise fail)"

: > "$calls"
r=$(run cwork -y -B feature/1-x)
case $r in *"rc=0") fail "starting the same branch again should fail: [$r]" ;; esac
assert_contains "$r" "already exists" "with git's reason"
assert_empty "$(launched)" "and nothing is launched"

r=$(run cwork -y -b main -B feature/3-z)
assert_eq "$(rev "$tmp/repos/app-worktrees/3-z" HEAD)" "$(rev "$origin" main)" "-b main branches from origin/main"

r=$(run cwork -y -P -B feature/7-old)
wt="$tmp/repos/app-worktrees/7-old"
assert_contains "$r" "rc=0" "cwork -P checks out an existing remote branch"
assert_eq "$(git -C "$wt" rev-parse --abbrev-ref '@{upstream}' 2>/dev/null)" "origin/feature/7-old" "tracking origin"

r=$(run cpull -y feature/8-other)
assert_contains "$r" "rc=0" "cpull checks out an existing remote branch"
assert_eq "$(rev "$tmp/repos/app-worktrees/8-other" HEAD)" "$(rev "$origin" feature/8-other)" "cpull's worktree is at the branch"

# an origin without dev: branch from origin's default branch
git_q -C "$origin" branch -D dev
git_q clone "$origin" "$tmp/repos/nodev"
cd "$tmp/repos/nodev" || exit 1
r=$(run cwork -y -B feature/2-y)
assert_eq "$(rev "$tmp/repos/nodev-worktrees/2-y" HEAD)" "$(rev "$origin" main)" "no dev: branches from origin's default branch"

# a repo whose Makefile has worktree-add: make is used, git is not
cat > Makefile <<'MK'
worktree-add:
	echo "make worktree-add BRANCH=$(BRANCH) BASE=$(BASE)" >> "$(CALLS)"
	git worktree add -q -b $(BRANCH) ../mk-wt origin/main
MK
: > "$calls"
r=$(CALLS="$calls" run cwork -y -B feature/4-mk)
assert_contains "$(cat "$calls")" "make worktree-add BRANCH=feature/4-mk" "the repo's make target is used"
[ -e "$tmp/repos/nodev-worktrees/4-mk" ] && fail "git fallback ran although make has the target"
assert_contains "$r" "worktree  $tmp/repos/mk-wt" "cwork finds the worktree make created"

# --- launchers: a Rex tab (CWORK_LAUNCH=rex, or run in a Rex pane), tmux, here ---
rex_args() { # the last rex call's argv, one word per line (words keep their newlines)
  local a
  while IFS= read -r -d '' a; do printf '[%s]\n' "$a"; done < "$tmp/rex.args"
}
tab_cmd='[sh]
[-c]
[claude "$@"; exec "${SHELL:-/bin/zsh}" -l]
[sh]'

cd "$tmp/repos/app" || exit 1
: > "$calls"; command rm -f "$tmp/rex.args"
r=$(run CWORK_LAUNCH=rex cwork -y -B feature/5-new)
wt="$tmp/repos/app-worktrees/5-new"
assert_contains "$r" "rc=0" "CWORK_LAUNCH=rex launches"
assert_eq "$(rex_args)" "$(printf '[new]\n[app]\n[-c]\n[%s]\n[--window]\n[5-new]\n[--json]\n[--]\n%s' "$wt" "$tab_cmd")" \
  "no 'app' Rex session yet: rex new app, with a tab for the branch running claude then a shell"
assert_contains "$r" "opened Rex tab 5-new (session app)" "cwork says where the tab is"
case $(cat "$calls") in *"tmux new"*|*"tmux attach"*) fail "the Rex launch touched tmux" ;; esac

sessions='{"sessions":[{"session_id":"s-web","label":"web"},{"session_id":"s-app","label":"app"}]}'
prompt="it's \"\$HOME\" \\ \`x\`
second line"
r=$(run REX_BLOCK=block:test REX_SESSIONS="$sessions" cwork -y -B feature/6-more "$prompt")
wt="$tmp/repos/app-worktrees/6-more"
assert_contains "$r" "rc=0" "a Rex pane launches in Rex without CWORK_LAUNCH"
assert_eq "$(rex_args)" "$(printf '[window]\n[new]\n[6-more]\n[-s]\n[s-app]\n[-c]\n[%s]\n[--focus=false]\n[--json]\n[--]\n%s\n[%s]' "$wt" "$tab_cmd" "$prompt")" \
  "an 'app' session exists: a new tab there, focus left alone, the prompt one unchanged word"

: > "$calls"; command rm -f "$tmp/rex.args"
r=$(run REX_BLOCK=block:test TMUX=/tmp/tmux-test,1,0 cwork -y -B feature/9-tmux)
assert_contains "$(cat "$calls")" "tmux new-window" "inside tmux (even in Rex): a tmux window"
[ -e "$tmp/rex.args" ] && fail "inside tmux, rex was asked to open a tab"

: > "$calls"
r=$(run REX_BLOCK=block:test cwork -y -f -B feature/10-here "do it")
assert_contains "$(cat "$calls")" "claude do it @$tmp/repos/app-worktrees/10-here" "-f runs claude here, in the worktree"

r=$(run CWORK_LAUNCH=nope cwork -y -B feature/11-x)
assert_contains "$r" "CWORK_LAUNCH" "an unknown CWORK_LAUNCH is refused"
[ -e "$tmp/repos/app-worktrees/11-x" ] && fail "a worktree was made despite a bad CWORK_LAUNCH"

( cd "$tmp/seed" && git_q push origin HEAD:feature/12-pull )
: > "$calls"
r=$(run CWORK_LAUNCH=rex REX_SESSIONS="$sessions" cpull -y feature/12-pull)
assert_contains "$(cat "$calls")" "rex window new 12-pull -s s-app" "cpull launches in Rex too"

# --- CWORK_LAUNCH=rex-tab (what Rex's ctrl+b i uses): cwork reruns itself with
# -f in a new tab of the repo's session, so the worktree is made in view and a
# slow `make worktree-add` isn't cut off by Rex's 30-second action limit ---
self_cwork="$(cd "$bin" && pwd)/cwork"
tab_script='[sh]
[-c]
[CWORK_IN_TAB=1 "$@" || exec "${SHELL:-/bin/zsh}" -l]
[sh]'
cd "$tmp/repos/app" || exit 1
: > "$calls"; command rm -f "$tmp/rex.args"
r=$(run CWORK_LAUNCH=rex-tab REX_SESSIONS="$sessions" cwork -y -t impl 12 "and docs")
assert_contains "$r" "rc=0" "rex-tab returns once the tab is open"
assert_eq "$(rex_args)" "$(printf '[window]\n[new]\n[#12]\n[-s]\n[s-app]\n[-c]\n[%s]\n[--focus=false]\n[--json]\n[--]\n%s\n[%s]\n[-f]\n[-y]\n[-t]\n[impl]\n[12]\n[and docs]' \
  "$tmp/repos/app" "$tab_script" "$self_cwork")" \
  "a tab #12 in the repo's session runs this cwork again with -f and the same arguments"
case $(cat "$calls") in *"gh "*) fail "rex-tab fetched the issue before handing over to the tab" ;; esac

: > "$calls"
r=$(run CWORK_LAUNCH=rex-tab REX_SESSIONS="$sessions" cpull -y feature/12-pull)
assert_contains "$(cat "$calls")" "rex window new 12-pull -s s-app" "cpull hands over to a tab too, named after the branch"

# inside that tab: rename it after the branch, run claude, then stay in a shell there
cat > "$tmp/stubs/fakeshell" <<STUB
#!/bin/sh
printf 'shell %s @%s\n' "\$*" "\$PWD" >> "$calls"
STUB
chmod +x "$tmp/stubs/fakeshell"
: > "$calls"
r=$(run CWORK_IN_TAB=1 REX_BLOCK=block:test SHELL="$tmp/stubs/fakeshell" cwork -f -y -B feature/13-tab)
wt="$tmp/repos/app-worktrees/13-tab"
assert_contains "$(cat "$calls")" "rex window rename 13-tab" "the tab takes the branch's name"
assert_contains "$(cat "$calls")" "claude  @$wt" "claude runs in the worktree"
assert_contains "$(cat "$calls")" "shell -l @$wt" "then a login shell, in the worktree"

: > "$calls"
r=$(run REX_BLOCK=block:test SHELL="$tmp/stubs/fakeshell" cwork -f -y -B feature/14-plain)
case $(cat "$calls") in *"rename"*|*"shell -l"*) fail "plain -f renamed the tab or started a shell: $(cat "$calls")" ;; esac

# -f returns claude's own exit status, as the shell function did
r=$(run cwork -y -f -B feature/16-rc)
assert_contains "$r" "rc=0" "-f: a session that ends normally exits 0"
r=$(run CLAUDE_RC=7 cwork -y -f -B feature/17-rc)
assert_contains "$r" "rc=7" "-f: claude's failure status comes back"

# no origin/dev and no local origin/HEAD (a remote added to an existing repo):
# ask origin for its default branch rather than branching from what's checked out
git_q clone "$origin" "$tmp/repos/nohead"
cd "$tmp/repos/nohead" || exit 1
git_q remote set-head origin -d
git_q config remote.origin.followRemoteHEAD never   # git >= 2.48 would recreate it on fetch
git_q -c user.name=t -c user.email=t@t checkout -b wip
git_q -c user.name=t -c user.email=t@t commit --allow-empty -m "unrelated work"
r=$(run cwork -y -B feature/15-nohead)
assert_contains "$r" "rc=0" "no origin/HEAD: still makes the worktree"
assert_eq "$(rev "$tmp/repos/nohead-worktrees/15-nohead" HEAD)" "$(rev "$origin" main)" \
  "no origin/HEAD: branches from origin's default branch, not the checked-out one"

pass
