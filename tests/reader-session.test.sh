#!/usr/bin/env bash
# reader-session <claude|codex> <id> finds the session's transcript and runs
# reader-last | reader-render on it, as tmux's prefix-R does with the window's
# @agent_transcript. Rex's prefix-R passes it the id Rex records for resuming
# the pane's agent. The script runs beside stub reader-last/reader-render (it
# calls its siblings), under a throwaway HOME, so no browser opens.
set -u
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
. "$here/lib.sh"

tmp=$(mktemp -d "${TMPDIR:-/tmp}/reader-session.XXXXXX")
trap 'command rm -rf "$tmp"' EXIT

mkdir -p "$tmp/bin" "$tmp/home"
cp "$here/../bin/reader-session" "$tmp/bin/"
cat > "$tmp/bin/reader-last" <<'STUB'
#!/bin/sh
[ -n "${FAIL_LAST:-}" ] && { echo "reader-last: no assistant reply in $1" >&2; echo "second line" >&2; exit 1; }
printf '# reply from %s\n' "$1"
STUB
cat > "$tmp/bin/reader-render" <<STUB
#!/bin/sh
printf '%s\n' "\$*" > "$tmp/render.args"
cat > "$tmp/render.stdin"
STUB
cat > "$tmp/bin/clip-reader" <<STUB
#!/bin/sh
printf '%s\n' "\$*" > "$tmp/clip.args"
[ -n "\${FAIL_CLIP:-}" ] && { echo "pandoc not found" >&2; exit 1; }
exit 0
STUB
chmod +x "$tmp/bin/"*

id=3f2a9c1e-7b4d-4e8a-9c2f-1a2b3c4d5e6f
run() { # <args...> — print output then "rc=N"
  local out rc
  out=$(env -u CLAUDE_CONFIG_DIR -u CODEX_HOME HOME="$tmp/home" "$tmp/bin/reader-session" "$@" 2>&1)
  rc=$?
  printf '%s\nrc=%s' "$out" "$rc"
}
reset() { command rm -f "$tmp/render.args" "$tmp/render.stdin"; }

# --- Claude Code: ~/.claude/projects/<slug>/<id>.jsonl ---
claude_t="$tmp/home/.claude/projects/-Users-me-proj/$id.jsonl"
mkdir -p "$(dirname "$claude_t")"; : > "$claude_t"
reset
r=$(run claude "$id")
assert_contains "$r" "rc=0" "claude session renders"
assert_eq "$(cat "$tmp/render.args")" "-t Agent reply -T $claude_t" "reader-render gets the transcript"
assert_eq "$(cat "$tmp/render.stdin")" "# reply from $claude_t" "reader-render gets reader-last's Markdown"

# --- Codex: ~/.codex/sessions/YYYY/MM/DD/rollout-<ts>-<id>.jsonl ---
codex_id=019a2b3c-4d5e-7f60-8a9b-0c1d2e3f4a5b
codex_t="$tmp/home/.codex/sessions/2026/12/04/rollout-2026-12-04T10-15-00-$codex_id.jsonl"
mkdir -p "$(dirname "$codex_t")"; : > "$codex_t"
reset
r=$(run codex "$codex_id")
assert_contains "$r" "rc=0" "codex session renders"
assert_eq "$(cat "$tmp/render.args")" "-t Agent reply -T $codex_t" "codex transcript found by id"

# --- CLAUDE_CONFIG_DIR / CODEX_HOME, which the Rex action forwards from the
# pane's resume record; HOME has no transcripts, so only these roots work ---
mkdir -p "$tmp/nohome"
alt_claude="$tmp/alt-claude/projects/-x/$id.jsonl"
alt_codex="$tmp/alt-codex/sessions/2026/12/04/rollout-2026-12-04T11-00-00-$codex_id.jsonl"
mkdir -p "$(dirname "$alt_claude")" "$(dirname "$alt_codex")"; : > "$alt_claude"; : > "$alt_codex"
reset
r=$(env HOME="$tmp/nohome" CLAUDE_CONFIG_DIR="$tmp/alt-claude" "$tmp/bin/reader-session" claude "$id" 2>&1; echo "rc=$?")
assert_contains "$r" "rc=0" "CLAUDE_CONFIG_DIR is honoured"
assert_eq "$(cat "$tmp/render.args")" "-t Agent reply -T $alt_claude" "transcript found under CLAUDE_CONFIG_DIR"
reset
r=$(env HOME="$tmp/nohome" CODEX_HOME="$tmp/alt-codex" "$tmp/bin/reader-session" codex "$codex_id" 2>&1; echo "rc=$?")
assert_contains "$r" "rc=0" "CODEX_HOME is honoured"
assert_eq "$(cat "$tmp/render.args")" "-t Agent reply -T $alt_codex" "transcript found under CODEX_HOME"

# --- failures: one line on stderr, prefixed like tmux's "reader: ..." ---
reset
r=$(run claude 00000000-0000-0000-0000-000000000000)
assert_contains "$r" "rc=1" "missing transcript fails"
assert_contains "$r" "reader: no transcript" "missing transcript is explained"
[ -e "$tmp/render.args" ] && fail "rendered without a transcript"

r=$(run gemini "$id")
assert_contains "$r" "rc=1" "unsupported agent fails"
assert_contains "$r" "Claude Code and Codex only" "unsupported agent is explained"

r=$(run claude '*')
assert_contains "$r" "rc=1" "a glob is not an id"
r=$(run claude "../$id")
assert_contains "$r" "rc=1" "a path is not an id"

reset
r=$(FAIL_LAST=1 run claude "$id")
assert_contains "$r" "rc=1" "reader-last failure fails"
assert_contains "$r" "reader: reader-last: no assistant reply" "reader-last's first error line is shown"
case $r in *"second line"*) fail "only the first error line should be shown: [$r]" ;; esac
[ -e "$tmp/render.args" ] && fail "rendered after reader-last failed"

# --- -c: the clipboard (Rex's prefix C-r), the session's transcript first ---
reset; command rm -f "$tmp/clip.args"
r=$(run -c claude "$id")
assert_contains "$r" "rc=0" "-c with a session succeeds"
assert_contains "$(cat "$tmp/clip.args")" " -T $claude_t" "clip-reader gets the session's transcript"
assert_contains "$(cat "$tmp/clip.args")" "-f " "clip-reader gets the clipboard snapshot"
[ -e "$tmp/render.args" ] && fail "-c rendered the last reply"

# no agent in the pane, an agent with no reader, a session with no transcript:
# still the clipboard, without a transcript
for args in "" "gemini $id" "claude 00000000-0000-0000-0000-000000000000"; do
  command rm -f "$tmp/clip.args"
  r=$(run -c $args)
  assert_contains "$r" "rc=0" "-c [$args] succeeds"
  case $(cat "$tmp/clip.args") in *-T*) fail "-c [$args] passed a transcript" ;; esac
done

r=$(FAIL_CLIP=1 run -c claude "$id")
assert_contains "$r" "rc=1" "clip-reader failure fails"
assert_contains "$r" "reader: pandoc not found" "clip-reader's error is shown"
r=$(FAIL_CLIP=1 run -c)
# a host that can't be read: the page still opens, and the reason is reported
mkdir -p "$tmp/home/.local/bin"
printf '#!/bin/sh\necho "Error: connection refused" >&2\nexit 1\n' > "$tmp/home/.local/bin/rex"
chmod +x "$tmp/home/.local/bin/rex"
command rm -f "$tmp/clip.args"
r=$(run -c -s farbox claude "$id")
assert_contains "$r" "rc=1" "-c reports a host it can't read"
assert_contains "$r" "can't read the session on farbox: connection refused" "with the reason"
[ -e "$tmp/clip.args" ] || fail "-c did not open the clipboard after a failed fetch"
assert_contains "$r" "rc=1" "clip-reader failure fails with no session"

pass
