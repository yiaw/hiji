#!/bin/sh
# Hiji CI example: merge a reftable source repository.
#
# A source stored with git's reftable reference format is read
# through the local git, exactly like a files source, and the
# two may be mixed in one merge. The merged output keeps the
# local git default reference format unless --ref-format is
# given. Reftable needs git 2.45 or newer: with an older git,
# hiji refuses a reftable source with failure code
# ref_format_unsupported before writing anything, in merge,
# --dry-run, and --verify alike.
#
# This script proves the supported path end to end:
#
#   1. fixture   git init --ref-format=reftable, checked to be
#                really reftable (extensions.refstorage in the
#                config and a .git/reftable directory), plus
#                one plain files repository
#   2. dry-run   hiji <reftable> <files> <merged> --dry-run --json
#   3. gabung    hiji <reftable> <files> <merged> --json
#   4. verify    hiji --verify <merged> <reftable> <files> --json
#
# The JSON of every stage is checked with jq, including each
# source's own ref_format, and the merge commit must carry one
# parent per source and one Hiji-Source trailer per source.
#
# Usage:
#   examples/ci-reftable.sh
#
# Environment:
#   HIJI_BIN               hiji binary to run   (default: hiji)
#   HIJI_WORK_DIR          folder for everything this script
#                          writes (default: ./.hiji-ci-reftable)
#   HIJI_REFTABLE_REQUIRED set to 1 to fail instead of skipping
#                          when the local git cannot create a
#                          reftable repository (git older than
#                          2.45); use it on a CI runner whose git
#                          is known to support reftable, so the
#                          proof cannot silently skip there
#
# Prerequisites: git, jq, and hiji (or HIJI_BIN) on PATH. This
# is a POSIX shell script, tested on Linux and macOS shells; on
# Windows run it from Git Bash or WSL, not from cmd or
# PowerShell. Nothing is written outside HIJI_WORK_DIR.
set -u

HIJI_BIN="${HIJI_BIN:-hiji}"
WORK="${HIJI_WORK_DIR:-$PWD/.hiji-ci-reftable}"

fail_setup() {
  echo "ci reftable example failed at stage: setup ($1)" >&2
  exit 1
}

command -v git >/dev/null 2>&1 || fail_setup "git not found on PATH; install Git first"
git --version >/dev/null 2>&1 || fail_setup "git on PATH cannot be run; fix the Git installation first"
command -v jq >/dev/null 2>&1 || fail_setup "jq not found on PATH; install jq to check the JSON stages"
case "$HIJI_BIN" in
  */*) [ -x "$HIJI_BIN" ] || fail_setup "HIJI_BIN is not executable: $HIJI_BIN" ;;
  *) command -v "$HIJI_BIN" >/dev/null 2>&1 || fail_setup "hiji not found on PATH; install hiji or set HIJI_BIN" ;;
esac

mkdir -p "$WORK" || fail_setup "cannot create work folder: $WORK"
WORK="$(cd "$WORK" && pwd)" || fail_setup "cannot enter work folder: $WORK"

# Fixture: one real reftable source. The probe doubles as the
# support check: an older git does not know --ref-format at
# all, and hiji would refuse such a source with
# ref_format_unsupported, so there is nothing to prove here.
REPO_RT="$WORK/repo-reftable"
REPO_FILES="$WORK/repo-files"
OUTPUT="$WORK/merged"
if [ ! -d "$REPO_RT/.git" ]; then
  if ! git init -q -b main --ref-format=reftable "$REPO_RT" 2>/dev/null; then
    echo "ci reftable example skipped: local git cannot create a reftable repository (needs git 2.45 or newer); hiji refuses reftable sources there with ref_format_unsupported"
    if [ "${HIJI_REFTABLE_REQUIRED:-0}" = "1" ]; then
      fail_setup "HIJI_REFTABLE_REQUIRED=1 but local git has no reftable support"
    fi
    exit 0
  fi
  echo "example content from the reftable source" > "$REPO_RT/README.txt"
  git -C "$REPO_RT" add README.txt || fail_setup "git add failed for reftable source"
  git -C "$REPO_RT" -c user.name="Hiji CI Example" \
    -c user.email="ci-example@hiji.invalid" \
    commit -qm "first commit in the reftable source" \
    || fail_setup "git commit failed for reftable source"
  echo "second line from the reftable source" >> "$REPO_RT/README.txt"
  git -C "$REPO_RT" add README.txt || fail_setup "git add failed for reftable source"
  git -C "$REPO_RT" -c user.name="Hiji CI Example" \
    -c user.email="ci-example@hiji.invalid" \
    commit -qm "second commit in the reftable source" \
    || fail_setup "second git commit failed for reftable source"
fi
# No false pass: the fixture must really store its references
# as reftable, not merely claim to.
[ "$(git -C "$REPO_RT" config --get extensions.refstorage)" = "reftable" ] \
  || fail_setup "reftable fixture has no extensions.refstorage=reftable"
[ -d "$REPO_RT/.git/reftable" ] \
  || fail_setup "reftable fixture has no .git/reftable directory"

if [ ! -d "$REPO_FILES/.git" ]; then
  git init -q -b main "$REPO_FILES" || fail_setup "git init failed for files source"
  echo "example content from the files source" > "$REPO_FILES/README.txt"
  git -C "$REPO_FILES" add README.txt || fail_setup "git add failed for files source"
  git -C "$REPO_FILES" -c user.name="Hiji CI Example" \
    -c user.email="ci-example@hiji.invalid" \
    commit -qm "example commit in the files source" \
    || fail_setup "git commit failed for files source"
fi

# run_stage <stage-name> <json-file> <jq-filter> <command...>
run_stage() {
  stage="$1"; json_file="$2"; filter="$3"; shift 3
  echo "ci reftable example stage: $stage"
  if "$@" > "$json_file"; then
    status=0
  else
    status=$?
  fi
  if [ "$status" -ne 0 ]; then
    echo "ci reftable example failed at stage: $stage (exit $status)" >&2
    cat "$json_file" >&2
    exit "$status"
  fi
  if ! jq -e "$filter" "$json_file" >/dev/null; then
    echo "ci reftable example failed at stage: $stage (JSON check failed: $filter)" >&2
    cat "$json_file" >&2
    exit 1
  fi
  echo "ci reftable example stage ok: $stage ($json_file)"
}

run_stage dry-run "$WORK/dry-run.json" \
  '.ok == true and .dry_run == true and [.sources[].ref_format] == ["reftable", "files"] and .merge_parent_count == 2 and (.failures | length) == 0' \
  "$HIJI_BIN" "$REPO_RT" "$REPO_FILES" "$OUTPUT" --dry-run --json

run_stage gabung "$WORK/gabung.json" \
  '.ok == true and [.sources[].ref_format] == ["reftable", "files"] and (.merge_commit | length) >= 40 and (.failures | length) == 0' \
  "$HIJI_BIN" "$REPO_RT" "$REPO_FILES" "$OUTPUT" --json

# Both histories whole: two parents on the merge commit, one
# Hiji-Source trailer per source, and every source commit
# reachable (2 reftable + 1 files + 1 merge = 4).
parents="$(git -C "$OUTPUT" rev-list --parents -n 1 HEAD | wc -w)"
[ "$parents" -eq 3 ] || fail_setup "merge commit has $((parents - 1)) parents, expected 2"
[ "$(git -C "$OUTPUT" rev-list --count HEAD)" = "4" ] \
  || fail_setup "merged history does not hold all source commits"
trailers="$(git -C "$OUTPUT" log -1 --format=%B | grep -c '^Hiji-Source: ')"
[ "$trailers" -eq 2 ] || fail_setup "merge commit has $trailers Hiji-Source trailers, expected 2"
[ -f "$OUTPUT/repo-reftable/README.txt" ] || fail_setup "reftable source folder missing in merged tree"
[ -f "$OUTPUT/repo-files/README.txt" ] || fail_setup "files source folder missing in merged tree"

run_stage verify "$WORK/verify.json" \
  '.ok == true and [.sources[].ref_format] == ["reftable", "files"] and all(.sources[]; .status == "ok") and (.failures | length) == 0' \
  "$HIJI_BIN" --verify "$OUTPUT" "$REPO_RT" "$REPO_FILES" --json

echo "ci reftable example ok: merged repository at $OUTPUT"
