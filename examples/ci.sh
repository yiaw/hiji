#!/bin/sh
# Official Hiji CI example: merge three repositories and prove the
# result, in three checked stages:
#
#   1. dry-run   hiji --output <merged> <a> <b> <c> --dry-run --json
#   2. gabung    hiji --output <merged> <a> <b> <c> --json
#                with an explicit --signoff, so the merge
#                commit ends with a Signed-off-by trailer
#                (also writes merged.Tar.Gz, a gzip tar
#                archive of the merged tree, next to the
#                output folder; the archive ending may be
#                .tar, .tar.gz, .tgz, .zip,
#                .tar.xz, .tar.zst, .tar.bz2, or
#                .tar.lz4, in
#                any capitalisation, because
#                archive endings are case-insensitive and
#                .ZIP, .Tar.Gz, and .TGZ are equivalent to
#                their lower-case forms; --stat
#                summarizes the
#                merged tree against the empty tree)
#   3. verify    hiji --verify --stat <merged> <a> <b> <c> --json
#                (proof plus merged-tree summary, basis
#                empty_tree, in one run)
#
# Three sources, not two: three is the smallest example that proves
# histories accumulate and the merge commit gets one parent per
# source, in input order.
#
# Usage:
#   examples/ci.sh                  # creates three example repos
#   examples/ci.sh repo-a repo-b repo-c
#
# Environment:
#   HIJI_BIN         hiji binary to run      (default: hiji)
#   HIJI_WORK_DIR    folder for everything this script writes
#                    (default: ./.hiji-ci-example)
#   HIJI_OUTPUT_DIR  merged repository folder; must stay inside
#                    HIJI_WORK_DIR           (default: $HIJI_WORK_DIR/merged)
#
# Prerequisites: git, jq, and hiji (or HIJI_BIN) on PATH. This is a
# POSIX shell script, tested on Linux and macOS shells; on Windows
# run it from Git Bash or WSL, not from cmd or PowerShell.
#
# The script stops at the first failing stage, exits non-zero, and
# names the stage (dry-run, gabung, or verify) on stderr together
# with that stage's JSON, including its failures list verbatim.
# That includes a failed --stat count: the summary is requested
# explicitly, so hiji exits 1 with stat_failed_after_merge (merge
# stage) or stat_failed (verify stage) and ok:false, even though
# the merged result itself is kept; this script treats it as the
# stage failure it is instead of passing without the numbers.
# Nothing is written outside HIJI_WORK_DIR.
set -u

HIJI_BIN="${HIJI_BIN:-hiji}"
WORK="${HIJI_WORK_DIR:-$PWD/.hiji-ci-example}"

fail_setup() {
  echo "ci example failed at stage: setup ($1)" >&2
  exit 1
}

# Preflight before writing anything: git must really run, jq must
# exist to check the JSON, and the hiji binary must be executable.
command -v git >/dev/null 2>&1 || fail_setup "git not found on PATH; install Git first"
git --version >/dev/null 2>&1 || fail_setup "git on PATH cannot be run; fix the Git installation first"
command -v jq >/dev/null 2>&1 || fail_setup "jq not found on PATH; install jq to check the JSON stages"
case "$HIJI_BIN" in
  */*) [ -x "$HIJI_BIN" ] || fail_setup "HIJI_BIN is not executable: $HIJI_BIN" ;;
  *) command -v "$HIJI_BIN" >/dev/null 2>&1 || fail_setup "hiji not found on PATH; install hiji or set HIJI_BIN" ;;
esac

if [ "$#" -ne 0 ] && [ "$#" -ne 3 ]; then
  fail_setup "expected zero arguments (example repos) or exactly three repository paths, got $#"
fi

mkdir -p "$WORK" || fail_setup "cannot create work folder: $WORK"
WORK="$(cd "$WORK" && pwd)" || fail_setup "cannot enter work folder: $WORK"

OUTPUT="${HIJI_OUTPUT_DIR:-$WORK/merged}"
case "$OUTPUT" in
  /*) ;;
  *) OUTPUT="$WORK/$OUTPUT" ;;
esac
case "$OUTPUT" in
  */../*|*/..) fail_setup "HIJI_OUTPUT_DIR must not contain .. components: $OUTPUT" ;;
esac
case "$OUTPUT" in
  "$WORK"/*) ;;
  *) fail_setup "HIJI_OUTPUT_DIR must stay inside HIJI_WORK_DIR ($WORK): $OUTPUT" ;;
esac

if [ "$#" -eq 3 ]; then
  REPO_A="$1"; REPO_B="$2"; REPO_C="$3"
else
  # Self-contained example: three small local repositories, created
  # inside the work folder. No network is used.
  for name in repo-a repo-b repo-c; do
    if [ ! -d "$WORK/$name/.git" ]; then
      mkdir -p "$WORK/$name" || fail_setup "cannot create example repo folder: $WORK/$name"
      git init -q -b main "$WORK/$name" || fail_setup "git init failed for example repo: $name"
      echo "example content from $name" > "$WORK/$name/README.txt"
      git -C "$WORK/$name" add README.txt || fail_setup "git add failed for example repo: $name"
      git -C "$WORK/$name" -c user.name="Hiji CI Example" \
        -c user.email="ci-example@hiji.invalid" \
        commit -qm "example commit in $name" \
        || fail_setup "git commit failed for example repo: $name"
    fi
  done
  REPO_A="$WORK/repo-a"; REPO_B="$WORK/repo-b"; REPO_C="$WORK/repo-c"
fi

# run_stage <stage-name> <json-file> <jq-filter> <command...>
# Runs one stage, checks its JSON with jq, and stops the whole
# script at the first failure, naming the stage.
run_stage() {
  stage="$1"; json_file="$2"; filter="$3"; shift 3
  echo "ci example stage: $stage"
  if "$@" > "$json_file"; then
    status=0
  else
    status=$?
  fi
  if [ "$status" -ne 0 ]; then
    echo "ci example failed at stage: $stage (exit $status)" >&2
    cat "$json_file" >&2
    exit "$status"
  fi
  if ! jq -e "$filter" "$json_file" >/dev/null; then
    echo "ci example failed at stage: $stage (JSON check failed: $filter)" >&2
    cat "$json_file" >&2
    exit 1
  fi
  echo "ci example stage ok: $stage ($json_file)"
}

run_stage dry-run "$WORK/dry-run.json" \
  '.ok == true and .dry_run == true and (.sources | length) == 3 and .merge_parent_count == 3 and .signoff == null and .stat == null and (.failures | length) == 0' \
  "$HIJI_BIN" --output "$OUTPUT" "$REPO_A" "$REPO_B" "$REPO_C" --dry-run --json

run_stage gabung "$WORK/gabung.json" \
  '.ok == true and (.sources | length) == 3 and (.merge_commit | length) >= 40 and .signoff == "Signed-off-by: Hiji CI Example <ci-example@hiji.invalid>" and (.archive | endswith("merged.Tar.Gz")) and .stat.basis == "empty_tree" and .stat.total.files == ([.stat.per_source[].files] | add) and .stat.total.deletions == 0 and (.stat.per_source | length) == 3 and (.failures | length) == 0' \
  "$HIJI_BIN" --output "$OUTPUT" "$REPO_A" "$REPO_B" "$REPO_C" \
  --signoff "Hiji CI Example <ci-example@hiji.invalid>" \
  --archive "$WORK/merged.Tar.Gz" --stat --json
[ -f "$WORK/merged.Tar.Gz" ] || fail_setup "merged.Tar.Gz archive was not written"

run_stage verify "$WORK/verify.json" \
  '.ok == true and (.sources | length) == 3 and all(.sources[]; .status == "ok") and .stat.basis == "empty_tree" and .stat.tree_source == "verified_merge" and .stat.tree_commit == .merge_commit and .stat.total.files == ([.stat.per_source[].files] | add) and .stat.total.deletions == 0 and (.stat.per_source | length) == 3 and (.failures | length) == 0' \
  "$HIJI_BIN" --verify --stat "$OUTPUT" "$REPO_A" "$REPO_B" "$REPO_C" --json

echo "ci example ok: merged repository at $OUTPUT, archive at $WORK/merged.Tar.Gz"
