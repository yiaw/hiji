<p align="center"><img src="assets/logo.svg" width="96" alt="hiji logo"></p>

# Hiji

**Repo A + repo B = one repo.** Hiji (Sundanese for "one") is a Rust CLI that merges two or more repositories into one complete repository. Each source lands in its own folder, and the commit history of every source stays traceable from the result. Formerly named gabung-repo.

![Version: 0.87.0](https://img.shields.io/badge/version-0.87.0-blueviolet)
![License: MIT](https://img.shields.io/badge/license-MIT-green)
![Language: Rust](https://img.shields.io/badge/language-Rust-orange)
![Type: CLI](https://img.shields.io/badge/type-CLI-blue)

## Dry run

Preview the merge plan without writing anything:

```bash
hiji <repo-a> <repo-b> <output-folder> --dry-run
```

For scripts and CI, add `--json` to `--dry-run` to get one JSON
object on stdout instead of text. Unlike the human plan, the JSON
form actually resolves every source before reporting: the branch
that would be used, its head commit, and — for local sources — the
commit count. Remote sources report `"commits": null`, because a
dry run never fetches, so the count is honestly unknown rather
than guessed. It also checks that the output folder is usable
(absent, or present and empty) and that no source is duplicated,
shallow, or unreachable, and that folder names are valid and do
not collide, including two names that differ only in
capitalisation or are the same after full Unicode case
folding, or that are the same after Unicode NFKC
compatibility normalisation. Success looks like
`{"ok":true,"dry_run":true,"output":"...","sources":[{"folder":"...","repo":"...","branch":"...","commit":"<sha>","commits":123}],"merge_parent_count":2,"failures":[]}`;
failure keeps the same shape with `"ok":false`, empty `sources`,
`"merge_parent_count":null`, and `failures` carrying stable codes
such as `output_not_empty`, `output_not_folder`,
`duplicate_source`, `folder_name_collision`,
`path_case_collision`, `path_normalization_collision`,
`invalid_folder_name`, `branch_not_found`,
`source_unavailable`,
and `shallow_source`. Nothing is written either way: the output
folder is not created. The exit code is non-zero on failure.

A dry run that reports `ok` only means the plan checks passed at
that moment; it is not proof that the merge itself will succeed
or that the result is complete. Merge, then prove the result with
`--verify`. The submodule and Git LFS limits described under
Limitations apply unchanged: neither a dry run nor verify covers
submodule contents or LFS objects.

```bash
hiji ./repo-a ./repo-b ./merged --dry-run --json | jq -e '.ok == true and (.sources|length) == 2'
hiji ./repo-a ./repo-b ./merged --json | jq -e '.ok == true and (.merge_commit|length) == 40'
hiji --verify ./merged ./repo-a ./repo-b --json | jq -e '.ok == true'
```

## Merge every repository in a folder

Pass `--from <folder>` to merge every git repository directly
inside one folder in a single run, instead of listing them:

```bash
hiji --output merged --from repos --dry-run --json
hiji --output merged --from repos --json
hiji --verify merged repos/repo-a repos/repo-b --json
```

Only direct children of the folder are scanned: the folder
itself is not a source, repositories nested deeper inside a
plain subfolder are not picked up, and plain folders and
files inside are ignored. Bare repositories and linked
worktrees count as repositories. Sources are taken in
folder-name order, so the same folder always merges in the
same order, and each repository lands in a folder named
after it exactly as when listed by hand (a trailing `.git`
is dropped from the folder name, so `gamma.git` lands in
`gamma/`). Each source uses its own main branch.

`--from` requires `--output` and replaces the positional
repository list. Giving positional repositories as well,
giving it without `--output`, repeating it, a missing
value, and combining it with `--nama`/`--branch` (including
the `-a`/`-b` forms) or with `--verify` are refused with
failure code `invalid_from` in `--json` output before
anything is written. A missing folder, a path that is not
a folder, and a folder holding fewer than two repositories
directly inside are refused with `invalid_from` too. The
same repository found twice — for example through a
symlink to a neighbouring repository or a second worktree
of one repository — is refused with `duplicate_source`,
and an output folder that is the source folder itself or
inside it is refused with `output_inside_source`, so a
merge never writes into the folder it scanned. Two
repositories whose destination folder names differ only in
capitalisation, such as `Foo` and `foo` sitting side by
side in the source folder, or are the same after full
Unicode case folding (such as `straße` beside `STRASSE`,
or Greek final sigma `ς` beside `σ`; full case folding
since 0.86.0), are refused with
`path_case_collision` before anything is written, and two
repositories whose destination folder names are the same
after Unicode NFKC compatibility normalisation (such as
`ﬁle` beside `file`, or full-width `ＡＰＩ` beside `api`;
since 0.85.0) are refused with
`path_normalization_collision` before anything is written;
rename one repository folder, or list the repositories by
hand with `--nama` to choose distinct folder names. A repository
whose destination folder name is not portable — `.git` in
any capitalisation, a Windows reserved name such as `CON`
or `con.txt`, a console device name `CONIN$`/`CONOUT$`, a
name that becomes `.git` or one of those reserved names
after Unicode NFKC compatibility normalisation (since
0.83.0), a name whose NFKC form contains a character
Windows forbids in file names (`< > : " | ? * / \`) or
ends in a dot or space (such as full-width `a？b`, `a．`,
or `a／..／.git`; since 0.84.0), a name containing a
character Windows forbids in file names
(`< > : " | ? *`), or a name ending in a dot or space, or a name
containing an invisible or blank-looking
character — is refused with `invalid_folder_name` before anything is
written; see "Destination folder names that are not
portable" below.

Every other merge option still works, including
`--dry-run` and `--json`. In `--json` output the dry-run
plan and the merge result carry a `from` field with the
folder exactly as given (`null` without the flag) and list
the scanned sources in order; a dry run writes nothing and
does not create the output folder. Verify the result by
listing the repositories as usual, without `--from`.
`--from` is available since 0.75.0, and older versions
refuse this flag as unknown, so pin hiji 0.75.0 or newer
in CI that uses it.

## Folder names that differ only in capitalisation

Two destination folders whose names differ only in
capitalisation, such as `Foo/` and `foo/`, or are the
same after full Unicode case folding — `ß` beside `ss`,
`ẞ` beside `ss`, `straße` beside `STRASSE`, Greek final
sigma `ς` beside `σ`, or `Σ` beside `ς` (full case
folding since 0.86.0) — cannot both
exist on a case-insensitive filesystem (the default on
Windows and macOS): checking the merged repository out
there would collide the two folders into one. Hiji
therefore refuses such a merge before anything is
written, with failure code `path_case_collision` in
`--json` output and exit code 1, on every platform —
including Linux, where the two folders could coexist
locally but the result would still not be portable. The
check compares the final destination folder names, after
`--nama` mapping and after deriving names from repository
paths and URLs, so it covers explicit `--nama` values,
repository folders listed by hand, URL-derived names, and
repositories found by `--from` alike, in merge and
`--dry-run` runs, with or without `--json`. The output
folder itself is not compared: an output folder that
differs only in capitalisation from a source folder is
fine, because only the folders inside the result have to
coexist. Exact duplicate names keep their existing
behaviour and codes (`duplicate_source` for the same
repository twice, `folder_name_collision` for the same
explicit folder name twice, and automatic `-2`, `-3`
suffixes for clashing default names); the capitalisation
check runs after those. `--verify` does not apply this
check, so a result merged by an older version that
already contains both `Foo/` and `foo/`, or both `ß/` and
`ss/`, can still be verified as it stands. The refusal
message quotes both names exactly as given and the
shared form after full Unicode case folding. Case
folding is only a comparison key: a single destination
name such as `ß` or `ς` that collides with nothing is
kept byte for byte, never rewritten to `ss` or `σ`.

Honest limits: the comparison uses full Unicode case
folding (Unicode 16.0.0 case-folding tables), which is
the Unicode caseless-matching rule and an approximation
of how any one case-insensitive filesystem compares
names, not a promise about a specific filesystem.
Confusable or homoglyph look-alikes from Cyrillic and
Greek scripts in an explicit limited table (such as
Cyrillic `аpi` beside `api`) are refused with
`path_confusable_collision` since 0.87.0, because the
two names look the same in terminals and logs. The
table maps common Cyrillic and Greek letters to the
Latin letters they resemble; it is not the full Unicode
confusable skeleton, pairs outside the table are not
checked, digit look-alikes inside ASCII such as `l`/`1`
are out of scope, and a single Cyrillic or Greek name
that collides with nothing is kept byte for byte. A
single name that becomes `.git` or a Windows reserved
name after that mapping (such as Cyrillic `с` plus
`on`) is refused with `invalid_folder_name`. Names that are the
same after Unicode normalisation are checked
separately; see the next section, and a pair that only
becomes the same after both NFKC normalisation and case
folding keeps the normalisation refusal there.
Available since 0.77.0, extended to full Unicode case
folding in 0.86.0; older versions merge the names added
in each step without this refusal.

## Folder names that are the same after Unicode normalisation

Two destination folders can look identical and still be
different byte sequences: `café` written with the single
code point U+00E9 (NFC form) beside `cafe` plus the
combining acute accent U+0301 (NFD form). Since 0.85.0
the same refusal also covers compatibility equivalence
under Unicode NFKC normalisation between two names:
`ﬁle` with the ligature U+FB01 beside `file`, and
full-width `ＡＰＩ` beside `api`. A
normalisation-insensitive filesystem (the default on
macOS), or a tool that applies compatibility
normalisation, treats those as one name, so checking
the merged repository out there would collide the two
folders into one. Hiji therefore refuses such a merge
before anything is written, with failure code
`path_normalization_collision` in `--json` output and
exit code 1, on every platform — including Linux, where
the two folders could coexist locally but the result
would still not be portable; refusing is a portability
choice, not a claim that the names are invalid. The
refusal message quotes both names exactly as given,
with their code points and the shared NFKC form once,
because the two spellings can look exactly alike in a
terminal. A pair that only becomes the same after both
NFKC normalisation and full Unicode case folding — for
example `É`
beside `e` plus U+0301, or full-width `ＡＰＩ` beside
`api` — is refused with the same code.

The check compares the final destination folder names,
after `--nama` mapping (including `--nama-a`/`--nama-b`)
and after deriving names from repository paths and URLs,
so it covers explicit `--nama` values, repository
folders listed by hand, URL-derived names, and
repositories found by `--from` alike, in merge and
`--dry-run` runs, with or without `--json`. The output
folder itself is not compared. Exact duplicate names
keep their existing behaviour and codes
(`duplicate_source` for the same repository twice,
`folder_name_collision` for the same explicit folder name
twice, and automatic `-2`, `-3` suffixes for clashing
default names); the normalisation check runs after those.
Normalisation is only a comparison key: a single
destination name in NFD form, or one whose NFKC form
differs such as `ﬁle` or `ＡＰＩ`, that collides with
nothing is kept byte for byte, never rewritten to its
normalised form, as long as it does not fall under the
portable-name rules below (a name that becomes `.git`
or a Windows reserved name after NFKC, or whose NFKC
form contains a character Windows forbids or ends in a
dot or space, is still refused). `--verify`
does not apply this check, so a result merged by an older
version that already contains both spellings can still be
verified as it stands.

Honest limits: canonical and compatibility equivalence
under NFKC is checked, using Unicode 18.0.0
normalisation tables; the compatibility part between
two names is new in 0.85.0 (the single-name NFKC checks
since 0.83.0 and 0.84.0, about a name that becomes
`.git` or a Windows reserved name or whose NFKC form
contains a character Windows forbids in file names or
ends in a dot or space, are described in the next
section). Look-alike characters from different scripts
(confusables and homoglyphs) are not checked, as
described above; the capitalisation side is full
Unicode case folding since 0.86.0, so `straße` beside
`STRASSE` and Greek final sigma `ς` beside `σ` are
refused as case collisions, while a pair that also
needs NFKC to become the same keeps this
normalisation refusal. Names derived from a repository path, a
URL, or `--from` are already reduced by the long-standing
derivation to letters, digits, `-`, `_`, and `.`, so a
source folder spelled `cafe` plus U+0301 lands as
`cafe-` and does not collide with `café`; the refusal
applies when the final derived names are the same after
NFKC, as with a Hangul syllable beside its decomposed
jamo spelling or a `ﬁle` folder beside a `file` folder,
and to explicit `--nama` values exactly as given.
Available since 0.80.0, extended to compatibility
equivalence between names in 0.85.0; older versions
merge the names added in each step without this
refusal.

## Destination folder names that are not portable

Some destination folder names cannot be checked out
or opened everywhere, so hiji refuses them before
anything is written, with failure code
`invalid_folder_name` in `--json` output and exit
code 1, on every platform — including Linux, where
such folders could exist locally but the result
would still not be portable. Refused names are
`.git` in any capitalisation (`.GIT`, `.Git`, and so
on; the exact lower-case `.git` was already refused
before), the Windows reserved device names `CON`,
`PRN`, `AUX`, `NUL`, `COM1`–`COM9`, and
`LPT1`–`LPT9` and the console device names `CONIN$` and
`CONOUT$` in any capitalisation, with or without
an extension (`con.txt`, `NUL.tar.gz`, and `conout$.txt`
count as the reserved name, so an extension does not
help), names that only become `.git` or one of those
reserved names after Unicode NFKC compatibility
normalisation — for example full-width `ＣＯＮ` or
`ＣＯＮ.txt`, `COM¹` or `COM¹.log`, and `．ｇｉｔ` —
since 0.83.0, with the refusal quoting the NFKC form it
becomes (NFKC is only a comparison key; a name is never
rewritten), names whose Unicode NFKC compatibility
normalisation contains a character Windows forbids in
file names (`< > : " | ? * / \`) or ends in a dot or
space — for example full-width `a？b`, which becomes
`a?b`, `a．`, which becomes `a.`, and `a／..／.git`,
which becomes `a/../.git` — since 0.84.0, likewise with
the refusal quoting the original name and the NFKC form
it becomes, names containing a character Windows forbids in
file names (`< > : " | ? *`), names ending in a dot
or a space, which Windows silently strips, and names
containing an invisible or blank-looking
character from an explicit list — U+00AD, U+034F,
U+061C, U+115F, U+1160, U+17B4, U+17B5,
U+180B–U+180F, U+200B, U+200E, U+200F,
U+202A–U+202E, U+2060, U+2066–U+206F, U+3164,
U+FEFF, and U+FFA0 anywhere in the name, plus
U+200C/U+200D (ZWNJ/ZWJ) at either end, an orphan
variation selector (U+FE00–U+FE0F or
U+E0100–U+E01EF at the start of the name, after a
space, dot, hyphen, or underscore, or after another
variation selector or U+200C/U+200D), and an orphan
combining mark (at the start of the name or after a
space, dot, hyphen, or underscore) — which can
disguise a folder name in a terminal or log; the
refusal names the code point and its position, and
the character is never stripped silently. ZWNJ/ZWJ
inside a name stay allowed, because Persian, Arabic,
and Indic spelling and joined emoji need them, a
variation selector after a base character stays
allowed, because selecting a glyph variant is its
ordinary job, a combining mark attached to a base
letter stays allowed, so accented names in
decomposed form merge as usual, and plain
right-to-left script without control characters
merges as usual. Some characters
on the list have legitimate orthographic uses in
other contexts; refusing them in a destination folder
name is a clarity and portability choice for that
name, not fraud detection. Names
containing control characters are refused as before in
every mode, including `--verify`. The check compares the final
destination folder name, after `--nama` mapping and
after deriving names from repository paths and URLs
(a repository URL ending in `CON.git` derives the
folder `CON` and is refused), so it covers explicit
`--nama` values, repository folders listed by hand,
URL-derived names, and repositories found by
`--from` alike, in merge and `--dry-run` runs, with
or without `--json`. Names derived from a repository
path, a URL, or `--from` are already reduced by the
long-standing derivation to letters, digits, `-`, `_`,
and `.`, so a source folder named `a?b` lands as `a-b`,
a source folder named `a？b` likewise lands as `a-b`,
and `CONIN$` lands as `CONIN-`; the refusal applies
when the final derived name is still not portable, as
with `CON` and `con.txt`, and to explicit `--nama`
values exactly as given. Only the destination folder
name inside the result is checked: files inside a
source repository such as `.gitmodules` are not
affected, and the output folder's own name is not
checked. Similar names that are fine everywhere,
such as `console`, `con-foo`, `conin`, `conout`, `com10`,
`.github`, a name with a space in the middle such as
`repo saya`, Unicode names such as `café`, full-width
names whose NFKC form is fine such as `ｒｅｐｏ` and
`ａｂｃ-１２３`, and `COM¹⁰`, which becomes `COM10` after
NFKC, merge as usual, byte for byte as given: only whole
reserved names (including after NFKC), the exact
forbidden characters (including in the NFKC form), and
a dot or space ending (including in the NFKC form) are
refused, never a prefix or a resemblance. `--verify`
does not apply this check, so a
result merged by an older version that already
contains a `CON/` folder can still be verified as it
stands.

Honest limits: `COM0` and `LPT0` are allowed,
because the Win32 reserved-name list only covers
`COM1`–`COM9` and `LPT1`–`LPT9` (some sync services
block `COM0`/`LPT0` as well, so rename those by hand
if the result must live there), and so is `COM¹⁰`,
which becomes `COM10` after NFKC. Since 0.83.0 the
NFKC check covers exactly a name that becomes `.git`
or a reserved name (with or without an extension), and
since 0.84.0 a name whose NFKC form contains a
character Windows forbids in file names
(`< > : " | ? * / \`) or ends in a dot or space. Two
names that are the same after NFKC are refused
separately since 0.85.0, and two names that are the
same after full Unicode case folding since 0.86.0, as
described above; other
compatibility look-alikes that are not the same after
NFKC are not caught.
A name already refused by the older rules — a forbidden
character or a dot or space ending in the name as
given — keeps that older refusal message, so the NFKC
form is only quoted when it is what makes the name
not portable. The invisible-character list is explicit and is not
complete anti-disguise protection: homoglyphs and
other look-alike names are not checked, and only the
code points and positions named above are refused.
Available
since 0.78.0, extended in 0.79.0 with the forbidden
characters and `CONIN$`/`CONOUT$`, in 0.81.0
with the invisible characters, and in 0.82.0 with
the wider invisible/blank-looking list, orphan
variation selectors, and orphan combining marks, and
in 0.83.0 with names that become `.git` or a Windows
reserved name after NFKC normalisation, and in 0.84.0
with names whose NFKC form contains a character
Windows forbids in file names or ends in a dot or space;
older versions merge the names added in each step
without this refusal, apart from the
exact lower-case `.git`, which they already refused.

## CI example

The canonical CI example is [examples/ci.sh](examples/ci.sh) —
that script is the single source of truth, so it is linked here
instead of copied. Run it as-is:

```bash
./examples/ci.sh
```

Prerequisites: `git`, `jq`, and `hiji` on `PATH` (or point
`HIJI_BIN` at the binary); `brotli`, `xz`, a
`7zz`/`7z`/`7za` tool, `zpaq`, `rzip`, `lzop`, `lzip`, and
`lrzip` are optional: the first six only enable the fourth,
fifth, sixth, seventh, eighth, and ninth stages below,
`lzip` switches the tenth stage from its labelled stub to a
real lzip archive, and `lrzip` switches the eleventh stage
from its labelled stub to a real lrzip archive, and a
`sha256sum` (or `shasum`) tool checks the twelfth
`archive-sha256` stage companion. The script runs three checked
stages over three repositories — `--dry-run --json`, then the
merge itself with `--json` (also writing a `merged.Tar.Gz`
archive of the merged tree next to the output, checked in the
JSON; the archive ending may be `.tar`, `.tar.gz`, `.tgz`,
`.zip`, `.tar.xz`, `.tar.zst`, `.tar.bz2`, `.tar.lz4`,
`.tar.br`, `.tar.lzma`, `.tar.7z`, `.tar.zpaq`,
`.tar.rz`, `.tar.lzo`, `.tar.lz`, `.tar.lrz`, `.txz`, `.tbz2`, `.tzst`, `.tlz`, or `.tbz`, in any capitalisation —
archive endings are case-insensitive, so `.ZIP`, `.Tar.Gz`, `.TGZ`, `.TXZ`, `.TBZ2`, `.TZST`, `.TLZ`, and `.TBZ` are
equivalent to their lower-case forms), then
`--verify --stat --json`, proving the result and summarizing
its tree in the same run — plus a fourth `archive-br` stage
that merges again writing `merged.tar.br` and checks it in the
JSON and, when `brotli` is on `PATH`, by listing the
decompressed tar entries; that stage runs only when the local
git provides a `tar.br` archive format or `brotli` is on
`PATH`, and is skipped with a note otherwise — plus a fifth
`archive-lzma` stage that merges again writing
`merged.tar.lzma` (the legacy LZMA-Alone format) and checks
it in the JSON and, when `xz` is on `PATH`, by listing the
decompressed tar entries; that stage runs only when the
local git provides a `tar.lzma` archive format or `xz` is
on `PATH`, and is skipped with a note otherwise — plus a
sixth `archive-7z` stage that merges again writing
`merged.tar.7z` and checks it in the JSON and, when a
`7zz`/`7z`/`7za` tool is on `PATH`, by testing the archive
and listing the tar entries inside it; that stage runs
only when the local git provides a `tar.7z` archive format
or a `7zz`, `7z`, or `7za` tool is on `PATH`, and is
skipped with a note otherwise — plus a seventh
`archive-zpaq` stage that merges again writing
`merged.tar.zpaq` and checks it in the JSON; that stage
runs only when the local git provides a `tar.zpaq` archive
format or `zpaq` is on `PATH`, and is skipped with a note
otherwise — plus an eighth `archive-rz` stage that merges
again writing `merged.tar.rz` and checks it in the JSON;
that stage runs only when the local git provides a
`tar.rz` archive format or `rzip` is on `PATH`, and is
skipped with a note otherwise — plus a ninth `archive-lzo`
stage that merges again writing `merged.tar.lzo` and checks
it in the JSON; that stage runs only when the local git
provides a `tar.lzo` archive format or `lzop` is on `PATH`,
and is skipped with a note otherwise — plus a tenth
`archive-lz` stage that merges again writing `merged.tar.lz`
and checks it in the JSON; that stage runs with the real
tool when the local git provides a `tar.lz` archive format
or `lzip` is on `PATH`, and otherwise runs against a
clearly labelled controlled stub `lzip` created inside the
work folder (the stub only passes the tar through, so the
stub archive is not lzip-compressed and is removed after
the check; it proves the stage plumbing, not a real lzip
run) — plus an eleventh `archive-lrz` stage that merges
again writing `merged.tar.lrz` and checks it in the JSON;
that stage runs with the real tool when the local git
provides a `tar.lrz` archive format or `lrzip` is on
`PATH`, and otherwise runs against a clearly labelled
controlled stub `lrzip` created inside the work folder
(the stub only passes the tar through, so the stub archive
is not lrzip-compressed and is removed after the check; it
proves the stage plumbing, not a real lrzip run) —
plus a twelfth `archive-sha256` stage that merges again
writing `merged-sha.tar` with `--archive-sha256`, checks
the `archive_sha256` companion path in the JSON, and runs
the standard checksum checker (`sha256sum -c`, or
`shasum -a 256 -c` where `sha256sum` is absent) against
the companion from the archive folder — checking
each stage's JSON with `jq` and stopping at the first failure with a
non-zero exit code that names the stage. With no arguments it
creates three small example repositories; pass three repository
paths to merge your own instead. Everything it writes stays
inside its work folder (`.hiji-ci-example` by default;
`HIJI_WORK_DIR` and `HIJI_OUTPUT_DIR` can move it). It is a POSIX
shell script, tested on Linux and macOS shells; on Windows run it
from Git Bash or WSL, not from cmd or PowerShell.

## Custom merge message

By default the merge commit subject is `Hiji: gabung repo <a> dan <b>`.
Pass `--message` (or `-m`) to use your own subject and body instead,
like a manual git merge:

```bash
hiji ./repo-a ./repo-b ./merged --message "Merge repo-a and repo-b for the release"
```

The source list and the `Hiji-Source:` trailers are still appended
automatically after your message, so `--verify` keeps working exactly
the same; a custom subject is never a verification failure. An empty
message (unless `--allow-empty-message` permits it, see below), or a
message containing a line that starts with
`Hiji-Source:`, is refused before anything is written (failure code
`invalid_message` with `--json`), because the trailers are hiji's own
record and a copied one would blur which is real. `--message` works
with `--dry-run` and the merge itself, not with `--verify`. In
`--json` output the message appears as a `message` field on both the
dry-run plan and the merge result (`null` when no `--message` was
given); message text is for humans, the structured `sources` list
stays the machine-readable record.

```bash
hiji ./repo-a ./repo-b ./merged --dry-run --message "Merge for the release" --json
hiji ./repo-a ./repo-b ./merged --message "Merge for the release" --json
hiji --verify ./merged ./repo-a ./repo-b --json
```

For a longer message, keep it in a file and pass `--message-file`
(or `-F`), like `git commit -F`:

```bash
hiji ./repo-a ./repo-b ./merged --message-file merge-message.txt --json
```

The file must be UTF-8 text of at most 64 KiB; CRLF line endings are
normalized and surrounding blank lines are trimmed, then the same
rules as `--message` apply. `--message-file` cannot be combined with
`--message`, `--edit`, or `--verify`; a missing
file, a folder, invalid UTF-8, or an empty file is refused before
anything is written (failure code `invalid_message_file` with
`--json`), unless `--allow-empty-message` permits the empty file as
described below. In `--json` output `message` holds the effective text and
`message_file` the path exactly as given (`null` without the flag).

Pass `-` as the path to read the message from stdin instead, like
`git commit -F -`, which is handy in CI where the message is generated
by an earlier step:

```bash
printf 'Merge repo-a and repo-b for the release\n' | hiji ./repo-a ./repo-b --output ./merged --message-file - --json
```

`-F -` and `--message-file=-` mean the same. Stdin follows exactly the
file rules: at most 64 KiB (hiji reads one byte past the limit to prove
an oversized message and stops there), UTF-8 only, CRLF normalized, and
the same message validation, so an empty stdin is refused unless
`--allow-empty-message` permits it. Stdin is read once and consumed,
including under `--dry-run`, which still reads it to EOF to validate
the full message even though nothing is written; pipe the message again
for the real merge. In `--json` output `message_file` is `"-"` and
`message` holds the effective text. If stdin is a terminal, hiji prints
a one-line note to stderr before reading so it never waits silently;
stdout stays a single pure JSON object.

For a reusable message, keep it in a template file and pass
`--message-template`, like `git commit --template`:

```bash
hiji ./repo-a ./repo-b ./merged --message-template merge-template.txt --json
hiji ./repo-a ./repo-b ./merged --message-template merge-template.txt --edit
```

The template file follows the same rules as `--message-file` (UTF-8, at
most 64 KiB, CRLF normalized, the same message validation), and its text
becomes the merge commit message. With `--edit` the template is the
editor's starting text instead, and an empty template is allowed as an
empty draft to fill in. Placeholders in the template are left exactly as
written; hiji does not substitute anything. `--message-template` cannot
be combined with `--message`, `--message-file`, or `--verify`, and
repeating it is refused; a missing file, a folder, invalid UTF-8, or an
empty file (without `--edit` or `--allow-empty-message`) is refused
before anything is written with failure code `invalid_message_template`
under `--json`. It is different from `--template`, the repository
template folder, and the two can be used together. In `--json` output
`message` holds the effective text and `message_template` the path
exactly as given (`null` without the flag), in both `--dry-run` and the
merge result; a dry run still reads and validates the template file.

## Allow an empty merge message

Pass `--allow-empty-message` to permit an empty merge commit message,
like `git commit --allow-empty-message`:

```bash
hiji ./repo-a ./repo-b --output ./merged --message "" --allow-empty-message --json
hiji --verify ./merged ./repo-a ./repo-b --json
```

The flag only permits emptiness; it never forces it. With the flag, an
empty or whitespace-only `--message`, an empty or whitespace-only
`--message-file`, and a message that becomes empty after `--cleanup`
(such as comment lines only under `--cleanup strip`) are accepted
instead of refused. Without `--message` and without `--message-file`
the default message is used exactly as before, and a non-empty message
is unchanged. When the message is empty, the merge commit message
holds only the automatic blocks and trailers hiji appends: the
`Hiji-Log:` block when `--log` is given, custom `--trailer` lines,
`Co-authored-by:`, the `Hiji-Source:` trailers, and `Signed-off-by:`.
The plain source list is not added, so the subject does not quietly
become the first source line.

Without the flag the old behavior is exact: an empty or whitespace-only
message is refused with failure code `invalid_message` before anything
is written. A fake `Hiji-Source:` line and control characters other
than newline and tab are still refused with `invalid_message` even
with the flag, and a missing or unreadable `--message-file` keeps its
usual `invalid_message_file` failure. Giving the flag a value
(`--allow-empty-message=true`), repeating it, or combining it with
`--verify` is refused with failure code `invalid_allow_empty_message`
before anything is written. In `--json` output the dry-run plan and
the merge result carry an `allow_empty_message` boolean (`false`
without the flag), and `message` stays a string or `null` as before:
`""` for an allowed empty message, `null` when neither `--message`
nor `--message-file` was given, and the text itself when non-empty.
`--allow-empty-message` works with `--dry-run` and the merge itself,
not with `--verify`; verifying an empty-message result works as usual
without the flag, as long as the trailers, folders, merge commit, and
object integrity check out.

## Edit the merge message in an editor

Pass `--edit` (or `-e`) to open an editor for the merge commit
message, like `git commit --edit`:

```bash
hiji ./repo-a ./repo-b ./merged --edit
hiji ./repo-a ./repo-b --output ./merged --message "Merge for the release" --edit --json
hiji --verify ./merged ./repo-a ./repo-b --json
```

The editor is chosen like git: `GIT_EDITOR`, then `core.editor` from
git config (read from the caller's directory, as git does), then
`VISUAL`, then `EDITOR`, then `vi` — `notepad` on Windows. Empty or
whitespace-only values are skipped to the next choice. The command
runs through a shell with the message file appended, so an editor
with arguments such as `code --wait` works as written; it is not
split naively on spaces. A `--config core.editor=...` entry in the
same run does not choose the editor: that config is written into the
merged repository after the merge, as usual.

The editor starts with the `--message` text when given, otherwise the
default merge message, followed by `#` instruction lines. Lines
starting with `#` are removed from the final message; a `#` in the
middle of a line is kept. The one exception is
`--cleanup=verbatim`, which keeps the edited text exactly as
written, instruction lines included, so delete them yourself there.
`--message` is only a draft when combined with `--edit`: it may even
be empty, to be filled in in the editor. Leaving the editor
unchanged and exiting successfully uses the starting message.

The edited message is validated exactly like `--message`: an empty
or whitespace-only result is refused with failure code
`invalid_message` unless `--allow-empty-message` permits it (the
commit then holds only the automatic blocks and trailers, as
described above), and a fake `Hiji-Source:` line or control
characters other than newline and tab are refused with
`invalid_message` too — a copied trailer line is never silently
dropped, because the real trailers are hiji's own record. The result
must be UTF-8 text; CRLF line endings from the editor are normalized
to LF, and unicode, emoji, and long lines are fine. `--cleanup`
applies after the edit, as with any other message, and the automatic
blocks and trailers are appended after the edited message as usual:
the source list or the `Hiji-Log:` block, custom `--trailer` lines,
`Co-authored-by:`, the `Hiji-Source:` trailers, and `Signed-off-by:`.

The editor opens after every validation and the output-folder check
have passed, but before the output folder is created and before any
source is touched. An editor that cannot be started, exits non-zero,
deletes its message file, or leaves non-UTF-8 text fails with
failure code `edit_failed`: no output folder is created, an existing
empty output folder stays empty, and the source repositories are
unchanged, so the run is safe to repeat. The editor runs on the
terminal, so stdout stays pure JSON with `--json`.

`--dry-run` never opens the editor; it only records the intent. In
`--json` output the dry-run plan and the merge result both carry an
`edit` boolean (`false` without the flag). On a dry run `message` is
the `--message` draft exactly as given, or `null` when no
`--message` was given. On the merge itself `message` is the final
edited message — the same field meaning as always, the message body
before the automatic blocks and trailers — even when editing started
from the default message. Giving the flag a value (`--edit=true`),
repeating it, or combining it with `--verify` or `--message-file`
is refused with failure code `invalid_edit` before anything is
written. Verifying an edited result works as usual without the flag.

## Merge commit author

By default the merge commit is authored and committed by
`hiji <hiji@localhost>`. Pass `--author "Name <email>"` to put your own
name on it instead, like a manual git merge:

```bash
hiji ./repo-a ./repo-b ./merged --author "Your Name <you@example.com>"
hiji --output ./merged ./repo-a ./repo-b ./repo-c --author "Your Name <you@example.com>"
```

The given name and email become the author of the merge commit (the
committer stays `hiji <hiji@localhost>`, so the merge commit remains
recognizable as the one hiji created), and the explicit flag wins over `GIT_AUTHOR_NAME` /
`GIT_AUTHOR_EMAIL` in your shell environment. Source histories keep
their original authors untouched. A malformed value (missing name,
missing `@`, stray angle brackets or control characters) is refused
before anything is written, with failure code `invalid_author` in
`--json` output. `--author` works with `--dry-run` and the merge
itself, not with `--verify`; in `--json` output it appears as an
`author` field on both the dry-run plan and the merge result (`null`
when no `--author` was given).

## Merge commit committer

By default the merge commit is committed by `hiji <hiji@localhost>`.
Pass `--committer "Name <email>"` to record your own committer
instead, for example a release bot, like a manual git merge:

```bash
hiji ./repo-a ./repo-b ./merged --committer "Release Bot <release@example.com>"
hiji ./repo-a ./repo-b ./merged --author "Your Name <you@example.com>" --committer "Release Bot <release@example.com>" --json
```

The explicit flag wins over `GIT_COMMITTER_NAME` /
`GIT_COMMITTER_EMAIL` in your shell environment, and the author is
not changed by it: `--author` and `--committer` are independent.
A malformed value is refused before anything is written, with
failure code `invalid_committer` in `--json` output. `--committer`
works with `--dry-run` and the merge itself, not with `--verify`;
in `--json` output it appears as a `committer` field on both the
dry-run plan and the merge result (`null` when no `--committer`
was given).

## Merge commit date

Pass `--date` with a full ISO 8601 timestamp including its time zone
to set both the author date and the committer date of the merge
commit, so a merge can be repeated exactly:

```bash
hiji ./repo-a ./repo-b ./merged --date "2026-12-27T01:01:00+07:00"
hiji ./repo-a ./repo-b ./merged --date "2026-12-26T18:01:00Z" --json
```

A timestamp without a time zone is refused, because the result would
depend on the machine that runs the merge; impossible calendar dates
(such as 30 February) and dates before `1970-01-01T00:00:00Z` are
refused too, before anything is written, with failure code
`invalid_date` in `--json` output. Future dates are allowed. Source
histories keep their original dates untouched. `--date` works with
`--dry-run` and the merge itself, not with `--verify`; in `--json`
output it appears as a `date` field (`null` when no `--date` was
given).

To set the two dates separately, like a manual git merge, pass
`--author-date` and/or `--committer-date` with the same ISO 8601
form:

```bash
hiji ./repo-a ./repo-b --output ./merged --author-date "2026-12-26T09:01:00+07:00" --committer-date "2026-12-27T10:01:00+07:00" --json
hiji ./repo-a ./repo-b ./merged --date "2026-12-27T09:01:00+07:00" --author-date "2026-12-26T09:01:00+07:00" --json
hiji --verify ./merged ./repo-a ./repo-b --json
```

Precedence is per side: the specific flag wins over `--date`,
`--date` fills the side the specific flag did not set and wins
over the environment, and `GIT_AUTHOR_DATE` /
`GIT_COMMITTER_DATE` (same ISO 8601 form) win over the current
time. Setting one side never copies to the other. A malformed
flag or environment value is refused before anything is written,
with failure code `invalid_author_date` or
`invalid_committer_date`; neither flag works with `--verify`. In
`--json` output the effective values appear as `author_date` and
`committer_date` fields on both the dry-run plan and the merge
result (`null` when no flag, `--date`, or environment set that
side), while `date` keeps echoing `--date` itself.

## Custom merge trailers

Pass `--trailer key=value` (repeatable) to add your own trailers to
the merge commit, like a manual git merge:

```bash
hiji ./repo-a ./repo-b ./merged --trailer "Rilis=0.12.0" --json
hiji --verify ./merged ./repo-a ./repo-b --json
```

Each trailer is written as `Key: value` in the merge commit footer,
before the `Hiji-Source:` block. Order is preserved and duplicate
keys are allowed, with one exception: a manual `Signed-off-by`
trailer that exactly duplicates a `--signoff` line (below) is
dropped so the line appears once, as the last trailer line; a
`Signed-off-by` with a different email is a different signer and
is kept. The
`Co-authored-by` key is refused here; use `--co-author` below so the
identity is validated. Keys start
with an ASCII letter, then ASCII letters, digits, or `-`, at most
64 characters;
keys starting with `Hiji-` in any capitalization (including
`Hiji-Source`) are reserved for hiji's own record and are refused.
Values must be non-empty, must not start with a space or contain
newlines or control characters, and may contain `=`; at most 512
characters per value, 16 trailers, and 4096 characters across all
`--trailer` values combined. Any violation is refused before
anything is written, with failure code `invalid_trailer` in
`--json` output. `--trailer` works with `--dry-run` and the merge
itself, not with `--verify` (that combination is refused with
`invalid_trailer` before anything is checked). In `--json` output
the trailers appear as a `trailers` list of `{"key": ..., "value":
...}` objects, in flag order, on both the dry-run plan and the
merge result (`[]` when no `--trailer` was given); without
`--json` the text output is unchanged. `--verify` ignores custom
trailers: merges with them and older merges without them verify
exactly the same, and the submodule and Git LFS limits described
under Limitations apply unchanged.

## Credit co-authors on the merge commit

Pass `--co-author "Name <email>"` (repeatable, also
`--co-author="Name <email>"`) to credit co-authors on the merge
commit, like a manual git merge:

```bash
hiji --output ./merged ./repo-a ./repo-b \
  --co-author "Name <name@example.com>" \
  --co-author "Other Name <other@example.com>" --json
hiji --verify ./merged ./repo-a ./repo-b --json
```

The lines are written as `Co-authored-by: Name <email>` after any
custom `--trailer` lines and before the `Hiji-Source:` block and
any `Signed-off-by:` lines, which close the trailer block; the
internal source trailers cannot be forged through a co-author name. Exact duplicates
collapse to one line, first occurrence kept; the same email under a
different name stays two lines, and a co-author equal to the author
or committer is accepted as stated. Each value is at most 256
characters, at most 16 co-authors after de-duplication, and the
`Name <email>` format is validated exactly like `--author`; any
violation is refused before anything is written, with failure code
`invalid_co_author` in `--json` output. A value starting with `-`
needs the `--co-author="..."` form. `--co-author` works with
`--dry-run` and the merge itself, not with `--verify` (that
combination is refused with `invalid_co_author` before anything is
checked). In `--json` output the co-authors appear as a `co_authors`
list of `"Name <email>"` strings, in flag order after
de-duplication, on both the dry-run plan and the merge result (`[]`
when no `--co-author` was given); without `--json` the text output is
unchanged. `--verify` ignores co-author lines: merges with them and
older merges without them verify exactly the same, and the submodule
and Git LFS limits described under Limitations apply unchanged.

## Sign off the merge commit

Pass `--signoff` (or `-s`) without a value to sign off with the
author identity in effect, or `--signoff "Name <email>"` for an
explicit identity. Repeatable:

```bash
hiji --output hasil-gabungan --signoff repo-a repo-b
git config user.name "Your Name"
git config user.email "you@example.com"
hiji --output ./merged ./repo-a ./repo-b --signoff --json
hiji --output ./merged ./repo-a ./repo-b \
  --signoff "Author <author@example.com>" \
  --signoff "Reviewer <reviewer@example.com>" --json
hiji --verify ./merged ./repo-a ./repo-b --json
```

`--signoff` without a value uses the Git identity in effect and
adds a `Signed-off-by` trailer to the merge commit; the explicit
form `--signoff "Name <email>"` (or `--signoff="Name <email>"`)
is also accepted, while `--signoff` together with `--verify` is
refused. The bare form never swallows the next repository path:
in the first example `repo-a` and `repo-b` stay sources.

The identity in effect follows the author chain, resolved as one
whole pair per level, never mixed field by field: the `--author`
flag first, then `GIT_AUTHOR_NAME` and `GIT_AUTHOR_EMAIL`, then
`--config user.name` and `--config user.email` from the same run
(see below), then git config `user.name` and `user.email`.
`--committer` never determines the signoff, and neither does the
built-in `hiji <hiji@localhost>` identity: a signoff is a
statement by the person merging, not by the tool. A level that is
only half set (for example the environment name without the
email) is refused instead of silently falling through to the
next level. A missing or malformed identity (empty name, angle
brackets or control characters in the name, an email that is not
one `local@domain` address, `--signoff=` with an empty value) is
refused before anything is written, with failure code
`invalid_signoff_identity` in `--json` output, in line with
`invalid_author` and `invalid_committer`. A signoff line is a
plain trailer, not a cryptographic signature, and source commits
are never changed. Without `--signoff` no `Signed-off-by` line is
ever added from config.

The lines are written as the last lines of the trailer block,
after any custom `--trailer` lines, `Co-authored-by:` lines, and
the `Hiji-Source:` block, so `git interpret-trailers` reads them
in the final trailer block. Exact duplicates collapse to one
line, first occurrence kept, including an identical manual
`--trailer "Signed-off-by=Name <email>"` line, which is dropped
in favour of the `--signoff` line instead of refusing the merge;
the same name with a different email is a different signer and
both lines are kept. Each signoff is at most 256 characters, at
most 16 signoffs (failure code `invalid_signoff`), and the
`Name <email>` format is validated exactly like `--author`,
Unicode names included. `--signoff` works with `--author`,
`--committer`, `--message`, `--trailer`, and `--dry-run`, not
with `--verify` (that combination is refused with
`invalid_signoff` before anything is checked). In `--json`
output the `signoff` field holds the exact trailer line,
`"Signed-off-by: Name <email>"` (several signoffs joined by
newlines in one string), or `null` when no `--signoff` was
given, on both the dry-run plan and the merge result; the
`signoffs` list of `"Name <email>"` strings is kept alongside it.
Without `--json` the text output is unchanged. `--verify` does
not require a signoff: merges with one and older merges without
one verify exactly the same, and the submodule and Git LFS
limits described under Limitations apply unchanged.

## Sign the merge commit

Pass `--gpg-sign` (or `-S`) to GPG-sign the merge commit with your
default key, or `--gpg-sign=<key-id>` for a specific key, like a
manual git merge:

```bash
hiji ./repo-a ./repo-b ./merged --gpg-sign=<key-id> --json
git -C ./merged log --show-signature -1
hiji --verify ./merged ./repo-a ./repo-b --json
```

The key id is checked before anything is written: a key with no
secret key in your gpg keyring is refused with failure code
`invalid_gpg_key` in `--json` output, and no output folder is
created. `--dry-run` only validates the key; it does not sign and
does not prompt for a passphrase. If signing itself fails partway
(for example a wrong passphrase or a stopped agent), the half-made
output is cleaned up and the failure code is `gpg_sign_failed`.
`--no-gpg-sign` turns signing off for this merge even when your git
config sets `commit.gpgsign=true`; when both flags are given, the
last one wins, as in git. Without either flag nothing changes: your
git config decides, exactly as before. In `--json` output the plan
and the result carry a `gpg_sign` field (`null` with no flag, `true`
for `--gpg-sign`, the key id string for `--gpg-sign=<key-id>`,
`false` for `--no-gpg-sign`). Signing flags work with `--dry-run`
and the merge itself, not with `--verify` (refused with
`invalid_gpg_sign` before anything is checked); `--verify` on a
signed merge works as usual and the `Hiji-Source:` trailers are
unchanged. The submodule and Git LFS limits under Limitations apply
unchanged.

Pass `--signing-format openpgp`, `ssh`, or `x509` to choose the
signature format, like git config `gpg.format`; the flag wins over
your config. The format alone does not turn signing on: signing
still needs `--gpg-sign` or `commit.gpgsign=true`. For SSH,
`--gpg-sign=<path>` names the key file (or set `user.signingkey`):

```bash
hiji --output ./merged ./repo-a ./repo-b --gpg-sign=~/.ssh/id_ed25519 --signing-format ssh --json
git -C ./merged log --show-signature -1
```

An unknown format, or `--signing-format` with `--verify`, is refused
before anything is written with failure code `invalid_signing_format`;
an SSH key file that does not exist is refused with `invalid_gpg_key`.
In `--json` output, `signing_format` sits next to `gpg_sign`: `null`
without the flag, otherwise the format string.

## Name the output branch

By default the merged result lands on a branch named `main`. Pass
`--output-branch` to name that branch instead, for example when the
repository you will push to uses `develop` or `master`:

```bash
hiji ./repo-a ./repo-b ./merged --dry-run --output-branch develop --json
hiji ./repo-a ./repo-b ./merged --output-branch develop --json
git -C ./merged branch --show-current
hiji --verify ./merged ./repo-a ./repo-b --json
```

This is the branch of the new merged repository, not a source
branch: `--branch` still chooses which branch of each source is
merged. The name is validated before anything is written, with the
same rules git applies to branch names; an invalid name is refused
with failure code `invalid_output_branch` in `--json` output and no
output folder is created. Give the flag once. In `--json` output the
dry-run plan and the merge result carry an `output_branch` field
with the effective name (`"main"` when the flag is absent), and the
push hint in the text output names that branch. `--output-branch`
works with `--dry-run` and the merge itself, not with `--verify`
(refused with `invalid_output_branch` before anything is checked);
`--verify` does not require any particular branch name, so a merge
that landed on `develop` verifies exactly like one on `main`.

## Record the origin remote

Pass `--origin <url>` to record where the merged repository will
live, so the manual `git remote add origin` step disappears:

```bash
hiji ./repo-a ./repo-b --output ./merged --origin https://github.com/org/merged.git --json
hiji ./repo-a ./repo-b --output ./merged --origin git@github.com:org/merged.git --json
hiji --verify ./merged ./repo-a ./repo-b --json
git -C ./merged push -u origin main
```

Hiji only writes the remote into the new repository's config. It
does not fetch, does not push, and does not touch the network for
the origin, so an unreachable URL still merges fine; pushing stays
your explicit step. Accepted forms are `https://`, `ssh://`,
`git://`, and `file://` URLs, the scp-like `git@host:path` form,
and local paths. An empty value, whitespace or control characters,
a leading dash, an unsupported scheme or transport helper such as
`ext::`, an embedded password in the URL userinfo (the origin is
stored in the repository config, so secrets must not ride along),
or an origin identical to one of the sources is refused with
failure code `invalid_origin` in `--json` output before anything
is written. Give the flag once. In `--json` output the dry-run
plan and the merge result carry an `origin` field with the URL, or
`null` without the flag, and the text push hint names the recorded
origin. `--origin` works with `--dry-run` and the merge itself, not
with `--verify` (refused with `invalid_origin` before anything is
checked); verifying a merge that has an origin works as usual.

## Record extra remotes

Pass `--remote <name=url>` (repeatable, also `--remote=<name=url>`)
to record extra named remotes in the merged repository, for
example an upstream to fetch from and a mirror to push to, so the
manual `git remote add` steps disappear:

```bash
hiji --output ./merged ./repo-a ./repo-b ./repo-c \
  --remote upstream=https://github.com/org/upstream.git \
  --remote=mirror=git@github.com:org/mirror.git \
  --dry-run --json
hiji --output ./merged ./repo-a ./repo-b \
  --origin https://github.com/org/merged.git \
  --remote upstream=https://github.com/org/upstream.git
hiji --verify ./merged ./repo-a ./repo-b --json
git -C ./merged remote -v
```

Like `--origin`, hiji only writes the remotes into the new
repository's config after the merge: it does not fetch, does not
push, and does not touch the network for them, so an unreachable
URL still merges fine. Remote names use letters/digits plus `.`,
`_`, and `-`, start with a letter or digit, contain no `..`, and
do not end in `.lock`. Duplicate names are refused
case-insensitively with failure code `duplicate_remote`, and
`--remote origin=...` cannot combine with `--origin` (the same
code); on its own, `--remote origin=...` is a fine way to record
the origin. Accepted URLs are `https://`, `http://`, `ssh://`,
and `git://` URLs, the scp-like `user@host:path` form, and
explicit local paths (`/abs`, `./rel`, `../rel`, `~/rel`). Bare
paths, other schemes such as `file:`, `ftp:`, or transport
helpers such as `ext::`, an embedded password in the URL
userinfo, any userinfo on `http`/`https`, and `token=`,
`access_token=`, or `password=` query parameters are refused
with failure code `invalid_remote`, because remotes are stored in
the repository config and secrets must not ride along. Every
`--remote` is validated before anything is checked or written,
and a failure halfway through the merge cleans the output up as
usual. In `--json` output the dry-run plan and the merge result
carry a `remotes` array of `{"name":...,"url":...}` objects in
flag order, with the `--origin` entry first when `--origin` was
given, or `"remotes":[]` when neither flag was given; the text
plan and summary name the remotes that will be (or were)
recorded. `--remote` works with `--dry-run` and the merge itself,
not with `--verify` (refused with `invalid_remote` before
anything is checked); verifying a merge that has extra remotes
works as usual.

## Tag the merge commit

Pass `--tag <name>` (or `--tag=<name>`) to mark the merge commit
with an annotated tag, for example for a release:

```bash
hiji --output ./merged ./repo-a ./repo-b --tag rilis-2026.12
hiji --output ./merged ./repo-a ./repo-b --tag rilis-2026.12 --dry-run --json
hiji --output ./merged ./repo-a ./repo-b --tag rilis-2026.12 --tag-message "Release 2026.12"
hiji --verify ./merged ./repo-a ./repo-b --json
git -C ./merged show rilis-2026.12
```

The tag is an annotated tag object pointing at the merge commit,
not a lightweight ref. Its tagger and tag date follow the merge
commit's committer identity and committer date in effect (the
`--committer` flag, the `GIT_COMMITTER_*` environment, or the
default `hiji <hiji@localhost>`, with `--committer-date`, `--date`,
or `GIT_COMMITTER_DATE` for the date), and its message is the
subject of the merge commit message, unless `--tag-message <text>`
(or `--tag-message=<text>`) gives the annotated tag its own message,
like `git tag -a -m`. `--tag-message` requires `--tag` and is refused
on its own; the text may span lines, must not be empty, is at most
4096 characters, may not contain control characters other than
newlines and tabs, and may not contain a `Hiji-Source:` line, so a tag
message cannot pose as a source record. Give each flag once. The name
is validated before anything is written with the same rules git
applies to tag names: an empty name, whitespace or control
characters, `~ ^ : ? * [ \`, `..`, `@{`, a leading or trailing
`/`, `//`, a component starting with `.` or ending in `.lock`, a
trailing `.`, `HEAD` in any capitalization, a leading `-`, the
full `refs/tags/` form, a name longer than 255 bytes, or a name
identical to the output branch is refused with failure code
`invalid_tag` in `--json` output, and no output folder is created.
If creating the tag fails partway, the half-made output is cleaned
up and the failure code is `tag_failed`, so the run can be repeated.
In `--json` output the dry-run plan and the merge result carry a
`tag` field with the name, or `null` without the flag, and a
`tag_message` field with the exact custom text, or `null` without
`--tag-message` even when `--tag` is given; a dry run
creates neither the tag nor the output. `--tag` and
`--tag-message` work with `--dry-run` and the merge itself, not with
`--verify` (refused with `invalid_tag` / `invalid_tag_message`
before anything is checked); verifying a merge that
carries a tag works as usual, and the submodule and Git LFS limits
described under Limitations apply unchanged.

## Set the merge commit encoding

Pass `--encoding <name>` (or `--encoding=<name>`) to record an
`encoding` header on the merge commit, like git's
`i18n.commitEncoding` setting:

```bash
hiji --output ./merged ./repo-a ./repo-b --encoding utf-8
hiji --output ./merged ./repo-a ./repo-b --encoding utf-8 --dry-run --json
hiji --verify ./merged ./repo-a ./repo-b --json
git -C ./merged cat-file commit HEAD
```

The name is stored exactly as given, in the raw commit object and
in the JSON `encoding` field, and the `Hiji-Source:` trailers are
still appended as usual. An explicit `utf-8` is written too, even
though git normally leaves its default encoding unwritten; the one
exception is a signed merge commit (`--gpg-sign` or
`commit.gpgsign`) with a utf-8 name, where git's omission is kept
so the signature stays valid. Only known encoding names are
accepted, checked case-insensitively with `_` counting as `-`:
`utf-8`, `utf-16`, `utf-16le`, `utf-16be`, `utf-32`, `utf-32le`,
`utf-32be`, `iso-8859-1` to `iso-8859-15` (except 12, which does
not exist), `windows-1250` to `windows-1258`, `shift_jis`,
`euc-jp`, `iso-2022-jp`, `gb2312`, `gbk`, `gb18030`, `big5`,
`euc-kr`, `koi8-r`, `koi8-u`, `ascii`, and `us-ascii`. An empty
name, whitespace or control characters, a name longer than 64
characters, an unknown name, or giving the flag twice is refused
with failure code `invalid_encoding` in `--json` output before
anything is written. In `--json` output the dry-run plan and the
merge result carry an `encoding` field with the exact name, or
`null` without the flag; a dry run creates no output. `--encoding`
works with `--dry-run` and the merge itself, not with `--verify`
(refused with `invalid_encoding` before anything is checked);
verifying a merge that carries an encoding header works as usual.

## Clean up the merge commit message

Pass `--cleanup <mode>` (or `--cleanup=<mode>`) to clean up the
merge commit message the way `git commit --cleanup` does. The
cleanup applies to the message from `--message`, `--message-file`,
or the default message; the trailers hiji appends (custom
`--trailer` lines, `Co-authored-by:`, `Signed-off-by:`, and
`Hiji-Source:`) are added afterwards and are never removed:

```bash
hiji --output ./merged ./repo-a ./repo-b --cleanup strip --message "Merge the two histories"
hiji --output ./merged ./repo-a ./repo-b --cleanup strip --dry-run --json
```

The mode must be spelled exactly in lower case, one of `default`,
`strip`, `whitespace`, `verbatim`, or `scissors`. The comment
character is always `#`, whatever the local git configuration
says, and a `#` in the middle of a line is not a comment.
`default` behaves like `whitespace`, because hiji never opens an
editor: trailing spaces and tabs are removed, runs of blank lines
collapse to one, blank lines at the edges are dropped, the message
ends with exactly one newline, and `#` comment lines are kept.
`strip` does the same and also removes the comment lines.
`verbatim` keeps the message exactly as given, only adding a
final newline when one is missing so the block after it stays
separate. `scissors` drops everything from the scissors line
`# ------------------------ >8 ------------------------` down and
strips what remains; in the other modes that line is an ordinary
comment line. Without the flag the message handling is unchanged.

A message that becomes empty after cleanup, such as a message of
comment lines only under `strip`, is refused with failure code
`invalid_message` before anything is written, unless
`--allow-empty-message` permits it. An empty or unknown
mode, a mode not in lower case, or giving the flag twice is
refused with failure code `invalid_cleanup` in `--json` output
before anything is written. In `--json` output the dry-run plan
and the merge result carry a `cleanup` field with the exact mode,
or `null` without the flag; a dry run creates no output.
`--cleanup` works with `--dry-run` and the merge itself, not with
`--verify` (refused with `invalid_cleanup` before anything is
checked); verifying a merge made with `--cleanup` works as usual.

## Summarize source commits in the merge message

Pass `--log` to add a per-source commit summary to the body of the
merge commit message, the way `git merge --log` records what came
in. Bare `--log` lists the newest 20 commits of each source;
`--log=<n>` lists the newest `n` instead:

```bash
hiji --output ./merged ./repo-a ./repo-b --log
hiji --output ./merged ./repo-a ./repo-b --log=5
```

Only `--log` and `--log=<n>` are supported: a separate number after
`--log` is read as another repository, so `--log 5` does not set the
count. The block replaces the plain source list in the message body
and sits between the message and the trailers, in source order,
newest commit first:

```
Merge the two histories

Hiji-Log:
- repo-a (main, abc1234):
  - abc1234 newest commit subject
  - def5678 the one before it
- gamma (main, empty): tidak ada commit

Hiji-Source: repo-a main abc1234...
Hiji-Source: gamma main empty
```

Each source header carries its folder, branch, and short head
commit. A source with fewer commits than `n` lists them all, with
no filler. Subjects are cut to at most 120 characters plus an
ellipsis, control characters become spaces, and every entry stays
indented by two spaces and `- `, so a subject that looks like a
trailer cannot inject one. The summary comes from the local commits
actually merged at each source head; nothing extra is fetched, and a
dry run writes nothing.

With `--log`, a source that has no commits yet is not a failure: it
is recorded as `empty` in the block and in its `Hiji-Source:`
trailer, and contributes no folder and no parent to the merge
commit. Without `--log` an empty source is refused as before.
`--verify` understands the `empty` trailer and reports that source
as status `empty`; if the source gains commits after the merge it
is reported as moved, and `--verify --strict` fails it with
`source_moved`.

The count must be a plain number from 1 to 100. Zero, a negative or
non-numeric value, a count over 100, or giving the flag twice is
refused with failure code `invalid_log` in `--json` output before
anything is written. In `--json` output the dry-run plan and the
merge result carry a `log` field with the count, or `null` without
the flag; an empty source reports `"commit":null` and
`"commits":0`. `--log` works with `--dry-run` and the merge itself,
not with `--verify` (refused with `invalid_log` before anything is
checked); verifying a merge made with `--log` works as usual.
`--cleanup` only cleans the message itself: the log block and the
trailers are appended afterwards and are never removed, and a
message that becomes empty after cleanup is still refused with
`invalid_message` unless `--allow-empty-message` permits it, in
which case the log block and trailers are what remains — the log
block is not a substitute message on its own.

## Set config in the merged repository

Pass `--config key=value` (repeatable, also `--config=key=value`)
to write local git config entries into the merged repository, so
the result is ready to work in without a round of manual
`git config` calls afterwards:

```bash
hiji --output ./merged ./repo-a ./repo-b \
  --config user.name="Your Name" \
  --config user.email="you@example.com" \
  --config pull.rebase=true \
  --config init.defaultBranch=main
```

The entries are written after the merge commit, the origin
remote, and any tag already exist, so they never change the
merge commit itself: explicit hiji flags (`--author`,
`--committer`, `--date`, `--gpg-sign`, `--origin`, `--encoding`,
and the rest) keep deciding the merge exactly as before, and a
`--config user.name` does not become the merge author or
committer. The one exception is a bare `--signoff`, which may
take its identity from `--config user.name`/`user.email` when
neither `--author` nor `GIT_AUTHOR_NAME`/`GIT_AUTHOR_EMAIL`
provides one; the pair must be complete, and the environment
still wins over `--config`. With `--dry-run` nothing is written,
as usual.

Keys follow git config rules: `section.key` or
`section.subsection.key`, where the section and key names are
alphanumeric plus `-` (the key starts with a letter) and the
subsection is free-form except for control characters. Section
and key names are case-insensitive and are stored and reported
lower-cased, the subsection keeps its case, and repeating a key
keeps the last value, like git. At most 32 entries, keys at most
512 characters, values at most 1024 characters with no control
characters except tab; an empty value (`--config pull.rebase=`)
is allowed. A malformed entry is refused with failure code
`invalid_config` in `--json` output before anything is checked
or written, and `--config` does not combine with `--verify`
(refused the same way, before anything is checked); verifying a
merge made with `--config` works as usual.

Some keys are refused outright, because a merged repository
should not arrive carrying instructions that run commands,
include other files, redirect where pushes and fetches go,
weaken transport security, or break the repository itself.
Matching is case-insensitive on the section and key names, with
any subsection. The refused keys are:

- Command execution and hooks: `alias.*`, `pager.*`,
  `core.pager`, `core.fsmonitor`, `core.sshCommand`,
  `core.gitProxy`, `core.hooksPath`, `core.askPass`,
  `core.editor`, `sequence.editor`, `interactive.diffFilter`,
  `credential.helper`, `credential.*.helper`,
  `diff.*.command`, `diff.*.textconv`, `diff.external`,
  `difftool.*.cmd`, `difftool.*.path`, `mergetool.*.cmd`,
  `mergetool.*.path`, `merge.*.driver`, `filter.*.clean`,
  `filter.*.smudge`, `filter.*.process`, `gpg.program`,
  `gpg.*.program`, `gpg.*.defaultKeyCommand`,
  `uploadpack.packObjectsHook`, `init.templateDir`,
  `browser.*.cmd`, `browser.*.path`, `man.*.cmd`, `man.*.path`,
  `web.browser`, `sendemail.smtpServer`, `imap.tunnel`,
  `core.alternateRefsCommand`, and `trace2.*Target` (any
  `trace2` key ending in `target`).
- Including other files or object stores: `include.path`,
  `includeIf.*.path`, `core.attributesFile`,
  `core.alternateObjectDirectories`, and
  `core.alternateRefsDirectories`.
- Redirecting remotes and URLs, so the recorded remotes
  cannot be silently replaced and embedded passwords cannot
  sneak in: `remote.*.url`, `remote.*.pushurl`,
  `remote.*.proxy`, `url.*.insteadOf`, `url.*.pushInsteadOf`,
  `submodule.*.url`, and `submodule.*.update`.
- Transport security: `protocol.allow`, `protocol.*.allow`,
  `http.proxy`, `https.proxy`, `http.sslVerify`, and
  `http.extraHeader`.
- Breaking the repository itself: `extensions.*`, `core.bare`,
  `core.worktree`, and `core.repositoryFormatVersion`.

Everything else is written as given, for example `user.name`,
`user.email`, `pull.rebase`, `init.defaultBranch`,
`branch.main.remote`, or `commit.gpgsign` for future commits.
In `--json` output the dry-run plan and the merge result carry
a `config` object with the final entries, sorted by key
(`"config":{"pull.rebase":"true","user.name":"Your Name"}`), or
`"config":{}` when no `--config` was given. Without the flag
the merge behaves exactly as before.

## Set the repository description

Pass `--description <text>` (also `--description=<text>`, once
only) to write the merged repository's description into
`.git/description` — git's own description file, the one tools
such as gitweb show — so the result does not arrive with the
default placeholder text that otherwise has to be edited by
hand afterwards:

```bash
hiji --output ./merged ./repo-a ./repo-b \
  --description "Merged repository for the release.
Contains repo-a and repo-b with both histories preserved."
```

The text is written exactly as given after the merge succeeds,
with a final newline added when it does not already end with
one. It is not part of the merge commit message, the custom
trailers, or the `Hiji-Source:` trailers, and without the flag
the default `.git/description` from `git init` is left
untouched. With `--dry-run` nothing is written, as usual, but
the text is still validated and reported.

The text may span multiple lines and may contain unicode,
emoji, quotes, and backslashes, kept exactly as given. It must
be at most 4096 characters, must not be empty or whitespace
only, and must not contain control characters other than
newline and tab. No line may start with a trailer pattern
(`Key: value`, including the reserved `Hiji-` namespace such
as `Hiji-Source:`), so a description cannot masquerade as
hiji's own source record; rephrase such lines instead. Text
starting with a dash uses the `--description=<text>` form, and
its content is validated the same way. Giving the flag twice
is refused — there is no last-one-wins. Every violation is
refused with failure code `invalid_description` in `--json`
output before anything is checked or written, and the output
folder is not created. In `--json` output the dry-run plan and
the merge result carry a `description` field with the exact
text, or `null` without the flag. `--description` works with
`--dry-run` and the merge itself, not with `--verify` (refused
with `invalid_description` before anything is checked);
`--verify` does not check the description, so editing or
removing `.git/description` afterwards does not affect
verification, and verifying a merge made with `--description`
works as usual.

## Choose the object format

Pass `--object-format <sha1|sha256>` (also
`--object-format=<sha1|sha256>`, once only) to choose the object
format of the merged repository, like `git init
--object-format`. Repositories created with SHA-256 objects can
be merged into a SHA-256 result:

```bash
hiji --output ./merged ./repo-a ./repo-b --object-format sha256
```

Without the flag the format follows the local sources when they
all agree, so merging two local SHA-256 repositories needs no
flag at all. Mixing SHA-1 and SHA-256 sources is refused with
failure code `invalid_object_format` in `--json` output before
anything is written, because histories in different object
formats cannot live in one repository; a flag that disagrees
with a known local source is refused the same way, as are
unknown values, giving the flag twice, and combining it with
`--verify`. A remote source's format is not known before
fetching, so without the flag and without a known local source
SHA-1 is used as before, and a remote in the other format fails
honestly at fetch time; pass `--object-format sha256` for
remote SHA-256 sources. In `--json` output the dry-run plan and
the merge result carry an `object_format` field with the
effective format (`"sha1"` or `"sha256"`). `--verify` needs no
flag: it checks a merged repository in whichever format it was
created.

## Create a bare merged repository

Pass `--bare` (once only, without a value) to make the merged
result a bare repository: the output folder itself is the bare
repository (`core.bare=true`), with no working tree or checkout,
and `HEAD` pointing at the output branch (`--output-branch`,
default `main`), ready to clone from or push to:

```bash
hiji --output ./merged ./repo-a ./repo-b --bare
git clone ./merged merged-work
```

Every companion flag keeps working in a bare result.
`--description` writes the `description` file at the root of the
bare repository (there is no `.git` folder inside it),
`--origin`, `--remote`, and `--config` write its local config
exactly as in a regular merge, and `--tag` still points at the
merge commit. The `--config` refusals are unchanged, so keys
that would break the repository — `core.bare` and
`core.worktree` included — are still refused with
`invalid_config`. The usual guards apply too: a non-empty
output folder is refused, an output folder inside (or equal to)
a local source repository is refused, a failure halfway cleans
the output up, and the sources are not modified. The text
summary says the result is a bare repository and points at
`git clone` for working with it, instead of a working folder.

In `--json` output the dry-run plan and the merge result always
carry a top-level `bare` boolean, `true` with the flag and
`false` without it; the text dry run prints a `bare: ya` or
`bare: tidak` line. Combining `--bare` with `--verify`,
repeating it, or giving it a value (`--bare=<anything>`) is
refused with failure code `invalid_bare` before anything is
written. Verify a bare result without the flag, as usual:
`hiji --verify ./merged ./repo-a ./repo-b` checks the trailers,
the merge-commit parents, and object integrity in the bare
repository directly.

## Template for the merged repository

Pass `--template <folder>` (also `--template=<folder>`, once only)
to copy a template folder into the merged repository's git
directory after the merge succeeds, like `git init --template`.
The contents land in `.git/` — or at the root of a bare
repository with `--bare` — so a team template's `hooks/`, `info/`,
and `description` apply to the result without copying them by
hand afterwards. File permissions are kept where the platform
allows, so an executable hook stays executable:

```bash
hiji ./repo-a ./repo-b ./merged --template ./team-template --json
hiji --verify ./merged ./repo-a ./repo-b --json
```

The template is copied after the merge commit and checkout, so
template hooks never run during the merge itself, and explicit
flags still win over template files: `--description` is written
afterwards, and `--config`, `--origin`, and `--remote` write the
config file a template may not contain. A template
file that already exists in the git directory (a `hooks/*.sample`
file or the default `description`, for example) is replaced by
the template, as with `git init`.

A template may not take over the repository itself. Top-level
entries named `config`, `HEAD`, `objects`, `refs`, `packed-refs`, `reftable`,
`index`, `shallow`, `commondir`, `gitdir`, `worktrees`, or
`modules` are refused, as are symlinks, special files, an empty
or missing folder, more than 1000 files, a file over 4 MiB, over
16 MiB in total, nesting deeper than 16, case-insensitive name
collisions in one folder, and a template folder inside the
output folder or the other way round. All of these fail with
failure code `invalid_template` before anything is written;
repeating `--template` or combining it with `--verify` fails the
same way, and `--verify` does not check the template. In `--json`
output the dry-run plan and the merge result carry a top-level
`template` field with the path exactly as given, or `null`
without the flag; the text dry run prints a `template:` line
when the flag is given. The dry run validates the whole template
without writing anything.

## Separate git directory

Pass `--separate-git-dir <folder>` (also
`--separate-git-dir=<folder>`, once only) to keep the merged
repository's git directory in a separate folder, like
`git init --separate-git-dir`. The output folder is the working
tree with the merged checkout, and its `.git` is a small file
pointing at the separate git directory, where `HEAD`, objects,
refs, config, `description`, template files, remotes, and tags
live:

```bash
hiji --output merged repo-a repo-b --separate-git-dir merged.git
git -C merged status
git -C merged log
hiji --verify merged repo-a repo-b
```

Every companion flag applies in the separate git directory:
`--template` is copied there, `--description` writes its
`description` file, and `--config`, `--origin`, `--remote`, and
`--tag` work as usual, with explicit flags still winning over
template files. Verify a separate result without the flag, as
usual: git finds the git directory through the `.git` pointer
file, so `--verify` checks trailers, merge-commit parents, and
object integrity exactly as for a regular result.

The git directory folder must not exist yet (its parent folder
must exist) or must be an existing empty folder. It must not be
the output folder, inside it, or contain it, and it must not be
the same as or inside a local source folder; a symlink that
resolves into the output or a source folder is refused too.
Relative paths are taken from the current directory, and paths
with spaces or unicode are fine. Combining
`--separate-git-dir` with `--bare` or `--verify`, repeating it,
an empty value, or any of those folder problems fails with
failure code `invalid_separate_git_dir` before anything is
written. A failure halfway cleans up both the output folder and
the git directory this run created (a pre-existing empty git
directory folder is kept, only its contents are cleaned). In
`--json` output the dry-run plan and the merge result carry a
top-level `separate_git_dir` field with the path exactly as
given, or `null` without the flag; the text dry run prints a
`separate git dir:` line when the flag is given, and the dry
run validates the folder without writing anything.

## Merge without a checkout

Pass `--no-checkout` (once only, without a value) to create the
merged repository without checking out the working tree, like
`git clone --no-checkout`. The output folder contains only
`.git` — or the `.git` pointer file with `--separate-git-dir` —
`HEAD` points at the output branch (`--output-branch`, default
`main`), and no merged files are written to the working folder
yet:

```bash
hiji --output ./merged ./repo-a ./repo-b --no-checkout
git -C ./merged status
git -C ./merged log
hiji --verify ./merged ./repo-a ./repo-b
```

The index already matches `HEAD`, with its entries marked
assume-unchanged, so `git status` is clean instead of listing
every merged file as deleted. When you want the files, check
them out by hand and then clear those marks so later edits are
seen again:

```bash
cd ./merged
git checkout .        # or: git restore .
git ls-files -z | git update-index -z --no-assume-unchanged --stdin
```

Every companion flag keeps working: `--separate-git-dir` keeps
the git directory elsewhere (the output folder then holds only
the `.git` pointer file), and `--template`, `--description`,
`--config`, `--origin`/`--remote`, and `--tag` apply in the git
directory as usual, with explicit flags still winning over
template files. A failure halfway cleans the output up — and
the separate git directory too, when one was given — so the run
can be repeated. In `--json` output the dry-run plan and the
merge result always carry a top-level `no_checkout` boolean,
`true` with the flag and `false` without it; the text dry run
prints a `checkout: tidak` line when the flag is given, and the
text summary points at the manual checkout above. Combining
`--no-checkout` with `--bare` or `--verify`, repeating it, or
giving it a value (`--no-checkout=<anything>`) is refused with
failure code `invalid_no_checkout` before anything is written.
Verify a `--no-checkout` result without the flag, as usual:
`--verify` reads the objects and `Hiji-Source:` trailers, not
the working files, so it passes before any checkout.

## Share the merged repository

Pass `--shared` to set the merged repository's git directory
permissions for sharing, like `git init --shared`. Bare
`--shared` means `group`; a value only takes the equals form
`--shared=<mode>`, because a separate value word would be
ambiguous with a repository argument:

```bash
hiji ./repo-a ./repo-b ./merged --shared
hiji --output ./merged ./repo-a ./repo-b --shared=0660
```

Modes are `false`, `true` (the same as `group`), `umask`,
`group`, `all`, `world` and `everybody` (both the same as
`all`), or a four-digit octal starting with `0`, such as
`0660`. An octal mode must keep read and write for the owner,
as git requires (`0400` is refused before anything is
written); `0000` behaves like `umask`, as in git. The mode is
recorded as `core.sharedRepository` in the merged
repository's config — `group` as `1`, `all` as `2`, an octal
mode as given with execute bits folded away by git (so
`0770` is recorded as `0660`), and nothing for `false` or
`umask` — so later git work in the result keeps the same
permissions.

Only the git directory is adjusted, including a separate git
directory (`--separate-git-dir`) and the root of a bare
repository (`--bare`); working-tree files keep their usual
permissions. `group` adds group read and write, with setgid
on folders; `all` also adds read for everyone else (and
execute on folders and executable files), without giving
everyone else write; an octal mode is exact, with folder
execute bits following the read bits; `false` and `umask`
keep the usual umask behaviour. Exact numbers therefore
follow git: at umask `022`, `group` makes `.git` `2775` and
`.git/HEAD` `664`, while `0660` makes them `2770` and `660`.
Template files copied with `--template` are clamped to the
requested mode — a template hook at `777` lands at `750`
under `--shared=0640` — and the template source folder is
never changed. Every companion flag keeps working
(`--bare`, `--no-checkout`, `--separate-git-dir`,
`--template`, `--description`, `--config`,
`--origin`/`--remote`, `--tag`), and explicit flags still
win over template files and over a
`--config core.sharedRepository=...` entry. On Windows the
mode is accepted and recorded, but unix permissions are not
applied and no ACL is changed; the summary says so.

In `--json` output the dry-run plan and the merge result
always carry a top-level `shared` field: the normalized
effective mode (`true` shows as `"group"`, `world` as
`"all"`, an octal mode exactly as given), or `null` without
the flag, when the usual umask behaviour is unchanged.
Repeating `--shared`, giving the value as a separate word
(`--shared group`), an unknown mode, and combining it with
`--verify` are refused with failure code `invalid_shared`
before anything is written. Verify a shared result without
the flag, as usual: `--verify` does not check permissions.

## Choose the reference storage format

Pass `--ref-format=<files|reftable>` to choose how the merged
repository stores its references, like `git init --ref-format`.
The value only takes the equals form, because a separate value
word would be ambiguous with a repository argument:

```bash
hiji ./repo-a ./repo-b ./merged --ref-format=reftable
hiji --output ./merged ./repo-a ./repo-b --ref-format=files
```

`files` keeps references as plain files under `.git/refs/` plus
`packed-refs`, the long-standing layout. `reftable` stores them
in git's binary reftable tables instead (`.git/reftable/`, or
`reftable/` at the root of a bare repository or in a separate
git directory), which stays compact and fast when a repository
carries very many references. The requested format is passed to
`git init --ref-format=<value>` exactly as given, and every
companion flag keeps working: `--bare`, `--separate-git-dir`,
`--no-checkout`, `--shared`, `--template`, `--description`,
`--config`, `--origin`/`--remote`, and `--tag` all apply as
usual, and the explicit flag wins over template files and
`--config` entries (`extensions.*` config keys are refused as
usual, and a template may not carry `refs/` or `reftable/`
entries of its own).

Reftable needs a recent enough git. When the git on the machine
cannot create the requested format, the merge fails with
failure code `ref_format_failed` and the half-made output is
cleaned up so the run can be repeated; hiji never silently
falls back to `files`. Older git tools may not be able to read
a reftable result at all, so only choose `reftable` when every
tool that will open the merged repository understands it.

In `--json` output the dry-run plan, the merge result, and
`--verify` always carry a top-level `ref_format` field, one of
`"files"`, `"reftable"`, or `"unknown"` — never `null`. A dry
run reports the planned output format: the `--ref-format`
value when given, otherwise the default format of the git on
that machine (`GIT_DEFAULT_REF_FORMAT`, then the
`init.defaultRefFormat` config, then git's usual `files`
default; an unrecognized default is reported as `"unknown"`,
not guessed). A merge reports the format read back from the
merged repository itself, and `--verify` reports the format
read from the repository being verified, so the field states
what is actually on disk rather than what was requested.
Each entry in `sources` likewise carries its own `ref_format`:
for a local source it is read from that repository's
`extensions.refstorage` config through git (a missing key
means the `files` default), while a remote source, which
cannot be checked locally, is reported as `"unknown"` rather
than guessed. A bundle carries no reference storage of its
own, so `--verify --bundle` reports `"unknown"` for the
bundle and its sources. Sources stored as reftable are read
through the local git and merged through git commands like any
other source, and may be mixed with `files` sources in one
merge; hiji never reads `.git/refs` or `packed-refs` directly.
The merged output keeps the local git default format unless
`--ref-format` is given, whatever format the sources use.
Reftable needs git 2.45 or newer: with an older git, which
cannot read reftable at all, a reftable source — or a reftable
repository given to `--verify` — is refused with failure code
`ref_format_unsupported` in merge, `--dry-run`, and `--verify`,
in text and JSON, before anything is written; update Git and
run again. [examples/ci-reftable.sh](examples/ci-reftable.sh)
proves the supported path end to end: it creates a real
reftable source with `git init --ref-format=reftable`, checks
the fixture really is reftable, then runs dry-run, merge, and
verify over a mixed reftable + `files` pair, checking each
stage's JSON with `jq`. A local source — or
the output of a `--verify` — whose `extensions.refstorage`
value is empty, duplicated, or anything other than `files` or
`reftable` is refused before anything is written with failure
code `invalid_ref_storage`, instead of being silently treated
as `files`; fix that config value and run again. In CI the
field can be checked directly, for example to require a
reftable result:

```yaml
- name: Check the hiji report uses reftable
  run: |
    hiji ./repo-a ./repo-b ./merged --ref-format=reftable --json > hiji-report.json
    jq -e '.ref_format == "reftable"' hiji-report.json
```

Repeating the flag,
the bare form (`--ref-format` with no value), a separate value
word (`--ref-format reftable`), any other value (including
empty or different capitalization such as `Reftable`), and
combining it with `--verify` are refused with failure code
`invalid_ref_format` before anything is written. Verify a
reftable result without the flag, as usual; `--verify` reads
the result with the local git, so it needs a git that
understands reftable for such a result.

## Attach notes to the merge commit

Pass `--note "<text>"` to attach a git note to the merge
commit. The flag is repeatable, and the equals form works
too:

```bash
hiji ./repo-a ./repo-b --output ./merged --note "catatan rilis" --json
hiji ./repo-a ./repo-b ./merged --note "catatan rilis" --note="kedua"
```

Every `--note` is one line and becomes its own paragraph, in
flag order, in a single git note on the merge commit at
`refs/notes/commits`. Exact duplicate notes collapse to one
paragraph, keeping the first occurrence. The note is attached
after the merge commit is created and before any `--tag`, and
it does not change the merge commit, its message, or its
trailers. Read it back with git itself:

```bash
git -C ./merged notes --ref refs/notes/commits show HEAD
```

The note commit follows the merge commit's committer identity
and date, like the `--tag` tagger, so `--committer` and
`--date` apply to it as well. Every companion flag keeps
working — `--bare`, `--separate-git-dir`, `--no-checkout`,
`--shared`, `--ref-format`, and `--template` — because the
notes ref lives in the resulting git directory. A branch push
does not carry the notes ref along, so push
`refs/notes/commits` separately when publishing the merged
repository.

Limits count after exact duplicates collapse: at most 16
notes, each at most 2000 characters, and 8000 characters in
total. An empty or whitespace-only note, control characters
(including newline and tab, so one `--note` is always one
line; use another `--note` for the next paragraph), and a
note starting with `Hiji-Source:` (any capitalization, after
leading spaces) are refused. Unicode, emoji, quotes, and
backslashes are kept as given, and text starting with a dash
uses the `--note=<text>` form, for example
`--note=-penting`.

In `--json` output the dry-run plan and the merge result
always carry a top-level `notes` field: the array of note
texts in flag order after duplicate collapse, or `[]` without
the flag, when no note is attached and the behaviour is
unchanged. The dry-run text summary names the note count when
notes are given, without writing anything. Refused notes and
combining `--note` with `--verify` fail with failure code
`invalid_note` before anything is checked or written, and a
git notes failure mid-merge fails with `note_failed` and
cleans the half-made output (and separate git directory) up
so the run can be repeated. Verify a result with notes
without the flag, as usual; `--verify` does not check or
require notes.

## Set the reflog message of the merge commit

Pass `--reflog-message "<text>"` to set the reflog message of
the merge commit entry on the output branch and `HEAD` in the
merged repository — the manual-git equivalent of setting
`GIT_REFLOG_ACTION` for the merge. The equals form works too,
and the flag may be given once only:

```bash
hiji ./repo-a ./repo-b --output ./merged --reflog-message "merge for release" --json
hiji ./repo-a ./repo-b ./merged --reflog-message="merge for release"
git -C ./merged reflog show --format=%gs HEAD
git -C ./merged reflog show --format=%gs main
```

Both reflogs then carry exactly that text as the merge commit
entry's message (`%gs`). The text is one line, at most 1024
characters after trimming; leading and trailing whitespace is
trimmed and the trimmed text is what is stored and shown.
Empty or whitespace-only text and control characters —
including newline, carriage return, and tab, so the message
is always a single reflog line — are refused. Unicode, emoji,
quotes, and backslashes are kept as given, and text starting
with a dash uses the `--reflog-message=<text>` form, for
example `--reflog-message=-penting`.

The explicit flag wins over a `GIT_REFLOG_ACTION` already set
in the environment. Only the merge commit reflog entry gets
this message: a `--tag` has no reflog entry of its own here
and a `--note` reflog keeps git's standard notes message, so
neither is claimed to carry the reflog message. Every
companion flag keeps working: with `--bare` the branch and
`HEAD` reflog entries are still created with this message
(without the flag a bare result keeps git's default of no
reflogs at all, and the flag does not persist
`core.logAllRefUpdates` into the result's config), with
`--separate-git-dir` the reflog lives in the separate git
directory, and `--tag` and `--note` still work. A reflog is
local to the merged repository and is not pushed with the
branch.

In `--json` output the dry-run plan and the merge result
always carry a top-level `reflog_message` field: the trimmed
text, or `null` without the flag. Without the flag the
behaviour is exactly as before, except that this
`reflog_message:null` field is added to merge and dry-run
JSON. The dry-run text summary names the planned message
when the flag is given, without writing anything. Refused
texts, repeating the flag, and combining it with `--verify`
fail with failure code `invalid_reflog_message` before
anything is checked or written, and a failure mid-merge
cleans the half-made output (and separate git directory) up
as usual, leaving no orphan reflog behind. Verify a result
with a reflog message without the flag, as usual; `--verify`
does not check the reflog.

## Limit remote history depth

Pass `--depth <n>` to limit how much history is fetched from
remote sources, like `git clone --depth`. The equals form works
too, and the flag may be given once only. `--depth 50` fetches
the newest 50 levels of history from each remote source head:

```bash
hiji https://example.com/repo-a.git https://example.com/repo-b.git --output ./merged --depth 50 --json
hiji https://example.com/repo-a.git ./repo-b ./merged --depth=50
hiji https://example.com/repo-a.git https://example.com/repo-b.git ./merged --depth 50 --dry-run
```

This is for runs that do not need the full history, such as a CI
job that only builds or checks the merged tree. Be clear about
what it means: the result of a depth-limited remote fetch is a
shallow repository and is **not** a complete history. Commits
older than the limit are not fetched and are simply not in the
merged repository, so `git log` stops at the shallow boundary.
No size or percentage saving is promised; how much is skipped
depends on the sources. A server may also refuse a push that
would publish the shallow boundary, so deepen the result from
the sources before publishing it as full history.

Only remote sources are limited. A local source is fetched in
full, is not cut, and is not turned shallow; hiji warns on
stderr that `--depth` does not apply to it, so a mixed merge of
one local and one remote source keeps the local history whole
and limits only the remote one. If a remote or protocol cannot
serve a shallow fetch, the merge fails clearly with the fetch
error and never silently falls back to fetching the full
history. When the limit is larger than a remote history, or
every source is local, nothing is actually cut and the result
is not shallow; the summary says so instead of claiming a
truncation that did not happen.

When the limit was actually applied to a remote fetch, the
merge commit records a `Hiji-Depth: <n>` trailer next to the
`Hiji-Source:` trailers. `--verify` reads that trailer and
reports the result honestly as shallow (`dangkal, depth <n>,
bukan riwayat utuh` — shallow, not complete history), per
source and in the headline, instead of claiming complete
history; the checks that still apply — merge-commit parents,
reachable fetched history, folder trees, moved sources, and
`git fsck --full` — run as usual, including under `--strict`.
A shallow output without a `Hiji-Depth:` trailer still fails
verification with `output_shallow`, exactly as before.
Verification itself never deepens the result: the fetched
history stays as shallow as it was merged.

In `--json` output the dry-run plan, the merge result, and the
verify result always carry a top-level `depth` field: the
positive integer when `--depth` was given (or, for verify, the
recorded trailer value), or `null` without the flag. Verify
JSON also marks each source with a `shallow` boolean (`null`
when the source could not be resolved). Without the flag the
behaviour is exactly as before, except that this `depth:null`
field is added to merge, dry-run, and verify JSON. The dry-run
text summary names the planned limit and says the planned
result is shallow, without writing anything. A missing,
non-numeric, zero, negative, fractional, or overflowing value
(the accepted range is 1 to 2147483647), repeating the flag,
and combining it with `--verify` fail with failure code
`invalid_depth` before anything is checked or written, and a
failure mid-merge cleans the half-made output up as usual.
Verify a depth result without the flag, as usual. Hiji has no
`--unshallow` flag, and combining `--depth` with `--unshallow`
is refused with `invalid_depth` because the two intents
contradict each other: to merge full history, deepen a shallow
source in the source repository first (`git fetch --unshallow`
there, see "If a source is a shallow clone" below), then merge
without `--depth`.

## Fetch remote sources as a partial clone

Pass `--filter <spec>` to fetch remote sources as a partial
clone, like `git clone --filter`. The equals form works too,
the flag may be given once only, and the same spec applies to
every remote source. Supported specs are exactly `blob:none`
(no blobs up front), `tree:0` (no trees or blobs up front),
and `blob:limit=<size>` (skip blobs larger than `<size>`, a
positive whole number with an optional `k`, `m`, or `g`
suffix):

```bash
hiji https://example.com/repo-a.git https://example.com/repo-b.git --output ./merged --filter=blob:none --json
hiji https://example.com/repo-a.git ./repo-b ./merged --filter blob:limit=1m
hiji https://example.com/repo-a.git https://example.com/repo-b.git ./merged --filter=blob:none --dry-run
```

Be honest about what it means: a filtered result is partial
and is **not** complete. Objects that were filtered out are
missing until something needs them, and then git fetches
them lazily from the promisor remote hiji records for each
filtered source (`hiji-promisor-<n>` in the result's local
config), so checkout and history browsing can need network
access to that source and can fail offline. No size or time
saving is promised. Only remote sources are filtered: a
local source is fetched in full, and hiji warns on stderr
that `--filter` does not apply to it. When the filter was
actually applied to a remote fetch, the merge commit records
a `Hiji-Filter: <spec>` trailer next to the `Hiji-Source:`
trailers, and `--verify` then reports the result honestly as
partial (`parsial, filter <spec>, bukan isi utuh`) instead of
claiming completeness. If a remote or protocol cannot serve
a filtered fetch, the merge fails clearly and never silently
falls back to a full fetch.

In `--json` output the dry-run plan, the merge result, and
the verify result always carry a top-level `filter` field:
the spec string when `--filter` was given (or, for verify,
when the `Hiji-Filter:` trailer is recorded), and `null`
without the flag. Without `--filter`, behaviour is exactly
as before, except that this `filter:null` field is present.
An unknown, empty, or repeated spec, and combining
`--filter` with `--verify`, fail with failure code
`invalid_filter` before anything is checked or written.
Verify a filtered result without the flag, as usual.

## Limit how long fetching a remote source may take

Pass `--timeout <seconds>` to give each remote source at most
that many seconds to be fetched, counted from when that
source's fetch starts, not a total across sources, so it stays
deterministic with `--jobs`. The equals form works too, the
flag may be given once only, and the value is a whole number
of seconds from 1 to 86400:

```bash
hiji https://example.com/repo-a.git https://example.com/repo-b.git --output ./merged --timeout 30 --json
hiji https://example.com/repo-a.git ./repo-b ./merged --timeout=60
hiji https://example.com/repo-a.git https://example.com/repo-b.git ./merged --timeout 30 --dry-run
```

Be honest about what it means: the timeout only aborts a
fetch that takes too long, naming the source and the limit in
the error; it does not make fetching faster and no time
saving is promised. The half-made output is cleaned up, and
hiji never silently retries without the limit. Only remote
sources are limited: a local source is fetched as usual, and
hiji warns on stderr that `--timeout` does not apply to it.
When the limit was actually applied to a remote fetch, the
merge commit records a `Hiji-Timeout: <seconds>` trailer
next to the `Hiji-Source:` trailers.

In `--json` output the dry-run plan and the merge result
always carry a top-level `timeout` field: the integer when
`--timeout` was given, and `null` without the flag. A fetch
that runs past the limit fails with failure code
`fetch_timeout`. A missing, non-numeric, zero, negative,
fractional, over-86400, or repeated value, and combining
`--timeout` with `--verify`, fail with failure code
`invalid_timeout` before anything is checked or written.
Verify a timeout result without the flag, as usual.

## Retry fetching a remote source that fails temporarily

Pass `--retry <n>` to retry fetching a remote source that
fails temporarily. The equals form works too, the flag may
be given once only, and `n` is a whole number from 0 to 5
meaning n extra attempts after the first, so `--retry 2`
tries at most three times in total and `--retry 0` is one
attempt exactly as without the flag:

```bash
hiji https://example.com/repo-a.git https://example.com/repo-b.git --output ./merged --retry 2 --json
hiji https://example.com/repo-a.git ./repo-b ./merged --retry=3
hiji https://example.com/repo-a.git https://example.com/repo-b.git ./merged --retry 2 --dry-run
```

Only temporary remote failures are retried (connection
dropped, temporary DNS failure, fetch timeout, server
error), with a rising wait of 1, 3, 7, 15, then 31 seconds
between attempts, one log line per retry on stderr so
stdout JSON stays pure; `--timeout` still limits each
attempt on its own. Failures that cannot succeed on a
retry (authentication refused, repository or branch not
found, shallow source) are never retried, and local
sources are never retried either: hiji warns on stderr
that `--retry` does not apply to them. Retrying does not
make fetching faster and no time saving is promised; if
every attempt fails, hiji fails naming the source and the
number of attempts, the half-made output is cleaned up,
and there is no fake success. The merged result is
identical to a merge that succeeded first time: same
parents, trailers, folders, and source order. When the
flag was applied to a remote source, the merge commit
records a `Hiji-Retry: <n>` trailer, including an explicit
0.

In `--json` output the dry-run plan and the merge result
always carry a top-level `retry` field: the integer when
`--retry` was given, and `null` without the flag; verify
JSON reads it back from the trailer. A missing,
non-numeric, negative, fractional, over-5, or repeated
value, and combining `--retry` with `--verify`, fail with
failure code `invalid_retry` before anything is checked or
written. Verify a retry result without the flag, as usual.

## Fetch remote sources over IPv4 or IPv6 only

Pass `--ipv4` (or `-4`) to fetch remote sources over IPv4
only, or `--ipv6` (or `-6`) for IPv6 only, like
`git fetch -4`/`-6`. Exactly one of the four forms may be
given, once only and without a value:

```bash
hiji https://example.com/repo-a.git https://example.com/repo-b.git --output ./merged --ipv4 --json
hiji https://example.com/repo-a.git ./repo-b ./merged -6
hiji https://example.com/repo-a.git https://example.com/repo-b.git ./merged --ipv4 --dry-run
```

The limit applies to every fetch of a remote source, and
also to resolving a remote source's branch and head before
fetching. `git ls-remote` does not accept `-4`/`-6`, so
hiji resolves those with a restricted fetch probe into a
temporary repository instead of an unrestricted
`ls-remote`; the probe is removed afterwards. `--timeout`,
`--retry`, and `--jobs` keep applying to each attempt and
source as usual, always with the same address family.

Be honest about what it means: the flag only restricts how
hiji itself fetches remote sources. It does not filter
repository contents, history, or addresses written inside a
repository, and it has no effect on local sources, which are
fetched as usual. When every source is local, hiji warns
once on stderr that the limit does not apply and carries
on. A proxy, an external transport, a redirect, an SSH or
credential helper, or lazy promisor fetching after a
`--filter` merge can still resolve or connect outside this
limit, so it is not an end-to-end guarantee about every
connection a tool might make later. If a remote has no
address in the chosen family, fetching it fails and hiji
never silently falls back to the other family; the
half-made output is cleaned up like other fetch failures.

When at least one remote source was actually fetched under
the limit, the merge commit records a `Hiji-IP-Version: 4`
or `Hiji-IP-Version: 6` trailer next to the `Hiji-Source:`
trailers; with only local sources no trailer is recorded.
In `--json` output the dry-run plan and the merge result
always carry a top-level `ip_version` field: the integer
`4` or `6` when the flag was given, and `null` without it.
Verify JSON always reports `ip_version:null`, because
verify does not fetch under this flag. Repeating the flag
(including the alias, such as `-4 --ipv4`), combining both
families, a value form such as `--ipv4=true` or `-4=1`, a
combined short form such as `-46`, and combining the flag
with `--verify` fail with failure code
`invalid_ip_version` before anything is checked or
written. Verify an `--ipv4`/`--ipv6` result without the
flag, as usual.

## Write a git bundle of the merged repository

Pass `--bundle <file>` to also write a git bundle of the
merged repository after the merge commit is created, so the
result can be moved or cloned without a server. The equals
form works too, and the flag may be given once only:

```bash
hiji ./repo-a ./repo-b ./merged --bundle ./merged.bundle
hiji ./repo-a ./repo-b ./merged --bundle=./merged.bundle --tag v1.0.0
git clone ./merged.bundle ./merged-clone
hiji --verify --bundle ./merged.bundle
```

The last command checks the bundle file directly, without a
manual clone first: it imports the bundle into a temporary
bare repository (no checkout, no network, no hooks, removed
afterwards) and proves the merge commit, its parents against
the `Hiji-Source:` trailers per source, the reachable history
of every source, whether each source folder matches or
changed, and `git fsck --full`. The bundle file is only read
and never changed, a symlink to it is followed, and a
relative path is resolved once from the folder hiji is
started in while summaries and JSON show it exactly as
given. One limit sits right here, not in a footnote: a
bundle only proves the Git objects inside it. Submodule
contents are not proven, because only the submodule commit
pointer (the gitlink) is recorded; verify detects and
reports those gitlink entries, but the submodule
repository still has to be fetched and checked on its
own. Git LFS objects are not proven
either, because the bundle carries the LFS pointer
files, not the large files behind them, so a passing fsck
does not mean the LFS objects are available. Symlink
targets are not proven either: verify detects and reports
symlinks in the bundle tree with the same `target_kind`
classification and target-string hash as folder verify
(see Limitations), but their targets are not followed or
checked, so a passing bundle does not mean those targets
exist or are safe to follow.

The bundle contains `HEAD`, the output branch, and the
`--tag` tag when one is made, with the full history behind
them, so a clone from the bundle reaches every source head
and passes `--verify` against the sources. Remotes, local
config, and the repository description do not travel in the
bundle. The destination must not exist yet, must not be a
folder or symlink, its parent folder must exist, and it must
not be inside the output folder, inside a local source, or
inside the `--template` folder.
The bundle path is not recorded in the merge commit message
or trailers, so a local path never leaks into the history.

Warning: a bundle is a copy of the repository history and
is not encrypted. Anyone who gets the file gets that
history, so treat the bundle like the repository itself.

In `--json` output the dry-run plan and the merge result
always carry a top-level `bundle` field: the path exactly
as given when `--bundle` was given, and `null` without the
flag. Folder-verify JSON reports `bundle:null`, because the
bundle is not recorded in the history; bundle-verify JSON
keeps the usual verify shape with `bundle` set to the path
exactly as given and `output:null`, and each source entry
carries folder, branch, and commit from the trailer with
`repo` and `moved` null, because the bundle does not record
where the sources live now. `--dry-run` records the planned
path and never creates the file. If writing the bundle
fails, the partial bundle file is removed and the half-made
output is cleaned up like other late failures, so the merge
can simply be repeated. A missing or repeated value and an
unusable destination fail with failure code
`invalid_bundle` before anything is checked or written.

Bundle verify takes no positional arguments and no
`--output`: `hiji --verify --bundle <file>`, with
`--strict`, `--quiet`, `--verbose`, `--color`,
`--progress`/`--no-progress`, and `--json` as usual.
Positional arguments, `--output`, `--dry-run`, and
`--nama`/`--branch` with this form fail with
`invalid_bundle`, and merge-only flags keep their usual
verify refusals. The result ref is `HEAD` when the bundle
carries one, otherwise its single branch, otherwise its
single tag, so a bundle holding only a tag still verifies.
A missing file fails with `bundle_not_found`, a file that
is not a git bundle (including a folder) with
`bundle_invalid`, a damaged or truncated bundle with
`bundle_corrupt`, a bundle that needs prerequisite commits
outside the file with `bundle_prerequisite_missing`, and a
sound bundle without `Hiji-Source:` trailers, such as one
made before trailers existed, with `trailer_missing`. None
of them passes partially, and the exit code is the same
non-zero as a failed folder verify. With `--strict`, a
source folder that changed after the merge fails with
`folder_changed` just like folder verify; whether a source
moved cannot be checked from a bundle alone. Passing proves
the bundle contents are consistent; it does not prove who
made the bundle, because the trailers are claims inside the
commit.

## Write a .tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz archive of the merged tree

Pass `--archive <file.tar>` to also write a plain `.tar`
archive of the merged file tree after the merge commit is
created, `--archive <file.tar.gz>` for the same archive
gzip-compressed, `--archive <file.tgz>` for that same
gzip-compressed tar under the shorter `.tgz` alias,
`--archive <file.zip>` for a `.zip` archive of the same
tree, `--archive <file.tar.xz>` for the same tar
XZ-compressed, `--archive <file.tar.zst>` for the same
tar Zstandard-compressed, `--archive <file.tar.bz2>`
for the same tar bzip2-compressed, or
`--archive <file.tar.lz4>` for the same tar
LZ4-compressed, `--archive <file.tar.br>`
for the same tar Brotli-compressed, or
`--archive <file.tar.lzma>` for the same tar compressed
in the legacy LZMA-Alone format (not the modern `.xz`
container renamed; available since 0.62.0, and older
versions refuse the ending), or
`--archive <file.tar.7z>` for the same tar inside a 7z
archive as a single `hiji.tar` entry (available since
0.63.0, and older versions refuse the ending), or
`--archive <file.tar.zpaq>` for the same tar inside a ZPAQ
archive (available since 0.64.0, and older versions refuse
the ending), or `--archive <file.tar.rz>` for the same tar
rzip-compressed (available since 0.65.0, and older versions
refuse the ending), or `--archive <file.tar.lzo>` for the
same tar LZO-compressed with `lzop` (available since
0.66.0, and older versions refuse the ending), or
`--archive <file.tar.lz>` for the same tar lzip-compressed
(available since 0.67.0, and older versions refuse the
ending), or `--archive <file.tar.lrz>` for the same tar
lrzip-compressed (available since 0.73.0, and older
versions refuse the ending), or `--archive <file.txz>` for that same
XZ-compressed tar under the shorter `.txz` alias — an
alias of `.tar.xz`, not a different format (available
since 0.68.0, and older versions refuse the ending), or
`--archive <file.tbz2>` for that same bzip2-compressed
tar under the shorter `.tbz2` alias — an alias of
`.tar.bz2`, not a different format (available since
0.69.0, and older versions refuse the ending), or
`--archive <file.tzst>` for that same
Zstandard-compressed tar under the shorter `.tzst`
alias — an alias of `.tar.zst`, not a different
format, and its bytes are not promised identical to a
`.tar.zst` run between runs or machines even for the
same tree (available since 0.70.0, and older versions
refuse the ending), or `--archive <file.tlz>` for that
same LZMA-Alone-compressed tar under the shorter `.tlz`
alias — an alias of `.tar.lzma`, not a different format,
and its bytes are not promised identical to a
`.tar.lzma` run between runs or machines even for the
same tree (available since 0.71.0, and older versions
refuse the ending), or `--archive <file.tbz>` for that
same bzip2-compressed tar under the older shorter `.tbz`
alias — an alias of `.tar.bz2`, exactly like `.tbz2`,
not a different format, and its bytes are not promised
identical to a `.tar.bz2` or `.tbz2` run between runs or
machines even for the same tree (available since
0.72.0, and older versions refuse the ending), for
sharing the final files without the `.git` folder.
Some recipient tools do not recognise the `.tbz`
ending automatically even though the contents are
the same tar+bzip2, so open it by forcing bzip2 (for
example `tar -tjf merged.tbz`), or choose `.tar.bz2`
for the most explicit name; renaming the file does
not change its format. The ending picks the format;
there is no format flag. The equals form works too, and the
flag may be given once only:

```bash
hiji --output hasil-gabungan --archive hasil-gabungan.tar repo-a repo-b
hiji repo-a repo-b merged --archive merged.tar.gz --json
gzip -t merged.tar.gz
tar -tzf merged.tar.gz
hiji repo-a repo-b merged --archive merged.tgz --json
tar -tzf merged.tgz
hiji --output hasil-gabungan --archive hasil-gabungan.zip repo-a repo-b
unzip -l hasil-gabungan.zip
hiji repo-a repo-b merged --archive merged.tar.xz --json
tar -tJf merged.tar.xz
hiji repo-a repo-b merged --archive merged.tar.zst --json
tar --zstd -tf merged.tar.zst
hiji repo-a repo-b merged --archive merged.tar.bz2 --json
tar -tjf merged.tar.bz2
hiji repo-a repo-b merged --archive merged.tar.lz4 --json
lz4 -dc merged.tar.lz4 | tar -tf -
hiji repo-a repo-b merged --archive merged.tar.br --json
brotli -dc merged.tar.br | tar -tf -
hiji repo-a repo-b merged --archive merged.tar.lzma --json
xz -dc merged.tar.lzma | tar -tf -
hiji repo-a repo-b merged --archive merged.tar.7z --json
7z t merged.tar.7z
7z x -so merged.tar.7z | tar -tf -
hiji repo-a repo-b merged --archive merged.tar.zpaq --json
zpaq list merged.tar.zpaq
hiji repo-a repo-b merged --archive merged.tar.rz --json
rzip -d - < merged.tar.rz | tar -tf -
hiji repo-a repo-b merged --archive merged.tar.lzo --json
lzop -dc merged.tar.lzo | tar -tf -
hiji repo-a repo-b merged --archive merged.tar.lz --json
lzip -dc merged.tar.lz | tar -tf -
hiji repo-a repo-b merged --archive merged.tar.lrz --json
lrzip -d -Q -o - merged.tar.lrz | tar -tf -
hiji repo-a repo-b merged --archive merged.txz --json
tar -tJf merged.txz
hiji repo-a repo-b merged --archive merged.tbz2 --json
tar -tjf merged.tbz2
hiji repo-a repo-b merged --archive merged.tzst --json
tar --zstd -tf merged.tzst
hiji repo-a repo-b merged --archive merged.tlz --json
xz --format=lzma -dc merged.tlz | tar -tf -
hiji repo-a repo-b merged --archive merged.tbz --json
tar -tjf merged.tbz
```

That command merges the repositories into `hasil-gabungan`,
then archives the file tree of the merge commit for sharing
without the `.git` folder. The archive holds no commit
history. The archive is a convenience snapshot of the merged
tree, not proof of source origin or authenticity, and it is
not encrypted; anyone who can read the file can read its
contents. Publish a checksum or signature through a trusted
channel if recipients need to verify integrity, and do not
include secrets in the archived tree. Unlike `--bundle`,
which carries the Git objects and the merged history for
cloning or checking with `--verify`, an archive is only a
snapshot of the final file tree and proves nothing about the
history or where the source repositories came from.

Archive endings are case-insensitive; `.ZIP`, `.Tar.Gz`,
and `.TGZ` are equivalent to their lower-case forms, and
so are `.TAR`, `.TAR.GZ`, `.tar.XZ`, `.tar.ZST`,
`.tar.BZ2`, `.tar.LZ4`, `.tar.BR`, `.tar.LZMA`,
`.tar.7Z`, `.tar.ZPAQ`, `.tar.RZ`, `.tar.LZO`, `.tar.LZ`, `.tar.LRZ`, `.TXZ`, `.TBZ2`, `.TZST`, `.TLZ`, and `.TBZ` for the
other endings. Only a file name ending in `.tar`,
`.tar.gz`, `.tgz`, `.zip`, `.tar.xz`, `.tar.zst`,
`.tar.bz2`, `.tar.lz4`, `.tar.br`, `.tar.lzma`, `.tar.7z`,
`.tar.zpaq`, `.tar.rz`, `.tar.lzo`, `.tar.lz`, `.tar.lrz`, `.txz`, `.tbz2`, `.tzst`, `.tlz`, or `.tbz` in any
capitalisation, with a name before that ending, is
accepted, and the file is written and reported exactly
as given, capitalisation included. Stacked endings such
as `.tar.tgz`, `.tgz.zip`, `.tar.gz.zip`, `.tar.gz.tgz`,
`.tar.xz.zip`, `.tar.zst.zip`, `.tar.xz.tgz`,
`.tar.zst.tgz`, `.tar.bz2.zip`, `.tar.bz2.tgz`,
`.tar.lz4.zip`, `.tar.lz4.tgz`, `.tar.br.zip`,
`.tar.br.tgz`, `.tar.lzma.zip`, `.tar.lzma.tgz`,
`.tar.7z.zip`, `.tar.7z.tgz`, `.tar.tar.7z`,
`.tar.zpaq.zip`, `.tar.zpaq.tgz`, `.tar.tar.zpaq`,
`.tar.rz.zip`, `.tar.rz.tgz`, `.tar.tar.rz`,
`.tar.lzo.zip`, `.tar.lzo.tgz`, `.tar.tar.lzo`,
`.tar.lz.zip`, `.tar.lz.tgz`, `.tar.tar.lz`,
`.tar.lrz.zip`, `.tar.lrz.tgz`, `.tar.tar.lrz`,
`.tar.lrz.txz`, `.tar.lrz.tbz2`, `.tar.lrz.tzst`,
`.tar.lrz.tlz`, `.tar.lrz.tbz`, `.tar.txz`, `.txz.zip`, `.txz.tgz`, `.txz.gz`,
`.tar.tbz2`, `.tbz2.zip`, `.tbz2.tgz`, `.tbz2.txz`,
`.tbz2.gz`, `.tar.tzst`, `.tzst.zip`, `.tzst.tgz`,
`.tzst.txz`, `.tzst.tbz2`, `.tzst.gz`, `.tar.tlz`,
`.tlz.zip`, `.tlz.tgz`, `.tlz.txz`, `.tlz.tbz2`,
`.tlz.tzst`, `.tlz.gz`, `.tar.tbz`, `.tbz.zip`,
`.tbz.tgz`, `.tbz.txz`, `.tbz.tbz2`, `.tbz.tzst`,
`.tbz.tlz`, and `.tbz.gz` (in
any capitalisation), `.zip.gz`,
`.gz` alone, `.xz`, `.zst`, `.bz2`, `.lz4`, `.br`,
`.lzma`, `.7z`, `.zpaq`, `.rz`, `.lzo`, `.lz`, or `.lrz` alone, `.zip.xz`, `.tar.xz.gz`, `.tar.bz2.gz`,
`.tar.lz4.gz`, `.tar.br.gz`, `.tar.lzma.gz`, `.tar.7z.gz`, `.tar.zpaq.gz`, `.tar.rz.gz`, `.tar.lzo.gz`, `.tar.lz.gz`, `.tar.lrz.gz`, any other ending, no ending, a trailing
dot or space after the ending, and a file named exactly
one of those endings or with only dots before it (such
as `.ZIP` or `..zip`) are refused with `invalid_archive`
before anything is written; there is no format flag. A `.tar.gz` archive holds exactly the same tar
as `.tar` would, gzip-compressed on the outside, so it is
usually smaller to share; no size or ratio is promised, and
the gzip bytes are not promised identical between runs or
git versions even for the same tree. A `.tgz` archive is
exactly that same gzip-compressed tar under a shorter name —
an alias, not a different format — and its bytes are
likewise not promised identical between runs or git
versions even for the same tree; only the entry paths,
contents, and prefix match a `.tar.gz` of the same tree.
A `.tar.xz` archive — and a `.txz` archive, which is
exactly that same XZ-compressed tar under a shorter
name, an alias and not a different format — and a
`.tar.bz2` archive — and a `.tbz2` or `.tbz` archive,
which is exactly that same bzip2-compressed tar under
a shorter name, an alias of `.tar.bz2` and not a
different format, whose bytes are likewise not promised identical
between runs or machines even for the same tree — and a
`.tar.zst` archive — and a `.tzst` archive, which is
exactly that same Zstandard-compressed tar under a
shorter name, an alias of `.tar.zst` and not a
different format, whose bytes are likewise not
promised identical between runs or machines even for
the same tree — and a `.tar.lz4`,
`.tar.br`, `.tar.lzma`, `.tar.7z`, `.tar.zpaq`,
`.tar.rz`, `.tar.lzo`, `.tar.lz`, or `.tar.lrz` archive likewise holds exactly
the same tar entries, contents, and prefix as the other
endings, with only the outer compression different; the
compressed bytes, size, and speed are not promised
identical or better between runs, machines, git versions,
or compressor versions even for the same tree. Choose
`.zip` for the widest built-in opener support, especially
on Windows, `.tar.zst` or `.tzst` when the recipient has Zstandard
tooling, `.tar.xz` or `.txz` when the recipient has XZ tooling,
`.tar.bz2`, `.tbz2`, or `.tbz` when the recipient has bzip2 tooling,
`.tar.lz4` when the recipient has LZ4 tooling,
`.tar.br` when the recipient has Brotli tooling,
`.tar.lzma` or `.tlz` when the recipient has an LZMA-capable
extractor, `.tar.7z` when the recipient has a
7z-compatible extractor, `.tar.zpaq` when the recipient
has a ZPAQ-compatible extractor, `.tar.rz` when the
recipient has rzip tooling, `.tar.lzo` when the
recipient has lzop tooling, `.tar.lz` when the
recipient has lzip tooling, and `.tar.lrz` when the
recipient has lrzip tooling — none of a `.tar.7z`,
`.tar.zpaq`, `.tar.rz`, `.tar.lzo`, `.tar.lz`, `.tar.lrz`, `.txz`,
`.tbz2`, `.tzst`, `.tlz`, or `.tbz` archive is promised
to open with
a built-in tar alone;
the actual size and speed depend on the contents and are
not promised. A `.zip` archive holds
the same entries with the same prefix, `export-ignore`, and
`export-subst` handling. The zip bytes are likewise not
promised identical between runs, git versions, or time
zones even for the same tree — only the entry paths,
contents, and prefix are the same. A `.zip` archive is only
a snapshot of the merged `HEAD` tree: it carries no `.git`
directory or Git history, is not encrypted, and by itself
does not prove where its contents came from or that they
were not modified afterward. Use a bundle when the
recipient needs the repository history; verify origin and
integrity through a trusted channel, checksum, or signature
separately. An empty merged tree, or one where
`export-ignore` removes every file, still produces a valid
archive; a `.zip` then holds only the prefix folder entry.
If the git on the machine does not support the `tar.gz`,
`tgz`, or `zip` archive format, the merge fails clearly
with `archive_format_unsupported` and never silently
falls back to another format under that name; use a
`.tar` name there instead. Git does not provide `tar.xz`,
`tar.zst`, `tar.bz2`, `tar.lz4`, `tar.br`, `tar.lzma`,
`tar.7z`, `tar.zpaq`, `tar.rz`, `tar.lzo`, `tar.lz`, or
`tar.lrz` archive formats by itself, so for those twelve
endings (and the `.txz` alias of
`.tar.xz`, the `.tbz2` and `.tbz` aliases of
`.tar.bz2`, the `.tzst` alias of `.tar.zst`, and the
`.tlz` alias of `.tar.lzma`) hiji uses the
`tar.xz`, `tar.zst`, `tar.bz2`, `tar.lz4`, `tar.br`,
`tar.lzma`, `tar.7z`, `tar.zpaq`, `tar.rz`, `tar.lzo`,
`tar.lz`, or `tar.lrz` format when
the local git provides one (a custom
`tar.<format>.command`, visible in `git archive --list`),
and otherwise pipes the same tar through the `xz`, `zstd`,
`bzip2`, `lz4`, `brotli`, or `xz` command when that tool
is on `PATH` (zstd with `ZSTD_CLEVEL` and
`ZSTD_NBTHREADS` cleared from its environment, so
nothing outside can change the level or thread count,
bzip2 at the pinned level 6, brotli at the
pinned quality 6, and for `.tar.lzma` xz at the pinned
`--format=lzma -6 --compress --stdout --threads=1` with
`XZ_DEFAULTS` and `XZ_OPT` cleared from its environment,
so nothing outside can change the format or limits; CI
that uses the `.tar.lzma` ending should pin hiji 0.62.0 or
newer and provide `xz` on `PATH`), or for `.tar.7z`
through the first of `7zz`, `7z`, or `7za` found on
`PATH`, run without a shell at the pinned arguments
`a -t7z -sihiji.tar -so -mx=6 -mmt=1 -mtm=off -y -bso0 -bsp0`
with the tar on stdin and the archive on stdout, so the
destination name and prefix never become tool arguments
(CI that uses the `.tar.7z` ending should pin hiji 0.63.0
or newer and provide a `7zz`, `7z`, or `7za` tool on
`PATH`), or for `.tar.zpaq` through the `zpaq` command
found on `PATH`, run without a shell at the pinned
arguments `add - - -method 3 -threads 1` with the tar on
stdin and the archive on stdout, so the destination name
and prefix never become tool arguments (CI that uses the
`.tar.zpaq` ending should pin hiji 0.64.0 or newer and
provide `zpaq` on `PATH`), or for `.tar.rz` through the
`rzip` command found on `PATH`, run without a shell at the
pinned arguments `-6 -` with the tar on stdin and the
archive on stdout and `RZIP` cleared from its environment,
so the destination name and prefix never become tool
arguments (CI that uses the `.tar.rz` ending should pin
hiji 0.65.0 or newer and provide `rzip` on `PATH`; rzip
itself was not available on the machine that added this
ending, so that path is covered by a controlled stub in
the test suite rather than a real rzip run), or for
`.tar.lzo` through the `lzop` command found on `PATH`, run
without a shell at the pinned arguments `-6 -c -` with the
tar on stdin and the archive on stdout and `LZOP` and
`LZOP_OPT` cleared from its environment, so the destination
name and prefix never become tool arguments (CI that uses
the `.tar.lzo` ending should pin hiji 0.66.0 or newer and
provide `lzop` on `PATH`; lzop itself was not available on
the machine that added this ending, so that path is
covered by a controlled stub in the test suite rather than
a real lzop run), or for `.tar.lz` through the `lzip`
command found on `PATH`, run without a shell at the pinned
arguments `-c -q -6` with the tar on stdin and the archive
on stdout and `LZIP` cleared from its environment, so the
destination name and prefix never become tool arguments
(CI that uses the `.tar.lz` ending should pin hiji 0.67.0
or newer and provide `lzip` on `PATH`; lzip itself was not
available on the machine that added this ending, so that
path is covered by a controlled stub in the test suite and
a labelled stub stage in the CI example rather than a real
lzip run), or for `.tar.lrz` through the `lrzip`
command found on `PATH`, run without a shell at the pinned
arguments `-Q -L 6 -p 1 -` with the tar on stdin and the
archive on stdout and `LRZIP` pinned to `NOCONFIG` in its
environment, so no `lrzip.conf` can change the level or
behaviour and the destination name and prefix never become
tool arguments (CI that uses the `.tar.lrz` ending should
pin hiji 0.73.0 or newer and provide `lrzip` on `PATH`;
lrzip itself was not available on the machine that added
this ending, so that path is covered by a controlled stub
in the test suite and a labelled stub stage in the CI
example rather than a real lrzip run). When neither
is available, the
merge fails with
`archive_format_unsupported` before the archive file is
created and never writes another format under that name;
install `xz`, `zstd`, `bzip2`, `lz4`, `brotli`, a
`7zz`/`7z`/`7za` tool, `zpaq`, `rzip`, `lzop`, `lzip`, or
`lrzip`, or use a
`.tar`
name
there instead. The archive is
made with `git archive` from the merge commit itself, so extracting it
gives the merged tree as of that commit, with entries under
a folder prefix by default: the output folder name plus
`/`, so `hasil-gabungan/repo-a/...` above. Pass
`--archive-prefix <prefix>` to choose a different prefix
such as `rilis/v1` (one trailing `/` is added when missing),
or `--archive-prefix=` for no prefix at all, with entries at
the top of the archive. An absolute prefix, a `..` or `.`
segment, an empty segment such as `a//b`, a backslash,
control characters, and a prefix that is `.git` or starts
with `.git/` are refused with `invalid_archive` before
anything is written, as are giving `--archive-prefix`
without `--archive`, repeating either flag, a missing
value, and combining either flag with `--verify`.

Add `--archive-sha256` together with `--archive` to also
write a companion checksum file next to the archive,
named by appending `.sha256` to the archive path exactly
as given, holding one standard `sha256sum` line
`<hex>  <archive file name only>` (two spaces, the file
name only, no folder), so the recipient can run
`sha256sum -c` from the archive folder and detect a
damaged or changed archive; the checksum only proves the
archive bytes match the companion, not who made either
file. `--archive-sha256` is available since 0.74.0, and
older versions refuse this flag as unknown before writing
anything, so pin hiji 0.74.0 or newer in CI that uses it:

```bash
hiji repo-a repo-b merged --archive merged.tar --archive-sha256 --json
sha256sum -c merged.tar.sha256
```

The flag takes no value and may be given once only, and
only together with `--archive`: giving it without
`--archive`, repeating it, giving it a value such as
`--archive-sha256=x`, and combining it with `--verify`
are refused with `invalid_archive_sha256` before anything
is written. The companion destination must not exist yet
— a file, a symlink including a broken one, or a folder
there is refused with `invalid_archive_sha256` before
anything is written, and an existing companion is never
overwritten or followed — and it must not be the same
file as the `--bundle` destination or sit inside the
output folder, the separate git directory, a local
source, or the `--template` folder. `--dry-run` shows the
planned companion path and never creates the archive or
the companion. If writing the companion fails partway,
the partial companion and the archive from that run are
removed and the half-made output is cleaned up like other
late failures, with failure code `archive_failed`, so the
merge can simply be repeated.

The `.gitattributes` rules in the merged tree are honoured
exactly as `git archive` honours them. A path marked
`export-ignore` is left out of the archive even though it
stays in the merged repository, and a file marked
`export-subst` has its format placeholders (such as
`$Format:%H$`) replaced with data from the merge commit, so
an archive is not always identical to the merged tree.
Submodule contents do not travel: a submodule entry is only
a gitlink pointing at a commit in another repository, and
the archive holds no files under that path. A symlink is
stored as a link with its target string and the target is
never followed, so whatever it points at is not included;
in a `.zip` opened on Windows a symlink is not guaranteed
to be recreated as a symlink and may become a plain text
file holding the target, so use a tar ending when
symlinks must be preserved. A Git LFS pointer file is stored as the small
pointer text itself, not the large file behind it.

The destination must not exist yet, must not be a folder or
symlink, its parent folder must exist, and it must not be
inside the output folder, inside the separate git
directory, inside a local source, or inside the
`--template` folder, and it must not be the same file as
the `--bundle` destination; anything else is refused with
`invalid_archive` before anything is written. A relative
path is resolved once from the folder hiji is started in,
and summaries and JSON show it exactly as given. The
archive path is not recorded in the merge commit message or
trailers, so a local path never leaks into the history.

In `--json` output the dry-run plan and the merge result
always carry a top-level `archive` field: the path exactly
as given, as a plain string, when `--archive` was given,
and `null` without the flag; there is no separate format
field, because the ending in the path already names it.
Merge and dry-run JSON also carry an `archive_sha256`
field: the companion path derived exactly from the
archive path as given when `--archive-sha256` was given,
and `null` without that flag. Verify JSON reports
`archive:null` and `archive_sha256:null`, because the
archive is not recorded in the history and both flags
are refused with `--verify`.
`--dry-run` shows the planned path and final prefix and
never creates the file. If writing the archive fails
partway, the partial archive file is removed and the
half-made output is cleaned up like other late failures,
with failure code `archive_failed`, so the merge can simply
be repeated. Verify a merged result without this flag, as
usual.

## Summarize the merged tree with --stat

Pass `--stat` to print a summary of the merged tree after a
successful merge: total files, inserted and deleted lines,
and binary files, plus the same numbers per source folder,
in input order:

```bash
hiji repo-a repo-b merged --stat --json
```

The same flag also works with `--verify`, so one CI step
proves the merge and reports the size of the same tree:

```bash
hiji --verify --stat --json merged repo-a repo-b
```

In verify mode the summary is counted from the tree of the
merge commit being verified — the commit the
`Hiji-Source:` trailers and parents prove — never from a
fresh re-merge and never from the current source trees, so
sources that moved or were deleted afterwards do not change
the numbers. An older result without trailers is counted
from the commit that was checked and labelled
`head_unproven` instead of being called a verified merge
commit; trailers whose parents do not match are labelled
`trailer_unproven`. Text output prints the verify verdict
first, then the evidence, then the labelled summary last,
so a large tree can never be misread as the verdict.

`--stat` compares the merged tree with the empty tree
(`basis: empty_tree`), so its totals and per-folder figures
describe the whole resulting tree, not additions or changes
relative to any source repository. Identical statistics can
come from different contents, and `--stat` by itself does
not prove which sources were used, that the merge is
complete, or where the contents originated.

Because the basis is the empty tree, deletions are always
0 and insertions are the text lines present in the merged
tree, and no source is favoured as the baseline. A binary
file counts as one file with 0 lines. An empty source
folder reports 0 files and still appears in source order,
and an empty merged tree reports a valid zero summary; a
file that only `export-ignore` excludes from archives is
still in the tree and still counted.

The count is taken from the commit object itself with
pinned git settings (`core.autocrlf=false`,
`core.eol=lf`, `diff.algorithm=myers`,
`diff.indentHeuristic=false`, and
`git diff --numstat -z --no-renames --no-ext-diff
--no-textconv`), without any external diff driver or
textconv and ignoring system/global git config and
attributes, so the same tree gives the same numbers on any
machine.

In `--json` output the result carries a top-level `stat`
object of the same shape in merge and verify modes:
`{"basis":"empty_tree","tree_commit":sha,
"tree_source":"merge_commit"|"verified_merge"|
"head_unproven"|"trailer_unproven",
"total":{"files":N,"insertions":N,"deletions":0,
"binary_files":N},"per_source":[{"folder":name,
"files":N,"insertions":N,"deletions":0,
"binary_files":N}],"warnings":[]}`. Without the flag every
JSON form (merge, dry-run, verify, and failures) carries
`stat:null` instead, and behaviour is exactly as before.
With `--dry-run` nothing is written and no numbers are
invented: the text plan shows a planned stat line and the
JSON carries `stat:null` with `dry_run:true`, because the
merged tree does not exist yet, and no counting failure can
arise there. `--quiet` still prints the stat lines; only
the rest of the human summary is suppressed, and a counting
failure still reaches stderr (see below). `--stat`
combines freely with `--json` and `--verbose`, and with
`--bundle` and `--archive` in merge mode.

If verify fails but the tree can still be read — a missing
folder, unreachable history, a failed `git fsck` — the
summary is still shown in text and JSON, and the exit code
stays the verify failure; a good summary never covers a
failed verdict. When no tree can be read at all (missing
output, not a repository, no commits), `stat` stays `null`
rather than a fake zero.

If counting itself fails, the summary that was explicitly
requested has failed, so the command exits 1 even when the
merge or the verify itself succeeded. This is a behaviour
change in 0.56.0: a counting failure used to be a warning
with exit 0, which let CI pass without the numbers it had
asked for. Now JSON reports `ok:false` with a `failures`
entry coded `stat_failed` in verify mode
(`stat_failed_after_merge` after a merge), while the `stat`
object keeps its shape with `total:null`, an empty
`per_source`, and that code in `warnings`; no partial
numbers are presented as the tree size. The merged result
is left exactly as committed — companions written with
`--bundle` and `--archive` are kept too — and the merge
commit hash is reported as usual, so repeating the merge
is never needed just for the numbers; use the failure code
to tell a counting failure apart from a merge or verify
failure. Text prints the merge or verify verdict first and
the stat failure after it, on stderr, and `--quiet` still
shows that failure on stderr. When verify itself also
fails, both failures are reported, the verify failure
first, and the exit code stays the verify failure. Without
`--stat`, and in `--dry-run`, nothing changes: `stat` is
`null` and no counting failure can arise. An empty merged
tree still reports a valid zero summary, not a failure.

`--stat` is given once only and without a value;
`--stat=<anything>` and repeating it are refused with
`invalid_stat` before anything is checked or written.
`--verify --stat --dry-run` is refused with
`invalid_verify_dry_run` (a dry run simulates a new merge;
verify reads an existing result), `--verify --stat
--archive <file>` with `invalid_archive`, and `--verify
--bundle <file> --stat` with `invalid_bundle`; verify a
bundle without `--stat`, or verify the merged folder with
`--stat` for proof plus summary in one run.

## Fetch sources in parallel

Pass `--jobs <n>` to fetch or copy the sources in parallel, at
most `n` at a time. The equals form works too, the flag may be
given once only, and `n` is a whole number from 1 to 16:

```bash
hiji --output ./merged ./repo-a ./repo-b ./repo-c ./repo-d --jobs 4 --json
hiji ./repo-a ./repo-b ./merged --jobs=2
hiji --output ./merged ./repo-a ./repo-b --jobs 4 --dry-run
hiji --verify ./merged ./repo-a ./repo-b --json
```

The default is `--jobs 1`: one source at a time, exactly the
behaviour from before this flag existed. With a higher number,
up to that many sources are fetched at once, each into its own
temporary staging repository inside the output git directory,
and then imported into the output in the order the sources
were given. The staging copies are removed before the merge
finishes. The merged result is identical whatever the number
is: merge-commit parents, `Hiji-Source:` trailers, folders,
and message order all follow the input order, never the order
the sources finished in, so `--jobs 4` and `--jobs 1` produce
the same merge (with the same `--date`, even the same merge
commit).

Be honest about the limits: parallel fetching mainly helps
when several remote sources are slow to reach. Local sources
may not get any faster — the staging copy is extra work — and
no time saving is promised. A parallel merge also needs
temporary disk space for the staging copies on top of the
result itself. If one source fails, the error names that
source, the half-made output is cleaned up as usual, and the
exit code is non-zero; there is no partial or fake success.
`--depth`, `--bare`, `--separate-git-dir`, `--no-checkout`,
and the other companion flags keep working with `--jobs`,
including the shallow boundary a depth-limited remote fetch
records.

`--dry-run` is fine with `--jobs`: the plan names the number
and fetches nothing. In `--json` output the dry-run plan and
the merge result always carry a top-level `jobs` integer —
the given number, or `1` without the flag — and stdout stays
one pure JSON object; `--verbose` diagnostics stay on stderr
and name the jobs count there. A missing, non-numeric, zero,
negative, fractional, or over-16 value, repeating the flag,
and combining it with `--verify` fail with failure code
`invalid_jobs` before anything is checked or written.
Verify a parallel merge result without the flag, as usual.

Relative source and output paths are resolved from the folder
hiji is started in, whatever the `--jobs` value: for example,
running `hiji ../repo-a ../repo-b merged --jobs 2` from a
neighbouring folder merges those two sources into `./merged`.
The output path is shown in summaries and in the JSON `output`
field exactly as given, not rewritten to an absolute path.

The same rule covers the file and folder arguments: relative
paths supplied to `--message-file`, `--message-template`,
`--template`, `--bundle`, `--archive`, and `--separate-git-dir` are resolved
from the current working directory where `hiji` is invoked, not
from a source repository or the output directory, including
when `--jobs` is greater than 1. JSON output and the human
summary preserve each of those path arguments in its original
form. For example, from a neighbouring folder,
`hiji ../repo-a ../repo-b merged --jobs 2 --message-file notes/message.txt --json`
reads `notes/message.txt` under the invocation folder and
reports it as `notes/message.txt`. A symlink given to
`--message-file` or `--message-template` is followed and the
file is read once before anything is written; `--template`
and the `--bundle` and `--archive` destinations keep refusing
symlinks, as
described in their sections.

## Quiet output

Pass `--quiet` (or `-q`) to suppress the human success summary,
like `git commit --quiet`, for scripts and CI that do not use
`--json`:

```bash
hiji --output ./merged ./repo-a ./repo-b --quiet
hiji -q ./repo-a ./repo-b ./merged
hiji --verify ./merged ./repo-a ./repo-b --quiet
hiji --output ./merged ./repo-a ./repo-b --dry-run -q
```

A successful merge, `--dry-run`, or `--verify` then prints
nothing on stdout (zero bytes) and exits 0. Errors are never
suppressed: the message still goes to stderr and the exit code
is the same as without the flag, so a failed merge or verify
stays visible. Combining `--quiet` with `--verify` or
`--dry-run` is fine. Once only and without a value:
`--quiet=<anything>`, `-q<anything>`, and repeating the flag
are refused with `invalid_quiet` before anything is written,
and combining it with `--json` is refused with
`invalid_quiet_json` (a wrongly shaped quiet is reported
first). The JSON schema is unchanged and carries no `quiet`
field; pick quiet human output or one JSON object.

## Verbose output

Pass `--verbose` (or `-v`) to print extra diagnostics to
stderr only, while stdout stays exactly the same as without
the flag, human text and JSON alike:

```bash
hiji --output ./merged ./repo-a ./repo-b --verbose
hiji -v ./repo-a ./repo-b ./merged
hiji --output ./merged ./repo-a ./repo-b --verbose --json
hiji --verify ./merged ./repo-a ./repo-b --verbose
hiji --output ./merged ./repo-a ./repo-b --dry-run --verbose
```

The diagnostics are one `verbose: ` line each on stderr: the
output folder, then per source its repository, folder,
branch, head commit, and commit count, then the merge
commit. A `--dry-run` instead states the plan and clearly
says nothing will be written, with the merge commit reported
as not created; a `--verify` ends with the checks that
passed (reference, reachable history, folders checked, merge
commit parents, and `git fsck`), or names the failed checks
when verification fails. A commit count that is honestly
unknown (a remote source in a dry run, which never fetches)
is reported as `unknown`, never guessed, and an empty source
is `commit=empty commits=0`.

Combining `--verbose` with `--json`, `--verify`, or
`--dry-run` is fine: stdout stays one pure JSON object and
the JSON schema is unchanged, with no `verbose` field.
Once only and without a value: `--verbose=<anything>`,
`-v<anything>`, and repeating the flag are refused with
`invalid_verbose` before anything is written, and combining
it with `--quiet`/`-q`, including the combined `-vq` and
`-qv`, is refused with `invalid_verbose_quiet` (a wrongly
shaped verbose is reported first). A refused verbose flag
prints no diagnostics of its own, errors still go to stderr
with the same exit code as without the flag, and verbose
never claims success for work that did not finish.

## Colour output

Pass `--color` to colour the human output labels, like
`git --color`. Bare `--color` means `--color=always`;
`--color=never` never colours; the default `--color=auto`
colours only when the destination is a terminal, with stdout
(the summary) and stderr (verbose diagnostics and errors)
judged separately. `NO_COLOR` set to any value, including
empty, or `TERM=dumb` switches `auto` off, while
`--color=always` wins over both. A separate value word is not
taken: write `--color=always`, not `--color always`.

```bash
hiji --output ./merged ./repo-a ./repo-b --color
hiji --output ./merged ./repo-a ./repo-b --color=always
hiji --output ./merged ./repo-a ./repo-b --color=never
hiji --verify ./merged ./repo-a ./repo-b --color=always
hiji --output ./merged ./repo-a ./repo-b --dry-run --color=never
hiji --output ./merged ./repo-a ./repo-b --verbose --color=always
hiji --output ./merged ./repo-a ./repo-b --quiet --color=always
```

Only mode/status/error labels are coloured: the success word,
`Dry run`, the verify pass/fail header, the `verbose:` prefix,
and the error prefix. Paths, names, hashes, and values stay
plain, every colour is closed with a reset before the data
after it, and failure codes such as `invalid_color` stay plain
machine-searchable text. With `--json`, stdout stays one pure
JSON object with no ANSI codes and no `color` field, while
verbose diagnostics on stderr follow the stderr colour
decision. Combining `--color` with `--quiet`, `--verbose`,
`--verify`, or `--dry-run` is fine: `--quiet` still suppresses
the summary, and a quiet failure's error on stderr can still
be coloured. Once only: any other value (including empty or
different capitalization) and repeating the flag are refused
with `invalid_color` before anything is written. When several
of `--color`, `--quiet`, and `--verbose` are wrongly shaped,
the first malformed token is reported; conflicts such as
`--verbose` with `--quiet` are reported only after the shapes
are fine. Without the flag and not on a terminal, the output
is exactly as before, byte for byte.

## Progress output

Pass `--progress` to show plain stage progress lines on
stderr, like `git --progress`, or `--no-progress` to never
show them, like `git --no-progress`:

```bash
hiji --output ./merged ./repo-a ./repo-b --progress
hiji --output ./merged ./repo-a ./repo-b --no-progress
hiji --output ./merged ./repo-a ./repo-b --progress --json
hiji --verify ./merged ./repo-a ./repo-b --progress
hiji --output ./merged ./repo-a ./repo-b --dry-run --progress
hiji --output ./merged ./repo-a ./repo-b --no-progress --quiet
```

Without either flag, progress shows only when stderr is a
terminal and `--quiet` is not given; `--progress` forces it
even when stderr is a file or pipe, and `--no-progress`
switches it off on a terminal and to a file alike. Without
a flag and with stderr redirected, the output is exactly as
before, byte for byte. Each stage is one plain line on
stderr only, in the form `hiji: progress <stage>/<total>
<label>`, with no ANSI codes and no carriage returns, even
with `--color=always`. A merge reports `validating inputs`,
`initializing output repository`, `fetching sources`,
`creating merge commit`, `finishing output`, and `done`
(6 stages); `--verify` reports `validating inputs`,
`checking output repository`, `resolving sources`,
`checking folders and merge commit`,
`checking object integrity`, and `done` (6 stages); a
`--dry-run` reports `validating inputs (dry-run)`,
`planning merge (dry-run)`, and
`done (dry-run, nothing written)` (3 stages). The final
`done` line appears only on success: a failure leaves the
error as the last line, with no fake `done`, and an early
failure prints no progress at all. Stdout is unchanged,
human text and JSON alike, exit codes are unchanged, and
the JSON schema is unchanged with no `progress` field, so
combining either flag with `--json`, `--verbose`,
`--color`, `--verify`, or `--dry-run` is fine. Each flag
is once only and without a value: `--progress=<anything>`,
`--no-progress=<anything>`, repeating either flag, and
combining `--progress` with `--no-progress` are refused
with `invalid_progress` before anything is written, and
combining `--progress` with `--quiet`/`-q` is refused with
`invalid_progress_quiet` (a wrongly shaped flag is reported
first; `--no-progress` with `--quiet` is fine). With
`--json`, an early failure still prints one pure JSON
object with the usual `failures` code on stdout and
nothing on stderr.

## Shell completion

Print a completion script for your shell to stdout:

```bash
hiji --completion bash
hiji --completion zsh
hiji --completion fish
```

The shell name is exactly `bash`, `zsh`, or `fish`, in lower case
(the equals form `hiji --completion=bash` works too). The flag
stands alone: combining it with any other flag or argument —
including `--json`, `--verify`, or `--dry-run` — or naming any
other shell is refused with `invalid_completion`, a non-zero exit
code, and nothing on stdout. It needs no repository and no `git`,
reads no config, and writes no file; redirect stdout to a file
yourself to install the script. The script is deterministic (the
same bytes every run) and covers every official flag, including
repeatable flags and flags that take a value, with the fixed value
choices where a flag has them (for example the shell names after
`--completion` itself). After `--archive`, only `.tar`, `.tar.gz`,
`.tgz`, `.zip`, `.tar.xz`, `.tar.zst`, `.tar.bz2`,
`.tar.lz4`, `.tar.br`, `.tar.lzma`, `.tar.7z`, `.tar.zpaq`,
`.tar.rz`, `.tar.lzo`, `.tar.lz`, `.tar.lrz`, `.txz`, `.tbz2`, `.tzst`, `.tlz`, and `.tbz` files
are suggested, in any capitalisation (folders still are, for
navigation), matching the endings the flag accepts.

Install it per shell — the exact configuration locations differ
between systems and setups, so adjust the paths to yours:

Bash: save the script and source it from your shell startup file:

```bash
hiji --completion bash > hiji.bash
source hiji.bash
```

Zsh: save it as `_hiji` in a directory on your `fpath`, then start
a new shell (or rerun `compinit`):

```zsh
hiji --completion zsh > _hiji
# move _hiji into a directory listed in $fpath
```

Fish: save it where fish loads completions from, for example:

```fish
hiji --completion fish > ~/.config/fish/completions/hiji.fish
```

These examples are the common locations, not a promise for every
platform or configuration; if completion does not appear, check
where your shell actually loads completion scripts from.

## Manual page

Print the manual page (roff source, `hiji.1`) to stdout:

```bash
hiji --man
hiji --man > hiji.1
```

The flag stands alone: combining it with any other flag or
argument — including `--json`, `--verify`, `--dry-run`, or
`--completion` — repeating it, or giving it a value
(`--man=<anything>`) is refused with `invalid_man`, a non-zero
exit code, and nothing on stdout. It needs no repository and no
`git`, reads no config, and writes no file; the page is
deterministic (the same bytes every run for the same version)
and its OPTIONS list is generated from the same official flag
table as `--help` and the completion scripts, so it cannot drift
from them.

To install it, save the page into a `man1` directory yourself.
For example, on Linux or macOS, if `~/.local/share/man` is on
your `MANPATH` (check with `manpath` or `echo $MANPATH`):

```bash
mkdir -p ~/.local/share/man/man1
hiji --man > ~/.local/share/man/man1/hiji.1
man hiji
```

Placement, directory permissions, and `MANPATH` are up to your
system: hiji does not install the page for you, and redirecting
over an existing `hiji.1` replaces that file. Windows has no
built-in `man` command, so there the saved `hiji.1` is only
useful inside an environment that provides one, such as WSL,
Git Bash, or MSYS2; you can also read the roff source as plain
text, or use `hiji --help` instead.

## Verify a merge

Check that a merged repository still holds every source history and
folder, instead of trusting the merge blindly:

```bash
hiji --verify <output-folder> <repo-1> <repo-2> [repo-3 ...] \
  [--nama <folder>]... [--branch <branch>]... [--stat]
hiji --verify --bundle <file>
```

The second form checks a bundle file directly, without a
manual clone; see "Write a git bundle of the merged
repository" above for its contract and failure codes.

Verify reports, per source, the branch, commit count, whether the
source history is reachable from the output HEAD, and whether the
source folder matches the source tree exactly or changed after the
merge (changed folders are reported, not failed; an empty source
legitimately has no folder). It also looks for the merge commit whose
parents are exactly the source heads, and runs `git fsck --full` on
the output so corrupt or missing objects fail verification instead
of passing on reachable history alone (dangling objects, which are
normal after fetches, do not fail it). Passing verify means the
merged histories, folders, and Git objects are intact; it does not
cover submodule contents, which live outside the repository, the
Git LFS objects behind any pointer files in the merged tree, or
symlink targets: verify detects and reports submodule entries
(gitlinks), Git LFS pointer files, and symlinks in the merged
tree (a text warning, with aggregate symlink counts per
target kind, and the JSON `submodules`, `lfs_pointers`, and
`symlinks` fields below)
because those contents and objects are not downloaded or
checked and symlink targets are not followed, so a passing
verify is not proof the submodule contents or the LFS objects
are available or intact, or that symlink targets exist or are
safe to follow (see Limitations). The exit code is non-zero when anything is missing, so it can gate a script or CI step. Temporary
refs used during verification are removed afterwards.

For scripts and CI, add `--json` to `--verify` to get one JSON
object on stdout instead of text: `ok`, the `output`, whether the
reference was the merge trailers or the current source heads, the
merge commit, fsck integrity, one entry per source (folder, repo,
branch, commit, commit count, reachable, folder status
`match`/`changed`/`missing`/`empty`, whether the source moved, and
per-source status), and `failures` with stable machine-readable
codes such as `folder_missing`, `history_unreachable`,
`merge_commit_not_found`, `fsck_failed`, `output_shallow`,
`trailer_unknown_object`, and `source_unavailable`. Verify JSON
also always carries `lfs_pointers` (`count`, up to 100 `paths` in
sorted order, `pointers` with each `path`, `oid`, `size`, and
`verification: "not_verified"`, `truncated`, and `scan_complete`)
and `invalid_lfs_pointers` for files with the exact Git LFS
pointer header but a broken `oid` or `size`, which fail verify
with code `invalid_lfs_pointer` with or without `--strict`. Verify
JSON also always carries `submodules`, an array with up to 100
entries for submodule gitlinks in the merged tree (`path`, the
`commit` the gitlink points at, and
`verification: "not_verified"`),
sorted by path and empty (`[]`) when there are none; it is
separate from `lfs_pointers`, and a gitlink is reported whether
or not a `.gitmodules` file describes it. Verify JSON also
always carries `symlinks`, an array of objects for the
symlinks in the merged tree, sorted by path and empty (`[]`)
when there are none; it is separate from `submodules` and
`lfs_pointers`. Each entry carries the symlink `path`, a
`target_kind` (`relative_inside`, `relative_outside`,
`absolute`, `broken_or_missing`, or `unreadable`), and
`target_sha256`, the SHA-256 of the exact target string
stored in the tree (`null` when that target blob cannot be
read). The classification is lexical, worked out from the
target string and the symlink's folder in the merged tree
without following the target or touching the filesystem
outside the tree, and the raw target itself is never shown,
so a local target path does not leak into the report. The
human text form shows only aggregate counts per
`target_kind`, with no raw targets, hashes, or entry list.
Each of these lists — `lfs_pointers`, `invalid_lfs_pointers`,
`submodules`, and `symlinks` — shows at most the first 100
entries in sorted path order, per category, so one large
category does not hide another. The full total is always
reported separately: JSON carries `lfs_pointers_total`,
`invalid_lfs_pointers_total`, `submodules_total`, and
`symlinks_total`, each with a matching `*_truncated` boolean
that is `true` only when the total exceeds the 100 shown
(exactly 100 entries is not truncated, and an empty category
reports total `0` with `*_truncated: false`). The text form
carries a summary line per non-empty category with the total,
how many are shown, and how many were left out of the list.
The limit only bounds the report: `--strict` failures and
`invalid_lfs_pointer` failures still come from the full scan,
even when the entries behind them fall beyond the 100 shown,
and an incomplete scan is reported separately from truncation.
Bundle verify applies the same limit, totals, and summary
lines as folder verify for the same tree.
`target_sha256` is only a marker for comparing whether two
reports point at the same target string; it is not proof
the target exists, can be read, or is safe, and it is not a
hash of the destination file's contents. Bundle verify
reports the same `symlinks` entries as folder verify for
the same tree. An empty source
is reported as status `empty`, not a failure. The exit code is the
same as text mode, and failures before verification can even start
(missing output, not a repository) still print one JSON object.
Message text and field order are not part of the contract; unknown
fields should be ignored. `--json` applies to the merge itself,
`--dry-run`, and `--verify`: a merge with `--json` prints one JSON
object with `ok`, the `output`, the `merge_commit`, one entry per
source (folder, repo, branch, commit, commit count), and
`failures`. A failed merge prints the same shape with
`"ok":false`, `"merge_commit":null`, empty `sources`, and coded
failures such as `output_not_empty`, `duplicate_source`,
`branch_not_found`, `source_unavailable`, `shallow_source`, and
`merge_failed`; a failure halfway still cleans the output up, and
the exit code is non-zero. Without `--json` the merge summary
stays human text, unchanged.

```bash
hiji --verify ./merged ./repo-a ./repo-b --json | jq -e '.ok == true'
hiji --verify ./merged ./repo-a ./repo-b --json | jq -e '.ok == true and (.submodules | length) == 0'
hiji --verify ./merged ./repo-a ./repo-b --json | jq -e '.ok == true and (.symlinks | length) == 0'
```

Add `--stat` to `--verify` for proof plus tree size in one
run, `hiji --verify --stat --json merged repo-a repo-b`:
the JSON gains the same top-level `stat` object as merge
mode (`basis: empty_tree`, total and per-folder figures in
source order, `tree_commit` and `tree_source` naming the
commit whose tree was counted), and text prints the
verdict first, the evidence, then the summary. Without
`--stat`, verify JSON carries `stat:null` as before. A
failed verify still shows the summary when the tree can be
read and keeps its failure exit code, and a counting
failure on its own exits 1 with code `stat_failed` while
the verdict is kept; see "Summarize the
merged tree with --stat" above for the full contract,
including why the numbers alone prove neither origin nor
completeness.

Add `--strict` to `--verify` when CI should fail on drift, not just
report it: a folder that changed after the merge fails with
`folder_changed`, a source that moved since the merge fails with
`source_moved`, and a merge without `Hiji-Source:` trailers fails
with `trailer_missing` because drift cannot be proven either way.
Strict also fails with `lfs_pointer_unverified` when the merged
tree contains Git LFS pointer files, because their objects are
not verified here, with `submodule_gitlink_unverified` when
the merged tree contains submodule entries (gitlinks), because
their contents are not verified here, and with
`symlink_unverified` when the merged tree contains symlinks,
because their targets are not followed or verified here;
without `--strict` the same findings are only warnings. A
healthy repository that uses Git LFS, submodules, or symlinks
therefore fails strict verify on purpose, until its LFS
objects and submodule contents are fetched and checked
separately and its symlinks are reviewed by hand. An empty source still passes in strict mode (it is a legitimate
state, reported as status `empty`), existing failure codes keep
their meaning, and `--strict` without `--verify` is refused with
`invalid_strict` before anything is checked. Verify JSON always
carries a top-level `strict` boolean, `false` without the flag.

```bash
hiji --output ./merged ./repo-a ./repo-b --json > gabung.json
jq -e '.ok == true' gabung.json > /dev/null
hiji --verify --strict ./merged ./repo-a ./repo-b --json > verify.json
jq -e '.ok == true and .strict == true' verify.json > /dev/null
```

The merge commit records where it came from: one
`Hiji-Source: <folder> <branch> <head-sha>` trailer per source
(`empty` instead of a head sha for a source merged empty with
`--log`).
Verify uses those trailers as its reference, so a source repository
that moved on after the merge is reported as moved instead of
failing the check, and a trailer pointing at an object that is not
in the output fails. Merges made before trailers existed are
checked against the current source heads, as before. A shallow
output repository fails verification, because its history is
cut — unless the merge commit carries a `Hiji-Depth:` trailer
from a `--depth` merge, in which case verify reports the
result honestly as shallow instead of claiming complete
history (see "Limit remote history depth" above).

## Features

- Sources can be local paths or git URLs.
- `--from <folder>` merges every git repository directly inside one folder in a single run, in folder-name order, each landing in a folder named after its repository; plain folders and files are ignored, repositories nested deeper are not picked up, fewer than two repositories or a missing folder is refused with `invalid_from`, the same repository twice (symlink or second worktree) with `duplicate_source`, an output folder inside the source folder with `output_inside_source`, two repositories whose destination folder names differ only in capitalisation or are the same after full Unicode case folding (such as `straße` beside `STRASSE`, or Greek final sigma `ς` beside `σ`; full case folding since 0.86.0) with `path_case_collision`, two repositories whose destination folder names are the same after Unicode NFKC compatibility normalisation (such as `ﬁle` beside `file`, or full-width `ＡＰＩ` beside `api`; since 0.85.0) with `path_normalization_collision`, and a repository whose destination folder name is not portable (`.git` in any capitalisation, a Windows reserved name such as `CON` or `con.txt`, a console device name `CONIN$`/`CONOUT$`, a name that becomes `.git` or one of those reserved names after Unicode NFKC compatibility normalisation (since 0.83.0), a name whose NFKC form contains a character Windows forbids in file names (`< > : " | ? * / \`) or ends in a dot or space (such as full-width `a？b`, `a．`, or `a／..／.git`; since 0.84.0), a name containing a character Windows forbids in file names (`< > : " | ? *`), or a name ending in a dot or space, or a name containing an invisible or blank-looking character) with `invalid_folder_name`, all before anything is written. It requires `--output`, takes no positional repositories or `--nama`/`--branch`, and is not combined with `--verify`; merge and dry-run JSON carry `from` as the folder exactly as given, or `null` without the flag.
- Two repositories use the short form; three or more use `--output` with the source list after it. `--nama` and `--branch` can be repeated and apply to the sources in order.
- The same repository listed twice is refused before anything is written, and a failure halfway cleans the output up so the run can be repeated.
- Output folder names can be set per repository, and clashing default names are made distinct automatically. Two destination folder names that differ only in capitalisation or are the same after full Unicode case folding (such as `Foo` and `foo`, `ß` and `ss`, `straße` and `STRASSE`, or Greek final sigma `ς` and `σ`, whether set with `--nama`, derived from repository paths or URLs, or found by `--from`; full case folding since 0.86.0) are refused with `path_case_collision` before anything is written, on Linux too, because they collide on case-insensitive filesystems and the result would not be portable; case folding is only a comparison key, so a single name that collides with nothing is never rewritten, confusable/homoglyph look-alikes from Cyrillic and Greek scripts in an explicit limited table (such as Cyrillic `аpi` beside `api`; since 0.87.0) are refused with `path_confusable_collision` before anything is written, because the two names look the same in terminals and logs and are easy to mix up; the table is not the full Unicode confusable skeleton, pairs outside it are not checked, a single Cyrillic or Greek name that collides with nothing is kept byte for byte, and `--verify` does not check this either, and `--verify` does not check this. Two destination folder names that are the same after Unicode NFKC compatibility normalisation (such as `café` with U+00E9 beside `cafe` plus combining U+0301, `ﬁle` beside `file`, or full-width `ＡＰＩ` beside `api`, whether set with `--nama`, derived from repository paths or URLs, or found by `--from`, including when they also differ in capitalisation or only become the same after full Unicode case folding as well; compatibility pairs since 0.85.0) are refused with `path_normalization_collision` before anything is written, on Linux too, because they collide on normalisation-insensitive filesystems and in tools that apply compatibility normalisation; normalisation is only a comparison key, so a single name that collides with nothing is never rewritten, and `--verify` does not check this either. Destination folder names that are not portable (`.git` in any capitalisation, the Windows reserved names `CON`/`PRN`/`AUX`/`NUL`/`COM1`–`COM9`/`LPT1`–`LPT9` and the console device names `CONIN$`/`CONOUT$` with or without an extension, names that become `.git` or one of those reserved names after Unicode NFKC compatibility normalisation (such as `ＣＯＮ`, `ＣＯＮ.txt`, `COM¹`, or `．ｇｉｔ`; since 0.83.0), names whose NFKC form contains a character Windows forbids in file names (`< > : " | ? * / \`) or ends in a dot or space (such as full-width `a？b`, `a．`, or `a／..／.git`; since 0.84.0), names containing a character Windows forbids in file names (`< > : " | ? *`), names ending in a dot or space, and names containing an invisible or blank-looking character, whether set with `--nama`, derived from repository paths or URLs, or found by `--from`) are refused with `invalid_folder_name` before anything is written, on Linux too; `--verify` does not check this either. See "Folder names that differ only in capitalisation", "Folder names that are the same after Unicode normalisation", and "Destination folder names that are not portable" above.
- A branch can be chosen per source repository.
- An output folder that already has content is refused, never overwritten.
- Source repositories are not modified.
- The tool never pushes on its own. It prints a summary and the manual push steps at the end.
- `--verify` proves a merged output against its sources: merge-commit parents, reachable histories, and folder trees, with a non-zero exit code on any gap. `--verify --bundle <file>` proves a bundle file directly against its own `Hiji-Source:` trailers, without a manual clone, and never changes the bundle file. `--verify --json` prints the same verdict as one JSON object with coded failures, for scripts and CI. `--dry-run --json` resolves the plan (branch, head, local commit counts) and checks the output folder without writing anything, as one JSON object with coded failures. A merge with `--json` reports the merge commit and per-source heads as one JSON object, with coded failures instead of text.
- The merge commit carries a `Hiji-Source:` trailer per source (folder, branch, head at merge time), so `--verify` stays accurate after the sources move on.
- Custom merge commit trailers can be added with repeatable `--trailer key=value` (duplicate keys allowed, `Hiji-` keys reserved); they are written before the `Hiji-Source:` block and ignored by `--verify`.
- The merge commit can be marked with an annotated tag via `--tag <name>`; the tagger, tag date, and tag message follow the merge committer and subject.
- The merge commit can carry an `encoding` header via `--encoding <name>` (known encoding names only, stored exactly as given, explicit `utf-8` included).
- The merge commit message can be cleaned up with `--cleanup <mode>` (`default`, `strip`, `whitespace`, `verbatim`, or `scissors`, spelled exactly in lower case); appended trailers are never removed.
- An empty merge commit message can be allowed with `--allow-empty-message` (once only, no value): an empty or whitespace-only `--message` or `--message-file`, and a message that becomes empty after `--cleanup`, are accepted and the commit then holds only the automatic blocks and trailers (the `Hiji-Log:` block with `--log`, custom trailers, `Co-authored-by:`, `Signed-off-by:`, and `Hiji-Source:`; the plain source list is not added), while without `--message`/`--message-file` the default message is used exactly as before. A fake `Hiji-Source:` line and control characters are still refused with `invalid_message`, a missing or unreadable `--message-file` keeps `invalid_message_file`, and a valued, repeated, or `--verify` combination is refused with `invalid_allow_empty_message` before anything is written; an empty-message result is verified without the flag.
- The merge commit message can be edited in an editor with `--edit` (or `-e`, once only, no value), like `git commit --edit`: the editor is chosen like git (`GIT_EDITOR`, then `core.editor`, then `VISUAL`, then `EDITOR`, then `vi`, or `notepad` on Windows; empty values skipped) and runs through a shell so commands with arguments such as `code --wait` work, starting from the `--message` draft (which may be empty) or the default message plus `#` instruction lines that are removed from the final message except under `--cleanup=verbatim`. The edited message is validated exactly like `--message` (empty refused unless `--allow-empty-message`, a fake `Hiji-Source:` line refused with `invalid_message`, CRLF normalized), `--cleanup` applies after the edit, and the automatic blocks and trailers are appended after it as usual. The editor opens before the output folder is created, so an editor failure is `edit_failed` with no half-made output and unchanged sources, and stdout stays pure JSON; `--dry-run` never opens the editor and only records `edit:true` with the draft `message`, while the merge result reports the final edited `message`. A valued, repeated, `--verify`, or `--message-file` combination is refused with `invalid_edit` before anything is written, and an edited result is verified without the flag.
- The merge commit message can carry a `Hiji-Log:` summary of the newest commits per source with `--log` or `--log=<n>` (20 by default, 1 to 100); an empty source is recorded as `empty` instead of failing.
- Local config entries can be set in the merged repository with repeatable `--config key=value` (at most 32, written after the merge commit so explicit flags still win); keys that run commands, include other files, redirect remotes or URLs, weaken transport security, or break the repository are refused with `invalid_config`.
- Extra named remotes can be recorded in the merged repository with repeatable `--remote <name=url>` (also `--remote=<name=url>`), config only and without fetching or pushing; duplicate names (case-insensitive, including `--remote origin=...` together with `--origin`) are refused with `duplicate_remote`, and bare paths, unsupported schemes, embedded credentials, and token/password query parameters are refused with `invalid_remote` before anything is written.
- The merged repository's description can be set with `--description <text>` (also `--description=<text>`, once only), written to `.git/description` after the merge succeeds and kept out of the merge commit message and trailers; empty text, control characters other than newline and tab, text over 4096 characters, and lines starting with a trailer pattern (`Key: value`, including the `Hiji-` namespace) are refused with `invalid_description` before anything is written, and `--verify` does not check the description.
- The merged result can be a bare repository with `--bare` (once only, no value): the output folder itself is the bare repository with no working tree, `HEAD` on the output branch, and every companion flag (`--description` at the repository root, `--origin`/`--remote`/`--config`, `--tag`) working as usual; combining it with `--verify`, repeating it, or giving it a value is refused with `invalid_bare`, and a bare result is verified without the flag.
- The merged result can skip the checkout with `--no-checkout` (once only, no value): the output folder holds only `.git` (or the `.git` pointer file with `--separate-git-dir`), `HEAD` on the output branch, and an index matching `HEAD` with assume-unchanged entries so `git status` is clean; `git checkout .` or `git restore .` fills the working folder later, and companion flags (`--template`, `--description`, `--config`, `--origin`/`--remote`, `--tag`) work as usual. Combining it with `--bare` or `--verify`, repeating it, or giving it a value is refused with `invalid_no_checkout`, and a `--no-checkout` result is verified without the flag.
- The merged repository can be shared with `--shared[=<mode>]` (bare means `group`; `false`/`true`/`umask`/`group`/`all`/`world`/`everybody` or a four-digit octal such as `0660`, equals form only, once only): `core.sharedRepository` is recorded and the git directory permissions follow the mode exactly as `git init --shared` sets them, including a separate git directory and a bare root, while working-tree files are unchanged and template files are clamped to the mode; on Windows the mode is recorded without applying unix permissions or changing ACLs, and the summary says so. Repeating it, a separate value word, an unknown mode, or combining it with `--verify` is refused with `invalid_shared`, and a shared result is verified without the flag.
- Notes can be attached to the merge commit with repeatable `--note <text>` (also `--note=<text>`): every note is one line and becomes its own paragraph, in flag order, in a single git note at `refs/notes/commits`, attached after the merge commit and before any tag without changing the commit, message, or trailers, readable with `git notes --ref refs/notes/commits show HEAD`, including with `--bare`, `--separate-git-dir`, `--no-checkout`, `--shared`, `--ref-format`, and `--template`. Exact duplicates collapse to one paragraph (first occurrence kept) and the limits count after that collapse: at most 16 notes, each at most 2000 characters, 8000 in total; empty or whitespace-only notes, control characters including newline and tab, and a note starting with `Hiji-Source:` are refused with `invalid_note`, as is combining `--note` with `--verify`, a mid-merge git notes failure is `note_failed` with the half-made output cleaned up, and a result with notes is verified without the flag.
- The merged repository's reference storage can be chosen with `--ref-format=<files|reftable>` (equals form only, once only), passed to `git init --ref-format=<value>` exactly as given, including with `--bare`, `--separate-git-dir`, `--no-checkout`, `--shared`, `--template`, `--description`, `--config`, `--remote`, and `--tag`, with the explicit flag winning over template files and `--config` entries. Reftable needs a recent enough git: when the local git cannot create the requested format the merge fails with `ref_format_failed` and the half-made output is cleaned up instead of silently falling back to `files`, and older git tools may not be able to read a reftable result. Repeating it, the bare or separate-word form, any other value, or combining it with `--verify` is refused with `invalid_ref_format`, and a reftable result is verified without the flag. JSON dry-run, merge, and verify reports always carry `ref_format` (`files`, `reftable`, or `unknown` for what cannot be checked locally) for the output and for each source, detected from `extensions.refstorage` through git; an empty, duplicated, or unrecognized `extensions.refstorage` value in a local source or verified output is refused before writing with `invalid_ref_storage`.
- The merge commit reflog entry on the output branch and `HEAD` can carry a custom message with `--reflog-message <text>` (also `--reflog-message=<text>`, once only), the manual-git equivalent of `GIT_REFLOG_ACTION` for the merge, readable with `git reflog show --format=%gs`; one line, at most 1024 characters after trimming, trimmed text stored and shown, empty or control-character text (including newline, carriage return, and tab) refused with `invalid_reflog_message`, as are repeating it and combining it with `--verify`. The explicit flag wins over an environment `GIT_REFLOG_ACTION`, only the merge commit entry gets the message (tag and notes reflogs do not), `--bare` still creates the branch and `HEAD` entries with it without persisting `core.logAllRefUpdates`, `--separate-git-dir` keeps the reflog in the separate git directory, `--tag` and `--note` still work, and without the flag behaviour is unchanged except merge and dry-run JSON gain `reflog_message:null`; `--verify` does not check the reflog.
- Remote history can be limited with `--depth <n>` (also `--depth=<n>`, once only, 1 to 2147483647), like `git clone --depth`: `--depth 50` fetches the newest 50 levels of history from each remote source head, for runs such as CI that do not need the full history. Only remote sources are limited; a local source is fetched in full, is not cut or turned shallow, and hiji warns on stderr that the flag does not apply to it. The result is shallow and is not a complete history — older commits are simply absent, and no size or percentage saving is promised — and a remote or protocol that cannot serve a shallow fetch fails clearly instead of silently falling back to a full fetch. When the limit was actually applied to a remote fetch, the merge commit records a `Hiji-Depth: <n>` trailer and `--verify` reports the result honestly as shallow per source and in the headline, while a shallow output without that trailer still fails with `output_shallow`; verification never deepens the result. Merge, dry-run, and verify JSON always carry a top-level `depth` field (the positive integer, or `null` without the flag), and verify JSON marks each source `shallow`. A missing, non-numeric, zero, negative, fractional, or overflowing value, repeating the flag, and combining it with `--verify` or `--unshallow` (hiji has no `--unshallow` flag) are refused with `invalid_depth` before anything is written, and a depth result is verified without the flag.

- Sources can be fetched in parallel with `--jobs <n>` (also `--jobs=<n>`, once only, 1 to 16, default 1): at most `n` sources are fetched at once into temporary staging repositories and then imported in input order, so merge-commit parents, `Hiji-Source:` trailers, folders, and message order are identical to `--jobs 1`, never completion order. Parallel fetching mainly helps with several slow remote sources; local sources may not get any faster, no time saving is promised, and temporary disk space for the staging copies is needed on top of the result. One failing source names itself in the error, cleans the half-made output up, and exits non-zero. `--dry-run` records the plan and fetches nothing; dry-run and merge JSON always carry a `jobs` integer (1 without the flag) with stdout staying one pure JSON object, and `--verbose` stays on stderr. A missing, non-numeric, zero, negative, fractional, or over-16 value, repeating the flag, and combining it with `--verify` are refused with `invalid_jobs` before anything is written, and a parallel result is verified without the flag.

- A `.tar`, gzip-compressed `.tar.gz`, `.tgz` (the same gzip-compressed tar under a shorter alias, not a different format), `.zip`, XZ-compressed `.tar.xz`, Zstandard-compressed `.tar.zst`, bzip2-compressed `.tar.bz2`, LZ4-compressed `.tar.lz4`, Brotli-compressed `.tar.br`, legacy LZMA-Alone-compressed `.tar.lzma`, 7z-wrapped `.tar.7z`, ZPAQ-wrapped `.tar.zpaq`, rzip-compressed `.tar.rz`, LZO-compressed `.tar.lzo`, lzip-compressed `.tar.lz`, lrzip-compressed `.tar.lrz` (available since 0.73.0, and older versions refuse the ending), `.txz` (the same XZ-compressed tar as `.tar.xz` under a shorter alias, not a different format), `.tbz2` (the same bzip2-compressed tar as `.tar.bz2` under a shorter alias, not a different format; available since 0.69.0, and older versions refuse the ending), `.tzst` (the same Zstandard-compressed tar as `.tar.zst` under a shorter alias, not a different format, with bytes not promised identical between runs or machines even for the same tree; available since 0.70.0, and older versions refuse the ending), `.tlz` (the same LZMA-Alone-compressed tar as `.tar.lzma` under a shorter alias, not a different format, with bytes not promised identical between runs or machines even for the same tree; available since 0.71.0, and older versions refuse the ending), or `.tbz` (the same bzip2-compressed tar as `.tar.bz2` and `.tbz2` under the older shorter alias, not a different format, with bytes not promised identical between runs or machines even for the same tree; available since 0.72.0, and older versions refuse the ending; some recipient tools do not recognise the `.tbz` ending automatically, so open it by forcing bzip2, for example with `tar -tjf`, or choose `.tar.bz2` for the most explicit name) archive of the merged tree can be written with `--archive <file.tar>`, `--archive <file.tar.gz>`, `--archive <file.tgz>`, `--archive <file.zip>`, `--archive <file.tar.xz>`, `--archive <file.tar.zst>`, `--archive <file.tar.bz2>`, `--archive <file.tar.lz4>`, `--archive <file.tar.br>`, `--archive <file.tar.lzma>`, `--archive <file.tar.7z>`, `--archive <file.tar.zpaq>`, `--archive <file.tar.rz>`, `--archive <file.tar.lzo>`, `--archive <file.tar.lz>`, `--archive <file.tar.lrz>`, `--archive <file.txz>`, `--archive <file.tbz2>`, `--archive <file.tzst>`, `--archive <file.tlz>`, or `--archive <file.tbz>` (also the equals form, once only; only a `.tar`, `.tar.gz`, `.tgz`, `.zip`, `.tar.xz`, `.tar.zst`, `.tar.bz2`, `.tar.lz4`, `.tar.br`, `.tar.lzma`, `.tar.7z`, `.tar.zpaq`, `.tar.rz`, `.tar.lzo`, `.tar.lz`, `.tar.lrz`, `.txz`, `.tbz2`, `.tzst`, `.tlz`, or `.tbz` ending in any capitalisation (archive endings are case-insensitive; `.ZIP`, `.Tar.Gz`, `.TGZ`, `.TXZ`, `.TBZ2`, `.TZST`, `.TLZ`, and `.TBZ` are equivalent to their lower-case forms) with a name before it is accepted, and the ending picks the format with no format flag), made with `git archive` from the merge commit itself under a folder prefix that defaults to the output folder name plus `/` and can be changed with `--archive-prefix <prefix>` or removed with `--archive-prefix=`. It is a snapshot of the final files only: no `.git`, no history, and no proof of origin or authenticity, unlike `--bundle`. `export-ignore` and `export-subst` from `.gitattributes` are honoured, submodule contents, symlink targets, and Git LFS objects do not travel (only the gitlink, the link, and the pointer file; a symlink in a `.zip` opened on Windows is not guaranteed to be recreated as a symlink), and the archive is not encrypted. The gzip, tgz, zip, xz, zstd, bzip2, lz4, brotli, lzma, 7z, zpaq, rzip, lzop, lzip, and lrzip bytes are not promised identical between runs and no size or speed is promised, an empty tree still produces a valid archive, a git without `tar.gz`, `tgz`, or `zip` archive support fails with `archive_format_unsupported` instead of silently writing another format, and `.tar.xz`/`.tar.zst`/`.tar.bz2`/`.tar.lz4`/`.tar.br`/`.tar.lzma`/`.tar.7z`/`.tar.zpaq`/`.tar.rz`/`.tar.lzo`/`.tar.lz`/`.tar.lrz` use a local git `tar.xz`/`tar.zst`/`tar.bz2`/`tar.lz4`/`tar.br`/`tar.lzma`/`tar.7z`/`tar.zpaq`/`tar.rz`/`tar.lzo`/`tar.lz`/`tar.lrz` format when one is provided and otherwise the `xz`/`zstd`/`bzip2`/`lz4`/`brotli`/`xz` command on `PATH` (zstd with `ZSTD_CLEVEL`/`ZSTD_NBTHREADS` cleared, bzip2 at the pinned level 6, brotli at the pinned quality 6, and for `.tar.lzma` xz at the pinned `--format=lzma -6 --compress --stdout --threads=1` with `XZ_DEFAULTS`/`XZ_OPT` cleared), for `.tar.7z` the first of `7zz`/`7z`/`7za` on `PATH` at the pinned arguments `a -t7z -sihiji.tar -so -mx=6 -mmt=1 -mtm=off -y -bso0 -bsp0` without a shell, for `.tar.zpaq` the `zpaq` command on `PATH` at the pinned arguments `add - - -method 3 -threads 1` without a shell, for `.tar.rz` the `rzip` command on `PATH` at the pinned arguments `-6 -` without a shell and with `RZIP` cleared, for `.tar.lzo` the `lzop` command on `PATH` at the pinned arguments `-6 -c -` without a shell and with `LZOP`/`LZOP_OPT` cleared, for `.tar.lz` the `lzip` command on `PATH` at the pinned arguments `-c -q -6` without a shell and with `LZIP` cleared, or for `.tar.lrz` the `lrzip` command on `PATH` at the pinned arguments `-Q -L 6 -p 1 -` without a shell and with `LRZIP` pinned to `NOCONFIG`, failing with `archive_format_unsupported` before the archive file is created when neither is available. Merge and dry-run JSON carry `archive` as the path exactly as given or `null` with no format field, and `archive_sha256` as the companion path derived exactly from that archive path when `--archive-sha256` is given with `--archive` (available since 0.74.0, and older versions refuse the flag as unknown; the companion is one standard `sha256sum` line naming the archive file only, so `sha256sum -c` works from the archive folder, its destination must not exist yet, and misuse is refused with `invalid_archive_sha256` before anything is written) or `null` without that flag, verify JSON reports `archive:null` and `archive_sha256:null`, `--dry-run` never creates the file, a partway failure is `archive_failed` with the partial file and half-made output cleaned up, and a repeated, missing, misplaced, or `--verify` combination is refused with `invalid_archive` before anything is written. See "Write a .tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz archive of the merged tree" above.
- The merged tree can be summarized with `--stat` (once only, no value) after a merge or in the same run as `--verify` (`hiji --verify --stat --json merged repo-a repo-b`, one CI step for proof plus size): total and per-source-folder files, insertions, deletions, and binary files counted from the merge commit's tree against the empty tree (`basis: empty_tree`, never against one source, so deletions are 0), in text below the verdict or as the same top-level `stat` JSON object in both modes, naming `tree_commit` and `tree_source` (`merge_commit`, `verified_merge`, `head_unproven`, or `trailer_unproven`); without the flag JSON carries `stat:null`, a failed verify still shows the summary when the tree can be read and keeps its failure exit code, a counting failure exits 1 with a `stat_failed`/`stat_failed_after_merge` failure entry and `total:null` in the stat object while the merged result, any bundle/archive companions, and the verify verdict are kept (both failures reported, verify first, when verify also fails), and repeating it or giving it a value is refused with `invalid_stat`, `--verify --stat --dry-run` with `invalid_verify_dry_run`, `--verify --stat --archive` with `invalid_archive`, and `--verify --bundle --stat` with `invalid_bundle`. The numbers describe the whole resulting tree and by themselves prove neither origin nor completeness. See "Summarize the merged tree with --stat" above.
- An official CI example lives at [examples/ci.sh](examples/ci.sh): three checked stages (`--dry-run --json`, merge `--json`, `--verify --stat --json`) over three repositories plus optional `archive-br`, `archive-lzma`, `archive-7z`, `archive-zpaq`, `archive-rz`, and `archive-lzo` stages when the machine can write those formats an `archive-lz` stage that uses a labelled controlled stub when no real `lzip` or git `tar.lz` format is available, and an `archive-lrz` stage that uses a labelled controlled stub when no real `lrzip` or git `tar.lrz` format is available, each stage's JSON checked with `jq`, stopping at the first failure with a non-zero exit code naming the stage. `HIJI_BIN`, `HIJI_WORK_DIR`, and `HIJI_OUTPUT_DIR` adapt it to a CI workspace, and nothing is written outside the work folder. See "CI example" above.
- Shell completion scripts for bash, zsh, and fish print to stdout with `hiji --completion <bash|zsh|fish>` (exactly, lower case; equals form too), covering every official flag including repeatable and value-taking ones with their fixed choices, deterministically and without writing any file, needing no repository or git; combining it with any other flag or argument or naming another shell is refused with `invalid_completion`. See "Shell completion" above.
- The manual page (roff, `hiji.1`) prints to stdout with `hiji --man`, generated from the same official flag table as `--help` and the completion scripts, deterministically and without writing any file, needing no repository or git; combining it with any other flag or argument, repeating it, or giving it a value is refused with `invalid_man`. See "Manual page" above.

## If a source is a shallow clone

Hiji refuses shallow sources, because a cut history cannot prove a
complete merge. Deepen the clone first, then merge again:

```bash
git -C <source-repo> fetch --unshallow
hiji <source-repo> <other-repo> <output-folder>
```

## Installation

Prebuilt binaries for Linux (x86_64), macOS (Apple Silicon), and
Windows (x86_64) are attached to each
[GitHub release](https://github.com/yiaw/hiji/releases), together
with a `SHA256SUMS.txt` file. Download the archive for your
platform, check it against the checksum file, unpack it, and run
`hiji --version` to confirm the binary works. `git` still needs to
be installed and on your PATH.

Or build from source with a Rust toolchain:

```bash
cargo build --release
# binary: target/release/hiji
```

## Usage

```bash
hiji <repo-a> <repo-b> <output-folder> \
  [--nama-a <folder>] [--nama-b <folder>] \
  [--branch-a <branch>] [--branch-b <branch>]

# three or more repositories:
hiji --output <output-folder> <repo-1> <repo-2> <repo-3> \
  [--nama <folder>]... [--branch <branch>]...

# every repository directly inside one folder:
hiji --output <output-folder> --from <folder>
```

Folder names default to the repository names. Two destination folder names that differ only in capitalisation or are the same after full Unicode case folding (such as `straße` beside `STRASSE`, or Greek final sigma `ς` beside `σ`; full case folding since 0.86.0) are refused with `path_case_collision` before anything is written, because they collide on case-insensitive filesystems, two destination folder names that are the same after Unicode NFKC compatibility normalisation (such as `ﬁle` beside `file`, or full-width `ＡＰＩ` beside `api`; since 0.85.0) are refused with `path_normalization_collision` before anything is written, because they collide on normalisation-insensitive filesystems and in tools that apply compatibility normalisation, and non-portable destination folder names (`.git` in any capitalisation, Windows reserved names such as `CON` or `con.txt`, the console device names `CONIN$`/`CONOUT$`, names that become `.git` or one of those reserved names after Unicode NFKC compatibility normalisation (since 0.83.0), names whose NFKC form contains a character Windows forbids in file names (`< > : " | ? * / \`) or ends in a dot or space (such as full-width `a？b`, `a．`, or `a／..／.git`; since 0.84.0), names containing a character Windows forbids in file names (`< > : " | ? *`), and names ending in a dot or space, or a name containing an invisible or blank-looking character) are refused with `invalid_folder_name` before anything is written; see "Folder names that differ only in capitalisation", "Folder names that are the same after Unicode normalisation", and "Destination folder names that are not portable" above. Branches default to each source repository's main branch.

Add `--bare` to either merge form to create the result as a bare repository instead of a working folder; see "Create a bare merged repository" above. Add `--separate-git-dir <folder>` to keep the git directory in a separate folder instead of a `.git` folder inside the output; see "Separate git directory" above. Add `--no-checkout` to create the merged repository without checking out the working tree; see "Merge without a checkout" above. Add `--shared[=<mode>]` to share the merged repository's git directory permissions; see "Share the merged repository" above. Add `--ref-format=<files|reftable>` to choose the merged repository's reference storage format; see "Choose the reference storage format" above. Add `--note <text>` (repeatable) to attach notes to the merge commit; see "Attach notes to the merge commit" above. Add `--reflog-message <text>` to set the reflog message of the merge commit entry; see "Set the reflog message of the merge commit" above. Add `--depth <n>` to limit how much history is fetched from remote sources; see "Limit remote history depth" above. Add `--jobs <n>` to fetch sources in parallel, at most `n` at a time, with an identical result; see "Fetch sources in parallel" above. Add `--allow-empty-message` to permit an empty merge commit message; see "Allow an empty merge message" above. Add `--edit` to open an editor for the merge commit message; see "Edit the merge message in an editor" above. Add `--quiet` to suppress the human success summary; see "Quiet output" above. Add `--verbose` for extra diagnostics on stderr only; see "Verbose output" above. Add `--color[=<always|auto|never>]` to colour the human output labels; see "Colour output" above. Add `--progress` or `--no-progress` to show or hide plain stage progress lines on stderr; see "Progress output" above.

Example:

```bash
hiji ~/projects/undangi ~/projects/kedatangan ~/projects/merged
```

The result is a new repository at `~/projects/merged` containing `undangi/` and `kedatangan/`, with a merge commit whose parents come from both repositories. With three sources the merge commit simply has three parents, one per source history.

## Error codes

Every coded failure exits with code 1; success exits 0.
With `--json`, failures arrive as one JSON object on stdout
whose `failures` array holds one entry per failure, each
with a stable `code` from the table below and a human
`message` that may change wording between versions, so
scripts and CI should branch on `code`, never on the
message text. Without `--json` the human message goes to
stderr. The two standalone flags `--man` and
`--completion` have no JSON form: their refusal is a
stderr message ending with the code in parentheses.
Codes are stable once published; a newer version may add
codes, so treat an unknown code as a generic failure.
Two refusals carry no code at all: an unknown option and
a wrong number of arguments print the usage text instead.
The table is complete for this version and is kept in
sync with the source by a test, ordered by the stage at
which each failure can first occur. This table was added
in 0.76.0; the codes themselves predate it.

<!-- error-codes:start -->
**Arguments (refused before anything is written)**

| Code | Exit | Meaning | Trigger |
| --- | --- | --- | --- |
| `invalid_man` | 1 | The --man flag was not used exactly on its own | hiji --man combined with any other flag or argument, repeated, or given a value |
| `invalid_completion` | 1 | The --completion flag was not used exactly on its own with a supported shell | hiji --completion with a shell other than bash, zsh, or fish, or combined with anything else |
| `invalid_color` | 1 | The --color value is not always, auto, or never, or the flag was repeated | --color=blue, or --color given twice |
| `invalid_verbose` | 1 | The --verbose/-v flag was given a value or repeated | --verbose=yes, or --verbose twice |
| `invalid_quiet` | 1 | The --quiet/-q flag was given a value or repeated | --quiet=yes, -qyes, or --quiet twice |
| `invalid_progress` | 1 | The --progress/--no-progress flags were given a value, repeated, or combined with each other | --progress --no-progress, or --progress=yes |
| `invalid_verbose_quiet` | 1 | --verbose and --quiet cannot be combined | hiji --verbose --quiet with any repositories |
| `invalid_progress_quiet` | 1 | --progress and --quiet cannot be combined | hiji --progress --quiet with any repositories |
| `invalid_quiet_json` | 1 | --quiet and --json cannot be combined | hiji --quiet --json with any repositories |
| `invalid_from` | 1 | The --from folder or its combination with other flags is not usable | --from with --verify, --nama, --branch, or positional repositories; repeated or missing value; folder missing, not a folder, or holding fewer than two repositories |
| `duplicate_source` | 1 | The same repository was given as a source twice | The same path listed twice, or found twice by --from through a symlink or second worktree |
| `invalid_folder_name` | 1 | A destination folder name for a source is not usable | --nama with a path separator, an empty name, .git in any capitalisation, a Windows reserved name such as CON or con.txt, a console device name CONIN$/CONOUT$, a name that becomes .git or one of those reserved names after Unicode NFKC compatibility normalisation (such as ＣＯＮ, ＣＯＮ.txt, COM¹, or ．ｇｉｔ; since 0.83.0), a name whose NFKC form contains a character Windows forbids in file names (< > : " ? * / \\ and the vertical bar) or ends in a dot or space (such as full-width a？b, a．, or a／..／.git; since 0.84.0), a name containing a character Windows forbids in file names (< > : " ? * and the vertical bar), a name ending in a dot or space, or a name containing an invisible or blank-looking character, including names derived from a repository path or URL or found by --from; refused before anything is written, on Linux too, and the portable-name part is not checked by --verify |
| `folder_name_collision` | 1 | Two explicit destination folder names are the same | --nama docs given for two different sources |
| `path_case_collision` | 1 | Two destination folder names differ only in capitalisation or are the same after full Unicode case folding, so they collide on case-insensitive filesystems | Repositories Foo and foo merged together, --nama Docs with --nama docs, --nama ß with --nama ss, --nama straße with --nama STRASSE, or --nama ς with --nama σ (full case folding since 0.86.0), or both found by --from; refused before anything is written, on Linux too, a single name is never rewritten to its folded form, confusable/homoglyph look-alikes from Cyrillic and Greek scripts in an explicit limited table (such as Cyrillic `аpi` beside `api`; since 0.87.0) are refused with `path_confusable_collision` before anything is written, because the two names look the same in terminals and logs and are easy to mix up; the table is not the full Unicode confusable skeleton, pairs outside it are not checked, a single Cyrillic or Greek name that collides with nothing is kept byte for byte, and `--verify` does not check this either, and not checked by --verify |
| `path_normalization_collision` | 1 | Two destination folder names are the same after Unicode NFKC compatibility normalisation (including when they also differ in capitalisation or only become the same after full Unicode case folding as well), so they collide on normalisation-insensitive filesystems and in tools that apply compatibility normalisation | --nama café written with U+00E9 together with --nama cafe plus combining U+0301, --nama ﬁle together with --nama file, or --nama ＡＰＩ together with --nama api (compatibility pairs since 0.85.0), or both found by --from; refused before anything is written, on Linux too, a single name whose NFKC form differs is kept byte for byte, and not checked by --verify |
| `path_confusable_collision` | 1 | Two destination folder names are the same after mapping common Cyrillic and Greek look-alike letters to Latin (explicit limited table, not the full Unicode confusable skeleton), so they look identical in terminals and logs | --nama аpi with Cyrillic а together with --nama api (since 0.87.0), or both found by --from; refused before anything is written, on Linux too, pairs outside the table are not checked, a single name that collides with nothing is kept byte for byte, and not checked by --verify |
| `output_inside_source` | 1 | The output folder is a source repository, inside one, or inside the --from folder | Output path nested under a local source or under the --from folder |
| `invalid_message` | 1 | The merge commit message is not acceptable | Empty message without --allow-empty-message, a fake Hiji-Source line, or control characters |
| `invalid_message_file` | 1 | The --message-file cannot be used | File missing, unreadable, or combined with --verify |
| `invalid_message_template` | 1 | The --message-template cannot be used | File missing, unreadable, repeated, or combined with --verify |
| `invalid_allow_empty_message` | 1 | The --allow-empty-message flag was misused | Given a value, repeated, or combined with --verify |
| `invalid_edit` | 1 | The --edit flag was misused | Given a value, repeated, combined with --verify or --message-file |
| `invalid_author` | 1 | The --author identity is not a usable name and email | --author without an email address in angle brackets, or combined with --verify |
| `invalid_committer` | 1 | The --committer identity is not a usable name and email | --committer without an email address in angle brackets, or combined with --verify |
| `invalid_date` | 1 | The --date value is not an accepted date | --date with a value that is not a valid RFC 3339 date-time |
| `invalid_author_date` | 1 | The --author-date value is not an accepted date | --author-date with a value that is not a valid RFC 3339 date-time |
| `invalid_committer_date` | 1 | The --committer-date value is not an accepted date | --committer-date with a value that is not a valid RFC 3339 date-time |
| `invalid_trailer` | 1 | A --trailer entry is not acceptable | Not key=value, a reserved Hiji- key, or combined with --verify |
| `invalid_signoff` | 1 | Too many --signoff entries or one is too long | More than 16 signoffs, or one over 256 characters |
| `invalid_signoff_identity` | 1 | A --signoff identity is not a usable name and email | --signoff=Name without an email address in angle brackets |
| `invalid_co_author` | 1 | A --co-author identity is not usable | --co-author without an email address in angle brackets, or too many entries |
| `invalid_gpg_sign` | 1 | The signing flags were misused | --gpg-sign combined with --verify or with --no-gpg-sign |
| `invalid_gpg_key` | 1 | The signing key cannot be used | --gpg-sign naming a key that does not exist or cannot sign |
| `invalid_signing_format` | 1 | The --signing-format value is not supported | --signing-format with a value other than openpgp, ssh, or x509 |
| `invalid_output_branch` | 1 | The --output-branch name is not a valid branch name | --output-branch with spaces or other characters git refuses in a branch name |
| `invalid_origin` | 1 | The --origin URL is not acceptable | Unsupported scheme, embedded password, transport helper, or combined with --verify |
| `invalid_remote` | 1 | A --remote entry is not acceptable | Bare path, unsupported scheme, embedded credentials, or token/password query parameters |
| `duplicate_remote` | 1 | Two remotes would share one name | --remote origin=... together with --origin, or the same remote name twice in any capitalisation |
| `invalid_tag` | 1 | The --tag name is not usable | Invalid tag name, a name clashing with the output branch, or combined with --verify |
| `invalid_tag_message` | 1 | The --tag-message text is not acceptable | Empty or whitespace-only tag message, or combined with --verify |
| `invalid_encoding` | 1 | The --encoding name is not a known encoding | --encoding with an unknown name, or the flag repeated |
| `invalid_cleanup` | 1 | The --cleanup mode is not supported | --cleanup with a value other than default, strip, whitespace, verbatim, or scissors |
| `invalid_log` | 1 | The --log count is not usable | --log=0, --log over 100, a non-number, or combined with --verify |
| `invalid_config` | 1 | A --config entry is not acceptable | A key that runs commands, includes files, redirects remotes, or weakens transport security; more than 32 entries |
| `invalid_description` | 1 | The --description text is not acceptable | Empty text, control characters, over 4096 characters, or a line starting with a trailer pattern |
| `invalid_object_format` | 1 | The --object-format value or source mix is not usable | A value other than sha1 or sha256, or sources whose object formats cannot be merged as requested |
| `invalid_bare` | 1 | The --bare flag was misused | Given a value, repeated, or combined with --verify |
| `invalid_template` | 1 | The --template folder cannot be used | Folder missing or unreadable, a symlink, repeated, or combined with --verify |
| `invalid_separate_git_dir` | 1 | The --separate-git-dir destination cannot be used | Destination exists, is inside a source or the output, or combined with --verify |
| `invalid_no_checkout` | 1 | The --no-checkout flag was misused | Given a value, repeated, or combined with --bare or --verify |
| `invalid_shared` | 1 | The --shared mode is not usable | Unknown mode, a separate value word, repeated, or combined with --verify |
| `invalid_ref_format` | 1 | The --ref-format value or form is not usable | Bare or separate-word form, a value other than files or reftable, repeated, or combined with --verify |
| `invalid_ref_storage` | 1 | A repository declares an unusable extensions.refstorage value | Empty, duplicated, or unrecognized refstorage in a local source or in the verified output |
| `ref_format_unsupported` | 1 | The local git is too old to read a reftable repository | A reftable source or verified output with git older than 2.45 |
| `invalid_note` | 1 | A --note entry is not acceptable | Empty note, control characters, over the count or length limits, or combined with --verify |
| `invalid_reflog_message` | 1 | The --reflog-message text is not acceptable | Empty text, control characters, over 1024 characters, repeated, or combined with --verify |
| `invalid_depth` | 1 | The --depth value is not usable | Zero, negative, fractional, non-numeric, repeated, or combined with --verify |
| `invalid_filter` | 1 | The --filter spec is not supported | A spec other than blob:none, tree:0, or blob:limit=<size>; repeated or combined with --verify |
| `invalid_jobs` | 1 | The --jobs value is not usable | Zero, negative, fractional, over 16, non-numeric, repeated, or combined with --verify |
| `invalid_timeout` | 1 | The --timeout value is not usable | Zero, negative, fractional, over 86400, non-numeric, repeated, or combined with --verify |
| `invalid_retry` | 1 | The --retry value is not usable | Negative, fractional, over 5, non-numeric, repeated, or combined with --verify |
| `invalid_ip_version` | 1 | The IPv4/IPv6 fetch restriction was misused | -4 together with --ipv6, the same family twice, a value form, or combined with --verify |
| `invalid_bundle` | 1 | The --bundle destination or combination is not usable | Destination exists, is a folder or symlink, sits inside the output, a source, or the template; repeated or missing value; positional arguments with --verify --bundle |
| `invalid_archive` | 1 | The --archive destination, ending, prefix, or combination is not usable | Unknown archive ending, destination exists or sits inside the output or a source, --archive-prefix without --archive, repeated or missing value, or combined with --verify |
| `invalid_archive_sha256` | 1 | The --archive-sha256 flag or companion destination is not usable | Without --archive, given a value, repeated, combined with --verify, or the companion file already exists |
| `invalid_stat` | 1 | The --stat flag was misused | Given a value or repeated |
| `invalid_verify_dry_run` | 1 | --verify with --stat cannot be combined with --dry-run | hiji --verify --stat --dry-run |
| `invalid_strict` | 1 | --strict was used without --verify | hiji --strict with merge arguments |

**Preflight and source resolution (nothing written yet)**

| Code | Exit | Meaning | Trigger |
| --- | --- | --- | --- |
| `git_unavailable` | 1 | Git cannot be run on this machine | git missing from PATH, not executable, or its version output is not recognizable; checked in every mode after argument validation |
| `output_not_folder` | 1 | The output path exists and is not a folder, or the output folder cannot be read | Output path is an existing file, or an unreadable folder in a dry run |
| `output_not_empty` | 1 | The output folder already has content and is never overwritten | Merging or dry-running into a non-empty folder |
| `output_unwritable` | 1 | The output folder cannot be created | Permission denied or a missing parent folder when creating the output |
| `edit_failed` | 1 | The editor for the merge message failed | Editor exits non-zero or cannot be started; the output has not been created yet |
| `shallow_source` | 1 | A source is a shallow clone, so its history is cut | Merging or dry-running a shallow source; deepen it first with git fetch --unshallow |
| `branch_not_found` | 1 | The requested branch does not exist in a source | --branch naming a branch the source does not have, or a source with no main branch |
| `source_unavailable` | 1 | A source cannot be reached or read | Local path missing or not a repository, or a remote that cannot be fetched |
| `fetch_timeout` | 1 | Fetching a remote source took longer than --timeout allows | A remote fetch aborted at the --timeout limit; also reported when the merge fetch times out |

**Merge execution (the half-made output is cleaned up, so the run can be repeated after fixing the cause)**

| Code | Exit | Meaning | Trigger |
| --- | --- | --- | --- |
| `merge_failed` | 1 | The merge itself failed for a reason without a more specific code | A git step of the merge fails; the message names the step and the git output |
| `ref_format_failed` | 1 | The requested reference storage format could not be created | --ref-format=reftable with a git that cannot create reftable repositories |
| `template_failed` | 1 | Applying the --template files failed partway | A template file cannot be copied into the new repository |
| `remote_failed` | 1 | Recording the origin or extra remotes failed partway | git remote add fails inside the merged repository |
| `config_failed` | 1 | Applying the --config entries failed partway | git config fails inside the merged repository |
| `description_failed` | 1 | Writing the repository description failed partway | The description file cannot be written in the merged repository |
| `note_failed` | 1 | Attaching the --note entries failed partway | git notes fails after the merge commit is created |
| `tag_failed` | 1 | Creating the --tag tag failed partway | git tag fails after the merge commit is created |
| `gpg_sign_failed` | 1 | Signing the merge commit failed | The signing program fails or the key cannot produce a signature |
| `bundle_failed` | 1 | Writing the --bundle file failed partway | git bundle create fails; the partial bundle file is removed |
| `archive_format_unsupported` | 1 | This machine cannot write the requested archive format | No git archive format and no compressor program on PATH for endings such as .tar.zst or .tar.7z; also reported by a dry run before anything is created |
| `archive_failed` | 1 | Writing the --archive file or its .sha256 companion failed partway | git archive or the compressor fails; the partial archive and companion are removed |
| `stat_failed_after_merge` | 1 | The merge succeeded but the requested --stat summary could not be counted | --stat counting fails after a merge; the merged result and any bundle or archive are kept and do not need repeating |

**Verify (folder form; several of these also apply to the bundle form)**

| Code | Exit | Meaning | Trigger |
| --- | --- | --- | --- |
| `output_missing` | 1 | The folder to verify does not exist | hiji --verify with a missing output folder |
| `output_not_repo` | 1 | The folder to verify is not a git repository | hiji --verify on a plain folder |
| `output_no_commits` | 1 | The repository to verify has no commits | hiji --verify on a freshly initialized repository |
| `output_shallow` | 1 | The verified repository is shallow without a Hiji-Depth trailer, so its history is cut | Verifying a shallow clone that was not a recorded --depth merge |
| `trailer_missing` | 1 | No Hiji-Source trailers prove the merge | --strict on a result without trailers, or a sound bundle with no hiji merge commit |
| `trailer_unknown_object` | 1 | A Hiji-Source trailer names a commit that is not in the result | The trailer head object is missing from the verified repository or bundle |
| `merge_commit_not_found` | 1 | No merge commit matches the sources | No commit in HEAD history has every source head as a parent, or bundle parents do not match the trailers |
| `folder_missing` | 1 | A source folder is absent from the merged tree | The folder named for a source does not exist in the result tree |
| `folder_changed` | 1 | A source folder changed after the merge (strict only) | --strict verify after editing files inside a merged source folder |
| `source_moved` | 1 | A source head moved after the merge (strict only) | --strict verify after new commits land in a source repository |
| `history_unreachable` | 1 | A source history is not reachable from the merge commit | The recorded source head is not an ancestor of the result HEAD |
| `fsck_failed` | 1 | git fsck --full found object integrity problems | Corrupt or missing objects in the verified repository or bundle |
| `invalid_lfs_pointer` | 1 | A file carries the Git LFS pointer header but a broken oid or size | A pointer-like file whose oid or size line is invalid; the per-entry reason is listed in the last table |
| `lfs_pointer_unverified` | 1 | Git LFS pointer files are present and their objects are not verified (strict only) | --strict verify of a tree containing LFS pointers |
| `lfs_scan_incomplete` | 1 | The Git LFS pointer scan could not be completed (strict only) | --strict verify when a candidate blob cannot be read, for example after a filtered fetch |
| `submodule_gitlink_unverified` | 1 | Submodule entries are present and their contents are not verified (strict only) | --strict verify of a tree containing gitlinks |
| `submodule_scan_incomplete` | 1 | The submodule scan could not be completed (strict only) | --strict verify when the tree cannot be listed in full |
| `symlink_unverified` | 1 | Symlinks are present and their targets are not followed or verified (strict only) | --strict verify of a tree containing symlinks |
| `symlink_scan_incomplete` | 1 | The symlink scan could not be completed (strict only) | --strict verify when the tree cannot be listed in full |
| `stat_failed` | 1 | The requested --stat summary could not be counted during verify | --verify --stat counting fails; the verify verdict itself is still reported |

**Verify a bundle file**

| Code | Exit | Meaning | Trigger |
| --- | --- | --- | --- |
| `bundle_not_found` | 1 | The bundle file to verify does not exist | hiji --verify --bundle with a missing file |
| `bundle_unreadable` | 1 | The bundle file cannot be read | Permission denied or another read error on the bundle file |
| `bundle_invalid` | 1 | The file is not a git bundle | Verifying a plain file or a folder as a bundle |
| `bundle_corrupt` | 1 | The bundle is damaged or truncated | The bundle header or pack data does not parse |
| `bundle_prerequisite_missing` | 1 | The bundle needs prerequisite commits that are not inside it | Verifying a bundle created against a base the recipient does not have |
| `bundle_temp_failed` | 1 | The temporary repository for bundle verification cannot be created | No writable temporary folder, or unique temporary names keep colliding |
| `bundle_shallow` | 1 | The bundle history is shallow without a Hiji-Depth trailer, so it is cut | Verifying a bundle whose merge history is shallow and unrecorded |
| `trailer_invalid` | 1 | The Hiji-Source trailers are malformed | The same source folder named by two trailers in the bundle merge commit |

**Git LFS pointer reasons (the reason field of invalid_lfs_pointers entries, under invalid_lfs_pointer)**

| Code | Exit | Meaning | Trigger |
| --- | --- | --- | --- |
| `invalid_line` | 1 | A pointer line is not a key and value pair | A line after the LFS header without a separating space, or with an empty key or value |
| `invalid_oid` | 1 | The pointer oid is not a valid sha256 value, or appears twice | oid line missing the sha256 prefix, the wrong length, or repeated |
| `invalid_size` | 1 | The pointer size is not a valid number, or appears twice | size line with non-digit characters, an overflowing number, or repeated |
| `missing_oid` | 1 | The pointer has no oid line | An LFS header and size line but no oid |
| `missing_size` | 1 | The pointer has no size line | An LFS header and oid line but no size |
<!-- error-codes:end -->

## How it works

The tool fetches every source, places each tree into its own folder, and creates a merge commit with every source head as a parent. History is preserved as it is, not rewritten. Run the test script to verify the behavior end to end:

```bash
./tes-hiji.sh
```

The tests check the contents of the folders, that every history is carried over, that the merge commit has one parent per source (two and three sources), custom branches, refusal of a non-empty output folder, clashing and custom names, duplicate sources, cleanup after a mid-run failure, and that the sources stay unchanged.

## Limitations

- Requires an executable `git` on `PATH` for merging and
  verifying. Every such mode (merge,
  `--dry-run`, `--verify`, and `--verify --bundle`) checks this
  first, after argument validation and before opening a bundle,
  creating a folder, or writing anything: if `git` is missing,
  cannot be executed, fails its version check, or answers with
  output that is not a recognisable git version, the command
  stops with code `git_unavailable` in both JSON and text
  output, exits non-zero, creates no output, and leaves any
  existing output unchanged; a dry run fails outright instead
  of showing a partial plan. Install Git and make sure `git`
  is available on `PATH`, then try again. There is no overall
  minimum git version: an older git that runs is accepted, and
  features that need a newer git (such as
  `--ref-format=reftable`) are gated per feature and fail
  honestly before writing when unsupported. The check only
  proves git can be run and reports a plausible version; it
  does not prove every git subcommand Hiji uses is healthy.
- Verify scope: `--verify` and `--verify --bundle` check the
  merged tree and report what they find; they do not fetch or
  verify everything the tree points at. Submodule gitlinks are
  reported, but the submodule repositories and their
  checked-out contents are not cloned or verified. Git LFS
  pointer files are reported, but the LFS objects behind them
  are not downloaded or checked. Symlinks are reported, but
  their targets are not followed, so a symlink may be broken
  or point outside the repository. Files copied from a Git
  template, such as hooks or `info/exclude`, are not verified.
  Reflogs are not verified and are not part of what a bundle
  carries. Without `--strict` these findings are warnings;
  with `--strict` verification fails with a coded error. Both
  verify forms also require an executable `git` on `PATH`, as
  described above.
- Submodules: `.gitmodules` from the sources lands inside each source
  folder, so submodule paths and URLs need a manual review after a
  merge. Clone the result with `git clone --recurse-submodules` once
  the paths point where you want them. `--verify` and
  `--verify --bundle` detect and report submodule entries
  (gitlinks, tree entries with mode `160000`) in the merged tree,
  in both text and JSON output (the `submodules` array, always
  present, empty when there are none, and showing at most 100
  entries with `submodules_total` and `submodules_truncated`
  reporting the full count), including gitlinks with
  no matching `.gitmodules` entry; neither fetches nor checks the
  submodule contents behind those entries, and the commit a
  gitlink points at is not expected to exist in the merged
  repository. A passing verification is therefore not proof the
  submodule contents are available or intact: without `--strict`
  the finding is only a warning, while `--strict` fails on it
  with `submodule_gitlink_unverified`, and each submodule must be
  fetched and checked separately before the merged result is
  relied on. Detection covers gitlinks in the merged tree only,
  not submodule contents or gitlinks elsewhere in history.
- Git LFS: `--verify` and `--verify --bundle` only detect and
  report Git LFS pointer files in the merged tree, in both text
  and JSON output; neither downloads nor checks the existence,
  completeness, or integrity of the LFS objects those pointers
  reference, and the merge does not transfer them either. A
  passing verification is therefore not proof the LFS objects are
  available or intact: without `--strict` the finding is only a
  warning, while `--strict` fails on it, and the LFS objects must
  be fetched and checked separately with Git LFS before the
  merged result is relied on. Detection covers pointer files in
  the merged tree only (regular files under 1024 bytes whose
  contents match the pointer format exactly), not LFS objects
  elsewhere in history, large files stored directly in Git, or
  pointer-like files at or over that size; a plain text file that
  exactly matches the pointer format is reported as a pointer,
  and one carrying the exact pointer header with a broken `oid`
  or `size` fails verification as `invalid_lfs_pointer`. Review
  `.gitattributes` from the sources and test a fresh clone with
  Git LFS enabled before publishing.
- Symlinks: `--verify` and `--verify --bundle` detect and
  report symlinks (tree entries with mode `120000`) in the
  merged tree, in both text and JSON output. For each
  symlink they report a `target_kind` (`relative_inside`,
  `relative_outside`, `absolute`, `broken_or_missing`, or
  `unreadable`) and the SHA-256 hash of the exact target
  string, without ever showing the raw target:

  ```json
  {
    "symlinks": [
      {
        "path": "example/link",
        "target_kind": "relative_inside",
        "target_sha256": "<sha256-of-the-exact-target-string>"
      }
    ]
  }
  ```

  The `symlinks` array is always present and empty when
  there are none, shows at most 100 entries sorted by path
  with `symlinks_total` and `symlinks_truncated` reporting
  the full count, and
  `target_sha256` is `null` when the target blob cannot be
  read. The hash is only a marker for comparing whether
  two reports point at the same target string; it is not
  proof the target exists, can be read, or is safe, and it
  is not a hash of the destination file's contents. A short
  or guessable target string can still be matched by trying
  likely candidates against the hash, so this reduces direct
  leakage rather than guaranteeing secrecy. The
  classification is lexical, from the target string stored
  in the tree and the symlink's folder in the merged tree:
  neither form follows the target, checks anything outside
  the tree, or chains through intermediate symlinks, so
  `relative_inside` only describes the first target's
  lexical position, and the classification and hash are a
  snapshot at verify time, not a guarantee about what a
  later open would reach. Whether a symlink points at a
  file, a folder, nowhere (a broken symlink), an absolute
  path, or outside the repository, a broken symlink is not
  object corruption and does not fail `git fsck`. A passing
  verification is therefore not proof the symlink targets
  exist or are safe to follow: without `--strict` the
  finding is only a warning, while `--strict` fails on it
  with `symlink_unverified` (including for
  `relative_inside`), and each symlink must be reviewed by
  hand before the merged result is relied on. Detection
  covers symlinks in the merged tree only, not symlinks
  elsewhere in history.
- Reftable: repositories created with the reftable reference
  format require a git version and tools that support
  reftable; older git versions and some third-party tools may
  not be able to read them at all. Hiji reads a reftable
  source through the local git, so it needs git 2.45 or newer
  for such a source and refuses it with
  `ref_format_unsupported` on an older git instead of failing
  partway. Hiji reports the reference
  format it detects (`ref_format` in `--json` output) but does
  not convert a repository between formats: a merge creates
  its output in the format requested with `--ref-format`, or
  the local git's default format without it, whatever format
  the sources use. If a reftable result must be opened by
  tools without reftable support, make a fresh clone or merge
  with a supported format instead. Bundle and clone recipients
  should likewise check their git version before relying on a
  reftable repository.
- Option names are in Indonesian (`--nama-a`, `--nama-b`), matching the tool's own messages.

## License

MIT. See [LICENSE](LICENSE).
