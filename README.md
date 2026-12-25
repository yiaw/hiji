# gabung-repo

Program CLI Rust buat menggabungkan repo A dan repo B jadi satu repo utuh. Isi tiap repo masuk foldernya sendiri, riwayat commit dua-duanya tetap bisa ditelusuri dari repo hasil.

Dibuat cluster Zeus: Hephaestus inti kode, Ares desain CLI, Kratos skrip tes, Loki review keamanan, Zeus kepala dan validasi akhir.

## Pakai

```bash
gabung-repo <repo-a> <repo-b> <folder-output> \
  [--nama-a <folder>] [--nama-b <folder>] \
  [--branch-a <branch>] [--branch-b <branch>]
```

Repo boleh path lokal atau URL git. Nama folder default dari nama repo, kalau bentrok dibuat beda otomatis. Branch default branch utama repo sumber. Folder output yang sudah berisi ditolak, tidak ditimpa. Program tidak push sendiri; di akhir dia mencetak ringkasan dan langkah push manual.

Contoh:

```bash
gabung-repo ~/proyek/undangi ~/proyek/kedatangan ~/proyek/gabungan
```

Hasilnya repo baru di `~/proyek/gabungan` berisi folder `undangi/` dan `kedatangan/`, commit gabungannya berparent dari kedua repo.

## Bangun dan tes

```bash
cargo build --release
./tes-gabung-repo.sh
```

Tes memeriksa isi kedua folder, riwayat commit terbawa, commit gabungan berparent dua, branch khusus, output berisi ditolak, nama bentrok, nama kustom, dan repo sumber tidak berubah.
