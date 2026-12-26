#!/usr/bin/env bash
# Skrip tes Hiji (bagian tes: Kratos, dirakit koordinator dari spesifikasinya).
set -u
BIN="${1:-./target/release/hiji}"
BIN="$(cd "$(dirname "$BIN")" && pwd)/$(basename "$BIN")"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
gagal() { echo "GAGAL: $1"; exit 1; }
export GIT_AUTHOR_NAME=Tes GIT_AUTHOR_EMAIL=tes@contoh.id
export GIT_COMMITTER_NAME=Tes GIT_COMMITTER_EMAIL=tes@contoh.id

buat_repo() { # nama isi
  mkdir -p "$TMP/$1" && cd "$TMP/$1" && git init -q -b main
  echo "$2" > isi.txt && git add . && git commit -qm "commit $1"
  echo "kedua $2" > kedua.txt && git add . && git commit -qm "commit kedua $1"
}
buat_repo repo-a "isi A"
buat_repo repo-b "isi B"
# branch khusus di B
cd "$TMP/repo-b" && git checkout -qb fitur && echo "isi fitur" > fitur.txt \
  && git add . && git commit -qm "commit fitur" && git checkout -q main

# 1. gabung dasar + branch khusus
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil" --branch-b fitur > "$TMP/out1.txt" \
  || gagal "gabung dasar exit bukan nol"
[ "$(cat "$TMP/hasil/repo-a/isi.txt")" = "isi A" ] || gagal "isi folder A salah"
[ "$(cat "$TMP/hasil/repo-b/fitur.txt")" = "isi fitur" ] || gagal "branch fitur B tidak kepakai"
cd "$TMP/hasil"
git log --oneline --all | grep -q "commit repo-a" || gagal "riwayat A tidak terbawa"
git log --oneline --all | grep -q "commit fitur" || gagal "riwayat B tidak terbawa"
PARENT="$(git cat-file -p HEAD | grep -c '^parent ')"
[ "$PARENT" -ge 2 ] || gagal "commit gabungan parent-nya $PARENT, harusnya >=2"
grep -qi "push" "$TMP/out1.txt" || gagal "ringkasan tidak menyebut push manual"

# 2. output sudah berisi ditolak, isi lama utuh
mkdir -p "$TMP/penuh" && echo "jangan hilang" > "$TMP/penuh/lama.txt"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/penuh" > /dev/null 2>&1 \
  && gagal "output berisi harusnya ditolak"
[ "$(cat "$TMP/penuh/lama.txt")" = "jangan hilang" ] || gagal "isi lama output berubah"

# 3. nama folder bentrok dibuat beda
mkdir -p "$TMP/x/sama" "$TMP/y/sama"
for d in x y; do cd "$TMP/$d/sama" && git init -q -b main \
  && echo "dari $d" > isi.txt && git add . && git commit -qm "commit $d"; done
"$BIN" "$TMP/x/sama" "$TMP/y/sama" "$TMP/hasil-bentrok" > /dev/null \
  || gagal "gabung nama bentrok gagal"
JUMLAH="$(find "$TMP/hasil-bentrok" -maxdepth 1 -mindepth 1 -type d ! -name .git | wc -l)"
[ "$JUMLAH" -eq 2 ] || gagal "folder bentrok jumlahnya $JUMLAH, harusnya 2"

# 4. nama kustom
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-kustom" --nama-a depan --nama-b belakang > /dev/null \
  || gagal "gabung nama kustom gagal"
[ -f "$TMP/hasil-kustom/depan/isi.txt" ] && [ -f "$TMP/hasil-kustom/belakang/isi.txt" ] \
  || gagal "folder nama kustom tidak ada"

# 5. repo sumber tidak berubah
[ "$(cd "$TMP/repo-a" && git status --porcelain | wc -l)" -eq 0 ] || gagal "repo A berubah"
[ "$(cd "$TMP/repo-b" && git status --porcelain | wc -l)" -eq 0 ] || gagal "repo B berubah"

# 6. nama Hiji di help dan version, dry-run tidak menulis
"$BIN" --help > "$TMP/help.txt" || gagal "help exit bukan nol"
grep -q "Usage: hiji" "$TMP/help.txt" || gagal "help tidak menyebut hiji"
"$BIN" --version > "$TMP/version.txt" || gagal "version exit bukan nol"
grep -q "^hiji " "$TMP/version.txt" || gagal "version tidak menyebut hiji"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-dry" --dry-run > /dev/null \
  || gagal "dry-run exit bukan nol"
[ ! -e "$TMP/hasil-dry" ] || gagal "dry-run menulis folder output"

echo "SEMUA TES LULUS"
