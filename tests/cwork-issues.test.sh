#!/usr/bin/env bash
# cwork-issues prints the open issues of every git checkout directly under
# the repos folder as one JSON array, newest first, marking the ones with a
# local <prefix>/<num>-… branch as in progress. Rex's ctrl+b i lists them. A
# stub gh answers per repo (by the directory it runs in); git is real.
set -u
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
. "$here/lib.sh"

command -v jq >/dev/null 2>&1 || { echo "skip: jq not installed"; exit 0; }

tmp=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cwork-issues.XXXXXX")" && pwd -P)
trap 'command rm -rf "$tmp"' EXIT
mkdir -p "$tmp/stubs" "$tmp/cy" "$tmp/empty" "$tmp/allbad"
cat > "$tmp/stubs/gh" <<'STUB'
#!/bin/sh
printf '%s|%s\n' "${PWD##*/}" "$*" >> "$GH_CALLS"
case ${PWD##*/} in
  api) cat <<'JSON'
[{"number":12,"title":"Crash on start","labels":[{"name":"bug"},{"name":"p1"}],"updatedAt":"2026-12-03T10:00:00Z"},
 {"number":13,"title":"Add \"export\"","labels":[],"updatedAt":"2026-12-04T09:00:00Z"}]
JSON
  ;;
  ops) echo '[{"number":5,"title":"Rotate keys","labels":[{"name":"task"}],"updatedAt":"2026-12-01T00:00:00Z"}]' ;;
  *) echo "no git remotes found" >&2; echo "second line" >&2; exit 1 ;;
esac
STUB
chmod +x "$tmp/stubs/gh"

git_q() { git -c init.defaultBranch=main -c user.name=t -c user.email=t@t "$@" >/dev/null 2>&1; }
for r in api ops web; do
  git_q init "$tmp/cy/$r" && git_q -C "$tmp/cy/$r" commit --allow-empty -m init
done
git_q -C "$tmp/cy/api" branch bug/12-crash
git_q -C "$tmp/cy/ops" branch task/50-other        # issue 5 is not started
mkdir -p "$tmp/cy/notes"                            # not a repo
git_q -C "$tmp/cy/api" worktree add "$tmp/cy/api-wt" bug/12-crash   # a worktree, not a checkout
git_q init "$tmp/allbad/web"

run() { # <repos dir> — stdout to $tmp/out, stderr to $tmp/err, prints rc
  : > "$tmp/gh.calls"
  env CWORK_REPOS_DIR="$1" GH_CALLS="$tmp/gh.calls" PATH="$tmp/stubs:$PATH" \
    "$here/../bin/cwork-issues" > "$tmp/out" 2> "$tmp/err"
  echo $?
}

rc=$(run "$tmp/cy")
assert_eq "$rc" "0" "lists issues when some repos work"
assert_eq "$(jq -r '.[] | "\(.repo)#\(.number) \(.in_progress)"' "$tmp/out")" \
  "$(printf 'api#13 false\napi#12 true\nops#5 false')" "newest first across repos; a bug/12-… branch marks #12 in progress, task/50-… doesn't mark #5"
assert_eq "$(jq -c '.[1]' "$tmp/out")" \
  "{\"repo\":\"api\",\"path\":\"$tmp/cy/api\",\"number\":12,\"title\":\"Crash on start\",\"labels\":[\"bug\",\"p1\"],\"updated\":\"2026-12-03T10:00:00Z\",\"in_progress\":true}" \
  "each issue carries repo, path, number, title, label names, updated, in_progress"
assert_eq "$(jq -r '.[0].title' "$tmp/out")" 'Add "export"' "titles survive JSON quoting"
assert_eq "$(cat "$tmp/err")" "cwork-issues: web: no git remotes found" "a failing repo is skipped with one line"
assert_eq "$(cut -d'|' -f1 "$tmp/gh.calls" | sort | tr '\n' ' ')" "api ops web " "gh runs once in each checkout, not in plain dirs or worktrees"
assert_contains "$(head -1 "$tmp/gh.calls")" "--state open" "only open issues are asked for"

# no CWORK_REPOS_DIR: the folder named in the private ~/.config/cwork/repos-dir
# (kept out of this public repo), else ~/Projects
mkdir -p "$tmp/home/.config/cwork" "$tmp/home/Projects"
printf '~/cy\n' > "$tmp/home/.config/cwork/repos-dir"
ln -s "$tmp/cy" "$tmp/home/cy"
r=$(env -u CWORK_REPOS_DIR HOME="$tmp/home" GH_CALLS="$tmp/gh.calls" PATH="$tmp/stubs:$PATH" \
      "$here/../bin/cwork-issues" 2>/dev/null | jq -r 'length')
assert_eq "$r" "3" "~/.config/cwork/repos-dir names the repos folder (~ expanded)"
command rm "$tmp/home/.config/cwork/repos-dir"
r=$(env -u CWORK_REPOS_DIR HOME="$tmp/home" PATH="$tmp/stubs:$PATH" "$here/../bin/cwork-issues" 2>&1)
assert_eq "$r" "cwork-issues: no git repos under $tmp/home/Projects" "without it, ~/Projects"

rc=$(run "$tmp/empty")
assert_eq "$rc" "1" "no repos: fails"
assert_eq "$(cat "$tmp/err")" "cwork-issues: no git repos under $tmp/empty" "no repos: says where it looked"
assert_empty "$(cat "$tmp/out")" "no repos: prints no JSON"

rc=$(run "$tmp/allbad")
assert_eq "$rc" "1" "every repo failing: fails"
assert_contains "$(cat "$tmp/err")" "cwork-issues: web: no git remotes found" "every repo failing: says why"

pass
