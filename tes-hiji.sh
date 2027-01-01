#!/usr/bin/env bash
# Skrip tes Hiji (bagian tes: Kratos, dirakit koordinator dari spesifikasinya).
set -u
BIN="${1:-./target/release/hiji}"
BIN="$(cd "$(dirname "$BIN")" && pwd)/$(basename "$BIN")"
AKAR="$(cd "$(dirname "$0")" && pwd)"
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

# 7. gabung tiga repo sekaligus (mode --output)
buat_repo repo-c "isi C"
"$BIN" --output "$TMP/hasil-tiga" "$TMP/repo-a" "$TMP/repo-b" "$TMP/repo-c" > "$TMP/out7.txt" \
  || gagal "gabung tiga repo exit bukan nol"
[ "$(cat "$TMP/hasil-tiga/repo-a/isi.txt")" = "isi A" ] || gagal "isi folder A mode tiga salah"
[ "$(cat "$TMP/hasil-tiga/repo-b/isi.txt")" = "isi B" ] || gagal "isi folder B mode tiga salah"
[ "$(cat "$TMP/hasil-tiga/repo-c/isi.txt")" = "isi C" ] || gagal "isi folder C mode tiga salah"
cd "$TMP/hasil-tiga"
for r in repo-a repo-b repo-c; do
  git log --oneline --all | grep -q "commit $r" || gagal "riwayat $r mode tiga tidak terbawa"
done
PARENT3="$(git cat-file -p HEAD | grep -c '^parent ')"
[ "$PARENT3" -eq 3 ] || gagal "commit gabungan tiga repo parent-nya $PARENT3, harusnya 3"
[ "$(cd "$TMP/repo-c" && git status --porcelain | wc -l)" -eq 0 ] || gagal "repo C berubah"

# 8. repo sama dua kali ditolak, tidak ada output tertinggal
"$BIN" --output "$TMP/hasil-duplikat" "$TMP/repo-a" "$TMP/repo-b" "$TMP/./repo-a" > /dev/null 2>&1 \
  && gagal "repo duplikat harusnya ditolak"
[ ! -e "$TMP/hasil-duplikat" ] || gagal "output duplikat tertinggal"

# 9. branch repo ketiga tidak ada: gagal dan output dibersihkan
"$BIN" --output "$TMP/hasil-gagal" "$TMP/repo-a" "$TMP/repo-b" "$TMP/repo-c" \
  --branch main --branch main --branch tidak-ada > /dev/null 2>&1 \
  && gagal "branch tidak ada harusnya gagal"
[ ! -e "$TMP/hasil-gagal" ] || gagal "output gagal di tengah tidak dibersihkan"

# 10. nama eksplisit bentrok mode banyak repo ditolak
"$BIN" --output "$TMP/hasil-nama-bentrok" "$TMP/repo-a" "$TMP/repo-b" "$TMP/repo-c" \
  --nama sama --nama sama --nama beda > /dev/null 2>&1 \
  && gagal "nama eksplisit bentrok harusnya ditolak"
[ ! -e "$TMP/hasil-nama-bentrok" ] || gagal "output nama bentrok tertinggal"

# 11. --nama berulang tidak sejajar penuh ditolak
"$BIN" --output "$TMP/hasil-nama-sebagian" "$TMP/repo-a" "$TMP/repo-b" "$TMP/repo-c" \
  --nama satu --nama dua > /dev/null 2>&1 \
  && gagal "--nama sebagian harusnya ditolak"
[ ! -e "$TMP/hasil-nama-sebagian" ] || gagal "output nama sebagian tertinggal"

# 12. verify: hasil gabungan benar lolos (dua dan tiga repo)
"$BIN" --verify "$TMP/hasil" "$TMP/repo-a" "$TMP/repo-b" --branch main --branch fitur > "$TMP/out12.txt" \
  || gagal "verify hasil benar harusnya lolos"
grep -q "verify lolos" "$TMP/out12.txt" || gagal "verify tidak melaporkan lolos"
"$BIN" --verify "$TMP/hasil-tiga" "$TMP/repo-a" "$TMP/repo-b" "$TMP/repo-c" > /dev/null \
  || gagal "verify tiga repo harusnya lolos"
# ref sementara verify tidak tertinggal
[ -z "$(cd "$TMP/hasil" && git for-each-ref refs/hiji/verify-)" ] \
  || gagal "ref sementara verify tertinggal"

# 13. verify: folder sumber dihapus dari output -> gagal
cp -r "$TMP/hasil" "$TMP/hasil-rusak"
cd "$TMP/hasil-rusak" && git rm -r -q repo-b && git -c user.name=tes -c user.email=tes@localhost commit -qm "hapus repo-b"
"$BIN" --verify "$TMP/hasil-rusak" "$TMP/repo-a" "$TMP/repo-b" --branch main --branch fitur > /dev/null 2>&1 \
  && gagal "verify folder hilang harusnya gagal"

# 14. verify: output bukan hasil gabungan sumber itu -> gagal
"$BIN" --verify "$TMP/repo-a" "$TMP/repo-a" "$TMP/repo-b" > /dev/null 2>&1 \
  && gagal "verify output bukan gabungan harusnya gagal"

# 15. verify: folder berubah sesudah gabung tetap lolos, dilaporkan berubah
cp -r "$TMP/hasil" "$TMP/hasil-berubah"
echo "tambahan" >> "$TMP/hasil-berubah/repo-a/isi.txt"
cd "$TMP/hasil-berubah" && git add -A && git -c user.name=tes -c user.email=tes@localhost commit -qm "ubah isi"
"$BIN" --verify "$TMP/hasil-berubah" "$TMP/repo-a" "$TMP/repo-b" --branch main --branch fitur > "$TMP/out15.txt" \
  || gagal "verify folder berubah harusnya tetap lolos"
grep -q "berubah sesudah gabung" "$TMP/out15.txt" || gagal "verify tidak melaporkan folder berubah"

# 16. trailer catatan sumber: ada di commit gabungan, dan verify
# tetap lolos walau sumber bergerak sesudah gabung (acuan trailer)
git -C "$TMP/hasil" log -1 --format=%B | grep -q "^Hiji-Source: repo-a main [0-9a-f]\{40\}$" \
  || gagal "trailer Hiji-Source repo-a tidak ada di commit gabungan"
cp -r "$TMP/repo-a" "$TMP/repo-a-bergerak"
cd "$TMP/repo-a-bergerak" && echo "commit baru" >> isi.txt \
  && git add -A && git -c user.name=tes -c user.email=tes@localhost commit -qm "bergerak sesudah gabung"
"$BIN" --verify "$TMP/hasil" "$TMP/repo-a-bergerak" "$TMP/repo-b" --nama repo-a --nama repo-b --branch main --branch fitur > "$TMP/out16.txt" \
  || gagal "verify sesudah sumber bergerak harusnya tetap lolos"
grep -q "sumber bergerak sejak gabung" "$TMP/out16.txt" \
  || gagal "verify tidak melaporkan sumber bergerak"
grep -q "trailer Hiji-Source" "$TMP/out16.txt" \
  || gagal "verify tidak menyebut acuan trailer"

# 17. sumber shallow ditolak jelas, output tidak tertinggal
git clone -q --depth 1 "file://$TMP/repo-a" "$TMP/repo-a-shallow"
"$BIN" "$TMP/repo-a-shallow" "$TMP/repo-b" "$TMP/hasil-shallow" > "$TMP/out17.txt" 2>&1 \
  && gagal "sumber shallow harusnya ditolak"
grep -q "shallow" "$TMP/out17.txt" || gagal "penolakan shallow tidak dijelaskan"
[ ! -e "$TMP/hasil-shallow" ] || gagal "output shallow tertinggal"

# 18. verify: objek rusak ketahuan fsck, verify gagal menyebut integritas
cp -r "$TMP/hasil" "$TMP/hasil-objek-rusak"
HEAD_SHA=$(git -C "$TMP/hasil-objek-rusak" rev-parse 'HEAD^{tree}')
OBJ="$TMP/hasil-objek-rusak/.git/objects/${HEAD_SHA%${HEAD_SHA#??}}/${HEAD_SHA#??}"
[ -f "$OBJ" ] || gagal "objek commit gabungan tidak loose, tes fsck tidak bisa jalan"
chmod u+w "$OBJ"
printf 'rusak' > "$OBJ"
"$BIN" --verify "$TMP/hasil-objek-rusak" "$TMP/repo-a" "$TMP/repo-b" --branch main --branch fitur > "$TMP/out18.txt" 2>&1 \
  && gagal "verify objek rusak harusnya gagal"
grep -q "integritas objek gagal" "$TMP/out18.txt" || gagal "verify objek rusak tidak menyebut integritas"
# dan hasil sehat melaporkan fsck lolos
grep -q "git fsck --full lolos" "$TMP/out12.txt" || gagal "verify sehat tidak melaporkan fsck lolos"

# 19. verify --json: satu objek JSON di stdout, exit code sama,
# kegagalan berkode, kegagalan awal juga JSON
"$BIN" --verify --json "$TMP/hasil" "$TMP/repo-a" "$TMP/repo-b" --branch main --branch fitur > "$TMP/out19.json" \
  || gagal "verify --json hasil benar harusnya lolos"
python3 - "$TMP/out19.json" <<'PYEOF' || gagal "json verify lolos tidak valid/isinya salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and d["reference"] == "trailer", d
assert d["integrity"]["fsck"] == "ok" and d["merge_commit"], d
assert [x["folder"] for x in d["sources"]] == ["repo-a", "repo-b"], d
assert all(x["reachable"] and x["folder_status"] == "match" and x["status"] == "ok" for x in d["sources"]), d
assert d["failures"] == [], d
PYEOF
"$BIN" --verify --json "$TMP/hasil-rusak" "$TMP/repo-a" "$TMP/repo-b" --branch main --branch fitur > "$TMP/out19b.json" 2>/dev/null \
  && gagal "verify --json folder hilang harusnya gagal"
python3 - "$TMP/out19b.json" <<'PYEOF' || gagal "json verify gagal tidak berkode folder_missing"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is False, d
assert any(f["code"] == "folder_missing" for f in d["failures"]), d
PYEOF
"$BIN" --verify --json "$TMP/tidak-ada" "$TMP/repo-a" "$TMP/repo-b" > "$TMP/out19c.json" 2>/dev/null \
  && gagal "verify --json output tidak ada harusnya gagal"
grep -q '"code":"output_missing"' "$TMP/out19c.json" || gagal "json kegagalan awal tidak berkode output_missing"
"$BIN" --json "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-json-gabung" > "$TMP/out19d.json" \
  || gagal "gabung --json harusnya lolos"
python3 - "$TMP/out19d.json" <<'PYEOF' || gagal "json gabung lolos tidak valid/isinya salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and d["failures"] == [], d
assert len(d["merge_commit"]) == 40, d
assert [x["folder"] for x in d["sources"]] == ["repo-a", "repo-b"], d
assert all(x["branch"] == "main" and len(x["commit"]) == 40 and x["commits"] == 2 for x in d["sources"]), d
PYEOF
[ -f "$TMP/hasil-json-gabung/repo-a/isi.txt" ] || gagal "gabung --json tidak menulis hasil"

# 20. --dry-run --json: rencana terselesaikan jadi satu objek JSON,
# output tidak dibuat; kegagalan berkode JSON
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-dry-json" --dry-run --json > "$TMP/out20.json" \
  || gagal "dry-run --json harusnya lolos"
python3 - "$TMP/out20.json" <<'PYEOF' || gagal "json dry-run lolos tidak valid/isinya salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and d["dry_run"] is True, d
assert d["merge_parent_count"] == 2 and d["failures"] == [], d
assert [x["folder"] for x in d["sources"]] == ["repo-a", "repo-b"], d
assert all(x["branch"] == "main" and len(x["commit"]) == 40 for x in d["sources"]), d
assert all(isinstance(x["commits"], int) and x["commits"] == 2 for x in d["sources"]), d
PYEOF
[ ! -e "$TMP/hasil-dry-json" ] || gagal "dry-run --json menulis folder output"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-dry-json-gagal" --dry-run --json --branch-a tidak-ada > "$TMP/out20b.json" 2>/dev/null \
  && gagal "dry-run --json branch tidak ada harusnya gagal"
python3 - "$TMP/out20b.json" <<'PYEOF' || gagal "json dry-run branch tidak ada tidak berkode branch_not_found"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is False and d["dry_run"] is True, d
assert d["sources"] == [] and d["merge_parent_count"] is None, d
assert [f["code"] for f in d["failures"]] == ["branch_not_found"], d
PYEOF
[ ! -e "$TMP/hasil-dry-json-gagal" ] || gagal "dry-run --json gagal menulis folder output"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/penuh" --dry-run --json > "$TMP/out20c.json" 2>/dev/null \
  && gagal "dry-run --json output berisi harusnya gagal"
grep -q '"code":"output_not_empty"' "$TMP/out20c.json" || gagal "json dry-run output berisi tidak berkode output_not_empty"
[ "$(cat "$TMP/penuh/lama.txt")" = "jangan hilang" ] || gagal "isi lama output berubah di dry-run --json"
"$BIN" --json "$TMP/repo-a" "$TMP/repo-b" "$TMP/penuh" > "$TMP/out20d.json" 2>/dev/null \
  && gagal "gabung --json output berisi harusnya gagal"
python3 - "$TMP/out20d.json" <<'PYEOF' || gagal "json gabung gagal tidak valid/berkode salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is False and d["merge_commit"] is None and d["sources"] == [], d
assert [f["code"] for f in d["failures"]] == ["output_not_empty"], d
PYEOF
[ "$(cat "$TMP/penuh/lama.txt")" = "jangan hilang" ] || gagal "isi lama output berubah di gabung --json gagal"
"$BIN" --json "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-json-branch" --branch-a tidak-ada > "$TMP/out20f.json" 2>/dev/null \
  && gagal "gabung --json branch tidak ada harusnya gagal"
grep -q '"code":"branch_not_found"' "$TMP/out20f.json" || gagal "json gabung branch tidak ada tidak berkode branch_not_found"
[ ! -e "$TMP/hasil-json-branch" ] || gagal "gabung --json gagal tengah tidak dibersihkan"
# kegagalan awal dry-run --json juga satu objek JSON berkode
"$BIN" "$TMP/repo-a" "$TMP/./repo-a" "$TMP/hasil-dry-duplikat" --dry-run --json > "$TMP/out20e.json" 2>/dev/null \
  && gagal "dry-run --json sumber duplikat harusnya gagal"
grep -q '"code":"duplicate_source"' "$TMP/out20e.json" || gagal "json dry-run duplikat tidak berkode duplicate_source"
[ ! -e "$TMP/hasil-dry-duplikat" ] || gagal "dry-run --json duplikat menulis folder output"

# 21. --message: pesan commit gabungan kustom, trailer tetap otomatis,
# pesan kosong/trailer palsu ditolak invalid_message sebelum menulis
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-pesan" --dry-run --json --message "gabung buat rilis" > "$TMP/out21.json" \
  || gagal "dry-run --json --message harusnya lolos"
python3 - "$TMP/out21.json" <<'PYEOF' || gagal "json dry-run --message isinya salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and d["message"] == "gabung buat rilis", d
PYEOF
[ ! -e "$TMP/hasil-pesan" ] || gagal "dry-run --message menulis folder output"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-pesan" --json --message "gabung buat rilis" > "$TMP/out21b.json" \
  || gagal "gabung --json --message harusnya lolos"
python3 - "$TMP/out21b.json" <<'PYEOF' || gagal "json gabung --message isinya salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and d["message"] == "gabung buat rilis" and len(d["merge_commit"]) == 40, d
PYEOF
SUBJEK=$(git -C "$TMP/hasil-pesan" log -1 --format=%s)
[ "$SUBJEK" = "gabung buat rilis" ] || gagal "subjek commit gabungan bukan pesan kustom: $SUBJEK"
git -C "$TMP/hasil-pesan" log -1 --format=%B | grep -q "^Hiji-Source: repo-a main " \
  || gagal "trailer Hiji-Source hilang sesudah pesan kustom"
"$BIN" --verify "$TMP/hasil-pesan" "$TMP/repo-a" "$TMP/repo-b" --json > "$TMP/out21c.json" \
  || gagal "verify hasil berpesan kustom harusnya lolos"
grep -q '"ok":true' "$TMP/out21c.json" || gagal "verify pesan kustom tidak ok"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-pesan-kosong" --json --message "   " > "$TMP/out21d.json" 2>/dev/null \
  && gagal "--message kosong harusnya gagal"
grep -q '"code":"invalid_message"' "$TMP/out21d.json" || gagal "--message kosong tidak berkode invalid_message"
[ ! -e "$TMP/hasil-pesan-kosong" ] || gagal "--message kosong menulis folder output"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-pesan-palsu" --json --message "judul
Hiji-Source: repo-a main 0123456789abcdef0123456789abcdef01234567" > "$TMP/out21e.json" 2>/dev/null \
  && gagal "--message berisi trailer palsu harusnya gagal"
grep -q '"code":"invalid_message"' "$TMP/out21e.json" || gagal "trailer palsu tidak berkode invalid_message"
[ ! -e "$TMP/hasil-pesan-palsu" ] || gagal "trailer palsu menulis folder output"
"$BIN" --verify "$TMP/hasil-pesan" "$TMP/repo-a" "$TMP/repo-b" --message "tidak boleh" 2>/dev/null \
  && gagal "--message bareng --verify harusnya gagal"
# tanpa --message, message di JSON null dan subjek bawaan tetap
grep -q '"message":null' "$TMP/out19d.json" || gagal "gabung --json tanpa --message harusnya message null"

# 22. --author: author+committer commit gabungan, flag eksplisit menang
# lawan environment, bentuk rusak ditolak invalid_author sebelum menulis
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-author" --dry-run --json --author "Nama Kamu <kamu@example.com>" > "$TMP/out22.json" \
  || gagal "dry-run --json --author harusnya lolos"
python3 - "$TMP/out22.json" <<'PYEOF2' || gagal "json dry-run --author isinya salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and d["author"] == "Nama Kamu <kamu@example.com>", d
PYEOF2
[ ! -e "$TMP/hasil-author" ] || gagal "dry-run --author menulis folder output"
GIT_AUTHOR_NAME="Env Salah" GIT_AUTHOR_EMAIL="env@salah.example" \
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-author" --json --author "Nama Kamu <kamu@example.com>" > "$TMP/out22b.json" \
  || gagal "gabung --json --author harusnya lolos"
python3 - "$TMP/out22b.json" <<'PYEOF2' || gagal "json gabung --author isinya salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and d["author"] == "Nama Kamu <kamu@example.com>", d
PYEOF2
[ "$(git -C "$TMP/hasil-author" log -1 --format='%an <%ae>')" = "Nama Kamu <kamu@example.com>" ] \
  || gagal "author commit gabungan bukan --author"
[ "$(git -C "$TMP/hasil-author" log -1 --format='%cn <%ce>')" = "hiji <hiji@localhost>" ] \
  || gagal "committer commit gabungan harusnya tetap hiji"
"$BIN" --verify "$TMP/hasil-author" "$TMP/repo-a" "$TMP/repo-b" --json > "$TMP/out22c.json" \
  || gagal "verify hasil ber-author harusnya lolos"
grep -q '"ok":true' "$TMP/out22c.json" || gagal "verify ber-author tidak ok"
for buruk in "Nama Kamu" "<kamu@example.com>" "Nama <bukan-email>" "Nama <a@b@c.com>"; do
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-author-buruk" --json --author "$buruk" > "$TMP/out22d.json" 2>/dev/null \
    && gagal "--author rusak harusnya gagal: $buruk"
  grep -q '"code":"invalid_author"' "$TMP/out22d.json" || gagal "--author rusak tidak berkode invalid_author: $buruk"
  [ ! -e "$TMP/hasil-author-buruk" ] || gagal "--author rusak menulis folder output: $buruk"
done
"$BIN" --verify "$TMP/hasil-author" "$TMP/repo-a" "$TMP/repo-b" --author "Nama <kamu@example.com>" 2>/dev/null \
  && gagal "--author bareng --verify harusnya gagal"
grep -q '"author":null' "$TMP/out19d.json" || gagal "gabung --json tanpa --author harusnya author null"

# 23. --date: tanggal author+committer commit gabungan persis,
# bentuk rusak/tanpa zona/sebelum epoch ditolak invalid_date
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-date" --dry-run --json --date "2026-12-27T01:01:00+07:00" > "$TMP/out23.json" \
  || gagal "dry-run --json --date harusnya lolos"
python3 - "$TMP/out23.json" <<'PYEOF3' || gagal "json dry-run --date isinya salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and d["date"] == "2026-12-27T01:01:00+07:00", d
PYEOF3
[ ! -e "$TMP/hasil-date" ] || gagal "dry-run --date menulis folder output"
GIT_AUTHOR_DATE="2020-01-01T00:00:00Z" GIT_COMMITTER_DATE="2020-01-01T00:00:00Z" \
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-date" --json --date "2026-12-27T01:01:00+07:00" > "$TMP/out23b.json" \
  || gagal "gabung --json --date harusnya lolos"
grep -q '"date":"2026-12-27T01:01:00+07:00"' "$TMP/out23b.json" || gagal "json gabung --date salah"
[ "$(git -C "$TMP/hasil-date" log -1 --format='%aI')" = "2026-12-27T01:01:00+07:00" ] \
  || gagal "author date commit gabungan bukan --date"
[ "$(git -C "$TMP/hasil-date" log -1 --format='%cI')" = "2026-12-27T01:01:00+07:00" ] \
  || gagal "committer date commit gabungan bukan --date"
"$BIN" --verify "$TMP/hasil-date" "$TMP/repo-a" "$TMP/repo-b" --json > "$TMP/out23c.json" \
  || gagal "verify hasil ber-date harusnya lolos"
for buruk in "2026-12-27" "2026-12-27T01:01:00" "2026-02-30T01:01:00Z" "1969-12-31T23:59:59Z" "besok"; do
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-date-buruk" --json --date "$buruk" > "$TMP/out23d.json" 2>/dev/null \
    && gagal "--date rusak harusnya gagal: $buruk"
  grep -q '"code":"invalid_date"' "$TMP/out23d.json" || gagal "--date rusak tidak berkode invalid_date: $buruk"
  [ ! -e "$TMP/hasil-date-buruk" ] || gagal "--date rusak menulis folder output: $buruk"
done
"$BIN" --verify "$TMP/hasil-date" "$TMP/repo-a" "$TMP/repo-b" --date "2026-12-27T01:01:00+07:00" 2>/dev/null \
  && gagal "--date bareng --verify harusnya gagal"
grep -q '"date":null' "$TMP/out19d.json" || gagal "gabung --json tanpa --date harusnya date null"

# 24. --committer: committer commit gabungan, flag menang lawan
# environment, author tidak ikut berubah, rusak ditolak sebelum menulis
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-committer" --dry-run --json --committer "Rilis Bot <rilis@example.com>" > "$TMP/out24.json" \
  || gagal "dry-run --json --committer harusnya lolos"
grep -q '"committer":"Rilis Bot <rilis@example.com>"' "$TMP/out24.json" || gagal "json dry-run --committer salah"
[ ! -e "$TMP/hasil-committer" ] || gagal "dry-run --committer menulis folder output"
GIT_COMMITTER_NAME="Env Bot" GIT_COMMITTER_EMAIL="env@example.com" \
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-committer" --json --author "Penulis <penulis@example.com>" --committer "Rilis Bot <rilis@example.com>" > "$TMP/out24b.json" \
  || gagal "gabung --json --committer harusnya lolos"
grep -q '"committer":"Rilis Bot <rilis@example.com>"' "$TMP/out24b.json" || gagal "json gabung --committer salah"
[ "$(git -C "$TMP/hasil-committer" log -1 --format='%cn <%ce>')" = "Rilis Bot <rilis@example.com>" ] \
  || gagal "committer commit gabungan bukan --committer"
[ "$(git -C "$TMP/hasil-committer" log -1 --format='%an <%ae>')" = "Penulis <penulis@example.com>" ] \
  || gagal "--committer mengubah author"
"$BIN" --verify "$TMP/hasil-committer" "$TMP/repo-a" "$TMP/repo-b" --json > "$TMP/out24c.json" \
  || gagal "verify hasil ber-committer harusnya lolos"
for buruk in "Rilis Bot" "<rilis@example.com>" "Rilis <bukan-email>" "Rilis <a@b@c.com>"; do
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-committer-buruk" --json --committer "$buruk" > "$TMP/out24d.json" 2>/dev/null \
    && gagal "--committer rusak harusnya gagal: $buruk"
  grep -q '"code":"invalid_committer"' "$TMP/out24d.json" || gagal "--committer rusak tidak berkode invalid_committer: $buruk"
  [ ! -e "$TMP/hasil-committer-buruk" ] || gagal "--committer rusak menulis folder output: $buruk"
done
"$BIN" --verify "$TMP/hasil-committer" "$TMP/repo-a" "$TMP/repo-b" --committer "Rilis <rilis@example.com>" 2>/dev/null \
  && gagal "--committer bareng --verify harusnya gagal"
grep -q '"committer":null' "$TMP/out19d.json" || gagal "gabung --json tanpa --committer harusnya committer null"

# 25. --trailer: trailer kustom berulang urut di JSON dry-run+gabung,
# tertulis sebelum blok Hiji-Source, kunci Hiji- palsu dan bentuk
# rusak ditolak invalid_trailer sebelum menulis, bareng --verify
# ditolak sebelum memeriksa, tanpa flag trailers [], verify hasil
# bertrailer dan hasil lama sama-sama lolos

# --- Blok 119: confusable Kiril/Yunani (0.87.0) ---
AKIRIL119=$(python3 -c "print(chr(0x430))")
CKIRIL119=$(python3 -c "print(chr(0x441))")
OYUNANI119=$(python3 -c "print(chr(0x3bf))")
"$BIN" --output "$TMP/hasil119-yunani" \
  "$TMP/lipat118-sumber/repo-a" \
  "$TMP/lipat118-sumber/repo-b" \
  --nama "${OYUNANI119}mega" --nama omega --json \
  > "$TMP/out119-yunani.json" 2>/dev/null
KODE119=$?
[ "$KODE119" -eq 1 ] \
  || gagal "omega Yunani exit-nya $KODE119, harusnya 1"
grep -q '"code":"path_confusable_collision"' \
  "$TMP/out119-yunani.json" \
  || gagal "omega Yunani kodenya bukan path_confusable_collision"
[ ! -e "$TMP/hasil119-yunani" ] \
  || gagal "omega Yunani meninggalkan output"
# nama tunggal menjadi cadangan sesudah pemetaan
"$BIN" --output "$TMP/hasil119-con" \
  "$TMP/lipat118-sumber/repo-a" \
  "$TMP/lipat118-sumber/repo-b" \
  --nama "${CKIRIL119}on" --nama web --json \
  > "$TMP/out119-con.json" 2>/dev/null
KODE119=$?
[ "$KODE119" -eq 1 ] \
  || gagal "con Kiril exit-nya $KODE119, harusnya 1"
grep -q '"code":"invalid_folder_name"' \
  "$TMP/out119-con.json" \
  || gagal "con Kiril kodenya bukan invalid_folder_name"
[ ! -e "$TMP/hasil119-con" ] \
  || gagal "con Kiril meninggalkan output"
# nama Kiril tunggal tanpa pasangan lolos persis
"$BIN" --output "$TMP/hasil119-tunggal" \
  "$TMP/lipat118-sumber/repo-a" \
  "$TMP/lipat118-sumber/repo-b" \
  --nama "${AKIRIL119}pi" --nama web > /dev/null \
  || gagal "gabung api Kiril tunggal harusnya lolos"
[ "$(cat "$TMP/hasil119-tunggal/${AKIRIL119}pi/isi.txt")" = "isi A118" ] \
  || gagal "isi folder api Kiril tunggal salah"
"$BIN" --help > "$TMP/help119.txt" || gagal "help 119 gagal"
grep -qF 'path_confusable_collision' "$TMP/help119.txt" \
  || gagal "help tidak menyebut path_confusable_collision"
grep -qF 'since 0.87.0' "$TMP/help119.txt" \
  || gagal "help tidak menyebut sejak 0.87.0"
grep -qF 'path_confusable_collision' "$AKAR/README.md" \
  || gagal "README tidak menyebut path_confusable_collision"

[ "$("$BIN" --version)" = "hiji 0.87.0" ] || gagal "version bukan hiji 0.87.0"
grep -q -- "--trailer" "$TMP/help.txt" || gagal "help tidak menyebut --trailer"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-trailer" --dry-run --json \
  --trailer "Rilis=0.12.0" \
  --trailer "Peninjau=Sinta <sinta@example.com>" \
  --trailer "Peninjau=Bima <bima@example.com>" \
  --trailer "Catatan=a=b" > "$TMP/out25.json" \
  || gagal "dry-run --json --trailer harusnya lolos"
python3 - "$TMP/out25.json" <<'PYEOF4' || gagal "json dry-run --trailer isinya salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and d["dry_run"] is True, d
assert d["trailers"] == [
    {"key": "Rilis", "value": "0.12.0"},
    {"key": "Peninjau", "value": "Sinta <sinta@example.com>"},
    {"key": "Peninjau", "value": "Bima <bima@example.com>"},
    {"key": "Catatan", "value": "a=b"},
], d
PYEOF4
[ ! -e "$TMP/hasil-trailer" ] || gagal "dry-run --trailer menulis folder output"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-trailer" --json \
  --trailer "Rilis=0.12.0" \
  --trailer "Peninjau=Sinta <sinta@example.com>" \
  --trailer "Peninjau=Bima <bima@example.com>" \
  --trailer "Catatan=a=b" > "$TMP/out25b.json" \
  || gagal "gabung --json --trailer harusnya lolos"
python3 - "$TMP/out25b.json" <<'PYEOF4' || gagal "json gabung --trailer isinya salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and len(d["merge_commit"]) == 40, d
assert [t["key"] for t in d["trailers"]] == ["Rilis", "Peninjau", "Peninjau", "Catatan"], d
assert d["trailers"][0] == {"key": "Rilis", "value": "0.12.0"}, d
PYEOF4
git -C "$TMP/hasil-trailer" log -1 --format=%B > "$TMP/pesan-trailer.txt"
python3 - "$TMP/pesan-trailer.txt" <<'PYEOF4' || gagal "trailer kustom tidak urut sebelum Hiji-Source di commit gabungan"
import sys
baris = [l for l in open(sys.argv[1]).read().splitlines() if l.strip()]
kustom = ["Rilis: 0.12.0",
          "Peninjau: Sinta <sinta@example.com>",
          "Peninjau: Bima <bima@example.com>",
          "Catatan: a=b"]
posisi = [baris.index(k) for k in kustom]
assert posisi == sorted(posisi), baris
hiji = [i for i, l in enumerate(baris) if l.startswith("Hiji-Source: ")]
assert len(hiji) == 2 and max(posisi) < min(hiji), baris
assert hiji == [len(baris) - 2, len(baris) - 1], baris
PYEOF4
"$BIN" --verify "$TMP/hasil-trailer" "$TMP/repo-a" "$TMP/repo-b" --json > "$TMP/out25c.json" \
  || gagal "verify hasil bertrailer kustom harusnya lolos"
grep -q '"ok":true' "$TMP/out25c.json" || gagal "verify bertrailer tidak ok"
"$BIN" --verify "$TMP/hasil-json-gabung" "$TMP/repo-a" "$TMP/repo-b" --json > "$TMP/out25d.json" \
  || gagal "verify hasil lama tanpa trailer kustom harusnya lolos"
grep -q '"ok":true' "$TMP/out25d.json" || gagal "verify hasil lama tidak ok"
# tanpa --trailer, trailers [] di JSON gabung dan dry-run lama
grep -q '"trailers":\[\]' "$TMP/out19d.json" || gagal "gabung --json tanpa --trailer harusnya trailers []"
grep -q '"trailers":\[\]' "$TMP/out20.json" || gagal "dry-run --json tanpa --trailer harusnya trailers []"
# teks tanpa --json tetap ringkasan lama
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-trailer-teks" --trailer "Rilis=0.12.0" > "$TMP/out25e.txt" \
  || gagal "gabung teks --trailer harusnya lolos"
grep -q "beres, repo gabungan jadi" "$TMP/out25e.txt" || gagal "ringkasan teks --trailer berubah"
grep -q "trailers" "$TMP/out25e.txt" && gagal "ringkasan teks --trailer memuat field JSON"
# bentuk rusak: semua invalid_trailer, satu objek JSON, tanpa output
KUNCI_PANJANG=$(printf 'K%.0s' $(seq 1 65))
NILAI_PANJANG=$(printf 'x%.0s' $(seq 1 513))
for buruk in "Hiji-Source=palsu" "hiji-source=palsu" "HIJI-APA-SAJA=palsu" \
  "tanpa-sama-dengan" "=nilai" "1Kunci=nilai" "-Kunci=nilai" \
  "Kunci_rusak=nilai" "Kunci=" "Kunci= nilai" \
  "$KUNCI_PANJANG=nilai" "Kunci=$NILAI_PANJANG" \
  $'Kunci=nilai\nbaris-baru' $'Kunci=nilai\x01'; do
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-trailer-buruk" --json --trailer "$buruk" > "$TMP/out25f.json" 2>/dev/null \
    && gagal "--trailer rusak harusnya gagal: $buruk"
  python3 - "$TMP/out25f.json" <<'PYEOF4' || gagal "--trailer rusak tidak satu objek JSON invalid_trailer"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is False, d
assert [f["code"] for f in d["failures"]] == ["invalid_trailer"], d
PYEOF4
  [ ! -e "$TMP/hasil-trailer-buruk" ] || gagal "--trailer rusak menulis folder output: $buruk"
done
# lewat batas jumlah dan total
ARGS_BANYAK=()
for i in $(seq 1 17); do ARGS_BANYAK+=(--trailer "Kunci$i=nilai"); done
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-trailer-buruk" --json "${ARGS_BANYAK[@]}" > "$TMP/out25g.json" 2>/dev/null \
  && gagal "17 trailer harusnya gagal"
grep -q '"code":"invalid_trailer"' "$TMP/out25g.json" || gagal "17 trailer tidak berkode invalid_trailer"
[ ! -e "$TMP/hasil-trailer-buruk" ] || gagal "17 trailer menulis folder output"
NILAI_510=$(printf 'x%.0s' $(seq 1 510))
ARGS_TOTAL=()
for i in $(seq 1 9); do ARGS_TOTAL+=(--trailer "K=$NILAI_510"); done
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-trailer-buruk" --json "${ARGS_TOTAL[@]}" > "$TMP/out25h.json" 2>/dev/null \
  && gagal "total trailer lewat 4096 harusnya gagal"
grep -q '"code":"invalid_trailer"' "$TMP/out25h.json" || gagal "total trailer lewat batas tidak berkode invalid_trailer"
[ ! -e "$TMP/hasil-trailer-buruk" ] || gagal "total trailer lewat batas menulis folder output"
# dry-run --json trailer palsu juga invalid_trailer tanpa output
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-trailer-buruk" --dry-run --json --trailer "Hiji-Source=palsu" > "$TMP/out25i.json" 2>/dev/null \
  && gagal "dry-run --trailer palsu harusnya gagal"
grep -q '"code":"invalid_trailer"' "$TMP/out25i.json" || gagal "dry-run trailer palsu tidak berkode invalid_trailer"
[ ! -e "$TMP/hasil-trailer-buruk" ] || gagal "dry-run trailer palsu menulis folder output"
# bareng --verify ditolak invalid_trailer sebelum memeriksa apa pun:
# output tidak ada pun kodenya invalid_trailer, bukan output_missing
"$BIN" --verify "$TMP/tidak-ada-trailer" "$TMP/repo-a" "$TMP/repo-b" --trailer "Rilis=0.12.0" --json > "$TMP/out25j.json" 2>/dev/null \
  && gagal "--trailer bareng --verify harusnya gagal"
python3 - "$TMP/out25j.json" <<'PYEOF4' || gagal "--trailer bareng --verify tidak satu objek JSON invalid_trailer"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is False, d
assert [f["code"] for f in d["failures"]] == ["invalid_trailer"], d
PYEOF4
"$BIN" --verify "$TMP/hasil-trailer" "$TMP/repo-a" "$TMP/repo-b" --trailer "Rilis=0.12.0" 2>/dev/null \
  && gagal "--trailer bareng --verify teks harusnya gagal"

# --gpg-sign: kunci tes sementara, bukan kunci pengguna
export GNUPGHOME="$TMP/gnupg"; mkdir -p "$GNUPGHOME"; chmod 700 "$GNUPGHOME"
gpg --batch --pinentry-mode loopback --passphrase '' --quick-generate-key \
  'Tes Hiji <tes@contoh.id>' ed25519 sign never >/dev/null 2>&1 \
  || gagal "buat kunci gpg tes gagal"
KEYID=$(gpg --list-secret-keys --with-colons | awk -F: '/^sec:/{print $5; exit}')
[ -n "$KEYID" ] || gagal "keyid tes kosong"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-gpg" --gpg-sign="$KEYID" --json > "$TMP/out26.json" \
  || gagal "gabung --gpg-sign harusnya lolos"
grep -q "\"gpg_sign\":\"$KEYID\"" "$TMP/out26.json" || gagal "gpg_sign keyid tidak tampil di JSON gabung"
git -C "$TMP/hasil-gpg" cat-file commit HEAD | grep -q '^gpgsig ' \
  || gagal "commit gabungan tidak bertanda tangan"
"$BIN" --verify "$TMP/hasil-gpg" "$TMP/repo-a" "$TMP/repo-b" --json > "$TMP/out26b.json" \
  || gagal "verify hasil bertanda tangan harusnya lolos"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-gpg-dry" --dry-run --json --gpg-sign > "$TMP/out26c.json" \
  || gagal "dry-run --gpg-sign harusnya lolos"
grep -q '"gpg_sign":true' "$TMP/out26c.json" || gagal "dry-run gpg_sign bukan true"
[ ! -e "$TMP/hasil-gpg-dry" ] || gagal "dry-run --gpg-sign menulis output"
# keyid ngarang: invalid_gpg_key sebelum menulis
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-gpg-buruk" --json --gpg-sign=DEADBEEFDEADBEEF > "$TMP/out26d.json" 2>/dev/null \
  && gagal "--gpg-sign keyid ngarang harusnya gagal"
grep -q '"code":"invalid_gpg_key"' "$TMP/out26d.json" || gagal "keyid ngarang tidak berkode invalid_gpg_key"
[ ! -e "$TMP/hasil-gpg-buruk" ] || gagal "keyid ngarang menulis output"
# bareng --verify: invalid_gpg_sign sebelum memeriksa apa pun
"$BIN" --verify "$TMP/tidak-ada-gpg" "$TMP/repo-a" "$TMP/repo-b" --gpg-sign --json > "$TMP/out26e.json" 2>/dev/null \
  && gagal "--gpg-sign bareng --verify harusnya gagal"
grep -q '"code":"invalid_gpg_sign"' "$TMP/out26e.json" || gagal "--gpg-sign bareng verify tidak berkode invalid_gpg_sign"
# --no-gpg-sign mengalahkan config commit.gpgsign=true; flag terakhir menang
printf '[commit]\n\tgpgsign = true\n[user]\n\tsigningkey = %s\n' "$KEYID" > "$TMP/gitconfig-tes"
GIT_CONFIG_GLOBAL="$TMP/gitconfig-tes" "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-nogpg" \
  --gpg-sign="$KEYID" --no-gpg-sign --json > "$TMP/out26f.json" \
  || gagal "gabung --no-gpg-sign harusnya lolos"
grep -q '"gpg_sign":false' "$TMP/out26f.json" || gagal "gpg_sign bukan false sesudah --no-gpg-sign terakhir"
git -C "$TMP/hasil-nogpg" cat-file commit HEAD | grep -q '^gpgsig ' \
  && gagal "--no-gpg-sign kalah lawan config commit.gpgsign"
# gagal tanda tangan di tengah (gpg.program palsu, masukan Heimdall):
# output dibersihkan, kode gpg_sign_failed
printf '[gpg]\n\tprogram = /bin/false\n' > "$TMP/gitconfig-gpg-gagal"
GIT_CONFIG_GLOBAL="$TMP/gitconfig-gpg-gagal" "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-gpg-gagal" \
  --gpg-sign="$KEYID" --json > "$TMP/out26g.json" 2>/dev/null \
  && gagal "tanda tangan gagal di tengah harusnya gagal"
grep -q '"code":"gpg_sign_failed"' "$TMP/out26g.json" || gagal "gagal tengah tidak berkode gpg_sign_failed"
[ ! -e "$TMP/hasil-gpg-gagal" ] || gagal "gagal tengah meninggalkan output setengah jadi"
unset GNUPGHOME

# 27. --signoff: Signed-off-by berulang baris terakhir blok
# trailer sesudah trailer kustom dan blok Hiji-Source, duplikat
# persis jadi satu, signoff null/signoffs [] tanpa flag,
# identitas rusak invalid_signoff_identity sebelum menulis,
# bareng --verify ditolak invalid_signoff sebelum memeriksa,
# verify hasil ber-signoff dan hasil lama sama-sama lolos
grep -q -- "--signoff" "$TMP/help.txt" || gagal "help tidak menyebut --signoff"
"$BIN" --output "$TMP/hasil-signoff" "$TMP/repo-a" "$TMP/repo-b" --dry-run --json \
  --trailer "Rilis=0.14.0" \
  --signoff "Penulis <penulis@example.com>" \
  --signoff "Peninjau <peninjau@example.com>" \
  --signoff "Penulis <penulis@example.com>" > "$TMP/out27.json" \
  || gagal "dry-run --json --signoff harusnya lolos"
python3 - "$TMP/out27.json" <<'PYEOF5' || gagal "json dry-run --signoff isinya salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and d["dry_run"] is True, d
assert d["signoffs"] == ["Penulis <penulis@example.com>",
                         "Peninjau <peninjau@example.com>"], d
assert d["signoff"] == ("Signed-off-by: Penulis <penulis@example.com>\n"
                        "Signed-off-by: Peninjau <peninjau@example.com>"), d
PYEOF5
[ ! -e "$TMP/hasil-signoff" ] || gagal "dry-run --signoff menulis folder output"
"$BIN" --output "$TMP/hasil-signoff" "$TMP/repo-a" "$TMP/repo-b" --json \
  --trailer "Rilis=0.14.0" \
  -s "Penulis <penulis@example.com>" \
  --signoff "Peninjau <peninjau@example.com>" \
  --signoff "Penulis <penulis@example.com>" > "$TMP/out27b.json" \
  || gagal "gabung --json --signoff harusnya lolos"
python3 - "$TMP/out27b.json" <<'PYEOF5' || gagal "json gabung --signoff isinya salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and len(d["merge_commit"]) == 40, d
assert d["signoffs"] == ["Penulis <penulis@example.com>",
                         "Peninjau <peninjau@example.com>"], d
assert d["signoff"].startswith("Signed-off-by: Penulis "), d
PYEOF5
git -C "$TMP/hasil-signoff" log -1 --format=%B > "$TMP/pesan-signoff.txt"
python3 - "$TMP/pesan-signoff.txt" <<'PYEOF5' || gagal "Signed-off-by tidak urut di commit gabungan"
import sys
baris = [l for l in open(sys.argv[1]).read().splitlines() if l.strip()]
urutan = ["Rilis: 0.14.0",
          "Signed-off-by: Penulis <penulis@example.com>",
          "Signed-off-by: Peninjau <peninjau@example.com>"]
posisi = [baris.index(k) for k in urutan]
assert posisi == sorted(posisi), baris
assert baris.count("Signed-off-by: Penulis <penulis@example.com>") == 1, baris
hiji = [i for i, l in enumerate(baris) if l.startswith("Hiji-Source: ")]
assert len(hiji) == 2 and baris.index("Rilis: 0.14.0") < min(hiji), baris
assert max(hiji) < posisi[1], baris
assert baris[-2:] == urutan[1:], baris
PYEOF5
"$BIN" --verify "$TMP/hasil-signoff" "$TMP/repo-a" "$TMP/repo-b" --json > "$TMP/out27c.json" \
  || gagal "verify hasil ber-signoff harusnya lolos"
grep -q '"ok":true' "$TMP/out27c.json" || gagal "verify ber-signoff tidak ok"
grep -q '"signoffs":\[\]' "$TMP/out19d.json" || gagal "gabung --json tanpa --signoff harusnya signoffs []"
grep -q '"signoffs":\[\]' "$TMP/out20.json" || gagal "dry-run --json tanpa --signoff harusnya signoffs []"
grep -q '"signoff":null' "$TMP/out19d.json" || gagal "gabung --json tanpa --signoff harusnya signoff null"
grep -q '"signoff":null' "$TMP/out20.json" || gagal "dry-run --json tanpa --signoff harusnya signoff null"
for buruk in "" "   " "Penulis" "Penulis penulis@example.com" \
  "<penulis@example.com>" "Penulis <>" \
  "Hiji-Source: a <a@example.com>" $'Penulis\nBaru <penulis@example.com>'; do
  # "Penulis" polos sekarang terbaca repo sesudah --signoff
  # telanjang; bentuk eksplisit rusaknya lewat --signoff=
  if [ "$buruk" = "Penulis" ]; then ARGS_BURUK=(--signoff=Penulis); else ARGS_BURUK=(--signoff "$buruk"); fi
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-signoff-buruk" --json "${ARGS_BURUK[@]}" > "$TMP/out27d.json" 2>/dev/null \
    && gagal "--signoff rusak harusnya gagal: $buruk"
  grep -q '"code":"invalid_signoff_identity"' "$TMP/out27d.json" || gagal "--signoff rusak tidak berkode invalid_signoff_identity: $buruk"
  [ ! -e "$TMP/hasil-signoff-buruk" ] || gagal "--signoff rusak menulis folder output: $buruk"
done
ARGS_SIGNOFF=()
for i in $(seq 1 17); do ARGS_SIGNOFF+=(--signoff "Nama$i <nama$i@example.com>"); done
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-signoff-buruk" --json "${ARGS_SIGNOFF[@]}" > "$TMP/out27e.json" 2>/dev/null \
  && gagal "17 signoff harusnya gagal"
grep -q '"code":"invalid_signoff"' "$TMP/out27e.json" || gagal "17 signoff tidak berkode invalid_signoff"
[ ! -e "$TMP/hasil-signoff-buruk" ] || gagal "17 signoff menulis folder output"
"$BIN" --verify "$TMP/tidak-ada-signoff" "$TMP/repo-a" "$TMP/repo-b" \
  --signoff "Penulis <penulis@example.com>" --json > "$TMP/out27f.json" 2>/dev/null \
  && gagal "--signoff bareng --verify harusnya gagal"
grep -q '"code":"invalid_signoff"' "$TMP/out27f.json" || gagal "--signoff bareng verify tidak berkode invalid_signoff"


# 28. --signoff telanjang: identitas author yang berlaku
# (flag --author > GIT_AUTHOR sepasang > config sepasang,
# sebagian gagal tidak dicampur, --committer tidak menentukan,
# run 29 Des 17.01 Hephaestus/Nuwa/Persephone)
"$BIN" --output "$TMP/hasil-signoff-telanjang" "$TMP/repo-a" "$TMP/repo-b" \
  --dry-run --json -s > "$TMP/out28.json" \
  || gagal "dry-run -s telanjang harusnya lolos"
grep -q '"signoffs":\["Tes <tes@contoh.id>"\]' "$TMP/out28.json" \
  || gagal "-s telanjang tidak memakai environment author"
grep -q '"signoff":"Signed-off-by: Tes <tes@contoh.id>"' "$TMP/out28.json" \
  || gagal "field signoff dry-run bukan baris trailer persis"
[ ! -e "$TMP/hasil-signoff-telanjang" ] || gagal "dry-run -s menulis folder output"
# flag --author menang lawan environment author; --committer
# beda tidak ikut menentukan signoff
"$BIN" -s "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-signoff-telanjang" --json \
  --author "Flag <flag@example.com>" \
  --committer "Lain <lain@example.com>" \
  --signoff "Flag <flag@example.com>" > "$TMP/out28b.json" \
  || gagal "gabung -s telanjang di depan repo harusnya lolos"
grep -q '"signoffs":\["Flag <flag@example.com>"\]' "$TMP/out28b.json" \
  || gagal "--author tidak menang atau dedupe campuran gagal"
git -C "$TMP/hasil-signoff-telanjang" log -1 --format=%B \
  | grep -qx "Signed-off-by: Flag <flag@example.com>" \
  || gagal "Signed-off-by telanjang tidak ada di commit gabungan"
mkdir -p "$TMP/home-config"
printf '[user]\n\tname = Config\n\temail = config@example.com\n' > "$TMP/home-config/.gitconfig"
env -u GIT_AUTHOR_NAME -u GIT_AUTHOR_EMAIL \
  GIT_CONFIG_GLOBAL="$TMP/home-config/.gitconfig" GIT_CONFIG_NOSYSTEM=1 \
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-signoff-config" \
  --dry-run --json --signoff > "$TMP/out28c.json" \
  || gagal "--signoff telanjang dari config harusnya lolos"
grep -q '"signoffs":\["Config <config@example.com>"\]' "$TMP/out28c.json" \
  || gagal "--signoff telanjang tidak memakai config git"
env -u GIT_AUTHOR_EMAIL GIT_CONFIG_GLOBAL="$TMP/home-config/.gitconfig" GIT_CONFIG_NOSYSTEM=1 \
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-signoff-sebagian" \
  --json -s > "$TMP/out28d.json" 2>/dev/null \
  && gagal "environment author sebagian harusnya gagal"
grep -q '"code":"invalid_signoff_identity"' "$TMP/out28d.json" \
  || gagal "environment sebagian tidak berkode invalid_signoff_identity"
[ ! -e "$TMP/hasil-signoff-sebagian" ] || gagal "environment sebagian menulis output"
mkdir -p "$TMP/home-kosong"
# --committer saja tidak memasok identitas signoff
env -u GIT_AUTHOR_NAME -u GIT_AUTHOR_EMAIL \
  GIT_CONFIG_GLOBAL="$TMP/home-kosong/.gitconfig" GIT_CONFIG_NOSYSTEM=1 \
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-signoff-sebagian" \
  --json --signoff --committer "Bot <bot@example.com>" > "$TMP/out28e.json" 2>/dev/null \
  && gagal "--signoff telanjang tanpa identitas author harusnya gagal"
grep -q '"code":"invalid_signoff_identity"' "$TMP/out28e.json" \
  || gagal "tanpa identitas author tidak berkode invalid_signoff_identity"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-signoff-sebagian" \
  --json --signoff= > "$TMP/out28f.json" 2>/dev/null \
  && gagal "--signoff= kosong harusnya gagal"
grep -q '"code":"invalid_signoff_identity"' "$TMP/out28f.json" \
  || gagal "--signoff= kosong tidak berkode invalid_signoff_identity"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-signoff-sebagian" \
  -sNama > /dev/null 2>&1 \
  && gagal "-sNama harusnya ditolak"
[ ! -e "$TMP/hasil-signoff-sebagian" ] || gagal "signoff telanjang rusak menulis output"
"$BIN" --verify "$TMP/hasil-signoff-telanjang" "$TMP/repo-a" "$TMP/repo-b" \
  -s --json > "$TMP/out28g.json" 2>/dev/null \
  && gagal "-s bareng --verify harusnya gagal"
grep -q '"code":"invalid_signoff"' "$TMP/out28g.json" \
  || gagal "-s bareng verify tidak berkode invalid_signoff"


# 28b. --signoff lanjutan run 29 Des 17.01: duplikat manual
# --trailer disisakan satu (Ares), email beda dipertahankan,
# unicode utuh, gagal tengah membersihkan output (Jord),
# verify hasil lama tanpa signoff tetap lolos (Fuxi), paritas
# completion/man (Bestla/Sekhmet)
"$BIN" --output "$TMP/hasil-signoff-manual" "$TMP/repo-a" "$TMP/repo-b" --json \
  --trailer "Signed-off-by=Sinta 🌸 <sinta+rilis@example.com>" \
  --trailer "signed-off-by=Orang Lain <lain@example.com>" \
  --signoff "Sinta 🌸 <sinta+rilis@example.com>" > "$TMP/out28h.json" \
  || gagal "gabung duplikat manual --signoff harusnya lolos"
python3 - "$TMP/out28h.json" <<'PYEOF5' || gagal "json duplikat manual --signoff salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["signoff"] == "Signed-off-by: Sinta 🌸 <sinta+rilis@example.com>", d
assert d["trailers"] == [{"key": "signed-off-by",
                          "value": "Orang Lain <lain@example.com>"}], d
PYEOF5
git -C "$TMP/hasil-signoff-manual" log -1 --format=%B > "$TMP/pesan-manual.txt"
python3 - "$TMP/pesan-manual.txt" <<'PYEOF5' || gagal "duplikat manual tidak disisakan satu"
import sys
baris = [l for l in open(sys.argv[1], encoding="utf-8").read().splitlines() if l.strip()]
assert baris.count("Signed-off-by: Sinta 🌸 <sinta+rilis@example.com>") == 1, baris
assert baris[-1] == "Signed-off-by: Sinta 🌸 <sinta+rilis@example.com>", baris
assert "signed-off-by: Orang Lain <lain@example.com>" in baris, baris
PYEOF5
"$BIN" --verify "$TMP/hasil-signoff-manual" "$TMP/repo-a" "$TMP/repo-b" --json \
  > "$TMP/out28i.json" || gagal "verify hasil signoff manual harusnya lolos"
# hasil lama tanpa signoff: verify tetap lolos, tidak dipaksa
"$BIN" --output "$TMP/hasil-tanpa-signoff" "$TMP/repo-a" "$TMP/repo-b" --json \
  > "$TMP/out28j.json" || gagal "gabung tanpa signoff harusnya lolos"
grep -q '"signoff":null' "$TMP/out28j.json" || gagal "tanpa flag signoff bukan null"
git -C "$TMP/hasil-tanpa-signoff" log -1 --format=%B | grep -q "Signed-off-by" \
  && gagal "tanpa flag ada Signed-off-by diam-diam"
"$BIN" --verify "$TMP/hasil-tanpa-signoff" "$TMP/repo-a" "$TMP/repo-b" --json \
  > "$TMP/out28k.json" || gagal "verify hasil lama tanpa signoff harusnya lolos"
# gagal tengah dengan --signoff: output dibersihkan, kode sejajar
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-signoff-gagal-tengah" \
  --branch-a tidak-ada --signoff --json > "$TMP/out28l.json" 2>/dev/null \
  && gagal "gagal tengah --signoff harusnya gagal"
grep -q '"code":"branch_not_found"' "$TMP/out28l.json" \
  || gagal "gagal tengah --signoff tidak berkode branch_not_found"
[ ! -e "$TMP/hasil-signoff-gagal-tengah" ] \
  || gagal "gagal tengah --signoff meninggalkan output setengah jadi"
for shell in bash zsh fish; do
  "$BIN" --completion "$shell" > "$TMP/completion-$shell.txt" \
    || gagal "--completion $shell gagal"
  grep -q -- "--signoff" "$TMP/completion-$shell.txt" \
    || gagal "completion $shell tidak menyebut --signoff"
done
"$BIN" --man > "$TMP/hiji.1" || gagal "--man gagal"
grep -q -- "signoff" "$TMP/hiji.1" || gagal "man tidak menyebut signoff"

# 29. --output-branch: nama branch hasil (kontrak Aegir,
# kasus Artemis/Mani/Tefnut)
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-branch" \
  --dry-run --json --output-branch rilis/0.16 > "$TMP/out29.json" \
  || gagal "dry-run --output-branch harusnya lolos"
grep -q '"output_branch":"rilis/0.16"' "$TMP/out29.json" \
  || gagal "dry-run json tidak menampilkan output_branch"
[ ! -e "$TMP/hasil-branch" ] || gagal "dry-run --output-branch menulis output"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-branch" \
  --json --output-branch=develop > "$TMP/out29b.json" \
  || gagal "gabung --output-branch=develop harusnya lolos"
grep -q '"output_branch":"develop"' "$TMP/out29b.json" \
  || gagal "gabung json tidak menampilkan output_branch develop"
[ "$(git -C "$TMP/hasil-branch" branch --show-current)" = "develop" ] \
  || gagal "branch hasil bukan develop"
"$BIN" --verify "$TMP/hasil-branch" "$TMP/repo-a" "$TMP/repo-b" --json \
  > "$TMP/out29c.json" || gagal "verify hasil ber-branch develop harusnya lolos"
grep -q '"ok":true' "$TMP/out29c.json" || gagal "verify develop tidak ok"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-branch-bawaan" \
  --dry-run --json > "$TMP/out29d.json" \
  || gagal "dry-run tanpa --output-branch harusnya lolos"
grep -q '"output_branch":"main"' "$TMP/out29d.json" \
  || gagal "tanpa flag output_branch bukan main"
for buruk in "rilis 0.16" "rilis..baru" "/rilis" "rilis/" "rilis.lock" \
  "HEAD" "head" "@" "-rilis" "refs/heads/main" ".rilis" "rilis."; do
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-branch-buruk" \
    --json --output-branch "$buruk" > "$TMP/out29e.json" 2>/dev/null \
    && gagal "--output-branch rusak harusnya gagal: $buruk"
  grep -q '"code":"invalid_output_branch"' "$TMP/out29e.json" \
    || gagal "--output-branch rusak tidak berkode invalid_output_branch: $buruk"
  [ ! -e "$TMP/hasil-branch-buruk" ] || gagal "--output-branch rusak menulis output: $buruk"
done
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-branch-buruk" \
  --output-branch develop --output-branch main > /dev/null 2>&1 \
  && gagal "--output-branch berulang harusnya ditolak"
[ ! -e "$TMP/hasil-branch-buruk" ] || gagal "--output-branch berulang menulis output"
"$BIN" --verify "$TMP/hasil-branch" "$TMP/repo-a" "$TMP/repo-b" \
  --output-branch develop --json > "$TMP/out29f.json" 2>/dev/null \
  && gagal "--output-branch bareng --verify harusnya gagal"
grep -q '"code":"invalid_output_branch"' "$TMP/out29f.json" \
  || gagal "--output-branch bareng verify tidak berkode invalid_output_branch"

# 30. --author-date/--committer-date: tanggal terpisah per sisi
# (kontrak Aegir, kasus Loki/Gefjun/Nuwa)
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-tanggal-pisah" \
  --dry-run --json --author-date "2026-12-26T09:01:00+07:00" \
  --committer-date "2026-12-27T10:01:00+07:00" > "$TMP/out30.json" \
  || gagal "dry-run tanggal pisah harusnya lolos"
grep -q '"author_date":"2026-12-26T09:01:00+07:00"' "$TMP/out30.json" \
  || gagal "dry-run json author_date salah"
grep -q '"committer_date":"2026-12-27T10:01:00+07:00"' "$TMP/out30.json" \
  || gagal "dry-run json committer_date salah"
grep -q '"date":null' "$TMP/out30.json" || gagal "date harusnya null tanpa --date"
[ ! -e "$TMP/hasil-tanggal-pisah" ] || gagal "dry-run tanggal pisah menulis output"
GIT_AUTHOR_DATE="2020-01-01T00:00:00Z" GIT_COMMITTER_DATE="2020-01-02T00:00:00Z" \
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-tanggal-pisah" --json \
  --date "2026-12-27T09:01:00+07:00" \
  --author-date "2026-12-26T09:01:00+07:00" > "$TMP/out30b.json" \
  || gagal "gabung tanggal pisah harusnya lolos"
grep -q '"author_date":"2026-12-26T09:01:00+07:00"' "$TMP/out30b.json" \
  || gagal "flag spesifik harus menang lawan --date dan environment"
grep -q '"committer_date":"2026-12-27T09:01:00+07:00"' "$TMP/out30b.json" \
  || gagal "--date harus mengisi sisi committer dan menang lawan environment"
[ "$(git -C "$TMP/hasil-tanggal-pisah" log -1 --format=%aI)" = "2026-12-26T09:01:00+07:00" ] \
  || gagal "author date commit gabungan bukan --author-date"
[ "$(git -C "$TMP/hasil-tanggal-pisah" log -1 --format=%cI)" = "2026-12-27T09:01:00+07:00" ] \
  || gagal "committer date commit gabungan bukan --date"
"$BIN" --verify "$TMP/hasil-tanggal-pisah" "$TMP/repo-a" "$TMP/repo-b" --json \
  > "$TMP/out30c.json" || gagal "verify hasil tanggal pisah harusnya lolos"
# environment saja: tampil di json dan dipakai, sisi lain null
GIT_AUTHOR_DATE="2025-05-05T05:05:05Z" \
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-tanggal-env" \
  --dry-run --json > "$TMP/out30d.json" \
  || gagal "dry-run environment tanggal harusnya lolos"
grep -q '"author_date":"2025-05-05T05:05:05+00:00"' "$TMP/out30d.json" \
  || gagal "environment author date tidak tampil ternormalisasi"
grep -q '"committer_date":null' "$TMP/out30d.json" \
  || gagal "satu sisi tidak boleh menyalin ke sisi lain"
for buruk in "2026-12-27" "2026-02-30T01:01:00Z" "2026-12-27T01:01:60Z" \
  "2026-12-27T01:01:00+24:00" "1969-12-31T23:59:59Z" ""; do
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-tanggal-buruk" \
    --json --author-date="$buruk" > "$TMP/out30e.json" 2>/dev/null \
    && gagal "--author-date rusak harusnya gagal: $buruk"
  grep -q '"code":"invalid_author_date"' "$TMP/out30e.json" \
    || gagal "--author-date rusak tidak berkode invalid_author_date: $buruk"
  [ ! -e "$TMP/hasil-tanggal-buruk" ] || gagal "--author-date rusak menulis output: $buruk"
done
GIT_COMMITTER_DATE="kemarin" \
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-tanggal-buruk" \
  --json > "$TMP/out30f.json" 2>/dev/null \
  && gagal "environment committer date rusak harusnya gagal"
grep -q '"code":"invalid_committer_date"' "$TMP/out30f.json" \
  || gagal "environment rusak tidak berkode invalid_committer_date"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-tanggal-buruk" \
  --author-date "2026-12-27T09:01:00+07:00" \
  --author-date "2026-12-27T10:01:00+07:00" > /dev/null 2>&1 \
  && gagal "--author-date berulang harusnya ditolak"
"$BIN" --verify "$TMP/hasil-tanggal-pisah" "$TMP/repo-a" "$TMP/repo-b" \
  --committer-date "2026-12-27T10:01:00+07:00" --json \
  > "$TMP/out30g.json" 2>/dev/null \
  && gagal "--committer-date bareng --verify harusnya gagal"
grep -q '"code":"invalid_committer_date"' "$TMP/out30g.json" \
  || gagal "--committer-date bareng verify tidak berkode invalid_committer_date"

# 31. --verify --strict: folder berubah dan sumber bergerak jadi
# gagal berkode, sumber kosong tetap lolos, tanpa --verify ditolak
# (kontrak Aegir, kasus Heimdall/Thoth)
"$BIN" --verify --strict --json "$TMP/hasil" "$TMP/repo-a" "$TMP/repo-b" \
  --branch main --branch fitur > "$TMP/out31.json" \
  || gagal "verify strict hasil benar harusnya lolos"
grep -q '"strict":true' "$TMP/out31.json" || gagal "json verify strict tidak menyebut strict true"
grep -q '"ok":true' "$TMP/out31.json" || gagal "json verify strict hasil benar ok bukan true"
"$BIN" --verify --json "$TMP/hasil" "$TMP/repo-a" "$TMP/repo-b" \
  --branch main --branch fitur > "$TMP/out31b.json" \
  || gagal "verify biasa hasil benar harusnya lolos"
grep -q '"strict":false' "$TMP/out31b.json" || gagal "json verify biasa strict bukan false"
"$BIN" --verify --strict --json "$TMP/hasil-berubah" "$TMP/repo-a" "$TMP/repo-b" \
  --branch main --branch fitur > "$TMP/out31c.json" 2>/dev/null \
  && gagal "verify strict folder berubah harusnya gagal"
grep -q '"code":"folder_changed"' "$TMP/out31c.json" \
  || gagal "verify strict folder berubah tidak berkode folder_changed"
"$BIN" --verify --strict --json "$TMP/hasil" "$TMP/repo-a-bergerak" "$TMP/repo-b" \
  --nama repo-a --nama repo-b --branch main --branch fitur > "$TMP/out31d.json" 2>/dev/null \
  && gagal "verify strict sumber bergerak harusnya gagal"
grep -q '"code":"source_moved"' "$TMP/out31d.json" \
  || gagal "verify strict sumber bergerak tidak berkode source_moved"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-strict-buruk" --strict --json \
  > "$TMP/out31e.json" 2>/dev/null \
  && gagal "--strict tanpa --verify harusnya ditolak"
grep -q '"code":"invalid_strict"' "$TMP/out31e.json" \
  || gagal "--strict tanpa verify tidak berkode invalid_strict"
[ ! -e "$TMP/hasil-strict-buruk" ] || gagal "--strict tanpa verify menulis output"
"$BIN" --verify --strict --json "$TMP/tidak-ada" "$TMP/repo-a" "$TMP/repo-b" \
  > "$TMP/out31f.json" 2>/dev/null \
  && gagal "verify strict output tidak ada harusnya gagal"
grep -q '"strict":true' "$TMP/out31f.json" || gagal "kegagalan awal strict tidak menyebut strict true"
grep -q '"code":"output_missing"' "$TMP/out31f.json" \
  || gagal "kegagalan awal strict tidak berkode output_missing"

# 32. --origin: remote origin tercatat tanpa fetch/push,
# URL rusak dan origin sama sumber ditolak sebelum menulis
# (kontrak Aegir, kasus Kratos/Vor)
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-origin" \
  --dry-run --json --origin https://example.invalid/org/merged.git \
  > "$TMP/out32.json" || gagal "dry-run --origin harusnya lolos"
grep -q '"origin":"https://example.invalid/org/merged.git"' "$TMP/out32.json" \
  || gagal "dry-run json tidak menampilkan origin"
[ ! -e "$TMP/hasil-origin" ] || gagal "dry-run --origin menulis output"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-origin" \
  --json --origin=git@example.invalid:org/merged.git \
  > "$TMP/out32b.json" || gagal "gabung --origin url tidak terjangkau harusnya lolos tanpa jaringan"
grep -q '"origin":"git@example.invalid:org/merged.git"' "$TMP/out32b.json" \
  || gagal "gabung json tidak menampilkan origin"
[ "$(git -C "$TMP/hasil-origin" remote get-url origin)" = "git@example.invalid:org/merged.git" ] \
  || gagal "remote origin hasil gabungan tidak tercatat persis"
[ -z "$(git -C "$TMP/hasil-origin" for-each-ref refs/remotes)" ] \
  || gagal "--origin tidak boleh fetch (ref remote-tracking harus kosong)"
"$BIN" --verify "$TMP/hasil-origin" "$TMP/repo-a" "$TMP/repo-b" --json \
  > "$TMP/out32c.json" || gagal "verify hasil ber-origin harusnya lolos"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-tanpa-origin" \
  --dry-run --json > "$TMP/out32d.json" \
  || gagal "dry-run tanpa --origin harusnya lolos"
grep -q '"origin":null' "$TMP/out32d.json" \
  || gagal "tanpa flag origin bukan null"
for buruk in "" "-https://example.invalid/x.git" \
  "https://pengguna:sandi@example.invalid/x.git" \
  "ext::sh -c sesuatu" "ftp://example.invalid/x.git"; do
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-origin-buruk" \
    --json --origin="$buruk" > "$TMP/out32e.json" 2>/dev/null \
    && gagal "--origin rusak harusnya gagal: $buruk"
  grep -q '"code":"invalid_origin"' "$TMP/out32e.json" \
    || gagal "--origin rusak tidak berkode invalid_origin: $buruk"
  [ ! -e "$TMP/hasil-origin-buruk" ] || gagal "--origin rusak menulis output: $buruk"
done
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-origin-buruk" \
  --json --origin "$TMP/repo-a" > "$TMP/out32f.json" 2>/dev/null \
  && gagal "--origin sama sumber harusnya gagal"
grep -q '"code":"invalid_origin"' "$TMP/out32f.json" \
  || gagal "--origin sama sumber tidak berkode invalid_origin"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-origin-buruk" \
  --origin https://example.invalid/a.git \
  --origin https://example.invalid/b.git > /dev/null 2>&1 \
  && gagal "--origin berulang harusnya ditolak"
"$BIN" --verify "$TMP/hasil-origin" "$TMP/repo-a" "$TMP/repo-b" \
  --origin https://example.invalid/x.git --json \
  > "$TMP/out32g.json" 2>/dev/null \
  && gagal "--origin bareng --verify harusnya gagal"
grep -q '"code":"invalid_origin"' "$TMP/out32g.json" \
  || gagal "--origin bareng verify tidak berkode invalid_origin"

# 33. --signing-format: tanda tangan ssh commit gabungan,
# format saja tidak menyalakan, kunci ssh wajib berkas ada,
# format rusak/verify invalid_signing_format (Sol/Hephaestus/Osiris)
ssh-keygen -t ed25519 -N '' -f "$TMP/kunci-ssh-tes" -q || gagal "buat kunci ssh tes gagal"
"$BIN" --output "$TMP/hasil-ssh" "$TMP/repo-a" "$TMP/repo-b" \
  --gpg-sign="$TMP/kunci-ssh-tes" --signing-format ssh --json > "$TMP/out33.json" \
  || gagal "gabung tanda tangan ssh harusnya lolos"
grep -q '"signing_format":"ssh"' "$TMP/out33.json" || gagal "signing_format ssh tidak tampil di JSON"
git -C "$TMP/hasil-ssh" cat-file commit HEAD | grep -q 'BEGIN SSH SIGNATURE' \
  || gagal "commit gabungan tidak bertanda tangan ssh"
printf 'tes@contoh.id %s\n' "$(cat "$TMP/kunci-ssh-tes.pub")" > "$TMP/allowed-signers"
git -C "$TMP/hasil-ssh" -c gpg.format=ssh -c gpg.ssh.allowedSignersFile="$TMP/allowed-signers" \
  log -1 --format='%G?' | grep -q '^G$' || gagal "tanda tangan ssh tidak terverifikasi baik"
"$BIN" --verify "$TMP/hasil-ssh" "$TMP/repo-a" "$TMP/repo-b" --json > "$TMP/out33b.json" \
  || gagal "verify hasil tanda tangan ssh harusnya lolos"
# format saja tanpa --gpg-sign: tidak menandatangani
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-format-saja" \
  --signing-format ssh --json > "$TMP/out33c.json" \
  || gagal "gabung --signing-format saja harusnya lolos"
grep -q '"gpg_sign":null,"signing_format":"ssh"' "$TMP/out33c.json" \
  || gagal "json format saja salah"
git -C "$TMP/hasil-format-saja" cat-file commit HEAD | grep -q '^gpgsig ' \
  && gagal "--signing-format saja tidak boleh menyalakan tanda tangan"
# kunci ssh tidak ada / tanpa kunci: invalid_gpg_key sebelum menulis
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-ssh-buruk" --json \
  --gpg-sign="$TMP/tidak-ada-kunci" --signing-format ssh > "$TMP/out33d.json" 2>/dev/null \
  && gagal "kunci ssh tidak ada harusnya gagal"
grep -q '"code":"invalid_gpg_key"' "$TMP/out33d.json" || gagal "kunci ssh tidak ada tidak berkode invalid_gpg_key"
[ ! -e "$TMP/hasil-ssh-buruk" ] || gagal "kunci ssh tidak ada menulis output"
GIT_CONFIG_GLOBAL=/dev/null "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-ssh-buruk" --json \
  --gpg-sign --signing-format ssh > "$TMP/out33e.json" 2>/dev/null \
  && gagal "ssh tanpa kunci harusnya gagal"
grep -q '"code":"invalid_gpg_key"' "$TMP/out33e.json" || gagal "ssh tanpa kunci tidak berkode invalid_gpg_key"
# format rusak dan bareng verify
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-format-buruk" --json \
  --signing-format pgp > "$TMP/out33f.json" 2>/dev/null \
  && gagal "format pgp harusnya gagal"
grep -q '"code":"invalid_signing_format"' "$TMP/out33f.json" || gagal "format rusak tidak berkode invalid_signing_format"
[ ! -e "$TMP/hasil-format-buruk" ] || gagal "format rusak menulis output"
"$BIN" --verify "$TMP/hasil-ssh" "$TMP/repo-a" "$TMP/repo-b" \
  --signing-format ssh --json > "$TMP/out33g.json" 2>/dev/null \
  && gagal "--signing-format bareng --verify harusnya gagal"
grep -q '"code":"invalid_signing_format"' "$TMP/out33g.json" || gagal "format bareng verify tidak berkode invalid_signing_format"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-format-buruk" \
  --signing-format ssh --signing-format openpgp > /dev/null 2>&1 \
  && gagal "--signing-format berulang harusnya ditolak"
# tanpa flag signing_format null
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-tanpa-format" --dry-run --json > "$TMP/out33h.json" \
  || gagal "dry-run tanpa format harusnya lolos"
grep -q '"signing_format":null' "$TMP/out33h.json" || gagal "tanpa flag signing_format bukan null"


# 34. --message-file/-F: pesan dari berkas, konflik dan
# berkas rusak invalid_message_file sebelum menulis
printf 'Gabung buat rilis \xc3\xa9\xf0\x9f\x8e\x89\r\n\r\nIsi dari berkas.\r\n' > "$TMP/pesan.txt"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-pesan-file" \
  --message-file "$TMP/pesan.txt" --json > "$TMP/out34.json" \
  || gagal "gabung --message-file harusnya lolos"
grep -q "\"message_file\":\"$TMP/pesan.txt\"" "$TMP/out34.json" \
  || gagal "message_file tidak tampil persis di JSON"
git -C "$TMP/hasil-pesan-file" log -1 --format=%B | grep -q 'Isi dari berkas.' \
  || gagal "isi berkas pesan tidak masuk commit gabungan"
git -C "$TMP/hasil-pesan-file" log -1 --format=%B | grep -q $'\r' \
  && gagal "CRLF berkas pesan tidak dinormalkan"
"$BIN" --verify "$TMP/hasil-pesan-file" "$TMP/repo-a" "$TMP/repo-b" --json > /dev/null \
  || gagal "verify hasil --message-file harusnya lolos"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-pesan-buruk" --dry-run --json \
  -F"$TMP/pesan.txt" > "$TMP/out34b.json" || gagal "-F menempel harusnya lolos"
for buruk in "$TMP/tidak-ada-pesan.txt" "$TMP" ""; do
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-pesan-buruk" --json \
    --message-file "$buruk" > "$TMP/out34c.json" 2>/dev/null \
    && gagal "--message-file '$buruk' harusnya gagal"
  grep -q '"code":"invalid_message_file"' "$TMP/out34c.json" \
    || gagal "--message-file '$buruk' tidak berkode invalid_message_file"
  [ ! -e "$TMP/hasil-pesan-buruk" ] || gagal "--message-file buruk menulis output"
done
printf '   \n' > "$TMP/pesan-kosong.txt"
printf 'judul\n\nHiji-Source: a main abc\n' > "$TMP/pesan-palsu.txt"
printf '\xff\xfe bukan utf8' > "$TMP/pesan-biner.txt"
for buruk in pesan-kosong.txt pesan-palsu.txt pesan-biner.txt; do
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-pesan-buruk" --json \
    --message-file "$TMP/$buruk" > "$TMP/out34d.json" 2>/dev/null \
    && gagal "--message-file $buruk harusnya gagal"
  grep -q '"code":"invalid_message_file"' "$TMP/out34d.json" \
    || gagal "--message-file $buruk tidak berkode invalid_message_file"
  [ ! -e "$TMP/hasil-pesan-buruk" ] || gagal "--message-file $buruk menulis output"
done
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-pesan-buruk" --json \
  --message "x" --message-file "$TMP/pesan.txt" > "$TMP/out34e.json" 2>/dev/null \
  && gagal "--message bareng --message-file harusnya gagal"
grep -q '"code":"invalid_message_file"' "$TMP/out34e.json" \
  || gagal "konflik pesan tidak berkode invalid_message_file"
"$BIN" --verify "$TMP/hasil-pesan-file" "$TMP/repo-a" "$TMP/repo-b" \
  --message-file "$TMP/pesan.txt" --json > "$TMP/out34f.json" 2>/dev/null \
  && gagal "--message-file bareng --verify harusnya gagal"
grep -q '"code":"invalid_message_file"' "$TMP/out34f.json" \
  || gagal "message-file bareng verify tidak berkode invalid_message_file"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-pesan-buruk" \
  --message-file "$TMP/pesan.txt" --message-file "$TMP/pesan.txt" > /dev/null 2>&1 \
  && gagal "--message-file berulang harusnya ditolak"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-tanpa-pesan-file" --dry-run --json \
  > "$TMP/out34g.json" || gagal "dry-run tanpa message-file harusnya lolos"
grep -q '"message":null,"message_file":null' "$TMP/out34g.json" \
  || gagal "tanpa flag message/message_file bukan null"


# 35. --co-author: Co-authored-by berulang sesudah trailer kustom,
# sebelum Hiji-Source dan Signed-off-by, duplikat persis jadi satu,
# co_authors [] tanpa flag, bentuk rusak invalid_co_author sebelum
# menulis, trailer mentah Co-authored-by ditolak, bareng --verify
# ditolak, verify hasil ber-co-author lolos, unicode utuh.
grep -q -- "--co-author" "$TMP/help.txt" || gagal "help tidak menyebut --co-author"
"$BIN" --output "$TMP/hasil-coauthor" "$TMP/repo-a" "$TMP/repo-b" --dry-run --json \
  --trailer "Rilis=0.23.0" \
  --co-author "Siti Nuraïni <siti@example.com>" \
  --co-author="Bima <bima@example.com>" \
  --co-author "Siti Nuraïni <siti@example.com>" \
  --signoff "Penulis <penulis@example.com>" > "$TMP/out35.json" \
  || gagal "dry-run --json --co-author harusnya lolos"
grep -q '"co_authors":\["Siti Nuraïni <siti@example.com>","Bima <bima@example.com>"\]' "$TMP/out35.json" \
  || gagal "co_authors dry-run tidak dedupe/urutan salah"
[ ! -e "$TMP/hasil-coauthor" ] || gagal "dry-run --co-author menulis output"
"$BIN" --output "$TMP/hasil-coauthor" "$TMP/repo-a" "$TMP/repo-b" --json \
  --trailer "Rilis=0.23.0" \
  --co-author "Siti Nuraïni <siti@example.com>" \
  --co-author "Bima <bima@example.com>" \
  --signoff "Penulis <penulis@example.com>" > "$TMP/out35b.json" \
  || gagal "gabung --co-author harusnya lolos"
grep -q '"co_authors":\["Siti Nuraïni <siti@example.com>","Bima <bima@example.com>"\]' "$TMP/out35b.json" \
  || gagal "co_authors gabung salah"
PESAN35=$(git -C "$TMP/hasil-coauthor" log -1 --format=%B)
URUT35=$(printf '%s\n' "$PESAN35" | grep -E '^(Rilis|Co-authored-by|Signed-off-by|Hiji-Source):' | cut -d: -f1 | tr '\n' '|')
[ "$URUT35" = "Rilis|Co-authored-by|Co-authored-by|Hiji-Source|Hiji-Source|Signed-off-by|" ] \
  || gagal "urutan trailer co-author salah: $URUT35"
printf '%s\n' "$PESAN35" | grep -q '^Co-authored-by: Siti Nuraïni <siti@example.com>$' \
  || gagal "nama unicode co-author tidak utuh"
"$BIN" --verify "$TMP/hasil-coauthor" "$TMP/repo-a" "$TMP/repo-b" --json \
  > "$TMP/out35c.json" || gagal "verify hasil ber-co-author harusnya lolos"
for buruk in "" "Nama saja" "Nama <>" "<email@example.com>"; do
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-coauthor-buruk" --json \
    --co-author="$buruk" > "$TMP/out35d.json" 2>/dev/null \
    && gagal "--co-author '$buruk' harusnya gagal"
  grep -q '"code":"invalid_co_author"' "$TMP/out35d.json" \
    || gagal "--co-author '$buruk' tidak berkode invalid_co_author"
  [ ! -e "$TMP/hasil-coauthor-buruk" ] || gagal "--co-author buruk menulis output"
done
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-coauthor-buruk" --json \
  --trailer "Co-authored-by=Sinta <sinta@example.com>" > "$TMP/out35e.json" 2>/dev/null \
  && gagal "trailer mentah Co-authored-by harusnya gagal"
grep -q '"code":"invalid_trailer"' "$TMP/out35e.json" \
  || gagal "trailer mentah Co-authored-by tidak berkode invalid_trailer"
"$BIN" --verify "$TMP/hasil-coauthor" "$TMP/repo-a" "$TMP/repo-b" \
  --co-author "Bima <bima@example.com>" --json > "$TMP/out35f.json" 2>/dev/null \
  && gagal "--co-author bareng --verify harusnya gagal"
grep -q '"code":"invalid_co_author"' "$TMP/out35f.json" \
  || gagal "co-author bareng verify tidak berkode invalid_co_author"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-tanpa-coauthor" --dry-run --json \
  > "$TMP/out35g.json" || gagal "dry-run tanpa co-author harusnya lolos"
grep -q '"co_authors":\[\]' "$TMP/out35g.json" \
  || gagal "tanpa flag co_authors bukan []"

# 36. --tag: tag beranotasi menunjuk commit gabungan, tagger dan
# tanggal mengikuti committer yang berlaku, pesan tag subjek commit
# gabungan, JSON tag/null di dry-run dan gabung, dry-run tidak
# membuat tag/output, nama rusak/HEAD/refs/tags penuh/berulang/
# bareng --verify/--tag= kosong/sama branch output ditolak
# invalid_tag sebelum menulis, verify hasil ber-tag lolos.
grep -q -- "--tag" "$TMP/help.txt" || gagal "help tidak menyebut --tag"
"$BIN" --output "$TMP/hasil-tag" "$TMP/repo-a" "$TMP/repo-b" --dry-run --json \
  --tag=rilis-2026.12 > "$TMP/out36.json" \
  || gagal "dry-run --json --tag harusnya lolos"
grep -q '"tag":"rilis-2026.12"' "$TMP/out36.json" \
  || gagal "tag dry-run JSON salah"
[ ! -e "$TMP/hasil-tag" ] || gagal "dry-run --tag menulis output"
"$BIN" --output "$TMP/hasil-tag" "$TMP/repo-a" "$TMP/repo-b" --json \
  --tag rilis-2026.12 > "$TMP/out36b.json" \
  || gagal "gabung --tag harusnya lolos"
grep -q '"tag":"rilis-2026.12"' "$TMP/out36b.json" \
  || gagal "tag gabung JSON salah"
[ "$(git -C "$TMP/hasil-tag" cat-file -t rilis-2026.12)" = "tag" ] \
  || gagal "rilis-2026.12 bukan objek tag beranotasi"
[ "$(git -C "$TMP/hasil-tag" rev-parse 'rilis-2026.12^{commit}')" = "$(git -C "$TMP/hasil-tag" rev-parse HEAD)" ] \
  || gagal "tag tidak menunjuk commit gabungan"
[ "$(git -C "$TMP/hasil-tag" for-each-ref refs/tags/rilis-2026.12 --format='%(taggername) %(taggeremail)')" = "Tes <tes@contoh.id>" ] \
  || gagal "tagger tidak mengikuti committer yang berlaku"
[ "$(git -C "$TMP/hasil-tag" for-each-ref refs/tags/rilis-2026.12 --format='%(taggerdate:unix)')" = "$(git -C "$TMP/hasil-tag" log -1 --format=%ct)" ] \
  || gagal "tanggal tag tidak mengikuti committer date"
[ "$(git -C "$TMP/hasil-tag" for-each-ref refs/tags/rilis-2026.12 --format='%(contents:subject)')" = "$(git -C "$TMP/hasil-tag" log -1 --format=%s)" ] \
  || gagal "pesan tag bukan subjek pesan commit gabungan"
"$BIN" --verify "$TMP/hasil-tag" "$TMP/repo-a" "$TMP/repo-b" --json \
  > "$TMP/out36c.json" || gagal "verify hasil ber-tag harusnya lolos"
for buruk in "ada spasi" "a~1" "a^1" "a:b" "a?b" "a*b" "a[b" 'a\b' \
    "a..b" "a@{b}" "/depan" "belakang/" "a//b" ".depan" "a/.titik" \
    "a.lock" "a/b.lock/c" "akhir." "HEAD" "head" "Head" "-strip" \
    "refs/tags/v1" "main"; do
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-tag-buruk" --json \
    --tag="$buruk" > "$TMP/out36d.json" 2>/dev/null \
    && gagal "--tag '$buruk' harusnya gagal"
  grep -q '"code":"invalid_tag"' "$TMP/out36d.json" \
    || gagal "--tag '$buruk' tidak berkode invalid_tag"
  [ ! -e "$TMP/hasil-tag-buruk" ] || gagal "--tag '$buruk' menulis output"
done
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-tag-buruk" --json \
  --tag= > "$TMP/out36e.json" 2>/dev/null \
  && gagal "--tag= kosong harusnya gagal"
grep -q '"code":"invalid_tag"' "$TMP/out36e.json" \
  || gagal "--tag= kosong tidak berkode invalid_tag"
[ ! -e "$TMP/hasil-tag-buruk" ] || gagal "--tag= kosong menulis output"
PANJANG36=$(printf 'x%.0s' $(seq 1 256))
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-tag-buruk" --json \
  --tag="$PANJANG36" > "$TMP/out36f.json" 2>/dev/null \
  && gagal "--tag 256 byte harusnya gagal"
grep -q '"code":"invalid_tag"' "$TMP/out36f.json" \
  || gagal "--tag 256 byte tidak berkode invalid_tag"
[ ! -e "$TMP/hasil-tag-buruk" ] || gagal "--tag 256 byte menulis output"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-tag-buruk" --json \
  --tag satu --tag dua > "$TMP/out36g.json" 2>/dev/null \
  && gagal "--tag berulang harusnya gagal"
grep -q '"code":"invalid_tag"' "$TMP/out36g.json" \
  || gagal "--tag berulang tidak berkode invalid_tag"
[ ! -e "$TMP/hasil-tag-buruk" ] || gagal "--tag berulang menulis output"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-tag-buruk" --json \
  --output-branch develop --tag develop > "$TMP/out36h.json" 2>/dev/null \
  && gagal "--tag sama branch output kustom harusnya gagal"
grep -q '"code":"invalid_tag"' "$TMP/out36h.json" \
  || gagal "--tag sama branch output tidak berkode invalid_tag"
[ ! -e "$TMP/hasil-tag-buruk" ] || gagal "--tag sama branch output menulis output"
"$BIN" --verify "$TMP/hasil-tag" "$TMP/repo-a" "$TMP/repo-b" \
  --tag rilis-2026.12 --json > "$TMP/out36i.json" 2>/dev/null \
  && gagal "--tag bareng --verify harusnya gagal"
grep -q '"code":"invalid_tag"' "$TMP/out36i.json" \
  || gagal "tag bareng verify tidak berkode invalid_tag"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-tanpa-tag" --dry-run --json \
  > "$TMP/out36j.json" || gagal "dry-run tanpa tag harusnya lolos"
grep -q '"tag":null' "$TMP/out36j.json" \
  || gagal "tanpa flag tag dry-run bukan null"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-tanpa-tag" --json \
  > "$TMP/out36k.json" || gagal "gabung tanpa tag harusnya lolos"
grep -q '"tag":null' "$TMP/out36k.json" \
  || gagal "tanpa flag tag gabung bukan null"
[ -z "$(git -C "$TMP/hasil-tanpa-tag" tag --list)" ] \
  || gagal "tanpa flag ada tag tercipta"

# 37. --tag-message: pesan tag kustom wajib bareng --tag,
# JSON tag_message teks/null di dry-run dan gabung, dry-run
# tidak membuat tag/output, kosong/trailer palsu/berulang/
# tanpa --tag/bareng --verify ditolak invalid_tag_message
# sebelum menulis, verify hasil bertag berpesan kustom lolos.
grep -q -- "--tag-message" "$TMP/help.txt" || gagal "help tidak menyebut --tag-message"
"$BIN" --output "$TMP/hasil-tagmsg" "$TMP/repo-a" "$TMP/repo-b" --dry-run --json \
  --tag v0.24.0 --tag-message="Rilis 0.24.0" > "$TMP/out37.json" \
  || gagal "dry-run --json --tag-message harusnya lolos"
grep -q '"tag_message":"Rilis 0.24.0"' "$TMP/out37.json" \
  || gagal "tag_message dry-run JSON salah"
[ ! -e "$TMP/hasil-tagmsg" ] || gagal "dry-run --tag-message menulis output"
"$BIN" --output "$TMP/hasil-tagmsg" "$TMP/repo-a" "$TMP/repo-b" --json \
  --tag v0.24.0 --tag-message "Rilis 0.24.0" > "$TMP/out37b.json" \
  || gagal "gabung --tag-message harusnya lolos"
grep -q '"tag_message":"Rilis 0.24.0"' "$TMP/out37b.json" \
  || gagal "tag_message gabung JSON salah"
[ "$(git -C "$TMP/hasil-tagmsg" for-each-ref refs/tags/v0.24.0 --format='%(contents:subject)')" = "Rilis 0.24.0" ] \
  || gagal "pesan tag bukan pesan kustom"
"$BIN" --verify "$TMP/hasil-tagmsg" "$TMP/repo-a" "$TMP/repo-b" --json \
  > "$TMP/out37c.json" || gagal "verify hasil bertag berpesan kustom harusnya lolos"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-tagmsg-buruk" --json \
  --tag-message "tanpa tag" > "$TMP/out37d.json" 2>/dev/null \
  && gagal "--tag-message tanpa --tag harusnya gagal"
grep -q '"code":"invalid_tag_message"' "$TMP/out37d.json" \
  || gagal "tanpa --tag tidak berkode invalid_tag_message"
[ ! -e "$TMP/hasil-tagmsg-buruk" ] || gagal "--tag-message tanpa --tag menulis output"
for buruk37 in "" "   " "Hiji-Source: folder abc"; do
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-tagmsg-buruk" --json \
    --tag v9 --tag-message="$buruk37" > "$TMP/out37e.json" 2>/dev/null \
    && gagal "--tag-message '$buruk37' harusnya gagal"
  grep -q '"code":"invalid_tag_message"' "$TMP/out37e.json" \
    || gagal "--tag-message '$buruk37' tidak berkode invalid_tag_message"
  [ ! -e "$TMP/hasil-tagmsg-buruk" ] || gagal "--tag-message '$buruk37' menulis output"
done
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-tagmsg-buruk" --json \
  --tag v9 --tag-message satu --tag-message dua > "$TMP/out37f.json" 2>/dev/null \
  && gagal "--tag-message berulang harusnya gagal"
grep -q '"code":"invalid_tag_message"' "$TMP/out37f.json" \
  || gagal "--tag-message berulang tidak berkode invalid_tag_message"
[ ! -e "$TMP/hasil-tagmsg-buruk" ] || gagal "--tag-message berulang menulis output"
"$BIN" --verify "$TMP/hasil-tagmsg" "$TMP/repo-a" "$TMP/repo-b" \
  --tag v0.24.0 --tag-message "Rilis 0.24.0" --json > "$TMP/out37g.json" 2>/dev/null \
  && gagal "--tag-message bareng --verify harusnya gagal"
grep -q '"code":"invalid_tag_message"' "$TMP/out37g.json" \
  || gagal "tag-message bareng verify tidak berkode invalid_tag_message"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-tag-tanpa-pesan" --dry-run --json \
  --tag v1 > "$TMP/out37h.json" || gagal "dry-run --tag tanpa pesan harusnya lolos"
grep -q '"tag_message":null' "$TMP/out37h.json" \
  || gagal "tanpa flag tag_message dry-run bukan null"

# 38. --encoding: header encoding persis di objek commit
# mentah (utf-8 eksplisit ikut ditulis, Shift_JIS persis
# ejaannya), trailer Hiji-Source tetap, JSON encoding
# nama/null di dry-run dan gabung, verify hasil berencoding
# lolos, kosong/spasi/kontrol/panjang/ngarang/berulang/
# bareng --verify ditolak invalid_encoding sebelum menulis.
grep -q -- "--encoding" "$TMP/help.txt" || gagal "help tidak menyebut --encoding"
"$BIN" --output "$TMP/hasil-encoding" "$TMP/repo-a" "$TMP/repo-b" --dry-run --json \
  --encoding utf-8 > "$TMP/out38.json" \
  || gagal "dry-run --json --encoding harusnya lolos"
grep -q '"encoding":"utf-8"' "$TMP/out38.json" \
  || gagal "encoding dry-run JSON salah"
[ ! -e "$TMP/hasil-encoding" ] || gagal "dry-run --encoding menulis output"
"$BIN" --output "$TMP/hasil-encoding" "$TMP/repo-a" "$TMP/repo-b" --json \
  --encoding utf-8 > "$TMP/out38b.json" \
  || gagal "gabung --encoding harusnya lolos"
grep -q '"encoding":"utf-8"' "$TMP/out38b.json" \
  || gagal "encoding gabung JSON salah"
git -C "$TMP/hasil-encoding" cat-file commit HEAD > "$TMP/commit38.txt"
grep -qx 'encoding utf-8' "$TMP/commit38.txt" \
  || gagal "header encoding utf-8 tidak ada di commit mentah"
grep -q '^Hiji-Source: ' "$TMP/commit38.txt" \
  || gagal "trailer Hiji-Source hilang bareng --encoding"
"$BIN" --verify "$TMP/hasil-encoding" "$TMP/repo-a" "$TMP/repo-b" --json \
  > "$TMP/out38c.json" || gagal "verify hasil berencoding harusnya lolos"
"$BIN" --output "$TMP/hasil-encoding2" "$TMP/repo-a" "$TMP/repo-b" --json \
  --encoding=Shift_JIS > "$TMP/out38d.json" \
  || gagal "gabung --encoding=Shift_JIS harusnya lolos"
grep -q '"encoding":"Shift_JIS"' "$TMP/out38d.json" \
  || gagal "encoding Shift_JIS JSON tidak persis"
git -C "$TMP/hasil-encoding2" cat-file commit HEAD | grep -qx 'encoding Shift_JIS' \
  || gagal "header encoding Shift_JIS tidak persis"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-tanpa-encoding" --json \
  > "$TMP/out38e.json" || gagal "gabung tanpa encoding harusnya lolos"
grep -q '"encoding":null' "$TMP/out38e.json" \
  || gagal "tanpa flag encoding gabung bukan null"
git -C "$TMP/hasil-tanpa-encoding" cat-file commit HEAD | grep -q '^encoding ' \
  && gagal "tanpa flag ada header encoding tercipta"
PANJANG38="$(printf 'x%.0s' $(seq 1 65))"
for buruk38 in "" "utf 8" "$(printf 'utf-\0018')" "$(printf 'utf-8\nx')" "$PANJANG38" "ngarang-xyz" "iso-8859-12"; do
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-encoding-buruk" --json \
    --encoding="$buruk38" > "$TMP/out38f.json" 2>/dev/null \
    && gagal "--encoding '$buruk38' harusnya gagal"
  grep -q '"code":"invalid_encoding"' "$TMP/out38f.json" \
    || gagal "--encoding '$buruk38' tidak berkode invalid_encoding"
  [ ! -e "$TMP/hasil-encoding-buruk" ] || gagal "--encoding '$buruk38' menulis output"
done
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-encoding-buruk" --json \
  --encoding utf-8 --encoding iso-8859-1 > "$TMP/out38g.json" 2>/dev/null \
  && gagal "--encoding berulang harusnya gagal"
grep -q '"code":"invalid_encoding"' "$TMP/out38g.json" \
  || gagal "--encoding berulang tidak berkode invalid_encoding"
[ ! -e "$TMP/hasil-encoding-buruk" ] || gagal "--encoding berulang menulis output"
"$BIN" --verify "$TMP/hasil-encoding" "$TMP/repo-a" "$TMP/repo-b" \
  --encoding utf-8 --json > "$TMP/out38h.json" 2>/dev/null \
  && gagal "--encoding bareng --verify harusnya gagal"
grep -q '"code":"invalid_encoding"' "$TMP/out38h.json" \
  || gagal "encoding bareng verify tidak berkode invalid_encoding"

# 39. --cleanup: mode default/strip/whitespace/verbatim/
# scissors membersihkan pesan commit gabungan seperti
# git commit --cleanup, trailer kustom/Co-authored-by/
# Signed-off-by/Hiji-Source ditempel sesudahnya dan utuh,
# JSON cleanup mode/null di dry-run dan gabung, mode
# ngarang/kosong/huruf besar/berulang/bareng --verify
# ditolak invalid_cleanup sebelum menulis, pesan jadi
# kosong sesudah cleanup invalid_message.
grep -q -- "--cleanup" "$TMP/help.txt" || gagal "help tidak menyebut --cleanup"
GUNTING39='# ------------------------ >8 ------------------------'
"$BIN" --output "$TMP/hasil-cleanup" "$TMP/repo-a" "$TMP/repo-b" --dry-run --json \
  --cleanup strip --message "$(printf 'judul gabung\n# komentar\n\n\nisi  \n')" \
  > "$TMP/out39.json" || gagal "dry-run --json --cleanup strip harusnya lolos"
grep -q '"cleanup":"strip"' "$TMP/out39.json" \
  || gagal "cleanup dry-run JSON salah"
grep -qF '"message":"judul gabung\n\nisi\n"' "$TMP/out39.json" \
  || gagal "pesan dry-run sesudah strip salah"
[ ! -e "$TMP/hasil-cleanup" ] || gagal "dry-run --cleanup menulis output"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-cleanup" --json \
  --cleanup=strip \
  --message "$(printf '# komentar awal\njudul strip  \nperbaiki #123\n\n\n# komentar tengah\nisi strip\t\n')" \
  --trailer "Rilis=0.26.0" --co-author "Kawan <kawan@contoh.id>" \
  --signoff="Penanda <penanda@contoh.id>" \
  > "$TMP/out39b.json" || gagal "gabung --cleanup strip harusnya lolos"
grep -q '"cleanup":"strip"' "$TMP/out39b.json" \
  || gagal "cleanup gabung JSON salah"
git -C "$TMP/hasil-cleanup" cat-file commit HEAD > "$TMP/commit39.txt"
python3 - "$TMP/commit39.txt" <<'PYEOF' || gagal "isi commit --cleanup strip salah"
import sys
body = open(sys.argv[1]).read().split("\n\n", 1)[1]
assert body.startswith("judul strip\nperbaiki #123\n\nisi strip\n\nrepo-a: "), body
assert "komentar" not in body, body
for trailer in ["Rilis: 0.26.0", "Co-authored-by: Kawan <kawan@contoh.id>",
                "Signed-off-by: Penanda <penanda@contoh.id>", "Hiji-Source: repo-a main "]:
    assert trailer in body, (trailer, body)
assert not any(line.endswith((" ", "\t")) for line in body.splitlines()), body
PYEOF
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-cleanup-ws" --json \
  --cleanup whitespace \
  --message "$(printf '# komentar awal\njudul whitespace  \n\n\nisi whitespace\n')" \
  > "$TMP/out39c.json" || gagal "gabung --cleanup whitespace harusnya lolos"
grep -q '"cleanup":"whitespace"' "$TMP/out39c.json" \
  || gagal "cleanup whitespace JSON salah"
git -C "$TMP/hasil-cleanup-ws" cat-file commit HEAD > "$TMP/commit39c.txt"
python3 - "$TMP/commit39c.txt" <<'PYEOF' || gagal "isi commit --cleanup whitespace salah"
import sys
body = open(sys.argv[1]).read().split("\n\n", 1)[1]
assert body.startswith("# komentar awal\njudul whitespace\n\nisi whitespace\n\nrepo-a: "), body
assert "Hiji-Source: repo-a main " in body, body
PYEOF
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-cleanup-default" --json \
  --cleanup default \
  --message "$(printf '# komentar awal\njudul default  \n\n\nisi default\n')" \
  > "$TMP/out39d.json" || gagal "gabung --cleanup default harusnya lolos"
grep -q '"cleanup":"default"' "$TMP/out39d.json" \
  || gagal "cleanup default JSON salah"
git -C "$TMP/hasil-cleanup-default" log -1 --format=%B | grep -qx '# komentar awal' \
  || gagal "cleanup default membuang komentar, harusnya sama whitespace"
git -C "$TMP/hasil-cleanup-default" log -1 --format=%B | grep -qx 'judul default' \
  || gagal "cleanup default tidak membuang spasi akhir"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-cleanup-verbatim" --json \
  --cleanup verbatim \
  --message "$(printf '\n\njudul verbatim  \n# komentar verbatim\n\n\nisi verbatim')" \
  > "$TMP/out39e.json" || gagal "gabung --cleanup verbatim harusnya lolos"
grep -q '"cleanup":"verbatim"' "$TMP/out39e.json" \
  || gagal "cleanup verbatim JSON salah"
git -C "$TMP/hasil-cleanup-verbatim" cat-file commit HEAD > "$TMP/commit39e.txt"
python3 - "$TMP/commit39e.txt" <<'PYEOF' || gagal "isi commit --cleanup verbatim tidak persis"
import sys
body = open(sys.argv[1]).read().split("\n\n", 1)[1]
assert body.startswith("\n\njudul verbatim  \n# komentar verbatim\n\n\nisi verbatim\n\nrepo-a: "), repr(body)
assert "Hiji-Source: repo-a main " in body, body
PYEOF
PESAN_GUNTING39="$(printf 'judul gunting\n# catatan\n%s\ndiff yang dibuang\n# komentar bawah\n' "$GUNTING39")"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-cleanup-scissors" --json \
  --cleanup scissors --message "$PESAN_GUNTING39" \
  --trailer "Rilis=0.26.0" --co-author "Kawan <kawan@contoh.id>" \
  --signoff="Penanda <penanda@contoh.id>" \
  > "$TMP/out39f.json" || gagal "gabung --cleanup scissors harusnya lolos"
grep -q '"cleanup":"scissors"' "$TMP/out39f.json" \
  || gagal "cleanup scissors JSON salah"
git -C "$TMP/hasil-cleanup-scissors" cat-file commit HEAD > "$TMP/commit39f.txt"
python3 - "$TMP/commit39f.txt" <<'PYEOF' || gagal "isi commit --cleanup scissors salah"
import sys
body = open(sys.argv[1]).read().split("\n\n", 1)[1]
assert body.startswith("judul gunting\n\nrepo-a: "), body
assert "diff yang dibuang" not in body and "catatan" not in body, body
for trailer in ["Rilis: 0.26.0", "Co-authored-by: Kawan <kawan@contoh.id>",
                "Signed-off-by: Penanda <penanda@contoh.id>", "Hiji-Source: repo-a main "]:
    assert trailer in body, (trailer, body)
PYEOF
# pesan yang sama di strip: isi di bawah garis gunting tetap ada
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-cleanup-strip-gunting" --json \
  --cleanup strip --message "$PESAN_GUNTING39" \
  > "$TMP/out39g.json" || gagal "gabung strip pesan bergunting harusnya lolos"
git -C "$TMP/hasil-cleanup-strip-gunting" log -1 --format=%B \
  | grep -qx 'diff yang dibuang' \
  || gagal "strip membuang isi di bawah garis gunting, harusnya cuma scissors"
# pesan bawaan tanpa --message ikut dibersihkan, message tetap null
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-cleanup-bawaan" --json \
  --cleanup strip > "$TMP/out39h.json" \
  || gagal "gabung --cleanup strip pesan bawaan harusnya lolos"
grep -q '"cleanup":"strip"' "$TMP/out39h.json" \
  || gagal "cleanup pesan bawaan JSON salah"
grep -q '"message":null' "$TMP/out39h.json" \
  || gagal "pesan bawaan message JSON bukan null"
git -C "$TMP/hasil-cleanup-bawaan" log -1 --format=%s \
  | grep -q '^Hiji: gabung repo ' || gagal "subjek bawaan berubah bareng --cleanup"
# --message-file ikut dibersihkan
printf '# komentar berkas\njudul berkas cleanup  \n' > "$TMP/pesan-cleanup.txt"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-cleanup-berkas" --json \
  --cleanup strip --message-file "$TMP/pesan-cleanup.txt" \
  > "$TMP/out39i.json" || gagal "gabung --message-file --cleanup strip harusnya lolos"
git -C "$TMP/hasil-cleanup-berkas" log -1 --format=%B | grep -qx 'judul berkas cleanup' \
  || gagal "pesan berkas sesudah strip salah"
git -C "$TMP/hasil-cleanup-berkas" log -1 --format=%B | grep -q 'komentar berkas' \
  && gagal "komentar berkas tidak dibuang strip"
# tanpa flag cleanup null di dry-run dan gabung
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-tanpa-cleanup" --dry-run --json \
  > "$TMP/out39j.json" || gagal "dry-run tanpa cleanup harusnya lolos"
grep -q '"cleanup":null' "$TMP/out39j.json" \
  || gagal "tanpa flag cleanup dry-run bukan null"
[ ! -e "$TMP/hasil-tanpa-cleanup" ] || gagal "dry-run tanpa cleanup menulis output"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-tanpa-cleanup" --json \
  > "$TMP/out39k.json" || gagal "gabung tanpa cleanup harusnya lolos"
grep -q '"cleanup":null' "$TMP/out39k.json" \
  || gagal "tanpa flag cleanup gabung bukan null"
# pesan jadi kosong sesudah cleanup: invalid_message, tidak menulis
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-cleanup-kosong" --json \
  --cleanup strip --message "$(printf '# satu\n# dua\n')" \
  > "$TMP/out39l.json" 2>/dev/null \
  && gagal "pesan komentar semua di strip harusnya gagal"
grep -q '"code":"invalid_message"' "$TMP/out39l.json" \
  || gagal "pesan kosong sesudah strip tidak berkode invalid_message"
[ ! -e "$TMP/hasil-cleanup-kosong" ] || gagal "pesan kosong sesudah strip menulis output"
printf '# komentar saja\n' > "$TMP/pesan-komentar.txt"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-cleanup-kosong" --json \
  --cleanup strip --message-file "$TMP/pesan-komentar.txt" \
  > "$TMP/out39m.json" 2>/dev/null \
  && gagal "berkas pesan komentar semua di strip harusnya gagal"
grep -q '"code":"invalid_message"' "$TMP/out39m.json" \
  || gagal "berkas pesan kosong sesudah strip tidak berkode invalid_message"
[ ! -e "$TMP/hasil-cleanup-kosong" ] || gagal "berkas pesan kosong sesudah strip menulis output"
# mode tidak sah: invalid_cleanup, output tidak tercipta/berubah
mkdir -p "$TMP/hasil-cleanup-buruk" && echo "jangan hilang" > "$TMP/hasil-cleanup-buruk/lama.txt"
for buruk39 in "" "STRIP" "Strip" "always" "on-success" "ngarang"; do
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-cleanup-buruk" --json \
    --cleanup="$buruk39" > "$TMP/out39n.json" 2>/dev/null \
    && gagal "--cleanup '$buruk39' harusnya gagal"
  grep -q '"code":"invalid_cleanup"' "$TMP/out39n.json" \
    || gagal "--cleanup '$buruk39' tidak berkode invalid_cleanup"
  [ "$(cat "$TMP/hasil-cleanup-buruk/lama.txt")" = "jangan hilang" ] \
    || gagal "--cleanup '$buruk39' mengubah output lama"
  [ ! -e "$TMP/hasil-cleanup-buruk/.git" ] \
    || gagal "--cleanup '$buruk39' menulis repo ke output lama"
done
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-cleanup-buruk2" --json \
  --cleanup strip --cleanup=verbatim > "$TMP/out39o.json" 2>/dev/null \
  && gagal "--cleanup berulang harusnya gagal"
grep -q '"code":"invalid_cleanup"' "$TMP/out39o.json" \
  || gagal "--cleanup berulang tidak berkode invalid_cleanup"
[ ! -e "$TMP/hasil-cleanup-buruk2" ] || gagal "--cleanup berulang menulis output"
"$BIN" --verify "$TMP/hasil-cleanup" "$TMP/repo-a" "$TMP/repo-b" \
  --cleanup strip --json > "$TMP/out39p.json" 2>/dev/null \
  && gagal "--cleanup bareng --verify harusnya gagal"
grep -q '"code":"invalid_cleanup"' "$TMP/out39p.json" \
  || gagal "cleanup bareng verify tidak berkode invalid_cleanup"
"$BIN" --verify "$TMP/hasil-tidak-ada39" "$TMP/repo-a" "$TMP/repo-b" \
  --cleanup strip --json > "$TMP/out39q.json" 2>/dev/null \
  && gagal "--cleanup bareng --verify output hilang harusnya gagal invalid_cleanup"
grep -q '"code":"invalid_cleanup"' "$TMP/out39q.json" \
  || gagal "cleanup bareng verify tidak ditolak sebelum memeriksa output"
# verify hasil ber-cleanup lolos seperti biasa
"$BIN" --verify "$TMP/hasil-cleanup" "$TMP/repo-a" "$TMP/repo-b" --json \
  > "$TMP/out39r.json" || gagal "verify hasil ber-cleanup harusnya lolos"

# 40. --log: blok Hiji-Log ringkasan commit per sumber di
# badan pesan (kontrak kepala Aegir), --log telanjang 20
# per sumber, --log=<n> 1..=100, bentuk spasi tidak
# didukung, sumber kosong satu baris empty bukan
# kegagalan, subjek panjang/kontrol/trailer palsu aman,
# invalid_log sebelum menulis, JSON log angka/null,
# cleanup strip tidak menghapus blok, verify lolos.
grep -q -- "--log" "$TMP/help.txt" || gagal "help tidak menyebut --log"
mkdir -p "$TMP/repo-ramai" && cd "$TMP/repo-ramai" && git init -q -b main \
  && echo ramai > isi.txt && git add . && git commit -qm "commit ramai 1"
for i40 in $(seq 2 25); do
  git -C "$TMP/repo-ramai" commit -q --allow-empty -m "commit ramai $i40"
done
# dry-run --log: log 20 di JSON, tidak menulis
"$BIN" --output "$TMP/hasil-log" "$TMP/repo-ramai" "$TMP/repo-b" \
  --log --dry-run --json > "$TMP/out40.json" \
  || gagal "dry-run --log harusnya lolos"
grep -q '"log":20' "$TMP/out40.json" || gagal "dry-run --log JSON bukan 20"
[ ! -e "$TMP/hasil-log" ] || gagal "dry-run --log menulis output"
"$BIN" --output "$TMP/hasil-log" "$TMP/repo-ramai" "$TMP/repo-b" \
  --log --dry-run > "$TMP/out40.txt" || gagal "dry-run teks --log harusnya lolos"
grep -q "log: 20" "$TMP/out40.txt" || gagal "dry-run teks tidak menyebut log 20"
[ ! -e "$TMP/hasil-log" ] || gagal "dry-run teks --log menulis output"
# gabung --log bawaan: repo 25 commit terpotong 20, terbaru
# dulu, urutan sumber = urutan argumen, blok sebelum trailer
"$BIN" --output "$TMP/hasil-log" "$TMP/repo-ramai" "$TMP/repo-b" \
  --log --json > "$TMP/out40b.json" || gagal "gabung --log harusnya lolos"
grep -q '"log":20' "$TMP/out40b.json" || gagal "gabung --log JSON bukan 20"
git -C "$TMP/hasil-log" cat-file commit HEAD > "$TMP/commit40.txt"
python3 - "$TMP/commit40.txt" <<'PYEOF' || gagal "isi blok Hiji-Log bawaan salah"
import re, sys
body = open(sys.argv[1]).read().split("\n\n", 1)[1]
lines = body.splitlines()
assert lines[0].startswith("Hiji: gabung repo "), lines[0]
assert lines[1] == "" and lines[2] == "Hiji-Log:", lines[:3]
assert re.fullmatch(r"- repo-ramai \(main, [0-9a-f]+\):", lines[3]), lines[3]
ramai = lines[4:24]
assert len(ramai) == 20, ramai
for j, line in enumerate(ramai):
    assert re.fullmatch(r"  - [0-9a-f]+ commit ramai %d" % (25 - j), line), line
assert re.fullmatch(r"- repo-b \(main, [0-9a-f]+\):", lines[24]), lines[24]
assert re.fullmatch(r"  - [0-9a-f]+ commit kedua repo-b", lines[25]), lines[25]
assert re.fullmatch(r"  - [0-9a-f]+ commit repo-b", lines[26]), lines[26]
assert lines[27] == "", lines[27]
assert lines[28].startswith("Hiji-Source: repo-ramai main "), lines[28]
assert lines[29].startswith("Hiji-Source: repo-b main "), lines[29]
assert "commit ramai 5" not in body, body
PYEOF
# --log=2: dua per sumber
"$BIN" --output "$TMP/hasil-log2" "$TMP/repo-ramai" "$TMP/repo-b" \
  --log=2 --json > "$TMP/out40c.json" || gagal "gabung --log=2 harusnya lolos"
grep -q '"log":2' "$TMP/out40c.json" || gagal "gabung --log=2 JSON bukan 2"
git -C "$TMP/hasil-log2" log -1 --format=%B > "$TMP/body40c.txt"
[ "$(grep -c '^  - ' "$TMP/body40c.txt")" -eq 4 ] \
  || gagal "--log=2 jumlah entri bukan 4"
grep -q "commit ramai 25" "$TMP/body40c.txt" || gagal "--log=2 kehilangan commit terbaru"
grep -q "commit ramai 23" "$TMP/body40c.txt" && gagal "--log=2 memuat commit ketiga"
# tanpa flag: log null, badan lama persis tanpa blok
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-tanpa-log" --dry-run --json \
  > "$TMP/out40d.json" || gagal "dry-run tanpa --log harusnya lolos"
grep -q '"log":null' "$TMP/out40d.json" || gagal "tanpa flag log dry-run bukan null"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-tanpa-log" --json \
  > "$TMP/out40e.json" || gagal "gabung tanpa --log harusnya lolos"
grep -q '"log":null' "$TMP/out40e.json" || gagal "tanpa flag log gabung bukan null"
git -C "$TMP/hasil-tanpa-log" log -1 --format=%B | grep -q "Hiji-Log:" \
  && gagal "tanpa --log badan memuat blok Hiji-Log"
git -C "$TMP/hasil-tanpa-log" log -1 --format=%B | grep -q "^repo-a: " \
  || gagal "tanpa --log daftar sumber lama hilang"
# sumber kosong bareng --log: satu baris empty, bukan gagal,
# tanpa folder, parent hanya sumber berisi, verify lolos
mkdir -p "$TMP/gamma" && git -C "$TMP/gamma" init -q -b main
"$BIN" --output "$TMP/hasil-log-kosong" "$TMP/repo-a" "$TMP/gamma" \
  --log=3 --json > "$TMP/out40f.json" \
  || gagal "gabung --log sumber kosong harusnya lolos"
grep -q '"log":3' "$TMP/out40f.json" || gagal "gabung sumber kosong log JSON bukan 3"
grep -q '"folder":"gamma","repo":"[^"]*","ref_format":"files","branch":"main","commit":null,"commits":0' \
  "$TMP/out40f.json" || gagal "sumber kosong JSON commit bukan null/0"
git -C "$TMP/hasil-log-kosong" log -1 --format=%B \
  | grep -qx -- "- gamma (main, empty): tidak ada commit" \
  || gagal "baris empty sumber kosong salah"
[ ! -e "$TMP/hasil-log-kosong/gamma" ] || gagal "sumber kosong menyumbang folder"
[ "$(git -C "$TMP/hasil-log-kosong" cat-file -p HEAD | grep -c '^parent ')" -eq 1 ] \
  || gagal "parent gabungan sumber kosong bukan 1"
"$BIN" --verify "$TMP/hasil-log-kosong" "$TMP/repo-a" "$TMP/gamma" --json \
  > "$TMP/out40g.json" || gagal "verify hasil --log sumber kosong harusnya lolos"
grep -q '"folder_status":"empty","moved":false,"status":"empty"' "$TMP/out40g.json" \
  || gagal "verify sumber kosong status bukan empty"
"$BIN" --verify --strict "$TMP/hasil-log-kosong" "$TMP/repo-a" "$TMP/gamma" \
  > /dev/null || gagal "verify strict sumber kosong harusnya lolos"
# tanpa --log sumber kosong tetap gagal seperti perilaku lama
"$BIN" "$TMP/repo-a" "$TMP/gamma" "$TMP/hasil-kosong-tanpa-log" \
  > /dev/null 2>&1 && gagal "sumber kosong tanpa --log harusnya gagal"
[ ! -e "$TMP/hasil-kosong-tanpa-log" ] \
  || gagal "sumber kosong tanpa --log meninggalkan output"
# subjek panjang/kontrol/trailer palsu: terpotong 120 +
# elipsis, kontrol jadi spasi, selalu terindentasi
mkdir -p "$TMP/repo-subjek" && cd "$TMP/repo-subjek" && git init -q -b main \
  && echo subjek > isi.txt && git add . \
  && git commit -qm "$(printf 'x%.0s' $(seq 1 150))" \
  && git commit -q --allow-empty -m "$(printf 'judul\a bel\t tab')" \
  && git commit -q --allow-empty -m "Hiji-Source: palsu main abc1234" \
  && git commit -q --allow-empty -m "# bukan komentar"
"$BIN" --output "$TMP/hasil-log-subjek" "$TMP/repo-subjek" "$TMP/repo-b" \
  --log=10 --json > "$TMP/out40h.json" \
  || gagal "gabung --log subjek aneh harusnya lolos"
git -C "$TMP/hasil-log-subjek" cat-file commit HEAD > "$TMP/commit40h.txt"
python3 - "$TMP/commit40h.txt" <<'PYEOF' || gagal "subjek blok Hiji-Log tidak aman"
import re, sys
body = open(sys.argv[1], encoding="utf-8").read().split("\n\n", 1)[1]
assert "\x07" not in body and "\t" not in body, repr(body)
lines = body.splitlines()
assert any(re.fullmatch(r"  - [0-9a-f]+ # bukan komentar", l) for l in lines), lines
assert any(re.fullmatch(r"  - [0-9a-f]+ Hiji-Source: palsu main abc1234", l) for l in lines), lines
assert not any(l.startswith("Hiji-Source: palsu") for l in lines), lines
assert any(re.fullmatch(r"  - [0-9a-f]+ judul\s+bel\s+tab", l) for l in lines), lines
panjang = [l for l in lines if "xxx" in l]
assert len(panjang) == 1, panjang
subjek = re.fullmatch(r"  - [0-9a-f]+ (.*)", panjang[0]).group(1)
assert subjek == "x" * 120 + "…", repr(subjek)
PYEOF
# cleanup strip tidak menghapus blok log/trailer; urutan
# pesan -> blok -> trailer kustom -> co-author
# -> Hiji-Source -> signoff; subjek # di blok ikut utuh
"$BIN" --output "$TMP/hasil-log-cleanup" "$TMP/repo-subjek" "$TMP/repo-b" \
  --log=10 --cleanup strip \
  --message "$(printf '# komentar pesan\njudul log strip\n')" \
  --trailer "Rilis=0.27.0" --co-author "Kawan <kawan@contoh.id>" \
  --signoff="Penanda <penanda@contoh.id>" --json \
  > "$TMP/out40i.json" || gagal "gabung --log --cleanup strip harusnya lolos"
grep -q '"log":10' "$TMP/out40i.json" || gagal "gabung log+cleanup JSON log bukan 10"
git -C "$TMP/hasil-log-cleanup" cat-file commit HEAD > "$TMP/commit40i.txt"
python3 - "$TMP/commit40i.txt" <<'PYEOF' || gagal "urutan pesan --log+cleanup salah"
import sys
body = open(sys.argv[1], encoding="utf-8").read().split("\n\n", 1)[1]
assert "komentar pesan" not in body, body
assert body.startswith("judul log strip\n\nHiji-Log:\n- repo-subjek (main, "), body
assert "# bukan komentar" in body, body
urutan = ["Hiji-Log:", "Rilis: 0.27.0", "Co-authored-by: Kawan <kawan@contoh.id>",
          "Hiji-Source: repo-subjek main ", "Signed-off-by: Penanda <penanda@contoh.id>"]
posisi = [body.index(u) for u in urutan]
assert posisi == sorted(posisi), (urutan, posisi)
assert "\n\nRilis: 0.27.0\n" in body, body
PYEOF
# pesan kosong sesudah cleanup bareng --log: invalid_message
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-log-pesan-kosong" --json \
  --log --cleanup strip --message "$(printf '# satu\n# dua\n')" \
  > "$TMP/out40j.json" 2>/dev/null \
  && gagal "pesan kosong sesudah strip bareng --log harusnya gagal"
grep -q '"code":"invalid_message"' "$TMP/out40j.json" \
  || gagal "pesan kosong bareng --log tidak berkode invalid_message"
[ ! -e "$TMP/hasil-log-pesan-kosong" ] \
  || gagal "pesan kosong bareng --log menulis output"
# invalid_log: 0/negatif/bukan angka/>100/kosong/berulang/
# bareng verify, semua sebelum menulis apa pun
mkdir -p "$TMP/hasil-log-buruk" && echo "jangan hilang" > "$TMP/hasil-log-buruk/lama.txt"
for buruk40 in "--log=0" "--log=-1" "--log=abc" "--log=101" "--log="; do
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-log-buruk" --json \
    "$buruk40" > "$TMP/out40k.json" 2>/dev/null \
    && gagal "'$buruk40' harusnya gagal"
  grep -q '"code":"invalid_log"' "$TMP/out40k.json" \
    || gagal "'$buruk40' tidak berkode invalid_log"
  [ "$(cat "$TMP/hasil-log-buruk/lama.txt")" = "jangan hilang" ] \
    || gagal "'$buruk40' mengubah output lama"
  [ ! -e "$TMP/hasil-log-buruk/.git" ] || gagal "'$buruk40' menulis repo"
done
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-log-buruk2" --json \
  --log --log=2 > "$TMP/out40l.json" 2>/dev/null \
  && gagal "--log berulang harusnya gagal"
grep -q '"code":"invalid_log"' "$TMP/out40l.json" \
  || gagal "--log berulang tidak berkode invalid_log"
[ ! -e "$TMP/hasil-log-buruk2" ] || gagal "--log berulang menulis output"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-log-buruk2" --json \
  --log=2 --log > "$TMP/out40m.json" 2>/dev/null \
  && gagal "--log=2 --log berulang harusnya gagal"
grep -q '"code":"invalid_log"' "$TMP/out40m.json" \
  || gagal "--log=2 --log tidak berkode invalid_log"
[ ! -e "$TMP/hasil-log-buruk2" ] || gagal "--log berulang kedua menulis output"
"$BIN" --verify "$TMP/hasil-tidak-ada40" "$TMP/repo-a" "$TMP/repo-b" \
  --log --json > "$TMP/out40n.json" 2>/dev/null \
  && gagal "--log bareng --verify harusnya gagal"
grep -q '"code":"invalid_log"' "$TMP/out40n.json" \
  || gagal "--log bareng verify tidak ditolak invalid_log sebelum memeriksa"
# bentuk spasi: angka sesudah --log terbaca repo, gagal wajar
"$BIN" --output "$TMP/hasil-log-spasi" "$TMP/repo-a" "$TMP/repo-b" \
  --log 5 --json > "$TMP/out40o.json" 2>/dev/null \
  && gagal "--log 5 bentuk spasi harusnya gagal, 5 terbaca repo"
[ ! -e "$TMP/hasil-log-spasi" ] || gagal "--log bentuk spasi meninggalkan output"
# verify hasil berlog biasa lolos, termasuk strict
"$BIN" --verify --strict "$TMP/hasil-log" "$TMP/repo-ramai" "$TMP/repo-b" --json \
  > "$TMP/out40p.json" || gagal "verify strict hasil berlog harusnya lolos"
grep -q '"ok":true' "$TMP/out40p.json" || gagal "verify hasil berlog ok bukan true"

# 41. --config: config lokal terpasang sesudah gabungan
# (kontrak kepala Aegir), berulang + bentuk =, duplikat
# terakhir menang, JSON config terurut / {} tanpa flag,
# dry-run tidak menulis, kunci berbahaya dan kunci rusak
# invalid_config sebelum menulis, bareng verify ditolak,
# flag eksplisit menang, signoff telanjang dari --config.
grep -q -- "--config" "$TMP/help.txt" || gagal "help tidak menyebut --config"
# dry-run: JSON config terurut kunci, tidak menulis apa pun
"$BIN" --output "$TMP/hasil-config" "$TMP/repo-a" "$TMP/repo-b" \
  --config user.name="Nama Kamu" --config=pull.rebase=true \
  --config init.defaultBranch=main --dry-run --json \
  > "$TMP/out41.json" || gagal "dry-run --config harusnya lolos"
grep -q '"config":{"init.defaultbranch":"main","pull.rebase":"true","user.name":"Nama Kamu"}' \
  "$TMP/out41.json" || gagal "dry-run --config JSON config tidak terurut/persis"
[ ! -e "$TMP/hasil-config" ] || gagal "dry-run --config menulis output"
"$BIN" --output "$TMP/hasil-config" "$TMP/repo-a" "$TMP/repo-b" \
  --config user.name="Nama Kamu" --dry-run > "$TMP/out41.txt" \
  || gagal "dry-run teks --config harusnya lolos"
grep -q "config: user.name=Nama Kamu" "$TMP/out41.txt" \
  || gagal "dry-run teks tidak menyebut config"
[ ! -e "$TMP/hasil-config" ] || gagal "dry-run teks --config menulis output"
# gabung: config terbaca git config, JSON sama seperti dry-run
"$BIN" --output "$TMP/hasil-config" "$TMP/repo-a" "$TMP/repo-b" \
  --config user.name="Nama Kamu" --config=user.email=nama@contoh.id \
  --config pull.rebase=true --config init.defaultBranch=main \
  --author "Penulis <penulis@contoh.id>" \
  --committer "Penggabung <penggabung@contoh.id>" --json \
  > "$TMP/out41b.json" || gagal "gabung --config harusnya lolos"
grep -q '"config":{"init.defaultbranch":"main","pull.rebase":"true","user.email":"nama@contoh.id","user.name":"Nama Kamu"}' \
  "$TMP/out41b.json" || gagal "gabung --config JSON config tidak terurut/persis"
[ "$(git -C "$TMP/hasil-config" config --get user.name)" = "Nama Kamu" ] \
  || gagal "config user.name tidak terpasang terbaca git"
[ "$(git -C "$TMP/hasil-config" config --get user.email)" = "nama@contoh.id" ] \
  || gagal "config user.email tidak terpasang terbaca git"
[ "$(git -C "$TMP/hasil-config" config --get pull.rebase)" = "true" ] \
  || gagal "config pull.rebase tidak terpasang terbaca git"
[ "$(git -C "$TMP/hasil-config" config --get init.defaultbranch)" = "main" ] \
  || gagal "config init.defaultbranch tidak terpasang terbaca git"
# flag eksplisit menang: config user.name tidak mengubah
# author/committer commit gabungan
[ "$(git -C "$TMP/hasil-config" log -1 --format='%an <%ae>')" = "Penulis <penulis@contoh.id>" ] \
  || gagal "--config mengubah author commit gabungan"
[ "$(git -C "$TMP/hasil-config" log -1 --format='%cn <%ce>')" = "Penggabung <penggabung@contoh.id>" ] \
  || gagal "--config mengubah committer commit gabungan"
# tanpa flag: config {} di dry-run dan gabung, perilaku lama
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-tanpa-config" \
  --dry-run --json > "$TMP/out41c.json" \
  || gagal "dry-run tanpa --config harusnya lolos"
grep -q '"config":{}' "$TMP/out41c.json" \
  || gagal "tanpa flag config dry-run bukan {}"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-tanpa-config" --json \
  > "$TMP/out41d.json" || gagal "gabung tanpa --config harusnya lolos"
grep -q '"config":{}' "$TMP/out41d.json" \
  || gagal "tanpa flag config gabung bukan {}"
# duplikat kunci tidak peka kapitalisasi: terakhir menang,
# JSON satu entri hasil akhir saja
"$BIN" --output "$TMP/hasil-config-dobel" "$TMP/repo-a" "$TMP/repo-b" \
  --config user.name=Pertama --config User.NAME=Terakhir --json \
  > "$TMP/out41e.json" || gagal "gabung --config duplikat harusnya lolos"
grep -q '"config":{"user.name":"Terakhir"}' "$TMP/out41e.json" \
  || gagal "duplikat --config JSON bukan hasil akhir saja"
[ "$(git -C "$TMP/hasil-config-dobel" config --get user.name)" = "Terakhir" ] \
  || gagal "duplikat --config terakhir tidak menang di repo"
# signoff telanjang dari --config: tanpa flag author
# dan tanpa environment author, pasangan --config dipakai
env -u GIT_AUTHOR_NAME -u GIT_AUTHOR_EMAIL \
  "$BIN" --output "$TMP/hasil-config-signoff" "$TMP/repo-a" "$TMP/repo-b" \
  --config user.name="Dari Config" --config user.email=dari@config.id \
  --signoff --json > "$TMP/out41f.json" \
  || gagal "signoff telanjang dari --config harusnya lolos"
git -C "$TMP/hasil-config-signoff" log -1 --format=%B \
  | grep -qx "Signed-off-by: Dari Config <dari@config.id>" \
  || gagal "signoff dari --config tidak tertulis"
# environment identitas menang lawan --config
"$BIN" --output "$TMP/hasil-config-signoff-env" "$TMP/repo-a" "$TMP/repo-b" \
  --config user.name="Dari Config" --config user.email=dari@config.id \
  --signoff --json > "$TMP/out41g.json" \
  || gagal "signoff environment lawan --config harusnya lolos"
git -C "$TMP/hasil-config-signoff-env" log -1 --format=%B \
  | grep -qx "Signed-off-by: Tes <tes@contoh.id>" \
  || gagal "environment tidak menang lawan --config buat signoff"
# flag author menang lawan --config
env -u GIT_AUTHOR_NAME -u GIT_AUTHOR_EMAIL \
  "$BIN" --output "$TMP/hasil-config-signoff-flag" "$TMP/repo-a" "$TMP/repo-b" \
  --author "Flag <flag@contoh.id>" \
  --config user.name="Dari Config" --config user.email=dari@config.id \
  --signoff --json > "$TMP/out41h.json" \
  || gagal "signoff flag author lawan --config harusnya lolos"
git -C "$TMP/hasil-config-signoff-flag" log -1 --format=%B \
  | grep -qx "Signed-off-by: Flag <flag@contoh.id>" \
  || gagal "flag author tidak menang lawan --config buat signoff"
# --config sebagian + signoff telanjang: gagal sepasang
# utuh invalid_signoff_identity, output tidak dibuat
env -u GIT_AUTHOR_NAME -u GIT_AUTHOR_EMAIL \
  "$BIN" --output "$TMP/hasil-config-signoff-sebagian" \
  "$TMP/repo-a" "$TMP/repo-b" \
  --config user.name="Dari Config" --signoff --json \
  > "$TMP/out41i.json" 2>/dev/null \
  && gagal "--config sebagian + signoff telanjang harusnya gagal"
grep -q '"code":"invalid_signoff_identity"' "$TMP/out41i.json" \
  || gagal "--config sebagian signoff tidak berkode invalid_signoff_identity"
[ ! -e "$TMP/hasil-config-signoff-sebagian" ] \
  || gagal "--config sebagian signoff menulis output"
# kunci berbahaya: ditolak invalid_config, output tidak
# dibuat, output lama tidak disentuh
mkdir -p "$TMP/hasil-config-buruk" && echo "jangan hilang" > "$TMP/hasil-config-buruk/lama.txt"
for buruk41 in \
  "alias.st=status" "core.hooksPath=/tmp/hooks" "Core.Pager=less" \
  "core.fsmonitor=perintah" "core.sshCommand=ssh" \
  "credential.helper=store" \
  "credential.https://contoh.id.helper=store" \
  "include.path=/tmp/lain.gitconfig" \
  "includeIf.gitdir:/tmp/.path=/tmp/lain.gitconfig" \
  "protocol.ext.allow=always" "diff.kustom.command=perintah" \
  "diff.kustom.textconv=perintah" "merge.kustom.driver=perintah" \
  "filter.lfs.clean=perintah" "filter.lfs.smudge=perintah" \
  "filter.lfs.process=perintah" \
  "remote.origin.url=https://contoh.id/repo.git" \
  "url.https://contoh.id/.insteadOf=gh:" "extensions.objectFormat=sha256" \
  "core.alternateObjectDirectories=/tmp/obj" "http.sslVerify=false"
do
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-config-buruk" --json \
    --config "$buruk41" > "$TMP/out41j.json" 2>/dev/null \
    && gagal "--config '$buruk41' harusnya gagal"
  grep -q '"code":"invalid_config"' "$TMP/out41j.json" \
    || gagal "--config '$buruk41' tidak berkode invalid_config"
  [ "$(cat "$TMP/hasil-config-buruk/lama.txt")" = "jangan hilang" ] \
    || gagal "--config '$buruk41' mengubah output lama"
  [ ! -e "$TMP/hasil-config-buruk/.git" ] \
    || gagal "--config '$buruk41' menulis repo"
done
# kunci rusak / bentuk rusak: invalid_config, tanpa output
for rusak41 in \
  "tanpa-sama-dengan" "user=tanpa-titik" "=nilai" ".name=Nama" \
  "user.=Nama" "user..name=Nama" "user.na_me=Nama" "user.1name=Nama"
do
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-config-rusak" --json \
    --config "$rusak41" > "$TMP/out41k.json" 2>/dev/null \
    && gagal "--config '$rusak41' harusnya gagal"
  grep -q '"code":"invalid_config"' "$TMP/out41k.json" \
    || gagal "--config '$rusak41' tidak berkode invalid_config"
  [ ! -e "$TMP/hasil-config-rusak" ] \
    || gagal "--config '$rusak41' menulis output"
done
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-config-rusak" --json \
  --config "$(printf 'user.name=Nama\nBaru')" \
  > "$TMP/out41l.json" 2>/dev/null \
  && gagal "--config nilai newline harusnya gagal"
grep -q '"code":"invalid_config"' "$TMP/out41l.json" \
  || gagal "--config nilai newline tidak berkode invalid_config"
[ ! -e "$TMP/hasil-config-rusak" ] || gagal "--config nilai newline menulis output"
# batas: 33 entri dan nilai 1025 karakter ditolak
ARGS41=""
for i41 in $(seq 1 33); do ARGS41="$ARGS41 --config hiji.k$i41=v"; done
# shellcheck disable=SC2086
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-config-rusak" --json \
  $ARGS41 > "$TMP/out41m.json" 2>/dev/null \
  && gagal "--config 33 entri harusnya gagal"
grep -q '"code":"invalid_config"' "$TMP/out41m.json" \
  || gagal "--config 33 entri tidak berkode invalid_config"
[ ! -e "$TMP/hasil-config-rusak" ] || gagal "--config 33 entri menulis output"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-config-rusak" --json \
  --config "user.name=$(printf 'x%.0s' $(seq 1 1025))" \
  > "$TMP/out41n.json" 2>/dev/null \
  && gagal "--config nilai 1025 harusnya gagal"
grep -q '"code":"invalid_config"' "$TMP/out41n.json" \
  || gagal "--config nilai 1025 tidak berkode invalid_config"
[ ! -e "$TMP/hasil-config-rusak" ] || gagal "--config nilai 1025 menulis output"
# bareng --verify: ditolak invalid_config sebelum
# memeriksa output yang tidak ada
"$BIN" --verify "$TMP/hasil-tidak-ada41" "$TMP/repo-a" "$TMP/repo-b" \
  --config user.name=Nama --json > "$TMP/out41o.json" 2>/dev/null \
  && gagal "--config bareng --verify harusnya gagal"
grep -q '"code":"invalid_config"' "$TMP/out41o.json" \
  || gagal "--config bareng verify tidak ditolak invalid_config sebelum memeriksa"
# verify hasil ber-config lolos seperti biasa
"$BIN" --verify "$TMP/hasil-config" "$TMP/repo-a" "$TMP/repo-b" --json \
  > "$TMP/out41p.json" || gagal "verify hasil ber-config harusnya lolos"
grep -q '"ok":true' "$TMP/out41p.json" || gagal "verify hasil ber-config ok bukan true"


# 42. --remote nama=url berulang: remote tambahan
# tercatat di repo gabungan, config saja tanpa
# fetch/push. Bentuk spasi dan = setara, urutan flag
# dipertahankan, origin dari --origin tampil pertama
# di JSON remotes.
"$BIN" --help > "$TMP/help42.txt" || gagal "help --remote exit bukan nol"
grep -q -- "--remote <name=url>" "$TMP/help42.txt" \
  || gagal "help tidak menyebut --remote"
# dry-run json: origin pertama lalu remote urutan flag,
# tidak menulis apa pun
"$BIN" --output "$TMP/hasil-remote" "$TMP/repo-a" "$TMP/repo-b" \
  --origin https://contoh.id/utama.git \
  --remote upstream=https://contoh.id/hulu.git \
  --remote=mirror=git@github.com:org/cermin.git \
  --dry-run --json > "$TMP/out42.json" \
  || gagal "dry-run --remote harusnya lolos"
grep -Fq '"remotes":[{"name":"origin","url":"https://contoh.id/utama.git"},{"name":"upstream","url":"https://contoh.id/hulu.git"},{"name":"mirror","url":"git@github.com:org/cermin.git"}]' \
  "$TMP/out42.json" || gagal "dry-run --remote JSON remotes tidak persis/urutan salah"
[ ! -e "$TMP/hasil-remote" ] || gagal "dry-run --remote menulis output"
# dry-run teks menyebut remote yang akan dipasang
"$BIN" --output "$TMP/hasil-remote" "$TMP/repo-a" "$TMP/repo-b" \
  --remote upstream=https://contoh.id/hulu.git \
  --remote=mirror=git@github.com:org/cermin.git \
  --dry-run > "$TMP/out42.txt" \
  || gagal "dry-run teks --remote harusnya lolos"
grep -Fq "remotes: upstream=https://contoh.id/hulu.git, mirror=git@github.com:org/cermin.git" \
  "$TMP/out42.txt" || gagal "dry-run teks tidak menyebut remote"
[ ! -e "$TMP/hasil-remote" ] || gagal "dry-run teks --remote menulis output"
# gabung: dua remote terbentuk persis (https bentuk
# spasi, scp bentuk =), JSON remotes sama urutannya
"$BIN" --output "$TMP/hasil-remote" "$TMP/repo-a" "$TMP/repo-b" \
  --remote upstream=https://contoh.id/hulu.git \
  --remote=mirror=git@github.com:org/cermin.git \
  --json > "$TMP/out42b.json" \
  || gagal "gabung --remote harusnya lolos"
grep -Fq '"remotes":[{"name":"upstream","url":"https://contoh.id/hulu.git"},{"name":"mirror","url":"git@github.com:org/cermin.git"}]' \
  "$TMP/out42b.json" || gagal "gabung --remote JSON remotes tidak persis/urutan salah"
[ "$(git -C "$TMP/hasil-remote" remote get-url upstream)" = "https://contoh.id/hulu.git" ] \
  || gagal "remote upstream tidak terbentuk persis"
[ "$(git -C "$TMP/hasil-remote" remote get-url mirror)" = "git@github.com:org/cermin.git" ] \
  || gagal "remote mirror scp tidak terbentuk persis"
[ "$(git -C "$TMP/hasil-remote" remote | wc -l)" -eq 2 ] \
  || gagal "jumlah remote hasil gabungan bukan dua"
# tanpa flag: remotes [] di dry-run dan gabung
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-tanpa-remote" \
  --dry-run --json > "$TMP/out42c.json" \
  || gagal "dry-run tanpa --remote harusnya lolos"
grep -Fq '"remotes":[]' "$TMP/out42c.json" \
  || gagal "tanpa flag remotes dry-run bukan []"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-tanpa-remote" \
  --json > "$TMP/out42d.json" \
  || gagal "gabung tanpa --remote harusnya lolos"
grep -Fq '"remotes":[]' "$TMP/out42d.json" \
  || gagal "tanpa flag remotes gabung bukan []"
# origin lewat --remote boleh: JSON origin tetap null,
# remotes berisi entri origin; teks gabung menyebut
# origin sudah tercatat, bukan menyuruh menambah lagi
"$BIN" --output "$TMP/hasil-remote-origin" "$TMP/repo-a" "$TMP/repo-b" \
  --remote origin=git@github.com:org/utama.git \
  --dry-run --json > "$TMP/out42e.json" \
  || gagal "dry-run --remote origin harusnya lolos"
grep -Fq '"origin":null' "$TMP/out42e.json" \
  || gagal "--remote origin mengisi field origin, harusnya null"
grep -Fq '"remotes":[{"name":"origin","url":"git@github.com:org/utama.git"}]' \
  "$TMP/out42e.json" || gagal "dry-run --remote origin JSON remotes tidak persis"
[ ! -e "$TMP/hasil-remote-origin" ] || gagal "dry-run --remote origin menulis output"
"$BIN" --output "$TMP/hasil-remote-origin" "$TMP/repo-a" "$TMP/repo-b" \
  --remote origin=git@github.com:org/utama.git \
  > "$TMP/out42f.txt" || gagal "gabung --remote origin harusnya lolos"
[ "$(git -C "$TMP/hasil-remote-origin" remote get-url origin)" = "git@github.com:org/utama.git" ] \
  || gagal "origin lewat --remote tidak terbentuk persis"
grep -Fq "remote terpasang: origin (git@github.com:org/utama.git)" "$TMP/out42f.txt" \
  || gagal "teks gabung tidak menyebut remote terpasang"
grep -Fq "origin sudah tercatat sebagai git@github.com:org/utama.git" "$TMP/out42f.txt" \
  || gagal "teks gabung tidak menyebut origin sudah tercatat"
grep -Fq "git remote add origin" "$TMP/out42f.txt" \
  && gagal "teks gabung menyuruh menambah origin yang sudah ada"
# path lokal eksplisit diterima semua bentuknya
"$BIN" --output "$TMP/hasil-remote-lokal" "$TMP/repo-a" "$TMP/repo-b" \
  --remote abs=/tmp/cermin.git \
  --remote titik=./cermin.git \
  --remote naik=../cermin.git \
  --remote "rumah=~/cermin.git" \
  --dry-run --json > "$TMP/out42g.json" \
  || gagal "dry-run --remote path lokal eksplisit harusnya lolos"
grep -Fq '"remotes":[{"name":"abs","url":"/tmp/cermin.git"},{"name":"titik","url":"./cermin.git"},{"name":"naik","url":"../cermin.git"},{"name":"rumah","url":"~/cermin.git"}]' \
  "$TMP/out42g.json" || gagal "dry-run --remote path lokal JSON remotes tidak persis"
[ ! -e "$TMP/hasil-remote-lokal" ] || gagal "dry-run --remote path lokal menulis output"
# duplikat nama tidak peka kapitalisasi: duplicate_remote
"$BIN" --output "$TMP/hasil-remote-dobel" "$TMP/repo-a" "$TMP/repo-b" \
  --remote upstream=https://contoh.id/a.git \
  --remote UPSTREAM=https://contoh.id/b.git \
  --json > "$TMP/out42h.json" 2>/dev/null \
  && gagal "--remote duplikat harusnya gagal"
grep -q '"code":"duplicate_remote"' "$TMP/out42h.json" \
  || gagal "--remote duplikat tidak berkode duplicate_remote"
[ ! -e "$TMP/hasil-remote-dobel" ] || gagal "--remote duplikat menulis output"
# --remote origin=... bareng --origin: duplicate_remote
"$BIN" --output "$TMP/hasil-remote-dobel" "$TMP/repo-a" "$TMP/repo-b" \
  --origin https://contoh.id/utama.git \
  --remote Origin=https://contoh.id/lain.git \
  --json > "$TMP/out42i.json" 2>/dev/null \
  && gagal "--remote origin bareng --origin harusnya gagal"
grep -q '"code":"duplicate_remote"' "$TMP/out42i.json" \
  || gagal "--remote origin bareng --origin tidak berkode duplicate_remote"
[ ! -e "$TMP/hasil-remote-dobel" ] || gagal "--remote origin bareng --origin menulis output"
# nama rusak dan url rusak: invalid_remote, output lama
# utuh, repo tidak ditulis
mkdir -p "$TMP/hasil-remote-buruk" && echo "jangan hilang" > "$TMP/hasil-remote-buruk/lama.txt"
for buruk42 in \
  "-buruk=https://contoh.id/repo.git" \
  ".buruk=https://contoh.id/repo.git" \
  "_buruk=https://contoh.id/repo.git" \
  "buruk..nama=https://contoh.id/repo.git" \
  "buruk.lock=https://contoh.id/repo.git" \
  "buruk/nama=https://contoh.id/repo.git" \
  "tanpa-sama-dengan" \
  "=https://contoh.id/repo.git" \
  "kosong=" \
  "a=ext::perintah" \
  "a=file:///tmp/repo.git" \
  "a=ftp://contoh.id/repo.git" \
  "a=https://pengguna:sandi@contoh.id/repo.git" \
  "a=https://token@contoh.id/repo.git" \
  "a=https://contoh.id/repo.git?token=rahasia" \
  "a=https://contoh.id/repo.git?password=rahasia" \
  "a=repo-telanjang.git" \
  "a=-https://contoh.id/repo.git" \
  "a==https://contoh.id/repo.git"
do
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-remote-buruk" --json \
    --remote "$buruk42" > "$TMP/out42j.json" 2>/dev/null \
    && gagal "--remote '$buruk42' harusnya gagal"
  grep -q '"code":"invalid_remote"' "$TMP/out42j.json" \
    || gagal "--remote '$buruk42' tidak berkode invalid_remote"
  [ "$(cat "$TMP/hasil-remote-buruk/lama.txt")" = "jangan hilang" ] \
    || gagal "--remote '$buruk42' mengubah output lama"
  [ ! -e "$TMP/hasil-remote-buruk/.git" ] \
    || gagal "--remote '$buruk42' menulis repo"
done
# url berkredensial tidak boleh tercetak di error
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-remote-buruk" --json \
  --remote "a=https://pengguna:sandi-rahasia-42@contoh.id/repo.git" \
  > "$TMP/out42j2.json" 2>/dev/null \
  && gagal "--remote berkredensial harusnya gagal"
grep -Fq "sandi-rahasia-42" "$TMP/out42j2.json" \
  && gagal "error --remote membocorkan kredensial url"
# karakter kontrol di url ditolak tanpa menulis
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-remote-buruk" --json \
  --remote "$(printf 'a=https://contoh.id/repo\t.git')" \
  > "$TMP/out42k.json" 2>/dev/null \
  && gagal "--remote url kontrol harusnya gagal"
grep -q '"code":"invalid_remote"' "$TMP/out42k.json" \
  || gagal "--remote url kontrol tidak berkode invalid_remote"
[ "$(cat "$TMP/hasil-remote-buruk/lama.txt")" = "jangan hilang" ] \
  || gagal "--remote url kontrol mengubah output lama"
[ ! -e "$TMP/hasil-remote-buruk/.git" ] \
  || gagal "--remote url kontrol menulis repo"
# bareng --verify: ditolak invalid_remote sebelum
# memeriksa output yang tidak ada
"$BIN" --verify "$TMP/hasil-tidak-ada42" "$TMP/repo-a" "$TMP/repo-b" \
  --remote upstream=https://contoh.id/hulu.git \
  --json > "$TMP/out42l.json" 2>/dev/null \
  && gagal "--remote bareng --verify harusnya gagal"
grep -q '"code":"invalid_remote"' "$TMP/out42l.json" \
  || gagal "--remote bareng verify tidak ditolak invalid_remote sebelum memeriksa"
# verify hasil ber-remote lolos seperti biasa
"$BIN" --verify "$TMP/hasil-remote" "$TMP/repo-a" "$TMP/repo-b" --json \
  > "$TMP/out42m.json" || gagal "verify hasil ber-remote harusnya lolos"
grep -q '"ok":true' "$TMP/out42m.json" || gagal "verify hasil ber-remote ok bukan true"

# 43. --description: deskripsi repo hasil ditulis ke
# .git/description sesudah gabungan, sekali saja,
# bentuk spasi dan = setara, JSON description persis
# di dry-run dan gabung / null tanpa flag.
"$BIN" --help > "$TMP/help43.txt" || gagal "help --description exit bukan nol"
grep -q -- "--description <text>" "$TMP/help43.txt" \
  || gagal "help tidak menyebut --description"
DESK43=$'Repo gabungan 🎉 "rilis" \\ utuh\nBaris kedua é'
# dry-run json: description persis multi-baris unicode,
# tidak menulis apa pun
"$BIN" --output "$TMP/hasil-description" "$TMP/repo-a" "$TMP/repo-b" \
  --description "$DESK43" --dry-run --json > "$TMP/out43.json" \
  || gagal "dry-run --description harusnya lolos"
python3 - "$TMP/out43.json" <<'PYEOF43' || gagal "json dry-run --description isinya salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and d["dry_run"] is True, d
assert d["description"] == 'Repo gabungan 🎉 "rilis" \\ utuh\nBaris kedua é', d
PYEOF43
[ ! -e "$TMP/hasil-description" ] || gagal "dry-run --description menulis output"
# dry-run teks menyebut description yang akan ditulis
"$BIN" --output "$TMP/hasil-description" "$TMP/repo-a" "$TMP/repo-b" \
  --description "$DESK43" --dry-run > "$TMP/out43.txt" \
  || gagal "dry-run teks --description harusnya lolos"
grep -Fq "description: Repo gabungan 🎉" "$TMP/out43.txt" \
  || gagal "dry-run teks tidak menyebut description"
[ ! -e "$TMP/hasil-description" ] || gagal "dry-run teks --description menulis output"
# gabung: .git/description persis teks + newline akhir,
# JSON sama seperti dry-run, description tidak masuk
# pesan commit dan trailer Hiji-Source tetap ada
"$BIN" --output "$TMP/hasil-description" "$TMP/repo-a" "$TMP/repo-b" \
  --description "$DESK43" --json > "$TMP/out43b.json" \
  || gagal "gabung --description harusnya lolos"
python3 - "$TMP/out43b.json" <<'PYEOF43B' || gagal "json gabung --description isinya salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True, d
assert d["description"] == 'Repo gabungan 🎉 "rilis" \\ utuh\nBaris kedua é', d
PYEOF43B
printf '%s\n' "$DESK43" > "$TMP/description43.expected"
cmp "$TMP/description43.expected" "$TMP/hasil-description/.git/description" \
  || gagal ".git/description tidak persis teks + newline akhir"
git -C "$TMP/hasil-description" log -1 --format=%B > "$TMP/pesan43.txt"
grep -Fq "🎉" "$TMP/pesan43.txt" \
  && gagal "description ikut masuk pesan commit gabungan"
[ "$(grep -c '^Hiji-Source: ' "$TMP/pesan43.txt")" -eq 2 ] \
  || gagal "trailer Hiji-Source berubah gara-gara --description"
# bentuk = dengan teks diawali strip: sah, tertulis persis,
# teks gabung menyebut description terpasang
"$BIN" --output "$TMP/hasil-description-strip" "$TMP/repo-a" "$TMP/repo-b" \
  --description="- deskripsi diawali strip" \
  > "$TMP/out43c.txt" || gagal "gabung --description= strip harusnya lolos"
[ "$(cat "$TMP/hasil-description-strip/.git/description")" = "- deskripsi diawali strip" ] \
  || gagal "description diawali strip tidak tertulis persis"
grep -Fq "description terpasang di .git/description: - deskripsi diawali strip" \
  "$TMP/out43c.txt" || gagal "teks gabung tidak menyebut description terpasang"
# teks sudah berakhir newline: tidak ditambah newline lagi
"$BIN" --output "$TMP/hasil-description-newline" "$TMP/repo-a" "$TMP/repo-b" \
  --description=$'Sudah ada newline\n' --json > "$TMP/out43d.json" \
  || gagal "gabung --description newline akhir harusnya lolos"
printf 'Sudah ada newline\n' > "$TMP/description43d.expected"
cmp "$TMP/description43d.expected" "$TMP/hasil-description-newline/.git/description" \
  || gagal "description ber-newline akhir ditambah newline lagi"
python3 - "$TMP/out43d.json" <<'PYEOF43D' || gagal "json --description newline akhir isinya salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["description"] == "Sudah ada newline\n", d
PYEOF43D
# tanpa flag: description null di dry-run dan gabung,
# .git/description bawaan git init tidak disentuh
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-tanpa-description" \
  --dry-run --json > "$TMP/out43e.json" \
  || gagal "dry-run tanpa --description harusnya lolos"
grep -Fq '"description":null' "$TMP/out43e.json" \
  || gagal "tanpa flag description dry-run bukan null"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-tanpa-description" \
  --json > "$TMP/out43f.json" \
  || gagal "gabung tanpa --description harusnya lolos"
grep -Fq '"description":null' "$TMP/out43f.json" \
  || gagal "tanpa flag description gabung bukan null"
mkdir -p "$TMP/init-default43" && git init -q "$TMP/init-default43"
cmp "$TMP/init-default43/.git/description" \
  "$TMP/hasil-tanpa-description/.git/description" \
  || gagal "tanpa flag .git/description bawaan ikut berubah"
# batas 4096 karakter sah di dry-run, tidak menulis
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-description-4096" \
  --description="$(printf 'x%.0s' $(seq 1 4096))" --dry-run --json \
  > "$TMP/out43g.json" || gagal "dry-run --description 4096 harusnya lolos"
[ ! -e "$TMP/hasil-description-4096" ] \
  || gagal "dry-run --description 4096 menulis output"
# isi rusak: invalid_description, output lama utuh,
# repo tidak ditulis
mkdir -p "$TMP/hasil-description-buruk" && echo "jangan hilang" > "$TMP/hasil-description-buruk/lama.txt"
for buruk43 in \
  "" \
  "   " \
  "$(printf 'kontrol\abel')" \
  "Hiji-Source: repo-a main abc1234" \
  "hiji-source:repo-a main abc1234" \
  "Catatan: nilai" \
  "$(printf 'pesan\nSigned-off-by: Nama <nama@contoh.id>')" \
  "$(printf 'x%.0s' $(seq 1 4097))"
do
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-description-buruk" --json \
    --description="$buruk43" > "$TMP/out43h.json" 2>/dev/null \
    && gagal "--description rusak harusnya gagal: $buruk43"
  grep -q '"code":"invalid_description"' "$TMP/out43h.json" \
    || gagal "--description rusak tidak berkode invalid_description: $buruk43"
  [ "$(cat "$TMP/hasil-description-buruk/lama.txt")" = "jangan hilang" ] \
    || gagal "--description rusak mengubah output lama: $buruk43"
  [ ! -e "$TMP/hasil-description-buruk/.git" ] \
    || gagal "--description rusak menulis repo: $buruk43"
done
# dry-run isi rusak juga invalid_description, tanpa output
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-description-dry-buruk" \
  --description="Hiji-Source: palsu main abc1234" --dry-run --json \
  > "$TMP/out43i.json" 2>/dev/null \
  && gagal "dry-run --description trailer palsu harusnya gagal"
grep -q '"code":"invalid_description"' "$TMP/out43i.json" \
  || gagal "dry-run --description trailer palsu tidak berkode invalid_description"
[ ! -e "$TMP/hasil-description-dry-buruk" ] \
  || gagal "dry-run --description trailer palsu menulis output"
# berulang semua kombinasi bentuk: invalid_description,
# bukan terakhir-menang, tanpa output
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-description-dobel" --json \
  --description satu --description dua > "$TMP/out43j.json" 2>/dev/null \
  && gagal "--description berulang spasi harusnya gagal"
grep -q '"code":"invalid_description"' "$TMP/out43j.json" \
  || gagal "--description berulang spasi tidak berkode invalid_description"
[ ! -e "$TMP/hasil-description-dobel" ] \
  || gagal "--description berulang spasi menulis output"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-description-dobel" --json \
  --description=satu --description dua > "$TMP/out43k.json" 2>/dev/null \
  && gagal "--description berulang campuran harusnya gagal"
grep -q '"code":"invalid_description"' "$TMP/out43k.json" \
  || gagal "--description berulang campuran tidak berkode invalid_description"
[ ! -e "$TMP/hasil-description-dobel" ] \
  || gagal "--description berulang campuran menulis output"
# nilai diawali strip lewat bentuk spasi: ditolak
# invalid_description, diarahkan ke bentuk =
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-description-dobel" --json \
  --description "-foo" > "$TMP/out43l.json" 2>/dev/null \
  && gagal "--description spasi diawali strip harusnya gagal"
grep -q '"code":"invalid_description"' "$TMP/out43l.json" \
  || gagal "--description spasi strip tidak berkode invalid_description"
[ ! -e "$TMP/hasil-description-dobel" ] \
  || gagal "--description spasi strip menulis output"
# bareng --verify: ditolak invalid_description sebelum
# memeriksa output yang tidak ada
"$BIN" --verify "$TMP/hasil-tidak-ada43" "$TMP/repo-a" "$TMP/repo-b" \
  --description "Deskripsi apa pun" \
  --json > "$TMP/out43m.json" 2>/dev/null \
  && gagal "--description bareng --verify harusnya gagal"
grep -q '"code":"invalid_description"' "$TMP/out43m.json" \
  || gagal "--description bareng verify tidak ditolak invalid_description sebelum memeriksa"
# verify hasil ber-description lolos, dan verify tidak
# memeriksa description: diubah sesudah gabung tetap lolos
"$BIN" --verify "$TMP/hasil-description" "$TMP/repo-a" "$TMP/repo-b" --json \
  > "$TMP/out43n.json" || gagal "verify hasil ber-description harusnya lolos"
grep -q '"ok":true' "$TMP/out43n.json" || gagal "verify hasil ber-description ok bukan true"
echo "diubah manual sesudah gabung" > "$TMP/hasil-description/.git/description"
"$BIN" --verify "$TMP/hasil-description" "$TMP/repo-a" "$TMP/repo-b" --json \
  > "$TMP/out43o.json" || gagal "verify sesudah description diubah harusnya tetap lolos"
grep -q '"ok":true' "$TMP/out43o.json" \
  || gagal "verify ikut memeriksa description, ok bukan true"

# 44. --object-format: gabung repo sha256, campuran ditolak
buat_repo256() { # nama isi
  mkdir -p "$TMP/$1" && cd "$TMP/$1" && git init -q -b main --object-format=sha256
  echo "$2" > isi.txt && git add . && git commit -qm "commit $1"
}
buat_repo256 repo-256a "isi 256A"
buat_repo256 repo-256b "isi 256B"
# tanpa flag format mengikuti sumber lokal sha256
"$BIN" "$TMP/repo-256a" "$TMP/repo-256b" "$TMP/hasil-256" --json \
  > "$TMP/out44.json" || gagal "gabung sha256 tanpa flag gagal"
grep -q '"object_format":"sha256"' "$TMP/out44.json" \
  || gagal "gabung sha256 object_format bukan sha256"
[ "$(git -C "$TMP/hasil-256" rev-parse --show-object-format)" = "sha256" ] \
  || gagal "hasil gabung sha256 formatnya bukan sha256"
[ "$(cat "$TMP/hasil-256/repo-256a/isi.txt")" = "isi 256A" ] \
  || gagal "isi folder sha256 A salah"
"$BIN" --verify "$TMP/hasil-256" "$TMP/repo-256a" "$TMP/repo-256b" --json \
  > "$TMP/out44v.json" || gagal "verify hasil sha256 harusnya lolos"
grep -q '"ok":true' "$TMP/out44v.json" || gagal "verify sha256 ok bukan true"
# flag eksplisit bentuk = dan dry-run json
"$BIN" --output "$TMP/hasil-256-dry" "$TMP/repo-256a" "$TMP/repo-256b" \
  --object-format=sha256 --dry-run --json > "$TMP/out44d.json" \
  || gagal "dry-run sha256 gagal"
grep -q '"object_format":"sha256"' "$TMP/out44d.json" \
  || gagal "dry-run sha256 object_format bukan sha256"
[ ! -e "$TMP/hasil-256-dry" ] || gagal "dry-run sha256 menulis output"
# sha1 lama: object_format sha1 tampil
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-256-sha1" --dry-run --json \
  > "$TMP/out44s.json" || gagal "dry-run sha1 gagal"
grep -q '"object_format":"sha1"' "$TMP/out44s.json" \
  || gagal "dry-run sha1 object_format bukan sha1"
# campuran sha1+sha256 ditolak sebelum menulis
"$BIN" "$TMP/repo-a" "$TMP/repo-256a" "$TMP/hasil-campur" --json \
  > "$TMP/out44c.json" 2>/dev/null \
  && gagal "campuran sha1+sha256 harusnya gagal"
grep -q '"code":"invalid_object_format"' "$TMP/out44c.json" \
  || gagal "campuran tidak berkode invalid_object_format"
[ ! -e "$TMP/hasil-campur" ] || gagal "campuran menulis output"
# flag beda dari sumber lokal ditolak sebelum menulis
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-beda-format" \
  --object-format sha256 --json > "$TMP/out44b.json" 2>/dev/null \
  && gagal "--object-format beda sumber harusnya gagal"
grep -q '"code":"invalid_object_format"' "$TMP/out44b.json" \
  || gagal "flag beda sumber tidak berkode invalid_object_format"
[ ! -e "$TMP/hasil-beda-format" ] || gagal "flag beda sumber menulis output"
# nilai ngarang, berulang, bareng verify ditolak
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-format-buruk" \
  --object-format md5 --json > "$TMP/out44e.json" 2>/dev/null \
  && gagal "--object-format md5 harusnya gagal"
grep -q '"code":"invalid_object_format"' "$TMP/out44e.json" \
  || gagal "--object-format md5 tidak berkode invalid_object_format"
[ ! -e "$TMP/hasil-format-buruk" ] || gagal "--object-format md5 menulis output"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-format-buruk" \
  --object-format sha1 --object-format=sha1 --json \
  > "$TMP/out44f.json" 2>/dev/null \
  && gagal "--object-format berulang harusnya gagal"
grep -q '"code":"invalid_object_format"' "$TMP/out44f.json" \
  || gagal "--object-format berulang tidak berkode invalid_object_format"
"$BIN" --verify "$TMP/hasil-256" "$TMP/repo-256a" "$TMP/repo-256b" \
  --object-format sha256 --json > "$TMP/out44g.json" 2>/dev/null \
  && gagal "--object-format bareng --verify harusnya gagal"
grep -q '"code":"invalid_object_format"' "$TMP/out44g.json" \
  || gagal "--object-format bareng verify tidak berkode invalid_object_format"


# 45. --bare: repo bare hasil gabungan, pendamping, verify
# gabung bare dasar: output adalah repo bare itu sendiri
"$BIN" --output "$TMP/hasil-bare.git" "$TMP/repo-a" "$TMP/repo-b" --bare --json \
  > "$TMP/out45.json" || gagal "gabung --bare gagal"
grep -q '"bare":true' "$TMP/out45.json" || gagal "gabung bare json bare bukan true"
[ "$(git -C "$TMP/hasil-bare.git" config core.bare)" = "true" ] \
  || gagal "hasil bare core.bare bukan true"
[ "$(git -C "$TMP/hasil-bare.git" symbolic-ref HEAD)" = "refs/heads/main" ] \
  || gagal "HEAD bare bukan refs/heads/main"
[ -f "$TMP/hasil-bare.git/HEAD" ] && [ -d "$TMP/hasil-bare.git/objects" ] \
  && [ -d "$TMP/hasil-bare.git/refs" ] || gagal "akar bare tidak seperti repo bare"
[ ! -e "$TMP/hasil-bare.git/.git" ] || gagal "bare masih punya folder .git"
[ ! -e "$TMP/hasil-bare.git/repo-a" ] && [ ! -e "$TMP/hasil-bare.git/repo-b" ] \
  || gagal "bare masih punya folder kerja/checkout"
# clone dari bare isi utuh, riwayat kedua sumber terbawa
git clone -q "$TMP/hasil-bare.git" "$TMP/clone-bare" \
  || gagal "clone dari bare gagal"
[ "$(cat "$TMP/clone-bare/repo-a/isi.txt")" = "isi A" ] || gagal "clone bare isi A salah"
[ "$(cat "$TMP/clone-bare/repo-b/isi.txt")" = "isi B" ] || gagal "clone bare isi B salah"
git -C "$TMP/clone-bare" log --oneline --all | grep -q "commit repo-a" \
  || gagal "clone bare riwayat A tidak terbawa"
git -C "$TMP/clone-bare" log --oneline --all | grep -q "commit repo-b" \
  || gagal "clone bare riwayat B tidak terbawa"
PARENT45="$(git -C "$TMP/hasil-bare.git" cat-file -p HEAD | grep -c '^parent ')"
[ "$PARENT45" -eq 2 ] || gagal "commit gabungan bare parent-nya $PARENT45, harusnya 2"
# ringkasan teks menyebut repo bare dan clone, bukan folder kerja
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-bare-teks.git" --bare \
  > "$TMP/out45teks.txt" || gagal "gabung --bare teks gagal"
grep -q "repo gabungan bare" "$TMP/out45teks.txt" \
  || gagal "ringkasan bare tidak menyebut repo bare"
grep -q "git clone" "$TMP/out45teks.txt" || gagal "petunjuk bare tidak menyuruh clone"
grep -q "git status" "$TMP/out45teks.txt" \
  && gagal "petunjuk bare menyuruh git status di folder kerja"
# semua pendamping jalan di bare: branch hasil, description
# di akar, origin/remote/config, tag menunjuk commit gabungan
"$BIN" --output "$TMP/hasil-bare-lengkap.git" "$TMP/repo-a" "$TMP/repo-b" --bare \
  --output-branch rilis --description "Deskripsi repo bare gabungan" \
  --origin https://contoh.id/gabungan.git \
  --remote upstream=https://contoh.id/upstream.git \
  --config user.name="Nama Bare" --tag gabungan-45 --json \
  > "$TMP/out45b.json" || gagal "gabung bare lengkap gagal"
grep -q '"bare":true' "$TMP/out45b.json" || gagal "bare lengkap json bare bukan true"
[ "$(git -C "$TMP/hasil-bare-lengkap.git" symbolic-ref HEAD)" = "refs/heads/rilis" ] \
  || gagal "HEAD bare lengkap bukan refs/heads/rilis"
[ "$(cat "$TMP/hasil-bare-lengkap.git/description")" = "Deskripsi repo bare gabungan" ] \
  || gagal "description bare tidak di akar repo"
[ ! -e "$TMP/hasil-bare-lengkap.git/.git/description" ] \
  || gagal "description bare tertulis di .git/description"
[ "$(git -C "$TMP/hasil-bare-lengkap.git" config remote.origin.url)" = "https://contoh.id/gabungan.git" ] \
  || gagal "origin bare tidak tercatat"
[ "$(git -C "$TMP/hasil-bare-lengkap.git" config remote.upstream.url)" = "https://contoh.id/upstream.git" ] \
  || gagal "remote upstream bare tidak tercatat"
[ "$(git -C "$TMP/hasil-bare-lengkap.git" config user.name)" = "Nama Bare" ] \
  || gagal "config bare tidak terpasang"
[ "$(git -C "$TMP/hasil-bare-lengkap.git" rev-parse 'gabungan-45^{commit}')" = "$(git -C "$TMP/hasil-bare-lengkap.git" rev-parse HEAD)" ] \
  || gagal "tag bare tidak menunjuk commit gabungan"
git clone -q "$TMP/hasil-bare-lengkap.git" "$TMP/clone-bare-lengkap" \
  || gagal "clone bare lengkap gagal"
[ "$(git -C "$TMP/clone-bare-lengkap" branch --show-current)" = "rilis" ] \
  || gagal "clone bare lengkap branch-nya bukan rilis"
# --config kunci perusak repo tetap ditolak di bare
for kunci45 in "core.bare=false" "core.worktree=/tmp/kerja"; do
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-bare-config-buruk.git" --bare \
    --config "$kunci45" --json > "$TMP/out45c.json" 2>/dev/null \
    && gagal "--config $kunci45 di bare harusnya gagal"
  grep -q '"code":"invalid_config"' "$TMP/out45c.json" \
    || gagal "--config $kunci45 tidak berkode invalid_config"
  [ ! -e "$TMP/hasil-bare-config-buruk.git" ] \
    || gagal "--config $kunci45 menulis output bare"
done
# verify atas hasil bare tanpa flag --bare tetap jalan
"$BIN" --verify "$TMP/hasil-bare.git" "$TMP/repo-a" "$TMP/repo-b" --json \
  > "$TMP/out45v.json" || gagal "verify hasil bare tanpa flag harusnya lolos"
grep -q '"ok":true' "$TMP/out45v.json" || gagal "verify bare ok bukan true"
"$BIN" --verify "$TMP/hasil-bare-lengkap.git" "$TMP/repo-a" "$TMP/repo-b" \
  > /dev/null || gagal "verify bare lengkap teks harusnya lolos"
# --bare bareng --verify ditolak invalid_bare sebelum menulis
"$BIN" --verify "$TMP/hasil-bare-belum-ada.git" "$TMP/repo-a" "$TMP/repo-b" \
  --bare --json > "$TMP/out45d.json" 2>/dev/null \
  && gagal "--bare bareng --verify harusnya gagal"
grep -q '"code":"invalid_bare"' "$TMP/out45d.json" \
  || gagal "--bare bareng verify tidak berkode invalid_bare"
[ ! -e "$TMP/hasil-bare-belum-ada.git" ] || gagal "--bare bareng verify menulis output"
"$BIN" --verify "$TMP/hasil-bare.git" "$TMP/repo-a" "$TMP/repo-b" \
  --bare --json > "$TMP/out45d2.json" 2>/dev/null \
  && gagal "--bare bareng --verify hasil bare harusnya gagal"
grep -q '"code":"invalid_bare"' "$TMP/out45d2.json" \
  || gagal "--bare bareng verify hasil bare tidak berkode invalid_bare"
# --bare berulang dan --bare=<nilai> ditolak invalid_bare
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-bare-dobel.git" \
  --bare --bare --json > "$TMP/out45e.json" 2>/dev/null \
  && gagal "--bare berulang harusnya gagal"
grep -q '"code":"invalid_bare"' "$TMP/out45e.json" \
  || gagal "--bare berulang tidak berkode invalid_bare"
[ ! -e "$TMP/hasil-bare-dobel.git" ] || gagal "--bare berulang menulis output"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-bare-dobel.git" \
  --bare=ya --json > "$TMP/out45f.json" 2>/dev/null \
  && gagal "--bare=ya harusnya gagal"
grep -q '"code":"invalid_bare"' "$TMP/out45f.json" \
  || gagal "--bare=ya tidak berkode invalid_bare"
[ ! -e "$TMP/hasil-bare-dobel.git" ] || gagal "--bare=ya menulis output"
# dry-run json bare true/false, teks bare: ya/tidak, gabung json false
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-bare-dry.git" \
  --bare --dry-run --json > "$TMP/out45g.json" || gagal "dry-run bare gagal"
grep -q '"bare":true' "$TMP/out45g.json" || gagal "dry-run bare json bare bukan true"
[ ! -e "$TMP/hasil-bare-dry.git" ] || gagal "dry-run bare menulis output"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-bare-dry.git" \
  --dry-run --json > "$TMP/out45h.json" || gagal "dry-run tanpa bare gagal"
grep -q '"bare":false' "$TMP/out45h.json" || gagal "dry-run tanpa bare json bare bukan false"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-bare-dry.git" \
  --bare --dry-run > "$TMP/out45i.txt" || gagal "dry-run bare teks gagal"
grep -q "bare: ya" "$TMP/out45i.txt" || gagal "dry-run bare teks tidak ada bare: ya"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-bare-dry.git" \
  --dry-run > "$TMP/out45j.txt" || gagal "dry-run tanpa bare teks gagal"
grep -q "bare: tidak" "$TMP/out45j.txt" \
  || gagal "dry-run tanpa bare teks tidak ada bare: tidak"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-tanpa-bare" --json \
  > "$TMP/out45k.json" || gagal "gabung tanpa bare json gagal"
grep -q '"bare":false' "$TMP/out45k.json" || gagal "gabung tanpa bare json bare bukan false"
# guard lama: output berisi ditolak, gagal tengah dibersihkan,
# output di dalam/sama sumber ditolak, sumber tidak berubah
mkdir -p "$TMP/penuh-bare" && echo "jangan hilang" > "$TMP/penuh-bare/lama.txt"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/penuh-bare" --bare > /dev/null 2>&1 \
  && gagal "output bare berisi harusnya ditolak"
[ "$(cat "$TMP/penuh-bare/lama.txt")" = "jangan hilang" ] \
  || gagal "isi lama output bare berubah"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-bare-gagal.git" --bare \
  --branch-b tidak-ada > /dev/null 2>&1 \
  && gagal "bare branch tidak ada harusnya gagal"
[ ! -e "$TMP/hasil-bare-gagal.git" ] \
  || gagal "output bare gagal di tengah tidak dibersihkan"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/repo-a/hasil-bare.git" --bare --json \
  > "$TMP/out45l.json" 2>/dev/null \
  && gagal "output bare di dalam sumber harusnya ditolak"
grep -q '"code":"output_inside_source"' "$TMP/out45l.json" \
  || gagal "output di dalam sumber tidak berkode output_inside_source"
[ ! -e "$TMP/repo-a/hasil-bare.git" ] || gagal "output di dalam sumber tertulis"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/repo-a" --bare > /dev/null 2>&1 \
  && gagal "output bare sama sumber harusnya ditolak"
[ "$(cd "$TMP/repo-a" && git status --porcelain | wc -l)" -eq 0 ] \
  || gagal "repo A berubah sesudah tes bare"
[ "$(cd "$TMP/repo-b" && git status --porcelain | wc -l)" -eq 0 ] \
  || gagal "repo B berubah sesudah tes bare"
grep -q -- "--bare" "$TMP/help.txt" || gagal "help tidak menyebut --bare"

# 46. --template: isi folder template disalin ke .git hasil
# (hooks/info/description), flag eksplisit menang, entri
# terlarang/symlink/kosong/tidak ada/berulang/bareng verify
# ditolak invalid_template sebelum menulis, bare jalan,
# json template string/null, dry-run tidak menulis.
mkdir -p "$TMP/template-tim/hooks" "$TMP/template-tim/info"
printf '#!/bin/sh\nexit 0\n' > "$TMP/template-tim/hooks/pre-commit"
chmod +x "$TMP/template-tim/hooks/pre-commit"
echo "info tim" > "$TMP/template-tim/info/attributes"
echo "deskripsi dari template" > "$TMP/template-tim/description"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-template" \
  --template "$TMP/template-tim" --json > "$TMP/out46.json" \
  || gagal "gabung --template gagal"
grep -q "\"template\":\"$TMP/template-tim\"" "$TMP/out46.json" \
  || gagal "json template bukan path apa adanya"
[ -x "$TMP/hasil-template/.git/hooks/pre-commit" ] \
  || gagal "hook template tidak tersalin atau tidak bisa dieksekusi"
[ "$(cat "$TMP/hasil-template/.git/info/attributes")" = "info tim" ] \
  || gagal "info template tidak tersalin"
[ "$(cat "$TMP/hasil-template/.git/description")" = "deskripsi dari template" ] \
  || gagal "description template tidak tersalin"
# --description eksplisit menang atas description template
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-template-desc" \
  --template="$TMP/template-tim" --description "Deskripsi eksplisit" \
  > /dev/null || gagal "gabung template+description gagal"
[ "$(cat "$TMP/hasil-template-desc/.git/description")" = "Deskripsi eksplisit" ] \
  || gagal "--description eksplisit kalah dari template"
# bare: template ke akar repo bare
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-template.git" \
  --bare --template "$TMP/template-tim" --json > "$TMP/out46b.json" \
  || gagal "gabung bare+template gagal"
[ -x "$TMP/hasil-template.git/hooks/pre-commit" ] \
  || gagal "hook template bare tidak di akar repo"
"$BIN" --verify "$TMP/hasil-template.git" "$TMP/repo-a" "$TMP/repo-b" \
  > /dev/null || gagal "verify hasil bare+template harusnya lolos"
# dry-run json+teks, tidak menulis
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-template-dry" \
  --template "$TMP/template-tim" --dry-run --json > "$TMP/out46c.json" \
  || gagal "dry-run template gagal"
grep -q "\"template\":\"$TMP/template-tim\"" "$TMP/out46c.json" \
  || gagal "dry-run json template bukan path apa adanya"
[ ! -e "$TMP/hasil-template-dry" ] || gagal "dry-run template menulis output"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-template-dry" \
  --template "$TMP/template-tim" --dry-run > "$TMP/out46d.txt" \
  || gagal "dry-run template teks gagal"
grep -q "template: $TMP/template-tim" "$TMP/out46d.txt" \
  || gagal "dry-run teks tidak ada baris template"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-tanpa-template" --json \
  > "$TMP/out46e.json" || gagal "gabung tanpa template json gagal"
grep -q '"template":null' "$TMP/out46e.json" \
  || gagal "gabung tanpa template json template bukan null"
# entri terlarang tingkat atas ditolak tanpa menulis
for terlarang46 in config HEAD objects refs index; do
  mkdir -p "$TMP/template-buruk-$terlarang46"
  echo "jahat" > "$TMP/template-buruk-$terlarang46/$terlarang46"
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-template-buruk" \
    --template "$TMP/template-buruk-$terlarang46" --json \
    > "$TMP/out46f.json" 2>/dev/null \
    && gagal "template berisi $terlarang46 harusnya gagal"
  grep -q '"code":"invalid_template"' "$TMP/out46f.json" \
    || gagal "template $terlarang46 tidak berkode invalid_template"
  [ ! -e "$TMP/hasil-template-buruk" ] \
    || gagal "template $terlarang46 menulis output"
done
# symlink, kosong, tidak ada, bukan folder ditolak
mkdir -p "$TMP/template-symlink"
ln -s /etc/hostname "$TMP/template-symlink/tautan"
mkdir -p "$TMP/template-kosong"
for buruk46 in "$TMP/template-symlink" "$TMP/template-kosong" \
    "$TMP/template-tidak-ada" "$TMP/template-tim/description"; do
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-template-buruk" \
    --template "$buruk46" --json > "$TMP/out46g.json" 2>/dev/null \
    && gagal "template $buruk46 harusnya gagal"
  grep -q '"code":"invalid_template"' "$TMP/out46g.json" \
    || gagal "template $buruk46 tidak berkode invalid_template"
  [ ! -e "$TMP/hasil-template-buruk" ] \
    || gagal "template $buruk46 menulis output"
done
# berulang dan bareng --verify ditolak
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-template-buruk" \
  --template "$TMP/template-tim" --template "$TMP/template-tim" \
  --json > "$TMP/out46h.json" 2>/dev/null \
  && gagal "--template berulang harusnya gagal"
grep -q '"code":"invalid_template"' "$TMP/out46h.json" \
  || gagal "--template berulang tidak berkode invalid_template"
[ ! -e "$TMP/hasil-template-buruk" ] || gagal "--template berulang menulis output"
"$BIN" --verify "$TMP/hasil-template" "$TMP/repo-a" "$TMP/repo-b" \
  --template "$TMP/template-tim" --json > "$TMP/out46i.json" 2>/dev/null \
  && gagal "--template bareng --verify harusnya gagal"
grep -q '"code":"invalid_template"' "$TMP/out46i.json" \
  || gagal "--template bareng verify tidak berkode invalid_template"
grep -q -- "--template" "$TMP/help.txt" || gagal "help tidak menyebut --template"

# 47. --separate-git-dir: folder kerja output berisi berkas
# .git penunjuk, repo sebenarnya di git-dir terpisah,
# pendamping jalan di git-dir sebenarnya, verify tanpa flag
# lolos, bentuk tidak sah ditolak invalid_separate_git_dir
# sebelum menulis, gagal tengah membersihkan dua-duanya.
"$BIN" --output "$TMP/hasil-separate" "$TMP/repo-a" "$TMP/repo-b" \
  --separate-git-dir "$TMP/hasil-separate.git" --json \
  > "$TMP/out47.json" || gagal "gabung --separate-git-dir gagal"
grep -q "\"separate_git_dir\":\"$TMP/hasil-separate.git\"" "$TMP/out47.json" \
  || gagal "json separate_git_dir bukan path apa adanya"
[ -f "$TMP/hasil-separate/.git" ] \
  || gagal ".git hasil separate bukan berkas penunjuk"
[ "$(cat "$TMP/hasil-separate/.git")" = "gitdir: $TMP/hasil-separate.git" ] \
  || gagal "isi berkas .git penunjuk salah: $(cat "$TMP/hasil-separate/.git")"
[ -f "$TMP/hasil-separate.git/HEAD" ] && [ -d "$TMP/hasil-separate.git/objects" ] \
  && [ -d "$TMP/hasil-separate.git/refs" ] && [ -f "$TMP/hasil-separate.git/config" ] \
  && [ -f "$TMP/hasil-separate.git/description" ] \
  || gagal "git-dir terpisah tidak berisi repo sebenarnya"
[ "$(cat "$TMP/hasil-separate/repo-a/isi.txt")" = "isi A" ] \
  || gagal "checkout separate isi A salah"
[ "$(cat "$TMP/hasil-separate/repo-b/isi.txt")" = "isi B" ] \
  || gagal "checkout separate isi B salah"
git -C "$TMP/hasil-separate" status --porcelain > /dev/null \
  || gagal "git -C output separate status gagal"
git -C "$TMP/hasil-separate" log --oneline | grep -q "commit repo-a" \
  || gagal "git -C output separate log tidak ada riwayat A"
git -C "$TMP/hasil-separate" log --oneline | grep -q "commit repo-b" \
  || gagal "git -C output separate log tidak ada riwayat B"
# verify hasil separate tanpa flag lolos
"$BIN" --verify "$TMP/hasil-separate" "$TMP/repo-a" "$TMP/repo-b" --json \
  > "$TMP/out47v.json" || gagal "verify hasil separate tanpa flag harusnya lolos"
grep -q '"ok":true' "$TMP/out47v.json" || gagal "verify separate ok bukan true"
"$BIN" --verify "$TMP/hasil-separate" "$TMP/repo-a" "$TMP/repo-b" \
  > /dev/null || gagal "verify separate teks harusnya lolos"
# ringkasan teks menyebut git-dir terpisah
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-separate-teks" \
  --separate-git-dir="$TMP/hasil-separate-teks.git" \
  > "$TMP/out47teks.txt" || gagal "gabung separate bentuk = gagal"
grep -q "git-dir terpisah di $TMP/hasil-separate-teks.git" "$TMP/out47teks.txt" \
  || gagal "ringkasan separate tidak menyebut git-dir terpisah"
# path relatif dari direktori kerja pemanggil, json apa adanya
cd "$TMP" && "$BIN" --output hasil-separate-rel repo-a repo-b \
  --separate-git-dir gitdir-rel.git --json > "$TMP/out47rel.json" \
  || gagal "gabung separate path relatif gagal"
grep -q '"separate_git_dir":"gitdir-rel.git"' "$TMP/out47rel.json" \
  || gagal "json separate relatif bukan path apa adanya"
[ "$(cat "$TMP/hasil-separate-rel/.git")" = "gitdir: $TMP/gitdir-rel.git" ] \
  || gagal "penunjuk separate relatif bukan path absolut ternormalisasi"
# folder git-dir kosong yang sudah ada diterima, path
# spasi/unicode diterima
mkdir -p "$TMP/git dir é.git"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil sep é" \
  --separate-git-dir="$TMP/git dir é.git" > /dev/null \
  || gagal "gabung separate folder kosong ada + spasi/unicode gagal"
[ "$(cat "$TMP/hasil sep é/.git")" = "gitdir: $TMP/git dir é.git" ] \
  || gagal "penunjuk separate spasi/unicode salah"
git -C "$TMP/hasil sep é" log --oneline | grep -q "commit repo-a" \
  || gagal "log separate spasi/unicode gagal"
# pendamping jalan di git-dir sebenarnya: template,
# description eksplisit menang template, config, origin,
# remote, tag
"$BIN" --output "$TMP/hasil-separate-lengkap" "$TMP/repo-a" "$TMP/repo-b" \
  --separate-git-dir "$TMP/hasil-separate-lengkap.git" \
  --template "$TMP/template-tim" \
  --description "Deskripsi separate eksplisit" \
  --origin https://contoh.id/gabungan.git \
  --remote upstream=https://contoh.id/upstream.git \
  --config user.name="Nama Separate" --tag gabungan-47 --json \
  > "$TMP/out47b.json" || gagal "gabung separate lengkap gagal"
[ -x "$TMP/hasil-separate-lengkap.git/hooks/pre-commit" ] \
  || gagal "hook template separate tidak di git-dir sebenarnya"
[ "$(cat "$TMP/hasil-separate-lengkap.git/description")" = "Deskripsi separate eksplisit" ] \
  || gagal "description separate tidak di git-dir sebenarnya atau kalah template"
[ "$(git -C "$TMP/hasil-separate-lengkap" config remote.origin.url)" = "https://contoh.id/gabungan.git" ] \
  || gagal "origin separate tidak tercatat"
[ "$(git -C "$TMP/hasil-separate-lengkap" config remote.upstream.url)" = "https://contoh.id/upstream.git" ] \
  || gagal "remote upstream separate tidak tercatat"
[ "$(git -C "$TMP/hasil-separate-lengkap" config user.name)" = "Nama Separate" ] \
  || gagal "config separate tidak terpasang"
[ "$(git -C "$TMP/hasil-separate-lengkap" rev-parse 'gabungan-47^{commit}')" = "$(git -C "$TMP/hasil-separate-lengkap" rev-parse HEAD)" ] \
  || gagal "tag separate tidak menunjuk commit gabungan"
"$BIN" --verify "$TMP/hasil-separate-lengkap" "$TMP/repo-a" "$TMP/repo-b" \
  > /dev/null || gagal "verify separate lengkap harusnya lolos"
# dry-run json+teks tidak menulis dua-duanya, tanpa flag null
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-separate-dry" \
  --separate-git-dir "$TMP/hasil-separate-dry.git" --dry-run --json \
  > "$TMP/out47c.json" || gagal "dry-run separate gagal"
grep -q "\"separate_git_dir\":\"$TMP/hasil-separate-dry.git\"" "$TMP/out47c.json" \
  || gagal "dry-run json separate_git_dir bukan path apa adanya"
[ ! -e "$TMP/hasil-separate-dry" ] && [ ! -e "$TMP/hasil-separate-dry.git" ] \
  || gagal "dry-run separate menulis output/git-dir"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-separate-dry" \
  --separate-git-dir "$TMP/hasil-separate-dry.git" --dry-run \
  > "$TMP/out47d.txt" || gagal "dry-run separate teks gagal"
grep -q "separate git dir: $TMP/hasil-separate-dry.git" "$TMP/out47d.txt" \
  || gagal "dry-run teks tidak menyebut git-dir terpisah"
grep -q "git-dir terpisah" "$TMP/out47d.txt" \
  || gagal "dry-run teks tidak ada kata git-dir terpisah"
[ ! -e "$TMP/hasil-separate-dry" ] && [ ! -e "$TMP/hasil-separate-dry.git" ] \
  || gagal "dry-run separate teks menulis output/git-dir"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-tanpa-separate" --json \
  > "$TMP/out47e.json" || gagal "gabung tanpa separate json gagal"
grep -q '"separate_git_dir":null' "$TMP/out47e.json" \
  || gagal "gabung tanpa separate json separate_git_dir bukan null"
[ -d "$TMP/hasil-tanpa-separate/.git" ] \
  || gagal "tanpa separate .git harusnya folder seperti lama"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-separate-dry" \
  --dry-run --json > "$TMP/out47f.json" || gagal "dry-run tanpa separate gagal"
grep -q '"separate_git_dir":null' "$TMP/out47f.json" \
  || gagal "dry-run tanpa separate json separate_git_dir bukan null"
# ditolak sebelum menulis: bareng bare/verify, berulang, kosong
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-separate-buruk" \
  --bare --separate-git-dir "$TMP/separate-buruk.git" --json \
  > "$TMP/out47g.json" 2>/dev/null \
  && gagal "--separate-git-dir bareng --bare harusnya gagal"
grep -q '"code":"invalid_separate_git_dir"' "$TMP/out47g.json" \
  || gagal "separate bareng bare tidak berkode invalid_separate_git_dir"
[ ! -e "$TMP/hasil-separate-buruk" ] && [ ! -e "$TMP/separate-buruk.git" ] \
  || gagal "separate bareng bare menulis output/git-dir"
"$BIN" --verify "$TMP/hasil-separate" "$TMP/repo-a" "$TMP/repo-b" \
  --separate-git-dir "$TMP/separate-buruk.git" --json \
  > "$TMP/out47h.json" 2>/dev/null \
  && gagal "--separate-git-dir bareng --verify harusnya gagal"
grep -q '"code":"invalid_separate_git_dir"' "$TMP/out47h.json" \
  || gagal "separate bareng verify tidak berkode invalid_separate_git_dir"
[ ! -e "$TMP/separate-buruk.git" ] || gagal "separate bareng verify menulis git-dir"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-separate-buruk" \
  --separate-git-dir "$TMP/separate-buruk.git" \
  --separate-git-dir "$TMP/separate-buruk2.git" --json \
  > "$TMP/out47i.json" 2>/dev/null \
  && gagal "--separate-git-dir berulang harusnya gagal"
grep -q '"code":"invalid_separate_git_dir"' "$TMP/out47i.json" \
  || gagal "separate berulang tidak berkode invalid_separate_git_dir"
[ ! -e "$TMP/hasil-separate-buruk" ] && [ ! -e "$TMP/separate-buruk.git" ] \
  && [ ! -e "$TMP/separate-buruk2.git" ] \
  || gagal "separate berulang menulis output/git-dir"
for kosong47 in "" "   "; do
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-separate-buruk" \
    --separate-git-dir="$kosong47" --json > "$TMP/out47j.json" 2>/dev/null \
    && gagal "--separate-git-dir kosong harusnya gagal"
  grep -q '"code":"invalid_separate_git_dir"' "$TMP/out47j.json" \
    || gagal "separate kosong tidak berkode invalid_separate_git_dir"
  [ ! -e "$TMP/hasil-separate-buruk" ] || gagal "separate kosong menulis output"
done
# ditolak: sama output, di dalam output, output di dalam git-dir,
# sama sumber, di dalam sumber
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/sama-separate" \
  --separate-git-dir "$TMP/sama-separate" --json \
  > "$TMP/out47k.json" 2>/dev/null \
  && gagal "separate sama output harusnya gagal"
grep -q '"code":"invalid_separate_git_dir"' "$TMP/out47k.json" \
  || gagal "separate sama output tidak berkode invalid_separate_git_dir"
[ ! -e "$TMP/sama-separate" ] || gagal "separate sama output menulis"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-separate-buruk" \
  --separate-git-dir "$TMP/hasil-separate-buruk/gitdir" --json \
  > "$TMP/out47l.json" 2>/dev/null \
  && gagal "separate di dalam output harusnya gagal"
grep -q '"code":"invalid_separate_git_dir"' "$TMP/out47l.json" \
  || gagal "separate di dalam output tidak berkode invalid_separate_git_dir"
[ ! -e "$TMP/hasil-separate-buruk" ] \
  || gagal "separate di dalam output menulis output"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/separate-induk/hasil" \
  --separate-git-dir "$TMP/separate-induk" --json \
  > "$TMP/out47m.json" 2>/dev/null \
  && gagal "output di dalam git-dir harusnya gagal"
grep -q '"code":"invalid_separate_git_dir"' "$TMP/out47m.json" \
  || gagal "output di dalam git-dir tidak berkode invalid_separate_git_dir"
[ ! -e "$TMP/separate-induk" ] || gagal "output di dalam git-dir menulis"
for sumber47 in "$TMP/repo-a" "$TMP/repo-a/gitdir-separate"; do
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-separate-buruk" \
    --separate-git-dir "$sumber47" --json > "$TMP/out47n.json" 2>/dev/null \
    && gagal "separate $sumber47 harusnya gagal"
  grep -q '"code":"invalid_separate_git_dir"' "$TMP/out47n.json" \
    || gagal "separate $sumber47 tidak berkode invalid_separate_git_dir"
  [ ! -e "$TMP/hasil-separate-buruk" ] \
    || gagal "separate $sumber47 menulis output"
done
[ ! -e "$TMP/repo-a/gitdir-separate" ] \
  || gagal "separate di dalam sumber menulis ke sumber"
# ditolak: sudah ada tidak kosong (isi utuh), berkas, induk tidak ada
mkdir -p "$TMP/separate-penuh.git" && echo "jangan hilang" > "$TMP/separate-penuh.git/lama.txt"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-separate-buruk" \
  --separate-git-dir "$TMP/separate-penuh.git" --json \
  > "$TMP/out47o.json" 2>/dev/null \
  && gagal "separate sudah berisi harusnya gagal"
grep -q '"code":"invalid_separate_git_dir"' "$TMP/out47o.json" \
  || gagal "separate sudah berisi tidak berkode invalid_separate_git_dir"
[ "$(cat "$TMP/separate-penuh.git/lama.txt")" = "jangan hilang" ] \
  || gagal "isi lama git-dir berubah"
[ ! -e "$TMP/hasil-separate-buruk" ] || gagal "separate sudah berisi menulis output"
echo "berkas" > "$TMP/separate-berkas"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-separate-buruk" \
  --separate-git-dir "$TMP/separate-berkas" --json \
  > "$TMP/out47p.json" 2>/dev/null \
  && gagal "separate berkas harusnya gagal"
grep -q '"code":"invalid_separate_git_dir"' "$TMP/out47p.json" \
  || gagal "separate berkas tidak berkode invalid_separate_git_dir"
[ "$(cat "$TMP/separate-berkas")" = "berkas" ] \
  || gagal "berkas git-dir berubah"
[ ! -e "$TMP/hasil-separate-buruk" ] || gagal "separate berkas menulis output"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-separate-buruk" \
  --separate-git-dir "$TMP/induk-tidak-ada/gitdir.git" --json \
  > "$TMP/out47q.json" 2>/dev/null \
  && gagal "separate induk tidak ada harusnya gagal"
grep -q '"code":"invalid_separate_git_dir"' "$TMP/out47q.json" \
  || gagal "separate induk tidak ada tidak berkode invalid_separate_git_dir"
[ ! -e "$TMP/hasil-separate-buruk" ] && [ ! -e "$TMP/induk-tidak-ada" ] \
  || gagal "separate induk tidak ada menulis output/induk"
# symlink yang resolusi nyatanya masuk output/sumber ditolak,
# termasuk symlink menggantung ke output yang belum ada
ln -s "$TMP/hasil-separate-buruk" "$TMP/tautan-ke-output"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-separate-buruk" \
  --separate-git-dir "$TMP/tautan-ke-output" --json \
  > "$TMP/out47r.json" 2>/dev/null \
  && gagal "separate symlink ke output harusnya gagal"
grep -q '"code":"invalid_separate_git_dir"' "$TMP/out47r.json" \
  || gagal "separate symlink ke output tidak berkode invalid_separate_git_dir"
[ ! -e "$TMP/hasil-separate-buruk" ] \
  || gagal "separate symlink ke output menulis output"
ln -s "$TMP/repo-a/gitdir-tautan" "$TMP/tautan-ke-sumber"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-separate-buruk" \
  --separate-git-dir "$TMP/tautan-ke-sumber" --json \
  > "$TMP/out47s.json" 2>/dev/null \
  && gagal "separate symlink ke dalam sumber harusnya gagal"
grep -q '"code":"invalid_separate_git_dir"' "$TMP/out47s.json" \
  || gagal "separate symlink ke sumber tidak berkode invalid_separate_git_dir"
[ ! -e "$TMP/hasil-separate-buruk" ] && [ ! -e "$TMP/repo-a/gitdir-tautan" ] \
  || gagal "separate symlink ke sumber menulis"
# gagal di tengah: output dan git-dir buatan run ini bersih
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-separate-gagal" \
  --separate-git-dir "$TMP/hasil-separate-gagal.git" \
  --branch-b tidak-ada > /dev/null 2>&1 \
  && gagal "separate branch tidak ada harusnya gagal"
[ ! -e "$TMP/hasil-separate-gagal" ] \
  || gagal "output separate gagal tengah tidak dibersihkan"
[ ! -e "$TMP/hasil-separate-gagal.git" ] \
  || gagal "git-dir separate gagal tengah tidak dibersihkan"
# gagal tengah dengan git-dir kosong sudah ada: foldernya
# tetap, isinya bersih; output buatan run ini hilang
mkdir -p "$TMP/separate-gagal-ada.git"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-separate-gagal2" \
  --separate-git-dir "$TMP/separate-gagal-ada.git" \
  --branch-b tidak-ada > /dev/null 2>&1 \
  && gagal "separate git-dir ada branch tidak ada harusnya gagal"
[ ! -e "$TMP/hasil-separate-gagal2" ] \
  || gagal "output separate gagal tengah 2 tidak dibersihkan"
[ -d "$TMP/separate-gagal-ada.git" ] \
  || gagal "folder git-dir kosong yang sudah ada ikut terhapus"
[ -z "$(ls -A "$TMP/separate-gagal-ada.git")" ] \
  || gagal "isi git-dir gagal tengah tidak dibersihkan"
[ "$(cd "$TMP/repo-a" && git status --porcelain | wc -l)" -eq 0 ] \
  || gagal "repo A berubah sesudah tes separate"
[ "$(cd "$TMP/repo-b" && git status --porcelain | wc -l)" -eq 0 ] \
  || gagal "repo B berubah sesudah tes separate"
grep -q -- "--separate-git-dir" "$TMP/help.txt" \
  || gagal "help tidak menyebut --separate-git-dir"

# 48. --no-checkout: repo hasil berisi .git dan HEAD branch
# hasil, folder kerja kosong selain .git, index sesuai HEAD
# dan git status bersih, verify tanpa flag lolos, checkout
# manual isi persis gabungan, separate/template/description/
# config/remote/tag tetap jalan, bentuk tidak sah ditolak
# invalid_no_checkout sebelum menulis, gagal tengah bersih.
"$BIN" --output "$TMP/hasil-nocheckout" "$TMP/repo-a" "$TMP/repo-b" \
  --no-checkout --json > "$TMP/out48.json" \
  || gagal "gabung --no-checkout gagal"
grep -q '"no_checkout":true' "$TMP/out48.json" \
  || gagal "gabung no-checkout json no_checkout bukan true"
[ "$(ls -A "$TMP/hasil-nocheckout")" = ".git" ] \
  || gagal "folder kerja no-checkout tidak kosong selain .git: $(ls -A "$TMP/hasil-nocheckout")"
[ -d "$TMP/hasil-nocheckout/.git" ] \
  || gagal ".git hasil no-checkout bukan folder"
[ "$(git -C "$TMP/hasil-nocheckout" symbolic-ref HEAD)" = "refs/heads/main" ] \
  || gagal "HEAD no-checkout bukan refs/heads/main"
[ -z "$(git -C "$TMP/hasil-nocheckout" status --porcelain)" ] \
  || gagal "git status no-checkout tidak bersih: $(git -C "$TMP/hasil-nocheckout" status --porcelain)"
[ "$(git -C "$TMP/hasil-nocheckout" ls-files | sort)" = "$(git -C "$TMP/hasil-nocheckout" ls-tree -r --name-only HEAD | sort)" ] \
  || gagal "index no-checkout tidak sesuai HEAD"
git -C "$TMP/hasil-nocheckout" log --oneline | grep -q "commit repo-a" \
  || gagal "log no-checkout tidak ada riwayat A"
git -C "$TMP/hasil-nocheckout" log --oneline | grep -q "commit repo-b" \
  || gagal "log no-checkout tidak ada riwayat B"
# verify hasil no-checkout tanpa flag lolos (baca objek/trailer)
"$BIN" --verify "$TMP/hasil-nocheckout" "$TMP/repo-a" "$TMP/repo-b" --json \
  > "$TMP/out48v.json" || gagal "verify hasil no-checkout tanpa flag harusnya lolos"
grep -q '"ok":true' "$TMP/out48v.json" || gagal "verify no-checkout ok bukan true"
"$BIN" --verify "$TMP/hasil-nocheckout" "$TMP/repo-a" "$TMP/repo-b" \
  > /dev/null || gagal "verify no-checkout teks harusnya lolos"
# checkout manual mengisi persis gabungan, lalu bit
# assume-unchanged dibersihkan dan perubahan terbaca lagi
git -C "$TMP/hasil-nocheckout" checkout -q . \
  || gagal "checkout manual hasil no-checkout gagal"
[ "$(cat "$TMP/hasil-nocheckout/repo-a/isi.txt")" = "isi A" ] \
  || gagal "checkout manual isi A salah"
[ "$(cat "$TMP/hasil-nocheckout/repo-a/kedua.txt")" = "kedua isi A" ] \
  || gagal "checkout manual kedua A salah"
[ "$(cat "$TMP/hasil-nocheckout/repo-b/isi.txt")" = "isi B" ] \
  || gagal "checkout manual isi B salah"
[ "$(cat "$TMP/hasil-nocheckout/repo-b/kedua.txt")" = "kedua isi B" ] \
  || gagal "checkout manual kedua B salah"
git -C "$TMP/hasil-nocheckout" ls-files -z \
  | git -C "$TMP/hasil-nocheckout" update-index -z --no-assume-unchanged --stdin \
  || gagal "membersihkan assume-unchanged gagal"
[ -z "$(git -C "$TMP/hasil-nocheckout" status --porcelain)" ] \
  || gagal "status sesudah checkout manual + bersihkan bit tidak bersih"
echo "ubah" >> "$TMP/hasil-nocheckout/repo-a/isi.txt"
[ "$(git -C "$TMP/hasil-nocheckout" status --porcelain)" = " M repo-a/isi.txt" ] \
  || gagal "perubahan sesudah bersihkan bit tidak terbaca status"
# restore manual juga bisa, ringkasan teks menyebut checkout
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-nocheckout-restore" \
  --no-checkout > "$TMP/out48teks.txt" \
  || gagal "gabung no-checkout teks gagal"
grep -q "checkout: tidak" "$TMP/out48teks.txt" \
  || gagal "ringkasan no-checkout tidak menyebut checkout: tidak"
grep -q "git checkout" "$TMP/out48teks.txt" \
  || gagal "ringkasan no-checkout tidak menyebut checkout manual"
[ "$(ls -A "$TMP/hasil-nocheckout-restore")" = ".git" ] \
  || gagal "folder kerja no-checkout restore tidak kosong selain .git"
git -C "$TMP/hasil-nocheckout-restore" restore . \
  || gagal "restore manual hasil no-checkout gagal"
[ "$(cat "$TMP/hasil-nocheckout-restore/repo-a/isi.txt")" = "isi A" ] \
  || gagal "restore manual isi A salah"
[ "$(cat "$TMP/hasil-nocheckout-restore/repo-b/isi.txt")" = "isi B" ] \
  || gagal "restore manual isi B salah"
# --output-branch: HEAD menunjuk branch hasil itu
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-nocheckout-branch" \
  --no-checkout --output-branch gabungan-48 > /dev/null \
  || gagal "gabung no-checkout output-branch gagal"
[ "$(git -C "$TMP/hasil-nocheckout-branch" symbolic-ref HEAD)" = "refs/heads/gabungan-48" ] \
  || gagal "HEAD no-checkout output-branch salah"
[ -z "$(git -C "$TMP/hasil-nocheckout-branch" status --porcelain)" ] \
  || gagal "status no-checkout output-branch tidak bersih"
# separate-git-dir bareng: folder kerja hanya berkas penunjuk,
# template/description/config/origin/remote/tag di git-dir
# sebenarnya, description eksplisit menang template
"$BIN" --output "$TMP/hasil-nocheckout-separate" "$TMP/repo-a" "$TMP/repo-b" \
  --no-checkout --separate-git-dir "$TMP/hasil-nocheckout-separate.git" \
  --template "$TMP/template-tim" \
  --description "Deskripsi no-checkout eksplisit" \
  --origin https://contoh.id/gabungan.git \
  --remote upstream=https://contoh.id/upstream.git \
  --config user.name="Nama NoCheckout" --tag gabungan-48 --json \
  > "$TMP/out48b.json" || gagal "gabung no-checkout separate lengkap gagal"
grep -q '"no_checkout":true' "$TMP/out48b.json" \
  || gagal "json no-checkout separate no_checkout bukan true"
[ "$(ls -A "$TMP/hasil-nocheckout-separate")" = ".git" ] \
  || gagal "folder kerja no-checkout separate tidak hanya berkas .git"
[ -f "$TMP/hasil-nocheckout-separate/.git" ] \
  || gagal ".git no-checkout separate bukan berkas penunjuk"
[ "$(cat "$TMP/hasil-nocheckout-separate/.git")" = "gitdir: $TMP/hasil-nocheckout-separate.git" ] \
  || gagal "isi berkas .git penunjuk no-checkout salah"
[ -f "$TMP/hasil-nocheckout-separate.git/HEAD" ] \
  && [ -d "$TMP/hasil-nocheckout-separate.git/objects" ] \
  && [ -d "$TMP/hasil-nocheckout-separate.git/refs" ] \
  || gagal "git-dir no-checkout separate tidak berisi repo sebenarnya"
[ -x "$TMP/hasil-nocheckout-separate.git/hooks/pre-commit" ] \
  || gagal "hook template no-checkout tidak di git-dir sebenarnya"
[ "$(cat "$TMP/hasil-nocheckout-separate.git/description")" = "Deskripsi no-checkout eksplisit" ] \
  || gagal "description no-checkout tidak di git-dir sebenarnya atau kalah template"
[ "$(git -C "$TMP/hasil-nocheckout-separate" config remote.origin.url)" = "https://contoh.id/gabungan.git" ] \
  || gagal "origin no-checkout tidak tercatat"
[ "$(git -C "$TMP/hasil-nocheckout-separate" config remote.upstream.url)" = "https://contoh.id/upstream.git" ] \
  || gagal "remote upstream no-checkout tidak tercatat"
[ "$(git -C "$TMP/hasil-nocheckout-separate" config user.name)" = "Nama NoCheckout" ] \
  || gagal "config no-checkout tidak terpasang"
[ "$(git -C "$TMP/hasil-nocheckout-separate" rev-parse 'gabungan-48^{commit}')" = "$(git -C "$TMP/hasil-nocheckout-separate" rev-parse HEAD)" ] \
  || gagal "tag no-checkout tidak menunjuk commit gabungan"
[ -z "$(git -C "$TMP/hasil-nocheckout-separate" status --porcelain)" ] \
  || gagal "status no-checkout separate tidak bersih"
"$BIN" --verify "$TMP/hasil-nocheckout-separate" "$TMP/repo-a" "$TMP/repo-b" \
  > /dev/null || gagal "verify no-checkout separate harusnya lolos"
git -C "$TMP/hasil-nocheckout-separate" checkout -q . \
  || gagal "checkout manual no-checkout separate gagal"
[ "$(cat "$TMP/hasil-nocheckout-separate/repo-a/isi.txt")" = "isi A" ] \
  || gagal "checkout manual separate isi A salah"
[ "$(cat "$TMP/hasil-nocheckout-separate/repo-b/isi.txt")" = "isi B" ] \
  || gagal "checkout manual separate isi B salah"
# template/description tanpa separate juga jalan di .git
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-nocheckout-template" \
  --no-checkout --template "$TMP/template-tim" \
  --description "Deskripsi no-checkout polos" > /dev/null \
  || gagal "gabung no-checkout template gagal"
[ "$(ls -A "$TMP/hasil-nocheckout-template")" = ".git" ] \
  || gagal "folder kerja no-checkout template tidak kosong selain .git"
[ -x "$TMP/hasil-nocheckout-template/.git/hooks/pre-commit" ] \
  || gagal "hook template no-checkout polos tidak tersalin"
[ "$(cat "$TMP/hasil-nocheckout-template/.git/description")" = "Deskripsi no-checkout polos" ] \
  || gagal "description no-checkout polos kalah template"
# dry-run json+teks tidak menulis, tanpa flag false dan
# teks lama tanpa baris checkout
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-nocheckout-dry" \
  --no-checkout --dry-run --json > "$TMP/out48c.json" \
  || gagal "dry-run no-checkout gagal"
grep -q '"no_checkout":true' "$TMP/out48c.json" \
  || gagal "dry-run json no_checkout bukan true"
[ ! -e "$TMP/hasil-nocheckout-dry" ] || gagal "dry-run no-checkout menulis output"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-nocheckout-dry" \
  --no-checkout --dry-run > "$TMP/out48d.txt" \
  || gagal "dry-run no-checkout teks gagal"
grep -q "checkout: tidak" "$TMP/out48d.txt" \
  || gagal "dry-run teks tidak ada baris checkout: tidak"
[ ! -e "$TMP/hasil-nocheckout-dry" ] || gagal "dry-run no-checkout teks menulis output"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-tanpa-nocheckout" --json \
  > "$TMP/out48e.json" || gagal "gabung tanpa no-checkout json gagal"
grep -q '"no_checkout":false' "$TMP/out48e.json" \
  || gagal "gabung tanpa no-checkout json no_checkout bukan false"
[ -f "$TMP/hasil-tanpa-nocheckout/repo-a/isi.txt" ] \
  || gagal "tanpa no-checkout checkout harusnya seperti lama"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-nocheckout-dry" \
  --dry-run --json > "$TMP/out48f.json" \
  || gagal "dry-run tanpa no-checkout gagal"
grep -q '"no_checkout":false' "$TMP/out48f.json" \
  || gagal "dry-run tanpa no-checkout json no_checkout bukan false"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-nocheckout-dry" \
  --dry-run > "$TMP/out48g.txt" || gagal "dry-run tanpa no-checkout teks gagal"
grep -q "checkout:" "$TMP/out48g.txt" \
  && gagal "dry-run teks tanpa flag berubah, ada baris checkout"
# ditolak sebelum menulis: bareng bare/verify, berulang,
# bernilai; json satu objek berkode invalid_no_checkout
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-nocheckout-buruk" \
  --bare --no-checkout --json > "$TMP/out48h.json" 2>/dev/null \
  && gagal "--no-checkout bareng --bare harusnya gagal"
grep -q '"code":"invalid_no_checkout"' "$TMP/out48h.json" \
  || gagal "no-checkout bareng bare tidak berkode invalid_no_checkout"
[ ! -e "$TMP/hasil-nocheckout-buruk" ] \
  || gagal "no-checkout bareng bare menulis output"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-nocheckout-buruk" \
  --bare --no-checkout --dry-run --json > "$TMP/out48h2.json" 2>/dev/null \
  && gagal "--no-checkout bareng --bare dry-run harusnya gagal"
grep -q '"code":"invalid_no_checkout"' "$TMP/out48h2.json" \
  || gagal "no-checkout bareng bare dry-run tidak berkode invalid_no_checkout"
[ ! -e "$TMP/hasil-nocheckout-buruk" ] \
  || gagal "no-checkout bareng bare dry-run menulis output"
"$BIN" --verify "$TMP/hasil-nocheckout-restore" "$TMP/repo-a" "$TMP/repo-b" \
  --no-checkout --json > "$TMP/out48i.json" 2>/dev/null \
  && gagal "--no-checkout bareng --verify harusnya gagal"
grep -q '"code":"invalid_no_checkout"' "$TMP/out48i.json" \
  || gagal "no-checkout bareng verify tidak berkode invalid_no_checkout"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-nocheckout-buruk" \
  --no-checkout --no-checkout --json > "$TMP/out48j.json" 2>/dev/null \
  && gagal "--no-checkout berulang harusnya gagal"
grep -q '"code":"invalid_no_checkout"' "$TMP/out48j.json" \
  || gagal "no-checkout berulang tidak berkode invalid_no_checkout"
[ ! -e "$TMP/hasil-nocheckout-buruk" ] \
  || gagal "no-checkout berulang menulis output"
for nilai48 in true false "" apa-pun; do
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-nocheckout-buruk" \
    --no-checkout="$nilai48" --json > "$TMP/out48k.json" 2>/dev/null \
    && gagal "--no-checkout=$nilai48 harusnya gagal"
  grep -q '"code":"invalid_no_checkout"' "$TMP/out48k.json" \
    || gagal "no-checkout bernilai tidak berkode invalid_no_checkout"
  [ ! -e "$TMP/hasil-nocheckout-buruk" ] \
    || gagal "no-checkout bernilai menulis output"
done
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-nocheckout-buruk" \
  --no-checkout --bare > /dev/null 2>&1 \
  && gagal "--no-checkout bareng --bare teks harusnya gagal"
[ ! -e "$TMP/hasil-nocheckout-buruk" ] \
  || gagal "no-checkout bareng bare teks menulis output"
# gagal di tengah: output (dan git-dir terpisah) dibersihkan
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-nocheckout-gagal" \
  --no-checkout --branch-b tidak-ada > /dev/null 2>&1 \
  && gagal "no-checkout branch tidak ada harusnya gagal"
[ ! -e "$TMP/hasil-nocheckout-gagal" ] \
  || gagal "output no-checkout gagal tengah tidak dibersihkan"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-nocheckout-gagal2" \
  --no-checkout --separate-git-dir "$TMP/hasil-nocheckout-gagal2.git" \
  --branch-b tidak-ada > /dev/null 2>&1 \
  && gagal "no-checkout separate branch tidak ada harusnya gagal"
[ ! -e "$TMP/hasil-nocheckout-gagal2" ] \
  || gagal "output no-checkout separate gagal tengah tidak dibersihkan"
[ ! -e "$TMP/hasil-nocheckout-gagal2.git" ] \
  || gagal "git-dir no-checkout separate gagal tengah tidak dibersihkan"
[ "$(cd "$TMP/repo-a" && git status --porcelain | wc -l)" -eq 0 ] \
  || gagal "repo A berubah sesudah tes no-checkout"
[ "$(cd "$TMP/repo-b" && git status --porcelain | wc -l)" -eq 0 ] \
  || gagal "repo B berubah sesudah tes no-checkout"
grep -q -- "--no-checkout" "$TMP/help.txt" \
  || gagal "help tidak menyebut --no-checkout"

# 49. --shared: izin direktori git hasil seperti git init
# --shared (telanjang = group, nilai cuma bentuk =),
# core.sharedRepository tercatat, berkas folder kerja tidak
# diubah, bare/separate/no-checkout/template/description/
# config/remote/tag jalan bareng dan flag eksplisit menang,
# bentuk tidak sah ditolak invalid_shared sebelum menulis,
# verify hasil shared tanpa flag lolos. Angka izin di
# umask 022 meniru git nyata; di Windows izin unix memang
# tidak diterapkan jadi cek izin dilewati, config dan JSON
# tetap dicek.
izin49() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) WINDOWS49=1 ;; *) WINDOWS49=0 ;; esac
( umask 022; "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-shared" \
  --shared --json > "$TMP/out49.json" ) \
  || gagal "gabung --shared telanjang gagal"
grep -q '"shared":"group"' "$TMP/out49.json" \
  || gagal "json shared telanjang bukan group"
[ "$(git -C "$TMP/hasil-shared" config core.sharedRepository)" = "1" ] \
  || gagal "core.sharedRepository group bukan 1"
if [ "$WINDOWS49" = "0" ]; then
  [ "$(izin49 "$TMP/hasil-shared/.git")" = "2775" ] \
    || gagal ".git shared group izinnya $(izin49 "$TMP/hasil-shared/.git"), harusnya 2775"
  [ "$(izin49 "$TMP/hasil-shared/.git/objects")" = "2775" ] \
    || gagal "objects shared group izinnya bukan 2775"
  [ "$(izin49 "$TMP/hasil-shared/.git/HEAD")" = "664" ] \
    || gagal "HEAD shared group izinnya bukan 664"
  [ "$(izin49 "$TMP/hasil-shared/repo-a/isi.txt")" = "644" ] \
    || gagal "berkas folder kerja shared ikut berubah izinnya"
  [ "$(izin49 "$TMP/hasil-shared")" = "755" ] \
    || gagal "folder output shared ikut berubah izinnya"
fi
"$BIN" --verify "$TMP/hasil-shared" "$TMP/repo-a" "$TMP/repo-b" > /dev/null \
  || gagal "verify hasil shared tanpa flag harusnya lolos"
# dry-run: mode ternormalisasi sama, tidak menulis
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-shared-dry" \
  --shared=true --dry-run --json > "$TMP/out49dry.json" \
  || gagal "dry-run shared=true gagal"
grep -q '"shared":"group"' "$TMP/out49dry.json" \
  || gagal "dry-run json shared=true bukan group"
[ ! -e "$TMP/hasil-shared-dry" ] || gagal "dry-run shared menulis output"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-shared-dry" \
  --shared=world --dry-run > "$TMP/out49dry.txt" \
  || gagal "dry-run shared=world teks gagal"
grep -q "shared: all" "$TMP/out49dry.txt" \
  || gagal "dry-run teks shared=world tidak ternormalisasi all"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-shared-dry" \
  --dry-run --json > "$TMP/out49dry2.json" \
  || gagal "dry-run tanpa shared gagal"
grep -q '"shared":null' "$TMP/out49dry2.json" \
  || gagal "dry-run json tanpa shared bukan null"
# oktal persis, all, dan false perilaku umask
( umask 022; "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-shared-0660" \
  --shared=0660 --json > "$TMP/out49b.json" ) \
  || gagal "gabung --shared=0660 gagal"
grep -q '"shared":"0660"' "$TMP/out49b.json" \
  || gagal "json shared 0660 tidak persis"
[ "$(git -C "$TMP/hasil-shared-0660" config core.sharedRepository)" = "0660" ] \
  || gagal "core.sharedRepository 0660 salah"
if [ "$WINDOWS49" = "0" ]; then
  [ "$(izin49 "$TMP/hasil-shared-0660/.git")" = "2770" ] \
    || gagal ".git shared 0660 izinnya bukan 2770"
  [ "$(izin49 "$TMP/hasil-shared-0660/.git/HEAD")" = "660" ] \
    || gagal "HEAD shared 0660 izinnya bukan 660"
  [ "$(izin49 "$TMP/hasil-shared-0660/.git/hooks/pre-commit.sample")" = "770" ] \
    || gagal "hook sample shared 0660 izinnya bukan 770"
fi
( umask 022; "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-shared-all" \
  --shared=all --json > "$TMP/out49c.json" ) \
  || gagal "gabung --shared=all gagal"
[ "$(git -C "$TMP/hasil-shared-all" config core.sharedRepository)" = "2" ] \
  || gagal "core.sharedRepository all bukan 2"
( umask 022; "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-shared-false" \
  --shared=false --json > "$TMP/out49d.json" ) \
  || gagal "gabung --shared=false gagal"
grep -q '"shared":"false"' "$TMP/out49d.json" \
  || gagal "json shared false salah"
git -C "$TMP/hasil-shared-false" config core.sharedRepository > /dev/null 2>&1 \
  && gagal "shared=false tidak boleh menulis core.sharedRepository"
if [ "$WINDOWS49" = "0" ]; then
  [ "$(izin49 "$TMP/hasil-shared-false/.git")" = "755" ] \
    || gagal ".git shared false izinnya bukan 755 umask"
fi
# bare dan separate+no-checkout ikut mode
( umask 022; "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-shared-bare.git" \
  --bare --shared --json > "$TMP/out49e.json" ) \
  || gagal "gabung bare shared gagal"
[ "$(git -C "$TMP/hasil-shared-bare.git" config core.sharedRepository)" = "1" ] \
  || gagal "core.sharedRepository bare shared bukan 1"
if [ "$WINDOWS49" = "0" ]; then
  [ "$(izin49 "$TMP/hasil-shared-bare.git")" = "2775" ] \
    || gagal "akar bare shared izinnya bukan 2775"
fi
( umask 022; "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-shared-sep" \
  --separate-git-dir "$TMP/hasil-shared-sep.git" --no-checkout \
  --shared=0660 --json > "$TMP/out49f.json" ) \
  || gagal "gabung separate no-checkout shared gagal"
[ "$(ls -A "$TMP/hasil-shared-sep")" = ".git" ] \
  || gagal "folder kerja separate shared tidak hanya berkas .git"
grep -qi "sharedrepository = 0660" "$TMP/hasil-shared-sep.git/config" \
  || gagal "config git-dir separate shared salah"
if [ "$WINDOWS49" = "0" ]; then
  [ "$(izin49 "$TMP/hasil-shared-sep.git")" = "2770" ] \
    || gagal "git-dir separate shared 0660 izinnya bukan 2770"
  [ "$(izin49 "$TMP/hasil-shared-sep.git/HEAD")" = "660" ] \
    || gagal "HEAD separate shared 0660 izinnya bukan 660"
fi
# template longgar dijepit mode, flag eksplisit menang,
# folder template sumber tidak diubah
mkdir -p "$TMP/template-shared/hooks"
printf '#!/bin/sh\nexit 0\n' > "$TMP/template-shared/hooks/pre-commit"
chmod 777 "$TMP/template-shared/hooks/pre-commit" "$TMP/template-shared/hooks"
echo "deskripsi template shared" > "$TMP/template-shared/description"
chmod 666 "$TMP/template-shared/description"
( umask 022; "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-shared-tpl" \
  --shared=0640 --template "$TMP/template-shared" \
  --description "Deskripsi shared eksplisit" \
  --config core.sharedRepository=2 --tag rilis-shared \
  --origin https://contoh.id/hasil-shared.git \
  --json > "$TMP/out49g.json" ) \
  || gagal "gabung shared template lengkap gagal"
grep -qi "sharedrepository = 0640" "$TMP/hasil-shared-tpl/.git/config" \
  || gagal "flag --shared kalah lawan --config core.sharedRepository"
grep -q "url = https://contoh.id/hasil-shared.git" "$TMP/hasil-shared-tpl/.git/config" \
  || gagal "origin shared template tidak tercatat"
[ -f "$TMP/hasil-shared-tpl/.git/refs/tags/rilis-shared" ] \
  || gagal "tag shared template tidak ada"
[ "$(cat "$TMP/hasil-shared-tpl/.git/description")" = "Deskripsi shared eksplisit" ] \
  || gagal "description eksplisit kalah template di shared"
if [ "$WINDOWS49" = "0" ]; then
  [ "$(izin49 "$TMP/hasil-shared-tpl/.git/hooks/pre-commit")" = "750" ] \
    || gagal "hook template 777 tidak dijepit 750 di shared 0640"
  [ "$(izin49 "$TMP/hasil-shared-tpl/.git/hooks")" = "2750" ] \
    || gagal "folder hooks template tidak dijepit 2750 di shared 0640"
  [ "$(izin49 "$TMP/hasil-shared-tpl/.git/description")" = "640" ] \
    || gagal "description shared 0640 izinnya bukan 640"
  [ "$(izin49 "$TMP/template-shared/hooks/pre-commit")" = "777" ] \
    || gagal "folder template sumber ikut diubah izinnya"
fi
# ringkasan teks menyebut shared
( umask 022; "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-shared-teks" \
  --shared > "$TMP/out49teks.txt" ) \
  || gagal "gabung shared teks gagal"
grep -q "shared: group" "$TMP/out49teks.txt" \
  || gagal "ringkasan shared tidak menyebut shared: group"
# bentuk tidak sah: invalid_shared sebelum menulis
for buruk49 in "--shared=ngarang" "--shared=GROUP" "--shared=" \
  "--shared=660" "--shared=06600" "--shared=0400" "--shared=0680" \
  "--shared --shared=group" "--shared group" "--shared banana"; do
  # shellcheck disable=SC2086
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-shared-buruk" \
    $buruk49 --json > "$TMP/out49buruk.json" 2>/dev/null \
    && gagal "shared tidak sah [$buruk49] harusnya gagal"
  grep -q '"code":"invalid_shared"' "$TMP/out49buruk.json" \
    || gagal "shared tidak sah [$buruk49] tidak berkode invalid_shared"
  [ ! -e "$TMP/hasil-shared-buruk" ] \
    || gagal "shared tidak sah [$buruk49] menulis output"
done
"$BIN" --verify "$TMP/hasil-shared" "$TMP/repo-a" "$TMP/repo-b" \
  --shared --json > "$TMP/out49v.json" 2>/dev/null \
  && gagal "verify bareng --shared harusnya gagal"
grep -q '"code":"invalid_shared"' "$TMP/out49v.json" \
  || gagal "verify bareng shared tidak berkode invalid_shared"
[ "$(cd "$TMP/repo-a" && git status --porcelain | wc -l)" -eq 0 ] \
  || gagal "repo A berubah sesudah tes shared"
[ "$(cd "$TMP/repo-b" && git status --porcelain | wc -l)" -eq 0 ] \
  || gagal "repo B berubah sesudah tes shared"
grep -q -- "--shared" "$TMP/help.txt" \
  || gagal "help tidak menyebut --shared"


# 50. --ref-format=<files|reftable>: format penyimpanan ref
# hasil diteruskan ke git init --ref-format=<nilai> persis,
# nilai cuma bentuk sama-dengan sekali saja, JSON dry-run dan
# gabung sama (tanpa flag format bawaan git), companion tetap
# jalan dan flag eksplisit menang lawan template/config.
# Git lama yang tidak mendukung format yang diminta gagal
# ref_format_failed dan output dibersihkan, tidak diam-diam
# jatuh ke files; di mesin begitu jalur sukses reftable
# memang tidak bisa dibuktikan, jadi tesnya bersyarat
# dukungan git setempat (probe git init langsung).
if git init -q --ref-format=reftable "$TMP/probe50" 2>/dev/null; then
  DUKUNG50=1
else
  DUKUNG50=0
fi
rm -rf "$TMP/probe50"
# dry-run JSON + teks, tanpa menulis
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-ref-dry" \
  --ref-format=reftable --dry-run --json > "$TMP/out50dry.json" \
  || gagal "dry-run ref-format=reftable gagal"
grep -q '"ref_format":"reftable"' "$TMP/out50dry.json" \
  || gagal "dry-run json ref_format bukan reftable"
[ ! -e "$TMP/hasil-ref-dry" ] || gagal "dry-run ref-format menulis output"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-ref-dry" \
  --ref-format=files --dry-run > "$TMP/out50dry.txt" \
  || gagal "dry-run ref-format=files teks gagal"
grep -q "ref format: files" "$TMP/out50dry.txt" \
  || gagal "dry-run teks ref-format=files tidak menyebut ref format: files"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-ref-dry" \
  --dry-run --json > "$TMP/out50dry2.json" \
  || gagal "dry-run tanpa ref-format gagal"
grep -q '"ref_format":"files"' "$TMP/out50dry2.json" \
  || gagal "dry-run json tanpa ref-format bukan format bawaan files"
# bentuk tidak sah: invalid_ref_format sebelum menulis
for buruk50 in "--ref-format=ngarang" "--ref-format=Reftable" \
  "--ref-format=FILES" "--ref-format=" "--ref-format reftable" \
  "--ref-format files" "--ref-format banana" "--ref-format" \
  "--ref-format=files --ref-format=reftable" \
  "--ref-format=reftable --ref-format=reftable"; do
  # shellcheck disable=SC2086
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-ref-buruk" \
    $buruk50 --json > "$TMP/out50buruk.json" 2>/dev/null \
    && gagal "ref-format tidak sah [$buruk50] harusnya gagal"
  grep -q '"code":"invalid_ref_format"' "$TMP/out50buruk.json" \
    || gagal "ref-format tidak sah [$buruk50] tidak berkode invalid_ref_format"
  [ ! -e "$TMP/hasil-ref-buruk" ] \
    || gagal "ref-format tidak sah [$buruk50] menulis output"
done
# bareng --verify ditolak sebelum memeriksa
"$BIN" --verify "$TMP/hasil" "$TMP/repo-a" "$TMP/repo-b" \
  --ref-format=reftable --json > "$TMP/out50v.json" 2>/dev/null \
  && gagal "verify bareng --ref-format harusnya gagal"
grep -q '"code":"invalid_ref_format"' "$TMP/out50v.json" \
  || gagal "verify bareng ref-format tidak berkode invalid_ref_format"
# template tidak boleh menyelundupkan penyimpanan ref sendiri
mkdir -p "$TMP/template-ref/reftable"
echo "palsu" > "$TMP/template-ref/reftable/palsu"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-ref-tpl-buruk" \
  --ref-format=files --template "$TMP/template-ref" \
  --json > "$TMP/out50tpl.json" 2>/dev/null \
  && gagal "template berisi reftable/ harusnya gagal"
grep -q '"code":"invalid_template"' "$TMP/out50tpl.json" \
  || gagal "template reftable/ tidak berkode invalid_template"
[ ! -e "$TMP/hasil-ref-tpl-buruk" ] \
  || gagal "template reftable/ menulis output"
# --config extensions.* tetap ditolak, flag eksplisit yang menang
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-ref-cfg-buruk" \
  --ref-format=reftable --config extensions.refstorage=files \
  --json > "$TMP/out50cfg.json" 2>/dev/null \
  && gagal "config extensions.refstorage harusnya gagal"
grep -q '"code":"invalid_config"' "$TMP/out50cfg.json" \
  || gagal "config extensions.refstorage tidak berkode invalid_config"
[ ! -e "$TMP/hasil-ref-cfg-buruk" ] \
  || gagal "config extensions.refstorage menulis output"
if [ "$DUKUNG50" = "1" ]; then
  # reftable benar-benar reftable + verify tanpa flag lolos
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-reftable" \
    --ref-format=reftable --json > "$TMP/out50.json" \
    || gagal "gabung --ref-format=reftable gagal"
  grep -q '"ref_format":"reftable"' "$TMP/out50.json" \
    || gagal "json gabung ref_format bukan reftable"
  [ -d "$TMP/hasil-reftable/.git/reftable" ] \
    || gagal "hasil reftable tidak punya .git/reftable"
  if FORMAT50="$(git -C "$TMP/hasil-reftable" rev-parse --show-ref-format 2>/dev/null)"; then
    [ "$FORMAT50" = "reftable" ] \
      || gagal "show-ref-format hasil reftable: $FORMAT50"
  fi
  "$BIN" --verify "$TMP/hasil-reftable" "$TMP/repo-a" "$TMP/repo-b" > /dev/null \
    || gagal "verify hasil reftable tanpa flag harusnya lolos"
  # files eksplisit: berkas ref biasa, tanpa folder reftable
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-ref-files" \
    --ref-format=files --json > "$TMP/out50b.json" \
    || gagal "gabung --ref-format=files gagal"
  grep -q '"ref_format":"files"' "$TMP/out50b.json" \
    || gagal "json gabung ref_format bukan files"
  [ -d "$TMP/hasil-ref-files/.git/refs" ] \
    || gagal "hasil files tidak punya .git/refs"
  [ ! -e "$TMP/hasil-ref-files/.git/reftable" ] \
    || gagal "hasil files ikut punya .git/reftable"
  "$BIN" --verify "$TMP/hasil-ref-files" "$TMP/repo-a" "$TMP/repo-b" > /dev/null \
    || gagal "verify hasil files tanpa flag harusnya lolos"
  # bare + reftable: tabel di akar repo bare
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-reftable-bare.git" \
    --bare --ref-format=reftable --json > "$TMP/out50c.json" \
    || gagal "gabung bare reftable gagal"
  [ -d "$TMP/hasil-reftable-bare.git/reftable" ] \
    || gagal "bare reftable tidak punya reftable/ di akar"
  "$BIN" --verify "$TMP/hasil-reftable-bare.git" "$TMP/repo-a" "$TMP/repo-b" > /dev/null \
    || gagal "verify bare reftable tanpa flag harusnya lolos"
  # companion lengkap: separate + no-checkout + shared +
  # template + description + config + remote + tag
  mkdir -p "$TMP/template-ref-ok/hooks"
  printf '#!/bin/sh\nexit 0\n' > "$TMP/template-ref-ok/hooks/pre-commit"
  echo "deskripsi template ref" > "$TMP/template-ref-ok/description"
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-reftable-sep" \
    --separate-git-dir "$TMP/hasil-reftable-sep.git" --no-checkout \
    --shared=0660 --ref-format=reftable \
    --template "$TMP/template-ref-ok" \
    --description "Deskripsi ref eksplisit" \
    --config hiji.tes=ref-format \
    --remote upstream=https://contoh.id/hasil-reftable.git \
    --tag rilis-reftable --json > "$TMP/out50d.json" \
    || gagal "gabung reftable companion lengkap gagal"
  grep -q '"ref_format":"reftable"' "$TMP/out50d.json" \
    || gagal "json companion ref_format bukan reftable"
  [ -d "$TMP/hasil-reftable-sep.git/reftable" ] \
    || gagal "git-dir separate reftable tidak punya reftable/"
  [ "$(ls -A "$TMP/hasil-reftable-sep")" = ".git" ] \
    || gagal "folder kerja separate reftable tidak hanya berkas .git"
  [ "$(cat "$TMP/hasil-reftable-sep.git/description")" = "Deskripsi ref eksplisit" ] \
    || gagal "description eksplisit kalah template di reftable"
  [ -f "$TMP/hasil-reftable-sep.git/hooks/pre-commit" ] \
    || gagal "hook template tidak tersalin di reftable"
  [ "$(git -C "$TMP/hasil-reftable-sep" config hiji.tes)" = "ref-format" ] \
    || gagal "config companion reftable salah"
  [ "$(git -C "$TMP/hasil-reftable-sep" config remote.upstream.url)" = "https://contoh.id/hasil-reftable.git" ] \
    || gagal "remote companion reftable salah"
  git -C "$TMP/hasil-reftable-sep" rev-parse -q --verify refs/tags/rilis-reftable > /dev/null \
    || gagal "tag companion reftable tidak ada"
  "$BIN" --verify "$TMP/hasil-reftable-sep" "$TMP/repo-a" "$TMP/repo-b" > /dev/null \
    || gagal "verify separate reftable tanpa flag harusnya lolos"
  # ringkasan teks menyebut ref format
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-reftable-teks" \
    --ref-format=reftable > "$TMP/out50teks.txt" \
    || gagal "gabung reftable teks gagal"
  grep -q "ref format: reftable" "$TMP/out50teks.txt" \
    || gagal "ringkasan reftable tidak menyebut ref format: reftable"
else
  echo "catatan: git setempat tidak mendukung --ref-format, jalur sukses reftable tidak dibuktikan di mesin ini"
  # git lama: gagal ref_format_failed, output dibersihkan,
  # tidak diam-diam jatuh ke files (files eksplisit pun gagal
  # karena git lama tidak kenal flag-nya sama sekali)
  for format50 in reftable files; do
    "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-ref-lama" \
      --ref-format=$format50 --json > "$TMP/out50lama.json" 2>/dev/null \
      && gagal "ref-format=$format50 di git lama harusnya gagal"
    grep -q '"code":"ref_format_failed"' "$TMP/out50lama.json" \
      || gagal "ref-format=$format50 di git lama tidak berkode ref_format_failed"
    [ ! -e "$TMP/hasil-ref-lama" ] \
      || gagal "ref-format=$format50 di git lama output tidak dibersihkan"
  done
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-ref-lama-bare.git" \
    --bare --ref-format=reftable --json > "$TMP/out50lamab.json" 2>/dev/null \
    && gagal "bare reftable di git lama harusnya gagal"
  grep -q '"code":"ref_format_failed"' "$TMP/out50lamab.json" \
    || gagal "bare reftable git lama tidak berkode ref_format_failed"
  [ ! -e "$TMP/hasil-ref-lama-bare.git" ] \
    || gagal "bare reftable git lama output tidak dibersihkan"
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-ref-lama-sep" \
    --separate-git-dir "$TMP/hasil-ref-lama-sep.git" \
    --ref-format=reftable --json > "$TMP/out50lamas.json" 2>/dev/null \
    && gagal "separate reftable di git lama harusnya gagal"
  grep -q '"code":"ref_format_failed"' "$TMP/out50lamas.json" \
    || gagal "separate reftable git lama tidak berkode ref_format_failed"
  [ ! -e "$TMP/hasil-ref-lama-sep" ] && [ ! -e "$TMP/hasil-ref-lama-sep.git" ] \
    || gagal "separate reftable git lama output/git-dir tidak dibersihkan"
fi
[ "$(cd "$TMP/repo-a" && git status --porcelain | wc -l)" -eq 0 ] \
  || gagal "repo A berubah sesudah tes ref-format"
[ "$(cd "$TMP/repo-b" && git status --porcelain | wc -l)" -eq 0 ] \
  || gagal "repo B berubah sesudah tes ref-format"
grep -q -- "--ref-format" "$TMP/help.txt" \
  || gagal "help tidak menyebut --ref-format"

# 51. --note "<teks>" berulang: tiap note satu baris jadi
# paragraf terpisah di satu git note pada commit gabungan di
# refs/notes/commits, ditempel sesudah commit gabungan
# sebelum tag, commit/pesan/trailer tidak berubah. Duplikat
# persis dilipat (urutan pertama), batas 16/total 8000
# dihitung sesudah dedupe. JSON dry-run dan gabung selalu
# "notes":[...], [] tanpa flag.
# dry-run JSON + teks menyebut jumlah, tanpa menulis
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-note-dry" \
  --note "catatan rilis" --note "kedua" --dry-run --json \
  > "$TMP/out51dry.json" || gagal "dry-run note gagal"
grep -q '"notes":\["catatan rilis","kedua"\]' "$TMP/out51dry.json" \
  || gagal "dry-run json notes salah"
[ ! -e "$TMP/hasil-note-dry" ] || gagal "dry-run note menulis output"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-note-dry" \
  --note "catatan rilis" --note "kedua" --dry-run \
  > "$TMP/out51dry.txt" || gagal "dry-run note teks gagal"
grep -q "notes: 2 catatan" "$TMP/out51dry.txt" \
  || gagal "dry-run teks note tidak menyebut jumlah 2"
[ ! -e "$TMP/hasil-note-dry" ] || gagal "dry-run note teks menulis output"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-note-dry" \
  --dry-run --json > "$TMP/out51dry2.json" \
  || gagal "dry-run tanpa note gagal"
grep -q '"notes":\[\]' "$TMP/out51dry2.json" \
  || gagal "dry-run json tanpa note bukan []"
# tunggal, bentuk dua repo + --output (contoh kepala)
"$BIN" "$TMP/repo-a" "$TMP/repo-b" --output "$TMP/hasil-note" \
  --note "catatan rilis" --json > "$TMP/out51.json" \
  || gagal "gabung note tunggal gagal"
grep -q '"notes":\["catatan rilis"\]' "$TMP/out51.json" \
  || gagal "json gabung notes tunggal salah"
[ "$(git -C "$TMP/hasil-note" notes --ref refs/notes/commits show HEAD)" = "catatan rilis" ] \
  || gagal "git notes show note tunggal tidak persis"
"$BIN" --verify "$TMP/hasil-note" "$TMP/repo-a" "$TMP/repo-b" > /dev/null \
  || gagal "verify hasil ber-note tanpa flag harusnya lolos"
# berulang bentuk posisi: urutan, dedupe, unicode/kutip/
# backslash, --note=-penting, paragraf persis
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-note-banyak" \
  --note "satu" --note='dua 😀 "kutip" \ miring' \
  --note "satu" --note=-penting --tag rilis-note --json \
  > "$TMP/out51b.json" || gagal "gabung note berulang gagal"
grep -q '"notes":\["satu","dua 😀 \\"kutip\\" \\\\ miring","-penting"\]' "$TMP/out51b.json" \
  || gagal "json gabung notes berulang salah"
HARAP51="$(printf 'satu\n\ndua 😀 "kutip" \\ miring\n\n-penting')"
[ "$(git -C "$TMP/hasil-note-banyak" notes --ref refs/notes/commits show HEAD)" = "$HARAP51" ] \
  || gagal "git notes show note berulang tidak persis paragrafnya"
git -C "$TMP/hasil-note-banyak" rev-parse -q --verify refs/tags/rilis-note > /dev/null \
  || gagal "tag bareng note tidak ada"
git -C "$TMP/hasil-note-banyak" log -1 --format=%B | grep -q "^Hiji-Source: repo-a " \
  || gagal "trailer Hiji-Source hilang bareng note"
"$BIN" --verify "$TMP/hasil-note-banyak" "$TMP/repo-a" "$TMP/repo-b" > /dev/null \
  || gagal "verify hasil note berulang tanpa flag harusnya lolos"
# ringkasan teks menyebut note
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-note-teks" \
  --note "catatan teks" > "$TMP/out51teks.txt" \
  || gagal "gabung note teks gagal"
grep -q "note: 1 catatan git notes" "$TMP/out51teks.txt" \
  || gagal "ringkasan note tidak menyebut jumlah"
# bentuk tidak sah: invalid_note sebelum menulis
note_buruk51() {
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-note-buruk" \
    "$@" --json > "$TMP/out51buruk.json" 2>/dev/null \
    && gagal "note tidak sah [$*] harusnya gagal"
  grep -q '"code":"invalid_note"' "$TMP/out51buruk.json" \
    || gagal "note tidak sah [$*] tidak berkode invalid_note"
  [ ! -e "$TMP/hasil-note-buruk" ] \
    || gagal "note tidak sah [$*] menulis output"
}
note_buruk51 --note ""
note_buruk51 --note "   "
note_buruk51 --note "$(printf 'satu\ndua')"
note_buruk51 --note "$(printf 'tab\tdi tengah')"
note_buruk51 --note "Hiji-Source: repo-a main abc"
note_buruk51 --note "  hiji-source: repo-a main abc"
note_buruk51 --note -penting
PANJANG51="$(printf 'x%.0s' $(seq 1 2001))"
note_buruk51 --note "$PANJANG51"
ARG51=()
for i51 in $(seq 1 17); do ARG51+=(--note "note $i51"); done
note_buruk51 "${ARG51[@]}"
ARG51=()
for i51 in 1 2 3 4 5; do
  ARG51+=(--note "$i51$(printf 'x%.0s' $(seq 1 1999))")
done
note_buruk51 "${ARG51[@]}"
# bareng --verify ditolak sebelum memeriksa
"$BIN" --verify "$TMP/hasil-note" "$TMP/repo-a" "$TMP/repo-b" \
  --note "catatan" --json > "$TMP/out51v.json" 2>/dev/null \
  && gagal "verify bareng --note harusnya gagal"
grep -q '"code":"invalid_note"' "$TMP/out51v.json" \
  || gagal "verify bareng note tidak berkode invalid_note"
# bare + note: notes ref di akar repo bare
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-note-bare.git" \
  --bare --note "catatan bare" --json > "$TMP/out51c.json" \
  || gagal "gabung bare note gagal"
[ "$(git -C "$TMP/hasil-note-bare.git" notes --ref refs/notes/commits show HEAD)" = "catatan bare" ] \
  || gagal "git notes show bare tidak persis"
"$BIN" --verify "$TMP/hasil-note-bare.git" "$TMP/repo-a" "$TMP/repo-b" > /dev/null \
  || gagal "verify bare ber-note tanpa flag harusnya lolos"
# separate + no-checkout + note: notes ref di git-dir terpisah
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-note-sep" \
  --separate-git-dir "$TMP/hasil-note-sep.git" --no-checkout \
  --note "catatan separate" --json > "$TMP/out51d.json" \
  || gagal "gabung separate no-checkout note gagal"
[ "$(git -C "$TMP/hasil-note-sep" notes --ref refs/notes/commits show HEAD)" = "catatan separate" ] \
  || gagal "git notes show separate tidak persis"
[ "$(ls -A "$TMP/hasil-note-sep")" = ".git" ] \
  || gagal "folder kerja separate note tidak hanya berkas .git"
"$BIN" --verify "$TMP/hasil-note-sep" "$TMP/repo-a" "$TMP/repo-b" > /dev/null \
  || gagal "verify separate ber-note tanpa flag harusnya lolos"
# shared + ref-format + template + note sekaligus
# (ref-format cuma bila git setempat mendukungnya, DUKUNG50)
mkdir -p "$TMP/template-note/hooks"
printf '#!/bin/sh\nexit 0\n' > "$TMP/template-note/hooks/pre-commit"
ARG51=()
if [ "$DUKUNG50" = "1" ]; then ARG51+=(--ref-format=files); fi
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-note-companion" \
  --shared=0660 "${ARG51[@]}" \
  --template "$TMP/template-note" \
  --note "catatan companion" --json > "$TMP/out51e.json" \
  || gagal "gabung shared ref-format template note gagal"
[ -f "$TMP/hasil-note-companion/.git/hooks/pre-commit" ] \
  || gagal "hook template tidak tersalin bareng note"
[ "$(git -C "$TMP/hasil-note-companion" notes --ref refs/notes/commits show HEAD)" = "catatan companion" ] \
  || gagal "git notes show companion tidak persis"
# gagal tengah git notes: note_failed, output dan git-dir
# terpisah dibersihkan (git palsu yang gagal khusus notes add)
mkdir -p "$TMP/git-palsu51"
GIT_ASLI51="$(command -v git)"
cat > "$TMP/git-palsu51/git" <<EOF51
#!/bin/sh
if [ "\$1" = "notes" ]; then
  echo "notes sengaja digagalkan tes" >&2
  exit 1
fi
exec "$GIT_ASLI51" "\$@"
EOF51
chmod +x "$TMP/git-palsu51/git"
PATH="$TMP/git-palsu51:$PATH" "$BIN" "$TMP/repo-a" "$TMP/repo-b" \
  "$TMP/hasil-note-gagal" \
  --separate-git-dir "$TMP/hasil-note-gagal.git" \
  --note "catatan gagal" --json > "$TMP/out51gagal.json" 2>/dev/null \
  && gagal "git notes gagal harusnya menggagalkan gabungan"
grep -q '"code":"note_failed"' "$TMP/out51gagal.json" \
  || gagal "git notes gagal tidak berkode note_failed"
[ ! -e "$TMP/hasil-note-gagal" ] && [ ! -e "$TMP/hasil-note-gagal.git" ] \
  || gagal "note gagal output/git-dir terpisah tidak dibersihkan"
[ "$(cd "$TMP/repo-a" && git status --porcelain | wc -l)" -eq 0 ] \
  || gagal "repo A berubah sesudah tes note"
[ "$(cd "$TMP/repo-b" && git status --porcelain | wc -l)" -eq 0 ] \
  || gagal "repo B berubah sesudah tes note"
grep -q -- "--note" "$TMP/help.txt" \
  || gagal "help tidak menyebut --note"

# 52. --allow-empty-message: hanya mengizinkan kekosongan
# --message/--message-file/cleanup, tanpa pesan bawaan tetap,
# commit hanya blok/trailer otomatis, JSON allow_empty_message
# sejajar dry-run/gabung, bentuk salah invalid_allow_empty_message,
# trailer palsu/kontrol tetap ditolak, verify hasil kosong lolos.
grep -q -- "--allow-empty-message" "$TMP/help.txt" \
  || gagal "help tidak menyebut --allow-empty-message"
# dry-run pesan kosong: JSON message "" allow true, tidak menulis
"$BIN" "$TMP/repo-a" "$TMP/repo-b" --output "$TMP/hasil-kosong52" \
  --message "" --allow-empty-message --dry-run --json \
  > "$TMP/out52dry.json" || gagal "dry-run pesan kosong diizinkan harusnya lolos"
python3 - "$TMP/out52dry.json" <<'PYEOF' || gagal "json dry-run pesan kosong salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and d["dry_run"] is True
assert d["message"] == "" and d["message_file"] is None
assert d["allow_empty_message"] is True
PYEOF
[ ! -e "$TMP/hasil-kosong52" ] || gagal "dry-run pesan kosong menulis output"
# gabung pesan kosong + trailer kustom/co-author/signoff:
# commit hanya footer otomatis urut, tanpa daftar sumber/subjek bawaan
"$BIN" "$TMP/repo-a" "$TMP/repo-b" --output "$TMP/hasil-kosong52" \
  --message "" --allow-empty-message \
  --trailer "Rilis=0.39.0" \
  --co-author "Sinta <sinta@example.com>" \
  --signoff="Tes <tes@contoh.id>" --json \
  > "$TMP/out52.json" || gagal "gabung pesan kosong diizinkan harusnya lolos"
python3 - "$TMP/out52.json" <<'PYEOF' || gagal "json gabung pesan kosong salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True
assert d["message"] == "" and d["message_file"] is None
assert d["allow_empty_message"] is True
PYEOF
git -C "$TMP/hasil-kosong52" cat-file commit HEAD > "$TMP/commit52.txt"
python3 - "$TMP/commit52.txt" <<'PYEOF' || gagal "isi commit pesan kosong salah"
import re, sys
raw = open(sys.argv[1], "rb").read().decode()
pesan = raw.split("\n\n", 1)[1]
baris = pesan.rstrip("\n").split("\n")
assert baris[0] == "Rilis: 0.39.0", baris
assert baris[1] == "Co-authored-by: Sinta <sinta@example.com>", baris
assert re.fullmatch(r"Hiji-Source: repo-a main [0-9a-f]{40}", baris[2]), baris
assert re.fullmatch(r"Hiji-Source: repo-b main [0-9a-f]{40}", baris[3]), baris
assert baris[4] == "Signed-off-by: Tes <tes@contoh.id>", baris
assert len(baris) == 5, baris
assert "Hiji: gabung" not in pesan and "repo-a:" not in pesan
PYEOF
# verify hasil berpesan kosong tanpa flag lolos, strict juga
"$BIN" --verify "$TMP/hasil-kosong52" "$TMP/repo-a" "$TMP/repo-b" --json \
  > "$TMP/out52v.json" || gagal "verify hasil pesan kosong harusnya lolos"
grep -q '"ok":true' "$TMP/out52v.json" || gagal "verify pesan kosong json bukan ok"
"$BIN" --verify --strict "$TMP/hasil-kosong52" "$TMP/repo-a" "$TMP/repo-b" \
  > /dev/null || gagal "verify strict hasil pesan kosong harusnya lolos"
# pesan spasi saja dengan flag: commit mulai trailer Hiji-Source,
# ringkasan teks menyebut flag
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-kosong52-spasi" \
  --message "   " --allow-empty-message > "$TMP/out52spasi.txt" \
  || gagal "gabung pesan spasi diizinkan harusnya lolos"
git -C "$TMP/hasil-kosong52-spasi" log -1 --format=%B \
  | head -n 1 | grep -q '^Hiji-Source: repo-a ' \
  || gagal "commit pesan spasi tidak mulai trailer Hiji-Source"
grep -q -- "--allow-empty-message" "$TMP/out52spasi.txt" \
  || gagal "ringkasan gabung tidak menyebut --allow-empty-message"
# berkas pesan kosong dan spasi saja dengan flag
: > "$TMP/pesan-kosong52.txt"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-kosong52-berkas" \
  --message-file "$TMP/pesan-kosong52.txt" --allow-empty-message --json \
  > "$TMP/out52berkas.json" || gagal "gabung berkas pesan kosong diizinkan harusnya lolos"
python3 - "$TMP/out52berkas.json" "$TMP/pesan-kosong52.txt" <<'PYEOF' || gagal "json berkas pesan kosong salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["message"] == "" and d["message_file"] == sys.argv[2]
assert d["allow_empty_message"] is True
PYEOF
"$BIN" --verify "$TMP/hasil-kosong52-berkas" "$TMP/repo-a" "$TMP/repo-b" \
  > /dev/null || gagal "verify hasil berkas pesan kosong harusnya lolos"
printf '  \n\t\n' > "$TMP/pesan-spasi52.txt"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-kosong52-berkas-spasi" \
  --message-file "$TMP/pesan-spasi52.txt" --allow-empty-message \
  --dry-run --json > "$TMP/out52berkas-spasi.json" \
  || gagal "dry-run berkas pesan spasi diizinkan harusnya lolos"
grep -q '"message":"","message_file":' "$TMP/out52berkas-spasi.json" \
  || gagal "json berkas pesan spasi message bukan kosong"
grep -q '"allow_empty_message":true' "$TMP/out52berkas-spasi.json" \
  || gagal "json berkas pesan spasi allow bukan true"
[ ! -e "$TMP/hasil-kosong52-berkas-spasi" ] \
  || gagal "dry-run berkas pesan spasi menulis output"
# cleanup jadi kosong dengan flag + --log: blok Hiji-Log dan
# trailer tetap, komentar hilang, JSON message ""
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-kosong52-cleanup" \
  --cleanup strip --log=1 --allow-empty-message \
  --message "$(printf '# satu\n# dua\n')" --json \
  > "$TMP/out52cleanup.json" || gagal "gabung cleanup kosong diizinkan harusnya lolos"
python3 - "$TMP/out52cleanup.json" <<'PYEOF' || gagal "json cleanup kosong salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["message"] == "" and d["allow_empty_message"] is True
assert d["cleanup"] == "strip" and d["log"] == 1
PYEOF
git -C "$TMP/hasil-kosong52-cleanup" log -1 --format=%B > "$TMP/pesan52cleanup.txt"
head -n 1 "$TMP/pesan52cleanup.txt" | grep -qx 'Hiji-Log:' \
  || gagal "commit cleanup kosong tidak mulai blok Hiji-Log"
grep -q '^Hiji-Source: repo-a ' "$TMP/pesan52cleanup.txt" \
  || gagal "trailer hilang di commit cleanup kosong ber-log"
grep -q '# satu' "$TMP/pesan52cleanup.txt" \
  && gagal "komentar cleanup ikut masuk commit kosong"
"$BIN" --verify "$TMP/hasil-kosong52-cleanup" "$TMP/repo-a" "$TMP/repo-b" \
  > /dev/null || gagal "verify hasil cleanup kosong ber-log harusnya lolos"
# cleanup verbatim spasi saja dengan flag dinormalkan kosong di JSON
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-kosong52-verbatim" \
  --cleanup verbatim --allow-empty-message \
  --message "$(printf '   \n')" --dry-run --json \
  > "$TMP/out52verbatim.json" || gagal "dry-run verbatim spasi diizinkan harusnya lolos"
grep -q '"message":""' "$TMP/out52verbatim.json" \
  || gagal "json verbatim spasi message bukan kosong"
# tanpa --message/--message-file flag tidak memaksa kosong:
# pesan bawaan tetap, JSON message null allow true
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-kosong52-bawaan" \
  --allow-empty-message --json > "$TMP/out52bawaan.json" \
  || gagal "gabung flag saja pesan bawaan harusnya lolos"
python3 - "$TMP/out52bawaan.json" <<'PYEOF' || gagal "json flag saja salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["message"] is None and d["message_file"] is None
assert d["allow_empty_message"] is True
PYEOF
git -C "$TMP/hasil-kosong52-bawaan" log -1 --format=%s \
  | grep -q '^Hiji: gabung repo ' \
  || gagal "flag saja mengubah subjek bawaan"
# pesan berisi dengan flag tetap isi, tanpa flag allow false sejajar
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-kosong52-isi" \
  --message "judul tetap" --allow-empty-message --dry-run --json \
  > "$TMP/out52isi.json" || gagal "dry-run pesan berisi dengan flag harusnya lolos"
grep -q '"message":"judul tetap"' "$TMP/out52isi.json" \
  || gagal "json pesan berisi dengan flag salah"
grep -q '"allow_empty_message":true' "$TMP/out52isi.json" \
  || gagal "json pesan berisi allow bukan true"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-tanpa-kosong52" \
  --dry-run --json > "$TMP/out52tanpa-dry.json" \
  || gagal "dry-run tanpa flag kosong harusnya lolos"
grep -q '"allow_empty_message":false' "$TMP/out52tanpa-dry.json" \
  || gagal "tanpa flag allow dry-run bukan false"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-tanpa-kosong52" \
  --json > "$TMP/out52tanpa.json" \
  || gagal "gabung tanpa flag kosong harusnya lolos"
grep -q '"allow_empty_message":false' "$TMP/out52tanpa.json" \
  || gagal "tanpa flag allow gabung bukan false"
# tanpa flag perilaku lama persis: kosong/spasi/berkas kosong/
# cleanup kosong ditolak sebelum menulis
kosong_tanpa52() {
  kode52="$1"; shift
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-kosong52-buruk" \
    "$@" --json > "$TMP/out52buruk.json" 2>/dev/null \
    && gagal "pesan kosong tanpa flag [$*] harusnya gagal"
  grep -q "\"code\":\"$kode52\"" "$TMP/out52buruk.json" \
    || gagal "pesan kosong tanpa flag [$*] tidak berkode $kode52"
  [ ! -e "$TMP/hasil-kosong52-buruk" ] \
    || gagal "pesan kosong tanpa flag [$*] menulis output"
}
kosong_tanpa52 invalid_message --message ""
kosong_tanpa52 invalid_message --message "   "
kosong_tanpa52 invalid_message_file --message-file "$TMP/pesan-kosong52.txt"
kosong_tanpa52 invalid_message --cleanup strip \
  --message "$(printf '# satu\n# dua\n')"
# bentuk salah: bernilai/berulang/bareng verify
# invalid_allow_empty_message sebelum menulis/memeriksa
kosong_bentuk52() {
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-kosong52-bentuk" \
    "$@" --json > "$TMP/out52bentuk.json" 2>/dev/null \
    && gagal "bentuk --allow-empty-message salah [$*] harusnya gagal"
  grep -q '"code":"invalid_allow_empty_message"' "$TMP/out52bentuk.json" \
    || gagal "bentuk salah [$*] tidak berkode invalid_allow_empty_message"
  [ ! -e "$TMP/hasil-kosong52-bentuk" ] \
    || gagal "bentuk salah [$*] menulis output"
}
kosong_bentuk52 --message "" --allow-empty-message=true
kosong_bentuk52 --message "" --allow-empty-message --allow-empty-message
"$BIN" --verify "$TMP/hasil-kosong52" "$TMP/repo-a" "$TMP/repo-b" \
  --allow-empty-message --json > "$TMP/out52vburuk.json" 2>/dev/null \
  && gagal "verify bareng --allow-empty-message harusnya gagal"
grep -q '"code":"invalid_allow_empty_message"' "$TMP/out52vburuk.json" \
  || gagal "verify bareng flag kosong tidak berkode invalid_allow_empty_message"
"$BIN" --verify "$TMP/hasil-kosong52-hilang" "$TMP/repo-a" "$TMP/repo-b" \
  --allow-empty-message --json > "$TMP/out52vburuk2.json" 2>/dev/null \
  && gagal "verify output hilang bareng flag kosong harusnya gagal"
grep -q '"code":"invalid_allow_empty_message"' "$TMP/out52vburuk2.json" \
  || gagal "verify bareng flag kosong tidak ditolak sebelum memeriksa output"
# trailer palsu dan karakter kontrol tetap ditolak walau flag ada;
# berkas tidak ada tetap kode lama invalid_message_file
kosong_tetap52() {
  kode52="$1"; shift
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-kosong52-tetap" \
    "$@" --allow-empty-message --json \
    > "$TMP/out52tetap.json" 2>/dev/null \
    && gagal "pesan rusak dengan flag [$*] harusnya gagal"
  grep -q "\"code\":\"$kode52\"" "$TMP/out52tetap.json" \
    || gagal "pesan rusak dengan flag [$*] tidak berkode $kode52"
  [ ! -e "$TMP/hasil-kosong52-tetap" ] \
    || gagal "pesan rusak dengan flag [$*] menulis output"
}
kosong_tetap52 invalid_message \
  --message "$(printf 'judul\n\nHiji-Source: a main abc\n')"
kosong_tetap52 invalid_message --message "$(printf 'judul\a')"
printf 'judul\n\nHiji-Source: a main abc\n' > "$TMP/pesan-palsu52.txt"
kosong_tetap52 invalid_message_file --message-file "$TMP/pesan-palsu52.txt"
printf 'judul\a\n' > "$TMP/pesan-kontrol52.txt"
kosong_tetap52 invalid_message_file --message-file "$TMP/pesan-kontrol52.txt"
kosong_tetap52 invalid_message_file \
  --message-file "$TMP/tidak-ada-pesan52.txt"
[ "$(cd "$TMP/repo-a" && git status --porcelain | wc -l)" -eq 0 ] \
  || gagal "repo A berubah sesudah tes allow-empty-message"
[ "$(cd "$TMP/repo-b" && git status --porcelain | wc -l)" -eq 0 ] \
  || gagal "repo B berubah sesudah tes allow-empty-message"

# 53. --edit/-e: editor pesan commit gabungan seperti
# git commit --edit. Editor dipilih GIT_EDITOR,
# core.editor, VISUAL, EDITOR, vi/notepad, lewat shell
# (argumen seperti --wait jalan), isi awal --message
# atau pesan bawaan plus komentar # yang dibuang
# kecuali verbatim, hasil divalidasi persis --message
# (kosong invalid_message kecuali allow-empty, trailer
# palsu invalid_message), cleanup sesudah edit, blok
# otomatis/trailer sesudahnya, dry-run tidak membuka
# editor, JSON edit sejajar, bentuk salah invalid_edit,
# editor gagal edit_failed tanpa output.
grep -q -- "--edit" "$TMP/help.txt" \
  || gagal "help tidak menyebut --edit"
# editor palsu: ubah pesan + berisik di stdout (stdout
# hiji harus tetap JSON murni), salin isi awal ke
# marker, gagal, hapus berkas, kosongkan, trailer
# palsu, CRLF, dan tulis isi dari env ISI53
cat > "$TMP/editor53-ubah.sh" <<'EOF'
#!/bin/sh
for f; do :; done
printf 'Pesan hasil edit # tetap\n\nBadan edit.\n# komentar user\n' > "$f"
echo "EDITOR STDOUT NOISE"
EOF
cat > "$TMP/editor53-salin.sh" <<'EOF'
#!/bin/sh
for f; do :; done
cp "$f" "${MARKER53:?}"
EOF
cat > "$TMP/editor53-gagal.sh" <<'EOF'
#!/bin/sh
touch "${MARKER53:?}"
exit 3
EOF
cat > "$TMP/editor53-hapus.sh" <<'EOF'
#!/bin/sh
for f; do :; done
rm "$f"
EOF
cat > "$TMP/editor53-kosong.sh" <<'EOF'
#!/bin/sh
for f; do :; done
: > "$f"
EOF
cat > "$TMP/editor53-palsu.sh" <<'EOF'
#!/bin/sh
for f; do :; done
printf 'judul\n\nHiji-Source: repo-a main abc1234\n' > "$f"
EOF
cat > "$TMP/editor53-crlf.sh" <<'EOF'
#!/bin/sh
for f; do :; done
printf 'Judul CRLF\r\n\r\nBadan CRLF\r\n' > "$f"
EOF
cat > "$TMP/editor53-tulis.sh" <<'EOF'
#!/bin/sh
for f; do :; done
printf '%s' "${ISI53:-}" > "$f"
EOF
cat > "$TMP/editor53-nonutf8.sh" <<'EOF'
#!/bin/sh
for f; do :; done
printf '\377\376\n' > "$f"
EOF
chmod +x "$TMP"/editor53-*.sh
# contoh README apa adanya (editor true = tidak diubah),
# tiap bentuk dari keadaan bersih
mkdir -p "$TMP/contoh53"
cp -r "$TMP/repo-a" "$TMP/repo-b" "$TMP/contoh53/"
cd "$TMP/contoh53"
GIT_EDITOR=true "$BIN" ./repo-a ./repo-b ./merged --edit \
  > "$TMP/out53contoh1.txt" || gagal "contoh README --edit harusnya lolos"
git -C ./merged log -1 --format=%s | grep -q '^Hiji: gabung repo repo-a dan repo-b$' \
  || gagal "contoh README editor tidak diubah subjek bawaan berubah"
grep -q -- "--edit" "$TMP/out53contoh1.txt" \
  || gagal "ringkasan gabung tidak menyebut --edit"
rm -rf ./merged
GIT_EDITOR=true "$BIN" ./repo-a ./repo-b --output ./merged \
  --message "Merge for the release" --edit --json \
  > "$TMP/out53contoh2.json" || gagal "contoh README --message --edit --json harusnya lolos"
python3 - "$TMP/out53contoh2.json" <<'PYEOF' || gagal "json contoh README --edit salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and d["edit"] is True
assert d["message"] == "Merge for the release"
PYEOF
"$BIN" --verify ./merged ./repo-a ./repo-b --json \
  > "$TMP/out53contohv.json" || gagal "contoh README verify hasil edit harusnya lolos"
grep -q '"ok":true' "$TMP/out53contohv.json" \
  || gagal "verify contoh README json bukan ok"
cd "$TMP"
# gabung utama: editor berargumen lewat shell mengubah
# pesan, komentar # dibuang, # tengah baris sah, blok
# --log/trailer/co-author/signoff/Hiji-Source sesudahnya,
# stdout JSON murni walau editor berisik
GIT_EDITOR="$TMP/editor53-ubah.sh --wait" "$BIN" \
  "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-edit53" \
  --edit --message "draf awal" --log=1 \
  --trailer "Rilis=0.42.0" \
  --co-author "Sinta <sinta@example.com>" \
  --signoff="Tes <tes@contoh.id>" --json \
  > "$TMP/out53.json" 2> "$TMP/err53.txt" \
  || gagal "gabung --edit editor palsu harusnya lolos"
python3 - "$TMP/out53.json" <<'PYEOF' || gagal "json gabung --edit salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and d["edit"] is True
assert d["message"] == "Pesan hasil edit # tetap\n\nBadan edit.", d["message"]
assert d["message_file"] is None and d["allow_empty_message"] is False
PYEOF
grep -q "EDITOR STDOUT NOISE" "$TMP/out53.json" \
  && gagal "stdout editor mencemari JSON hiji"
git -C "$TMP/hasil-edit53" log -1 --format=%B > "$TMP/pesan53.txt"
head -n 1 "$TMP/pesan53.txt" | grep -qx 'Pesan hasil edit # tetap' \
  || gagal "subjek hasil edit salah"
grep -q '^Badan edit\.$' "$TMP/pesan53.txt" \
  || gagal "badan hasil edit hilang"
grep -q '# komentar user' "$TMP/pesan53.txt" \
  && gagal "komentar # hasil edit ikut masuk commit"
grep -q '^Hiji-Log:$' "$TMP/pesan53.txt" \
  || gagal "blok Hiji-Log hilang sesudah edit"
grep -q '^Rilis: 0.42.0$' "$TMP/pesan53.txt" \
  || gagal "trailer kustom hilang sesudah edit"
grep -q '^Co-authored-by: Sinta <sinta@example.com>$' "$TMP/pesan53.txt" \
  || gagal "co-author hilang sesudah edit"
grep -q '^Signed-off-by: Tes <tes@contoh.id>$' "$TMP/pesan53.txt" \
  || gagal "signoff hilang sesudah edit"
grep -q '^Hiji-Source: repo-a main ' "$TMP/pesan53.txt" \
  || gagal "trailer Hiji-Source hilang sesudah edit"
"$BIN" --verify "$TMP/hasil-edit53" "$TMP/repo-a" "$TMP/repo-b" \
  > /dev/null || gagal "verify hasil edit harusnya lolos"
# bentuk pendek -e
GIT_EDITOR="$TMP/editor53-ubah.sh" "$BIN" \
  "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-edit53-pendek" -e \
  > "$TMP/out53pendek.txt" || gagal "gabung -e harusnya lolos"
git -C "$TMP/hasil-edit53-pendek" log -1 --format=%s \
  | grep -qx 'Pesan hasil edit # tetap' \
  || gagal "subjek hasil -e salah"
# isi awal dari --message dan dari pesan bawaan,
# editor tidak mengubah = pesan awal dipakai
MARKER53="$TMP/awal53-draf.txt" GIT_EDITOR="$TMP/editor53-salin.sh" \
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-edit53-draf" \
  --edit --message "draf dari message" --json \
  > "$TMP/out53draf.json" || gagal "gabung --edit isi awal draf harusnya lolos"
head -n 1 "$TMP/awal53-draf.txt" | grep -qx 'draf dari message' \
  || gagal "isi awal editor bukan --message"
grep -q '^# Edit the merge commit message' "$TMP/awal53-draf.txt" \
  || gagal "isi awal editor tanpa komentar petunjuk"
git -C "$TMP/hasil-edit53-draf" log -1 --format=%s \
  | grep -qx 'draf dari message' \
  || gagal "editor tidak mengubah pesan awal tidak dipakai"
grep -q '# Edit the merge' "$TMP/out53draf.json" \
  && gagal "komentar petunjuk masuk JSON message"
MARKER53="$TMP/awal53-bawaan.txt" GIT_EDITOR="$TMP/editor53-salin.sh" \
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-edit53-bawaan" \
  --edit --json > "$TMP/out53bawaan.json" \
  || gagal "gabung --edit pesan bawaan harusnya lolos"
head -n 1 "$TMP/awal53-bawaan.txt" \
  | grep -qx 'Hiji: gabung repo repo-a dan repo-b' \
  || gagal "isi awal editor bukan pesan bawaan"
python3 - "$TMP/out53bawaan.json" <<'PYEOF' || gagal "json edit pesan bawaan salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["edit"] is True
assert d["message"] == "Hiji: gabung repo repo-a dan repo-b", d["message"]
PYEOF
# draf --message kosong diisi di editor
GIT_EDITOR="$TMP/editor53-ubah.sh" "$BIN" \
  "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-edit53-kosongdraf" \
  --edit --message "" > /dev/null \
  || gagal "draf kosong diisi editor harusnya lolos"
git -C "$TMP/hasil-edit53-kosongdraf" log -1 --format=%s \
  | grep -qx 'Pesan hasil edit # tetap' \
  || gagal "draf kosong hasil edit salah"
# CRLF dari editor dinormalkan LF
GIT_EDITOR="$TMP/editor53-crlf.sh" "$BIN" \
  "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-edit53-crlf" --edit \
  > /dev/null || gagal "gabung --edit CRLF harusnya lolos"
git -C "$TMP/hasil-edit53-crlf" log -1 --format=%B > "$TMP/pesan53crlf.txt"
grep -q "$(printf '\r')" "$TMP/pesan53crlf.txt" \
  && gagal "CRLF hasil edit tidak dinormalkan"
head -n 1 "$TMP/pesan53crlf.txt" | grep -qx 'Judul CRLF' \
  || gagal "subjek CRLF hasil edit salah"
# cleanup sesudah edit: verbatim mempertahankan
# komentar, whitespace merapikan dan komentar petunjuk
# tetap dibuang, scissors memotong bawah garis
ISI53="$(printf 'judul verbatim\n# komentar verbatim\n')" \
  GIT_EDITOR="$TMP/editor53-tulis.sh" "$BIN" \
  "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-edit53-verbatim" \
  --edit --cleanup verbatim > /dev/null \
  || gagal "gabung --edit verbatim harusnya lolos"
git -C "$TMP/hasil-edit53-verbatim" log -1 --format=%B \
  | grep -qx '# komentar verbatim' \
  || gagal "verbatim hasil edit tidak mempertahankan komentar"
ISI53="$(printf 'judul whitespace   \n\n\n# komentar\nisi   \n')" \
  GIT_EDITOR="$TMP/editor53-tulis.sh" "$BIN" \
  "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-edit53-whitespace" \
  --edit --cleanup whitespace --json \
  > "$TMP/out53whitespace.json" \
  || gagal "gabung --edit whitespace harusnya lolos"
python3 - "$TMP/out53whitespace.json" <<'PYEOF' || gagal "json edit whitespace salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["edit"] is True and d["cleanup"] == "whitespace"
assert d["message"] == "judul whitespace\n\nisi\n", repr(d["message"])
PYEOF
ISI53="$(printf 'judul scissors\n# ------------------------ >8 ------------------------\nisi bawah\n')" \
  GIT_EDITOR="$TMP/editor53-tulis.sh" "$BIN" \
  "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-edit53-scissors" \
  --edit --cleanup scissors > /dev/null \
  || gagal "gabung --edit scissors harusnya lolos"
git -C "$TMP/hasil-edit53-scissors" log -1 --format=%B > "$TMP/pesan53scissors.txt"
grep -q 'isi bawah' "$TMP/pesan53scissors.txt" \
  && gagal "scissors hasil edit isi bawah ikut masuk"
head -n 1 "$TMP/pesan53scissors.txt" | grep -qx 'judul scissors' \
  || gagal "subjek scissors hasil edit salah"
# pilihan editor: GIT_EDITOR > core.editor > VISUAL >
# EDITOR, config global diisolasi
for nama53 in git core visual editor; do
  cat > "$TMP/editor53-pilih-$nama53.sh" <<EOF
#!/bin/sh
for f; do :; done
printf 'editor terpilih $nama53\n' > "\$f"
EOF
  chmod +x "$TMP/editor53-pilih-$nama53.sh"
done
git config --file "$TMP/gitconfig53" core.editor "$TMP/editor53-pilih-core.sh"
: > "$TMP/gitconfig53-kosong"
GIT_CONFIG_GLOBAL="$TMP/gitconfig53" GIT_CONFIG_SYSTEM=/dev/null \
  GIT_EDITOR="$TMP/editor53-pilih-git.sh" \
  VISUAL="$TMP/editor53-pilih-visual.sh" \
  EDITOR="$TMP/editor53-pilih-editor.sh" \
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-edit53-pilih-git" \
  --edit > /dev/null || gagal "pilihan GIT_EDITOR harusnya lolos"
git -C "$TMP/hasil-edit53-pilih-git" log -1 --format=%s \
  | grep -qx 'editor terpilih git' || gagal "GIT_EDITOR tidak menang"
env -u GIT_EDITOR GIT_CONFIG_GLOBAL="$TMP/gitconfig53" \
  GIT_CONFIG_SYSTEM=/dev/null \
  VISUAL="$TMP/editor53-pilih-visual.sh" \
  EDITOR="$TMP/editor53-pilih-editor.sh" \
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-edit53-pilih-core" \
  --edit > /dev/null || gagal "pilihan core.editor harusnya lolos"
git -C "$TMP/hasil-edit53-pilih-core" log -1 --format=%s \
  | grep -qx 'editor terpilih core' || gagal "core.editor tidak menang atas VISUAL"
env -u GIT_EDITOR GIT_CONFIG_GLOBAL="$TMP/gitconfig53-kosong" \
  GIT_CONFIG_SYSTEM=/dev/null \
  VISUAL="$TMP/editor53-pilih-visual.sh" \
  EDITOR="$TMP/editor53-pilih-editor.sh" \
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-edit53-pilih-visual" \
  --edit > /dev/null || gagal "pilihan VISUAL harusnya lolos"
git -C "$TMP/hasil-edit53-pilih-visual" log -1 --format=%s \
  | grep -qx 'editor terpilih visual' || gagal "VISUAL tidak menang atas EDITOR"
env -u GIT_EDITOR -u VISUAL GIT_CONFIG_GLOBAL="$TMP/gitconfig53-kosong" \
  GIT_CONFIG_SYSTEM=/dev/null \
  EDITOR="$TMP/editor53-pilih-editor.sh" \
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-edit53-pilih-editor" \
  --edit > /dev/null || gagal "pilihan EDITOR harusnya lolos"
git -C "$TMP/hasil-edit53-pilih-editor" log -1 --format=%s \
  | grep -qx 'editor terpilih editor' || gagal "EDITOR tidak kepakai"
# dry-run tidak membuka editor: editor yang akan gagal
# dan menandai marker tidak dipanggil, niat tercatat
rm -f "$TMP/marker53-dry.txt"
MARKER53="$TMP/marker53-dry.txt" GIT_EDITOR="$TMP/editor53-gagal.sh" \
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-edit53-dry" \
  --edit --message "draf dry" --dry-run --json \
  > "$TMP/out53dry.json" || gagal "dry-run --edit harusnya lolos"
[ ! -e "$TMP/marker53-dry.txt" ] || gagal "dry-run membuka editor"
[ ! -e "$TMP/hasil-edit53-dry" ] || gagal "dry-run --edit menulis output"
python3 - "$TMP/out53dry.json" <<'PYEOF' || gagal "json dry-run --edit salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and d["dry_run"] is True and d["edit"] is True
assert d["message"] == "draf dry"
PYEOF
MARKER53="$TMP/marker53-dry.txt" GIT_EDITOR="$TMP/editor53-gagal.sh" \
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-edit53-dry" \
  --edit --dry-run --json > "$TMP/out53dry2.json" \
  || gagal "dry-run --edit tanpa message harusnya lolos"
python3 - "$TMP/out53dry2.json" <<'PYEOF' || gagal "json dry-run --edit tanpa message salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["edit"] is True and d["message"] is None
PYEOF
[ ! -e "$TMP/marker53-dry.txt" ] || gagal "dry-run tanpa message membuka editor"
GIT_EDITOR="$TMP/editor53-gagal.sh" MARKER53="$TMP/marker53-dry.txt" \
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-edit53-dry" \
  --edit --dry-run > "$TMP/out53dry.txt" \
  || gagal "dry-run teks --edit harusnya lolos"
grep -q "edit: yes" "$TMP/out53dry.txt" \
  || gagal "dry-run teks tidak menyebut edit"
# output sudah berisi: editor tidak dibuka sama sekali
mkdir -p "$TMP/hasil-edit53-penuh" && echo "jangan hilang" > "$TMP/hasil-edit53-penuh/lama.txt"
rm -f "$TMP/marker53-penuh.txt"
MARKER53="$TMP/marker53-penuh.txt" GIT_EDITOR="$TMP/editor53-gagal.sh" \
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-edit53-penuh" \
  --edit --json > "$TMP/out53penuh.json" 2>/dev/null \
  && gagal "output penuh bareng --edit harusnya gagal"
grep -q '"code":"output_not_empty"' "$TMP/out53penuh.json" \
  || gagal "output penuh bareng --edit tidak berkode output_not_empty"
[ ! -e "$TMP/marker53-penuh.txt" ] || gagal "output penuh membuka editor"
[ "$(cat "$TMP/hasil-edit53-penuh/lama.txt")" = "jangan hilang" ] \
  || gagal "isi lama output berubah bareng --edit"
# tanpa flag edit false sejajar dry-run/gabung
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-tanpa-edit53" \
  --dry-run --json > "$TMP/out53tanpa-dry.json" \
  || gagal "dry-run tanpa --edit harusnya lolos"
grep -q '"edit":false' "$TMP/out53tanpa-dry.json" \
  || gagal "tanpa flag edit dry-run bukan false"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-tanpa-edit53" \
  --json > "$TMP/out53tanpa.json" \
  || gagal "gabung tanpa --edit harusnya lolos"
grep -q '"edit":false' "$TMP/out53tanpa.json" \
  || gagal "tanpa flag edit gabung bukan false"
# hasil edit kosong: ditolak invalid_message tanpa
# flag kosong, diterima dengan --allow-empty-message
GIT_EDITOR="$TMP/editor53-kosong.sh" "$BIN" \
  "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-edit53-kosong" \
  --edit --json > "$TMP/out53kosong.json" 2>/dev/null \
  && gagal "hasil edit kosong harusnya gagal"
grep -q '"code":"invalid_message"' "$TMP/out53kosong.json" \
  || gagal "hasil edit kosong tidak berkode invalid_message"
[ ! -e "$TMP/hasil-edit53-kosong" ] \
  || gagal "hasil edit kosong menulis output"
GIT_EDITOR="$TMP/editor53-kosong.sh" "$BIN" \
  "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-edit53-kosong" \
  --edit --allow-empty-message --json \
  > "$TMP/out53kosong-ok.json" \
  || gagal "hasil edit kosong dengan allow-empty harusnya lolos"
python3 - "$TMP/out53kosong-ok.json" <<'PYEOF' || gagal "json edit kosong allow salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["edit"] is True and d["allow_empty_message"] is True
assert d["message"] == ""
PYEOF
git -C "$TMP/hasil-edit53-kosong" log -1 --format=%B \
  | head -n 1 | grep -q '^Hiji-Source: repo-a ' \
  || gagal "commit edit kosong tidak mulai trailer Hiji-Source"
"$BIN" --verify "$TMP/hasil-edit53-kosong" "$TMP/repo-a" "$TMP/repo-b" \
  > /dev/null || gagal "verify hasil edit kosong harusnya lolos"
# trailer palsu hasil edit ditolak invalid_message,
# bukan dibuang diam-diam, tanpa output
GIT_EDITOR="$TMP/editor53-palsu.sh" "$BIN" \
  "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-edit53-palsu" \
  --edit --json > "$TMP/out53palsu.json" 2>/dev/null \
  && gagal "trailer palsu hasil edit harusnya gagal"
grep -q '"code":"invalid_message"' "$TMP/out53palsu.json" \
  || gagal "trailer palsu hasil edit tidak berkode invalid_message"
[ ! -e "$TMP/hasil-edit53-palsu" ] \
  || gagal "trailer palsu hasil edit menulis output"
# editor gagal/tidak ditemukan/menghapus berkas:
# edit_failed, output tidak dibuat, sumber utuh
edit_gagal53() {
  GIT_EDITOR="$1" MARKER53="$TMP/marker53-gagal.txt" "$BIN" \
    "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-edit53-gagal" \
    --edit --json > "$TMP/out53gagal.json" 2>/dev/null \
    && gagal "editor gagal [$1] harusnya gagal"
  grep -q '"code":"edit_failed"' "$TMP/out53gagal.json" \
    || gagal "editor gagal [$1] tidak berkode edit_failed"
  [ ! -e "$TMP/hasil-edit53-gagal" ] \
    || gagal "editor gagal [$1] meninggalkan output"
}
edit_gagal53 "$TMP/editor53-gagal.sh"
edit_gagal53 "$TMP/tidak-ada-editor53"
edit_gagal53 "$TMP/editor53-hapus.sh"
edit_gagal53 "$TMP/editor53-nonutf8.sh"
# bentuk salah: bernilai/berulang/bareng verify/
# message-file invalid_edit sebelum menulis
edit_bentuk53() {
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-edit53-bentuk" \
    "$@" --json > "$TMP/out53bentuk.json" 2>/dev/null \
    && gagal "bentuk --edit salah [$*] harusnya gagal"
  grep -q '"code":"invalid_edit"' "$TMP/out53bentuk.json" \
    || gagal "bentuk salah [$*] tidak berkode invalid_edit"
  [ ! -e "$TMP/hasil-edit53-bentuk" ] \
    || gagal "bentuk salah [$*] menulis output"
}
edit_bentuk53 --edit=true
edit_bentuk53 -etrue
edit_bentuk53 --edit --edit
edit_bentuk53 -e --edit
printf 'pesan berkas\n' > "$TMP/pesan53.txt"
edit_bentuk53 --edit --message-file "$TMP/pesan53.txt"
"$BIN" --verify "$TMP/hasil-edit53" "$TMP/repo-a" "$TMP/repo-b" \
  --edit --json > "$TMP/out53vburuk.json" 2>/dev/null \
  && gagal "verify bareng --edit harusnya gagal"
grep -q '"code":"invalid_edit"' "$TMP/out53vburuk.json" \
  || gagal "verify bareng --edit tidak berkode invalid_edit"
"$BIN" --verify "$TMP/hasil-edit53-hilang" "$TMP/repo-a" "$TMP/repo-b" \
  --edit --json > "$TMP/out53vburuk2.json" 2>/dev/null \
  && gagal "verify output hilang bareng --edit harusnya gagal"
grep -q '"code":"invalid_edit"' "$TMP/out53vburuk2.json" \
  || gagal "verify bareng --edit tidak ditolak sebelum memeriksa output"
[ "$(cd "$TMP/repo-a" && git status --porcelain | wc -l)" -eq 0 ] \
  || gagal "repo A berubah sesudah tes edit"
[ "$(cd "$TMP/repo-b" && git status --porcelain | wc -l)" -eq 0 ] \
  || gagal "repo B berubah sesudah tes edit"

# 54. --message-template (run 28 Des 09.01, Poseidon/Mani/Horus)
printf 'Gabung dari template {{nama}}\n\nIsi template tetap.\n' > "$TMP/template54.txt"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-template54" \
  --message-template "$TMP/template54.txt" --json > "$TMP/out54.json" \
  || gagal "gabung --message-template gagal"
grep -q '"message_template":"'"$TMP"'/template54.txt"' "$TMP/out54.json" \
  || gagal "json message_template bukan path argumen"
grep -q '"message":"Gabung dari template {{nama}}' "$TMP/out54.json" \
  || gagal "json message bukan isi template"
git -C "$TMP/hasil-template54" log -1 --format=%B | grep -q 'Gabung dari template {{nama}}' \
  || gagal "isi template/placeholder tidak terbaca di commit"
"$BIN" --verify "$TMP/hasil-template54" "$TMP/repo-a" "$TMP/repo-b" --json \
  > "$TMP/out54v.json" || gagal "verify hasil template gagal"
# bentuk sama-dengan + dry-run membaca berkas
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-template54-dry" \
  --message-template="$TMP/template54.txt" --dry-run --json > "$TMP/out54dry.json" \
  || gagal "dry-run --message-template= gagal"
[ ! -e "$TMP/hasil-template54-dry" ] || gagal "dry-run template menulis output"
grep -q '"message_template":' "$TMP/out54dry.json" || gagal "dry-run json tanpa message_template"
# bareng --edit: template jadi isi awal editor
printf '#!/bin/sh\nprintf "Hasil edit template\\n" > "$1"\n' > "$TMP/editor54.sh"
chmod +x "$TMP/editor54.sh"
GIT_EDITOR="$TMP/editor54.sh" "$BIN" "$TMP/repo-a" "$TMP/repo-b" \
  "$TMP/hasil-template54-edit" --message-template "$TMP/template54.txt" --edit --json \
  > "$TMP/out54edit.json" || gagal "gabung template+edit gagal"
git -C "$TMP/hasil-template54-edit" log -1 --format=%B | grep -q 'Hasil edit template' \
  || gagal "hasil edit template tidak terbaca di commit"
# template kosong sebagai draf editor boleh
: > "$TMP/template54-kosong.txt"
GIT_EDITOR="$TMP/editor54.sh" "$BIN" "$TMP/repo-a" "$TMP/repo-b" \
  "$TMP/hasil-template54-kosong-edit" --message-template "$TMP/template54-kosong.txt" \
  --edit > /dev/null || gagal "template kosong+edit harusnya boleh"
template54_buruk() {
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-template54-buruk" \
    "$@" --json > "$TMP/out54buruk.json" 2>/dev/null \
    && gagal "bentuk --message-template salah [$*] harusnya gagal"
  grep -q '"code":"invalid_message_template"' "$TMP/out54buruk.json" \
    || gagal "bentuk salah [$*] tidak berkode invalid_message_template"
  [ ! -e "$TMP/hasil-template54-buruk" ] \
    || gagal "bentuk salah [$*] menulis output"
}
template54_buruk --message-template "$TMP/template54.txt" --message "lain"
template54_buruk --message-template "$TMP/template54.txt" --message-file "$TMP/pesan53.txt"
template54_buruk --message-template "$TMP/template54.txt" --message-template "$TMP/template54.txt"
template54_buruk --message-template=
template54_buruk --message-template "$TMP/tidak-ada54.txt"
template54_buruk --message-template "$TMP/template54-kosong.txt"
template54_buruk --message-template "$TMP"
printf 'bukan utf8 \xff\xfe\n' > "$TMP/template54-rusak.txt"
template54_buruk --message-template "$TMP/template54-rusak.txt"
printf 'Judul\n\nHiji-Source: palsu main abc\n' > "$TMP/template54-palsu.txt"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-template54-palsu" \
  --message-template "$TMP/template54-palsu.txt" --json > "$TMP/out54palsu.json" 2>/dev/null \
  && gagal "template trailer palsu harusnya gagal"
grep -q '"code":"invalid_message"' "$TMP/out54palsu.json" \
  || gagal "template trailer palsu tidak berkode invalid_message"
[ ! -e "$TMP/hasil-template54-palsu" ] || gagal "template trailer palsu menulis output"
"$BIN" --verify "$TMP/hasil-template54" "$TMP/repo-a" "$TMP/repo-b" \
  --message-template "$TMP/template54.txt" --json > "$TMP/out54vburuk.json" 2>/dev/null \
  && gagal "verify bareng --message-template harusnya gagal"
grep -q '"code":"invalid_message_template"' "$TMP/out54vburuk.json" \
  || gagal "verify bareng template tidak berkode invalid_message_template"

# 55. --quiet/-q (run 28 Des 10.01, Artemis/Ran/Tefnut, kontrak Aegir)
# gabung quiet: stdout 0 byte, exit 0, hasil terbentuk, verify lolos
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-quiet55" --quiet \
  > "$TMP/out55.txt" 2> "$TMP/err55.txt" || gagal "gabung --quiet gagal"
[ ! -s "$TMP/out55.txt" ] || gagal "gabung --quiet stdout tidak kosong"
[ ! -s "$TMP/err55.txt" ] || gagal "gabung --quiet stderr tidak kosong"
[ -d "$TMP/hasil-quiet55/.git" ] || gagal "gabung --quiet tidak membentuk hasil"
"$BIN" --verify "$TMP/hasil-quiet55" "$TMP/repo-a" "$TMP/repo-b" -q \
  > "$TMP/out55v.txt" 2>/dev/null || gagal "verify -q gagal"
[ ! -s "$TMP/out55v.txt" ] || gagal "verify -q stdout tidak kosong"
# dry-run quiet: diam, tidak menulis
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-quiet55-dry" --dry-run -q \
  > "$TMP/out55dry.txt" 2>/dev/null || gagal "dry-run -q gagal"
[ ! -s "$TMP/out55dry.txt" ] || gagal "dry-run -q stdout tidak kosong"
[ ! -e "$TMP/hasil-quiet55-dry" ] || gagal "dry-run -q menulis output"
# tanpa flag keluaran lama tetap ada
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-quiet55-dry2" --dry-run \
  > "$TMP/out55dry2.txt" 2>/dev/null || gagal "dry-run biasa gagal"
[ -s "$TMP/out55dry2.txt" ] || gagal "dry-run tanpa quiet harus tetap mencetak rencana"
# error tidak ditekan: gabung gagal quiet, stderr ada, exit non-nol
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-quiet55" --quiet \
  > "$TMP/out55gagal.txt" 2> "$TMP/err55gagal.txt" \
  && gagal "gabung quiet ke output berisi harusnya gagal"
[ ! -s "$TMP/out55gagal.txt" ] || gagal "gabung quiet gagal stdout tidak kosong"
[ -s "$TMP/err55gagal.txt" ] || gagal "gabung quiet gagal error tertelan"
# verify gagal quiet: failures tetap tampil di stderr
mkdir -p "$TMP/hasil-quiet55-bukan"
"$BIN" --verify "$TMP/hasil-quiet55-bukan" "$TMP/repo-a" "$TMP/repo-b" --quiet \
  > "$TMP/out55vgagal.txt" 2> "$TMP/err55vgagal.txt" \
  && gagal "verify quiet hasil bukan gabungan harusnya gagal"
[ -s "$TMP/err55vgagal.txt" ] || gagal "verify quiet gagal error tertelan"
# bentuk salah: invalid_quiet sebelum menulis (json murni di stdout)
quiet55_buruk() {
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-quiet55-buruk" \
    "$@" --json > "$TMP/out55buruk.json" 2> "$TMP/err55buruk.txt" \
    && gagal "bentuk --quiet salah [$*] harusnya gagal"
  grep -q '"code":"invalid_quiet"' "$TMP/out55buruk.json" \
    || gagal "bentuk salah [$*] tidak berkode invalid_quiet"
  [ ! -s "$TMP/err55buruk.txt" ] || gagal "bentuk salah [$*] stderr tidak kosong bareng json"
  [ ! -e "$TMP/hasil-quiet55-buruk" ] || gagal "bentuk salah [$*] menulis output"
}
quiet55_buruk --quiet=true
quiet55_buruk --quiet=false
quiet55_buruk -qtrue
quiet55_buruk -q --quiet
quiet55_buruk --quiet --quiet
# bareng json bentuk benar: invalid_quiet_json
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-quiet55-buruk" --quiet --json \
  > "$TMP/out55json.json" 2> "$TMP/err55json.txt" \
  && gagal "--quiet bareng --json harusnya gagal"
grep -q '"code":"invalid_quiet_json"' "$TMP/out55json.json" \
  || gagal "--quiet bareng --json tidak berkode invalid_quiet_json"
[ ! -s "$TMP/err55json.txt" ] || gagal "--quiet bareng --json stderr tidak kosong"
[ ! -e "$TMP/hasil-quiet55-buruk" ] || gagal "--quiet bareng --json menulis output"
# tanpa json bentuk salah: stdout kosong, error manusia di stderr
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-quiet55-buruk" --quiet=true \
  > "$TMP/out55polos.txt" 2> "$TMP/err55polos.txt" \
  && gagal "--quiet=true tanpa json harusnya gagal"
[ ! -s "$TMP/out55polos.txt" ] || gagal "--quiet=true stdout tidak kosong"
[ -s "$TMP/err55polos.txt" ] || gagal "--quiet=true error manusia tertelan"
[ "$(cd "$TMP/repo-a" && git status --porcelain | wc -l)" -eq 0 ] \
  || gagal "repo A berubah sesudah tes quiet"
[ "$(cd "$TMP/repo-b" && git status --porcelain | wc -l)" -eq 0 ] \
  || gagal "repo B berubah sesudah tes quiet"

# 56. --verbose/-v (run 28 Des 11.01, kontrak Aegir/Ra/Kratos/Ran/Vor)
# gabung verbose: stdout persis sama seperti tanpa flag (tanggal
# dipaku supaya commit gabungan deterministik), rincian per sumber
# + output + commit gabungan di stderr saja
SHA_A56="$(cd "$TMP/repo-a" && git rev-parse HEAD)"
SHA_B56="$(cd "$TMP/repo-b" && git rev-parse HEAD)"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-verbose56" \
  --date 2026-12-28T11:01:00+07:00 \
  > "$TMP/out56polos.txt" 2> "$TMP/err56polos.txt" \
  || gagal "gabung polos pembanding verbose gagal"
[ ! -s "$TMP/err56polos.txt" ] || gagal "gabung tanpa verbose stderr tidak kosong"
MERGE56="$(cd "$TMP/hasil-verbose56" && git rev-parse HEAD)"
rm -rf "$TMP/hasil-verbose56"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-verbose56" \
  --date 2026-12-28T11:01:00+07:00 --verbose \
  > "$TMP/out56.txt" 2> "$TMP/err56.txt" || gagal "gabung --verbose gagal"
cmp -s "$TMP/out56polos.txt" "$TMP/out56.txt" \
  || gagal "gabung --verbose stdout beda dari tanpa flag"
grep -q "^verbose: output: $TMP/hasil-verbose56\$" "$TMP/err56.txt" \
  || gagal "verbose tidak menyebut output"
grep -q "^verbose: source 1: repo=$TMP/repo-a folder=repo-a branch=main commit=$SHA_A56 commits=2\$" "$TMP/err56.txt" \
  || gagal "verbose rincian sumber 1 salah"
grep -q "^verbose: source 2: repo=$TMP/repo-b folder=repo-b branch=main commit=$SHA_B56 commits=2\$" "$TMP/err56.txt" \
  || gagal "verbose rincian sumber 2 salah"
grep -q "^verbose: merge commit: $MERGE56\$" "$TMP/err56.txt" \
  || gagal "verbose tidak menyebut commit gabungan persis"
# -v bentuk pendek gabung
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-verbose56v" -v \
  > "$TMP/out56v.txt" 2> "$TMP/err56v.txt" || gagal "gabung -v gagal"
grep -q "^verbose: merge commit: " "$TMP/err56v.txt" \
  || gagal "-v tidak mencetak diagnostik"
# --verbose --json: stdout satu objek JSON murni tanpa field verbose
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-verbose56json" \
  --verbose --json > "$TMP/out56.json" 2> "$TMP/err56json.txt" \
  || gagal "gabung --verbose --json gagal"
python3 - "$TMP/out56.json" <<'PYEOF56' || gagal "json verbose tidak murni/ada field verbose"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and "verbose" not in d, d
PYEOF56
grep -q "^verbose: source 1: " "$TMP/err56json.txt" \
  || gagal "--verbose --json diagnostik stderr hilang"
# dry-run verbose manusia: stdout persis rencana biasa, stderr
# rincian + tegas tidak menulis, output tidak terbentuk
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-verbose56-dry" --dry-run \
  > "$TMP/out56drypolos.txt" 2>/dev/null || gagal "dry-run polos pembanding verbose gagal"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-verbose56-dry" \
  --dry-run --verbose > "$TMP/out56dry.txt" 2> "$TMP/err56dry.txt" \
  || gagal "dry-run --verbose gagal"
cmp -s "$TMP/out56drypolos.txt" "$TMP/out56dry.txt" \
  || gagal "dry-run --verbose stdout beda dari tanpa flag"
grep -q "^verbose: dry-run plan: nothing will be written\$" "$TMP/err56dry.txt" \
  || gagal "dry-run verbose tidak tegas tidak menulis"
grep -q "commit=$SHA_A56 commits=2" "$TMP/err56dry.txt" \
  || gagal "dry-run verbose rincian sumber salah"
grep -q "^verbose: merge commit: not created (dry-run, nothing written)\$" "$TMP/err56dry.txt" \
  || gagal "dry-run verbose commit gabungan tidak jujur"
[ ! -e "$TMP/hasil-verbose56-dry" ] || gagal "dry-run --verbose menulis output"
# dry-run verbose json: stdout murni, tidak menulis
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-verbose56-dryjson" \
  --dry-run --verbose --json > "$TMP/out56dry.json" 2> "$TMP/err56dryjson.txt" \
  || gagal "dry-run --verbose --json gagal"
python3 - "$TMP/out56dry.json" <<'PYEOF56B' || gagal "json dry-run verbose tidak murni/ada field verbose"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and d["dry_run"] is True and "verbose" not in d, d
PYEOF56B
grep -q "nothing will be written" "$TMP/err56dryjson.txt" \
  || gagal "dry-run json verbose stderr tidak tegas tidak menulis"
[ ! -e "$TMP/hasil-verbose56-dryjson" ] || gagal "dry-run json --verbose menulis output"
# verify verbose: stdout persis verify biasa, stderr pemeriksaan lolos
"$BIN" --verify "$TMP/hasil-verbose56" "$TMP/repo-a" "$TMP/repo-b" \
  > "$TMP/out56vpolos.txt" 2>/dev/null || gagal "verify polos pembanding verbose gagal"
"$BIN" --verify "$TMP/hasil-verbose56" "$TMP/repo-a" "$TMP/repo-b" --verbose \
  > "$TMP/out56verify.txt" 2> "$TMP/err56verify.txt" \
  || gagal "verify --verbose gagal"
cmp -s "$TMP/out56vpolos.txt" "$TMP/out56verify.txt" \
  || gagal "verify --verbose stdout beda dari tanpa flag"
grep -q "^verbose: verify checks passed: " "$TMP/err56verify.txt" \
  || gagal "verify verbose tidak menyebut pemeriksaan lolos"
grep -q "fsck ok" "$TMP/err56verify.txt" \
  || gagal "verify verbose tidak menyebut fsck"
grep -q "^verbose: merge commit: $MERGE56\$" "$TMP/err56verify.txt" \
  || gagal "verify verbose commit gabungan salah"
# verify verbose json: stdout murni tanpa field verbose
"$BIN" --verify "$TMP/hasil-verbose56" "$TMP/repo-a" "$TMP/repo-b" \
  --verbose --json > "$TMP/out56verify.json" 2> "$TMP/err56verifyjson.txt" \
  || gagal "verify --verbose --json gagal"
python3 - "$TMP/out56verify.json" <<'PYEOF56C' || gagal "json verify verbose tidak murni/ada field verbose"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and "verbose" not in d, d
PYEOF56C
grep -q "verify checks passed" "$TMP/err56verifyjson.txt" \
  || gagal "verify json verbose stderr hilang"
# gagal tetap non-nol dan tidak ada sukses palsu: gabung ke output
# berisi + verify hasil bukan gabungan
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-verbose56" --verbose \
  > "$TMP/out56gagal.txt" 2> "$TMP/err56gagal.txt" \
  && gagal "gabung verbose ke output berisi harusnya gagal"
[ -s "$TMP/err56gagal.txt" ] || gagal "gabung verbose gagal error tertelan"
grep -q "verbose: merge commit:" "$TMP/err56gagal.txt" \
  && gagal "gabung verbose gagal mencetak sukses palsu"
"$BIN" --verify "$TMP/hasil-quiet55-bukan" "$TMP/repo-a" "$TMP/repo-b" --verbose \
  > "$TMP/out56vgagal.txt" 2> "$TMP/err56vgagal.txt" \
  && gagal "verify verbose hasil bukan gabungan harusnya gagal"
[ -s "$TMP/err56vgagal.txt" ] || gagal "verify verbose gagal error tertelan"
grep -q "checks passed" "$TMP/err56vgagal.txt" \
  && gagal "verify verbose gagal mencetak lolos palsu"
# bentuk salah: invalid_verbose sebelum menulis, tanpa diagnostik
# verbose dari kegagalan flagnya sendiri (json murni di stdout)
verbose56_buruk() {
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-verbose56-buruk" \
    "$@" --json > "$TMP/out56buruk.json" 2> "$TMP/err56buruk.txt" \
    && gagal "bentuk --verbose salah [$*] harusnya gagal"
  grep -q '"code":"invalid_verbose"' "$TMP/out56buruk.json" \
    || gagal "bentuk salah [$*] tidak berkode invalid_verbose"
  [ ! -s "$TMP/err56buruk.txt" ] \
    || gagal "bentuk salah [$*] mengeluarkan diagnostik verbose"
  [ ! -e "$TMP/hasil-verbose56-buruk" ] || gagal "bentuk salah [$*] menulis output"
}
verbose56_buruk --verbose=true
verbose56_buruk --verbose=
verbose56_buruk -vtrue
verbose56_buruk -v --verbose
verbose56_buruk --verbose --verbose
verbose56_buruk -vv
# presedensi: bentuk verbose salah + quiet tetap invalid_verbose
verbose56_buruk --verbose=true --quiet
verbose56_buruk --verbose --verbose --quiet
# bareng quiet: invalid_verbose_quiet sebelum menulis, termasuk
# -vq dan -qv, juga bareng json
verbose56_quiet() {
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-verbose56-buruk" \
    "$@" --json > "$TMP/out56quiet.json" 2> "$TMP/err56quiet.txt" \
    && gagal "--verbose bareng quiet [$*] harusnya gagal"
  grep -q '"code":"invalid_verbose_quiet"' "$TMP/out56quiet.json" \
    || gagal "bareng quiet [$*] tidak berkode invalid_verbose_quiet"
  [ ! -s "$TMP/err56quiet.txt" ] \
    || gagal "bareng quiet [$*] mengeluarkan diagnostik verbose"
  [ ! -e "$TMP/hasil-verbose56-buruk" ] || gagal "bareng quiet [$*] menulis output"
}
verbose56_quiet --verbose --quiet
verbose56_quiet -v -q
verbose56_quiet -vq
verbose56_quiet -qv
verbose56_quiet --quiet --verbose
# tanpa json bentuk salah: stdout kosong, error manusia di stderr
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-verbose56-buruk" --verbose=true \
  > "$TMP/out56polosburuk.txt" 2> "$TMP/err56polosburuk.txt" \
  && gagal "--verbose=true tanpa json harusnya gagal"
[ ! -s "$TMP/out56polosburuk.txt" ] || gagal "--verbose=true stdout tidak kosong"
[ -s "$TMP/err56polosburuk.txt" ] || gagal "--verbose=true error manusia tertelan"
grep -q "^verbose: " "$TMP/err56polosburuk.txt" \
  && gagal "--verbose=true mengeluarkan diagnostik verbose"
[ "$(cd "$TMP/repo-a" && git status --porcelain | wc -l)" -eq 0 ] \
  || gagal "repo A berubah sesudah tes verbose"
[ "$(cd "$TMP/repo-b" && git status --porcelain | wc -l)" -eq 0 ] \
  || gagal "repo B berubah sesudah tes verbose"

# 57. --color (run 28 Des 12.01, kontrak Aegir, Hephaestus/Gefjun/Osiris)
# helper byte ESC 0x1b persis
ada_esc57() { python3 -c 'import sys; sys.exit(0 if b"\x1b" in open(sys.argv[1],"rb").read() else 1)' "$1"; }
tanpa_esc57() { python3 -c 'import sys; sys.exit(1 if b"\x1b" in open(sys.argv[1],"rb").read() else 0)' "$1"; }
# tanpa flag vs never vs auto (dialihkan ke berkas, bukan terminal):
# byte-for-byte sama; NO_COLOR kosong + auto juga polos
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-color57-dry" --dry-run \
  > "$TMP/out57polos.txt" 2>/dev/null || gagal "dry-run polos pembanding color gagal"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-color57-dry" --dry-run --color=never \
  > "$TMP/out57never.txt" 2>/dev/null || gagal "dry-run --color=never gagal"
cmp -s "$TMP/out57polos.txt" "$TMP/out57never.txt" \
  || gagal "dry-run --color=never beda dari tanpa flag"
env -u NO_COLOR TERM=xterm "$BIN" "$TMP/repo-a" "$TMP/repo-b" \
  "$TMP/hasil-color57-dry" --dry-run --color=auto \
  > "$TMP/out57auto.txt" 2>/dev/null || gagal "dry-run --color=auto gagal"
cmp -s "$TMP/out57polos.txt" "$TMP/out57auto.txt" \
  || gagal "dry-run auto bukan terminal beda dari tanpa flag"
NO_COLOR= "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-color57-dry" \
  --dry-run --color=auto > "$TMP/out57nocolor.txt" 2>/dev/null \
  || gagal "dry-run auto NO_COLOR kosong gagal"
cmp -s "$TMP/out57polos.txt" "$TMP/out57nocolor.txt" \
  || gagal "dry-run auto NO_COLOR kosong tidak polos"
TERM=dumb "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-color57-dry" \
  --dry-run --color=auto > "$TMP/out57dumb.txt" 2>/dev/null \
  || gagal "dry-run auto TERM=dumb gagal"
tanpa_esc57 "$TMP/out57dumb.txt" || gagal "auto TERM=dumb masih berwarna"
[ ! -e "$TMP/hasil-color57-dry" ] || gagal "dry-run color menulis output"
# always menang NO_COLOR dan TERM=dumb; label Dry run berwarna,
# reset menutup sebelum data, path tetap polos
NO_COLOR=1 TERM=dumb "$BIN" "$TMP/repo-a" "$TMP/repo-b" \
  "$TMP/hasil-color57-dry" --dry-run --color=always \
  > "$TMP/out57always.txt" 2>/dev/null || gagal "dry-run --color=always gagal"
ada_esc57 "$TMP/out57always.txt" || gagal "always kalah dari NO_COLOR/TERM=dumb"
python3 - "$TMP/out57always.txt" "$TMP/hasil-color57-dry" <<'PYEOF57' || gagal "label Dry run always salah"
import sys
d = open(sys.argv[1], "rb").read()
assert d.startswith(b"\x1b[1;33mDry run\x1b[0m - nothing will be written."), d[:80]
assert sys.argv[2].encode() in d
assert b"\x1b" not in d.split(b"\n", 1)[1].replace(b"\x1b[0m", b""), d
PYEOF57
# --color telanjang berarti always
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-color57-dry" --dry-run --color \
  > "$TMP/out57telanjang.txt" 2>/dev/null || gagal "dry-run --color telanjang gagal"
ada_esc57 "$TMP/out57telanjang.txt" || gagal "--color telanjang bukan always"
# gabung always + verbose: ringkasan stdout dan verbose stderr
# sama-sama ber-ESC, label saja, data polos sesudah reset
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-color57" \
  --color=always --verbose > "$TMP/out57.txt" 2> "$TMP/err57.txt" \
  || gagal "gabung --color=always --verbose gagal"
python3 - "$TMP/out57.txt" "$TMP/err57.txt" "$TMP/hasil-color57" <<'PYEOF57B' || gagal "gabung always label/data salah"
import sys
out = open(sys.argv[1], "rb").read()
err = open(sys.argv[2], "rb").read()
assert out.startswith(b"\x1b[1;32mberes\x1b[0m, repo gabungan jadi di "), out[:80]
assert sys.argv[3].encode() in out
for line in err.splitlines():
    assert line.startswith(b"\x1b[1;36mverbose:\x1b[0m "), line
assert b"merge commit: " in err
PYEOF57B
"$BIN" --verify "$TMP/hasil-color57" "$TMP/repo-a" "$TMP/repo-b" \
  > /dev/null || gagal "verify hasil color gagal"
git -C "$TMP/hasil-color57" fsck --full > /dev/null \
  || gagal "fsck hasil color gagal"
# verify+color: always berlabel, never persis tanpa flag
"$BIN" --verify "$TMP/hasil-color57" "$TMP/repo-a" "$TMP/repo-b" \
  > "$TMP/out57vpolos.txt" 2>/dev/null || gagal "verify polos pembanding color gagal"
"$BIN" --verify "$TMP/hasil-color57" "$TMP/repo-a" "$TMP/repo-b" --color=never \
  > "$TMP/out57vnever.txt" 2>/dev/null || gagal "verify --color=never gagal"
cmp -s "$TMP/out57vpolos.txt" "$TMP/out57vnever.txt" \
  || gagal "verify never beda dari tanpa flag"
"$BIN" --verify "$TMP/hasil-color57" "$TMP/repo-a" "$TMP/repo-b" --color=always \
  > "$TMP/out57v.txt" 2>/dev/null || gagal "verify --color=always gagal"
python3 - "$TMP/out57v.txt" <<'PYEOF57C' || gagal "verify always label salah"
import sys
d = open(sys.argv[1], "rb").read()
assert d.startswith(b"\x1b[1;32mverify lolos\x1b[0m, "), d[:80]
PYEOF57C
# verify gagal always: header GAGAL berwarna di stderr
"$BIN" --verify "$TMP/hasil-color57" "$TMP/repo-a" "$TMP/repo-b" \
  --nama-a salah57 --color=always \
  > "$TMP/out57vgagal.txt" 2> "$TMP/err57vgagal.txt" \
  && gagal "verify always nama folder salah harusnya gagal"
python3 - "$TMP/err57vgagal.txt" <<'PYEOF57D' || gagal "verify gagal always label salah"
import sys
d = open(sys.argv[1], "rb").read()
assert d.startswith(b"\x1b[1;31mverify GAGAL\x1b[0m buat "), d[:80]
PYEOF57D
# json+always+verbose: stdout JSON murni tanpa ESC/field color,
# verbose stderr tetap berwarna
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-color57json" \
  --color=always --verbose --json > "$TMP/out57.json" 2> "$TMP/err57json.txt" \
  || gagal "gabung --color=always --verbose --json gagal"
tanpa_esc57 "$TMP/out57.json" || gagal "json always mengandung ESC"
python3 - "$TMP/out57.json" <<'PYEOF57E' || gagal "json color tidak murni/ada field color"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and "color" not in d, d
PYEOF57E
ada_esc57 "$TMP/err57json.txt" || gagal "verbose json always stderr tidak berwarna"
# quiet+color: sukses diam, gagal error stderr tetap berwarna
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-color57quiet" \
  --quiet --color=always > "$TMP/out57q.txt" 2> "$TMP/err57q.txt" \
  || gagal "gabung --quiet --color=always gagal"
[ ! -s "$TMP/out57q.txt" ] || gagal "quiet+color stdout tidak kosong"
[ ! -s "$TMP/err57q.txt" ] || gagal "quiet+color sukses stderr tidak kosong"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-color57quiet" \
  --quiet --color=always > "$TMP/out57qgagal.txt" 2> "$TMP/err57qgagal.txt" \
  && gagal "quiet+color ke output berisi harusnya gagal"
[ ! -s "$TMP/out57qgagal.txt" ] || gagal "quiet+color gagal stdout tidak kosong"
python3 - "$TMP/err57qgagal.txt" <<'PYEOF57F' || gagal "quiet+color error tidak berwarna polos datanya"
import sys
d = open(sys.argv[1], "rb").read()
assert d.startswith(b"\x1b[1;31mwaduh\x1b[0m, folder output "), d[:80]
PYEOF57F
# nilai ngarang/kosong/kapital dan berulang: invalid_color
# sebelum menulis, json murni berkode tanpa field color
color57_buruk() {
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-color57-buruk" \
    "$@" --json > "$TMP/out57buruk.json" 2> "$TMP/err57buruk.txt" \
    && gagal "bentuk --color salah [$*] harusnya gagal"
  tanpa_esc57 "$TMP/out57buruk.json" || gagal "json invalid_color [$*] mengandung ESC"
  python3 - "$TMP/out57buruk.json" <<'PYEOF57G' || gagal "bentuk salah tidak berkode invalid_color"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is False and "color" not in d, d
assert d["failures"][0]["code"] == "invalid_color", d
PYEOF57G
  [ ! -s "$TMP/err57buruk.txt" ] || gagal "invalid_color [$*] stderr tidak kosong bareng json"
  [ ! -e "$TMP/hasil-color57-buruk" ] || gagal "bentuk salah [$*] menulis output"
}
color57_buruk --color=ngarang
color57_buruk --color=
color57_buruk --color=ALWAYS
color57_buruk --color=always --color=never
color57_buruk --color --color
color57_buruk --color=never --color=always
color57_buruk --verify --color=ngarang
# presedensi bentuk menurut token malformed pertama, konflik
# sesudah bentuk beres
color57_kode() {
  kode57="$1"; shift
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-color57-buruk" \
    "$@" --json > "$TMP/out57kode.json" 2>/dev/null \
    && gagal "presedensi [$*] harusnya gagal"
  grep -q "\"code\":\"$kode57\"" "$TMP/out57kode.json" \
    || gagal "presedensi [$*] tidak berkode $kode57"
  [ ! -e "$TMP/hasil-color57-buruk" ] || gagal "presedensi [$*] menulis output"
}
color57_kode invalid_color --color=ngarang --quiet=true
color57_kode invalid_quiet --quiet=true --color=ngarang
color57_kode invalid_verbose --verbose=true --color=ngarang
color57_kode invalid_color --color=always --color=never --quiet=true
color57_kode invalid_quiet --quiet=true --color=always --color=never
color57_kode invalid_verbose_quiet --color=always --verbose --quiet
color57_kode invalid_quiet_json --color=always --quiet
# tanpa json: nilai ngarang error polos, berulang sesudah always
# error berwarna tapi teks sesudah label tetap bisa dicari
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-color57-buruk" --color=ngarang \
  > "$TMP/out57polosburuk.txt" 2> "$TMP/err57polosburuk.txt" \
  && gagal "--color=ngarang tanpa json harusnya gagal"
tanpa_esc57 "$TMP/err57polosburuk.txt" || gagal "--color=ngarang error ikut berwarna"
grep -q "waduh, --color nilainya cuma always, auto, atau never" \
  "$TMP/err57polosburuk.txt" || gagal "--color=ngarang pesan salah"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-color57-buruk" \
  --color=always --color=never \
  > /dev/null 2> "$TMP/err57dobel.txt" \
  && gagal "--color berulang tanpa json harusnya gagal"
python3 - "$TMP/err57dobel.txt" <<'PYEOF57H' || gagal "error berulang always tidak berwarna"
import sys
d = open(sys.argv[1], "rb").read()
assert d.startswith(b"\x1b[1;31mwaduh\x1b[0m, --color cuma boleh disebut sekali"), d[:90]
PYEOF57H
[ ! -e "$TMP/hasil-color57-buruk" ] || gagal "color buruk menulis output"
# help menyebut sintaks benar
"$BIN" --help > "$TMP/help57.txt" || gagal "--help gagal"
grep -q -- "--color\[=<always|auto|never>\]" "$TMP/help57.txt" \
  || gagal "help tidak menyebut sintaks --color"
grep -q "hiji --color=always" "$TMP/help57.txt" \
  || gagal "help tidak ada contoh --color=always"
[ "$("$BIN" --version)" = "hiji 0.87.0" ] || gagal "version bukan hiji 0.87.0"
[ "$(cd "$TMP/repo-a" && git status --porcelain | wc -l)" -eq 0 ] \
  || gagal "repo A berubah sesudah tes color"
[ "$(cd "$TMP/repo-b" && git status --porcelain | wc -l)" -eq 0 ] \
  || gagal "repo B berubah sesudah tes color"

# 58. --progress/--no-progress (run 28 Des 13.01, kontrak
# Aegir+Ra, core Poseidon+Mani): baris tahap polos ke
# stderr saja, bawaan cuma terminal, done cuma sukses.
# tanpa flag stderr berkas: diam persis lama
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-progress58-polos" \
  > "$TMP/out58polos.txt" 2> "$TMP/err58polos.txt" \
  || gagal "gabung tanpa flag pembanding progress gagal"
[ ! -s "$TMP/err58polos.txt" ] || gagal "tanpa flag stderr berkas tidak kosong"
# --progress gabung: 6 baris tahap persis di stderr,
# tanpa ESC/CR, stdout ringkasan biasa
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-progress58" --progress \
  > "$TMP/out58.txt" 2> "$TMP/err58.txt" \
  || gagal "gabung --progress gagal"
python3 - "$TMP/out58.txt" "$TMP/err58.txt" <<'PYEOF58' || gagal "baris progress gabung salah"
import sys
out = open(sys.argv[1], "rb").read()
err = open(sys.argv[2], "rb").read()
assert out.startswith(b"beres, repo gabungan jadi di "), out[:80]
assert b"hiji: progress" not in out, out
assert b"\x1b" not in err and b"\r" not in err, err
assert err.decode().splitlines() == [
    "hiji: progress 1/6 validating inputs",
    "hiji: progress 2/6 initializing output repository",
    "hiji: progress 3/6 fetching sources",
    "hiji: progress 4/6 creating merge commit",
    "hiji: progress 5/6 finishing output",
    "hiji: progress 6/6 done",
], err
PYEOF58
"$BIN" --verify "$TMP/hasil-progress58" "$TMP/repo-a" "$TMP/repo-b" \
  > /dev/null || gagal "verify hasil progress gagal"
# --no-progress gabung: stderr kosong
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-progress58-tidak" --no-progress \
  > "$TMP/out58tidak.txt" 2> "$TMP/err58tidak.txt" \
  || gagal "gabung --no-progress gagal"
[ ! -s "$TMP/err58tidak.txt" ] || gagal "--no-progress stderr tidak kosong"
grep -q "^beres, repo gabungan jadi di " "$TMP/out58tidak.txt" \
  || gagal "--no-progress stdout berubah"
# --progress --json: stdout satu JSON murni diparse,
# tanpa field progress, kemajuan di stderr
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-progress58json" \
  --progress --json > "$TMP/out58.json" 2> "$TMP/err58json.txt" \
  || gagal "gabung --progress --json gagal"
python3 - "$TMP/out58.json" "$TMP/err58json.txt" <<'PYEOF58B' || gagal "json progress tidak murni/ada field progress"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and "progress" not in d, d
err = open(sys.argv[2], "rb").read()
assert b"\x1b" not in err and err.decode().splitlines()[-1] == "hiji: progress 6/6 done", err
PYEOF58B
# --progress --verbose --color=always: baris kemajuan
# tetap polos, verbose berwarna, done sesudah verbose
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-progress58verbose" \
  --progress --verbose --color=always \
  > "$TMP/out58verbose.txt" 2> "$TMP/err58verbose.txt" \
  || gagal "gabung --progress --verbose --color=always gagal"
python3 - "$TMP/err58verbose.txt" <<'PYEOF58C' || gagal "progress+verbose+color stderr salah"
import sys
lines = open(sys.argv[1], "rb").read().splitlines()
progress = [l for l in lines if b"hiji: progress" in l]
assert len(progress) == 6, lines
for l in progress:
    assert b"\x1b" not in l and l.startswith(b"hiji: progress "), l
assert any(l.startswith(b"\x1b[1;36mverbose:\x1b[0m ") for l in lines), lines
assert lines[-1] == b"hiji: progress 6/6 done", lines
PYEOF58C
# dry-run --progress manusia + json: 3 tahap berlabel
# dry-run, tidak menulis
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-progress58-dry" \
  --dry-run --progress > "$TMP/out58dry.txt" 2> "$TMP/err58dry.txt" \
  || gagal "dry-run --progress gagal"
python3 - "$TMP/err58dry.txt" <<'PYEOF58D' || gagal "baris progress dry-run salah"
import sys
err = open(sys.argv[1], "rb").read()
assert b"\x1b" not in err and b"\r" not in err, err
assert err.decode().splitlines() == [
    "hiji: progress 1/3 validating inputs (dry-run)",
    "hiji: progress 2/3 planning merge (dry-run)",
    "hiji: progress 3/3 done (dry-run, nothing written)",
], err
PYEOF58D
grep -q "^Dry run - nothing will be written\." "$TMP/out58dry.txt" \
  || gagal "dry-run --progress stdout berubah"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-progress58-dry" \
  --dry-run --progress --json > "$TMP/out58dry.json" 2> "$TMP/err58dryjson.txt" \
  || gagal "dry-run --progress --json gagal"
python3 - "$TMP/out58dry.json" <<'PYEOF58E' || gagal "json dry-run progress tidak murni"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and d["dry_run"] is True and "progress" not in d, d
PYEOF58E
[ ! -e "$TMP/hasil-progress58-dry" ] || gagal "dry-run progress menulis output"
# verify --progress: 6 tahap verify; --no-progress
# --quiet sah dan diam total
"$BIN" --verify "$TMP/hasil-progress58" "$TMP/repo-a" "$TMP/repo-b" --progress \
  > "$TMP/out58v.txt" 2> "$TMP/err58v.txt" \
  || gagal "verify --progress gagal"
python3 - "$TMP/err58v.txt" <<'PYEOF58F' || gagal "baris progress verify salah"
import sys
err = open(sys.argv[1], "rb").read()
assert err.decode().splitlines() == [
    "hiji: progress 1/6 validating inputs",
    "hiji: progress 2/6 checking output repository",
    "hiji: progress 3/6 resolving sources",
    "hiji: progress 4/6 checking folders and merge commit",
    "hiji: progress 5/6 checking object integrity",
    "hiji: progress 6/6 done",
], err
PYEOF58F
"$BIN" --verify "$TMP/hasil-progress58" "$TMP/repo-a" "$TMP/repo-b" \
  --no-progress --quiet > "$TMP/out58vq.txt" 2> "$TMP/err58vq.txt" \
  || gagal "verify --no-progress --quiet gagal"
[ ! -s "$TMP/out58vq.txt" ] || gagal "verify --no-progress --quiet stdout tidak kosong"
[ ! -s "$TMP/err58vq.txt" ] || gagal "verify --no-progress --quiet stderr tidak kosong"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-progress58quiet" \
  --no-progress -q > "$TMP/out58q.txt" 2> "$TMP/err58q.txt" \
  || gagal "gabung --no-progress -q gagal"
[ ! -s "$TMP/out58q.txt" ] && [ ! -s "$TMP/err58q.txt" ] \
  || gagal "gabung --no-progress -q tidak diam total"
# verify gagal --progress: tanpa done, galat baris terakhir
"$BIN" --verify "$TMP/hasil-progress58" "$TMP/repo-a" "$TMP/repo-b" \
  --nama-a salah58 --progress > "$TMP/out58vgagal.txt" 2> "$TMP/err58vgagal.txt" \
  && gagal "verify --progress nama salah harusnya gagal"
python3 - "$TMP/err58vgagal.txt" <<'PYEOF58G' || gagal "verify gagal progress ada done/galat bukan terakhir"
import sys
lines = open(sys.argv[1]).read().splitlines()
assert any(l.startswith("hiji: progress 1/6 ") for l in lines), lines
assert not any("done" in l for l in lines), lines
assert any(l.startswith("verify GAGAL") for l in lines[5:]), lines
assert not lines[-1].startswith("hiji: progress"), lines
PYEOF58G
# gabung gagal tengah --progress: tanpa done, galat
# terakhir, output setengah jadi dibersihkan
"$BIN" "$TMP/repo-a" "$TMP/repo-tidak-ada58" "$TMP/hasil-progress58-gagal" \
  --progress > "$TMP/out58gagal.txt" 2> "$TMP/err58gagal.txt" \
  && gagal "gabung sumber hilang --progress harusnya gagal"
python3 - "$TMP/err58gagal.txt" <<'PYEOF58H' || gagal "gabung gagal progress ada done/galat bukan terakhir"
import sys
lines = open(sys.argv[1]).read().splitlines()
assert lines[0] == "hiji: progress 1/6 validating inputs", lines
assert not any(l.endswith("done") for l in lines), lines
assert any(l.startswith("waduh") for l in lines[3:]), lines
assert not lines[-1].startswith("hiji: progress"), lines
PYEOF58H
[ ! -e "$TMP/hasil-progress58-gagal" ] || gagal "gabung gagal progress meninggalkan output"
# bentuk bernilai/berulang/dua-duanya: invalid_progress
# sebelum menulis, json murni, stderr kosong
progress58_buruk() {
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-progress58-buruk" \
    "$@" --json > "$TMP/out58buruk.json" 2> "$TMP/err58buruk.txt" \
    && gagal "bentuk progress salah [$*] harusnya gagal"
  python3 - "$TMP/out58buruk.json" <<'PYEOF58I' || gagal "bentuk salah tidak berkode invalid_progress"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is False and "progress" not in d, d
assert d["failures"][0]["code"] == "invalid_progress", d
PYEOF58I
  [ ! -s "$TMP/err58buruk.txt" ] || gagal "invalid_progress [$*] stderr tidak kosong bareng json"
  [ ! -e "$TMP/hasil-progress58-buruk" ] || gagal "bentuk salah [$*] menulis output"
}
progress58_buruk --progress=true
progress58_buruk --progress=
progress58_buruk --progress --progress
progress58_buruk --no-progress=false
progress58_buruk --no-progress --no-progress
progress58_buruk --progress --no-progress
progress58_buruk --no-progress --progress
progress58_buruk --dry-run --progress --no-progress
"$BIN" --verify "$TMP/hasil-progress58" "$TMP/repo-a" "$TMP/repo-b" \
  --progress --no-progress --json > "$TMP/out58vburuk.json" 2> "$TMP/err58vburuk.txt" \
  && gagal "verify --progress --no-progress harusnya gagal"
grep -q '"code":"invalid_progress"' "$TMP/out58vburuk.json" \
  || gagal "verify dua-duanya tidak berkode invalid_progress"
[ ! -s "$TMP/err58vburuk.txt" ] || gagal "verify invalid_progress stderr tidak kosong"
# --progress bareng --quiet: invalid_progress_quiet,
# termasuk bareng --json; tanpa json galat manusia
progress58_kode() {
  kode58="$1"; shift
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-progress58-buruk" \
    "$@" --json > "$TMP/out58kode.json" 2> "$TMP/err58kode.txt" \
    && gagal "presedensi progress [$*] harusnya gagal"
  grep -q "\"code\":\"$kode58\"" "$TMP/out58kode.json" \
    || gagal "presedensi progress [$*] tidak berkode $kode58"
  [ ! -s "$TMP/err58kode.txt" ] || gagal "presedensi progress [$*] stderr tidak kosong"
  [ ! -e "$TMP/hasil-progress58-buruk" ] || gagal "presedensi progress [$*] menulis output"
}
progress58_kode invalid_progress_quiet --progress --quiet
progress58_kode invalid_progress_quiet --progress -q
progress58_kode invalid_progress --progress=true --quiet=true
progress58_kode invalid_quiet --quiet=true --progress=true
progress58_kode invalid_color --color=ngarang --progress=true
progress58_kode invalid_progress --progress=true --color=ngarang
progress58_kode invalid_progress --progress --no-progress --quiet=true
progress58_kode invalid_verbose_quiet --verbose --quiet --progress
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-progress58-buruk" \
  --progress --quiet > "$TMP/out58pq.txt" 2> "$TMP/err58pq.txt" \
  && gagal "--progress --quiet tanpa json harusnya gagal"
grep -q "waduh, --progress tidak bisa bareng --quiet" "$TMP/err58pq.txt" \
  || gagal "--progress --quiet pesan salah"
[ ! -e "$TMP/hasil-progress58-buruk" ] || gagal "--progress --quiet menulis output"
# bawaan terminal: stderr pty tanpa flag tampil,
# --no-progress dan --quiet di pty diam
python3 - "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-progress58-pty" <<'PYEOF58J' || gagal "bawaan progress terminal salah"
import os, pty, subprocess, sys
bin_, a, b, out = sys.argv[1:5]
def jalan(extra):
    master, slave = pty.openpty()
    proc = subprocess.Popen([bin_, a, b, out, "--dry-run", *extra],
                            stdout=subprocess.PIPE, stderr=slave)
    os.close(slave)
    data = b""
    try:
        while True:
            chunk = os.read(master, 4096)
            if not chunk:
                break
            data += chunk
    except OSError:
        pass
    os.close(master)
    stdout = proc.communicate(timeout=30)[0]
    assert proc.returncode == 0, (extra, proc.returncode, data, stdout)
    return stdout, data.replace(b"\r\n", b"\n")
stdout, err = jalan([])
assert b"hiji: progress 1/3 validating inputs (dry-run)" in err, err
assert b"hiji: progress 3/3 done (dry-run, nothing written)" in err, err
stdout, err = jalan(["--no-progress"])
assert b"progress" not in err, err
stdout, err = jalan(["--quiet"])
assert stdout == b"" and b"progress" not in err, (stdout, err)
PYEOF58J
[ ! -e "$TMP/hasil-progress58-pty" ] || gagal "dry-run pty progress menulis output"
# help menyebut sintaks + contoh benar
"$BIN" --help > "$TMP/help58.txt" || gagal "--help gagal"
grep -q -- "\[--progress|--no-progress\]" "$TMP/help58.txt" \
  || gagal "help tidak menyebut sintaks progress"
grep -q "hiji --progress" "$TMP/help58.txt" \
  || gagal "help tidak ada contoh --progress"
grep -q "hiji --no-progress" "$TMP/help58.txt" \
  || gagal "help tidak ada contoh --no-progress"
grep -q "invalid_progress_quiet" "$TMP/help58.txt" \
  || gagal "help tidak menyebut invalid_progress_quiet"
[ "$("$BIN" --version)" = "hiji 0.87.0" ] || gagal "version bukan hiji 0.87.0"
[ "$(cd "$TMP/repo-a" && git status --porcelain | wc -l)" -eq 0 ] \
  || gagal "repo A berubah sesudah tes progress"
[ "$(cd "$TMP/repo-b" && git status --porcelain | wc -l)" -eq 0 ] \
  || gagal "repo B berubah sesudah tes progress"

# 59. --reflog-message "<teks>": pesan entri reflog commit
# gabungan di branch hasil dan HEAD (padanan manual
# GIT_REFLOG_ACTION), sekali saja, satu baris maks 1024
# karakter sesudah tepi dipangkas. JSON dry-run dan gabung
# selalu "reflog_message": teks terpangkas atau null.
# dry-run JSON + teks menyebut pesan terpangkas, tanpa menulis
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-reflog-dry" \
  --reflog-message "  gabung buat rilis  " --dry-run --json \
  > "$TMP/out59dry.json" || gagal "dry-run reflog-message gagal"
grep -q '"reflog_message":"gabung buat rilis"' "$TMP/out59dry.json" \
  || gagal "dry-run json reflog_message tidak terpangkas"
python3 - "$TMP/out59dry.json" <<'PYEOF59' || gagal "dry-run json reflog bukan json murni"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and d["dry_run"] is True
assert d["reflog_message"] == "gabung buat rilis"
PYEOF59
[ ! -e "$TMP/hasil-reflog-dry" ] || gagal "dry-run reflog-message menulis output"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-reflog-dry" \
  --reflog-message "gabung buat rilis" --dry-run \
  > "$TMP/out59dry.txt" || gagal "dry-run reflog-message teks gagal"
grep -q "reflog message: gabung buat rilis" "$TMP/out59dry.txt" \
  || gagal "dry-run teks reflog tidak menyebut pesan"
[ ! -e "$TMP/hasil-reflog-dry" ] || gagal "dry-run reflog teks menulis output"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-reflog-dry" \
  --dry-run --json > "$TMP/out59dry2.json" \
  || gagal "dry-run tanpa reflog-message gagal"
grep -q '"reflog_message":null' "$TMP/out59dry2.json" \
  || gagal "dry-run json tanpa reflog-message bukan null"
# gabung: flag menang lawan GIT_REFLOG_ACTION lingkungan,
# %gs HEAD dan branch persis pesan, tag/note tetap sah dan
# reflog-nya tidak ikut pesan ini
GIT_REFLOG_ACTION="aksi lingkungan" "$BIN" "$TMP/repo-a" "$TMP/repo-b" \
  --output "$TMP/hasil-reflog" \
  --reflog-message "  gabung buat rilis  " \
  --tag rilis-reflog --note "catatan reflog" --json \
  > "$TMP/out59.json" || gagal "gabung reflog-message gagal"
grep -q '"reflog_message":"gabung buat rilis"' "$TMP/out59.json" \
  || gagal "json gabung reflog_message salah"
[ "$(git -C "$TMP/hasil-reflog" reflog show --format=%gs HEAD)" = "gabung buat rilis" ] \
  || gagal "reflog HEAD bukan pesan --reflog-message persis"
[ "$(git -C "$TMP/hasil-reflog" reflog show --format=%gs main)" = "gabung buat rilis" ] \
  || gagal "reflog branch hasil bukan pesan --reflog-message persis"
[ "$(git -C "$TMP/hasil-reflog" reflog show --format=%gs refs/notes/commits)" \
  = "notes: Notes added by 'git notes add'" ] \
  || gagal "reflog notes ikut berubah pesan --reflog-message"
[ -z "$(git -C "$TMP/hasil-reflog" reflog show --format=%gs refs/tags/rilis-reflog)" ] \
  || gagal "tag punya reflog berisi pesan --reflog-message"
[ "$(cat "$TMP/hasil-reflog/repo-a/isi.txt")" = "isi A" ] \
  || gagal "checkout hasil reflog-message isi A salah"
[ -z "$(git -C "$TMP/hasil-reflog" status --porcelain)" ] \
  || gagal "status hasil reflog-message tidak bersih"
"$BIN" --verify "$TMP/hasil-reflog" "$TMP/repo-a" "$TMP/repo-b" > /dev/null \
  || gagal "verify hasil ber-reflog-message tanpa flag harusnya lolos"
# bentuk sama-dengan diawali strip + ringkasan teks
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-reflog-strip" \
  --reflog-message=-penting > "$TMP/out59teks.txt" \
  || gagal "gabung reflog-message=-penting gagal"
[ "$(git -C "$TMP/hasil-reflog-strip" reflog show --format=%gs main)" = "-penting" ] \
  || gagal "reflog bentuk sama-dengan strip tidak persis"
grep -q "reflog: pesan entri commit gabungan di branch main dan HEAD: -penting" \
  "$TMP/out59teks.txt" || gagal "ringkasan reflog tidak menyebut pesan"
# tanpa flag: json null, perilaku reflog lama (entri reset HEAD)
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-reflog-tanpa" --json \
  > "$TMP/out59tanpa.json" || gagal "gabung tanpa reflog-message gagal"
grep -q '"reflog_message":null' "$TMP/out59tanpa.json" \
  || gagal "json gabung tanpa reflog-message bukan null"
git -C "$TMP/hasil-reflog-tanpa" reflog show --format=%gs HEAD \
  | grep -q "reset: moving to HEAD" \
  || gagal "reflog HEAD tanpa flag berubah dari perilaku lama"
# bentuk tidak sah: invalid_reflog_message sebelum menulis
reflog_buruk59() {
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-reflog-buruk" \
    "$@" --json > "$TMP/out59buruk.json" 2>/dev/null \
    && gagal "reflog-message tidak sah [$*] harusnya gagal"
  grep -q '"code":"invalid_reflog_message"' "$TMP/out59buruk.json" \
    || gagal "reflog-message tidak sah [$*] tidak berkode invalid_reflog_message"
  [ ! -e "$TMP/hasil-reflog-buruk" ] \
    || gagal "reflog-message tidak sah [$*] menulis output"
}
reflog_buruk59 --reflog-message ""
reflog_buruk59 --reflog-message "   "
reflog_buruk59 --reflog-message "$(printf 'satu\ndua')"
reflog_buruk59 --reflog-message "$(printf 'satu\rdua')"
reflog_buruk59 --reflog-message "$(printf 'tab\tdi tengah')"
reflog_buruk59 --reflog-message "$(printf 'kontrol\abel')"
reflog_buruk59 --reflog-message -penting
reflog_buruk59 --reflog-message "satu" --reflog-message "dua"
reflog_buruk59 --reflog-message="satu" --reflog-message "dua"
PANJANG59="$(printf 'x%.0s' $(seq 1 1025))"
reflog_buruk59 --reflog-message "$PANJANG59"
# dry-run tidak sah juga berkode sama, tanpa menulis
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-reflog-buruk" \
  --reflog-message "" --dry-run --json > "$TMP/out59buruk.json" 2>/dev/null \
  && gagal "dry-run reflog-message kosong harusnya gagal"
grep -q '"code":"invalid_reflog_message"' "$TMP/out59buruk.json" \
  || gagal "dry-run reflog kosong tidak berkode invalid_reflog_message"
[ ! -e "$TMP/hasil-reflog-buruk" ] || gagal "dry-run reflog kosong menulis output"
# tepat 1024 karakter sah
PAS59="$(printf 'x%.0s' $(seq 1 1024))"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-reflog-pas" \
  --reflog-message "$PAS59" --json > "$TMP/out59pas.json" \
  || gagal "reflog-message tepat 1024 karakter harusnya sah"
[ "$(git -C "$TMP/hasil-reflog-pas" reflog show --format=%gs main)" = "$PAS59" ] \
  || gagal "reflog 1024 karakter tidak persis"
# bareng --verify ditolak satu kode, pesan menyebut verify
"$BIN" --verify "$TMP/hasil-reflog" "$TMP/repo-a" "$TMP/repo-b" \
  --reflog-message "gabung buat rilis" --json > "$TMP/out59v.json" 2>/dev/null \
  && gagal "verify bareng --reflog-message harusnya gagal"
grep -q '"code":"invalid_reflog_message"' "$TMP/out59v.json" \
  || gagal "verify bareng reflog tidak berkode invalid_reflog_message"
grep -q -- "--verify" "$TMP/out59v.json" \
  || gagal "verify bareng reflog pesan tidak menyebut verify"
# bare: entri reflog branch dan HEAD benar-benar tercipta
# dengan pesan itu, config logAllRefUpdates tidak persisten,
# tag/note tetap sah; bare tanpa flag tetap tanpa reflog
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-reflog-bare.git" \
  --bare --reflog-message "pesan bare" \
  --tag rilis-bare --note "catatan bare" --json > "$TMP/out59bare.json" \
  || gagal "gabung bare reflog-message gagal"
[ "$(git -C "$TMP/hasil-reflog-bare.git" reflog show --format=%gs HEAD)" = "pesan bare" ] \
  || gagal "reflog HEAD bare bukan pesan --reflog-message"
[ "$(git -C "$TMP/hasil-reflog-bare.git" reflog show --format=%gs main)" = "pesan bare" ] \
  || gagal "reflog branch bare bukan pesan --reflog-message"
git -C "$TMP/hasil-reflog-bare.git" config core.logAllRefUpdates > /dev/null 2>&1 \
  && gagal "core.logAllRefUpdates bare persisten di config hasil"
git -C "$TMP/hasil-reflog-bare.git" rev-parse -q --verify refs/tags/rilis-bare > /dev/null \
  || gagal "tag bareng bare reflog tidak ada"
"$BIN" --verify "$TMP/hasil-reflog-bare.git" "$TMP/repo-a" "$TMP/repo-b" > /dev/null \
  || gagal "verify bare ber-reflog-message tanpa flag harusnya lolos"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-bare-tanpa-reflog.git" \
  --bare --json > /dev/null || gagal "gabung bare tanpa reflog-message gagal"
[ -z "$(git -C "$TMP/hasil-bare-tanpa-reflog.git" reflog show --format=%gs main)" ] \
  || gagal "bare tanpa flag tiba-tiba punya reflog branch"
# separate-git-dir: reflog di git-dir terpisah
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-reflog-sep" \
  --separate-git-dir "$TMP/hasil-reflog-sep.git" \
  --reflog-message "pesan separate" --json > "$TMP/out59sep.json" \
  || gagal "gabung separate reflog-message gagal"
[ "$(git -C "$TMP/hasil-reflog-sep" reflog show --format=%gs main)" = "pesan separate" ] \
  || gagal "reflog separate bukan pesan --reflog-message"
grep -q "pesan separate" "$TMP/hasil-reflog-sep.git/logs/refs/heads/main" \
  || gagal "berkas reflog tidak di git-dir terpisah"
[ "$(cat "$TMP/hasil-reflog-sep/repo-a/isi.txt")" = "isi A" ] \
  || gagal "checkout separate reflog isi A salah"
"$BIN" --verify "$TMP/hasil-reflog-sep" "$TMP/repo-a" "$TMP/repo-b" > /dev/null \
  || gagal "verify separate ber-reflog-message tanpa flag harusnya lolos"
# gagal tengah sesudah commit gabungan (update-ref digagalkan):
# output dan git-dir terpisah dibersihkan, tidak ada reflog yatim
mkdir -p "$TMP/git-palsu59"
GIT_ASLI59="$(command -v git)"
cat > "$TMP/git-palsu59/git" <<EOF59
#!/bin/sh
if [ "\$1" = "update-ref" ]; then
  echo "update-ref sengaja digagalkan tes" >&2
  exit 1
fi
exec "$GIT_ASLI59" "\$@"
EOF59
chmod +x "$TMP/git-palsu59/git"
PATH="$TMP/git-palsu59:$PATH" "$BIN" "$TMP/repo-a" "$TMP/repo-b" \
  "$TMP/hasil-reflog-gagal" \
  --separate-git-dir "$TMP/hasil-reflog-gagal.git" \
  --reflog-message "pesan gagal" --json > "$TMP/out59gagal.json" 2>/dev/null \
  && gagal "update-ref gagal harusnya menggagalkan gabungan"
grep -q '"code":"merge_failed"' "$TMP/out59gagal.json" \
  || gagal "update-ref gagal tidak berkode merge_failed"
[ ! -e "$TMP/hasil-reflog-gagal" ] && [ ! -e "$TMP/hasil-reflog-gagal.git" ] \
  || gagal "reflog gagal output/git-dir terpisah tidak dibersihkan"
# help menyebut sintaks + contoh benar + kode
"$BIN" --help > "$TMP/help59.txt" || gagal "--help gagal"
grep -q -- "\[--reflog-message <text>\]" "$TMP/help59.txt" \
  || gagal "help tidak menyebut sintaks reflog-message"
grep -q 'hiji --reflog-message "merge for release"' "$TMP/help59.txt" \
  || gagal "help tidak ada contoh --reflog-message"
grep -q "hiji --reflog-message=-penting" "$TMP/help59.txt" \
  || gagal "help tidak ada contoh --reflog-message=-penting"
grep -q "invalid_reflog_message" "$TMP/help59.txt" \
  || gagal "help tidak menyebut invalid_reflog_message"
[ "$("$BIN" --version)" = "hiji 0.87.0" ] || gagal "version bukan hiji 0.87.0"
[ "$(cd "$TMP/repo-a" && git status --porcelain | wc -l)" -eq 0 ] \
  || gagal "repo A berubah sesudah tes reflog-message"
[ "$(cd "$TMP/repo-b" && git status --porcelain | wc -l)" -eq 0 ] \
  || gagal "repo B berubah sesudah tes reflog-message"


# 60. --depth <n>: batas kedalaman riwayat fetch
# sumber remote saja (padanan git clone --depth),
# sekali saja, bilangan bulat positif. Hasilnya
# dangkal dan bukan riwayat utuh: trailer
# Hiji-Depth tercatat dan verify melaporkannya
# apa adanya. Sumber lokal diambil penuh dengan
# peringatan stderr. JSON dry-run/gabung/verify
# selalu "depth": integer atau null.
# fixture linear 6 commit per sumber
for r in a b; do
  mkdir -p "$TMP/repo-depth-$r" && cd "$TMP/repo-depth-$r" \
    && git init -q -b main
  for i in 1 2 3 4 5 6; do
    echo "depth $r $i" > isi.txt && git add . \
      && git commit -qm "commit depth $r $i"
  done
done
URL60A="file://$TMP/repo-depth-a"
URL60B="file://$TMP/repo-depth-b"
# dry-run: json depth integer, teks jujur dangkal,
# tanpa menulis; tanpa flag depth null
"$BIN" "$URL60A" "$URL60B" "$TMP/hasil-depth-dry" \
  --depth 2 --dry-run --json > "$TMP/out60dry.json" \
  || gagal "dry-run depth gagal"
python3 - "$TMP/out60dry.json" <<'PYEOF60' || gagal "dry-run json depth salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and d["dry_run"] is True
assert d["depth"] == 2, d["depth"]
PYEOF60
[ ! -e "$TMP/hasil-depth-dry" ] || gagal "dry-run depth menulis output"
"$BIN" "$URL60A" "$URL60B" "$TMP/hasil-depth-dry" \
  --depth=50 --dry-run > "$TMP/out60dry.txt" \
  || gagal "dry-run depth teks gagal"
grep -q "depth: 50" "$TMP/out60dry.txt" \
  || gagal "dry-run teks depth tidak menyebut batas"
grep -q "bukan riwayat utuh" "$TMP/out60dry.txt" \
  || gagal "dry-run teks depth tidak jujur dangkal"
grep -q "every history" "$TMP/out60dry.txt" \
  && gagal "dry-run depth masih mengklaim every history"
[ ! -e "$TMP/hasil-depth-dry" ] || gagal "dry-run depth teks menulis output"
"$BIN" "$URL60A" "$URL60B" "$TMP/hasil-depth-dry" \
  --dry-run --json > "$TMP/out60dry2.json" \
  || gagal "dry-run tanpa depth gagal"
grep -q '"depth":null' "$TMP/out60dry2.json" \
  || gagal "dry-run json tanpa depth bukan null"
# gabung remote depth kecil: commit terpotong
# terbukti, shallow, trailer, checkout terbaru
"$BIN" "$URL60A" "$URL60B" "$TMP/hasil-depth" \
  --depth 2 --json > "$TMP/out60.json" \
  || gagal "gabung depth remote gagal"
python3 - "$TMP/out60.json" <<'PYEOF60B' || gagal "json gabung depth salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and d["depth"] == 2, d
assert [s["commits"] for s in d["sources"]] == [2, 2], d["sources"]
PYEOF60B
[ "$(git -C "$TMP/hasil-depth" rev-parse --is-shallow-repository)" = "true" ] \
  || gagal "hasil depth tidak shallow"
[ "$(git -C "$TMP/hasil-depth" rev-list --count HEAD)" = "5" ] \
  || gagal "hasil depth jumlah commit bukan 5 (gabungan + 2 + 2)"
git -C "$TMP/hasil-depth" log -1 --format=%B | grep -qx "Hiji-Depth: 2" \
  || gagal "trailer Hiji-Depth: 2 tidak tercatat"
git -C "$TMP/hasil-depth" log --format=%s | grep -qx "commit depth a 6" \
  || gagal "commit terbaru depth a tidak ada"
git -C "$TMP/hasil-depth" log --format=%s | grep -qx "commit depth a 1" \
  && gagal "commit lama depth a ikut terambil, depth tidak memotong"
[ "$(cat "$TMP/hasil-depth/repo-depth-a/isi.txt")" = "depth a 6" ] \
  || gagal "checkout hasil depth isi terbaru salah"
# verify hasil depth tanpa flag: lolos dangkal,
# tidak mengklaim utuh, tidak meng-unshallow
"$BIN" --verify "$TMP/hasil-depth" "$URL60A" "$URL60B" \
  > "$TMP/out60verify.txt" || gagal "verify hasil depth harusnya lolos"
grep -q "lolos (dangkal, depth 2, bukan riwayat utuh)" "$TMP/out60verify.txt" \
  || gagal "verify depth tidak melaporkan dangkal"
grep -q "riwayat dangkal terjangkau (depth 2, bukan utuh)" "$TMP/out60verify.txt" \
  || gagal "verify depth per sumber tidak dangkal"
grep -q "utuh terhadap" "$TMP/out60verify.txt" \
  && gagal "verify depth masih mengklaim utuh"
[ "$(git -C "$TMP/hasil-depth" rev-list --count HEAD)" = "5" ] \
  || gagal "verify diam-diam melengkapi riwayat hasil depth"
[ "$(git -C "$TMP/hasil-depth" rev-parse --is-shallow-repository)" = "true" ] \
  || gagal "verify menghilangkan shallow hasil depth"
"$BIN" --verify "$TMP/hasil-depth" "$URL60A" "$URL60B" --json \
  > "$TMP/out60verify.json" || gagal "verify json hasil depth gagal"
python3 - "$TMP/out60verify.json" <<'PYEOF60C' || gagal "verify json depth salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and d["depth"] == 2, d
assert [s["shallow"] for s in d["sources"]] == [True, True], d["sources"]
assert [s["commits"] for s in d["sources"]] == [2, 2], d["sources"]
PYEOF60C
"$BIN" --verify --strict "$TMP/hasil-depth" "$URL60A" "$URL60B" \
  > "$TMP/out60strict.txt" || gagal "verify strict hasil depth harusnya lolos"
grep -q "verify strict lolos (dangkal, depth 2, bukan riwayat utuh)" \
  "$TMP/out60strict.txt" || gagal "verify strict depth tidak jujur dangkal"
# bentuk sama-dengan setara bentuk spasi
"$BIN" "$URL60A" "$URL60B" "$TMP/hasil-depth-sama" \
  --depth=2 --json > /dev/null || gagal "gabung depth=2 gagal"
[ "$(git -C "$TMP/hasil-depth-sama" rev-list --count HEAD)" = "5" ] \
  || gagal "depth=2 tidak setara --depth 2"
# tanpa depth remote penuh seperti lama
"$BIN" "$URL60A" "$URL60B" "$TMP/hasil-depth-penuh" --json \
  > "$TMP/out60penuh.json" || gagal "gabung remote tanpa depth gagal"
grep -q '"depth":null' "$TMP/out60penuh.json" \
  || gagal "json gabung tanpa depth bukan null"
[ "$(git -C "$TMP/hasil-depth-penuh" rev-parse --is-shallow-repository)" = "false" ] \
  || gagal "gabung tanpa depth jadi shallow"
[ "$(git -C "$TMP/hasil-depth-penuh" rev-list --count HEAD)" = "13" ] \
  || gagal "gabung tanpa depth jumlah commit bukan 13"
git -C "$TMP/hasil-depth-penuh" log -1 --format=%B | grep -q "Hiji-Depth" \
  && gagal "gabung tanpa depth punya trailer Hiji-Depth"
"$BIN" --verify "$TMP/hasil-depth-penuh" "$URL60A" "$URL60B" --json \
  > "$TMP/out60penuhv.json" || gagal "verify hasil penuh gagal"
python3 - "$TMP/out60penuhv.json" <<'PYEOF60D' || gagal "verify json penuh salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and d["depth"] is None, d
assert [s["shallow"] for s in d["sources"]] == [False, False], d["sources"]
PYEOF60D
# sumber lokal: depth tidak diterapkan, peringatan
# stderr, riwayat penuh, tanpa trailer
"$BIN" "$TMP/repo-depth-a" "$TMP/repo-depth-b" "$TMP/hasil-depth-lokal" \
  --depth 2 --json > "$TMP/out60lokal.json" 2> "$TMP/err60lokal.txt" \
  || gagal "gabung depth sumber lokal gagal"
grep -q '"depth":2' "$TMP/out60lokal.json" \
  || gagal "json depth lokal bukan integer 2"
grep -q "tidak diterapkan ke sumber lokal" "$TMP/err60lokal.txt" \
  || gagal "depth lokal tanpa peringatan stderr"
[ "$(git -C "$TMP/hasil-depth-lokal" rev-parse --is-shallow-repository)" = "false" ] \
  || gagal "hasil depth lokal jadi shallow"
[ "$(git -C "$TMP/hasil-depth-lokal" rev-list --count HEAD)" = "13" ] \
  || gagal "riwayat lokal ikut terpotong depth"
git -C "$TMP/hasil-depth-lokal" log -1 --format=%B | grep -q "Hiji-Depth" \
  && gagal "depth lokal tanpa fetch remote punya trailer Hiji-Depth"
"$BIN" --verify "$TMP/hasil-depth-lokal" \
  "$TMP/repo-depth-a" "$TMP/repo-depth-b" > "$TMP/out60lokalv.txt" \
  || gagal "verify hasil depth lokal gagal"
grep -q "utuh terhadap" "$TMP/out60lokalv.txt" \
  || gagal "verify depth lokal tidak utuh apa adanya"
# campuran lokal + remote: lokal utuh, remote dangkal
"$BIN" "$TMP/repo-depth-a" "$URL60B" "$TMP/hasil-depth-campur" \
  --depth 2 > "$TMP/out60campur.txt" 2> "$TMP/err60campur.txt" \
  || gagal "gabung depth campuran gagal"
grep -q "tidak diterapkan ke sumber lokal" "$TMP/err60campur.txt" \
  || gagal "depth campuran tanpa peringatan lokal"
grep -q "BUKAN riwayat utuh" "$TMP/out60campur.txt" \
  || gagal "ringkasan depth campuran tidak jujur dangkal"
[ "$(git -C "$TMP/hasil-depth-campur" rev-list --count HEAD)" = "9" ] \
  || gagal "hasil depth campuran jumlah commit bukan 9 (gabungan + 6 + 2)"
"$BIN" --verify "$TMP/hasil-depth-campur" "$TMP/repo-depth-a" "$URL60B" \
  > "$TMP/out60campurv.txt" || gagal "verify depth campuran gagal"
grep -q "repo-depth-a/ .* riwayat utuh" "$TMP/out60campurv.txt" \
  || gagal "verify campuran sumber lokal tidak utuh"
grep -q "repo-depth-b/ .* riwayat dangkal terjangkau (depth 2, bukan utuh)" \
  "$TMP/out60campurv.txt" || gagal "verify campuran sumber remote tidak dangkal"
# depth lebih besar dari riwayat: tidak shallow,
# trailer tercatat, verify utuh dengan catatan
"$BIN" "$URL60A" "$URL60B" "$TMP/hasil-depth-besar" \
  --depth 50 > "$TMP/out60besar.txt" || gagal "gabung depth 50 gagal"
grep -q "tidak shallow" "$TMP/out60besar.txt" \
  || gagal "ringkasan depth besar tidak jujur tidak shallow"
[ "$(git -C "$TMP/hasil-depth-besar" rev-parse --is-shallow-repository)" = "false" ] \
  || gagal "depth 50 atas riwayat 6 jadi shallow"
[ "$(git -C "$TMP/hasil-depth-besar" rev-list --count HEAD)" = "13" ] \
  || gagal "depth 50 jumlah commit bukan penuh 13"
"$BIN" --verify "$TMP/hasil-depth-besar" "$URL60A" "$URL60B" \
  > "$TMP/out60besarv.txt" || gagal "verify depth besar gagal"
grep -q "trailer Hiji-Depth: 50 tercatat, tapi repo output sekarang tidak shallow" \
  "$TMP/out60besarv.txt" || gagal "verify depth besar tanpa catatan trailer"
grep -q "utuh terhadap" "$TMP/out60besarv.txt" \
  || gagal "verify depth besar tidak utuh apa adanya"
# nilai tidak sah: invalid_depth sebelum menulis,
# stdout json murni, stderr kosong
depth_buruk60() {
  "$BIN" "$URL60A" "$URL60B" "$TMP/hasil-depth-buruk" \
    "$@" --json > "$TMP/out60buruk.json" 2> "$TMP/err60buruk.txt" \
    && gagal "depth tidak sah [$*] harusnya gagal"
  grep -q '"code":"invalid_depth"' "$TMP/out60buruk.json" \
    || gagal "depth tidak sah [$*] tidak berkode invalid_depth"
  python3 -c "import json,sys; json.load(open(sys.argv[1]))" \
    "$TMP/out60buruk.json" \
    || gagal "depth tidak sah [$*] stdout bukan json murni"
  [ ! -s "$TMP/err60buruk.txt" ] \
    || gagal "depth tidak sah [$*] stderr tidak kosong saat json"
  [ ! -e "$TMP/hasil-depth-buruk" ] \
    || gagal "depth tidak sah [$*] menulis output"
}
depth_buruk60 --depth 0
depth_buruk60 --depth=-1
depth_buruk60 --depth -1
depth_buruk60 --depth 1.5
depth_buruk60 --depth abc
depth_buruk60 --depth=
depth_buruk60 --depth 2147483648
depth_buruk60 --depth 99999999999999999999
depth_buruk60 --depth 2 --depth=3
depth_buruk60 --depth 2 --unshallow
depth_buruk60 --unshallow
# nilai hilang di akhir argumen
"$BIN" "$URL60A" "$URL60B" "$TMP/hasil-depth-buruk" --json --depth \
  > "$TMP/out60buruk.json" 2>/dev/null \
  && gagal "depth tanpa nilai harusnya gagal"
grep -q '"code":"invalid_depth"' "$TMP/out60buruk.json" \
  || gagal "depth tanpa nilai tidak berkode invalid_depth"
[ ! -e "$TMP/hasil-depth-buruk" ] || gagal "depth tanpa nilai menulis output"
# bareng --verify ditolak satu kode, pesan menyebut verify
"$BIN" --verify "$TMP/hasil-depth" "$URL60A" "$URL60B" \
  --depth 2 --json > "$TMP/out60v.json" 2>/dev/null \
  && gagal "verify bareng --depth harusnya gagal"
grep -q '"code":"invalid_depth"' "$TMP/out60v.json" \
  || gagal "verify bareng depth tidak berkode invalid_depth"
grep -q -- "--verify" "$TMP/out60v.json" \
  || gagal "verify bareng depth pesan tidak menyebut verify"
# manusia: exit bukan nol, pesan jelas di stderr
"$BIN" "$URL60A" "$URL60B" "$TMP/hasil-depth-buruk" --depth 0 \
  > /dev/null 2> "$TMP/err60manusia.txt" \
  && gagal "depth 0 manusia harusnya gagal"
grep -q -- "--depth butuh bilangan bulat positif" "$TMP/err60manusia.txt" \
  || gagal "depth 0 pesan manusia tidak jelas"
[ ! -e "$TMP/hasil-depth-buruk" ] || gagal "depth 0 manusia menulis output"
# help menyebut sintaks + contoh benar + kode
"$BIN" --help > "$TMP/help60.txt" || gagal "--help gagal"
grep -q -- "\[--depth <n>\]" "$TMP/help60.txt" \
  || gagal "help tidak menyebut sintaks depth"
grep -q "hiji --depth 50" "$TMP/help60.txt" \
  || gagal "help tidak ada contoh --depth 50"
grep -q "hiji --depth=50" "$TMP/help60.txt" \
  || gagal "help tidak ada contoh --depth=50"
grep -q "invalid_depth" "$TMP/help60.txt" \
  || gagal "help tidak menyebut invalid_depth"
[ "$("$BIN" --version)" = "hiji 0.87.0" ] || gagal "version bukan hiji 0.87.0"
[ "$(cd "$TMP/repo-depth-a" && git status --porcelain | wc -l)" -eq 0 ] \
  || gagal "repo depth A berubah sesudah tes depth"
[ "$(cd "$TMP/repo-depth-b" && git status --porcelain | wc -l)" -eq 0 ] \
  || gagal "repo depth B berubah sesudah tes depth"

# 61. --jobs <n>: sumber diambil paralel maks n
# bersamaan, hasil identik --jobs 1 (parent,
# trailer, folder, pesan urutan masukan), bawaan
# 1, field jobs integer di dry-run+gabung JSON,
# satu sumber gagal output bersih tanpa sukses
# palsu, nilai rusak invalid_jobs sebelum
# menulis, bareng --verify ditolak.
for r in a b c d; do
  mkdir -p "$TMP/repo-jobs-$r" && cd "$TMP/repo-jobs-$r" \
    && git init -q -b main
  for i in 1 2 3; do
    echo "jobs $r $i" > isi.txt && git add . \
      && git commit -qm "commit jobs $r $i"
  done
done
# dry-run: json jobs integer, teks menyebut jobs,
# tanpa menulis; tanpa flag jobs 1
"$BIN" --output "$TMP/hasil-jobs-dry" \
  "$TMP/repo-jobs-a" "$TMP/repo-jobs-b" \
  --jobs 4 --dry-run --json > "$TMP/out61dry.json" \
  || gagal "dry-run jobs gagal"
python3 - "$TMP/out61dry.json" <<'PYEOF61' || gagal "dry-run json jobs salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and d["jobs"] == 4, d
PYEOF61
[ ! -e "$TMP/hasil-jobs-dry" ] || gagal "dry-run jobs menulis output"
"$BIN" --output "$TMP/hasil-jobs-dry" \
  "$TMP/repo-jobs-a" "$TMP/repo-jobs-b" \
  --jobs=4 --dry-run > "$TMP/out61dry.txt" \
  || gagal "dry-run jobs teks gagal"
grep -q "jobs: 4" "$TMP/out61dry.txt" \
  || gagal "dry-run teks jobs tidak menyebut jumlah"
[ ! -e "$TMP/hasil-jobs-dry" ] || gagal "dry-run jobs teks menulis output"
"$BIN" --output "$TMP/hasil-jobs-dry" \
  "$TMP/repo-jobs-a" "$TMP/repo-jobs-b" \
  --dry-run --json > "$TMP/out61dry2.json" \
  || gagal "dry-run tanpa jobs gagal"
grep -q '"jobs":1' "$TMP/out61dry2.json" \
  || gagal "dry-run json tanpa jobs bukan 1"
# gabung jobs 1 vs jobs 4 tanggal sama: commit
# gabungan, parent, trailer, folder identik
"$BIN" --output "$TMP/hasil-jobs-1" \
  "$TMP/repo-jobs-a" "$TMP/repo-jobs-b" \
  "$TMP/repo-jobs-c" "$TMP/repo-jobs-d" \
  --jobs 1 --date "2026-12-28T16:01:00+07:00" --json \
  > "$TMP/out61j1.json" || gagal "gabung jobs 1 gagal"
"$BIN" --output "$TMP/hasil-jobs-4" \
  "$TMP/repo-jobs-a" "$TMP/repo-jobs-b" \
  "$TMP/repo-jobs-c" "$TMP/repo-jobs-d" \
  --jobs=4 --date "2026-12-28T16:01:00+07:00" --json \
  > "$TMP/out61j4.json" || gagal "gabung jobs 4 gagal"
python3 - "$TMP/out61j1.json" "$TMP/out61j4.json" <<'PYEOF61B' || gagal "json gabung jobs salah"
import json, sys
d1 = json.load(open(sys.argv[1]))
d4 = json.load(open(sys.argv[2]))
assert d1["ok"] is True and d1["jobs"] == 1, d1
assert d4["ok"] is True and d4["jobs"] == 4, d4
assert d1["merge_commit"] == d4["merge_commit"], (d1, d4)
assert d1["sources"] == d4["sources"], (d1, d4)
PYEOF61B
[ "$(git -C "$TMP/hasil-jobs-1" rev-parse HEAD)" = \
  "$(git -C "$TMP/hasil-jobs-4" rev-parse HEAD)" ] \
  || gagal "commit gabungan jobs 4 tidak identik jobs 1"
[ "$(git -C "$TMP/hasil-jobs-1" rev-list --parents -n 1 HEAD)" = \
  "$(git -C "$TMP/hasil-jobs-4" rev-list --parents -n 1 HEAD)" ] \
  || gagal "urutan parent jobs 4 tidak identik jobs 1"
[ "$(git -C "$TMP/hasil-jobs-1" log -1 --format=%B)" = \
  "$(git -C "$TMP/hasil-jobs-4" log -1 --format=%B)" ] \
  || gagal "pesan/trailer jobs 4 tidak identik jobs 1"
git -C "$TMP/hasil-jobs-4" log -1 --format=%B \
  | grep -c "^Hiji-Source: " | grep -qx 4 \
  || gagal "trailer Hiji-Source jobs 4 bukan 4"
for r in a b c d; do
  [ "$(cat "$TMP/hasil-jobs-4/repo-jobs-$r/isi.txt")" = "jobs $r 3" ] \
    || gagal "folder jobs 4 repo-jobs-$r salah"
done
[ -z "$(find "$TMP/hasil-jobs-4/.git" -maxdepth 1 -name 'hiji-jobs-*')" ] \
  || gagal "staging jobs tertinggal di .git hasil"
"$BIN" --verify "$TMP/hasil-jobs-4" \
  "$TMP/repo-jobs-a" "$TMP/repo-jobs-b" \
  "$TMP/repo-jobs-c" "$TMP/repo-jobs-d" --json \
  > "$TMP/out61verify.json" || gagal "verify hasil jobs 4 gagal"
grep -q '"ok":true' "$TMP/out61verify.json" \
  || gagal "verify hasil jobs 4 tidak ok"
# tanpa flag jobs 1 di json gabung, perilaku lama
"$BIN" "$TMP/repo-jobs-a" "$TMP/repo-jobs-b" \
  "$TMP/hasil-jobs-tanpa" --json > "$TMP/out61tanpa.json" \
  || gagal "gabung tanpa jobs gagal"
grep -q '"jobs":1' "$TMP/out61tanpa.json" \
  || gagal "json gabung tanpa jobs bukan 1"
# verbose tetap stderr, stdout json murni
"$BIN" "$TMP/repo-jobs-a" "$TMP/repo-jobs-b" \
  "$TMP/hasil-jobs-verbose" --jobs 2 --verbose --json \
  > "$TMP/out61verbose.json" 2> "$TMP/err61verbose.txt" \
  || gagal "gabung jobs verbose gagal"
python3 - "$TMP/out61verbose.json" <<'PYEOF61C' || gagal "stdout jobs verbose bukan json murni"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and d["jobs"] == 2, d
PYEOF61C
grep -q "^verbose: jobs: 2" "$TMP/err61verbose.txt" \
  || gagal "verbose jobs tidak di stderr"
grep -q "verbose:" "$TMP/out61verbose.json" \
  && gagal "verbose jobs bocor ke stdout"
# depth + jobs: batas shallow tetap persis
"$BIN" "$URL60A" "$URL60B" "$TMP/hasil-jobs-depth" \
  --depth 2 --jobs 2 --json > "$TMP/out61depth.json" \
  || gagal "gabung depth jobs gagal"
grep -q '"depth":2,"filter":null,"jobs":2' "$TMP/out61depth.json" \
  || gagal "json depth jobs salah"
[ "$(git -C "$TMP/hasil-jobs-depth" rev-parse --is-shallow-repository)" = "true" ] \
  || gagal "hasil depth jobs tidak shallow"
[ "$(git -C "$TMP/hasil-jobs-depth" rev-list --count HEAD)" = "5" ] \
  || gagal "hasil depth jobs jumlah commit bukan 5"
"$BIN" --verify "$TMP/hasil-jobs-depth" "$URL60A" "$URL60B" \
  > /dev/null || gagal "verify hasil depth jobs gagal"
# satu sumber gagal di tengah: exit bukan nol,
# error menyebut sumbernya, output dibersihkan
# (folder kosong yang sudah ada tetap kosong),
# tanpa sukses palsu di json
mkdir -p "$TMP/hasil-jobs-gagal"
"$BIN" --output "$TMP/hasil-jobs-gagal" \
  "$TMP/repo-jobs-a" "$TMP/repo-jobs-tidak-ada" \
  "$TMP/repo-jobs-b" --jobs 3 --json \
  > "$TMP/out61gagal.json" 2> "$TMP/err61gagal.txt" \
  && gagal "jobs sumber gagal harusnya gagal"
python3 - "$TMP/out61gagal.json" <<'PYEOF61D' || gagal "json jobs gagal salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is False, d
assert "repo-jobs-tidak-ada" in d["failures"][0]["message"], d
PYEOF61D
[ -z "$(ls -A "$TMP/hasil-jobs-gagal")" ] \
  || gagal "output jobs gagal tidak dibersihkan"
"$BIN" --output "$TMP/hasil-jobs-gagal-baru" \
  "$TMP/repo-jobs-a" "$TMP/repo-jobs-tidak-ada" \
  "$TMP/repo-jobs-b" --jobs 3 \
  > /dev/null 2> "$TMP/err61gagal2.txt" \
  && gagal "jobs sumber gagal manusia harusnya gagal"
grep -q "repo-jobs-tidak-ada" "$TMP/err61gagal2.txt" \
  || gagal "error jobs gagal tidak menyebut sumbernya"
[ ! -e "$TMP/hasil-jobs-gagal-baru" ] \
  || gagal "output jobs gagal baru tertinggal"
# nilai tidak sah: invalid_jobs sebelum menulis,
# stdout json murni, stderr kosong
jobs_buruk61() {
  "$BIN" "$TMP/repo-jobs-a" "$TMP/repo-jobs-b" \
    "$TMP/hasil-jobs-buruk" \
    "$@" --json > "$TMP/out61buruk.json" 2> "$TMP/err61buruk.txt" \
    && gagal "jobs tidak sah [$*] harusnya gagal"
  grep -q '"code":"invalid_jobs"' "$TMP/out61buruk.json" \
    || gagal "jobs tidak sah [$*] tidak berkode invalid_jobs"
  python3 -c "import json,sys; json.load(open(sys.argv[1]))" \
    "$TMP/out61buruk.json" \
    || gagal "jobs tidak sah [$*] stdout bukan json murni"
  [ ! -s "$TMP/err61buruk.txt" ] \
    || gagal "jobs tidak sah [$*] stderr tidak kosong saat json"
  [ ! -e "$TMP/hasil-jobs-buruk" ] \
    || gagal "jobs tidak sah [$*] menulis output"
}
jobs_buruk61 --jobs 0
jobs_buruk61 --jobs 17
jobs_buruk61 --jobs=-1
jobs_buruk61 --jobs -1
jobs_buruk61 --jobs 1.5
jobs_buruk61 --jobs abc
jobs_buruk61 --jobs=
jobs_buruk61 --jobs 99999999999999999999
jobs_buruk61 --jobs 2 --jobs=4
# nilai hilang di akhir argumen
"$BIN" "$TMP/repo-jobs-a" "$TMP/repo-jobs-b" \
  "$TMP/hasil-jobs-buruk" --json --jobs \
  > "$TMP/out61buruk.json" 2>/dev/null \
  && gagal "jobs tanpa nilai harusnya gagal"
grep -q '"code":"invalid_jobs"' "$TMP/out61buruk.json" \
  || gagal "jobs tanpa nilai tidak berkode invalid_jobs"
[ ! -e "$TMP/hasil-jobs-buruk" ] || gagal "jobs tanpa nilai menulis output"
# bareng --verify ditolak satu kode, pesan menyebut verify
"$BIN" --verify "$TMP/hasil-jobs-4" \
  "$TMP/repo-jobs-a" "$TMP/repo-jobs-b" \
  "$TMP/repo-jobs-c" "$TMP/repo-jobs-d" \
  --jobs 2 --json > "$TMP/out61v.json" 2>/dev/null \
  && gagal "verify bareng --jobs harusnya gagal"
grep -q '"code":"invalid_jobs"' "$TMP/out61v.json" \
  || gagal "verify bareng jobs tidak berkode invalid_jobs"
grep -q -- "--verify" "$TMP/out61v.json" \
  || gagal "verify bareng jobs pesan tidak menyebut verify"
# manusia: exit bukan nol, pesan jelas di stderr
"$BIN" "$TMP/repo-jobs-a" "$TMP/repo-jobs-b" \
  "$TMP/hasil-jobs-buruk" --jobs 0 \
  > /dev/null 2> "$TMP/err61manusia.txt" \
  && gagal "jobs 0 manusia harusnya gagal"
grep -q -- "--jobs butuh bilangan bulat 1 sampai 16" \
  "$TMP/err61manusia.txt" \
  || gagal "jobs 0 pesan manusia tidak jelas"
[ ! -e "$TMP/hasil-jobs-buruk" ] || gagal "jobs 0 manusia menulis output"
# help menyebut sintaks + contoh benar + kode
"$BIN" --help > "$TMP/help61.txt" || gagal "--help gagal"
grep -q -- "\[--jobs <n>\]" "$TMP/help61.txt" \
  || gagal "help tidak menyebut sintaks jobs"
grep -q "hiji --jobs 4" "$TMP/help61.txt" \
  || gagal "help tidak ada contoh --jobs 4"
grep -q "hiji --jobs=4" "$TMP/help61.txt" \
  || gagal "help tidak ada contoh --jobs=4"
grep -q "invalid_jobs" "$TMP/help61.txt" \
  || gagal "help tidak menyebut invalid_jobs"
[ "$("$BIN" --version)" = "hiji 0.87.0" ] || gagal "version bukan hiji 0.87.0"
for r in a b c d; do
  [ "$(cd "$TMP/repo-jobs-$r" && git status --porcelain | wc -l)" -eq 0 ] \
    || gagal "repo jobs $r berubah sesudah tes jobs"
done

# 62. --filter <spec>: partial clone sumber remote
# saja (padanan git clone --filter), daftar putih
# blob:none/tree:0/blob:limit=<ukuran>, trailer
# Hiji-Filter + promisor, verify parsial jujur,
# json selalu "filter": string atau null.
for r in a b; do
  mkdir -p "$TMP/repo-filter-$r" && cd "$TMP/repo-filter-$r" \
    && git init -q -b main \
    && git config user.email "tes@hiji" && git config user.name "Tes" \
    && echo "lama $r" > isi.txt && git add . \
    && git commit -qm "commit filter $r lama" \
    && echo "baru $r" > isi.txt && git commit -qam "commit filter $r baru" \
    && git config uploadpack.allowFilter true || gagal "fixture filter $r gagal"
done
URL62A="file://$TMP/repo-filter-a"
URL62B="file://$TMP/repo-filter-b"
"$BIN" "$URL62A" "$URL62B" "$TMP/hasil-filter-dry" \
  --filter=blob:none --dry-run --json > "$TMP/out62dry.json" \
  || gagal "dry-run filter gagal"
grep -q '"filter":"blob:none"' "$TMP/out62dry.json" \
  || gagal "dry-run json filter salah"
[ ! -e "$TMP/hasil-filter-dry" ] || gagal "dry-run filter menulis output"
"$BIN" "$URL62A" "$URL62B" "$TMP/hasil-filter-dry" \
  --filter blob:limit=1m --dry-run > "$TMP/out62dry.txt" \
  || gagal "dry-run filter teks gagal"
grep -q "filter: blob:limit=1m" "$TMP/out62dry.txt" \
  || gagal "dry-run teks filter tidak menyebut spec"
[ ! -e "$TMP/hasil-filter-dry" ] || gagal "dry-run filter teks menulis output"
"$BIN" "$URL62A" "$URL62B" "$TMP/hasil-filter-dry" \
  --dry-run --json > "$TMP/out62dry2.json" \
  || gagal "dry-run tanpa filter gagal"
grep -q '"filter":null' "$TMP/out62dry2.json" \
  || gagal "dry-run json tanpa filter bukan null"
# gabung remote file:// berfilter: trailer +
# promisor tercatat, verify parsial + json filter
"$BIN" "$URL62A" "$URL62B" "$TMP/hasil-filter" \
  --filter=blob:none --no-checkout --json > "$TMP/out62.json" \
  || gagal "gabung filter gagal"
grep -q '"filter":"blob:none"' "$TMP/out62.json" \
  || gagal "gabung json filter salah"
git -C "$TMP/hasil-filter" log -1 --format=%B \
  | grep -q "^Hiji-Filter: blob:none$" \
  || gagal "trailer Hiji-Filter tidak tercatat"
[ "$(git -C "$TMP/hasil-filter" config remote.hiji-promisor-1.promisor)" = "true" ] \
  || gagal "promisor sumber 1 tidak tercatat"
[ "$(git -C "$TMP/hasil-filter" config remote.hiji-promisor-1.partialclonefilter)" = "blob:none" ] \
  || gagal "partialclonefilter sumber 1 salah"
"$BIN" --verify "$TMP/hasil-filter" "$URL62A" "$URL62B" \
  --json > "$TMP/out62v.json" || gagal "verify hasil filter gagal"
grep -q '"filter":"blob:none"' "$TMP/out62v.json" \
  || gagal "verify json filter salah"
"$BIN" --verify "$TMP/hasil-filter" "$URL62A" "$URL62B" \
  > "$TMP/out62v.txt" || gagal "verify teks hasil filter gagal"
grep -q "parsial" "$TMP/out62v.txt" \
  || gagal "verify teks tidak mengaku parsial"
# sumber lokal: peringatan stderr, tanpa trailer
"$BIN" "$TMP/repo-filter-a" "$TMP/repo-filter-b" \
  "$TMP/hasil-filter-lokal" --filter=tree:0 \
  > /dev/null 2> "$TMP/err62lokal.txt" \
  || gagal "gabung filter lokal gagal"
grep -q "tidak diterapkan ke sumber lokal" "$TMP/err62lokal.txt" \
  || gagal "peringatan filter lokal tidak tampil"
git -C "$TMP/hasil-filter-lokal" log -1 --format=%B \
  | grep -q "Hiji-Filter" && gagal "filter lokal tidak boleh bertrailer"
# spec rusak: satu kode invalid_filter, tanpa menulis
filter_buruk62() {
  "$BIN" "$URL62A" "$URL62B" "$TMP/hasil-filter-buruk" \
    "$@" --json > "$TMP/out62buruk.json" 2> "$TMP/err62buruk.txt" \
    && gagal "filter tidak sah [$*] harusnya gagal"
  grep -q '"code":"invalid_filter"' "$TMP/out62buruk.json" \
    || gagal "filter tidak sah [$*] tidak berkode invalid_filter"
  [ ! -e "$TMP/hasil-filter-buruk" ] \
    || gagal "filter tidak sah [$*] menulis output"
}
filter_buruk62 --filter=
filter_buruk62 --filter ngarang
filter_buruk62 --filter blob:all
filter_buruk62 --filter tree:1
filter_buruk62 --filter blob:limit=0
filter_buruk62 --filter blob:limit=1x
filter_buruk62 --filter=--upload-pack=evil
filter_buruk62 --filter blob:none --filter=tree:0
"$BIN" "$URL62A" "$URL62B" "$TMP/hasil-filter-buruk" \
  --json --filter > "$TMP/out62buruk.json" 2>/dev/null \
  && gagal "filter tanpa nilai harusnya gagal"
grep -q '"code":"invalid_filter"' "$TMP/out62buruk.json" \
  || gagal "filter tanpa nilai tidak berkode invalid_filter"
[ ! -e "$TMP/hasil-filter-buruk" ] || gagal "filter tanpa nilai menulis output"
"$BIN" --verify "$TMP/hasil-filter" "$URL62A" "$URL62B" \
  --filter=blob:none --json > "$TMP/out62vv.json" 2>/dev/null \
  && gagal "verify bareng --filter harusnya gagal"
grep -q '"code":"invalid_filter"' "$TMP/out62vv.json" \
  || gagal "verify bareng filter tidak berkode invalid_filter"
"$BIN" --help > "$TMP/help62.txt" || gagal "--help gagal"
grep -q -- "\[--filter <spec>\]" "$TMP/help62.txt" \
  || gagal "help tidak menyebut sintaks filter"
grep -q "invalid_filter" "$TMP/help62.txt" \
  || gagal "help tidak menyebut invalid_filter"
[ "$("$BIN" --version)" = "hiji 0.87.0" ] || gagal "version bukan hiji 0.87.0"


# 63. --timeout <detik>: batas ambil sumber remote
# per sumber (Mazu/Takemikazuchi/Vishnu/Erlang/
# Jord/Susanoo/Fujin/Izanagi), json "timeout".
URL63A="file://$TMP/repo-filter-a"
URL63B="file://$TMP/repo-filter-b"
"$BIN" "$URL63A" "$URL63B" "$TMP/hasil-timeout-dry" \
  --timeout 30 --dry-run --json > "$TMP/out63dry.json" \
  || gagal "dry-run timeout gagal"
grep -q '"timeout":30' "$TMP/out63dry.json" \
  || gagal "dry-run json timeout salah"
[ ! -e "$TMP/hasil-timeout-dry" ] || gagal "dry-run timeout menulis output"
"$BIN" "$URL63A" "$URL63B" "$TMP/hasil-timeout" \
  --timeout=30 --json > "$TMP/out63.json" \
  || gagal "gabung timeout gagal"
grep -q '"timeout":30' "$TMP/out63.json" \
  || gagal "json timeout salah"
git -C "$TMP/hasil-timeout" log -1 --format=%B \
  | grep -q "^Hiji-Timeout: 30$" \
  || gagal "trailer Hiji-Timeout tidak tercatat"
"$BIN" --verify "$TMP/hasil-timeout" "$URL63A" "$URL63B" --json \
  > "$TMP/out63verify.json" || gagal "verify hasil timeout gagal"
# sumber lokal: peringatan, tanpa trailer
"$BIN" "$TMP/repo-filter-a" "$TMP/repo-filter-b" "$TMP/hasil-timeout-lokal" \
  --timeout 30 > "$TMP/out63lokal.txt" 2> "$TMP/err63lokal.txt" \
  || gagal "gabung timeout lokal gagal"
grep -q "tidak diterapkan ke sumber lokal" "$TMP/err63lokal.txt" \
  || gagal "peringatan timeout lokal tidak tampil"
git -C "$TMP/hasil-timeout-lokal" log -1 --format=%B \
  | grep -q "Hiji-Timeout" && gagal "timeout lokal tidak boleh bertrailer"
# fetch lambat diputus: transport ext tidur 5 detik,
# batas 1 detik, harus gagal cepat berkode
# fetch_timeout dan output dibersihkan (Susanoo)
MULAI63=$(date +%s)
GIT_ALLOW_PROTOCOL=ext "$BIN" "ext::sleep 5" "$URL63B" \
  "$TMP/hasil-timeout-lambat" --timeout 1 --json \
  > "$TMP/out63lambat.json" 2> "$TMP/err63lambat.txt" \
  && gagal "fetch lambat harusnya gagal timeout"
SELESAI63=$(date +%s)
[ $((SELESAI63 - MULAI63)) -lt 5 ] \
  || gagal "timeout tidak memutus fetch lambat"
grep -q '"code":"fetch_timeout"' "$TMP/out63lambat.json" \
  || gagal "fetch lambat tidak berkode fetch_timeout"
[ ! -e "$TMP/hasil-timeout-lambat" ] \
  || gagal "output fetch timeout tidak dibersihkan"
# nilai rusak: invalid_timeout, tanpa menulis
timeout_buruk63() {
  "$BIN" "$URL63A" "$URL63B" "$TMP/hasil-timeout-buruk" \
    "$@" --json > "$TMP/out63buruk.json" 2> "$TMP/err63buruk.txt" \
    && gagal "timeout tidak sah [$*] harusnya gagal"
  grep -q '"code":"invalid_timeout"' "$TMP/out63buruk.json" \
    || gagal "timeout tidak sah [$*] tidak berkode invalid_timeout"
  [ ! -e "$TMP/hasil-timeout-buruk" ] \
    || gagal "timeout tidak sah [$*] menulis output"
}
timeout_buruk63 --timeout=
timeout_buruk63 --timeout 0
timeout_buruk63 --timeout -1
timeout_buruk63 --timeout 1.5
timeout_buruk63 --timeout abc
timeout_buruk63 --timeout 86401
timeout_buruk63 --timeout 30 --timeout=60
"$BIN" "$URL63A" "$URL63B" "$TMP/hasil-timeout-buruk" \
  --json --timeout > "$TMP/out63buruk.json" 2>/dev/null \
  && gagal "timeout tanpa nilai harusnya gagal"
grep -q '"code":"invalid_timeout"' "$TMP/out63buruk.json" \
  || gagal "timeout tanpa nilai tidak berkode invalid_timeout"
"$BIN" --verify "$TMP/hasil-timeout" "$URL63A" "$URL63B" \
  --timeout 30 --json > "$TMP/out63vv.json" 2>/dev/null \
  && gagal "verify bareng --timeout harusnya gagal"
grep -q '"code":"invalid_timeout"' "$TMP/out63vv.json" \
  || gagal "verify bareng timeout tidak berkode invalid_timeout"
"$BIN" --help > "$TMP/help63.txt" || gagal "--help gagal"
grep -q -- "\[--timeout <seconds>\]" "$TMP/help63.txt" \
  || gagal "help tidak menyebut sintaks timeout"
grep -q "invalid_timeout" "$TMP/help63.txt" \
  || gagal "help tidak menyebut invalid_timeout"
[ "$("$BIN" --version)" = "hiji 0.87.0" ] || gagal "version bukan hiji 0.87.0"

# 64. --retry <n>: ulangi ambil sumber remote yang
# gagal sementara (Apollo/Loki/Wukong/Ares/Bestla/
# Sol/Fuxi/Shu), json "retry".
"$BIN" "$URL63A" "$URL63B" "$TMP/hasil-retry-dry" \
  --retry 2 --dry-run --json > "$TMP/out64dry.json" \
  || gagal "dry-run retry gagal"
grep -q '"retry":2' "$TMP/out64dry.json" || gagal "dry-run json retry salah"
[ ! -e "$TMP/hasil-retry-dry" ] || gagal "dry-run retry menulis output"
"$BIN" "$URL63A" "$URL63B" "$TMP/hasil-retry" \
  --retry=2 --json > "$TMP/out64.json" || gagal "gabung retry gagal"
grep -q '"retry":2' "$TMP/out64.json" || gagal "json retry salah"
git -C "$TMP/hasil-retry" log -1 --format=%B \
  | grep -q "^Hiji-Retry: 2$" || gagal "trailer Hiji-Retry tidak tercatat"
"$BIN" --verify "$TMP/hasil-retry" "$URL63A" "$URL63B" --json \
  > "$TMP/out64verify.json" || gagal "verify hasil retry gagal"
grep -q '"retry":2' "$TMP/out64verify.json" || gagal "verify json retry salah"
# sumber lokal: peringatan, tanpa trailer
"$BIN" "$TMP/repo-filter-a" "$TMP/repo-filter-b" "$TMP/hasil-retry-lokal" \
  --retry 2 > "$TMP/out64lokal.txt" 2> "$TMP/err64lokal.txt" \
  || gagal "gabung retry lokal gagal"
grep -q "tidak diterapkan ke sumber lokal" "$TMP/err64lokal.txt" \
  || gagal "peringatan retry lokal tidak tampil"
git -C "$TMP/hasil-retry-lokal" log -1 --format=%B \
  | grep -q "Hiji-Retry" && gagal "retry lokal tidak boleh bertrailer"
# gagal sementara lalu sukses: transport ext gagal
# panggilan pertama, sesudahnya git-upload-pack asli
cat > "$TMP/flaky64.sh" <<EOF64
#!/bin/sh
n=\$(cat "$TMP/flaky64.count" 2>/dev/null || echo 0)
n=\$((n + 1)); echo \$n > "$TMP/flaky64.count"
if [ \$n -lt 2 ]; then echo "connection reset" >&2; exit 1; fi
exec git-upload-pack "$TMP/repo-filter-a"
EOF64
chmod +x "$TMP/flaky64.sh"
GIT_ALLOW_PROTOCOL=ext:file "$BIN" "ext::$TMP/flaky64.sh" "$URL63B" \
  "$TMP/hasil-retry-flaky" --retry 2 --json \
  > "$TMP/out64flaky.json" 2> "$TMP/err64flaky.txt" \
  || gagal "retry gagal-sementara-lalu-sukses harusnya lolos"
grep -q "hiji: retry source=" "$TMP/err64flaky.txt" \
  || gagal "log retry stderr tidak tampil"
grep -q '"retry":2' "$TMP/out64flaky.json" || gagal "json retry flaky salah"
"$BIN" --verify "$TMP/hasil-retry-flaky" "$URL63A" "$URL63B" \
  --nama flaky64.sh --nama repo-filter-b --json \
  > "$TMP/out64flakyverify.json" || gagal "verify hasil retry flaky gagal"
grep -q '"retry":2' "$TMP/out64flakyverify.json" \
  || gagal "verify json retry flaky salah"
# kegagalan pasti (branch tidak ada) tidak diulang
"$BIN" "$URL63A" "$URL63B" "$TMP/hasil-retry-pasti" \
  --branch tidak-ada-64 --retry 3 --json \
  > "$TMP/out64pasti.json" 2> "$TMP/err64pasti.txt" \
  && gagal "branch tidak ada harusnya gagal"
grep -q "hiji: retry" "$TMP/err64pasti.txt" \
  && gagal "kegagalan pasti tidak boleh diulang"
# nilai rusak: invalid_retry, tanpa menulis
retry_buruk64() {
  "$BIN" "$URL63A" "$URL63B" "$TMP/hasil-retry-buruk" \
    "$@" --json > "$TMP/out64buruk.json" 2> "$TMP/err64buruk.txt" \
    && gagal "retry tidak sah [$*] harusnya gagal"
  grep -q '"code":"invalid_retry"' "$TMP/out64buruk.json" \
    || gagal "retry tidak sah [$*] tidak berkode invalid_retry"
  [ ! -e "$TMP/hasil-retry-buruk" ] \
    || gagal "retry tidak sah [$*] menulis output"
}
retry_buruk64 --retry=
retry_buruk64 --retry 6
retry_buruk64 --retry -1
retry_buruk64 --retry 1.5
retry_buruk64 --retry abc
retry_buruk64 --retry 1 --retry=2
"$BIN" "$URL63A" "$URL63B" "$TMP/hasil-retry-buruk" \
  --json --retry > "$TMP/out64buruk.json" 2>/dev/null \
  && gagal "retry tanpa nilai harusnya gagal"
grep -q '"code":"invalid_retry"' "$TMP/out64buruk.json" \
  || gagal "retry tanpa nilai tidak berkode invalid_retry"
"$BIN" --verify "$TMP/hasil-retry" "$URL63A" "$URL63B" \
  --retry 2 --json > "$TMP/out64vv.json" 2>/dev/null \
  && gagal "verify bareng --retry harusnya gagal"
grep -q '"code":"invalid_retry"' "$TMP/out64vv.json" \
  || gagal "verify bareng retry tidak berkode invalid_retry"
"$BIN" --help > "$TMP/help64.txt" || gagal "--help gagal"
grep -q -- "\[--retry <n>\]" "$TMP/help64.txt" \
  || gagal "help tidak menyebut sintaks retry"
grep -q "invalid_retry" "$TMP/help64.txt" \
  || gagal "help tidak menyebut invalid_retry"
[ "$("$BIN" --version)" = "hiji 0.87.0" ] || gagal "version bukan hiji 0.87.0"

# 65. --bundle <berkas>: git bundle hasil gabungan
# (run 28 Des 20.01, tim Zeus+Aegir+Ra), json
# "bundle", clone dari bundle, tujuan tidak sah.
"$BIN" "$TMP/repo-filter-a" "$TMP/repo-filter-b" "$TMP/hasil-bundle-dry" \
  --bundle "$TMP/hasil65.bundle" --dry-run --json > "$TMP/out65dry.json" \
  || gagal "dry-run bundle gagal"
grep -q "\"bundle\":\"$TMP/hasil65.bundle\"" "$TMP/out65dry.json" \
  || gagal "dry-run json bundle salah"
[ ! -e "$TMP/hasil-bundle-dry" ] || gagal "dry-run bundle menulis output"
[ ! -e "$TMP/hasil65.bundle" ] || gagal "dry-run bundle membuat berkas bundle"
"$BIN" "$TMP/repo-filter-a" "$TMP/repo-filter-b" "$TMP/hasil-bundle" \
  --bundle="$TMP/hasil65.bundle" --tag v65 --json > "$TMP/out65.json" \
  || gagal "gabung bundle gagal"
grep -q "\"bundle\":\"$TMP/hasil65.bundle\"" "$TMP/out65.json" \
  || gagal "json bundle salah"
[ -f "$TMP/hasil65.bundle" ] || gagal "berkas bundle tidak jadi"
git bundle verify "$TMP/hasil65.bundle" > /dev/null 2>&1 \
  || gagal "git bundle verify gagal"
git clone --quiet "$TMP/hasil65.bundle" "$TMP/clone-bundle65" \
  || gagal "clone dari bundle gagal"
"$BIN" --verify "$TMP/clone-bundle65" "$TMP/repo-filter-a" "$TMP/repo-filter-b" \
  --json > "$TMP/out65verify.json" || gagal "verify clone bundle gagal"
grep -q '"bundle":null' "$TMP/out65verify.json" \
  || gagal "verify json bundle harus null"
git -C "$TMP/clone-bundle65" tag -l | grep -q "^v65$" \
  || gagal "tag hasil tidak ikut bundle"
git -C "$TMP/hasil-bundle" log -1 --format=%B \
  | grep -q "Hiji-Bundle" && gagal "bundle tidak boleh bertrailer"
# tanpa flag: bundle null
"$BIN" "$TMP/repo-filter-a" "$TMP/repo-filter-b" "$TMP/hasil-bundle-null" \
  --json > "$TMP/out65null.json" || gagal "gabung tanpa bundle gagal"
grep -q '"bundle":null' "$TMP/out65null.json" || gagal "json bundle null salah"
# tujuan tidak sah: invalid_bundle, tanpa menulis
bundle_buruk65() {
  "$BIN" "$TMP/repo-filter-a" "$TMP/repo-filter-b" "$TMP/hasil-bundle-buruk" \
    "$@" --json > "$TMP/out65buruk.json" 2> "$TMP/err65buruk.txt" \
    && gagal "bundle tidak sah [$*] harusnya gagal"
  grep -q '"code":"invalid_bundle"' "$TMP/out65buruk.json" \
    || gagal "bundle tidak sah [$*] tidak berkode invalid_bundle"
  [ ! -e "$TMP/hasil-bundle-buruk" ] \
    || gagal "bundle tidak sah [$*] menulis output"
}
bundle_buruk65 --bundle "$TMP/hasil65.bundle"
bundle_buruk65 --bundle "$TMP/tidak-ada-65/hasil.bundle"
bundle_buruk65 --bundle "$TMP/hasil-bundle-buruk/di-dalam.bundle"
bundle_buruk65 --bundle "$TMP/repo-filter-a/di-dalam.bundle"
bundle_buruk65 --bundle=
bundle_buruk65 --bundle "$TMP/a65.bundle" --bundle="$TMP/b65.bundle"
[ ! -e "$TMP/a65.bundle" ] || gagal "bundle dobel membuat berkas"
"$BIN" "$TMP/repo-filter-a" "$TMP/repo-filter-b" "$TMP/hasil-bundle-buruk" \
  --json --bundle > "$TMP/out65buruk.json" 2>/dev/null \
  && gagal "bundle tanpa nilai harusnya gagal"
grep -q '"code":"invalid_bundle"' "$TMP/out65buruk.json" \
  || gagal "bundle tanpa nilai tidak berkode invalid_bundle"
"$BIN" --verify "$TMP/hasil-bundle" "$TMP/repo-filter-a" "$TMP/repo-filter-b" \
  --bundle "$TMP/x65.bundle" --json > "$TMP/out65vv.json" 2>/dev/null \
  && gagal "verify bareng --bundle harusnya gagal"
grep -q '"code":"invalid_bundle"' "$TMP/out65vv.json" \
  || gagal "verify bareng bundle tidak berkode invalid_bundle"
[ ! -e "$TMP/x65.bundle" ] || gagal "verify bareng bundle membuat berkas"
"$BIN" --help > "$TMP/help65.txt" || gagal "--help gagal"
grep -q -- "\[--bundle <file>\]" "$TMP/help65.txt" \
  || gagal "help tidak menyebut sintaks bundle"
grep -q "invalid_bundle" "$TMP/help65.txt" \
  || gagal "help tidak menyebut invalid_bundle"
[ "$("$BIN" --version)" = "hiji 0.87.0" ] || gagal "version bukan hiji 0.87.0"

# 66. --ipv4/-4 --ipv6/-6: batasi ambil sumber
# remote ke satu keluarga IP (run 28 Des 21.01,
# tim Zeus+Aegir+Ra), json "ip_version",
# trailer Hiji-IP-Version. Sumber file://
# diperlakukan remote seperti tes 63/64.
"$BIN" "$URL63A" "$URL63B" "$TMP/hasil-ip-dry" \
  --ipv4 --dry-run --json > "$TMP/out66dry.json" \
  || gagal "dry-run ipv4 gagal"
grep -q '"ip_version":4' "$TMP/out66dry.json" \
  || gagal "dry-run json ip_version salah"
[ ! -e "$TMP/hasil-ip-dry" ] || gagal "dry-run ipv4 menulis output"
"$BIN" "$URL63A" "$URL63B" "$TMP/hasil-ip4" \
  --ipv4 --json > "$TMP/out66.json" || gagal "gabung ipv4 gagal"
grep -q '"ip_version":4' "$TMP/out66.json" \
  || gagal "json ip_version 4 salah"
git -C "$TMP/hasil-ip4" log -1 --format=%B \
  | grep -q "^Hiji-IP-Version: 4$" \
  || gagal "trailer Hiji-IP-Version 4 tidak tercatat"
"$BIN" --verify "$TMP/hasil-ip4" "$URL63A" "$URL63B" --json \
  > "$TMP/out66verify.json" || gagal "verify hasil ipv4 gagal"
grep -q '"ip_version":null' "$TMP/out66verify.json" \
  || gagal "verify json ip_version harus null"
"$BIN" "$URL63A" "$URL63B" "$TMP/hasil-ip6" \
  -6 --json > "$TMP/out66b.json" || gagal "gabung -6 gagal"
grep -q '"ip_version":6' "$TMP/out66b.json" \
  || gagal "json ip_version 6 salah"
git -C "$TMP/hasil-ip6" log -1 --format=%B \
  | grep -q "^Hiji-IP-Version: 6$" \
  || gagal "trailer Hiji-IP-Version 6 tidak tercatat"
# tanpa flag: ip_version null, tanpa trailer
grep -q '"ip_version":null' "$TMP/out65null.json" \
  || gagal "json ip_version null salah"
# semua sumber lokal: lolos, peringatan tepat
# satu baris stderr, tanpa trailer
"$BIN" "$TMP/repo-filter-a" "$TMP/repo-filter-b" "$TMP/hasil-ip-lokal" \
  --ipv4 --json > "$TMP/out66lokal.json" 2> "$TMP/err66lokal.txt" \
  || gagal "gabung ipv4 lokal gagal"
grep -q '"ip_version":4' "$TMP/out66lokal.json" \
  || gagal "json ip_version lokal salah"
[ "$(grep -c "semua sumber lokal" "$TMP/err66lokal.txt")" = "1" ] \
  || gagal "peringatan ipv4 semua lokal harus tepat satu baris"
git -C "$TMP/hasil-ip-lokal" log -1 --format=%B \
  | grep -q "Hiji-IP-Version" && gagal "ipv4 lokal tidak boleh bertrailer"
"$BIN" "$TMP/repo-filter-a" "$TMP/repo-filter-b" "$TMP/hasil-ip-lokal-dry" \
  -6 --dry-run --json > "$TMP/out66lokaldry.json" 2> "$TMP/err66lokaldry.txt" \
  || gagal "dry-run -6 lokal gagal"
grep -q '"ip_version":6' "$TMP/out66lokaldry.json" \
  || gagal "dry-run json ip_version lokal salah"
[ "$(grep -c "semua sumber lokal" "$TMP/err66lokaldry.txt")" = "1" ] \
  || gagal "peringatan dry-run -6 semua lokal harus tepat satu baris"
[ ! -e "$TMP/hasil-ip-lokal-dry" ] || gagal "dry-run -6 lokal menulis output"
# campuran lokal+remote: trailer tercatat,
# tanpa peringatan semua-lokal
"$BIN" "$TMP/repo-filter-a" "$URL63B" "$TMP/hasil-ip-campur" \
  -4 --json > "$TMP/out66campur.json" 2> "$TMP/err66campur.txt" \
  || gagal "gabung ipv4 campuran gagal"
grep -q '"ip_version":4' "$TMP/out66campur.json" \
  || gagal "json ip_version campuran salah"
grep -q "semua sumber lokal" "$TMP/err66campur.txt" \
  && gagal "campuran tidak boleh diperingatkan semua lokal"
git -C "$TMP/hasil-ip-campur" log -1 --format=%B \
  | grep -q "^Hiji-IP-Version: 4$" \
  || gagal "trailer campuran tidak tercatat"
# bukti -4 diteruskan ke git remote tanpa
# jaringan sungguhan: stub git di PATH
# mencatat argv lalu meneruskan ke git asli.
# Fetch/probe sumber file:// wajib memuat -4,
# fetch sumber lokal dan impor staging jobs
# tidak boleh memuat -4, dan tidak boleh ada
# ls-remote ke sumber file:// (ls-remote
# tidak menerima -4, probe fetch terbatas
# yang dipakai). Ini membuktikan argumen
# diteruskan, bukan membuktikan keluarga IP
# koneksi jaringan sungguhan.
mkdir -p "$TMP/stub66"
cat > "$TMP/stub66/git" <<EOF66
#!/bin/sh
echo "\$@" >> "$TMP/gitlog66.txt"
exec $(command -v git) "\$@"
EOF66
chmod +x "$TMP/stub66/git"
PATH="$TMP/stub66:$PATH" "$BIN" "$TMP/repo-filter-a" "$URL63B" \
  "$TMP/hasil-ip-stub" --ipv4 --jobs 2 --json \
  > "$TMP/out66stub.json" 2> "$TMP/err66stub.txt" \
  || gagal "gabung ipv4 stub git gagal"
grep -q "^fetch .* -4 .* $URL63B " "$TMP/gitlog66.txt" \
  || gagal "fetch remote tidak memuat -4"
grep "^fetch " "$TMP/gitlog66.txt" | grep -F "$URL63B" \
  | grep -qv " -4 " \
  && gagal "ada fetch remote tanpa -4"
grep "^fetch " "$TMP/gitlog66.txt" | grep -F "$TMP/repo-filter-a" \
  | grep -q " -4 " \
  && gagal "fetch sumber lokal tidak boleh memuat -4"
grep "^fetch " "$TMP/gitlog66.txt" | grep "hiji-jobs" \
  | grep -q " -4 " \
  && gagal "impor staging lokal tidak boleh memuat -4"
grep "^ls-remote " "$TMP/gitlog66.txt" | grep -qF "$URL63B" \
  && gagal "ls-remote remote tanpa batas tidak boleh jalan"
# flag rusak: invalid_ip_version, stdout JSON
# murni berkode, tanpa menulis
ip_buruk66() {
  "$BIN" "$URL63A" "$URL63B" "$TMP/hasil-ip-buruk" \
    "$@" --json > "$TMP/out66buruk.json" 2> "$TMP/err66buruk.txt" \
    && gagal "ip tidak sah [$*] harusnya gagal"
  grep -q '"code":"invalid_ip_version"' "$TMP/out66buruk.json" \
    || gagal "ip tidak sah [$*] tidak berkode invalid_ip_version"
  python3 -c "import json,sys; json.load(open(sys.argv[1]))" \
    "$TMP/out66buruk.json" \
    || gagal "ip tidak sah [$*] stdout bukan JSON murni"
  [ ! -e "$TMP/hasil-ip-buruk" ] \
    || gagal "ip tidak sah [$*] menulis output"
}
ip_buruk66 --ipv4 --ipv6
ip_buruk66 -4 -6
ip_buruk66 --ipv4 --ipv4
ip_buruk66 -4 --ipv4
ip_buruk66 --ipv6 -6
ip_buruk66 --ipv4=1
ip_buruk66 --ipv6=true
ip_buruk66 -4=1
ip_buruk66 -46
ip_buruk66 -44
ip_buruk66 --ipv4 --dry-run --ipv6
"$BIN" --verify "$TMP/hasil-ip4" "$URL63A" "$URL63B" \
  --ipv4 --json > "$TMP/out66vv.json" 2>/dev/null \
  && gagal "verify bareng --ipv4 harusnya gagal"
grep -q '"code":"invalid_ip_version"' "$TMP/out66vv.json" \
  || gagal "verify bareng ipv4 tidak berkode invalid_ip_version"
"$BIN" --help > "$TMP/help66.txt" || gagal "--help gagal"
grep -q -- "\[--ipv4|--ipv6\]" "$TMP/help66.txt" \
  || gagal "help tidak menyebut sintaks ipv4/ipv6"
grep -q "invalid_ip_version" "$TMP/help66.txt" \
  || gagal "help tidak menyebut invalid_ip_version"
[ "$("$BIN" --version)" = "hiji 0.87.0" ] || gagal "version bukan hiji 0.87.0"



# 67. regresi --jobs output relatif (0.53.1):
# dulu --jobs 2 dengan output relatif gagal di
# impor staging (path staging relatif ditafsir
# ulang dari dalam folder output), padahal
# --jobs 1 lolos. Tes ini jalan dari direktori
# berbeda dengan input DAN output relatif:
# jobs 1 vs jobs 2 hasil identik, JSON output
# persis seperti diberikan, verify + bundle
# relatif tidak berubah, kegagalan tengah
# membersihkan output parsial tanpa menghapus
# folder kosong yang sudah ada milik user.
mkdir -p "$TMP/rel67/kerja"
for r in a b; do
  mkdir -p "$TMP/rel67/sumber-$r" && cd "$TMP/rel67/sumber-$r" \
    && git init -q -b main \
    && echo "relatif $r" > isi.txt && git add . \
    && git commit -qm "commit relatif $r" \
    || gagal "fixture relatif67 $r gagal"
done
cd "$TMP/rel67/kerja"
"$BIN" ../sumber-a ../sumber-b hasil-jobs1 --jobs 1 \
  --date "2026-12-28T22:01:00+07:00" --json \
  > out67j1.json || gagal "jobs 1 output relatif gagal"
"$BIN" ../sumber-a ../sumber-b hasil-jobs2 --jobs 2 \
  --date "2026-12-28T22:01:00+07:00" --json \
  > out67j2.json || gagal "jobs 2 output relatif gagal (regresi staging)"
python3 - out67j1.json out67j2.json <<'PYEOF67' || gagal "json relatif67 salah"
import json, sys
d1 = json.load(open(sys.argv[1])); d2 = json.load(open(sys.argv[2]))
assert d1["ok"] is True and d1["output"] == "hasil-jobs1" and d1["jobs"] == 1, d1
assert d2["ok"] is True and d2["output"] == "hasil-jobs2" and d2["jobs"] == 2, d2
assert d1["merge_commit"] == d2["merge_commit"], (d1, d2)
PYEOF67
[ "$(git -C hasil-jobs1 rev-parse HEAD)" = \
  "$(git -C hasil-jobs2 rev-parse HEAD)" ] \
  || gagal "commit gabungan jobs 2 relatif tidak identik jobs 1"
[ "$(git -C hasil-jobs1 rev-list --parents -n 1 HEAD)" = \
  "$(git -C hasil-jobs2 rev-list --parents -n 1 HEAD)" ] \
  || gagal "urutan parent jobs 2 relatif tidak identik jobs 1"
[ "$(cat hasil-jobs2/sumber-a/isi.txt)" = "relatif a" ] \
  && [ "$(cat hasil-jobs2/sumber-b/isi.txt)" = "relatif b" ] \
  || gagal "isi hasil jobs 2 relatif salah"
[ -z "$(find hasil-jobs2/.git -maxdepth 1 -name 'hiji-jobs-*')" ] \
  || gagal "staging jobs relatif tertinggal"
# ringkasan manusia + dry-run + verify relatif:
# output tampil persis seperti diberikan
"$BIN" ../sumber-a ../sumber-b hasil-teks --jobs 2 \
  > out67teks.txt || gagal "jobs 2 relatif teks gagal"
grep -q "jadi di hasil-teks" out67teks.txt \
  || gagal "ringkasan relatif tidak menyebut output apa adanya"
"$BIN" ../sumber-a ../sumber-b hasil-dry --jobs 2 \
  --dry-run --json > out67dry.json \
  || gagal "dry-run jobs relatif gagal"
python3 - out67dry.json <<'PYEOF67B' || gagal "json dry-run relatif67 salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and d["output"] == "hasil-dry" and d["jobs"] == 2, d
PYEOF67B
[ ! -e hasil-dry ] || gagal "dry-run relatif menulis output"
"$BIN" --verify hasil-jobs2 ../sumber-a ../sumber-b --json \
  > out67verify.json || gagal "verify output relatif gagal"
python3 - out67verify.json <<'PYEOF67C' || gagal "json verify relatif67 salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and d["output"] == "hasil-jobs2", d
PYEOF67C
# bundle relatif bareng jobs 2: path tampil apa
# adanya, berkas jadi di folder kerja, bisa clone
"$BIN" ../sumber-a ../sumber-b hasil-bundle --jobs 2 \
  --bundle gabungan.bundle --json > out67bundle.json \
  || gagal "bundle jobs output relatif gagal"
python3 - out67bundle.json <<'PYEOF67D' || gagal "json bundle relatif67 salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and d["output"] == "hasil-bundle", d
assert d["bundle"] == "gabungan.bundle", d
PYEOF67D
[ -f gabungan.bundle ] || gagal "berkas bundle relatif tidak jadi"
git clone -q gabungan.bundle klon-bundle \
  || gagal "clone bundle relatif gagal"
[ "$(cat klon-bundle/sumber-a/isi.txt)" = "relatif a" ] \
  || gagal "isi klon bundle relatif salah"
# kegagalan tengah: folder kosong yang sudah ada
# tetap ada dan kosong, folder baru dibersihkan
mkdir -p hasil-gagal-ada
"$BIN" ../sumber-a ../tidak-ada ../sumber-b \
  --output hasil-gagal-ada --jobs 3 --json \
  > out67gagal.json 2> err67gagal.txt \
  && gagal "jobs relatif sumber gagal harusnya gagal"
python3 - out67gagal.json <<'PYEOF67E' || gagal "json gagal relatif67 salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is False and d["output"] == "hasil-gagal-ada", d
assert "tidak-ada" in d["failures"][0]["message"], d
PYEOF67E
[ -d hasil-gagal-ada ] && [ -z "$(ls -A hasil-gagal-ada)" ] \
  || gagal "folder user hasil-gagal-ada terhapus atau tidak kosong"
"$BIN" ../sumber-a ../tidak-ada ../sumber-b \
  --output hasil-gagal-baru --jobs 3 \
  > /dev/null 2> err67gagal2.txt \
  && gagal "jobs relatif sumber gagal baru harusnya gagal"
[ ! -e hasil-gagal-baru ] \
  || gagal "output parsial relatif baru tertinggal"
"$BIN" --help > help67.txt || gagal "--help gagal"
grep -q "Relative source and output paths are resolved" help67.txt \
  || gagal "help tidak mendokumentasikan path relatif"
[ "$("$BIN" --version)" = "hiji 0.87.0" ] || gagal "version bukan hiji 0.87.0"
cd "$TMP"

# 68. path relatif argumen berkas/folder (0.53.2,
# matriks Ymir): 5 argumen x --jobs 1/2 dari cwd A,
# sumber di folder B, argumen relatif terhadap A.
# JSON/ringkasan menampilkan bentuk asli persis,
# bukan path absolut. Kombinasi jobs 2 memakai
# empat argumen yang bisa bareng (--message-file
# dan --message-template memang tidak boleh
# bareng, jadi kombinasi lima sekaligus mustahil;
# keduanya tercakup baris matriksnya sendiri).
# Bug yang diperbaiki run ini: output di dalam
# --template yang ditulis ../A/tpl/out atau lewat
# symlink induk dulu lolos guard saling-di-dalam,
# dan --bundle di dalam folder --template dulu
# ikut tersalin ke direktori git hasil.
mkdir -p "$TMP/rel68/A/catatan" "$TMP/rel68/A/tpl/hooks" "$TMP/rel68/B"
for r in a b; do
  mkdir -p "$TMP/rel68/B/sumber-$r" && cd "$TMP/rel68/B/sumber-$r" \
    && git init -q -b main \
    && echo "rel68 $r" > isi.txt && git add . \
    && git commit -qm "commit rel68 $r" \
    || gagal "fixture rel68 $r gagal"
done
printf 'Pesan berkas A68\n' > "$TMP/rel68/A/catatan/pesan.txt"
printf 'Pesan template A68\n' > "$TMP/rel68/A/catatan/templat.txt"
printf '#!/bin/sh\necho hook-A68\n' > "$TMP/rel68/A/tpl/hooks/pre-commit"
chmod +x "$TMP/rel68/A/tpl/hooks/pre-commit"
printf 'deskripsi template A68\n' > "$TMP/rel68/A/tpl/description"
# umpan bernama sama di folder sumber B: tidak
# boleh terbaca menggantikan berkas di A
printf 'UMPAN B68\n' > "$TMP/rel68/B/pesan.txt"
cd "$TMP/rel68/A"
for J68 in 1 2; do
  "$BIN" ../B/sumber-a ../B/sumber-b "out-mf$J68" --jobs "$J68" \
    --message-file catatan/pesan.txt --json \
    > "out68mf$J68.json" || gagal "message-file relatif jobs $J68 gagal"
  [ "$(git -C "out-mf$J68" log -1 --format=%s)" = "Pesan berkas A68" ] \
    || gagal "message-file relatif jobs $J68 isinya bukan dari A"
  "$BIN" ../B/sumber-a ../B/sumber-b "out-mt$J68" --jobs "$J68" \
    --message-template catatan/templat.txt --json \
    > "out68mt$J68.json" || gagal "message-template relatif jobs $J68 gagal"
  [ "$(git -C "out-mt$J68" log -1 --format=%s)" = "Pesan template A68" ] \
    || gagal "message-template relatif jobs $J68 isinya bukan dari A"
  "$BIN" ../B/sumber-a ../B/sumber-b "out-tpl$J68" --jobs "$J68" \
    --template tpl --json \
    > "out68tpl$J68.json" || gagal "template relatif jobs $J68 gagal"
  grep -q "hook-A68" "out-tpl$J68/.git/hooks/pre-commit" \
    && [ "$(cat "out-tpl$J68/.git/description")" = "deskripsi template A68" ] \
    || gagal "template relatif jobs $J68 tidak tersalin dari A"
  "$BIN" ../B/sumber-a ../B/sumber-b "out-bun$J68" --jobs "$J68" \
    --bundle "berkas$J68.bundle" --json \
    > "out68bun$J68.json" || gagal "bundle relatif jobs $J68 gagal"
  [ -f "berkas$J68.bundle" ] \
    && [ ! -e "../B/berkas$J68.bundle" ] \
    && [ ! -e "out-bun$J68/berkas$J68.bundle" ] \
    || gagal "bundle relatif jobs $J68 tidak jadi relatif terhadap A"
  "$BIN" ../B/sumber-a ../B/sumber-b "out-sep$J68" --jobs "$J68" \
    --separate-git-dir "gitdir$J68" --json \
    > "out68sep$J68.json" || gagal "separate-git-dir relatif jobs $J68 gagal"
  [ -d "gitdir$J68" ] && [ ! -e "../B/gitdir$J68" ] \
    && grep -q "^gitdir: $TMP/rel68/A/gitdir$J68\$" "out-sep$J68/.git" \
    && [ "$(git -C "out-sep$J68" log -1 --format=%s)" = \
      "Hiji: gabung repo sumber-a dan sumber-b" ] \
    || gagal "separate-git-dir relatif jobs $J68 tidak terhubung dari A"
done
python3 - <<'PYEOF68' || gagal "json matriks relatif68 salah"
import json
for j in (1, 2):
    mf = json.load(open(f"out68mf{j}.json"))
    assert mf["message_file"] == "catatan/pesan.txt" and mf["jobs"] == j, mf
    mt = json.load(open(f"out68mt{j}.json"))
    assert mt["message_template"] == "catatan/templat.txt" and mt["jobs"] == j, mt
    tpl = json.load(open(f"out68tpl{j}.json"))
    assert tpl["template"] == "tpl" and tpl["jobs"] == j, tpl
    bun = json.load(open(f"out68bun{j}.json"))
    assert bun["bundle"] == f"berkas{j}.bundle" and bun["jobs"] == j, bun
    sep = json.load(open(f"out68sep{j}.json"))
    assert sep["separate_git_dir"] == f"gitdir{j}" and sep["jobs"] == j, sep
PYEOF68
# kombinasi jobs 2 + dry-run + ringkasan manusia:
# bentuk asli tampil, dry-run tidak menulis apa pun
"$BIN" ../B/sumber-a ../B/sumber-b out-combo68 --jobs 2 \
  --message-file catatan/pesan.txt --template tpl \
  --bundle combo68.bundle --separate-git-dir gitdir-combo68 \
  --dry-run --json > out68dry.json \
  || gagal "dry-run kombinasi relatif68 gagal"
python3 - <<'PYEOF68B' || gagal "json dry-run kombinasi68 salah"
import json
d = json.load(open("out68dry.json"))
assert d["dry_run"] is True and d["jobs"] == 2, d
assert d["message_file"] == "catatan/pesan.txt", d
assert d["template"] == "tpl" and d["bundle"] == "combo68.bundle", d
assert d["separate_git_dir"] == "gitdir-combo68", d
PYEOF68B
[ ! -e out-combo68 ] && [ ! -e combo68.bundle ] \
  && [ ! -e gitdir-combo68 ] \
  || gagal "dry-run kombinasi68 menulis sesuatu"
"$BIN" ../B/sumber-a ../B/sumber-b out-combo68 --jobs 2 \
  --message-file catatan/pesan.txt --template tpl \
  --bundle combo68.bundle --separate-git-dir gitdir-combo68 \
  > out68teks.txt || gagal "kombinasi relatif68 teks gagal"
grep -q "template tpl tersalin ke git-dir terpisah" out68teks.txt \
  && grep -q "git-dir terpisah di gitdir-combo68" out68teks.txt \
  && grep -q "bundle: combo68.bundle" out68teks.txt \
  || gagal "ringkasan kombinasi68 tidak menampilkan bentuk asli"
# hook dicek sebelum git -C: wrapper git mesin ini
# memindahkan folder hooks repo yang disentuhnya
grep -q "hook-A68" gitdir-combo68/hooks/pre-commit \
  && [ -f combo68.bundle ] \
  && [ "$(git -C out-combo68 log -1 --format=%s)" = "Pesan berkas A68" ] \
  || gagal "hasil kombinasi68 tidak lengkap"
# symlink: berkas pesan diikuti (dibaca sekali),
# --template dan tujuan --bundle tetap menolak
ln -s catatan/pesan.txt taut-pesan68.txt
ln -s catatan/templat.txt taut-templat68.txt
ln -s tpl taut-tpl68
ln -s tidak-ada-target68 taut-bundle68.bundle
"$BIN" ../B/sumber-a ../B/sumber-b out-sym-mf68 --jobs 2 \
  --message-file taut-pesan68.txt --json > out68symmf.json \
  || gagal "message-file symlink gagal"
[ "$(git -C out-sym-mf68 log -1 --format=%s)" = "Pesan berkas A68" ] \
  || gagal "message-file symlink isinya salah"
"$BIN" ../B/sumber-a ../B/sumber-b out-sym-mt68 --jobs 2 \
  --message-template taut-templat68.txt --json > out68symmt.json \
  || gagal "message-template symlink gagal"
[ "$(git -C out-sym-mt68 log -1 --format=%s)" = "Pesan template A68" ] \
  || gagal "message-template symlink isinya salah"
"$BIN" ../B/sumber-a ../B/sumber-b out-sym-tpl68 --jobs 2 \
  --template taut-tpl68 --json > out68symtpl.json 2>/dev/null \
  && gagal "template symlink harusnya gagal"
grep -q '"code":"invalid_template"' out68symtpl.json \
  && [ ! -e out-sym-tpl68 ] \
  || gagal "template symlink tidak berkode invalid_template"
"$BIN" ../B/sumber-a ../B/sumber-b out-sym-bun68 --jobs 2 \
  --bundle taut-bundle68.bundle --json > out68symbun.json 2>/dev/null \
  && gagal "bundle symlink harusnya gagal"
grep -q '"code":"invalid_bundle"' out68symbun.json \
  && [ ! -e out-sym-bun68 ] && [ -L taut-bundle68.bundle ] \
  || gagal "bundle symlink tidak berkode invalid_bundle"
# regresi bug guard template: output di dalam
# template lewat ejaan ../ dan symlink induk
mkdir -p tpl68b && printf 'x\n' > tpl68b/description
"$BIN" ../B/sumber-a ../B/sumber-b ../A/tpl68b/out --jobs 2 \
  --template tpl68b --json > out68guard.json 2>/dev/null \
  && gagal "output di dalam template via ../ harusnya gagal"
grep -q '"code":"invalid_template"' out68guard.json \
  && [ ! -e tpl68b/out ] \
  || gagal "guard template ../ tidak berkode invalid_template"
ln -s tpl68b taut-tpl68b
"$BIN" ../B/sumber-a ../B/sumber-b taut-tpl68b/out --jobs 2 \
  --template tpl68b --json > out68guard2.json 2>/dev/null \
  && gagal "output di dalam template via symlink induk harusnya gagal"
grep -q '"code":"invalid_template"' out68guard2.json \
  && [ ! -e tpl68b/out ] \
  || gagal "guard template symlink induk tidak berkode invalid_template"
# regresi bug bundle di dalam template: dulu ikut
# tersalin ke direktori git hasil
"$BIN" ../B/sumber-a ../B/sumber-b out-bun-tpl68 --jobs 2 \
  --template tpl --bundle tpl/x68.bundle --json \
  > out68buntpl.json 2>/dev/null \
  && gagal "bundle di dalam template harusnya gagal"
grep -q '"code":"invalid_bundle"' out68buntpl.json \
  && [ ! -e out-bun-tpl68 ] && [ ! -e tpl/x68.bundle ] \
  || gagal "bundle di dalam template tidak berkode invalid_bundle"
# path relatif tidak ada / induk hilang: gagal
# berkode sebelum menulis output
"$BIN" ../B/sumber-a ../B/sumber-b out-hilang68 --jobs 2 \
  --message-file tidak-ada68.txt --json > out68hilang.json 2>/dev/null \
  && gagal "message-file hilang harusnya gagal"
grep -q '"code":"invalid_message_file"' out68hilang.json \
  && [ ! -e out-hilang68 ] \
  || gagal "message-file hilang tidak berkode invalid_message_file"
"$BIN" ../B/sumber-a ../B/sumber-b out-hilang68 --jobs 2 \
  --bundle tidak-ada68/x.bundle --json > out68hilang2.json 2>/dev/null \
  && gagal "bundle induk hilang harusnya gagal"
grep -q '"code":"invalid_bundle"' out68hilang2.json \
  && [ ! -e out-hilang68 ] \
  || gagal "bundle induk hilang tidak berkode invalid_bundle"
"$BIN" ../B/sumber-a ../B/sumber-b out-hilang68 --jobs 2 \
  --separate-git-dir tidak-ada68/gitdir --json \
  > out68hilang3.json 2>/dev/null \
  && gagal "separate-git-dir induk hilang harusnya gagal"
grep -q '"code":"invalid_separate_git_dir"' out68hilang3.json \
  && [ ! -e out-hilang68 ] \
  || gagal "separate induk hilang tidak berkode invalid_separate_git_dir"
"$BIN" --help > help68.txt || gagal "--help gagal"
grep -q -- "--separate-git-dir paths: they are resolved once" help68.txt \
  || gagal "help tidak mendokumentasikan path relatif argumen berkas"
[ "$("$BIN" --version)" = "hiji 0.87.0" ] || gagal "version bukan hiji 0.87.0"
cd "$TMP"

# 69. --verify --bundle <berkas> (0.55.0, tim
# Zeus+Aegir+Ra): bundle diperiksa langsung
# tanpa clone manual, berkas tidak diubah,
# rusak/tanpa trailer gagal berkode.
buat_repo vb-a "isi vb A"
buat_repo vb-b "isi vb B"
buat_repo vb-c "isi vb C"
cd "$TMP"
"$BIN" "$TMP/vb-a" "$TMP/vb-b" "$TMP/hasil-vb" \
  --bundle "$TMP/hasil-vb.bundle" --tag v69 --json > "$TMP/out69.json" \
  || gagal "gabung bundle69 gagal"
HASH69_SEBELUM="$(sha256sum "$TMP/hasil-vb.bundle" | cut -d' ' -f1)"
"$BIN" --verify --bundle "$TMP/hasil-vb.bundle" --json \
  > "$TMP/out69verify.json" || gagal "verify bundle 2 sumber gagal"
python3 - "$TMP/out69verify.json" "$TMP/hasil-vb.bundle" <<'PYEOF69' || gagal "json verify bundle69 salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and d["bundle"] == sys.argv[2], d
assert d["output"] is None and d["reference"] == "trailer", d
assert d["integrity"]["fsck"] == "ok" and d["failures"] == [], d
assert len(d["sources"]) == 2, d
for s in d["sources"]:
    assert s["repo"] is None and s["moved"] is None, s
    assert s["reachable"] is True and s["folder_status"] == "match", s
    assert s["status"] == "ok" and s["commits"] == 2, s
PYEOF69
[ "$(sha256sum "$TMP/hasil-vb.bundle" | cut -d' ' -f1)" = "$HASH69_SEBELUM" ] \
  || gagal "verify bundle mengubah berkas bundle"
# bentuk manusia + path relatif dari cwd awal,
# bentuk asli tampil di ringkasan dan JSON
mkdir -p "$TMP/rel69" && cp "$TMP/hasil-vb.bundle" "$TMP/rel69/rel.bundle"
cd "$TMP/rel69"
"$BIN" --verify --bundle=rel.bundle > out69rel.txt \
  || gagal "verify bundle relatif gagal"
grep -q "verify lolos, bundle rel.bundle utuh terhadap 2 sumber" out69rel.txt \
  || gagal "ringkasan verify bundle relatif salah"
"$BIN" --verify --bundle ./rel.bundle --json > out69rel.json \
  || gagal "verify bundle relatif json gagal"
grep -q '"bundle":"./rel.bundle"' out69rel.json \
  || gagal "json verify bundle relatif tidak bentuk asli"
# symlink bundle diikuti, target tidak berubah
ln -s rel.bundle taut69.bundle
HASH69_REL="$(sha256sum rel.bundle | cut -d' ' -f1)"
"$BIN" --verify --bundle taut69.bundle --json > out69taut.json \
  || gagal "verify bundle symlink gagal"
grep -q '"bundle":"taut69.bundle"' out69taut.json \
  || gagal "json verify bundle symlink salah"
[ "$(sha256sum rel.bundle | cut -d' ' -f1)" = "$HASH69_REL" ] \
  || gagal "verify bundle symlink mengubah target"
ln -s tidak-ada69.bundle putus69.bundle
"$BIN" --verify --bundle putus69.bundle --json > out69putus.json 2>/dev/null \
  && gagal "verify bundle symlink putus harusnya gagal"
grep -q '"code":"bundle_not_found"' out69putus.json \
  || gagal "symlink putus tidak berkode bundle_not_found"
cd "$TMP"
# 3 sumber
"$BIN" --output "$TMP/hasil-vb3" "$TMP/vb-a" "$TMP/vb-b" "$TMP/vb-c" \
  --bundle "$TMP/hasil-vb3.bundle" --json > "$TMP/out69tiga.json" \
  || gagal "gabung bundle69 tiga sumber gagal"
"$BIN" --verify --bundle "$TMP/hasil-vb3.bundle" --json \
  > "$TMP/out69tigaverify.json" || gagal "verify bundle 3 sumber gagal"
python3 - "$TMP/out69tigaverify.json" <<'PYEOF69B' || gagal "json verify bundle 3 sumber salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and len(d["sources"]) == 3, d
assert [s["folder"] for s in d["sources"]] == ["vb-a", "vb-b", "vb-c"], d
PYEOF69B
# verify folder biasa tetap bundle:null
"$BIN" --verify "$TMP/hasil-vb" "$TMP/vb-a" "$TMP/vb-b" --json \
  > "$TMP/out69biasa.json" || gagal "verify biasa69 gagal"
grep -q '"bundle":null' "$TMP/out69biasa.json" \
  || gagal "verify biasa bundle harus null"
# quiet/verbose/progress/strict sah
"$BIN" --verify --bundle "$TMP/hasil-vb.bundle" --quiet \
  > "$TMP/out69quiet.txt" || gagal "verify bundle quiet gagal"
[ ! -s "$TMP/out69quiet.txt" ] || gagal "verify bundle quiet tidak senyap"
"$BIN" --verify --strict --bundle "$TMP/hasil-vb.bundle" --verbose \
  --progress --json > "$TMP/out69verbose.json" 2> "$TMP/err69verbose.txt" \
  || gagal "verify bundle verbose gagal"
grep -q "verbose: bundle: $TMP/hasil-vb.bundle" "$TMP/err69verbose.txt" \
  || gagal "verbose verify bundle salah"
grep -q "hiji: progress 6/6 done" "$TMP/err69verbose.txt" \
  || gagal "progress verify bundle tidak done"
# folder berubah: dilaporkan, strict menggagalkan
echo "ubah69" > "$TMP/hasil-vb/vb-a/isi.txt"
git -C "$TMP/hasil-vb" add . && git -C "$TMP/hasil-vb" commit -qm "ubah69"
git -C "$TMP/hasil-vb" bundle create "$TMP/berubah69.bundle" \
  HEAD refs/heads/main > /dev/null 2>&1 || gagal "bundle berubah69 gagal dibuat"
"$BIN" --verify --bundle "$TMP/berubah69.bundle" --json \
  > "$TMP/out69berubah.json" || gagal "verify bundle berubah harusnya lolos"
grep -q '"folder_status":"changed"' "$TMP/out69berubah.json" \
  || gagal "folder berubah69 tidak dilaporkan"
"$BIN" --verify --strict --bundle "$TMP/berubah69.bundle" --json \
  > "$TMP/out69strict.json" 2>/dev/null \
  && gagal "verify bundle strict berubah harusnya gagal"
grep -q '"code":"folder_changed"' "$TMP/out69strict.json" \
  || gagal "strict berubah69 tidak berkode folder_changed"
# bundle hanya tag tetap lulus
git -C "$TMP/hasil-vb" bundle create "$TMP/tag69.bundle" \
  refs/tags/v69 > /dev/null 2>&1 || gagal "bundle tag69 gagal dibuat"
"$BIN" --verify --bundle "$TMP/tag69.bundle" --json \
  > "$TMP/out69tag.json" || gagal "verify bundle hanya tag gagal"
# kegagalan berkode, hash berkas gagal tidak berubah
cp "$TMP/hasil-vb.bundle" "$TMP/rusak69.bundle"
printf 'XXXX' | dd of="$TMP/rusak69.bundle" bs=1 seek=200 conv=notrunc 2>/dev/null
head -c 120 "$TMP/hasil-vb.bundle" > "$TMP/potong69.bundle"
echo "halo69" > "$TMP/teks69.bundle"
: > "$TMP/kosong69.bundle"
git -C "$TMP/vb-a" bundle create "$TMP/biasa69.bundle" \
  HEAD refs/heads/main > /dev/null 2>&1 || gagal "bundle biasa69 gagal dibuat"
KEPALA69="$(git -C "$TMP/vb-a" rev-parse HEAD)"
git -C "$TMP/hasil-vb" bundle create "$TMP/prasyarat69.bundle" \
  HEAD "^$KEPALA69" > /dev/null 2>&1 || gagal "bundle prasyarat69 gagal dibuat"
verify_bundle_buruk69() { # berkas kode
  HASH69_GAGAL="$(sha256sum "$1" 2>/dev/null | cut -d' ' -f1)"
  "$BIN" --verify --bundle "$1" --json > "$TMP/out69buruk.json" 2>/dev/null \
    && gagal "verify bundle buruk [$1] harusnya gagal"
  grep -q "\"code\":\"$2\"" "$TMP/out69buruk.json" \
    || gagal "verify bundle buruk [$1] tidak berkode $2"
  grep -q '"ok":false' "$TMP/out69buruk.json" \
    || gagal "verify bundle buruk [$1] ok bukan false"
  if [ -f "$1" ]; then
    [ "$(sha256sum "$1" | cut -d' ' -f1)" = "$HASH69_GAGAL" ] \
      || gagal "verify bundle gagal mengubah berkas [$1]"
  fi
}
verify_bundle_buruk69 "$TMP/rusak69.bundle" bundle_corrupt
verify_bundle_buruk69 "$TMP/potong69.bundle" bundle_corrupt
verify_bundle_buruk69 "$TMP/teks69.bundle" bundle_invalid
verify_bundle_buruk69 "$TMP/kosong69.bundle" bundle_invalid
verify_bundle_buruk69 "$TMP/vb-a" bundle_invalid
verify_bundle_buruk69 "$TMP/tidak-ada69.bundle" bundle_not_found
verify_bundle_buruk69 "$TMP/biasa69.bundle" trailer_missing
verify_bundle_buruk69 "$TMP/prasyarat69.bundle" bundle_prerequisite_missing
# salah bentuk dan flag gabung ditolak berkode,
# tanpa menulis apa pun
verify_bundle_salah69() { # kode argumen...
  KODE69="$1"; shift
  "$BIN" --verify --bundle "$TMP/hasil-vb.bundle" "$@" --json \
    > "$TMP/out69salah.json" 2>/dev/null \
    && gagal "verify bundle salah bentuk [$*] harusnya gagal"
  grep -q "\"code\":\"$KODE69\"" "$TMP/out69salah.json" \
    || gagal "verify bundle salah bentuk [$*] tidak berkode $KODE69"
}
verify_bundle_salah69 invalid_bundle "$TMP/hasil-vb" "$TMP/vb-a"
verify_bundle_salah69 invalid_bundle --output "$TMP/out69x"
verify_bundle_salah69 invalid_bundle --dry-run
verify_bundle_salah69 invalid_bundle --nama vb-a
verify_bundle_salah69 invalid_bundle --bundle "$TMP/lain69.bundle"
verify_bundle_salah69 invalid_jobs --jobs 2
verify_bundle_salah69 invalid_author --author "Tes <tes@contoh.id>"
[ ! -e "$TMP/out69x" ] && [ ! -e "$TMP/lain69.bundle" ] \
  || gagal "verify bundle salah bentuk menulis sesuatu"
"$BIN" --verify --bundle= --json > "$TMP/out69kosong.json" 2>/dev/null \
  && gagal "verify bundle nilai kosong harusnya gagal"
grep -q '"code":"invalid_bundle"' "$TMP/out69kosong.json" \
  || gagal "verify bundle nilai kosong tidak berkode invalid_bundle"
"$BIN" --help > "$TMP/help69.txt" || gagal "--help69 gagal"
grep -q -- "hiji --verify --bundle <file>" "$TMP/help69.txt" \
  || gagal "help tidak menyebut verify bundle"
grep -q "bundle_not_found" "$TMP/help69.txt" \
  || gagal "help tidak menyebut bundle_not_found"
[ "$("$BIN" --version)" = "hiji 0.87.0" ] || gagal "version bukan hiji 0.87.0"
cd "$TMP"



# 70. verify mendeteksi pointer Git LFS di pohon hasil
# (teks + JSON, strict gagal berkode, bundle sama,
# palsu tidak dituduh, rusak selalu gagal)
mkdir -p "$TMP/lfs70-a/sub/dalam" && cd "$TMP/lfs70-a" && git init -q -b main
printf 'version https://git-lfs.github.com/spec/v1\noid sha256:%s\nsize 12345\n' \
  "$(printf 'a%.0s' $(seq 64))" > besar.bin
printf 'version https://git-lfs.github.com/spec/v1\nsize 999\noid sha256:%s\n' \
  "$(printf 'b%.0s' $(seq 64))" > sub/dalam/video.mp4
printf 'version https://git-lfs.github.com/spec/v2\noid sha256:abc\nsize 1\n' > palsu.txt
printf 'catatan git-lfs\nversion https://git-lfs.github.com/spec/v1\n' > tengah.txt
printf '*.bin filter=lfs diff=lfs merge=lfs -text\n' > .gitattributes
python3 -c "
isi = 'version https://git-lfs.github.com/spec/v1\noid sha256:' + 'c' * 64 + '\nsize 5\n'
open('raksasa.bin', 'w').write(isi + 'x' * 2000)"
echo "isi lfs70 a" > isi.txt
git add . && git commit -qm "lfs70 a"
printf 'version https://git-lfs.github.com/spec/v1\noid sha256:%s\nsize 7\n' \
  "$(printf 'd%.0s' $(seq 64))" > lama.bin
git add lama.bin && git commit -qm "pointer lama"
git rm -q lama.bin && git commit -qm "hapus pointer lama"
buat_repo lfs70-b "isi lfs70 B"
cd "$TMP"
"$BIN" "$TMP/lfs70-a" "$TMP/lfs70-b" "$TMP/hasil-lfs70" \
  --bundle "$TMP/hasil-lfs70.bundle" > /dev/null \
  || gagal "gabung lfs70 gagal"
# teks: lolos dengan peringatan, dua pointer asli saja;
# palsu, raksasa >=1024, .gitattributes, dan pointer
# commit lama yang sudah dihapus tidak dilaporkan
"$BIN" --verify "$TMP/hasil-lfs70" "$TMP/lfs70-a" "$TMP/lfs70-b" \
  > "$TMP/out70.txt" || gagal "verify lfs70 harusnya lolos dengan peringatan"
grep -qF "Peringatan: ditemukan 2 berkas pointer Git LFS di pohon hasil; objek LFS-nya tidak ikut terverifikasi, jadi verifikasi riwayat tetap lolos, tetapi isi berkas besar tersebut belum terbukti utuh." \
  "$TMP/out70.txt" || gagal "verify lfs70 peringatan LFS tidak persis"
grep -q "bukan isi utuh" "$TMP/out70.txt" \
  || gagal "verify lfs70 kalimat utama masih mengklaim utuh"
[ "$(grep -c '^- pointer LFS:' "$TMP/out70.txt")" -eq 2 ] \
  || gagal "verify lfs70 jumlah baris pointer bukan 2"
grep -q "^- pointer LFS: lfs70-a/besar.bin (oid sha256:$(printf 'a%.0s' $(seq 64)), size 12345)$" \
  "$TMP/out70.txt" || gagal "verify lfs70 pointer besar.bin tidak dilaporkan persis"
grep -q "^- pointer LFS: lfs70-a/sub/dalam/video.mp4 " "$TMP/out70.txt" \
  || gagal "verify lfs70 pointer subfolder dalam tidak dilaporkan"
grep -q "palsu.txt\|raksasa.bin\|lama.bin\|tengah.txt" "$TMP/out70.txt" \
  && gagal "verify lfs70 menuduh berkas palsu/raksasa/lama"
# JSON: stdout murni, daftar + oid/size + status
"$BIN" --verify "$TMP/hasil-lfs70" "$TMP/lfs70-a" "$TMP/lfs70-b" --json \
  > "$TMP/out70.json" || gagal "verify lfs70 --json harusnya lolos"
python3 - "$TMP/out70.json" <<'PYEOF70' || gagal "json verify lfs70 salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and d["failures"] == [], d
lfs = d["lfs_pointers"]
assert lfs["count"] == 2 and lfs["truncated"] is False, lfs
assert lfs["scan_complete"] is True, lfs
assert lfs["paths"] == ["lfs70-a/besar.bin", "lfs70-a/sub/dalam/video.mp4"], lfs
assert lfs["pointers"][0] == {
    "path": "lfs70-a/besar.bin",
    "oid": "sha256:" + "a" * 64,
    "size": 12345,
    "verification": "not_verified",
}, lfs
assert lfs["pointers"][1]["oid"] == "sha256:" + "b" * 64, lfs
assert lfs["pointers"][1]["size"] == 999, lfs
assert d["invalid_lfs_pointers"] == {"count": 0, "entries": [], "truncated": False}, d
PYEOF70
# strict: gagal teks + JSON berkode, daftar sama
"$BIN" --verify --strict "$TMP/hasil-lfs70" "$TMP/lfs70-a" "$TMP/lfs70-b" \
  > "$TMP/out70strict.txt" 2>&1 \
  && gagal "verify strict lfs70 harusnya gagal"
grep -qF "Dalam mode strict, temuan ini membuat verifikasi gagal." \
  "$TMP/out70strict.txt" || gagal "verify strict lfs70 tidak menyebut strict gagal"
"$BIN" --verify --strict "$TMP/hasil-lfs70" "$TMP/lfs70-a" "$TMP/lfs70-b" --json \
  > "$TMP/out70strict.json" 2>/dev/null \
  && gagal "verify strict lfs70 --json harusnya gagal"
python3 - "$TMP/out70strict.json" <<'PYEOF70S' || gagal "json verify strict lfs70 salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is False and d["strict"] is True, d
assert [f["code"] for f in d["failures"]] == ["lfs_pointer_unverified"], d
assert "2 berkas pointer Git LFS" in d["failures"][0]["message"], d
assert "lfs70-a/besar.bin" in d["failures"][0]["message"], d
assert d["lfs_pointers"]["count"] == 2, d
PYEOF70S
# bundle-verify: laporan pointer sama persis
"$BIN" --verify --bundle "$TMP/hasil-lfs70.bundle" > "$TMP/out70bundle.txt" \
  || gagal "verify bundle lfs70 harusnya lolos dengan peringatan"
grep -qF "Peringatan: ditemukan 2 berkas pointer Git LFS di pohon hasil" \
  "$TMP/out70bundle.txt" || gagal "verify bundle lfs70 peringatan LFS hilang"
[ "$(grep -c '^- pointer LFS:' "$TMP/out70bundle.txt")" -eq 2 ] \
  || gagal "verify bundle lfs70 jumlah baris pointer bukan 2"
"$BIN" --verify --bundle "$TMP/hasil-lfs70.bundle" --json \
  > "$TMP/out70bundle.json" || gagal "verify bundle lfs70 --json harusnya lolos"
python3 - "$TMP/out70bundle.json" "$TMP/out70.json" <<'PYEOF70B' || gagal "json verify bundle lfs70 tidak sama dengan verify biasa"
import json, sys
bundle = json.load(open(sys.argv[1]))
biasa = json.load(open(sys.argv[2]))
assert bundle["ok"] is True and bundle["failures"] == [], bundle
assert bundle["lfs_pointers"] == biasa["lfs_pointers"], bundle
assert bundle["invalid_lfs_pointers"] == biasa["invalid_lfs_pointers"], bundle
PYEOF70B
"$BIN" --verify --strict --bundle "$TMP/hasil-lfs70.bundle" --json \
  > "$TMP/out70bundlestrict.json" 2>/dev/null \
  && gagal "verify bundle strict lfs70 harusnya gagal"
grep -q '"code":"lfs_pointer_unverified"' "$TMP/out70bundlestrict.json" \
  || gagal "verify bundle strict lfs70 tidak berkode lfs_pointer_unverified"
# bersih tanpa LFS: daftar kosong hadir, strict lolos
buat_repo bersih70-a "isi bersih70 A"
buat_repo bersih70-b "isi bersih70 B"
cd "$TMP"
"$BIN" "$TMP/bersih70-a" "$TMP/bersih70-b" "$TMP/hasil-bersih70" > /dev/null \
  || gagal "gabung bersih70 gagal"
"$BIN" --verify --strict "$TMP/hasil-bersih70" "$TMP/bersih70-a" "$TMP/bersih70-b" \
  --json > "$TMP/out70bersih.json" \
  || gagal "verify strict bersih70 harusnya lolos"
python3 - "$TMP/out70bersih.json" <<'PYEOF70C' || gagal "json verify bersih70 salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and d["failures"] == [], d
assert d["lfs_pointers"] == {
    "count": 0, "paths": [], "pointers": [],
    "truncated": False, "scan_complete": True,
}, d
assert d["invalid_lfs_pointers"]["count"] == 0, d
PYEOF70C
# pointer rusak: header persis tapi oid/size tidak sah
# gagal di mode biasa maupun strict, kode terpisah
mkdir -p "$TMP/lfs70-rusak" && cd "$TMP/lfs70-rusak" && git init -q -b main
printf 'version https://git-lfs.github.com/spec/v1\noid sha256:abc\nsize 10\n' \
  > rusak-oid.bin
printf 'version https://git-lfs.github.com/spec/v1\noid sha256:%s\nsize abc\n' \
  "$(printf 'e%.0s' $(seq 64))" > rusak-size.bin
echo "isi rusak70" > isi.txt
git add . && git commit -qm "lfs70 rusak"
cd "$TMP"
"$BIN" "$TMP/lfs70-rusak" "$TMP/lfs70-b" "$TMP/hasil-rusak70" \
  --bundle "$TMP/hasil-rusak70.bundle" > /dev/null \
  || gagal "gabung rusak70 gagal"
"$BIN" --verify "$TMP/hasil-rusak70" "$TMP/lfs70-rusak" "$TMP/lfs70-b" \
  > "$TMP/out70rusak.txt" 2>&1 \
  && gagal "verify rusak70 harusnya gagal walau tanpa strict"
grep -q "^- pointer LFS rusak: lfs70-rusak/rusak-oid.bin (invalid_oid)$" \
  "$TMP/out70rusak.txt" || gagal "verify rusak70 oid rusak tidak dilaporkan"
grep -q "^- pointer LFS rusak: lfs70-rusak/rusak-size.bin (invalid_size)$" \
  "$TMP/out70rusak.txt" || gagal "verify rusak70 size rusak tidak dilaporkan"
"$BIN" --verify "$TMP/hasil-rusak70" "$TMP/lfs70-rusak" "$TMP/lfs70-b" --json \
  > "$TMP/out70rusak.json" 2>/dev/null \
  && gagal "verify rusak70 --json harusnya gagal"
python3 - "$TMP/out70rusak.json" <<'PYEOF70R' || gagal "json verify rusak70 salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is False, d
assert [f["code"] for f in d["failures"]] == ["invalid_lfs_pointer"], d
assert d["lfs_pointers"]["count"] == 0, d
rusak = d["invalid_lfs_pointers"]
assert rusak["count"] == 2 and rusak["truncated"] is False, rusak
assert rusak["entries"] == [
    {"path": "lfs70-rusak/rusak-oid.bin", "reason": "invalid_oid"},
    {"path": "lfs70-rusak/rusak-size.bin", "reason": "invalid_size"},
], rusak
PYEOF70R
"$BIN" --verify --bundle "$TMP/hasil-rusak70.bundle" --json \
  > "$TMP/out70rusakbundle.json" 2>/dev/null \
  && gagal "verify bundle rusak70 harusnya gagal"
grep -q '"code":"invalid_lfs_pointer"' "$TMP/out70rusakbundle.json" \
  || gagal "verify bundle rusak70 tidak berkode invalid_lfs_pointer"
# 21 pointer di bawah batas tampil 100: semua tampil
mkdir -p "$TMP/lfs70-banyak" && cd "$TMP/lfs70-banyak" && git init -q -b main
for i in $(seq -w 1 21); do
  printf 'version https://git-lfs.github.com/spec/v1\noid sha256:%s\nsize %s\n' \
    "$(printf 'f%.0s' $(seq 64))" "$i" > "p$i.bin"
done
echo "isi banyak70" > isi.txt
git add . && git commit -qm "lfs70 banyak"
cd "$TMP"
"$BIN" "$TMP/lfs70-banyak" "$TMP/lfs70-b" "$TMP/hasil-banyak70" > /dev/null \
  || gagal "gabung banyak70 gagal"
"$BIN" --verify "$TMP/hasil-banyak70" "$TMP/lfs70-banyak" "$TMP/lfs70-b" --json \
  > "$TMP/out70banyak.json" || gagal "verify banyak70 --json harusnya lolos"
python3 - "$TMP/out70banyak.json" <<'PYEOF70M' || gagal "json verify banyak70 salah"
import json, sys
d = json.load(open(sys.argv[1]))
lfs = d["lfs_pointers"]
assert lfs["count"] == 21 and lfs["truncated"] is False, lfs
assert d["lfs_pointers_total"] == 21, d
assert d["lfs_pointers_truncated"] is False, d
assert len(lfs["paths"]) == 21 and len(lfs["pointers"]) == 21, lfs
assert lfs["paths"][0] == "lfs70-banyak/p01.bin", lfs
assert lfs["paths"][-1] == "lfs70-banyak/p21.bin", lfs
PYEOF70M
"$BIN" --verify "$TMP/hasil-banyak70" "$TMP/lfs70-banyak" "$TMP/lfs70-b" \
  > "$TMP/out70banyak.txt" || gagal "verify banyak70 harusnya lolos"
grep -qF -- "- ringkasan pointer LFS: total 21, ditampilkan 21, terpotong 0" \
  "$TMP/out70banyak.txt" \
  || gagal "verify banyak70 baris ringkasan pointer hilang"
# path ber-newline: JSON escape sah, teks tanpa baris palsu
mkdir -p "$TMP/lfs70-aneh" && cd "$TMP/lfs70-aneh" && git init -q -b main
printf 'version https://git-lfs.github.com/spec/v1\noid sha256:%s\nsize 42\n' \
  "$(printf '9%.0s' $(seq 64))" > "$(printf 'aneh\nbaris.bin')"
echo "isi aneh70" > isi.txt
git add . && git commit -qm "lfs70 aneh"
cd "$TMP"
"$BIN" "$TMP/lfs70-aneh" "$TMP/lfs70-b" "$TMP/hasil-aneh70" > /dev/null \
  || gagal "gabung aneh70 gagal"
"$BIN" --verify "$TMP/hasil-aneh70" "$TMP/lfs70-aneh" "$TMP/lfs70-b" --json \
  > "$TMP/out70aneh.json" || gagal "verify aneh70 --json harusnya lolos"
python3 - "$TMP/out70aneh.json" <<'PYEOF70A' || gagal "json verify aneh70 salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["lfs_pointers"]["paths"] == ["lfs70-aneh/aneh\nbaris.bin"], d
PYEOF70A
"$BIN" --verify "$TMP/hasil-aneh70" "$TMP/lfs70-aneh" "$TMP/lfs70-b" \
  > "$TMP/out70aneh.txt" || gagal "verify aneh70 harusnya lolos"
[ "$(grep -c '^- pointer LFS:' "$TMP/out70aneh.txt")" -eq 1 ] \
  || gagal "verify aneh70 baris pointer bukan 1"
grep -qF 'lfs70-aneh/aneh\nbaris.bin' "$TMP/out70aneh.txt" \
  || gagal "verify aneh70 path newline tidak di-escape di teks"
[ "$(grep -c '^baris' "$TMP/out70aneh.txt")" -eq 0 ] \
  || gagal "verify aneh70 path menyisipkan baris palsu"
"$BIN" --help > "$TMP/help70.txt" || gagal "--help70 gagal"
grep -q "lfs_pointer_unverified" "$TMP/help70.txt" \
  || gagal "help tidak menyebut lfs_pointer_unverified"
grep -q "invalid_lfs_pointer" "$TMP/help70.txt" \
  || gagal "help tidak menyebut invalid_lfs_pointer"
cd "$TMP"


# 71. verify melaporkan entri submodule (gitlink)
# di pohon hasil yang isinya tidak terverifikasi
# (teks + JSON, strict gagal berkode, bundle sama,
# tanpa .gitmodules tetap dilaporkan, commit
# gitlink yang tidak ada di repo hasil itu normal)
mkdir -p "$TMP/sub71-a" && cd "$TMP/sub71-a" && git init -q -b main
echo "isi sub71 a" > isi.txt
printf '[submodule "lib"]\n\tpath = lib\n\turl = https://contoh.id/lib.git\n' \
  > .gitmodules
printf 'version https://git-lfs.github.com/spec/v1\noid sha256:%s\nsize 42\n' \
  "$(printf 'e%.0s' $(seq 64))" > besar.bin
git add . && git commit -qm "sub71 a"
git update-index --add --cacheinfo \
  160000,1111111111111111111111111111111111111111,lib
git update-index --add --cacheinfo \
  160000,2222222222222222222222222222222222222222,tanpa-modul
git update-index --add --cacheinfo \
  160000,3333333333333333333333333333333333333333,sub/dalam
git commit -qm "gitlink sub71"
buat_repo sub71-b "isi sub71 B"
cd "$TMP"
"$BIN" "$TMP/sub71-a" "$TMP/sub71-b" "$TMP/hasil-sub71" \
  --bundle "$TMP/hasil-sub71.bundle" > /dev/null \
  || gagal "gabung sub71 gagal"
# teks: lolos dengan peringatan; lib ber-.gitmodules,
# tanpa-modul tanpa .gitmodules, dan sub/dalam
# bersarang sama-sama dilaporkan sekali, path lengkap;
# commit gitlink tidak ada di repo hasil bukan korupsi
"$BIN" --verify "$TMP/hasil-sub71" "$TMP/sub71-a" "$TMP/sub71-b" \
  > "$TMP/out71.txt" || gagal "verify sub71 harusnya lolos dengan peringatan"
grep -qF "Peringatan: ditemukan 3 entri submodule (gitlink) di pohon hasil; isi submodule-nya tidak ikut terverifikasi, jadi verifikasi riwayat tetap lolos, tetapi isi submodule tersebut belum terbukti utuh." \
  "$TMP/out71.txt" || gagal "verify sub71 peringatan submodule tidak persis"
grep -q "bukan isi utuh" "$TMP/out71.txt" \
  || gagal "verify sub71 kalimat utama masih mengklaim utuh"
[ "$(grep -c '^- submodule:' "$TMP/out71.txt")" -eq 3 ] \
  || gagal "verify sub71 jumlah baris submodule bukan 3"
grep -q "^- submodule: sub71-a/lib (commit 1111111111111111111111111111111111111111)$" \
  "$TMP/out71.txt" || gagal "verify sub71 gitlink lib tidak dilaporkan persis"
grep -q "^- submodule: sub71-a/tanpa-modul (commit 2222222222222222222222222222222222222222)$" \
  "$TMP/out71.txt" || gagal "verify sub71 gitlink tanpa .gitmodules tidak dilaporkan"
grep -q "^- submodule: sub71-a/sub/dalam (commit 3333333333333333333333333333333333333333)$" \
  "$TMP/out71.txt" || gagal "verify sub71 gitlink bersarang tidak dilaporkan"
# pointer LFS dan submodule dilaporkan terpisah
grep -qF "Peringatan: ditemukan 1 berkas pointer Git LFS di pohon hasil" \
  "$TMP/out71.txt" || gagal "verify sub71 peringatan LFS hilang"
"$BIN" --verify "$TMP/hasil-sub71" "$TMP/sub71-a" "$TMP/sub71-b" --json \
  > "$TMP/out71.json" || gagal "verify sub71 --json harusnya lolos"
python3 - "$TMP/out71.json" <<'PYEOF71' || gagal "json verify sub71 salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True, d
assert d["submodules"] == [
    {"path": "sub71-a/lib", "commit": "1" * 40,
     "verification": "not_verified"},
    {"path": "sub71-a/sub/dalam", "commit": "3" * 40,
     "verification": "not_verified"},
    {"path": "sub71-a/tanpa-modul", "commit": "2" * 40,
     "verification": "not_verified"},
], d["submodules"]
assert d["lfs_pointers"]["count"] == 1, d["lfs_pointers"]
assert d["lfs_pointers"]["paths"] == ["sub71-a/besar.bin"], d["lfs_pointers"]
PYEOF71
# strict: gagal berkode submodule_gitlink_unverified,
# terpisah dari kode LFS
"$BIN" --verify --strict "$TMP/hasil-sub71" "$TMP/sub71-a" "$TMP/sub71-b" \
  > "$TMP/out71strict.txt" 2>&1 \
  && gagal "verify strict sub71 harusnya gagal"
grep -qF "Dalam mode strict, temuan ini membuat verifikasi gagal." \
  "$TMP/out71strict.txt" || gagal "verify strict sub71 tidak menyebut strict gagal"
"$BIN" --verify --strict "$TMP/hasil-sub71" "$TMP/sub71-a" "$TMP/sub71-b" --json \
  > "$TMP/out71strict.json" 2>/dev/null \
  && gagal "verify strict sub71 --json harusnya gagal"
python3 - "$TMP/out71strict.json" <<'PYEOF71S' || gagal "json verify strict sub71 salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is False, d
assert [f["code"] for f in d["failures"]] == [
    "lfs_pointer_unverified", "submodule_gitlink_unverified"], d
assert "3 entri submodule (gitlink)" in d["failures"][1]["message"], d
assert "sub71-a/lib" in d["failures"][1]["message"], d
assert len(d["submodules"]) == 3, d["submodules"]
PYEOF71S
# bundle: laporan yang sama persis
"$BIN" --verify --bundle "$TMP/hasil-sub71.bundle" \
  > "$TMP/out71bundle.txt" \
  || gagal "verify bundle sub71 harusnya lolos dengan peringatan"
grep -qF "Peringatan: ditemukan 3 entri submodule (gitlink) di pohon hasil" \
  "$TMP/out71bundle.txt" || gagal "verify bundle sub71 peringatan submodule hilang"
[ "$(grep -c '^- submodule:' "$TMP/out71bundle.txt")" -eq 3 ] \
  || gagal "verify bundle sub71 jumlah baris submodule bukan 3"
"$BIN" --verify --bundle "$TMP/hasil-sub71.bundle" --json \
  > "$TMP/out71bundle.json" || gagal "verify bundle sub71 --json harusnya lolos"
python3 - "$TMP/out71bundle.json" "$TMP/out71.json" <<'PYEOF71B' \
  || gagal "json verify bundle sub71 salah"
import json, sys
b = json.load(open(sys.argv[1]))
f = json.load(open(sys.argv[2]))
assert b["ok"] is True and b["output"] is None, b
assert b["submodules"] == f["submodules"], (b["submodules"], f["submodules"])
assert b["lfs_pointers"] == f["lfs_pointers"], b
PYEOF71B
"$BIN" --verify --strict --bundle "$TMP/hasil-sub71.bundle" --json \
  > "$TMP/out71bundlestrict.json" 2>/dev/null \
  && gagal "verify strict bundle sub71 harusnya gagal"
python3 - "$TMP/out71bundlestrict.json" <<'PYEOF71BS' \
  || gagal "json verify strict bundle sub71 salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is False, d
assert [f["code"] for f in d["failures"]] == [
    "lfs_pointer_unverified", "submodule_gitlink_unverified"], d
PYEOF71BS
# gitlink di akar pohon hasil juga dilaporkan
cd "$TMP/hasil-sub71"
git update-index --add --cacheinfo \
  160000,4444444444444444444444444444444444444444,sub-akar
git commit -qm "gitlink akar hasil"
cd "$TMP"
"$BIN" --verify "$TMP/hasil-sub71" "$TMP/sub71-a" "$TMP/sub71-b" --json \
  > "$TMP/out71akar.json" || gagal "verify akar sub71 harusnya lolos"
python3 - "$TMP/out71akar.json" <<'PYEOF71A' || gagal "json verify akar sub71 salah"
import json, sys
d = json.load(open(sys.argv[1]))
paths = [s["path"] for s in d["submodules"]]
assert paths == ["sub-akar", "sub71-a/lib", "sub71-a/sub/dalam",
                 "sub71-a/tanpa-modul"], paths
assert d["submodules"][0]["commit"] == "4" * 40, d["submodules"]
PYEOF71A
# tanpa submodule: array submodules tetap hadir []
buat_repo bersih71-a "isi bersih71 A"
buat_repo bersih71-b "isi bersih71 B"
cd "$TMP"
"$BIN" "$TMP/bersih71-a" "$TMP/bersih71-b" "$TMP/hasil-bersih71" \
  --bundle "$TMP/hasil-bersih71.bundle" > /dev/null \
  || gagal "gabung bersih71 gagal"
"$BIN" --verify "$TMP/hasil-bersih71" "$TMP/bersih71-a" "$TMP/bersih71-b" --json \
  > "$TMP/out71kosong.json" || gagal "verify kosong sub71 harusnya lolos"
python3 - "$TMP/out71kosong.json" <<'PYEOF71K' || gagal "json verify kosong sub71 salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["submodules"] == [], d
PYEOF71K
"$BIN" --verify --bundle "$TMP/hasil-bersih71.bundle" --json \
  > "$TMP/out71kosongbundle.json" \
  || gagal "verify bundle kosong sub71 harusnya lolos"
python3 - "$TMP/out71kosongbundle.json" <<'PYEOF71KB' \
  || gagal "json verify bundle kosong sub71 salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["submodules"] == [], d
PYEOF71KB
"$BIN" --help > "$TMP/help71.txt" || gagal "--help71 gagal"
grep -q "submodule_gitlink_unverified" "$TMP/help71.txt" \
  || gagal "help tidak menyebut submodule_gitlink_unverified"
cd "$TMP"




# 72. verify melaporkan symlink di pohon hasil yang
# targetnya tidak diikuti/diperiksa (teks + JSON path
# saja tanpa target, strict gagal berkode, bundle sama,
# symlink putus bukan korupsi fsck)
mkdir -p "$TMP/sym72-a/sub" && cd "$TMP/sym72-a" && git init -q -b main
echo "isi sym72 a" > isi.txt
echo "isi sub sym72" > sub/isi-sub.txt
printf 'version https://git-lfs.github.com/spec/v1\noid sha256:%s\nsize 42\n' \
  "$(printf 'f%.0s' $(seq 64))" > besar.bin
ln -s isi.txt tautan-sehat
ln -s sub tautan-folder
ln -s tidak-ada-72 tautan-putus
ln -s /etc/hostname tautan-absolut
ln -s ../../luar-72 tautan-keluar
ln -s ../isi.txt sub/tautan-dalam
ln -s isi.txt tautan-sama-1
ln -s isi.txt tautan-sama-2
ln -s isi.txt "tautan spasi"
ln -s isi.txt "$(printf 'aneh\nbaris')"
git add . && git commit -qm "sym72 a"
git update-index --add --cacheinfo \
  160000,5555555555555555555555555555555555555555,lib
git commit -qm "gitlink sym72"
buat_repo sym72-b "isi sym72 B"
cd "$TMP"
"$BIN" "$TMP/sym72-a" "$TMP/sym72-b" "$TMP/hasil-sym72" \
  --bundle "$TMP/hasil-sym72.bundle" > /dev/null \
  || gagal "gabung sym72 gagal"
# teks: lolos dengan peringatan; sehat/folder/putus/
# absolut/keluar/bersarang/spasi/newline dan dua path
# berblob target sama sama-sama dilaporkan sekali,
# path lengkap hasil gabungan; symlink putus bukan
# korupsi, fsck tetap lolos; target tidak bocor
"$BIN" --verify "$TMP/hasil-sym72" "$TMP/sym72-a" "$TMP/sym72-b" \
  > "$TMP/out72.txt" || gagal "verify sym72 harusnya lolos dengan peringatan"
grep -qF "Peringatan: ditemukan 10 symlink di pohon hasil; target symlink-nya tidak diikuti dan tidak ikut terverifikasi, jadi verifikasi riwayat tetap lolos, tetapi tujuan symlink tersebut belum terbukti ada atau aman." \
  "$TMP/out72.txt" || gagal "verify sym72 peringatan symlink tidak persis"
grep -q "bukan isi utuh" "$TMP/out72.txt" \
  || gagal "verify sym72 kalimat utama masih mengklaim utuh"
grep -qF -- "- integritas objek: git fsck --full lolos" "$TMP/out72.txt" \
  || gagal "verify sym72 fsck tidak lolos, symlink putus dianggap korupsi"
# teks manusia hanya agregat per target_kind:
# tanpa daftar path, tanpa hash, tanpa target
grep -qF -- "- symlink belum terverifikasi: 10" "$TMP/out72.txt" \
  || gagal "verify sym72 agregat total symlink hilang"
grep -qF -- "  relative_inside: 7" "$TMP/out72.txt" \
  || gagal "verify sym72 agregat relative_inside salah"
grep -qF -- "  relative_outside: 1" "$TMP/out72.txt" \
  || gagal "verify sym72 agregat relative_outside salah"
grep -qF -- "  absolute: 1" "$TMP/out72.txt" \
  || gagal "verify sym72 agregat absolute salah"
grep -qF -- "  broken_or_missing: 1" "$TMP/out72.txt" \
  || gagal "verify sym72 agregat broken_or_missing salah"
grep -q "unreadable" "$TMP/out72.txt" \
  && gagal "verify sym72 agregat nol unreadable ikut tampil"
grep -q "^- symlink: " "$TMP/out72.txt" \
  && gagal "verify sym72 teks masih mendaftar path symlink"
grep -q "sym72-a/tautan-sehat" "$TMP/out72.txt" \
  && gagal "verify sym72 teks masih menyebut path symlink"
grep -q "$(printf %s isi.txt | sha256sum | cut -d' ' -f1)" "$TMP/out72.txt" \
  && gagal "verify sym72 hash target bocor ke teks"
grep -q "/etc/hostname" "$TMP/out72.txt" \
  && gagal "verify sym72 target absolut bocor ke teks"
grep -q "luar-72" "$TMP/out72.txt" \
  && gagal "verify sym72 target keluar repo bocor ke teks"
# pointer LFS dan submodule dilaporkan terpisah
grep -qF "Peringatan: ditemukan 1 berkas pointer Git LFS di pohon hasil" \
  "$TMP/out72.txt" || gagal "verify sym72 peringatan LFS hilang"
grep -qF "Peringatan: ditemukan 1 entri submodule (gitlink) di pohon hasil" \
  "$TMP/out72.txt" || gagal "verify sym72 peringatan submodule hilang"
"$BIN" --verify "$TMP/hasil-sym72" "$TMP/sym72-a" "$TMP/sym72-b" --json \
  > "$TMP/out72.json" || gagal "verify sym72 --json harusnya lolos"
python3 - "$TMP/out72.json" <<'PYEOF72' || gagal "json verify sym72 salah"
import hashlib, json, sys
d = json.load(open(sys.argv[1]))
def h(target):
    return hashlib.sha256(target.encode()).hexdigest()
assert d["ok"] is True, d
assert d["symlinks"] == [
    {"path": "sym72-a/aneh\nbaris", "target_kind": "relative_inside",
     "target_sha256": h("isi.txt")},
    {"path": "sym72-a/sub/tautan-dalam", "target_kind": "relative_inside",
     "target_sha256": h("../isi.txt")},
    {"path": "sym72-a/tautan spasi", "target_kind": "relative_inside",
     "target_sha256": h("isi.txt")},
    {"path": "sym72-a/tautan-absolut", "target_kind": "absolute",
     "target_sha256": h("/etc/hostname")},
    {"path": "sym72-a/tautan-folder", "target_kind": "relative_inside",
     "target_sha256": h("sub")},
    {"path": "sym72-a/tautan-keluar", "target_kind": "relative_outside",
     "target_sha256": h("../../luar-72")},
    {"path": "sym72-a/tautan-putus", "target_kind": "broken_or_missing",
     "target_sha256": h("tidak-ada-72")},
    {"path": "sym72-a/tautan-sama-1", "target_kind": "relative_inside",
     "target_sha256": h("isi.txt")},
    {"path": "sym72-a/tautan-sama-2", "target_kind": "relative_inside",
     "target_sha256": h("isi.txt")},
    {"path": "sym72-a/tautan-sehat", "target_kind": "relative_inside",
     "target_sha256": h("isi.txt")},
], d["symlinks"]
assert "/etc/hostname" not in json.dumps(d), d
assert "luar-72" not in json.dumps(d), d
assert "tidak-ada-72" not in json.dumps(d), d
assert d["submodules"] == [
    {"path": "sym72-a/lib", "commit": "5" * 40,
     "verification": "not_verified"}], d["submodules"]
assert d["lfs_pointers"]["count"] == 1, d["lfs_pointers"]
assert d["lfs_pointers"]["paths"] == ["sym72-a/besar.bin"], d["lfs_pointers"]
PYEOF72
# strict: gagal berkode symlink_unverified, terpisah
# dari kode LFS dan submodule
"$BIN" --verify --strict "$TMP/hasil-sym72" "$TMP/sym72-a" "$TMP/sym72-b" \
  > "$TMP/out72strict.txt" 2>&1 \
  && gagal "verify strict sym72 harusnya gagal"
grep -qF "Dalam mode strict, temuan ini membuat verifikasi gagal." \
  "$TMP/out72strict.txt" || gagal "verify strict sym72 tidak menyebut strict gagal"
"$BIN" --verify --strict "$TMP/hasil-sym72" "$TMP/sym72-a" "$TMP/sym72-b" --json \
  > "$TMP/out72strict.json" 2>/dev/null \
  && gagal "verify strict sym72 --json harusnya gagal"
python3 - "$TMP/out72strict.json" <<'PYEOF72S' || gagal "json verify strict sym72 salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is False, d
assert [f["code"] for f in d["failures"]] == [
    "lfs_pointer_unverified", "submodule_gitlink_unverified",
    "symlink_unverified"], d
assert "10 symlink" in d["failures"][2]["message"], d
assert len(d["symlinks"]) == 10, d["symlinks"]
PYEOF72S
# bundle: laporan yang sama persis
"$BIN" --verify --bundle "$TMP/hasil-sym72.bundle" \
  > "$TMP/out72bundle.txt" \
  || gagal "verify bundle sym72 harusnya lolos dengan peringatan"
grep -qF "Peringatan: ditemukan 10 symlink di pohon hasil" \
  "$TMP/out72bundle.txt" || gagal "verify bundle sym72 peringatan symlink hilang"
grep -qF -- "- symlink belum terverifikasi: 10" "$TMP/out72bundle.txt" \
  || gagal "verify bundle sym72 agregat symlink hilang"
grep -qF -- "  relative_inside: 7" "$TMP/out72bundle.txt" \
  || gagal "verify bundle sym72 agregat relative_inside salah"
grep -q "^- symlink: " "$TMP/out72bundle.txt" \
  && gagal "verify bundle sym72 teks masih mendaftar path symlink"
grep -qF -- "- integritas objek: git fsck --full lolos" \
  "$TMP/out72bundle.txt" \
  || gagal "verify bundle sym72 fsck tidak lolos"
"$BIN" --verify --bundle "$TMP/hasil-sym72.bundle" --json \
  > "$TMP/out72bundle.json" || gagal "verify bundle sym72 --json harusnya lolos"
python3 - "$TMP/out72bundle.json" "$TMP/out72.json" <<'PYEOF72B' \
  || gagal "json verify bundle sym72 salah"
import json, sys
b = json.load(open(sys.argv[1]))
f = json.load(open(sys.argv[2]))
assert b["ok"] is True and b["output"] is None, b
assert b["symlinks"] == f["symlinks"], (b["symlinks"], f["symlinks"])
assert b["submodules"] == f["submodules"], b
assert b["lfs_pointers"] == f["lfs_pointers"], b
PYEOF72B
"$BIN" --verify --strict --bundle "$TMP/hasil-sym72.bundle" --json \
  > "$TMP/out72bundlestrict.json" 2>/dev/null \
  && gagal "verify strict bundle sym72 harusnya gagal"
python3 - "$TMP/out72bundlestrict.json" <<'PYEOF72BS' \
  || gagal "json verify strict bundle sym72 salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is False, d
assert [f["code"] for f in d["failures"]] == [
    "lfs_pointer_unverified", "submodule_gitlink_unverified",
    "symlink_unverified"], d
PYEOF72BS
# symlink di akar pohon hasil juga dilaporkan
cd "$TMP/hasil-sym72"
ln -s sym72-a/isi.txt tautan-akar
git add tautan-akar && git commit -qm "symlink akar hasil"
cd "$TMP"
"$BIN" --verify "$TMP/hasil-sym72" "$TMP/sym72-a" "$TMP/sym72-b" --json \
  > "$TMP/out72akar.json" || gagal "verify akar sym72 harusnya lolos"
python3 - "$TMP/out72akar.json" <<'PYEOF72A' || gagal "json verify akar sym72 salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert len(d["symlinks"]) == 11, d["symlinks"]
assert d["symlinks"][-1]["path"] == "tautan-akar", d["symlinks"]
assert d["symlinks"][-1]["target_kind"] == "relative_inside", d["symlinks"]
paths = [e["path"] for e in d["symlinks"]]
assert paths == sorted(paths), paths
PYEOF72A
# tanpa symlink: array symlinks tetap hadir []
buat_repo bersih72-a "isi bersih72 A"
buat_repo bersih72-b "isi bersih72 B"
cd "$TMP"
"$BIN" "$TMP/bersih72-a" "$TMP/bersih72-b" "$TMP/hasil-bersih72" \
  --bundle "$TMP/hasil-bersih72.bundle" > /dev/null \
  || gagal "gabung bersih72 gagal"
"$BIN" --verify "$TMP/hasil-bersih72" "$TMP/bersih72-a" "$TMP/bersih72-b" --json \
  > "$TMP/out72kosong.json" || gagal "verify kosong sym72 harusnya lolos"
python3 - "$TMP/out72kosong.json" <<'PYEOF72K' || gagal "json verify kosong sym72 salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["symlinks"] == [], d
assert d["submodules"] == [], d
PYEOF72K
"$BIN" --verify --bundle "$TMP/hasil-bersih72.bundle" --json \
  > "$TMP/out72kosongbundle.json" \
  || gagal "verify bundle kosong sym72 harusnya lolos"
python3 - "$TMP/out72kosongbundle.json" <<'PYEOF72KB' \
  || gagal "json verify bundle kosong sym72 salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["symlinks"] == [], d
PYEOF72KB
"$BIN" --help > "$TMP/help72.txt" || gagal "--help72 gagal"
grep -q "symlink_unverified" "$TMP/help72.txt" \
  || gagal "help tidak menyebut symlink_unverified"
cd "$TMP"

# 73. verify melaporkan target_kind + hash string
# target symlink tanpa membocorkan target mentah
# (canary di semua target, teks agregat saja, JSON
# objek, strict, bundle sama persis, target berubah
# hash berubah, unreadable NUL + blob kelewat batas)
mkdir -p "$TMP/sym73-a/dir" && cd "$TMP/sym73-a" && git init -q -b main
echo "isi sym73" > canary73-dalam.txt
echo "isi dir sym73" > dir/isi.txt
ln -s canary73-dalam.txt link-dalam
ln -s canary73-dalam.txt link-sama
ln -s ../canary73-dalam.txt dir/link-dalam2
ln -s ../../canary73-keluar.txt link-keluar
ln -s ../../../canary73-keluar2.txt dir/link-keluar2
ln -s /canary73-absolut/rahasia link-absolut
ln -s 'C:\canary73-windows\rahasia' link-windows
ln -s '\\canary73-unc\share' link-unc
ln -s canary73-putus.txt link-putus
git add . && git commit -qm "sym73 a"
kosong73=$(printf '' | git hash-object -w --stdin)
git update-index --add --cacheinfo "120000,$kosong73,link-kosong"
nul73=$(printf 'canary73\0nul' | git hash-object -w --stdin)
git update-index --add --cacheinfo "120000,$nul73,link-nul"
besar73=$(python3 -c "import sys; sys.stdout.write('canary73-besar-' * 400)" \
  | git hash-object -w --stdin)
git update-index --add --cacheinfo "120000,$besar73,link-besar"
git commit -qm "sym73 blob khusus"
buat_repo sym73-b "isi sym73 B"
cd "$TMP"
# --no-checkout: target kosong dan target kelewat
# batas tidak bisa dibuat git sebagai symlink
# working tree, jadi hasil gabungan tanpa checkout
"$BIN" "$TMP/sym73-a" "$TMP/sym73-b" "$TMP/hasil-sym73" \
  --no-checkout --bundle "$TMP/hasil-sym73.bundle" > /dev/null \
  || gagal "gabung sym73 gagal"
# teks: lolos peringatan + agregat, canary dan hash
# tidak tampil, pindaian tidak lengkap disebut
# karena blob link-besar kelewat batas
"$BIN" --verify "$TMP/hasil-sym73" "$TMP/sym73-a" "$TMP/sym73-b" \
  > "$TMP/out73.txt" 2> "$TMP/err73.txt" \
  || gagal "verify sym73 harusnya lolos dengan peringatan"
grep -qF -- "- symlink belum terverifikasi: 12" "$TMP/out73.txt" \
  || gagal "verify sym73 agregat total salah"
grep -qF -- "  relative_inside: 3" "$TMP/out73.txt" \
  || gagal "verify sym73 agregat relative_inside salah"
grep -qF -- "  relative_outside: 2" "$TMP/out73.txt" \
  || gagal "verify sym73 agregat relative_outside salah"
grep -qF -- "  absolute: 3" "$TMP/out73.txt" \
  || gagal "verify sym73 agregat absolute salah"
grep -qF -- "  broken_or_missing: 2" "$TMP/out73.txt" \
  || gagal "verify sym73 agregat broken_or_missing salah"
grep -qF -- "  unreadable: 2" "$TMP/out73.txt" \
  || gagal "verify sym73 agregat unreadable salah"
grep -qF "pindaian symlink tidak bisa diperiksa penuh" "$TMP/out73.txt" \
  || gagal "verify sym73 pindaian tidak lengkap tidak disebut"
grep -q "canary73" "$TMP/out73.txt" \
  && gagal "verify sym73 canary target bocor ke teks"
grep -q "canary73" "$TMP/err73.txt" \
  && gagal "verify sym73 canary target bocor ke stderr"
grep -q "$(printf %s canary73-dalam.txt | sha256sum | cut -d' ' -f1)" \
  "$TMP/out73.txt" && gagal "verify sym73 hash bocor ke teks"
# JSON: objek persis, hash dihitung independen,
# canary tidak ada di mana pun
"$BIN" --verify "$TMP/hasil-sym73" "$TMP/sym73-a" "$TMP/sym73-b" --json \
  > "$TMP/out73.json" || gagal "verify sym73 --json harusnya lolos"
python3 - "$TMP/out73.json" <<'PYEOF73' || gagal "json verify sym73 salah"
import hashlib, json, sys
raw = open(sys.argv[1]).read()
assert "canary73" not in raw, raw
d = json.loads(raw)
def h(target):
    if isinstance(target, str):
        target = target.encode()
    return hashlib.sha256(target).hexdigest()
assert d["ok"] is True, d
assert d["symlinks"] == [
    {"path": "sym73-a/dir/link-dalam2", "target_kind": "relative_inside",
     "target_sha256": h("../canary73-dalam.txt")},
    {"path": "sym73-a/dir/link-keluar2", "target_kind": "relative_outside",
     "target_sha256": h("../../../canary73-keluar2.txt")},
    {"path": "sym73-a/link-absolut", "target_kind": "absolute",
     "target_sha256": h("/canary73-absolut/rahasia")},
    {"path": "sym73-a/link-besar", "target_kind": "unreadable",
     "target_sha256": None},
    {"path": "sym73-a/link-dalam", "target_kind": "relative_inside",
     "target_sha256": h("canary73-dalam.txt")},
    {"path": "sym73-a/link-keluar", "target_kind": "relative_outside",
     "target_sha256": h("../../canary73-keluar.txt")},
    {"path": "sym73-a/link-kosong", "target_kind": "broken_or_missing",
     "target_sha256": h("")},
    {"path": "sym73-a/link-nul", "target_kind": "unreadable",
     "target_sha256": h(b"canary73\x00nul")},
    {"path": "sym73-a/link-putus", "target_kind": "broken_or_missing",
     "target_sha256": h("canary73-putus.txt")},
    {"path": "sym73-a/link-sama", "target_kind": "relative_inside",
     "target_sha256": h("canary73-dalam.txt")},
    {"path": "sym73-a/link-unc", "target_kind": "absolute",
     "target_sha256": h("\\\\canary73-unc\\share")},
    {"path": "sym73-a/link-windows", "target_kind": "absolute",
     "target_sha256": h("C:\\canary73-windows\\rahasia")},
], d["symlinks"]
PYEOF73
# strict: gagal symlink_unverified lalu
# symlink_scan_incomplete, entri sama, canary aman
"$BIN" --verify --strict "$TMP/hasil-sym73" "$TMP/sym73-a" "$TMP/sym73-b" \
  > "$TMP/out73strict.txt" 2>&1 \
  && gagal "verify strict sym73 harusnya gagal"
grep -q "canary73" "$TMP/out73strict.txt" \
  && gagal "verify strict sym73 canary target bocor ke teks"
"$BIN" --verify --strict "$TMP/hasil-sym73" "$TMP/sym73-a" "$TMP/sym73-b" \
  --json > "$TMP/out73strict.json" 2>/dev/null \
  && gagal "verify strict sym73 --json harusnya gagal"
python3 - "$TMP/out73strict.json" "$TMP/out73.json" <<'PYEOF73S' \
  || gagal "json verify strict sym73 salah"
import json, sys
raw = open(sys.argv[1]).read()
assert "canary73" not in raw, raw
d = json.loads(raw)
f = json.load(open(sys.argv[2]))
assert d["ok"] is False, d
assert [x["code"] for x in d["failures"]] == [
    "symlink_unverified", "symlink_scan_incomplete"], d
assert d["symlinks"] == f["symlinks"], d
PYEOF73S
# bundle: entri symlink dan agregat sama persis
"$BIN" --verify --bundle "$TMP/hasil-sym73.bundle" \
  > "$TMP/out73bundle.txt" \
  || gagal "verify bundle sym73 harusnya lolos dengan peringatan"
grep -qF -- "- symlink belum terverifikasi: 12" "$TMP/out73bundle.txt" \
  || gagal "verify bundle sym73 agregat salah"
grep -q "canary73" "$TMP/out73bundle.txt" \
  && gagal "verify bundle sym73 canary target bocor ke teks"
"$BIN" --verify --bundle "$TMP/hasil-sym73.bundle" --json \
  > "$TMP/out73bundle.json" \
  || gagal "verify bundle sym73 --json harusnya lolos"
"$BIN" --verify --strict --bundle "$TMP/hasil-sym73.bundle" --json \
  > "$TMP/out73bundlestrict.json" 2>/dev/null \
  && gagal "verify strict bundle sym73 harusnya gagal"
python3 - "$TMP/out73bundle.json" "$TMP/out73.json" \
  "$TMP/out73bundlestrict.json" <<'PYEOF73B' \
  || gagal "json verify bundle sym73 salah"
import json, sys
b = json.load(open(sys.argv[1]))
f = json.load(open(sys.argv[2]))
bs = json.load(open(sys.argv[3]))
assert b["ok"] is True and b["output"] is None, b
assert b["symlinks"] == f["symlinks"], (b["symlinks"], f["symlinks"])
assert bs["ok"] is False, bs
assert [x["code"] for x in bs["failures"]] == [
    "symlink_unverified", "symlink_scan_incomplete"], bs
assert bs["symlinks"] == f["symlinks"], bs
PYEOF73B
# target berubah satu awalan ./ saja: hash berubah,
# kind tetap relative_inside
cd "$TMP/hasil-sym73"
berubah73=$(printf './canary73-dalam.txt' | git hash-object -w --stdin)
git update-index --add --cacheinfo \
  "120000,$berubah73,sym73-a/link-dalam"
git commit -qm "sym73 target berubah"
cd "$TMP"
"$BIN" --verify "$TMP/hasil-sym73" "$TMP/sym73-a" "$TMP/sym73-b" --json \
  > "$TMP/out73berubah.json" \
  || gagal "verify sym73 berubah harusnya lolos"
python3 - "$TMP/out73berubah.json" "$TMP/out73.json" <<'PYEOF73C' \
  || gagal "json verify sym73 berubah salah"
import hashlib, json, sys
d = json.load(open(sys.argv[1]))
f = json.load(open(sys.argv[2]))
baru = [e for e in d["symlinks"] if e["path"] == "sym73-a/link-dalam"][0]
lama = [e for e in f["symlinks"] if e["path"] == "sym73-a/link-dalam"][0]
assert baru["target_kind"] == "relative_inside", baru
assert baru["target_sha256"] == hashlib.sha256(
    b"./canary73-dalam.txt").hexdigest(), baru
assert baru["target_sha256"] != lama["target_sha256"], (baru, lama)
PYEOF73C
"$BIN" --help > "$TMP/help73.txt" || gagal "--help73 gagal"
grep -q "target_kind" "$TMP/help73.txt" \
  || gagal "help tidak menyebut target_kind"
grep -q "target_sha256" "$TMP/help73.txt" \
  || gagal "help tidak menyebut target_sha256"
cd "$TMP"


# 74. batas tampil verify 100 entri per kategori
# (0.55.4): tepat 100 tampil semua truncated false,
# 101 tampil 100 pertama urut path total 101
# truncated true di JSON dan teks, strict gagal
# dari total penuh, bundle-verify sama persis,
# invalid LFS cap terpisah, kategori kosong
# field total/truncated tetap hadir
buat_cap74() { # nama jumlah
  mkdir -p "$TMP/$1" && cd "$TMP/$1" && git init -q -b main
  echo "isi $1" > isi.txt
  i=0
  while [ "$i" -lt "$2" ]; do
    n=$(printf '%03d' "$i")
    printf 'version https://git-lfs.github.com/spec/v1\noid sha256:%s\nsize %s\n' \
      "$(printf 'a%.0s' $(seq 64))" "$i" > "p$n.bin"
    ln -s isi.txt "t$n"
    i=$((i + 1))
  done
  git add . && git commit -qm "cap74 $1"
  i=0
  while [ "$i" -lt "$2" ]; do
    n=$(printf '%03d' "$i")
    git update-index --add --cacheinfo \
      "160000,1111111111111111111111111111111111111111,g$n"
    i=$((i + 1))
  done
  git commit -qm "gitlink cap74 $1"
}
buat_repo cap74-b "isi cap74 B"
buat_cap74 cap100-a 100
cd "$TMP"
"$BIN" "$TMP/cap100-a" "$TMP/cap74-b" "$TMP/hasil-cap100" > /dev/null \
  || gagal "gabung cap100 gagal"
"$BIN" --verify "$TMP/hasil-cap100" "$TMP/cap100-a" "$TMP/cap74-b" --json \
  > "$TMP/out74-100.json" || gagal "verify cap100 --json harusnya lolos"
python3 - "$TMP/out74-100.json" <<'PYEOF74A' || gagal "json verify cap100 salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and d["failures"] == [], d
assert len(d["lfs_pointers"]["paths"]) == 100, d["lfs_pointers"]
assert len(d["submodules"]) == 100 and len(d["symlinks"]) == 100, d
for nama in ("lfs_pointers", "invalid_lfs_pointers",
             "submodules", "symlinks"):
    total = 0 if nama == "invalid_lfs_pointers" else 100
    assert d[nama + "_total"] == total, (nama, d)
    assert d[nama + "_truncated"] is False, (nama, d)
assert d["lfs_pointers"]["paths"][-1] == "cap100-a/p099.bin", d
assert d["submodules"][-1]["path"] == "cap100-a/g099", d
assert d["symlinks"][-1]["path"] == "cap100-a/t099", d
PYEOF74A
"$BIN" --verify "$TMP/hasil-cap100" "$TMP/cap100-a" "$TMP/cap74-b" \
  > "$TMP/out74-100.txt" || gagal "verify cap100 harusnya lolos"
for label in "pointer LFS" "submodule" "symlink"; do
  grep -qF -- "- ringkasan $label: total 100, ditampilkan 100, terpotong 0" \
    "$TMP/out74-100.txt" || gagal "verify cap100 ringkasan $label hilang"
done
buat_cap74 cap101-a 101
cd "$TMP"
"$BIN" "$TMP/cap101-a" "$TMP/cap74-b" "$TMP/hasil-cap101" \
  --bundle "$TMP/hasil-cap101.bundle" > /dev/null \
  || gagal "gabung cap101 gagal"
"$BIN" --verify "$TMP/hasil-cap101" "$TMP/cap101-a" "$TMP/cap74-b" --json \
  > "$TMP/out74-101.json" || gagal "verify cap101 --json harusnya lolos"
python3 - "$TMP/out74-101.json" <<'PYEOF74B' || gagal "json verify cap101 salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and d["failures"] == [], d
assert len(d["lfs_pointers"]["paths"]) == 100, d["lfs_pointers"]
assert len(d["lfs_pointers"]["pointers"]) == 100, d["lfs_pointers"]
assert len(d["submodules"]) == 100 and len(d["symlinks"]) == 100, d
for nama in ("lfs_pointers", "submodules", "symlinks"):
    assert d[nama + "_total"] == 101, (nama, d)
    assert d[nama + "_truncated"] is True, (nama, d)
assert d["invalid_lfs_pointers_total"] == 0, d
assert d["invalid_lfs_pointers_truncated"] is False, d
assert d["lfs_pointers"]["paths"][0] == "cap101-a/p000.bin", d
assert d["lfs_pointers"]["paths"][-1] == "cap101-a/p099.bin", d
assert d["submodules"][-1]["path"] == "cap101-a/g099", d
assert d["symlinks"][-1]["path"] == "cap101-a/t099", d
PYEOF74B
"$BIN" --verify "$TMP/hasil-cap101" "$TMP/cap101-a" "$TMP/cap74-b" \
  > "$TMP/out74-101.txt" || gagal "verify cap101 harusnya lolos"
[ "$(grep -c '^- pointer LFS:' "$TMP/out74-101.txt")" -eq 100 ] \
  || gagal "verify cap101 baris pointer bukan 100"
[ "$(grep -c '^- submodule:' "$TMP/out74-101.txt")" -eq 100 ] \
  || gagal "verify cap101 baris submodule bukan 100"
for label in "pointer LFS" "submodule" "symlink"; do
  grep -qF -- "- ringkasan $label: total 101, ditampilkan 100, terpotong 1" \
    "$TMP/out74-101.txt" || gagal "verify cap101 ringkasan $label hilang"
done
# strict gagal dari total penuh, tiga kode sekaligus
"$BIN" --verify --strict "$TMP/hasil-cap101" "$TMP/cap101-a" "$TMP/cap74-b" \
  --json > "$TMP/out74-strict.json" 2>/dev/null \
  && gagal "verify strict cap101 harusnya gagal"
python3 - "$TMP/out74-strict.json" <<'PYEOF74S' || gagal "json strict cap101 salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert [f["code"] for f in d["failures"]] == [
    "lfs_pointer_unverified",
    "submodule_gitlink_unverified",
    "symlink_unverified",
], d
PYEOF74S
# bundle-verify: angka dan daftar sama persis
"$BIN" --verify --bundle "$TMP/hasil-cap101.bundle" --json \
  > "$TMP/out74-bundle.json" || gagal "verify bundle cap101 harusnya lolos"
python3 - "$TMP/out74-bundle.json" "$TMP/out74-101.json" \
  <<'PYEOF74P' || gagal "json bundle cap101 tidak paritas"
import json, sys
b = json.load(open(sys.argv[1]))
f = json.load(open(sys.argv[2]))
for kunci in ("lfs_pointers", "invalid_lfs_pointers", "submodules",
              "symlinks", "lfs_pointers_total", "lfs_pointers_truncated",
              "invalid_lfs_pointers_total",
              "invalid_lfs_pointers_truncated",
              "submodules_total", "submodules_truncated",
              "symlinks_total", "symlinks_truncated"):
    assert b[kunci] == f[kunci], (kunci, b, f)
PYEOF74P
"$BIN" --verify --bundle "$TMP/hasil-cap101.bundle" \
  > "$TMP/out74-bundle.txt" || gagal "verify bundle cap101 teks harusnya lolos"
for label in "pointer LFS" "submodule" "symlink"; do
  grep -qF -- "- ringkasan $label: total 101, ditampilkan 100, terpotong 1" \
    "$TMP/out74-bundle.txt" || gagal "bundle cap101 ringkasan $label hilang"
done
"$BIN" --verify --strict --bundle "$TMP/hasil-cap101.bundle" --json \
  > "$TMP/out74-bundlestrict.json" 2>/dev/null \
  && gagal "verify bundle strict cap101 harusnya gagal"
python3 - "$TMP/out74-bundlestrict.json" <<'PYEOF74BS' \
  || gagal "json bundle strict cap101 salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert [f["code"] for f in d["failures"]] == [
    "lfs_pointer_unverified",
    "submodule_gitlink_unverified",
    "symlink_unverified",
], d
PYEOF74BS
# invalid LFS 101: cap terpisah dari pointer sah,
# tetap gagal tanpa strict, kategori lain kosong
# field total/truncated-nya tetap hadir
mkdir -p "$TMP/cap74-rusak" && cd "$TMP/cap74-rusak" && git init -q -b main
echo "isi cap74 rusak" > isi.txt
i=0
while [ "$i" -lt 101 ]; do
  n=$(printf '%03d' "$i")
  printf 'version https://git-lfs.github.com/spec/v1\noid sha256:abc\nsize %s\n' \
    "$i" > "r$n.bin"
  i=$((i + 1))
done
git add . && git commit -qm "cap74 rusak"
cd "$TMP"
"$BIN" "$TMP/cap74-rusak" "$TMP/cap74-b" "$TMP/hasil-cap74rusak" \
  --bundle "$TMP/hasil-cap74rusak.bundle" > /dev/null \
  || gagal "gabung cap74 rusak gagal"
"$BIN" --verify "$TMP/hasil-cap74rusak" "$TMP/cap74-rusak" "$TMP/cap74-b" \
  --json > "$TMP/out74-rusak.json" 2>/dev/null \
  && gagal "verify cap74 rusak harusnya gagal"
python3 - "$TMP/out74-rusak.json" <<'PYEOF74R' || gagal "json cap74 rusak salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert [f["code"] for f in d["failures"]] == ["invalid_lfs_pointer"], d
rusak = d["invalid_lfs_pointers"]
assert rusak["count"] == 101 and rusak["truncated"] is True, rusak
assert len(rusak["entries"]) == 100, rusak
assert rusak["entries"][-1]["path"] == "cap74-rusak/r099.bin", rusak
assert d["invalid_lfs_pointers_total"] == 101, d
assert d["invalid_lfs_pointers_truncated"] is True, d
assert d["lfs_pointers_total"] == 0, d
assert d["lfs_pointers_truncated"] is False, d
assert d["submodules"] == [] and d["submodules_total"] == 0, d
assert d["submodules_truncated"] is False, d
assert d["symlinks"] == [] and d["symlinks_total"] == 0, d
assert d["symlinks_truncated"] is False, d
PYEOF74R
"$BIN" --verify "$TMP/hasil-cap74rusak" "$TMP/cap74-rusak" "$TMP/cap74-b" \
  > "$TMP/out74-rusak.txt" 2>&1 \
  && gagal "verify cap74 rusak teks harusnya gagal"
[ "$(grep -c '^- pointer LFS rusak:' "$TMP/out74-rusak.txt")" -eq 100 ] \
  || gagal "verify cap74 rusak baris bukan 100"
grep -qF -- "- ringkasan pointer LFS rusak: total 101, ditampilkan 100, terpotong 1" \
  "$TMP/out74-rusak.txt" || gagal "verify cap74 rusak ringkasan hilang"
"$BIN" --verify --bundle "$TMP/hasil-cap74rusak.bundle" --json \
  > "$TMP/out74-rusakbundle.json" 2>/dev/null \
  && gagal "verify bundle cap74 rusak harusnya gagal"
python3 - "$TMP/out74-rusakbundle.json" "$TMP/out74-rusak.json" \
  <<'PYEOF74RP' || gagal "json bundle cap74 rusak tidak paritas"
import json, sys
b = json.load(open(sys.argv[1]))
f = json.load(open(sys.argv[2]))
assert b["invalid_lfs_pointers"] == f["invalid_lfs_pointers"], (b, f)
assert b["invalid_lfs_pointers_total"] == 101, b
assert b["invalid_lfs_pointers_truncated"] is True, b
PYEOF74RP
cd "$TMP"


# 75. deteksi + pelaporan ref_format (run 29 Des 07.01):
# format penyimpanan ref dibaca dari extensions.refstorage
# config repo sumber/output lewat perintah git, bukan dari
# .git/refs langsung. JSON dry-run/gabung/verify selalu
# membawa ref_format files/reftable/unknown (rencana,
# hasil terbaca dari repo output, per sumber; remote
# unknown jujur). Nilai extensions.refstorage aneh/kosong/
# duplikat ambigu ditolak invalid_ref_storage praflight
# sebelum menulis, tidak diam-diam dianggap files. Sumber
# reftable asli digabung+verify bila git setempat
# mendukung --ref-format=reftable; bila tidak, deteksi/
# pelaporan saja yang dibuktikan di mesin ini.
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-ref75-dry" \
  --dry-run --json > "$TMP/out75dry.json" \
  || gagal "dry-run ref75 gagal"
python3 - "$TMP/out75dry.json" <<'PYEOF75D' || gagal "json dry-run ref75 salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ref_format"] == "files", d
assert [s["ref_format"] for s in d["sources"]] == ["files", "files"], d
PYEOF75D
[ ! -e "$TMP/hasil-ref75-dry" ] || gagal "dry-run ref75 menulis output"
# rencana mengikuti format bawaan git mesin ini
GIT_DEFAULT_REF_FORMAT=reftable "$BIN" "$TMP/repo-a" "$TMP/repo-b" \
  "$TMP/hasil-ref75-dry" --dry-run --json > "$TMP/out75dry2.json" \
  || gagal "dry-run ref75 bawaan reftable gagal"
grep -q '"ref_format":"reftable"' "$TMP/out75dry2.json" \
  || gagal "dry-run ref75 rencana bukan reftable bawaan"
GIT_DEFAULT_REF_FORMAT=banana "$BIN" "$TMP/repo-a" "$TMP/repo-b" \
  "$TMP/hasil-ref75-dry" --dry-run --json > "$TMP/out75dry3.json" \
  || gagal "dry-run ref75 bawaan aneh gagal"
grep -q '"ref_format":"unknown"' "$TMP/out75dry3.json" \
  || gagal "dry-run ref75 rencana bawaan aneh bukan unknown"
# sumber remote tidak bisa dicek lokal: unknown, bukan karangan
"$BIN" "file://$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-ref75-dry" \
  --dry-run --json > "$TMP/out75dry4.json" \
  || gagal "dry-run ref75 sumber file:// gagal"
python3 - "$TMP/out75dry4.json" <<'PYEOF75R' || gagal "json dry-run ref75 remote salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert [s["ref_format"] for s in d["sources"]] == ["unknown", "files"], d
PYEOF75R
# gabung + verify: format terbaca dari repo hasil
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-ref75" --json \
  > "$TMP/out75.json" || gagal "gabung ref75 gagal"
"$BIN" --verify "$TMP/hasil-ref75" "$TMP/repo-a" "$TMP/repo-b" --json \
  > "$TMP/out75v.json" || gagal "verify ref75 gagal"
python3 - "$TMP/out75.json" "$TMP/out75v.json" <<'PYEOF75G' || gagal "json gabung/verify ref75 salah"
import json, sys
g = json.load(open(sys.argv[1]))
v = json.load(open(sys.argv[2]))
assert g["ref_format"] == "files", g
assert [s["ref_format"] for s in g["sources"]] == ["files", "files"], g
assert v["ref_format"] == "files", v
assert [s["ref_format"] for s in v["sources"]] == ["files", "files"], v
PYEOF75G
# extensions.refstorage=files eksplisit tetap files dan jalan
cp -r "$TMP/repo-a" "$TMP/sumber-files75"
git -C "$TMP/sumber-files75" config extensions.refstorage files
"$BIN" "$TMP/sumber-files75" "$TMP/repo-b" "$TMP/hasil-ref75-files" \
  --json > "$TMP/out75files.json" \
  || gagal "gabung sumber refstorage=files gagal"
python3 - "$TMP/out75files.json" <<'PYEOF75F' || gagal "json sumber files75 salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["sources"][0]["ref_format"] == "files", d
PYEOF75F
# nilai aneh/kosong/duplikat: invalid_ref_storage sebelum menulis
for kasus75 in banana kosong kapital dobel-sana dobel-beda; do
  rm -rf "$TMP/sumber-aneh75"
  cp -r "$TMP/repo-a" "$TMP/sumber-aneh75"
  case "$kasus75" in
    banana) git -C "$TMP/sumber-aneh75" config extensions.refstorage banana ;;
    kosong) git -C "$TMP/sumber-aneh75" config extensions.refstorage "" ;;
    kapital) git -C "$TMP/sumber-aneh75" config extensions.refstorage Reftable ;;
    dobel-sana)
      git -C "$TMP/sumber-aneh75" config --add extensions.refstorage files
      git -C "$TMP/sumber-aneh75" config --add extensions.refstorage files ;;
    dobel-beda)
      git -C "$TMP/sumber-aneh75" config --add extensions.refstorage files
      git -C "$TMP/sumber-aneh75" config --add extensions.refstorage reftable ;;
  esac
  HEAD75="$(git -C "$TMP/sumber-aneh75" rev-parse HEAD)"
  "$BIN" "$TMP/sumber-aneh75" "$TMP/repo-b" "$TMP/hasil-ref75-aneh" \
    --json > "$TMP/out75aneh.json" 2>/dev/null \
    && gagal "refstorage $kasus75 harusnya gagal"
  grep -q '"code":"invalid_ref_storage"' "$TMP/out75aneh.json" \
    || gagal "refstorage $kasus75 tidak berkode invalid_ref_storage"
  grep -q '"ref_format":"files"' "$TMP/out75aneh.json" \
    || gagal "refstorage $kasus75 json gagal tanpa ref_format rencana"
  [ ! -e "$TMP/hasil-ref75-aneh" ] \
    || gagal "refstorage $kasus75 menulis output"
  [ "$(git -C "$TMP/sumber-aneh75" rev-parse HEAD)" = "$HEAD75" ] \
    || gagal "refstorage $kasus75 mengubah HEAD sumber"
done
# dry-run dan verify sumber aneh juga ditolak praflight
"$BIN" "$TMP/sumber-aneh75" "$TMP/repo-b" "$TMP/hasil-ref75-aneh" \
  --dry-run --json > "$TMP/out75anehdry.json" 2>/dev/null \
  && gagal "dry-run refstorage aneh harusnya gagal"
grep -q '"code":"invalid_ref_storage"' "$TMP/out75anehdry.json" \
  || gagal "dry-run refstorage aneh tidak berkode invalid_ref_storage"
"$BIN" --verify "$TMP/hasil-ref75" "$TMP/sumber-aneh75" "$TMP/repo-b" \
  --json > "$TMP/out75anehv.json" 2>/dev/null \
  && gagal "verify sumber refstorage aneh harusnya gagal"
grep -q '"code":"invalid_ref_storage"' "$TMP/out75anehv.json" \
  || gagal "verify sumber refstorage aneh tidak berkode invalid_ref_storage"
# output verify aneh ditolak sebelum verify menulis ref apa pun
cp -r "$TMP/hasil-ref75" "$TMP/hasil-aneh75"
git -C "$TMP/hasil-aneh75" config extensions.refstorage banana
"$BIN" --verify "$TMP/hasil-aneh75" "$TMP/repo-a" "$TMP/repo-b" \
  --json > "$TMP/out75aneho.json" 2>/dev/null \
  && gagal "verify output refstorage aneh harusnya gagal"
grep -q '"code":"invalid_ref_storage"' "$TMP/out75aneho.json" \
  || gagal "verify output refstorage aneh tidak berkode invalid_ref_storage"
[ -z "$(git -C "$TMP/hasil-aneh75" for-each-ref 'refs/hiji/verify-*')" ] \
  || gagal "verify output aneh sempat menulis ref verify"
if git init -q --ref-format=reftable "$TMP/probe75" 2>/dev/null; then
  rm -rf "$TMP/probe75"
  # fixture reftable asli: dua sumber reftable digabung lewat
  # perintah git, output format bawaan git mesin ini, verify
  # melaporkan format output yang terbaca
  for r75 in a b; do
    git init -q -b main --ref-format=reftable "$TMP/reftable75-$r75"
    echo "isi reftable $r75" > "$TMP/reftable75-$r75/isi.txt"
    git -C "$TMP/reftable75-$r75" add .
    git -C "$TMP/reftable75-$r75" commit -qm "commit reftable $r75"
  done
  "$BIN" "$TMP/reftable75-a" "$TMP/reftable75-b" "$TMP/hasil-reftable75" \
    --json > "$TMP/out75rt.json" \
    || gagal "gabung sumber reftable asli gagal"
  "$BIN" --verify "$TMP/hasil-reftable75" \
    "$TMP/reftable75-a" "$TMP/reftable75-b" --json \
    > "$TMP/out75rtv.json" || gagal "verify hasil sumber reftable gagal"
  python3 - "$TMP/out75rt.json" "$TMP/out75rtv.json" <<'PYEOF75T' || gagal "json reftable75 salah"
import json, sys
g = json.load(open(sys.argv[1]))
v = json.load(open(sys.argv[2]))
assert [s["ref_format"] for s in g["sources"]] == ["reftable", "reftable"], g
assert g["ref_format"] in ("files", "reftable"), g
assert v["ref_format"] == g["ref_format"], (g, v)
assert [s["ref_format"] for s in v["sources"]] == ["reftable", "reftable"], v
PYEOF75T
else
  rm -rf "$TMP/probe75"
  echo "catatan: git setempat tidak mendukung --ref-format=reftable, fixture reftable asli tidak dibuktikan di mesin ini; penolakan berkode saja"
  # sejak 0.58.0 sumber bertanda reftable di git
  # lebih tua dari 2.45 ditolak berkode
  # ref_format_unsupported sebelum menulis
  # (sejajar bagian 90), bukan lagi dilaporkan
  # lolos di dry-run
  cp -r "$TMP/repo-a" "$TMP/sumber-reftable75"
  git -C "$TMP/sumber-reftable75" config extensions.refstorage reftable
  "$BIN" "$TMP/sumber-reftable75" "$TMP/repo-b" "$TMP/hasil-ref75-dry" \
    --dry-run --json > "$TMP/out75rt.json" 2>/dev/null \
    && gagal "dry-run sumber reftable di git lama harusnya gagal"
  [ ! -e "$TMP/hasil-ref75-dry" ] \
    || gagal "dry-run reftable git lama menulis output"
  python3 - "$TMP/out75rt.json" <<'PYEOF75T' || gagal "json penolakan reftable75 salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is False, d
assert [f["code"] for f in d["failures"]] == \
    ["ref_format_unsupported"], d
assert "2.45" in d["failures"][0]["message"], d
PYEOF75T
fi
[ "$(cd "$TMP/repo-a" && git status --porcelain | wc -l)" -eq 0 ] \
  || gagal "repo A berubah sesudah tes ref_format"
[ "$(cd "$TMP/repo-b" && git status --porcelain | wc -l)" -eq 0 ] \
  || gagal "repo B berubah sesudah tes ref_format"
cd "$TMP"


# 76. preflight git (run 29 Des 08.01, tim Zeus+Aegir+Ra,
# masukan Kratos/Ran/Nezha/Fuxi/Apollo/Jord/Tefnut/Nuwa/
# Poseidon/Gefjun): git tidak bisa dijalankan = semua mode
# gagal total git_unavailable sebelum menulis apa pun.
# Shim git gagal di depan PATH khusus proses tes (Jord),
# bukan PATH kosong rapuh dan bukan menghapus git asli.
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil76" \
  --bundle "$TMP/hasil76.bundle" > /dev/null \
  || gagal "gabung fixture preflight76 gagal"
mkdir -p "$TMP/shim76"
printf '#!/bin/sh\nexit 1\n' > "$TMP/shim76/git"
chmod +x "$TMP/shim76/git"
BUNDLE76_SHA="$(sha256sum "$TMP/hasil76.bundle" | cut -d' ' -f1)"
cek_json76() { # berkas label
  python3 - "$1" <<'PYEOF76' || gagal "json git_unavailable $2 salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is False, d
assert [f["code"] for f in d["failures"]] == ["git_unavailable"], d
assert "PATH" in d["failures"][0]["message"], d
PYEOF76
}
# shim gagal: empat mode JSON, output tidak tercipta,
# bundle tidak berubah, stderr kosong
PATH="$TMP/shim76:$PATH" "$BIN" "$TMP/repo-a" "$TMP/repo-b" \
  "$TMP/out76" --json > "$TMP/out76-gabung.json" 2> "$TMP/out76.err" \
  && gagal "gabung shim gagal harusnya gagal"
cek_json76 "$TMP/out76-gabung.json" gabung
[ ! -s "$TMP/out76.err" ] || gagal "gabung json shim stderr tidak kosong"
[ ! -e "$TMP/out76" ] || gagal "gabung shim gagal membuat output"
PATH="$TMP/shim76:$PATH" "$BIN" "$TMP/repo-a" "$TMP/repo-b" \
  "$TMP/out76" --dry-run --json > "$TMP/out76-dry.json" 2>/dev/null \
  && gagal "dry-run shim gagal harusnya gagal total"
cek_json76 "$TMP/out76-dry.json" dry-run
[ ! -e "$TMP/out76" ] || gagal "dry-run shim gagal membuat output"
PATH="$TMP/shim76:$PATH" "$BIN" --verify "$TMP/hasil76" \
  "$TMP/repo-a" "$TMP/repo-b" --json > "$TMP/out76-verify.json" 2>/dev/null \
  && gagal "verify shim gagal harusnya gagal"
cek_json76 "$TMP/out76-verify.json" verify
PATH="$TMP/shim76:$PATH" "$BIN" --verify \
  --bundle "$TMP/hasil76.bundle" --json \
  > "$TMP/out76-bundle.json" 2>/dev/null \
  && gagal "bundle-verify shim gagal harusnya gagal"
cek_json76 "$TMP/out76-bundle.json" bundle-verify
[ "$(sha256sum "$TMP/hasil76.bundle" | cut -d' ' -f1)" = "$BUNDLE76_SHA" ] \
  || gagal "bundle berubah sesudah bundle-verify shim gagal"
# bundle tidak ada pun git_unavailable menang (Ran)
PATH="$TMP/shim76:$PATH" "$BIN" --verify \
  --bundle "$TMP/tidak-ada76.bundle" --json \
  > "$TMP/out76-bundletidakada.json" 2>/dev/null \
  && gagal "bundle-verify bundle tidak ada + shim harusnya gagal"
cek_json76 "$TMP/out76-bundletidakada.json" bundle-tidak-ada
# shim gagal: empat mode teks menyebut kode + PATH di
# stderr, stdout kosong, dry-run tanpa rencana sebagian
for mode76 in gabung dry verify bundle; do
  case "$mode76" in
    gabung) PATH="$TMP/shim76:$PATH" "$BIN" "$TMP/repo-a" "$TMP/repo-b" \
      "$TMP/out76" > "$TMP/out76.txt" 2> "$TMP/out76.err" ;;
    dry) PATH="$TMP/shim76:$PATH" "$BIN" "$TMP/repo-a" "$TMP/repo-b" \
      "$TMP/out76" --dry-run > "$TMP/out76.txt" 2> "$TMP/out76.err" ;;
    verify) PATH="$TMP/shim76:$PATH" "$BIN" --verify "$TMP/hasil76" \
      "$TMP/repo-a" "$TMP/repo-b" > "$TMP/out76.txt" 2> "$TMP/out76.err" ;;
    bundle) PATH="$TMP/shim76:$PATH" "$BIN" --verify \
      --bundle "$TMP/hasil76.bundle" > "$TMP/out76.txt" 2> "$TMP/out76.err" ;;
  esac && gagal "teks $mode76 shim gagal harusnya gagal"
  grep -q "git_unavailable" "$TMP/out76.err" \
    || gagal "teks $mode76 shim tidak menyebut git_unavailable"
  grep -q "PATH" "$TMP/out76.err" \
    || gagal "teks $mode76 shim tidak menyebut PATH"
  [ ! -s "$TMP/out76.txt" ] \
    || gagal "teks $mode76 shim stdout tidak kosong/rencana sebagian"
done
[ ! -e "$TMP/out76" ] || gagal "teks shim gagal membuat output"
# output lama utuh: direktori berisi sentinel dan berkas
# output tidak dihapus/ditimpa/diubah (Nezha)
mkdir -p "$TMP/out76-lama"
echo "sentinel76" > "$TMP/out76-lama/sentinel.txt"
MTIME76="$(stat -c %Y "$TMP/out76-lama/sentinel.txt")"
echo "berkas lama76" > "$TMP/out76-berkas"
PATH="$TMP/shim76:$PATH" "$BIN" "$TMP/repo-a" "$TMP/repo-b" \
  "$TMP/out76-lama" --json > "$TMP/out76-lama.json" 2>/dev/null \
  && gagal "gabung output lama + shim harusnya gagal"
cek_json76 "$TMP/out76-lama.json" output-lama
[ "$(cat "$TMP/out76-lama/sentinel.txt")" = "sentinel76" ] \
  || gagal "sentinel output lama berubah"
[ "$(stat -c %Y "$TMP/out76-lama/sentinel.txt")" = "$MTIME76" ] \
  || gagal "mtime sentinel output lama berubah"
PATH="$TMP/shim76:$PATH" "$BIN" "$TMP/repo-a" "$TMP/repo-b" \
  "$TMP/out76-berkas" --json > "$TMP/out76-berkas.json" 2>/dev/null \
  && gagal "gabung berkas output lama + shim harusnya gagal"
cek_json76 "$TMP/out76-berkas.json" berkas-lama
[ "$(cat "$TMP/out76-berkas")" = "berkas lama76" ] \
  || gagal "berkas output lama berubah"
# argumen rusak menang atas git tidak ada (Kratos)
PATH="$TMP/shim76:$PATH" "$BIN" "$TMP/repo-a" "$TMP/repo-b" \
  "$TMP/out76" --jobs 99 --json > "$TMP/out76-argumen.json" 2>/dev/null \
  && gagal "argumen rusak + shim harusnya gagal"
grep -q '"code":"invalid_jobs"' "$TMP/out76-argumen.json" \
  || gagal "argumen rusak + shim tidak berkode invalid_jobs"
[ ! -e "$TMP/out76" ] || gagal "argumen rusak + shim membuat output"
# shim sampah: exit 0 tapi keluaran bukan versi git,
# empat mode JSON tetap git_unavailable (Apollo)
printf '#!/bin/sh\necho sampah76\nexit 0\n' > "$TMP/shim76/git"
chmod +x "$TMP/shim76/git"
PATH="$TMP/shim76:$PATH" "$BIN" "$TMP/repo-a" "$TMP/repo-b" \
  "$TMP/out76" --json > "$TMP/out76-sampah.json" 2>/dev/null \
  && gagal "gabung shim sampah harusnya gagal"
cek_json76 "$TMP/out76-sampah.json" sampah-gabung
PATH="$TMP/shim76:$PATH" "$BIN" "$TMP/repo-a" "$TMP/repo-b" \
  "$TMP/out76" --dry-run --json > "$TMP/out76-sampah.json" 2>/dev/null \
  && gagal "dry-run shim sampah harusnya gagal"
cek_json76 "$TMP/out76-sampah.json" sampah-dry
PATH="$TMP/shim76:$PATH" "$BIN" --verify "$TMP/hasil76" \
  "$TMP/repo-a" "$TMP/repo-b" --json > "$TMP/out76-sampah.json" 2>/dev/null \
  && gagal "verify shim sampah harusnya gagal"
cek_json76 "$TMP/out76-sampah.json" sampah-verify
PATH="$TMP/shim76:$PATH" "$BIN" --verify \
  --bundle "$TMP/hasil76.bundle" --json \
  > "$TMP/out76-sampah.json" 2>/dev/null \
  && gagal "bundle-verify shim sampah harusnya gagal"
cek_json76 "$TMP/out76-sampah.json" sampah-bundle
[ ! -e "$TMP/out76" ] || gagal "shim sampah membuat output"
# git tidak executable dan git berupa direktori: PATH
# hanya direktori fixture, binary dipanggil absolut
printf 'bukan program\n' > "$TMP/shim76/git"
chmod -x "$TMP/shim76/git"
PATH="$TMP/shim76" "$BIN" "$TMP/repo-a" "$TMP/repo-b" \
  "$TMP/out76" --json > "$TMP/out76-nonexec.json" 2>/dev/null \
  && gagal "gabung git tidak executable harusnya gagal"
cek_json76 "$TMP/out76-nonexec.json" tidak-executable
rm "$TMP/shim76/git" && mkdir "$TMP/shim76/git"
PATH="$TMP/shim76" "$BIN" "$TMP/repo-a" "$TMP/repo-b" \
  "$TMP/out76" --json > "$TMP/out76-dir.json" 2>/dev/null \
  && gagal "gabung git direktori harusnya gagal"
cek_json76 "$TMP/out76-dir.json" git-direktori
rmdir "$TMP/shim76/git"
[ ! -e "$TMP/out76" ] || gagal "git tidak executable/direktori membuat output"
# shim menggantung: preflight berbatas waktu, gagal
# git_unavailable jauh sebelum shim selesai (Apollo)
printf '#!/bin/sh\nsleep 30\n' > "$TMP/shim76/git"
chmod +x "$TMP/shim76/git"
MULAI76="$(date +%s)"
PATH="$TMP/shim76:$PATH" "$BIN" "$TMP/repo-a" "$TMP/repo-b" \
  "$TMP/out76" --json > "$TMP/out76-gantung.json" 2>/dev/null \
  && gagal "gabung shim menggantung harusnya gagal"
DURASI76=$(( $(date +%s) - MULAI76 ))
cek_json76 "$TMP/out76-gantung.json" menggantung
[ "$DURASI76" -lt 25 ] \
  || gagal "preflight shim menggantung kelamaan: ${DURASI76} detik"
[ ! -e "$TMP/out76" ] || gagal "shim menggantung membuat output"
# shim dicabut: mode yang sama jalan normal lagi (Jord)
rm -rf "$TMP/shim76"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/out76" > /dev/null \
  || gagal "gabung sesudah shim dicabut gagal"
"$BIN" --verify "$TMP/out76" "$TMP/repo-a" "$TMP/repo-b" > /dev/null \
  || gagal "verify sesudah shim dicabut gagal"
"$BIN" --help > "$TMP/help76.txt" 2>/dev/null
grep -q "git_unavailable" "$TMP/help76.txt" \
  || gagal "help tidak menyebut git_unavailable"
[ "$(cd "$TMP/repo-a" && git status --porcelain | wc -l)" -eq 0 ] \
  || gagal "repo A berubah sesudah tes preflight76"
[ "$(cd "$TMP/repo-b" && git status --porcelain | wc -l)" -eq 0 ] \
  || gagal "repo B berubah sesudah tes preflight76"
cd "$TMP"

# 77. contoh CI resmi (run 29 Des 09.01, tim Zeus+Aegir+Ra):
# examples/ci.sh yang sama persis dengan tautan README dijalankan
# seperti user atas tiga repo lokal tanpa jaringan dari folder
# sementara unik; dry-run --json -> gabung --json -> verify --json,
# JSON tiap tahap diperiksa, gagal di tahap mana pun exit nonzero
# menyebut tahapnya, HIJI_BIN/HIJI_OUTPUT_DIR bisa diganti, tidak
# menulis di luar folder kerja, git tidak ada gagal jujur sebelum
# menulis (Persephone/Loki/Heimdall/Mani/Nanna/Gna/Osiris/Horus/
# Shu/Buri/Fujin/Izanagi)
CONTOH77="$AKAR/examples/ci.sh"
[ -x "$CONTOH77" ] || gagal "examples/ci.sh tidak ada/tidak executable"
grep -qF '[examples/ci.sh](examples/ci.sh)' "$AKAR/README.md" \
  || gagal "README tidak menautkan examples/ci.sh"
[ "$("$BIN" --version)" = "hiji 0.87.0" ] || gagal "version bukan hiji 0.87.0"
buat_repo ci77-a "isi CI A"
buat_repo ci77-b "isi CI B"
buat_repo ci77-c "isi CI C"
mkdir -p "$TMP/ci77-run" && cd "$TMP/ci77-run"
HIJI_BIN="$BIN" "$CONTOH77" "$TMP/ci77-a" "$TMP/ci77-b" "$TMP/ci77-c" \
  > "$TMP/ci77-out.txt" 2> "$TMP/ci77-err.txt" \
  || gagal "contoh CI tiga repo exit bukan nol: $(cat "$TMP/ci77-err.txt")"
for tahap in dry-run gabung verify; do
  grep -q "stage ok: $tahap" "$TMP/ci77-out.txt" \
    || gagal "contoh CI tidak melaporkan tahap $tahap ok"
done
KERJA77="$TMP/ci77-run/.hiji-ci-example"
jq -e '.ok == true and .dry_run == true and (.sources | length) == 3' \
  "$KERJA77/dry-run.json" > /dev/null || gagal "dry-run.json contoh CI salah"
jq -e '.ok == true and (.sources | length) == 3' \
  "$KERJA77/gabung.json" > /dev/null || gagal "gabung.json contoh CI salah"
jq -e '.ok == true and (.sources | length) == 3 and (.failures | length) == 0' \
  "$KERJA77/verify.json" > /dev/null || gagal "verify.json contoh CI salah"
[ "$(cat "$KERJA77/merged/ci77-a/isi.txt")" = "isi CI A" ] \
  || gagal "isi folder A contoh CI salah"
[ "$(cat "$KERJA77/merged/ci77-c/isi.txt")" = "isi CI C" ] \
  || gagal "isi folder C contoh CI salah"
PARENT77="$(git -C "$KERJA77/merged" cat-file -p HEAD | grep -c '^parent ')"
[ "$PARENT77" -eq 3 ] || gagal "parent contoh CI $PARENT77, harusnya 3"
# jalan ulang di folder kerja sama: gagal jujur di tahap dry-run,
# failures JSON tampil apa adanya, exit nonzero (Loki/Fujin)
HIJI_BIN="$BIN" "$CONTOH77" "$TMP/ci77-a" "$TMP/ci77-b" "$TMP/ci77-c" \
  > /dev/null 2> "$TMP/ci77-rerun-err.txt" \
  && gagal "contoh CI jalan ulang harusnya gagal"
grep -q "failed at stage: dry-run" "$TMP/ci77-rerun-err.txt" \
  || gagal "gagal jalan ulang tidak menyebut tahap dry-run"
grep -q '"code":"output_not_empty"' "$TMP/ci77-rerun-err.txt" \
  || gagal "failures dry-run tidak ditampilkan apa adanya"
# tanpa argumen: tiga repo contoh dibuat sendiri di folder kerja
mkdir -p "$TMP/ci77-otomatis" && cd "$TMP/ci77-otomatis"
HIJI_BIN="$BIN" "$CONTOH77" > /dev/null 2> "$TMP/ci77-otomatis-err.txt" \
  || gagal "contoh CI tanpa argumen gagal: $(cat "$TMP/ci77-otomatis-err.txt")"
for r in repo-a repo-b repo-c; do
  [ -f "$TMP/ci77-otomatis/.hiji-ci-example/merged/$r/README.txt" ] \
    || gagal "folder $r contoh CI tanpa argumen tidak ada"
done
# HIJI_WORK_DIR + HIJI_OUTPUT_DIR relatif di dalam folder kerja (Mani)
mkdir -p "$TMP/ci77-env-run" && cd "$TMP/ci77-env-run"
HIJI_BIN="$BIN" HIJI_WORK_DIR="$TMP/ci77-env" HIJI_OUTPUT_DIR="hasil-custom" \
  "$CONTOH77" "$TMP/ci77-a" "$TMP/ci77-b" "$TMP/ci77-c" > /dev/null 2>&1 \
  || gagal "contoh CI dengan env folder gagal"
[ -f "$TMP/ci77-env/hasil-custom/ci77-b/isi.txt" ] \
  || gagal "output custom contoh CI tidak ada"
# output di luar folder kerja ditolak sebelum menulis (Osiris)
HIJI_BIN="$BIN" HIJI_WORK_DIR="$TMP/ci77-env2" \
  HIJI_OUTPUT_DIR="$TMP/ci77-luar" \
  "$CONTOH77" "$TMP/ci77-a" "$TMP/ci77-b" "$TMP/ci77-c" \
  > /dev/null 2> "$TMP/ci77-luar-err.txt" \
  && gagal "output di luar folder kerja harusnya ditolak"
grep -q "must stay inside" "$TMP/ci77-luar-err.txt" \
  || gagal "penolakan output luar tidak dijelaskan"
[ ! -e "$TMP/ci77-luar" ] || gagal "output luar tetap dibuat"
# shim binary: gagal di tahap gabung dan verify disebut tahapnya,
# failures tampil, tahap sesudahnya tidak jalan (Loki/Fujin)
mkdir -p "$TMP/ci77-shim"
cat > "$TMP/ci77-shim/hiji-gagal-gabung" <<'SHIM77'
#!/bin/sh
case " $* " in
  *" --dry-run "*) echo '{"ok":true,"dry_run":true,"sources":[1,2,3],"merge_parent_count":3,"signoff":null,"failures":[]}' ;;
  *" --verify "*) echo '{"ok":true,"sources":[1,2,3],"failures":[]}' ;;
  *) echo '{"ok":false,"sources":[],"failures":[{"code":"contoh_gagal_gabung","message":"gagal contoh"}]}'; exit 1 ;;
esac
SHIM77
cat > "$TMP/ci77-shim/hiji-gagal-verify" <<'SHIM77'
#!/bin/sh
case " $* " in
  *" --dry-run "*) echo '{"ok":true,"dry_run":true,"sources":[1,2,3],"merge_parent_count":3,"signoff":null,"failures":[]}' ;;
  *" --verify "*) echo '{"ok":false,"sources":[],"failures":[{"code":"contoh_gagal_verify","message":"gagal contoh"}]}'; exit 1 ;;
  *) prev=""; for a in "$@"; do [ "$prev" = "--archive" ] && : > "$a"; prev="$a"; done
     echo '{"ok":true,"sources":[1,2,3],"merge_commit":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","signoff":"Signed-off-by: Hiji CI Example <ci-example@hiji.invalid>","archive":"merged.Tar.Gz","stat":{"basis":"empty_tree","total":{"files":3,"deletions":0},"per_source":[{"files":1},{"files":1},{"files":1}]},"failures":[]}' ;;
esac
SHIM77
chmod +x "$TMP/ci77-shim/hiji-gagal-gabung" "$TMP/ci77-shim/hiji-gagal-verify"
mkdir -p "$TMP/ci77-gagal-run" && cd "$TMP/ci77-gagal-run"
HIJI_BIN="$TMP/ci77-shim/hiji-gagal-gabung" HIJI_WORK_DIR="$TMP/ci77-gagal-gabung" \
  "$CONTOH77" "$TMP/ci77-a" "$TMP/ci77-b" "$TMP/ci77-c" \
  > /dev/null 2> "$TMP/ci77-gagal-gabung-err.txt" \
  && gagal "contoh CI shim gagal gabung harusnya exit nonzero"
grep -q "failed at stage: gabung" "$TMP/ci77-gagal-gabung-err.txt" \
  || gagal "gagal shim tidak menyebut tahap gabung"
grep -q "contoh_gagal_gabung" "$TMP/ci77-gagal-gabung-err.txt" \
  || gagal "failures gabung tidak ditampilkan"
[ ! -e "$TMP/ci77-gagal-gabung/verify.json" ] \
  || gagal "verify tetap jalan sesudah gabung gagal"
HIJI_BIN="$TMP/ci77-shim/hiji-gagal-verify" HIJI_WORK_DIR="$TMP/ci77-gagal-verify" \
  "$CONTOH77" "$TMP/ci77-a" "$TMP/ci77-b" "$TMP/ci77-c" \
  > /dev/null 2> "$TMP/ci77-gagal-verify-err.txt" \
  && gagal "contoh CI shim gagal verify harusnya exit nonzero"
grep -q "failed at stage: verify" "$TMP/ci77-gagal-verify-err.txt" \
  || gagal "gagal shim tidak menyebut tahap verify"
grep -q "contoh_gagal_verify" "$TMP/ci77-gagal-verify-err.txt" \
  || gagal "failures verify tidak ditampilkan"
# git tidak tersedia: gagal jujur sebelum menulis apa pun (Horus)
mkdir -p "$TMP/ci77-nogit"
for alat in jq mkdir cat; do
  ln -s "$(command -v "$alat")" "$TMP/ci77-nogit/$alat"
done
PATH="$TMP/ci77-nogit" HIJI_BIN="$BIN" HIJI_WORK_DIR="$TMP/ci77-nogit-kerja" \
  "$CONTOH77" "$TMP/ci77-a" "$TMP/ci77-b" "$TMP/ci77-c" \
  > /dev/null 2> "$TMP/ci77-nogit-err.txt" \
  && gagal "contoh CI tanpa git harusnya gagal"
grep -qi "git" "$TMP/ci77-nogit-err.txt" \
  || gagal "gagal tanpa git tidak menyebut git"
[ ! -e "$TMP/ci77-nogit-kerja" ] \
  || gagal "contoh CI tanpa git tetap menulis folder kerja"
for r in ci77-a ci77-b ci77-c; do
  [ "$(cd "$TMP/$r" && git status --porcelain | wc -l)" -eq 0 ] \
    || gagal "repo $r berubah sesudah tes contoh CI"
done
cd "$TMP"

# completion shell --completion <bash|zsh|fish> (0.55.8,
# tim Zeus+Aegir+Ra, kontrak Wukong/Kratos/Poseidon/
# Artemis/Apollo/Omoikane/Nezha/Horus/Sekhmet/Jord/Ran/
# Nuwa/Sol): mode tunggal, stdout saja, tanpa repo/git,
# tidak menulis berkas, deterministik.
mkdir -p "$TMP/comp78-kerja" "$TMP/comp78-nopath"
cd "$TMP/comp78-kerja"
for shell78 in bash zsh fish; do
  "$BIN" --completion "$shell78" > "$TMP/comp78-$shell78.txt" 2> "$TMP/comp78-$shell78-err.txt" \
    || gagal "completion $shell78 exit bukan nol di folder bukan repo"
  [ -s "$TMP/comp78-$shell78.txt" ] || gagal "completion $shell78 stdout kosong"
  [ ! -s "$TMP/comp78-$shell78-err.txt" ] || gagal "completion $shell78 stderr tidak kosong"
  "$BIN" --completion "$shell78" > "$TMP/comp78-$shell78-2.txt" 2> /dev/null \
    || gagal "completion $shell78 kedua exit bukan nol"
  cmp -s "$TMP/comp78-$shell78.txt" "$TMP/comp78-$shell78-2.txt" \
    || gagal "completion $shell78 tidak deterministik"
done
[ -z "$(ls -A "$TMP/comp78-kerja")" ] \
  || gagal "completion menulis berkas di folder kerja"
# bentuk equals sama persis dengan bentuk spasi
"$BIN" --completion=bash > "$TMP/comp78-bash-eq.txt" 2> /dev/null \
  || gagal "completion bentuk equals exit bukan nol"
cmp -s "$TMP/comp78-bash.txt" "$TMP/comp78-bash-eq.txt" \
  || gagal "completion bentuk equals beda dari bentuk spasi"
# tanpa git di PATH pun sukses (early-return)
PATH="$TMP/comp78-nopath" "$BIN" --completion fish > "$TMP/comp78-nogit.txt" 2> "$TMP/comp78-nogit-err.txt" \
  || gagal "completion tanpa git harusnya sukses"
cmp -s "$TMP/comp78-fish.txt" "$TMP/comp78-nogit.txt" \
  || gagal "completion tanpa git hasilnya beda"
# sintaks skrip: bash wajib, zsh/fish bila tersedia
bash -n "$TMP/comp78-bash.txt" || gagal "skrip completion bash tidak lolos bash -n"
if command -v zsh > /dev/null 2>&1; then
  zsh -n "$TMP/comp78-zsh.txt" || gagal "skrip completion zsh tidak lolos zsh -n"
else
  echo "catatan: zsh tidak tersedia, zsh -n dilewati"
fi
if command -v fish > /dev/null 2>&1; then
  fish -n "$TMP/comp78-fish.txt" || gagal "skrip completion fish tidak lolos fish -n"
else
  echo "catatan: fish tidak tersedia, fish -n dilewati"
fi
# flag kunci hadir di ketiga skrip, termasuk berargumen,
# berulang, dan bentuk pendek
for shell78 in bash zsh fish; do
  for flag78 in --output --nama-a --nama --branch --message --message-file \
      --trailer --signoff --co-author --gpg-sign --config --remote --note \
      --bundle --quiet --verbose --color --dry-run --verify --strict \
      --json --completion --man --version --help; do
    grep -qF -- "$flag78" "$TMP/comp78-$shell78.txt" \
      || gagal "completion $shell78 tidak memuat flag $flag78"
  done
  for flag78 in -o -m -F -e -s -S -4 -6 -q -v -h; do
    grep -qw -- "$flag78" "$TMP/comp78-$shell78.txt" \
      || gagal "completion $shell78 tidak memuat flag pendek $flag78"
  done
done
# completion bash benar-benar menyarankan shell dan flag
( source "$TMP/comp78-bash.txt"
  COMP_WORDS=(hiji --completion ""); COMP_CWORD=2; _hiji
  printf '%s\n' "${COMPREPLY[@]}" | grep -qx fish ) \
  || gagal "completion bash tidak menyarankan fish sesudah --completion"
( source "$TMP/comp78-bash.txt"
  COMP_WORDS=(hiji --comp); COMP_CWORD=1; _hiji
  printf '%s\n' "${COMPREPLY[@]}" | grep -qx -- --completion ) \
  || gagal "completion bash tidak menyarankan --completion"
# shell asing, huruf besar, dan nilai hilang ditolak berkode
for shell78 in powershell BASH Bash ""; do
  "$BIN" --completion "$shell78" > "$TMP/comp78-tolak-out.txt" 2> "$TMP/comp78-tolak-err.txt" \
    && gagal "completion shell '$shell78' harusnya ditolak"
  [ ! -s "$TMP/comp78-tolak-out.txt" ] \
    || gagal "completion shell '$shell78' stdout tidak kosong"
  grep -q "invalid_completion" "$TMP/comp78-tolak-err.txt" \
    || gagal "completion shell '$shell78' tidak berkode invalid_completion"
done
"$BIN" --completion > "$TMP/comp78-tolak-out.txt" 2> "$TMP/comp78-tolak-err.txt" \
  && gagal "completion tanpa nilai harusnya ditolak"
grep -q "invalid_completion" "$TMP/comp78-tolak-err.txt" \
  || gagal "completion tanpa nilai tidak berkode invalid_completion"
# gabungan mode apa pun ditolak berkode, stdout kosong
for gabung78 in "--completion bash --json" "--json --completion bash" \
    "--completion bash --verify" "--completion bash --dry-run" \
    "--completion bash repo-a" "--completion bash --completion zsh" \
    "--completion=bash --json" "--completion bash --help"; do
  # shellcheck disable=SC2086
  "$BIN" $gabung78 > "$TMP/comp78-tolak-out.txt" 2> "$TMP/comp78-tolak-err.txt" \
    && gagal "completion gabungan '$gabung78' harusnya ditolak"
  [ ! -s "$TMP/comp78-tolak-out.txt" ] \
    || gagal "completion gabungan '$gabung78' stdout tidak kosong"
  grep -q "invalid_completion" "$TMP/comp78-tolak-err.txt" \
    || gagal "completion gabungan '$gabung78' tidak berkode invalid_completion"
done
[ -z "$(ls -A "$TMP/comp78-kerja")" ] \
  || gagal "completion yang ditolak tetap menulis berkas"
# token --completion sebagai nilai --message bukan mode ini
cd "$TMP"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/comp78-out" --dry-run \
  --message --completion > "$TMP/comp78-pesan.txt" 2> "$TMP/comp78-pesan-err.txt" \
  || gagal "--message --completion harusnya pesan biasa, bukan mode completion"
grep -q "_hiji" "$TMP/comp78-pesan.txt" \
  && gagal "--message --completion malah mencetak skrip completion"
[ ! -e "$TMP/comp78-out" ] || gagal "dry-run pesan completion tetap membuat output"
# help dan README menyebut mode ini, versi naik
"$BIN" --help > "$TMP/comp78-help.txt" 2> /dev/null \
  || gagal "--help exit bukan nol"
grep -qF -- "--completion <bash|zsh|fish>" "$TMP/comp78-help.txt" \
  || gagal "--help tidak menyebut --completion <bash|zsh|fish>"
grep -qF "hiji --completion bash > hiji.bash" "$AKAR/README.md" \
  || gagal "README tidak memuat contoh pasang completion bash"
grep -qF "hiji --completion zsh > _hiji" "$AKAR/README.md" \
  || gagal "README tidak memuat contoh pasang completion zsh"
grep -qF "hiji --completion fish >" "$AKAR/README.md" \
  || gagal "README tidak memuat contoh pasang completion fish"
[ "$("$BIN" --version)" = "hiji 0.87.0" ] || gagal "version bukan hiji 0.87.0"
cd "$TMP"

# halaman manual --man (0.56.0, tim Zeus+Aegir+Ra,
# kontrak Hephaestus/Loki/Heimdall/Thoth/Bestla/Set/
# Nanna/Gna/Fuxi/Shu/Vor/Izanagi): mode tunggal,
# roff hiji.1 ke stdout saja, tanpa repo/git, tidak
# menulis berkas, deterministik, OPTIONS dari tabel
# flag resmi yang sama dengan --help/--completion.
mkdir -p "$TMP/man79-kerja" "$TMP/man79-nopath"
cd "$TMP/man79-kerja"
"$BIN" --man > "$TMP/man79.txt" 2> "$TMP/man79-err.txt" \
  || gagal "--man exit bukan nol di folder bukan repo"
[ -s "$TMP/man79.txt" ] || gagal "--man stdout kosong"
[ ! -s "$TMP/man79-err.txt" ] || gagal "--man stderr tidak kosong"
"$BIN" --man > "$TMP/man79-2.txt" 2> /dev/null \
  || gagal "--man kedua exit bukan nol"
cmp -s "$TMP/man79.txt" "$TMP/man79-2.txt" \
  || gagal "--man tidak deterministik"
TERM=dumb "$BIN" --man > "$TMP/man79-dumb.txt" 2> /dev/null \
  || gagal "--man TERM=dumb exit bukan nol"
cmp -s "$TMP/man79.txt" "$TMP/man79-dumb.txt" \
  || gagal "--man TERM=dumb hasilnya beda"
PATH="$TMP/man79-nopath" "$BIN" --man > "$TMP/man79-nogit.txt" 2> "$TMP/man79-nogit-err.txt" \
  || gagal "--man tanpa git harusnya sukses"
cmp -s "$TMP/man79.txt" "$TMP/man79-nogit.txt" \
  || gagal "--man tanpa git hasilnya beda"
[ -z "$(ls -A "$TMP/man79-kerja")" ] \
  || gagal "--man menulis berkas di folder kerja"
# struktur roff: .TH versi crate + tanggal tetap,
# section wajib, murni ASCII tanpa ANSI/NUL,
# newline akhir, tidak ada baris makro asing
head -1 "$TMP/man79.txt" | grep -qxF '.TH HIJI 1 "2026-12-30" "hiji 0.86.0" "User Commands"' \
  || gagal "--man baris .TH salah: $(head -1 "$TMP/man79.txt")"
for bagian79 in ".SH NAME" ".SH SYNOPSIS" ".SH DESCRIPTION" ".SH OPTIONS" \
    ".SH EXAMPLES" ".EX" ".EE" '.SH "EXIT STATUS"' '.SH "SEE ALSO"'; do
  grep -qxF "$bagian79" "$TMP/man79.txt" \
    || gagal "--man tidak memuat section $bagian79"
done
python3 - "$TMP/man79.txt" <<'PY79' || gagal "--man struktur/escape roff tidak bersih"
import sys
data = open(sys.argv[1], "rb").read()
assert data.endswith(b"\n"), "tanpa newline akhir"
assert b"\x00" not in data and b"\x1b" not in data, "NUL/ANSI di stdout"
data.decode("ascii")
makro = {".TH", ".SH", ".TP", ".PP", ".br", ".EX", ".EE", ".BR"}
for baris in data.decode("ascii").splitlines():
    assert not baris.startswith("'"), f"baris apostrof: {baris}"
    if baris.startswith("."):
        assert baris.split()[0] in makro, f"makro asing: {baris}"
PY79
# render roff bila alatnya tersedia, kalau tidak
# dinyatakan dilewati terang-terangan
if command -v groff > /dev/null 2>&1; then
  groff -man -Tascii "$TMP/man79.txt" > "$TMP/man79-render.txt" 2> "$TMP/man79-groff-err.txt" \
    || gagal "groff -man gagal merender --man"
  [ ! -s "$TMP/man79-groff-err.txt" ] \
    || gagal "groff -man memberi warning: $(cat "$TMP/man79-groff-err.txt")"
  grep -q -- "--man" "$TMP/man79-render.txt" \
    || gagal "hasil render groff tidak memuat --man"
elif command -v man > /dev/null 2>&1; then
  MANPAGER=cat man -l "$TMP/man79.txt" > "$TMP/man79-render.txt" 2> "$TMP/man79-man-err.txt" \
    || gagal "man -l gagal merender --man"
  grep -q -- "--man" "$TMP/man79-render.txt" \
    || gagal "hasil render man -l tidak memuat --man"
else
  echo "catatan: groff/man tidak tersedia, render roff dilewati"
fi
# semua flag --help ada di man (bentuk roff \-\-nama),
# dan --man ada di help + ketiga completion
"$BIN" --help > "$TMP/man79-help.txt" 2> /dev/null \
  || gagal "--help exit bukan nol (man79)"
grep -qF -- "--man" "$TMP/man79-help.txt" \
  || gagal "--help tidak menyebut --man"
python3 - "$TMP/man79-help.txt" "$TMP/man79.txt" <<'PY79' || gagal "flag --help tidak lengkap di --man"
import re, sys
help_teks = open(sys.argv[1]).read()
man = open(sys.argv[2]).read()
flags = []
for baris in help_teks.splitlines():
    if not baris.startswith("  -"):
        continue
    kepala = baris.strip().split("  ")[0]
    for token in re.split(r"[\s/]+", kepala):
        token = token.rstrip(",")
        if token.startswith("--"):
            flags.append("--" + re.split(r"[\[=]", token[2:])[0])
assert len(flags) >= 60, f"ekstraksi flag help cuma {len(flags)}"
assert "--man" in flags
for flag in flags:
    assert flag.replace("-", "\\-") in man, f"flag {flag} tidak ada di --man"
PY79
for shell79 in bash zsh fish; do
  "$BIN" --completion "$shell79" > "$TMP/man79-comp-$shell79.txt" 2> /dev/null \
    || gagal "--completion $shell79 exit bukan nol (man79)"
  grep -qF -- "--man" "$TMP/man79-comp-$shell79.txt" \
    || gagal "completion $shell79 tidak memuat --man"
done
# gabungan mode/argumen apa pun ditolak invalid_man,
# stdout kosong, tanpa roff parsial, tanpa berkas
for gabung79 in "--man --json" "--json --man" "--man --verify" \
    "--man --dry-run" "--man repo-a" "--man --man" "--man=isi" \
    "--man=" "--man --completion bash" "--man --help" \
    "--man --tidak-kenal"; do
  # shellcheck disable=SC2086
  "$BIN" $gabung79 > "$TMP/man79-tolak-out.txt" 2> "$TMP/man79-tolak-err.txt" \
    && gagal "--man gabungan '$gabung79' harusnya ditolak"
  [ ! -s "$TMP/man79-tolak-out.txt" ] \
    || gagal "--man gabungan '$gabung79' stdout tidak kosong"
  grep -q "invalid_man" "$TMP/man79-tolak-err.txt" \
    || gagal "--man gabungan '$gabung79' tidak berkode invalid_man"
done
[ -z "$(ls -A "$TMP/man79-kerja")" ] \
  || gagal "--man yang ditolak tetap menulis berkas"
# token --man sebagai nilai --message bukan mode ini
cd "$TMP"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/man79-out" --dry-run \
  --message --man > "$TMP/man79-pesan.txt" 2> "$TMP/man79-pesan-err.txt" \
  || gagal "--message --man harusnya pesan biasa, bukan mode manual"
grep -q "^\.TH HIJI" "$TMP/man79-pesan.txt" \
  && gagal "--message --man malah mencetak halaman manual"
[ ! -e "$TMP/man79-out" ] || gagal "dry-run pesan man tetap membuat output"
# pipa stdout ditutup lebih awal: gagal bersih,
# bukan panic
python3 - "$BIN" <<'PY79' || gagal "--man pipa tertutup tidak gagal bersih"
import os, subprocess, sys
r, w = os.pipe()
os.close(r)
p = subprocess.run([sys.argv[1], "--man"], stdout=w,
                   stderr=subprocess.PIPE, text=True)
assert p.returncode != 0, "pipa tertutup exit nol"
assert "panic" not in p.stderr, f"panic di stderr: {p.stderr}"
PY79
# README contoh pasang man page, versi naik
grep -qF "hiji --man > hiji.1" "$AKAR/README.md" \
  || gagal "README tidak memuat contoh hiji --man > hiji.1"
grep -qF "hiji --man > ~/.local/share/man/man1/hiji.1" "$AKAR/README.md" \
  || gagal "README tidak memuat contoh pasang man page"
[ "$("$BIN" --version)" = "hiji 0.87.0" ] || gagal "version bukan hiji 0.87.0"
cd "$TMP"


# 80. --message-file - : pesan dari stdin (run 29 Des 12.01,
# tim Zeus+Aegir+Ra): pipe sukses, -F -, kosong, kosong
# +allow-empty, terlalu besar, invalid UTF-8, dry-run
# membaca stdin, gabungan terlarang, gagal tanpa output,
# template stdin tetap ditolak
printf 'Gabung dari stdin\r\n\r\nIsi pipa.\r\n' | "$BIN" "$TMP/repo-a" "$TMP/repo-b" \
  "$TMP/hasil-pesan-stdin80" --message-file - --json > "$TMP/out80.json" \
  || gagal "gabung --message-file - harusnya lolos"
grep -q '"message_file":"-"' "$TMP/out80.json" \
  || gagal "message_file stdin bukan - di JSON"
grep -q '"message":"Gabung dari stdin' "$TMP/out80.json" \
  || gagal "message stdin tidak tampil di JSON"
git -C "$TMP/hasil-pesan-stdin80" log -1 --format=%B | grep -q 'Isi pipa.' \
  || gagal "isi stdin tidak masuk commit gabungan"
git -C "$TMP/hasil-pesan-stdin80" log -1 --format=%B | grep -q $'\r' \
  && gagal "CRLF stdin tidak dinormalkan"
"$BIN" --verify "$TMP/hasil-pesan-stdin80" "$TMP/repo-a" "$TMP/repo-b" --json > /dev/null \
  || gagal "verify hasil stdin harusnya lolos"
printf 'Judul dry stdin\n' | "$BIN" "$TMP/repo-a" "$TMP/repo-b" \
  "$TMP/hasil-stdin80-dry" --dry-run -F - --json > "$TMP/out80b.json" \
  || gagal "dry-run -F - harusnya lolos"
grep -q '"message_file":"-"' "$TMP/out80b.json" \
  || gagal "dry-run message_file stdin bukan -"
[ ! -e "$TMP/hasil-stdin80-dry" ] || gagal "dry-run stdin membuat output"
printf 'Judul bentuk sama\n' | "$BIN" "$TMP/repo-a" "$TMP/repo-b" \
  "$TMP/hasil-stdin80-sama" --dry-run --message-file=- --json > /dev/null \
  || gagal "--message-file=- harusnya lolos"
printf '' | "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-stdin80-buruk" \
  --message-file - --json > "$TMP/out80c.json" 2>/dev/null \
  && gagal "stdin kosong harusnya gagal"
grep -q '"code":"invalid_message_file"' "$TMP/out80c.json" \
  || gagal "stdin kosong tidak berkode invalid_message_file"
[ ! -e "$TMP/hasil-stdin80-buruk" ] || gagal "stdin kosong menulis output"
printf '' | "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-stdin80-kosong" \
  --message-file - --allow-empty-message --json > "$TMP/out80d.json" \
  || gagal "stdin kosong + allow-empty harusnya lolos"
grep -q '"message":""' "$TMP/out80d.json" \
  || gagal "stdin kosong allow-empty message bukan kosong"
python3 -c "import sys; sys.stdout.write('x'*65537)" | "$BIN" "$TMP/repo-a" "$TMP/repo-b" \
  "$TMP/hasil-stdin80-buruk" --message-file - --json > "$TMP/out80e.json" 2>/dev/null \
  && gagal "stdin terlalu besar harusnya gagal"
grep -q '"code":"invalid_message_file"' "$TMP/out80e.json" \
  || gagal "stdin besar tidak berkode invalid_message_file"
printf '\xff\xfe bukan utf8' | "$BIN" "$TMP/repo-a" "$TMP/repo-b" \
  "$TMP/hasil-stdin80-buruk" --message-file - --json > "$TMP/out80f.json" 2>/dev/null \
  && gagal "stdin invalid UTF-8 harusnya gagal"
grep -q '"code":"invalid_message_file"' "$TMP/out80f.json" \
  || gagal "stdin invalid UTF-8 tidak berkode invalid_message_file"
printf 'judul\n\nHiji-Source: a main abc\n' | "$BIN" "$TMP/repo-a" "$TMP/repo-b" \
  "$TMP/hasil-stdin80-buruk" --message-file - --json > "$TMP/out80g.json" 2>/dev/null \
  && gagal "stdin trailer palsu harusnya gagal"
[ ! -e "$TMP/hasil-stdin80-buruk" ] || gagal "stdin buruk menulis output"
printf 'x\n' | "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-stdin80-buruk" \
  --message x --message-file - --json > "$TMP/out80h.json" 2>/dev/null \
  && gagal "--message bareng stdin harusnya gagal"
grep -q '"code":"invalid_message_file"' "$TMP/out80h.json" \
  || gagal "konflik stdin tidak berkode invalid_message_file"
printf 'x\n' | "$BIN" --verify "$TMP/hasil-pesan-stdin80" "$TMP/repo-a" "$TMP/repo-b" \
  --message-file - --json > "$TMP/out80i.json" 2>/dev/null \
  && gagal "stdin bareng --verify harusnya gagal"
printf 'x\n' | "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil-stdin80-buruk" \
  --message-template - --json > "$TMP/out80j.json" 2>/dev/null \
  && gagal "--message-template - harusnya tetap ditolak"
grep -q 'invalid_message_template' "$TMP/out80j.json" \
  || gagal "template stdin tidak berkode invalid_message_template"
grep -qF -- "--message-file - --json" "$AKAR/README.md" \
  || gagal "README tidak memuat contoh pipe stdin"
[ "$("$BIN" --version)" = "hiji 0.87.0" ] || gagal "version bukan hiji 0.87.0"
cd "$TMP"



# 81. --archive <berkas.tar>: arsip tar pohon commit
# gabungan (run 29 Des 13.01, tim Zeus+Aegir+Ra):
# isi vs pohon HEAD independen, prefix, invalid,
# dry-run, verify ditolak, export-ignore/subst,
# determinisme, gagal tengah archive_failed.
mkdir -p "$TMP/repo-arsip-a/sub" "$TMP/repo-arsip-b/dalam"
cd "$TMP/repo-arsip-a" && git init -q -b main
echo "isi arsip A" > isi.txt
printf '\x00\x01\x02\xff biner' > biner.bin
: > kosong.txt
printf '#!/bin/sh\necho jalan\n' > jalan.sh && chmod +x jalan.sh
echo "nama spasi" > "spasi é.txt"
ln -s isi.txt tautan
echo "bersarang A" > sub/bersarang.txt
git add . && git commit -qm "commit arsip a"
cd "$TMP/repo-arsip-b" && git init -q -b main
echo "isi arsip B" > isi.txt
echo "bersarang B" > dalam/bersarang.txt
git add . && git commit -qm "commit arsip b"
cd "$TMP"
"$BIN" "$TMP/repo-arsip-a" "$TMP/repo-arsip-b" "$TMP/hasil-arsip81" \
  --archive "$TMP/arsip81.tar" --json > "$TMP/out81.json" \
  || gagal "gabung --archive harusnya lolos"
grep -q "\"archive\":\"$TMP/arsip81.tar\"" "$TMP/out81.json" \
  || gagal "json archive bukan path persis seperti diberikan"
[ -f "$TMP/arsip81.tar" ] || gagal "berkas arsip tidak jadi"
tar -tf "$TMP/arsip81.tar" > "$TMP/daftar81.txt" \
  || gagal "arsip tidak bisa didaftar tar"
grep -q '^hasil-arsip81/repo-arsip-a/isi.txt$' "$TMP/daftar81.txt" \
  || gagal "prefix bawaan bukan nama folder output"
grep -q '\.git/' "$TMP/daftar81.txt" \
  && gagal "arsip memuat .git"
mkdir -p "$TMP/ekstrak81" && tar -xf "$TMP/arsip81.tar" -C "$TMP/ekstrak81" \
  || gagal "arsip tidak bisa diekstrak"
# Bandingkan arsip dengan pohon HEAD hasil gabungan
# secara independen (Fuxi): himpunan path, isi blob
# per berkas, mode eksekusi, target symlink.
python3 - "$TMP/hasil-arsip81" "$TMP/ekstrak81/hasil-arsip81" <<'PY81' \
  || gagal "isi arsip tidak sama dengan pohon HEAD gabungan"
import hashlib, os, subprocess, sys
repo, akar = sys.argv[1], sys.argv[2]
daftar = subprocess.check_output(
    ["git", "-C", repo, "ls-tree", "-r", "-z", "HEAD"]).split(b"\0")
pohon = {}
for entri in daftar:
    if not entri:
        continue
    meta, path = entri.split(b"\t", 1)
    mode, jenis, oid = meta.decode().split()
    pohon[path.decode()] = (mode, jenis, oid)
di_arsip = set()
for dasar, folder, berkas in os.walk(akar):
    for nama in berkas:
        penuh = os.path.join(dasar, nama)
        di_arsip.add(os.path.relpath(penuh, akar))
    for nama in folder:
        penuh = os.path.join(dasar, nama)
        if os.path.islink(penuh):
            di_arsip.add(os.path.relpath(penuh, akar))
assert di_arsip == set(pohon), (sorted(di_arsip), sorted(pohon))
for path, (mode, jenis, oid) in pohon.items():
    penuh = os.path.join(akar, path)
    blob = subprocess.check_output(
        ["git", "-C", repo, "cat-file", "blob", oid])
    if mode == "120000":
        assert os.path.islink(penuh), path
        assert os.readlink(penuh).encode() == blob, path
    else:
        isi = open(penuh, "rb").read()
        assert hashlib.sha256(isi).digest() == hashlib.sha256(blob).digest(), path
        bisa_jalan = bool(os.stat(penuh).st_mode & 0o111)
        assert bisa_jalan == (mode == "100755"), (path, mode)
PY81
# prefix kustom bersarang dan tanpa prefix
"$BIN" "$TMP/repo-arsip-a" "$TMP/repo-arsip-b" "$TMP/hasil-arsip81-prefix" \
  --archive "$TMP/arsip81-prefix.tar" --archive-prefix rilis/v1 > /dev/null \
  || gagal "gabung --archive-prefix kustom harusnya lolos"
tar -tf "$TMP/arsip81-prefix.tar" | grep -q '^rilis/v1/repo-arsip-a/isi.txt$' \
  || gagal "prefix kustom rilis/v1 tidak dipakai"
"$BIN" "$TMP/repo-arsip-a" "$TMP/repo-arsip-b" "$TMP/hasil-arsip81-tanpa" \
  --archive="$TMP/arsip81-tanpa.tar" --archive-prefix= > /dev/null \
  || gagal "gabung --archive-prefix= harusnya lolos"
tar -tf "$TMP/arsip81-tanpa.tar" | grep -qx 'repo-arsip-a/isi.txt' \
  || gagal "prefix kosong harusnya tanpa folder pembungkus"
# dry-run: rencana menyebut path + prefix final,
# tidak membuat berkas maupun output
"$BIN" "$TMP/repo-arsip-a" "$TMP/repo-arsip-b" "$TMP/hasil-arsip81-dry" \
  --archive "$TMP/arsip81-dry.tar" --archive-prefix rilis/v1 \
  --dry-run > "$TMP/out81dry.txt" \
  || gagal "dry-run --archive harusnya lolos"
grep -q "archive: $TMP/arsip81-dry.tar" "$TMP/out81dry.txt" \
  || gagal "dry-run tidak menyebut path arsip"
grep -q 'awalan folder rilis/v1/' "$TMP/out81dry.txt" \
  || gagal "dry-run tidak menyebut prefix final"
[ ! -e "$TMP/arsip81-dry.tar" ] || gagal "dry-run membuat berkas arsip"
[ ! -e "$TMP/hasil-arsip81-dry" ] || gagal "dry-run membuat output"
"$BIN" "$TMP/repo-arsip-a" "$TMP/repo-arsip-b" "$TMP/hasil-arsip81-dry" \
  --archive "arsip relatif81.tar" --dry-run --json > "$TMP/out81dry.json" \
  || gagal "dry-run --archive --json harusnya lolos"
grep -q '"archive":"arsip relatif81.tar"' "$TMP/out81dry.json" \
  || gagal "dry-run json archive bukan path persis seperti diberikan"
[ ! -e "$TMP/arsip relatif81.tar" ] || gagal "dry-run json membuat berkas arsip"
# tanpa flag archive null; verify tanpa flag lolos
# dan json-nya archive null
"$BIN" --verify "$TMP/hasil-arsip81" "$TMP/repo-arsip-a" "$TMP/repo-arsip-b" \
  --json > "$TMP/out81verify.json" \
  || gagal "verify hasil arsip tanpa flag harusnya lolos"
grep -q '"archive":null' "$TMP/out81verify.json" \
  || gagal "verify json archive harus null"
# verify bareng --archive ditolak invalid_archive
"$BIN" --verify "$TMP/hasil-arsip81" "$TMP/repo-arsip-a" "$TMP/repo-arsip-b" \
  --archive "$TMP/arsip81-verify.tar" --json > "$TMP/out81verifyburuk.json" 2>/dev/null \
  && gagal "--verify --archive harusnya ditolak"
grep -q '"code":"invalid_archive"' "$TMP/out81verifyburuk.json" \
  || gagal "--verify --archive tidak berkode invalid_archive"
[ ! -e "$TMP/arsip81-verify.tar" ] || gagal "--verify --archive membuat berkas"
# tujuan/format/prefix tidak sah: invalid_archive
# sebelum menulis, tanpa output tertinggal
echo "sudah ada" > "$TMP/arsip81-sudah-ada.tar"
mkdir -p "$TMP/arsip81-folder.tar" "$TMP/template81" "$TMP/hasil-arsip81-buruk"
echo "template" > "$TMP/template81/description"
arsip_buruk81() {
  "$BIN" "$TMP/repo-arsip-a" "$TMP/repo-arsip-b" "$TMP/hasil-arsip81-buruk" \
    --json "$@" > "$TMP/out81buruk.json" 2>/dev/null \
    && gagal "arsip tidak sah [$*] harusnya gagal"
  grep -q '"code":"invalid_archive"' "$TMP/out81buruk.json" \
    || gagal "arsip tidak sah [$*] tidak berkode invalid_archive"
  [ -z "$(ls -A "$TMP/hasil-arsip81-buruk")" ] \
    || gagal "arsip tidak sah [$*] menulis output"
}
# .tar.gz sah sejak run 14.01 (bagian 82), .tgz
# sah sejak run 16.01 (bagian 84)
arsip_buruk81 --archive "$TMP/arsip81-tanpa-ekstensi"
arsip_buruk81 --archive "$TMP/arsip81.tar."
arsip_buruk81 --archive "$TMP/.tar"
arsip_buruk81 --archive "$TMP/arsip81-sudah-ada.tar"
arsip_buruk81 --archive "$TMP/arsip81-folder.tar"
ln -s "$TMP/tidak-ada-81.tar" "$TMP/arsip81-symlink.tar"
arsip_buruk81 --archive "$TMP/arsip81-symlink.tar"
arsip_buruk81 --archive "$TMP/induk-tidak-ada81/arsip.tar"
arsip_buruk81 --archive "$TMP/hasil-arsip81-buruk/arsip.tar"
arsip_buruk81 --archive "$TMP/repo-arsip-a/arsip.tar"
arsip_buruk81 --template "$TMP/template81" --archive "$TMP/template81/arsip.tar"
arsip_buruk81 --bundle "$TMP/sama81.tar" --archive "$TMP/sama81.tar"
arsip_buruk81 --archive "$TMP/arsip81-satu.tar" --archive "$TMP/arsip81-dua.tar"
arsip_buruk81 --archive-prefix rilis/v1
arsip_buruk81 --archive "$TMP/arsip81-prefix-buruk.tar" --archive-prefix ../keluar
arsip_buruk81 --archive "$TMP/arsip81-prefix-buruk.tar" --archive-prefix /absolut
arsip_buruk81 --archive "$TMP/arsip81-prefix-buruk.tar" --archive-prefix a/../../b
arsip_buruk81 --archive "$TMP/arsip81-prefix-buruk.tar" --archive-prefix a//b
arsip_buruk81 --archive "$TMP/arsip81-prefix-buruk.tar" --archive-prefix .git/hooks
arsip_buruk81 --archive "$TMP/arsip81-prefix-buruk.tar" --archive-prefix 'a\b'
arsip_buruk81 --archive "$TMP/arsip81-prefix-buruk.tar" --archive-prefix "$(printf 'a\nb')"
arsip_buruk81 --archive "$TMP/arsip81-prefix-buruk.tar" \
  --archive-prefix satu --archive-prefix dua
[ ! -e "$TMP/arsip81-prefix-buruk.tar" ] \
  || gagal "prefix tidak sah membuat berkas arsip"
[ "$(cat "$TMP/arsip81-sudah-ada.tar")" = "sudah ada" ] \
  || gagal "tujuan arsip yang sudah ada berubah"
# nilai hilang di ujung argumen
"$BIN" "$TMP/repo-arsip-a" "$TMP/repo-arsip-b" "$TMP/hasil-arsip81-buruk" \
  --json --archive > "$TMP/out81buruk.json" 2>/dev/null \
  && gagal "--archive tanpa nilai harusnya gagal"
grep -q '"code":"invalid_archive"' "$TMP/out81buruk.json" \
  || gagal "--archive tanpa nilai tidak berkode invalid_archive"
# export-ignore terbuang dari arsip tapi tetap di
# repo hasil; export-subst diganti OID commit
# gabungan (Loki)
mkdir -p "$TMP/repo-arsip-c" && cd "$TMP/repo-arsip-c" && git init -q -b main
printf 'rahasia export-ignore\nversi.txt export-subst\n' > .gitattributes
echo "jangan ikut arsip" > rahasia
printf 'commit $Format:%%H$\n' > versi.txt
echo "biasa c" > biasa.txt
git add . && git commit -qm "commit arsip c"
cd "$TMP"
"$BIN" "$TMP/repo-arsip-c" "$TMP/repo-arsip-b" "$TMP/hasil-arsip81-ekspor" \
  --archive "$TMP/arsip81-ekspor.tar" --archive-prefix= --json \
  > "$TMP/out81ekspor.json" \
  || gagal "gabung arsip export-ignore/subst harusnya lolos"
tar -tf "$TMP/arsip81-ekspor.tar" > "$TMP/daftar81ekspor.txt"
grep -q 'rahasia' "$TMP/daftar81ekspor.txt" \
  && gagal "berkas export-ignore ikut arsip"
[ -f "$TMP/hasil-arsip81-ekspor/repo-arsip-c/rahasia" ] \
  || gagal "berkas export-ignore hilang dari repo hasil"
mkdir -p "$TMP/ekstrak81ekspor" \
  && tar -xf "$TMP/arsip81-ekspor.tar" -C "$TMP/ekstrak81ekspor"
OID81="$(git -C "$TMP/hasil-arsip81-ekspor" rev-parse HEAD)"
grep -q "commit $OID81" "$TMP/ekstrak81ekspor/repo-arsip-c/versi.txt" \
  || gagal "export-subst tidak diganti OID commit gabungan"
# determinisme: sumber + tanggal sama, nama output
# sama, arsip byte-identik
mkdir -p "$TMP/det81a" "$TMP/det81b"
"$BIN" "$TMP/repo-arsip-a" "$TMP/repo-arsip-b" "$TMP/det81a/hasil-det" \
  --archive "$TMP/det81a/hasil-det.tar" \
  --date 2026-12-29T13:01:00+07:00 > /dev/null \
  || gagal "gabung determinisme pertama gagal"
"$BIN" "$TMP/repo-arsip-a" "$TMP/repo-arsip-b" "$TMP/det81b/hasil-det" \
  --archive "$TMP/det81b/hasil-det.tar" \
  --date 2026-12-29T13:01:00+07:00 > /dev/null \
  || gagal "gabung determinisme kedua gagal"
cmp -s "$TMP/det81a/hasil-det.tar" "$TMP/det81b/hasil-det.tar" \
  || gagal "arsip dari commit gabungan sama tidak byte-identik"
# gagal di tengah penulisan arsip: archive_failed,
# arsip parsial terhapus, output bersih (Jord).
# Batas ukuran berkas 8 KiB membuat tar (min
# 10240 byte) gagal di tengah di Linux.
case "$(uname -s)" in
  Linux)
    ( ulimit -f 8; "$BIN" "$TMP/repo-arsip-a" "$TMP/repo-arsip-b" \
        "$TMP/hasil-arsip81-gagal" --archive "$TMP/arsip81-gagal.tar" \
        --json > "$TMP/out81gagal.json" 2>/dev/null ) \
      && gagal "arsip melewati batas ukuran harusnya gagal"
    grep -q '"code":"archive_failed"' "$TMP/out81gagal.json" \
      || gagal "gagal tengah arsip tidak berkode archive_failed"
    [ ! -e "$TMP/arsip81-gagal.tar" ] \
      || gagal "arsip parsial tertinggal sesudah archive_failed"
    [ ! -e "$TMP/hasil-arsip81-gagal" ] \
      || gagal "output tertinggal sesudah archive_failed"
    ;;
esac
# paritas permukaan: help, completion, man, README
"$BIN" --help > "$TMP/help81.txt" || gagal "help arsip gagal"
grep -q -- '--archive <file>' "$TMP/help81.txt" \
  || gagal "help tidak memuat --archive"
grep -q -- '--archive-prefix <prefix>' "$TMP/help81.txt" \
  || gagal "help tidak memuat --archive-prefix"
for shell81 in bash zsh fish; do
  "$BIN" --completion "$shell81" > "$TMP/completion81.txt" \
    || gagal "completion $shell81 arsip gagal"
  grep -q -- '--archive' "$TMP/completion81.txt" \
    || gagal "completion $shell81 tidak memuat --archive"
  grep -q -- '--archive-prefix' "$TMP/completion81.txt" \
    || gagal "completion $shell81 tidak memuat --archive-prefix"
done
"$BIN" --man > "$TMP/man81.txt" || gagal "man arsip gagal"
grep -qF -- '\-\-archive' "$TMP/man81.txt" \
  || gagal "man tidak memuat --archive"
grep -qF -- '\-\-archive\-prefix' "$TMP/man81.txt" \
  || gagal "man tidak memuat --archive-prefix"
grep -qF "hiji --output hasil-gabungan --archive hasil-gabungan.tar repo-a repo-b" \
  "$AKAR/README.md" || gagal "README tidak memuat contoh --archive"
[ "$("$BIN" --version)" = "hiji 0.87.0" ] || gagal "version bukan hiji 0.87.0"
cd "$TMP"


# 82. --archive <berkas.tar.gz>: arsip tar yang sama
# terkompresi gzip (run 29 Des 14.01, tim Zeus+Aegir+Ra,
# masukan Kratos/Persephone/Thoth/Ares/Nanna/Gna/Set/
# Mani/Tefnut/Horus/Isis/Osiris): akhiran menentukan
# format tanpa flag/field JSON baru, isi tar tzf cocok
# pohon, prefix, invalid, dry-run, bentuk equals,
# berulang, bareng --verify, gagal tengah bersih.
mkdir -p "$TMP/repo-gz-a/sub" "$TMP/repo-gz-b"
cd "$TMP/repo-gz-a" && git init -q -b main
echo "isi gz A" > isi.txt
echo "bersarang gz A" > sub/bersarang.txt
ln -s isi.txt tautan
git add . && git commit -qm "commit gz a"
cd "$TMP/repo-gz-b" && git init -q -b main
echo "isi gz B" > isi.txt
git add . && git commit -qm "commit gz b"
cd "$TMP"
# sukses .tar.gz: JSON path persis tanpa field format,
# berkas benar gzip, tar tzf cocok pohon gabungan
"$BIN" "$TMP/repo-gz-a" "$TMP/repo-gz-b" "$TMP/hasil-gz82" \
  --archive "$TMP/arsip82.tar.gz" --json > "$TMP/out82.json" \
  || gagal "gabung --archive .tar.gz harusnya lolos"
grep -q "\"archive\":\"$TMP/arsip82.tar.gz\"" "$TMP/out82.json" \
  || gagal "json archive .tar.gz bukan path persis seperti diberikan"
grep -q 'archive_format' "$TMP/out82.json" \
  && gagal "json tidak boleh punya field format arsip baru"
[ -f "$TMP/arsip82.tar.gz" ] || gagal "berkas .tar.gz tidak jadi"
python3 - "$TMP/arsip82.tar.gz" <<'PY82' \
  || gagal "berkas .tar.gz bukan gzip sah"
import gzip, sys
data = open(sys.argv[1], "rb").read()
assert data[:2] == b"\x1f\x8b", "magic gzip tidak ada"
gzip.decompress(data)
PY82
tar -tzf "$TMP/arsip82.tar.gz" > "$TMP/daftar82.txt" \
  || gagal "arsip .tar.gz tidak bisa didaftar tar tzf"
grep -q '^hasil-gz82/repo-gz-a/isi.txt$' "$TMP/daftar82.txt" \
  || gagal "prefix bawaan .tar.gz bukan nama folder output"
grep -q '\.git/' "$TMP/daftar82.txt" \
  && gagal "arsip .tar.gz memuat .git"
mkdir -p "$TMP/ekstrak82" && tar -xzf "$TMP/arsip82.tar.gz" -C "$TMP/ekstrak82" \
  || gagal "arsip .tar.gz tidak bisa diekstrak"
[ "$(cat "$TMP/ekstrak82/hasil-gz82/repo-gz-a/isi.txt")" = "isi gz A" ] \
  || gagal "isi ekstrak .tar.gz salah"
[ "$(cat "$TMP/ekstrak82/hasil-gz82/repo-gz-b/isi.txt")" = "isi gz B" ] \
  || gagal "isi ekstrak .tar.gz B salah"
[ -L "$TMP/ekstrak82/hasil-gz82/repo-gz-a/tautan" ] \
  || gagal "symlink di .tar.gz tidak disimpan sebagai tautan"
# isi tar di dalam .tar.gz sama persis dengan .tar dari
# commit+prefix sama (gzip cuma lapisan luar, Horus);
# byte gzip sendiri tidak dijanjikan identik (Ares)
mkdir -p "$TMP/det82a" "$TMP/det82b"
"$BIN" "$TMP/repo-gz-a" "$TMP/repo-gz-b" "$TMP/det82a/hasil-det" \
  --archive "$TMP/det82a/hasil-det.tar" \
  --date 2026-12-29T14:01:00+07:00 > /dev/null \
  || gagal "gabung pembanding .tar gagal"
"$BIN" "$TMP/repo-gz-a" "$TMP/repo-gz-b" "$TMP/det82b/hasil-det" \
  --archive "$TMP/det82b/hasil-det.tar.gz" \
  --date 2026-12-29T14:01:00+07:00 > /dev/null \
  || gagal "gabung pembanding .tar.gz gagal"
tar -tf "$TMP/det82a/hasil-det.tar" > "$TMP/daftar82tar.txt"
tar -tzf "$TMP/det82b/hasil-det.tar.gz" > "$TMP/daftar82gz.txt"
cmp -s "$TMP/daftar82tar.txt" "$TMP/daftar82gz.txt" \
  || gagal "daftar isi .tar.gz beda dari .tar"
python3 - "$TMP/det82a/hasil-det.tar" "$TMP/det82b/hasil-det.tar.gz" <<'PY82' \
  || gagal "muatan tar di dalam .tar.gz beda dari .tar"
import gzip, sys
tar = open(sys.argv[1], "rb").read()
gz = gzip.decompress(open(sys.argv[2], "rb").read())
assert tar == gz, (len(tar), len(gz))
PY82
# prefix kustom dan tanpa prefix, bentuk --archive=
"$BIN" "$TMP/repo-gz-a" "$TMP/repo-gz-b" "$TMP/hasil-gz82-prefix" \
  --archive="$TMP/arsip82-prefix.tar.gz" --archive-prefix rilis/v1 \
  > "$TMP/out82prefix.txt" \
  || gagal "gabung .tar.gz --archive-prefix kustom harusnya lolos"
tar -tzf "$TMP/arsip82-prefix.tar.gz" | grep -q '^rilis/v1/repo-gz-a/isi.txt$' \
  || gagal "prefix kustom .tar.gz tidak dipakai"
grep -q 'tar+gzip' "$TMP/out82prefix.txt" \
  || gagal "ringkasan sukses .tar.gz tidak menyebut tar+gzip"
"$BIN" "$TMP/repo-gz-a" "$TMP/repo-gz-b" "$TMP/hasil-gz82-tanpa" \
  --archive="$TMP/arsip82-tanpa.tar.gz" --archive-prefix= > /dev/null \
  || gagal "gabung .tar.gz --archive-prefix= harusnya lolos"
tar -tzf "$TMP/arsip82-tanpa.tar.gz" | grep -qx 'repo-gz-a/isi.txt' \
  || gagal "prefix kosong .tar.gz harusnya tanpa folder pembungkus"
# export-ignore/subst dihormati di dalam .tar.gz (Gna)
mkdir -p "$TMP/repo-gz-c" && cd "$TMP/repo-gz-c" && git init -q -b main
printf 'rahasia export-ignore\nversi.txt export-subst\n' > .gitattributes
echo "jangan ikut arsip gz" > rahasia
printf 'commit $Format:%%H$\n' > versi.txt
git add . && git commit -qm "commit gz c"
cd "$TMP"
"$BIN" "$TMP/repo-gz-c" "$TMP/repo-gz-b" "$TMP/hasil-gz82-ekspor" \
  --archive "$TMP/arsip82-ekspor.tar.gz" --archive-prefix= > /dev/null \
  || gagal "gabung .tar.gz export-ignore/subst harusnya lolos"
tar -tzf "$TMP/arsip82-ekspor.tar.gz" > "$TMP/daftar82ekspor.txt"
grep -q 'rahasia' "$TMP/daftar82ekspor.txt" \
  && gagal "berkas export-ignore ikut .tar.gz"
mkdir -p "$TMP/ekstrak82ekspor" \
  && tar -xzf "$TMP/arsip82-ekspor.tar.gz" -C "$TMP/ekstrak82ekspor"
OID82="$(git -C "$TMP/hasil-gz82-ekspor" rev-parse HEAD)"
grep -q "commit $OID82" "$TMP/ekstrak82ekspor/repo-gz-c/versi.txt" \
  || gagal "export-subst .tar.gz tidak diganti OID commit gabungan"
# dry-run: menyebut path + tar+gzip + prefix final,
# tidak membuat berkas maupun output; JSON path persis
"$BIN" "$TMP/repo-gz-a" "$TMP/repo-gz-b" "$TMP/hasil-gz82-dry" \
  --archive "$TMP/arsip82-dry.tar.gz" --archive-prefix rilis/v1 \
  --dry-run > "$TMP/out82dry.txt" \
  || gagal "dry-run .tar.gz harusnya lolos"
grep -q "archive: $TMP/arsip82-dry.tar.gz" "$TMP/out82dry.txt" \
  || gagal "dry-run .tar.gz tidak menyebut path arsip"
grep -q 'tar+gzip' "$TMP/out82dry.txt" \
  || gagal "dry-run .tar.gz tidak menyebut tar+gzip"
grep -q 'awalan folder rilis/v1/' "$TMP/out82dry.txt" \
  || gagal "dry-run .tar.gz tidak menyebut prefix final"
[ ! -e "$TMP/arsip82-dry.tar.gz" ] || gagal "dry-run .tar.gz membuat berkas"
[ ! -e "$TMP/hasil-gz82-dry" ] || gagal "dry-run .tar.gz membuat output"
"$BIN" "$TMP/repo-gz-a" "$TMP/repo-gz-b" "$TMP/hasil-gz82-dry" \
  --archive "arsip relatif82.tar.gz" --dry-run --json > "$TMP/out82dry.json" \
  || gagal "dry-run .tar.gz --json harusnya lolos"
grep -q '"archive":"arsip relatif82.tar.gz"' "$TMP/out82dry.json" \
  || gagal "dry-run json .tar.gz bukan path persis seperti diberikan"
[ ! -e "$TMP/arsip relatif82.tar.gz" ] || gagal "dry-run json .tar.gz membuat berkas"
# invalid: akhiran lain/nama kosong dan
# tujuan tidak sah, invalid_archive sebelum menulis
echo "sudah ada gz" > "$TMP/arsip82-sudah-ada.tar.gz"
mkdir -p "$TMP/hasil-gz82-buruk"
arsip_buruk82() {
  "$BIN" "$TMP/repo-gz-a" "$TMP/repo-gz-b" "$TMP/hasil-gz82-buruk" \
    --json "$@" > "$TMP/out82buruk.json" 2>/dev/null \
    && gagal "arsip .tar.gz tidak sah [$*] harusnya gagal"
  grep -q '"code":"invalid_archive"' "$TMP/out82buruk.json" \
    || gagal "arsip .tar.gz tidak sah [$*] tidak berkode invalid_archive"
  [ -z "$(ls -A "$TMP/hasil-gz82-buruk")" ] \
    || gagal "arsip .tar.gz tidak sah [$*] menulis output"
}
# .tgz sah sejak run 16.01, dites bagian 84
arsip_buruk82 --archive "$TMP/arsip82.gz"
arsip_buruk82 --archive "$TMP/.tar.gz"
arsip_buruk82 --archive "$TMP/arsip82-sudah-ada.tar.gz"
ln -s "$TMP/tidak-ada-82.tar.gz" "$TMP/arsip82-symlink.tar.gz"
arsip_buruk82 --archive "$TMP/arsip82-symlink.tar.gz"
arsip_buruk82 --archive "$TMP/induk-tidak-ada82/arsip.tar.gz"
arsip_buruk82 --archive "$TMP/hasil-gz82-buruk/arsip.tar.gz"
arsip_buruk82 --archive "$TMP/repo-gz-a/arsip.tar.gz"
arsip_buruk82 --bundle "$TMP/sama82.tar.gz" --archive "$TMP/sama82.tar.gz"
arsip_buruk82 --archive "$TMP/arsip82-satu.tar.gz" --archive "$TMP/arsip82-dua.tar.gz"
arsip_buruk82 --archive "$TMP/arsip82-satu.tar" --archive "$TMP/arsip82-dua.tar.gz"
[ "$(cat "$TMP/arsip82-sudah-ada.tar.gz")" = "sudah ada gz" ] \
  || gagal "tujuan .tar.gz yang sudah ada berubah"
# bareng --verify ditolak, tidak membuat berkas
"$BIN" --verify "$TMP/hasil-gz82" "$TMP/repo-gz-a" "$TMP/repo-gz-b" \
  --archive "$TMP/arsip82-verify.tar.gz" --json > "$TMP/out82verify.json" 2>/dev/null \
  && gagal "--verify --archive .tar.gz harusnya ditolak"
grep -q '"code":"invalid_archive"' "$TMP/out82verify.json" \
  || gagal "--verify --archive .tar.gz tidak berkode invalid_archive"
[ ! -e "$TMP/arsip82-verify.tar.gz" ] || gagal "--verify --archive .tar.gz membuat berkas"
# gagal di tengah penulisan .tar.gz: archive_failed,
# arsip parsial terhapus, output bersih (Set). Shim git
# di PATH gagal khusus archive tar.gz sesudah menulis
# parsial; perintah git lain diteruskan ke git asli.
mkdir -p "$TMP/bin82-gagal" "$TMP/bin82-tanpa-gz"
GIT_ASLI82="$(command -v git)"
cat > "$TMP/bin82-gagal/git" <<SHIM82
#!/bin/sh
if [ "\$1" = archive ] && [ "\$2" = "--format=tar.gz" ]; then
  printf 'parsial'
  echo "shim gagal di tengah archive" >&2
  exit 1
fi
exec "$GIT_ASLI82" "\$@"
SHIM82
chmod +x "$TMP/bin82-gagal/git"
PATH="$TMP/bin82-gagal:$PATH" "$BIN" "$TMP/repo-gz-a" "$TMP/repo-gz-b" \
  "$TMP/hasil-gz82-gagal" --archive "$TMP/arsip82-gagal.tar.gz" \
  --json > "$TMP/out82gagal.json" 2>/dev/null \
  && gagal ".tar.gz gagal tengah harusnya gagal"
grep -q '"code":"archive_failed"' "$TMP/out82gagal.json" \
  || gagal "gagal tengah .tar.gz tidak berkode archive_failed"
[ ! -e "$TMP/arsip82-gagal.tar.gz" ] \
  || gagal "arsip .tar.gz parsial tertinggal sesudah archive_failed"
[ ! -e "$TMP/hasil-gz82-gagal" ] \
  || gagal "output tertinggal sesudah archive_failed .tar.gz"
# git tanpa dukungan tar.gz (Persephone): gagal jelas
# archive_format_unsupported sebelum berkas dibuat,
# tidak diam-diam jatuh ke tar polos
cat > "$TMP/bin82-tanpa-gz/git" <<SHIM82
#!/bin/sh
if [ "\$1" = archive ] && [ "\$2" = "--list" ]; then
  printf 'tar\nzip\n'
  exit 0
fi
exec "$GIT_ASLI82" "\$@"
SHIM82
chmod +x "$TMP/bin82-tanpa-gz/git"
PATH="$TMP/bin82-tanpa-gz:$PATH" "$BIN" "$TMP/repo-gz-a" "$TMP/repo-gz-b" \
  "$TMP/hasil-gz82-tanpa-gz" --archive "$TMP/arsip82-tanpa-gz.tar.gz" \
  --json > "$TMP/out82tanpagz.json" 2>/dev/null \
  && gagal ".tar.gz tanpa dukungan git harusnya gagal"
grep -q '"code":"archive_format_unsupported"' "$TMP/out82tanpagz.json" \
  || gagal "tanpa dukungan tar.gz tidak berkode archive_format_unsupported"
[ ! -e "$TMP/arsip82-tanpa-gz.tar.gz" ] \
  || gagal "berkas tertinggal sesudah archive_format_unsupported"
[ ! -e "$TMP/hasil-gz82-tanpa-gz" ] \
  || gagal "output tertinggal sesudah archive_format_unsupported"
# paritas permukaan: help, completion, man, README
"$BIN" --help > "$TMP/help82.txt" || gagal "help .tar.gz gagal"
grep -q -- '--archive <file>' "$TMP/help82.txt" \
  || gagal "help tidak memuat --archive"
grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' "$TMP/help82.txt" \
  || gagal "help tidak menyebut .tar or .tar.gz"
grep -qF 'archive_format_unsupported' "$TMP/help82.txt" \
  || gagal "help tidak menyebut archive_format_unsupported"
# zsh/fish membawa keterangan flag; bash menyaring
# akhiran saja tanpa keterangan
for shell82 in zsh fish; do
  "$BIN" --completion "$shell82" > "$TMP/completion82.txt" \
    || gagal "completion $shell82 .tar.gz gagal"
  grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' "$TMP/completion82.txt" \
    || gagal "completion $shell82 tidak menyebut .tar or .tar.gz"
done
"$BIN" --completion bash > "$TMP/completion82.bash"
grep -qF '*.[tT][aA][rR]|*.[tT][aA][rR].[gG][zZ]|*.[tT][gG][zZ]|*.[zZ][iI][pP]|*.[tT][aA][rR].[xX][zZ]|*.[tT][aA][rR].[zZ][sS][tT]' "$TMP/completion82.bash" \
  || gagal "completion bash tidak menyaring .tar/.tar.gz"
mkdir -p "$TMP/comp82/sub"
touch "$TMP/comp82/a.tar" "$TMP/comp82/b.tar.gz" "$TMP/comp82/c.tgz"
( cd "$TMP/comp82" && bash -c '
    source "$1"
    COMP_WORDS=(hiji --archive ""); COMP_CWORD=2; _hiji
    printf "%s\n" "${COMPREPLY[@]}"
  ' _ "$TMP/completion82.bash" > "$TMP/comp82-hasil.txt" ) \
  || gagal "completion bash --archive tidak jalan"
grep -qx 'a.tar' "$TMP/comp82-hasil.txt" \
  || gagal "completion bash tidak menyarankan a.tar"
grep -qx 'b.tar.gz' "$TMP/comp82-hasil.txt" \
  || gagal "completion bash tidak menyarankan b.tar.gz"
grep -qx 'sub' "$TMP/comp82-hasil.txt" \
  || gagal "completion bash tidak menyarankan folder"
grep -qx 'c.tgz' "$TMP/comp82-hasil.txt" \
  || gagal "completion bash tidak menyarankan c.tgz"
"$BIN" --completion zsh > "$TMP/completion82.zsh"
grep -qF '_files -g "*.[tT][aA][rR](-.) *.[tT][aA][rR].[gG][zZ](-.) *.[tT][gG][zZ](-.) *.[zZ][iI][pP](-.) *.[tT][aA][rR].[xX][zZ](-.) *.[tT][aA][rR].[zZ][sS][tT](-.) *.[tT][aA][rR].[bB][zZ]2(-.) *.[tT][aA][rR].[lL][zZ]4(-.) *.[tT][aA][rR].[bB][rR](-.) *.[tT][aA][rR].[lL][zZ][mM][aA](-.) *.[tT][aA][rR].7[zZ](-.) *.[tT][aA][rR].[zZ][pP][aA][qQ](-.) *.[tT][aA][rR].[rR][zZ](-.) *.[tT][aA][rR].[lL][zZ][oO](-.) *.[tT][aA][rR].[lL][zZ](-.) *.[tT][aA][rR].[lL][rR][zZ](-.) *.[tT][xX][zZ](-.) *.[tT][bB][zZ]2(-.) *.[tT][zZ][sS][tT](-.) *.[tT][lL][zZ](-.) *.[tT][bB][zZ](-.)"' "$TMP/completion82.zsh" \
  || gagal "completion zsh tidak menyaring .tar/.tar.gz"
"$BIN" --completion fish > "$TMP/completion82.fish"
grep -qF '__fish_complete_suffix .tar' "$TMP/completion82.fish" \
  || gagal "completion fish tidak menyaring .tar/.tar.gz"
"$BIN" --man > "$TMP/man82.txt" || gagal "man .tar.gz gagal"
grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' "$TMP/man82.txt" \
  || gagal "man tidak menyebut .tar or .tar.gz"
grep -qF 'merged.tar.gz' "$TMP/man82.txt" \
  || gagal "man tidak memuat contoh .tar.gz"
grep -qF "hiji repo-a repo-b merged --archive merged.tar.gz --json" \
  "$AKAR/README.md" || gagal "README tidak memuat contoh --archive .tar.gz"
grep -qF "not proof of source origin or authenticity" "$AKAR/README.md" \
  || gagal "README tidak menyebut arsip bukan bukti asal"
grep -qF "gzip bytes are not promised identical" "$AKAR/README.md" \
  || gagal "README tidak menyebut byte gzip tidak dijanjikan identik"
[ "$("$BIN" --version)" = "hiji 0.87.0" ] || gagal "version bukan hiji 0.87.0"
cd "$TMP"



# 83. --archive <berkas.zip>: arsip zip pohon commit
# gabungan (run 29 Des 15.01, tim Zeus+Aegir+Ra,
# masukan Hephaestus/Artemis/Heimdall/Ran/Bestla/Jord/
# Sol/Fuxi/Sekhmet/Nuwa/Poseidon/Osiris): akhiran
# menentukan format tanpa flag/field JSON baru, isi
# zip cocok pohon HEAD, prefix, invalid, dry-run,
# export-ignore/subst, pohon kosong, gagal tengah
# bersih, git tanpa zip archive_format_unsupported.
mkdir -p "$TMP/repo-zip-a/sub" "$TMP/repo-zip-b"
cd "$TMP/repo-zip-a" && git init -q -b main
echo "isi zip A" > isi.txt
echo "bersarang zip A" > sub/bersarang.txt
printf '#!/bin/sh\necho jalan\n' > jalan.sh && chmod +x jalan.sh
ln -s isi.txt tautan
git add . && git commit -qm "commit zip a"
cd "$TMP/repo-zip-b" && git init -q -b main
echo "isi zip B" > isi.txt
git add . && git commit -qm "commit zip b"
cd "$TMP"
# sukses .zip: JSON path persis tanpa field format,
# isi zip cocok pohon HEAD dengan prefix bawaan,
# tanpa .git, symlink/executable dipertahankan
# sejauh format zip mengizinkan (Heimdall/Artemis)
"$BIN" "$TMP/repo-zip-a" "$TMP/repo-zip-b" "$TMP/hasil-zip83" \
  --archive "$TMP/arsip83.zip" --json > "$TMP/out83.json" \
  || gagal "gabung --archive .zip harusnya lolos"
grep -q "\"archive\":\"$TMP/arsip83.zip\"" "$TMP/out83.json" \
  || gagal "json archive .zip bukan path persis seperti diberikan"
grep -q 'archive_format' "$TMP/out83.json" \
  && gagal "json .zip tidak boleh punya field format arsip baru"
[ -f "$TMP/arsip83.zip" ] || gagal "berkas .zip tidak jadi"
git -C "$TMP/hasil-zip83" ls-tree -r --name-only HEAD \
  > "$TMP/pohon83.txt"
python3 - "$TMP/arsip83.zip" "$TMP/pohon83.txt" <<'PY83' \
  || gagal "isi .zip tidak cocok pohon HEAD"
import stat, sys, zipfile
z = zipfile.ZipFile(sys.argv[1])
assert z.testzip() is None, "zip rusak"
nama = z.namelist()
assert nama, "zip kosong"
assert all(n.startswith("hasil-zip83/") for n in nama), nama
assert not any(".git/" in n or n.startswith("/") or ".." in n.split("/")
               for n in nama), nama
pohon = {l.strip() for l in open(sys.argv[2]) if l.strip()}
berkas = {n[len("hasil-zip83/"):] for n in nama if not n.endswith("/")}
assert berkas == pohon, (berkas, pohon)
assert z.read("hasil-zip83/repo-zip-a/isi.txt") == b"isi zip A\n"
assert z.read("hasil-zip83/repo-zip-b/isi.txt") == b"isi zip B\n"
tautan = z.getinfo("hasil-zip83/repo-zip-a/tautan")
assert stat.S_ISLNK(tautan.external_attr >> 16), "tautan bukan symlink"
assert z.read(tautan) == b"isi.txt"
jalan = z.getinfo("hasil-zip83/repo-zip-a/jalan.sh")
assert (jalan.external_attr >> 16) & 0o111, "bit executable hilang"
PY83
# prefix kustom dan tanpa prefix, bentuk --archive=
"$BIN" "$TMP/repo-zip-a" "$TMP/repo-zip-b" "$TMP/hasil-zip83-prefix" \
  --archive="$TMP/arsip83-prefix.zip" --archive-prefix rilis/v1 \
  > "$TMP/out83prefix.txt" \
  || gagal "gabung .zip --archive-prefix kustom harusnya lolos"
python3 - "$TMP/arsip83-prefix.zip" <<'PY83' \
  || gagal "prefix kustom .zip tidak dipakai"
import sys, zipfile
nama = zipfile.ZipFile(sys.argv[1]).namelist()
assert "rilis/v1/repo-zip-a/isi.txt" in nama, nama
PY83
grep -q '(zip pohon commit gabungan' "$TMP/out83prefix.txt" \
  || gagal "ringkasan sukses .zip tidak menyebut zip"
"$BIN" "$TMP/repo-zip-a" "$TMP/repo-zip-b" "$TMP/hasil-zip83-tanpa" \
  --archive="$TMP/arsip83-tanpa.zip" --archive-prefix= > /dev/null \
  || gagal "gabung .zip --archive-prefix= harusnya lolos"
python3 - "$TMP/arsip83-tanpa.zip" <<'PY83' \
  || gagal "prefix kosong .zip harusnya tanpa folder pembungkus"
import sys, zipfile
nama = zipfile.ZipFile(sys.argv[1]).namelist()
assert "repo-zip-a/isi.txt" in nama, nama
PY83
# export-ignore/subst dihormati di dalam .zip (Heimdall)
mkdir -p "$TMP/repo-zip-c" && cd "$TMP/repo-zip-c" && git init -q -b main
printf 'rahasia export-ignore\nversi.txt export-subst\n' > .gitattributes
echo "jangan ikut arsip zip" > rahasia
printf 'commit $Format:%%H$\n' > versi.txt
git add . && git commit -qm "commit zip c"
cd "$TMP"
"$BIN" "$TMP/repo-zip-c" "$TMP/repo-zip-b" "$TMP/hasil-zip83-ekspor" \
  --archive "$TMP/arsip83-ekspor.zip" --archive-prefix= > /dev/null \
  || gagal "gabung .zip export-ignore/subst harusnya lolos"
OID83="$(git -C "$TMP/hasil-zip83-ekspor" rev-parse HEAD)"
python3 - "$TMP/arsip83-ekspor.zip" "$OID83" <<'PY83' \
  || gagal "export-ignore/subst .zip tidak dihormati"
import sys, zipfile
z = zipfile.ZipFile(sys.argv[1])
assert not any("rahasia" in n for n in z.namelist()), z.namelist()
assert z.read("repo-zip-c/versi.txt") == \
    ("commit %s\n" % sys.argv[2]).encode()
PY83
# pohon kosong dan export-ignore semua tetap sah
# (Nuwa): zip sah, kosong persis hanya entri prefix
for r83 in kosong-a kosong-b; do
  git init -q -b main "$TMP/repo-$r83"
  git -C "$TMP/repo-$r83" commit -q --allow-empty -m "kosong $r83"
done
"$BIN" "$TMP/repo-kosong-a" "$TMP/repo-kosong-b" "$TMP/hasil-zip83-kosong" \
  --archive "$TMP/arsip83-kosong.zip" --json > "$TMP/out83kosong.json" \
  || gagal "gabung pohon kosong --archive .zip harusnya lolos"
grep -q "\"archive\":\"$TMP/arsip83-kosong.zip\"" "$TMP/out83kosong.json" \
  || gagal "json .zip pohon kosong bukan path persis"
python3 - "$TMP/arsip83-kosong.zip" <<'PY83' \
  || gagal "zip pohon kosong harusnya hanya entri prefix"
import sys, zipfile
z = zipfile.ZipFile(sys.argv[1])
assert z.testzip() is None
assert z.namelist() == ["hasil-zip83-kosong/"], z.namelist()
PY83
for r83 in abaikan-a abaikan-b; do
  mkdir -p "$TMP/repo-$r83" && cd "$TMP/repo-$r83" && git init -q -b main
  printf '* export-ignore\n' > .gitattributes
  echo "terabaikan $r83" > isi.txt
  git add . && git commit -qm "abaikan $r83"
done
cd "$TMP"
"$BIN" "$TMP/repo-abaikan-a" "$TMP/repo-abaikan-b" \
  "$TMP/hasil-zip83-abaikan" --archive "$TMP/arsip83-abaikan.zip" \
  > /dev/null \
  || gagal "gabung export-ignore semua --archive .zip harusnya lolos"
python3 - "$TMP/arsip83-abaikan.zip" <<'PY83' \
  || gagal "zip export-ignore semua bocor berkas"
import sys, zipfile
z = zipfile.ZipFile(sys.argv[1])
assert z.testzip() is None
assert all(n.endswith("/") for n in z.namelist()), z.namelist()
assert not any("isi.txt" in n for n in z.namelist())
PY83
# dry-run: menyebut path + zip + prefix final, tidak
# membuat berkas maupun output; JSON path persis
"$BIN" "$TMP/repo-zip-a" "$TMP/repo-zip-b" "$TMP/hasil-zip83-dry" \
  --archive "$TMP/arsip83-dry.zip" --archive-prefix rilis/v1 \
  --dry-run > "$TMP/out83dry.txt" \
  || gagal "dry-run .zip harusnya lolos"
grep -q "archive: $TMP/arsip83-dry.zip" "$TMP/out83dry.txt" \
  || gagal "dry-run .zip tidak menyebut path arsip"
grep -q '(zip pohon commit gabungan' "$TMP/out83dry.txt" \
  || gagal "dry-run .zip tidak menyebut zip"
grep -q 'awalan folder rilis/v1/' "$TMP/out83dry.txt" \
  || gagal "dry-run .zip tidak menyebut prefix final"
[ ! -e "$TMP/arsip83-dry.zip" ] || gagal "dry-run .zip membuat berkas"
[ ! -e "$TMP/hasil-zip83-dry" ] || gagal "dry-run .zip membuat output"
"$BIN" "$TMP/repo-zip-a" "$TMP/repo-zip-b" "$TMP/hasil-zip83-dry" \
  --archive "arsip relatif83.zip" --dry-run --json > "$TMP/out83dry.json" \
  || gagal "dry-run .zip --json harusnya lolos"
grep -q '"archive":"arsip relatif83.zip"' "$TMP/out83dry.json" \
  || gagal "dry-run json .zip bukan path persis seperti diberikan"
[ ! -e "$TMP/arsip relatif83.zip" ] || gagal "dry-run json .zip membuat berkas"
# invalid: akhiran lain/nama kosong dan
# tujuan tidak sah, invalid_archive sebelum menulis
# (Hephaestus/Ran/Fuxi)
echo "sudah ada zip" > "$TMP/arsip83-sudah-ada.zip"
mkdir -p "$TMP/hasil-zip83-buruk"
arsip_buruk83() {
  "$BIN" "$TMP/repo-zip-a" "$TMP/repo-zip-b" "$TMP/hasil-zip83-buruk" \
    --json "$@" > "$TMP/out83buruk.json" 2>/dev/null \
    && gagal "arsip .zip tidak sah [$*] harusnya gagal"
  grep -q '"code":"invalid_archive"' "$TMP/out83buruk.json" \
    || gagal "arsip .zip tidak sah [$*] tidak berkode invalid_archive"
  [ -z "$(ls -A "$TMP/hasil-zip83-buruk")" ] \
    || gagal "arsip .zip tidak sah [$*] menulis output"
}
arsip_buruk83 --archive "$TMP/arsip83.zip.gz"
# .tgz sah sejak run 16.01, dites bagian 84
arsip_buruk83 --archive "$TMP/.zip"
arsip_buruk83 --archive "$TMP/arsip83.zip "
arsip_buruk83 --archive "$TMP/arsip83.zip."
arsip_buruk83 --archive "$TMP/arsip83-sudah-ada.zip"
ln -s "$TMP/tidak-ada-83.zip" "$TMP/arsip83-symlink.zip"
arsip_buruk83 --archive "$TMP/arsip83-symlink.zip"
arsip_buruk83 --archive "$TMP/induk-tidak-ada83/arsip.zip"
arsip_buruk83 --archive "$TMP/hasil-zip83-buruk/arsip.zip"
arsip_buruk83 --archive "$TMP/repo-zip-a/arsip.zip"
arsip_buruk83 --bundle "$TMP/sama83.zip" --archive "$TMP/sama83.zip"
arsip_buruk83 --archive "$TMP/arsip83-satu.zip" --archive "$TMP/arsip83-dua.zip"
arsip_buruk83 --archive "$TMP/arsip83-satu.tar" --archive "$TMP/arsip83-dua.zip"
[ "$(cat "$TMP/arsip83-sudah-ada.zip")" = "sudah ada zip" ] \
  || gagal "tujuan .zip yang sudah ada berubah"
# bareng --verify ditolak, tidak membuat berkas
"$BIN" --verify "$TMP/hasil-zip83" "$TMP/repo-zip-a" "$TMP/repo-zip-b" \
  --archive "$TMP/arsip83-verify.zip" --json > "$TMP/out83verify.json" 2>/dev/null \
  && gagal "--verify --archive .zip harusnya ditolak"
grep -q '"code":"invalid_archive"' "$TMP/out83verify.json" \
  || gagal "--verify --archive .zip tidak berkode invalid_archive"
[ ! -e "$TMP/arsip83-verify.zip" ] || gagal "--verify --archive .zip membuat berkas"
# gagal di tengah penulisan .zip: archive_failed,
# arsip parsial terhapus, output bersih, pengulangan
# perintah yang sama berhasil (Jord). Shim git di
# PATH gagal khusus archive zip sesudah menulis
# parsial; perintah git lain diteruskan ke git asli.
mkdir -p "$TMP/bin83-gagal" "$TMP/bin83-tanpa-zip"
GIT_ASLI83="$(command -v git)"
cat > "$TMP/bin83-gagal/git" <<SHIM83
#!/bin/sh
if [ "\$1" = archive ] && [ "\$2" = "--format=zip" ]; then
  printf 'parsial'
  echo "shim gagal di tengah archive" >&2
  exit 1
fi
exec "$GIT_ASLI83" "\$@"
SHIM83
chmod +x "$TMP/bin83-gagal/git"
PATH="$TMP/bin83-gagal:$PATH" "$BIN" "$TMP/repo-zip-a" "$TMP/repo-zip-b" \
  "$TMP/hasil-zip83-gagal" --archive "$TMP/arsip83-gagal.zip" \
  --json > "$TMP/out83gagal.json" 2>/dev/null \
  && gagal ".zip gagal tengah harusnya gagal"
grep -q '"code":"archive_failed"' "$TMP/out83gagal.json" \
  || gagal "gagal tengah .zip tidak berkode archive_failed"
[ ! -e "$TMP/arsip83-gagal.zip" ] \
  || gagal "arsip .zip parsial tertinggal sesudah archive_failed"
[ ! -e "$TMP/hasil-zip83-gagal" ] \
  || gagal "output tertinggal sesudah archive_failed .zip"
"$BIN" "$TMP/repo-zip-a" "$TMP/repo-zip-b" \
  "$TMP/hasil-zip83-gagal" --archive "$TMP/arsip83-gagal.zip" \
  > /dev/null \
  || gagal "pengulangan sesudah archive_failed .zip harusnya lolos"
# git tanpa dukungan zip (Artemis): gagal jelas
# archive_format_unsupported sebelum berkas dibuat,
# tidak diam-diam jatuh ke tar/tar.gz
cat > "$TMP/bin83-tanpa-zip/git" <<SHIM83
#!/bin/sh
if [ "\$1" = archive ] && [ "\$2" = "--list" ]; then
  printf 'tar\ntar.gz\n'
  exit 0
fi
exec "$GIT_ASLI83" "\$@"
SHIM83
chmod +x "$TMP/bin83-tanpa-zip/git"
PATH="$TMP/bin83-tanpa-zip:$PATH" "$BIN" "$TMP/repo-zip-a" "$TMP/repo-zip-b" \
  "$TMP/hasil-zip83-tanpa-zip" --archive "$TMP/arsip83-tanpa-zip.zip" \
  --json > "$TMP/out83tanpazip.json" 2>/dev/null \
  && gagal ".zip tanpa dukungan git harusnya gagal"
grep -q '"code":"archive_format_unsupported"' "$TMP/out83tanpazip.json" \
  || gagal "tanpa dukungan zip tidak berkode archive_format_unsupported"
[ ! -e "$TMP/arsip83-tanpa-zip.zip" ] \
  || gagal "berkas tertinggal sesudah archive_format_unsupported .zip"
[ ! -e "$TMP/hasil-zip83-tanpa-zip" ] \
  || gagal "output tertinggal sesudah archive_format_unsupported .zip"
# paritas permukaan: help, completion, man, README,
# contoh CI menyebut .zip serentak (Sol/Sekhmet)
"$BIN" --help > "$TMP/help83.txt" || gagal "help .zip gagal"
grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' "$TMP/help83.txt" \
  || gagal "help tidak menyebut keenam akhiran arsip"
grep -qF 'archive_format_unsupported' "$TMP/help83.txt" \
  || gagal "help .zip tidak menyebut archive_format_unsupported"
for shell83 in zsh fish; do
  "$BIN" --completion "$shell83" > "$TMP/completion83.txt" \
    || gagal "completion $shell83 .zip gagal"
  grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' "$TMP/completion83.txt" \
    || gagal "completion $shell83 tidak menyebut keenam akhiran arsip"
done
"$BIN" --completion bash > "$TMP/completion83.bash"
grep -qF '*.[tT][aA][rR]|*.[tT][aA][rR].[gG][zZ]|*.[tT][gG][zZ]|*.[zZ][iI][pP]|*.[tT][aA][rR].[xX][zZ]|*.[tT][aA][rR].[zZ][sS][tT]' "$TMP/completion83.bash" \
  || gagal "completion bash tidak menyaring .zip"
mkdir -p "$TMP/comp83/sub"
touch "$TMP/comp83/a.tar" "$TMP/comp83/b.tar.gz" \
  "$TMP/comp83/c.tgz" "$TMP/comp83/d.zip"
( cd "$TMP/comp83" && bash -c '
    source "$1"
    COMP_WORDS=(hiji --archive ""); COMP_CWORD=2; _hiji
    printf "%s\n" "${COMPREPLY[@]}"
  ' _ "$TMP/completion83.bash" > "$TMP/comp83-hasil.txt" ) \
  || gagal "completion bash --archive .zip tidak jalan"
grep -qx 'd.zip' "$TMP/comp83-hasil.txt" \
  || gagal "completion bash tidak menyarankan d.zip"
grep -qx 'c.tgz' "$TMP/comp83-hasil.txt" \
  || gagal "completion bash tidak menyarankan c.tgz"
"$BIN" --completion zsh > "$TMP/completion83.zsh"
grep -qF '_files -g "*.[tT][aA][rR](-.) *.[tT][aA][rR].[gG][zZ](-.) *.[tT][gG][zZ](-.) *.[zZ][iI][pP](-.) *.[tT][aA][rR].[xX][zZ](-.) *.[tT][aA][rR].[zZ][sS][tT](-.) *.[tT][aA][rR].[bB][zZ]2(-.) *.[tT][aA][rR].[lL][zZ]4(-.) *.[tT][aA][rR].[bB][rR](-.) *.[tT][aA][rR].[lL][zZ][mM][aA](-.) *.[tT][aA][rR].7[zZ](-.) *.[tT][aA][rR].[zZ][pP][aA][qQ](-.) *.[tT][aA][rR].[rR][zZ](-.) *.[tT][aA][rR].[lL][zZ][oO](-.) *.[tT][aA][rR].[lL][zZ](-.) *.[tT][aA][rR].[lL][rR][zZ](-.) *.[tT][xX][zZ](-.) *.[tT][bB][zZ]2(-.) *.[tT][zZ][sS][tT](-.) *.[tT][lL][zZ](-.) *.[tT][bB][zZ](-.)"' "$TMP/completion83.zsh" \
  || gagal "completion zsh tidak menyaring .zip"
"$BIN" --completion fish > "$TMP/completion83.fish"
grep -qF '__fish_complete_suffix .tar' "$TMP/completion83.fish" \
  || gagal "completion fish tidak menyaring .zip"
"$BIN" --man > "$TMP/man83.txt" || gagal "man .zip gagal"
grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' "$TMP/man83.txt" \
  || gagal "man tidak menyebut keenam akhiran arsip"
grep -qF 'merged.zip' "$TMP/man83.txt" \
  || gagal "man tidak memuat contoh .zip"
grep -qF "hiji --output hasil-gabungan --archive hasil-gabungan.zip repo-a repo-b" \
  "$AKAR/README.md" || gagal "README tidak memuat contoh --archive .zip"
grep -qF "does not prove where its contents came from" "$AKAR/README.md" \
  || gagal "README tidak menyebut zip bukan bukti asal"
grep -qF "not encrypted" "$AKAR/README.md" \
  || gagal "README tidak menyebut arsip tidak terenkripsi"
grep -qF "zip bytes are likewise not" "$AKAR/README.md" \
  || gagal "README tidak menyebut byte zip tidak dijanjikan identik"
grep -qF 'merged.Tar.Gz' "$AKAR/examples/ci.sh" \
  || gagal "contoh CI tidak menyebut merged.Tar.Gz"
[ "$("$BIN" --version)" = "hiji 0.87.0" ] || gagal "version bukan hiji 0.87.0"
cd "$TMP"

# 84. --archive <berkas.tgz>: alias pendek tar+gzip
# yang sama (run 29 Des 16.01, tim Zeus+Aegir+Ra,
# masukan Kratos/Wukong/Thoth/Ares/Varuna/Nanna/Gna/
# Set/Tefnut/Isis/Mani): akhiran menentukan format
# tanpa flag/field JSON baru, isi .tgz sama pohon
# dengan .tar.gz, prefix, export-ignore/subst,
# invalid, dry-run, gagal tengah bersih, git tanpa
# tgz archive_format_unsupported tanpa jatuh ke
# tar/tar.gz. Byte .tgz tidak dijanjikan sama antar
# jalan: alias pendek, bukan format baru.
mkdir -p "$TMP/repo-tgz-a/sub" "$TMP/repo-tgz-b"
cd "$TMP/repo-tgz-a" && git init -q -b main
echo "isi tgz A" > isi.txt
echo "bersarang tgz A" > sub/bersarang.txt
printf '#!/bin/sh\necho jalan\n' > jalan.sh && chmod +x jalan.sh
ln -s isi.txt tautan
git add . && git commit -qm "commit tgz a"
cd "$TMP/repo-tgz-b" && git init -q -b main
echo "isi tgz B" > isi.txt
git add . && git commit -qm "commit tgz b"
cd "$TMP"
# sukses .tgz: JSON path persis tanpa field format,
# isi cocok pohon HEAD dengan prefix bawaan, tanpa
# .git, symlink/executable dipertahankan (Tefnut)
"$BIN" "$TMP/repo-tgz-a" "$TMP/repo-tgz-b" "$TMP/hasil-tgz84" \
  --archive "$TMP/arsip84.tgz" --json > "$TMP/out84.json" \
  || gagal "gabung --archive .tgz harusnya lolos"
grep -q "\"archive\":\"$TMP/arsip84.tgz\"" "$TMP/out84.json" \
  || gagal "json archive .tgz bukan path persis seperti diberikan"
grep -q 'archive_format' "$TMP/out84.json" \
  && gagal "json .tgz tidak boleh punya field format arsip baru"
[ -f "$TMP/arsip84.tgz" ] || gagal "berkas .tgz tidak jadi"
git -C "$TMP/hasil-tgz84" ls-tree -r --name-only HEAD \
  > "$TMP/pohon84.txt"
python3 - "$TMP/arsip84.tgz" "$TMP/pohon84.txt" <<'PY84' \
  || gagal "isi .tgz tidak cocok pohon HEAD"
import sys, tarfile
with open(sys.argv[1], "rb") as f:
    assert f.read(2) == b"\x1f\x8b", "bukan gzip"
tf = tarfile.open(sys.argv[1], "r:gz")
anggota = tf.getmembers()
nama = [m.name for m in anggota]
assert nama, "tgz kosong"
assert all(n == "hasil-tgz84" or n.startswith("hasil-tgz84/")
           for n in nama), nama
assert not any(".git/" in n or n.startswith("/")
               or ".." in n.split("/") for n in nama), nama
pohon = {l.strip() for l in open(sys.argv[2]) if l.strip()}
berkas = {m.name[len("hasil-tgz84/"):] for m in anggota
          if m.isfile() or m.issym()}
assert berkas == pohon, (berkas, pohon)
isi = {m.name: tf.extractfile(m).read()
       for m in anggota if m.isfile()}
assert isi["hasil-tgz84/repo-tgz-a/isi.txt"] == b"isi tgz A\n"
assert isi["hasil-tgz84/repo-tgz-b/isi.txt"] == b"isi tgz B\n"
tautan = tf.getmember("hasil-tgz84/repo-tgz-a/tautan")
assert tautan.issym() and tautan.linkname == "isi.txt", tautan
jalan = tf.getmember("hasil-tgz84/repo-tgz-a/jalan.sh")
assert jalan.mode & 0o111, "bit executable hilang"
PY84
# isi .tgz sama pohon dengan .tar.gz (Nanna): sumber
# dan prefix kustom sama, daftar entri dan isi tiap
# berkas identik; bentuk --archive= ikut dites
"$BIN" "$TMP/repo-tgz-a" "$TMP/repo-tgz-b" "$TMP/hasil-tgz84-pasangan" \
  --archive="$TMP/arsip84-pasangan.tgz" --archive-prefix rilis/v1 \
  > "$TMP/out84pasangan.txt" \
  || gagal "gabung .tgz --archive-prefix kustom harusnya lolos"
grep -q '(tar+gzip pohon commit gabungan' "$TMP/out84pasangan.txt" \
  || gagal "ringkasan sukses .tgz tidak menyebut tar+gzip"
"$BIN" "$TMP/repo-tgz-a" "$TMP/repo-tgz-b" "$TMP/hasil-gz84-pasangan" \
  --archive="$TMP/arsip84-pasangan.tar.gz" --archive-prefix rilis/v1 \
  > /dev/null \
  || gagal "gabung .tar.gz pasangan .tgz harusnya lolos"
python3 - "$TMP/arsip84-pasangan.tgz" \
  "$TMP/arsip84-pasangan.tar.gz" <<'PY84' \
  || gagal "isi .tgz tidak sama pohon dengan .tar.gz"
import sys, tarfile
def isi(path):
    tf = tarfile.open(path, "r:gz")
    return {m.name: (tf.extractfile(m).read() if m.isfile()
                     else None)
            for m in tf.getmembers()}
tgz, targz = isi(sys.argv[1]), isi(sys.argv[2])
assert "rilis/v1/repo-tgz-a/isi.txt" in tgz, sorted(tgz)
assert tgz == targz, (sorted(tgz), sorted(targz))
PY84
# tanpa prefix, --archive-prefix=
"$BIN" "$TMP/repo-tgz-a" "$TMP/repo-tgz-b" "$TMP/hasil-tgz84-tanpa" \
  --archive="$TMP/arsip84-tanpa.tgz" --archive-prefix= > /dev/null \
  || gagal "gabung .tgz --archive-prefix= harusnya lolos"
tar -tzf "$TMP/arsip84-tanpa.tgz" > "$TMP/daftar84tanpa.txt"
grep -qx 'repo-tgz-a/isi.txt' "$TMP/daftar84tanpa.txt" \
  || gagal "prefix kosong .tgz harusnya tanpa folder pembungkus"
# export-ignore/subst dihormati di dalam .tgz (Nanna)
mkdir -p "$TMP/repo-tgz-c" && cd "$TMP/repo-tgz-c" && git init -q -b main
printf 'rahasia export-ignore\nversi.txt export-subst\n' > .gitattributes
echo "jangan ikut arsip tgz" > rahasia
printf 'commit $Format:%%H$\n' > versi.txt
git add . && git commit -qm "commit tgz c"
cd "$TMP"
"$BIN" "$TMP/repo-tgz-c" "$TMP/repo-tgz-b" "$TMP/hasil-tgz84-ekspor" \
  --archive "$TMP/arsip84-ekspor.tgz" --archive-prefix= > /dev/null \
  || gagal "gabung .tgz export-ignore/subst harusnya lolos"
tar -tzf "$TMP/arsip84-ekspor.tgz" > "$TMP/daftar84ekspor.txt"
grep -q 'rahasia' "$TMP/daftar84ekspor.txt" \
  && gagal "berkas export-ignore ikut .tgz"
mkdir -p "$TMP/ekstrak84ekspor" \
  && tar -xzf "$TMP/arsip84-ekspor.tgz" -C "$TMP/ekstrak84ekspor"
OID84="$(git -C "$TMP/hasil-tgz84-ekspor" rev-parse HEAD)"
grep -q "commit $OID84" "$TMP/ekstrak84ekspor/repo-tgz-c/versi.txt" \
  || gagal "export-subst .tgz tidak diganti OID commit gabungan"
# dry-run: menyebut path + tar+gzip + prefix final,
# tidak membuat berkas maupun output; JSON path
# persis, cukup nama berkasnya (Gna/Set)
"$BIN" "$TMP/repo-tgz-a" "$TMP/repo-tgz-b" "$TMP/hasil-tgz84-dry" \
  --archive "$TMP/arsip84-dry.tgz" --archive-prefix rilis/v1 \
  --dry-run > "$TMP/out84dry.txt" \
  || gagal "dry-run .tgz harusnya lolos"
grep -q "archive: $TMP/arsip84-dry.tgz" "$TMP/out84dry.txt" \
  || gagal "dry-run .tgz tidak menyebut path arsip"
grep -q '(tar+gzip pohon commit gabungan' "$TMP/out84dry.txt" \
  || gagal "dry-run .tgz tidak menyebut tar+gzip"
grep -q 'awalan folder rilis/v1/' "$TMP/out84dry.txt" \
  || gagal "dry-run .tgz tidak menyebut prefix final"
[ ! -e "$TMP/arsip84-dry.tgz" ] || gagal "dry-run .tgz membuat berkas"
[ ! -e "$TMP/hasil-tgz84-dry" ] || gagal "dry-run .tgz membuat output"
"$BIN" "$TMP/repo-tgz-a" "$TMP/repo-tgz-b" "$TMP/hasil-tgz84-dry" \
  --archive "arsip relatif84.tgz" --dry-run --json > "$TMP/out84dry.json" \
  || gagal "dry-run .tgz --json harusnya lolos"
grep -q '"archive":"arsip relatif84.tgz"' "$TMP/out84dry.json" \
  || gagal "dry-run json .tgz bukan path persis seperti diberikan"
[ ! -e "$TMP/arsip relatif84.tgz" ] \
  || gagal "dry-run json .tgz membuat berkas"
# invalid: nama dasar kosong, akhiran
# ganda, dan tujuan tidak sah, invalid_archive
# sebelum menulis (Kratos/Isis/Gna/Set)
echo "sudah ada tgz" > "$TMP/arsip84-sudah-ada.tgz"
mkdir -p "$TMP/hasil-tgz84-buruk"
arsip_buruk84() {
  "$BIN" "$TMP/repo-tgz-a" "$TMP/repo-tgz-b" "$TMP/hasil-tgz84-buruk" \
    --json "$@" > "$TMP/out84buruk.json" 2>/dev/null \
    && gagal "arsip .tgz tidak sah [$*] harusnya gagal"
  grep -q '"code":"invalid_archive"' "$TMP/out84buruk.json" \
    || gagal "arsip .tgz tidak sah [$*] tidak berkode invalid_archive"
  [ -z "$(ls -A "$TMP/hasil-tgz84-buruk")" ] \
    || gagal "arsip .tgz tidak sah [$*] menulis output"
}
arsip_buruk84 --archive "$TMP/.tgz"
arsip_buruk84 --archive "$TMP/arsip84.tar.tgz"
arsip_buruk84 --archive "$TMP/arsip84.tgz.zip"
arsip_buruk84 --archive "$TMP/arsip84.tgz "
arsip_buruk84 --archive "$TMP/arsip84.tgz."
arsip_buruk84 --archive "$TMP/arsip84-sudah-ada.tgz"
ln -s "$TMP/tidak-ada-84.tgz" "$TMP/arsip84-symlink.tgz"
arsip_buruk84 --archive "$TMP/arsip84-symlink.tgz"
arsip_buruk84 --archive "$TMP/induk-tidak-ada84/arsip.tgz"
arsip_buruk84 --archive "$TMP/hasil-tgz84-buruk/arsip.tgz"
arsip_buruk84 --archive "$TMP/repo-tgz-a/arsip.tgz"
arsip_buruk84 --bundle "$TMP/sama84.tgz" --archive "$TMP/sama84.tgz"
arsip_buruk84 --archive "$TMP/arsip84-satu.tgz" --archive "$TMP/arsip84-dua.tgz"
arsip_buruk84 --archive "$TMP/arsip84-satu.tar" --archive "$TMP/arsip84-dua.tgz"
[ "$(cat "$TMP/arsip84-sudah-ada.tgz")" = "sudah ada tgz" ] \
  || gagal "tujuan .tgz yang sudah ada berubah"
# bareng --verify ditolak, tidak membuat berkas
"$BIN" --verify "$TMP/hasil-tgz84" "$TMP/repo-tgz-a" "$TMP/repo-tgz-b" \
  --archive "$TMP/arsip84-verify.tgz" --json > "$TMP/out84verify.json" 2>/dev/null \
  && gagal "--verify --archive .tgz harusnya ditolak"
grep -q '"code":"invalid_archive"' "$TMP/out84verify.json" \
  || gagal "--verify --archive .tgz tidak berkode invalid_archive"
[ ! -e "$TMP/arsip84-verify.tgz" ] \
  || gagal "--verify --archive .tgz membuat berkas"
# gagal di tengah penulisan .tgz: archive_failed,
# arsip parsial terhapus, output bersih, pengulangan
# perintah yang sama berhasil. Shim git di PATH
# gagal khusus archive tgz sesudah menulis parsial;
# perintah git lain diteruskan ke git asli.
mkdir -p "$TMP/bin84-gagal" "$TMP/bin84-tanpa-tgz"
GIT_ASLI84="$(command -v git)"
cat > "$TMP/bin84-gagal/git" <<SHIM84
#!/bin/sh
if [ "\$1" = archive ] && [ "\$2" = "--format=tgz" ]; then
  printf 'parsial'
  echo "shim gagal di tengah archive" >&2
  exit 1
fi
exec "$GIT_ASLI84" "\$@"
SHIM84
chmod +x "$TMP/bin84-gagal/git"
PATH="$TMP/bin84-gagal:$PATH" "$BIN" "$TMP/repo-tgz-a" "$TMP/repo-tgz-b" \
  "$TMP/hasil-tgz84-gagal" --archive "$TMP/arsip84-gagal.tgz" \
  --json > "$TMP/out84gagal.json" 2>/dev/null \
  && gagal ".tgz gagal tengah harusnya gagal"
grep -q '"code":"archive_failed"' "$TMP/out84gagal.json" \
  || gagal "gagal tengah .tgz tidak berkode archive_failed"
[ ! -e "$TMP/arsip84-gagal.tgz" ] \
  || gagal "arsip .tgz parsial tertinggal sesudah archive_failed"
[ ! -e "$TMP/hasil-tgz84-gagal" ] \
  || gagal "output tertinggal sesudah archive_failed .tgz"
"$BIN" "$TMP/repo-tgz-a" "$TMP/repo-tgz-b" \
  "$TMP/hasil-tgz84-gagal" --archive "$TMP/arsip84-gagal.tgz" \
  > /dev/null \
  || gagal "pengulangan sesudah archive_failed .tgz harusnya lolos"
# git tanpa dukungan tgz (Wukong): gagal jelas
# archive_format_unsupported sebelum berkas dibuat,
# tidak diam-diam jatuh ke tar polos atau tar.gz
# walau keduanya didukung git shim ini
cat > "$TMP/bin84-tanpa-tgz/git" <<SHIM84
#!/bin/sh
if [ "\$1" = archive ] && [ "\$2" = "--list" ]; then
  printf 'tar\ntar.gz\nzip\n'
  exit 0
fi
exec "$GIT_ASLI84" "\$@"
SHIM84
chmod +x "$TMP/bin84-tanpa-tgz/git"
PATH="$TMP/bin84-tanpa-tgz:$PATH" "$BIN" "$TMP/repo-tgz-a" "$TMP/repo-tgz-b" \
  "$TMP/hasil-tgz84-tanpa-tgz" --archive "$TMP/arsip84-tanpa-tgz.tgz" \
  --json > "$TMP/out84tanpatgz.json" 2>/dev/null \
  && gagal ".tgz tanpa dukungan git harusnya gagal"
grep -q '"code":"archive_format_unsupported"' "$TMP/out84tanpatgz.json" \
  || gagal "tanpa dukungan tgz tidak berkode archive_format_unsupported"
[ ! -e "$TMP/arsip84-tanpa-tgz.tgz" ] \
  || gagal "berkas tertinggal sesudah archive_format_unsupported .tgz"
[ ! -e "$TMP/hasil-tgz84-tanpa-tgz" ] \
  || gagal "output tertinggal sesudah archive_format_unsupported .tgz"
# paritas permukaan: help, completion, man, README,
# contoh CI menyebut keenam akhiran .tar, .tar.gz,
# .tgz, .zip serentak (Thoth)
"$BIN" --help > "$TMP/help84.txt" || gagal "help .tgz gagal"
grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' "$TMP/help84.txt" \
  || gagal "help tidak menyebut keenam akhiran arsip"
grep -qF 'archive_format_unsupported' "$TMP/help84.txt" \
  || gagal "help .tgz tidak menyebut archive_format_unsupported"
for shell84 in zsh fish; do
  "$BIN" --completion "$shell84" > "$TMP/completion84.txt" \
    || gagal "completion $shell84 .tgz gagal"
  grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' "$TMP/completion84.txt" \
    || gagal "completion $shell84 tidak menyebut keenam akhiran"
done
"$BIN" --completion bash > "$TMP/completion84.bash"
grep -qF '*.[tT][aA][rR]|*.[tT][aA][rR].[gG][zZ]|*.[tT][gG][zZ]|*.[zZ][iI][pP]|*.[tT][aA][rR].[xX][zZ]|*.[tT][aA][rR].[zZ][sS][tT]' "$TMP/completion84.bash" \
  || gagal "completion bash tidak menyaring .tgz"
mkdir -p "$TMP/comp84/sub"
touch "$TMP/comp84/a.tar" "$TMP/comp84/b.tar.gz" \
  "$TMP/comp84/c.tgz" "$TMP/comp84/d.zip" "$TMP/comp84/e.TGZ"
( cd "$TMP/comp84" && bash -c '
    source "$1"
    COMP_WORDS=(hiji --archive ""); COMP_CWORD=2; _hiji
    printf "%s\n" "${COMPREPLY[@]}"
  ' _ "$TMP/completion84.bash" > "$TMP/comp84-hasil.txt" ) \
  || gagal "completion bash --archive .tgz tidak jalan"
grep -qx 'c.tgz' "$TMP/comp84-hasil.txt" \
  || gagal "completion bash tidak menyarankan c.tgz"
grep -qx 'd.zip' "$TMP/comp84-hasil.txt" \
  || gagal "completion bash tidak menyarankan d.zip"
grep -qx 'e.TGZ' "$TMP/comp84-hasil.txt" \
  || gagal "completion bash tidak menyarankan e.TGZ"
"$BIN" --completion zsh > "$TMP/completion84.zsh"
grep -qF '_files -g "*.[tT][aA][rR](-.) *.[tT][aA][rR].[gG][zZ](-.) *.[tT][gG][zZ](-.) *.[zZ][iI][pP](-.) *.[tT][aA][rR].[xX][zZ](-.) *.[tT][aA][rR].[zZ][sS][tT](-.) *.[tT][aA][rR].[bB][zZ]2(-.) *.[tT][aA][rR].[lL][zZ]4(-.) *.[tT][aA][rR].[bB][rR](-.) *.[tT][aA][rR].[lL][zZ][mM][aA](-.) *.[tT][aA][rR].7[zZ](-.) *.[tT][aA][rR].[zZ][pP][aA][qQ](-.) *.[tT][aA][rR].[rR][zZ](-.) *.[tT][aA][rR].[lL][zZ][oO](-.) *.[tT][aA][rR].[lL][zZ](-.) *.[tT][aA][rR].[lL][rR][zZ](-.) *.[tT][xX][zZ](-.) *.[tT][bB][zZ]2(-.) *.[tT][zZ][sS][tT](-.) *.[tT][lL][zZ](-.) *.[tT][bB][zZ](-.)"' \
  "$TMP/completion84.zsh" \
  || gagal "completion zsh tidak menyaring .tgz"
"$BIN" --completion fish > "$TMP/completion84.fish"
grep -qF '__fish_complete_suffix .tar' \
  "$TMP/completion84.fish" \
  || gagal "completion fish tidak menyaring .tgz"
"$BIN" --man > "$TMP/man84.txt" || gagal "man .tgz gagal"
grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' "$TMP/man84.txt" \
  || gagal "man tidak menyebut keenam akhiran arsip"
grep -qF 'merged.tgz' "$TMP/man84.txt" \
  || gagal "man tidak memuat contoh .tgz"
grep -qF "hiji repo-a repo-b merged --archive merged.tgz --json" \
  "$AKAR/README.md" || gagal "README tidak memuat contoh --archive .tgz"
grep -qF "an alias, not a different format" "$AKAR/README.md" \
  || gagal "README tidak menyebut .tgz alias bukan format baru"
grep -qF ".tbz, in" "$AKAR/examples/ci.sh" \
  || gagal "contoh CI tidak menyebut keenam akhiran arsip"

# 85. --stat: isi pohon gabungan lawan pohon kosong, total +
# per folder sumber, biner berkas tanpa baris, JSON stat
# objek/null, dry-run rencana stat null tanpa menulis,
# berulang/bernilai ditolak invalid_stat, --quiet
# tetap menampilkan baris stat, paritas help/completion/man/
# README/contoh CI.
grep -q -- "--stat" "$TMP/help.txt" || gagal "help tidak menyebut --stat"
mkdir -p "$TMP/stat-a" "$TMP/stat-b"
( cd "$TMP/stat-a" && git init -q -b main \
  && printf 'satu\ndua\ntiga\n' > a.txt && printf 'x\0y\0z' > bin.dat \
  && git add -A && git commit -qm "stat a" )
( cd "$TMP/stat-b" && git init -q -b main \
  && printf 'halo\n' > b.txt && git add -A && git commit -qm "stat b" )
"$BIN" "$TMP/stat-a" "$TMP/stat-b" "$TMP/hasil-stat" --stat --json \
  > "$TMP/out85.json" || gagal "gabung --stat gagal"
python3 - "$TMP/out85.json" <<'PYEOF' || gagal "JSON stat salah"
import json,sys
d=json.load(open(sys.argv[1]))
assert d["stat"]["basis"]=="empty_tree", d["stat"]
assert d["stat"]["total"]=={"files":3,"insertions":4,"deletions":0,"binary_files":1}, d["stat"]
assert d["stat"]["per_source"][0]=={"folder":"stat-a","files":2,"insertions":3,"deletions":0,"binary_files":1}
assert d["stat"]["per_source"][1]=={"folder":"stat-b","files":1,"insertions":1,"deletions":0,"binary_files":0}
assert d["stat"]["warnings"]==[]
PYEOF
"$BIN" "$TMP/stat-a" "$TMP/stat-b" "$TMP/hasil-stat-teks" --stat \
  > "$TMP/out85.txt" || gagal "gabung --stat teks gagal"
grep -qF "stat: 3 berkas, +4/-0 baris, 1 biner" "$TMP/out85.txt" \
  || gagal "teks stat total salah"
grep -qF "stat: stat-a/ 2 berkas, +3/-0 baris, 1 biner" "$TMP/out85.txt" \
  || gagal "teks stat per folder salah"
"$BIN" "$TMP/stat-a" "$TMP/stat-b" "$TMP/hasil-stat-quiet" --stat --quiet \
  > "$TMP/out85q.txt" || gagal "gabung --stat --quiet gagal"
grep -qF "stat: 3 berkas" "$TMP/out85q.txt" \
  || gagal "--quiet menekan baris stat"
grep -q "beres" "$TMP/out85q.txt" && gagal "--quiet --stat masih mencetak ringkasan"
"$BIN" "$TMP/stat-a" "$TMP/stat-b" "$TMP/hasil-stat-tanpa" --json \
  > "$TMP/out85n.json" || gagal "gabung tanpa --stat gagal"
python3 - "$TMP/out85n.json" <<'PYEOF' || gagal "JSON tanpa --stat bukan stat null"
import json,sys
assert json.load(open(sys.argv[1]))["stat"] is None
PYEOF
"$BIN" "$TMP/stat-a" "$TMP/stat-b" "$TMP/hasil-stat-dry" --dry-run --stat --json \
  > "$TMP/out85d.json" || gagal "dry-run --stat gagal"
[ ! -e "$TMP/hasil-stat-dry" ] || gagal "dry-run --stat menulis output"
python3 - "$TMP/out85d.json" <<'PYEOF' || gagal "JSON dry-run stat bukan null"
import json,sys
d=json.load(open(sys.argv[1]))
assert d["dry_run"] is True and d["stat"] is None
PYEOF
"$BIN" "$TMP/stat-a" "$TMP/stat-b" "$TMP/hasil-stat-dry2" --dry-run --stat \
  > "$TMP/out85d.txt" || gagal "dry-run --stat teks gagal"
grep -qF "stat: planned" "$TMP/out85d.txt" \
  || gagal "teks dry-run tidak menyebut rencana stat"
"$BIN" "$TMP/stat-a" "$TMP/stat-b" "$TMP/hasil-stat-dobel" --stat --stat --json \
  > "$TMP/out85x.json" && gagal "--stat berulang harusnya ditolak"
grep -qF '"code":"invalid_stat"' "$TMP/out85x.json" \
  || gagal "--stat berulang bukan invalid_stat"
[ ! -e "$TMP/hasil-stat-dobel" ] || gagal "--stat berulang menulis output"
"$BIN" "$TMP/stat-a" "$TMP/stat-b" "$TMP/hasil-stat-nilai" --stat=ya --json \
  > "$TMP/out85y.json" && gagal "--stat=ya harusnya ditolak"
grep -qF '"code":"invalid_stat"' "$TMP/out85y.json" \
  || gagal "--stat=ya bukan invalid_stat"
for shell in bash zsh fish; do
  "$BIN" --completion $shell > "$TMP/completion85.$shell" \
    || gagal "completion $shell --stat gagal"
  grep -q -- "--stat" "$TMP/completion85.$shell" \
    || gagal "completion $shell tidak menyebut --stat"
done
"$BIN" --man > "$TMP/man85.txt" || gagal "man --stat gagal"
grep -qF -- '\-\-stat' "$TMP/man85.txt" || gagal "man tidak menyebut --stat"
grep -qF "hiji repo-a repo-b merged --stat --json" "$AKAR/README.md" \
  || gagal "README tidak memuat contoh --stat"
grep -qF "against the empty tree" "$AKAR/README.md" \
  || gagal "README tidak menyebut basis pohon kosong --stat"
grep -qF -- "--stat" "$AKAR/examples/ci.sh" \
  || gagal "contoh CI tidak menyebut --stat"


# 86. --verify --stat: satu jalan CI bukti gabungan +
# ringkasan pohon yang sama (basis empty_tree, total + per
# folder urutan sumber, angka sama mode gabung), vonis teks
# paling atas stat paling bawah, tanpa flag stat null,
# verify gagal stat tetap tampil exit tetap gagal, pohon
# tak terbaca stat null, gagal hitung kegagalan berkode
# exit 1 vonis dipertahankan (kontrak 0.56.0, rincian
# bagian 87), hasil lama tanpa trailer disebut
# head_unproven, pohon kosong nol sah, berulang/bernilai
# invalid_stat, dry-run/archive/bundle ditolak kodenya,
# paritas help/man/completion/README/contoh CI.
"$BIN" --verify "$TMP/hasil-stat" "$TMP/stat-a" "$TMP/stat-b" --stat \
  > "$TMP/out86.txt" || gagal "--verify --stat teks gagal"
head -1 "$TMP/out86.txt" | grep -q "^verify lolos" \
  || gagal "vonis verify --stat bukan baris pertama"
grep -qF "stat: 3 berkas, +4/-0 baris, 1 biner (basis empty_tree" "$TMP/out86.txt" \
  || gagal "teks verify --stat total/basis salah"
grep -qF "stat: stat-a/ 2 berkas, +3/-0 baris, 1 biner" "$TMP/out86.txt" \
  || gagal "teks verify --stat per folder salah"
tail -1 "$TMP/out86.txt" | grep -qF "stat: stat-b/" \
  || gagal "stat verify bukan paling bawah"
"$BIN" --stat --verify "$TMP/hasil-stat" "$TMP/stat-a" "$TMP/stat-b" --json \
  > "$TMP/out86.json" || gagal "--stat --verify JSON gagal"
python3 - "$TMP/out85.json" "$TMP/out86.json" <<'PYEOF' || gagal "JSON verify --stat salah"
import json,sys
gabung=json.load(open(sys.argv[1])); d=json.load(open(sys.argv[2]))
assert d["ok"] is True and d["failures"]==[]
assert d["stat"]["basis"]=="empty_tree"
assert d["stat"]["tree_source"]=="verified_merge"
assert d["stat"]["tree_commit"]==d["merge_commit"]==gabung["merge_commit"]
assert d["stat"]["total"]==gabung["stat"]["total"]
assert d["stat"]["per_source"]==gabung["stat"]["per_source"]
assert [s["folder"] for s in d["stat"]["per_source"]]==["stat-a","stat-b"]
assert sum(s["files"] for s in d["stat"]["per_source"])==d["stat"]["total"]["files"]
PYEOF
"$BIN" --verify --strict "$TMP/hasil-stat" "$TMP/stat-a" "$TMP/stat-b" --stat --json \
  > "$TMP/out86strict.json" || gagal "--verify --strict --stat gagal"
grep -qF '"tree_source":"verified_merge"' "$TMP/out86strict.json" \
  || gagal "strict verify --stat bukan verified_merge"
"$BIN" --verify "$TMP/hasil-stat" "$TMP/stat-a" "$TMP/stat-b" --json \
  > "$TMP/out86tanpa.json" || gagal "verify tanpa --stat gagal"
python3 - "$TMP/out86tanpa.json" <<'PYEOF' || gagal "verify tanpa --stat bukan stat null"
import json,sys
assert json.load(open(sys.argv[1]))["stat"] is None
PYEOF
"$BIN" --verify "$TMP/hasil-stat" "$TMP/stat-a" "$TMP/stat-b" --stat --quiet \
  > "$TMP/out86q.txt" || gagal "--verify --stat --quiet gagal"
grep -qF "stat: 3 berkas" "$TMP/out86q.txt" \
  || gagal "--quiet menekan baris stat verify"
grep -q "verify lolos" "$TMP/out86q.txt" \
  && gagal "--quiet --verify --stat masih mencetak vonis"
# verify gagal (folder hilang di HEAD): stat pohon commit
# gabungan tetap tampil, exit tetap gagal verify
git clone -q "$TMP/hasil-stat" "$TMP/hasil-stat-rusak"
( cd "$TMP/hasil-stat-rusak" && git rm -qr stat-b \
  && git commit -qm "hapus folder b" )
"$BIN" --verify "$TMP/hasil-stat-rusak" "$TMP/stat-a" "$TMP/stat-b" --stat --json \
  > "$TMP/out86gagal.json" && gagal "verify folder hilang harusnya gagal"
python3 - "$TMP/out86gagal.json" <<'PYEOF' || gagal "JSON verify gagal --stat salah"
import json,sys
d=json.load(open(sys.argv[1]))
assert d["ok"] is False
assert any(f["code"]=="folder_missing" for f in d["failures"]), d["failures"]
assert d["stat"]["basis"]=="empty_tree" and d["stat"]["total"]["files"]==3, d["stat"]
assert d["stat"]["tree_source"]=="verified_merge"
PYEOF
"$BIN" --verify "$TMP/hasil-stat-rusak" "$TMP/stat-a" "$TMP/stat-b" --stat \
  > "$TMP/out86gagal.txt" 2>&1 && gagal "teks verify gagal harusnya gagal"
head -1 "$TMP/out86gagal.txt" | grep -q "GAGAL" \
  || gagal "vonis gagal verify --stat bukan baris pertama"
tail -1 "$TMP/out86gagal.txt" | grep -qF "stat: stat-b/" \
  || gagal "stat verify gagal bukan paling bawah"
# pohon tak terbaca: stat null, bukan nol palsu
"$BIN" --verify "$TMP/tidak-ada86" "$TMP/stat-a" "$TMP/stat-b" --stat --json \
  > "$TMP/out86hilang.json" && gagal "verify output hilang harusnya gagal"
python3 - "$TMP/out86hilang.json" <<'PYEOF' || gagal "verify output hilang stat bukan null"
import json,sys
d=json.load(open(sys.argv[1]))
assert d["stat"] is None
assert d["failures"][0]["code"]=="output_missing"
PYEOF
# hasil lama tanpa trailer: stat disebut head_unproven
git clone -q "$TMP/hasil-stat" "$TMP/hasil-stat-lama"
( cd "$TMP/hasil-stat-lama" && git commit -q --amend -m "gabungan lama" )
"$BIN" --verify "$TMP/hasil-stat-lama" "$TMP/stat-a" "$TMP/stat-b" --stat --json \
  > "$TMP/out86lama.json" || gagal "verify hasil lama --stat gagal"
python3 - "$TMP/out86lama.json" <<'PYEOF' || gagal "hasil lama bukan head_unproven"
import json,sys
d=json.load(open(sys.argv[1]))
assert d["reference"]=="current_heads"
assert d["stat"]["tree_source"]=="head_unproven", d["stat"]
assert d["stat"]["total"]["files"]==3
PYEOF
# pohon kosong: stat nol sah, folder kosong tampil nol
mkdir -p "$TMP/kosong86-a" "$TMP/kosong86-b"
git init -q -b main "$TMP/kosong86-a"
git init -q -b main "$TMP/kosong86-b"
"$BIN" "$TMP/kosong86-a" "$TMP/kosong86-b" "$TMP/hasil-kosong86" --log --json \
  > /dev/null || gagal "gabung kosong86 gagal"
"$BIN" --verify "$TMP/hasil-kosong86" "$TMP/kosong86-a" "$TMP/kosong86-b" --stat --json \
  > "$TMP/out86kosong.json" || gagal "verify kosong --stat gagal"
python3 - "$TMP/out86kosong.json" <<'PYEOF' || gagal "stat pohon kosong bukan nol sah"
import json,sys
d=json.load(open(sys.argv[1]))
assert d["ok"] is True
assert d["stat"]["total"]=={"files":0,"insertions":0,"deletions":0,"binary_files":0}
assert [s["files"] for s in d["stat"]["per_source"]]==[0,0]
PYEOF
# gagal hitung stat: vonis lolos tetap terbaca, tapi
# kegagalan berkode stat_failed exit 1, tanpa angka sebagian
mkdir -p "$TMP/bin86-stat-gagal"
GIT_ASLI86="$(command -v git)"
cat > "$TMP/bin86-stat-gagal/git" <<SHIM86
#!/bin/sh
case "\$*" in
  *"diff --numstat"*) echo "diff shim gagal" >&2; exit 1 ;;
esac
exec "$GIT_ASLI86" "\$@"
SHIM86
chmod +x "$TMP/bin86-stat-gagal/git"
PATH="$TMP/bin86-stat-gagal:$PATH" "$BIN" --verify "$TMP/hasil-stat" \
  "$TMP/stat-a" "$TMP/stat-b" --stat --json \
  > "$TMP/out86hitung.json"
[ $? -eq 1 ] || gagal "gagal hitung stat verify exit bukan 1"
python3 - "$TMP/out86hitung.json" <<'PYEOF' || gagal "kegagalan stat_failed salah"
import json,sys
d=json.load(open(sys.argv[1]))
assert d["ok"] is False
assert [f["code"] for f in d["failures"]]==["stat_failed"], d["failures"]
assert d["merge_commit"], d
assert d["stat"]["total"] is None and d["stat"]["per_source"]==[]
assert d["stat"]["warnings"]==["stat_failed"], d["stat"]
PYEOF
# bentuk tidak sah tetap ditolak berkode, tanpa artefak
"$BIN" --verify "$TMP/hasil-stat" "$TMP/stat-a" "$TMP/stat-b" --stat --stat --json \
  > "$TMP/out86dobel.json" && gagal "--verify --stat berulang harusnya ditolak"
grep -qF '"code":"invalid_stat"' "$TMP/out86dobel.json" \
  || gagal "--verify --stat berulang bukan invalid_stat"
"$BIN" --verify "$TMP/hasil-stat" "$TMP/stat-a" "$TMP/stat-b" --stat=ya --json \
  > "$TMP/out86nilai.json" && gagal "--verify --stat=ya harusnya ditolak"
grep -qF '"code":"invalid_stat"' "$TMP/out86nilai.json" \
  || gagal "--verify --stat=ya bukan invalid_stat"
"$BIN" --verify "$TMP/hasil-stat" "$TMP/stat-a" "$TMP/stat-b" --stat --dry-run --json \
  > "$TMP/out86dry.json" && gagal "--verify --stat --dry-run harusnya ditolak"
grep -qF '"code":"invalid_verify_dry_run"' "$TMP/out86dry.json" \
  || gagal "--verify --stat --dry-run bukan invalid_verify_dry_run"
"$BIN" --verify "$TMP/hasil-stat" "$TMP/stat-a" "$TMP/stat-b" --stat \
  --archive "$TMP/arsip86.zip" --json \
  > "$TMP/out86arsip.json" && gagal "--verify --stat --archive harusnya ditolak"
grep -qF '"code":"invalid_archive"' "$TMP/out86arsip.json" \
  || gagal "--verify --stat --archive bukan invalid_archive"
[ ! -e "$TMP/arsip86.zip" ] || gagal "arsip tercipta dari verify --stat"
"$BIN" "$TMP/stat-a" "$TMP/stat-b" "$TMP/hasil-bundle86" \
  --bundle "$TMP/hasil86.bundle" --json > /dev/null \
  || gagal "gabung bundle86 gagal"
"$BIN" --verify --bundle "$TMP/hasil86.bundle" --json > /dev/null \
  || gagal "verify bundle tanpa --stat gagal"
"$BIN" --verify --bundle "$TMP/hasil86.bundle" --stat --json \
  > "$TMP/out86bundle.json" && gagal "--verify --bundle --stat harusnya ditolak"
grep -qF '"code":"invalid_bundle"' "$TMP/out86bundle.json" \
  || gagal "--verify --bundle --stat bukan invalid_bundle"
# paritas permukaan
"$BIN" --help > "$TMP/help86.txt" || gagal "help86 gagal"
grep -qF "hiji --verify --stat --json merged repo-a repo-b" "$TMP/help86.txt" \
  || gagal "help tidak memuat contoh --verify --stat"
grep -qF "invalid_verify_dry_run" "$TMP/help86.txt" \
  || gagal "help tidak menyebut invalid_verify_dry_run"
for shell in bash zsh fish; do
  "$BIN" --completion $shell > "$TMP/completion86.$shell" \
    || gagal "completion $shell86 gagal"
  grep -q -- "--stat" "$TMP/completion86.$shell" \
    || gagal "completion $shell tidak menawarkan --stat"
  grep -q -- "--verify" "$TMP/completion86.$shell" \
    || gagal "completion $shell tidak menawarkan --verify"
done
"$BIN" --man > "$TMP/man86.txt" || gagal "man86 gagal"
grep -qF 'hiji \-\-verify \-\-stat \-\-json merged repo\-a repo\-b' "$TMP/man86.txt" \
  || gagal "man tidak memuat contoh --verify --stat"
grep -qF "hiji --verify --stat --json merged repo-a repo-b" "$AKAR/README.md" \
  || gagal "README tidak memuat contoh --verify --stat"
grep -qF "not prove which sources were used" "$AKAR/README.md" \
  || gagal "README tidak menyebut stat bukan bukti asal"
grep -qF -- "--verify --stat" "$AKAR/examples/ci.sh" \
  || gagal "contoh CI tidak memakai --verify --stat"


# 87. Kontrak gagal hitung --stat eksplisit (0.56.0):
# kegagalan berkode exit 1 di kedua mode, bukan
# peringatan exit nol. Hasil gabungan + pendamping
# bundle/archive dipertahankan utuh, vonis verify
# dipertahankan, verify+stat dua-duanya gagal vonis
# verify dulu exit verify yang menang, JSON ok:false
# failures berkode bentuk stat total:null warnings
# dipertahankan tanpa angka sebagian, tanpa flag dan
# dry-run perilaku lama, --quiet kegagalan tetap di
# stderr, pohon kosong nol sah. Pemicu shim git diff
# --numstat gagal dari bagian 86.
SHIM87="$TMP/bin86-stat-gagal"
# gabung JSON: exit 1, hasil utuh, jangan ulangi gabungan
PATH="$SHIM87:$PATH" "$BIN" "$TMP/stat-a" "$TMP/stat-b" \
  "$TMP/hasil87" --stat --json > "$TMP/out87.json" 2> "$TMP/err87.txt"
[ $? -eq 1 ] || gagal "gabung stat gagal exit bukan 1"
[ ! -s "$TMP/err87.txt" ] || gagal "gabung stat gagal JSON stderr tidak kosong"
python3 - "$TMP/out87.json" <<'PYEOF' || gagal "JSON gabung stat gagal salah"
import json,sys
d=json.load(open(sys.argv[1]))
assert d["ok"] is False
assert [f["code"] for f in d["failures"]]==["stat_failed_after_merge"], d["failures"]
assert "jangan ulangi gabungan" in d["failures"][0]["message"]
assert d["merge_commit"] and len(d["sources"])==2
assert d["stat"]["basis"]=="empty_tree" and d["stat"]["tree_source"]=="merge_commit"
assert d["stat"]["tree_commit"]==d["merge_commit"]
assert d["stat"]["total"] is None and d["stat"]["per_source"]==[]
assert d["stat"]["warnings"]==["stat_failed_after_merge"], d["stat"]
PYEOF
[ -f "$TMP/hasil87/stat-a/a.txt" ] || gagal "hasil gabung stat gagal dibersihkan"
git -C "$TMP/hasil87" log --oneline | grep -q . \
  || gagal "riwayat hasil87 hilang"
# jalan ulang tanpa --stat di hasil yang sama: verify lolos
"$BIN" --verify "$TMP/hasil87" "$TMP/stat-a" "$TMP/stat-b" --json \
  > "$TMP/out87ulang.json" || gagal "verify hasil stat gagal tanpa --stat gagal"
python3 - "$TMP/out87ulang.json" <<'PYEOF' || gagal "verify ulang stat bukan null"
import json,sys
d=json.load(open(sys.argv[1]))
assert d["ok"] is True and d["stat"] is None and d["failures"]==[]
PYEOF
# gabung teks: vonis gabungan dulu, kegagalan stat sesudahnya, stderr
PATH="$SHIM87:$PATH" "$BIN" "$TMP/stat-a" "$TMP/stat-b" \
  "$TMP/hasil87teks" --stat > "$TMP/out87teks.txt" 2> "$TMP/err87teks.txt"
[ $? -eq 1 ] || gagal "gabung teks stat gagal exit bukan 1"
[ ! -s "$TMP/out87teks.txt" ] || gagal "gabung teks stat gagal stdout tidak kosong"
head -1 "$TMP/err87teks.txt" | grep -q "^gabungan berhasil, repo gabungan jadi di" \
  || gagal "vonis gabungan stat gagal bukan baris pertama"
grep -qF "gagal [stat_failed_after_merge]" "$TMP/err87teks.txt" \
  || gagal "teks gabung tidak menyebut stat_failed_after_merge"
grep -qF "jangan ulangi gabungan hanya buat stat" "$TMP/err87teks.txt" \
  || gagal "teks gabung tidak menyebut jangan ulangi"
[ -d "$TMP/hasil87teks/.git" ] || gagal "hasil teks stat gagal dibersihkan"
# pendamping bundle+archive tetap dipertahankan
PATH="$SHIM87:$PATH" "$BIN" "$TMP/stat-a" "$TMP/stat-b" \
  "$TMP/hasil87pendamping" --bundle "$TMP/hasil87.bundle" \
  --archive "$TMP/hasil87.zip" --stat --json > "$TMP/out87pendamping.json"
[ $? -eq 1 ] || gagal "gabung pendamping stat gagal exit bukan 1"
[ -s "$TMP/hasil87.bundle" ] || gagal "bundle stat gagal ikut dibuang"
[ -s "$TMP/hasil87.zip" ] || gagal "archive stat gagal ikut dibuang"
python3 - "$TMP/out87pendamping.json" <<'PYEOF' || gagal "JSON pendamping stat gagal salah"
import json,sys
d=json.load(open(sys.argv[1]))
assert d["ok"] is False
assert [f["code"] for f in d["failures"]]==["stat_failed_after_merge"]
assert d["bundle"].endswith("hasil87.bundle"), d["bundle"]
assert d["archive"].endswith("hasil87.zip"), d["archive"]
PYEOF
"$BIN" --verify --bundle "$TMP/hasil87.bundle" --json > /dev/null \
  || gagal "bundle hasil stat gagal tidak lolos verify bundle"
# --quiet gabung: stdout kosong, satu baris kegagalan stderr
PATH="$SHIM87:$PATH" "$BIN" "$TMP/stat-a" "$TMP/stat-b" \
  "$TMP/hasil87quiet" --stat --quiet > "$TMP/out87q.txt" 2> "$TMP/err87q.txt"
[ $? -eq 1 ] || gagal "gabung quiet stat gagal exit bukan 1"
[ ! -s "$TMP/out87q.txt" ] || gagal "gabung quiet stat gagal stdout tidak kosong"
[ "$(wc -l < "$TMP/err87q.txt")" -eq 1 ] \
  || gagal "gabung quiet stat gagal stderr bukan satu baris"
grep -qF "error[stat_failed_after_merge]" "$TMP/err87q.txt" \
  || gagal "gabung quiet tidak menyebut kode stat"
[ -d "$TMP/hasil87quiet/.git" ] || gagal "hasil quiet stat gagal dibersihkan"
# verify teks lolos + stat gagal: vonis dulu, stat sesudahnya, stderr
PATH="$SHIM87:$PATH" "$BIN" --verify "$TMP/hasil-stat" \
  "$TMP/stat-a" "$TMP/stat-b" --stat > "$TMP/out87v.txt" 2> "$TMP/err87v.txt"
[ $? -eq 1 ] || gagal "verify teks stat gagal exit bukan 1"
[ ! -s "$TMP/out87v.txt" ] || gagal "verify teks stat gagal stdout tidak kosong"
head -1 "$TMP/err87v.txt" | grep -q "^verify lolos" \
  || gagal "vonis verify stat gagal bukan baris pertama"
tail -1 "$TMP/err87v.txt" | grep -qF "gagal [stat_failed]" \
  || gagal "kegagalan stat verify bukan sesudah vonis"
# verify --quiet + stat gagal: satu baris stderr
PATH="$SHIM87:$PATH" "$BIN" --verify "$TMP/hasil-stat" \
  "$TMP/stat-a" "$TMP/stat-b" --stat --quiet \
  > "$TMP/out87vq.txt" 2> "$TMP/err87vq.txt"
[ $? -eq 1 ] || gagal "verify quiet stat gagal exit bukan 1"
[ ! -s "$TMP/out87vq.txt" ] || gagal "verify quiet stat gagal stdout tidak kosong"
[ "$(wc -l < "$TMP/err87vq.txt")" -eq 1 ] \
  || gagal "verify quiet stat gagal stderr bukan satu baris"
grep -qF "error[stat_failed]" "$TMP/err87vq.txt" \
  || gagal "verify quiet tidak menyebut kode stat"
grep -qF "verify lolos" "$TMP/err87vq.txt" \
  || gagal "verify quiet tidak menyebut vonis lolos"
# verify gagal + stat gagal: dua-duanya, verify dulu, stat terakhir
PATH="$SHIM87:$PATH" "$BIN" --verify "$TMP/hasil-stat-rusak" \
  "$TMP/stat-a" "$TMP/stat-b" --stat --json > "$TMP/out87dua.json"
[ $? -eq 1 ] || gagal "verify+stat gagal exit bukan 1"
python3 - "$TMP/out87dua.json" <<'PYEOF' || gagal "JSON verify+stat gagal salah"
import json,sys
d=json.load(open(sys.argv[1]))
assert d["ok"] is False
codes=[f["code"] for f in d["failures"]]
assert "folder_missing" in codes, codes
assert codes[-1]=="stat_failed" and codes.index("folder_missing")<len(codes)-1, codes
assert d["stat"]["total"] is None and d["stat"]["per_source"]==[]
assert d["stat"]["warnings"]==["stat_failed"], d["stat"]
PYEOF
PATH="$SHIM87:$PATH" "$BIN" --verify "$TMP/hasil-stat-rusak" \
  "$TMP/stat-a" "$TMP/stat-b" --stat > "$TMP/out87dua.txt" 2>&1
[ $? -eq 1 ] || gagal "teks verify+stat gagal exit bukan 1"
head -1 "$TMP/out87dua.txt" | grep -q "GAGAL" \
  || gagal "vonis gagal verify+stat bukan baris pertama"
grep -qF "stat_failed" "$TMP/out87dua.txt" \
  || gagal "teks verify+stat gagal tidak menyebut stat_failed"
tail -1 "$TMP/out87dua.txt" | grep -qF "gagal [stat_failed]" \
  || gagal "kegagalan stat verify+stat bukan paling bawah"
# tanpa --stat fixture pemicu tidak mengubah apa pun
PATH="$SHIM87:$PATH" "$BIN" "$TMP/stat-a" "$TMP/stat-b" \
  "$TMP/hasil87tanpa" --json > "$TMP/out87tanpa.json" \
  || gagal "gabung tanpa --stat fixture shim gagal"
python3 - "$TMP/out87tanpa.json" <<'PYEOF' || gagal "gabung tanpa --stat bukan perilaku lama"
import json,sys
d=json.load(open(sys.argv[1]))
assert d["ok"] is True and d["stat"] is None and d["failures"]==[]
PYEOF
PATH="$SHIM87:$PATH" "$BIN" --verify "$TMP/hasil-stat" \
  "$TMP/stat-a" "$TMP/stat-b" --json > "$TMP/out87vtanpa.json" \
  || gagal "verify tanpa --stat fixture shim gagal"
python3 - "$TMP/out87vtanpa.json" <<'PYEOF' || gagal "verify tanpa --stat bukan perilaku lama"
import json,sys
d=json.load(open(sys.argv[1]))
assert d["ok"] is True and d["stat"] is None and d["failures"]==[]
PYEOF
# dry-run --stat fixture pemicu: rencana saja, exit nol, stat null
PATH="$SHIM87:$PATH" "$BIN" "$TMP/stat-a" "$TMP/stat-b" \
  "$TMP/hasil87dry" --dry-run --stat --json > "$TMP/out87dry.json" \
  || gagal "dry-run --stat fixture shim gagal"
[ ! -e "$TMP/hasil87dry" ] || gagal "dry-run --stat menulis output"
python3 - "$TMP/out87dry.json" <<'PYEOF' || gagal "dry-run --stat bukan perilaku lama"
import json,sys
d=json.load(open(sys.argv[1]))
assert d["ok"] is True and d["dry_run"] is True and d["stat"] is None
assert d["failures"]==[]
PYEOF
# pohon kosong gabung --stat: nol sah exit nol, bukan gagal
"$BIN" "$TMP/kosong86-a" "$TMP/kosong86-b" "$TMP/hasil87kosong" \
  --log --stat --json > "$TMP/out87kosong.json" \
  || gagal "gabung kosong --stat gagal"
python3 - "$TMP/out87kosong.json" <<'PYEOF' || gagal "stat pohon kosong gabung bukan nol sah"
import json,sys
d=json.load(open(sys.argv[1]))
assert d["ok"] is True and d["failures"]==[]
assert d["stat"]["total"]=={"files":0,"insertions":0,"deletions":0,"binary_files":0}
assert d["stat"]["warnings"]==[]
PYEOF
# paritas permukaan kontrak baru
"$BIN" --help > "$TMP/help87.txt" || gagal "help87 gagal"
grep -qF "stat_failed_after_merge" "$TMP/help87.txt" \
  || gagal "help tidak menyebut stat_failed_after_merge"
grep -qF "exits 1" "$TMP/help87.txt" \
  || gagal "help tidak menyebut exit 1 stat gagal"
"$BIN" --man > "$TMP/man87.txt" || gagal "man87 gagal"
grep -qF "stat_failed_after_merge" "$TMP/man87.txt" \
  || gagal "man tidak menyebut stat_failed_after_merge"
# zsh/fish memuat keterangan flag, bash cuma nama flag
for shell in zsh fish; do
  "$BIN" --completion $shell > "$TMP/completion87.$shell" \
    || gagal "completion $shell87 gagal"
  grep -qF "stat_failed" "$TMP/completion87.$shell" \
    || gagal "completion $shell tidak menyebut stat_failed"
done
grep -qF "stat_failed_after_merge" "$AKAR/README.md" \
  || gagal "README tidak menyebut stat_failed_after_merge"
grep -qF "stat_failed_after_merge" "$AKAR/examples/ci.sh" \
  || gagal "contoh CI tidak menyebut stat_failed_after_merge"

# 88. --archive <berkas.tar.xz> dan <berkas.tar.zst>
# (0.57.0, run 29 Des 21.01, tim Zeus+Aegir+Ra,
# masukan Hephaestus/Poseidon/Heimdall/Loki/Ran/
# Jord/Sol/Mani/Fuxi/Sekhmet/Izanagi/Nuwa):
# akhiran keenam/ketujuh yang sah persis huruf
# kecil nama dasar tidak kosong, isi pohon sama
# dengan .tar.gz, prefix/export-ignore/subst/
# submodule/symlink/LFS identik akhiran lama,
# JSON archive tetap string/null tanpa field
# format, git format tar.xz/tar.zst dipakai bila
# git setempat mendaftarkannya dan selain itu
# tar yang sama dialirkan lewat alat xz/zstd di
# PATH; tanpa keduanya gagal
# archive_format_unsupported sebelum berkas
# tujuan dibuat, tidak jatuh ke format lain.
# Byte/ukuran/kecepatan kompresi tidak
# dijanjikan, cuma isi pohonnya yang sama.
mkdir -p "$TMP/repo-xz-a/sub" "$TMP/repo-xz-b"
cd "$TMP/repo-xz-a" && git init -q -b main
echo "isi xz A" > isi.txt
echo "bersarang xz A" > sub/bersarang.txt
printf '#!/bin/sh\necho jalan\n' > jalan.sh && chmod +x jalan.sh
ln -s isi.txt tautan
git add . && git commit -qm "commit xz a"
cd "$TMP/repo-xz-b" && git init -q -b main
echo "isi xz B" > isi.txt
git add . && git commit -qm "commit xz b"
cd "$TMP"
ADA_XZ88=0; command -v xz > /dev/null 2>&1 && ADA_XZ88=1
ADA_ZSTD88=0; command -v zstd > /dev/null 2>&1 && ADA_ZSTD88=1
[ "$ADA_XZ88" = 1 ] \
  || echo "catatan: xz tidak tersedia, sukses .tar.xz dilewati"
[ "$ADA_ZSTD88" = 1 ] \
  || echo "catatan: zstd tidak tersedia, sukses .tar.zst dilewati"
if [ "$ADA_XZ88" = 1 ]; then
  # sukses .tar.xz: JSON path persis tanpa field
  # format, magic xz nyata, isi cocok pohon HEAD
  # prefix bawaan, tanpa .git, symlink/executable
  # dipertahankan (Sekhmet/Jord)
  "$BIN" "$TMP/repo-xz-a" "$TMP/repo-xz-b" "$TMP/hasil-xz88" \
    --archive "$TMP/arsip88.tar.xz" --json > "$TMP/out88.json" \
    || gagal "gabung --archive .tar.xz harusnya lolos"
  grep -q "\"archive\":\"$TMP/arsip88.tar.xz\"" "$TMP/out88.json" \
    || gagal "json archive .tar.xz bukan path persis seperti diberikan"
  grep -q 'archive_format' "$TMP/out88.json" \
    && gagal "json .tar.xz tidak boleh punya field format arsip baru"
  [ -f "$TMP/arsip88.tar.xz" ] || gagal "berkas .tar.xz tidak jadi"
  git -C "$TMP/hasil-xz88" ls-tree -r --name-only HEAD \
    > "$TMP/pohon88.txt"
  python3 - "$TMP/arsip88.tar.xz" "$TMP/pohon88.txt" <<'PY88' \
    || gagal "isi .tar.xz tidak cocok pohon HEAD"
import sys, tarfile
with open(sys.argv[1], "rb") as f:
    assert f.read(6) == b"\xfd7zXZ\x00", "bukan xz"
tf = tarfile.open(sys.argv[1], "r:xz")
anggota = tf.getmembers()
nama = [m.name for m in anggota]
assert nama, "tar.xz kosong"
assert all(n == "hasil-xz88" or n.startswith("hasil-xz88/")
           for n in nama), nama
assert not any(".git/" in n or n.startswith("/")
               or ".." in n.split("/") for n in nama), nama
pohon = {l.strip() for l in open(sys.argv[2]) if l.strip()}
berkas = {m.name[len("hasil-xz88/"):] for m in anggota
          if m.isfile() or m.issym()}
assert berkas == pohon, (berkas, pohon)
isi = {m.name: tf.extractfile(m).read()
       for m in anggota if m.isfile()}
assert isi["hasil-xz88/repo-xz-a/isi.txt"] == b"isi xz A\n"
assert isi["hasil-xz88/repo-xz-b/isi.txt"] == b"isi xz B\n"
tautan = tf.getmember("hasil-xz88/repo-xz-a/tautan")
assert tautan.issym() and tautan.linkname == "isi.txt", tautan
jalan = tf.getmember("hasil-xz88/repo-xz-a/jalan.sh")
assert jalan.mode & 0o111, "bit executable hilang"
PY88
  # isi .tar.xz sama pohon dengan .tar.gz (Jord):
  # sumber dan prefix kustom sama, daftar entri
  # dan isi tiap berkas identik; bentuk
  # --archive= ikut dites, label ringkasan tar+xz
  "$BIN" "$TMP/repo-xz-a" "$TMP/repo-xz-b" "$TMP/hasil-xz88-pasangan" \
    --archive="$TMP/arsip88-pasangan.tar.xz" --archive-prefix rilis/v1 \
    > "$TMP/out88pasangan.txt" \
    || gagal "gabung .tar.xz --archive-prefix kustom harusnya lolos"
  grep -q '(tar+xz pohon commit gabungan' "$TMP/out88pasangan.txt" \
    || gagal "ringkasan sukses .tar.xz tidak menyebut tar+xz"
  "$BIN" "$TMP/repo-xz-a" "$TMP/repo-xz-b" "$TMP/hasil-gz88-pasangan" \
    --archive="$TMP/arsip88-pasangan.tar.gz" --archive-prefix rilis/v1 \
    > /dev/null \
    || gagal "gabung .tar.gz pasangan .tar.xz harusnya lolos"
  python3 - "$TMP/arsip88-pasangan.tar.xz" \
    "$TMP/arsip88-pasangan.tar.gz" <<'PY88' \
    || gagal "isi .tar.xz tidak sama pohon dengan .tar.gz"
import sys, tarfile
def isi(path, mode):
    tf = tarfile.open(path, mode)
    return {m.name: (tf.extractfile(m).read() if m.isfile()
                     else None)
            for m in tf.getmembers()}
xz, targz = isi(sys.argv[1], "r:xz"), isi(sys.argv[2], "r:gz")
assert "rilis/v1/repo-xz-a/isi.txt" in xz, sorted(xz)
assert xz == targz, (sorted(xz), sorted(targz))
PY88
  # tanpa prefix, --archive-prefix=
  "$BIN" "$TMP/repo-xz-a" "$TMP/repo-xz-b" "$TMP/hasil-xz88-tanpa" \
    --archive="$TMP/arsip88-tanpa.tar.xz" --archive-prefix= > /dev/null \
    || gagal "gabung .tar.xz --archive-prefix= harusnya lolos"
  tar -tJf "$TMP/arsip88-tanpa.tar.xz" > "$TMP/daftar88tanpa.txt"
  grep -qx 'repo-xz-a/isi.txt' "$TMP/daftar88tanpa.txt" \
    || gagal "prefix kosong .tar.xz harusnya tanpa folder pembungkus"
  # pohon kosong tetap arsip xz sah tanpa entri
  # berkas (Mani), memakai fixture kosong86
  "$BIN" "$TMP/kosong86-a" "$TMP/kosong86-b" "$TMP/hasil-xz88-kosong" \
    --log --archive "$TMP/arsip88-kosong.tar.xz" --archive-prefix= \
    > /dev/null \
    || gagal "gabung kosong --archive .tar.xz harusnya lolos"
  tar -tJf "$TMP/arsip88-kosong.tar.xz" > "$TMP/daftar88kosong.txt" \
    || gagal "arsip .tar.xz pohon kosong tidak sah"
  [ ! -s "$TMP/daftar88kosong.txt" ] \
    || gagal "arsip .tar.xz pohon kosong memuat entri berkas"
fi
if [ "$ADA_ZSTD88" = 1 ]; then
  # sukses .tar.zst: JSON path persis tanpa field
  # format, magic zstd nyata, isi sama pohon
  # dengan .tar.gz pasangan prefix kustom (Jord)
  "$BIN" "$TMP/repo-xz-a" "$TMP/repo-xz-b" "$TMP/hasil-zst88" \
    --archive="$TMP/arsip88.tar.zst" --archive-prefix rilis/v1 \
    --json > "$TMP/out88zst.json" \
    || gagal "gabung --archive .tar.zst harusnya lolos"
  grep -q "\"archive\":\"$TMP/arsip88.tar.zst\"" "$TMP/out88zst.json" \
    || gagal "json archive .tar.zst bukan path persis seperti diberikan"
  grep -q 'archive_format' "$TMP/out88zst.json" \
    && gagal "json .tar.zst tidak boleh punya field format arsip baru"
  [ -f "$TMP/arsip88.tar.zst" ] || gagal "berkas .tar.zst tidak jadi"
  zstd -dc "$TMP/arsip88.tar.zst" > "$TMP/arsip88-zst.tar" \
    || gagal ".tar.zst tidak bisa didekompresi zstd"
  "$BIN" "$TMP/repo-xz-a" "$TMP/repo-xz-b" "$TMP/hasil-gz88-zst" \
    --archive="$TMP/arsip88-zst-pasangan.tar.gz" \
    --archive-prefix rilis/v1 > "$TMP/out88zstpasangan.txt" \
    || gagal "gabung .tar.gz pasangan .tar.zst harusnya lolos"
  python3 - "$TMP/arsip88.tar.zst" "$TMP/arsip88-zst.tar" \
    "$TMP/arsip88-zst-pasangan.tar.gz" <<'PY88' \
    || gagal "isi .tar.zst tidak sama pohon dengan .tar.gz"
import sys, tarfile
with open(sys.argv[1], "rb") as f:
    assert f.read(4) == b"\x28\xb5\x2f\xfd", "bukan zstd"
def isi(path, mode):
    tf = tarfile.open(path, mode)
    return {m.name: (tf.extractfile(m).read() if m.isfile()
                     else None)
            for m in tf.getmembers()}
zst, targz = isi(sys.argv[2], "r:"), isi(sys.argv[3], "r:gz")
assert "rilis/v1/repo-xz-a/isi.txt" in zst, sorted(zst)
assert zst == targz, (sorted(zst), sorted(targz))
assert not any(".git/" in n for n in zst), sorted(zst)
PY88
  # label ringkasan tar+zstd + bareng --bundle
  # --stat --signoff satu jalan (Sol): artefak
  # pendamping dari commit yang sama, trailer
  # signoff masuk, stat basis empty_tree
  "$BIN" "$TMP/repo-xz-a" "$TMP/repo-xz-b" "$TMP/hasil-zst88-penuh" \
    --archive "$TMP/arsip88-penuh.tar.zst" \
    --bundle "$TMP/arsip88-penuh.bundle" --stat \
    --signoff "Tes Hiji <tes@contoh.id>" --json \
    > "$TMP/out88penuh.json" \
    || gagal "gabung .tar.zst --bundle --stat --signoff harusnya lolos"
  [ -f "$TMP/arsip88-penuh.tar.zst" ] \
    || gagal "arsip .tar.zst bareng bundle tidak jadi"
  [ -f "$TMP/arsip88-penuh.bundle" ] \
    || gagal "bundle bareng .tar.zst tidak jadi"
  python3 - "$TMP/out88penuh.json" <<'PY88' \
    || gagal "json .tar.zst --bundle --stat --signoff salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and d["failures"] == []
assert d["archive"].endswith("arsip88-penuh.tar.zst"), d["archive"]
assert "archive_format" not in d
assert d["signoff"] == "Signed-off-by: Tes Hiji <tes@contoh.id>"
assert d["stat"]["basis"] == "empty_tree"
assert d["stat"]["total"]["files"] >= 2
PY88
  git -C "$TMP/hasil-zst88-penuh" log -1 --format=%B \
    | grep -q '^Signed-off-by: Tes Hiji <tes@contoh.id>$' \
    || gagal "trailer signoff tidak ada di commit gabungan .tar.zst"
  "$BIN" "$TMP/repo-xz-a" "$TMP/repo-xz-b" "$TMP/hasil-zst88-label" \
    --archive "$TMP/arsip88-label.tar.zst" > "$TMP/out88label.txt" \
    || gagal "gabung .tar.zst label harusnya lolos"
  grep -q '(tar+zstd pohon commit gabungan' "$TMP/out88label.txt" \
    || gagal "ringkasan sukses .tar.zst tidak menyebut tar+zstd"
fi
# export-ignore/subst dihormati identik di kedua
# akhiran baru (Loki), memakai repo ekspor baru
mkdir -p "$TMP/repo-xz-c" && cd "$TMP/repo-xz-c" && git init -q -b main
printf 'rahasia export-ignore\nversi.txt export-subst\n' > .gitattributes
echo "jangan ikut arsip xz" > rahasia
printf 'commit $Format:%%H$\n' > versi.txt
git add . && git commit -qm "commit xz c"
cd "$TMP"
if [ "$ADA_XZ88" = 1 ]; then
  "$BIN" "$TMP/repo-xz-c" "$TMP/repo-xz-b" "$TMP/hasil-xz88-ekspor" \
    --archive "$TMP/arsip88-ekspor.tar.xz" --archive-prefix= > /dev/null \
    || gagal "gabung .tar.xz export-ignore/subst harusnya lolos"
  tar -tJf "$TMP/arsip88-ekspor.tar.xz" > "$TMP/daftar88ekspor.txt"
  grep -q 'rahasia' "$TMP/daftar88ekspor.txt" \
    && gagal "berkas export-ignore ikut .tar.xz"
  mkdir -p "$TMP/ekstrak88ekspor" \
    && tar -xJf "$TMP/arsip88-ekspor.tar.xz" -C "$TMP/ekstrak88ekspor"
  OID88="$(git -C "$TMP/hasil-xz88-ekspor" rev-parse HEAD)"
  grep -q "commit $OID88" "$TMP/ekstrak88ekspor/repo-xz-c/versi.txt" \
    || gagal "export-subst .tar.xz tidak diganti OID commit gabungan"
fi
if [ "$ADA_ZSTD88" = 1 ]; then
  "$BIN" "$TMP/repo-xz-c" "$TMP/repo-xz-b" "$TMP/hasil-zst88-ekspor" \
    --archive "$TMP/arsip88-ekspor.tar.zst" --archive-prefix= > /dev/null \
    || gagal "gabung .tar.zst export-ignore/subst harusnya lolos"
  zstd -dc "$TMP/arsip88-ekspor.tar.zst" \
    | tar -tf - > "$TMP/daftar88eksporzst.txt" \
    || gagal "daftar isi .tar.zst ekspor gagal"
  grep -q 'rahasia' "$TMP/daftar88eksporzst.txt" \
    && gagal "berkas export-ignore ikut .tar.zst"
  mkdir -p "$TMP/ekstrak88eksporzst"
  zstd -dc "$TMP/arsip88-ekspor.tar.zst" \
    | tar -xf - -C "$TMP/ekstrak88eksporzst"
  OID88Z="$(git -C "$TMP/hasil-zst88-ekspor" rev-parse HEAD)"
  grep -q "commit $OID88Z" "$TMP/ekstrak88eksporzst/repo-xz-c/versi.txt" \
    || gagal "export-subst .tar.zst tidak diganti OID commit gabungan"
fi
# dry-run kedua akhiran: menyebut path + label +
# prefix final, tidak membuat berkas maupun
# output; JSON path persis tanpa field format
"$BIN" "$TMP/repo-xz-a" "$TMP/repo-xz-b" "$TMP/hasil-xz88-dry" \
  --archive "$TMP/arsip88-dry.tar.xz" --archive-prefix rilis/v1 \
  --dry-run > "$TMP/out88dry.txt" \
  || gagal "dry-run .tar.xz harusnya lolos"
grep -q "archive: $TMP/arsip88-dry.tar.xz" "$TMP/out88dry.txt" \
  || gagal "dry-run .tar.xz tidak menyebut path arsip"
grep -q '(tar+xz pohon commit gabungan' "$TMP/out88dry.txt" \
  || gagal "dry-run .tar.xz tidak menyebut tar+xz"
grep -q 'awalan folder rilis/v1/' "$TMP/out88dry.txt" \
  || gagal "dry-run .tar.xz tidak menyebut prefix final"
[ ! -e "$TMP/arsip88-dry.tar.xz" ] || gagal "dry-run .tar.xz membuat berkas"
[ ! -e "$TMP/hasil-xz88-dry" ] || gagal "dry-run .tar.xz membuat output"
"$BIN" "$TMP/repo-xz-a" "$TMP/repo-xz-b" "$TMP/hasil-xz88-dry" \
  --archive "arsip relatif88.tar.zst" --dry-run --json \
  > "$TMP/out88dry.json" \
  || gagal "dry-run .tar.zst --json harusnya lolos"
grep -q '"archive":"arsip relatif88.tar.zst"' "$TMP/out88dry.json" \
  || gagal "dry-run json .tar.zst bukan path persis seperti diberikan"
grep -q 'archive_format' "$TMP/out88dry.json" \
  && gagal "dry-run json .tar.zst punya field format arsip baru"
[ ! -e "$TMP/arsip relatif88.tar.zst" ] \
  || gagal "dry-run json .tar.zst membuat berkas"
# invalid: nama dasar kosong,
# akhiran bertumpuk/rusak, dan tujuan tidak sah,
# invalid_archive sebelum menulis (Hephaestus)
echo "sudah ada xz" > "$TMP/arsip88-sudah-ada.tar.xz"
mkdir -p "$TMP/hasil-xz88-buruk"
arsip_buruk88() {
  "$BIN" "$TMP/repo-xz-a" "$TMP/repo-xz-b" "$TMP/hasil-xz88-buruk" \
    --json "$@" > "$TMP/out88buruk.json" 2>/dev/null \
    && gagal "arsip xz/zst tidak sah [$*] harusnya gagal"
  grep -q '"code":"invalid_archive"' "$TMP/out88buruk.json" \
    || gagal "arsip xz/zst tidak sah [$*] tidak berkode invalid_archive"
  [ -z "$(ls -A "$TMP/hasil-xz88-buruk")" ] \
    || gagal "arsip xz/zst tidak sah [$*] menulis output"
}
arsip_buruk88 --archive "$TMP/.tar.xz"
arsip_buruk88 --archive "$TMP/.tar.zst"
arsip_buruk88 --archive "$TMP/arsip88.xz"
arsip_buruk88 --archive "$TMP/arsip88.zst"
arsip_buruk88 --archive "$TMP/arsip88.tar.xz.zip"
arsip_buruk88 --archive "$TMP/arsip88.tar.zst.zip"
arsip_buruk88 --archive "$TMP/arsip88.zip.xz"
arsip_buruk88 --archive "$TMP/arsip88.tar.xz.gz"
arsip_buruk88 --archive "$TMP/arsip88.tar.xz "
arsip_buruk88 --archive "$TMP/arsip88.tar.zst."
arsip_buruk88 --archive "$TMP/arsip88-sudah-ada.tar.xz"
ln -s "$TMP/tidak-ada-88.tar.zst" "$TMP/arsip88-symlink.tar.zst"
arsip_buruk88 --archive "$TMP/arsip88-symlink.tar.zst"
arsip_buruk88 --archive "$TMP/induk-tidak-ada88/arsip.tar.xz"
arsip_buruk88 --archive "$TMP/hasil-xz88-buruk/arsip.tar.zst"
arsip_buruk88 --archive "$TMP/repo-xz-a/arsip.tar.xz"
arsip_buruk88 --bundle "$TMP/sama88.tar.zst" --archive "$TMP/sama88.tar.zst"
arsip_buruk88 --archive "$TMP/arsip88-satu.tar.xz" \
  --archive "$TMP/arsip88-dua.tar.zst"
[ "$(cat "$TMP/arsip88-sudah-ada.tar.xz")" = "sudah ada xz" ] \
  || gagal "tujuan .tar.xz yang sudah ada berubah"
# bareng --verify ditolak, tidak membuat berkas
if [ "$ADA_XZ88" = 1 ]; then
  "$BIN" --verify "$TMP/hasil-xz88" "$TMP/repo-xz-a" "$TMP/repo-xz-b" \
    --archive "$TMP/arsip88-verify.tar.xz" --json \
    > "$TMP/out88verify.json" 2>/dev/null \
    && gagal "--verify --archive .tar.xz harusnya ditolak"
  grep -q '"code":"invalid_archive"' "$TMP/out88verify.json" \
    || gagal "--verify --archive .tar.xz tidak berkode invalid_archive"
  [ ! -e "$TMP/arsip88-verify.tar.xz" ] \
    || gagal "--verify --archive .tar.xz membuat berkas"
fi
# tanpa dukungan sama sekali (Poseidon): git
# shim --list cuma empat format lama dan alat
# xz/zstd shim rusak, jadi kedua akhiran gagal
# archive_format_unsupported sebelum berkas
# tujuan dibuat, tanpa jatuh ke format lain,
# sedangkan .tar.gz tetap jalan di mesin sama
mkdir -p "$TMP/bin88-tanpa"
GIT_ASLI88="$(command -v git)"
cat > "$TMP/bin88-tanpa/git" <<SHIM88
#!/bin/sh
if [ "\$1" = archive ] && [ "\$2" = "--list" ]; then
  printf 'tar\ntgz\ntar.gz\nzip\n'
  exit 0
fi
exec "$GIT_ASLI88" "\$@"
SHIM88
printf '#!/bin/sh\nexit 1\n' > "$TMP/bin88-tanpa/xz"
printf '#!/bin/sh\nexit 1\n' > "$TMP/bin88-tanpa/zstd"
chmod +x "$TMP/bin88-tanpa/git" "$TMP/bin88-tanpa/xz" \
  "$TMP/bin88-tanpa/zstd"
for akhir88 in tar.xz tar.zst; do
  PATH="$TMP/bin88-tanpa:$PATH" "$BIN" "$TMP/repo-xz-a" \
    "$TMP/repo-xz-b" "$TMP/hasil88-tidakdidukung-$akhir88" \
    --archive "$TMP/arsip88-tidakdidukung.$akhir88" \
    --json > "$TMP/out88tanpa.json" 2>/dev/null \
    && gagal ".$akhir88 tanpa dukungan harusnya gagal"
  grep -q '"code":"archive_format_unsupported"' "$TMP/out88tanpa.json" \
    || gagal "tanpa dukungan $akhir88 tidak berkode archive_format_unsupported"
  [ ! -e "$TMP/arsip88-tidakdidukung.$akhir88" ] \
    || gagal "berkas tertinggal sesudah archive_format_unsupported .$akhir88"
  [ ! -e "$TMP/hasil88-tidakdidukung-$akhir88" ] \
    || gagal "output tertinggal sesudah archive_format_unsupported .$akhir88"
done
PATH="$TMP/bin88-tanpa:$PATH" "$BIN" "$TMP/repo-xz-a" "$TMP/repo-xz-b" \
  "$TMP/hasil88-tanpa-gz" --archive "$TMP/arsip88-tanpa.tar.gz" \
  > /dev/null \
  || gagal ".tar.gz harusnya tetap jalan tanpa xz/zstd"
[ -f "$TMP/arsip88-tanpa.tar.gz" ] \
  || gagal "berkas .tar.gz pembanding tanpa xz/zstd tidak jadi"
# format git kustom dipakai apa adanya: git
# setempat mendaftarkan tar.xz lewat config
# global, alat xz di PATH sengaja rusak, jadi
# sukses hanya mungkin lewat format git itu
if [ "$ADA_XZ88" = 1 ]; then
  XZ_ASLI88="$(command -v xz)"
  printf '#!/bin/sh\nexec "%s" -c\n' "$XZ_ASLI88" > "$TMP/xz-kustom88.sh"
  chmod +x "$TMP/xz-kustom88.sh"
  printf '[tar "tar.xz"]\n\tcommand = %s\n' "$TMP/xz-kustom88.sh" \
    > "$TMP/gitconfig88"
  mkdir -p "$TMP/bin88-xzrusak"
  cp "$TMP/bin88-tanpa/xz" "$TMP/bin88-xzrusak/xz"
  PATH="$TMP/bin88-xzrusak:$PATH" GIT_CONFIG_GLOBAL="$TMP/gitconfig88" \
    "$BIN" "$TMP/repo-xz-a" "$TMP/repo-xz-b" "$TMP/hasil88-gitformat" \
    --archive "$TMP/arsip88-gitformat.tar.xz" > /dev/null \
    || gagal ".tar.xz lewat format git kustom harusnya lolos"
  tar -tJf "$TMP/arsip88-gitformat.tar.xz" \
    | grep -qx 'hasil88-gitformat/repo-xz-a/isi.txt' \
    || gagal "isi .tar.xz format git kustom salah"
fi
# gagal di tengah penulisan .tar.xz: kompresor
# shim lolos --version lalu menulis parsial dan
# gagal, archive_failed, arsip parsial terhapus,
# output bersih, pengulangan yang sama berhasil
if [ "$ADA_XZ88" = 1 ]; then
  mkdir -p "$TMP/bin88-gagal"
  cp "$TMP/bin88-tanpa/git" "$TMP/bin88-gagal/git"
  cat > "$TMP/bin88-gagal/xz" <<'SHIM88'
#!/bin/sh
if [ "$1" = "--version" ]; then
  echo "xz shim 88"
  exit 0
fi
printf 'parsial'
echo "shim xz gagal di tengah" >&2
exit 1
SHIM88
  chmod +x "$TMP/bin88-gagal/git" "$TMP/bin88-gagal/xz"
  PATH="$TMP/bin88-gagal:$PATH" "$BIN" "$TMP/repo-xz-a" \
    "$TMP/repo-xz-b" "$TMP/hasil-xz88-gagal" \
    --archive "$TMP/arsip88-gagal.tar.xz" \
    --json > "$TMP/out88gagal.json" 2>/dev/null \
    && gagal ".tar.xz gagal tengah harusnya gagal"
  grep -q '"code":"archive_failed"' "$TMP/out88gagal.json" \
    || gagal "gagal tengah .tar.xz tidak berkode archive_failed"
  [ ! -e "$TMP/arsip88-gagal.tar.xz" ] \
    || gagal "arsip .tar.xz parsial tertinggal sesudah archive_failed"
  [ ! -e "$TMP/hasil-xz88-gagal" ] \
    || gagal "output tertinggal sesudah archive_failed .tar.xz"
  "$BIN" "$TMP/repo-xz-a" "$TMP/repo-xz-b" \
    "$TMP/hasil-xz88-gagal" --archive "$TMP/arsip88-gagal.tar.xz" \
    > /dev/null \
    || gagal "pengulangan sesudah archive_failed .tar.xz harusnya lolos"
fi
# paritas permukaan: help, completion, man,
# README, contoh CI menyebut keenam akhiran
# serentak (Ran), tanpa daftar lama tertinggal
"$BIN" --help > "$TMP/help88.txt" || gagal "help xz/zst gagal"
grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' \
  "$TMP/help88.txt" \
  || gagal "help tidak menyebut keenam akhiran arsip"
grep -qF 'archive_format_unsupported' "$TMP/help88.txt" \
  || gagal "help xz/zst tidak menyebut archive_format_unsupported"
for shell88 in zsh fish; do
  "$BIN" --completion "$shell88" > "$TMP/completion88.txt" \
    || gagal "completion $shell88 xz/zst gagal"
  grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' \
    "$TMP/completion88.txt" \
    || gagal "completion $shell88 tidak menyebut keenam akhiran"
done
"$BIN" --completion bash > "$TMP/completion88.bash"
grep -qF '*.[tT][aA][rR]|*.[tT][aA][rR].[gG][zZ]|*.[tT][gG][zZ]|*.[zZ][iI][pP]|*.[tT][aA][rR].[xX][zZ]|*.[tT][aA][rR].[zZ][sS][tT]' \
  "$TMP/completion88.bash" \
  || gagal "completion bash tidak menyaring .tar.xz/.tar.zst"
mkdir -p "$TMP/comp88/sub"
touch "$TMP/comp88/a.tar" "$TMP/comp88/b.tar.gz" \
  "$TMP/comp88/c.tgz" "$TMP/comp88/d.zip" \
  "$TMP/comp88/e.tar.xz" "$TMP/comp88/f.tar.zst" \
  "$TMP/comp88/g.TAR.XZ" "$TMP/comp88/h.xz"
( cd "$TMP/comp88" && bash -c '
    source "$1"
    COMP_WORDS=(hiji --archive ""); COMP_CWORD=2; _hiji
    printf "%s\n" "${COMPREPLY[@]}"
  ' _ "$TMP/completion88.bash" > "$TMP/comp88-hasil.txt" ) \
  || gagal "completion bash --archive xz/zst tidak jalan"
grep -qx 'e.tar.xz' "$TMP/comp88-hasil.txt" \
  || gagal "completion bash tidak menyarankan e.tar.xz"
grep -qx 'f.tar.zst' "$TMP/comp88-hasil.txt" \
  || gagal "completion bash tidak menyarankan f.tar.zst"
grep -qx 'g.TAR.XZ' "$TMP/comp88-hasil.txt" \
  || gagal "completion bash tidak menyarankan g.TAR.XZ"
grep -qx 'h.xz' "$TMP/comp88-hasil.txt" \
  && gagal "completion bash menyarankan h.xz yang ditolak"
"$BIN" --completion zsh > "$TMP/completion88.zsh"
grep -qF '_files -g "*.[tT][aA][rR](-.) *.[tT][aA][rR].[gG][zZ](-.) *.[tT][gG][zZ](-.) *.[zZ][iI][pP](-.) *.[tT][aA][rR].[xX][zZ](-.) *.[tT][aA][rR].[zZ][sS][tT](-.) *.[tT][aA][rR].[bB][zZ]2(-.) *.[tT][aA][rR].[lL][zZ]4(-.) *.[tT][aA][rR].[bB][rR](-.) *.[tT][aA][rR].[lL][zZ][mM][aA](-.) *.[tT][aA][rR].7[zZ](-.) *.[tT][aA][rR].[zZ][pP][aA][qQ](-.) *.[tT][aA][rR].[rR][zZ](-.) *.[tT][aA][rR].[lL][zZ][oO](-.) *.[tT][aA][rR].[lL][zZ](-.) *.[tT][aA][rR].[lL][rR][zZ](-.) *.[tT][xX][zZ](-.) *.[tT][bB][zZ]2(-.) *.[tT][zZ][sS][tT](-.) *.[tT][lL][zZ](-.) *.[tT][bB][zZ](-.)"' \
  "$TMP/completion88.zsh" \
  || gagal "completion zsh tidak menyaring .tar.xz/.tar.zst"
"$BIN" --completion fish > "$TMP/completion88.fish"
grep -qF '__fish_complete_suffix .tar' \
  "$TMP/completion88.fish" \
  || gagal "completion fish tidak menyaring .tar.xz/.tar.zst"
"$BIN" --man > "$TMP/man88.txt" || gagal "man xz/zst gagal"
grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' \
  "$TMP/man88.txt" \
  || gagal "man tidak menyebut keenam akhiran arsip"
grep -qF 'merged.tar.xz' "$TMP/man88.txt" \
  || gagal "man tidak memuat contoh .tar.xz"
grep -qF 'merged.tar.zst' "$TMP/man88.txt" \
  || gagal "man tidak memuat contoh .tar.zst"
grep -qF "hiji repo-a repo-b merged --archive merged.tar.xz --json" \
  "$AKAR/README.md" || gagal "README tidak memuat contoh --archive .tar.xz"
grep -qF "hiji repo-a repo-b merged --archive merged.tar.zst --json" \
  "$AKAR/README.md" || gagal "README tidak memuat contoh --archive .tar.zst"
grep -qF ".tbz, in" "$AKAR/examples/ci.sh" \
  || gagal "contoh CI tidak menyebut keenam akhiran arsip"


# 89. akhiran --archive tidak peka huruf besar/kecil
# (0.58.0, run 29 Des 22.01, tim Zeus+Aegir+Ra:
# Kratos/Thoth/Ares/Wukong/Nanna/Gna/Set/Bestla/
# Tefnut/Chandra/Varuna/Osiris): keenam akhiran
# dalam kapitalisasi apa pun setara bentuk huruf
# kecilnya, isi arsip identik padanan huruf
# kecilnya (manifest entri terurut + hash isi,
# termasuk prefix dan absennya export-ignore),
# nama berkas/JSON persis seperti diberikan tanpa
# field format baru, dry-run dan gabung sepakat,
# nama dasar kosong/cuma titik dan akhiran
# bertumpuk tetap invalid_archive yang sama.
mkdir -p "$TMP/repo-case-a" "$TMP/repo-case-b"
cd "$TMP/repo-case-a" && git init -q -b main
printf 'rahasia export-ignore\n' > .gitattributes
echo "isi case A" > isi.txt
echo "jangan ikut arsip case" > rahasia
ln -s isi.txt tautan
git add . && git commit -qm "commit case a"
cd "$TMP/repo-case-b" && git init -q -b main
echo "isi case B" > isi.txt && git add . && git commit -qm "commit case b"
cd "$TMP"
# pasangan huruf kecil vs kapitalisasi lain, prefix
# sama: gabung sukses, JSON path persis tanpa field
# format, manifest isi identik (Nanna/Varuna)
pasangan89() { # akhiran-kecil akhiran-besar label
  "$BIN" "$TMP/repo-case-a" "$TMP/repo-case-b" \
    "$TMP/hasil89-$3-kecil" --archive "$TMP/arsip89-$3.$1" \
    --archive-prefix rilis/v1 --json > "$TMP/out89-$3-kecil.json" \
    || gagal "gabung --archive .$1 pasangan kapitalisasi harusnya lolos"
  "$BIN" "$TMP/repo-case-a" "$TMP/repo-case-b" \
    "$TMP/hasil89-$3-besar" --archive "$TMP/arsip89-$3.$2" \
    --archive-prefix rilis/v1 --json > "$TMP/out89-$3-besar.json" \
    || gagal "gabung --archive .$2 harusnya lolos setara .$1"
  grep -q "\"archive\":\"$TMP/arsip89-$3.$2\"" "$TMP/out89-$3-besar.json" \
    || gagal "json archive .$2 bukan path persis seperti diberikan"
  grep -q 'archive_format' "$TMP/out89-$3-besar.json" \
    && gagal "json .$2 tidak boleh punya field format arsip baru"
  [ -f "$TMP/arsip89-$3.$2" ] || gagal "berkas .$2 tidak jadi"
  python3 - "$TMP/arsip89-$3.$1" "$TMP/arsip89-$3.$2" "$1" <<'PY89' \
    || gagal "isi arsip .$2 tidak identik padanan .$1"
import hashlib, sys, tarfile, zipfile
kecil, besar, akhiran = sys.argv[1], sys.argv[2], sys.argv[3]
def manifest_tar(path):
    mode = {"tar": "r:", "tar.gz": "r:gz", "tgz": "r:gz",
            "tar.xz": "r:xz"}[akhiran]
    tf = tarfile.open(path, mode)
    hasil = []
    for m in tf.getmembers():
        isi = tf.extractfile(m).read() if m.isfile() else b""
        hasil.append((m.name, m.type, m.mode, m.size,
                      hashlib.sha256(isi).hexdigest(), m.linkname))
    return hasil
def manifest_zip(path):
    zf = zipfile.ZipFile(path)
    return [(i.filename, i.CRC, i.file_size, i.external_attr >> 16,
             hashlib.sha256(zf.read(i.filename)).hexdigest())
            for i in zf.infolist()]
manifest = manifest_zip if akhiran == "zip" else manifest_tar
a, b = manifest(kecil), manifest(besar)
assert a == b, (a, b)
nama = [e[0] for e in b]
assert "rilis/v1/repo-case-a/isi.txt" in nama, nama
assert not any("rahasia" in n for n in nama), nama
assert not any(".git/" in n for n in nama), nama
PY89
}
pasangan89 tar TAR tar
pasangan89 tar.gz Tar.Gz targz
pasangan89 tgz TGZ tgz
pasangan89 zip ZIP zip
if [ "$ADA_XZ88" = 1 ]; then
  pasangan89 tar.xz tar.XZ tarxz
fi
if [ "$ADA_ZSTD88" = 1 ]; then
  # tarfile tidak membaca zstd: dekompresi dulu,
  # lalu manifest tar-nya dibandingkan sama persis
  "$BIN" "$TMP/repo-case-a" "$TMP/repo-case-b" \
    "$TMP/hasil89-tarzst-kecil" --archive "$TMP/arsip89-tarzst.tar.zst" \
    --archive-prefix rilis/v1 > /dev/null \
    || gagal "gabung .tar.zst pasangan kapitalisasi harusnya lolos"
  "$BIN" "$TMP/repo-case-a" "$TMP/repo-case-b" \
    "$TMP/hasil89-tarzst-besar" --archive "$TMP/arsip89-tarzst.tar.ZST" \
    --archive-prefix rilis/v1 --json > "$TMP/out89-tarzst.json" \
    || gagal "gabung .tar.ZST harusnya lolos setara .tar.zst"
  grep -q "\"archive\":\"$TMP/arsip89-tarzst.tar.ZST\"" \
    "$TMP/out89-tarzst.json" \
    || gagal "json archive .tar.ZST bukan path persis seperti diberikan"
  zstd -dc "$TMP/arsip89-tarzst.tar.zst" > "$TMP/arsip89-tarzst-kecil.tar"
  zstd -dc "$TMP/arsip89-tarzst.tar.ZST" > "$TMP/arsip89-tarzst-besar.tar"
  python3 - "$TMP/arsip89-tarzst-kecil.tar" \
    "$TMP/arsip89-tarzst-besar.tar" <<'PY89' \
    || gagal "isi .tar.ZST tidak identik padanan .tar.zst"
import hashlib, sys, tarfile
def manifest(path):
    tf = tarfile.open(path, "r:")
    return [(m.name, m.type, m.mode, m.size,
             hashlib.sha256(
                 tf.extractfile(m).read() if m.isfile() else b""
             ).hexdigest(), m.linkname) for m in tf.getmembers()]
a, b = manifest(sys.argv[1]), manifest(sys.argv[2])
assert a == b, (a, b)
assert not any("rahasia" in e[0] for e in b), b
PY89
fi
# dry-run sepakat dengan gabung (Bestla): kapitalisasi
# sah diterima tanpa membuat berkas, label kanonis
"$BIN" "$TMP/repo-case-a" "$TMP/repo-case-b" "$TMP/hasil89-dry" \
  --archive "$TMP/arsip89-dry.Tar.Gz" --dry-run \
  > "$TMP/out89dry.txt" \
  || gagal "dry-run .Tar.Gz harusnya lolos"
grep -q "archive: $TMP/arsip89-dry.Tar.Gz" "$TMP/out89dry.txt" \
  || gagal "dry-run .Tar.Gz tidak menyebut path persis"
grep -q '(tar+gzip pohon commit gabungan' "$TMP/out89dry.txt" \
  || gagal "dry-run .Tar.Gz labelnya bukan tar+gzip kanonis"
[ ! -e "$TMP/arsip89-dry.Tar.Gz" ] || gagal "dry-run .Tar.Gz membuat berkas"
[ ! -e "$TMP/hasil89-dry" ] || gagal "dry-run .Tar.Gz membuat output"
"$BIN" "$TMP/repo-case-a" "$TMP/repo-case-b" "$TMP/hasil89-dry" \
  --archive "$TMP/.hasil.ZIP" --dry-run --json > "$TMP/out89dry.json" \
  || gagal "dry-run .hasil.ZIP harusnya lolos"
grep -q "\"archive\":\"$TMP/.hasil.ZIP\"" "$TMP/out89dry.json" \
  || gagal "dry-run json .hasil.ZIP bukan path persis"
"$BIN" "$TMP/repo-case-a" "$TMP/repo-case-b" "$TMP/hasil89-dry" \
  --archive "$TMP/hasil..ZIP" --dry-run > /dev/null \
  || gagal "dry-run hasil..ZIP harusnya lolos"
# invalid sama di dry-run dan gabung: nama dasar
# kosong/cuma titik, bertumpuk, format asing,
# ekor titik/spasi, tujuan sudah ada/di output
echo "sudah ada case" > "$TMP/arsip89-sudah-ada.ZIP"
mkdir -p "$TMP/hasil89-buruk"
arsip_buruk89() {
  "$BIN" "$TMP/repo-case-a" "$TMP/repo-case-b" "$TMP/hasil89-buruk" \
    --json "$@" > "$TMP/out89buruk.json" 2>/dev/null \
    && gagal "arsip kapitalisasi tidak sah [$*] harusnya gagal"
  grep -q '"code":"invalid_archive"' "$TMP/out89buruk.json" \
    || gagal "arsip kapitalisasi tidak sah [$*] tidak berkode invalid_archive"
  [ -z "$(ls -A "$TMP/hasil89-buruk")" ] \
    || gagal "arsip kapitalisasi tidak sah [$*] menulis output"
  "$BIN" "$TMP/repo-case-a" "$TMP/repo-case-b" "$TMP/hasil89-buruk" \
    --dry-run --json "$@" > "$TMP/out89buruk-dry.json" 2>/dev/null \
    && gagal "dry-run arsip tidak sah [$*] harusnya gagal sama"
  grep -q '"code":"invalid_archive"' "$TMP/out89buruk-dry.json" \
    || gagal "dry-run arsip tidak sah [$*] tidak berkode invalid_archive"
}
arsip_buruk89 --archive "$TMP/.ZIP"
arsip_buruk89 --archive "$TMP/.Tar.Gz"
arsip_buruk89 --archive "$TMP/..zip"
arsip_buruk89 --archive "$TMP/..tar.gz"
arsip_buruk89 --archive "$TMP/arsip89.TAR.GZ.ZIP"
arsip_buruk89 --archive "$TMP/arsip89.TGZ.ZIP"
arsip_buruk89 --archive "$TMP/arsip89.TAR.TGZ"
arsip_buruk89 --archive "$TMP/arsip89.RAR"
arsip_buruk89 --archive "$TMP/arsip89.ZIPX"
arsip_buruk89 --archive "$TMP/arsip89.ZIP "
arsip_buruk89 --archive "$TMP/arsip89.ZIP."
arsip_buruk89 --archive "$TMP/arsip89-sudah-ada.ZIP"
arsip_buruk89 --archive "$TMP/hasil89-buruk/arsip.ZIP"
[ "$(cat "$TMP/arsip89-sudah-ada.ZIP")" = "sudah ada case" ] \
  || gagal "tujuan .ZIP yang sudah ada berubah"
# paritas permukaan (Gna): kalimat kanonis yang sama
# di help dan README, man memuatnya bentuk roff +
# contoh campuran, completion ketiga shell tidak
# menyaring kapitalisasi, contoh CI menjalankan
# satu kasus campuran .Tar.Gz
"$BIN" --help > "$TMP/help89.txt" || gagal "help kapitalisasi gagal"
grep -qF 'Archive endings are case-insensitive; .ZIP, .Tar.Gz, and .TGZ are equivalent to their lower-case forms' \
  "$TMP/help89.txt" \
  || gagal "help tidak menyebut akhiran arsip tidak peka huruf"
grep -qF 'Archive endings are case-insensitive; `.ZIP`, `.Tar.Gz`,' \
  "$AKAR/README.md" \
  || gagal "README tidak menyebut akhiran arsip tidak peka huruf"
"$BIN" --man > "$TMP/man89.txt" || gagal "man kapitalisasi gagal"
grep -qF 'case\-insensitive' "$TMP/man89.txt" \
  || gagal "man tidak menyebut akhiran arsip tidak peka huruf"
grep -qF 'merged.Tar.Gz' "$TMP/man89.txt" \
  || gagal "man tidak memuat contoh .Tar.Gz"
"$BIN" --completion bash > "$TMP/completion89.bash"
mkdir -p "$TMP/comp89"
touch "$TMP/comp89/a.Tar.Gz" "$TMP/comp89/b.ZIP" \
  "$TMP/comp89/c.tar.XZ" "$TMP/comp89/d.RAR" \
  "$TMP/comp89/e.zip.backup"
( cd "$TMP/comp89" && bash -c '
    source "$1"
    COMP_WORDS=(hiji --archive ""); COMP_CWORD=2; _hiji
    printf "%s\n" "${COMPREPLY[@]}"
  ' _ "$TMP/completion89.bash" > "$TMP/comp89-hasil.txt" ) \
  || gagal "completion bash --archive kapitalisasi tidak jalan"
for berkas89 in a.Tar.Gz b.ZIP c.tar.XZ; do
  grep -qx "$berkas89" "$TMP/comp89-hasil.txt" \
    || gagal "completion bash tidak menyarankan $berkas89"
done
for berkas89 in d.RAR e.zip.backup; do
  grep -qx "$berkas89" "$TMP/comp89-hasil.txt" \
    && gagal "completion bash menyarankan $berkas89 yang ditolak"
done
"$BIN" --completion zsh > "$TMP/completion89.zsh"
grep -qF '*.[tT][aA][rR].[gG][zZ](-.)' "$TMP/completion89.zsh" \
  || gagal "completion zsh menyaring kapitalisasi akhiran"
"$BIN" --completion fish > "$TMP/completion89.fish"
grep -qF ' .Tar.Gz' "$TMP/completion89.fish" \
  || gagal "completion fish tidak mendaftar .Tar.Gz"
grep -qF ' .ZIP' "$TMP/completion89.fish" \
  || gagal "completion fish tidak mendaftar .ZIP"
grep -qF 'merged.Tar.Gz' "$AKAR/examples/ci.sh" \
  || gagal "contoh CI tidak menjalankan kasus campuran .Tar.Gz"
grep -qF 'case-insensitive' "$AKAR/examples/ci.sh" \
  || gagal "contoh CI tidak menyebut akhiran tidak peka huruf"

# 90. sumber reftable asli (run 29 Des 23.01, tim
# Zeus+Aegir+Ra): fixture git init --ref-format=reftable
# (git >= 2.45) dibuktikan benar-benar reftable
# (extensions.refstorage + folder .git/reftable, bukan
# lolos palsu), digabung campur sumber files seperti
# sumber biasa, riwayat + trailer Hiji-Source utuh,
# hasil format bawaan git setempat, dan --verify atas
# gabungan yang sama lolos; satu tes integrasi ini
# dipakai ulang gabung + verify. Git lebih tua dari
# 2.45 tidak bisa membaca repo reftable sama sekali,
# jadi sumber/output reftable ditolak berkode
# ref_format_unsupported di gabung, dry-run, dan
# verify (teks dan JSON) sebelum menulis; di mesin
# begitu fixture sukses memang tidak bisa dibuat,
# jadi yang dibuktikan jalur penolakannya dengan repo
# bertanda reftable di config-nya.
if [ -z "${DUKUNG50:-}" ]; then
  if git init -q --ref-format=reftable "$TMP/probe90" 2>/dev/null; then
    DUKUNG50=1
  else
    DUKUNG50=0
  fi
  rm -rf "$TMP/probe90"
fi
cd "$TMP"
buat_repo repo-files90 "isi files 90"
cd "$TMP"
if [ "$DUKUNG50" = "1" ]; then
  git init -q -b main --ref-format=reftable "$TMP/repo-rt90" \
    || gagal "fixture reftable tidak bisa dibuat"
  [ "$(git -C "$TMP/repo-rt90" config --get extensions.refstorage)" = "reftable" ] \
    || gagal "fixture 90 extensions.refstorage bukan reftable"
  [ -d "$TMP/repo-rt90/.git/reftable" ] \
    || gagal "fixture 90 tidak punya .git/reftable"
  if FORMAT90="$(git -C "$TMP/repo-rt90" rev-parse --show-ref-format 2>/dev/null)"; then
    [ "$FORMAT90" = "reftable" ] \
      || gagal "show-ref-format fixture 90: $FORMAT90"
  fi
  echo "isi reftable 90" > "$TMP/repo-rt90/isi.txt"
  git -C "$TMP/repo-rt90" add isi.txt
  git -C "$TMP/repo-rt90" commit -qm "commit repo-rt90"
  echo "kedua reftable 90" > "$TMP/repo-rt90/kedua.txt"
  git -C "$TMP/repo-rt90" add kedua.txt
  git -C "$TMP/repo-rt90" commit -qm "commit kedua repo-rt90"
  # dry-run campuran: ref_format per sumber jujur
  "$BIN" "$TMP/repo-rt90" "$TMP/repo-files90" "$TMP/hasil90" \
    --dry-run --json > "$TMP/out90dry.json" \
    || gagal "dry-run sumber reftable gagal"
  grep -q '"ref_format":"reftable"' "$TMP/out90dry.json" \
    || gagal "dry-run 90 sumber reftable tidak dilaporkan reftable"
  grep -q '"ref_format":"files"' "$TMP/out90dry.json" \
    || gagal "dry-run 90 sumber files tidak dilaporkan files"
  [ ! -e "$TMP/hasil90" ] || gagal "dry-run 90 menulis output"
  # gabung campuran tanpa --ref-format: hasil format
  # bawaan git setempat, riwayat kedua sumber utuh
  "$BIN" "$TMP/repo-rt90" "$TMP/repo-files90" "$TMP/hasil90" \
    --json > "$TMP/out90.json" \
    || gagal "gabung sumber reftable + files gagal"
  grep -q '"ok":true' "$TMP/out90.json" \
    || gagal "gabung 90 json tidak ok"
  [ "$(cat "$TMP/hasil90/repo-rt90/isi.txt")" = "isi reftable 90" ] \
    || gagal "isi folder sumber reftable salah"
  [ "$(cat "$TMP/hasil90/repo-files90/isi.txt")" = "isi files 90" ] \
    || gagal "isi folder sumber files salah"
  [ "$(git -C "$TMP/hasil90" rev-list --count HEAD)" = "5" ] \
    || gagal "riwayat gabungan 90 tidak utuh (2+2+merge)"
  [ "$(git -C "$TMP/hasil90" cat-file -p HEAD | grep -c '^parent ')" = "2" ] \
    || gagal "commit gabungan 90 parent bukan 2"
  [ "$(git -C "$TMP/hasil90" log -1 --format=%B | grep -c '^Hiji-Source: ')" = "2" ] \
    || gagal "trailer Hiji-Source gabungan 90 bukan 2"
  git -C "$TMP/hasil90" log --format=%s | grep -qx "commit repo-rt90" \
    || gagal "riwayat sumber reftable tidak terbawa"
  # verify atas gabungan yang sama, sumber reftable
  # dibaca lagi lewat git setempat
  "$BIN" --verify "$TMP/hasil90" "$TMP/repo-rt90" "$TMP/repo-files90" \
    --json > "$TMP/out90v.json" \
    || gagal "verify gabungan sumber reftable gagal"
  grep -q '"ok":true' "$TMP/out90v.json" \
    || gagal "verify 90 json tidak ok"
  grep -q '"ref_format":"reftable"' "$TMP/out90v.json" \
    || gagal "verify 90 sumber reftable tidak dilaporkan reftable"
  # contoh CI terpisah membuktikan jalur yang sama
  HIJI_BIN="$BIN" HIJI_WORK_DIR="$TMP/ci-rt90" HIJI_REFTABLE_REQUIRED=1 \
    "$AKAR/examples/ci-reftable.sh" > "$TMP/out90ci.txt" \
    || gagal "contoh CI reftable gagal di git pendukung"
  grep -q "ci reftable example ok" "$TMP/out90ci.txt" \
    || gagal "contoh CI reftable tidak melaporkan ok"
else
  echo "catatan: git setempat lebih tua dari 2.45, fixture reftable asli tidak bisa dibuat; yang dibuktikan penolakan ref_format_unsupported"
  buat_repo repo-rt90 "isi bertanda reftable 90"
  cd "$TMP"
  git -C "$TMP/repo-rt90" config extensions.refstorage reftable
  git -C "$TMP/repo-rt90" config core.repositoryformatversion 1
  mkdir -p "$TMP/repo-rt90/.git/reftable"
  # gabung, dry-run, verify sumber, verify output:
  # semua berkode ref_format_unsupported, JSON dan
  # teks, tidak ada output yang ditulis
  "$BIN" "$TMP/repo-rt90" "$TMP/repo-files90" "$TMP/hasil90" \
    --json > "$TMP/out90.json" 2>/dev/null \
    && gagal "gabung sumber reftable di git lama harusnya gagal"
  grep -q '"code":"ref_format_unsupported"' "$TMP/out90.json" \
    || gagal "gabung 90 git lama tidak berkode ref_format_unsupported"
  [ ! -e "$TMP/hasil90" ] || gagal "gabung 90 git lama menulis output"
  "$BIN" "$TMP/repo-rt90" "$TMP/repo-files90" "$TMP/hasil90" \
    --dry-run --json > "$TMP/out90dry.json" 2>/dev/null \
    && gagal "dry-run sumber reftable di git lama harusnya gagal"
  grep -q '"code":"ref_format_unsupported"' "$TMP/out90dry.json" \
    || gagal "dry-run 90 git lama tidak berkode ref_format_unsupported"
  [ ! -e "$TMP/hasil90" ] || gagal "dry-run 90 git lama menulis output"
  "$BIN" "$TMP/repo-rt90" "$TMP/repo-files90" "$TMP/hasil90" \
    > /dev/null 2> "$TMP/out90teks.txt" \
    && gagal "gabung teks sumber reftable di git lama harusnya gagal"
  grep -q "2.45" "$TMP/out90teks.txt" \
    || gagal "penolakan teks 90 tidak menyebut git 2.45"
  [ ! -e "$TMP/hasil90" ] || gagal "gabung teks 90 git lama menulis output"
  "$BIN" --verify "$TMP/repo-files90" "$TMP/repo-rt90" "$TMP/repo-files90" \
    --json > "$TMP/out90v.json" 2>/dev/null \
    && gagal "verify sumber reftable di git lama harusnya gagal"
  grep -q '"code":"ref_format_unsupported"' "$TMP/out90v.json" \
    || gagal "verify sumber 90 git lama tidak berkode ref_format_unsupported"
  "$BIN" --verify "$TMP/repo-rt90" "$TMP/repo-files90" "$TMP/repo-files90" \
    --json > "$TMP/out90vo.json" 2>/dev/null \
    && gagal "verify output reftable di git lama harusnya gagal"
  grep -q '"code":"ref_format_unsupported"' "$TMP/out90vo.json" \
    || gagal "verify output 90 git lama tidak berkode ref_format_unsupported"
  grep -q '"ref_format":"reftable"' "$TMP/out90vo.json" \
    || gagal "verify output 90 json ref_format bukan reftable"
  # sumber bare bertanda reftable sama ditolaknya
  git clone -q --bare "$TMP/repo-files90" "$TMP/repo-rt90.git" \
    || gagal "clone bare 90 gagal"
  printf '[extensions]\n\trefstorage = reftable\n' >> "$TMP/repo-rt90.git/config"
  "$BIN" "$TMP/repo-rt90.git" "$TMP/repo-files90" "$TMP/hasil90" \
    --json > "$TMP/out90bare.json" 2>/dev/null \
    && gagal "gabung sumber bare reftable di git lama harusnya gagal"
  grep -q '"code":"ref_format_unsupported"' "$TMP/out90bare.json" \
    || gagal "gabung bare 90 git lama tidak berkode ref_format_unsupported"
  [ ! -e "$TMP/hasil90" ] || gagal "gabung bare 90 git lama menulis output"
  # nilai refstorage ambigu tetap invalid_ref_storage,
  # terbaca dari berkas config walau git menolak repo
  printf '[extensions]\n\trefstorage = files\n' >> "$TMP/repo-rt90/.git/config"
  "$BIN" "$TMP/repo-rt90" "$TMP/repo-files90" "$TMP/hasil90" \
    --json > "$TMP/out90amb.json" 2>/dev/null \
    && gagal "refstorage ambigu di git lama harusnya gagal"
  grep -q '"code":"invalid_ref_storage"' "$TMP/out90amb.json" \
    || gagal "refstorage ambigu 90 tidak berkode invalid_ref_storage"
  [ ! -e "$TMP/hasil90" ] || gagal "refstorage ambigu 90 menulis output"
  # contoh CI terpisah melewati dengan jelas, dan
  # gagal bila diwajibkan membuktikan
  HIJI_BIN="$BIN" HIJI_WORK_DIR="$TMP/ci-rt90" \
    "$AKAR/examples/ci-reftable.sh" > "$TMP/out90ci.txt" \
    || gagal "contoh CI reftable di git lama harusnya skip exit 0"
  grep -q "ci reftable example skipped" "$TMP/out90ci.txt" \
    || gagal "contoh CI reftable tidak melaporkan skip di git lama"
  HIJI_BIN="$BIN" HIJI_WORK_DIR="$TMP/ci-rt90b" HIJI_REFTABLE_REQUIRED=1 \
    "$AKAR/examples/ci-reftable.sh" > /dev/null 2>&1 \
    && gagal "contoh CI reftable required di git lama harusnya gagal"
fi
# paritas permukaan: kode dan batas yang sama di
# help, man, README, contoh CI
"$BIN" --help > "$TMP/help90.txt" || gagal "help 90 gagal"
grep -q "ref_format_unsupported" "$TMP/help90.txt" \
  || gagal "help tidak menyebut ref_format_unsupported"
"$BIN" --man > "$TMP/man90.txt" || gagal "man 90 gagal"
grep -q "ref_format_unsupported" "$TMP/man90.txt" \
  || gagal "man tidak menyebut ref_format_unsupported"
grep -q "ref_format_unsupported" "$AKAR/README.md" \
  || gagal "README tidak menyebut ref_format_unsupported"
grep -q "ci-reftable.sh" "$AKAR/README.md" \
  || gagal "README tidak menaut contoh CI reftable"
grep -q "ref_format_unsupported" "$AKAR/examples/ci-reftable.sh" \
  || gagal "contoh CI reftable tidak menyebut ref_format_unsupported"

# 91. --archive <berkas.tar.bz2> (0.59.0, run
# 30 Des 00.01, tim Zeus+Aegir+Ra: Kratos/Thoth/
# Ares/Wukong/Nanna/Gna/Set/Bestla/Tefnut/
# Chandra/Varuna/Osiris): akhiran ketujuh yang
# sah, tidak peka huruf besar/kecil, nama dasar
# tidak kosong, akhiran bertumpuk ditolak
# invalid_archive, isi pohon sama akhiran lain
# (prefix/export-ignore/subst/symlink/
# executable identik), JSON archive tetap
# string/null tanpa field format, format git
# tar.bz2 dipakai bila git setempat
# mendaftarkannya dan selain itu tar yang sama
# dialirkan lewat bzip2 di PATH tingkat dipaku
# 6 tanpa env BZIP/BZIP2; tanpa keduanya gagal
# archive_format_unsupported sebelum berkas
# tujuan dibuat, gagal tengah aliran
# archive_failed tanpa arsip parsial tertinggal.
mkdir -p "$TMP/repo-bz2-a/sub" "$TMP/repo-bz2-b"
cd "$TMP/repo-bz2-a" && git init -q -b main
printf 'rahasia export-ignore\nversi.txt export-subst\n' > .gitattributes
echo "isi bz2 A" > isi.txt
echo "bersarang bz2 A" > sub/bersarang.txt
echo "jangan ikut arsip bz2" > rahasia
printf 'commit $Format:%%H$\n' > versi.txt
printf '#!/bin/sh\necho jalan\n' > jalan.sh && chmod +x jalan.sh
ln -s isi.txt tautan
git add . && git commit -qm "commit bz2 a"
cd "$TMP/repo-bz2-b" && git init -q -b main
echo "isi bz2 B" > isi.txt
git add . && git commit -qm "commit bz2 b"
cd "$TMP"
ADA_BZIP291=0; command -v bzip2 > /dev/null 2>&1 && ADA_BZIP291=1
[ "$ADA_BZIP291" = 1 ] \
  || echo "catatan: bzip2 tidak tersedia, sukses .tar.bz2 dilewati"
if [ "$ADA_BZIP291" = 1 ]; then
  # sukses .tar.bz2: JSON path persis tanpa field
  # format, magic BZh6 (tingkat dipaku 6, Varuna),
  # isi cocok pohon HEAD prefix bawaan, tanpa
  # .git, export-ignore absen, export-subst jadi
  # OID commit gabungan, symlink/executable utuh
  "$BIN" "$TMP/repo-bz2-a" "$TMP/repo-bz2-b" "$TMP/hasil-bz291" \
    --archive "$TMP/arsip91.tar.bz2" --stat --json \
    > "$TMP/out91.json" \
    || gagal "gabung --archive .tar.bz2 harusnya lolos"
  grep -q "\"archive\":\"$TMP/arsip91.tar.bz2\"" "$TMP/out91.json" \
    || gagal "json archive .tar.bz2 bukan path persis seperti diberikan"
  grep -q 'archive_format' "$TMP/out91.json" \
    && gagal "json .tar.bz2 tidak boleh punya field format arsip baru"
  grep -q '"basis":"empty_tree"' "$TMP/out91.json" \
    || gagal "json .tar.bz2 --stat basisnya bukan empty_tree"
  [ -f "$TMP/arsip91.tar.bz2" ] || gagal "berkas .tar.bz2 tidak jadi"
  git -C "$TMP/hasil-bz291" ls-tree -r --name-only HEAD \
    > "$TMP/pohon91.txt"
  OID91="$(git -C "$TMP/hasil-bz291" rev-parse HEAD)"
  python3 - "$TMP/arsip91.tar.bz2" "$TMP/pohon91.txt" "$OID91" <<'PY91' \
    || gagal "isi .tar.bz2 tidak cocok pohon HEAD"
import sys, tarfile
with open(sys.argv[1], "rb") as f:
    assert f.read(4) == b"BZh6", "bukan bzip2 tingkat 6"
tf = tarfile.open(sys.argv[1], "r:bz2")
anggota = tf.getmembers()
nama = [m.name for m in anggota]
assert nama, "tar.bz2 kosong"
assert all(n == "hasil-bz291" or n.startswith("hasil-bz291/")
           for n in nama), nama
assert not any(".git/" in n or n.startswith("/")
               or ".." in n.split("/") for n in nama), nama
assert not any("rahasia" in n for n in nama), nama
pohon = {l.strip() for l in open(sys.argv[2]) if l.strip()}
pohon.discard("repo-bz2-a/rahasia")
berkas = {m.name[len("hasil-bz291/"):] for m in anggota
          if m.isfile() or m.issym()}
assert berkas == pohon, (berkas, pohon)
isi = {m.name: tf.extractfile(m).read()
       for m in anggota if m.isfile()}
assert isi["hasil-bz291/repo-bz2-a/isi.txt"] == b"isi bz2 A\n"
assert isi["hasil-bz291/repo-bz2-b/isi.txt"] == b"isi bz2 B\n"
assert isi["hasil-bz291/repo-bz2-a/versi.txt"] == \
    ("commit " + sys.argv[3] + "\n").encode()
tautan = tf.getmember("hasil-bz291/repo-bz2-a/tautan")
assert tautan.issym() and tautan.linkname == "isi.txt", tautan
jalan = tf.getmember("hasil-bz291/repo-bz2-a/jalan.sh")
assert jalan.mode & 0o111, "bit executable hilang"
PY91
  # kapitalisasi .tar.BZ2 setara .tar.bz2: manifest
  # isi identik prefix sama, JSON path persis,
  # label ringkasan tar+bzip2 kanonis
  "$BIN" "$TMP/repo-bz2-a" "$TMP/repo-bz2-b" "$TMP/hasil-bz291-kecil" \
    --archive="$TMP/arsip91-pasangan.tar.bz2" \
    --archive-prefix rilis/v1 > /dev/null \
    || gagal "gabung .tar.bz2 pasangan kapitalisasi harusnya lolos"
  "$BIN" "$TMP/repo-bz2-a" "$TMP/repo-bz2-b" "$TMP/hasil-bz291-besar" \
    --archive="$TMP/arsip91-pasangan.tar.BZ2" \
    --archive-prefix rilis/v1 --json > "$TMP/out91besar.json" \
    || gagal "gabung .tar.BZ2 harusnya lolos setara .tar.bz2"
  grep -q "\"archive\":\"$TMP/arsip91-pasangan.tar.BZ2\"" \
    "$TMP/out91besar.json" \
    || gagal "json archive .tar.BZ2 bukan path persis seperti diberikan"
  grep -q 'archive_format' "$TMP/out91besar.json" \
    && gagal "json .tar.BZ2 tidak boleh punya field format arsip baru"
  "$BIN" "$TMP/repo-bz2-a" "$TMP/repo-bz2-b" "$TMP/hasil-bz291-label" \
    --archive "$TMP/arsip91-label.Tar.Bz2" > "$TMP/out91label.txt" \
    || gagal "gabung .Tar.Bz2 label harusnya lolos"
  grep -q '(tar+bzip2 pohon commit gabungan' "$TMP/out91label.txt" \
    || gagal "ringkasan sukses .Tar.Bz2 tidak menyebut tar+bzip2"
  # isi sama pohon dengan .tar.gz pasangan prefix sama
  "$BIN" "$TMP/repo-bz2-a" "$TMP/repo-bz2-b" "$TMP/hasil-gz91-pasangan" \
    --archive="$TMP/arsip91-pasangan.tar.gz" \
    --archive-prefix rilis/v1 > /dev/null \
    || gagal "gabung .tar.gz pasangan .tar.bz2 harusnya lolos"
  python3 - "$TMP/arsip91-pasangan.tar.bz2" \
    "$TMP/arsip91-pasangan.tar.BZ2" \
    "$TMP/arsip91-pasangan.tar.gz" <<'PY91' \
    || gagal "isi .tar.bz2/.tar.BZ2 tidak sama pohon dengan .tar.gz"
import hashlib, sys, tarfile
def manifest(path, mode):
    tf = tarfile.open(path, mode)
    return [(m.name, m.type, m.mode, m.size,
             hashlib.sha256(
                 tf.extractfile(m).read() if m.isfile() else b""
             ).hexdigest(), m.linkname) for m in tf.getmembers()]
bz2 = manifest(sys.argv[1], "r:bz2")
besar = manifest(sys.argv[2], "r:bz2")
targz = manifest(sys.argv[3], "r:gz")
# export-subst OID beda antar gabungan, jadi
# bandingkan tanpa isi versi.txt
tanpa = lambda ms: [(n, t, mo, sz, lk) if n.endswith("versi.txt")
                    else (n, t, mo, sz, h, lk)
                    for (n, t, mo, sz, h, lk) in ms]
assert tanpa(bz2) == tanpa(besar), (bz2, besar)
assert tanpa(bz2) == tanpa(targz), (bz2, targz)
assert any(n == "rilis/v1/repo-bz2-a/isi.txt" for n, *_ in bz2), bz2
PY91
fi
# dry-run: path + label kanonis + prefix final,
# tidak membuat berkas maupun output; JSON path
# persis tanpa field format
"$BIN" "$TMP/repo-bz2-a" "$TMP/repo-bz2-b" "$TMP/hasil-bz291-dry" \
  --archive "$TMP/arsip91-dry.tar.BZ2" --archive-prefix rilis/v1 \
  --dry-run > "$TMP/out91dry.txt" \
  || gagal "dry-run .tar.BZ2 harusnya lolos"
grep -q "archive: $TMP/arsip91-dry.tar.BZ2" "$TMP/out91dry.txt" \
  || gagal "dry-run .tar.BZ2 tidak menyebut path persis"
grep -q '(tar+bzip2 pohon commit gabungan' "$TMP/out91dry.txt" \
  || gagal "dry-run .tar.BZ2 tidak menyebut tar+bzip2"
grep -q 'awalan folder rilis/v1/' "$TMP/out91dry.txt" \
  || gagal "dry-run .tar.BZ2 tidak menyebut prefix final"
[ ! -e "$TMP/arsip91-dry.tar.BZ2" ] || gagal "dry-run .tar.BZ2 membuat berkas"
[ ! -e "$TMP/hasil-bz291-dry" ] || gagal "dry-run .tar.BZ2 membuat output"
"$BIN" "$TMP/repo-bz2-a" "$TMP/repo-bz2-b" "$TMP/hasil-bz291-dry" \
  --archive "arsip relatif91.tar.bz2" --dry-run --json \
  > "$TMP/out91dry.json" \
  || gagal "dry-run .tar.bz2 --json harusnya lolos"
grep -q '"archive":"arsip relatif91.tar.bz2"' "$TMP/out91dry.json" \
  || gagal "dry-run json .tar.bz2 bukan path persis seperti diberikan"
grep -q 'archive_format' "$TMP/out91dry.json" \
  && gagal "dry-run json .tar.bz2 punya field format arsip baru"
[ ! -e "$TMP/arsip relatif91.tar.bz2" ] \
  || gagal "dry-run json .tar.bz2 membuat berkas"
# invalid sama di gabung dan dry-run: nama dasar
# kosong/cuma titik, .bz2 saja, bertumpuk, ekor
# titik/spasi, tujuan sudah ada/di dalam output
echo "sudah ada bz2" > "$TMP/arsip91-sudah-ada.tar.bz2"
mkdir -p "$TMP/hasil-bz291-buruk"
arsip_buruk91() {
  "$BIN" "$TMP/repo-bz2-a" "$TMP/repo-bz2-b" "$TMP/hasil-bz291-buruk" \
    --json "$@" > "$TMP/out91buruk.json" 2>/dev/null \
    && gagal "arsip bz2 tidak sah [$*] harusnya gagal"
  grep -q '"code":"invalid_archive"' "$TMP/out91buruk.json" \
    || gagal "arsip bz2 tidak sah [$*] tidak berkode invalid_archive"
  [ -z "$(ls -A "$TMP/hasil-bz291-buruk")" ] \
    || gagal "arsip bz2 tidak sah [$*] menulis output"
  "$BIN" "$TMP/repo-bz2-a" "$TMP/repo-bz2-b" "$TMP/hasil-bz291-buruk" \
    --dry-run --json "$@" > "$TMP/out91buruk-dry.json" 2>/dev/null \
    && gagal "dry-run arsip bz2 tidak sah [$*] harusnya gagal sama"
  grep -q '"code":"invalid_archive"' "$TMP/out91buruk-dry.json" \
    || gagal "dry-run arsip bz2 tidak sah [$*] tidak berkode invalid_archive"
}
arsip_buruk91 --archive "$TMP/.tar.bz2"
arsip_buruk91 --archive "$TMP/..tar.bz2"
arsip_buruk91 --archive "$TMP/arsip91.bz2"
arsip_buruk91 --archive "$TMP/arsip91.tar.bz2.zip"
arsip_buruk91 --archive "$TMP/arsip91.tar.bz2.tgz"
arsip_buruk91 --archive "$TMP/arsip91.tar.bz2.gz"
arsip_buruk91 --archive "$TMP/arsip91.tar.bz2.bz2"
arsip_buruk91 --archive "$TMP/arsip91.Tar.Bz2.Zip"
arsip_buruk91 --archive "$TMP/arsip91.tar.bz2 "
arsip_buruk91 --archive "$TMP/arsip91.tar.bz2."
arsip_buruk91 --archive "$TMP/arsip91-sudah-ada.tar.bz2"
arsip_buruk91 --archive "$TMP/hasil-bz291-buruk/arsip.tar.bz2"
[ "$(cat "$TMP/arsip91-sudah-ada.tar.bz2")" = "sudah ada bz2" ] \
  || gagal "tujuan .tar.bz2 yang sudah ada berubah"
# bareng --verify ditolak, tidak membuat berkas
"$BIN" "$TMP/repo-bz2-a" "$TMP/repo-bz2-b" "$TMP/hasil-bz291-verify" \
  > /dev/null || gagal "gabung polos buat verify bz2 harusnya lolos"
"$BIN" --verify "$TMP/hasil-bz291-verify" \
  "$TMP/repo-bz2-a" "$TMP/repo-bz2-b" \
  --archive "$TMP/arsip91-verify.tar.bz2" --json \
  > "$TMP/out91verify.json" 2>/dev/null \
  && gagal "--verify --archive .tar.bz2 harusnya ditolak"
grep -q '"code":"invalid_archive"' "$TMP/out91verify.json" \
  || gagal "--verify --archive .tar.bz2 tidak berkode invalid_archive"
[ ! -e "$TMP/arsip91-verify.tar.bz2" ] \
  || gagal "--verify --archive .tar.bz2 membuat berkas"
# tanpa dukungan sama sekali (Ares/Tefnut): git
# shim --list cuma empat format lama dan bzip2
# shim rusak, jadi gagal
# archive_format_unsupported sebelum berkas
# tujuan dibuat, tanpa jatuh ke format lain,
# sedangkan .tar.gz tetap jalan di mesin sama
mkdir -p "$TMP/bin91-tanpa"
GIT_ASLI91="$(command -v git)"
cat > "$TMP/bin91-tanpa/git" <<SHIM91
#!/bin/sh
if [ "\$1" = archive ] && [ "\$2" = "--list" ]; then
  printf 'tar\ntgz\ntar.gz\nzip\n'
  exit 0
fi
exec "$GIT_ASLI91" "\$@"
SHIM91
printf '#!/bin/sh\nexit 1\n' > "$TMP/bin91-tanpa/bzip2"
chmod +x "$TMP/bin91-tanpa/git" "$TMP/bin91-tanpa/bzip2"
PATH="$TMP/bin91-tanpa:$PATH" "$BIN" "$TMP/repo-bz2-a" \
  "$TMP/repo-bz2-b" "$TMP/hasil91-tidakdidukung" \
  --archive "$TMP/arsip91-tidakdidukung.tar.bz2" \
  --json > "$TMP/out91tanpa.json" 2>/dev/null \
  && gagal ".tar.bz2 tanpa dukungan harusnya gagal"
grep -q '"code":"archive_format_unsupported"' "$TMP/out91tanpa.json" \
  || gagal "tanpa dukungan tar.bz2 tidak berkode archive_format_unsupported"
grep -q 'bzip2' "$TMP/out91tanpa.json" \
  || gagal "tanpa dukungan tar.bz2 tidak menyebut bzip2"
[ ! -e "$TMP/arsip91-tidakdidukung.tar.bz2" ] \
  || gagal "berkas tertinggal sesudah archive_format_unsupported .tar.bz2"
[ ! -e "$TMP/hasil91-tidakdidukung" ] \
  || gagal "output tertinggal sesudah archive_format_unsupported .tar.bz2"
PATH="$TMP/bin91-tanpa:$PATH" "$BIN" "$TMP/repo-bz2-a" "$TMP/repo-bz2-b" \
  "$TMP/hasil91-tanpa-gz" --archive "$TMP/arsip91-tanpa.tar.gz" \
  > /dev/null \
  || gagal ".tar.gz harusnya tetap jalan tanpa bzip2"
[ -f "$TMP/arsip91-tanpa.tar.gz" ] \
  || gagal "berkas .tar.gz pembanding tanpa bzip2 tidak jadi"
if [ "$ADA_BZIP291" = 1 ]; then
  BZIP2_ASLI91="$(command -v bzip2)"
  # pipa bzip2: argv persis -6 -c dan env
  # BZIP/BZIP2 suntikan tidak diteruskan (Osiris)
  mkdir -p "$TMP/bin91-catat"
  cp "$TMP/bin91-tanpa/git" "$TMP/bin91-catat/git"
  cat > "$TMP/bin91-catat/bzip2" <<SHIM91
#!/bin/sh
if [ "\$1" = "--version" ]; then
  exec "$BZIP2_ASLI91" --version
fi
printf '%s|%s|%s\n' "\$*" "\${BZIP:-}" "\${BZIP2:-}" \
  > "$TMP/bzip2-argv91.txt"
exec "$BZIP2_ASLI91" "\$@"
SHIM91
  chmod +x "$TMP/bin91-catat/git" "$TMP/bin91-catat/bzip2"
  BZIP=suntikan BZIP2=suntikan PATH="$TMP/bin91-catat:$PATH" \
    "$BIN" "$TMP/repo-bz2-a" "$TMP/repo-bz2-b" "$TMP/hasil91-catat" \
    --archive "$TMP/arsip91-catat.tar.bz2" > /dev/null \
    || gagal ".tar.bz2 lewat pipa bzip2 catat harusnya lolos"
  [ "$(cat "$TMP/bzip2-argv91.txt")" = "-6 -c||" ] \
    || gagal "argv/env bzip2 bukan -6 -c tanpa BZIP/BZIP2: $(cat "$TMP/bzip2-argv91.txt")"
  tar -tjf "$TMP/arsip91-catat.tar.bz2" \
    | grep -qx 'hasil91-catat/repo-bz2-a/isi.txt' \
    || gagal "isi .tar.bz2 pipa bzip2 salah"
  # format git kustom dipakai apa adanya: git
  # setempat mendaftarkan tar.bz2 lewat config
  # global, bzip2 di PATH sengaja rusak, jadi
  # sukses hanya mungkin lewat format git itu
  printf '#!/bin/sh\nexec "%s" -6 -c\n' "$BZIP2_ASLI91" \
    > "$TMP/bzip2-kustom91.sh"
  chmod +x "$TMP/bzip2-kustom91.sh"
  printf '[tar "tar.bz2"]\n\tcommand = %s\n' "$TMP/bzip2-kustom91.sh" \
    > "$TMP/gitconfig91"
  mkdir -p "$TMP/bin91-bz2rusak"
  cp "$TMP/bin91-tanpa/bzip2" "$TMP/bin91-bz2rusak/bzip2"
  PATH="$TMP/bin91-bz2rusak:$PATH" GIT_CONFIG_GLOBAL="$TMP/gitconfig91" \
    "$BIN" "$TMP/repo-bz2-a" "$TMP/repo-bz2-b" "$TMP/hasil91-gitformat" \
    --archive "$TMP/arsip91-gitformat.tar.bz2" > /dev/null \
    || gagal ".tar.bz2 lewat format git kustom harusnya lolos"
  tar -tjf "$TMP/arsip91-gitformat.tar.bz2" \
    | grep -qx 'hasil91-gitformat/repo-bz2-a/isi.txt' \
    || gagal "isi .tar.bz2 format git kustom salah"
  # gagal di tengah aliran: kompresor shim lolos
  # --version lalu menulis parsial dan gagal,
  # archive_failed, arsip parsial terhapus,
  # output bersih, pengulangan yang sama berhasil
  mkdir -p "$TMP/bin91-gagal"
  cp "$TMP/bin91-tanpa/git" "$TMP/bin91-gagal/git"
  cat > "$TMP/bin91-gagal/bzip2" <<'SHIM91'
#!/bin/sh
if [ "$1" = "--version" ]; then
  echo "bzip2 shim 91"
  exit 0
fi
printf 'parsial'
echo "shim bzip2 gagal di tengah" >&2
exit 1
SHIM91
  chmod +x "$TMP/bin91-gagal/git" "$TMP/bin91-gagal/bzip2"
  PATH="$TMP/bin91-gagal:$PATH" "$BIN" "$TMP/repo-bz2-a" \
    "$TMP/repo-bz2-b" "$TMP/hasil91-gagal" \
    --archive "$TMP/arsip91-gagal.tar.bz2" \
    --json > "$TMP/out91gagal.json" 2>/dev/null \
    && gagal ".tar.bz2 gagal tengah harusnya gagal"
  grep -q '"code":"archive_failed"' "$TMP/out91gagal.json" \
    || gagal "gagal tengah .tar.bz2 tidak berkode archive_failed"
  [ ! -e "$TMP/arsip91-gagal.tar.bz2" ] \
    || gagal "arsip .tar.bz2 parsial tertinggal sesudah archive_failed"
  [ ! -e "$TMP/hasil91-gagal" ] \
    || gagal "output tertinggal sesudah archive_failed .tar.bz2"
  "$BIN" "$TMP/repo-bz2-a" "$TMP/repo-bz2-b" \
    "$TMP/hasil91-gagal" --archive "$TMP/arsip91-gagal.tar.bz2" \
    > /dev/null \
    || gagal "pengulangan sesudah archive_failed .tar.bz2 harusnya lolos"
fi
# paritas permukaan: help, completion, man,
# README, contoh CI menyebut kelima belas akhiran
# serentak, tanpa daftar lama tertinggal
"$BIN" --help > "$TMP/help91.txt" || gagal "help bz2 gagal"
grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' \
  "$TMP/help91.txt" \
  || gagal "help tidak menyebut kelima belas akhiran arsip"
grep -qF 'archive_format_unsupported' "$TMP/help91.txt" \
  || gagal "help bz2 tidak menyebut archive_format_unsupported"
for shell91 in zsh fish; do
  "$BIN" --completion "$shell91" > "$TMP/completion91.txt" \
    || gagal "completion $shell91 bz2 gagal"
  grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' \
    "$TMP/completion91.txt" \
    || gagal "completion $shell91 tidak menyebut kelima belas akhiran"
done
"$BIN" --completion bash > "$TMP/completion91.bash"
grep -qF '*.[tT][aA][rR]|*.[tT][aA][rR].[gG][zZ]|*.[tT][gG][zZ]|*.[zZ][iI][pP]|*.[tT][aA][rR].[xX][zZ]|*.[tT][aA][rR].[zZ][sS][tT]|*.[tT][aA][rR].[bB][zZ]2|*.[tT][aA][rR].[lL][zZ]4|*.[tT][aA][rR].[bB][rR]|*.[tT][aA][rR].[lL][zZ][mM][aA]|*.[tT][aA][rR].7[zZ]|*.[tT][aA][rR].[zZ][pP][aA][qQ]|*.[tT][aA][rR].[rR][zZ]' \
  "$TMP/completion91.bash" \
  || gagal "completion bash tidak menyaring .tar.bz2"
mkdir -p "$TMP/comp91"
touch "$TMP/comp91/a.tar" "$TMP/comp91/b.tar.gz" \
  "$TMP/comp91/c.tgz" "$TMP/comp91/d.zip" \
  "$TMP/comp91/e.tar.xz" "$TMP/comp91/f.tar.zst" \
  "$TMP/comp91/g.tar.BZ2" "$TMP/comp91/h.bz2"
( cd "$TMP/comp91" && bash -c '
    source "$1"
    COMP_WORDS=(hiji --archive ""); COMP_CWORD=2; _hiji
    printf "%s\n" "${COMPREPLY[@]}"
  ' _ "$TMP/completion91.bash" > "$TMP/comp91-hasil.txt" ) \
  || gagal "completion bash --archive bz2 tidak jalan"
for berkas91 in a.tar b.tar.gz c.tgz d.zip e.tar.xz f.tar.zst g.tar.BZ2; do
  grep -qx "$berkas91" "$TMP/comp91-hasil.txt" \
    || gagal "completion bash tidak menyarankan $berkas91"
done
grep -qx 'h.bz2' "$TMP/comp91-hasil.txt" \
  && gagal "completion bash menyarankan h.bz2 yang ditolak"
"$BIN" --completion zsh > "$TMP/completion91.zsh"
grep -qF '_files -g "*.[tT][aA][rR](-.) *.[tT][aA][rR].[gG][zZ](-.) *.[tT][gG][zZ](-.) *.[zZ][iI][pP](-.) *.[tT][aA][rR].[xX][zZ](-.) *.[tT][aA][rR].[zZ][sS][tT](-.) *.[tT][aA][rR].[bB][zZ]2(-.) *.[tT][aA][rR].[lL][zZ]4(-.) *.[tT][aA][rR].[bB][rR](-.) *.[tT][aA][rR].[lL][zZ][mM][aA](-.) *.[tT][aA][rR].7[zZ](-.) *.[tT][aA][rR].[zZ][pP][aA][qQ](-.) *.[tT][aA][rR].[rR][zZ](-.) *.[tT][aA][rR].[lL][zZ][oO](-.) *.[tT][aA][rR].[lL][zZ](-.) *.[tT][aA][rR].[lL][rR][zZ](-.) *.[tT][xX][zZ](-.) *.[tT][bB][zZ]2(-.) *.[tT][zZ][sS][tT](-.) *.[tT][lL][zZ](-.) *.[tT][bB][zZ](-.)"' \
  "$TMP/completion91.zsh" \
  || gagal "completion zsh tidak menyaring .tar.bz2"
"$BIN" --completion fish > "$TMP/completion91.fish"
grep -qF '__fish_complete_suffix .tar' "$TMP/completion91.fish" \
  || gagal "completion fish tidak menyaring akhiran arsip"
grep -qF ' .tar.BZ2' "$TMP/completion91.fish" \
  || gagal "completion fish tidak mendaftar .tar.BZ2"
"$BIN" --man > "$TMP/man91.txt" || gagal "man bz2 gagal"
grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' \
  "$TMP/man91.txt" \
  || gagal "man tidak menyebut kelima belas akhiran arsip"
grep -qF 'merged.tar.bz2' "$TMP/man91.txt" \
  || gagal "man tidak memuat contoh .tar.bz2"
grep -qF "hiji repo-a repo-b merged --archive merged.tar.bz2 --json" \
  "$AKAR/README.md" || gagal "README tidak memuat contoh --archive .tar.bz2"
grep -qF ".tbz, in" "$AKAR/examples/ci.sh" \
  || gagal "contoh CI tidak menyebut kelima belas akhiran arsip"

# 92. --archive <berkas.tar.lz4> (0.60.0, run
# 30 Des 01.01, tim Zeus+Aegir+Ra): akhiran
# kedelapan yang sah, tidak peka huruf
# besar/kecil (.TAR.LZ4/.Tar.Lz4 diterima),
# nama dasar tidak kosong (.tar.lz4 polos
# ditolak), akhiran bertumpuk (.tar.lz4.zip,
# .tgz.lz4) dan .lz4 saja ditolak
# invalid_archive sebelum menulis; alat lz4
# dicari di PATH dan tanpa alat itu gagal
# archive_format_unsupported sebelum berkas
# tujuan dibuat; nama berkas/isi tidak pernah
# jadi argumen shell (argv kompresor persis
# -q -c, tar lewat stdin). Isi pohon sama
# akhiran lain (prefix/export-ignore/subst/
# symlink/executable identik), JSON archive
# tetap string/null tanpa field format.
# Catatan jujur: lz4 asli tidak ada di VM run
# ini, jadi kontrak proses dibuktikan stub
# terkendali di PATH (identitas cat, argv
# dicatat); bila lz4 asli ada, isi arsipnya
# dibuka dan diperiksa beneran di bawah.
mkdir -p "$TMP/repo-lz4-a/sub" "$TMP/repo-lz4-b"
cd "$TMP/repo-lz4-a" && git init -q -b main
printf 'rahasia export-ignore\nversi.txt export-subst\n' > .gitattributes
echo "isi lz4 A" > isi.txt
echo "bersarang lz4 A" > sub/bersarang.txt
echo "jangan ikut arsip lz4" > rahasia
printf 'commit $Format:%%H$\n' > versi.txt
printf '#!/bin/sh\necho jalan\n' > jalan.sh && chmod +x jalan.sh
ln -s isi.txt tautan
git add . && git commit -qm "commit lz4 a"
cd "$TMP/repo-lz4-b" && git init -q -b main
echo "isi lz4 B" > isi.txt
git add . && git commit -qm "commit lz4 b"
cd "$TMP"
ADA_LZ492=0; command -v lz4 > /dev/null 2>&1 && ADA_LZ492=1
[ "$ADA_LZ492" = 1 ] \
  || echo "catatan: lz4 asli tidak tersedia, isi .tar.lz4 dibuktikan stub terkendali"
if [ "$ADA_LZ492" = 1 ]; then
  # sukses .tar.lz4 asli: magic frame LZ4,
  # JSON path persis tanpa field format, isi
  # dibuka lz4 -dc cocok pohon HEAD
  "$BIN" "$TMP/repo-lz4-a" "$TMP/repo-lz4-b" "$TMP/hasil-lz492" \
    --archive "$TMP/arsip92.tar.lz4" --stat --json \
    > "$TMP/out92.json" \
    || gagal "gabung --archive .tar.lz4 harusnya lolos"
  grep -q "\"archive\":\"$TMP/arsip92.tar.lz4\"" "$TMP/out92.json" \
    || gagal "json archive .tar.lz4 bukan path persis seperti diberikan"
  grep -q 'archive_format' "$TMP/out92.json" \
    && gagal "json .tar.lz4 tidak boleh punya field format arsip baru"
  [ -f "$TMP/arsip92.tar.lz4" ] || gagal "berkas .tar.lz4 tidak jadi"
  git -C "$TMP/hasil-lz492" ls-tree -r --name-only HEAD \
    > "$TMP/pohon92.txt"
  OID92="$(git -C "$TMP/hasil-lz492" rev-parse HEAD)"
  lz4 -dc "$TMP/arsip92.tar.lz4" > "$TMP/arsip92.tar" \
    || gagal "lz4 -dc arsip92.tar.lz4 gagal"
  python3 - "$TMP/arsip92.tar.lz4" "$TMP/arsip92.tar" \
    "$TMP/pohon92.txt" "$OID92" <<'PY92' \
    || gagal "isi .tar.lz4 asli tidak cocok pohon HEAD"
import sys, tarfile
with open(sys.argv[1], "rb") as f:
    assert f.read(4) == b"\x04\x22\x4d\x18", "bukan frame LZ4"
tf = tarfile.open(sys.argv[2], "r:")
anggota = tf.getmembers()
nama = [m.name for m in anggota]
assert nama, "tar.lz4 kosong"
assert all(n == "hasil-lz492" or n.startswith("hasil-lz492/")
           for n in nama), nama
assert not any(".git/" in n or n.startswith("/")
               or ".." in n.split("/") for n in nama), nama
assert not any("rahasia" in n for n in nama), nama
pohon = {l.strip() for l in open(sys.argv[3]) if l.strip()}
pohon.discard("repo-lz4-a/rahasia")
berkas = {m.name[len("hasil-lz492/"):] for m in anggota
          if m.isfile() or m.issym()}
assert berkas == pohon, (berkas, pohon)
isi = {m.name: tf.extractfile(m).read()
       for m in anggota if m.isfile()}
assert isi["hasil-lz492/repo-lz4-a/isi.txt"] == b"isi lz4 A\n"
assert isi["hasil-lz492/repo-lz4-b/isi.txt"] == b"isi lz4 B\n"
assert isi["hasil-lz492/repo-lz4-a/versi.txt"] == \
    ("commit " + sys.argv[4] + "\n").encode()
tautan = tf.getmember("hasil-lz492/repo-lz4-a/tautan")
assert tautan.issym() and tautan.linkname == "isi.txt", tautan
jalan = tf.getmember("hasil-lz492/repo-lz4-a/jalan.sh")
assert jalan.mode & 0o111, "bit executable hilang"
PY92
fi
# stub terkendali: git shim --list cuma empat
# format lama, lz4 stub mencatat argv lalu
# meneruskan stdin apa adanya (cat), jadi isi
# berkas adalah tar polos yang bisa diperiksa
# dan kontrak prosesnya terbukti persis
mkdir -p "$TMP/bin92-stub"
GIT_ASLI92="$(command -v git)"
cat > "$TMP/bin92-stub/git" <<SHIM92
#!/bin/sh
if [ "\$1" = archive ] && [ "\$2" = "--list" ]; then
  printf 'tar\ntgz\ntar.gz\nzip\n'
  exit 0
fi
exec "$GIT_ASLI92" "\$@"
SHIM92
cat > "$TMP/bin92-stub/lz4" <<SHIM92
#!/bin/sh
if [ "\$1" = "--version" ]; then
  echo "lz4 stub 92"
  exit 0
fi
printf '%s\n' "\$*" > "$TMP/lz4-argv92.txt"
exec cat
SHIM92
chmod +x "$TMP/bin92-stub/git" "$TMP/bin92-stub/lz4"
PATH="$TMP/bin92-stub:$PATH" "$BIN" "$TMP/repo-lz4-a" \
  "$TMP/repo-lz4-b" "$TMP/hasil92-stub" \
  --archive "$TMP/arsip92-stub.tar.lz4" --json \
  > "$TMP/out92stub.json" \
  || gagal ".tar.lz4 lewat stub lz4 harusnya lolos"
[ "$(cat "$TMP/lz4-argv92.txt")" = "-q -c" ] \
  || gagal "argv lz4 bukan -q -c: $(cat "$TMP/lz4-argv92.txt")"
grep -q "\"archive\":\"$TMP/arsip92-stub.tar.lz4\"" \
  "$TMP/out92stub.json" \
  || gagal "json archive stub .tar.lz4 bukan path persis"
grep -q 'archive_format' "$TMP/out92stub.json" \
  && gagal "json stub .tar.lz4 punya field format arsip baru"
OID92S="$(git -C "$TMP/hasil92-stub" rev-parse HEAD)"
python3 - "$TMP/arsip92-stub.tar.lz4" "$OID92S" <<'PY92' \
  || gagal "isi tar lewat stub lz4 tidak cocok"
import sys, tarfile
tf = tarfile.open(sys.argv[1], "r:")
anggota = tf.getmembers()
nama = [m.name for m in anggota]
assert all(n == "hasil92-stub" or n.startswith("hasil92-stub/")
           for n in nama), nama
assert not any("rahasia" in n or ".git/" in n for n in nama), nama
isi = {m.name: tf.extractfile(m).read()
       for m in anggota if m.isfile()}
assert isi["hasil92-stub/repo-lz4-a/isi.txt"] == b"isi lz4 A\n"
assert isi["hasil92-stub/repo-lz4-b/isi.txt"] == b"isi lz4 B\n"
assert isi["hasil92-stub/repo-lz4-a/versi.txt"] == \
    ("commit " + sys.argv[2] + "\n").encode()
tautan = tf.getmember("hasil92-stub/repo-lz4-a/tautan")
assert tautan.issym() and tautan.linkname == "isi.txt", tautan
jalan = tf.getmember("hasil92-stub/repo-lz4-a/jalan.sh")
assert jalan.mode & 0o111, "bit executable hilang"
PY92
# kapitalisasi .TAR.LZ4/.Tar.Lz4 setara .tar.lz4:
# JSON path persis, label ringkasan tar+lz4
PATH="$TMP/bin92-stub:$PATH" "$BIN" "$TMP/repo-lz4-a" \
  "$TMP/repo-lz4-b" "$TMP/hasil92-besar" \
  --archive="$TMP/arsip92.TAR.LZ4" --json \
  > "$TMP/out92besar.json" \
  || gagal "gabung .TAR.LZ4 harusnya lolos setara .tar.lz4"
grep -q "\"archive\":\"$TMP/arsip92.TAR.LZ4\"" \
  "$TMP/out92besar.json" \
  || gagal "json archive .TAR.LZ4 bukan path persis seperti diberikan"
PATH="$TMP/bin92-stub:$PATH" "$BIN" "$TMP/repo-lz4-a" \
  "$TMP/repo-lz4-b" "$TMP/hasil92-label" \
  --archive "$TMP/arsip92-label.Tar.Lz4" > "$TMP/out92label.txt" \
  || gagal "gabung .Tar.Lz4 label harusnya lolos"
grep -q '(tar+lz4 pohon commit gabungan' "$TMP/out92label.txt" \
  || gagal "ringkasan sukses .Tar.Lz4 tidak menyebut tar+lz4"
# nama berkas berisi metakarakter shell tidak
# pernah jadi argumen shell: berkas jadi persis
# namanya, tidak ada berkas suntikan tercipta,
# argv lz4 tetap -q -c
PATH="$TMP/bin92-stub:$PATH" "$BIN" "$TMP/repo-lz4-a" \
  "$TMP/repo-lz4-b" "$TMP/hasil92-shell" \
  --archive "$TMP/arsip92 \$(touch pwn92).tar.lz4" > /dev/null \
  || gagal "gabung .tar.lz4 nama metakarakter harusnya lolos"
[ -f "$TMP/arsip92 \$(touch pwn92).tar.lz4" ] \
  || gagal "berkas .tar.lz4 nama metakarakter tidak jadi"
[ ! -e "$TMP/pwn92" ] && [ ! -e ./pwn92 ] \
  || gagal "nama berkas .tar.lz4 dieksekusi shell"
[ "$(cat "$TMP/lz4-argv92.txt")" = "-q -c" ] \
  || gagal "argv lz4 nama metakarakter bukan -q -c"
# dry-run: path + label kanonis + prefix final,
# tidak membuat berkas maupun output
"$BIN" "$TMP/repo-lz4-a" "$TMP/repo-lz4-b" "$TMP/hasil92-dry" \
  --archive "$TMP/arsip92-dry.tar.LZ4" --archive-prefix rilis/v1 \
  --dry-run > "$TMP/out92dry.txt" \
  || gagal "dry-run .tar.LZ4 harusnya lolos"
grep -q "archive: $TMP/arsip92-dry.tar.LZ4" "$TMP/out92dry.txt" \
  || gagal "dry-run .tar.LZ4 tidak menyebut path persis"
grep -q '(tar+lz4 pohon commit gabungan' "$TMP/out92dry.txt" \
  || gagal "dry-run .tar.LZ4 tidak menyebut tar+lz4"
grep -q 'awalan folder rilis/v1/' "$TMP/out92dry.txt" \
  || gagal "dry-run .tar.LZ4 tidak menyebut prefix final"
[ ! -e "$TMP/arsip92-dry.tar.LZ4" ] || gagal "dry-run .tar.LZ4 membuat berkas"
[ ! -e "$TMP/hasil92-dry" ] || gagal "dry-run .tar.LZ4 membuat output"
# invalid sama di gabung dan dry-run: nama dasar
# kosong/cuma titik, .lz4 saja, bertumpuk
# (.tar.lz4.zip/.tgz.lz4), ekor titik/spasi,
# tujuan sudah ada/di dalam output; semua
# invalid_archive sebelum menulis
echo "sudah ada lz4" > "$TMP/arsip92-sudah-ada.tar.lz4"
mkdir -p "$TMP/hasil92-buruk"
arsip_buruk92() {
  "$BIN" "$TMP/repo-lz4-a" "$TMP/repo-lz4-b" "$TMP/hasil92-buruk" \
    --json "$@" > "$TMP/out92buruk.json" 2>/dev/null \
    && gagal "arsip lz4 tidak sah [$*] harusnya gagal"
  grep -q '"code":"invalid_archive"' "$TMP/out92buruk.json" \
    || gagal "arsip lz4 tidak sah [$*] tidak berkode invalid_archive"
  [ -z "$(ls -A "$TMP/hasil92-buruk")" ] \
    || gagal "arsip lz4 tidak sah [$*] menulis output"
  "$BIN" "$TMP/repo-lz4-a" "$TMP/repo-lz4-b" "$TMP/hasil92-buruk" \
    --dry-run --json "$@" > "$TMP/out92buruk-dry.json" 2>/dev/null \
    && gagal "dry-run arsip lz4 tidak sah [$*] harusnya gagal sama"
  grep -q '"code":"invalid_archive"' "$TMP/out92buruk-dry.json" \
    || gagal "dry-run arsip lz4 tidak sah [$*] tidak berkode invalid_archive"
}
arsip_buruk92 --archive "$TMP/.tar.lz4"
arsip_buruk92 --archive "$TMP/..tar.lz4"
arsip_buruk92 --archive "$TMP/arsip92.lz4"
arsip_buruk92 --archive "$TMP/arsip92.tar.lz4.zip"
arsip_buruk92 --archive "$TMP/arsip92.tgz.lz4"
arsip_buruk92 --archive "$TMP/arsip92.tar.lz4.tgz"
arsip_buruk92 --archive "$TMP/arsip92.tar.lz4.gz"
arsip_buruk92 --archive "$TMP/arsip92.Tar.Lz4.Zip"
arsip_buruk92 --archive "$TMP/arsip92.tar.lz4 "
arsip_buruk92 --archive "$TMP/arsip92.tar.lz4."
arsip_buruk92 --archive "$TMP/arsip92-sudah-ada.tar.lz4"
arsip_buruk92 --archive "$TMP/hasil92-buruk/arsip.tar.lz4"
[ "$(cat "$TMP/arsip92-sudah-ada.tar.lz4")" = "sudah ada lz4" ] \
  || gagal "tujuan .tar.lz4 yang sudah ada berubah"
[ ! -e "$TMP/arsip92.tar.lz4.zip" ] \
  || gagal "arsip bertumpuk .tar.lz4.zip tertinggal"
# bareng --verify ditolak, tidak membuat berkas
"$BIN" "$TMP/repo-lz4-a" "$TMP/repo-lz4-b" "$TMP/hasil92-verify" \
  > /dev/null || gagal "gabung polos buat verify lz4 harusnya lolos"
"$BIN" --verify "$TMP/hasil92-verify" \
  "$TMP/repo-lz4-a" "$TMP/repo-lz4-b" \
  --archive "$TMP/arsip92-verify.tar.lz4" --json \
  > "$TMP/out92verify.json" 2>/dev/null \
  && gagal "--verify --archive .tar.lz4 harusnya ditolak"
grep -q '"code":"invalid_archive"' "$TMP/out92verify.json" \
  || gagal "--verify --archive .tar.lz4 tidak berkode invalid_archive"
[ ! -e "$TMP/arsip92-verify.tar.lz4" ] \
  || gagal "--verify --archive .tar.lz4 membuat berkas"
# alat lz4 tidak ada di PATH terkendali (cuma
# git shim --list empat format lama, tanpa lz4
# sama sekali): archive_format_unsupported
# sebelum berkas tujuan dibuat, tanpa jatuh ke
# format lain, .tar.gz tetap jalan di PATH sama
mkdir -p "$TMP/bin92-tanpa"
cp "$TMP/bin92-stub/git" "$TMP/bin92-tanpa/git"
chmod +x "$TMP/bin92-tanpa/git"
PATH="$TMP/bin92-tanpa" "$BIN" "$TMP/repo-lz4-a" \
  "$TMP/repo-lz4-b" "$TMP/hasil92-tidakdidukung" \
  --archive "$TMP/arsip92-tidakdidukung.tar.lz4" \
  --json > "$TMP/out92tanpa.json" 2>/dev/null \
  && gagal ".tar.lz4 tanpa alat lz4 harusnya gagal"
grep -q '"code":"archive_format_unsupported"' "$TMP/out92tanpa.json" \
  || gagal "tanpa alat lz4 tidak berkode archive_format_unsupported"
grep -q 'lz4' "$TMP/out92tanpa.json" \
  || gagal "tanpa alat lz4 tidak menyebut lz4"
[ ! -e "$TMP/arsip92-tidakdidukung.tar.lz4" ] \
  || gagal "berkas tertinggal sesudah archive_format_unsupported .tar.lz4"
[ ! -e "$TMP/hasil92-tidakdidukung" ] \
  || gagal "output tertinggal sesudah archive_format_unsupported .tar.lz4"
PATH="$TMP/bin92-tanpa" "$BIN" "$TMP/repo-lz4-a" "$TMP/repo-lz4-b" \
  "$TMP/hasil92-tanpa-gz" --archive "$TMP/arsip92-tanpa.tar.gz" \
  > /dev/null \
  || gagal ".tar.gz harusnya tetap jalan tanpa lz4"
[ -f "$TMP/arsip92-tanpa.tar.gz" ] \
  || gagal "berkas .tar.gz pembanding tanpa lz4 tidak jadi"
# gagal di tengah aliran: stub lolos --version
# lalu menulis parsial dan gagal, archive_failed,
# arsip parsial terhapus, output bersih
mkdir -p "$TMP/bin92-gagal"
cp "$TMP/bin92-stub/git" "$TMP/bin92-gagal/git"
cat > "$TMP/bin92-gagal/lz4" <<'SHIM92'
#!/bin/sh
if [ "$1" = "--version" ]; then
  echo "lz4 shim 92"
  exit 0
fi
printf 'parsial'
echo "shim lz4 gagal di tengah" >&2
exit 1
SHIM92
chmod +x "$TMP/bin92-gagal/git" "$TMP/bin92-gagal/lz4"
PATH="$TMP/bin92-gagal:$PATH" "$BIN" "$TMP/repo-lz4-a" \
  "$TMP/repo-lz4-b" "$TMP/hasil92-gagal" \
  --archive "$TMP/arsip92-gagal.tar.lz4" \
  --json > "$TMP/out92gagal.json" 2>/dev/null \
  && gagal ".tar.lz4 gagal tengah harusnya gagal"
grep -q '"code":"archive_failed"' "$TMP/out92gagal.json" \
  || gagal "gagal tengah .tar.lz4 tidak berkode archive_failed"
[ ! -e "$TMP/arsip92-gagal.tar.lz4" ] \
  || gagal "arsip .tar.lz4 parsial tertinggal sesudah archive_failed"
[ ! -e "$TMP/hasil92-gagal" ] \
  || gagal "output tertinggal sesudah archive_failed .tar.lz4"
# paritas permukaan: help, completion, man,
# README, contoh CI menyebut kelima belas akhiran
# serentak, tanpa daftar lama tertinggal
"$BIN" --help > "$TMP/help92.txt" || gagal "help lz4 gagal"
grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' \
  "$TMP/help92.txt" \
  || gagal "help tidak menyebut kelima belas akhiran arsip"
grep -qF 'archive_format_unsupported' "$TMP/help92.txt" \
  || gagal "help lz4 tidak menyebut archive_format_unsupported"
for shell92 in zsh fish; do
  "$BIN" --completion "$shell92" > "$TMP/completion92.txt" \
    || gagal "completion $shell92 lz4 gagal"
  grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' \
    "$TMP/completion92.txt" \
    || gagal "completion $shell92 tidak menyebut kelima belas akhiran"
done
"$BIN" --completion bash > "$TMP/completion92.bash"
grep -qF '*.[tT][aA][rR]|*.[tT][aA][rR].[gG][zZ]|*.[tT][gG][zZ]|*.[zZ][iI][pP]|*.[tT][aA][rR].[xX][zZ]|*.[tT][aA][rR].[zZ][sS][tT]|*.[tT][aA][rR].[bB][zZ]2|*.[tT][aA][rR].[lL][zZ]4|*.[tT][aA][rR].[bB][rR]|*.[tT][aA][rR].[lL][zZ][mM][aA]|*.[tT][aA][rR].7[zZ]|*.[tT][aA][rR].[zZ][pP][aA][qQ]|*.[tT][aA][rR].[rR][zZ]' \
  "$TMP/completion92.bash" \
  || gagal "completion bash tidak menyaring .tar.lz4"
mkdir -p "$TMP/comp92"
touch "$TMP/comp92/a.tar" "$TMP/comp92/b.tar.gz" \
  "$TMP/comp92/c.tgz" "$TMP/comp92/d.zip" \
  "$TMP/comp92/e.tar.xz" "$TMP/comp92/f.tar.zst" \
  "$TMP/comp92/g.tar.bz2" "$TMP/comp92/h.tar.LZ4" \
  "$TMP/comp92/i.lz4"
( cd "$TMP/comp92" && bash -c '
    source "$1"
    COMP_WORDS=(hiji --archive ""); COMP_CWORD=2; _hiji
    printf "%s\n" "${COMPREPLY[@]}"
  ' _ "$TMP/completion92.bash" > "$TMP/comp92-hasil.txt" ) \
  || gagal "completion bash --archive lz4 tidak jalan"
for berkas92 in a.tar b.tar.gz c.tgz d.zip e.tar.xz f.tar.zst g.tar.bz2 h.tar.LZ4; do
  grep -qx "$berkas92" "$TMP/comp92-hasil.txt" \
    || gagal "completion bash tidak menyarankan $berkas92"
done
grep -qx 'i.lz4' "$TMP/comp92-hasil.txt" \
  && gagal "completion bash menyarankan i.lz4 yang ditolak"
"$BIN" --completion zsh > "$TMP/completion92.zsh"
grep -qF '_files -g "*.[tT][aA][rR](-.) *.[tT][aA][rR].[gG][zZ](-.) *.[tT][gG][zZ](-.) *.[zZ][iI][pP](-.) *.[tT][aA][rR].[xX][zZ](-.) *.[tT][aA][rR].[zZ][sS][tT](-.) *.[tT][aA][rR].[bB][zZ]2(-.) *.[tT][aA][rR].[lL][zZ]4(-.) *.[tT][aA][rR].[bB][rR](-.) *.[tT][aA][rR].[lL][zZ][mM][aA](-.) *.[tT][aA][rR].7[zZ](-.) *.[tT][aA][rR].[zZ][pP][aA][qQ](-.) *.[tT][aA][rR].[rR][zZ](-.) *.[tT][aA][rR].[lL][zZ][oO](-.) *.[tT][aA][rR].[lL][zZ](-.) *.[tT][aA][rR].[lL][rR][zZ](-.) *.[tT][xX][zZ](-.) *.[tT][bB][zZ]2(-.) *.[tT][zZ][sS][tT](-.) *.[tT][lL][zZ](-.) *.[tT][bB][zZ](-.)"' \
  "$TMP/completion92.zsh" \
  || gagal "completion zsh tidak menyaring .tar.lz4"
"$BIN" --completion fish > "$TMP/completion92.fish"
grep -qF '__fish_complete_suffix .tar' "$TMP/completion92.fish" \
  || gagal "completion fish tidak menyaring akhiran arsip"
grep -qF ' .tar.LZ4' "$TMP/completion92.fish" \
  || gagal "completion fish tidak mendaftar .tar.LZ4"
"$BIN" --man > "$TMP/man92.txt" || gagal "man lz4 gagal"
grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' \
  "$TMP/man92.txt" \
  || gagal "man tidak menyebut kelima belas akhiran arsip"
grep -qF 'merged.tar.lz4' "$TMP/man92.txt" \
  || gagal "man tidak memuat contoh .tar.lz4"
grep -qF "hiji repo-a repo-b merged --archive merged.tar.lz4 --json" \
  "$AKAR/README.md" || gagal "README tidak memuat contoh --archive .tar.lz4"
grep -qF ".tbz, in" "$AKAR/examples/ci.sh" \
  || gagal "contoh CI tidak menyebut kelima belas akhiran arsip"

# 93. --archive <berkas.tar.br> (0.61.0, run
# 30 Des 02.01, tim Zeus+Aegir+Ra):
# akhiran kesembilan yang sah, tidak peka huruf
# besar/kecil (.TAR.BR/.Tar.Br diterima, sejajar
# akhiran lain sejak 0.57.1), nama dasar tidak
# kosong (.tar.br polos ditolak), akhiran
# bertumpuk (.tar.br.zip, .tgz.br) dan .br saja
# ditolak invalid_archive sebelum menulis;
# format git kustom tar.br dipakai lebih dulu
# bila terdaftar, selain itu tar dialirkan lewat
# alat brotli di PATH kualitas dipaku 6
# (Izanagi, argv persis -q 6 -c, tanpa shell,
# nama berkas/isi tidak pernah jadi argumen);
# tanpa keduanya gagal
# archive_format_unsupported sebelum berkas
# tujuan dibuat, tanpa jatuh ke format lain;
# gagal di tengah aliran archive_failed tanpa
# arsip parsial/output tertinggal. Isi pohon
# sama akhiran lain (prefix/export-ignore/
# subst/symlink/executable identik), JSON
# archive tetap string/null tanpa field format,
# tanpa janji ukuran/kecepatan lebih baik.
# Catatan jujur: brotli asli tidak ada di VM run
# ini, jadi kontrak proses dibuktikan stub
# terkendali di PATH (identitas cat, argv
# dicatat); bila brotli asli ada, isi arsipnya
# dibuka dan diperiksa beneran di bawah.
mkdir -p "$TMP/repo-br-a/sub" "$TMP/repo-br-b"
cd "$TMP/repo-br-a" && git init -q -b main
printf 'rahasia export-ignore\nversi.txt export-subst\n' > .gitattributes
echo "isi br A" > isi.txt
echo "bersarang br A" > sub/bersarang.txt
echo "jangan ikut arsip br" > rahasia
printf 'commit $Format:%%H$\n' > versi.txt
printf '#!/bin/sh\necho jalan\n' > jalan.sh && chmod +x jalan.sh
ln -s isi.txt tautan
git add . && git commit -qm "commit br a"
cd "$TMP/repo-br-b" && git init -q -b main
echo "isi br B" > isi.txt
git add . && git commit -qm "commit br b"
cd "$TMP"
ADA_BROTLI93=0; command -v brotli > /dev/null 2>&1 && ADA_BROTLI93=1
[ "$ADA_BROTLI93" = 1 ] \
  || echo "catatan: brotli asli tidak tersedia, isi .tar.br dibuktikan stub terkendali"
if [ "$ADA_BROTLI93" = 1 ]; then
  # sukses .tar.br asli: JSON path persis tanpa
  # field format, isi dibuka brotli -dc cocok
  # manifest pohon HEAD (export-ignore keluar,
  # export-subst terganti), --stat ikut jalan
  "$BIN" "$TMP/repo-br-a" "$TMP/repo-br-b" "$TMP/hasil-br93" \
    --archive "$TMP/arsip93.tar.br" --stat --json \
    > "$TMP/out93.json" \
    || gagal "gabung --archive .tar.br harusnya lolos"
  grep -q "\"archive\":\"$TMP/arsip93.tar.br\"" "$TMP/out93.json" \
    || gagal "json archive .tar.br bukan path persis seperti diberikan"
  grep -q 'archive_format' "$TMP/out93.json" \
    && gagal "json .tar.br tidak boleh punya field format arsip baru"
  [ -f "$TMP/arsip93.tar.br" ] || gagal "berkas .tar.br tidak jadi"
  git -C "$TMP/hasil-br93" ls-tree -r --name-only HEAD \
    > "$TMP/pohon93.txt"
  OID93="$(git -C "$TMP/hasil-br93" rev-parse HEAD)"
  brotli -dc "$TMP/arsip93.tar.br" > "$TMP/arsip93.tar" \
    || gagal "brotli -dc arsip93.tar.br gagal"
  python3 - "$TMP/arsip93.tar" "$TMP/pohon93.txt" "$OID93" <<'PY93' \
    || gagal "isi .tar.br asli tidak cocok pohon HEAD"
import sys, tarfile
tf = tarfile.open(sys.argv[1], "r:")
anggota = tf.getmembers()
nama = [m.name for m in anggota]
assert nama, "tar.br kosong"
assert all(n == "hasil-br93" or n.startswith("hasil-br93/")
           for n in nama), nama
assert not any(".git/" in n or n.startswith("/")
               or ".." in n.split("/") for n in nama), nama
assert not any("rahasia" in n for n in nama), nama
pohon = {l.strip() for l in open(sys.argv[2]) if l.strip()}
pohon.discard("repo-br-a/rahasia")
berkas = {m.name[len("hasil-br93/"):] for m in anggota
          if m.isfile() or m.issym()}
assert berkas == pohon, (berkas, pohon)
isi = {m.name: tf.extractfile(m).read()
       for m in anggota if m.isfile()}
assert isi["hasil-br93/repo-br-a/isi.txt"] == b"isi br A\n"
assert isi["hasil-br93/repo-br-b/isi.txt"] == b"isi br B\n"
assert isi["hasil-br93/repo-br-a/versi.txt"] == \
    ("commit " + sys.argv[3] + "\n").encode()
tautan = tf.getmember("hasil-br93/repo-br-a/tautan")
assert tautan.issym() and tautan.linkname == "isi.txt", tautan
jalan = tf.getmember("hasil-br93/repo-br-a/jalan.sh")
assert jalan.mode & 0o111, "bit executable hilang"
PY93
fi
# stub terkendali: git shim --list cuma empat
# format lama, brotli stub mencatat argv lalu
# meneruskan stdin apa adanya (cat), jadi isi
# berkas adalah tar polos yang bisa diperiksa
# dan kontrak prosesnya terbukti persis
mkdir -p "$TMP/bin93-stub"
GIT_ASLI93="$(command -v git)"
cat > "$TMP/bin93-stub/git" <<SHIM93
#!/bin/sh
if [ "\$1" = archive ] && [ "\$2" = "--list" ]; then
  printf 'tar\ntgz\ntar.gz\nzip\n'
  exit 0
fi
exec "$GIT_ASLI93" "\$@"
SHIM93
cat > "$TMP/bin93-stub/brotli" <<SHIM93
#!/bin/sh
if [ "\$1" = "--version" ]; then
  echo "brotli stub 93"
  exit 0
fi
printf '%s\n' "\$*" > "$TMP/brotli-argv93.txt"
exec cat
SHIM93
chmod +x "$TMP/bin93-stub/git" "$TMP/bin93-stub/brotli"
PATH="$TMP/bin93-stub:$PATH" "$BIN" "$TMP/repo-br-a" \
  "$TMP/repo-br-b" "$TMP/hasil93-stub" \
  --archive "$TMP/arsip93-stub.tar.br" --stat --json \
  > "$TMP/out93stub.json" \
  || gagal ".tar.br lewat stub brotli harusnya lolos"
[ "$(cat "$TMP/brotli-argv93.txt")" = "-q 6 -c" ] \
  || gagal "argv brotli bukan -q 6 -c: $(cat "$TMP/brotli-argv93.txt")"
grep -q "\"archive\":\"$TMP/arsip93-stub.tar.br\"" \
  "$TMP/out93stub.json" \
  || gagal "json archive stub .tar.br bukan path persis"
grep -q 'archive_format' "$TMP/out93stub.json" \
  && gagal "json stub .tar.br punya field format arsip baru"
OID93S="$(git -C "$TMP/hasil93-stub" rev-parse HEAD)"
python3 - "$TMP/arsip93-stub.tar.br" "$OID93S" <<'PY93' \
  || gagal "isi tar lewat stub brotli tidak cocok"
import sys, tarfile
tf = tarfile.open(sys.argv[1], "r:")
anggota = tf.getmembers()
nama = [m.name for m in anggota]
assert all(n == "hasil93-stub" or n.startswith("hasil93-stub/")
           for n in nama), nama
assert not any("rahasia" in n or ".git/" in n for n in nama), nama
isi = {m.name: tf.extractfile(m).read()
       for m in anggota if m.isfile()}
assert isi["hasil93-stub/repo-br-a/isi.txt"] == b"isi br A\n"
assert isi["hasil93-stub/repo-br-b/isi.txt"] == b"isi br B\n"
assert isi["hasil93-stub/repo-br-a/versi.txt"] == \
    ("commit " + sys.argv[2] + "\n").encode()
tautan = tf.getmember("hasil93-stub/repo-br-a/tautan")
assert tautan.issym() and tautan.linkname == "isi.txt", tautan
jalan = tf.getmember("hasil93-stub/repo-br-a/jalan.sh")
assert jalan.mode & 0o111, "bit executable hilang"
PY93
# format git kustom tar.br terdaftar dipakai
# lebih dulu: git shim mendaftar tar.br dan
# melayani --format=tar.br sebagai tar polos,
# brotli stub di PATH yang sama gagal bila
# dipanggil dan mencatat panggilan; gabung
# harus lolos tanpa brotli tersentuh
mkdir -p "$TMP/bin93-kustom"
cat > "$TMP/bin93-kustom/git" <<SHIM93
#!/bin/sh
if [ "\$1" = archive ] && [ "\$2" = "--list" ]; then
  printf 'tar\ntgz\ntar.gz\nzip\ntar.br\n'
  exit 0
fi
if [ "\$1" = archive ]; then
  case "\$2" in
    --format=tar.br)
      shift 2
      exec "$GIT_ASLI93" archive --format=tar "\$@"
      ;;
  esac
fi
exec "$GIT_ASLI93" "\$@"
SHIM93
cat > "$TMP/bin93-kustom/brotli" <<SHIM93
#!/bin/sh
printf '%s\n' "\$*" > "$TMP/brotli-kustom-dipanggil93.txt"
echo "brotli stub kustom tidak boleh dipanggil" >&2
exit 1
SHIM93
chmod +x "$TMP/bin93-kustom/git" "$TMP/bin93-kustom/brotli"
PATH="$TMP/bin93-kustom" "$BIN" "$TMP/repo-br-a" \
  "$TMP/repo-br-b" "$TMP/hasil93-kustom" \
  --archive "$TMP/arsip93-kustom.tar.br" --json \
  > "$TMP/out93kustom.json" \
  || gagal ".tar.br format git kustom harusnya lolos tanpa brotli"
[ ! -e "$TMP/brotli-kustom-dipanggil93.txt" ] \
  || gagal "brotli dipanggil padahal format git kustom tar.br terdaftar"
[ -s "$TMP/arsip93-kustom.tar.br" ] \
  || gagal "berkas .tar.br format git kustom tidak jadi"
python3 - "$TMP/arsip93-kustom.tar.br" <<'PY93' \
  || gagal "isi tar format git kustom tidak cocok"
import sys, tarfile
tf = tarfile.open(sys.argv[1], "r:")
nama = [m.name for m in tf.getmembers()]
assert all(n == "hasil93-kustom" or n.startswith("hasil93-kustom/")
           for n in nama), nama
assert not any("rahasia" in n or ".git/" in n for n in nama), nama
PY93
# kapitalisasi .TAR.BR/.Tar.Br setara .tar.br:
# JSON path persis, label ringkasan tar+brotli
PATH="$TMP/bin93-stub:$PATH" "$BIN" "$TMP/repo-br-a" \
  "$TMP/repo-br-b" "$TMP/hasil93-besar" \
  --archive="$TMP/arsip93.TAR.BR" --json \
  > "$TMP/out93besar.json" \
  || gagal "gabung .TAR.BR harusnya lolos setara .tar.br"
grep -q "\"archive\":\"$TMP/arsip93.TAR.BR\"" \
  "$TMP/out93besar.json" \
  || gagal "json archive .TAR.BR bukan path persis seperti diberikan"
PATH="$TMP/bin93-stub:$PATH" "$BIN" "$TMP/repo-br-a" \
  "$TMP/repo-br-b" "$TMP/hasil93-label" \
  --archive "$TMP/arsip93-label.Tar.Br" > "$TMP/out93label.txt" \
  || gagal "gabung .Tar.Br label harusnya lolos"
grep -q '(tar+brotli pohon commit gabungan' "$TMP/out93label.txt" \
  || gagal "ringkasan sukses .Tar.Br tidak menyebut tar+brotli"
# nama berkas berisi metakarakter shell tidak
# pernah jadi argumen shell: berkas jadi persis
# namanya, tidak ada berkas suntikan tercipta,
# argv brotli tetap -q 6 -c
PATH="$TMP/bin93-stub:$PATH" "$BIN" "$TMP/repo-br-a" \
  "$TMP/repo-br-b" "$TMP/hasil93-shell" \
  --archive "$TMP/arsip93 \$(touch pwn93).tar.br" > /dev/null \
  || gagal "gabung .tar.br nama metakarakter harusnya lolos"
[ -f "$TMP/arsip93 \$(touch pwn93).tar.br" ] \
  || gagal "berkas .tar.br nama metakarakter tidak jadi"
[ ! -e "$TMP/pwn93" ] && [ ! -e ./pwn93 ] \
  || gagal "nama berkas .tar.br dieksekusi shell"
[ "$(cat "$TMP/brotli-argv93.txt")" = "-q 6 -c" ] \
  || gagal "argv brotli nama metakarakter bukan -q 6 -c"
# dry-run: path + label kanonis + prefix final,
# tidak membuat berkas maupun output
"$BIN" "$TMP/repo-br-a" "$TMP/repo-br-b" "$TMP/hasil93-dry" \
  --archive "$TMP/arsip93-dry.tar.BR" --archive-prefix rilis/v1 \
  --dry-run > "$TMP/out93dry.txt" \
  || gagal "dry-run .tar.BR harusnya lolos"
grep -q "archive: $TMP/arsip93-dry.tar.BR" "$TMP/out93dry.txt" \
  || gagal "dry-run .tar.BR tidak menyebut path persis"
grep -q '(tar+brotli pohon commit gabungan' "$TMP/out93dry.txt" \
  || gagal "dry-run .tar.BR tidak menyebut tar+brotli"
grep -q 'awalan folder rilis/v1/' "$TMP/out93dry.txt" \
  || gagal "dry-run .tar.BR tidak menyebut prefix final"
[ ! -e "$TMP/arsip93-dry.tar.BR" ] || gagal "dry-run .tar.BR membuat berkas"
[ ! -e "$TMP/hasil93-dry" ] || gagal "dry-run .tar.BR membuat output"
# invalid sama di gabung dan dry-run: nama dasar
# kosong/cuma titik, .br saja, bertumpuk
# (.tar.br.zip/.tgz.br), ekor titik/spasi,
# tujuan sudah ada/di dalam output; semua
# invalid_archive sebelum menulis
echo "sudah ada br" > "$TMP/arsip93-sudah-ada.tar.br"
mkdir -p "$TMP/hasil93-buruk"
arsip_buruk93() {
  "$BIN" "$TMP/repo-br-a" "$TMP/repo-br-b" "$TMP/hasil93-buruk" \
    --json "$@" > "$TMP/out93buruk.json" 2>/dev/null \
    && gagal "arsip br tidak sah [$*] harusnya gagal"
  grep -q '"code":"invalid_archive"' "$TMP/out93buruk.json" \
    || gagal "arsip br tidak sah [$*] tidak berkode invalid_archive"
  [ -z "$(ls -A "$TMP/hasil93-buruk")" ] \
    || gagal "arsip br tidak sah [$*] menulis output"
  "$BIN" "$TMP/repo-br-a" "$TMP/repo-br-b" "$TMP/hasil93-buruk" \
    --dry-run --json "$@" > "$TMP/out93buruk-dry.json" 2>/dev/null \
    && gagal "dry-run arsip br tidak sah [$*] harusnya gagal sama"
  grep -q '"code":"invalid_archive"' "$TMP/out93buruk-dry.json" \
    || gagal "dry-run arsip br tidak sah [$*] tidak berkode invalid_archive"
}
arsip_buruk93 --archive "$TMP/.tar.br"
arsip_buruk93 --archive "$TMP/..tar.br"
arsip_buruk93 --archive "$TMP/arsip93.br"
arsip_buruk93 --archive "$TMP/arsip93.tar.br.zip"
arsip_buruk93 --archive "$TMP/arsip93.tgz.br"
arsip_buruk93 --archive "$TMP/arsip93.tar.br.tgz"
arsip_buruk93 --archive "$TMP/arsip93.tar.br.gz"
arsip_buruk93 --archive "$TMP/arsip93.tar.br.backup"
arsip_buruk93 --archive "$TMP/arsip93.Tar.Br.Zip"
arsip_buruk93 --archive "$TMP/arsip93.tar.br "
arsip_buruk93 --archive "$TMP/arsip93.tar.br."
arsip_buruk93 --archive "$TMP/arsip93-sudah-ada.tar.br"
arsip_buruk93 --archive "$TMP/hasil93-buruk/arsip.tar.br"
[ "$(cat "$TMP/arsip93-sudah-ada.tar.br")" = "sudah ada br" ] \
  || gagal "tujuan .tar.br yang sudah ada berubah"
[ ! -e "$TMP/arsip93.tar.br.zip" ] \
  || gagal "arsip bertumpuk .tar.br.zip tertinggal"
# bareng --verify ditolak, tidak membuat berkas
"$BIN" "$TMP/repo-br-a" "$TMP/repo-br-b" "$TMP/hasil93-verify" \
  > /dev/null || gagal "gabung polos buat verify br harusnya lolos"
"$BIN" --verify "$TMP/hasil93-verify" \
  "$TMP/repo-br-a" "$TMP/repo-br-b" \
  --archive "$TMP/arsip93-verify.tar.br" --json \
  > "$TMP/out93verify.json" 2>/dev/null \
  && gagal "--verify --archive .tar.br harusnya ditolak"
grep -q '"code":"invalid_archive"' "$TMP/out93verify.json" \
  || gagal "--verify --archive .tar.br tidak berkode invalid_archive"
[ ! -e "$TMP/arsip93-verify.tar.br" ] \
  || gagal "--verify --archive .tar.br membuat berkas"
# alat brotli tidak ada di PATH terkendali (cuma
# git shim --list empat format lama, tanpa
# brotli sama sekali): archive_format_unsupported
# sebelum berkas tujuan dibuat, tanpa jatuh ke
# format lain, .tar.gz tetap jalan di PATH sama
mkdir -p "$TMP/bin93-tanpa"
cp "$TMP/bin93-stub/git" "$TMP/bin93-tanpa/git"
chmod +x "$TMP/bin93-tanpa/git"
PATH="$TMP/bin93-tanpa" "$BIN" "$TMP/repo-br-a" \
  "$TMP/repo-br-b" "$TMP/hasil93-tidakdidukung" \
  --archive "$TMP/arsip93-tidakdidukung.tar.br" \
  --json > "$TMP/out93tanpa.json" 2>/dev/null \
  && gagal ".tar.br tanpa alat brotli harusnya gagal"
grep -q '"code":"archive_format_unsupported"' "$TMP/out93tanpa.json" \
  || gagal "tanpa alat brotli tidak berkode archive_format_unsupported"
grep -q 'brotli' "$TMP/out93tanpa.json" \
  || gagal "tanpa alat brotli tidak menyebut brotli"
[ ! -e "$TMP/arsip93-tidakdidukung.tar.br" ] \
  || gagal "berkas tertinggal sesudah archive_format_unsupported .tar.br"
[ ! -e "$TMP/hasil93-tidakdidukung" ] \
  || gagal "output tertinggal sesudah archive_format_unsupported .tar.br"
PATH="$TMP/bin93-tanpa" "$BIN" "$TMP/repo-br-a" "$TMP/repo-br-b" \
  "$TMP/hasil93-tanpa-gz" --archive "$TMP/arsip93-tanpa.tar.gz" \
  > /dev/null \
  || gagal ".tar.gz harusnya tetap jalan tanpa brotli"
[ -f "$TMP/arsip93-tanpa.tar.gz" ] \
  || gagal "berkas .tar.gz pembanding tanpa brotli tidak jadi"
# gagal di tengah aliran: stub lolos --version
# lalu menulis parsial dan gagal, archive_failed,
# arsip parsial terhapus, output bersih
mkdir -p "$TMP/bin93-gagal"
cp "$TMP/bin93-stub/git" "$TMP/bin93-gagal/git"
cat > "$TMP/bin93-gagal/brotli" <<'SHIM93'
#!/bin/sh
if [ "$1" = "--version" ]; then
  echo "brotli shim 93"
  exit 0
fi
printf 'parsial'
echo "shim brotli gagal di tengah" >&2
exit 1
SHIM93
chmod +x "$TMP/bin93-gagal/git" "$TMP/bin93-gagal/brotli"
PATH="$TMP/bin93-gagal:$PATH" "$BIN" "$TMP/repo-br-a" \
  "$TMP/repo-br-b" "$TMP/hasil93-gagal" \
  --archive "$TMP/arsip93-gagal.tar.br" \
  --json > "$TMP/out93gagal.json" 2>/dev/null \
  && gagal ".tar.br gagal tengah harusnya gagal"
grep -q '"code":"archive_failed"' "$TMP/out93gagal.json" \
  || gagal "gagal tengah .tar.br tidak berkode archive_failed"
[ ! -e "$TMP/arsip93-gagal.tar.br" ] \
  || gagal "arsip .tar.br parsial tertinggal sesudah archive_failed"
[ ! -e "$TMP/hasil93-gagal" ] \
  || gagal "output tertinggal sesudah archive_failed .tar.br"
# tar di hulu gagal sementara brotli selesai
# bersih: hasil tetap dibuang archive_failed,
# bukan diterima karena ujung aliran sukses
mkdir -p "$TMP/bin93-hulu"
cat > "$TMP/bin93-hulu/git" <<SHIM93
#!/bin/sh
if [ "\$1" = archive ] && [ "\$2" = "--list" ]; then
  printf 'tar\ntgz\ntar.gz\nzip\n'
  exit 0
fi
if [ "\$1" = archive ] && [ "\$2" = "--format=tar" ]; then
  printf 'tar parsial dari hulu'
  echo "shim git archive gagal di hulu" >&2
  exit 1
fi
exec "$GIT_ASLI93" "\$@"
SHIM93
cp "$TMP/bin93-stub/brotli" "$TMP/bin93-hulu/brotli"
chmod +x "$TMP/bin93-hulu/git" "$TMP/bin93-hulu/brotli"
PATH="$TMP/bin93-hulu:$PATH" "$BIN" "$TMP/repo-br-a" \
  "$TMP/repo-br-b" "$TMP/hasil93-hulu" \
  --archive "$TMP/arsip93-hulu.tar.br" \
  --json > "$TMP/out93hulu.json" 2>/dev/null \
  && gagal ".tar.br tar hulu gagal harusnya gagal"
grep -q '"code":"archive_failed"' "$TMP/out93hulu.json" \
  || gagal "tar hulu gagal .tar.br tidak berkode archive_failed"
[ ! -e "$TMP/arsip93-hulu.tar.br" ] \
  || gagal "arsip .tar.br tertinggal sesudah tar hulu gagal"
[ ! -e "$TMP/hasil93-hulu" ] \
  || gagal "output tertinggal sesudah tar hulu gagal .tar.br"
# paritas permukaan: help, completion, man,
# README, contoh CI menyebut kelima belas akhiran
# serentak, tanpa daftar lama tertinggal
"$BIN" --help > "$TMP/help93.txt" || gagal "help br gagal"
grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' \
  "$TMP/help93.txt" \
  || gagal "help tidak menyebut kelima belas akhiran arsip"
grep -qF 'archive_format_unsupported' "$TMP/help93.txt" \
  || gagal "help br tidak menyebut archive_format_unsupported"
grep -qF 'brotli at the pinned quality 6' "$TMP/help93.txt" \
  || gagal "help br tidak menyebut kualitas brotli dipaku 6"
for shell93 in zsh fish; do
  "$BIN" --completion "$shell93" > "$TMP/completion93.txt" \
    || gagal "completion $shell93 br gagal"
  grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' \
    "$TMP/completion93.txt" \
    || gagal "completion $shell93 tidak menyebut kelima belas akhiran"
done
"$BIN" --completion bash > "$TMP/completion93.bash"
grep -qF '*.[tT][aA][rR]|*.[tT][aA][rR].[gG][zZ]|*.[tT][gG][zZ]|*.[zZ][iI][pP]|*.[tT][aA][rR].[xX][zZ]|*.[tT][aA][rR].[zZ][sS][tT]|*.[tT][aA][rR].[bB][zZ]2|*.[tT][aA][rR].[lL][zZ]4|*.[tT][aA][rR].[bB][rR]|*.[tT][aA][rR].[lL][zZ][mM][aA]|*.[tT][aA][rR].7[zZ]|*.[tT][aA][rR].[zZ][pP][aA][qQ]|*.[tT][aA][rR].[rR][zZ]' \
  "$TMP/completion93.bash" \
  || gagal "completion bash tidak menyaring .tar.br"
mkdir -p "$TMP/comp93"
touch "$TMP/comp93/a.tar" "$TMP/comp93/b.tar.gz" \
  "$TMP/comp93/c.tgz" "$TMP/comp93/d.zip" \
  "$TMP/comp93/e.tar.xz" "$TMP/comp93/f.tar.zst" \
  "$TMP/comp93/g.tar.bz2" "$TMP/comp93/h.tar.LZ4" \
  "$TMP/comp93/i.tar.BR" "$TMP/comp93/j.br"
( cd "$TMP/comp93" && bash -c '
    source "$1"
    COMP_WORDS=(hiji --archive ""); COMP_CWORD=2; _hiji
    printf "%s\n" "${COMPREPLY[@]}"
  ' _ "$TMP/completion93.bash" > "$TMP/comp93-hasil.txt" ) \
  || gagal "completion bash --archive br tidak jalan"
for berkas93 in a.tar b.tar.gz c.tgz d.zip e.tar.xz f.tar.zst g.tar.bz2 h.tar.LZ4 i.tar.BR; do
  grep -qx "$berkas93" "$TMP/comp93-hasil.txt" \
    || gagal "completion bash tidak menyarankan $berkas93"
done
grep -qx 'j.br' "$TMP/comp93-hasil.txt" \
  && gagal "completion bash menyarankan j.br yang ditolak"
"$BIN" --completion zsh > "$TMP/completion93.zsh"
grep -qF '_files -g "*.[tT][aA][rR](-.) *.[tT][aA][rR].[gG][zZ](-.) *.[tT][gG][zZ](-.) *.[zZ][iI][pP](-.) *.[tT][aA][rR].[xX][zZ](-.) *.[tT][aA][rR].[zZ][sS][tT](-.) *.[tT][aA][rR].[bB][zZ]2(-.) *.[tT][aA][rR].[lL][zZ]4(-.) *.[tT][aA][rR].[bB][rR](-.) *.[tT][aA][rR].[lL][zZ][mM][aA](-.) *.[tT][aA][rR].7[zZ](-.) *.[tT][aA][rR].[zZ][pP][aA][qQ](-.) *.[tT][aA][rR].[rR][zZ](-.) *.[tT][aA][rR].[lL][zZ][oO](-.) *.[tT][aA][rR].[lL][zZ](-.) *.[tT][aA][rR].[lL][rR][zZ](-.) *.[tT][xX][zZ](-.) *.[tT][bB][zZ]2(-.) *.[tT][zZ][sS][tT](-.) *.[tT][lL][zZ](-.) *.[tT][bB][zZ](-.)"' \
  "$TMP/completion93.zsh" \
  || gagal "completion zsh tidak menyaring .tar.br"
"$BIN" --completion fish > "$TMP/completion93.fish"
grep -qF '__fish_complete_suffix .tar' "$TMP/completion93.fish" \
  || gagal "completion fish tidak menyaring akhiran arsip"
grep -qF ' .tar.BR' "$TMP/completion93.fish" \
  || gagal "completion fish tidak mendaftar .tar.BR"
"$BIN" --man > "$TMP/man93.txt" || gagal "man br gagal"
grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' \
  "$TMP/man93.txt" \
  || gagal "man tidak menyebut kelima belas akhiran arsip"
grep -qF 'merged.tar.br' "$TMP/man93.txt" \
  || gagal "man tidak memuat contoh .tar.br"
grep -qF "hiji repo-a repo-b merged --archive merged.tar.br --json" \
  "$AKAR/README.md" || gagal "README tidak memuat contoh --archive .tar.br"
grep -qF ".tbz, in" "$AKAR/examples/ci.sh" \
  || gagal "contoh CI tidak menyebut kelima belas akhiran arsip"
grep -qF "archive-br" "$AKAR/examples/ci.sh" \
  || gagal "contoh CI tidak punya tahap archive-br .tar.br"

# 94. --archive <berkas.tar.lzma> (0.62.0, run
# 30 Des 03.01, tim Zeus+Aegir+Ra): akhiran
# kelima belas yang sah, tidak peka huruf
# besar/kecil (.TAR.LZMA/.Tar.Lzma diterima,
# sejajar akhiran lain), nama dasar tidak
# kosong (.tar.lzma polos dan ..tar.lzma
# ditolak, .hidden.tar.lzma sah), akhiran
# bertumpuk (.tar.lzma.zip, .tgz.lzma) dan
# .lzma saja ditolak invalid_archive sebelum
# menulis; format git kustom tar.lzma dipakai
# lebih dulu bila terdaftar, selain itu tar
# dialirkan lewat xz di PATH dengan argv
# dipaku --format=lzma -6 --compress --stdout
# --threads=1 (LZMA-Alone usang, bukan wadah
# xz modern; Thoth), tanpa shell, nama
# berkas/prefix tidak pernah jadi argumen xz,
# XZ_DEFAULTS/XZ_OPT dikosongkan (Set);
# tanpa keduanya gagal
# archive_format_unsupported sebelum berkas
# tujuan dibuat, tanpa jatuh ke format lain;
# gagal di tengah aliran archive_failed tanpa
# arsip parsial/output tertinggal. Isi pohon
# sama akhiran lain (prefix/export-ignore/
# subst/symlink/executable identik), JSON
# archive tetap string/null tanpa field
# format, penerima butuh pembuka LZMA, byte
# tidak dijanjikan identik antarversi xz.
# xz asli ada di VM run ini, jadi isi arsip
# dibuka xz -dc beneran di bawah; kontrak
# proses juga dibuktikan stub terkendali.
mkdir -p "$TMP/repo-lzma-a/sub" "$TMP/repo-lzma-b"
cd "$TMP/repo-lzma-a" && git init -q -b main
printf 'rahasia export-ignore\nversi.txt export-subst\n' > .gitattributes
echo "isi lzma A" > isi.txt
echo "bersarang lzma A" > sub/bersarang.txt
echo "jangan ikut arsip lzma" > rahasia
printf 'commit $Format:%%H$\n' > versi.txt
printf '#!/bin/sh\necho jalan\n' > jalan.sh && chmod +x jalan.sh
ln -s isi.txt tautan
git add . && git commit -qm "commit lzma a"
cd "$TMP/repo-lzma-b" && git init -q -b main
echo "isi lzma B" > isi.txt
git add . && git commit -qm "commit lzma b"
cd "$TMP"
ADA_XZ94=0; command -v xz > /dev/null 2>&1 && ADA_XZ94=1
[ "$ADA_XZ94" = 1 ] \
  || echo "catatan: xz asli tidak tersedia, isi .tar.lzma dibuktikan stub terkendali"
if [ "$ADA_XZ94" = 1 ]; then
  # sukses .tar.lzma asli: JSON path persis tanpa
  # field format, isi dibuka xz -dc cocok
  # manifest pohon HEAD (export-ignore keluar,
  # export-subst terganti), --stat ikut jalan
  "$BIN" "$TMP/repo-lzma-a" "$TMP/repo-lzma-b" "$TMP/hasil-lzma94" \
    --archive "$TMP/arsip94.tar.lzma" --stat --json \
    > "$TMP/out94.json" \
    || gagal "gabung --archive .tar.lzma harusnya lolos"
  grep -q "\"archive\":\"$TMP/arsip94.tar.lzma\"" "$TMP/out94.json" \
    || gagal "json archive .tar.lzma bukan path persis seperti diberikan"
  grep -q 'archive_format' "$TMP/out94.json" \
    && gagal "json .tar.lzma tidak boleh punya field format arsip baru"
  [ -f "$TMP/arsip94.tar.lzma" ] || gagal "berkas .tar.lzma tidak jadi"
  git -C "$TMP/hasil-lzma94" ls-tree -r --name-only HEAD \
    > "$TMP/pohon94.txt"
  OID94="$(git -C "$TMP/hasil-lzma94" rev-parse HEAD)"
  xz -dc "$TMP/arsip94.tar.lzma" > "$TMP/arsip94.tar" \
    || gagal "xz -dc arsip94.tar.lzma gagal"
  python3 - "$TMP/arsip94.tar" "$TMP/pohon94.txt" "$OID94" <<'PY94' \
    || gagal "isi .tar.lzma asli tidak cocok pohon HEAD"
import sys, tarfile
tf = tarfile.open(sys.argv[1], "r:")
anggota = tf.getmembers()
nama = [m.name for m in anggota]
assert nama, "tar.lzma kosong"
assert all(n == "hasil-lzma94" or n.startswith("hasil-lzma94/")
           for n in nama), nama
assert not any(".git/" in n or n.startswith("/")
               or ".." in n.split("/") for n in nama), nama
assert not any("rahasia" in n for n in nama), nama
pohon = {l.strip() for l in open(sys.argv[2]) if l.strip()}
pohon.discard("repo-lzma-a/rahasia")
berkas = {m.name[len("hasil-lzma94/"):] for m in anggota
          if m.isfile() or m.issym()}
assert berkas == pohon, (berkas, pohon)
isi = {m.name: tf.extractfile(m).read()
       for m in anggota if m.isfile()}
assert isi["hasil-lzma94/repo-lzma-a/isi.txt"] == b"isi lzma A\n"
assert isi["hasil-lzma94/repo-lzma-b/isi.txt"] == b"isi lzma B\n"
assert isi["hasil-lzma94/repo-lzma-a/versi.txt"] == \
    ("commit " + sys.argv[3] + "\n").encode()
tautan = tf.getmember("hasil-lzma94/repo-lzma-a/tautan")
assert tautan.issym() and tautan.linkname == "isi.txt", tautan
jalan = tf.getmember("hasil-lzma94/repo-lzma-a/jalan.sh")
assert jalan.mode & 0o111, "bit executable hilang"
PY94
fi
# stub terkendali: git shim --list cuma empat
# format lama, xz stub mencatat argv lalu
# meneruskan stdin apa adanya (cat), jadi isi
# berkas adalah tar polos yang bisa diperiksa
# dan kontrak prosesnya terbukti persis
mkdir -p "$TMP/bin94-stub"
GIT_ASLI94="$(command -v git)"
cat > "$TMP/bin94-stub/git" <<SHIM94
#!/bin/sh
if [ "\$1" = archive ] && [ "\$2" = "--list" ]; then
  printf 'tar\ntgz\ntar.gz\nzip\n'
  exit 0
fi
exec "$GIT_ASLI94" "\$@"
SHIM94
cat > "$TMP/bin94-stub/xz" <<SHIM94
#!/bin/sh
if [ "\$1" = "--version" ]; then
  echo "xz stub 94"
  exit 0
fi
printf '%s|%s|%s\n' "\$*" "\${XZ_DEFAULTS-}" "\${XZ_OPT-}" > "$TMP/xz-argv94.txt"
exec cat
SHIM94
chmod +x "$TMP/bin94-stub/git" "$TMP/bin94-stub/xz"
XZ_DEFAULTS="--format=xz" XZ_OPT="--format=xz" \
PATH="$TMP/bin94-stub:$PATH" "$BIN" "$TMP/repo-lzma-a" \
  "$TMP/repo-lzma-b" "$TMP/hasil94-stub" \
  --archive "$TMP/arsip94-stub.tar.lzma" --stat --json \
  > "$TMP/out94stub.json" \
  || gagal ".tar.lzma lewat stub xz harusnya lolos"
[ "$(cat "$TMP/xz-argv94.txt")" = "--format=lzma -6 --compress --stdout --threads=1||" ] \
  || gagal "argv xz bukan --format=lzma -6 --compress --stdout --threads=1 dengan env kosong: $(cat "$TMP/xz-argv94.txt")"
grep -q "\"archive\":\"$TMP/arsip94-stub.tar.lzma\"" \
  "$TMP/out94stub.json" \
  || gagal "json archive stub .tar.lzma bukan path persis"
grep -q 'archive_format' "$TMP/out94stub.json" \
  && gagal "json stub .tar.lzma punya field format arsip baru"
OID94S="$(git -C "$TMP/hasil94-stub" rev-parse HEAD)"
python3 - "$TMP/arsip94-stub.tar.lzma" "$OID94S" <<'PY94' \
  || gagal "isi tar lewat stub xz tidak cocok"
import sys, tarfile
tf = tarfile.open(sys.argv[1], "r:")
anggota = tf.getmembers()
nama = [m.name for m in anggota]
assert all(n == "hasil94-stub" or n.startswith("hasil94-stub/")
           for n in nama), nama
assert not any("rahasia" in n or ".git/" in n for n in nama), nama
isi = {m.name: tf.extractfile(m).read()
       for m in anggota if m.isfile()}
assert isi["hasil94-stub/repo-lzma-a/isi.txt"] == b"isi lzma A\n"
assert isi["hasil94-stub/repo-lzma-b/isi.txt"] == b"isi lzma B\n"
assert isi["hasil94-stub/repo-lzma-a/versi.txt"] == \
    ("commit " + sys.argv[2] + "\n").encode()
tautan = tf.getmember("hasil94-stub/repo-lzma-a/tautan")
assert tautan.issym() and tautan.linkname == "isi.txt", tautan
jalan = tf.getmember("hasil94-stub/repo-lzma-a/jalan.sh")
assert jalan.mode & 0o111, "bit executable hilang"
PY94
# format git kustom tar.lzma terdaftar dipakai
# lebih dulu: git shim mendaftar tar.lzma dan
# melayani --format=tar.lzma sebagai tar polos,
# xz stub di PATH yang sama gagal bila
# dipanggil dan mencatat panggilan; gabung
# harus lolos tanpa xz tersentuh
mkdir -p "$TMP/bin94-kustom"
cat > "$TMP/bin94-kustom/git" <<SHIM94
#!/bin/sh
if [ "\$1" = archive ] && [ "\$2" = "--list" ]; then
  printf 'tar\ntgz\ntar.gz\nzip\ntar.lzma\n'
  exit 0
fi
if [ "\$1" = archive ]; then
  case "\$2" in
    --format=tar.lzma)
      shift 2
      exec "$GIT_ASLI94" archive --format=tar "\$@"
      ;;
  esac
fi
exec "$GIT_ASLI94" "\$@"
SHIM94
cat > "$TMP/bin94-kustom/xz" <<SHIM94
#!/bin/sh
printf '%s\n' "\$*" > "$TMP/xz-kustom-dipanggil94.txt"
echo "xz stub kustom tidak boleh dipanggil" >&2
exit 1
SHIM94
chmod +x "$TMP/bin94-kustom/git" "$TMP/bin94-kustom/xz"
PATH="$TMP/bin94-kustom" "$BIN" "$TMP/repo-lzma-a" \
  "$TMP/repo-lzma-b" "$TMP/hasil94-kustom" \
  --archive "$TMP/arsip94-kustom.tar.lzma" --json \
  > "$TMP/out94kustom.json" \
  || gagal ".tar.lzma format git kustom harusnya lolos tanpa xz"
[ ! -e "$TMP/xz-kustom-dipanggil94.txt" ] \
  || gagal "xz dipanggil padahal format git kustom tar.lzma terdaftar"
[ -s "$TMP/arsip94-kustom.tar.lzma" ] \
  || gagal "berkas .tar.lzma format git kustom tidak jadi"
python3 - "$TMP/arsip94-kustom.tar.lzma" <<'PY94' \
  || gagal "isi tar format git kustom tidak cocok"
import sys, tarfile
tf = tarfile.open(sys.argv[1], "r:")
nama = [m.name for m in tf.getmembers()]
assert all(n == "hasil94-kustom" or n.startswith("hasil94-kustom/")
           for n in nama), nama
assert not any("rahasia" in n or ".git/" in n for n in nama), nama
PY94
# kapitalisasi .TAR.LZMA/.Tar.Lzma setara .tar.lzma:
# JSON path persis, label ringkasan tar+lzma
PATH="$TMP/bin94-stub:$PATH" "$BIN" "$TMP/repo-lzma-a" \
  "$TMP/repo-lzma-b" "$TMP/hasil94-besar" \
  --archive="$TMP/arsip94.TAR.LZMA" --json \
  > "$TMP/out94besar.json" \
  || gagal "gabung .TAR.LZMA harusnya lolos setara .tar.lzma"
grep -q "\"archive\":\"$TMP/arsip94.TAR.LZMA\"" \
  "$TMP/out94besar.json" \
  || gagal "json archive .TAR.LZMA bukan path persis seperti diberikan"
PATH="$TMP/bin94-stub:$PATH" "$BIN" "$TMP/repo-lzma-a" \
  "$TMP/repo-lzma-b" "$TMP/hasil94-label" \
  --archive "$TMP/arsip94-label.Tar.Lzma" > "$TMP/out94label.txt" \
  || gagal "gabung .Tar.Lzma label harusnya lolos"
grep -q '(tar+lzma pohon commit gabungan' "$TMP/out94label.txt" \
  || gagal "ringkasan sukses .Tar.Lzma tidak menyebut tar+lzma"
# nama tersembunyi .hidden.tar.lzma sah
PATH="$TMP/bin94-stub:$PATH" "$BIN" "$TMP/repo-lzma-a" \
  "$TMP/repo-lzma-b" "$TMP/hasil94-hidden" \
  --archive "$TMP/.hidden.tar.lzma" > /dev/null \
  || gagal "gabung .hidden.tar.lzma harusnya lolos"
[ -f "$TMP/.hidden.tar.lzma" ] \
  || gagal "berkas .hidden.tar.lzma tidak jadi"
# nama berkas berisi metakarakter shell tidak
# pernah jadi argumen shell: berkas jadi persis
# namanya, tidak ada berkas suntikan tercipta,
# argv xz tetap argv dipaku, env kosong
PATH="$TMP/bin94-stub:$PATH" "$BIN" "$TMP/repo-lzma-a" \
  "$TMP/repo-lzma-b" "$TMP/hasil94-shell" \
  --archive "$TMP/arsip94 \$(touch pwn94).tar.lzma" > /dev/null \
  || gagal "gabung .tar.lzma nama metakarakter harusnya lolos"
[ -f "$TMP/arsip94 \$(touch pwn94).tar.lzma" ] \
  || gagal "berkas .tar.lzma nama metakarakter tidak jadi"
[ ! -e "$TMP/pwn94" ] && [ ! -e ./pwn94 ] \
  || gagal "nama berkas .tar.lzma dieksekusi shell"
[ "$(cat "$TMP/xz-argv94.txt")" = "--format=lzma -6 --compress --stdout --threads=1||" ] \
  || gagal "argv xz nama metakarakter bukan argv dipaku"
# dry-run: path + label kanonis + prefix final,
# tidak membuat berkas maupun output
"$BIN" "$TMP/repo-lzma-a" "$TMP/repo-lzma-b" "$TMP/hasil94-dry" \
  --archive "$TMP/arsip94-dry.tar.LZMA" --archive-prefix rilis/v1 \
  --dry-run > "$TMP/out94dry.txt" \
  || gagal "dry-run .tar.LZMA harusnya lolos"
grep -q "archive: $TMP/arsip94-dry.tar.LZMA" "$TMP/out94dry.txt" \
  || gagal "dry-run .tar.LZMA tidak menyebut path persis"
grep -q '(tar+lzma pohon commit gabungan' "$TMP/out94dry.txt" \
  || gagal "dry-run .tar.LZMA tidak menyebut tar+lzma"
grep -q 'awalan folder rilis/v1/' "$TMP/out94dry.txt" \
  || gagal "dry-run .tar.LZMA tidak menyebut prefix final"
[ ! -e "$TMP/arsip94-dry.tar.LZMA" ] || gagal "dry-run .tar.LZMA membuat berkas"
[ ! -e "$TMP/hasil94-dry" ] || gagal "dry-run .tar.LZMA membuat output"
# invalid sama di gabung dan dry-run: nama dasar
# kosong/cuma titik, .lzma saja, bertumpuk
# (.tar.lzma.zip/.tgz.lzma), ekor titik/spasi,
# tujuan sudah ada/di dalam output; semua
# invalid_archive sebelum menulis
echo "sudah ada lzma" > "$TMP/arsip94-sudah-ada.tar.lzma"
mkdir -p "$TMP/hasil94-buruk"
arsip_buruk94() {
  "$BIN" "$TMP/repo-lzma-a" "$TMP/repo-lzma-b" "$TMP/hasil94-buruk" \
    --json "$@" > "$TMP/out94buruk.json" 2>/dev/null \
    && gagal "arsip lzma tidak sah [$*] harusnya gagal"
  grep -q '"code":"invalid_archive"' "$TMP/out94buruk.json" \
    || gagal "arsip lzma tidak sah [$*] tidak berkode invalid_archive"
  [ -z "$(ls -A "$TMP/hasil94-buruk")" ] \
    || gagal "arsip lzma tidak sah [$*] menulis output"
  "$BIN" "$TMP/repo-lzma-a" "$TMP/repo-lzma-b" "$TMP/hasil94-buruk" \
    --dry-run --json "$@" > "$TMP/out94buruk-dry.json" 2>/dev/null \
    && gagal "dry-run arsip lzma tidak sah [$*] harusnya gagal sama"
  grep -q '"code":"invalid_archive"' "$TMP/out94buruk-dry.json" \
    || gagal "dry-run arsip lzma tidak sah [$*] tidak berkode invalid_archive"
}
arsip_buruk94 --archive "$TMP/.tar.lzma"
arsip_buruk94 --archive "$TMP/..tar.lzma"
arsip_buruk94 --archive "$TMP/arsip94.lzma"
arsip_buruk94 --archive "$TMP/arsip94.tar.lzma.zip"
arsip_buruk94 --archive "$TMP/arsip94.tgz.lzma"
arsip_buruk94 --archive "$TMP/arsip94.tar.lzma.tgz"
arsip_buruk94 --archive "$TMP/arsip94.tar.lzma.gz"
arsip_buruk94 --archive "$TMP/arsip94.tar.lzma.backup"
arsip_buruk94 --archive "$TMP/arsip94.Tar.Lzma.Zip"
arsip_buruk94 --archive "$TMP/arsip94.tar.lzma "
arsip_buruk94 --archive "$TMP/arsip94.tar.lzma."
arsip_buruk94 --archive "$TMP/arsip94-sudah-ada.tar.lzma"
arsip_buruk94 --archive "$TMP/hasil94-buruk/arsip.tar.lzma"
[ "$(cat "$TMP/arsip94-sudah-ada.tar.lzma")" = "sudah ada lzma" ] \
  || gagal "tujuan .tar.lzma yang sudah ada berubah"
[ ! -e "$TMP/arsip94.tar.lzma.zip" ] \
  || gagal "arsip bertumpuk .tar.lzma.zip tertinggal"
# bareng --verify ditolak, tidak membuat berkas
"$BIN" "$TMP/repo-lzma-a" "$TMP/repo-lzma-b" "$TMP/hasil94-verify" \
  > /dev/null || gagal "gabung polos buat verify lzma harusnya lolos"
"$BIN" --verify "$TMP/hasil94-verify" \
  "$TMP/repo-lzma-a" "$TMP/repo-lzma-b" \
  --archive "$TMP/arsip94-verify.tar.lzma" --json \
  > "$TMP/out94verify.json" 2>/dev/null \
  && gagal "--verify --archive .tar.lzma harusnya ditolak"
grep -q '"code":"invalid_archive"' "$TMP/out94verify.json" \
  || gagal "--verify --archive .tar.lzma tidak berkode invalid_archive"
[ ! -e "$TMP/arsip94-verify.tar.lzma" ] \
  || gagal "--verify --archive .tar.lzma membuat berkas"
# alat xz tidak ada di PATH terkendali (cuma
# git shim --list empat format lama, tanpa
# xz sama sekali): archive_format_unsupported
# sebelum berkas tujuan dibuat, tanpa jatuh ke
# format lain, .tar.gz tetap jalan di PATH sama
mkdir -p "$TMP/bin94-tanpa"
cp "$TMP/bin94-stub/git" "$TMP/bin94-tanpa/git"
chmod +x "$TMP/bin94-tanpa/git"
PATH="$TMP/bin94-tanpa" "$BIN" "$TMP/repo-lzma-a" \
  "$TMP/repo-lzma-b" "$TMP/hasil94-tidakdidukung" \
  --archive "$TMP/arsip94-tidakdidukung.tar.lzma" \
  --json > "$TMP/out94tanpa.json" 2>/dev/null \
  && gagal ".tar.lzma tanpa alat xz harusnya gagal"
grep -q '"code":"archive_format_unsupported"' "$TMP/out94tanpa.json" \
  || gagal "tanpa alat xz tidak berkode archive_format_unsupported"
grep -q 'xz' "$TMP/out94tanpa.json" \
  || gagal "tanpa alat xz tidak menyebut xz"
grep -q '.tar' "$TMP/out94tanpa.json" \
  || gagal "tanpa alat xz tidak menyebut jalan keluar .tar"
[ ! -e "$TMP/arsip94-tidakdidukung.tar.lzma" ] \
  || gagal "berkas tertinggal sesudah archive_format_unsupported .tar.lzma"
[ ! -e "$TMP/hasil94-tidakdidukung" ] \
  || gagal "output tertinggal sesudah archive_format_unsupported .tar.lzma"
PATH="$TMP/bin94-tanpa" "$BIN" "$TMP/repo-lzma-a" "$TMP/repo-lzma-b" \
  "$TMP/hasil94-tanpa-gz" --archive "$TMP/arsip94-tanpa.tar.gz" \
  > /dev/null \
  || gagal ".tar.gz harusnya tetap jalan tanpa xz"
[ -f "$TMP/arsip94-tanpa.tar.gz" ] \
  || gagal "berkas .tar.gz pembanding tanpa xz tidak jadi"
# gagal di tengah aliran: stub lolos --version
# lalu menulis parsial dan gagal, archive_failed,
# arsip parsial terhapus, output bersih
mkdir -p "$TMP/bin94-gagal"
cp "$TMP/bin94-stub/git" "$TMP/bin94-gagal/git"
cat > "$TMP/bin94-gagal/xz" <<'SHIM94'
#!/bin/sh
if [ "$1" = "--version" ]; then
  echo "xz shim 94"
  exit 0
fi
printf 'parsial'
echo "shim xz gagal di tengah" >&2
exit 1
SHIM94
chmod +x "$TMP/bin94-gagal/git" "$TMP/bin94-gagal/xz"
PATH="$TMP/bin94-gagal:$PATH" "$BIN" "$TMP/repo-lzma-a" \
  "$TMP/repo-lzma-b" "$TMP/hasil94-gagal" \
  --archive "$TMP/arsip94-gagal.tar.lzma" \
  --json > "$TMP/out94gagal.json" 2>/dev/null \
  && gagal ".tar.lzma gagal tengah harusnya gagal"
grep -q '"code":"archive_failed"' "$TMP/out94gagal.json" \
  || gagal "gagal tengah .tar.lzma tidak berkode archive_failed"
[ ! -e "$TMP/arsip94-gagal.tar.lzma" ] \
  || gagal "arsip .tar.lzma parsial tertinggal sesudah archive_failed"
[ ! -e "$TMP/hasil94-gagal" ] \
  || gagal "output tertinggal sesudah archive_failed .tar.lzma"
# tar di hulu gagal sementara xz selesai
# bersih: hasil tetap dibuang archive_failed,
# bukan diterima karena ujung aliran sukses
mkdir -p "$TMP/bin94-hulu"
cat > "$TMP/bin94-hulu/git" <<SHIM94
#!/bin/sh
if [ "\$1" = archive ] && [ "\$2" = "--list" ]; then
  printf 'tar\ntgz\ntar.gz\nzip\n'
  exit 0
fi
if [ "\$1" = archive ] && [ "\$2" = "--format=tar" ]; then
  printf 'tar parsial dari hulu'
  echo "shim git archive gagal di hulu" >&2
  exit 1
fi
exec "$GIT_ASLI94" "\$@"
SHIM94
cp "$TMP/bin94-stub/xz" "$TMP/bin94-hulu/xz"
chmod +x "$TMP/bin94-hulu/git" "$TMP/bin94-hulu/xz"
PATH="$TMP/bin94-hulu:$PATH" "$BIN" "$TMP/repo-lzma-a" \
  "$TMP/repo-lzma-b" "$TMP/hasil94-hulu" \
  --archive "$TMP/arsip94-hulu.tar.lzma" \
  --json > "$TMP/out94hulu.json" 2>/dev/null \
  && gagal ".tar.lzma tar hulu gagal harusnya gagal"
grep -q '"code":"archive_failed"' "$TMP/out94hulu.json" \
  || gagal "tar hulu gagal .tar.lzma tidak berkode archive_failed"
[ ! -e "$TMP/arsip94-hulu.tar.lzma" ] \
  || gagal "arsip .tar.lzma tertinggal sesudah tar hulu gagal"
[ ! -e "$TMP/hasil94-hulu" ] \
  || gagal "output tertinggal sesudah tar hulu gagal .tar.lzma"
# paritas permukaan: help, completion, man,
# README, contoh CI menyebut kelima belas akhiran
# serentak, tanpa daftar lama tertinggal
"$BIN" --help > "$TMP/help94.txt" || gagal "help lzma gagal"
grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' \
  "$TMP/help94.txt" \
  || gagal "help tidak menyebut kelima belas akhiran arsip"
grep -qF 'archive_format_unsupported' "$TMP/help94.txt" \
  || gagal "help lzma tidak menyebut archive_format_unsupported"
grep -qF -- '--format=lzma -6 --compress --stdout --threads=1' "$TMP/help94.txt" \
  || gagal "help lzma tidak menyebut argv xz dipaku"
for shell94 in zsh fish; do
  "$BIN" --completion "$shell94" > "$TMP/completion94.txt" \
    || gagal "completion $shell94 lzma gagal"
  grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' \
    "$TMP/completion94.txt" \
    || gagal "completion $shell94 tidak menyebut kelima belas akhiran"
done
"$BIN" --completion bash > "$TMP/completion94.bash"
grep -qF '*.[tT][aA][rR]|*.[tT][aA][rR].[gG][zZ]|*.[tT][gG][zZ]|*.[zZ][iI][pP]|*.[tT][aA][rR].[xX][zZ]|*.[tT][aA][rR].[zZ][sS][tT]|*.[tT][aA][rR].[bB][zZ]2|*.[tT][aA][rR].[lL][zZ]4|*.[tT][aA][rR].[bB][rR]|*.[tT][aA][rR].[lL][zZ][mM][aA]|*.[tT][aA][rR].7[zZ]|*.[tT][aA][rR].[zZ][pP][aA][qQ]|*.[tT][aA][rR].[rR][zZ]' \
  "$TMP/completion94.bash" \
  || gagal "completion bash tidak menyaring .tar.lzma"
mkdir -p "$TMP/comp94"
touch "$TMP/comp94/a.tar" "$TMP/comp94/b.tar.gz" \
  "$TMP/comp94/c.tgz" "$TMP/comp94/d.zip" \
  "$TMP/comp94/e.tar.xz" "$TMP/comp94/f.tar.zst" \
  "$TMP/comp94/g.tar.bz2" "$TMP/comp94/h.tar.LZ4" \
  "$TMP/comp94/i.tar.LZMA" "$TMP/comp94/j.lzma"
( cd "$TMP/comp94" && bash -c '
    source "$1"
    COMP_WORDS=(hiji --archive ""); COMP_CWORD=2; _hiji
    printf "%s\n" "${COMPREPLY[@]}"
  ' _ "$TMP/completion94.bash" > "$TMP/comp94-hasil.txt" ) \
  || gagal "completion bash --archive lzma tidak jalan"
for berkas94 in a.tar b.tar.gz c.tgz d.zip e.tar.xz f.tar.zst g.tar.bz2 h.tar.LZ4 i.tar.LZMA; do
  grep -qx "$berkas94" "$TMP/comp94-hasil.txt" \
    || gagal "completion bash tidak menyarankan $berkas94"
done
grep -qx 'j.lzma' "$TMP/comp94-hasil.txt" \
  && gagal "completion bash menyarankan j.lzma yang ditolak"
"$BIN" --completion zsh > "$TMP/completion94.zsh"
grep -qF '_files -g "*.[tT][aA][rR](-.) *.[tT][aA][rR].[gG][zZ](-.) *.[tT][gG][zZ](-.) *.[zZ][iI][pP](-.) *.[tT][aA][rR].[xX][zZ](-.) *.[tT][aA][rR].[zZ][sS][tT](-.) *.[tT][aA][rR].[bB][zZ]2(-.) *.[tT][aA][rR].[lL][zZ]4(-.) *.[tT][aA][rR].[bB][rR](-.) *.[tT][aA][rR].[lL][zZ][mM][aA](-.) *.[tT][aA][rR].7[zZ](-.) *.[tT][aA][rR].[zZ][pP][aA][qQ](-.) *.[tT][aA][rR].[rR][zZ](-.) *.[tT][aA][rR].[lL][zZ][oO](-.) *.[tT][aA][rR].[lL][zZ](-.) *.[tT][aA][rR].[lL][rR][zZ](-.) *.[tT][xX][zZ](-.) *.[tT][bB][zZ]2(-.) *.[tT][zZ][sS][tT](-.) *.[tT][lL][zZ](-.) *.[tT][bB][zZ](-.)"' \
  "$TMP/completion94.zsh" \
  || gagal "completion zsh tidak menyaring .tar.lzma"
"$BIN" --completion fish > "$TMP/completion94.fish"
grep -qF '__fish_complete_suffix .tar' "$TMP/completion94.fish" \
  || gagal "completion fish tidak menyaring akhiran arsip"
grep -qF ' .tar.LZMA' "$TMP/completion94.fish" \
  || gagal "completion fish tidak mendaftar .tar.LZMA"
"$BIN" --man > "$TMP/man94.txt" || gagal "man lzma gagal"
grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' \
  "$TMP/man94.txt" \
  || gagal "man tidak menyebut kelima belas akhiran arsip"
grep -qF 'merged.tar.lzma' "$TMP/man94.txt" \
  || gagal "man tidak memuat contoh .tar.lzma"
grep -qF "hiji repo-a repo-b merged --archive merged.tar.lzma --json" \
  "$AKAR/README.md" || gagal "README tidak memuat contoh --archive .tar.lzma"
grep -qF ".tbz, in" "$AKAR/examples/ci.sh" \
  || gagal "contoh CI tidak menyebut kelima belas akhiran arsip"
grep -qF "archive-lzma" "$AKAR/examples/ci.sh" \
  || gagal "contoh CI tidak punya tahap archive-lzma .tar.lzma"

# 95. --archive <berkas.tar.7z> (0.67.0, run
# 30 Des 04.01, tim Zeus+Aegir+Ra): akhiran
# kelima belas yang sah, tidak peka huruf
# besar/kecil (.TAR.7Z/.Tar.7z diterima), nama
# dasar tidak kosong (.tar.7z polos dan
# ..tar.7z ditolak, .hidden.tar.7z sah),
# akhiran bertumpuk (.tar.7z.zip, .tar.tar.7z,
# .tgz.7z) dan .7z saja ditolak
# invalid_archive sebelum menulis; format git
# kustom tar.7z dipakai lebih dulu bila
# terdaftar, selain itu tar dialirkan lewat
# 7zz, lalu 7z, lalu 7za pertama di PATH
# (Hephaestus) dengan argv dipaku persis
# a -t7z -sihiji.tar -so -mx=6 -mmt=1
# -mtm=off -y -bso0 -bsp0, tanpa shell, nama
# tujuan/prefix tidak pernah jadi argumen
# bebas (Loki), env 7Z/_7Z/P7ZIP dikosongkan;
# tanpa keduanya gagal
# archive_format_unsupported sebelum berkas
# tujuan dibuat dengan kalimat Sekhmet persis,
# tanpa jatuh ke format lain dan tanpa coba
# ulang alat berikutnya sesudah gagal tengah
# (Heimdall); gagal di tengah aliran
# archive_failed tanpa arsip parsial/output
# tertinggal dan JSON archive:null. Isi pohon
# sama akhiran lain (prefix/export-ignore/
# subst/symlink/LFS pointer/executable/pohon
# kosong identik, Nuwa), JSON archive tetap
# string/null tanpa field format, penerima
# butuh pengekstrak kompatibel 7z, byte tidak
# dijanjikan identik antarversi alat. Alat 7z
# asli tidak ada di VM run ini, jadi kontrak
# proses dibuktikan stub terkendali yang
# mencatat argv dan menangkap stdin (Jord);
# isi 7z asli hanya dibuktikan bila alat asli
# memang ada di mesin yang menjalankan tes.
mkdir -p "$TMP/repo-7z-a/sub" "$TMP/repo-7z-b"
cd "$TMP/repo-7z-a" && git init -q -b main
printf 'rahasia export-ignore\nversi.txt export-subst\n' > .gitattributes
echo "isi 7z A" > isi.txt
echo "bersarang 7z A" > sub/bersarang.txt
echo "jangan ikut arsip 7z" > rahasia
printf 'commit $Format:%%H$\n' > versi.txt
printf '#!/bin/sh\necho jalan\n' > jalan.sh && chmod +x jalan.sh
ln -s isi.txt tautan
printf 'version https://git-lfs.github.com/spec/v1\noid sha256:0000000000000000000000000000000000000000000000000000000000000000\nsize 123\n' > besar.bin
git add . && git commit -qm "commit 7z a"
cd "$TMP/repo-7z-b" && git init -q -b main
echo "isi 7z B" > isi.txt
git add . && git commit -qm "commit 7z b"
cd "$TMP"
ALAT7Z95=""
for alat95 in 7zz 7z 7za; do
  if command -v "$alat95" > /dev/null 2>&1; then
    ALAT7Z95="$alat95"; break
  fi
done
[ -n "$ALAT7Z95" ] \
  || echo "catatan: 7zz/7z/7za asli tidak tersedia, isi .tar.7z dibuktikan stub terkendali"
if [ -n "$ALAT7Z95" ]; then
  # sukses .tar.7z asli: JSON path persis tanpa
  # field format, arsip dites alatnya dan isi
  # tar di dalamnya cocok pohon HEAD
  "$BIN" "$TMP/repo-7z-a" "$TMP/repo-7z-b" "$TMP/hasil-7z95" \
    --archive "$TMP/arsip95.tar.7z" --stat --json \
    > "$TMP/out95.json" \
    || gagal "gabung --archive .tar.7z harusnya lolos"
  grep -q "\"archive\":\"$TMP/arsip95.tar.7z\"" "$TMP/out95.json" \
    || gagal "json archive .tar.7z bukan path persis seperti diberikan"
  grep -q 'archive_format' "$TMP/out95.json" \
    && gagal "json .tar.7z tidak boleh punya field format arsip baru"
  [ -f "$TMP/arsip95.tar.7z" ] || gagal "berkas .tar.7z tidak jadi"
  "$ALAT7Z95" t "$TMP/arsip95.tar.7z" > /dev/null \
    || gagal "$ALAT7Z95 t arsip95.tar.7z gagal"
  "$ALAT7Z95" x -so "$TMP/arsip95.tar.7z" > "$TMP/arsip95.tar" \
    || gagal "$ALAT7Z95 x -so arsip95.tar.7z gagal"
  OID95="$(git -C "$TMP/hasil-7z95" rev-parse HEAD)"
  python3 - "$TMP/arsip95.tar" "$OID95" <<'PY95' \
    || gagal "isi .tar.7z asli tidak cocok pohon HEAD"
import sys, tarfile
tf = tarfile.open(sys.argv[1], "r:")
anggota = tf.getmembers()
nama = [m.name for m in anggota]
assert nama, "tar.7z kosong"
assert all(n == "hasil-7z95" or n.startswith("hasil-7z95/")
           for n in nama), nama
assert not any("rahasia" in n or ".git/" in n for n in nama), nama
isi = {m.name: tf.extractfile(m).read()
       for m in anggota if m.isfile()}
assert isi["hasil-7z95/repo-7z-a/isi.txt"] == b"isi 7z A\n"
assert isi["hasil-7z95/repo-7z-b/isi.txt"] == b"isi 7z B\n"
assert isi["hasil-7z95/repo-7z-a/versi.txt"] == \
    ("commit " + sys.argv[2] + "\n").encode()
assert isi["hasil-7z95/repo-7z-a/besar.bin"].startswith(
    b"version https://git-lfs.github.com/spec/v1\n")
tautan = tf.getmember("hasil-7z95/repo-7z-a/tautan")
assert tautan.issym() and tautan.linkname == "isi.txt", tautan
jalan = tf.getmember("hasil-7z95/repo-7z-a/jalan.sh")
assert jalan.mode & 0o111, "bit executable hilang"
PY95
fi
# stub terkendali: git shim --list cuma empat
# format lama, stub 7zz mencatat argv+env,
# menangkap stdin ke berkas tangkapan, dan
# meneruskan stdin apa adanya ke stdout (tee),
# jadi berkas tujuan adalah tar polos yang
# bisa diperiksa dan kontrak prosesnya
# terbukti persis; stub 7z/7za di folder sama
# gagal bila dipanggil, membuktikan urutan
# 7zz didahulukan
mkdir -p "$TMP/bin95-stub"
GIT_ASLI95="$(command -v git)"
cat > "$TMP/bin95-stub/git" <<SHIM95
#!/bin/sh
if [ "\$1" = archive ] && [ "\$2" = "--list" ]; then
  printf 'tar\ntgz\ntar.gz\nzip\n'
  exit 0
fi
exec "$GIT_ASLI95" "\$@"
SHIM95
cat > "$TMP/bin95-stub/7zz" <<SHIM95
#!/usr/bin/env python3
import os, sys
with open("$TMP/7zz-argv95.txt", "w") as berkas:
    berkas.write(" ".join(sys.argv[1:]) + "|" + os.environ.get("7Z", "") + "|" + os.environ.get("_7Z", "") + "|" + os.environ.get("P7ZIP", "") + "\n")
data = sys.stdin.buffer.read()
with open("$TMP/7zz-stdin95.tar", "wb") as berkas:
    berkas.write(data)
sys.stdout.buffer.write(data)
SHIM95
for alat95 in 7z 7za; do
  cat > "$TMP/bin95-stub/$alat95" <<SHIM95
#!/bin/sh
printf '%s\n' "\$*" > "$TMP/$alat95-dipanggil95.txt"
echo "stub $alat95 tidak boleh dipanggil, 7zz didahulukan" >&2
exit 1
SHIM95
done
chmod +x "$TMP/bin95-stub/git" "$TMP/bin95-stub/7zz" \
  "$TMP/bin95-stub/7z" "$TMP/bin95-stub/7za"
env 7Z="suntikan" _7Z="suntikan" P7ZIP="suntikan" \
  PATH="$TMP/bin95-stub:$PATH" "$BIN" "$TMP/repo-7z-a" \
  "$TMP/repo-7z-b" "$TMP/hasil95-stub" \
  --archive "$TMP/arsip95-stub.tar.7z" --stat --json \
  > "$TMP/out95stub.json" \
  || gagal ".tar.7z lewat stub 7zz harusnya lolos"
[ "$(cat "$TMP/7zz-argv95.txt")" = "a -t7z -sihiji.tar -so -mx=6 -mmt=1 -mtm=off -y -bso0 -bsp0|||" ] \
  || gagal "argv 7zz bukan argv dipaku dengan env kosong: $(cat "$TMP/7zz-argv95.txt")"
[ ! -e "$TMP/7z-dipanggil95.txt" ] && [ ! -e "$TMP/7za-dipanggil95.txt" ] \
  || gagal "7z/7za dipanggil padahal 7zz ada, urutan kandidat salah"
cmp -s "$TMP/7zz-stdin95.tar" "$TMP/arsip95-stub.tar.7z" \
  || gagal "stdin stub 7zz tidak sama keluaran berkas tujuan"
grep -q "\"archive\":\"$TMP/arsip95-stub.tar.7z\"" \
  "$TMP/out95stub.json" \
  || gagal "json archive stub .tar.7z bukan path persis"
grep -q 'archive_format' "$TMP/out95stub.json" \
  && gagal "json stub .tar.7z punya field format arsip baru"
OID95S="$(git -C "$TMP/hasil95-stub" rev-parse HEAD)"
python3 - "$TMP/arsip95-stub.tar.7z" "$OID95S" <<'PY95' \
  || gagal "isi tar lewat stub 7zz tidak cocok"
import sys, tarfile
tf = tarfile.open(sys.argv[1], "r:")
anggota = tf.getmembers()
nama = [m.name for m in anggota]
assert all(n == "hasil95-stub" or n.startswith("hasil95-stub/")
           for n in nama), nama
assert not any("rahasia" in n or ".git/" in n for n in nama), nama
isi = {m.name: tf.extractfile(m).read()
       for m in anggota if m.isfile()}
assert isi["hasil95-stub/repo-7z-a/isi.txt"] == b"isi 7z A\n"
assert isi["hasil95-stub/repo-7z-b/isi.txt"] == b"isi 7z B\n"
assert isi["hasil95-stub/repo-7z-a/versi.txt"] == \
    ("commit " + sys.argv[2] + "\n").encode()
assert isi["hasil95-stub/repo-7z-a/besar.bin"].startswith(
    b"version https://git-lfs.github.com/spec/v1\n")
tautan = tf.getmember("hasil95-stub/repo-7z-a/tautan")
assert tautan.issym() and tautan.linkname == "isi.txt", tautan
jalan = tf.getmember("hasil95-stub/repo-7z-a/jalan.sh")
assert jalan.mode & 0o111, "bit executable hilang"
PY95
# ringkasan teks mencatat alat yang dipakai
PATH="$TMP/bin95-stub:$PATH" "$BIN" "$TMP/repo-7z-a" \
  "$TMP/repo-7z-b" "$TMP/hasil95-catat" \
  --archive "$TMP/arsip95-catat.tar.7z" > "$TMP/out95catat.txt" \
  || gagal "gabung .tar.7z catat alat harusnya lolos"
grep -q 'ditulis lewat 7zz' "$TMP/out95catat.txt" \
  || gagal "ringkasan .tar.7z tidak mencatat alat 7zz yang dipakai"
# tanpa 7zz, 7z dipakai; tanpa keduanya, 7za
# dipakai; argv dipaku sama persis
for alat95 in 7z 7za; do
  mkdir -p "$TMP/bin95-$alat95"
  cp "$TMP/bin95-stub/git" "$TMP/bin95-$alat95/git"
  cat > "$TMP/bin95-$alat95/$alat95" <<SHIM95
#!/bin/sh
printf '%s\n' "\$*" > "$TMP/$alat95-argv95.txt"
exec cat
SHIM95
  chmod +x "$TMP/bin95-$alat95/git" "$TMP/bin95-$alat95/$alat95"
  PATH="$TMP/bin95-$alat95:$PATH" "$BIN" "$TMP/repo-7z-a" \
    "$TMP/repo-7z-b" "$TMP/hasil95-$alat95" \
    --archive "$TMP/arsip95-$alat95.tar.7z" > /dev/null \
    || gagal ".tar.7z lewat stub $alat95 harusnya lolos"
  [ "$(cat "$TMP/$alat95-argv95.txt")" = "a -t7z -sihiji.tar -so -mx=6 -mmt=1 -mtm=off -y -bso0 -bsp0" ] \
    || gagal "argv $alat95 bukan argv dipaku: $(cat "$TMP/$alat95-argv95.txt")"
  [ -s "$TMP/arsip95-$alat95.tar.7z" ] \
    || gagal "berkas .tar.7z lewat stub $alat95 tidak jadi"
done
# format git kustom tar.7z terdaftar dipakai
# lebih dulu: git shim mendaftar tar.7z dan
# melayani --format=tar.7z sebagai tar polos,
# stub 7zz di PATH yang sama gagal bila
# dipanggil; gabung harus lolos tanpa alat
mkdir -p "$TMP/bin95-kustom"
cat > "$TMP/bin95-kustom/git" <<SHIM95
#!/bin/sh
if [ "\$1" = archive ] && [ "\$2" = "--list" ]; then
  printf 'tar\ntgz\ntar.gz\nzip\ntar.7z\n'
  exit 0
fi
if [ "\$1" = archive ]; then
  case "\$2" in
    --format=tar.7z)
      shift 2
      exec "$GIT_ASLI95" archive --format=tar "\$@"
      ;;
  esac
fi
exec "$GIT_ASLI95" "\$@"
SHIM95
cat > "$TMP/bin95-kustom/7zz" <<SHIM95
#!/bin/sh
printf '%s\n' "\$*" > "$TMP/7zz-kustom-dipanggil95.txt"
echo "stub 7zz kustom tidak boleh dipanggil" >&2
exit 1
SHIM95
chmod +x "$TMP/bin95-kustom/git" "$TMP/bin95-kustom/7zz"
PATH="$TMP/bin95-kustom" "$BIN" "$TMP/repo-7z-a" \
  "$TMP/repo-7z-b" "$TMP/hasil95-kustom" \
  --archive "$TMP/arsip95-kustom.tar.7z" --json \
  > "$TMP/out95kustom.json" \
  || gagal ".tar.7z format git kustom harusnya lolos tanpa alat 7z"
[ ! -e "$TMP/7zz-kustom-dipanggil95.txt" ] \
  || gagal "7zz dipanggil padahal format git kustom tar.7z terdaftar"
[ -s "$TMP/arsip95-kustom.tar.7z" ] \
  || gagal "berkas .tar.7z format git kustom tidak jadi"
python3 - "$TMP/arsip95-kustom.tar.7z" <<'PY95' \
  || gagal "isi tar format git kustom tar.7z tidak cocok"
import sys, tarfile
tf = tarfile.open(sys.argv[1], "r:")
nama = [m.name for m in tf.getmembers()]
assert all(n == "hasil95-kustom" or n.startswith("hasil95-kustom/")
           for n in nama), nama
assert not any("rahasia" in n or ".git/" in n for n in nama), nama
PY95
# kapitalisasi .TAR.7Z/.Tar.7z setara .tar.7z:
# JSON path persis, label ringkasan tar+7z
PATH="$TMP/bin95-stub:$PATH" "$BIN" "$TMP/repo-7z-a" \
  "$TMP/repo-7z-b" "$TMP/hasil95-besar" \
  --archive="$TMP/arsip95.TAR.7Z" --json \
  > "$TMP/out95besar.json" \
  || gagal "gabung .TAR.7Z harusnya lolos setara .tar.7z"
grep -q "\"archive\":\"$TMP/arsip95.TAR.7Z\"" \
  "$TMP/out95besar.json" \
  || gagal "json archive .TAR.7Z bukan path persis seperti diberikan"
PATH="$TMP/bin95-stub:$PATH" "$BIN" "$TMP/repo-7z-a" \
  "$TMP/repo-7z-b" "$TMP/hasil95-label" \
  --archive "$TMP/arsip95-label.Tar.7z" > "$TMP/out95label.txt" \
  || gagal "gabung .Tar.7z label harusnya lolos"
grep -q '(tar+7z pohon commit gabungan' "$TMP/out95label.txt" \
  || gagal "ringkasan sukses .Tar.7z tidak menyebut tar+7z"
# nama tersembunyi .hidden.tar.7z sah, nama
# diawali strip dan berisi metakarakter shell
# sah karena tidak pernah jadi argumen alat
# maupun shell, argv stub tetap argv dipaku
PATH="$TMP/bin95-stub:$PATH" "$BIN" "$TMP/repo-7z-a" \
  "$TMP/repo-7z-b" "$TMP/hasil95-hidden" \
  --archive "$TMP/.hidden.tar.7z" > /dev/null \
  || gagal "gabung .hidden.tar.7z harusnya lolos"
[ -f "$TMP/.hidden.tar.7z" ] \
  || gagal "berkas .hidden.tar.7z tidak jadi"
PATH="$TMP/bin95-stub:$PATH" "$BIN" "$TMP/repo-7z-a" \
  "$TMP/repo-7z-b" "$TMP/hasil95-strip" \
  --archive "$TMP/-o -p rahasia.tar.7z" > /dev/null \
  || gagal "gabung .tar.7z nama diawali strip harusnya lolos"
[ -f "$TMP/-o -p rahasia.tar.7z" ] \
  || gagal "berkas .tar.7z nama diawali strip tidak jadi"
PATH="$TMP/bin95-stub:$PATH" "$BIN" "$TMP/repo-7z-a" \
  "$TMP/repo-7z-b" "$TMP/hasil95-shell" \
  --archive "$TMP/arsip95 \$(touch pwn95).tar.7z" > /dev/null \
  || gagal "gabung .tar.7z nama metakarakter harusnya lolos"
[ -f "$TMP/arsip95 \$(touch pwn95).tar.7z" ] \
  || gagal "berkas .tar.7z nama metakarakter tidak jadi"
[ ! -e "$TMP/pwn95" ] && [ ! -e ./pwn95 ] \
  || gagal "nama berkas .tar.7z dieksekusi shell"
[ "$(cat "$TMP/7zz-argv95.txt")" = "a -t7z -sihiji.tar -so -mx=6 -mmt=1 -mtm=off -y -bso0 -bsp0|||" ] \
  || gagal "argv 7zz nama strip/metakarakter bukan argv dipaku"
# prefix berisi strip dan spasi tidak jadi
# opsi alat: entri tar di bawah prefix itu
PATH="$TMP/bin95-stub:$PATH" "$BIN" "$TMP/repo-7z-a" \
  "$TMP/repo-7z-b" "$TMP/hasil95-prefix" \
  --archive "$TMP/arsip95-prefix.tar.7z" \
  --archive-prefix "-rilis v1" > /dev/null \
  || gagal "gabung .tar.7z prefix strip/spasi harusnya lolos"
python3 - "$TMP/arsip95-prefix.tar.7z" <<'PY95' \
  || gagal "prefix strip/spasi .tar.7z tidak diterapkan sekali"
import sys, tarfile
tf = tarfile.open(sys.argv[1], "r:")
nama = [m.name for m in tf.getmembers()]
assert nama and all(n == "-rilis v1" or n.startswith("-rilis v1/")
                    for n in nama), nama
PY95
# pohon kosong tetap arsip sah berisi prefix
# saja (Nuwa), lewat stub yang sama
for r95 in kosong95-a kosong95-b; do
  git init -q -b main "$TMP/repo-$r95"
  git -C "$TMP/repo-$r95" commit -q --allow-empty -m "kosong $r95"
done
PATH="$TMP/bin95-stub:$PATH" "$BIN" "$TMP/repo-kosong95-a" \
  "$TMP/repo-kosong95-b" "$TMP/hasil95-kosong" \
  --archive "$TMP/arsip95-kosong.tar.7z" --json \
  > "$TMP/out95kosong.json" \
  || gagal "gabung pohon kosong .tar.7z harusnya lolos"
python3 - "$TMP/arsip95-kosong.tar.7z" <<'PY95' \
  || gagal "tar.7z pohon kosong harusnya hanya entri prefix"
import sys, tarfile
tf = tarfile.open(sys.argv[1], "r:")
anggota = tf.getmembers()
assert all(m.name in ("hasil95-kosong", "hasil95-kosong/")
           for m in anggota), [m.name for m in anggota]
assert not any(m.isfile() for m in anggota)
PY95
# dry-run: path + label kanonis + prefix final,
# tidak membuat berkas maupun output
PATH="$TMP/bin95-stub:$PATH" "$BIN" "$TMP/repo-7z-a" \
  "$TMP/repo-7z-b" "$TMP/hasil95-dry" \
  --archive "$TMP/arsip95-dry.tar.7Z" --archive-prefix rilis/v1 \
  --dry-run > "$TMP/out95dry.txt" \
  || gagal "dry-run .tar.7Z harusnya lolos"
grep -q "archive: $TMP/arsip95-dry.tar.7Z" "$TMP/out95dry.txt" \
  || gagal "dry-run .tar.7Z tidak menyebut path persis"
grep -q '(tar+7z pohon commit gabungan' "$TMP/out95dry.txt" \
  || gagal "dry-run .tar.7Z tidak menyebut tar+7z"
grep -q 'awalan folder rilis/v1/' "$TMP/out95dry.txt" \
  || gagal "dry-run .tar.7Z tidak menyebut prefix final"
[ ! -e "$TMP/arsip95-dry.tar.7Z" ] || gagal "dry-run .tar.7Z membuat berkas"
[ ! -e "$TMP/hasil95-dry" ] || gagal "dry-run .tar.7Z membuat output"
# invalid sama di gabung dan dry-run: nama
# dasar kosong/cuma titik, .7z saja, bertumpuk
# (.tar.7z.zip/.tar.tar.7z/.tgz.7z), ekor
# titik/spasi, tujuan sudah ada/di dalam
# output; semua invalid_archive sebelum
# menulis
echo "sudah ada 7z" > "$TMP/arsip95-sudah-ada.tar.7z"
mkdir -p "$TMP/hasil95-buruk"
arsip_buruk95() {
  "$BIN" "$TMP/repo-7z-a" "$TMP/repo-7z-b" "$TMP/hasil95-buruk" \
    --json "$@" > "$TMP/out95buruk.json" 2>/dev/null \
    && gagal "arsip 7z tidak sah [$*] harusnya gagal"
  grep -q '"code":"invalid_archive"' "$TMP/out95buruk.json" \
    || gagal "arsip 7z tidak sah [$*] tidak berkode invalid_archive"
  [ -z "$(ls -A "$TMP/hasil95-buruk")" ] \
    || gagal "arsip 7z tidak sah [$*] menulis output"
  "$BIN" "$TMP/repo-7z-a" "$TMP/repo-7z-b" "$TMP/hasil95-buruk" \
    --dry-run --json "$@" > "$TMP/out95buruk-dry.json" 2>/dev/null \
    && gagal "dry-run arsip 7z tidak sah [$*] harusnya gagal sama"
  grep -q '"code":"invalid_archive"' "$TMP/out95buruk-dry.json" \
    || gagal "dry-run arsip 7z tidak sah [$*] tidak berkode invalid_archive"
}
arsip_buruk95 --archive "$TMP/.tar.7z"
arsip_buruk95 --archive "$TMP/..tar.7z"
arsip_buruk95 --archive "$TMP/arsip95.7z"
arsip_buruk95 --archive "$TMP/arsip95.tar.7z.zip"
arsip_buruk95 --archive "$TMP/arsip95.tar.tar.7z"
arsip_buruk95 --archive "$TMP/arsip95.tgz.7z"
arsip_buruk95 --archive "$TMP/arsip95.tar.7z.tgz"
arsip_buruk95 --archive "$TMP/arsip95.tar.7z.gz"
arsip_buruk95 --archive "$TMP/arsip95.tar.7z.backup"
arsip_buruk95 --archive "$TMP/arsip95.Tar.7Z.Zip"
arsip_buruk95 --archive "$TMP/arsip95.tar.7z "
arsip_buruk95 --archive "$TMP/arsip95.tar.7z."
arsip_buruk95 --archive "$TMP/arsip95-sudah-ada.tar.7z"
arsip_buruk95 --archive "$TMP/hasil95-buruk/arsip.tar.7z"
[ "$(cat "$TMP/arsip95-sudah-ada.tar.7z")" = "sudah ada 7z" ] \
  || gagal "tujuan .tar.7z yang sudah ada berubah"
[ ! -e "$TMP/arsip95.tar.7z.zip" ] \
  || gagal "arsip bertumpuk .tar.7z.zip tertinggal"
# bareng --verify ditolak, tidak membuat berkas
"$BIN" "$TMP/repo-7z-a" "$TMP/repo-7z-b" "$TMP/hasil95-verify" \
  > /dev/null || gagal "gabung polos buat verify 7z harusnya lolos"
"$BIN" --verify "$TMP/hasil95-verify" \
  "$TMP/repo-7z-a" "$TMP/repo-7z-b" \
  --archive "$TMP/arsip95-verify.tar.7Z" --json \
  > "$TMP/out95verify.json" 2>/dev/null \
  && gagal "--verify --archive .tar.7Z harusnya ditolak"
grep -q '"code":"invalid_archive"' "$TMP/out95verify.json" \
  || gagal "--verify --archive .tar.7Z tidak berkode invalid_archive"
[ ! -e "$TMP/arsip95-verify.tar.7Z" ] \
  || gagal "--verify --archive .tar.7Z membuat berkas"
# alat 7zz/7z/7za tidak ada di PATH terkendali
# (cuma git shim --list empat format lama):
# archive_format_unsupported kalimat Sekhmet
# persis sebelum berkas tujuan dibuat, JSON
# archive:null, tanpa jatuh ke format lain,
# .tar.gz tetap jalan di PATH sama; dry-run
# ikut menolak sama tanpa membuat apa pun
mkdir -p "$TMP/bin95-tanpa"
cp "$TMP/bin95-stub/git" "$TMP/bin95-tanpa/git"
chmod +x "$TMP/bin95-tanpa/git"
PATH="$TMP/bin95-tanpa" "$BIN" "$TMP/repo-7z-a" \
  "$TMP/repo-7z-b" "$TMP/hasil95-tidakdidukung" \
  --archive "$TMP/arsip95-tidakdidukung.tar.7z" \
  --json > "$TMP/out95tanpa.json" 2>/dev/null \
  && gagal ".tar.7z tanpa alat 7z harusnya gagal"
grep -q '"code":"archive_format_unsupported"' "$TMP/out95tanpa.json" \
  || gagal "tanpa alat 7z tidak berkode archive_format_unsupported"
grep -qF 'format .tar.7z tidak didukung Git setempat dan executable 7z, 7zz, atau 7za tidak ditemukan di PATH; tidak ada berkas yang dibuat. Pasang salah satu alat itu atau pilih akhiran arsip lain.' \
  "$TMP/out95tanpa.json" \
  || gagal "tanpa alat 7z pesan bukan kalimat Sekhmet persis"
grep -q '"archive":null' "$TMP/out95tanpa.json" \
  || gagal "tanpa alat 7z JSON archive bukan null"
[ ! -e "$TMP/arsip95-tidakdidukung.tar.7z" ] \
  || gagal "berkas tertinggal sesudah archive_format_unsupported .tar.7z"
[ ! -e "$TMP/hasil95-tidakdidukung" ] \
  || gagal "output tertinggal sesudah archive_format_unsupported .tar.7z"
PATH="$TMP/bin95-tanpa" "$BIN" "$TMP/repo-7z-a" \
  "$TMP/repo-7z-b" "$TMP/hasil95-tidakdidukung-dry" \
  --archive "$TMP/arsip95-tidakdidukung-dry.TAR.7Z" \
  --dry-run --json > "$TMP/out95tanpa-dry.json" 2>/dev/null \
  && gagal "dry-run .TAR.7Z tanpa alat 7z harusnya gagal"
grep -q '"code":"archive_format_unsupported"' "$TMP/out95tanpa-dry.json" \
  || gagal "dry-run tanpa alat 7z tidak berkode archive_format_unsupported"
grep -qF 'format .tar.7z tidak didukung Git setempat' \
  "$TMP/out95tanpa-dry.json" \
  || gagal "dry-run tanpa alat 7z pesan akhiran tidak dinormalkan"
[ ! -e "$TMP/arsip95-tidakdidukung-dry.TAR.7Z" ] \
  || gagal "dry-run tanpa alat 7z membuat berkas"
[ ! -e "$TMP/hasil95-tidakdidukung-dry" ] \
  || gagal "dry-run tanpa alat 7z membuat output"
PATH="$TMP/bin95-tanpa" "$BIN" "$TMP/repo-7z-a" "$TMP/repo-7z-b" \
  "$TMP/hasil95-tanpa-gz" --archive "$TMP/arsip95-tanpa.tar.gz" \
  > /dev/null \
  || gagal ".tar.gz harusnya tetap jalan tanpa alat 7z"
[ -f "$TMP/arsip95-tanpa.tar.gz" ] \
  || gagal "berkas .tar.gz pembanding tanpa alat 7z tidak jadi"
# gagal di tengah aliran: stub 7zz menulis
# parsial dan gagal, stub 7z yang sehat di
# folder sama tidak dicoba ulang (Heimdall),
# archive_failed, JSON archive:null, pesan
# menyebut alat dan status keluarnya, arsip
# parsial terhapus, output bersih
mkdir -p "$TMP/bin95-gagal"
cp "$TMP/bin95-stub/git" "$TMP/bin95-gagal/git"
cat > "$TMP/bin95-gagal/7zz" <<'SHIM95'
#!/bin/sh
printf 'parsial'
echo "shim 7zz gagal di tengah" >&2
exit 1
SHIM95
cat > "$TMP/bin95-gagal/7z" <<SHIM95
#!/bin/sh
printf '%s\n' "\$*" > "$TMP/7z-gagal-dipanggil95.txt"
exec cat
SHIM95
chmod +x "$TMP/bin95-gagal/git" "$TMP/bin95-gagal/7zz" \
  "$TMP/bin95-gagal/7z"
PATH="$TMP/bin95-gagal:$PATH" "$BIN" "$TMP/repo-7z-a" \
  "$TMP/repo-7z-b" "$TMP/hasil95-gagal" \
  --archive "$TMP/arsip95-gagal.tar.7z" \
  --json > "$TMP/out95gagal.json" 2>/dev/null \
  && gagal ".tar.7z gagal tengah harusnya gagal"
grep -q '"code":"archive_failed"' "$TMP/out95gagal.json" \
  || gagal "gagal tengah .tar.7z tidak berkode archive_failed"
grep -q '"archive":null' "$TMP/out95gagal.json" \
  || gagal "gagal tengah .tar.7z JSON archive bukan null"
grep -q 'alat 7zz berakhir dengan exit status: 1' "$TMP/out95gagal.json" \
  || gagal "gagal tengah .tar.7z tidak menyebut alat dan statusnya"
[ ! -e "$TMP/7z-gagal-dipanggil95.txt" ] \
  || gagal "7z dicoba ulang sesudah 7zz gagal tengah"
[ ! -e "$TMP/arsip95-gagal.tar.7z" ] \
  || gagal "arsip .tar.7z parsial tertinggal sesudah archive_failed"
[ ! -e "$TMP/hasil95-gagal" ] \
  || gagal "output tertinggal sesudah archive_failed .tar.7z"
# tar di hulu gagal sementara stub 7zz selesai
# bersih: hasil tetap dibuang archive_failed,
# bukan diterima karena ujung aliran sukses
mkdir -p "$TMP/bin95-hulu"
cat > "$TMP/bin95-hulu/git" <<SHIM95
#!/bin/sh
if [ "\$1" = archive ] && [ "\$2" = "--list" ]; then
  printf 'tar\ntgz\ntar.gz\nzip\n'
  exit 0
fi
if [ "\$1" = archive ] && [ "\$2" = "--format=tar" ]; then
  printf 'tar parsial dari hulu'
  echo "shim git archive gagal di hulu" >&2
  exit 1
fi
exec "$GIT_ASLI95" "\$@"
SHIM95
cp "$TMP/bin95-stub/7zz" "$TMP/bin95-hulu/7zz"
chmod +x "$TMP/bin95-hulu/git" "$TMP/bin95-hulu/7zz"
PATH="$TMP/bin95-hulu:$PATH" "$BIN" "$TMP/repo-7z-a" \
  "$TMP/repo-7z-b" "$TMP/hasil95-hulu" \
  --archive "$TMP/arsip95-hulu.tar.7z" \
  --json > "$TMP/out95hulu.json" 2>/dev/null \
  && gagal ".tar.7z tar hulu gagal harusnya gagal"
grep -q '"code":"archive_failed"' "$TMP/out95hulu.json" \
  || gagal "tar hulu gagal .tar.7z tidak berkode archive_failed"
grep -q '"archive":null' "$TMP/out95hulu.json" \
  || gagal "tar hulu gagal .tar.7z JSON archive bukan null"
[ ! -e "$TMP/arsip95-hulu.tar.7z" ] \
  || gagal "arsip .tar.7z tertinggal sesudah tar hulu gagal"
[ ! -e "$TMP/hasil95-hulu" ] \
  || gagal "output tertinggal sesudah tar hulu gagal .tar.7z"
# paritas permukaan: help, completion, man,
# README, contoh CI menyebut kelima belas akhiran
# serentak, tanpa daftar lama tertinggal
"$BIN" --help > "$TMP/help95.txt" || gagal "help 7z gagal"
grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' \
  "$TMP/help95.txt" \
  || gagal "help tidak menyebut kelima belas akhiran arsip"
grep -qF 'archive_format_unsupported' "$TMP/help95.txt" \
  || gagal "help 7z tidak menyebut archive_format_unsupported"
grep -qF -- 'a -t7z -sihiji.tar -so -mx=6 -mmt=1 -mtm=off -y -bso0 -bsp0' "$TMP/help95.txt" \
  || gagal "help 7z tidak menyebut argv alat dipaku"
for shell95 in zsh fish; do
  "$BIN" --completion "$shell95" > "$TMP/completion95.txt" \
    || gagal "completion $shell95 7z gagal"
  grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' \
    "$TMP/completion95.txt" \
    || gagal "completion $shell95 tidak menyebut kelima belas akhiran"
done
"$BIN" --completion bash > "$TMP/completion95.bash"
grep -qF '*.[tT][aA][rR]|*.[tT][aA][rR].[gG][zZ]|*.[tT][gG][zZ]|*.[zZ][iI][pP]|*.[tT][aA][rR].[xX][zZ]|*.[tT][aA][rR].[zZ][sS][tT]|*.[tT][aA][rR].[bB][zZ]2|*.[tT][aA][rR].[lL][zZ]4|*.[tT][aA][rR].[bB][rR]|*.[tT][aA][rR].[lL][zZ][mM][aA]|*.[tT][aA][rR].7[zZ]|*.[tT][aA][rR].[zZ][pP][aA][qQ]|*.[tT][aA][rR].[rR][zZ]' \
  "$TMP/completion95.bash" \
  || gagal "completion bash tidak menyaring .tar.7z"
mkdir -p "$TMP/comp95"
touch "$TMP/comp95/a.tar" "$TMP/comp95/b.tar.gz" \
  "$TMP/comp95/c.tgz" "$TMP/comp95/d.zip" \
  "$TMP/comp95/e.tar.xz" "$TMP/comp95/f.tar.zst" \
  "$TMP/comp95/g.tar.bz2" "$TMP/comp95/h.tar.LZ4" \
  "$TMP/comp95/i.tar.LZMA" "$TMP/comp95/j.tar.7Z" \
  "$TMP/comp95/k.7z"
( cd "$TMP/comp95" && bash -c '
    source "$1"
    COMP_WORDS=(hiji --archive ""); COMP_CWORD=2; _hiji
    printf "%s\n" "${COMPREPLY[@]}"
  ' _ "$TMP/completion95.bash" > "$TMP/comp95-hasil.txt" ) \
  || gagal "completion bash --archive 7z tidak jalan"
for berkas95 in a.tar b.tar.gz c.tgz d.zip e.tar.xz f.tar.zst g.tar.bz2 h.tar.LZ4 i.tar.LZMA j.tar.7Z; do
  grep -qx "$berkas95" "$TMP/comp95-hasil.txt" \
    || gagal "completion bash tidak menyarankan $berkas95"
done
grep -qx 'k.7z' "$TMP/comp95-hasil.txt" \
  && gagal "completion bash menyarankan k.7z yang ditolak"
"$BIN" --completion zsh > "$TMP/completion95.zsh"
grep -qF '_files -g "*.[tT][aA][rR](-.) *.[tT][aA][rR].[gG][zZ](-.) *.[tT][gG][zZ](-.) *.[zZ][iI][pP](-.) *.[tT][aA][rR].[xX][zZ](-.) *.[tT][aA][rR].[zZ][sS][tT](-.) *.[tT][aA][rR].[bB][zZ]2(-.) *.[tT][aA][rR].[lL][zZ]4(-.) *.[tT][aA][rR].[bB][rR](-.) *.[tT][aA][rR].[lL][zZ][mM][aA](-.) *.[tT][aA][rR].7[zZ](-.) *.[tT][aA][rR].[zZ][pP][aA][qQ](-.) *.[tT][aA][rR].[rR][zZ](-.) *.[tT][aA][rR].[lL][zZ][oO](-.) *.[tT][aA][rR].[lL][zZ](-.) *.[tT][aA][rR].[lL][rR][zZ](-.) *.[tT][xX][zZ](-.) *.[tT][bB][zZ]2(-.) *.[tT][zZ][sS][tT](-.) *.[tT][lL][zZ](-.) *.[tT][bB][zZ](-.)"' \
  "$TMP/completion95.zsh" \
  || gagal "completion zsh tidak menyaring .tar.7z"
"$BIN" --completion fish > "$TMP/completion95.fish"
grep -qF '__fish_complete_suffix .tar' "$TMP/completion95.fish" \
  || gagal "completion fish tidak menyaring akhiran arsip"
grep -qF ' .tar.7z' "$TMP/completion95.fish" \
  || gagal "completion fish tidak mendaftar .tar.7z"
grep -qF ' .TAR.7Z' "$TMP/completion95.fish" \
  || gagal "completion fish tidak mendaftar .TAR.7Z"
"$BIN" --man > "$TMP/man95.txt" || gagal "man 7z gagal"
grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' \
  "$TMP/man95.txt" \
  || gagal "man tidak menyebut kelima belas akhiran arsip"
grep -qF 'merged.tar.7z' "$TMP/man95.txt" \
  || gagal "man tidak memuat contoh .tar.7z"
grep -qF "hiji repo-a repo-b merged --archive merged.tar.7z --json" \
  "$AKAR/README.md" || gagal "README tidak memuat contoh --archive .tar.7z"
grep -qF ".tbz, in" "$AKAR/examples/ci.sh" \
  || gagal "contoh CI tidak menyebut kelima belas akhiran arsip"
grep -qF "archive-7z" "$AKAR/examples/ci.sh" \
  || gagal "contoh CI tidak punya tahap archive-7z .tar.7z"

# 96. --archive <berkas.tar.zpaq> (0.67.0, run
# 30 Des 05.01, tim Zeus+Aegir+Ra): akhiran
# kelima belas yang sah, tidak peka huruf
# besar/kecil (.TAR.ZPAQ/.Tar.Zpaq diterima),
# nama dasar tidak kosong (.tar.zpaq polos dan
# ..tar.zpaq ditolak, .hidden.tar.zpaq sah),
# akhiran bertumpuk (.tar.zpaq.zip,
# .tar.zpaq.tgz, .tar.tar.zpaq, .tgz.zpaq) dan
# .zpaq saja ditolak invalid_archive sebelum
# menulis; format git kustom tar.zpaq dipakai
# lebih dulu bila terdaftar, selain itu tar
# dialirkan lewat alat zpaq di PATH dengan
# argv dipaku persis add - - -method 3
# -threads 1, tanpa shell, tar di stdin dan
# arsip di stdout, nama tujuan/prefix tidak
# pernah jadi argumen bebas; tanpa keduanya
# gagal archive_format_unsupported sebelum
# berkas tujuan dibuat dengan kalimat khusus
# persis, tanpa jatuh ke format lain; gagal
# di tengah aliran archive_failed tanpa arsip
# parsial/output tertinggal dan JSON
# archive:null. Isi pohon sama akhiran lain
# (prefix/export-ignore/subst/symlink/LFS
# pointer/executable/pohon kosong identik),
# JSON archive tetap string/null tanpa field
# format, penerima butuh pengekstrak
# kompatibel ZPAQ, byte tidak dijanjikan
# identik antarversi alat. Alat zpaq asli
# tidak ada di VM run ini, jadi kontrak proses
# dibuktikan stub terkendali yang mencatat
# argv dan menangkap stdin; isi ZPAQ asli
# hanya dibuktikan bila alat asli memang ada
# di mesin yang menjalankan tes.
mkdir -p "$TMP/repo-zpaq-a/sub" "$TMP/repo-zpaq-b"
cd "$TMP/repo-zpaq-a" && git init -q -b main
printf 'rahasia export-ignore\nversi.txt export-subst\n' > .gitattributes
echo "isi zpaq A" > isi.txt
echo "bersarang zpaq A" > sub/bersarang.txt
echo "jangan ikut arsip zpaq" > rahasia
printf 'commit $Format:%%H$\n' > versi.txt
printf '#!/bin/sh\necho jalan\n' > jalan.sh && chmod +x jalan.sh
ln -s isi.txt tautan
printf 'version https://git-lfs.github.com/spec/v1\noid sha256:0000000000000000000000000000000000000000000000000000000000000000\nsize 123\n' > besar.bin
git add . && git commit -qm "commit zpaq a"
cd "$TMP/repo-zpaq-b" && git init -q -b main
echo "isi zpaq B" > isi.txt
git add . && git commit -qm "commit zpaq b"
cd "$TMP"
if command -v zpaq > /dev/null 2>&1; then
  # sukses .tar.zpaq asli: JSON path persis
  # tanpa field format, berkas jadi dan bisa
  # didaftar alatnya
  "$BIN" "$TMP/repo-zpaq-a" "$TMP/repo-zpaq-b" "$TMP/hasil-zpaq96" \
    --archive "$TMP/arsip96.tar.zpaq" --stat --json \
    > "$TMP/out96.json" \
    || gagal "gabung --archive .tar.zpaq harusnya lolos"
  grep -q "\"archive\":\"$TMP/arsip96.tar.zpaq\"" "$TMP/out96.json" \
    || gagal "json archive .tar.zpaq bukan path persis seperti diberikan"
  grep -q 'archive_format' "$TMP/out96.json" \
    && gagal "json .tar.zpaq tidak boleh punya field format arsip baru"
  [ -s "$TMP/arsip96.tar.zpaq" ] || gagal "berkas .tar.zpaq tidak jadi"
  zpaq list "$TMP/arsip96.tar.zpaq" > /dev/null \
    || gagal "zpaq list arsip96.tar.zpaq gagal"
else
  echo "catatan: zpaq asli tidak tersedia, isi .tar.zpaq dibuktikan stub terkendali"
fi
# stub terkendali: git shim --list cuma empat
# format lama, stub zpaq mencatat argv,
# menangkap stdin ke berkas tangkapan, dan
# meneruskan stdin apa adanya ke stdout, jadi
# berkas tujuan adalah tar polos yang bisa
# diperiksa dan kontrak prosesnya terbukti
# persis
mkdir -p "$TMP/bin96-stub"
GIT_ASLI96="$(command -v git)"
cat > "$TMP/bin96-stub/git" <<SHIM96
#!/bin/sh
if [ "\$1" = archive ] && [ "\$2" = "--list" ]; then
  printf 'tar\ntgz\ntar.gz\nzip\n'
  exit 0
fi
exec "$GIT_ASLI96" "\$@"
SHIM96
cat > "$TMP/bin96-stub/zpaq" <<SHIM96
#!/usr/bin/env python3
import sys
with open("$TMP/zpaq-argv96.txt", "w") as berkas:
    berkas.write(" ".join(sys.argv[1:]) + "\n")
data = sys.stdin.buffer.read()
with open("$TMP/zpaq-stdin96.tar", "wb") as berkas:
    berkas.write(data)
sys.stdout.buffer.write(data)
SHIM96
chmod +x "$TMP/bin96-stub/git" "$TMP/bin96-stub/zpaq"
PATH="$TMP/bin96-stub:$PATH" "$BIN" "$TMP/repo-zpaq-a" \
  "$TMP/repo-zpaq-b" "$TMP/hasil96-stub" \
  --archive "$TMP/arsip96-stub.tar.zpaq" --stat --json \
  > "$TMP/out96stub.json" \
  || gagal ".tar.zpaq lewat stub zpaq harusnya lolos"
[ "$(cat "$TMP/zpaq-argv96.txt")" = "add - - -method 3 -threads 1" ] \
  || gagal "argv zpaq bukan argv dipaku: $(cat "$TMP/zpaq-argv96.txt")"
cmp -s "$TMP/zpaq-stdin96.tar" "$TMP/arsip96-stub.tar.zpaq" \
  || gagal "stdin stub zpaq tidak sama keluaran berkas tujuan"
grep -q "\"archive\":\"$TMP/arsip96-stub.tar.zpaq\"" \
  "$TMP/out96stub.json" \
  || gagal "json archive stub .tar.zpaq bukan path persis"
grep -q 'archive_format' "$TMP/out96stub.json" \
  && gagal "json stub .tar.zpaq punya field format arsip baru"
OID96S="$(git -C "$TMP/hasil96-stub" rev-parse HEAD)"
python3 - "$TMP/arsip96-stub.tar.zpaq" "$OID96S" <<'PY96' \
  || gagal "isi tar lewat stub zpaq tidak cocok"
import sys, tarfile
tf = tarfile.open(sys.argv[1], "r:")
anggota = tf.getmembers()
nama = [m.name for m in anggota]
assert all(n == "hasil96-stub" or n.startswith("hasil96-stub/")
           for n in nama), nama
assert not any("rahasia" in n or ".git/" in n for n in nama), nama
isi = {m.name: tf.extractfile(m).read()
       for m in anggota if m.isfile()}
assert isi["hasil96-stub/repo-zpaq-a/isi.txt"] == b"isi zpaq A\n"
assert isi["hasil96-stub/repo-zpaq-b/isi.txt"] == b"isi zpaq B\n"
assert isi["hasil96-stub/repo-zpaq-a/versi.txt"] == \
    ("commit " + sys.argv[2] + "\n").encode()
assert isi["hasil96-stub/repo-zpaq-a/besar.bin"].startswith(
    b"version https://git-lfs.github.com/spec/v1\n")
tautan = tf.getmember("hasil96-stub/repo-zpaq-a/tautan")
assert tautan.issym() and tautan.linkname == "isi.txt", tautan
jalan = tf.getmember("hasil96-stub/repo-zpaq-a/jalan.sh")
assert jalan.mode & 0o111, "bit executable hilang"
PY96
# ringkasan teks mencatat alat yang dipakai
PATH="$TMP/bin96-stub:$PATH" "$BIN" "$TMP/repo-zpaq-a" \
  "$TMP/repo-zpaq-b" "$TMP/hasil96-catat" \
  --archive "$TMP/arsip96-catat.tar.zpaq" > "$TMP/out96catat.txt" \
  || gagal "gabung .tar.zpaq catat alat harusnya lolos"
grep -q 'ditulis lewat zpaq' "$TMP/out96catat.txt" \
  || gagal "ringkasan .tar.zpaq tidak mencatat alat zpaq yang dipakai"
grep -q '(tar+zpaq pohon commit gabungan' "$TMP/out96catat.txt" \
  || gagal "ringkasan .tar.zpaq tidak menyebut tar+zpaq"
# format git kustom tar.zpaq terdaftar dipakai
# lebih dulu: git shim mendaftar tar.zpaq dan
# melayani --format=tar.zpaq sebagai tar polos,
# stub zpaq di PATH yang sama gagal bila
# dipanggil; gabung harus lolos tanpa alat
mkdir -p "$TMP/bin96-kustom"
cat > "$TMP/bin96-kustom/git" <<SHIM96
#!/bin/sh
if [ "\$1" = archive ] && [ "\$2" = "--list" ]; then
  printf 'tar\ntgz\ntar.gz\nzip\ntar.zpaq\n'
  exit 0
fi
if [ "\$1" = archive ]; then
  case "\$2" in
    --format=tar.zpaq)
      shift 2
      exec "$GIT_ASLI96" archive --format=tar "\$@"
      ;;
  esac
fi
exec "$GIT_ASLI96" "\$@"
SHIM96
cat > "$TMP/bin96-kustom/zpaq" <<SHIM96
#!/bin/sh
printf '%s\n' "\$*" > "$TMP/zpaq-kustom-dipanggil96.txt"
echo "stub zpaq kustom tidak boleh dipanggil" >&2
exit 1
SHIM96
chmod +x "$TMP/bin96-kustom/git" "$TMP/bin96-kustom/zpaq"
PATH="$TMP/bin96-kustom" "$BIN" "$TMP/repo-zpaq-a" \
  "$TMP/repo-zpaq-b" "$TMP/hasil96-kustom" \
  --archive "$TMP/arsip96-kustom.tar.zpaq" --json \
  > "$TMP/out96kustom.json" \
  || gagal ".tar.zpaq format git kustom harusnya lolos tanpa alat zpaq"
[ ! -e "$TMP/zpaq-kustom-dipanggil96.txt" ] \
  || gagal "zpaq dipanggil padahal format git kustom tar.zpaq terdaftar"
[ -s "$TMP/arsip96-kustom.tar.zpaq" ] \
  || gagal "berkas .tar.zpaq format git kustom tidak jadi"
python3 - "$TMP/arsip96-kustom.tar.zpaq" <<'PY96' \
  || gagal "isi tar format git kustom tar.zpaq tidak cocok"
import sys, tarfile
tf = tarfile.open(sys.argv[1], "r:")
nama = [m.name for m in tf.getmembers()]
assert all(n == "hasil96-kustom" or n.startswith("hasil96-kustom/")
           for n in nama), nama
assert not any("rahasia" in n or ".git/" in n for n in nama), nama
PY96
# kapitalisasi .TAR.ZPAQ/.Tar.Zpaq setara
# .tar.zpaq: JSON path persis, label ringkasan
# tar+zpaq
PATH="$TMP/bin96-stub:$PATH" "$BIN" "$TMP/repo-zpaq-a" \
  "$TMP/repo-zpaq-b" "$TMP/hasil96-besar" \
  --archive="$TMP/arsip96.TAR.ZPAQ" --json \
  > "$TMP/out96besar.json" \
  || gagal "gabung .TAR.ZPAQ harusnya lolos setara .tar.zpaq"
grep -q "\"archive\":\"$TMP/arsip96.TAR.ZPAQ\"" \
  "$TMP/out96besar.json" \
  || gagal "json archive .TAR.ZPAQ bukan path persis seperti diberikan"
PATH="$TMP/bin96-stub:$PATH" "$BIN" "$TMP/repo-zpaq-a" \
  "$TMP/repo-zpaq-b" "$TMP/hasil96-label" \
  --archive "$TMP/arsip96-label.Tar.Zpaq" > "$TMP/out96label.txt" \
  || gagal "gabung .Tar.Zpaq label harusnya lolos"
grep -q '(tar+zpaq pohon commit gabungan' "$TMP/out96label.txt" \
  || gagal "ringkasan sukses .Tar.Zpaq tidak menyebut tar+zpaq"
# nama tersembunyi .hidden.tar.zpaq sah, nama
# diawali strip dan berisi metakarakter shell
# sah karena tidak pernah jadi argumen alat
# maupun shell, argv stub tetap argv dipaku
PATH="$TMP/bin96-stub:$PATH" "$BIN" "$TMP/repo-zpaq-a" \
  "$TMP/repo-zpaq-b" "$TMP/hasil96-hidden" \
  --archive "$TMP/.hidden.tar.zpaq" > /dev/null \
  || gagal "gabung .hidden.tar.zpaq harusnya lolos"
[ -f "$TMP/.hidden.tar.zpaq" ] \
  || gagal "berkas .hidden.tar.zpaq tidak jadi"
PATH="$TMP/bin96-stub:$PATH" "$BIN" "$TMP/repo-zpaq-a" \
  "$TMP/repo-zpaq-b" "$TMP/hasil96-strip" \
  --archive "$TMP/-o -p rahasia.tar.zpaq" > /dev/null \
  || gagal "gabung .tar.zpaq nama diawali strip harusnya lolos"
[ -f "$TMP/-o -p rahasia.tar.zpaq" ] \
  || gagal "berkas .tar.zpaq nama diawali strip tidak jadi"
PATH="$TMP/bin96-stub:$PATH" "$BIN" "$TMP/repo-zpaq-a" \
  "$TMP/repo-zpaq-b" "$TMP/hasil96-shell" \
  --archive "$TMP/arsip96 \$(touch pwn96).tar.zpaq" > /dev/null \
  || gagal "gabung .tar.zpaq nama metakarakter harusnya lolos"
[ -f "$TMP/arsip96 \$(touch pwn96).tar.zpaq" ] \
  || gagal "berkas .tar.zpaq nama metakarakter tidak jadi"
[ ! -e "$TMP/pwn96" ] && [ ! -e ./pwn96 ] \
  || gagal "nama berkas .tar.zpaq dieksekusi shell"
[ "$(cat "$TMP/zpaq-argv96.txt")" = "add - - -method 3 -threads 1" ] \
  || gagal "argv zpaq nama strip/metakarakter bukan argv dipaku"
# prefix berisi strip dan spasi tidak jadi
# opsi alat: entri tar di bawah prefix itu
PATH="$TMP/bin96-stub:$PATH" "$BIN" "$TMP/repo-zpaq-a" \
  "$TMP/repo-zpaq-b" "$TMP/hasil96-prefix" \
  --archive "$TMP/arsip96-prefix.tar.zpaq" \
  --archive-prefix "-rilis v1" > /dev/null \
  || gagal "gabung .tar.zpaq prefix strip/spasi harusnya lolos"
python3 - "$TMP/arsip96-prefix.tar.zpaq" <<'PY96' \
  || gagal "prefix strip/spasi .tar.zpaq tidak diterapkan sekali"
import sys, tarfile
tf = tarfile.open(sys.argv[1], "r:")
nama = [m.name for m in tf.getmembers()]
assert nama and all(n == "-rilis v1" or n.startswith("-rilis v1/")
                    for n in nama), nama
PY96
# pohon kosong tetap arsip sah berisi prefix
# saja, lewat stub yang sama
for r96 in kosong96-a kosong96-b; do
  git init -q -b main "$TMP/repo-$r96"
  git -C "$TMP/repo-$r96" commit -q --allow-empty -m "kosong $r96"
done
PATH="$TMP/bin96-stub:$PATH" "$BIN" "$TMP/repo-kosong96-a" \
  "$TMP/repo-kosong96-b" "$TMP/hasil96-kosong" \
  --archive "$TMP/arsip96-kosong.tar.zpaq" --json \
  > "$TMP/out96kosong.json" \
  || gagal "gabung pohon kosong .tar.zpaq harusnya lolos"
python3 - "$TMP/arsip96-kosong.tar.zpaq" <<'PY96' \
  || gagal "tar.zpaq pohon kosong harusnya hanya entri prefix"
import sys, tarfile
tf = tarfile.open(sys.argv[1], "r:")
anggota = tf.getmembers()
assert all(m.name in ("hasil96-kosong", "hasil96-kosong/")
           for m in anggota), [m.name for m in anggota]
assert not any(m.isfile() for m in anggota)
PY96
# dry-run: path + label kanonis + prefix final,
# tidak membuat berkas maupun output
PATH="$TMP/bin96-stub:$PATH" "$BIN" "$TMP/repo-zpaq-a" \
  "$TMP/repo-zpaq-b" "$TMP/hasil96-dry" \
  --archive "$TMP/arsip96-dry.tar.ZPAQ" --archive-prefix rilis/v1 \
  --dry-run > "$TMP/out96dry.txt" \
  || gagal "dry-run .tar.ZPAQ harusnya lolos"
grep -q "archive: $TMP/arsip96-dry.tar.ZPAQ" "$TMP/out96dry.txt" \
  || gagal "dry-run .tar.ZPAQ tidak menyebut path persis"
grep -q '(tar+zpaq pohon commit gabungan' "$TMP/out96dry.txt" \
  || gagal "dry-run .tar.ZPAQ tidak menyebut tar+zpaq"
grep -q 'awalan folder rilis/v1/' "$TMP/out96dry.txt" \
  || gagal "dry-run .tar.ZPAQ tidak menyebut prefix final"
[ ! -e "$TMP/arsip96-dry.tar.ZPAQ" ] || gagal "dry-run .tar.ZPAQ membuat berkas"
[ ! -e "$TMP/hasil96-dry" ] || gagal "dry-run .tar.ZPAQ membuat output"
# invalid sama di gabung dan dry-run: nama
# dasar kosong/cuma titik, .zpaq saja,
# bertumpuk (.tar.zpaq.zip/.tar.zpaq.tgz/
# .tar.tar.zpaq/.tgz.zpaq), ekor titik/spasi,
# tujuan sudah ada/di dalam output; semua
# invalid_archive sebelum menulis
echo "sudah ada zpaq" > "$TMP/arsip96-sudah-ada.tar.zpaq"
mkdir -p "$TMP/hasil96-buruk"
arsip_buruk96() {
  "$BIN" "$TMP/repo-zpaq-a" "$TMP/repo-zpaq-b" "$TMP/hasil96-buruk" \
    --json "$@" > "$TMP/out96buruk.json" 2>/dev/null \
    && gagal "arsip zpaq tidak sah [$*] harusnya gagal"
  grep -q '"code":"invalid_archive"' "$TMP/out96buruk.json" \
    || gagal "arsip zpaq tidak sah [$*] tidak berkode invalid_archive"
  [ -z "$(ls -A "$TMP/hasil96-buruk")" ] \
    || gagal "arsip zpaq tidak sah [$*] menulis output"
  "$BIN" "$TMP/repo-zpaq-a" "$TMP/repo-zpaq-b" "$TMP/hasil96-buruk" \
    --dry-run --json "$@" > "$TMP/out96buruk-dry.json" 2>/dev/null \
    && gagal "dry-run arsip zpaq tidak sah [$*] harusnya gagal sama"
  grep -q '"code":"invalid_archive"' "$TMP/out96buruk-dry.json" \
    || gagal "dry-run arsip zpaq tidak sah [$*] tidak berkode invalid_archive"
}
arsip_buruk96 --archive "$TMP/.tar.zpaq"
arsip_buruk96 --archive "$TMP/..tar.zpaq"
arsip_buruk96 --archive "$TMP/arsip96.zpaq"
arsip_buruk96 --archive "$TMP/arsip96.tar.zpaq.zip"
arsip_buruk96 --archive "$TMP/arsip96.tar.zpaq.tgz"
arsip_buruk96 --archive "$TMP/arsip96.tar.tar.zpaq"
arsip_buruk96 --archive "$TMP/arsip96.tgz.zpaq"
arsip_buruk96 --archive "$TMP/arsip96.tar.zpaq.gz"
arsip_buruk96 --archive "$TMP/arsip96.tar.zpaq.backup"
arsip_buruk96 --archive "$TMP/arsip96.Tar.Zpaq.Zip"
arsip_buruk96 --archive "$TMP/arsip96.tar.zpaq "
arsip_buruk96 --archive "$TMP/arsip96.tar.zpaq."
arsip_buruk96 --archive "$TMP/arsip96-sudah-ada.tar.zpaq"
arsip_buruk96 --archive "$TMP/hasil96-buruk/arsip.tar.zpaq"
[ "$(cat "$TMP/arsip96-sudah-ada.tar.zpaq")" = "sudah ada zpaq" ] \
  || gagal "tujuan .tar.zpaq yang sudah ada berubah"
[ ! -e "$TMP/arsip96.tar.zpaq.zip" ] \
  || gagal "arsip bertumpuk .tar.zpaq.zip tertinggal"
# bareng --verify ditolak, tidak membuat berkas
"$BIN" "$TMP/repo-zpaq-a" "$TMP/repo-zpaq-b" "$TMP/hasil96-verify" \
  > /dev/null || gagal "gabung polos buat verify zpaq harusnya lolos"
"$BIN" --verify "$TMP/hasil96-verify" \
  "$TMP/repo-zpaq-a" "$TMP/repo-zpaq-b" \
  --archive "$TMP/arsip96-verify.tar.ZPAQ" --json \
  > "$TMP/out96verify.json" 2>/dev/null \
  && gagal "--verify --archive .tar.ZPAQ harusnya ditolak"
grep -q '"code":"invalid_archive"' "$TMP/out96verify.json" \
  || gagal "--verify --archive .tar.ZPAQ tidak berkode invalid_archive"
[ ! -e "$TMP/arsip96-verify.tar.ZPAQ" ] \
  || gagal "--verify --archive .tar.ZPAQ membuat berkas"
# alat zpaq tidak ada di PATH terkendali (cuma
# git shim --list empat format lama):
# archive_format_unsupported kalimat khusus
# persis sebelum berkas tujuan dibuat, JSON
# archive:null, tanpa jatuh ke format lain,
# .tar.gz tetap jalan di PATH sama; dry-run
# ikut menolak sama tanpa membuat apa pun
mkdir -p "$TMP/bin96-tanpa"
cp "$TMP/bin96-stub/git" "$TMP/bin96-tanpa/git"
chmod +x "$TMP/bin96-tanpa/git"
PATH="$TMP/bin96-tanpa" "$BIN" "$TMP/repo-zpaq-a" \
  "$TMP/repo-zpaq-b" "$TMP/hasil96-tidakdidukung" \
  --archive "$TMP/arsip96-tidakdidukung.tar.zpaq" \
  --json > "$TMP/out96tanpa.json" 2>/dev/null \
  && gagal ".tar.zpaq tanpa alat zpaq harusnya gagal"
grep -q '"code":"archive_format_unsupported"' "$TMP/out96tanpa.json" \
  || gagal "tanpa alat zpaq tidak berkode archive_format_unsupported"
grep -qF 'format .tar.zpaq tidak didukung Git setempat dan executable zpaq tidak ditemukan di PATH; tidak ada berkas yang dibuat. Pasang alat itu atau pilih akhiran arsip lain.' \
  "$TMP/out96tanpa.json" \
  || gagal "tanpa alat zpaq pesan bukan kalimat khusus persis"
grep -q '"archive":null' "$TMP/out96tanpa.json" \
  || gagal "tanpa alat zpaq JSON archive bukan null"
[ ! -e "$TMP/arsip96-tidakdidukung.tar.zpaq" ] \
  || gagal "berkas tertinggal sesudah archive_format_unsupported .tar.zpaq"
[ ! -e "$TMP/hasil96-tidakdidukung" ] \
  || gagal "output tertinggal sesudah archive_format_unsupported .tar.zpaq"
PATH="$TMP/bin96-tanpa" "$BIN" "$TMP/repo-zpaq-a" \
  "$TMP/repo-zpaq-b" "$TMP/hasil96-tidakdidukung-dry" \
  --archive "$TMP/arsip96-tidakdidukung-dry.TAR.ZPAQ" \
  --dry-run --json > "$TMP/out96tanpa-dry.json" 2>/dev/null \
  && gagal "dry-run .TAR.ZPAQ tanpa alat zpaq harusnya gagal"
grep -q '"code":"archive_format_unsupported"' "$TMP/out96tanpa-dry.json" \
  || gagal "dry-run tanpa alat zpaq tidak berkode archive_format_unsupported"
grep -qF 'format .tar.zpaq tidak didukung Git setempat' \
  "$TMP/out96tanpa-dry.json" \
  || gagal "dry-run tanpa alat zpaq pesan akhiran tidak dinormalkan"
[ ! -e "$TMP/arsip96-tidakdidukung-dry.TAR.ZPAQ" ] \
  || gagal "dry-run tanpa alat zpaq membuat berkas"
[ ! -e "$TMP/hasil96-tidakdidukung-dry" ] \
  || gagal "dry-run tanpa alat zpaq membuat output"
PATH="$TMP/bin96-tanpa" "$BIN" "$TMP/repo-zpaq-a" "$TMP/repo-zpaq-b" \
  "$TMP/hasil96-tanpa-gz" --archive "$TMP/arsip96-tanpa.tar.gz" \
  > /dev/null \
  || gagal ".tar.gz harusnya tetap jalan tanpa alat zpaq"
[ -f "$TMP/arsip96-tanpa.tar.gz" ] \
  || gagal "berkas .tar.gz pembanding tanpa alat zpaq tidak jadi"
# gagal di tengah aliran: stub zpaq menulis
# parsial dan gagal, archive_failed, JSON
# archive:null, pesan menyebut alat dan status
# keluarnya, arsip parsial terhapus, output
# bersih
mkdir -p "$TMP/bin96-gagal"
cp "$TMP/bin96-stub/git" "$TMP/bin96-gagal/git"
cat > "$TMP/bin96-gagal/zpaq" <<'SHIM96'
#!/bin/sh
printf 'parsial'
echo "shim zpaq gagal di tengah" >&2
exit 1
SHIM96
chmod +x "$TMP/bin96-gagal/git" "$TMP/bin96-gagal/zpaq"
PATH="$TMP/bin96-gagal:$PATH" "$BIN" "$TMP/repo-zpaq-a" \
  "$TMP/repo-zpaq-b" "$TMP/hasil96-gagal" \
  --archive "$TMP/arsip96-gagal.tar.zpaq" \
  --json > "$TMP/out96gagal.json" 2>/dev/null \
  && gagal ".tar.zpaq gagal tengah harusnya gagal"
grep -q '"code":"archive_failed"' "$TMP/out96gagal.json" \
  || gagal "gagal tengah .tar.zpaq tidak berkode archive_failed"
grep -q '"archive":null' "$TMP/out96gagal.json" \
  || gagal "gagal tengah .tar.zpaq JSON archive bukan null"
grep -q 'alat zpaq berakhir dengan exit status: 1' "$TMP/out96gagal.json" \
  || gagal "gagal tengah .tar.zpaq tidak menyebut alat dan statusnya"
[ ! -e "$TMP/arsip96-gagal.tar.zpaq" ] \
  || gagal "arsip .tar.zpaq parsial tertinggal sesudah archive_failed"
[ ! -e "$TMP/hasil96-gagal" ] \
  || gagal "output tertinggal sesudah archive_failed .tar.zpaq"
# tar di hulu gagal sementara stub zpaq selesai
# bersih: hasil tetap dibuang archive_failed,
# bukan diterima karena ujung aliran sukses
mkdir -p "$TMP/bin96-hulu"
cat > "$TMP/bin96-hulu/git" <<SHIM96
#!/bin/sh
if [ "\$1" = archive ] && [ "\$2" = "--list" ]; then
  printf 'tar\ntgz\ntar.gz\nzip\n'
  exit 0
fi
if [ "\$1" = archive ] && [ "\$2" = "--format=tar" ]; then
  printf 'tar parsial dari hulu'
  echo "shim git archive gagal di hulu" >&2
  exit 1
fi
exec "$GIT_ASLI96" "\$@"
SHIM96
cp "$TMP/bin96-stub/zpaq" "$TMP/bin96-hulu/zpaq"
chmod +x "$TMP/bin96-hulu/git" "$TMP/bin96-hulu/zpaq"
PATH="$TMP/bin96-hulu:$PATH" "$BIN" "$TMP/repo-zpaq-a" \
  "$TMP/repo-zpaq-b" "$TMP/hasil96-hulu" \
  --archive "$TMP/arsip96-hulu.tar.zpaq" \
  --json > "$TMP/out96hulu.json" 2>/dev/null \
  && gagal ".tar.zpaq tar hulu gagal harusnya gagal"
grep -q '"code":"archive_failed"' "$TMP/out96hulu.json" \
  || gagal "tar hulu gagal .tar.zpaq tidak berkode archive_failed"
grep -q '"archive":null' "$TMP/out96hulu.json" \
  || gagal "tar hulu gagal .tar.zpaq JSON archive bukan null"
[ ! -e "$TMP/arsip96-hulu.tar.zpaq" ] \
  || gagal "arsip .tar.zpaq tertinggal sesudah tar hulu gagal"
[ ! -e "$TMP/hasil96-hulu" ] \
  || gagal "output tertinggal sesudah tar hulu gagal .tar.zpaq"
# paritas permukaan: help, completion, man,
# README, contoh CI menyebut kelima belas
# akhiran serentak, tanpa daftar lama
# tertinggal
"$BIN" --help > "$TMP/help96.txt" || gagal "help zpaq gagal"
grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' \
  "$TMP/help96.txt" \
  || gagal "help tidak menyebut kelima belas akhiran arsip"
grep -qF 'archive_format_unsupported' "$TMP/help96.txt" \
  || gagal "help zpaq tidak menyebut archive_format_unsupported"
grep -qF -- 'add - - -method 3 -threads 1' "$TMP/help96.txt" \
  || gagal "help zpaq tidak menyebut argv alat dipaku"
for shell96 in zsh fish; do
  "$BIN" --completion "$shell96" > "$TMP/completion96.txt" \
    || gagal "completion $shell96 zpaq gagal"
  grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' \
    "$TMP/completion96.txt" \
    || gagal "completion $shell96 tidak menyebut kelima belas akhiran"
done
"$BIN" --completion bash > "$TMP/completion96.bash"
grep -qF '*.[tT][aA][rR]|*.[tT][aA][rR].[gG][zZ]|*.[tT][gG][zZ]|*.[zZ][iI][pP]|*.[tT][aA][rR].[xX][zZ]|*.[tT][aA][rR].[zZ][sS][tT]|*.[tT][aA][rR].[bB][zZ]2|*.[tT][aA][rR].[lL][zZ]4|*.[tT][aA][rR].[bB][rR]|*.[tT][aA][rR].[lL][zZ][mM][aA]|*.[tT][aA][rR].7[zZ]|*.[tT][aA][rR].[zZ][pP][aA][qQ]|*.[tT][aA][rR].[rR][zZ]' \
  "$TMP/completion96.bash" \
  || gagal "completion bash tidak menyaring .tar.zpaq"
mkdir -p "$TMP/comp96"
touch "$TMP/comp96/a.tar" "$TMP/comp96/b.tar.gz" \
  "$TMP/comp96/c.tgz" "$TMP/comp96/d.zip" \
  "$TMP/comp96/e.tar.xz" "$TMP/comp96/f.tar.zst" \
  "$TMP/comp96/g.tar.bz2" "$TMP/comp96/h.tar.LZ4" \
  "$TMP/comp96/i.tar.LZMA" "$TMP/comp96/j.tar.7Z" \
  "$TMP/comp96/k.tar.ZPAQ" "$TMP/comp96/l.zpaq"
( cd "$TMP/comp96" && bash -c '
    source "$1"
    COMP_WORDS=(hiji --archive ""); COMP_CWORD=2; _hiji
    printf "%s\n" "${COMPREPLY[@]}"
  ' _ "$TMP/completion96.bash" > "$TMP/comp96-hasil.txt" ) \
  || gagal "completion bash --archive zpaq tidak jalan"
for berkas96 in a.tar b.tar.gz c.tgz d.zip e.tar.xz f.tar.zst g.tar.bz2 h.tar.LZ4 i.tar.LZMA j.tar.7Z k.tar.ZPAQ; do
  grep -qx "$berkas96" "$TMP/comp96-hasil.txt" \
    || gagal "completion bash tidak menyarankan $berkas96"
done
grep -qx 'l.zpaq' "$TMP/comp96-hasil.txt" \
  && gagal "completion bash menyarankan l.zpaq yang ditolak"
"$BIN" --completion zsh > "$TMP/completion96.zsh"
grep -qF '_files -g "*.[tT][aA][rR](-.) *.[tT][aA][rR].[gG][zZ](-.) *.[tT][gG][zZ](-.) *.[zZ][iI][pP](-.) *.[tT][aA][rR].[xX][zZ](-.) *.[tT][aA][rR].[zZ][sS][tT](-.) *.[tT][aA][rR].[bB][zZ]2(-.) *.[tT][aA][rR].[lL][zZ]4(-.) *.[tT][aA][rR].[bB][rR](-.) *.[tT][aA][rR].[lL][zZ][mM][aA](-.) *.[tT][aA][rR].7[zZ](-.) *.[tT][aA][rR].[zZ][pP][aA][qQ](-.) *.[tT][aA][rR].[rR][zZ](-.) *.[tT][aA][rR].[lL][zZ][oO](-.) *.[tT][aA][rR].[lL][zZ](-.) *.[tT][aA][rR].[lL][rR][zZ](-.) *.[tT][xX][zZ](-.) *.[tT][bB][zZ]2(-.) *.[tT][zZ][sS][tT](-.) *.[tT][lL][zZ](-.) *.[tT][bB][zZ](-.)"' \
  "$TMP/completion96.zsh" \
  || gagal "completion zsh tidak menyaring .tar.zpaq"
"$BIN" --completion fish > "$TMP/completion96.fish"
grep -qF '__fish_complete_suffix .tar' "$TMP/completion96.fish" \
  || gagal "completion fish tidak menyaring akhiran arsip"
grep -qF ' .tar.zpaq' "$TMP/completion96.fish" \
  || gagal "completion fish tidak mendaftar .tar.zpaq"
grep -qF ' .TAR.ZPAQ' "$TMP/completion96.fish" \
  || gagal "completion fish tidak mendaftar .TAR.ZPAQ"
"$BIN" --man > "$TMP/man96.txt" || gagal "man zpaq gagal"
grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' \
  "$TMP/man96.txt" \
  || gagal "man tidak menyebut kelima belas akhiran arsip"
grep -qF 'merged.tar.zpaq' "$TMP/man96.txt" \
  || gagal "man tidak memuat contoh .tar.zpaq"
grep -qF "hiji repo-a repo-b merged --archive merged.tar.zpaq --json" \
  "$AKAR/README.md" || gagal "README tidak memuat contoh --archive .tar.zpaq"
grep -qF ".tbz, in" "$AKAR/examples/ci.sh" \
  || gagal "contoh CI tidak menyebut kelima belas akhiran arsip"
grep -qF "archive-zpaq" "$AKAR/examples/ci.sh" \
  || gagal "contoh CI tidak punya tahap archive-zpaq .tar.zpaq"

# 97. --archive <berkas.tar.rz> (0.67.0, run
# 30 Des 06.01, tim Zeus+Aegir+Ra): akhiran
# kelima belas yang sah, tidak peka huruf
# besar/kecil (.TAR.RZ/.Tar.Rz diterima),
# nama dasar tidak kosong (.tar.rz polos dan
# ..tar.rz ditolak, .hidden.tar.rz sah),
# akhiran bertumpuk (.tar.rz.zip,
# .tar.rz.tgz, .tar.tar.rz, .tgz.rz) dan
# .rz saja ditolak invalid_archive sebelum
# menulis; format git kustom tar.rz dipakai
# lebih dulu bila terdaftar, selain itu tar
# dialirkan lewat alat rzip di PATH dengan
# argv dipaku persis -6 -, tanpa shell, RZIP
# dibersihkan dari env, tar di stdin dan
# arsip di stdout, nama tujuan/prefix tidak
# pernah jadi argumen bebas; tanpa keduanya
# gagal archive_format_unsupported sebelum
# berkas tujuan dibuat dengan kalimat khusus
# persis, tanpa jatuh ke format lain; gagal
# di tengah aliran archive_failed tanpa arsip
# parsial/output tertinggal dan JSON
# archive:null. Isi pohon sama akhiran lain
# (prefix/export-ignore/subst/symlink/LFS
# pointer/executable/pohon kosong identik),
# JSON archive tetap string/null tanpa field
# format, penerima butuh pengekstrak
# kompatibel rzip, byte tidak dijanjikan
# identik antarversi alat. Alat rzip asli
# tidak ada di VM run ini, jadi kontrak proses
# dibuktikan stub terkendali yang mencatat
# argv dan menangkap stdin; isi rzip asli
# hanya dibuktikan bila alat asli memang ada
# di mesin yang menjalankan tes.
mkdir -p "$TMP/repo-rz-a/sub" "$TMP/repo-rz-b"
cd "$TMP/repo-rz-a" && git init -q -b main
printf 'rahasia export-ignore\nversi.txt export-subst\n' > .gitattributes
echo "isi rz A" > isi.txt
echo "bersarang rz A" > sub/bersarang.txt
echo "jangan ikut arsip rz" > rahasia
printf 'commit $Format:%%H$\n' > versi.txt
printf '#!/bin/sh\necho jalan\n' > jalan.sh && chmod +x jalan.sh
ln -s isi.txt tautan
printf 'version https://git-lfs.github.com/spec/v1\noid sha256:0000000000000000000000000000000000000000000000000000000000000000\nsize 123\n' > besar.bin
git add . && git commit -qm "commit rz a"
cd "$TMP/repo-rz-b" && git init -q -b main
echo "isi rz B" > isi.txt
git add . && git commit -qm "commit rz b"
cd "$TMP"
if command -v rzip > /dev/null 2>&1; then
  # sukses .tar.rz asli: JSON path persis
  # tanpa field format, berkas jadi dan bisa
  # didaftar alatnya
  "$BIN" "$TMP/repo-rz-a" "$TMP/repo-rz-b" "$TMP/hasil-rz97" \
    --archive "$TMP/arsip97.tar.rz" --stat --json \
    > "$TMP/out97.json" \
    || gagal "gabung --archive .tar.rz harusnya lolos"
  grep -q "\"archive\":\"$TMP/arsip97.tar.rz\"" "$TMP/out97.json" \
    || gagal "json archive .tar.rz bukan path persis seperti diberikan"
  grep -q 'archive_format' "$TMP/out97.json" \
    && gagal "json .tar.rz tidak boleh punya field format arsip baru"
  [ -s "$TMP/arsip97.tar.rz" ] || gagal "berkas .tar.rz tidak jadi"
  rzip -d - < "$TMP/arsip97.tar.rz" | tar -tf - > /dev/null \
    || gagal "rzip -d arsip97.tar.rz gagal"
else
  echo "catatan: rzip asli tidak tersedia, isi .tar.rz dibuktikan stub terkendali"
fi
# stub terkendali: git shim --list cuma empat
# format lama, stub rzip mencatat argv,
# menangkap stdin ke berkas tangkapan, dan
# meneruskan stdin apa adanya ke stdout, jadi
# berkas tujuan adalah tar polos yang bisa
# diperiksa dan kontrak prosesnya terbukti
# persis
mkdir -p "$TMP/bin97-stub"
GIT_ASLI97="$(command -v git)"
cat > "$TMP/bin97-stub/git" <<SHIM97
#!/bin/sh
if [ "\$1" = archive ] && [ "\$2" = "--list" ]; then
  printf 'tar\ntgz\ntar.gz\nzip\n'
  exit 0
fi
exec "$GIT_ASLI97" "\$@"
SHIM97
cat > "$TMP/bin97-stub/rzip" <<SHIM97
#!/usr/bin/env python3
import sys
import os
with open("$TMP/rz-argv97.txt", "w") as berkas:
    berkas.write(" ".join(sys.argv[1:]) + "\n")
with open("$TMP/rz-env97.txt", "w") as berkas:
    berkas.write(os.environ.get("RZIP", "<tidak ada>") + "\n")
data = sys.stdin.buffer.read()
with open("$TMP/rz-stdin97.tar", "wb") as berkas:
    berkas.write(data)
sys.stdout.buffer.write(data)
SHIM97
chmod +x "$TMP/bin97-stub/git" "$TMP/bin97-stub/rzip"
RZIP="--opsi-suntikan" PATH="$TMP/bin97-stub:$PATH" "$BIN" "$TMP/repo-rz-a" \
  "$TMP/repo-rz-b" "$TMP/hasil97-stub" \
  --archive "$TMP/arsip97-stub.tar.rz" --stat --json \
  > "$TMP/out97stub.json" \
  || gagal ".tar.rz lewat stub rzip harusnya lolos"
[ "$(cat "$TMP/rz-argv97.txt")" = "-6 -" ] \
  || gagal "argv rzip bukan argv dipaku: $(cat "$TMP/rz-argv97.txt")"
[ "$(cat "$TMP/rz-env97.txt")" = "<tidak ada>" ] \
  || gagal "RZIP dari env luar tidak dibersihkan: $(cat "$TMP/rz-env97.txt")"
cmp -s "$TMP/rz-stdin97.tar" "$TMP/arsip97-stub.tar.rz" \
  || gagal "stdin stub rzip tidak sama keluaran berkas tujuan"
grep -q "\"archive\":\"$TMP/arsip97-stub.tar.rz\"" \
  "$TMP/out97stub.json" \
  || gagal "json archive stub .tar.rz bukan path persis"
grep -q 'archive_format' "$TMP/out97stub.json" \
  && gagal "json stub .tar.rz punya field format arsip baru"
OID97S="$(git -C "$TMP/hasil97-stub" rev-parse HEAD)"
python3 - "$TMP/arsip97-stub.tar.rz" "$OID97S" <<'PY97' \
  || gagal "isi tar lewat stub rzip tidak cocok"
import sys, tarfile
tf = tarfile.open(sys.argv[1], "r:")
anggota = tf.getmembers()
nama = [m.name for m in anggota]
assert all(n == "hasil97-stub" or n.startswith("hasil97-stub/")
           for n in nama), nama
assert not any("rahasia" in n or ".git/" in n for n in nama), nama
isi = {m.name: tf.extractfile(m).read()
       for m in anggota if m.isfile()}
assert isi["hasil97-stub/repo-rz-a/isi.txt"] == b"isi rz A\n"
assert isi["hasil97-stub/repo-rz-b/isi.txt"] == b"isi rz B\n"
assert isi["hasil97-stub/repo-rz-a/versi.txt"] == \
    ("commit " + sys.argv[2] + "\n").encode()
assert isi["hasil97-stub/repo-rz-a/besar.bin"].startswith(
    b"version https://git-lfs.github.com/spec/v1\n")
tautan = tf.getmember("hasil97-stub/repo-rz-a/tautan")
assert tautan.issym() and tautan.linkname == "isi.txt", tautan
jalan = tf.getmember("hasil97-stub/repo-rz-a/jalan.sh")
assert jalan.mode & 0o111, "bit executable hilang"
PY97
# ringkasan teks mencatat alat yang dipakai
PATH="$TMP/bin97-stub:$PATH" "$BIN" "$TMP/repo-rz-a" \
  "$TMP/repo-rz-b" "$TMP/hasil97-catat" \
  --archive "$TMP/arsip97-catat.tar.rz" > "$TMP/out97catat.txt" \
  || gagal "gabung .tar.rz catat alat harusnya lolos"
grep -q 'ditulis lewat rzip' "$TMP/out97catat.txt" \
  || gagal "ringkasan .tar.rz tidak mencatat alat rzip yang dipakai"
grep -q '(tar+rzip pohon commit gabungan' "$TMP/out97catat.txt" \
  || gagal "ringkasan .tar.rz tidak menyebut tar+rzip"
# format git kustom tar.rz terdaftar dipakai
# lebih dulu: git shim mendaftar tar.rz dan
# melayani --format=tar.rz sebagai tar polos,
# stub rzip di PATH yang sama gagal bila
# dipanggil; gabung harus lolos tanpa alat
mkdir -p "$TMP/bin97-kustom"
cat > "$TMP/bin97-kustom/git" <<SHIM97
#!/bin/sh
if [ "\$1" = archive ] && [ "\$2" = "--list" ]; then
  printf 'tar\ntgz\ntar.gz\nzip\ntar.rz\n'
  exit 0
fi
if [ "\$1" = archive ]; then
  case "\$2" in
    --format=tar.rz)
      shift 2
      exec "$GIT_ASLI97" archive --format=tar "\$@"
      ;;
  esac
fi
exec "$GIT_ASLI97" "\$@"
SHIM97
cat > "$TMP/bin97-kustom/rzip" <<SHIM97
#!/bin/sh
printf '%s\n' "\$*" > "$TMP/rz-kustom-dipanggil97.txt"
echo "stub rzip kustom tidak boleh dipanggil" >&2
exit 1
SHIM97
chmod +x "$TMP/bin97-kustom/git" "$TMP/bin97-kustom/rzip"
PATH="$TMP/bin97-kustom" "$BIN" "$TMP/repo-rz-a" \
  "$TMP/repo-rz-b" "$TMP/hasil97-kustom" \
  --archive "$TMP/arsip97-kustom.tar.rz" --json \
  > "$TMP/out97kustom.json" \
  || gagal ".tar.rz format git kustom harusnya lolos tanpa alat rzip"
[ ! -e "$TMP/rz-kustom-dipanggil97.txt" ] \
  || gagal "rz dipanggil padahal format git kustom tar.rz terdaftar"
[ -s "$TMP/arsip97-kustom.tar.rz" ] \
  || gagal "berkas .tar.rz format git kustom tidak jadi"
python3 - "$TMP/arsip97-kustom.tar.rz" <<'PY97' \
  || gagal "isi tar format git kustom tar.rz tidak cocok"
import sys, tarfile
tf = tarfile.open(sys.argv[1], "r:")
nama = [m.name for m in tf.getmembers()]
assert all(n == "hasil97-kustom" or n.startswith("hasil97-kustom/")
           for n in nama), nama
assert not any("rahasia" in n or ".git/" in n for n in nama), nama
PY97
# kapitalisasi .TAR.RZ/.Tar.Rz setara
# .tar.rz: JSON path persis, label ringkasan
# tar+rzip
PATH="$TMP/bin97-stub:$PATH" "$BIN" "$TMP/repo-rz-a" \
  "$TMP/repo-rz-b" "$TMP/hasil97-besar" \
  --archive="$TMP/arsip97.TAR.RZ" --json \
  > "$TMP/out97besar.json" \
  || gagal "gabung .TAR.RZ harusnya lolos setara .tar.rz"
grep -q "\"archive\":\"$TMP/arsip97.TAR.RZ\"" \
  "$TMP/out97besar.json" \
  || gagal "json archive .TAR.RZ bukan path persis seperti diberikan"
PATH="$TMP/bin97-stub:$PATH" "$BIN" "$TMP/repo-rz-a" \
  "$TMP/repo-rz-b" "$TMP/hasil97-label" \
  --archive "$TMP/arsip97-label.Tar.Rz" > "$TMP/out97label.txt" \
  || gagal "gabung .Tar.Rz label harusnya lolos"
grep -q '(tar+rzip pohon commit gabungan' "$TMP/out97label.txt" \
  || gagal "ringkasan sukses .Tar.Rz tidak menyebut tar+rzip"
# nama tersembunyi .hidden.tar.rz sah, nama
# diawali strip dan berisi metakarakter shell
# sah karena tidak pernah jadi argumen alat
# maupun shell, argv stub tetap argv dipaku
PATH="$TMP/bin97-stub:$PATH" "$BIN" "$TMP/repo-rz-a" \
  "$TMP/repo-rz-b" "$TMP/hasil97-hidden" \
  --archive "$TMP/.hidden.tar.rz" > /dev/null \
  || gagal "gabung .hidden.tar.rz harusnya lolos"
[ -f "$TMP/.hidden.tar.rz" ] \
  || gagal "berkas .hidden.tar.rz tidak jadi"
PATH="$TMP/bin97-stub:$PATH" "$BIN" "$TMP/repo-rz-a" \
  "$TMP/repo-rz-b" "$TMP/hasil97-strip" \
  --archive "$TMP/-o -p rahasia.tar.rz" > /dev/null \
  || gagal "gabung .tar.rz nama diawali strip harusnya lolos"
[ -f "$TMP/-o -p rahasia.tar.rz" ] \
  || gagal "berkas .tar.rz nama diawali strip tidak jadi"
PATH="$TMP/bin97-stub:$PATH" "$BIN" "$TMP/repo-rz-a" \
  "$TMP/repo-rz-b" "$TMP/hasil97-shell" \
  --archive "$TMP/arsip97 \$(touch pwn97).tar.rz" > /dev/null \
  || gagal "gabung .tar.rz nama metakarakter harusnya lolos"
[ -f "$TMP/arsip97 \$(touch pwn97).tar.rz" ] \
  || gagal "berkas .tar.rz nama metakarakter tidak jadi"
[ ! -e "$TMP/pwn97" ] && [ ! -e ./pwn97 ] \
  || gagal "nama berkas .tar.rz dieksekusi shell"
[ "$(cat "$TMP/rz-argv97.txt")" = "-6 -" ] \
  || gagal "argv rzip nama strip/metakarakter bukan argv dipaku"
# prefix berisi strip dan spasi tidak jadi
# opsi alat: entri tar di bawah prefix itu
PATH="$TMP/bin97-stub:$PATH" "$BIN" "$TMP/repo-rz-a" \
  "$TMP/repo-rz-b" "$TMP/hasil97-prefix" \
  --archive "$TMP/arsip97-prefix.tar.rz" \
  --archive-prefix "-rilis v1" > /dev/null \
  || gagal "gabung .tar.rz prefix strip/spasi harusnya lolos"
python3 - "$TMP/arsip97-prefix.tar.rz" <<'PY97' \
  || gagal "prefix strip/spasi .tar.rz tidak diterapkan sekali"
import sys, tarfile
tf = tarfile.open(sys.argv[1], "r:")
nama = [m.name for m in tf.getmembers()]
assert nama and all(n == "-rilis v1" or n.startswith("-rilis v1/")
                    for n in nama), nama
PY97
# pohon kosong tetap arsip sah berisi prefix
# saja, lewat stub yang sama
for r97 in kosong97-a kosong97-b; do
  git init -q -b main "$TMP/repo-$r97"
  git -C "$TMP/repo-$r97" commit -q --allow-empty -m "kosong $r97"
done
PATH="$TMP/bin97-stub:$PATH" "$BIN" "$TMP/repo-kosong97-a" \
  "$TMP/repo-kosong97-b" "$TMP/hasil97-kosong" \
  --archive "$TMP/arsip97-kosong.tar.rz" --json \
  > "$TMP/out97kosong.json" \
  || gagal "gabung pohon kosong .tar.rz harusnya lolos"
python3 - "$TMP/arsip97-kosong.tar.rz" <<'PY97' \
  || gagal "tar.rz pohon kosong harusnya hanya entri prefix"
import sys, tarfile
tf = tarfile.open(sys.argv[1], "r:")
anggota = tf.getmembers()
assert all(m.name in ("hasil97-kosong", "hasil97-kosong/")
           for m in anggota), [m.name for m in anggota]
assert not any(m.isfile() for m in anggota)
PY97
# dry-run: path + label kanonis + prefix final,
# tidak membuat berkas maupun output
PATH="$TMP/bin97-stub:$PATH" "$BIN" "$TMP/repo-rz-a" \
  "$TMP/repo-rz-b" "$TMP/hasil97-dry" \
  --archive "$TMP/arsip97-dry.tar.RZ" --archive-prefix rilis/v1 \
  --dry-run > "$TMP/out97dry.txt" \
  || gagal "dry-run .tar.RZ harusnya lolos"
grep -q "archive: $TMP/arsip97-dry.tar.RZ" "$TMP/out97dry.txt" \
  || gagal "dry-run .tar.RZ tidak menyebut path persis"
grep -q '(tar+rzip pohon commit gabungan' "$TMP/out97dry.txt" \
  || gagal "dry-run .tar.RZ tidak menyebut tar+rzip"
grep -q 'awalan folder rilis/v1/' "$TMP/out97dry.txt" \
  || gagal "dry-run .tar.RZ tidak menyebut prefix final"
[ ! -e "$TMP/arsip97-dry.tar.RZ" ] || gagal "dry-run .tar.RZ membuat berkas"
[ ! -e "$TMP/hasil97-dry" ] || gagal "dry-run .tar.RZ membuat output"
# invalid sama di gabung dan dry-run: nama
# dasar kosong/cuma titik, .rz saja,
# bertumpuk (.tar.rz.zip/.tar.rz.tgz/
# .tar.tar.rz/.tgz.rz), ekor titik/spasi,
# tujuan sudah ada/di dalam output; semua
# invalid_archive sebelum menulis
echo "sudah ada rz" > "$TMP/arsip97-sudah-ada.tar.rz"
mkdir -p "$TMP/hasil97-buruk"
arsip_buruk97() {
  "$BIN" "$TMP/repo-rz-a" "$TMP/repo-rz-b" "$TMP/hasil97-buruk" \
    --json "$@" > "$TMP/out97buruk.json" 2>/dev/null \
    && gagal "arsip rz tidak sah [$*] harusnya gagal"
  grep -q '"code":"invalid_archive"' "$TMP/out97buruk.json" \
    || gagal "arsip rz tidak sah [$*] tidak berkode invalid_archive"
  [ -z "$(ls -A "$TMP/hasil97-buruk")" ] \
    || gagal "arsip rz tidak sah [$*] menulis output"
  "$BIN" "$TMP/repo-rz-a" "$TMP/repo-rz-b" "$TMP/hasil97-buruk" \
    --dry-run --json "$@" > "$TMP/out97buruk-dry.json" 2>/dev/null \
    && gagal "dry-run arsip rz tidak sah [$*] harusnya gagal sama"
  grep -q '"code":"invalid_archive"' "$TMP/out97buruk-dry.json" \
    || gagal "dry-run arsip rz tidak sah [$*] tidak berkode invalid_archive"
}
arsip_buruk97 --archive "$TMP/.tar.rz"
arsip_buruk97 --archive "$TMP/..tar.rz"
arsip_buruk97 --archive "$TMP/arsip97.rz"
arsip_buruk97 --archive "$TMP/arsip97.tar.rz.zip"
arsip_buruk97 --archive "$TMP/arsip97.tar.rz.tgz"
arsip_buruk97 --archive "$TMP/arsip97.tar.tar.rz"
arsip_buruk97 --archive "$TMP/arsip97.tgz.rz"
arsip_buruk97 --archive "$TMP/arsip97.tar.rz.gz"
arsip_buruk97 --archive "$TMP/arsip97.tar.rz.backup"
arsip_buruk97 --archive "$TMP/arsip97.Tar.Rz.Zip"
arsip_buruk97 --archive "$TMP/arsip97.tar.rz "
arsip_buruk97 --archive "$TMP/arsip97.tar.rz."
arsip_buruk97 --archive "$TMP/arsip97-sudah-ada.tar.rz"
arsip_buruk97 --archive "$TMP/hasil97-buruk/arsip.tar.rz"
[ "$(cat "$TMP/arsip97-sudah-ada.tar.rz")" = "sudah ada rz" ] \
  || gagal "tujuan .tar.rz yang sudah ada berubah"
[ ! -e "$TMP/arsip97.tar.rz.zip" ] \
  || gagal "arsip bertumpuk .tar.rz.zip tertinggal"
# bareng --verify ditolak, tidak membuat berkas
"$BIN" "$TMP/repo-rz-a" "$TMP/repo-rz-b" "$TMP/hasil97-verify" \
  > /dev/null || gagal "gabung polos buat verify rz harusnya lolos"
"$BIN" --verify "$TMP/hasil97-verify" \
  "$TMP/repo-rz-a" "$TMP/repo-rz-b" \
  --archive "$TMP/arsip97-verify.tar.RZ" --json \
  > "$TMP/out97verify.json" 2>/dev/null \
  && gagal "--verify --archive .tar.RZ harusnya ditolak"
grep -q '"code":"invalid_archive"' "$TMP/out97verify.json" \
  || gagal "--verify --archive .tar.RZ tidak berkode invalid_archive"
[ ! -e "$TMP/arsip97-verify.tar.RZ" ] \
  || gagal "--verify --archive .tar.RZ membuat berkas"
# alat rzip tidak ada di PATH terkendali (cuma
# git shim --list empat format lama):
# archive_format_unsupported kalimat khusus
# persis sebelum berkas tujuan dibuat, JSON
# archive:null, tanpa jatuh ke format lain,
# .tar.gz tetap jalan di PATH sama; dry-run
# ikut menolak sama tanpa membuat apa pun
mkdir -p "$TMP/bin97-tanpa"
cp "$TMP/bin97-stub/git" "$TMP/bin97-tanpa/git"
chmod +x "$TMP/bin97-tanpa/git"
PATH="$TMP/bin97-tanpa" "$BIN" "$TMP/repo-rz-a" \
  "$TMP/repo-rz-b" "$TMP/hasil97-tidakdidukung" \
  --archive "$TMP/arsip97-tidakdidukung.tar.rz" \
  --json > "$TMP/out97tanpa.json" 2>/dev/null \
  && gagal ".tar.rz tanpa alat rzip harusnya gagal"
grep -q '"code":"archive_format_unsupported"' "$TMP/out97tanpa.json" \
  || gagal "tanpa alat rzip tidak berkode archive_format_unsupported"
grep -qF 'format .tar.rz tidak didukung Git setempat dan executable rzip tidak ditemukan di PATH; tidak ada berkas yang dibuat. Pasang alat itu atau pilih akhiran arsip lain.' \
  "$TMP/out97tanpa.json" \
  || gagal "tanpa alat rzip pesan bukan kalimat khusus persis"
grep -q '"archive":null' "$TMP/out97tanpa.json" \
  || gagal "tanpa alat rzip JSON archive bukan null"
[ ! -e "$TMP/arsip97-tidakdidukung.tar.rz" ] \
  || gagal "berkas tertinggal sesudah archive_format_unsupported .tar.rz"
[ ! -e "$TMP/hasil97-tidakdidukung" ] \
  || gagal "output tertinggal sesudah archive_format_unsupported .tar.rz"
PATH="$TMP/bin97-tanpa" "$BIN" "$TMP/repo-rz-a" \
  "$TMP/repo-rz-b" "$TMP/hasil97-tidakdidukung-dry" \
  --archive "$TMP/arsip97-tidakdidukung-dry.TAR.RZ" \
  --dry-run --json > "$TMP/out97tanpa-dry.json" 2>/dev/null \
  && gagal "dry-run .TAR.RZ tanpa alat rzip harusnya gagal"
grep -q '"code":"archive_format_unsupported"' "$TMP/out97tanpa-dry.json" \
  || gagal "dry-run tanpa alat rzip tidak berkode archive_format_unsupported"
grep -qF 'format .tar.rz tidak didukung Git setempat' \
  "$TMP/out97tanpa-dry.json" \
  || gagal "dry-run tanpa alat rzip pesan akhiran tidak dinormalkan"
[ ! -e "$TMP/arsip97-tidakdidukung-dry.TAR.RZ" ] \
  || gagal "dry-run tanpa alat rzip membuat berkas"
[ ! -e "$TMP/hasil97-tidakdidukung-dry" ] \
  || gagal "dry-run tanpa alat rzip membuat output"
PATH="$TMP/bin97-tanpa" "$BIN" "$TMP/repo-rz-a" "$TMP/repo-rz-b" \
  "$TMP/hasil97-tanpa-gz" --archive "$TMP/arsip97-tanpa.tar.gz" \
  > /dev/null \
  || gagal ".tar.gz harusnya tetap jalan tanpa alat rzip"
[ -f "$TMP/arsip97-tanpa.tar.gz" ] \
  || gagal "berkas .tar.gz pembanding tanpa alat rzip tidak jadi"
# gagal di tengah aliran: stub rzip menulis
# parsial dan gagal, archive_failed, JSON
# archive:null, pesan menyebut alat dan status
# keluarnya, arsip parsial terhapus, output
# bersih
mkdir -p "$TMP/bin97-gagal"
cp "$TMP/bin97-stub/git" "$TMP/bin97-gagal/git"
cat > "$TMP/bin97-gagal/rzip" <<'SHIM97'
#!/bin/sh
printf 'parsial'
echo "shim rzip gagal di tengah" >&2
exit 1
SHIM97
chmod +x "$TMP/bin97-gagal/git" "$TMP/bin97-gagal/rzip"
PATH="$TMP/bin97-gagal:$PATH" "$BIN" "$TMP/repo-rz-a" \
  "$TMP/repo-rz-b" "$TMP/hasil97-gagal" \
  --archive "$TMP/arsip97-gagal.tar.rz" \
  --json > "$TMP/out97gagal.json" 2>/dev/null \
  && gagal ".tar.rz gagal tengah harusnya gagal"
grep -q '"code":"archive_failed"' "$TMP/out97gagal.json" \
  || gagal "gagal tengah .tar.rz tidak berkode archive_failed"
grep -q '"archive":null' "$TMP/out97gagal.json" \
  || gagal "gagal tengah .tar.rz JSON archive bukan null"
grep -q 'alat rzip berakhir dengan exit status: 1' "$TMP/out97gagal.json" \
  || gagal "gagal tengah .tar.rz tidak menyebut alat dan statusnya"
[ ! -e "$TMP/arsip97-gagal.tar.rz" ] \
  || gagal "arsip .tar.rz parsial tertinggal sesudah archive_failed"
[ ! -e "$TMP/hasil97-gagal" ] \
  || gagal "output tertinggal sesudah archive_failed .tar.rz"
# tar di hulu gagal sementara stub rzip selesai
# bersih: hasil tetap dibuang archive_failed,
# bukan diterima karena ujung aliran sukses
mkdir -p "$TMP/bin97-hulu"
cat > "$TMP/bin97-hulu/git" <<SHIM97
#!/bin/sh
if [ "\$1" = archive ] && [ "\$2" = "--list" ]; then
  printf 'tar\ntgz\ntar.gz\nzip\n'
  exit 0
fi
if [ "\$1" = archive ] && [ "\$2" = "--format=tar" ]; then
  printf 'tar parsial dari hulu'
  echo "shim git archive gagal di hulu" >&2
  exit 1
fi
exec "$GIT_ASLI97" "\$@"
SHIM97
cp "$TMP/bin97-stub/rzip" "$TMP/bin97-hulu/rzip"
chmod +x "$TMP/bin97-hulu/git" "$TMP/bin97-hulu/rzip"
PATH="$TMP/bin97-hulu:$PATH" "$BIN" "$TMP/repo-rz-a" \
  "$TMP/repo-rz-b" "$TMP/hasil97-hulu" \
  --archive "$TMP/arsip97-hulu.tar.rz" \
  --json > "$TMP/out97hulu.json" 2>/dev/null \
  && gagal ".tar.rz tar hulu gagal harusnya gagal"
grep -q '"code":"archive_failed"' "$TMP/out97hulu.json" \
  || gagal "tar hulu gagal .tar.rz tidak berkode archive_failed"
grep -q '"archive":null' "$TMP/out97hulu.json" \
  || gagal "tar hulu gagal .tar.rz JSON archive bukan null"
[ ! -e "$TMP/arsip97-hulu.tar.rz" ] \
  || gagal "arsip .tar.rz tertinggal sesudah tar hulu gagal"
[ ! -e "$TMP/hasil97-hulu" ] \
  || gagal "output tertinggal sesudah tar hulu gagal .tar.rz"
# paritas permukaan: help, completion, man,
# README, contoh CI menyebut kelima belas
# akhiran serentak, tanpa daftar lama
# tertinggal
"$BIN" --help > "$TMP/help97.txt" || gagal "help rz gagal"
grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' \
  "$TMP/help97.txt" \
  || gagal "help tidak menyebut kelima belas akhiran arsip"
grep -qF 'archive_format_unsupported' "$TMP/help97.txt" \
  || gagal "help rzip tidak menyebut archive_format_unsupported"
grep -qF -- '-6 -' "$TMP/help97.txt" \
  || gagal "help rzip tidak menyebut argv alat dipaku"
for shell97 in zsh fish; do
  "$BIN" --completion "$shell97" > "$TMP/completion97.txt" \
    || gagal "completion $shell97 rzip gagal"
  grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' \
    "$TMP/completion97.txt" \
    || gagal "completion $shell97 tidak menyebut kelima belas akhiran"
done
"$BIN" --completion bash > "$TMP/completion97.bash"
grep -qF '*.[tT][aA][rR]|*.[tT][aA][rR].[gG][zZ]|*.[tT][gG][zZ]|*.[zZ][iI][pP]|*.[tT][aA][rR].[xX][zZ]|*.[tT][aA][rR].[zZ][sS][tT]|*.[tT][aA][rR].[bB][zZ]2|*.[tT][aA][rR].[lL][zZ]4|*.[tT][aA][rR].[bB][rR]|*.[tT][aA][rR].[lL][zZ][mM][aA]|*.[tT][aA][rR].7[zZ]|*.[tT][aA][rR].[zZ][pP][aA][qQ]|*.[tT][aA][rR].[rR][zZ]' \
  "$TMP/completion97.bash" \
  || gagal "completion bash tidak menyaring .tar.rz"
mkdir -p "$TMP/comp97"
touch "$TMP/comp97/a.tar" "$TMP/comp97/b.tar.gz" \
  "$TMP/comp97/c.tgz" "$TMP/comp97/d.zip" \
  "$TMP/comp97/e.tar.xz" "$TMP/comp97/f.tar.zst" \
  "$TMP/comp97/g.tar.bz2" "$TMP/comp97/h.tar.LZ4" \
  "$TMP/comp97/i.tar.LZMA" "$TMP/comp97/j.tar.7Z" \
  "$TMP/comp97/k.tar.RZ" "$TMP/comp97/l.rz"
( cd "$TMP/comp97" && bash -c '
    source "$1"
    COMP_WORDS=(hiji --archive ""); COMP_CWORD=2; _hiji
    printf "%s\n" "${COMPREPLY[@]}"
  ' _ "$TMP/completion97.bash" > "$TMP/comp97-hasil.txt" ) \
  || gagal "completion bash --archive rzip tidak jalan"
for berkas97 in a.tar b.tar.gz c.tgz d.zip e.tar.xz f.tar.zst g.tar.bz2 h.tar.LZ4 i.tar.LZMA j.tar.7Z k.tar.RZ; do
  grep -qx "$berkas97" "$TMP/comp97-hasil.txt" \
    || gagal "completion bash tidak menyarankan $berkas97"
done
grep -qx 'l.rz' "$TMP/comp97-hasil.txt" \
  && gagal "completion bash menyarankan l.rz yang ditolak"
"$BIN" --completion zsh > "$TMP/completion97.zsh"
grep -qF '_files -g "*.[tT][aA][rR](-.) *.[tT][aA][rR].[gG][zZ](-.) *.[tT][gG][zZ](-.) *.[zZ][iI][pP](-.) *.[tT][aA][rR].[xX][zZ](-.) *.[tT][aA][rR].[zZ][sS][tT](-.) *.[tT][aA][rR].[bB][zZ]2(-.) *.[tT][aA][rR].[lL][zZ]4(-.) *.[tT][aA][rR].[bB][rR](-.) *.[tT][aA][rR].[lL][zZ][mM][aA](-.) *.[tT][aA][rR].7[zZ](-.) *.[tT][aA][rR].[zZ][pP][aA][qQ](-.) *.[tT][aA][rR].[rR][zZ](-.) *.[tT][aA][rR].[lL][zZ][oO](-.) *.[tT][aA][rR].[lL][zZ](-.) *.[tT][aA][rR].[lL][rR][zZ](-.) *.[tT][xX][zZ](-.) *.[tT][bB][zZ]2(-.) *.[tT][zZ][sS][tT](-.) *.[tT][lL][zZ](-.) *.[tT][bB][zZ](-.)"' \
  "$TMP/completion97.zsh" \
  || gagal "completion zsh tidak menyaring .tar.rz"
"$BIN" --completion fish > "$TMP/completion97.fish"
grep -qF '__fish_complete_suffix .tar' "$TMP/completion97.fish" \
  || gagal "completion fish tidak menyaring akhiran arsip"
grep -qF ' .tar.rz' "$TMP/completion97.fish" \
  || gagal "completion fish tidak mendaftar .tar.rz"
grep -qF ' .TAR.RZ' "$TMP/completion97.fish" \
  || gagal "completion fish tidak mendaftar .TAR.RZ"
"$BIN" --man > "$TMP/man97.txt" || gagal "man rzip gagal"
grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' \
  "$TMP/man97.txt" \
  || gagal "man tidak menyebut kelima belas akhiran arsip"
grep -qF 'merged.tar.rz' "$TMP/man97.txt" \
  || gagal "man tidak memuat contoh .tar.rz"
grep -qF "hiji repo-a repo-b merged --archive merged.tar.rz --json" \
  "$AKAR/README.md" || gagal "README tidak memuat contoh --archive .tar.rz"
grep -qF ".tbz, in" "$AKAR/examples/ci.sh" \
  || gagal "contoh CI tidak menyebut kelima belas akhiran arsip"
grep -qF "archive-rz" "$AKAR/examples/ci.sh" \
  || gagal "contoh CI tidak punya tahap archive-rz .tar.rz"



# 98. --archive <berkas.tar.lzo> (0.67.0, run
# 30 Des 07.01, tim Zeus+Aegir+Ra): akhiran
# kelima belas yang sah, tidak peka huruf
# besar/kecil (.TAR.LZO/.Tar.Lzo diterima),
# nama dasar tidak kosong (.tar.lzo polos dan
# ..tar.lzo ditolak, .hidden.tar.lzo sah),
# akhiran bertumpuk (.tar.lzo.zip,
# .tar.lzo.tgz, .tar.tar.lzo, .tgz.lzo) dan
# .lzo saja ditolak invalid_archive sebelum
# menulis; format git kustom tar.lzo dipakai
# lebih dulu bila terdaftar, selain itu tar
# dialirkan lewat alat lzop di PATH dengan
# argv dipaku persis -6 -c -, tanpa shell,
# LZOP/LZOP_OPT dibersihkan dari env, tar di
# stdin dan arsip di stdout, nama tujuan/prefix tidak
# pernah jadi argumen bebas; tanpa keduanya
# gagal archive_format_unsupported sebelum
# berkas tujuan dibuat dengan kalimat khusus
# persis, tanpa jatuh ke format lain; gagal
# di tengah aliran archive_failed tanpa arsip
# parsial/output tertinggal dan JSON
# archive:null. Isi pohon sama akhiran lain
# (prefix/export-ignore/subst/symlink/LFS
# pointer/executable/pohon kosong identik),
# JSON archive tetap string/null tanpa field
# format, penerima butuh pengekstrak
# kompatibel lzop, byte tidak dijanjikan
# identik antarversi alat. Alat lzop asli
# tidak ada di VM run ini, jadi kontrak proses
# dibuktikan stub terkendali yang mencatat
# argv dan menangkap stdin; isi lzop asli
# hanya dibuktikan bila alat asli memang ada
# di mesin yang menjalankan tes.
mkdir -p "$TMP/repo-lzo-a/sub" "$TMP/repo-lzo-b"
cd "$TMP/repo-lzo-a" && git init -q -b main
printf 'rahasia export-ignore\nversi.txt export-subst\n' > .gitattributes
echo "isi lzo A" > isi.txt
echo "bersarang lzo A" > sub/bersarang.txt
echo "jangan ikut arsip lzo" > rahasia
printf 'commit $Format:%%H$\n' > versi.txt
printf '#!/bin/sh\necho jalan\n' > jalan.sh && chmod +x jalan.sh
ln -s isi.txt tautan
printf 'version https://git-lfs.github.com/spec/v1\noid sha256:0000000000000000000000000000000000000000000000000000000000000000\nsize 123\n' > besar.bin
git add . && git commit -qm "commit lzo a"
cd "$TMP/repo-lzo-b" && git init -q -b main
echo "isi lzo B" > isi.txt
git add . && git commit -qm "commit lzo b"
cd "$TMP"
if command -v lzop > /dev/null 2>&1; then
  # sukses .tar.lzo asli: JSON path persis
  # tanpa field format, berkas jadi dan bisa
  # didaftar alatnya
  "$BIN" "$TMP/repo-lzo-a" "$TMP/repo-lzo-b" "$TMP/hasil-lzo98" \
    --archive "$TMP/arsip98.tar.lzo" --stat --json \
    > "$TMP/out98.json" \
    || gagal "gabung --archive .tar.lzo harusnya lolos"
  grep -q "\"archive\":\"$TMP/arsip98.tar.lzo\"" "$TMP/out98.json" \
    || gagal "json archive .tar.lzo bukan path persis seperti diberikan"
  grep -q 'archive_format' "$TMP/out98.json" \
    && gagal "json .tar.lzo tidak boleh punya field format arsip baru"
  [ -s "$TMP/arsip98.tar.lzo" ] || gagal "berkas .tar.lzo tidak jadi"
  lzop -dc < "$TMP/arsip98.tar.lzo" | tar -tf - > /dev/null \
    || gagal "lzop -d arsip98.tar.lzo gagal"
else
  echo "catatan: lzop asli tidak tersedia, isi .tar.lzo dibuktikan stub terkendali"
fi
# stub terkendali: git shim --list cuma empat
# format lama, stub lzop mencatat argv,
# menangkap stdin ke berkas tangkapan, dan
# meneruskan stdin apa adanya ke stdout, jadi
# berkas tujuan adalah tar polos yang bisa
# diperiksa dan kontrak prosesnya terbukti
# persis
mkdir -p "$TMP/bin98-stub"
GIT_ASLI98="$(command -v git)"
cat > "$TMP/bin98-stub/git" <<SHIM98
#!/bin/sh
if [ "\$1" = archive ] && [ "\$2" = "--list" ]; then
  printf 'tar\ntgz\ntar.gz\nzip\n'
  exit 0
fi
exec "$GIT_ASLI98" "\$@"
SHIM98
cat > "$TMP/bin98-stub/lzop" <<SHIM98
#!/usr/bin/env python3
import sys
import os
with open("$TMP/lzo-argv98.txt", "w") as berkas:
    berkas.write(" ".join(sys.argv[1:]) + "\n")
with open("$TMP/lzo-env98.txt", "w") as berkas:
    berkas.write(os.environ.get("LZOP", "<tidak ada>") + "/" + os.environ.get("LZOP_OPT", "<tidak ada>") + "\n")
data = sys.stdin.buffer.read()
with open("$TMP/lzo-stdin98.tar", "wb") as berkas:
    berkas.write(data)
sys.stdout.buffer.write(data)
SHIM98
chmod +x "$TMP/bin98-stub/git" "$TMP/bin98-stub/lzop"
LZOP="--opsi-suntikan" LZOP_OPT="--opsi-suntikan" PATH="$TMP/bin98-stub:$PATH" "$BIN" "$TMP/repo-lzo-a" \
  "$TMP/repo-lzo-b" "$TMP/hasil98-stub" \
  --archive "$TMP/arsip98-stub.tar.lzo" --stat --json \
  > "$TMP/out98stub.json" \
  || gagal ".tar.lzo lewat stub lzop harusnya lolos"
[ "$(cat "$TMP/lzo-argv98.txt")" = "-6 -c -" ] \
  || gagal "argv lzop bukan argv dipaku: $(cat "$TMP/lzo-argv98.txt")"
[ "$(cat "$TMP/lzo-env98.txt")" = "<tidak ada>/<tidak ada>" ] \
  || gagal "LZOP/LZOP_OPT dari env luar tidak dibersihkan: $(cat "$TMP/lzo-env98.txt")"
cmp -s "$TMP/lzo-stdin98.tar" "$TMP/arsip98-stub.tar.lzo" \
  || gagal "stdin stub lzop tidak sama keluaran berkas tujuan"
grep -q "\"archive\":\"$TMP/arsip98-stub.tar.lzo\"" \
  "$TMP/out98stub.json" \
  || gagal "json archive stub .tar.lzo bukan path persis"
grep -q 'archive_format' "$TMP/out98stub.json" \
  && gagal "json stub .tar.lzo punya field format arsip baru"
OID98S="$(git -C "$TMP/hasil98-stub" rev-parse HEAD)"
python3 - "$TMP/arsip98-stub.tar.lzo" "$OID98S" <<'PY98' \
  || gagal "isi tar lewat stub lzop tidak cocok"
import sys, tarfile
tf = tarfile.open(sys.argv[1], "r:")
anggota = tf.getmembers()
nama = [m.name for m in anggota]
assert all(n == "hasil98-stub" or n.startswith("hasil98-stub/")
           for n in nama), nama
assert not any("rahasia" in n or ".git/" in n for n in nama), nama
isi = {m.name: tf.extractfile(m).read()
       for m in anggota if m.isfile()}
assert isi["hasil98-stub/repo-lzo-a/isi.txt"] == b"isi lzo A\n"
assert isi["hasil98-stub/repo-lzo-b/isi.txt"] == b"isi lzo B\n"
assert isi["hasil98-stub/repo-lzo-a/versi.txt"] == \
    ("commit " + sys.argv[2] + "\n").encode()
assert isi["hasil98-stub/repo-lzo-a/besar.bin"].startswith(
    b"version https://git-lfs.github.com/spec/v1\n")
tautan = tf.getmember("hasil98-stub/repo-lzo-a/tautan")
assert tautan.issym() and tautan.linkname == "isi.txt", tautan
jalan = tf.getmember("hasil98-stub/repo-lzo-a/jalan.sh")
assert jalan.mode & 0o111, "bit executable hilang"
PY98
# ringkasan teks mencatat alat yang dipakai
PATH="$TMP/bin98-stub:$PATH" "$BIN" "$TMP/repo-lzo-a" \
  "$TMP/repo-lzo-b" "$TMP/hasil98-catat" \
  --archive "$TMP/arsip98-catat.tar.lzo" > "$TMP/out98catat.txt" \
  || gagal "gabung .tar.lzo catat alat harusnya lolos"
grep -q 'ditulis lewat lzop' "$TMP/out98catat.txt" \
  || gagal "ringkasan .tar.lzo tidak mencatat alat lzop yang dipakai"
grep -q '(tar+lzop pohon commit gabungan' "$TMP/out98catat.txt" \
  || gagal "ringkasan .tar.lzo tidak menyebut tar+lzop"
# format git kustom tar.lzo terdaftar dipakai
# lebih dulu: git shim mendaftar tar.lzo dan
# melayani --format=tar.lzo sebagai tar polos,
# stub lzop di PATH yang sama gagal bila
# dipanggil; gabung harus lolos tanpa alat
mkdir -p "$TMP/bin98-kustom"
cat > "$TMP/bin98-kustom/git" <<SHIM98
#!/bin/sh
if [ "\$1" = archive ] && [ "\$2" = "--list" ]; then
  printf 'tar\ntgz\ntar.gz\nzip\ntar.lzo\n'
  exit 0
fi
if [ "\$1" = archive ]; then
  case "\$2" in
    --format=tar.lzo)
      shift 2
      exec "$GIT_ASLI98" archive --format=tar "\$@"
      ;;
  esac
fi
exec "$GIT_ASLI98" "\$@"
SHIM98
cat > "$TMP/bin98-kustom/lzop" <<SHIM98
#!/bin/sh
printf '%s\n' "\$*" > "$TMP/lzo-kustom-dipanggil98.txt"
echo "stub lzop kustom tidak boleh dipanggil" >&2
exit 1
SHIM98
chmod +x "$TMP/bin98-kustom/git" "$TMP/bin98-kustom/lzop"
PATH="$TMP/bin98-kustom" "$BIN" "$TMP/repo-lzo-a" \
  "$TMP/repo-lzo-b" "$TMP/hasil98-kustom" \
  --archive "$TMP/arsip98-kustom.tar.lzo" --json \
  > "$TMP/out98kustom.json" \
  || gagal ".tar.lzo format git kustom harusnya lolos tanpa alat lzop"
[ ! -e "$TMP/lzo-kustom-dipanggil98.txt" ] \
  || gagal "lzop dipanggil padahal format git kustom tar.lzo terdaftar"
[ -s "$TMP/arsip98-kustom.tar.lzo" ] \
  || gagal "berkas .tar.lzo format git kustom tidak jadi"
python3 - "$TMP/arsip98-kustom.tar.lzo" <<'PY98' \
  || gagal "isi tar format git kustom tar.lzo tidak cocok"
import sys, tarfile
tf = tarfile.open(sys.argv[1], "r:")
nama = [m.name for m in tf.getmembers()]
assert all(n == "hasil98-kustom" or n.startswith("hasil98-kustom/")
           for n in nama), nama
assert not any("rahasia" in n or ".git/" in n for n in nama), nama
PY98
# kapitalisasi .TAR.LZO/.Tar.Lzo setara
# .tar.lzo: JSON path persis, label ringkasan
# tar+lzop
PATH="$TMP/bin98-stub:$PATH" "$BIN" "$TMP/repo-lzo-a" \
  "$TMP/repo-lzo-b" "$TMP/hasil98-besar" \
  --archive="$TMP/arsip98.TAR.LZO" --json \
  > "$TMP/out98besar.json" \
  || gagal "gabung .TAR.LZO harusnya lolos setara .tar.lzo"
grep -q "\"archive\":\"$TMP/arsip98.TAR.LZO\"" \
  "$TMP/out98besar.json" \
  || gagal "json archive .TAR.LZO bukan path persis seperti diberikan"
PATH="$TMP/bin98-stub:$PATH" "$BIN" "$TMP/repo-lzo-a" \
  "$TMP/repo-lzo-b" "$TMP/hasil98-label" \
  --archive "$TMP/arsip98-label.Tar.Lzo" > "$TMP/out98label.txt" \
  || gagal "gabung .Tar.Lzo label harusnya lolos"
grep -q '(tar+lzop pohon commit gabungan' "$TMP/out98label.txt" \
  || gagal "ringkasan sukses .Tar.Lzo tidak menyebut tar+lzop"
# nama tersembunyi .hidden.tar.lzo sah, nama
# diawali strip dan berisi metakarakter shell
# sah karena tidak pernah jadi argumen alat
# maupun shell, argv stub tetap argv dipaku
PATH="$TMP/bin98-stub:$PATH" "$BIN" "$TMP/repo-lzo-a" \
  "$TMP/repo-lzo-b" "$TMP/hasil98-hidden" \
  --archive "$TMP/.hidden.tar.lzo" > /dev/null \
  || gagal "gabung .hidden.tar.lzo harusnya lolos"
[ -f "$TMP/.hidden.tar.lzo" ] \
  || gagal "berkas .hidden.tar.lzo tidak jadi"
PATH="$TMP/bin98-stub:$PATH" "$BIN" "$TMP/repo-lzo-a" \
  "$TMP/repo-lzo-b" "$TMP/hasil98-strip" \
  --archive "$TMP/-o -p rahasia.tar.lzo" > /dev/null \
  || gagal "gabung .tar.lzo nama diawali strip harusnya lolos"
[ -f "$TMP/-o -p rahasia.tar.lzo" ] \
  || gagal "berkas .tar.lzo nama diawali strip tidak jadi"
PATH="$TMP/bin98-stub:$PATH" "$BIN" "$TMP/repo-lzo-a" \
  "$TMP/repo-lzo-b" "$TMP/hasil98-shell" \
  --archive "$TMP/arsip98 \$(touch pwn98).tar.lzo" > /dev/null \
  || gagal "gabung .tar.lzo nama metakarakter harusnya lolos"
[ -f "$TMP/arsip98 \$(touch pwn98).tar.lzo" ] \
  || gagal "berkas .tar.lzo nama metakarakter tidak jadi"
[ ! -e "$TMP/pwn98" ] && [ ! -e ./pwn98 ] \
  || gagal "nama berkas .tar.lzo dieksekusi shell"
[ "$(cat "$TMP/lzo-argv98.txt")" = "-6 -c -" ] \
  || gagal "argv lzop nama strip/metakarakter bukan argv dipaku"
# prefix berisi strip dan spasi tidak jadi
# opsi alat: entri tar di bawah prefix itu
PATH="$TMP/bin98-stub:$PATH" "$BIN" "$TMP/repo-lzo-a" \
  "$TMP/repo-lzo-b" "$TMP/hasil98-prefix" \
  --archive "$TMP/arsip98-prefix.tar.lzo" \
  --archive-prefix "-rilis v1" > /dev/null \
  || gagal "gabung .tar.lzo prefix strip/spasi harusnya lolos"
python3 - "$TMP/arsip98-prefix.tar.lzo" <<'PY98' \
  || gagal "prefix strip/spasi .tar.lzo tidak diterapkan sekali"
import sys, tarfile
tf = tarfile.open(sys.argv[1], "r:")
nama = [m.name for m in tf.getmembers()]
assert nama and all(n == "-rilis v1" or n.startswith("-rilis v1/")
                    for n in nama), nama
PY98
# pohon kosong tetap arsip sah berisi prefix
# saja, lewat stub yang sama
for r98 in kosong98-a kosong98-b; do
  git init -q -b main "$TMP/repo-$r98"
  git -C "$TMP/repo-$r98" commit -q --allow-empty -m "kosong $r98"
done
PATH="$TMP/bin98-stub:$PATH" "$BIN" "$TMP/repo-kosong98-a" \
  "$TMP/repo-kosong98-b" "$TMP/hasil98-kosong" \
  --archive "$TMP/arsip98-kosong.tar.lzo" --json \
  > "$TMP/out98kosong.json" \
  || gagal "gabung pohon kosong .tar.lzo harusnya lolos"
python3 - "$TMP/arsip98-kosong.tar.lzo" <<'PY98' \
  || gagal "tar.lzo pohon kosong harusnya hanya entri prefix"
import sys, tarfile
tf = tarfile.open(sys.argv[1], "r:")
anggota = tf.getmembers()
assert all(m.name in ("hasil98-kosong", "hasil98-kosong/")
           for m in anggota), [m.name for m in anggota]
assert not any(m.isfile() for m in anggota)
PY98
# dry-run: path + label kanonis + prefix final,
# tidak membuat berkas maupun output
PATH="$TMP/bin98-stub:$PATH" "$BIN" "$TMP/repo-lzo-a" \
  "$TMP/repo-lzo-b" "$TMP/hasil98-dry" \
  --archive "$TMP/arsip98-dry.tar.LZO" --archive-prefix rilis/v1 \
  --dry-run > "$TMP/out98dry.txt" \
  || gagal "dry-run .tar.LZO harusnya lolos"
grep -q "archive: $TMP/arsip98-dry.tar.LZO" "$TMP/out98dry.txt" \
  || gagal "dry-run .tar.LZO tidak menyebut path persis"
grep -q '(tar+lzop pohon commit gabungan' "$TMP/out98dry.txt" \
  || gagal "dry-run .tar.LZO tidak menyebut tar+lzop"
grep -q 'awalan folder rilis/v1/' "$TMP/out98dry.txt" \
  || gagal "dry-run .tar.LZO tidak menyebut prefix final"
[ ! -e "$TMP/arsip98-dry.tar.LZO" ] || gagal "dry-run .tar.LZO membuat berkas"
[ ! -e "$TMP/hasil98-dry" ] || gagal "dry-run .tar.LZO membuat output"
# invalid sama di gabung dan dry-run: nama
# dasar kosong/cuma titik, .lzo saja,
# bertumpuk (.tar.lzo.zip/.tar.lzo.tgz/
# .tar.tar.lzo/.tgz.lzo), ekor titik/spasi,
# tujuan sudah ada/di dalam output; semua
# invalid_archive sebelum menulis
echo "sudah ada lzo" > "$TMP/arsip98-sudah-ada.tar.lzo"
mkdir -p "$TMP/hasil98-buruk"
arsip_buruk98() {
  "$BIN" "$TMP/repo-lzo-a" "$TMP/repo-lzo-b" "$TMP/hasil98-buruk" \
    --json "$@" > "$TMP/out98buruk.json" 2>/dev/null \
    && gagal "arsip lzo tidak sah [$*] harusnya gagal"
  grep -q '"code":"invalid_archive"' "$TMP/out98buruk.json" \
    || gagal "arsip lzo tidak sah [$*] tidak berkode invalid_archive"
  [ -z "$(ls -A "$TMP/hasil98-buruk")" ] \
    || gagal "arsip lzo tidak sah [$*] menulis output"
  "$BIN" "$TMP/repo-lzo-a" "$TMP/repo-lzo-b" "$TMP/hasil98-buruk" \
    --dry-run --json "$@" > "$TMP/out98buruk-dry.json" 2>/dev/null \
    && gagal "dry-run arsip lzo tidak sah [$*] harusnya gagal sama"
  grep -q '"code":"invalid_archive"' "$TMP/out98buruk-dry.json" \
    || gagal "dry-run arsip lzo tidak sah [$*] tidak berkode invalid_archive"
}
arsip_buruk98 --archive "$TMP/.tar.lzo"
arsip_buruk98 --archive "$TMP/..tar.lzo"
arsip_buruk98 --archive "$TMP/arsip98.lzo"
arsip_buruk98 --archive "$TMP/arsip98.tar.lzo.zip"
arsip_buruk98 --archive "$TMP/arsip98.tar.lzo.tgz"
arsip_buruk98 --archive "$TMP/arsip98.tar.tar.lzo"
arsip_buruk98 --archive "$TMP/arsip98.tgz.lzo"
arsip_buruk98 --archive "$TMP/arsip98.tar.lzo.gz"
arsip_buruk98 --archive "$TMP/arsip98.tar.lzo.backup"
arsip_buruk98 --archive "$TMP/arsip98.Tar.Lzo.Zip"
arsip_buruk98 --archive "$TMP/arsip98.tar.lzo "
arsip_buruk98 --archive "$TMP/arsip98.tar.lzo."
arsip_buruk98 --archive "$TMP/arsip98-sudah-ada.tar.lzo"
arsip_buruk98 --archive "$TMP/hasil98-buruk/arsip.tar.lzo"
[ "$(cat "$TMP/arsip98-sudah-ada.tar.lzo")" = "sudah ada lzo" ] \
  || gagal "tujuan .tar.lzo yang sudah ada berubah"
[ ! -e "$TMP/arsip98.tar.lzo.zip" ] \
  || gagal "arsip bertumpuk .tar.lzo.zip tertinggal"
# bareng --verify ditolak, tidak membuat berkas
"$BIN" "$TMP/repo-lzo-a" "$TMP/repo-lzo-b" "$TMP/hasil98-verify" \
  > /dev/null || gagal "gabung polos buat verify lzo harusnya lolos"
"$BIN" --verify "$TMP/hasil98-verify" \
  "$TMP/repo-lzo-a" "$TMP/repo-lzo-b" \
  --archive "$TMP/arsip98-verify.tar.LZO" --json \
  > "$TMP/out98verify.json" 2>/dev/null \
  && gagal "--verify --archive .tar.LZO harusnya ditolak"
grep -q '"code":"invalid_archive"' "$TMP/out98verify.json" \
  || gagal "--verify --archive .tar.LZO tidak berkode invalid_archive"
[ ! -e "$TMP/arsip98-verify.tar.LZO" ] \
  || gagal "--verify --archive .tar.LZO membuat berkas"
# alat lzop tidak ada di PATH terkendali (cuma
# git shim --list empat format lama):
# archive_format_unsupported kalimat khusus
# persis sebelum berkas tujuan dibuat, JSON
# archive:null, tanpa jatuh ke format lain,
# .tar.gz tetap jalan di PATH sama; dry-run
# ikut menolak sama tanpa membuat apa pun
mkdir -p "$TMP/bin98-tanpa"
cp "$TMP/bin98-stub/git" "$TMP/bin98-tanpa/git"
chmod +x "$TMP/bin98-tanpa/git"
PATH="$TMP/bin98-tanpa" "$BIN" "$TMP/repo-lzo-a" \
  "$TMP/repo-lzo-b" "$TMP/hasil98-tidakdidukung" \
  --archive "$TMP/arsip98-tidakdidukung.tar.lzo" \
  --json > "$TMP/out98tanpa.json" 2>/dev/null \
  && gagal ".tar.lzo tanpa alat lzop harusnya gagal"
grep -q '"code":"archive_format_unsupported"' "$TMP/out98tanpa.json" \
  || gagal "tanpa alat lzop tidak berkode archive_format_unsupported"
grep -qF 'format .tar.lzo tidak didukung Git setempat dan executable lzop tidak ditemukan di PATH; tidak ada berkas yang dibuat. Pasang alat itu atau pilih akhiran arsip lain.' \
  "$TMP/out98tanpa.json" \
  || gagal "tanpa alat lzop pesan bukan kalimat khusus persis"
grep -q '"archive":null' "$TMP/out98tanpa.json" \
  || gagal "tanpa alat lzop JSON archive bukan null"
[ ! -e "$TMP/arsip98-tidakdidukung.tar.lzo" ] \
  || gagal "berkas tertinggal sesudah archive_format_unsupported .tar.lzo"
[ ! -e "$TMP/hasil98-tidakdidukung" ] \
  || gagal "output tertinggal sesudah archive_format_unsupported .tar.lzo"
PATH="$TMP/bin98-tanpa" "$BIN" "$TMP/repo-lzo-a" \
  "$TMP/repo-lzo-b" "$TMP/hasil98-tidakdidukung-dry" \
  --archive "$TMP/arsip98-tidakdidukung-dry.TAR.LZO" \
  --dry-run --json > "$TMP/out98tanpa-dry.json" 2>/dev/null \
  && gagal "dry-run .TAR.LZO tanpa alat lzop harusnya gagal"
grep -q '"code":"archive_format_unsupported"' "$TMP/out98tanpa-dry.json" \
  || gagal "dry-run tanpa alat lzop tidak berkode archive_format_unsupported"
grep -qF 'format .tar.lzo tidak didukung Git setempat' \
  "$TMP/out98tanpa-dry.json" \
  || gagal "dry-run tanpa alat lzop pesan akhiran tidak dinormalkan"
[ ! -e "$TMP/arsip98-tidakdidukung-dry.TAR.LZO" ] \
  || gagal "dry-run tanpa alat lzop membuat berkas"
[ ! -e "$TMP/hasil98-tidakdidukung-dry" ] \
  || gagal "dry-run tanpa alat lzop membuat output"
PATH="$TMP/bin98-tanpa" "$BIN" "$TMP/repo-lzo-a" "$TMP/repo-lzo-b" \
  "$TMP/hasil98-tanpa-gz" --archive "$TMP/arsip98-tanpa.tar.gz" \
  > /dev/null \
  || gagal ".tar.gz harusnya tetap jalan tanpa alat lzop"
[ -f "$TMP/arsip98-tanpa.tar.gz" ] \
  || gagal "berkas .tar.gz pembanding tanpa alat lzop tidak jadi"
# gagal di tengah aliran: stub lzop menulis
# parsial dan gagal, archive_failed, JSON
# archive:null, pesan menyebut alat dan status
# keluarnya, arsip parsial terhapus, output
# bersih
mkdir -p "$TMP/bin98-gagal"
cp "$TMP/bin98-stub/git" "$TMP/bin98-gagal/git"
cat > "$TMP/bin98-gagal/lzop" <<'SHIM98'
#!/bin/sh
printf 'parsial'
echo "shim lzop gagal di tengah" >&2
exit 1
SHIM98
chmod +x "$TMP/bin98-gagal/git" "$TMP/bin98-gagal/lzop"
PATH="$TMP/bin98-gagal:$PATH" "$BIN" "$TMP/repo-lzo-a" \
  "$TMP/repo-lzo-b" "$TMP/hasil98-gagal" \
  --archive "$TMP/arsip98-gagal.tar.lzo" \
  --json > "$TMP/out98gagal.json" 2>/dev/null \
  && gagal ".tar.lzo gagal tengah harusnya gagal"
grep -q '"code":"archive_failed"' "$TMP/out98gagal.json" \
  || gagal "gagal tengah .tar.lzo tidak berkode archive_failed"
grep -q '"archive":null' "$TMP/out98gagal.json" \
  || gagal "gagal tengah .tar.lzo JSON archive bukan null"
grep -q 'alat lzop berakhir dengan exit status: 1' "$TMP/out98gagal.json" \
  || gagal "gagal tengah .tar.lzo tidak menyebut alat dan statusnya"
[ ! -e "$TMP/arsip98-gagal.tar.lzo" ] \
  || gagal "arsip .tar.lzo parsial tertinggal sesudah archive_failed"
[ ! -e "$TMP/hasil98-gagal" ] \
  || gagal "output tertinggal sesudah archive_failed .tar.lzo"
# tar di hulu gagal sementara stub lzop selesai
# bersih: hasil tetap dibuang archive_failed,
# bukan diterima karena ujung aliran sukses
mkdir -p "$TMP/bin98-hulu"
cat > "$TMP/bin98-hulu/git" <<SHIM98
#!/bin/sh
if [ "\$1" = archive ] && [ "\$2" = "--list" ]; then
  printf 'tar\ntgz\ntar.gz\nzip\n'
  exit 0
fi
if [ "\$1" = archive ] && [ "\$2" = "--format=tar" ]; then
  printf 'tar parsial dari hulu'
  echo "shim git archive gagal di hulu" >&2
  exit 1
fi
exec "$GIT_ASLI98" "\$@"
SHIM98
cp "$TMP/bin98-stub/lzop" "$TMP/bin98-hulu/lzop"
chmod +x "$TMP/bin98-hulu/git" "$TMP/bin98-hulu/lzop"
PATH="$TMP/bin98-hulu:$PATH" "$BIN" "$TMP/repo-lzo-a" \
  "$TMP/repo-lzo-b" "$TMP/hasil98-hulu" \
  --archive "$TMP/arsip98-hulu.tar.lzo" \
  --json > "$TMP/out98hulu.json" 2>/dev/null \
  && gagal ".tar.lzo tar hulu gagal harusnya gagal"
grep -q '"code":"archive_failed"' "$TMP/out98hulu.json" \
  || gagal "tar hulu gagal .tar.lzo tidak berkode archive_failed"
grep -q '"archive":null' "$TMP/out98hulu.json" \
  || gagal "tar hulu gagal .tar.lzo JSON archive bukan null"
[ ! -e "$TMP/arsip98-hulu.tar.lzo" ] \
  || gagal "arsip .tar.lzo tertinggal sesudah tar hulu gagal"
[ ! -e "$TMP/hasil98-hulu" ] \
  || gagal "output tertinggal sesudah tar hulu gagal .tar.lzo"
# paritas permukaan: help, completion, man,
# README, contoh CI menyebut kelima belas
# akhiran serentak, tanpa daftar lama
# tertinggal
"$BIN" --help > "$TMP/help98.txt" || gagal "help lzo gagal"
grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' \
  "$TMP/help98.txt" \
  || gagal "help tidak menyebut kelima belas akhiran arsip"
grep -qF 'archive_format_unsupported' "$TMP/help98.txt" \
  || gagal "help lzop tidak menyebut archive_format_unsupported"
grep -qF -- '-6 -c -' "$TMP/help98.txt" \
  || gagal "help lzop tidak menyebut argv alat dipaku"
for shell98 in zsh fish; do
  "$BIN" --completion "$shell98" > "$TMP/completion98.txt" \
    || gagal "completion $shell98 lzop gagal"
  grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' \
    "$TMP/completion98.txt" \
    || gagal "completion $shell98 tidak menyebut kelima belas akhiran"
done
"$BIN" --completion bash > "$TMP/completion98.bash"
grep -qF '*.[tT][aA][rR]|*.[tT][aA][rR].[gG][zZ]|*.[tT][gG][zZ]|*.[zZ][iI][pP]|*.[tT][aA][rR].[xX][zZ]|*.[tT][aA][rR].[zZ][sS][tT]|*.[tT][aA][rR].[bB][zZ]2|*.[tT][aA][rR].[lL][zZ]4|*.[tT][aA][rR].[bB][rR]|*.[tT][aA][rR].[lL][zZ][mM][aA]|*.[tT][aA][rR].7[zZ]|*.[tT][aA][rR].[zZ][pP][aA][qQ]|*.[tT][aA][rR].[rR][zZ]|*.[tT][aA][rR].[lL][zZ][oO]|*.[tT][aA][rR].[lL][zZ]|*.[tT][aA][rR].[lL][rR][zZ]|*.[tT][xX][zZ]' \
  "$TMP/completion98.bash" \
  || gagal "completion bash tidak menyaring .tar.lzo"
mkdir -p "$TMP/comp98"
touch "$TMP/comp98/a.tar" "$TMP/comp98/b.tar.gz" \
  "$TMP/comp98/c.tgz" "$TMP/comp98/d.zip" \
  "$TMP/comp98/e.tar.xz" "$TMP/comp98/f.tar.zst" \
  "$TMP/comp98/g.tar.bz2" "$TMP/comp98/h.tar.LZ4" \
  "$TMP/comp98/i.tar.LZMA" "$TMP/comp98/j.tar.7Z" \
  "$TMP/comp98/k.tar.LZO" "$TMP/comp98/l.lzo" \
  "$TMP/comp98/m.tar.RZ"
( cd "$TMP/comp98" && bash -c '
    source "$1"
    COMP_WORDS=(hiji --archive ""); COMP_CWORD=2; _hiji
    printf "%s\n" "${COMPREPLY[@]}"
  ' _ "$TMP/completion98.bash" > "$TMP/comp98-hasil.txt" ) \
  || gagal "completion bash --archive lzop tidak jalan"
for berkas98 in a.tar b.tar.gz c.tgz d.zip e.tar.xz f.tar.zst g.tar.bz2 h.tar.LZ4 i.tar.LZMA j.tar.7Z k.tar.LZO m.tar.RZ; do
  grep -qx "$berkas98" "$TMP/comp98-hasil.txt" \
    || gagal "completion bash tidak menyarankan $berkas98"
done
grep -qx 'l.lzo' "$TMP/comp98-hasil.txt" \
  && gagal "completion bash menyarankan l.lzo yang ditolak"
"$BIN" --completion zsh > "$TMP/completion98.zsh"
grep -qF '_files -g "*.[tT][aA][rR](-.) *.[tT][aA][rR].[gG][zZ](-.) *.[tT][gG][zZ](-.) *.[zZ][iI][pP](-.) *.[tT][aA][rR].[xX][zZ](-.) *.[tT][aA][rR].[zZ][sS][tT](-.) *.[tT][aA][rR].[bB][zZ]2(-.) *.[tT][aA][rR].[lL][zZ]4(-.) *.[tT][aA][rR].[bB][rR](-.) *.[tT][aA][rR].[lL][zZ][mM][aA](-.) *.[tT][aA][rR].7[zZ](-.) *.[tT][aA][rR].[zZ][pP][aA][qQ](-.) *.[tT][aA][rR].[rR][zZ](-.) *.[tT][aA][rR].[lL][zZ][oO](-.) *.[tT][aA][rR].[lL][zZ](-.) *.[tT][aA][rR].[lL][rR][zZ](-.) *.[tT][xX][zZ](-.) *.[tT][bB][zZ]2(-.) *.[tT][zZ][sS][tT](-.) *.[tT][lL][zZ](-.) *.[tT][bB][zZ](-.)"' \
  "$TMP/completion98.zsh" \
  || gagal "completion zsh tidak menyaring .tar.lzo"
"$BIN" --completion fish > "$TMP/completion98.fish"
grep -qF '__fish_complete_suffix .tar' "$TMP/completion98.fish" \
  || gagal "completion fish tidak menyaring akhiran arsip"
grep -qF ' .tar.lzo' "$TMP/completion98.fish" \
  || gagal "completion fish tidak mendaftar .tar.lzo"
grep -qF ' .TAR.LZO' "$TMP/completion98.fish" \
  || gagal "completion fish tidak mendaftar .TAR.LZO"
"$BIN" --man > "$TMP/man98.txt" || gagal "man lzop gagal"
grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' \
  "$TMP/man98.txt" \
  || gagal "man tidak menyebut kelima belas akhiran arsip"
grep -qF 'merged.tar.lzo' "$TMP/man98.txt" \
  || gagal "man tidak memuat contoh .tar.lzo"
grep -qF "hiji repo-a repo-b merged --archive merged.tar.lzo --json" \
  "$AKAR/README.md" || gagal "README tidak memuat contoh --archive .tar.lzo"
grep -qF ".tbz, in" "$AKAR/examples/ci.sh" \
  || gagal "contoh CI tidak menyebut kelima belas akhiran arsip"
grep -qF "archive-lzo" "$AKAR/examples/ci.sh" \
  || gagal "contoh CI tidak punya tahap archive-lzo .tar.lzo"

# 99. --archive <berkas.tar.lz> (0.67.0, run
# 30 Des 08.01, tim Zeus+Aegir+Ra): akhiran
# kelima belas yang sah, tidak peka huruf
# besar/kecil (.TAR.LZ/.Tar.Lz diterima),
# nama dasar tidak kosong (.tar.lz polos dan
# ..tar.lz ditolak, .hidden.tar.lz sah),
# akhiran bertumpuk (.tar.lz.zip,
# .tar.lz.tgz, .tar.tar.lz, .tgz.lz) dan
# .lz saja ditolak invalid_archive sebelum
# menulis; format git kustom tar.lz dipakai
# lebih dulu bila terdaftar, selain itu tar
# dialirkan lewat alat lzip di PATH dengan
# argv dipaku persis -c -q -6, tanpa shell,
# LZIP dibersihkan dari env, tar di
# stdin dan arsip di stdout, nama tujuan/prefix tidak
# pernah jadi argumen bebas; tanpa keduanya
# gagal archive_format_unsupported sebelum
# berkas tujuan dibuat dengan kalimat khusus
# persis, tanpa jatuh ke format lain; gagal
# di tengah aliran archive_failed tanpa arsip
# parsial/output tertinggal dan JSON
# archive:null. Isi pohon sama akhiran lain
# (prefix/export-ignore/subst/symlink/LFS
# pointer/executable/pohon kosong identik),
# JSON archive tetap string/null tanpa field
# format, penerima butuh pengekstrak
# kompatibel lzip, byte tidak dijanjikan
# identik antarversi alat. Alat lzip asli
# tidak ada di VM run ini, jadi kontrak proses
# dibuktikan stub terkendali yang mencatat
# argv dan menangkap stdin; isi lzip asli
# hanya dibuktikan bila alat asli memang ada
# di mesin yang menjalankan tes.
mkdir -p "$TMP/repo-lz-a/sub" "$TMP/repo-lz-b"
cd "$TMP/repo-lz-a" && git init -q -b main
printf 'rahasia export-ignore\nversi.txt export-subst\n' > .gitattributes
echo "isi lz A" > isi.txt
echo "bersarang lz A" > sub/bersarang.txt
echo "jangan ikut arsip lz" > rahasia
printf 'commit $Format:%%H$\n' > versi.txt
printf '#!/bin/sh\necho jalan\n' > jalan.sh && chmod +x jalan.sh
ln -s isi.txt tautan
printf 'version https://git-lfs.github.com/spec/v1\noid sha256:0000000000000000000000000000000000000000000000000000000000000000\nsize 123\n' > besar.bin
git add . && git commit -qm "commit lz a"
cd "$TMP/repo-lz-b" && git init -q -b main
echo "isi lz B" > isi.txt
git add . && git commit -qm "commit lz b"
cd "$TMP"
if command -v lzip > /dev/null 2>&1; then
  # sukses .tar.lz asli: JSON path persis
  # tanpa field format, berkas jadi dan bisa
  # didaftar alatnya
  "$BIN" "$TMP/repo-lz-a" "$TMP/repo-lz-b" "$TMP/hasil-lz99" \
    --archive "$TMP/arsip99.tar.lz" --stat --json \
    > "$TMP/out99.json" \
    || gagal "gabung --archive .tar.lz harusnya lolos"
  grep -q "\"archive\":\"$TMP/arsip99.tar.lz\"" "$TMP/out99.json" \
    || gagal "json archive .tar.lz bukan path persis seperti diberikan"
  grep -q 'archive_format' "$TMP/out99.json" \
    && gagal "json .tar.lz tidak boleh punya field format arsip baru"
  [ -s "$TMP/arsip99.tar.lz" ] || gagal "berkas .tar.lz tidak jadi"
  lzip -dc < "$TMP/arsip99.tar.lz" | tar -tf - > /dev/null \
    || gagal "lzip -d arsip99.tar.lz gagal"
else
  echo "catatan: lzip asli tidak tersedia, isi .tar.lz dibuktikan stub terkendali"
fi
# stub terkendali: git shim --list cuma empat
# format lama, stub lzip mencatat argv,
# menangkap stdin ke berkas tangkapan, dan
# meneruskan stdin apa adanya ke stdout, jadi
# berkas tujuan adalah tar polos yang bisa
# diperiksa dan kontrak prosesnya terbukti
# persis
mkdir -p "$TMP/bin99-stub"
GIT_ASLI99="$(command -v git)"
cat > "$TMP/bin99-stub/git" <<SHIM99
#!/bin/sh
if [ "\$1" = archive ] && [ "\$2" = "--list" ]; then
  printf 'tar\ntgz\ntar.gz\nzip\n'
  exit 0
fi
exec "$GIT_ASLI99" "\$@"
SHIM99
cat > "$TMP/bin99-stub/lzip" <<SHIM99
#!/usr/bin/env python3
import sys
import os
with open("$TMP/lz-argv99.txt", "w") as berkas:
    berkas.write(" ".join(sys.argv[1:]) + "\n")
with open("$TMP/lz-env99.txt", "w") as berkas:
    berkas.write(os.environ.get("LZIP", "<tidak ada>") + "\n")
data = sys.stdin.buffer.read()
with open("$TMP/lz-stdin99.tar", "wb") as berkas:
    berkas.write(data)
sys.stdout.buffer.write(data)
SHIM99
chmod +x "$TMP/bin99-stub/git" "$TMP/bin99-stub/lzip"
LZIP="--opsi-suntikan" PATH="$TMP/bin99-stub:$PATH" "$BIN" "$TMP/repo-lz-a" \
  "$TMP/repo-lz-b" "$TMP/hasil99-stub" \
  --archive "$TMP/arsip99-stub.tar.lz" --stat --json \
  > "$TMP/out99stub.json" \
  || gagal ".tar.lz lewat stub lzip harusnya lolos"
[ "$(cat "$TMP/lz-argv99.txt")" = "-c -q -6" ] \
  || gagal "argv lzip bukan argv dipaku: $(cat "$TMP/lz-argv99.txt")"
[ "$(cat "$TMP/lz-env99.txt")" = "<tidak ada>" ] \
  || gagal "LZIP dari env luar tidak dibersihkan: $(cat "$TMP/lz-env99.txt")"
cmp -s "$TMP/lz-stdin99.tar" "$TMP/arsip99-stub.tar.lz" \
  || gagal "stdin stub lzip tidak sama keluaran berkas tujuan"
grep -q "\"archive\":\"$TMP/arsip99-stub.tar.lz\"" \
  "$TMP/out99stub.json" \
  || gagal "json archive stub .tar.lz bukan path persis"
grep -q 'archive_format' "$TMP/out99stub.json" \
  && gagal "json stub .tar.lz punya field format arsip baru"
OID99S="$(git -C "$TMP/hasil99-stub" rev-parse HEAD)"
python3 - "$TMP/arsip99-stub.tar.lz" "$OID99S" <<'PY99' \
  || gagal "isi tar lewat stub lzip tidak cocok"
import sys, tarfile
tf = tarfile.open(sys.argv[1], "r:")
anggota = tf.getmembers()
nama = [m.name for m in anggota]
assert all(n == "hasil99-stub" or n.startswith("hasil99-stub/")
           for n in nama), nama
assert not any("rahasia" in n or ".git/" in n for n in nama), nama
isi = {m.name: tf.extractfile(m).read()
       for m in anggota if m.isfile()}
assert isi["hasil99-stub/repo-lz-a/isi.txt"] == b"isi lz A\n"
assert isi["hasil99-stub/repo-lz-b/isi.txt"] == b"isi lz B\n"
assert isi["hasil99-stub/repo-lz-a/versi.txt"] == \
    ("commit " + sys.argv[2] + "\n").encode()
assert isi["hasil99-stub/repo-lz-a/besar.bin"].startswith(
    b"version https://git-lfs.github.com/spec/v1\n")
tautan = tf.getmember("hasil99-stub/repo-lz-a/tautan")
assert tautan.issym() and tautan.linkname == "isi.txt", tautan
jalan = tf.getmember("hasil99-stub/repo-lz-a/jalan.sh")
assert jalan.mode & 0o111, "bit executable hilang"
PY99
# ringkasan teks mencatat alat yang dipakai
PATH="$TMP/bin99-stub:$PATH" "$BIN" "$TMP/repo-lz-a" \
  "$TMP/repo-lz-b" "$TMP/hasil99-catat" \
  --archive "$TMP/arsip99-catat.tar.lz" > "$TMP/out99catat.txt" \
  || gagal "gabung .tar.lz catat alat harusnya lolos"
grep -q 'ditulis lewat lzip' "$TMP/out99catat.txt" \
  || gagal "ringkasan .tar.lz tidak mencatat alat lzip yang dipakai"
grep -q '(tar+lzip pohon commit gabungan' "$TMP/out99catat.txt" \
  || gagal "ringkasan .tar.lz tidak menyebut tar+lzip"
# format git kustom tar.lz terdaftar dipakai
# lebih dulu: git shim mendaftar tar.lz dan
# melayani --format=tar.lz sebagai tar polos,
# stub lzip di PATH yang sama gagal bila
# dipanggil; gabung harus lolos tanpa alat
mkdir -p "$TMP/bin99-kustom"
cat > "$TMP/bin99-kustom/git" <<SHIM99
#!/bin/sh
if [ "\$1" = archive ] && [ "\$2" = "--list" ]; then
  printf 'tar\ntgz\ntar.gz\nzip\ntar.lz\n'
  exit 0
fi
if [ "\$1" = archive ]; then
  case "\$2" in
    --format=tar.lz)
      shift 2
      exec "$GIT_ASLI99" archive --format=tar "\$@"
      ;;
  esac
fi
exec "$GIT_ASLI99" "\$@"
SHIM99
cat > "$TMP/bin99-kustom/lzip" <<SHIM99
#!/bin/sh
printf '%s\n' "\$*" > "$TMP/lz-kustom-dipanggil99.txt"
echo "stub lzip kustom tidak boleh dipanggil" >&2
exit 1
SHIM99
chmod +x "$TMP/bin99-kustom/git" "$TMP/bin99-kustom/lzip"
PATH="$TMP/bin99-kustom" "$BIN" "$TMP/repo-lz-a" \
  "$TMP/repo-lz-b" "$TMP/hasil99-kustom" \
  --archive "$TMP/arsip99-kustom.tar.lz" --json \
  > "$TMP/out99kustom.json" \
  || gagal ".tar.lz format git kustom harusnya lolos tanpa alat lzip"
[ ! -e "$TMP/lz-kustom-dipanggil99.txt" ] \
  || gagal "lzip dipanggil padahal format git kustom tar.lz terdaftar"
[ -s "$TMP/arsip99-kustom.tar.lz" ] \
  || gagal "berkas .tar.lz format git kustom tidak jadi"
python3 - "$TMP/arsip99-kustom.tar.lz" <<'PY99' \
  || gagal "isi tar format git kustom tar.lz tidak cocok"
import sys, tarfile
tf = tarfile.open(sys.argv[1], "r:")
nama = [m.name for m in tf.getmembers()]
assert all(n == "hasil99-kustom" or n.startswith("hasil99-kustom/")
           for n in nama), nama
assert not any("rahasia" in n or ".git/" in n for n in nama), nama
PY99
# kapitalisasi .TAR.LZ/.Tar.Lz setara
# .tar.lz: JSON path persis, label ringkasan
# tar+lzip
PATH="$TMP/bin99-stub:$PATH" "$BIN" "$TMP/repo-lz-a" \
  "$TMP/repo-lz-b" "$TMP/hasil99-besar" \
  --archive="$TMP/arsip99.TAR.LZ" --json \
  > "$TMP/out99besar.json" \
  || gagal "gabung .TAR.LZ harusnya lolos setara .tar.lz"
grep -q "\"archive\":\"$TMP/arsip99.TAR.LZ\"" \
  "$TMP/out99besar.json" \
  || gagal "json archive .TAR.LZ bukan path persis seperti diberikan"
PATH="$TMP/bin99-stub:$PATH" "$BIN" "$TMP/repo-lz-a" \
  "$TMP/repo-lz-b" "$TMP/hasil99-label" \
  --archive "$TMP/arsip99-label.Tar.Lz" > "$TMP/out99label.txt" \
  || gagal "gabung .Tar.Lz label harusnya lolos"
grep -q '(tar+lzip pohon commit gabungan' "$TMP/out99label.txt" \
  || gagal "ringkasan sukses .Tar.Lz tidak menyebut tar+lzip"
# nama tersembunyi .hidden.tar.lz sah, nama
# diawali strip dan berisi metakarakter shell
# sah karena tidak pernah jadi argumen alat
# maupun shell, argv stub tetap argv dipaku
PATH="$TMP/bin99-stub:$PATH" "$BIN" "$TMP/repo-lz-a" \
  "$TMP/repo-lz-b" "$TMP/hasil99-hidden" \
  --archive "$TMP/.hidden.tar.lz" > /dev/null \
  || gagal "gabung .hidden.tar.lz harusnya lolos"
[ -f "$TMP/.hidden.tar.lz" ] \
  || gagal "berkas .hidden.tar.lz tidak jadi"
PATH="$TMP/bin99-stub:$PATH" "$BIN" "$TMP/repo-lz-a" \
  "$TMP/repo-lz-b" "$TMP/hasil99-strip" \
  --archive "$TMP/-o -p rahasia.tar.lz" > /dev/null \
  || gagal "gabung .tar.lz nama diawali strip harusnya lolos"
[ -f "$TMP/-o -p rahasia.tar.lz" ] \
  || gagal "berkas .tar.lz nama diawali strip tidak jadi"
PATH="$TMP/bin99-stub:$PATH" "$BIN" "$TMP/repo-lz-a" \
  "$TMP/repo-lz-b" "$TMP/hasil99-shell" \
  --archive "$TMP/arsip99 \$(touch pwn99).tar.lz" > /dev/null \
  || gagal "gabung .tar.lz nama metakarakter harusnya lolos"
[ -f "$TMP/arsip99 \$(touch pwn99).tar.lz" ] \
  || gagal "berkas .tar.lz nama metakarakter tidak jadi"
[ ! -e "$TMP/pwn99" ] && [ ! -e ./pwn99 ] \
  || gagal "nama berkas .tar.lz dieksekusi shell"
[ "$(cat "$TMP/lz-argv99.txt")" = "-c -q -6" ] \
  || gagal "argv lzip nama strip/metakarakter bukan argv dipaku"
# prefix berisi strip dan spasi tidak jadi
# opsi alat: entri tar di bawah prefix itu
PATH="$TMP/bin99-stub:$PATH" "$BIN" "$TMP/repo-lz-a" \
  "$TMP/repo-lz-b" "$TMP/hasil99-prefix" \
  --archive "$TMP/arsip99-prefix.tar.lz" \
  --archive-prefix "-rilis v1" > /dev/null \
  || gagal "gabung .tar.lz prefix strip/spasi harusnya lolos"
python3 - "$TMP/arsip99-prefix.tar.lz" <<'PY99' \
  || gagal "prefix strip/spasi .tar.lz tidak diterapkan sekali"
import sys, tarfile
tf = tarfile.open(sys.argv[1], "r:")
nama = [m.name for m in tf.getmembers()]
assert nama and all(n == "-rilis v1" or n.startswith("-rilis v1/")
                    for n in nama), nama
PY99
# pohon kosong tetap arsip sah berisi prefix
# saja, lewat stub yang sama
for r99 in kosong99-a kosong99-b; do
  git init -q -b main "$TMP/repo-$r99"
  git -C "$TMP/repo-$r99" commit -q --allow-empty -m "kosong $r99"
done
PATH="$TMP/bin99-stub:$PATH" "$BIN" "$TMP/repo-kosong99-a" \
  "$TMP/repo-kosong99-b" "$TMP/hasil99-kosong" \
  --archive "$TMP/arsip99-kosong.tar.lz" --json \
  > "$TMP/out99kosong.json" \
  || gagal "gabung pohon kosong .tar.lz harusnya lolos"
python3 - "$TMP/arsip99-kosong.tar.lz" <<'PY99' \
  || gagal "tar.lz pohon kosong harusnya hanya entri prefix"
import sys, tarfile
tf = tarfile.open(sys.argv[1], "r:")
anggota = tf.getmembers()
assert all(m.name in ("hasil99-kosong", "hasil99-kosong/")
           for m in anggota), [m.name for m in anggota]
assert not any(m.isfile() for m in anggota)
PY99
# dry-run: path + label kanonis + prefix final,
# tidak membuat berkas maupun output
PATH="$TMP/bin99-stub:$PATH" "$BIN" "$TMP/repo-lz-a" \
  "$TMP/repo-lz-b" "$TMP/hasil99-dry" \
  --archive "$TMP/arsip99-dry.tar.LZ" --archive-prefix rilis/v1 \
  --dry-run > "$TMP/out99dry.txt" \
  || gagal "dry-run .tar.LZ harusnya lolos"
grep -q "archive: $TMP/arsip99-dry.tar.LZ" "$TMP/out99dry.txt" \
  || gagal "dry-run .tar.LZ tidak menyebut path persis"
grep -q '(tar+lzip pohon commit gabungan' "$TMP/out99dry.txt" \
  || gagal "dry-run .tar.LZ tidak menyebut tar+lzip"
grep -q 'awalan folder rilis/v1/' "$TMP/out99dry.txt" \
  || gagal "dry-run .tar.LZ tidak menyebut prefix final"
[ ! -e "$TMP/arsip99-dry.tar.LZ" ] || gagal "dry-run .tar.LZ membuat berkas"
[ ! -e "$TMP/hasil99-dry" ] || gagal "dry-run .tar.LZ membuat output"
# invalid sama di gabung dan dry-run: nama
# dasar kosong/cuma titik, .lz saja,
# bertumpuk (.tar.lz.zip/.tar.lz.tgz/
# .tar.tar.lz/.tgz.lz), ekor titik/spasi,
# tujuan sudah ada/di dalam output; semua
# invalid_archive sebelum menulis
echo "sudah ada lz" > "$TMP/arsip99-sudah-ada.tar.lz"
mkdir -p "$TMP/hasil99-buruk"
arsip_buruk99() {
  "$BIN" "$TMP/repo-lz-a" "$TMP/repo-lz-b" "$TMP/hasil99-buruk" \
    --json "$@" > "$TMP/out99buruk.json" 2>/dev/null \
    && gagal "arsip lz tidak sah [$*] harusnya gagal"
  grep -q '"code":"invalid_archive"' "$TMP/out99buruk.json" \
    || gagal "arsip lz tidak sah [$*] tidak berkode invalid_archive"
  [ -z "$(ls -A "$TMP/hasil99-buruk")" ] \
    || gagal "arsip lz tidak sah [$*] menulis output"
  "$BIN" "$TMP/repo-lz-a" "$TMP/repo-lz-b" "$TMP/hasil99-buruk" \
    --dry-run --json "$@" > "$TMP/out99buruk-dry.json" 2>/dev/null \
    && gagal "dry-run arsip lz tidak sah [$*] harusnya gagal sama"
  grep -q '"code":"invalid_archive"' "$TMP/out99buruk-dry.json" \
    || gagal "dry-run arsip lz tidak sah [$*] tidak berkode invalid_archive"
}
arsip_buruk99 --archive "$TMP/.tar.lz"
arsip_buruk99 --archive "$TMP/..tar.lz"
arsip_buruk99 --archive "$TMP/arsip99.lz"
arsip_buruk99 --archive "$TMP/arsip99.tar.lz.zip"
arsip_buruk99 --archive "$TMP/arsip99.tar.lz.tgz"
arsip_buruk99 --archive "$TMP/arsip99.tar.tar.lz"
arsip_buruk99 --archive "$TMP/arsip99.tgz.lz"
arsip_buruk99 --archive "$TMP/arsip99.tar.lz.gz"
arsip_buruk99 --archive "$TMP/arsip99.tar.lz.backup"
arsip_buruk99 --archive "$TMP/arsip99.Tar.Lz.Zip"
arsip_buruk99 --archive "$TMP/arsip99.tar.lzo.lz"
arsip_buruk99 --archive "$TMP/arsip99.tar.lz.lzo"
arsip_buruk99 --archive "$TMP/arsip99.tar.lzz"
arsip_buruk99 --archive "$TMP/arsip99.tar.lz "
arsip_buruk99 --archive "$TMP/arsip99.tar.lz."
arsip_buruk99 --archive "$TMP/arsip99-sudah-ada.tar.lz"
arsip_buruk99 --archive "$TMP/hasil99-buruk/arsip.tar.lz"
[ "$(cat "$TMP/arsip99-sudah-ada.tar.lz")" = "sudah ada lz" ] \
  || gagal "tujuan .tar.lz yang sudah ada berubah"
[ ! -e "$TMP/arsip99.tar.lz.zip" ] \
  || gagal "arsip bertumpuk .tar.lz.zip tertinggal"
# bareng --verify ditolak, tidak membuat berkas
"$BIN" "$TMP/repo-lz-a" "$TMP/repo-lz-b" "$TMP/hasil99-verify" \
  > /dev/null || gagal "gabung polos buat verify lz harusnya lolos"
"$BIN" --verify "$TMP/hasil99-verify" \
  "$TMP/repo-lz-a" "$TMP/repo-lz-b" \
  --archive "$TMP/arsip99-verify.tar.LZ" --json \
  > "$TMP/out99verify.json" 2>/dev/null \
  && gagal "--verify --archive .tar.LZ harusnya ditolak"
grep -q '"code":"invalid_archive"' "$TMP/out99verify.json" \
  || gagal "--verify --archive .tar.LZ tidak berkode invalid_archive"
[ ! -e "$TMP/arsip99-verify.tar.LZ" ] \
  || gagal "--verify --archive .tar.LZ membuat berkas"
# alat lzip tidak ada di PATH terkendali (cuma
# git shim --list empat format lama):
# archive_format_unsupported kalimat khusus
# persis sebelum berkas tujuan dibuat, JSON
# archive:null, tanpa jatuh ke format lain,
# .tar.gz tetap jalan di PATH sama; dry-run
# ikut menolak sama tanpa membuat apa pun
mkdir -p "$TMP/bin99-tanpa"
cp "$TMP/bin99-stub/git" "$TMP/bin99-tanpa/git"
chmod +x "$TMP/bin99-tanpa/git"
PATH="$TMP/bin99-tanpa" "$BIN" "$TMP/repo-lz-a" \
  "$TMP/repo-lz-b" "$TMP/hasil99-tidakdidukung" \
  --archive "$TMP/arsip99-tidakdidukung.tar.lz" \
  --json > "$TMP/out99tanpa.json" 2>/dev/null \
  && gagal ".tar.lz tanpa alat lzip harusnya gagal"
grep -q '"code":"archive_format_unsupported"' "$TMP/out99tanpa.json" \
  || gagal "tanpa alat lzip tidak berkode archive_format_unsupported"
grep -qF 'format .tar.lz tidak didukung Git setempat dan executable lzip tidak ditemukan di PATH; tidak ada berkas yang dibuat. Pasang alat itu atau pilih akhiran arsip lain.' \
  "$TMP/out99tanpa.json" \
  || gagal "tanpa alat lzip pesan bukan kalimat khusus persis"
grep -q '"archive":null' "$TMP/out99tanpa.json" \
  || gagal "tanpa alat lzip JSON archive bukan null"
[ ! -e "$TMP/arsip99-tidakdidukung.tar.lz" ] \
  || gagal "berkas tertinggal sesudah archive_format_unsupported .tar.lz"
[ ! -e "$TMP/hasil99-tidakdidukung" ] \
  || gagal "output tertinggal sesudah archive_format_unsupported .tar.lz"
PATH="$TMP/bin99-tanpa" "$BIN" "$TMP/repo-lz-a" \
  "$TMP/repo-lz-b" "$TMP/hasil99-tidakdidukung-dry" \
  --archive "$TMP/arsip99-tidakdidukung-dry.TAR.LZ" \
  --dry-run --json > "$TMP/out99tanpa-dry.json" 2>/dev/null \
  && gagal "dry-run .TAR.LZ tanpa alat lzip harusnya gagal"
grep -q '"code":"archive_format_unsupported"' "$TMP/out99tanpa-dry.json" \
  || gagal "dry-run tanpa alat lzip tidak berkode archive_format_unsupported"
grep -qF 'format .tar.lz tidak didukung Git setempat' \
  "$TMP/out99tanpa-dry.json" \
  || gagal "dry-run tanpa alat lzip pesan akhiran tidak dinormalkan"
[ ! -e "$TMP/arsip99-tidakdidukung-dry.TAR.LZ" ] \
  || gagal "dry-run tanpa alat lzip membuat berkas"
[ ! -e "$TMP/hasil99-tidakdidukung-dry" ] \
  || gagal "dry-run tanpa alat lzip membuat output"
PATH="$TMP/bin99-tanpa" "$BIN" "$TMP/repo-lz-a" "$TMP/repo-lz-b" \
  "$TMP/hasil99-tanpa-gz" --archive "$TMP/arsip99-tanpa.tar.gz" \
  > /dev/null \
  || gagal ".tar.gz harusnya tetap jalan tanpa alat lzip"
[ -f "$TMP/arsip99-tanpa.tar.gz" ] \
  || gagal "berkas .tar.gz pembanding tanpa alat lzip tidak jadi"
# gagal di tengah aliran: stub lzip menulis
# parsial dan gagal, archive_failed, JSON
# archive:null, pesan menyebut alat dan status
# keluarnya, arsip parsial terhapus, output
# bersih
mkdir -p "$TMP/bin99-gagal"
cp "$TMP/bin99-stub/git" "$TMP/bin99-gagal/git"
cat > "$TMP/bin99-gagal/lzip" <<'SHIM99'
#!/bin/sh
printf 'parsial'
echo "shim lzip gagal di tengah" >&2
exit 1
SHIM99
chmod +x "$TMP/bin99-gagal/git" "$TMP/bin99-gagal/lzip"
PATH="$TMP/bin99-gagal:$PATH" "$BIN" "$TMP/repo-lz-a" \
  "$TMP/repo-lz-b" "$TMP/hasil99-gagal" \
  --archive "$TMP/arsip99-gagal.tar.lz" \
  --json > "$TMP/out99gagal.json" 2>/dev/null \
  && gagal ".tar.lz gagal tengah harusnya gagal"
grep -q '"code":"archive_failed"' "$TMP/out99gagal.json" \
  || gagal "gagal tengah .tar.lz tidak berkode archive_failed"
grep -q '"archive":null' "$TMP/out99gagal.json" \
  || gagal "gagal tengah .tar.lz JSON archive bukan null"
grep -q 'alat lzip berakhir dengan exit status: 1' "$TMP/out99gagal.json" \
  || gagal "gagal tengah .tar.lz tidak menyebut alat dan statusnya"
[ ! -e "$TMP/arsip99-gagal.tar.lz" ] \
  || gagal "arsip .tar.lz parsial tertinggal sesudah archive_failed"
[ ! -e "$TMP/hasil99-gagal" ] \
  || gagal "output tertinggal sesudah archive_failed .tar.lz"
# tar di hulu gagal sementara stub lzip selesai
# bersih: hasil tetap dibuang archive_failed,
# bukan diterima karena ujung aliran sukses
mkdir -p "$TMP/bin99-hulu"
cat > "$TMP/bin99-hulu/git" <<SHIM99
#!/bin/sh
if [ "\$1" = archive ] && [ "\$2" = "--list" ]; then
  printf 'tar\ntgz\ntar.gz\nzip\n'
  exit 0
fi
if [ "\$1" = archive ] && [ "\$2" = "--format=tar" ]; then
  printf 'tar parsial dari hulu'
  echo "shim git archive gagal di hulu" >&2
  exit 1
fi
exec "$GIT_ASLI99" "\$@"
SHIM99
cp "$TMP/bin99-stub/lzip" "$TMP/bin99-hulu/lzip"
chmod +x "$TMP/bin99-hulu/git" "$TMP/bin99-hulu/lzip"
PATH="$TMP/bin99-hulu:$PATH" "$BIN" "$TMP/repo-lz-a" \
  "$TMP/repo-lz-b" "$TMP/hasil99-hulu" \
  --archive "$TMP/arsip99-hulu.tar.lz" \
  --json > "$TMP/out99hulu.json" 2>/dev/null \
  && gagal ".tar.lz tar hulu gagal harusnya gagal"
grep -q '"code":"archive_failed"' "$TMP/out99hulu.json" \
  || gagal "tar hulu gagal .tar.lz tidak berkode archive_failed"
grep -q '"archive":null' "$TMP/out99hulu.json" \
  || gagal "tar hulu gagal .tar.lz JSON archive bukan null"
[ ! -e "$TMP/arsip99-hulu.tar.lz" ] \
  || gagal "arsip .tar.lz tertinggal sesudah tar hulu gagal"
[ ! -e "$TMP/hasil99-hulu" ] \
  || gagal "output tertinggal sesudah tar hulu gagal .tar.lz"
# paritas permukaan: help, completion, man,
# README, contoh CI menyebut kelima belas
# akhiran serentak, tanpa daftar lama
# tertinggal
"$BIN" --help > "$TMP/help99.txt" || gagal "help lz gagal"
grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' \
  "$TMP/help99.txt" \
  || gagal "help tidak menyebut kelima belas akhiran arsip"
grep -qF 'archive_format_unsupported' "$TMP/help99.txt" \
  || gagal "help lzip tidak menyebut archive_format_unsupported"
grep -qF -- '-c -q -6' "$TMP/help99.txt" \
  || gagal "help lzip tidak menyebut argv alat dipaku"
for shell99 in zsh fish; do
  "$BIN" --completion "$shell99" > "$TMP/completion99.txt" \
    || gagal "completion $shell99 lzip gagal"
  grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' \
    "$TMP/completion99.txt" \
    || gagal "completion $shell99 tidak menyebut kelima belas akhiran"
done
"$BIN" --completion bash > "$TMP/completion99.bash"
grep -qF '*.[tT][aA][rR]|*.[tT][aA][rR].[gG][zZ]|*.[tT][gG][zZ]|*.[zZ][iI][pP]|*.[tT][aA][rR].[xX][zZ]|*.[tT][aA][rR].[zZ][sS][tT]|*.[tT][aA][rR].[bB][zZ]2|*.[tT][aA][rR].[lL][zZ]4|*.[tT][aA][rR].[bB][rR]|*.[tT][aA][rR].[lL][zZ][mM][aA]|*.[tT][aA][rR].7[zZ]|*.[tT][aA][rR].[zZ][pP][aA][qQ]|*.[tT][aA][rR].[rR][zZ]|*.[tT][aA][rR].[lL][zZ][oO]|*.[tT][aA][rR].[lL][zZ]|*.[tT][aA][rR].[lL][rR][zZ]|*.[tT][xX][zZ]' \
  "$TMP/completion99.bash" \
  || gagal "completion bash tidak menyaring .tar.lz"
mkdir -p "$TMP/comp99"
touch "$TMP/comp99/a.tar" "$TMP/comp99/b.tar.gz" \
  "$TMP/comp99/c.tgz" "$TMP/comp99/d.zip" \
  "$TMP/comp99/e.tar.xz" "$TMP/comp99/f.tar.zst" \
  "$TMP/comp99/g.tar.bz2" "$TMP/comp99/h.tar.LZ4" \
  "$TMP/comp99/i.tar.LZMA" "$TMP/comp99/j.tar.7Z" \
  "$TMP/comp99/k.tar.LZ" "$TMP/comp99/l.lz" \
  "$TMP/comp99/m.tar.RZ" "$TMP/comp99/o.tar.LZO"
( cd "$TMP/comp99" && bash -c '
    source "$1"
    COMP_WORDS=(hiji --archive ""); COMP_CWORD=2; _hiji
    printf "%s\n" "${COMPREPLY[@]}"
  ' _ "$TMP/completion99.bash" > "$TMP/comp99-hasil.txt" ) \
  || gagal "completion bash --archive lzip tidak jalan"
for berkas99 in a.tar b.tar.gz c.tgz d.zip e.tar.xz f.tar.zst g.tar.bz2 h.tar.LZ4 i.tar.LZMA j.tar.7Z k.tar.LZ m.tar.RZ o.tar.LZO; do
  grep -qx "$berkas99" "$TMP/comp99-hasil.txt" \
    || gagal "completion bash tidak menyarankan $berkas99"
done
grep -qx 'l.lz' "$TMP/comp99-hasil.txt" \
  && gagal "completion bash menyarankan l.lz yang ditolak"
"$BIN" --completion zsh > "$TMP/completion99.zsh"
grep -qF '_files -g "*.[tT][aA][rR](-.) *.[tT][aA][rR].[gG][zZ](-.) *.[tT][gG][zZ](-.) *.[zZ][iI][pP](-.) *.[tT][aA][rR].[xX][zZ](-.) *.[tT][aA][rR].[zZ][sS][tT](-.) *.[tT][aA][rR].[bB][zZ]2(-.) *.[tT][aA][rR].[lL][zZ]4(-.) *.[tT][aA][rR].[bB][rR](-.) *.[tT][aA][rR].[lL][zZ][mM][aA](-.) *.[tT][aA][rR].7[zZ](-.) *.[tT][aA][rR].[zZ][pP][aA][qQ](-.) *.[tT][aA][rR].[rR][zZ](-.) *.[tT][aA][rR].[lL][zZ][oO](-.) *.[tT][aA][rR].[lL][zZ](-.) *.[tT][aA][rR].[lL][rR][zZ](-.) *.[tT][xX][zZ](-.) *.[tT][bB][zZ]2(-.) *.[tT][zZ][sS][tT](-.) *.[tT][lL][zZ](-.) *.[tT][bB][zZ](-.)"' \
  "$TMP/completion99.zsh" \
  || gagal "completion zsh tidak menyaring .tar.lz"
"$BIN" --completion fish > "$TMP/completion99.fish"
grep -qF '__fish_complete_suffix .tar' "$TMP/completion99.fish" \
  || gagal "completion fish tidak menyaring akhiran arsip"
grep -qF ' .tar.lz ' "$TMP/completion99.fish" \
  || gagal "completion fish tidak mendaftar .tar.lz"
grep -qF ' .TAR.LZ' "$TMP/completion99.fish" \
  || gagal "completion fish tidak mendaftar .TAR.LZ"
"$BIN" --man > "$TMP/man99.txt" || gagal "man lzip gagal"
grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' \
  "$TMP/man99.txt" \
  || gagal "man tidak menyebut kelima belas akhiran arsip"
grep -q 'merged\.tar\.lz$' "$TMP/man99.txt" \
  || gagal "man tidak memuat contoh .tar.lz"
grep -qF "hiji repo-a repo-b merged --archive merged.tar.lz --json" \
  "$AKAR/README.md" || gagal "README tidak memuat contoh --archive .tar.lz"
grep -qF ".tbz, in" "$AKAR/examples/ci.sh" \
  || gagal "contoh CI tidak menyebut kelima belas akhiran arsip"
grep -qF "archive-lz" "$AKAR/examples/ci.sh" \
  || gagal "contoh CI tidak punya tahap archive-lz .tar.lz"

# 100. --archive <berkas.txz> (0.68.0, run
# 30 Des 09.01, tim Zeus+Aegir+Ra): .txz alias
# pendek .tar.xz yang sama persis (preseden .tgz
# alias .tar.gz), akhiran kedelapan belas yang sah,
# tidak peka huruf besar/kecil (.TXZ/.TxZ
# diterima, path JSON persis seperti diberikan,
# label manusia tar+xz), nama dasar tidak kosong
# (.txz polos dan ..txz ditolak, .hidden.txz
# sah), bertumpuk (.tar.txz, .txz.zip, .txz.tgz,
# .txz.gz, .tgz.txz, .zip.txz, .tar.xz.txz)
# ditolak invalid_archive sebelum menulis di
# gabung dan dry-run; format git tar.xz dipakai
# lebih dulu bila terdaftar, selain itu tar yang
# sama dialirkan lewat xz argv dipaku persis -c
# jalur .tar.xz yang ada, tanpa shell, env
# XZ_DEFAULTS/XZ_OPT dibersihkan; tanpa keduanya
# archive_format_unsupported sebelum berkas
# dibuat; gagal tengah archive_failed bersih.
# Isi entri sama .tar.xz, JSON archive string
# persis/null tanpa field format. Tanpa tahap CI
# tersendiri: cukup alias ini di matriks yang
# ada (Set).
mkdir -p "$TMP/repo-txz-a" "$TMP/repo-txz-b"
cd "$TMP/repo-txz-a" && git init -q -b main
echo "isi txz A" > isi.txt
git add . && git commit -qm "commit txz a"
cd "$TMP/repo-txz-b" && git init -q -b main
echo "isi txz B" > isi.txt
git add . && git commit -qm "commit txz b"
cd "$TMP"
if command -v xz > /dev/null 2>&1; then
  # sukses .txz asli lewat xz: JSON path persis
  # tanpa field format, isi bisa didaftar dan
  # entri sama persis .tar.xz gabungan sama
  "$BIN" "$TMP/repo-txz-a" "$TMP/repo-txz-b" "$TMP/hasil100" \
    --archive "$TMP/arsip100.txz" --json \
    > "$TMP/out100.json" \
    || gagal "gabung --archive .txz harusnya lolos"
  grep -q "\"archive\":\"$TMP/arsip100.txz\"" "$TMP/out100.json" \
    || gagal "json archive .txz bukan path persis seperti diberikan"
  grep -q 'archive_format' "$TMP/out100.json" \
    && gagal "json .txz tidak boleh punya field format arsip baru"
  [ -s "$TMP/arsip100.txz" ] || gagal "berkas .txz tidak jadi"
  xz -dc < "$TMP/arsip100.txz" | tar -tf - | sort \
    > "$TMP/entri100-txz.txt" \
    || gagal "xz -d arsip100.txz gagal"
  grep -qx 'hasil100/repo-txz-a/isi.txt' "$TMP/entri100-txz.txt" \
    || gagal "entri .txz tidak memuat isi repo A di bawah prefix"
  "$BIN" "$TMP/repo-txz-a" "$TMP/repo-txz-b" "$TMP/hasil100-dry" \
    --archive "$TMP/arsip100.TXZ" --dry-run --json \
    > "$TMP/out100dry.json" \
    || gagal "dry-run .TXZ harusnya lolos setara .txz"
  grep -q "\"archive\":\"$TMP/arsip100.TXZ\"" "$TMP/out100dry.json" \
    || gagal "json dry-run .TXZ bukan path persis seperti diberikan"
  [ ! -e "$TMP/arsip100.TXZ" ] \
    || gagal "dry-run .TXZ membuat berkas arsip"
  "$BIN" "$TMP/repo-txz-a" "$TMP/repo-txz-b" "$TMP/hasil100-besar" \
    --archive="$TMP/arsip100-besar.TxZ" > "$TMP/out100besar.txt" \
    || gagal "gabung .TxZ harusnya lolos setara .txz"
  grep -q '(tar+xz pohon commit gabungan' "$TMP/out100besar.txt" \
    || gagal "ringkasan sukses .TxZ tidak menyebut tar+xz"
  xz -dc < "$TMP/arsip100-besar.TxZ" | tar -tf - > /dev/null \
    || gagal "xz -d arsip100-besar.TxZ gagal"
else
  echo "catatan: xz asli tidak tersedia, isi .txz dibuktikan stub terkendali"
fi
# stub terkendali: git shim --list cuma empat
# format lama, stub xz mencatat argv dan env,
# meneruskan stdin apa adanya ke stdout;
# --version dijawab sukses buat cek ketersediaan
mkdir -p "$TMP/bin100-stub"
GIT_ASLI100="$(command -v git)"
cat > "$TMP/bin100-stub/git" <<SHIM100
#!/bin/sh
if [ "\$1" = archive ] && [ "\$2" = "--list" ]; then
  printf 'tar\ntgz\ntar.gz\nzip\n'
  exit 0
fi
exec "$GIT_ASLI100" "\$@"
SHIM100
cat > "$TMP/bin100-stub/xz" <<SHIM100
#!/usr/bin/env python3
import sys
import os
if sys.argv[1:] == ["--version"]:
    print("xz stub 1.0")
    raise SystemExit(0)
with open("$TMP/xz-argv100.txt", "w") as berkas:
    berkas.write(" ".join(sys.argv[1:]) + "\n")
with open("$TMP/xz-env100.txt", "w") as berkas:
    berkas.write(os.environ.get("XZ_DEFAULTS", "<tidak ada>") + "\n")
    berkas.write(os.environ.get("XZ_OPT", "<tidak ada>") + "\n")
sys.stdout.buffer.write(sys.stdin.buffer.read())
SHIM100
chmod +x "$TMP/bin100-stub/git" "$TMP/bin100-stub/xz"
XZ_DEFAULTS="--opsi-suntikan" XZ_OPT="--opsi-suntikan" \
  PATH="$TMP/bin100-stub:$PATH" "$BIN" "$TMP/repo-txz-a" \
  "$TMP/repo-txz-b" "$TMP/hasil100-stub" \
  --archive "$TMP/arsip100-stub.txz" --json \
  > "$TMP/out100stub.json" \
  || gagal ".txz lewat stub xz harusnya lolos"
[ "$(cat "$TMP/xz-argv100.txt")" = "-c" ] \
  || gagal "argv xz .txz bukan argv dipaku jalur .tar.xz: $(cat "$TMP/xz-argv100.txt")"
[ "$(cat "$TMP/xz-env100.txt")" = "<tidak ada>
<tidak ada>" ] \
  || gagal "XZ_DEFAULTS/XZ_OPT dari env luar tidak dibersihkan"
tar -tf "$TMP/arsip100-stub.txz" | sort > "$TMP/entri100-stub.txt" \
  || gagal "tar lewat stub xz .txz tidak bisa didaftar"
grep -qx 'hasil100-stub/repo-txz-a/isi.txt' "$TMP/entri100-stub.txt" \
  || gagal "entri stub .txz tidak memuat isi repo A"
# format git kustom tar.xz terdaftar dipakai
# lebih dulu buat .txz: stub xz gagal bila
# dipanggil; gabung lolos tanpa alat
mkdir -p "$TMP/bin100-kustom"
cat > "$TMP/bin100-kustom/git" <<SHIM100
#!/bin/sh
if [ "\$1" = archive ] && [ "\$2" = "--list" ]; then
  printf 'tar\ntgz\ntar.gz\nzip\ntar.xz\n'
  exit 0
fi
if [ "\$1" = archive ]; then
  case "\$2" in
    --format=tar.xz)
      shift 2
      exec "$GIT_ASLI100" archive --format=tar "\$@"
      ;;
  esac
fi
exec "$GIT_ASLI100" "\$@"
SHIM100
cat > "$TMP/bin100-kustom/xz" <<SHIM100
#!/bin/sh
printf '%s\n' "\$*" > "$TMP/xz-kustom-dipanggil100.txt"
echo "stub xz kustom tidak boleh dipanggil" >&2
exit 1
SHIM100
chmod +x "$TMP/bin100-kustom/git" "$TMP/bin100-kustom/xz"
PATH="$TMP/bin100-kustom" "$BIN" "$TMP/repo-txz-a" \
  "$TMP/repo-txz-b" "$TMP/hasil100-kustom" \
  --archive "$TMP/arsip100-kustom.txz" --json \
  > "$TMP/out100kustom.json" \
  || gagal ".txz format git kustom tar.xz harusnya lolos tanpa alat xz"
[ ! -e "$TMP/xz-kustom-dipanggil100.txt" ] \
  || gagal "xz dipanggil padahal format git kustom tar.xz terdaftar"
[ -s "$TMP/arsip100-kustom.txz" ] \
  || gagal "berkas .txz format git kustom tidak jadi"
# akhiran tidak sah: nama polos/cuma titik,
# bertumpuk, ekor titik/spasi; semua
# invalid_archive sebelum menulis, gabung dan
# dry-run sepakat, output tidak disentuh
mkdir -p "$TMP/hasil100-buruk"
arsip_buruk100() {
  "$BIN" "$TMP/repo-txz-a" "$TMP/repo-txz-b" "$TMP/hasil100-buruk" \
    --json "$@" > "$TMP/out100buruk.json" 2>/dev/null \
    && gagal "arsip txz tidak sah [$*] harusnya gagal"
  grep -q '"code":"invalid_archive"' "$TMP/out100buruk.json" \
    || gagal "arsip txz tidak sah [$*] tidak berkode invalid_archive"
  [ -z "$(ls -A "$TMP/hasil100-buruk")" ] \
    || gagal "arsip txz tidak sah [$*] menulis output"
  "$BIN" "$TMP/repo-txz-a" "$TMP/repo-txz-b" "$TMP/hasil100-buruk" \
    --dry-run --json "$@" > "$TMP/out100buruk-dry.json" 2>/dev/null \
    && gagal "dry-run arsip txz tidak sah [$*] harusnya gagal sama"
  grep -q '"code":"invalid_archive"' "$TMP/out100buruk-dry.json" \
    || gagal "dry-run arsip txz tidak sah [$*] tidak berkode invalid_archive"
}
arsip_buruk100 --archive "$TMP/.txz"
arsip_buruk100 --archive "$TMP/..txz"
arsip_buruk100 --archive "$TMP/arsip100.tar.txz"
arsip_buruk100 --archive "$TMP/arsip100.txz.zip"
arsip_buruk100 --archive "$TMP/arsip100.txz.tgz"
arsip_buruk100 --archive "$TMP/arsip100.txz.gz"
arsip_buruk100 --archive "$TMP/arsip100.tgz.txz"
arsip_buruk100 --archive "$TMP/arsip100.zip.txz"
arsip_buruk100 --archive "$TMP/arsip100.tar.xz.txz"
arsip_buruk100 --archive "$TMP/arsip100.Tar.Txz"
arsip_buruk100 --archive "$TMP/arsip100.txz "
arsip_buruk100 --archive "$TMP/arsip100.txz."
[ ! -e "$TMP/arsip100.tar.txz" ] \
  || gagal "arsip bertumpuk .tar.txz tertinggal"
# alat xz tidak ada di PATH terkendali (cuma git
# shim --list empat format lama):
# archive_format_unsupported sebelum berkas
# tujuan dibuat, JSON archive path persis sama
# seperti kegagalan .tar.xz, tanpa jatuh
# ke format lain, .tar.gz tetap jalan
mkdir -p "$TMP/bin100-tanpa"
cp "$TMP/bin100-stub/git" "$TMP/bin100-tanpa/git"
chmod +x "$TMP/bin100-tanpa/git"
PATH="$TMP/bin100-tanpa" "$BIN" "$TMP/repo-txz-a" \
  "$TMP/repo-txz-b" "$TMP/hasil100-tidakdidukung" \
  --archive "$TMP/arsip100-tidakdidukung.txz" \
  --json > "$TMP/out100tanpa.json" 2>/dev/null \
  && gagal ".txz tanpa alat xz harusnya gagal"
grep -q '"code":"archive_format_unsupported"' "$TMP/out100tanpa.json" \
  || gagal "tanpa alat xz tidak berkode archive_format_unsupported"
grep -q "\"archive\":\"$TMP/arsip100-tidakdidukung.txz\"" \
  "$TMP/out100tanpa.json" \
  || gagal "tanpa alat xz JSON archive bukan path persis"
[ ! -e "$TMP/arsip100-tidakdidukung.txz" ] \
  || gagal "berkas tertinggal sesudah archive_format_unsupported .txz"
[ ! -e "$TMP/hasil100-tidakdidukung" ] \
  || gagal "output tertinggal sesudah archive_format_unsupported .txz"
PATH="$TMP/bin100-tanpa" "$BIN" "$TMP/repo-txz-a" "$TMP/repo-txz-b" \
  "$TMP/hasil100-tanpa-gz" --archive "$TMP/arsip100-tanpa.tar.gz" \
  > /dev/null \
  || gagal ".tar.gz harusnya tetap jalan tanpa alat xz"
# gagal di tengah aliran: stub xz menulis
# parsial dan gagal, archive_failed, JSON
# archive path persis sama .tar.xz, arsip
# parsial terhapus, output
# bersih
mkdir -p "$TMP/bin100-gagal"
cp "$TMP/bin100-stub/git" "$TMP/bin100-gagal/git"
cat > "$TMP/bin100-gagal/xz" <<'SHIM100'
#!/bin/sh
if [ "$1" = "--version" ]; then
  echo "xz stub 1.0"
  exit 0
fi
printf 'parsial'
echo "shim xz gagal di tengah" >&2
exit 1
SHIM100
chmod +x "$TMP/bin100-gagal/git" "$TMP/bin100-gagal/xz"
PATH="$TMP/bin100-gagal:$PATH" "$BIN" "$TMP/repo-txz-a" \
  "$TMP/repo-txz-b" "$TMP/hasil100-gagal" \
  --archive "$TMP/arsip100-gagal.txz" \
  --json > "$TMP/out100gagal.json" 2>/dev/null \
  && gagal ".txz gagal tengah harusnya gagal"
grep -q '"code":"archive_failed"' "$TMP/out100gagal.json" \
  || gagal "gagal tengah .txz tidak berkode archive_failed"
grep -q "\"archive\":\"$TMP/arsip100-gagal.txz\"" \
  "$TMP/out100gagal.json" \
  || gagal "gagal tengah .txz JSON archive bukan path persis"
[ ! -e "$TMP/arsip100-gagal.txz" ] \
  || gagal "arsip parsial .txz tertinggal sesudah archive_failed"
[ ! -e "$TMP/hasil100-gagal" ] \
  || gagal "output tertinggal sesudah archive_failed .txz"
# permukaan lain: help, completion semua shell,
# man, README, contoh CI menyebut .txz
"$BIN" --help > "$TMP/help100.txt" || gagal "help txz gagal"
grep -qF '.tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' "$TMP/help100.txt" \
  || gagal "help tidak menyebut kedelapan belas akhiran"
grep -qF 'shorter .txz alias' "$TMP/help100.txt" \
  || gagal "help tidak menyebut alias .txz"
for shell100 in zsh fish; do
  "$BIN" --completion "$shell100" > "$TMP/completion100.txt" \
    || gagal "completion $shell100 txz gagal"
  grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' \
    "$TMP/completion100.txt" \
    || gagal "completion $shell100 tidak menyebut kedelapan belas akhiran"
done
"$BIN" --completion bash > "$TMP/completion100.bash"
grep -qF '*.[tT][xX][zZ]|' "$TMP/completion100.bash" \
  || gagal "completion bash tidak menyaring .txz"
mkdir -p "$TMP/comp100"
touch "$TMP/comp100/a.txz" "$TMP/comp100/b.TXZ" \
  "$TMP/comp100/c.tar.txz" "$TMP/comp100/d.xz"
( cd "$TMP/comp100" && bash -c '
    source "$1"
    COMP_WORDS=(hiji --archive ""); COMP_CWORD=2; _hiji
    printf "%s\n" "${COMPREPLY[@]}"
  ' _ "$TMP/completion100.bash" > "$TMP/comp100-hasil.txt" ) \
  || gagal "completion bash --archive txz tidak jalan"
grep -qx 'a.txz' "$TMP/comp100-hasil.txt" \
  || gagal "completion bash tidak menyarankan a.txz"
grep -qx 'b.TXZ' "$TMP/comp100-hasil.txt" \
  || gagal "completion bash tidak menyarankan b.TXZ"
grep -qx 'd.xz' "$TMP/comp100-hasil.txt" \
  && gagal "completion bash menyarankan d.xz yang ditolak"
"$BIN" --completion zsh > "$TMP/completion100.zsh"
grep -qF '*.[tT][xX][zZ](-.)' "$TMP/completion100.zsh" \
  || gagal "completion zsh tidak menyaring .txz"
"$BIN" --completion fish > "$TMP/completion100.fish"
grep -qF ' .txz ' "$TMP/completion100.fish" \
  || gagal "completion fish tidak mendaftar .txz"
grep -qF ' .TXZ' "$TMP/completion100.fish" \
  || gagal "completion fish tidak mendaftar .TXZ"
"$BIN" --man > "$TMP/man100.txt" || gagal "man txz gagal"
grep -qF '.tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' "$TMP/man100.txt" \
  || gagal "man tidak menyebut kedelapan belas akhiran arsip"
grep -q 'merged\.txz$' "$TMP/man100.txt" \
  || gagal "man tidak memuat contoh .txz"
grep -qF "hiji repo-a repo-b merged --archive merged.txz --json" \
  "$AKAR/README.md" || gagal "README tidak memuat contoh --archive .txz"
grep -qF ".tbz, in" "$AKAR/examples/ci.sh" \
  || gagal "contoh CI tidak menyebut kedelapan belas akhiran arsip"

# 101. --archive <berkas.tbz2> (0.69.0, run
# 30 Des 10.01, tim Zeus+Aegir+Ra): .tbz2 alias
# pendek .tar.bz2 yang sama persis (preseden .tgz
# alias .tar.gz dan .txz alias .tar.xz), akhiran
# kedelapan belas yang sah, tidak peka huruf
# besar/kecil (.TBZ2/.TbZ2 diterima, path JSON
# persis seperti diberikan, label manusia
# tar+bzip2), nama dasar tidak kosong (.tbz2
# polos, ..tbz2, dan .bz2 saja ditolak,
# .hidden.tbz2 sah), bertumpuk (.tar.tbz2,
# .tbz2.zip, .tbz2.tgz, .tbz2.txz, .tbz2.gz,
# .tgz.tbz2, .zip.tbz2, .txz.tbz2,
# .tar.bz2.tbz2) ditolak invalid_archive sebelum
# menulis di gabung dan dry-run; format git
# tar.bz2 dipakai lebih dulu bila terdaftar,
# selain itu tar yang sama dialirkan lewat bzip2
# argv dipaku persis -6 -c jalur .tar.bz2 yang
# ada, tanpa shell, env BZIP/BZIP2 dibersihkan;
# tanpa keduanya archive_format_unsupported
# sebelum berkas dibuat; gagal tengah
# archive_failed bersih. Isi entri sama
# .tar.bz2, JSON archive string persis/null
# tanpa field format. Tanpa tahap CI tersendiri:
# cukup alias ini di matriks yang ada.
mkdir -p "$TMP/repo-tbz2-a" "$TMP/repo-tbz2-b"
cd "$TMP/repo-tbz2-a" && git init -q -b main
echo "isi tbz2 A" > isi.txt
git add . && git commit -qm "commit tbz2 a"
cd "$TMP/repo-tbz2-b" && git init -q -b main
echo "isi tbz2 B" > isi.txt
git add . && git commit -qm "commit tbz2 b"
cd "$TMP"
if command -v bzip2 > /dev/null 2>&1; then
  # sukses .tbz2 asli lewat bzip2: JSON path
  # persis tanpa field format, isi bisa didaftar
  "$BIN" "$TMP/repo-tbz2-a" "$TMP/repo-tbz2-b" "$TMP/hasil101" \
    --archive "$TMP/arsip101.tbz2" --json \
    > "$TMP/out101.json" \
    || gagal "gabung --archive .tbz2 harusnya lolos"
  grep -q "\"archive\":\"$TMP/arsip101.tbz2\"" "$TMP/out101.json" \
    || gagal "json archive .tbz2 bukan path persis seperti diberikan"
  grep -q 'archive_format' "$TMP/out101.json" \
    && gagal "json .tbz2 tidak boleh punya field format arsip baru"
  [ -s "$TMP/arsip101.tbz2" ] || gagal "berkas .tbz2 tidak jadi"
  bzip2 -dc < "$TMP/arsip101.tbz2" | tar -tf - | sort \
    > "$TMP/entri101-tbz2.txt" \
    || gagal "bzip2 -d arsip101.tbz2 gagal"
  grep -qx 'hasil101/repo-tbz2-a/isi.txt' "$TMP/entri101-tbz2.txt" \
    || gagal "entri .tbz2 tidak memuat isi repo A di bawah prefix"
  grep -qx 'hasil101/repo-tbz2-b/isi.txt' "$TMP/entri101-tbz2.txt" \
    || gagal "entri .tbz2 tidak memuat isi repo B di bawah prefix"
  "$BIN" "$TMP/repo-tbz2-a" "$TMP/repo-tbz2-b" "$TMP/hasil101-dry" \
    --archive "$TMP/arsip101.TBZ2" --dry-run --json \
    > "$TMP/out101dry.json" \
    || gagal "dry-run .TBZ2 harusnya lolos setara .tbz2"
  grep -q "\"archive\":\"$TMP/arsip101.TBZ2\"" "$TMP/out101dry.json" \
    || gagal "json dry-run .TBZ2 bukan path persis seperti diberikan"
  [ ! -e "$TMP/arsip101.TBZ2" ] \
    || gagal "dry-run .TBZ2 membuat berkas arsip"
  [ ! -e "$TMP/hasil101-dry" ] \
    || gagal "dry-run .TBZ2 membuat output"
  # nama dasar tersembunyi + kapitalisasi
  # campuran tetap sah, ringkasan tar+bzip2
  "$BIN" "$TMP/repo-tbz2-a" "$TMP/repo-tbz2-b" "$TMP/hasil101-besar" \
    --archive="$TMP/.hidden.TbZ2" > "$TMP/out101besar.txt" \
    || gagal "gabung .hidden.TbZ2 harusnya lolos setara .tbz2"
  grep -q '(tar+bzip2 pohon commit gabungan' "$TMP/out101besar.txt" \
    || gagal "ringkasan sukses .TbZ2 tidak menyebut tar+bzip2"
  bzip2 -dc < "$TMP/.hidden.TbZ2" | tar -tf - > /dev/null \
    || gagal "bzip2 -d .hidden.TbZ2 gagal"
else
  echo "catatan: bzip2 asli tidak tersedia, isi .tbz2 dibuktikan stub terkendali"
fi
# stub terkendali: git shim --list cuma empat
# format lama, stub bzip2 mencatat argv dan env,
# meneruskan stdin apa adanya ke stdout;
# --version dijawab sukses buat cek ketersediaan
mkdir -p "$TMP/bin101-stub"
GIT_ASLI101="$(command -v git)"
cat > "$TMP/bin101-stub/git" <<SHIM101
#!/bin/sh
if [ "\$1" = archive ] && [ "\$2" = "--list" ]; then
  printf 'tar\ntgz\ntar.gz\nzip\n'
  exit 0
fi
exec "$GIT_ASLI101" "\$@"
SHIM101
cat > "$TMP/bin101-stub/bzip2" <<SHIM101
#!/usr/bin/env python3
import sys
import os
if sys.argv[1:] == ["--version"]:
    print("bzip2 stub 1.0")
    raise SystemExit(0)
with open("$TMP/bzip2-argv101.txt", "w") as berkas:
    berkas.write(" ".join(sys.argv[1:]) + "\n")
with open("$TMP/bzip2-env101.txt", "w") as berkas:
    berkas.write(os.environ.get("BZIP", "<tidak ada>") + "\n")
    berkas.write(os.environ.get("BZIP2", "<tidak ada>") + "\n")
sys.stdout.buffer.write(sys.stdin.buffer.read())
SHIM101
chmod +x "$TMP/bin101-stub/git" "$TMP/bin101-stub/bzip2"
BZIP="--opsi-suntikan" BZIP2="--opsi-suntikan" \
  PATH="$TMP/bin101-stub:$PATH" "$BIN" "$TMP/repo-tbz2-a" \
  "$TMP/repo-tbz2-b" "$TMP/hasil101-stub" \
  --archive "$TMP/arsip101-stub.tbz2" --json \
  > "$TMP/out101stub.json" \
  || gagal ".tbz2 lewat stub bzip2 harusnya lolos"
[ "$(cat "$TMP/bzip2-argv101.txt")" = "-6 -c" ] \
  || gagal "argv bzip2 .tbz2 bukan argv dipaku jalur .tar.bz2: $(cat "$TMP/bzip2-argv101.txt")"
[ "$(cat "$TMP/bzip2-env101.txt")" = "<tidak ada>
<tidak ada>" ] \
  || gagal "BZIP/BZIP2 dari env luar tidak dibersihkan"
tar -tf "$TMP/arsip101-stub.tbz2" | sort > "$TMP/entri101-stub.txt" \
  || gagal "tar lewat stub bzip2 .tbz2 tidak bisa didaftar"
grep -qx 'hasil101-stub/repo-tbz2-a/isi.txt' "$TMP/entri101-stub.txt" \
  || gagal "entri stub .tbz2 tidak memuat isi repo A"
# format git kustom tar.bz2 terdaftar dipakai
# lebih dulu buat .tbz2: stub bzip2 gagal bila
# dipanggil; gabung lolos tanpa alat
mkdir -p "$TMP/bin101-kustom"
cat > "$TMP/bin101-kustom/git" <<SHIM101
#!/bin/sh
if [ "\$1" = archive ] && [ "\$2" = "--list" ]; then
  printf 'tar\ntgz\ntar.gz\nzip\ntar.bz2\n'
  exit 0
fi
if [ "\$1" = archive ]; then
  case "\$2" in
    --format=tar.bz2)
      shift 2
      exec "$GIT_ASLI101" archive --format=tar "\$@"
      ;;
  esac
fi
exec "$GIT_ASLI101" "\$@"
SHIM101
cat > "$TMP/bin101-kustom/bzip2" <<SHIM101
#!/bin/sh
printf '%s\n' "\$*" > "$TMP/bzip2-kustom-dipanggil101.txt"
echo "stub bzip2 kustom tidak boleh dipanggil" >&2
exit 1
SHIM101
chmod +x "$TMP/bin101-kustom/git" "$TMP/bin101-kustom/bzip2"
PATH="$TMP/bin101-kustom" "$BIN" "$TMP/repo-tbz2-a" \
  "$TMP/repo-tbz2-b" "$TMP/hasil101-kustom" \
  --archive "$TMP/arsip101-kustom.tbz2" --json \
  > "$TMP/out101kustom.json" \
  || gagal ".tbz2 format git kustom tar.bz2 harusnya lolos tanpa alat bzip2"
[ ! -e "$TMP/bzip2-kustom-dipanggil101.txt" ] \
  || gagal "bzip2 dipanggil padahal format git kustom tar.bz2 terdaftar"
[ -s "$TMP/arsip101-kustom.tbz2" ] \
  || gagal "berkas .tbz2 format git kustom tidak jadi"
# akhiran tidak sah: nama polos/cuma titik,
# .bz2 saja, bertumpuk, ekor titik/spasi; semua
# invalid_archive sebelum menulis, gabung dan
# dry-run sepakat, output tidak disentuh
mkdir -p "$TMP/hasil101-buruk"
arsip_buruk101() {
  "$BIN" "$TMP/repo-tbz2-a" "$TMP/repo-tbz2-b" "$TMP/hasil101-buruk" \
    --json "$@" > "$TMP/out101buruk.json" 2>/dev/null \
    && gagal "arsip tbz2 tidak sah [$*] harusnya gagal"
  grep -q '"code":"invalid_archive"' "$TMP/out101buruk.json" \
    || gagal "arsip tbz2 tidak sah [$*] tidak berkode invalid_archive"
  [ -z "$(ls -A "$TMP/hasil101-buruk")" ] \
    || gagal "arsip tbz2 tidak sah [$*] menulis output"
  "$BIN" "$TMP/repo-tbz2-a" "$TMP/repo-tbz2-b" "$TMP/hasil101-buruk" \
    --dry-run --json "$@" > "$TMP/out101buruk-dry.json" 2>/dev/null \
    && gagal "dry-run arsip tbz2 tidak sah [$*] harusnya gagal sama"
  grep -q '"code":"invalid_archive"' "$TMP/out101buruk-dry.json" \
    || gagal "dry-run arsip tbz2 tidak sah [$*] tidak berkode invalid_archive"
}
arsip_buruk101 --archive "$TMP/.tbz2"
arsip_buruk101 --archive "$TMP/..tbz2"
arsip_buruk101 --archive "$TMP/arsip101.bz2"
arsip_buruk101 --archive "$TMP/arsip101.tar.tbz2"
arsip_buruk101 --archive "$TMP/arsip101.tbz2.zip"
arsip_buruk101 --archive "$TMP/arsip101.tbz2.tgz"
arsip_buruk101 --archive "$TMP/arsip101.tbz2.txz"
arsip_buruk101 --archive "$TMP/arsip101.tbz2.gz"
arsip_buruk101 --archive "$TMP/arsip101.tgz.tbz2"
arsip_buruk101 --archive "$TMP/arsip101.zip.tbz2"
arsip_buruk101 --archive "$TMP/arsip101.txz.tbz2"
arsip_buruk101 --archive "$TMP/arsip101.tar.bz2.tbz2"
arsip_buruk101 --archive "$TMP/arsip101.Tar.Tbz2"
arsip_buruk101 --archive "$TMP/arsip101.tbz2 "
arsip_buruk101 --archive "$TMP/arsip101.tbz2."
[ ! -e "$TMP/arsip101.tar.tbz2" ] \
  || gagal "arsip bertumpuk .tar.tbz2 tertinggal"
# alat bzip2 tidak ada di PATH terkendali (cuma
# git shim --list empat format lama):
# archive_format_unsupported sebelum berkas
# tujuan dibuat, JSON archive path persis sama
# seperti kegagalan .tar.bz2, tanpa jatuh
# ke format lain, .tar.gz tetap jalan
mkdir -p "$TMP/bin101-tanpa"
cp "$TMP/bin101-stub/git" "$TMP/bin101-tanpa/git"
chmod +x "$TMP/bin101-tanpa/git"
PATH="$TMP/bin101-tanpa" "$BIN" "$TMP/repo-tbz2-a" \
  "$TMP/repo-tbz2-b" "$TMP/hasil101-tidakdidukung" \
  --archive "$TMP/arsip101-tidakdidukung.tbz2" \
  --json > "$TMP/out101tanpa.json" 2>/dev/null \
  && gagal ".tbz2 tanpa alat bzip2 harusnya gagal"
grep -q '"code":"archive_format_unsupported"' "$TMP/out101tanpa.json" \
  || gagal "tanpa alat bzip2 tidak berkode archive_format_unsupported"
grep -q "\"archive\":\"$TMP/arsip101-tidakdidukung.tbz2\"" \
  "$TMP/out101tanpa.json" \
  || gagal "tanpa alat bzip2 JSON archive bukan path persis"
[ ! -e "$TMP/arsip101-tidakdidukung.tbz2" ] \
  || gagal "berkas tertinggal sesudah archive_format_unsupported .tbz2"
[ ! -e "$TMP/hasil101-tidakdidukung" ] \
  || gagal "output tertinggal sesudah archive_format_unsupported .tbz2"
PATH="$TMP/bin101-tanpa" "$BIN" "$TMP/repo-tbz2-a" "$TMP/repo-tbz2-b" \
  "$TMP/hasil101-tanpa-gz" --archive "$TMP/arsip101-tanpa.tar.gz" \
  > /dev/null \
  || gagal ".tar.gz harusnya tetap jalan tanpa alat bzip2"
# gagal di tengah aliran: stub bzip2 menulis
# parsial dan gagal, archive_failed, JSON
# archive path persis sama .tar.bz2, arsip
# parsial terhapus, output bersih
mkdir -p "$TMP/bin101-gagal"
cp "$TMP/bin101-stub/git" "$TMP/bin101-gagal/git"
cat > "$TMP/bin101-gagal/bzip2" <<'SHIM101'
#!/bin/sh
if [ "$1" = "--version" ]; then
  echo "bzip2 stub 1.0"
  exit 0
fi
printf 'parsial'
echo "shim bzip2 gagal di tengah" >&2
exit 1
SHIM101
chmod +x "$TMP/bin101-gagal/git" "$TMP/bin101-gagal/bzip2"
PATH="$TMP/bin101-gagal:$PATH" "$BIN" "$TMP/repo-tbz2-a" \
  "$TMP/repo-tbz2-b" "$TMP/hasil101-gagal" \
  --archive "$TMP/arsip101-gagal.tbz2" \
  --json > "$TMP/out101gagal.json" 2>/dev/null \
  && gagal ".tbz2 gagal tengah harusnya gagal"
grep -q '"code":"archive_failed"' "$TMP/out101gagal.json" \
  || gagal "gagal tengah .tbz2 tidak berkode archive_failed"
grep -q "\"archive\":\"$TMP/arsip101-gagal.tbz2\"" \
  "$TMP/out101gagal.json" \
  || gagal "gagal tengah .tbz2 JSON archive bukan path persis"
[ ! -e "$TMP/arsip101-gagal.tbz2" ] \
  || gagal "arsip parsial .tbz2 tertinggal sesudah archive_failed"
[ ! -e "$TMP/hasil101-gagal" ] \
  || gagal "output tertinggal sesudah archive_failed .tbz2"
# permukaan lain: help, completion semua shell,
# man, README, contoh CI menyebut .tbz2
"$BIN" --help > "$TMP/help101.txt" || gagal "help tbz2 gagal"
grep -qF '.tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' "$TMP/help101.txt" \
  || gagal "help tidak menyebut kedelapan belas akhiran"
grep -qF 'shorter .tbz2 alias' "$TMP/help101.txt" \
  || gagal "help tidak menyebut alias .tbz2"
grep -qF 'available since 0.69.0, and older versions refuse the ending' \
  "$TMP/help101.txt" \
  || gagal "help tidak menyebut versi awal .tbz2 jujur"
for shell101 in zsh fish; do
  "$BIN" --completion "$shell101" > "$TMP/completion101.txt" \
    || gagal "completion $shell101 tbz2 gagal"
  grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' \
    "$TMP/completion101.txt" \
    || gagal "completion $shell101 tidak menyebut kedelapan belas akhiran"
done
"$BIN" --completion bash > "$TMP/completion101.bash"
grep -qF '*.[tT][bB][zZ]2|' "$TMP/completion101.bash" \
  || gagal "completion bash tidak menyaring .tbz2"
mkdir -p "$TMP/comp101"
touch "$TMP/comp101/a.tbz2" "$TMP/comp101/b.TBZ2" \
  "$TMP/comp101/c.tar.tbz2" "$TMP/comp101/d.bz2"
( cd "$TMP/comp101" && bash -c '
    source "$1"
    COMP_WORDS=(hiji --archive ""); COMP_CWORD=2; _hiji
    printf "%s\n" "${COMPREPLY[@]}"
  ' _ "$TMP/completion101.bash" > "$TMP/comp101-hasil.txt" ) \
  || gagal "completion bash --archive tbz2 tidak jalan"
grep -qx 'a.tbz2' "$TMP/comp101-hasil.txt" \
  || gagal "completion bash tidak menyarankan a.tbz2"
grep -qx 'b.TBZ2' "$TMP/comp101-hasil.txt" \
  || gagal "completion bash tidak menyarankan b.TBZ2"
grep -qx 'd.bz2' "$TMP/comp101-hasil.txt" \
  && gagal "completion bash menyarankan d.bz2 yang ditolak"
"$BIN" --completion zsh > "$TMP/completion101.zsh"
grep -qF '*.[tT][bB][zZ]2(-.)' "$TMP/completion101.zsh" \
  || gagal "completion zsh tidak menyaring .tbz2"
"$BIN" --completion fish > "$TMP/completion101.fish"
grep -qF ' .tbz2 ' "$TMP/completion101.fish" \
  || gagal "completion fish tidak mendaftar .tbz2"
grep -qF ' .TBZ2' "$TMP/completion101.fish" \
  || gagal "completion fish tidak mendaftar .TBZ2"
"$BIN" --man > "$TMP/man101.txt" || gagal "man tbz2 gagal"
grep -qF '.tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' "$TMP/man101.txt" \
  || gagal "man tidak menyebut kedelapan belas akhiran arsip"
grep -q 'merged\.tbz2$' "$TMP/man101.txt" \
  || gagal "man tidak memuat contoh .tbz2"
grep -qF "hiji repo-a repo-b merged --archive merged.tbz2 --json" \
  "$AKAR/README.md" || gagal "README tidak memuat contoh --archive .tbz2"
grep -qF ".tbz, in" "$AKAR/examples/ci.sh" \
  || gagal "contoh CI tidak menyebut kedelapan belas akhiran arsip"

# 102. --archive <berkas.tzst> (0.70.0, run
# 30 Des 11.01, tim Zeus+Aegir+Ra): .tzst alias
# pendek .tar.zst yang sama persis (preseden .tgz
# alias .tar.gz, .txz alias .tar.xz, dan .tbz2
# alias .tar.bz2), akhiran kedelapan belas yang
# sah, tidak peka huruf besar/kecil (.TZST/.TzSt
# diterima, path JSON persis seperti diberikan,
# label manusia tar+zstd), nama dasar tidak
# kosong (.tzst polos, ..tzst, dan .zst saja
# ditolak, .hidden.tzst sah), bertumpuk
# (.tar.tzst, .tzst.zip, .tzst.tgz, .tzst.txz,
# .tzst.tbz2, .tzst.gz, .tgz.tzst, .zip.tzst,
# .txz.tzst, .tbz2.tzst, .tar.zst.tzst) ditolak
# invalid_archive sebelum menulis di gabung dan
# dry-run; format git tar.zst dipakai lebih dulu
# bila terdaftar, selain itu tar yang sama
# dialirkan lewat zstd argv dipaku persis -q -c
# jalur .tar.zst yang ada, tanpa shell, env
# ZSTD_CLEVEL/ZSTD_NBTHREADS dibersihkan; tanpa
# keduanya archive_format_unsupported sebelum
# berkas dibuat; gagal tengah archive_failed
# bersih. Isi entri sama .tar.zst, byte tidak
# dijanjikan sama antar jalan/mesin, JSON
# archive string persis/null tanpa field format.
# Tanpa tahap CI tersendiri: cukup alias ini di
# matriks yang ada.
mkdir -p "$TMP/repo-tzst-a" "$TMP/repo-tzst-b"
cd "$TMP/repo-tzst-a" && git init -q -b main
echo "isi tzst A" > isi.txt
git add . && git commit -qm "commit tzst a"
cd "$TMP/repo-tzst-b" && git init -q -b main
echo "isi tzst B" > isi.txt
git add . && git commit -qm "commit tzst b"
cd "$TMP"
if command -v zstd > /dev/null 2>&1; then
  # sukses .tzst asli lewat zstd: JSON path
  # persis tanpa field format, isi bisa didaftar
  "$BIN" "$TMP/repo-tzst-a" "$TMP/repo-tzst-b" "$TMP/hasil102" \
    --archive "$TMP/arsip102.tzst" --json \
    > "$TMP/out102.json" \
    || gagal "gabung --archive .tzst harusnya lolos"
  grep -q "\"archive\":\"$TMP/arsip102.tzst\"" "$TMP/out102.json" \
    || gagal "json archive .tzst bukan path persis seperti diberikan"
  grep -q 'archive_format' "$TMP/out102.json" \
    && gagal "json .tzst tidak boleh punya field format arsip baru"
  [ -s "$TMP/arsip102.tzst" ] || gagal "berkas .tzst tidak jadi"
  zstd -dc < "$TMP/arsip102.tzst" | tar -tf - | sort \
    > "$TMP/entri102-tzst.txt" \
    || gagal "zstd -d arsip102.tzst gagal"
  grep -qx 'hasil102/repo-tzst-a/isi.txt' "$TMP/entri102-tzst.txt" \
    || gagal "entri .tzst tidak memuat isi repo A di bawah prefix"
  grep -qx 'hasil102/repo-tzst-b/isi.txt' "$TMP/entri102-tzst.txt" \
    || gagal "entri .tzst tidak memuat isi repo B di bawah prefix"
  "$BIN" "$TMP/repo-tzst-a" "$TMP/repo-tzst-b" "$TMP/hasil102-dry" \
    --archive "$TMP/arsip102.TZST" --dry-run --json \
    > "$TMP/out102dry.json" \
    || gagal "dry-run .TZST harusnya lolos setara .tzst"
  grep -q "\"archive\":\"$TMP/arsip102.TZST\"" "$TMP/out102dry.json" \
    || gagal "json dry-run .TZST bukan path persis seperti diberikan"
  [ ! -e "$TMP/arsip102.TZST" ] \
    || gagal "dry-run .TZST membuat berkas arsip"
  [ ! -e "$TMP/hasil102-dry" ] \
    || gagal "dry-run .TZST membuat output"
  # nama dasar tersembunyi + kapitalisasi
  # campuran tetap sah, ringkasan tar+zstd
  "$BIN" "$TMP/repo-tzst-a" "$TMP/repo-tzst-b" "$TMP/hasil102-besar" \
    --archive="$TMP/.hidden.TzSt" > "$TMP/out102besar.txt" \
    || gagal "gabung .hidden.TzSt harusnya lolos setara .tzst"
  grep -q '(tar+zstd pohon commit gabungan' "$TMP/out102besar.txt" \
    || gagal "ringkasan sukses .TzSt tidak menyebut tar+zstd"
  zstd -dc < "$TMP/.hidden.TzSt" | tar -tf - > /dev/null \
    || gagal "zstd -d .hidden.TzSt gagal"
else
  echo "catatan: zstd asli tidak tersedia, isi .tzst dibuktikan stub terkendali"
fi
# stub terkendali: git shim --list cuma empat
# format lama, stub zstd mencatat argv dan env,
# meneruskan stdin apa adanya ke stdout;
# --version dijawab sukses buat cek ketersediaan
mkdir -p "$TMP/bin102-stub"
GIT_ASLI102="$(command -v git)"
cat > "$TMP/bin102-stub/git" <<SHIM102
#!/bin/sh
if [ "\$1" = archive ] && [ "\$2" = "--list" ]; then
  printf 'tar\ntgz\ntar.gz\nzip\n'
  exit 0
fi
exec "$GIT_ASLI102" "\$@"
SHIM102
cat > "$TMP/bin102-stub/zstd" <<SHIM102
#!/usr/bin/env python3
import sys
import os
if sys.argv[1:] == ["--version"]:
    print("zstd stub 1.0")
    raise SystemExit(0)
with open("$TMP/zstd-argv102.txt", "w") as berkas:
    berkas.write(" ".join(sys.argv[1:]) + "\n")
with open("$TMP/zstd-env102.txt", "w") as berkas:
    berkas.write(os.environ.get("ZSTD_CLEVEL", "<tidak ada>") + "\n")
    berkas.write(os.environ.get("ZSTD_NBTHREADS", "<tidak ada>") + "\n")
sys.stdout.buffer.write(sys.stdin.buffer.read())
SHIM102
chmod +x "$TMP/bin102-stub/git" "$TMP/bin102-stub/zstd"
ZSTD_CLEVEL="--opsi-suntikan" ZSTD_NBTHREADS="--opsi-suntikan" \
  PATH="$TMP/bin102-stub:$PATH" "$BIN" "$TMP/repo-tzst-a" \
  "$TMP/repo-tzst-b" "$TMP/hasil102-stub" \
  --archive "$TMP/arsip102-stub.tzst" --json \
  > "$TMP/out102stub.json" \
  || gagal ".tzst lewat stub zstd harusnya lolos"
[ "$(cat "$TMP/zstd-argv102.txt")" = "-q -c" ] \
  || gagal "argv zstd .tzst bukan argv dipaku jalur .tar.zst: $(cat "$TMP/zstd-argv102.txt")"
[ "$(cat "$TMP/zstd-env102.txt")" = "<tidak ada>
<tidak ada>" ] \
  || gagal "ZSTD_CLEVEL/ZSTD_NBTHREADS dari env luar tidak dibersihkan"
tar -tf "$TMP/arsip102-stub.tzst" | sort > "$TMP/entri102-stub.txt" \
  || gagal "tar lewat stub zstd .tzst tidak bisa didaftar"
grep -qx 'hasil102-stub/repo-tzst-a/isi.txt' "$TMP/entri102-stub.txt" \
  || gagal "entri stub .tzst tidak memuat isi repo A"
# format git kustom tar.zst terdaftar dipakai
# lebih dulu buat .tzst: stub zstd gagal bila
# dipanggil; gabung lolos tanpa alat
mkdir -p "$TMP/bin102-kustom"
cat > "$TMP/bin102-kustom/git" <<SHIM102
#!/bin/sh
if [ "\$1" = archive ] && [ "\$2" = "--list" ]; then
  printf 'tar\ntgz\ntar.gz\nzip\ntar.zst\n'
  exit 0
fi
if [ "\$1" = archive ]; then
  case "\$2" in
    --format=tar.zst)
      shift 2
      exec "$GIT_ASLI102" archive --format=tar "\$@"
      ;;
  esac
fi
exec "$GIT_ASLI102" "\$@"
SHIM102
cat > "$TMP/bin102-kustom/zstd" <<SHIM102
#!/bin/sh
printf '%s\n' "\$*" > "$TMP/zstd-kustom-dipanggil102.txt"
echo "stub zstd kustom tidak boleh dipanggil" >&2
exit 1
SHIM102
chmod +x "$TMP/bin102-kustom/git" "$TMP/bin102-kustom/zstd"
PATH="$TMP/bin102-kustom" "$BIN" "$TMP/repo-tzst-a" \
  "$TMP/repo-tzst-b" "$TMP/hasil102-kustom" \
  --archive "$TMP/arsip102-kustom.tzst" --json \
  > "$TMP/out102kustom.json" \
  || gagal ".tzst format git kustom tar.zst harusnya lolos tanpa alat zstd"
[ ! -e "$TMP/zstd-kustom-dipanggil102.txt" ] \
  || gagal "zstd dipanggil padahal format git kustom tar.zst terdaftar"
[ -s "$TMP/arsip102-kustom.tzst" ] \
  || gagal "berkas .tzst format git kustom tidak jadi"
# akhiran tidak sah: nama polos/cuma titik,
# .zst saja, bertumpuk, ekor titik/spasi; semua
# invalid_archive sebelum menulis, gabung dan
# dry-run sepakat, output tidak disentuh
mkdir -p "$TMP/hasil102-buruk"
arsip_buruk102() {
  "$BIN" "$TMP/repo-tzst-a" "$TMP/repo-tzst-b" "$TMP/hasil102-buruk" \
    --json "$@" > "$TMP/out102buruk.json" 2>/dev/null \
    && gagal "arsip tzst tidak sah [$*] harusnya gagal"
  grep -q '"code":"invalid_archive"' "$TMP/out102buruk.json" \
    || gagal "arsip tzst tidak sah [$*] tidak berkode invalid_archive"
  [ -z "$(ls -A "$TMP/hasil102-buruk")" ] \
    || gagal "arsip tzst tidak sah [$*] menulis output"
  "$BIN" "$TMP/repo-tzst-a" "$TMP/repo-tzst-b" "$TMP/hasil102-buruk" \
    --dry-run --json "$@" > "$TMP/out102buruk-dry.json" 2>/dev/null \
    && gagal "dry-run arsip tzst tidak sah [$*] harusnya gagal sama"
  grep -q '"code":"invalid_archive"' "$TMP/out102buruk-dry.json" \
    || gagal "dry-run arsip tzst tidak sah [$*] tidak berkode invalid_archive"
}
arsip_buruk102 --archive "$TMP/.tzst"
arsip_buruk102 --archive "$TMP/..tzst"
arsip_buruk102 --archive "$TMP/arsip102.zst"
arsip_buruk102 --archive "$TMP/arsip102.tar.tzst"
arsip_buruk102 --archive "$TMP/arsip102.tzst.zip"
arsip_buruk102 --archive "$TMP/arsip102.tzst.tgz"
arsip_buruk102 --archive "$TMP/arsip102.tzst.txz"
arsip_buruk102 --archive "$TMP/arsip102.tzst.tbz2"
arsip_buruk102 --archive "$TMP/arsip102.tbz2.tzst"
arsip_buruk102 --archive "$TMP/arsip102.tzst.gz"
arsip_buruk102 --archive "$TMP/arsip102.tgz.tzst"
arsip_buruk102 --archive "$TMP/arsip102.zip.tzst"
arsip_buruk102 --archive "$TMP/arsip102.txz.tzst"
arsip_buruk102 --archive "$TMP/arsip102.tar.zst.tzst"
arsip_buruk102 --archive "$TMP/arsip102.Tar.Tzst"
arsip_buruk102 --archive "$TMP/arsip102.tzst "
arsip_buruk102 --archive "$TMP/arsip102.tzst."
[ ! -e "$TMP/arsip102.tar.tzst" ] \
  || gagal "arsip bertumpuk .tar.tzst tertinggal"
# alat zstd tidak ada di PATH terkendali (cuma
# git shim --list empat format lama):
# archive_format_unsupported sebelum berkas
# tujuan dibuat, JSON archive path persis sama
# seperti kegagalan .tar.zst, tanpa jatuh
# ke format lain, .tar.gz tetap jalan
mkdir -p "$TMP/bin102-tanpa"
cp "$TMP/bin102-stub/git" "$TMP/bin102-tanpa/git"
chmod +x "$TMP/bin102-tanpa/git"
PATH="$TMP/bin102-tanpa" "$BIN" "$TMP/repo-tzst-a" \
  "$TMP/repo-tzst-b" "$TMP/hasil102-tidakdidukung" \
  --archive "$TMP/arsip102-tidakdidukung.tzst" \
  --json > "$TMP/out102tanpa.json" 2>/dev/null \
  && gagal ".tzst tanpa alat zstd harusnya gagal"
grep -q '"code":"archive_format_unsupported"' "$TMP/out102tanpa.json" \
  || gagal "tanpa alat zstd tidak berkode archive_format_unsupported"
grep -q "\"archive\":\"$TMP/arsip102-tidakdidukung.tzst\"" \
  "$TMP/out102tanpa.json" \
  || gagal "tanpa alat zstd JSON archive bukan path persis"
[ ! -e "$TMP/arsip102-tidakdidukung.tzst" ] \
  || gagal "berkas tertinggal sesudah archive_format_unsupported .tzst"
[ ! -e "$TMP/hasil102-tidakdidukung" ] \
  || gagal "output tertinggal sesudah archive_format_unsupported .tzst"
PATH="$TMP/bin102-tanpa" "$BIN" "$TMP/repo-tzst-a" "$TMP/repo-tzst-b" \
  "$TMP/hasil102-tanpa-gz" --archive "$TMP/arsip102-tanpa.tar.gz" \
  > /dev/null \
  || gagal ".tar.gz harusnya tetap jalan tanpa alat zstd"
# gagal di tengah aliran: stub zstd menulis
# parsial dan gagal, archive_failed, JSON
# archive path persis sama .tar.zst, arsip
# parsial terhapus, output bersih
mkdir -p "$TMP/bin102-gagal"
cp "$TMP/bin102-stub/git" "$TMP/bin102-gagal/git"
cat > "$TMP/bin102-gagal/zstd" <<'SHIM102'
#!/bin/sh
if [ "$1" = "--version" ]; then
  echo "zstd stub 1.0"
  exit 0
fi
printf 'parsial'
echo "shim zstd gagal di tengah" >&2
exit 1
SHIM102
chmod +x "$TMP/bin102-gagal/git" "$TMP/bin102-gagal/zstd"
PATH="$TMP/bin102-gagal:$PATH" "$BIN" "$TMP/repo-tzst-a" \
  "$TMP/repo-tzst-b" "$TMP/hasil102-gagal" \
  --archive "$TMP/arsip102-gagal.tzst" \
  --json > "$TMP/out102gagal.json" 2>/dev/null \
  && gagal ".tzst gagal tengah harusnya gagal"
grep -q '"code":"archive_failed"' "$TMP/out102gagal.json" \
  || gagal "gagal tengah .tzst tidak berkode archive_failed"
grep -q "\"archive\":\"$TMP/arsip102-gagal.tzst\"" \
  "$TMP/out102gagal.json" \
  || gagal "gagal tengah .tzst JSON archive bukan path persis"
[ ! -e "$TMP/arsip102-gagal.tzst" ] \
  || gagal "arsip parsial .tzst tertinggal sesudah archive_failed"
[ ! -e "$TMP/hasil102-gagal" ] \
  || gagal "output tertinggal sesudah archive_failed .tzst"
# permukaan lain: help, completion semua shell,
# man, README, contoh CI menyebut .tzst
"$BIN" --help > "$TMP/help102.txt" || gagal "help tzst gagal"
grep -qF '.tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' "$TMP/help102.txt" \
  || gagal "help tidak menyebut kedelapan belas akhiran"
grep -qF 'shorter .tzst alias' "$TMP/help102.txt" \
  || gagal "help tidak menyebut alias .tzst"
grep -qF 'available since 0.70.0, and older versions refuse the ending' \
  "$TMP/help102.txt" \
  || gagal "help tidak menyebut versi awal .tzst jujur"
for shell102 in zsh fish; do
  "$BIN" --completion "$shell102" > "$TMP/completion102.txt" \
    || gagal "completion $shell102 tzst gagal"
  grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' \
    "$TMP/completion102.txt" \
    || gagal "completion $shell102 tidak menyebut kedelapan belas akhiran"
done
"$BIN" --completion bash > "$TMP/completion102.bash"
grep -qF '*.[tT][zZ][sS][tT]|*.[tT][lL][zZ]|*.[tT][bB][zZ])' "$TMP/completion102.bash" \
  || gagal "completion bash tidak menyaring .tzst"
mkdir -p "$TMP/comp102"
touch "$TMP/comp102/a.tzst" "$TMP/comp102/b.TZST" \
  "$TMP/comp102/c.tar.tzst" "$TMP/comp102/d.zst"
( cd "$TMP/comp102" && bash -c '
    source "$1"
    COMP_WORDS=(hiji --archive ""); COMP_CWORD=2; _hiji
    printf "%s\n" "${COMPREPLY[@]}"
  ' _ "$TMP/completion102.bash" > "$TMP/comp102-hasil.txt" ) \
  || gagal "completion bash --archive tzst tidak jalan"
grep -qx 'a.tzst' "$TMP/comp102-hasil.txt" \
  || gagal "completion bash tidak menyarankan a.tzst"
grep -qx 'b.TZST' "$TMP/comp102-hasil.txt" \
  || gagal "completion bash tidak menyarankan b.TZST"
grep -qx 'd.zst' "$TMP/comp102-hasil.txt" \
  && gagal "completion bash menyarankan d.zst yang ditolak"
"$BIN" --completion zsh > "$TMP/completion102.zsh"
grep -qF '*.[tT][zZ][sS][tT](-.)' "$TMP/completion102.zsh" \
  || gagal "completion zsh tidak menyaring .tzst"
"$BIN" --completion fish > "$TMP/completion102.fish"
grep -qF ' .tzst ' "$TMP/completion102.fish" \
  || gagal "completion fish tidak mendaftar .tzst"
grep -qF ' .TZST' "$TMP/completion102.fish" \
  || gagal "completion fish tidak mendaftar .TZST"
"$BIN" --man > "$TMP/man102.txt" || gagal "man tzst gagal"
grep -qF '.tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' "$TMP/man102.txt" \
  || gagal "man tidak menyebut kedelapan belas akhiran arsip"
grep -q 'merged\.tzst$' "$TMP/man102.txt" \
  || gagal "man tidak memuat contoh .tzst"
grep -qF "hiji repo-a repo-b merged --archive merged.tzst --json" \
  "$AKAR/README.md" || gagal "README tidak memuat contoh --archive .tzst"
grep -qF ".tbz, in" "$AKAR/examples/ci.sh" \
  || gagal "contoh CI tidak menyebut kedelapan belas akhiran arsip"

# 103. --archive <berkas.tlz> (0.71.0, run
# 30 Des 13.01, tim Zeus+Aegir+Ra): .tlz alias
# pendek .tar.lzma yang sama persis (preseden
# .tgz/.txz/.tbz2/.tzst), akhiran kesembilan
# belas, tidak peka huruf, nama dasar wajib,
# bertumpuk invalid_archive sebelum menulis,
# format git tar.lzma lebih dulu selain itu xz
# --format=lzma jalur .tar.lzma yang ada.
mkdir -p "$TMP/repo-tlz-a" "$TMP/repo-tlz-b"
cd "$TMP/repo-tlz-a" && git init -q -b main
echo "isi tlz A" > isi.txt
git add . && git commit -qm "commit tlz a"
cd "$TMP/repo-tlz-b" && git init -q -b main
echo "isi tlz B" > isi.txt
git add . && git commit -qm "commit tlz b"
cd "$TMP"
if command -v xz > /dev/null 2>&1; then
  "$BIN" "$TMP/repo-tlz-a" "$TMP/repo-tlz-b" "$TMP/hasil103" \
    --archive "$TMP/arsip103.tlz" --json \
    > "$TMP/out103.json" \
    || gagal "gabung --archive .tlz harusnya lolos"
  grep -q "\"archive\":\"$TMP/arsip103.tlz\"" "$TMP/out103.json" \
    || gagal "json archive .tlz bukan path persis"
  [ -s "$TMP/arsip103.tlz" ] || gagal "berkas .tlz tidak jadi"
  xz --format=lzma -dc < "$TMP/arsip103.tlz" | tar -tf - | sort \
    > "$TMP/entri103.txt" \
    || gagal "xz --format=lzma -d arsip103.tlz gagal"
  grep -qx 'hasil103/repo-tlz-a/isi.txt' "$TMP/entri103.txt" \
    || gagal "entri .tlz tidak memuat isi repo A"
  grep -qx 'hasil103/repo-tlz-b/isi.txt' "$TMP/entri103.txt" \
    || gagal "entri .tlz tidak memuat isi repo B"
  "$BIN" --verify "$TMP/hasil103" "$TMP/repo-tlz-a" "$TMP/repo-tlz-b" \
    > /dev/null || gagal "verify hasil .tlz gagal"
fi
"$BIN" "$TMP/repo-tlz-a" "$TMP/repo-tlz-b" "$TMP/hasil103-dry" \
  --archive "$TMP/arsip103.TLZ" --dry-run --json \
  > "$TMP/out103dry.json" \
  || gagal "dry-run .TLZ huruf besar harusnya lolos"
[ ! -e "$TMP/arsip103.TLZ" ] || gagal "dry-run .TLZ membuat berkas"
for buruk103 in ".tlz" "..tlz" "hasil.tar.tlz" "hasil.tlz.zip" \
  "hasil.tlz.tgz" "hasil.tlz.txz" "hasil.tlz.tbz2" \
  "hasil.tlz.tzst" "hasil.tlz.gz" "hasil.tlz " "hasil.tlz."; do
  "$BIN" "$TMP/repo-tlz-a" "$TMP/repo-tlz-b" "$TMP/hasil103-buruk" \
    --archive "$TMP/$buruk103" --json \
    > "$TMP/out103buruk.json" 2>/dev/null \
    && gagal "arsip tlz tidak sah [$buruk103] harusnya gagal"
  grep -q 'invalid_archive' "$TMP/out103buruk.json" \
    || gagal "arsip tlz tidak sah [$buruk103] bukan invalid_archive"
done
[ ! -e "$TMP/hasil103-buruk" ] \
  || gagal "output tertinggal sesudah invalid_archive .tlz"
"$BIN" --help > "$TMP/help103.txt" || gagal "help tlz gagal"
grep -qF 'shorter .tlz alias' "$TMP/help103.txt" \
  || gagal "help tidak menyebut alias .tlz"
grep -qF 'available since 0.71.0, and older versions refuse the ending' \
  "$TMP/help103.txt" \
  || gagal "help tidak menyebut versi awal .tlz jujur"
"$BIN" --completion bash > "$TMP/completion103.bash"
grep -qF '*.[tT][lL][zZ]|*.[tT][bB][zZ])' "$TMP/completion103.bash" \
  || gagal "completion bash tidak menyaring .tlz"
"$BIN" --completion zsh > "$TMP/completion103.zsh"
grep -qF '*.[tT][lL][zZ](-.)' "$TMP/completion103.zsh" \
  || gagal "completion zsh tidak menyaring .tlz"
"$BIN" --completion fish > "$TMP/completion103.fish"
grep -qF ' .tlz ' "$TMP/completion103.fish" \
  || gagal "completion fish tidak mendaftar .tlz"
"$BIN" --man > "$TMP/man103.txt" || gagal "man tlz gagal"
grep -q 'merged\.tlz$' "$TMP/man103.txt" \
  || gagal "man tidak memuat contoh .tlz"
grep -qF "hiji repo-a repo-b merged --archive merged.tlz --json" \
  "$AKAR/README.md" || gagal "README tidak memuat contoh --archive .tlz"
grep -qF ".tbz, in" "$AKAR/examples/ci.sh" \
  || gagal "contoh CI tidak menyebut kesembilan belas akhiran arsip"

# 104. --archive <berkas.tbz> (0.72.0, run
# 30 Des 14.01, tim Zeus+Aegir+Ra): .tbz alias
# lama .tar.bz2 yang sama persis seperti .tbz2
# (bukan format baru), akhiran kedua puluh satu yang
# sah, tidak peka huruf besar/kecil (.TBZ/.TbZ
# diterima, path JSON persis seperti diberikan,
# label manusia tar+bzip2, .tbz2 tetap utuh dan
# tidak tertangkap sebagai .tbz plus sisa 2),
# nama dasar tidak kosong (.tbz polos, ..tbz,
# dan .bz2 saja ditolak, .hidden.tbz sah),
# bertumpuk (.tar.tbz, .tbz.zip, .tbz.tgz,
# .tbz.txz, .tbz.tbz2, .tbz.tzst, .tbz.tlz,
# .tbz.gz, .tgz.tbz, .zip.tbz, .txz.tbz,
# .tbz2.tbz, .tzst.tbz, .tlz.tbz,
# .tar.bz2.tbz) ditolak invalid_archive sebelum
# menulis di gabung dan dry-run; format git
# tar.bz2 dipakai lebih dulu bila terdaftar,
# selain itu tar yang sama dialirkan lewat bzip2
# argv dipaku persis -6 -c jalur .tar.bz2 yang
# ada, tanpa shell, env BZIP/BZIP2 dibersihkan;
# tanpa keduanya archive_format_unsupported
# sebelum berkas dibuat; gagal tengah
# archive_failed bersih. Isi entri dan awalan
# folder sama .tar.bz2/.tbz2, JSON archive
# string persis/null tanpa field format. Versi
# lama menolak akhiran ini (available since
# 0.72.0). Tanpa tahap CI tersendiri: cukup
# alias ini di matriks yang ada.
mkdir -p "$TMP/repo-tbz-a" "$TMP/repo-tbz-b"
cd "$TMP/repo-tbz-a" && git init -q -b main
echo "isi tbz A" > isi.txt
git add . && git commit -qm "commit tbz a"
cd "$TMP/repo-tbz-b" && git init -q -b main
echo "isi tbz B" > isi.txt
git add . && git commit -qm "commit tbz b"
cd "$TMP"
if command -v bzip2 > /dev/null 2>&1; then
  "$BIN" "$TMP/repo-tbz-a" "$TMP/repo-tbz-b" "$TMP/hasil104" \
    --archive "$TMP/arsip104.tbz" --json \
    > "$TMP/out104.json" \
    || gagal "gabung --archive .tbz harusnya lolos"
  grep -q "\"archive\":\"$TMP/arsip104.tbz\"" "$TMP/out104.json" \
    || gagal "json archive .tbz bukan path persis seperti diberikan"
  grep -q 'archive_format' "$TMP/out104.json" \
    && gagal "json .tbz tidak boleh punya field format arsip baru"
  [ -s "$TMP/arsip104.tbz" ] || gagal "berkas .tbz tidak jadi"
  bzip2 -dc < "$TMP/arsip104.tbz" | tar -tf - | sort \
    > "$TMP/entri104-tbz.txt" \
    || gagal "bzip2 -d arsip104.tbz gagal"
  grep -qx 'hasil104/repo-tbz-a/isi.txt' "$TMP/entri104-tbz.txt" \
    || gagal "entri .tbz tidak memuat isi repo A di bawah prefix"
  grep -qx 'hasil104/repo-tbz-b/isi.txt' "$TMP/entri104-tbz.txt" \
    || gagal "entri .tbz tidak memuat isi repo B di bawah prefix"
  tar -tjf "$TMP/arsip104.tbz" > /dev/null \
    || gagal "tar -tjf arsip104.tbz gagal"
  "$BIN" --verify "$TMP/hasil104" "$TMP/repo-tbz-a" "$TMP/repo-tbz-b" \
    > /dev/null || gagal "verify hasil .tbz gagal"
  "$BIN" "$TMP/repo-tbz-a" "$TMP/repo-tbz-b" "$TMP/hasil104-dry" \
    --archive "$TMP/arsip104.TBZ" --dry-run --json \
    > "$TMP/out104dry.json" \
    || gagal "dry-run .TBZ harusnya lolos setara .tbz"
  grep -q "\"archive\":\"$TMP/arsip104.TBZ\"" "$TMP/out104dry.json" \
    || gagal "json dry-run .TBZ bukan path persis seperti diberikan"
  [ ! -e "$TMP/arsip104.TBZ" ] \
    || gagal "dry-run .TBZ membuat berkas arsip"
  [ ! -e "$TMP/hasil104-dry" ] \
    || gagal "dry-run .TBZ membuat output"
  "$BIN" "$TMP/repo-tbz-a" "$TMP/repo-tbz-b" "$TMP/hasil104-besar" \
    --archive="$TMP/.hidden.TbZ" > "$TMP/out104besar.txt" \
    || gagal "gabung .hidden.TbZ harusnya lolos setara .tbz"
  grep -q '(tar+bzip2 pohon commit gabungan' "$TMP/out104besar.txt" \
    || gagal "ringkasan sukses .TbZ tidak menyebut tar+bzip2"
  bzip2 -dc < "$TMP/.hidden.TbZ" | tar -tf - > /dev/null \
    || gagal "bzip2 -d .hidden.TbZ gagal"
else
  echo "catatan: bzip2 asli tidak tersedia, isi .tbz dibuktikan stub terkendali"
fi
mkdir -p "$TMP/bin104-stub"
GIT_ASLI104="$(command -v git)"
cat > "$TMP/bin104-stub/git" <<SHIM104
#!/bin/sh
if [ "\$1" = archive ] && [ "\$2" = "--list" ]; then
  printf 'tar\ntgz\ntar.gz\nzip\n'
  exit 0
fi
exec "$GIT_ASLI104" "\$@"
SHIM104
cat > "$TMP/bin104-stub/bzip2" <<SHIM104
#!/usr/bin/env python3
import sys
import os
if sys.argv[1:] == ["--version"]:
    print("bzip2 stub 1.0")
    raise SystemExit(0)
with open("$TMP/bzip2-argv104.txt", "w") as berkas:
    berkas.write(" ".join(sys.argv[1:]) + "\n")
with open("$TMP/bzip2-env104.txt", "w") as berkas:
    berkas.write(os.environ.get("BZIP", "<tidak ada>") + "\n")
    berkas.write(os.environ.get("BZIP2", "<tidak ada>") + "\n")
sys.stdout.buffer.write(sys.stdin.buffer.read())
SHIM104
chmod +x "$TMP/bin104-stub/git" "$TMP/bin104-stub/bzip2"
BZIP="--opsi-suntikan" BZIP2="--opsi-suntikan" \
  PATH="$TMP/bin104-stub:$PATH" "$BIN" "$TMP/repo-tbz-a" \
  "$TMP/repo-tbz-b" "$TMP/hasil104-stub" \
  --archive "$TMP/arsip104-stub.tbz" --json \
  > "$TMP/out104stub.json" \
  || gagal ".tbz lewat stub bzip2 harusnya lolos"
[ "$(cat "$TMP/bzip2-argv104.txt")" = "-6 -c" ] \
  || gagal "argv bzip2 .tbz bukan argv dipaku jalur .tar.bz2: $(cat "$TMP/bzip2-argv104.txt")"
[ "$(cat "$TMP/bzip2-env104.txt")" = "<tidak ada>
<tidak ada>" ] \
  || gagal "BZIP/BZIP2 dari env luar tidak dibersihkan"
tar -tf "$TMP/arsip104-stub.tbz" | sort > "$TMP/entri104-stub.txt" \
  || gagal "tar lewat stub bzip2 .tbz tidak bisa didaftar"
grep -qx 'hasil104-stub/repo-tbz-a/isi.txt' "$TMP/entri104-stub.txt" \
  || gagal "entri stub .tbz tidak memuat isi repo A"
mkdir -p "$TMP/bin104-kustom"
cat > "$TMP/bin104-kustom/git" <<SHIM104
#!/bin/sh
if [ "\$1" = archive ] && [ "\$2" = "--list" ]; then
  printf 'tar\ntgz\ntar.gz\nzip\ntar.bz2\n'
  exit 0
fi
if [ "\$1" = archive ]; then
  case "\$2" in
    --format=tar.bz2)
      shift 2
      exec "$GIT_ASLI104" archive --format=tar "\$@"
      ;;
  esac
fi
exec "$GIT_ASLI104" "\$@"
SHIM104
cat > "$TMP/bin104-kustom/bzip2" <<SHIM104
#!/bin/sh
printf '%s\n' "\$*" > "$TMP/bzip2-kustom-dipanggil104.txt"
echo "stub bzip2 kustom tidak boleh dipanggil" >&2
exit 1
SHIM104
chmod +x "$TMP/bin104-kustom/git" "$TMP/bin104-kustom/bzip2"
PATH="$TMP/bin104-kustom" "$BIN" "$TMP/repo-tbz-a" \
  "$TMP/repo-tbz-b" "$TMP/hasil104-kustom" \
  --archive "$TMP/arsip104-kustom.tbz" --json \
  > "$TMP/out104kustom.json" \
  || gagal ".tbz format git kustom tar.bz2 harusnya lolos tanpa alat bzip2"
[ ! -e "$TMP/bzip2-kustom-dipanggil104.txt" ] \
  || gagal "bzip2 dipanggil padahal format git kustom tar.bz2 terdaftar"
[ -s "$TMP/arsip104-kustom.tbz" ] \
  || gagal "berkas .tbz format git kustom tidak jadi"
mkdir -p "$TMP/hasil104-buruk"
arsip_buruk104() {
  "$BIN" "$TMP/repo-tbz-a" "$TMP/repo-tbz-b" "$TMP/hasil104-buruk" \
    --json "$@" > "$TMP/out104buruk.json" 2>/dev/null \
    && gagal "arsip tbz tidak sah [$*] harusnya gagal"
  grep -q '"code":"invalid_archive"' "$TMP/out104buruk.json" \
    || gagal "arsip tbz tidak sah [$*] tidak berkode invalid_archive"
  [ -z "$(ls -A "$TMP/hasil104-buruk")" ] \
    || gagal "arsip tbz tidak sah [$*] menulis output"
  "$BIN" "$TMP/repo-tbz-a" "$TMP/repo-tbz-b" "$TMP/hasil104-buruk" \
    --dry-run --json "$@" > "$TMP/out104buruk-dry.json" 2>/dev/null \
    && gagal "dry-run arsip tbz tidak sah [$*] harusnya gagal sama"
  grep -q '"code":"invalid_archive"' "$TMP/out104buruk-dry.json" \
    || gagal "dry-run arsip tbz tidak sah [$*] tidak berkode invalid_archive"
}
arsip_buruk104 --archive "$TMP/.tbz"
arsip_buruk104 --archive "$TMP/..tbz"
arsip_buruk104 --archive "$TMP/arsip104.bz2"
arsip_buruk104 --archive "$TMP/arsip104.tar.tbz"
arsip_buruk104 --archive "$TMP/arsip104.tbz.zip"
arsip_buruk104 --archive "$TMP/arsip104.tbz.tgz"
arsip_buruk104 --archive "$TMP/arsip104.tbz.txz"
arsip_buruk104 --archive "$TMP/arsip104.tbz.tbz2"
arsip_buruk104 --archive "$TMP/arsip104.tbz.tzst"
arsip_buruk104 --archive "$TMP/arsip104.tbz.tlz"
arsip_buruk104 --archive "$TMP/arsip104.tbz.gz"
arsip_buruk104 --archive "$TMP/arsip104.tgz.tbz"
arsip_buruk104 --archive "$TMP/arsip104.zip.tbz"
arsip_buruk104 --archive "$TMP/arsip104.txz.tbz"
arsip_buruk104 --archive "$TMP/arsip104.tbz2.tbz"
arsip_buruk104 --archive "$TMP/arsip104.tzst.tbz"
arsip_buruk104 --archive "$TMP/arsip104.tlz.tbz"
arsip_buruk104 --archive "$TMP/arsip104.tar.bz2.tbz"
arsip_buruk104 --archive "$TMP/arsip104.Tar.Tbz"
arsip_buruk104 --archive "$TMP/arsip104.tbz "
arsip_buruk104 --archive "$TMP/arsip104.tbz."
[ ! -e "$TMP/arsip104.tar.tbz" ] \
  || gagal "arsip bertumpuk .tar.tbz tertinggal"
mkdir -p "$TMP/bin104-tanpa"
cp "$TMP/bin104-stub/git" "$TMP/bin104-tanpa/git"
chmod +x "$TMP/bin104-tanpa/git"
PATH="$TMP/bin104-tanpa" "$BIN" "$TMP/repo-tbz-a" \
  "$TMP/repo-tbz-b" "$TMP/hasil104-tidakdidukung" \
  --archive "$TMP/arsip104-tidakdidukung.tbz" \
  --json > "$TMP/out104tanpa.json" 2>/dev/null \
  && gagal ".tbz tanpa alat bzip2 harusnya gagal"
grep -q '"code":"archive_format_unsupported"' "$TMP/out104tanpa.json" \
  || gagal "tanpa alat bzip2 tidak berkode archive_format_unsupported"
grep -q "\"archive\":\"$TMP/arsip104-tidakdidukung.tbz\"" \
  "$TMP/out104tanpa.json" \
  || gagal "tanpa alat bzip2 JSON archive bukan path persis"
[ ! -e "$TMP/arsip104-tidakdidukung.tbz" ] \
  || gagal "berkas tertinggal sesudah archive_format_unsupported .tbz"
[ ! -e "$TMP/hasil104-tidakdidukung" ] \
  || gagal "output tertinggal sesudah archive_format_unsupported .tbz"
PATH="$TMP/bin104-tanpa" "$BIN" "$TMP/repo-tbz-a" "$TMP/repo-tbz-b" \
  "$TMP/hasil104-tanpa-gz" --archive "$TMP/arsip104-tanpa.tar.gz" \
  > /dev/null \
  || gagal ".tar.gz harusnya tetap jalan tanpa alat bzip2"
mkdir -p "$TMP/bin104-gagal"
cp "$TMP/bin104-stub/git" "$TMP/bin104-gagal/git"
cat > "$TMP/bin104-gagal/bzip2" <<'SHIM104'
#!/bin/sh
if [ "$1" = "--version" ]; then
  echo "bzip2 stub 1.0"
  exit 0
fi
printf 'parsial'
echo "shim bzip2 gagal di tengah" >&2
exit 1
SHIM104
chmod +x "$TMP/bin104-gagal/git" "$TMP/bin104-gagal/bzip2"
PATH="$TMP/bin104-gagal:$PATH" "$BIN" "$TMP/repo-tbz-a" \
  "$TMP/repo-tbz-b" "$TMP/hasil104-gagal" \
  --archive "$TMP/arsip104-gagal.tbz" \
  --json > "$TMP/out104gagal.json" 2>/dev/null \
  && gagal ".tbz gagal tengah harusnya gagal"
grep -q '"code":"archive_failed"' "$TMP/out104gagal.json" \
  || gagal "gagal tengah .tbz tidak berkode archive_failed"
grep -q "\"archive\":\"$TMP/arsip104-gagal.tbz\"" \
  "$TMP/out104gagal.json" \
  || gagal "gagal tengah .tbz JSON archive bukan path persis"
[ ! -e "$TMP/arsip104-gagal.tbz" ] \
  || gagal "arsip parsial .tbz tertinggal sesudah archive_failed"
[ ! -e "$TMP/hasil104-gagal" ] \
  || gagal "output tertinggal sesudah archive_failed .tbz"
"$BIN" --help > "$TMP/help104.txt" || gagal "help tbz gagal"
grep -qF '.tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' "$TMP/help104.txt" \
  || gagal "help tidak menyebut kedua puluh satu akhiran"
grep -qF 'older shorter .tbz alias' "$TMP/help104.txt" \
  || gagal "help tidak menyebut alias .tbz"
grep -qF 'available since 0.72.0, and older versions refuse the ending' \
  "$TMP/help104.txt" \
  || gagal "help tidak menyebut versi awal .tbz jujur"
for shell104 in zsh fish; do
  "$BIN" --completion "$shell104" > "$TMP/completion104.txt" \
    || gagal "completion $shell104 tbz gagal"
  grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' \
    "$TMP/completion104.txt" \
    || gagal "completion $shell104 tidak menyebut kedua puluh satu akhiran"
done
"$BIN" --completion bash > "$TMP/completion104.bash"
grep -qF '*.[tT][bB][zZ])' "$TMP/completion104.bash" \
  || gagal "completion bash tidak menyaring .tbz"
mkdir -p "$TMP/comp104"
touch "$TMP/comp104/a.tbz" "$TMP/comp104/b.TBZ" \
  "$TMP/comp104/c.tar.tbz" "$TMP/comp104/d.bz2" "$TMP/comp104/e.tbz2"
( cd "$TMP/comp104" && bash -c '
    source "$1"
    COMP_WORDS=(hiji --archive ""); COMP_CWORD=2; _hiji
    printf "%s\n" "${COMPREPLY[@]}"
  ' _ "$TMP/completion104.bash" > "$TMP/comp104-hasil.txt" ) \
  || gagal "completion bash --archive tbz tidak jalan"
grep -qx 'a.tbz' "$TMP/comp104-hasil.txt" \
  || gagal "completion bash tidak menyarankan a.tbz"
grep -qx 'b.TBZ' "$TMP/comp104-hasil.txt" \
  || gagal "completion bash tidak menyarankan b.TBZ"
grep -qx 'e.tbz2' "$TMP/comp104-hasil.txt" \
  || gagal "completion bash tidak menyarankan e.tbz2"
grep -qx 'd.bz2' "$TMP/comp104-hasil.txt" \
  && gagal "completion bash menyarankan d.bz2 yang ditolak"
"$BIN" --completion zsh > "$TMP/completion104.zsh"
grep -qF '*.[tT][bB][zZ](-.)' "$TMP/completion104.zsh" \
  || gagal "completion zsh tidak menyaring .tbz"
"$BIN" --completion fish > "$TMP/completion104.fish"
grep -qF ' .tbz ' "$TMP/completion104.fish" \
  || gagal "completion fish tidak mendaftar .tbz"
grep -qF ' .TBZ' "$TMP/completion104.fish" \
  || gagal "completion fish tidak mendaftar .TBZ"
"$BIN" --man > "$TMP/man104.txt" || gagal "man tbz gagal"
grep -qF '.tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' "$TMP/man104.txt" \
  || gagal "man tidak menyebut kedua puluh satu akhiran arsip"
grep -q 'merged\.tbz$' "$TMP/man104.txt" \
  || gagal "man tidak memuat contoh .tbz"
grep -qF "hiji repo-a repo-b merged --archive merged.tbz --json" \
  "$AKAR/README.md" || gagal "README tidak memuat contoh --archive .tbz"
grep -qF ".tbz, in" "$AKAR/examples/ci.sh" \
  || gagal "contoh CI tidak menyebut kedua puluh satu akhiran arsip"

# 105. --archive <berkas.tar.lrz> (0.73.0, run
# 30 Des 15.01, tim Zeus+Aegir+Ra): akhiran
# kedua puluh satu yang sah, tidak peka huruf
# besar/kecil (.TAR.LRZ/.Tar.Lrz diterima),
# nama dasar tidak kosong (.tar.lrz polos dan
# ..tar.lrz ditolak, .hidden.tar.lrz sah),
# akhiran bertumpuk (.tar.lrz.zip,
# .tar.lrz.tgz, .tar.tar.lrz, .tgz.lrz) dan
# .lrz saja ditolak invalid_archive sebelum
# menulis; format git kustom tar.lrz dipakai
# lebih dulu bila terdaftar, selain itu tar
# dialirkan lewat alat lrzip di PATH dengan
# argv dipaku persis -Q -L 6 -p 1 -, tanpa shell,
# LRZIP dipaku NOCONFIG di env, tar di
# stdin dan arsip di stdout, nama tujuan/prefix tidak
# pernah jadi argumen bebas; tanpa keduanya
# gagal archive_format_unsupported sebelum
# berkas tujuan dibuat dengan kalimat khusus
# persis, tanpa jatuh ke format lain; gagal
# di tengah aliran archive_failed tanpa arsip
# parsial/output tertinggal dan JSON
# archive:null. Isi pohon sama akhiran lain
# (prefix/export-ignore/subst/symlink/LFS
# pointer/executable/pohon kosong identik),
# JSON archive tetap string/null tanpa field
# format, penerima butuh pengekstrak
# kompatibel lrzip, byte tidak dijanjikan
# identik antarversi alat. Alat lrzip asli
# tidak ada di VM run ini, jadi kontrak proses
# dibuktikan stub terkendali yang mencatat
# argv dan menangkap stdin; isi lrzip asli
# hanya dibuktikan bila alat asli memang ada
# di mesin yang menjalankan tes.
mkdir -p "$TMP/repo-lrz-a/sub" "$TMP/repo-lrz-b"
cd "$TMP/repo-lrz-a" && git init -q -b main
printf 'rahasia export-ignore\nversi.txt export-subst\n' > .gitattributes
echo "isi lrz A" > isi.txt
echo "bersarang lrz A" > sub/bersarang.txt
echo "jangan ikut arsip lrz" > rahasia
printf 'commit $Format:%%H$\n' > versi.txt
printf '#!/bin/sh\necho jalan\n' > jalan.sh && chmod +x jalan.sh
ln -s isi.txt tautan
printf 'version https://git-lfs.github.com/spec/v1\noid sha256:0000000000000000000000000000000000000000000000000000000000000000\nsize 123\n' > besar.bin
git add . && git commit -qm "commit lrz a"
cd "$TMP/repo-lrz-b" && git init -q -b main
echo "isi lrz B" > isi.txt
git add . && git commit -qm "commit lrz b"
cd "$TMP"
if command -v lrzip > /dev/null 2>&1; then
  # sukses .tar.lrz asli: JSON path persis
  # tanpa field format, berkas jadi dan bisa
  # didaftar alatnya
  "$BIN" "$TMP/repo-lrz-a" "$TMP/repo-lrz-b" "$TMP/hasil-lrz105" \
    --archive "$TMP/arsip105.tar.lrz" --stat --json \
    > "$TMP/out105.json" \
    || gagal "gabung --archive .tar.lrz harusnya lolos"
  grep -q "\"archive\":\"$TMP/arsip105.tar.lrz\"" "$TMP/out105.json" \
    || gagal "json archive .tar.lrz bukan path persis seperti diberikan"
  grep -q 'archive_format' "$TMP/out105.json" \
    && gagal "json .tar.lrz tidak boleh punya field format arsip baru"
  [ -s "$TMP/arsip105.tar.lrz" ] || gagal "berkas .tar.lrz tidak jadi"
  LRZIP=NOCONFIG lrzip -d -Q -o - "$TMP/arsip105.tar.lrz" | tar -tf - > /dev/null \
    || gagal "lrzip -d arsip105.tar.lrz gagal"
else
  echo "catatan: lrzip asli tidak tersedia, isi .tar.lrz dibuktikan stub terkendali"
fi
# stub terkendali: git shim --list cuma empat
# format lama, stub lrzip mencatat argv,
# menangkap stdin ke berkas tangkapan, dan
# meneruskan stdin apa adanya ke stdout, jadi
# berkas tujuan adalah tar polos yang bisa
# diperiksa dan kontrak prosesnya terbukti
# persis
mkdir -p "$TMP/bin105-stub"
GIT_ASLI105="$(command -v git)"
cat > "$TMP/bin105-stub/git" <<SHIM105
#!/bin/sh
if [ "\$1" = archive ] && [ "\$2" = "--list" ]; then
  printf 'tar\ntgz\ntar.gz\nzip\n'
  exit 0
fi
exec "$GIT_ASLI105" "\$@"
SHIM105
cat > "$TMP/bin105-stub/lrzip" <<SHIM105
#!/usr/bin/env python3
import sys
import os
with open("$TMP/lrz-argv105.txt", "w") as berkas:
    berkas.write(" ".join(sys.argv[1:]) + "\n")
with open("$TMP/lrz-env105.txt", "w") as berkas:
    berkas.write(os.environ.get("LRZIP", "<tidak ada>") + "\n")
data = sys.stdin.buffer.read()
with open("$TMP/lrz-stdin105.tar", "wb") as berkas:
    berkas.write(data)
sys.stdout.buffer.write(data)
SHIM105
chmod +x "$TMP/bin105-stub/git" "$TMP/bin105-stub/lrzip"
LRZIP="--opsi-suntikan" PATH="$TMP/bin105-stub:$PATH" "$BIN" "$TMP/repo-lrz-a" \
  "$TMP/repo-lrz-b" "$TMP/hasil105-stub" \
  --archive "$TMP/arsip105-stub.tar.lrz" --stat --json \
  > "$TMP/out105stub.json" \
  || gagal ".tar.lrz lewat stub lrzip harusnya lolos"
[ "$(cat "$TMP/lrz-argv105.txt")" = "-Q -L 6 -p 1 -" ] \
  || gagal "argv lrzip bukan argv dipaku: $(cat "$TMP/lrz-argv105.txt")"
[ "$(cat "$TMP/lrz-env105.txt")" = "NOCONFIG" ] \
  || gagal "LRZIP dari env luar tidak dipaku NOCONFIG: $(cat "$TMP/lrz-env105.txt")"
cmp -s "$TMP/lrz-stdin105.tar" "$TMP/arsip105-stub.tar.lrz" \
  || gagal "stdin stub lrzip tidak sama keluaran berkas tujuan"
grep -q "\"archive\":\"$TMP/arsip105-stub.tar.lrz\"" \
  "$TMP/out105stub.json" \
  || gagal "json archive stub .tar.lrz bukan path persis"
grep -q 'archive_format' "$TMP/out105stub.json" \
  && gagal "json stub .tar.lrz punya field format arsip baru"
OID105S="$(git -C "$TMP/hasil105-stub" rev-parse HEAD)"
python3 - "$TMP/arsip105-stub.tar.lrz" "$OID105S" <<'PY105' \
  || gagal "isi tar lewat stub lrzip tidak cocok"
import sys, tarfile
tf = tarfile.open(sys.argv[1], "r:")
anggota = tf.getmembers()
nama = [m.name for m in anggota]
assert all(n == "hasil105-stub" or n.startswith("hasil105-stub/")
           for n in nama), nama
assert not any("rahasia" in n or ".git/" in n for n in nama), nama
isi = {m.name: tf.extractfile(m).read()
       for m in anggota if m.isfile()}
assert isi["hasil105-stub/repo-lrz-a/isi.txt"] == b"isi lrz A\n"
assert isi["hasil105-stub/repo-lrz-b/isi.txt"] == b"isi lrz B\n"
assert isi["hasil105-stub/repo-lrz-a/versi.txt"] == \
    ("commit " + sys.argv[2] + "\n").encode()
assert isi["hasil105-stub/repo-lrz-a/besar.bin"].startswith(
    b"version https://git-lfs.github.com/spec/v1\n")
tautan = tf.getmember("hasil105-stub/repo-lrz-a/tautan")
assert tautan.issym() and tautan.linkname == "isi.txt", tautan
jalan = tf.getmember("hasil105-stub/repo-lrz-a/jalan.sh")
assert jalan.mode & 0o111, "bit executable hilang"
PY105
# ringkasan teks mencatat alat yang dipakai
PATH="$TMP/bin105-stub:$PATH" "$BIN" "$TMP/repo-lrz-a" \
  "$TMP/repo-lrz-b" "$TMP/hasil105-catat" \
  --archive "$TMP/arsip105-catat.tar.lrz" > "$TMP/out105catat.txt" \
  || gagal "gabung .tar.lrz catat alat harusnya lolos"
grep -q 'ditulis lewat lrzip' "$TMP/out105catat.txt" \
  || gagal "ringkasan .tar.lrz tidak mencatat alat lrzip yang dipakai"
grep -q '(tar+lrzip pohon commit gabungan' "$TMP/out105catat.txt" \
  || gagal "ringkasan .tar.lrz tidak menyebut tar+lrzip"
# format git kustom tar.lrz terdaftar dipakai
# lebih dulu: git shim mendaftar tar.lrz dan
# melayani --format=tar.lrz sebagai tar polos,
# stub lrzip di PATH yang sama gagal bila
# dipanggil; gabung harus lolos tanpa alat
mkdir -p "$TMP/bin105-kustom"
cat > "$TMP/bin105-kustom/git" <<SHIM105
#!/bin/sh
if [ "\$1" = archive ] && [ "\$2" = "--list" ]; then
  printf 'tar\ntgz\ntar.gz\nzip\ntar.lrz\n'
  exit 0
fi
if [ "\$1" = archive ]; then
  case "\$2" in
    --format=tar.lrz)
      shift 2
      exec "$GIT_ASLI105" archive --format=tar "\$@"
      ;;
  esac
fi
exec "$GIT_ASLI105" "\$@"
SHIM105
cat > "$TMP/bin105-kustom/lrzip" <<SHIM105
#!/bin/sh
printf '%s\n' "\$*" > "$TMP/lz-kustom-dipanggil105.txt"
echo "stub lrzip kustom tidak boleh dipanggil" >&2
exit 1
SHIM105
chmod +x "$TMP/bin105-kustom/git" "$TMP/bin105-kustom/lrzip"
PATH="$TMP/bin105-kustom" "$BIN" "$TMP/repo-lrz-a" \
  "$TMP/repo-lrz-b" "$TMP/hasil105-kustom" \
  --archive "$TMP/arsip105-kustom.tar.lrz" --json \
  > "$TMP/out105kustom.json" \
  || gagal ".tar.lrz format git kustom harusnya lolos tanpa alat lrzip"
[ ! -e "$TMP/lz-kustom-dipanggil105.txt" ] \
  || gagal "lrzip dipanggil padahal format git kustom tar.lrz terdaftar"
[ -s "$TMP/arsip105-kustom.tar.lrz" ] \
  || gagal "berkas .tar.lrz format git kustom tidak jadi"
python3 - "$TMP/arsip105-kustom.tar.lrz" <<'PY105' \
  || gagal "isi tar format git kustom tar.lrz tidak cocok"
import sys, tarfile
tf = tarfile.open(sys.argv[1], "r:")
nama = [m.name for m in tf.getmembers()]
assert all(n == "hasil105-kustom" or n.startswith("hasil105-kustom/")
           for n in nama), nama
assert not any("rahasia" in n or ".git/" in n for n in nama), nama
PY105
# kapitalisasi .TAR.LRZ/.Tar.Lrz setara
# .tar.lrz: JSON path persis, label ringkasan
# tar+lrzip
PATH="$TMP/bin105-stub:$PATH" "$BIN" "$TMP/repo-lrz-a" \
  "$TMP/repo-lrz-b" "$TMP/hasil105-besar" \
  --archive="$TMP/arsip105.TAR.LRZ" --json \
  > "$TMP/out105besar.json" \
  || gagal "gabung .TAR.LRZ harusnya lolos setara .tar.lrz"
grep -q "\"archive\":\"$TMP/arsip105.TAR.LRZ\"" \
  "$TMP/out105besar.json" \
  || gagal "json archive .TAR.LRZ bukan path persis seperti diberikan"
PATH="$TMP/bin105-stub:$PATH" "$BIN" "$TMP/repo-lrz-a" \
  "$TMP/repo-lrz-b" "$TMP/hasil105-label" \
  --archive "$TMP/arsip105-label.Tar.Lrz" > "$TMP/out105label.txt" \
  || gagal "gabung .Tar.Lrz label harusnya lolos"
grep -q '(tar+lrzip pohon commit gabungan' "$TMP/out105label.txt" \
  || gagal "ringkasan sukses .Tar.Lrz tidak menyebut tar+lrzip"
# nama tersembunyi .hidden.tar.lrz sah, nama
# diawali strip dan berisi metakarakter shell
# sah karena tidak pernah jadi argumen alat
# maupun shell, argv stub tetap argv dipaku
PATH="$TMP/bin105-stub:$PATH" "$BIN" "$TMP/repo-lrz-a" \
  "$TMP/repo-lrz-b" "$TMP/hasil105-hidden" \
  --archive "$TMP/.hidden.tar.lrz" > /dev/null \
  || gagal "gabung .hidden.tar.lrz harusnya lolos"
[ -f "$TMP/.hidden.tar.lrz" ] \
  || gagal "berkas .hidden.tar.lrz tidak jadi"
PATH="$TMP/bin105-stub:$PATH" "$BIN" "$TMP/repo-lrz-a" \
  "$TMP/repo-lrz-b" "$TMP/hasil105-strip" \
  --archive "$TMP/-o -p rahasia.tar.lrz" > /dev/null \
  || gagal "gabung .tar.lrz nama diawali strip harusnya lolos"
[ -f "$TMP/-o -p rahasia.tar.lrz" ] \
  || gagal "berkas .tar.lrz nama diawali strip tidak jadi"
PATH="$TMP/bin105-stub:$PATH" "$BIN" "$TMP/repo-lrz-a" \
  "$TMP/repo-lrz-b" "$TMP/hasil105-shell" \
  --archive "$TMP/arsip105 \$(touch pwn105).tar.lrz" > /dev/null \
  || gagal "gabung .tar.lrz nama metakarakter harusnya lolos"
[ -f "$TMP/arsip105 \$(touch pwn105).tar.lrz" ] \
  || gagal "berkas .tar.lrz nama metakarakter tidak jadi"
[ ! -e "$TMP/pwn105" ] && [ ! -e ./pwn105 ] \
  || gagal "nama berkas .tar.lrz dieksekusi shell"
[ "$(cat "$TMP/lrz-argv105.txt")" = "-Q -L 6 -p 1 -" ] \
  || gagal "argv lrzip nama strip/metakarakter bukan argv dipaku"
# prefix berisi strip dan spasi tidak jadi
# opsi alat: entri tar di bawah prefix itu
PATH="$TMP/bin105-stub:$PATH" "$BIN" "$TMP/repo-lrz-a" \
  "$TMP/repo-lrz-b" "$TMP/hasil105-prefix" \
  --archive "$TMP/arsip105-prefix.tar.lrz" \
  --archive-prefix "-rilis v1" > /dev/null \
  || gagal "gabung .tar.lrz prefix strip/spasi harusnya lolos"
python3 - "$TMP/arsip105-prefix.tar.lrz" <<'PY105' \
  || gagal "prefix strip/spasi .tar.lrz tidak diterapkan sekali"
import sys, tarfile
tf = tarfile.open(sys.argv[1], "r:")
nama = [m.name for m in tf.getmembers()]
assert nama and all(n == "-rilis v1" or n.startswith("-rilis v1/")
                    for n in nama), nama
PY105
# pohon kosong tetap arsip sah berisi prefix
# saja, lewat stub yang sama
for r105 in kosong105-a kosong105-b; do
  git init -q -b main "$TMP/repo-$r105"
  git -C "$TMP/repo-$r105" commit -q --allow-empty -m "kosong $r105"
done
PATH="$TMP/bin105-stub:$PATH" "$BIN" "$TMP/repo-kosong105-a" \
  "$TMP/repo-kosong105-b" "$TMP/hasil105-kosong" \
  --archive "$TMP/arsip105-kosong.tar.lrz" --json \
  > "$TMP/out105kosong.json" \
  || gagal "gabung pohon kosong .tar.lrz harusnya lolos"
python3 - "$TMP/arsip105-kosong.tar.lrz" <<'PY105' \
  || gagal "tar.lrz pohon kosong harusnya hanya entri prefix"
import sys, tarfile
tf = tarfile.open(sys.argv[1], "r:")
anggota = tf.getmembers()
assert all(m.name in ("hasil105-kosong", "hasil105-kosong/")
           for m in anggota), [m.name for m in anggota]
assert not any(m.isfile() for m in anggota)
PY105
# dry-run: path + label kanonis + prefix final,
# tidak membuat berkas maupun output
PATH="$TMP/bin105-stub:$PATH" "$BIN" "$TMP/repo-lrz-a" \
  "$TMP/repo-lrz-b" "$TMP/hasil105-dry" \
  --archive "$TMP/arsip105-dry.tar.LRZ" --archive-prefix rilis/v1 \
  --dry-run > "$TMP/out105dry.txt" \
  || gagal "dry-run .tar.LRZ harusnya lolos"
grep -q "archive: $TMP/arsip105-dry.tar.LRZ" "$TMP/out105dry.txt" \
  || gagal "dry-run .tar.LRZ tidak menyebut path persis"
grep -q '(tar+lrzip pohon commit gabungan' "$TMP/out105dry.txt" \
  || gagal "dry-run .tar.LRZ tidak menyebut tar+lrzip"
grep -q 'awalan folder rilis/v1/' "$TMP/out105dry.txt" \
  || gagal "dry-run .tar.LRZ tidak menyebut prefix final"
[ ! -e "$TMP/arsip105-dry.tar.LRZ" ] || gagal "dry-run .tar.LRZ membuat berkas"
[ ! -e "$TMP/hasil105-dry" ] || gagal "dry-run .tar.LRZ membuat output"
# invalid sama di gabung dan dry-run: nama
# dasar kosong/cuma titik, .lrz saja,
# bertumpuk (.tar.lrz.zip/.tar.lrz.tgz/
# .tar.tar.lrz/.tgz.lrz), ekor titik/spasi,
# tujuan sudah ada/di dalam output; semua
# invalid_archive sebelum menulis
echo "sudah ada lz" > "$TMP/arsip105-sudah-ada.tar.lrz"
mkdir -p "$TMP/hasil105-buruk"
arsip_buruk105() {
  "$BIN" "$TMP/repo-lrz-a" "$TMP/repo-lrz-b" "$TMP/hasil105-buruk" \
    --json "$@" > "$TMP/out105buruk.json" 2>/dev/null \
    && gagal "arsip lrz tidak sah [$*] harusnya gagal"
  grep -q '"code":"invalid_archive"' "$TMP/out105buruk.json" \
    || gagal "arsip lrz tidak sah [$*] tidak berkode invalid_archive"
  [ -z "$(ls -A "$TMP/hasil105-buruk")" ] \
    || gagal "arsip lrz tidak sah [$*] menulis output"
  "$BIN" "$TMP/repo-lrz-a" "$TMP/repo-lrz-b" "$TMP/hasil105-buruk" \
    --dry-run --json "$@" > "$TMP/out105buruk-dry.json" 2>/dev/null \
    && gagal "dry-run arsip lrz tidak sah [$*] harusnya gagal sama"
  grep -q '"code":"invalid_archive"' "$TMP/out105buruk-dry.json" \
    || gagal "dry-run arsip lrz tidak sah [$*] tidak berkode invalid_archive"
}
arsip_buruk105 --archive "$TMP/.tar.lrz"
arsip_buruk105 --archive "$TMP/..tar.lrz"
arsip_buruk105 --archive "$TMP/arsip105.lrz"
arsip_buruk105 --archive "$TMP/arsip105.tar.lrz.zip"
arsip_buruk105 --archive "$TMP/arsip105.tar.lrz.tgz"
arsip_buruk105 --archive "$TMP/arsip105.tar.tar.lrz"
arsip_buruk105 --archive "$TMP/arsip105.tgz.lrz"
arsip_buruk105 --archive "$TMP/arsip105.tar.lrz.gz"
arsip_buruk105 --archive "$TMP/arsip105.tar.lrz.backup"
arsip_buruk105 --archive "$TMP/arsip105.Tar.Lrz.Zip"
arsip_buruk105 --archive "$TMP/arsip105.tar.lzo.lrz"
arsip_buruk105 --archive "$TMP/arsip105.tar.lrz.lzo"
arsip_buruk105 --archive "$TMP/arsip105.tar.lrzz"
arsip_buruk105 --archive "$TMP/arsip105.tar.lrz "
arsip_buruk105 --archive "$TMP/arsip105.tar.lrz."
arsip_buruk105 --archive "$TMP/arsip105-sudah-ada.tar.lrz"
arsip_buruk105 --archive "$TMP/hasil105-buruk/arsip.tar.lrz"
[ "$(cat "$TMP/arsip105-sudah-ada.tar.lrz")" = "sudah ada lz" ] \
  || gagal "tujuan .tar.lrz yang sudah ada berubah"
[ ! -e "$TMP/arsip105.tar.lrz.zip" ] \
  || gagal "arsip bertumpuk .tar.lrz.zip tertinggal"
# bareng --verify ditolak, tidak membuat berkas
"$BIN" "$TMP/repo-lrz-a" "$TMP/repo-lrz-b" "$TMP/hasil105-verify" \
  > /dev/null || gagal "gabung polos buat verify lz harusnya lolos"
"$BIN" --verify "$TMP/hasil105-verify" \
  "$TMP/repo-lrz-a" "$TMP/repo-lrz-b" \
  --archive "$TMP/arsip105-verify.tar.LRZ" --json \
  > "$TMP/out105verify.json" 2>/dev/null \
  && gagal "--verify --archive .tar.LRZ harusnya ditolak"
grep -q '"code":"invalid_archive"' "$TMP/out105verify.json" \
  || gagal "--verify --archive .tar.LRZ tidak berkode invalid_archive"
[ ! -e "$TMP/arsip105-verify.tar.LRZ" ] \
  || gagal "--verify --archive .tar.LRZ membuat berkas"
# alat lrzip tidak ada di PATH terkendali (cuma
# git shim --list empat format lama):
# archive_format_unsupported kalimat khusus
# persis sebelum berkas tujuan dibuat, JSON
# archive:null, tanpa jatuh ke format lain,
# .tar.gz tetap jalan di PATH sama; dry-run
# ikut menolak sama tanpa membuat apa pun
mkdir -p "$TMP/bin105-tanpa"
cp "$TMP/bin105-stub/git" "$TMP/bin105-tanpa/git"
chmod +x "$TMP/bin105-tanpa/git"
PATH="$TMP/bin105-tanpa" "$BIN" "$TMP/repo-lrz-a" \
  "$TMP/repo-lrz-b" "$TMP/hasil105-tidakdidukung" \
  --archive "$TMP/arsip105-tidakdidukung.tar.lrz" \
  --json > "$TMP/out105tanpa.json" 2>/dev/null \
  && gagal ".tar.lrz tanpa alat lrzip harusnya gagal"
grep -q '"code":"archive_format_unsupported"' "$TMP/out105tanpa.json" \
  || gagal "tanpa alat lrzip tidak berkode archive_format_unsupported"
grep -qF 'format .tar.lrz tidak didukung Git setempat dan executable lrzip tidak ditemukan di PATH; tidak ada berkas yang dibuat. Pasang alat itu atau pilih akhiran arsip lain.' \
  "$TMP/out105tanpa.json" \
  || gagal "tanpa alat lrzip pesan bukan kalimat khusus persis"
grep -q '"archive":null' "$TMP/out105tanpa.json" \
  || gagal "tanpa alat lrzip JSON archive bukan null"
[ ! -e "$TMP/arsip105-tidakdidukung.tar.lrz" ] \
  || gagal "berkas tertinggal sesudah archive_format_unsupported .tar.lrz"
[ ! -e "$TMP/hasil105-tidakdidukung" ] \
  || gagal "output tertinggal sesudah archive_format_unsupported .tar.lrz"
PATH="$TMP/bin105-tanpa" "$BIN" "$TMP/repo-lrz-a" \
  "$TMP/repo-lrz-b" "$TMP/hasil105-tidakdidukung-dry" \
  --archive "$TMP/arsip105-tidakdidukung-dry.TAR.LRZ" \
  --dry-run --json > "$TMP/out105tanpa-dry.json" 2>/dev/null \
  && gagal "dry-run .TAR.LRZ tanpa alat lrzip harusnya gagal"
grep -q '"code":"archive_format_unsupported"' "$TMP/out105tanpa-dry.json" \
  || gagal "dry-run tanpa alat lrzip tidak berkode archive_format_unsupported"
grep -qF 'format .tar.lrz tidak didukung Git setempat' \
  "$TMP/out105tanpa-dry.json" \
  || gagal "dry-run tanpa alat lrzip pesan akhiran tidak dinormalkan"
[ ! -e "$TMP/arsip105-tidakdidukung-dry.TAR.LRZ" ] \
  || gagal "dry-run tanpa alat lrzip membuat berkas"
[ ! -e "$TMP/hasil105-tidakdidukung-dry" ] \
  || gagal "dry-run tanpa alat lrzip membuat output"
PATH="$TMP/bin105-tanpa" "$BIN" "$TMP/repo-lrz-a" "$TMP/repo-lrz-b" \
  "$TMP/hasil105-tanpa-gz" --archive "$TMP/arsip105-tanpa.tar.gz" \
  > /dev/null \
  || gagal ".tar.gz harusnya tetap jalan tanpa alat lrzip"
[ -f "$TMP/arsip105-tanpa.tar.gz" ] \
  || gagal "berkas .tar.gz pembanding tanpa alat lrzip tidak jadi"
# gagal di tengah aliran: stub lrzip menulis
# parsial dan gagal, archive_failed, JSON
# archive:null, pesan menyebut alat dan status
# keluarnya, arsip parsial terhapus, output
# bersih
mkdir -p "$TMP/bin105-gagal"
cp "$TMP/bin105-stub/git" "$TMP/bin105-gagal/git"
cat > "$TMP/bin105-gagal/lrzip" <<'SHIM105'
#!/bin/sh
printf 'parsial'
echo "shim lrzip gagal di tengah" >&2
exit 1
SHIM105
chmod +x "$TMP/bin105-gagal/git" "$TMP/bin105-gagal/lrzip"
PATH="$TMP/bin105-gagal:$PATH" "$BIN" "$TMP/repo-lrz-a" \
  "$TMP/repo-lrz-b" "$TMP/hasil105-gagal" \
  --archive "$TMP/arsip105-gagal.tar.lrz" \
  --json > "$TMP/out105gagal.json" 2>/dev/null \
  && gagal ".tar.lrz gagal tengah harusnya gagal"
grep -q '"code":"archive_failed"' "$TMP/out105gagal.json" \
  || gagal "gagal tengah .tar.lrz tidak berkode archive_failed"
grep -q '"archive":null' "$TMP/out105gagal.json" \
  || gagal "gagal tengah .tar.lrz JSON archive bukan null"
grep -q 'alat lrzip berakhir dengan exit status: 1' "$TMP/out105gagal.json" \
  || gagal "gagal tengah .tar.lrz tidak menyebut alat dan statusnya"
[ ! -e "$TMP/arsip105-gagal.tar.lrz" ] \
  || gagal "arsip .tar.lrz parsial tertinggal sesudah archive_failed"
[ ! -e "$TMP/hasil105-gagal" ] \
  || gagal "output tertinggal sesudah archive_failed .tar.lrz"
# tar di hulu gagal sementara stub lrzip selesai
# bersih: hasil tetap dibuang archive_failed,
# bukan diterima karena ujung aliran sukses
mkdir -p "$TMP/bin105-hulu"
cat > "$TMP/bin105-hulu/git" <<SHIM105
#!/bin/sh
if [ "\$1" = archive ] && [ "\$2" = "--list" ]; then
  printf 'tar\ntgz\ntar.gz\nzip\n'
  exit 0
fi
if [ "\$1" = archive ] && [ "\$2" = "--format=tar" ]; then
  printf 'tar parsial dari hulu'
  echo "shim git archive gagal di hulu" >&2
  exit 1
fi
exec "$GIT_ASLI105" "\$@"
SHIM105
cp "$TMP/bin105-stub/lrzip" "$TMP/bin105-hulu/lrzip"
chmod +x "$TMP/bin105-hulu/git" "$TMP/bin105-hulu/lrzip"
PATH="$TMP/bin105-hulu:$PATH" "$BIN" "$TMP/repo-lrz-a" \
  "$TMP/repo-lrz-b" "$TMP/hasil105-hulu" \
  --archive "$TMP/arsip105-hulu.tar.lrz" \
  --json > "$TMP/out105hulu.json" 2>/dev/null \
  && gagal ".tar.lrz tar hulu gagal harusnya gagal"
grep -q '"code":"archive_failed"' "$TMP/out105hulu.json" \
  || gagal "tar hulu gagal .tar.lrz tidak berkode archive_failed"
grep -q '"archive":null' "$TMP/out105hulu.json" \
  || gagal "tar hulu gagal .tar.lrz JSON archive bukan null"
[ ! -e "$TMP/arsip105-hulu.tar.lrz" ] \
  || gagal "arsip .tar.lrz tertinggal sesudah tar hulu gagal"
[ ! -e "$TMP/hasil105-hulu" ] \
  || gagal "output tertinggal sesudah tar hulu gagal .tar.lrz"
# paritas permukaan: help, completion, man,
# README, contoh CI menyebut kedua puluh satu
# akhiran serentak, tanpa daftar lama
# tertinggal
"$BIN" --help > "$TMP/help105.txt" || gagal "help lz gagal"
grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' \
  "$TMP/help105.txt" \
  || gagal "help tidak menyebut kedua puluh satu akhiran arsip"
grep -qF 'archive_format_unsupported' "$TMP/help105.txt" \
  || gagal "help lrzip tidak menyebut archive_format_unsupported"
grep -qF -- '-Q -L 6 -p 1 -' "$TMP/help105.txt" \
  || gagal "help lrzip tidak menyebut argv alat dipaku"
for shell105 in zsh fish; do
  "$BIN" --completion "$shell105" > "$TMP/completion105.txt" \
    || gagal "completion $shell105 lrzip gagal"
  grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' \
    "$TMP/completion105.txt" \
    || gagal "completion $shell105 tidak menyebut kedua puluh satu akhiran"
done
"$BIN" --completion bash > "$TMP/completion105.bash"
grep -qF '*.[tT][aA][rR]|*.[tT][aA][rR].[gG][zZ]|*.[tT][gG][zZ]|*.[zZ][iI][pP]|*.[tT][aA][rR].[xX][zZ]|*.[tT][aA][rR].[zZ][sS][tT]|*.[tT][aA][rR].[bB][zZ]2|*.[tT][aA][rR].[lL][zZ]4|*.[tT][aA][rR].[bB][rR]|*.[tT][aA][rR].[lL][zZ][mM][aA]|*.[tT][aA][rR].7[zZ]|*.[tT][aA][rR].[zZ][pP][aA][qQ]|*.[tT][aA][rR].[rR][zZ]|*.[tT][aA][rR].[lL][zZ][oO]|*.[tT][aA][rR].[lL][zZ]|*.[tT][aA][rR].[lL][rR][zZ]|*.[tT][xX][zZ]' \
  "$TMP/completion105.bash" \
  || gagal "completion bash tidak menyaring .tar.lrz"
mkdir -p "$TMP/comp105"
touch "$TMP/comp105/a.tar" "$TMP/comp105/b.tar.gz" \
  "$TMP/comp105/c.tgz" "$TMP/comp105/d.zip" \
  "$TMP/comp105/e.tar.xz" "$TMP/comp105/f.tar.zst" \
  "$TMP/comp105/g.tar.bz2" "$TMP/comp105/h.tar.LZ4" \
  "$TMP/comp105/i.tar.LZMA" "$TMP/comp105/j.tar.7Z" \
  "$TMP/comp105/k.tar.LRZ" "$TMP/comp105/l.lrz" \
  "$TMP/comp105/m.tar.RZ" "$TMP/comp105/o.tar.LZO"
( cd "$TMP/comp105" && bash -c '
    source "$1"
    COMP_WORDS=(hiji --archive ""); COMP_CWORD=2; _hiji
    printf "%s\n" "${COMPREPLY[@]}"
  ' _ "$TMP/completion105.bash" > "$TMP/comp105-hasil.txt" ) \
  || gagal "completion bash --archive lrzip tidak jalan"
for berkas105 in a.tar b.tar.gz c.tgz d.zip e.tar.xz f.tar.zst g.tar.bz2 h.tar.LZ4 i.tar.LZMA j.tar.7Z k.tar.LRZ m.tar.RZ o.tar.LZO; do
  grep -qx "$berkas105" "$TMP/comp105-hasil.txt" \
    || gagal "completion bash tidak menyarankan $berkas105"
done
grep -qx 'l.lrz' "$TMP/comp105-hasil.txt" \
  && gagal "completion bash menyarankan l.lrz yang ditolak"
"$BIN" --completion zsh > "$TMP/completion105.zsh"
grep -qF '_files -g "*.[tT][aA][rR](-.) *.[tT][aA][rR].[gG][zZ](-.) *.[tT][gG][zZ](-.) *.[zZ][iI][pP](-.) *.[tT][aA][rR].[xX][zZ](-.) *.[tT][aA][rR].[zZ][sS][tT](-.) *.[tT][aA][rR].[bB][zZ]2(-.) *.[tT][aA][rR].[lL][zZ]4(-.) *.[tT][aA][rR].[bB][rR](-.) *.[tT][aA][rR].[lL][zZ][mM][aA](-.) *.[tT][aA][rR].7[zZ](-.) *.[tT][aA][rR].[zZ][pP][aA][qQ](-.) *.[tT][aA][rR].[rR][zZ](-.) *.[tT][aA][rR].[lL][zZ][oO](-.) *.[tT][aA][rR].[lL][zZ](-.) *.[tT][aA][rR].[lL][rR][zZ](-.) *.[tT][xX][zZ](-.) *.[tT][bB][zZ]2(-.) *.[tT][zZ][sS][tT](-.) *.[tT][lL][zZ](-.) *.[tT][bB][zZ](-.)"' \
  "$TMP/completion105.zsh" \
  || gagal "completion zsh tidak menyaring .tar.lrz"
"$BIN" --completion fish > "$TMP/completion105.fish"
grep -qF '__fish_complete_suffix .tar' "$TMP/completion105.fish" \
  || gagal "completion fish tidak menyaring akhiran arsip"
grep -qF ' .tar.lrz ' "$TMP/completion105.fish" \
  || gagal "completion fish tidak mendaftar .tar.lrz"
grep -qF ' .TAR.LRZ' "$TMP/completion105.fish" \
  || gagal "completion fish tidak mendaftar .TAR.LRZ"
"$BIN" --man > "$TMP/man105.txt" || gagal "man lrzip gagal"
grep -qF '.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz' \
  "$TMP/man105.txt" \
  || gagal "man tidak menyebut kedua puluh satu akhiran arsip"
grep -q 'merged\.tar\.lrz$' "$TMP/man105.txt" \
  || gagal "man tidak memuat contoh .tar.lrz"
grep -qF "hiji repo-a repo-b merged --archive merged.tar.lrz --json" \
  "$AKAR/README.md" || gagal "README tidak memuat contoh --archive .tar.lrz"
grep -qF ".tbz, in" "$AKAR/examples/ci.sh" \
  || gagal "contoh CI tidak menyebut kedua puluh satu akhiran arsip"
grep -qF "archive-lrz" "$AKAR/examples/ci.sh" \
  || gagal "contoh CI tidak punya tahap archive-lrz .tar.lrz"

[ "$("$BIN" --version)" = "hiji 0.87.0" ] || gagal "version bukan hiji 0.87.0"
cd "$TMP"


# 106. --archive-sha256 pendamping sha256sum
# (0.74.0, run 30 Des 17.01, tim Zeus+Aegir+Ra):
# flag tanpa nilai cuma sah bareng --archive,
# sekali saja, bukan --verify; pendamping
# <arsip>.sha256 satu baris format sha256sum
# standar "<hex>  <nama berkas saja>" yang lolos
# sha256sum -c dari folder arsip dan gagal sesudah
# arsip diubah; tujuan pendamping yang sudah ada
# (berkas/symlink putus/folder) dan tabrakan
# bundle ditolak invalid_archive_sha256 sebelum
# menulis; dry-run cuma rencana; JSON
# archive_sha256 path turunan persis atau null
# (verify selalu null).
mkdir -p "$TMP/sha106"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil106" \
  --archive "$TMP/sha106/hasil106.tar" --archive-sha256 --json \
  > "$TMP/out106.json" || gagal "gabung --archive-sha256 gagal"
[ -s "$TMP/sha106/hasil106.tar" ] || gagal "arsip 106 tidak tertulis"
[ -s "$TMP/sha106/hasil106.tar.sha256" ] \
  || gagal "pendamping 106 tidak tertulis"
python3 - "$TMP/out106.json" "$TMP/sha106/hasil106.tar" <<'PYEOF' || gagal "json 106 archive_sha256 salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True, d
assert d["archive"] == sys.argv[2], d
assert d["archive_sha256"] == sys.argv[2] + ".sha256", d
assert d["failures"] == [], d
PYEOF
# satu baris persis: hex 64, dua spasi, nama saja
python3 - "$TMP/sha106/hasil106.tar.sha256" <<'PYEOF' || gagal "format baris pendamping 106 salah"
import re, sys
isi = open(sys.argv[1], "rb").read().decode()
assert re.fullmatch(r"[0-9a-f]{64}  hasil106\.tar\n", isi), repr(isi)
PYEOF
( cd "$TMP/sha106" && sha256sum -c hasil106.tar.sha256 > /dev/null ) \
  || gagal "sha256sum -c pendamping 106 gagal"
# arsip diubah: pemeriksa standar harus gagal
cp "$TMP/sha106/hasil106.tar" "$TMP/sha106/salinan106.tar"
cp "$TMP/sha106/hasil106.tar.sha256" "$TMP/sha106/salinan106.tar.sha256"
sed -i 's/hasil106\.tar/salinan106.tar/' "$TMP/sha106/salinan106.tar.sha256"
printf 'x' >> "$TMP/sha106/salinan106.tar"
( cd "$TMP/sha106" && sha256sum -c salinan106.tar.sha256 > /dev/null 2>&1 ) \
  && gagal "sha256sum -c harus gagal sesudah arsip diubah"
# ringkasan teks menyebut pendamping
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil106-teks" \
  --archive "$TMP/sha106/teks106.tar" --archive-sha256 \
  > "$TMP/out106-teks.txt" || gagal "gabung teks 106 gagal"
grep -qF "pendamping sha256: $TMP/sha106/teks106.tar.sha256" \
  "$TMP/out106-teks.txt" || gagal "ringkasan teks 106 tidak menyebut pendamping"
# tanpa flag: JSON archive_sha256 null, tidak ada pendamping
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil106-tanpa" \
  --archive "$TMP/sha106/tanpa106.tar" --json \
  > "$TMP/out106-tanpa.json" || gagal "gabung tanpa flag 106 gagal"
grep -q '"archive_sha256":null' "$TMP/out106-tanpa.json" \
  || gagal "json tanpa flag 106 archive_sha256 harus null"
[ ! -e "$TMP/sha106/tanpa106.tar.sha256" ] \
  || gagal "pendamping 106 tercipta tanpa flag"
# dry-run: rencana tampil, JSON path turunan, tidak ada berkas
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil106-dry" \
  --archive "$TMP/sha106/dry106.tar" --archive-sha256 --dry-run --json \
  > "$TMP/out106-dry.json" || gagal "dry-run 106 gagal"
python3 - "$TMP/out106-dry.json" "$TMP/sha106/dry106.tar" <<'PYEOF' || gagal "json dry-run 106 salah"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and d["dry_run"] is True, d
assert d["archive"] == sys.argv[2], d
assert d["archive_sha256"] == sys.argv[2] + ".sha256", d
PYEOF
[ ! -e "$TMP/hasil106-dry" ] && [ ! -e "$TMP/sha106/dry106.tar" ] \
  && [ ! -e "$TMP/sha106/dry106.tar.sha256" ] \
  || gagal "dry-run 106 menulis berkas"
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil106-dryteks" \
  --archive "$TMP/sha106/dryteks106.tar" --archive-sha256 --dry-run \
  > "$TMP/out106-dryteks.txt" || gagal "dry-run teks 106 gagal"
grep -qF "pendamping sha256: $TMP/sha106/dryteks106.tar.sha256" \
  "$TMP/out106-dryteks.txt" || gagal "dry-run teks 106 tidak menampilkan rencana pendamping"
[ ! -e "$TMP/sha106/dryteks106.tar.sha256" ] \
  || gagal "dry-run teks 106 menulis pendamping"
# verify hasil berpendamping tanpa flag lolos, JSON null
"$BIN" --verify "$TMP/hasil106" "$TMP/repo-a" "$TMP/repo-b" --json \
  > "$TMP/out106-verify.json" || gagal "verify 106 gagal"
grep -q '"archive":null' "$TMP/out106-verify.json" \
  || gagal "verify json 106 archive harus null"
grep -q '"archive_sha256":null' "$TMP/out106-verify.json" \
  || gagal "verify json 106 archive_sha256 harus null"
# penolakan berkode invalid_archive_sha256 sebelum menulis:
# tanpa --archive, berulang, bernilai, bareng --verify
for kasus106 in tanpa berulang bernilai verify; do
  case "$kasus106" in
    tanpa) set -- "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil106-kasus-$kasus106" --archive-sha256 ;;
    berulang) set -- "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil106-kasus-$kasus106" \
      --archive "$TMP/sha106/$kasus106.tar" --archive-sha256 --archive-sha256 ;;
    bernilai) set -- "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil106-kasus-$kasus106" \
      --archive "$TMP/sha106/$kasus106.tar" --archive-sha256=x ;;
    verify) set -- --verify "$TMP/hasil106" "$TMP/repo-a" "$TMP/repo-b" \
      --archive "$TMP/sha106/$kasus106.tar" --archive-sha256 ;;
  esac
  "$BIN" "$@" --json > "$TMP/out106-$kasus106.json" 2>/dev/null \
    && gagal "kasus $kasus106 106 harusnya ditolak"
  grep -q '"code":"invalid_archive_sha256"' "$TMP/out106-$kasus106.json" \
    || gagal "kasus $kasus106 106 kodenya bukan invalid_archive_sha256"
  [ ! -e "$TMP/hasil106-kasus-$kasus106" ] \
    || gagal "kasus $kasus106 106 meninggalkan output"
  [ ! -e "$TMP/sha106/$kasus106.tar" ] \
    || gagal "kasus $kasus106 106 meninggalkan arsip"
  [ ! -e "$TMP/sha106/$kasus106.tar.sha256" ] \
    || gagal "kasus $kasus106 106 meninggalkan pendamping"
done
# tujuan pendamping sudah ada: berkas, symlink putus,
# folder — ditolak sebelum menulis, isi lama utuh
echo "pendamping lama" > "$TMP/sha106/ada106.tar.sha256"
ln -s "$TMP/sha106/tidak-ada106" "$TMP/sha106/putus106.tar.sha256"
mkdir -p "$TMP/sha106/folder106.tar.sha256"
for nama106 in ada106 putus106 folder106; do
  "$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil106-$nama106" \
    --archive "$TMP/sha106/$nama106.tar" --archive-sha256 --json \
    > "$TMP/out106-$nama106.json" 2>/dev/null \
    && gagal "pendamping $nama106 yang sudah ada harusnya ditolak"
  grep -q '"code":"invalid_archive_sha256"' "$TMP/out106-$nama106.json" \
    || gagal "pendamping $nama106 kodenya bukan invalid_archive_sha256"
  [ ! -e "$TMP/hasil106-$nama106" ] \
    || gagal "pendamping $nama106 meninggalkan output"
  [ ! -e "$TMP/sha106/$nama106.tar" ] \
    || gagal "pendamping $nama106 meninggalkan arsip"
done
[ "$(cat "$TMP/sha106/ada106.tar.sha256")" = "pendamping lama" ] \
  || gagal "pendamping lama 106 berubah"
[ -L "$TMP/sha106/putus106.tar.sha256" ] \
  || gagal "symlink putus pendamping 106 berubah"
[ -d "$TMP/sha106/folder106.tar.sha256" ] \
  || gagal "folder pendamping 106 berubah"
# tabrakan dengan tujuan bundle ditolak sebelum menulis
"$BIN" "$TMP/repo-a" "$TMP/repo-b" "$TMP/hasil106-bundle" \
  --archive "$TMP/sha106/bundle106.tar" --archive-sha256 \
  --bundle "$TMP/sha106/bundle106.tar.sha256" --json \
  > "$TMP/out106-bundle.json" 2>/dev/null \
  && gagal "pendamping tabrakan bundle 106 harusnya ditolak"
grep -q '"code":"invalid_archive_sha256"' "$TMP/out106-bundle.json" \
  || gagal "tabrakan bundle 106 kodenya bukan invalid_archive_sha256"
[ ! -e "$TMP/hasil106-bundle" ] && [ ! -e "$TMP/sha106/bundle106.tar" ] \
  && [ ! -e "$TMP/sha106/bundle106.tar.sha256" ] \
  || gagal "tabrakan bundle 106 meninggalkan berkas"
# permukaan: help, usage, completion, man, README, CI
"$BIN" --help > "$TMP/help106.txt" || gagal "help 106 gagal"
grep -qF -- '--archive-sha256' "$TMP/help106.txt" \
  || gagal "help tidak menyebut --archive-sha256"
grep -qF 'Available since 0.74.0, and older versions refuse this flag as unknown' \
  "$TMP/help106.txt" || gagal "help tidak menyebut sejak 0.74.0"
grep -qF '[--archive-sha256]' "$TMP/help106.txt" \
  || gagal "usage tidak menyebut [--archive-sha256]"
for shell106 in bash zsh fish; do
  "$BIN" --completion "$shell106" > "$TMP/completion106.txt" \
    || gagal "completion $shell106 106 gagal"
  grep -qF -- '--archive-sha256' "$TMP/completion106.txt" \
    || gagal "completion $shell106 tidak menyebut --archive-sha256"
done
"$BIN" --man > "$TMP/man106.txt" || gagal "man 106 gagal"
grep -qF -- 'archive\-sha256' "$TMP/man106.txt" \
  || gagal "man tidak menyebut --archive-sha256"
grep -q 'merged\.tar \\-\\-archive\\-sha256$' "$TMP/man106.txt" \
  || gagal "man tidak memuat contoh --archive-sha256"
grep -qF "hiji repo-a repo-b merged --archive merged.tar --archive-sha256 --json" \
  "$AKAR/README.md" || gagal "README tidak memuat contoh --archive-sha256"
grep -qF "sha256sum -c merged.tar.sha256" "$AKAR/README.md" \
  || gagal "README tidak memuat sha256sum -c pendamping"
grep -qF "archive-sha256" "$AKAR/examples/ci.sh" \
  || gagal "contoh CI tidak punya tahap archive-sha256"
grep -qF "sha256sum -c merged-sha.tar.sha256" "$AKAR/examples/ci.sh" \
  || gagal "contoh CI tidak menjalankan sha256sum -c pendamping"

# 107. --from: gabung semua repo anak langsung satu folder
mkdir -p "$TMP/sumber107/zeta" "$TMP/sumber107/alfa" \
  "$TMP/sumber107/polos/bersarang" "$TMP/gamma107"
for r107 in zeta alfa; do
  cd "$TMP/sumber107/$r107" && git init -q -b main \
    && echo "isi $r107" > isi.txt && git add . \
    && git commit -qm "commit $r107"
done
cd "$TMP/gamma107" && git init -q -b main && echo "isi gamma" > isi.txt \
  && git add . && git commit -qm "commit gamma"
git clone -q --bare "$TMP/gamma107" "$TMP/sumber107/gamma.git"
cd "$TMP/sumber107/polos/bersarang" && git init -q -b main \
  && echo bersarang > isi.txt && git add . && git commit -qm "commit bersarang"
echo catatan > "$TMP/sumber107/catatan.txt"
# dry-run json: urut nama, folder dari nama repo, tidak menulis
"$BIN" --output "$TMP/hasil107" --from "$TMP/sumber107" --dry-run --json \
  > "$TMP/out107-dry.json" || gagal "dry-run --from gagal"
grep -qF "\"from\":\"$TMP/sumber107\"" "$TMP/out107-dry.json" \
  || gagal "dry-run --from tidak membawa field from"
grep -q '"merge_parent_count":3' "$TMP/out107-dry.json" \
  || gagal "dry-run --from parent bukan 3"
URUT107="$(grep -o '"folder":"[^"]*"' "$TMP/out107-dry.json" | tr '\n' ' ')"
[ "$URUT107" = '"folder":"alfa" "folder":"gamma" "folder":"zeta" ' ] \
  || gagal "urutan folder --from salah: $URUT107"
[ ! -e "$TMP/hasil107" ] || gagal "dry-run --from membuat output"
# gabung json + verify manual sebut repo satu-satu
"$BIN" --output "$TMP/hasil107" --from "$TMP/sumber107" --json \
  > "$TMP/out107.json" || gagal "gabung --from gagal"
grep -q '"ok":true' "$TMP/out107.json" || gagal "gabung --from tidak ok"
[ "$(cat "$TMP/hasil107/alfa/isi.txt")" = "isi alfa" ] \
  || gagal "isi folder alfa --from salah"
[ "$(cat "$TMP/hasil107/gamma/isi.txt")" = "isi gamma" ] \
  || gagal "isi folder gamma --from salah"
[ "$(cat "$TMP/hasil107/zeta/isi.txt")" = "isi zeta" ] \
  || gagal "isi folder zeta --from salah"
[ ! -e "$TMP/hasil107/polos" ] || gagal "repo bersarang ikut --from"
PARENT107="$(git -C "$TMP/hasil107" cat-file -p HEAD | grep -c '^parent ')"
[ "$PARENT107" -eq 3 ] || gagal "parent --from $PARENT107, harusnya 3"
"$BIN" --verify "$TMP/hasil107" "$TMP/sumber107/alfa" \
  "$TMP/sumber107/gamma.git" "$TMP/sumber107/zeta" --json \
  > "$TMP/out107-verify.json" || gagal "verify hasil --from gagal"
grep -q '"ok":true' "$TMP/out107-verify.json" \
  || gagal "verify hasil --from tidak ok"
# bentuk equals + dry-run teks menyebut from
"$BIN" --output "$TMP/hasil107b" --from="$TMP/sumber107" --dry-run \
  > "$TMP/out107-teks.txt" || gagal "dry-run teks --from= gagal"
grep -qF "from   : $TMP/sumber107 (3 repo anak langsung" "$TMP/out107-teks.txt" \
  || gagal "dry-run teks tidak menyebut from"
[ ! -e "$TMP/hasil107b" ] || gagal "dry-run teks --from membuat output"
# penolakan invalid_from: kosong, satu repo, hilang, bukan folder,
# repo posisi, tanpa --output, dobel, --nama, --branch, --verify
mkdir -p "$TMP/kosong107" "$TMP/satu107/only"
cd "$TMP/satu107/only" && git init -q -b main && echo x > x.txt \
  && git add . && git commit -qm "commit only"
for kasus107 in \
  "--output $TMP/h107x --from $TMP/kosong107 --json" \
  "--output $TMP/h107x --from $TMP/satu107 --json" \
  "--output $TMP/h107x --from $TMP/tidak-ada107 --json" \
  "--output $TMP/h107x --from $TMP/sumber107/catatan.txt --json" \
  "--output $TMP/h107x --from $TMP/sumber107 $TMP/sumber107/alfa --json" \
  "--from $TMP/sumber107 --json" \
  "--output $TMP/h107x --from $TMP/sumber107 --from $TMP/sumber107 --json" \
  "--output $TMP/h107x --from $TMP/sumber107 --nama x --json" \
  "--output $TMP/h107x --from $TMP/sumber107 --branch main --json" \
  "--verify --from $TMP/sumber107 $TMP/hasil107 $TMP/sumber107/alfa $TMP/sumber107/zeta --json"
do
  # shellcheck disable=SC2086
  "$BIN" $kasus107 > "$TMP/out107-buruk.json" 2>/dev/null \
    && gagal "--from tidak sah [$kasus107] harusnya ditolak"
  grep -q '"code":"invalid_from"' "$TMP/out107-buruk.json" \
    || gagal "--from tidak sah [$kasus107] kodenya bukan invalid_from"
done
[ ! -e "$TMP/h107x" ] || gagal "--from tidak sah meninggalkan output"
# output di dalam folder sumber: output_inside_source, tidak menulis
"$BIN" --output "$TMP/sumber107/merged" --from "$TMP/sumber107" --json \
  > "$TMP/out107-dalam.json" 2>/dev/null \
  && gagal "output di dalam --from harusnya ditolak"
grep -q '"code":"output_inside_source"' "$TMP/out107-dalam.json" \
  || gagal "output di dalam --from kodenya bukan output_inside_source"
[ ! -e "$TMP/sumber107/merged" ] \
  || gagal "output di dalam --from meninggalkan folder"
# repo sama dua kali: symlink dan worktree kedua duplicate_source
ln -s alfa "$TMP/sumber107/dupe107"
"$BIN" --output "$TMP/h107y" --from "$TMP/sumber107" --json \
  > "$TMP/out107-dupe.json" 2>/dev/null \
  && gagal "symlink duplikat --from harusnya ditolak"
grep -q '"code":"duplicate_source"' "$TMP/out107-dupe.json" \
  || gagal "symlink duplikat --from kodenya bukan duplicate_source"
rm "$TMP/sumber107/dupe107"
git -C "$TMP/sumber107/alfa" worktree add -q "$TMP/sumber107/alfa-wt"
"$BIN" --output "$TMP/h107y" --from "$TMP/sumber107" --json \
  > "$TMP/out107-wt.json" 2>/dev/null \
  && gagal "worktree duplikat --from harusnya ditolak"
grep -q '"code":"duplicate_source"' "$TMP/out107-wt.json" \
  || gagal "worktree duplikat --from kodenya bukan duplicate_source"
git -C "$TMP/sumber107/alfa" worktree remove --force "$TMP/sumber107/alfa-wt"
[ ! -e "$TMP/h107y" ] || gagal "duplikat --from meninggalkan output"
# permukaan: help, usage, completion, man, README
"$BIN" --help > "$TMP/help107.txt" || gagal "help 107 gagal"
grep -qF -- '--from <folder>' "$TMP/help107.txt" \
  || gagal "help tidak menyebut --from"
grep -qF 'Available since 0.75.0, and older versions refuse this flag as unknown' \
  "$TMP/help107.txt" || gagal "help tidak menyebut sejak 0.75.0"
grep -qF '[--from <folder>]' "$TMP/help107.txt" \
  || gagal "usage tidak menyebut [--from <folder>]"
for shell107 in bash zsh fish; do
  "$BIN" --completion "$shell107" > "$TMP/completion107.txt" \
    || gagal "completion $shell107 107 gagal"
  grep -qF -- '--from' "$TMP/completion107.txt" \
    || gagal "completion $shell107 tidak menyebut --from"
done
"$BIN" --man > "$TMP/man107.txt" || gagal "man 107 gagal"
grep -qF -- '\-\-from' "$TMP/man107.txt" || gagal "man tidak menyebut --from"
grep -qF 'hiji \-\-output merged \-\-from repos' "$TMP/man107.txt" \
  || gagal "man tidak memuat contoh --from"
grep -qF "hiji --output merged --from repos --json" "$AKAR/README.md" \
  || gagal "README tidak memuat contoh --from"
grep -qF "## Merge every repository in a folder" "$AKAR/README.md" \
  || gagal "README tidak punya bagian --from"

# 108. tabel kode galat README (sejak 0.76.0):
# penanda ada, 122 baris kode, exit semua 1,
# kode contoh tiap tahap hadir; konsistensi
# penuh lawan registri source dijaga cargo test
# tabel_kode_galat_readme_konsisten.
grep -qF '<!-- error-codes:start -->' "$AKAR/README.md" \
  || gagal "README tidak punya penanda awal tabel kode galat"
grep -qF '<!-- error-codes:end -->' "$AKAR/README.md" \
  || gagal "README tidak punya penanda akhir tabel kode galat"
grep -qF '## Error codes' "$AKAR/README.md" \
  || gagal "README tidak punya bagian Error codes"
JUMLAH_KODE108="$(grep -c '^| `[a-z][a-z0-9_]*` | 1 |' "$AKAR/README.md")"
[ "$JUMLAH_KODE108" -eq 122 ] \
  || gagal "baris tabel kode galat $JUMLAH_KODE108, harusnya 122"
for kode108 in invalid_man invalid_from path_case_collision \
    path_normalization_collision \
    git_unavailable \
    merge_failed stat_failed_after_merge output_missing \
    bundle_not_found invalid_oid; do
  grep -qF "| \`$kode108\` | 1 |" "$AKAR/README.md" \
    || gagal "tabel kode galat tidak memuat $kode108"
done

# 109. bentrok kapital nama folder tujuan
# (sejak 0.77.0): Foo lawan foo ditolak
# path_case_collision sebelum apa pun ditulis
# di gabung biasa, --nama eksplisit, --from,
# dan --dry-run --json; Foo lawan bar lolos;
# nama sama persis tetap folder_name_collision;
# folder output beda kapital dengan folder
# sumber lolos; --verify tidak ikut menolak.
buat_repo kapital109/Foo "isi Foo"
buat_repo kapital109/foo "isi foo"
buat_repo kapital109/bar "isi bar"
# gabung biasa nama default: exit persis 1,
# pesan menyebut dua nama, output tidak ada,
# sumber tidak berubah
"$BIN" "$TMP/kapital109/Foo" "$TMP/kapital109/foo" \
  "$TMP/hasil109-bentrok" > "$TMP/out109.txt" 2>&1
KODE109=$?
[ "$KODE109" -eq 1 ] \
  || gagal "Foo+foo exit-nya $KODE109, harusnya 1"
grep -q "'Foo' dan 'foo'" "$TMP/out109.txt" \
  || gagal "pesan Foo+foo tidak menyebut dua nama"
[ ! -e "$TMP/hasil109-bentrok" ] \
  || gagal "Foo+foo meninggalkan output"
[ -z "$(git -C "$TMP/kapital109/Foo" status --porcelain)" ] \
  || gagal "sumber Foo berubah sesudah penolakan"
[ -z "$(git -C "$TMP/kapital109/foo" status --porcelain)" ] \
  || gagal "sumber foo berubah sesudah penolakan"
# Foo lawan bar lolos seperti biasa
"$BIN" "$TMP/kapital109/Foo" "$TMP/kapital109/bar" \
  "$TMP/hasil109" > /dev/null \
  || gagal "gabung Foo+bar gagal"
[ "$(cat "$TMP/hasil109/Foo/isi.txt")" = "isi Foo" ] \
  || gagal "isi folder Foo salah"
[ "$(cat "$TMP/hasil109/bar/isi.txt")" = "isi bar" ] \
  || gagal "isi folder bar salah"
# --nama eksplisit bentrok kapital: json berkode
"$BIN" --output "$TMP/hasil109-nama" "$TMP/kapital109/Foo" \
  "$TMP/kapital109/bar" --nama Docs --nama docs --json \
  > "$TMP/out109-nama.json" 2>/dev/null
KODE109=$?
[ "$KODE109" -eq 1 ] \
  || gagal "--nama Docs+docs exit-nya $KODE109, harusnya 1"
grep -q '"code":"path_case_collision"' "$TMP/out109-nama.json" \
  || gagal "--nama Docs+docs kodenya bukan path_case_collision"
[ ! -e "$TMP/hasil109-nama" ] \
  || gagal "--nama Docs+docs meninggalkan output"
# nama sama persis tetap kode lama, bukan kode baru
"$BIN" --output "$TMP/hasil109-sama" "$TMP/kapital109/Foo" \
  "$TMP/kapital109/bar" --nama sama --nama sama --json \
  > "$TMP/out109-sama.json" 2>/dev/null \
  && gagal "--nama sama+sama harusnya ditolak"
grep -q '"code":"folder_name_collision"' "$TMP/out109-sama.json" \
  || gagal "--nama sama+sama kodenya bukan folder_name_collision"
[ ! -e "$TMP/hasil109-sama" ] \
  || gagal "--nama sama+sama meninggalkan output"
# --from berisi Foo dan foo berdampingan
mkdir -p "$TMP/dari109"
cp -r "$TMP/kapital109/Foo" "$TMP/kapital109/foo" "$TMP/dari109/"
"$BIN" --output "$TMP/hasil109-from" --from "$TMP/dari109" --json \
  > "$TMP/out109-from.json" 2>/dev/null
KODE109=$?
[ "$KODE109" -eq 1 ] \
  || gagal "--from Foo+foo exit-nya $KODE109, harusnya 1"
grep -q '"code":"path_case_collision"' "$TMP/out109-from.json" \
  || gagal "--from Foo+foo kodenya bukan path_case_collision"
[ ! -e "$TMP/hasil109-from" ] \
  || gagal "--from Foo+foo meninggalkan output"
# --dry-run --json: kode sama, bentuk dry-run,
# tidak ada yang ditulis
"$BIN" "$TMP/kapital109/Foo" "$TMP/kapital109/foo" \
  "$TMP/hasil109-dry" --dry-run --json \
  > "$TMP/out109-dry.json" 2>/dev/null
KODE109=$?
[ "$KODE109" -eq 1 ] \
  || gagal "dry-run Foo+foo exit-nya $KODE109, harusnya 1"
grep -q '"dry_run":true' "$TMP/out109-dry.json" \
  || gagal "dry-run Foo+foo bukan bentuk dry-run"
grep -q '"code":"path_case_collision"' "$TMP/out109-dry.json" \
  || gagal "dry-run Foo+foo kodenya bukan path_case_collision"
[ ! -e "$TMP/hasil109-dry" ] \
  || gagal "dry-run Foo+foo membuat output"
# nama turunan URL yang hanya beda kapital ikut
# tertangkap sebelum jaringan disentuh
"$BIN" --output "$TMP/hasil109-url" \
  "https://contoh.invalid/org/Foo.git" \
  "https://contoh.invalid/org/foo.git" --dry-run --json \
  > "$TMP/out109-url.json" 2>/dev/null
KODE109=$?
[ "$KODE109" -eq 1 ] \
  || gagal "url Foo+foo exit-nya $KODE109, harusnya 1"
grep -q '"code":"path_case_collision"' "$TMP/out109-url.json" \
  || gagal "url Foo+foo kodenya bukan path_case_collision"
[ ! -e "$TMP/hasil109-url" ] \
  || gagal "url Foo+foo meninggalkan output"
# folder output beda kapital dengan folder
# sumber bukan bentrok: lolos
"$BIN" "$TMP/kapital109/Foo" "$TMP/kapital109/bar" \
  "$TMP/FOO109" > /dev/null \
  || gagal "output beda kapital dari sumber harusnya lolos"
[ "$(cat "$TMP/FOO109/Foo/isi.txt")" = "isi Foo" ] \
  || gagal "isi folder Foo di output FOO109 salah"
# --verify tidak ikut: hasil yang foldernya
# Foo dan foo tetap lolos diverifikasi
cp -r "$TMP/hasil109" "$TMP/verif109"
git -C "$TMP/verif109" mv bar foo
git -C "$TMP/verif109" commit -qm "ganti nama bar jadi foo"
"$BIN" --verify "$TMP/verif109" "$TMP/kapital109/Foo" \
  "$TMP/kapital109/bar" --nama Foo --nama foo --json \
  > "$TMP/out109-verify.json" \
  || gagal "verify folder Foo+foo harusnya lolos"
grep -q '"ok":true' "$TMP/out109-verify.json" \
  || gagal "verify folder Foo+foo tidak ok"
# permukaan: help, man, README menyebut kode ini
"$BIN" --help > "$TMP/help109.txt" || gagal "help 109 gagal"
grep -qF 'path_case_collision' "$TMP/help109.txt" \
  || gagal "help tidak menyebut path_case_collision"
"$BIN" --man > "$TMP/man109.txt" || gagal "man 109 gagal"
grep -qF 'path_case_collision' "$TMP/man109.txt" \
  || gagal "man tidak menyebut path_case_collision"
grep -qF '## Folder names that differ only in capitalisation' \
  "$AKAR/README.md" \
  || gagal "README tidak punya bagian bentrok kapital"
grep -qF '| `path_case_collision` | 1 |' "$AKAR/README.md" \
  || gagal "tabel kode galat tidak memuat path_case_collision"

# 110. nama folder tujuan tidak portabel
# (sejak 0.78.0): .git kapitalisasi apa pun,
# cadangan Windows CON/PRN/AUX/NUL/COM1-9/
# LPT1-9 termasuk berekstensi, dan berakhir
# titik/spasi ditolak invalid_folder_name
# sebelum apa pun ditulis, juga di Linux;
# console/com10/.github/COM0 lolos (daftar
# Win32 hanya COM1-9/LPT1-9); --verify tidak
# ikut menolak hasil yang sudah ada.
buat_repo portabel110-sumber/repo-a "isi A110"
buat_repo portabel110-sumber/repo-b "isi B110"
# pohon sumber berisi .gitmodules bukan
# urusan fitur ini: hanya nama folder tujuan
# yang diperiksa, gabungnya tetap lolos di
# bawah (Hephaestus)
cd "$TMP/portabel110-sumber/repo-a" \
  && printf '[submodule "x"]\n\tpath = x\n' > .gitmodules \
  && git add .gitmodules && git commit -qm "tambah gitmodules"
# tabel nama terlarang lewat --nama eksplisit:
# satu folder induk segar per nama, exit
# persis 1, kode invalid_folder_name, dan
# folder induk tetap kosong persis (tidak ada
# berkas tertulis, Isis)
i110=0
for nama110 in ".git" ".GIT" ".Git" "CON" "con.txt" "PRN" \
    "AUX" "NUL" "COM1" "LPT9" "foo." "foo "; do
  i110=$((i110 + 1))
  mkdir -p "$TMP/portabel110-$i110"
  "$BIN" --output "$TMP/portabel110-$i110/hasil" \
    "$TMP/portabel110-sumber/repo-a" \
    "$TMP/portabel110-sumber/repo-b" \
    --nama "$nama110" --nama tujuan-b --json \
    > "$TMP/out110-$i110.json" 2>/dev/null
  KODE110=$?
  [ "$KODE110" -eq 1 ] \
    || gagal "--nama '$nama110' exit-nya $KODE110, harusnya 1"
  grep -q '"code":"invalid_folder_name"' "$TMP/out110-$i110.json" \
    || gagal "--nama '$nama110' kodenya bukan invalid_folder_name"
  [ -z "$(find "$TMP/portabel110-$i110" -mindepth 1)" ] \
    || gagal "--nama '$nama110' meninggalkan berkas di folder induk"
done
[ -z "$(git -C "$TMP/portabel110-sumber/repo-a" status --porcelain)" ] \
  || gagal "sumber A110 berubah sesudah penolakan"
# gabung biasa nama default dari folder repo
# CON dan con.txt: ditolak, output tidak ada
buat_repo portabel110-default/CON "isi CON"
buat_repo portabel110-default/con.txt "isi con txt"
"$BIN" "$TMP/portabel110-default/CON" \
  "$TMP/portabel110-sumber/repo-b" "$TMP/hasil110-default" \
  > "$TMP/out110-default.txt" 2>&1
KODE110=$?
[ "$KODE110" -eq 1 ] \
  || gagal "repo CON exit-nya $KODE110, harusnya 1"
grep -q "'CON'" "$TMP/out110-default.txt" \
  || gagal "pesan repo CON tidak menyebut namanya"
[ ! -e "$TMP/hasil110-default" ] \
  || gagal "repo CON meninggalkan output"
"$BIN" "$TMP/portabel110-default/con.txt" \
  "$TMP/portabel110-sumber/repo-b" "$TMP/hasil110-default2" \
  --json > "$TMP/out110-default2.json" 2>/dev/null
KODE110=$?
[ "$KODE110" -eq 1 ] \
  || gagal "repo con.txt exit-nya $KODE110, harusnya 1"
grep -q '"code":"invalid_folder_name"' "$TMP/out110-default2.json" \
  || gagal "repo con.txt kodenya bukan invalid_folder_name"
[ ! -e "$TMP/hasil110-default2" ] \
  || gagal "repo con.txt meninggalkan output"
# --from berisi repo CON berdampingan repo biasa
mkdir -p "$TMP/dari110"
cp -r "$TMP/portabel110-default/CON" \
  "$TMP/portabel110-sumber/repo-b" "$TMP/dari110/"
"$BIN" --output "$TMP/hasil110-from" --from "$TMP/dari110" --json \
  > "$TMP/out110-from.json" 2>/dev/null
KODE110=$?
[ "$KODE110" -eq 1 ] \
  || gagal "--from CON exit-nya $KODE110, harusnya 1"
grep -q '"code":"invalid_folder_name"' "$TMP/out110-from.json" \
  || gagal "--from CON kodenya bukan invalid_folder_name"
[ ! -e "$TMP/hasil110-from" ] \
  || gagal "--from CON meninggalkan output"
# nama turunan URL: satu akhiran .git sah
# dilepas, sisanya nama cadangan tetap
# tertangkap sebelum jaringan disentuh (Fuxi)
"$BIN" --output "$TMP/hasil110-url" \
  "https://contoh.invalid/org/CON.git" \
  "https://contoh.invalid/org/repo-b.git" --dry-run --json \
  > "$TMP/out110-url.json" 2>/dev/null
KODE110=$?
[ "$KODE110" -eq 1 ] \
  || gagal "url CON.git exit-nya $KODE110, harusnya 1"
grep -q '"dry_run":true' "$TMP/out110-url.json" \
  || gagal "url CON.git bukan bentuk dry-run"
grep -q '"code":"invalid_folder_name"' "$TMP/out110-url.json" \
  || gagal "url CON.git kodenya bukan invalid_folder_name"
[ ! -e "$TMP/hasil110-url" ] \
  || gagal "url CON.git meninggalkan output"
"$BIN" --output "$TMP/hasil110-url2" \
  "https://contoh.invalid/org/con.txt.git" \
  "https://contoh.invalid/org/repo-b.git" --json \
  > "$TMP/out110-url2.json" 2>/dev/null
KODE110=$?
[ "$KODE110" -eq 1 ] \
  || gagal "url con.txt.git exit-nya $KODE110, harusnya 1"
grep -q '"code":"invalid_folder_name"' "$TMP/out110-url2.json" \
  || gagal "url con.txt.git kodenya bukan invalid_folder_name"
[ ! -e "$TMP/hasil110-url2" ] \
  || gagal "url con.txt.git meninggalkan output"
# --dry-run teks nama berakhir spasi
"$BIN" --output "$TMP/hasil110-dry" \
  "$TMP/portabel110-sumber/repo-a" \
  "$TMP/portabel110-sumber/repo-b" \
  --nama "foo " --nama tujuan-b --dry-run \
  > "$TMP/out110-dry.txt" 2>&1
KODE110=$?
[ "$KODE110" -eq 1 ] \
  || gagal "dry-run 'foo ' exit-nya $KODE110, harusnya 1"
[ ! -e "$TMP/hasil110-dry" ] \
  || gagal "dry-run 'foo ' membuat output"
# nama mirip tapi sah lolos: console, com10,
# .github, COM0 (Win32 hanya COM1-9)
"$BIN" --output "$TMP/hasil110" \
  "$TMP/portabel110-sumber/repo-a" \
  "$TMP/portabel110-sumber/repo-b" \
  --nama console --nama com10 > /dev/null \
  || gagal "gabung console+com10 gagal"
[ "$(cat "$TMP/hasil110/console/isi.txt")" = "isi A110" ] \
  || gagal "isi folder console salah"
[ -f "$TMP/hasil110/console/.gitmodules" ] \
  || gagal ".gitmodules sumber tidak terbawa"
[ "$(cat "$TMP/hasil110/com10/isi.txt")" = "isi B110" ] \
  || gagal "isi folder com10 salah"
"$BIN" --output "$TMP/hasil110b" \
  "$TMP/portabel110-sumber/repo-a" \
  "$TMP/portabel110-sumber/repo-b" \
  --nama .github --nama COM0 > /dev/null \
  || gagal "gabung .github+COM0 gagal"
[ "$(cat "$TMP/hasil110b/.github/isi.txt")" = "isi A110" ] \
  || gagal "isi folder .github salah"
[ "$(cat "$TMP/hasil110b/COM0/isi.txt")" = "isi B110" ] \
  || gagal "isi folder COM0 salah"
# --verify tidak ikut: hasil yang foldernya
# CON tetap lolos diverifikasi apa adanya
cp -r "$TMP/hasil110" "$TMP/verif110"
git -C "$TMP/verif110" mv console CON
git -C "$TMP/verif110" commit -qm "ganti nama console jadi CON"
"$BIN" --verify "$TMP/verif110" \
  "$TMP/portabel110-sumber/repo-a" \
  "$TMP/portabel110-sumber/repo-b" \
  --nama CON --nama com10 --json \
  > "$TMP/out110-verify.json" \
  || gagal "verify folder CON harusnya lolos"
grep -q '"ok":true' "$TMP/out110-verify.json" \
  || gagal "verify folder CON tidak ok"
# permukaan: help, man, README menyebut ini
"$BIN" --help > "$TMP/help110.txt" || gagal "help 110 gagal"
grep -qF 'invalid_folder_name' "$TMP/help110.txt" \
  || gagal "help tidak menyebut invalid_folder_name"
grep -qF 'CON/PRN/AUX/NUL/COM1-9/LPT1-9' "$TMP/help110.txt" \
  || gagal "help tidak menyebut daftar nama cadangan"
"$BIN" --man > "$TMP/man110.txt" || gagal "man 110 gagal"
grep -qF 'invalid_folder_name' "$TMP/man110.txt" \
  || gagal "man tidak menyebut invalid_folder_name"
grep -qF '## Destination folder names that are not portable' \
  "$AKAR/README.md" \
  || gagal "README tidak punya bagian nama tidak portabel"
grep -qF '| `invalid_folder_name` | 1 |' "$AKAR/README.md" \
  || gagal "tabel kode galat tidak memuat invalid_folder_name"

# 111. nama folder tujuan tidak portabel
# lanjutan (sejak 0.79.0): karakter terlarang
# Windows < > : " | ? * dan nama perangkat
# konsol CONIN$/CONOUT$ (kapitalisasi apa pun,
# berekstensi apa pun) ditolak
# invalid_folder_name sebelum apa pun ditulis;
# karakter kontrol sudah ditolak sejak sebelum
# ini di semua mode; nama mirip tapi sah
# (console, con-foo, conin, conout, com10,
# spasi tengah, Unicode) lolos persis tanpa
# normalisasi; nama turunan folder sumber
# 'a?b'/'CONIN$' sudah direduksi penurunan
# nama lama jadi 'a-b'/'CONIN-' yang sah;
# --verify tidak ikut menolak hasil lama.
buat_repo portabel111-sumber/repo-a "isi A111"
buat_repo portabel111-sumber/repo-b "isi B111"
# tabel nama terlarang lewat --nama eksplisit
i111=0
for nama111 in 'a<b' 'a>b' 'a:b' 'a"b' 'a|b' 'a?b' 'a*b' \
    'CONIN$' 'conin$' 'ConOut$.txt' 'conout$.tar.gz'; do
  i111=$((i111 + 1))
  mkdir -p "$TMP/portabel111-$i111"
  "$BIN" --output "$TMP/portabel111-$i111/hasil" \
    "$TMP/portabel111-sumber/repo-a" \
    "$TMP/portabel111-sumber/repo-b" \
    --nama "$nama111" --nama tujuan-b --json \
    > "$TMP/out111-$i111.json" 2>/dev/null
  KODE111=$?
  [ "$KODE111" -eq 1 ] \
    || gagal "--nama '$nama111' exit-nya $KODE111, harusnya 1"
  grep -q '"code":"invalid_folder_name"' "$TMP/out111-$i111.json" \
    || gagal "--nama '$nama111' kodenya bukan invalid_folder_name"
  [ -z "$(find "$TMP/portabel111-$i111" -mindepth 1)" ] \
    || gagal "--nama '$nama111' meninggalkan berkas di folder induk"
done
# karakter kontrol di --nama: kode sama,
# tidak ada output
"$BIN" --output "$TMP/hasil111-kontrol" \
  "$TMP/portabel111-sumber/repo-a" \
  "$TMP/portabel111-sumber/repo-b" \
  --nama "$(printf 'a\001b')" --nama tujuan-b --json \
  > "$TMP/out111-kontrol.json" 2>/dev/null
KODE111=$?
[ "$KODE111" -eq 1 ] \
  || gagal "--nama kontrol exit-nya $KODE111, harusnya 1"
grep -q '"code":"invalid_folder_name"' "$TMP/out111-kontrol.json" \
  || gagal "--nama kontrol kodenya bukan invalid_folder_name"
[ ! -e "$TMP/hasil111-kontrol" ] \
  || gagal "--nama kontrol meninggalkan output"
# nama turunan dari folder repo sudah
# direduksi penurunan nama yang lama ke
# huruf/angka/-/_/. saja, jadi folder sumber
# 'a?b' mendarat sebagai 'a-b' dan 'CONIN$'
# sebagai 'CONIN-': nama tujuan akhirnya sah
# dan portabel, jadi tidak ditolak (yang
# diperiksa nama tujuan akhir, Gna). Penolakan
# nama turunan tetap berlaku bila hasil
# penurunan masih tidak portabel, seperti CON
# dan con.txt di bagian 110.
buat_repo 'portabel111-default/a?b' "isi tanya"
buat_repo 'portabel111-default/CONIN$' "isi conin"
"$BIN" "$TMP/portabel111-default/a?b" \
  "$TMP/portabel111-default/CONIN$" "$TMP/hasil111-default" \
  > /dev/null \
  || gagal "gabung repo a?b+CONIN\$ nama turunan gagal"
[ "$(cat "$TMP/hasil111-default/a-b/isi.txt")" = "isi tanya" ] \
  || gagal "isi folder turunan a-b salah"
[ "$(cat "$TMP/hasil111-default/CONIN-/isi.txt")" = "isi conin" ] \
  || gagal "isi folder turunan CONIN- salah"
# --nama eksplisit yang sah tetap bisa dipakai
# buat nama tujuan pilihan sendiri
"$BIN" --output "$TMP/hasil111-selamat" \
  "$TMP/portabel111-default/a?b" \
  "$TMP/portabel111-default/CONIN$" \
  --nama tanda-tanya --nama konsol-masuk > /dev/null \
  || gagal "gabung --nama pilihan gagal"
[ "$(cat "$TMP/hasil111-selamat/tanda-tanya/isi.txt")" = "isi tanya" ] \
  || gagal "isi folder tanda-tanya salah"
[ "$(cat "$TMP/hasil111-selamat/konsol-masuk/isi.txt")" = "isi conin" ] \
  || gagal "isi folder konsol-masuk salah"
# --from berisi anak repo 'a?b' dan 'CONIN$':
# nama turunannya sah, gabungnya lolos dan
# mendarat di folder hasil penurunan
mkdir -p "$TMP/dari111"
cp -r "$TMP/portabel111-default/a?b" \
  "$TMP/portabel111-sumber/repo-b" "$TMP/dari111/"
"$BIN" --output "$TMP/hasil111-from" --from "$TMP/dari111" \
  > /dev/null \
  || gagal "--from a?b harusnya lolos nama turunan"
[ "$(cat "$TMP/hasil111-from/a-b/isi.txt")" = "isi tanya" ] \
  || gagal "isi folder --from a-b salah"
mkdir -p "$TMP/dari111b"
cp -r "$TMP/portabel111-default/CONIN$" \
  "$TMP/portabel111-sumber/repo-b" "$TMP/dari111b/"
"$BIN" --output "$TMP/hasil111-from2" --from "$TMP/dari111b" \
  > /dev/null \
  || gagal "--from CONIN\$ harusnya lolos nama turunan"
[ "$(cat "$TMP/hasil111-from2/CONIN-/isi.txt")" = "isi conin" ] \
  || gagal "isi folder --from CONIN- salah"
# --dry-run --json: kode sama, bentuk dry-run,
# tidak ada yang ditulis
"$BIN" --output "$TMP/hasil111-dry" \
  "$TMP/portabel111-sumber/repo-a" \
  "$TMP/portabel111-sumber/repo-b" \
  --nama 'a<b' --nama tujuan-b --dry-run --json \
  > "$TMP/out111-dry.json" 2>/dev/null
KODE111=$?
[ "$KODE111" -eq 1 ] \
  || gagal "dry-run a<b exit-nya $KODE111, harusnya 1"
grep -q '"dry_run":true' "$TMP/out111-dry.json" \
  || gagal "dry-run a<b bukan bentuk dry-run"
grep -q '"code":"invalid_folder_name"' "$TMP/out111-dry.json" \
  || gagal "dry-run a<b kodenya bukan invalid_folder_name"
[ ! -e "$TMP/hasil111-dry" ] \
  || gagal "dry-run a<b membuat output"
# nama mirip tapi sah lolos persis: console,
# spasi tengah, con-foo, com10, Unicode,
# conin, conout, Jepang (Fuxi/Ares)
"$BIN" --output "$TMP/hasil111" \
  "$TMP/portabel111-sumber/repo-a" \
  "$TMP/portabel111-sumber/repo-b" \
  --nama console --nama 'repo saya' > /dev/null \
  || gagal "gabung console+repo saya gagal"
[ "$(cat "$TMP/hasil111/console/isi.txt")" = "isi A111" ] \
  || gagal "isi folder console salah"
[ "$(cat "$TMP/hasil111/repo saya/isi.txt")" = "isi B111" ] \
  || gagal "isi folder repo saya salah"
"$BIN" --output "$TMP/hasil111b" \
  "$TMP/portabel111-sumber/repo-a" \
  "$TMP/portabel111-sumber/repo-b" \
  --nama con-foo --nama com10 > /dev/null \
  || gagal "gabung con-foo+com10 gagal"
[ "$(cat "$TMP/hasil111b/con-foo/isi.txt")" = "isi A111" ] \
  || gagal "isi folder con-foo salah"
[ "$(cat "$TMP/hasil111b/com10/isi.txt")" = "isi B111" ] \
  || gagal "isi folder com10 salah"
"$BIN" --output "$TMP/hasil111c" \
  "$TMP/portabel111-sumber/repo-a" \
  "$TMP/portabel111-sumber/repo-b" \
  --nama 'café' --nama conin > /dev/null \
  || gagal "gabung café+conin gagal"
[ "$(cat "$TMP/hasil111c/café/isi.txt")" = "isi A111" ] \
  || gagal "isi folder café salah"
[ "$(cat "$TMP/hasil111c/conin/isi.txt")" = "isi B111" ] \
  || gagal "isi folder conin salah"
"$BIN" --output "$TMP/hasil111d" \
  "$TMP/portabel111-sumber/repo-a" \
  "$TMP/portabel111-sumber/repo-b" \
  --nama conout --nama '日本語' > /dev/null \
  || gagal "gabung conout+Jepang gagal"
[ "$(cat "$TMP/hasil111d/conout/isi.txt")" = "isi A111" ] \
  || gagal "isi folder conout salah"
[ "$(cat "$TMP/hasil111d/日本語/isi.txt")" = "isi B111" ] \
  || gagal "isi folder Jepang salah"
# --verify tidak ikut: hasil yang foldernya
# 'a<b' tetap lolos diverifikasi apa adanya
cp -r "$TMP/hasil111" "$TMP/verif111"
git -C "$TMP/verif111" mv console 'a<b'
git -C "$TMP/verif111" commit -qm "ganti nama console jadi a<b"
"$BIN" --verify "$TMP/verif111" \
  "$TMP/portabel111-sumber/repo-a" \
  "$TMP/portabel111-sumber/repo-b" \
  --nama 'a<b' --nama 'repo saya' --json \
  > "$TMP/out111-verify.json" \
  || gagal "verify folder a<b harusnya lolos"
grep -q '"ok":true' "$TMP/out111-verify.json" \
  || gagal "verify folder a<b tidak ok"
# permukaan: help, man, README menyebut ini
"$BIN" --help > "$TMP/help111.txt" || gagal "help 111 gagal"
grep -qF 'CONIN$/CONOUT$' "$TMP/help111.txt" \
  || gagal "help tidak menyebut CONIN\$/CONOUT\$"
grep -qF 'invalid_folder_name' "$TMP/help111.txt" \
  || gagal "help tidak menyebut invalid_folder_name"
"$BIN" --man > "$TMP/man111.txt" || gagal "man 111 gagal"
grep -qF 'CONIN$' "$TMP/man111.txt" \
  || gagal "man tidak menyebut CONIN\$"
grep -qF 'CONIN$' "$AKAR/README.md" \
  || gagal "README tidak menyebut CONIN\$"

# 112. bentrok normalisasi Unicode nama folder
# tujuan (sejak 0.80.0): cafe NFC (e tunggal
# U+00E9) lawan cafe + aksen gabung U+0301 NFD
# ditolak path_normalization_collision sebelum
# apa pun ditulis, urutan tukar dan tiga repo
# juga; permukaan --nama/--nama-a/--nama-b/
# --dry-run/--json sama; --from nama turunan
# Hangul NFC lawan jamo NFD ditolak; cafe NFC
# lawan cafe polos lolos; ligatur fi lawan fi
# ditolak sejak 0.85.0 (NFKC antar nama, rinci
# di bagian 117); nama NFD tunggal
# lolos persis byte-nya tidak diubah; nama sama
# persis tetap folder_name_collision; nama
# turunan folder sumber cafe+aksen gabung sudah
# direduksi penurunan lama jadi cafe- jadi
# tidak bentrok dengan cafe NFC; --verify tidak
# ikut menolak hasil yang sudah ada. Byte nama
# dibuat printf oktal supaya bentuk NFC/NFD
# pasti, tidak mengandalkan normalisasi editor.
buat_repo normal112-sumber/repo-a "isi A112"
buat_repo normal112-sumber/repo-b "isi B112"
buat_repo normal112-sumber/repo-c "isi C112"
NFC112="$(printf 'caf\303\251')"
NFD112="$(printf 'cafe\314\201')"
[ "$(printf %s "$NFC112" | wc -c | tr -d ' ')" -eq 5 ] \
  || gagal "nama NFC112 bukan 5 byte"
[ "$(printf %s "$NFD112" | wc -c | tr -d ' ')" -eq 6 ] \
  || gagal "nama NFD112 bukan 6 byte"
# pasangan NFC lawan NFD lewat --nama --json:
# exit persis 1, kode baru, pesan menyebut code
# point pembeda, folder induk tetap kosong
# persis, sumber tidak berubah
mkdir -p "$TMP/normal112-induk"
"$BIN" --output "$TMP/normal112-induk/hasil" \
  "$TMP/normal112-sumber/repo-a" \
  "$TMP/normal112-sumber/repo-b" \
  --nama "$NFC112" --nama "$NFD112" --json \
  > "$TMP/out112.json" 2>/dev/null
KODE112=$?
[ "$KODE112" -eq 1 ] \
  || gagal "NFC+NFD exit-nya $KODE112, harusnya 1"
grep -q '"code":"path_normalization_collision"' "$TMP/out112.json" \
  || gagal "NFC+NFD kodenya bukan path_normalization_collision"
grep -qF 'U+00E9' "$TMP/out112.json" \
  || gagal "pesan NFC+NFD tidak menyebut U+00E9"
grep -qF 'U+0301' "$TMP/out112.json" \
  || gagal "pesan NFC+NFD tidak menyebut U+0301"
[ -z "$(find "$TMP/normal112-induk" -mindepth 1)" ] \
  || gagal "NFC+NFD meninggalkan berkas di folder induk"
[ -z "$(git -C "$TMP/normal112-sumber/repo-a" status --porcelain)" ] \
  || gagal "sumber A112 berubah sesudah penolakan"
[ -z "$(git -C "$TMP/normal112-sumber/repo-b" status --porcelain)" ] \
  || gagal "sumber B112 berubah sesudah penolakan"
# urutan ditukar, bentuk teks: tetap ditolak,
# output tidak ada
"$BIN" --output "$TMP/hasil112-tukar" \
  "$TMP/normal112-sumber/repo-a" \
  "$TMP/normal112-sumber/repo-b" \
  --nama "$NFD112" --nama "$NFC112" \
  > "$TMP/out112-tukar.txt" 2>&1
KODE112=$?
[ "$KODE112" -eq 1 ] \
  || gagal "NFD+NFC exit-nya $KODE112, harusnya 1"
grep -qF 'U+0301' "$TMP/out112-tukar.txt" \
  || gagal "pesan NFD+NFC tidak menyebut U+0301"
[ ! -e "$TMP/hasil112-tukar" ] \
  || gagal "NFD+NFC meninggalkan output"
# tiga repo, pasangan bentrok di posisi
# kedua-ketiga: tetap ditolak tanpa output
"$BIN" --output "$TMP/hasil112-tiga" \
  "$TMP/normal112-sumber/repo-a" \
  "$TMP/normal112-sumber/repo-b" \
  "$TMP/normal112-sumber/repo-c" \
  --nama bar --nama "$NFC112" --nama "$NFD112" --json \
  > "$TMP/out112-tiga.json" 2>/dev/null
KODE112=$?
[ "$KODE112" -eq 1 ] \
  || gagal "tiga repo NFC+NFD exit-nya $KODE112, harusnya 1"
grep -q '"code":"path_normalization_collision"' "$TMP/out112-tiga.json" \
  || gagal "tiga repo NFC+NFD kodenya salah"
[ ! -e "$TMP/hasil112-tiga" ] \
  || gagal "tiga repo NFC+NFD meninggalkan output"
# bentuk dua repo --nama-a/--nama-b
"$BIN" "$TMP/normal112-sumber/repo-a" \
  "$TMP/normal112-sumber/repo-b" "$TMP/hasil112-ab" \
  --nama-a "$NFC112" --nama-b "$NFD112" --json \
  > "$TMP/out112-ab.json" 2>/dev/null
KODE112=$?
[ "$KODE112" -eq 1 ] \
  || gagal "--nama-a/b NFC+NFD exit-nya $KODE112, harusnya 1"
grep -q '"code":"path_normalization_collision"' "$TMP/out112-ab.json" \
  || gagal "--nama-a/b NFC+NFD kodenya salah"
[ ! -e "$TMP/hasil112-ab" ] \
  || gagal "--nama-a/b NFC+NFD meninggalkan output"
# --dry-run --json: kode sama, bentuk dry-run,
# tidak ada yang ditulis
"$BIN" --output "$TMP/hasil112-dry" \
  "$TMP/normal112-sumber/repo-a" \
  "$TMP/normal112-sumber/repo-b" \
  --nama "$NFC112" --nama "$NFD112" --dry-run --json \
  > "$TMP/out112-dry.json" 2>/dev/null
KODE112=$?
[ "$KODE112" -eq 1 ] \
  || gagal "dry-run NFC+NFD exit-nya $KODE112, harusnya 1"
grep -q '"dry_run":true' "$TMP/out112-dry.json" \
  || gagal "dry-run NFC+NFD bukan bentuk dry-run"
grep -q '"code":"path_normalization_collision"' "$TMP/out112-dry.json" \
  || gagal "dry-run NFC+NFD kodenya salah"
[ ! -e "$TMP/hasil112-dry" ] \
  || gagal "dry-run NFC+NFD membuat output"
# gabungan beda kapital dan normalisasi:
# CAFE aksen kapital NFC lawan cafe NFD
"$BIN" --output "$TMP/hasil112-kapital" \
  "$TMP/normal112-sumber/repo-a" \
  "$TMP/normal112-sumber/repo-b" \
  --nama "$(printf 'CAF\303\211')" --nama "$NFD112" --json \
  > "$TMP/out112-kapital.json" 2>/dev/null
KODE112=$?
[ "$KODE112" -eq 1 ] \
  || gagal "kapital+normalisasi exit-nya $KODE112, harusnya 1"
grep -q '"code":"path_normalization_collision"' "$TMP/out112-kapital.json" \
  || gagal "kapital+normalisasi kodenya salah"
[ ! -e "$TMP/hasil112-kapital" ] \
  || gagal "kapital+normalisasi meninggalkan output"
# nama sama persis tetap kode lama
"$BIN" --output "$TMP/hasil112-sama" \
  "$TMP/normal112-sumber/repo-a" \
  "$TMP/normal112-sumber/repo-b" \
  --nama "$NFC112" --nama "$NFC112" --json \
  > "$TMP/out112-sama.json" 2>/dev/null \
  && gagal "--nama NFC+NFC persis harusnya ditolak"
grep -q '"code":"folder_name_collision"' "$TMP/out112-sama.json" \
  || gagal "--nama NFC+NFC persis kodenya bukan folder_name_collision"
[ ! -e "$TMP/hasil112-sama" ] \
  || gagal "--nama NFC+NFC persis meninggalkan output"
# --from: nama turunan Hangul suku kata NFC
# (U+AC00) lawan jamo terurai (U+1100 U+1161)
# sama sesudah NFC, ditolak tanpa output
GA_NFC112="$(printf '\352\260\200')"
GA_NFD112="$(printf '\341\204\200\341\205\241')"
buat_repo "normal112-from/$GA_NFC112" "isi ga nfc"
buat_repo "normal112-from/$GA_NFD112" "isi ga nfd"
mkdir -p "$TMP/dari112"
cp -r "$TMP/normal112-from/$GA_NFC112" \
  "$TMP/normal112-from/$GA_NFD112" "$TMP/dari112/"
"$BIN" --output "$TMP/hasil112-from" --from "$TMP/dari112" --json \
  > "$TMP/out112-from.json" 2>/dev/null
KODE112=$?
[ "$KODE112" -eq 1 ] \
  || gagal "--from Hangul NFC+NFD exit-nya $KODE112, harusnya 1"
grep -q '"code":"path_normalization_collision"' "$TMP/out112-from.json" \
  || gagal "--from Hangul NFC+NFD kodenya salah"
[ ! -e "$TMP/hasil112-from" ] \
  || gagal "--from Hangul NFC+NFD meninggalkan output"
# nama turunan folder sumber cafe NFC lawan
# cafe+aksen gabung: penurunan lama mereduksi
# aksen gabung jadi '-', nama tujuan akhirnya
# cafe- yang beda beneran, jadi lolos persis
# seperti a?b jadi a-b di bagian 111
buat_repo "normal112-turunan/$NFC112" "isi cafe nfc"
buat_repo "normal112-turunan/$NFD112" "isi cafe nfd"
"$BIN" "$TMP/normal112-turunan/$NFC112" \
  "$TMP/normal112-turunan/$NFD112" "$TMP/hasil112-turunan" \
  > /dev/null \
  || gagal "gabung turunan cafe NFC+NFD harusnya lolos"
[ "$(cat "$TMP/hasil112-turunan/$NFC112/isi.txt")" = "isi cafe nfc" ] \
  || gagal "isi folder turunan cafe NFC salah"
[ "$(cat "$TMP/hasil112-turunan/cafe-/isi.txt")" = "isi cafe nfd" ] \
  || gagal "isi folder turunan cafe- salah"
# cafe NFC lawan cafe polos tanpa aksen: nama
# beda beneran, lolos
"$BIN" --output "$TMP/hasil112-cafe" \
  "$TMP/normal112-sumber/repo-a" \
  "$TMP/normal112-sumber/repo-b" \
  --nama "$NFC112" --nama cafe > /dev/null \
  || gagal "gabung cafe NFC+cafe polos gagal"
[ "$(cat "$TMP/hasil112-cafe/$NFC112/isi.txt")" = "isi A112" ] \
  || gagal "isi folder cafe NFC salah"
[ "$(cat "$TMP/hasil112-cafe/cafe/isi.txt")" = "isi B112" ] \
  || gagal "isi folder cafe polos salah"
# nama NFD tunggal yang tidak bentrok lolos
# persis byte-nya: folder hasil dan pohon git
# memakai bentuk NFD, bukan diubah ke NFC
"$BIN" --output "$TMP/hasil112-nfd" \
  "$TMP/normal112-sumber/repo-a" \
  "$TMP/normal112-sumber/repo-b" \
  --nama "$NFD112" --nama tujuan-b > /dev/null \
  || gagal "gabung nama NFD tunggal gagal"
[ "$(cat "$TMP/hasil112-nfd/$NFD112/isi.txt")" = "isi A112" ] \
  || gagal "isi folder NFD tunggal salah"
[ ! -e "$TMP/hasil112-nfd/$NFC112" ] \
  || gagal "nama NFD tunggal diubah jadi NFC"
git -C "$TMP/hasil112-nfd" -c core.quotepath=false \
  ls-tree --name-only HEAD | grep -Fxq "$NFD112" \
  || gagal "pohon git tidak memuat nama NFD persis"
# ligatur fi (U+FB01) lawan fi sama sesudah
# NFKC: ditolak sejak 0.85.0 tanpa output
"$BIN" --output "$TMP/hasil112-ligatur" \
  "$TMP/normal112-sumber/repo-a" \
  "$TMP/normal112-sumber/repo-b" \
  --nama "$(printf '\357\254\201')" --nama fi --json \
  > "$TMP/out112-ligatur.json" 2>/dev/null
KODE112=$?
[ "$KODE112" -eq 1 ] \
  || gagal "ligatur+fi exit-nya $KODE112, harusnya 1"
grep -q '"code":"path_normalization_collision"' \
  "$TMP/out112-ligatur.json" \
  || gagal "ligatur+fi kodenya salah"
[ ! -e "$TMP/hasil112-ligatur" ] \
  || gagal "ligatur+fi meninggalkan output"
# --verify tidak ikut: hasil yang foldernya
# cafe NFC dan cafe NFD tetap lolos
# diverifikasi apa adanya
cp -r "$TMP/hasil112-cafe" "$TMP/verif112"
git -C "$TMP/verif112" mv cafe "$NFD112"
git -C "$TMP/verif112" commit -qm "ganti nama cafe jadi bentuk NFD"
"$BIN" --verify "$TMP/verif112" \
  "$TMP/normal112-sumber/repo-a" \
  "$TMP/normal112-sumber/repo-b" \
  --nama "$NFC112" --nama "$NFD112" --json \
  > "$TMP/out112-verify.json" \
  || gagal "verify folder NFC+NFD harusnya lolos"
grep -q '"ok":true' "$TMP/out112-verify.json" \
  || gagal "verify folder NFC+NFD tidak ok"
# permukaan: help, man, README menyebut ini
"$BIN" --help > "$TMP/help112.txt" || gagal "help 112 gagal"
grep -qF 'path_normalization_collision' "$TMP/help112.txt" \
  || gagal "help tidak menyebut path_normalization_collision"
"$BIN" --man > "$TMP/man112.txt" || gagal "man 112 gagal"
grep -qF 'path_normalization_collision' "$TMP/man112.txt" \
  || gagal "man tidak menyebut path_normalization_collision"
grep -qF '## Folder names that are the same after Unicode normalisation' \
  "$AKAR/README.md" \
  || gagal "README tidak punya bagian bentrok normalisasi"
grep -qF '| `path_normalization_collision` | 1 |' "$AKAR/README.md" \
  || gagal "tabel kode galat tidak memuat path_normalization_collision"

# --- 113. nama tujuan berisi karakter tak
# terlihat pengatur arah teks/zero-width
# ditolak invalid_folder_name sebelum menulis
# (0.81.0, tim Zeus+Aegir+Ra): daftar eksplisit,
# ZWNJ/ZWJ di tengah nama sah tetap lolos
buat_repo "taklihat113-sumber/repo-a" "isi A113"
buat_repo "taklihat113-sumber/repo-b" "isi B113"
for kode in 061c 200b 200e 200f 202a 202e 2060 2066 2069 feff; do
  nama113=$(python3 -c "import sys; print('api'+chr(int(sys.argv[1],16)))" "$kode")
  if "$BIN" --output "$TMP/hasil113-$kode" \
    "$TMP/taklihat113-sumber/repo-a" \
    "$TMP/taklihat113-sumber/repo-b" \
    --nama "$nama113" --nama tujuan-b --json \
    > "$TMP/out113-$kode.json" 2>/dev/null; then
    gagal "nama U+$kode harusnya ditolak"
  fi
  grep -q '"invalid_folder_name"' "$TMP/out113-$kode.json" \
    || gagal "galat U+$kode bukan invalid_folder_name"
  [ ! -e "$TMP/hasil113-$kode" ] \
    || gagal "output U+$kode terbuat padahal ditolak"
done
# ZWNJ/ZWJ di ujung nama ditolak, di tengah lolos
for ujung in "$(printf '\342\200\214')api" "api$(printf '\342\200\215')"; do
  if "$BIN" --output "$TMP/hasil113-ujung" \
    "$TMP/taklihat113-sumber/repo-a" \
    "$TMP/taklihat113-sumber/repo-b" \
    --nama "$ujung" --nama tujuan-b > /dev/null 2>&1; then
    gagal "ZWNJ/ZWJ di ujung nama harusnya ditolak"
  fi
  [ ! -e "$TMP/hasil113-ujung" ] \
    || gagal "output ujung ZWNJ/ZWJ terbuat padahal ditolak"
done
TENGAH113="a$(printf '\342\200\214')b"
"$BIN" --output "$TMP/hasil113-tengah" \
  "$TMP/taklihat113-sumber/repo-a" \
  "$TMP/taklihat113-sumber/repo-b" \
  --nama "$TENGAH113" --nama tujuan-b > /dev/null \
  || gagal "ZWNJ di tengah nama harusnya lolos"
[ "$(cat "$TMP/hasil113-tengah/$TENGAH113/isi.txt")" = "isi A113" ] \
  || gagal "isi folder ZWNJ tengah salah"
# dry-run juga menolak, tidak menulis
if "$BIN" --output "$TMP/hasil113-dry" \
  "$TMP/taklihat113-sumber/repo-a" \
  "$TMP/taklihat113-sumber/repo-b" \
  --nama "$(printf 'api\342\200\213')" --nama tujuan-b \
  --dry-run > /dev/null 2>&1; then
  gagal "dry-run nama U+200B harusnya ditolak"
fi
[ ! -e "$TMP/hasil113-dry" ] \
  || gagal "output dry-run U+200B terbuat padahal ditolak"
# permukaan: help, man, README menyebut ini
"$BIN" --help > "$TMP/help113.txt" || gagal "help 113 gagal"
grep -qF 'invisible or blank-looking' "$TMP/help113.txt" \
  || gagal "help tidak menyebut karakter tak terlihat"
"$BIN" --man > "$TMP/man113.txt" || gagal "man 113 gagal"
grep -qF 'invisible or blank' "$TMP/man113.txt" \
  || gagal "man tidak menyebut karakter tak terlihat"
grep -qF 'U+202A' "$AKAR/README.md" \
  || gagal "README tidak menyebut daftar karakter tak terlihat"

# --- 114. daftar karakter tak terlihat/kosong
# diperluas + VS/combining mark yatim
# ditolak invalid_folder_name sebelum menulis
# (0.82.0, tim Zeus+Aegir+Ra): VS sesudah
# karakter dasar dan Unicode polos tetap lolos
buat_repo "taklihat114-sumber/repo-a" "isi A114"
buat_repo "taklihat114-sumber/repo-b" "isi B114"
for kode in 00ad 034f 115f 1160 17b4 17b5 180b 180f \
  206a 206f 3164 ffa0; do
  nama114=$(python3 -c "import sys; print('api'+chr(int(sys.argv[1],16)))" "$kode")
  if "$BIN" --output "$TMP/hasil114-$kode" \
    "$TMP/taklihat114-sumber/repo-a" \
    "$TMP/taklihat114-sumber/repo-b" \
    --nama "$nama114" --nama tujuan-b --json \
    > "$TMP/out114-$kode.json" 2>/dev/null; then
    gagal "nama U+$kode harusnya ditolak"
  fi
  grep -q '"invalid_folder_name"' "$TMP/out114-$kode.json" \
    || gagal "galat U+$kode bukan invalid_folder_name"
  [ ! -e "$TMP/hasil114-$kode" ] \
    || gagal "output U+$kode terbuat padahal ditolak"
done
# pesan galat menyebut code point-nya
grep -qF 'U+3164' "$TMP/out114-3164.json" \
  || gagal "pesan galat tidak menyebut U+3164"
# variation selector di awal nama ditolak
for kode in fe00 fe0f e0100 e01ef; do
  nama114=$(python3 -c "import sys; print(chr(int(sys.argv[1],16))+'api')" "$kode")
  if "$BIN" --output "$TMP/hasil114-vs-$kode" \
    "$TMP/taklihat114-sumber/repo-a" \
    "$TMP/taklihat114-sumber/repo-b" \
    --nama "$nama114" --nama tujuan-b --json \
    > "$TMP/out114-vs-$kode.json" 2>/dev/null; then
    gagal "variation selector awal U+$kode harusnya ditolak"
  fi
  grep -q '"invalid_folder_name"' "$TMP/out114-vs-$kode.json" \
    || gagal "galat VS awal U+$kode bukan invalid_folder_name"
  [ ! -e "$TMP/hasil114-vs-$kode" ] \
    || gagal "output VS awal U+$kode terbuat padahal ditolak"
done
# variation selector sesudah karakter dasar lolos
VS114=$(python3 -c "print(chr(0x2764)+chr(0xfe0f))")
"$BIN" --output "$TMP/hasil114-vs-tengah" \
  "$TMP/taklihat114-sumber/repo-a" \
  "$TMP/taklihat114-sumber/repo-b" \
  --nama "$VS114" --nama tujuan-b > /dev/null \
  || gagal "variation selector sesudah basis harusnya lolos"
[ "$(cat "$TMP/hasil114-vs-tengah/$VS114/isi.txt")" = "isi A114" ] \
  || gagal "isi folder variation selector salah"
# nama Unicode polos lolos
UNI114=$(python3 -c "print(chr(0x3b1)+chr(0x3b2)+chr(0x3b3))")
"$BIN" --output "$TMP/hasil114-unicode" \
  "$TMP/taklihat114-sumber/repo-a" \
  "$TMP/taklihat114-sumber/repo-b" \
  --nama "$UNI114" --nama tujuan-b > /dev/null \
  || gagal "nama Unicode polos harusnya lolos"
[ "$(cat "$TMP/hasil114-unicode/$UNI114/isi.txt")" = "isi A114" ] \
  || gagal "isi folder Unicode polos salah"
# VS yatim sesudah pemisah/VS lain dan combining
# mark yatim ditolak; aksen NFD menempel lolos
for spek in "vs-spasi:a +fe0f" "vs-ganda:2764+fe0f+fe0f" \
  "gabung-awal:301+api" "gabung-hubung:a-+301+b"; do
  label114=${spek%%:*}; pola114=${spek#*:}
  nama114=$(python3 -c "
import sys
keluar=[]
for bagian in sys.argv[1].split('+'):
    keluar.append(chr(int(bagian,16)) if all(c in '0123456789abcdef' for c in bagian) and len(bagian)>=3 else bagian)
print(''.join(keluar))" "$pola114")
  if "$BIN" --output "$TMP/hasil114-$label114" \
    "$TMP/taklihat114-sumber/repo-a" \
    "$TMP/taklihat114-sumber/repo-b" \
    --nama "$nama114" --nama tujuan-b --json \
    > "$TMP/out114-$label114.json" 2>/dev/null; then
    gagal "nama yatim $label114 harusnya ditolak"
  fi
  grep -q '"invalid_folder_name"' "$TMP/out114-$label114.json" \
    || gagal "galat yatim $label114 bukan invalid_folder_name"
  [ ! -e "$TMP/hasil114-$label114" ] \
    || gagal "output yatim $label114 terbuat padahal ditolak"
done
NFD114=$(python3 -c "print('cafe'+chr(0x301))")
"$BIN" --output "$TMP/hasil114-nfd" \
  "$TMP/taklihat114-sumber/repo-a" \
  "$TMP/taklihat114-sumber/repo-b" \
  --nama "$NFD114" --nama tujuan-b > /dev/null \
  || gagal "nama aksen NFD harusnya lolos"
[ "$(cat "$TMP/hasil114-nfd/$NFD114/isi.txt")" = "isi A114" ] \
  || gagal "isi folder aksen NFD salah"
# dry-run juga menolak, tidak menulis
if "$BIN" --output "$TMP/hasil114-dry" \
  "$TMP/taklihat114-sumber/repo-a" \
  "$TMP/taklihat114-sumber/repo-b" \
  --nama "$(python3 -c "print('api'+chr(0x3164))")" \
  --nama tujuan-b --dry-run > /dev/null 2>&1; then
  gagal "dry-run nama U+3164 harusnya ditolak"
fi
[ ! -e "$TMP/hasil114-dry" ] \
  || gagal "output dry-run U+3164 terbuat padahal ditolak"
# permukaan: help, man, README menyebut daftar baru
"$BIN" --help > "$TMP/help114.txt" || gagal "help 114 gagal"
grep -qF 'U+3164' "$TMP/help114.txt" \
  || gagal "help tidak menyebut U+3164"
grep -qF 'variation selector' "$TMP/help114.txt" \
  || gagal "help tidak menyebut variation selector"
"$BIN" --man > "$TMP/man114.txt" || gagal "man 114 gagal"
grep -qF 'U+3164' "$TMP/man114.txt" \
  || gagal "man tidak menyebut U+3164"
grep -qF 'U+3164' "$AKAR/README.md" \
  || gagal "README tidak menyebut daftar karakter tak terlihat baru"
grep -qF 'not fraud detection' "$AKAR/README.md" \
  || gagal "README tidak jujur soal batas daftar karakter tak terlihat"


# --- 115. nama folder tujuan yang menjadi
# .git/nama cadangan Windows sesudah NFKC
# ditolak invalid_folder_name sebelum menulis
# (0.83.0, tim Zeus+Aegir+Ra): lebar penuh,
# superskrip, berekstensi; pesan menyebut
# bentuk NFKC-nya; nama lebar penuh/beraksen
# yang tidak menjadi cadangan, COM0/LPT0, dan
# COM superskrip 10 (menjadi COM10) lolos apa
# adanya tanpa ditulis ulang; --verify tidak
# ikut menolak hasil yang sudah ada.
buat_repo "nfkc115-sumber/repo-a" "isi A115"
buat_repo "nfkc115-sumber/repo-b" "isi B115"
for spek in \
  "con-lebar:ff23+ff2f+ff2e" \
  "con-lebar-txt:ff23+ff2f+ff2e+.txt" \
  "com-superskrip:COM+b9" \
  "com-superskrip-log:COM+b9+.log" \
  "git-lebar:ff0e+ff47+ff49+ff54" \
  "conin-lebar:ff23+ff2f+ff2e+ff29+ff2e+ff04"; do
  label115=${spek%%:*}; pola115=${spek#*:}
  nama115=$(python3 -c "
import sys
keluar=[]
for bagian in sys.argv[1].split('+'):
    keluar.append(chr(int(bagian,16)) if all(c in '0123456789abcdef' for c in bagian) and len(bagian)>=2 else bagian)
print(''.join(keluar))" "$pola115")
  if "$BIN" --output "$TMP/hasil115-$label115" \
    "$TMP/nfkc115-sumber/repo-a" \
    "$TMP/nfkc115-sumber/repo-b" \
    --nama "$nama115" --nama tujuan-b --json \
    > "$TMP/out115-$label115.json" 2>/dev/null; then
    gagal "nama NFKC $label115 harusnya ditolak"
  fi
  grep -q '"invalid_folder_name"' "$TMP/out115-$label115.json" \
    || gagal "galat NFKC $label115 bukan invalid_folder_name"
  grep -q 'NFKC' "$TMP/out115-$label115.json" \
    || gagal "galat NFKC $label115 tidak menyebut NFKC"
  [ ! -e "$TMP/hasil115-$label115" ] \
    || gagal "output NFKC $label115 terbuat padahal ditolak"
done
grep -qF "'CON'" "$TMP/out115-con-lebar.json" \
  || gagal "pesan NFKC tidak menyebut bentuk CON"
grep -qF "'COM1.log'" "$TMP/out115-com-superskrip-log.json" \
  || gagal "pesan NFKC tidak menyebut bentuk COM1.log"
grep -qF "'.git'" "$TMP/out115-git-lebar.json" \
  || gagal "pesan NFKC tidak menyebut bentuk .git"
if "$BIN" --output "$TMP/hasil115-dry" \
  "$TMP/nfkc115-sumber/repo-a" \
  "$TMP/nfkc115-sumber/repo-b" \
  --nama "$(python3 -c "print(chr(0xff23)+chr(0xff2f)+chr(0xff2e))")" \
  --nama tujuan-b --dry-run > /dev/null 2>&1; then
  gagal "dry-run nama lebar penuh CON harusnya ditolak"
fi
[ ! -e "$TMP/hasil115-dry" ] \
  || gagal "output dry-run NFKC terbuat padahal ditolak"
REPO115=$(python3 -c "print(chr(0xff52)+chr(0xff45)+chr(0xff50)+chr(0xff4f))")
COM10115=$(python3 -c "print('COM'+chr(0xb9)+chr(0x2070))")
"$BIN" --output "$TMP/hasil115-lolos" \
  "$TMP/nfkc115-sumber/repo-a" \
  "$TMP/nfkc115-sumber/repo-b" \
  --nama "$REPO115" --nama "$COM10115" > /dev/null \
  || gagal "gabung nama lebar penuh sah + COM superskrip 10 gagal"
[ "$(cat "$TMP/hasil115-lolos/$REPO115/isi.txt")" = "isi A115" ] \
  || gagal "isi folder lebar penuh sah salah"
[ "$(cat "$TMP/hasil115-lolos/$COM10115/isi.txt")" = "isi B115" ] \
  || gagal "isi folder COM superskrip 10 salah"
[ ! -e "$TMP/hasil115-lolos/repo" ] \
  || gagal "nama lebar penuh ditulis ulang jadi repo"
[ ! -e "$TMP/hasil115-lolos/COM10" ] \
  || gagal "nama COM superskrip 10 ditulis ulang jadi COM10"
git -C "$TMP/hasil115-lolos" -c core.quotepath=false \
  ls-tree --name-only HEAD | grep -Fxq "$REPO115" \
  || gagal "pohon git tidak memuat nama lebar penuh persis"
CAFE115=$(python3 -c "print('caf'+chr(0xe9))")
COM0115=$(python3 -c "print(chr(0xff23)+chr(0xff2f)+chr(0xff2d)+chr(0xff10))")
"$BIN" --output "$TMP/hasil115-cafe" \
  "$TMP/nfkc115-sumber/repo-a" \
  "$TMP/nfkc115-sumber/repo-b" \
  --nama "$CAFE115" --nama "$COM0115" > /dev/null \
  || gagal "gabung cafe beraksen + COM0 lebar penuh gagal"
[ "$(cat "$TMP/hasil115-cafe/$CAFE115/isi.txt")" = "isi A115" ] \
  || gagal "isi folder cafe beraksen salah"
[ "$(cat "$TMP/hasil115-cafe/$COM0115/isi.txt")" = "isi B115" ] \
  || gagal "isi folder COM0 lebar penuh salah"
CON115=$(python3 -c "print(chr(0xff23)+chr(0xff2f)+chr(0xff2e))")
cp -r "$TMP/hasil115-lolos" "$TMP/verif115"
git -C "$TMP/verif115" mv "$REPO115" "$CON115"
git -C "$TMP/verif115" commit -qm "ganti nama jadi lebar penuh CON"
"$BIN" --verify "$TMP/verif115" \
  "$TMP/nfkc115-sumber/repo-a" \
  "$TMP/nfkc115-sumber/repo-b" \
  --nama "$CON115" --nama "$COM10115" --json \
  > "$TMP/out115-verify.json" \
  || gagal "verify folder lebar penuh CON harusnya lolos"
grep -q '"ok":true' "$TMP/out115-verify.json" \
  || gagal "verify folder lebar penuh CON tidak ok"
"$BIN" --help > "$TMP/help115.txt" || gagal "help 115 gagal"
grep -qF 'NFKC' "$TMP/help115.txt" \
  || gagal "help tidak menyebut NFKC"
grep -qF 'since 0.83.0' "$TMP/help115.txt" \
  || gagal "help tidak menyebut sejak 0.83.0"
"$BIN" --man > "$TMP/man115.txt" || gagal "man 115 gagal"
grep -qF 'NFKC' "$TMP/man115.txt" \
  || gagal "man tidak menyebut NFKC"
grep -qF 'since 0.83.0' "$AKAR/README.md" \
  || gagal "README tidak menyebut sejak 0.83.0"
if grep -qF 'superscript digits such as `COM' "$AKAR/README.md"; then
  gagal "README masih mengklaim COM superskrip tidak tertangkap"
fi

# --- 116. nama folder tujuan yang bentuk
# NFKC-nya mengandung karakter terlarang
# Windows (< > : " | ? * / \) atau berakhir
# titik/spasi ditolak invalid_folder_name
# sebelum menulis (0.84.0, tim Zeus+Aegir+Ra,
# masukan Tefnut): pesan menyebut nama asli
# dan bentuk NFKC-nya; nama lebar penuh yang
# hasil NFKC-nya sah dan nama turunan yang
# sudah direduksi tetap lolos apa adanya;
# yang sudah ditolak aturan lama tetap dapat
# pesan lama tanpa NFKC; --verify tidak ikut
# menolak hasil yang sudah ada.
buat_repo "nfkc116-sumber/repo-a" "isi A116"
buat_repo "nfkc116-sumber/repo-b" "isi B116"
for spek in \
  "tanya-lebar:a+ff1f+b" \
  "titik-lebar:a+ff0e" \
  "lintasan-lebar:a+ff0f+..+ff0f+.git" \
  "miring-balik:a+ff3c+b" \
  "titik-dua:a+ff1a+b" \
  "spasi-ideograf:repo+3000"; do
  label116=${spek%%:*}; pola116=${spek#*:}
  nama116=$(python3 -c "
import sys
keluar=[]
for bagian in sys.argv[1].split('+'):
    keluar.append(chr(int(bagian,16)) if all(c in '0123456789abcdef' for c in bagian) and len(bagian)>=2 else bagian)
print(''.join(keluar))" "$pola116")
  if "$BIN" --output "$TMP/hasil116-$label116" \
    "$TMP/nfkc116-sumber/repo-a" \
    "$TMP/nfkc116-sumber/repo-b" \
    --nama "$nama116" --nama tujuan-b --json \
    > "$TMP/out116-$label116.json" 2>/dev/null; then
    gagal "nama NFKC terlarang $label116 harusnya ditolak"
  fi
  grep -q '"invalid_folder_name"' "$TMP/out116-$label116.json" \
    || gagal "galat NFKC terlarang $label116 bukan invalid_folder_name"
  grep -q 'NFKC' "$TMP/out116-$label116.json" \
    || gagal "galat NFKC terlarang $label116 tidak menyebut NFKC"
  grep -qF "$nama116" "$TMP/out116-$label116.json" \
    || gagal "galat NFKC terlarang $label116 tidak menyebut nama asli"
  [ ! -e "$TMP/hasil116-$label116" ] \
    || gagal "output NFKC terlarang $label116 terbuat padahal ditolak"
done
grep -qF "'a?b'" "$TMP/out116-tanya-lebar.json" \
  || gagal "pesan NFKC tidak menyebut bentuk a?b"
grep -qF "'a.'" "$TMP/out116-titik-lebar.json" \
  || gagal "pesan NFKC tidak menyebut bentuk a."
grep -qF "'a/../.git'" "$TMP/out116-lintasan-lebar.json" \
  || gagal "pesan NFKC tidak menyebut bentuk a/../.git"
if "$BIN" --output "$TMP/hasil116-dry" \
  "$TMP/nfkc116-sumber/repo-a" \
  "$TMP/nfkc116-sumber/repo-b" \
  --nama "$(python3 -c "print('a'+chr(0xff1f)+'b')")" \
  --nama tujuan-b --dry-run > /dev/null 2>&1; then
  gagal "dry-run nama a lebar penuh tanya b harusnya ditolak"
fi
[ ! -e "$TMP/hasil116-dry" ] \
  || gagal "output dry-run NFKC terlarang terbuat padahal ditolak"
# yang sudah ditolak aturan lama: pesan lama
# persis, tanpa menyebut NFKC
for lama116 in "a?b" "foo."; do
  if "$BIN" --output "$TMP/hasil116-lama" \
    "$TMP/nfkc116-sumber/repo-a" \
    "$TMP/nfkc116-sumber/repo-b" \
    --nama "$lama116" --nama tujuan-b --json \
    > "$TMP/out116-lama.json" 2>/dev/null; then
    gagal "nama lama $lama116 harusnya ditolak"
  fi
  grep -q '"invalid_folder_name"' "$TMP/out116-lama.json" \
    || gagal "galat lama $lama116 bukan invalid_folder_name"
  if grep -q 'NFKC' "$TMP/out116-lama.json"; then
    gagal "galat lama $lama116 ikut menyebut NFKC"
  fi
  [ ! -e "$TMP/hasil116-lama" ] \
    || gagal "output lama $lama116 terbuat padahal ditolak"
done
ABC116=$(python3 -c "print(chr(0xff41)+chr(0xff42)+chr(0xff43)+'-'+chr(0xff11)+chr(0xff12)+chr(0xff13))")
REPO116=$(python3 -c "print(chr(0xff52)+chr(0xff45)+chr(0xff50)+chr(0xff4f))")
"$BIN" --output "$TMP/hasil116-lolos" \
  "$TMP/nfkc116-sumber/repo-a" \
  "$TMP/nfkc116-sumber/repo-b" \
  --nama "$ABC116" --nama "$REPO116" > /dev/null \
  || gagal "gabung nama lebar penuh sah gagal"
[ "$(cat "$TMP/hasil116-lolos/$ABC116/isi.txt")" = "isi A116" ] \
  || gagal "isi folder lebar penuh sah 116 salah"
[ "$(cat "$TMP/hasil116-lolos/$REPO116/isi.txt")" = "isi B116" ] \
  || gagal "isi folder repo lebar penuh 116 salah"
[ ! -e "$TMP/hasil116-lolos/abc-123" ] \
  || gagal "nama lebar penuh ditulis ulang jadi abc-123"
[ ! -e "$TMP/hasil116-lolos/repo" ] \
  || gagal "nama repo lebar penuh ditulis ulang jadi repo"
# nama turunan tereduksi tetap seperti
# sebelumnya: folder sumber a lebar penuh
# tanya b mendarat sebagai a-b
TURUN116=$(python3 -c "print('a'+chr(0xff1f)+'b')")
buat_repo "nfkc116-turunan/$TURUN116" "isi turun 116"
buat_repo "nfkc116-turunan/repo-b" "isi B turun 116"
"$BIN" --output "$TMP/hasil116-turunan" \
  "$TMP/nfkc116-turunan/$TURUN116" \
  "$TMP/nfkc116-turunan/repo-b" > /dev/null \
  || gagal "gabung nama turunan tereduksi gagal"
[ "$(cat "$TMP/hasil116-turunan/a-b/isi.txt")" = "isi turun 116" ] \
  || gagal "nama turunan tidak mendarat sebagai a-b"
TANYA116=$(python3 -c "print('a'+chr(0xff1f)+'b')")
cp -r "$TMP/hasil116-lolos" "$TMP/verif116"
git -C "$TMP/verif116" mv "$ABC116" "$TANYA116"
git -C "$TMP/verif116" commit -qm "ganti nama jadi a lebar penuh tanya b"
"$BIN" --verify "$TMP/verif116" \
  "$TMP/nfkc116-sumber/repo-a" \
  "$TMP/nfkc116-sumber/repo-b" \
  --nama "$TANYA116" --nama "$REPO116" --json \
  > "$TMP/out116-verify.json" \
  || gagal "verify folder a lebar penuh tanya b harusnya lolos"
grep -q '"ok":true' "$TMP/out116-verify.json" \
  || gagal "verify folder a lebar penuh tanya b tidak ok"
"$BIN" --help > "$TMP/help116.txt" || gagal "help 116 gagal"
grep -qF 'since 0.84.0' "$TMP/help116.txt" \
  || gagal "help tidak menyebut sejak 0.84.0"
"$BIN" --man > "$TMP/man116.txt" || gagal "man 116 gagal"
grep -qF 'since 0.84.0' "$TMP/man116.txt" \
  || gagal "man tidak menyebut sejak 0.84.0"
"$BIN" --completion zsh > "$TMP/comp116.zsh" \
  || gagal "completion zsh 116 gagal"
grep -qF 'since 0.84.0' "$TMP/comp116.zsh" \
  || gagal "completion zsh tidak menyebut sejak 0.84.0"
"$BIN" --completion fish > "$TMP/comp116.fish" \
  || gagal "completion fish 116 gagal"
grep -qF 'since 0.84.0' "$TMP/comp116.fish" \
  || gagal "completion fish tidak menyebut sejak 0.84.0"
grep -qF 'since 0.84.0' "$AKAR/README.md" \
  || gagal "README tidak menyebut sejak 0.84.0"

# --- 117. bentrok kompatibilitas NFKC antar
# nama folder tujuan (0.85.0, tim Zeus+Aegir+Ra,
# Poseidon/Fuxi/Hephaestus): ligatur file lawan
# file dan lebar penuh API lawan api/API ditolak
# path_normalization_collision sebelum menulis,
# pesan menyebut kedua nama persis, code point
# pembeda, dan bentuk NFKC bersama sekali; nama
# tunggal yang bentuk NFKC-nya berubah lolos
# persis byte-nya tidak ditulis ulang selama
# tidak bentrok dan tidak kena aturan portabel
# lama; --verify tidak ikut menolak.
buat_repo nfkc117-sumber/repo-a "isi A117"
buat_repo nfkc117-sumber/repo-b "isi B117"
buat_repo nfkc117-sumber/repo-c "isi C117"
LIG117=$(python3 -c "print(chr(0xfb01)+'le')")
API117=$(python3 -c "print(chr(0xff21)+chr(0xff30)+chr(0xff29))")
mkdir -p "$TMP/nfkc117-induk"
"$BIN" --output "$TMP/nfkc117-induk/hasil" \
  "$TMP/nfkc117-sumber/repo-a" \
  "$TMP/nfkc117-sumber/repo-b" \
  --nama "$LIG117" --nama file --json \
  > "$TMP/out117.json" 2>/dev/null
KODE117=$?
[ "$KODE117" -eq 1 ] \
  || gagal "ligatur file+file exit-nya $KODE117, harusnya 1"
grep -q '"code":"path_normalization_collision"' "$TMP/out117.json" \
  || gagal "ligatur file+file kodenya bukan path_normalization_collision"
grep -qF "$LIG117" "$TMP/out117.json" \
  || gagal "pesan ligatur tidak menyebut nama ligatur persis"
grep -qF "'file'" "$TMP/out117.json" \
  || gagal "pesan ligatur tidak menyebut nama file persis"
grep -qF 'U+FB01' "$TMP/out117.json" \
  || gagal "pesan ligatur tidak menyebut U+FB01"
grep -qF "menjadi 'file'" "$TMP/out117.json" \
  || gagal "pesan ligatur tidak menyebut bentuk NFKC file"
[ -z "$(find "$TMP/nfkc117-induk" -mindepth 1)" ] \
  || gagal "ligatur file+file meninggalkan berkas di folder induk"
[ -z "$(git -C "$TMP/nfkc117-sumber/repo-a" status --porcelain)" ] \
  || gagal "sumber A117 berubah sesudah penolakan"
[ -z "$(git -C "$TMP/nfkc117-sumber/repo-b" status --porcelain)" ] \
  || gagal "sumber B117 berubah sesudah penolakan"
# urutan ditukar, bentuk teks
"$BIN" --output "$TMP/hasil117-tukar" \
  "$TMP/nfkc117-sumber/repo-a" \
  "$TMP/nfkc117-sumber/repo-b" \
  --nama file --nama "$LIG117" \
  > "$TMP/out117-tukar.txt" 2>&1
KODE117=$?
[ "$KODE117" -eq 1 ] \
  || gagal "file+ligatur exit-nya $KODE117, harusnya 1"
grep -qF "$LIG117" "$TMP/out117-tukar.txt" \
  || gagal "pesan tukar tidak menyebut nama ligatur persis"
[ ! -e "$TMP/hasil117-tukar" ] \
  || gagal "file+ligatur meninggalkan output"
# lebar penuh API lawan api: sama sesudah NFKC
# sekaligus pelipatan kapital
"$BIN" --output "$TMP/hasil117-api" \
  "$TMP/nfkc117-sumber/repo-a" \
  "$TMP/nfkc117-sumber/repo-b" \
  --nama "$API117" --nama api --json \
  > "$TMP/out117-api.json" 2>/dev/null
KODE117=$?
[ "$KODE117" -eq 1 ] \
  || gagal "lebar penuh API+api exit-nya $KODE117, harusnya 1"
grep -q '"code":"path_normalization_collision"' "$TMP/out117-api.json" \
  || gagal "lebar penuh API+api kodenya salah"
grep -qF "$API117" "$TMP/out117-api.json" \
  || gagal "pesan API tidak menyebut nama lebar penuh persis"
grep -qF 'U+FF21' "$TMP/out117-api.json" \
  || gagal "pesan API tidak menyebut U+FF21"
grep -qF "menjadi 'api'" "$TMP/out117-api.json" \
  || gagal "pesan API tidak menyebut bentuk bersama api"
[ ! -e "$TMP/hasil117-api" ] \
  || gagal "lebar penuh API+api meninggalkan output"
# lebar penuh API lawan API: sama persis bentuk
# NFKC-nya
"$BIN" --output "$TMP/hasil117-api-kapital" \
  "$TMP/nfkc117-sumber/repo-a" \
  "$TMP/nfkc117-sumber/repo-b" \
  --nama "$API117" --nama API --json \
  > "$TMP/out117-api-kapital.json" 2>/dev/null
KODE117=$?
[ "$KODE117" -eq 1 ] \
  || gagal "lebar penuh API+API exit-nya $KODE117, harusnya 1"
grep -q '"code":"path_normalization_collision"' \
  "$TMP/out117-api-kapital.json" \
  || gagal "lebar penuh API+API kodenya salah"
grep -qF "menjadi 'API'" "$TMP/out117-api-kapital.json" \
  || gagal "pesan API kapital tidak menyebut bentuk NFKC API"
[ ! -e "$TMP/hasil117-api-kapital" ] \
  || gagal "lebar penuh API+API meninggalkan output"
# tiga repo, pasangan bentrok posisi kedua-ketiga
"$BIN" --output "$TMP/hasil117-tiga" \
  "$TMP/nfkc117-sumber/repo-a" \
  "$TMP/nfkc117-sumber/repo-b" \
  "$TMP/nfkc117-sumber/repo-c" \
  --nama bar --nama "$LIG117" --nama file --json \
  > "$TMP/out117-tiga.json" 2>/dev/null
KODE117=$?
[ "$KODE117" -eq 1 ] \
  || gagal "tiga repo ligatur exit-nya $KODE117, harusnya 1"
grep -q '"code":"path_normalization_collision"' "$TMP/out117-tiga.json" \
  || gagal "tiga repo ligatur kodenya salah"
[ ! -e "$TMP/hasil117-tiga" ] \
  || gagal "tiga repo ligatur meninggalkan output"
# bentuk dua repo --nama-a/--nama-b
"$BIN" "$TMP/nfkc117-sumber/repo-a" \
  "$TMP/nfkc117-sumber/repo-b" "$TMP/hasil117-ab" \
  --nama-a "$LIG117" --nama-b file --json \
  > "$TMP/out117-ab.json" 2>/dev/null
KODE117=$?
[ "$KODE117" -eq 1 ] \
  || gagal "--nama-a/b ligatur exit-nya $KODE117, harusnya 1"
grep -q '"code":"path_normalization_collision"' "$TMP/out117-ab.json" \
  || gagal "--nama-a/b ligatur kodenya salah"
[ ! -e "$TMP/hasil117-ab" ] \
  || gagal "--nama-a/b ligatur meninggalkan output"
# --dry-run --json: kode sama, tidak menulis
"$BIN" --output "$TMP/hasil117-dry" \
  "$TMP/nfkc117-sumber/repo-a" \
  "$TMP/nfkc117-sumber/repo-b" \
  --nama "$API117" --nama api --dry-run --json \
  > "$TMP/out117-dry.json" 2>/dev/null
KODE117=$?
[ "$KODE117" -eq 1 ] \
  || gagal "dry-run API exit-nya $KODE117, harusnya 1"
grep -q '"dry_run":true' "$TMP/out117-dry.json" \
  || gagal "dry-run API bukan bentuk dry-run"
grep -q '"code":"path_normalization_collision"' "$TMP/out117-dry.json" \
  || gagal "dry-run API kodenya salah"
[ ! -e "$TMP/hasil117-dry" ] \
  || gagal "dry-run API membuat output"
# --from: folder sumber ligatur file lawan file,
# nama turunan akhirnya bentrok sesudah NFKC
buat_repo "nfkc117-from/$LIG117" "isi ligatur from"
buat_repo "nfkc117-from/file" "isi file from"
"$BIN" --output "$TMP/hasil117-from" \
  --from "$TMP/nfkc117-from" --json \
  > "$TMP/out117-from.json" 2>/dev/null
KODE117=$?
[ "$KODE117" -eq 1 ] \
  || gagal "--from ligatur exit-nya $KODE117, harusnya 1"
grep -q '"code":"path_normalization_collision"' "$TMP/out117-from.json" \
  || gagal "--from ligatur kodenya salah"
[ ! -e "$TMP/hasil117-from" ] \
  || gagal "--from ligatur meninggalkan output"
# nama tunggal ligatur yang tidak bentrok lolos
# persis byte-nya, tidak ditulis ulang jadi file
"$BIN" --output "$TMP/hasil117-ligatur-tunggal" \
  "$TMP/nfkc117-sumber/repo-a" \
  "$TMP/nfkc117-sumber/repo-b" \
  --nama "$LIG117" --nama tujuan-b > /dev/null \
  || gagal "gabung nama ligatur tunggal gagal"
[ "$(cat "$TMP/hasil117-ligatur-tunggal/$LIG117/isi.txt")" = "isi A117" ] \
  || gagal "isi folder ligatur tunggal salah"
[ ! -e "$TMP/hasil117-ligatur-tunggal/file" ] \
  || gagal "nama ligatur tunggal ditulis ulang jadi file"
git -C "$TMP/hasil117-ligatur-tunggal" -c core.quotepath=false \
  ls-tree --name-only HEAD | grep -Fxq "$LIG117" \
  || gagal "pohon git tidak memuat nama ligatur persis"
# nama tunggal lebar penuh API lolos persis,
# tidak ditulis ulang jadi API/api
"$BIN" --output "$TMP/hasil117-api-tunggal" \
  "$TMP/nfkc117-sumber/repo-a" \
  "$TMP/nfkc117-sumber/repo-b" \
  --nama "$API117" --nama tujuan-b > /dev/null \
  || gagal "gabung nama lebar penuh tunggal gagal"
[ "$(cat "$TMP/hasil117-api-tunggal/$API117/isi.txt")" = "isi A117" ] \
  || gagal "isi folder lebar penuh tunggal salah"
[ ! -e "$TMP/hasil117-api-tunggal/API" ] \
  || gagal "nama lebar penuh tunggal ditulis ulang jadi API"
[ ! -e "$TMP/hasil117-api-tunggal/api" ] \
  || gagal "nama lebar penuh tunggal ditulis ulang jadi api"
# ligatur file lawan files: bentuk NFKC tetap
# beda, lolos
"$BIN" --output "$TMP/hasil117-files" \
  "$TMP/nfkc117-sumber/repo-a" \
  "$TMP/nfkc117-sumber/repo-b" \
  --nama "$LIG117" --nama files > /dev/null \
  || gagal "gabung ligatur+files harusnya lolos"
[ "$(cat "$TMP/hasil117-files/files/isi.txt")" = "isi B117" ] \
  || gagal "isi folder files salah"
# --verify tidak ikut: hasil yang foldernya
# ligatur file dan file tetap lolos diverifikasi
cp -r "$TMP/hasil117-ligatur-tunggal" "$TMP/verif117"
git -C "$TMP/verif117" mv tujuan-b file
git -C "$TMP/verif117" commit -qm "ganti nama tujuan-b jadi file"
"$BIN" --verify "$TMP/verif117" \
  "$TMP/nfkc117-sumber/repo-a" \
  "$TMP/nfkc117-sumber/repo-b" \
  --nama "$LIG117" --nama file --json \
  > "$TMP/out117-verify.json" \
  || gagal "verify folder ligatur+file harusnya lolos"
grep -q '"ok":true' "$TMP/out117-verify.json" \
  || gagal "verify folder ligatur+file tidak ok"
# permukaan: help, man, completion, README
# menyebut sejak 0.85.0
"$BIN" --help > "$TMP/help117.txt" || gagal "help 117 gagal"
grep -qF 'since 0.85.0' "$TMP/help117.txt" \
  || gagal "help tidak menyebut sejak 0.85.0"
"$BIN" --man > "$TMP/man117.txt" || gagal "man 117 gagal"
grep -qF 'since 0.85.0' "$TMP/man117.txt" \
  || gagal "man tidak menyebut sejak 0.85.0"
"$BIN" --completion zsh > "$TMP/comp117.zsh" \
  || gagal "completion zsh 117 gagal"
grep -qF 'since 0.85.0' "$TMP/comp117.zsh" \
  || gagal "completion zsh tidak menyebut sejak 0.85.0"
"$BIN" --completion fish > "$TMP/comp117.fish" \
  || gagal "completion fish 117 gagal"
grep -qF 'since 0.85.0' "$TMP/comp117.fish" \
  || gagal "completion fish tidak menyebut sejak 0.85.0"
grep -qF 'since 0.85.0' "$AKAR/README.md" \
  || gagal "README tidak menyebut sejak 0.85.0"
grep -qF 'same after Unicode NFKC compatibility normalisation' \
  "$AKAR/README.md" \
  || gagal "README tabel kode galat belum NFKC"


# --- 118. bentrok lipatan kapital penuh Unicode
# antar nama folder tujuan (0.86.0, tim
# Zeus+Aegir+Ra, ares/poseidon/apollo/
# hephaestus/gna/tefnut/fuxi/isis): eszett
# lawan ss, eszett kapital lawan ss, strasse
# eszett lawan STRASSE, sigma akhir lawan
# sigma, dan Sigma kapital lawan sigma akhir
# ditolak path_case_collision sebelum menulis,
# pesan menyebut kedua nama asli dan sama
# sesudah lipatan kapital penuh Unicode; nama
# tunggal tidak ditulis ulang; pasangan yang
# juga butuh NFKC tetap
# path_normalization_collision;
# confusable/homoglyph di luar cakupan;
# --verify tidak ikut menolak.
buat_repo lipat118-sumber/repo-a "isi A118"
buat_repo lipat118-sumber/repo-b "isi B118"
buat_repo lipat118-sumber/repo-c "isi C118"
ESZETT118=$(python3 -c "print(chr(0xdf))")
ESZETTK118=$(python3 -c "print(chr(0x1e9e))")
STRASSE118=$(python3 -c "print('stra'+chr(0xdf)+'e')")
SIGMAA118=$(python3 -c "print(chr(0x3c2))")
SIGMA118=$(python3 -c "print(chr(0x3c3))")
SIGMAK118=$(python3 -c "print(chr(0x3a3))")
mkdir -p "$TMP/lipat118-induk"
"$BIN" --output "$TMP/lipat118-induk/hasil" \
  "$TMP/lipat118-sumber/repo-a" \
  "$TMP/lipat118-sumber/repo-b" \
  --nama "$ESZETT118" --nama ss --json \
  > "$TMP/out118.json" 2>/dev/null
KODE118=$?
[ "$KODE118" -eq 1 ] \
  || gagal "eszett+ss exit-nya $KODE118, harusnya 1"
grep -q '"code":"path_case_collision"' "$TMP/out118.json" \
  || gagal "eszett+ss kodenya bukan path_case_collision"
grep -qF "'$ESZETT118'" "$TMP/out118.json" \
  || gagal "pesan eszett tidak menyebut nama eszett persis"
grep -qF "'ss'" "$TMP/out118.json" \
  || gagal "pesan eszett tidak menyebut nama ss persis"
grep -qF 'sama sesudah lipatan kapital penuh Unicode' \
  "$TMP/out118.json" \
  || gagal "pesan eszett tidak menyebut lipatan kapital penuh Unicode"
grep -qF "menjadi 'ss'" "$TMP/out118.json" \
  || gagal "pesan eszett tidak menyebut bentuk lipatan ss"
[ -z "$(find "$TMP/lipat118-induk" -mindepth 1)" ] \
  || gagal "eszett+ss meninggalkan berkas di folder induk"
[ -z "$(git -C "$TMP/lipat118-sumber/repo-a" status --porcelain)" ] \
  || gagal "sumber A118 berubah sesudah penolakan"
[ -z "$(git -C "$TMP/lipat118-sumber/repo-b" status --porcelain)" ] \
  || gagal "sumber B118 berubah sesudah penolakan"
# pasangan wajib lain, bentuk teks dan json
for PASANGAN118 in \
  "$ESZETTK118 ss" "$STRASSE118 STRASSE" \
  "$SIGMAA118 $SIGMA118" "$SIGMAK118 $SIGMAA118" \
  "$SIGMA118 $SIGMAA118"; do
  set -- $PASANGAN118
  "$BIN" --output "$TMP/hasil118-pasangan" \
    "$TMP/lipat118-sumber/repo-a" \
    "$TMP/lipat118-sumber/repo-b" \
    --nama "$1" --nama "$2" --json \
    > "$TMP/out118-pasangan.json" 2>/dev/null
  KODE118=$?
  [ "$KODE118" -eq 1 ] \
    || gagal "pasangan lipatan $1+$2 exit-nya $KODE118, harusnya 1"
  grep -q '"code":"path_case_collision"' \
    "$TMP/out118-pasangan.json" \
    || gagal "pasangan lipatan $1+$2 kodenya bukan path_case_collision"
  grep -qF "'$1'" "$TMP/out118-pasangan.json" \
    || gagal "pesan pasangan lipatan tidak menyebut $1 persis"
  grep -qF "'$2'" "$TMP/out118-pasangan.json" \
    || gagal "pesan pasangan lipatan tidak menyebut $2 persis"
  grep -qF 'sama sesudah lipatan kapital penuh Unicode' \
    "$TMP/out118-pasangan.json" \
    || gagal "pesan pasangan lipatan $1+$2 tidak menyebut lipatan penuh"
  [ ! -e "$TMP/hasil118-pasangan" ] \
    || gagal "pasangan lipatan $1+$2 meninggalkan output"
done
# urutan ditukar, bentuk teks
"$BIN" --output "$TMP/hasil118-tukar" \
  "$TMP/lipat118-sumber/repo-a" \
  "$TMP/lipat118-sumber/repo-b" \
  --nama ss --nama "$ESZETT118" \
  > "$TMP/out118-tukar.txt" 2>&1
KODE118=$?
[ "$KODE118" -eq 1 ] \
  || gagal "ss+eszett exit-nya $KODE118, harusnya 1"
grep -qF "$ESZETT118" "$TMP/out118-tukar.txt" \
  || gagal "pesan tukar tidak menyebut nama eszett persis"
[ ! -e "$TMP/hasil118-tukar" ] \
  || gagal "ss+eszett meninggalkan output"
# tiga repo, pasangan bentrok posisi kedua-ketiga
"$BIN" --output "$TMP/hasil118-tiga" \
  "$TMP/lipat118-sumber/repo-a" \
  "$TMP/lipat118-sumber/repo-b" \
  "$TMP/lipat118-sumber/repo-c" \
  --nama bar --nama "$SIGMAA118" --nama "$SIGMA118" --json \
  > "$TMP/out118-tiga.json" 2>/dev/null
KODE118=$?
[ "$KODE118" -eq 1 ] \
  || gagal "tiga repo sigma exit-nya $KODE118, harusnya 1"
grep -q '"code":"path_case_collision"' "$TMP/out118-tiga.json" \
  || gagal "tiga repo sigma kodenya salah"
[ ! -e "$TMP/hasil118-tiga" ] \
  || gagal "tiga repo sigma meninggalkan output"
# bentuk dua repo --nama-a/--nama-b
"$BIN" "$TMP/lipat118-sumber/repo-a" \
  "$TMP/lipat118-sumber/repo-b" "$TMP/hasil118-ab" \
  --nama-a "$STRASSE118" --nama-b STRASSE --json \
  > "$TMP/out118-ab.json" 2>/dev/null
KODE118=$?
[ "$KODE118" -eq 1 ] \
  || gagal "--nama-a/b strasse exit-nya $KODE118, harusnya 1"
grep -q '"code":"path_case_collision"' "$TMP/out118-ab.json" \
  || gagal "--nama-a/b strasse kodenya salah"
[ ! -e "$TMP/hasil118-ab" ] \
  || gagal "--nama-a/b strasse meninggalkan output"
# --dry-run --json: kode sama, tidak menulis
"$BIN" --output "$TMP/hasil118-dry" \
  "$TMP/lipat118-sumber/repo-a" \
  "$TMP/lipat118-sumber/repo-b" \
  --nama "$ESZETT118" --nama ss --dry-run --json \
  > "$TMP/out118-dry.json" 2>/dev/null
KODE118=$?
[ "$KODE118" -eq 1 ] \
  || gagal "dry-run eszett exit-nya $KODE118, harusnya 1"
grep -q '"dry_run":true' "$TMP/out118-dry.json" \
  || gagal "dry-run eszett bukan bentuk dry-run"
grep -q '"code":"path_case_collision"' "$TMP/out118-dry.json" \
  || gagal "dry-run eszett kodenya salah"
[ ! -e "$TMP/hasil118-dry" ] \
  || gagal "dry-run eszett membuat output"
# --from: folder sumber eszett lawan ss, nama
# turunan akhirnya bentrok sesudah lipatan penuh
buat_repo "lipat118-from/$ESZETT118" "isi eszett from"
buat_repo "lipat118-from/ss" "isi ss from"
"$BIN" --output "$TMP/hasil118-from" \
  --from "$TMP/lipat118-from" --json \
  > "$TMP/out118-from.json" 2>/dev/null
KODE118=$?
[ "$KODE118" -eq 1 ] \
  || gagal "--from eszett exit-nya $KODE118, harusnya 1"
grep -q '"code":"path_case_collision"' "$TMP/out118-from.json" \
  || gagal "--from eszett kodenya salah"
[ ! -e "$TMP/hasil118-from" ] \
  || gagal "--from eszett meninggalkan output"
# pasangan yang juga butuh NFKC tetap bentrok
# normalisasi, bukan digeser jadi bentrok
# kapital: SS lebar penuh lawan eszett
SSLEBAR118=$(python3 -c "print(chr(0xff33)+chr(0xff33))")
"$BIN" --output "$TMP/hasil118-nfkc" \
  "$TMP/lipat118-sumber/repo-a" \
  "$TMP/lipat118-sumber/repo-b" \
  --nama "$SSLEBAR118" --nama "$ESZETT118" --json \
  > "$TMP/out118-nfkc.json" 2>/dev/null
KODE118=$?
[ "$KODE118" -eq 1 ] \
  || gagal "SS lebar penuh+eszett exit-nya $KODE118, harusnya 1"
grep -q '"code":"path_normalization_collision"' \
  "$TMP/out118-nfkc.json" \
  || gagal "SS lebar penuh+eszett kodenya bukan path_normalization_collision"
[ ! -e "$TMP/hasil118-nfkc" ] \
  || gagal "SS lebar penuh+eszett meninggalkan output"
# nama tunggal eszett dan sigma akhir yang
# tidak bentrok lolos persis byte-nya, tidak
# ditulis ulang jadi ss atau sigma
"$BIN" --output "$TMP/hasil118-tunggal" \
  "$TMP/lipat118-sumber/repo-a" \
  "$TMP/lipat118-sumber/repo-b" \
  --nama "$ESZETT118" --nama "$SIGMAA118" > /dev/null \
  || gagal "gabung nama eszett+sigma akhir tunggal gagal"
[ "$(cat "$TMP/hasil118-tunggal/$ESZETT118/isi.txt")" = "isi A118" ] \
  || gagal "isi folder eszett tunggal salah"
[ "$(cat "$TMP/hasil118-tunggal/$SIGMAA118/isi.txt")" = "isi B118" ] \
  || gagal "isi folder sigma akhir tunggal salah"
[ ! -e "$TMP/hasil118-tunggal/ss" ] \
  || gagal "nama eszett tunggal ditulis ulang jadi ss"
[ ! -e "$TMP/hasil118-tunggal/$SIGMA118" ] \
  || gagal "nama sigma akhir tunggal ditulis ulang jadi sigma"
git -C "$TMP/hasil118-tunggal" -c core.quotepath=false \
  ls-tree --name-only HEAD | grep -Fxq "$ESZETT118" \
  || gagal "pohon git tidak memuat nama eszett persis"
git -C "$TMP/hasil118-tunggal" -c core.quotepath=false \
  ls-tree --name-only HEAD | grep -Fxq "$SIGMAA118" \
  || gagal "pohon git tidak memuat nama sigma akhir persis"
# confusable tabel terbatas sejak 0.87.0: a
# Kiril lawan a Latin ditolak, nama Kiril utuh
# tanpa pasangan tetap lolos
AKIRIL118=$(python3 -c "print(chr(0x430))")
"$BIN" --output "$TMP/hasil118-kiril" \
  "$TMP/lipat118-sumber/repo-a" \
  "$TMP/lipat118-sumber/repo-b" \
  --nama "$AKIRIL118" --nama a --json \
  > "$TMP/out118-kiril.json" 2>/dev/null
KODE118=$?
[ "$KODE118" -eq 1 ] \
  || gagal "a Kiril+a Latin exit-nya $KODE118, harusnya 1"
grep -q '"code":"path_confusable_collision"' \
  "$TMP/out118-kiril.json" \
  || gagal "a Kiril+a Latin kodenya bukan path_confusable_collision"
[ ! -e "$TMP/hasil118-kiril" ] \
  || gagal "a Kiril+a Latin meninggalkan output"
# --verify tidak ikut: hasil yang foldernya
# eszett dan ss tetap lolos diverifikasi
cp -r "$TMP/hasil118-tunggal" "$TMP/verif118"
git -C "$TMP/verif118" mv "$SIGMAA118" ss
git -C "$TMP/verif118" commit -qm "ganti nama sigma akhir jadi ss"
"$BIN" --verify "$TMP/verif118" \
  "$TMP/lipat118-sumber/repo-a" \
  "$TMP/lipat118-sumber/repo-b" \
  --nama "$ESZETT118" --nama ss --json \
  > "$TMP/out118-verify.json" \
  || gagal "verify folder eszett+ss harusnya lolos"
grep -q '"ok":true' "$TMP/out118-verify.json" \
  || gagal "verify folder eszett+ss tidak ok"
# permukaan: help, man, completion, README
# menyebut sejak 0.86.0 dan lipatan penuh
"$BIN" --help > "$TMP/help118.txt" || gagal "help 118 gagal"
grep -qF 'since 0.86.0' "$TMP/help118.txt" \
  || gagal "help tidak menyebut sejak 0.86.0"
grep -qF 'full Unicode case folding' "$TMP/help118.txt" \
  || gagal "help tidak menyebut full Unicode case folding"
grep -qF 'confusable/homoglyph' "$TMP/help118.txt" \
  || gagal "help tidak menyebut confusable/homoglyph di luar cakupan"
"$BIN" --man > "$TMP/man118.txt" || gagal "man 118 gagal"
grep -qF 'since 0.86.0' "$TMP/man118.txt" \
  || gagal "man tidak menyebut sejak 0.86.0"
grep -qF 'full Unicode case folding' "$TMP/man118.txt" \
  || gagal "man tidak menyebut full Unicode case folding"
"$BIN" --completion zsh > "$TMP/comp118.zsh" \
  || gagal "completion zsh 118 gagal"
grep -qF 'since 0.86.0' "$TMP/comp118.zsh" \
  || gagal "completion zsh tidak menyebut sejak 0.86.0"
"$BIN" --completion fish > "$TMP/comp118.fish" \
  || gagal "completion fish 118 gagal"
grep -qF 'since 0.86.0' "$TMP/comp118.fish" \
  || gagal "completion fish tidak menyebut sejak 0.86.0"
grep -qF 'since 0.86.0' "$AKAR/README.md" \
  || gagal "README tidak menyebut sejak 0.86.0"
grep -qF 'same after full Unicode case folding' \
  "$AKAR/README.md" \
  || gagal "README tabel kode galat belum lipatan penuh"
grep -qF 'Confusable or homoglyph' "$AKAR/README.md" \
  || gagal "README tidak menyebut confusable/homoglyph di luar cakupan"

[ "$("$BIN" --version)" = "hiji 0.87.0" ] || gagal "version bukan hiji 0.87.0"
cd "$TMP"

echo "SEMUA TES LULUS"
