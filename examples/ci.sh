#!/bin/sh
# Official Hiji CI example: merge three repositories and prove the
# result, in three checked stages plus fourth .tar.br,
# fifth .tar.lzma, sixth .tar.7z, seventh .tar.zpaq,
# eighth .tar.rz, ninth .tar.lzo, tenth .tar.lz,
# eleventh .tar.lrz archive stages, and a twelfth
# archive-sha256 companion stage; the .tar.br through
# .tar.lzo stages run when this machine can write those
# formats, and the .tar.lz and .tar.lrz stages use a
# labelled controlled stub when no real lzip or lrzip is
# available (see stages 10 and 11 below):
#
#   1. dry-run   hiji --output <merged> <a> <b> <c> --dry-run --json
#   2. gabung    hiji --output <merged> <a> <b> <c> --json
#                with an explicit --signoff, so the merge
#                commit ends with a Signed-off-by trailer
#                (also writes merged.Tar.Gz, a gzip tar
#                archive of the merged tree, next to the
#                output folder; the archive ending may be
#                .tar, .tar.gz, .tgz, .zip,
#                .tar.xz, .tar.zst, .tar.bz2,
#                .tar.lz4, .tar.br,
#                .tar.lzma, .tar.7z,
#                .tar.zpaq, .tar.rz,
#                .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz, in
#                any capitalisation, because
#                archive endings are case-insensitive and
#                .ZIP, .Tar.Gz, .TGZ, .TXZ, .TBZ2, .TZST, .TLZ, and .TBZ are equivalent to
#                their lower-case forms; --stat
#                summarizes the
#                merged tree against the empty tree)
#   3. verify    hiji --verify --stat <merged> <a> <b> <c> --json
#                (proof plus merged-tree summary, basis
#                empty_tree, in one run)
#   4. archive-br  a second merge writing merged.tar.br, checked
#                in the JSON and, when brotli is on PATH, by
#                listing the decompressed tar entries. This
#                stage runs only when the local git provides a
#                tar.br archive format or the brotli command is
#                on PATH (hiji pipes the tar through brotli at
#                the pinned quality 6 then); without either it
#                is skipped with a note instead of failing, and
#                hiji itself would fail that merge with
#                archive_format_unsupported before creating the
#                archive file, never writing another format
#                under a .tar.br name.
#   5. archive-lzma  a third merge writing merged.tar.lzma
#                (the legacy LZMA-Alone format), checked in
#                the JSON and, when xz is on PATH, by listing
#                the decompressed tar entries. This stage
#                runs only when the local git provides a
#                tar.lzma archive format or the xz command is
#                on PATH (hiji pipes the tar through xz at
#                the pinned --format=lzma -6 --compress
#                --stdout --threads=1 then, with XZ_DEFAULTS
#                and XZ_OPT cleared); without either it is
#                skipped with a note instead of failing, and
#                hiji itself would fail that merge with
#                archive_format_unsupported before creating
#                the archive file, never writing another
#                format under a .tar.lzma name.
#   6. archive-7z  a fourth merge writing merged.tar.7z,
#                checked in the JSON and, when a 7zz, 7z, or
#                7za tool is on PATH, by testing the archive
#                and listing the tar entries inside it. This
#                stage runs only when the local git provides
#                a tar.7z archive format or the first of
#                7zz, 7z, or 7za is on PATH (hiji pipes the
#                tar through that tool without a shell at
#                the pinned arguments a -t7z -sihiji.tar -so
#                -mx=6 -mmt=1 -mtm=off -y -bso0 -bsp0 then);
#                without either it is skipped with a note
#                instead of failing, and hiji itself would
#                fail that merge with
#                archive_format_unsupported before creating
#                the archive file, never writing another
#                format under a .tar.7z name. The recipient
#                also needs a 7z-compatible extractor.
#   7. archive-zpaq  a fifth merge writing
#                merged.tar.zpaq, checked in the JSON.
#                This stage runs only when the local git
#                provides a tar.zpaq archive format or
#                zpaq is on PATH (hiji pipes the tar
#                through zpaq without a shell at the
#                pinned arguments add - - -method 3
#                -threads 1 then, tar on stdin and the
#                archive on stdout); without either it
#                is skipped with a note instead of
#                failing, and hiji itself would fail
#                that merge with
#                archive_format_unsupported before
#                creating the archive file, never
#                writing another format under a
#                .tar.zpaq name. The recipient also
#                needs a ZPAQ-compatible extractor.
#   8. archive-rz  a sixth merge writing
#                merged.tar.rz, checked in the JSON.
#                This stage runs only when the local git
#                provides a tar.rz archive format or
#                rzip is on PATH (hiji pipes the tar
#                through rzip without a shell at the
#                pinned arguments -6 - then, tar on
#                stdin and the archive on stdout, with
#                RZIP cleared); without either it is
#                skipped with a note instead of
#                failing, and hiji itself would fail
#                that merge with
#                archive_format_unsupported before
#                creating the archive file, never
#                writing another format under a
#                .tar.rz name. The recipient also needs
#                rzip tooling.
#   9. archive-lzo  a seventh merge writing
#                merged.tar.lzo, checked in the JSON.
#                This stage runs only when the local git
#                provides a tar.lzo archive format or
#                lzop is on PATH (hiji pipes the tar
#                through lzop without a shell at the
#                pinned arguments -6 -c - then, tar on
#                stdin and the archive on stdout, with
#                LZOP and LZOP_OPT cleared); without
#                either it is skipped with a note
#                instead of failing, and hiji itself
#                would fail that merge with
#                archive_format_unsupported before
#                creating the archive file, never
#                writing another format under a
#                .tar.lzo name. The recipient also
#                needs lzop tooling.
#  10. archive-lz   an eighth merge writing
#                merged.tar.lz, checked in the JSON.
#                With a real tar.lz format from the
#                local git or lzip on PATH this stage
#                writes a real lzip archive (hiji
#                pipes the tar through lzip without a
#                shell at the pinned arguments -c -q -6
#                then, tar on stdin and the archive on
#                stdout, with LZIP cleared). Without
#                either, instead of skipping, this
#                stage creates a clearly labelled
#                controlled stub lzip inside the work
#                folder and runs against it: the stub
#                only passes the tar through, so the
#                stub archive is NOT lzip-compressed,
#                proves only the stage plumbing, and
#                is removed after the check. hiji
#                itself, without the stub, would fail
#                that merge with
#                archive_format_unsupported before
#                creating the archive file, never
#                writing another format under a
#                .tar.lz name. The recipient also
#                needs lzip tooling; no built-in tar
#                opener, size, or speed is promised.
#  11. archive-lrz  a ninth merge writing
#                merged.tar.lrz, checked in the JSON.
#                With a real tar.lrz format from the
#                local git or lrzip on PATH this stage
#                writes a real lrzip archive (hiji
#                pipes the tar through lrzip without a
#                shell at the pinned arguments
#                -Q -L 6 -p 1 - then, tar on stdin and
#                the archive on stdout, with LRZIP
#                pinned to NOCONFIG so no lrzip.conf
#                can change the level), and when lrzip
#                itself is on PATH the stage also opens
#                the result with lrzip and lists the
#                tar entries inside. Without either,
#                instead of skipping, this stage
#                creates a clearly labelled controlled
#                stub lrzip inside the work folder and
#                runs against it: the stub only passes
#                the tar through, so the stub archive
#                is NOT lrzip-compressed, proves only
#                the stage plumbing, and is removed
#                after the check. hiji itself, without
#                the stub, would fail that merge with
#                archive_format_unsupported before
#                creating the archive file, never
#                writing another format under a
#                .tar.lrz name. The recipient also
#                needs lrzip tooling; no built-in tar
#                opener, size, or speed is promised.
#  12. archive-sha256  a tenth merge writing
#                merged-sha.tar together with
#                --archive-sha256, checked in the JSON
#                (archive_sha256 names the companion
#                path derived exactly from the archive
#                path), and the companion itself is
#                checked with the standard checksum
#                tool from the archive folder:
#                sha256sum -c merged-sha.tar.sha256
#                (or shasum -a 256 -c where sha256sum
#                is absent). Available since hiji
#                0.74.0; older versions refuse the flag
#                as unknown before writing anything.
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
# Prerequisites: git, jq, and hiji (or HIJI_BIN) on PATH;
# brotli, xz, a 7zz/7z/7za tool, zpaq, rzip, lzop, lzip,
# and lrzip are optional: the first six only enable the
# archive-br, archive-lzma, archive-7z, archive-zpaq,
# archive-rz, and archive-lzo stages, lzip switches the
# archive-lz stage from its labelled stub to a real lzip
# archive, and lrzip switches the archive-lrz stage from
# its labelled stub to a real lrzip archive. This is a
# POSIX shell script, tested on Linux and macOS shells; on Windows
# run it from Git Bash or WSL, not from cmd or PowerShell.
#
# The script stops at the first failing stage, exits non-zero, and
# names the stage (dry-run, gabung, verify, archive-br,
# archive-lzma, archive-7z, archive-zpaq, archive-rz,
# archive-lzo, archive-lz, or archive-lrz) on
# stderr together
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

# Stage 4: .tar.br archive, only when this machine can write it
# (a tar.br format from the local git, or brotli on PATH).
if git archive --list 2>/dev/null | grep -qx 'tar.br' \
  || command -v brotli >/dev/null 2>&1; then
  run_stage archive-br "$WORK/archive-br.json" \
    '.ok == true and (.sources | length) == 3 and (.archive | endswith("merged.tar.br")) and (.failures | length) == 0' \
    "$HIJI_BIN" --output "$WORK/merged-br" "$REPO_A" "$REPO_B" "$REPO_C" \
    --archive "$WORK/merged.tar.br" --json
  [ -s "$WORK/merged.tar.br" ] \
    || fail_setup "merged.tar.br archive was not written"
  if command -v brotli >/dev/null 2>&1; then
    brotli -dc "$WORK/merged.tar.br" | tar -tf - > "$WORK/archive-br-entries.txt" \
      || fail_setup "merged.tar.br could not be decompressed and listed"
    grep -q '^merged-br/' "$WORK/archive-br-entries.txt" \
      || fail_setup "merged.tar.br entries do not sit under merged-br/"
  else
    echo "ci example note: merged.tar.br written via the local git tar.br format; no brotli on PATH to list its entries"
  fi
else
  echo "ci example note: archive-br stage skipped, no tar.br format in the local git and no brotli on PATH"
fi

# Stage 5: .tar.lzma archive, only when this machine can write
# it (a tar.lzma format from the local git, or xz on PATH).
if git archive --list 2>/dev/null | grep -qx 'tar.lzma' \
  || command -v xz >/dev/null 2>&1; then
  run_stage archive-lzma "$WORK/archive-lzma.json" \
    '.ok == true and (.sources | length) == 3 and (.archive | endswith("merged.tar.lzma")) and (.failures | length) == 0' \
    "$HIJI_BIN" --output "$WORK/merged-lzma" "$REPO_A" "$REPO_B" "$REPO_C" \
    --archive "$WORK/merged.tar.lzma" --json
  [ -s "$WORK/merged.tar.lzma" ] \
    || fail_setup "merged.tar.lzma archive was not written"
  if command -v xz >/dev/null 2>&1; then
    xz -dc "$WORK/merged.tar.lzma" | tar -tf - > "$WORK/archive-lzma-entries.txt" \
      || fail_setup "merged.tar.lzma could not be decompressed and listed"
    grep -q '^merged-lzma/' "$WORK/archive-lzma-entries.txt" \
      || fail_setup "merged.tar.lzma entries do not sit under merged-lzma/"
  else
    echo "ci example note: merged.tar.lzma written via the local git tar.lzma format; no xz on PATH to list its entries"
  fi
else
  echo "ci example note: archive-lzma stage skipped, no tar.lzma format in the local git and no xz on PATH"
fi

# Stage 6: .tar.7z archive, only when this machine can write
# it (a tar.7z format from the local git, or 7zz/7z/7za on
# PATH, in that order).
SEVENZ=""
for tool in 7zz 7z 7za; do
  if command -v "$tool" >/dev/null 2>&1; then
    SEVENZ="$tool"
    break
  fi
done
if git archive --list 2>/dev/null | grep -qx 'tar.7z' \
  || [ -n "$SEVENZ" ]; then
  run_stage archive-7z "$WORK/archive-7z.json" \
    '.ok == true and (.sources | length) == 3 and (.archive | endswith("merged.tar.7z")) and (.failures | length) == 0' \
    "$HIJI_BIN" --output "$WORK/merged-7z" "$REPO_A" "$REPO_B" "$REPO_C" \
    --archive "$WORK/merged.tar.7z" --json
  [ -s "$WORK/merged.tar.7z" ] \
    || fail_setup "merged.tar.7z archive was not written"
  if [ -n "$SEVENZ" ]; then
    "$SEVENZ" t "$WORK/merged.tar.7z" >/dev/null \
      || fail_setup "merged.tar.7z failed the $SEVENZ archive test"
    "$SEVENZ" x -so "$WORK/merged.tar.7z" | tar -tf - \
      > "$WORK/archive-7z-entries.txt" \
      || fail_setup "merged.tar.7z could not be opened and listed"
    grep -q '^merged-7z/' "$WORK/archive-7z-entries.txt" \
      || fail_setup "merged.tar.7z entries do not sit under merged-7z/"
  else
    echo "ci example note: merged.tar.7z written via the local git tar.7z format; no 7zz/7z/7za on PATH to list its entries"
  fi
else
  echo "ci example note: archive-7z stage skipped, no tar.7z format in the local git and no 7zz/7z/7za on PATH"
fi

# Stage 7: .tar.zpaq archive, only when this machine can
# write it (a tar.zpaq format from the local git, or zpaq
# on PATH).
if git archive --list 2>/dev/null | grep -qx 'tar.zpaq' \
  || command -v zpaq >/dev/null 2>&1; then
  run_stage archive-zpaq "$WORK/archive-zpaq.json" \
    '.ok == true and (.sources | length) == 3 and (.archive | endswith("merged.tar.zpaq")) and (.failures | length) == 0' \
    "$HIJI_BIN" --output "$WORK/merged-zpaq" "$REPO_A" "$REPO_B" "$REPO_C" \
    --archive "$WORK/merged.tar.zpaq" --json
  [ -s "$WORK/merged.tar.zpaq" ] \
    || fail_setup "merged.tar.zpaq archive was not written"
else
  echo "ci example note: archive-zpaq stage skipped, no tar.zpaq format in the local git and no zpaq on PATH"
fi

# Stage 8: .tar.rz archive, only when this machine can
# write it (a tar.rz format from the local git, or rzip
# on PATH).
if git archive --list 2>/dev/null | grep -qx 'tar.rz' \
  || command -v rzip >/dev/null 2>&1; then
  run_stage archive-rz "$WORK/archive-rz.json" \
    '.ok == true and (.sources | length) == 3 and (.archive | endswith("merged.tar.rz")) and (.failures | length) == 0' \
    "$HIJI_BIN" --output "$WORK/merged-rz" "$REPO_A" "$REPO_B" "$REPO_C" \
    --archive "$WORK/merged.tar.rz" --json
  [ -s "$WORK/merged.tar.rz" ] \
    || fail_setup "merged.tar.rz archive was not written"
else
  echo "ci example note: archive-rz stage skipped, no tar.rz format in the local git and no rzip on PATH"
fi

# Stage 9: .tar.lzo archive, only when this machine can
# write it (a tar.lzo format from the local git, or lzop
# on PATH).
if git archive --list 2>/dev/null | grep -qx 'tar.lzo' \
  || command -v lzop >/dev/null 2>&1; then
  run_stage archive-lzo "$WORK/archive-lzo.json" \
    '.ok == true and (.sources | length) == 3 and (.archive | endswith("merged.tar.lzo")) and (.failures | length) == 0' \
    "$HIJI_BIN" --output "$WORK/merged-lzo" "$REPO_A" "$REPO_B" "$REPO_C" \
    --archive "$WORK/merged.tar.lzo" --json
  [ -s "$WORK/merged.tar.lzo" ] \
    || fail_setup "merged.tar.lzo archive was not written"
else
  echo "ci example note: archive-lzo stage skipped, no tar.lzo format in the local git and no lzop on PATH"
fi

# Stage 10: .tar.lz archive. Real when this machine can
# write it (a tar.lz format from the local git, or lzip on
# PATH); otherwise a clearly labelled controlled stub lzip
# inside the work folder proves the stage plumbing. The
# stub only passes the tar through, so its archive is not
# lzip-compressed and is removed after the check.
if git archive --list 2>/dev/null | grep -qx 'tar.lz' \
  || command -v lzip >/dev/null 2>&1; then
  run_stage archive-lz "$WORK/archive-lz.json" \
    '.ok == true and (.sources | length) == 3 and (.archive | endswith("merged.tar.lz")) and (.failures | length) == 0' \
    "$HIJI_BIN" --output "$WORK/merged-lz" "$REPO_A" "$REPO_B" "$REPO_C" \
    --archive "$WORK/merged.tar.lz" --json
  [ -s "$WORK/merged.tar.lz" ] \
    || fail_setup "merged.tar.lz archive was not written"
else
  echo "ci example note: archive-lz stage uses a controlled stub lzip (no tar.lz format in the local git and no real lzip on PATH); the stub archive is not lzip-compressed and will be removed after the check"
  mkdir -p "$WORK/lzip-stub" \
    || fail_setup "cannot create stub folder: $WORK/lzip-stub"
  cat > "$WORK/lzip-stub/lzip" <<'STUB'
#!/bin/sh
# Controlled stub lzip for the Hiji CI example only: it
# records nothing and compresses nothing, it only passes
# stdin to stdout so the archive-lz stage plumbing can be
# checked on machines without a real lzip.
cat
STUB
  chmod +x "$WORK/lzip-stub/lzip" \
    || fail_setup "cannot make stub lzip executable"
  PATH="$WORK/lzip-stub:$PATH" run_stage archive-lz "$WORK/archive-lz.json" \
    '.ok == true and (.sources | length) == 3 and (.archive | endswith("merged.tar.lz")) and (.failures | length) == 0' \
    "$HIJI_BIN" --output "$WORK/merged-lz" "$REPO_A" "$REPO_B" "$REPO_C" \
    --archive "$WORK/merged.tar.lz" --json
  [ -s "$WORK/merged.tar.lz" ] \
    || fail_setup "merged.tar.lz stub archive was not written"
  tar -tf "$WORK/merged.tar.lz" > "$WORK/archive-lz-entries.txt" \
    || fail_setup "merged.tar.lz stub pass-through is not the plain tar the stub should produce"
  grep -q '^merged-lz/' "$WORK/archive-lz-entries.txt" \
    || fail_setup "merged.tar.lz stub entries do not sit under merged-lz/"
  rm -f "$WORK/merged.tar.lz"
  echo "ci example note: stub merged.tar.lz removed; install lzip or provide a git tar.lz format for a real .tar.lz archive"
fi

# Stage 11: .tar.lrz archive. Real when this machine can
# write it (a tar.lrz format from the local git, or lrzip
# on PATH); otherwise a clearly labelled controlled stub
# lrzip inside the work folder proves the stage plumbing.
# The stub only passes the tar through, so its archive is
# not lrzip-compressed and is removed after the check.
if git archive --list 2>/dev/null | grep -qx 'tar.lrz' \
  || command -v lrzip >/dev/null 2>&1; then
  run_stage archive-lrz "$WORK/archive-lrz.json" \
    '.ok == true and (.sources | length) == 3 and (.archive | endswith("merged.tar.lrz")) and (.failures | length) == 0' \
    "$HIJI_BIN" --output "$WORK/merged-lrz" "$REPO_A" "$REPO_B" "$REPO_C" \
    --archive "$WORK/merged.tar.lrz" --json
  [ -s "$WORK/merged.tar.lrz" ] \
    || fail_setup "merged.tar.lrz archive was not written"
  if command -v lrzip >/dev/null 2>&1; then
    LRZIP=NOCONFIG lrzip -d -Q -o - "$WORK/merged.tar.lrz" \
      | tar -tf - > "$WORK/archive-lrz-entries.txt" \
      || fail_setup "merged.tar.lrz does not open with lrzip into a tar"
    grep -q '^merged-lrz/' "$WORK/archive-lrz-entries.txt" \
      || fail_setup "merged.tar.lrz entries do not sit under merged-lrz/"
  fi
else
  echo "ci example note: archive-lrz stage uses a controlled stub lrzip (no tar.lrz format in the local git and no real lrzip on PATH); the stub archive is not lrzip-compressed and will be removed after the check"
  mkdir -p "$WORK/lrzip-stub" \
    || fail_setup "cannot create stub folder: $WORK/lrzip-stub"
  cat > "$WORK/lrzip-stub/lrzip" <<'STUB'
#!/bin/sh
# Controlled stub lrzip for the Hiji CI example only: it
# records nothing and compresses nothing, it only passes
# stdin to stdout so the archive-lrz stage plumbing can
# be checked on machines without a real lrzip.
cat
STUB
  chmod +x "$WORK/lrzip-stub/lrzip" \
    || fail_setup "cannot make stub lrzip executable"
  PATH="$WORK/lrzip-stub:$PATH" run_stage archive-lrz "$WORK/archive-lrz.json" \
    '.ok == true and (.sources | length) == 3 and (.archive | endswith("merged.tar.lrz")) and (.failures | length) == 0' \
    "$HIJI_BIN" --output "$WORK/merged-lrz" "$REPO_A" "$REPO_B" "$REPO_C" \
    --archive "$WORK/merged.tar.lrz" --json
  [ -s "$WORK/merged.tar.lrz" ] \
    || fail_setup "merged.tar.lrz stub archive was not written"
  tar -tf "$WORK/merged.tar.lrz" > "$WORK/archive-lrz-entries.txt" \
    || fail_setup "merged.tar.lrz stub pass-through is not the plain tar the stub should produce"
  grep -q '^merged-lrz/' "$WORK/archive-lrz-entries.txt" \
    || fail_setup "merged.tar.lrz stub entries do not sit under merged-lrz/"
  rm -f "$WORK/merged.tar.lrz"
  echo "ci example note: stub merged.tar.lrz removed; install lrzip or provide a git tar.lrz format for a real .tar.lrz archive"
fi

# Stage 12: --archive-sha256 companion (since 0.74.0).
# The companion is one standard sha256sum line naming the
# archive file only, so the standard checker runs from the
# archive folder and proves the pair the recipient gets.
run_stage archive-sha256 "$WORK/archive-sha256.json" \
  '.ok == true and (.sources | length) == 3 and (.archive | endswith("merged-sha.tar")) and (.archive_sha256 | endswith("merged-sha.tar.sha256")) and (.failures | length) == 0' \
  "$HIJI_BIN" --output "$WORK/merged-sha" "$REPO_A" "$REPO_B" "$REPO_C" \
  --archive "$WORK/merged-sha.tar" --archive-sha256 --json
[ -s "$WORK/merged-sha.tar" ] \
  || fail_setup "merged-sha.tar archive was not written"
[ -s "$WORK/merged-sha.tar.sha256" ] \
  || fail_setup "merged-sha.tar.sha256 companion was not written"
if command -v sha256sum >/dev/null 2>&1; then
  (cd "$WORK" && sha256sum -c merged-sha.tar.sha256 >/dev/null) \
    || fail_setup "sha256sum -c rejected merged-sha.tar.sha256"
elif command -v shasum >/dev/null 2>&1; then
  (cd "$WORK" && shasum -a 256 -c merged-sha.tar.sha256 >/dev/null) \
    || fail_setup "shasum -a 256 -c rejected merged-sha.tar.sha256"
else
  fail_setup "no sha256sum or shasum tool to check the archive-sha256 companion"
fi

echo "ci example ok: merged repository at $OUTPUT, archive at $WORK/merged.Tar.Gz"
