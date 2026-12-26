<p align="center"><img src="assets/logo.svg" width="96" alt="hiji logo"></p>

# Hiji

**Repo A + repo B = one repo.** Hiji (Sundanese for "one") is a Rust CLI that merges repository A and repository B into one complete repository. Each source lands in its own folder, and the commit history of both stays traceable from the result. Formerly named gabung-repo.

![License: MIT](https://img.shields.io/badge/license-MIT-green)
![Language: Rust](https://img.shields.io/badge/language-Rust-orange)
![Type: CLI](https://img.shields.io/badge/type-CLI-blue)

## Dry run

Preview the merge plan without writing anything:

```bash
hiji <repo-a> <repo-b> <output-folder> --dry-run
```

## Features

- Sources can be local paths or git URLs.
- Output folder names can be set per repository, and clashing names are made distinct automatically.
- A branch can be chosen per source repository.
- An output folder that already has content is refused, never overwritten.
- Source repositories are not modified.
- The tool never pushes on its own. It prints a summary and the manual push steps at the end.

## Installation

Requirements: a Rust toolchain and `git` on your PATH.

```bash
cargo build --release
# binary: target/release/hiji
```

## Usage

```bash
hiji <repo-a> <repo-b> <output-folder> \
  [--nama-a <folder>] [--nama-b <folder>] \
  [--branch-a <branch>] [--branch-b <branch>]
```

Folder names default to the repository names. Branches default to each source repository's main branch.

Example:

```bash
hiji ~/projects/undangi ~/projects/kedatangan ~/projects/merged
```

The result is a new repository at `~/projects/merged` containing `undangi/` and `kedatangan/`, with a merge commit whose parents come from both repositories.

## How it works

The tool clones both sources, moves each tree into its own folder, and creates a merge commit with both histories as parents. History is preserved as it is, not rewritten. Run the test script to verify the behavior end to end:

```bash
./tes-hiji.sh
```

The tests check the contents of both folders, that both histories are carried over, that the merge commit has two parents, custom branches, refusal of a non-empty output folder, clashing and custom names, and that the sources stay unchanged.

## Limitations

- Requires `git` installed and runnable from the terminal.
- Merges exactly two repositories per run.
- Option names are in Indonesian (`--nama-a`, `--nama-b`), matching the tool's own messages.

## License

MIT. See [LICENSE](LICENSE).
