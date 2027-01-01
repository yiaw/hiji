use std::env;
use std::ffi::OsString;
use std::fs;
use std::path::{Path, PathBuf};
use std::io::{IsTerminal, Read, Write};
use std::process::{Command, ExitCode, Stdio};

use unicode_normalization::UnicodeNormalization;

/// Daftar kanonis kode galat yang bisa keluar
/// dari hiji (run 31 Des 2026 20.01, tim
/// Zeus+Aegir+Ra): satu-satunya daftar yang
/// dibandingkan tes ke tabel kode galat di
/// README, urut tahap eksekusi (argumen,
/// preflight/sumber, gabung, verify folder,
/// verify bundle, alasan pointer LFS). Kode
/// baru yang dikeluarkan harus masuk sini dan
/// ke tabel README pada perubahan yang sama;
/// tes tabel_kode_galat_readme_konsisten
/// menjaga keduanya tidak basi diam-diam.
// Dipakai tes konsistensi tabel README; di
// binary rilis memang tidak dibaca runtime.
#[allow(dead_code)]
const KODE_GALAT: &[&str] = &[
    // Arguments (refused before anything is written)
    "invalid_man",
    "invalid_completion",
    "invalid_color",
    "invalid_verbose",
    "invalid_quiet",
    "invalid_progress",
    "invalid_verbose_quiet",
    "invalid_progress_quiet",
    "invalid_quiet_json",
    "invalid_from",
    "duplicate_source",
    "invalid_folder_name",
    "folder_name_collision",
    "path_case_collision",
    "path_normalization_collision",
    "path_confusable_collision",
    "output_inside_source",
    "invalid_message",
    "invalid_message_file",
    "invalid_message_template",
    "invalid_allow_empty_message",
    "invalid_edit",
    "invalid_author",
    "invalid_committer",
    "invalid_date",
    "invalid_author_date",
    "invalid_committer_date",
    "invalid_trailer",
    "invalid_signoff",
    "invalid_signoff_identity",
    "invalid_co_author",
    "invalid_gpg_sign",
    "invalid_gpg_key",
    "invalid_signing_format",
    "invalid_output_branch",
    "invalid_origin",
    "invalid_remote",
    "duplicate_remote",
    "invalid_tag",
    "invalid_tag_message",
    "invalid_encoding",
    "invalid_cleanup",
    "invalid_log",
    "invalid_config",
    "invalid_description",
    "invalid_object_format",
    "invalid_bare",
    "invalid_template",
    "invalid_separate_git_dir",
    "invalid_no_checkout",
    "invalid_shared",
    "invalid_ref_format",
    "invalid_ref_storage",
    "ref_format_unsupported",
    "invalid_note",
    "invalid_reflog_message",
    "invalid_depth",
    "invalid_filter",
    "invalid_jobs",
    "invalid_timeout",
    "invalid_retry",
    "invalid_ip_version",
    "invalid_bundle",
    "invalid_archive",
    "invalid_archive_sha256",
    "invalid_stat",
    "invalid_verify_dry_run",
    "invalid_strict",
    // Preflight and source resolution (nothing written yet)
    "git_unavailable",
    "output_not_folder",
    "output_not_empty",
    "output_unwritable",
    "edit_failed",
    "shallow_source",
    "branch_not_found",
    "source_unavailable",
    "fetch_timeout",
    // Merge execution (the half-made output is cleaned up, so the run can be repeated after fixing the cause)
    "merge_failed",
    "ref_format_failed",
    "template_failed",
    "remote_failed",
    "config_failed",
    "description_failed",
    "note_failed",
    "tag_failed",
    "gpg_sign_failed",
    "bundle_failed",
    "archive_format_unsupported",
    "archive_failed",
    "stat_failed_after_merge",
    // Verify (folder form; several of these also apply to the bundle form)
    "output_missing",
    "output_not_repo",
    "output_no_commits",
    "output_shallow",
    "trailer_missing",
    "trailer_unknown_object",
    "merge_commit_not_found",
    "folder_missing",
    "folder_changed",
    "source_moved",
    "history_unreachable",
    "fsck_failed",
    "invalid_lfs_pointer",
    "lfs_pointer_unverified",
    "lfs_scan_incomplete",
    "submodule_gitlink_unverified",
    "submodule_scan_incomplete",
    "symlink_unverified",
    "symlink_scan_incomplete",
    "stat_failed",
    // Verify a bundle file
    "bundle_not_found",
    "bundle_unreadable",
    "bundle_invalid",
    "bundle_corrupt",
    "bundle_prerequisite_missing",
    "bundle_temp_failed",
    "bundle_shallow",
    "trailer_invalid",
    // Git LFS pointer reasons (the reason field of invalid_lfs_pointers entries, under invalid_lfs_pointer)
    "invalid_line",
    "invalid_oid",
    "invalid_size",
    "missing_oid",
    "missing_size",
];

struct Source {
    repo: String,
    nama: Option<String>,
    branch: Option<String>,
}

/// Mode warna keluaran manusia (--color, run 28 Des
/// 12.01, tim Zeus+Aegir+Ra, kontrak kepala Aegir,
/// masukan Hephaestus/Gefjun): Auto bawaan, Always
/// dari --color telanjang atau --color=always,
/// Never dari --color=never.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum ModeWarna {
    Auto,
    Always,
    Never,
}

struct Args {
    sources: Vec<Source>,
    /// Output persis seperti diberikan user:
    /// bentuk ini yang tampil di ringkasan
    /// manusia, --verbose, dan field "output"
    /// JSON (gabung/dry-run/verify/gagal), tidak
    /// pernah diganti bentuk absolutnya.
    output: PathBuf,
    /// Output yang sama diselesaikan jadi path
    /// absolut sekali dari cwd awal saat parse
    /// (run 28 Des 22.01, perbaikan --jobs output
    /// relatif): semua operasi filesystem/git
    /// memakai bentuk ini, termasuk staging
    /// paralel di dalam git-dir output dan impor
    /// staging yang jalan dengan cwd di output.
    /// Dulu staging relatif (mis. out/.git/...)
    /// ditafsir ulang dari dalam output saat
    /// impor, jadi --jobs 2 output relatif gagal
    /// padahal --jobs 1 lolos. Kode gagal buat
    /// output yang tidak bisa dibuat tetap
    /// output_unwritable seperti skema kode
    /// snake_case yang ada, bukan kode baru.
    output_abs: PathBuf,
    dry_run: bool,
    verify: bool,
    /// --strict cuma bareng --verify: folder berubah dan
    /// sumber bergerak dari trailer jadi gagal (kontrak
    /// Aegir), sumber kosong tetap sah.
    strict: bool,
    json: bool,
    /// Senyap (--quiet/-q, run 28 Des 10.01, tim
    /// Zeus+Aegir+Ra, core Artemis/Ran/Tefnut,
    /// kontrak kepala Aegir): menekan keluaran
    /// manusia sukses di stdout (gabung, dry-run,
    /// verify sukses jadi stdout kosong exit 0),
    /// error tetap di stderr dengan exit code yang
    /// sama. Tanpa nilai dan sekali saja; bernilai
    /// dicatat quiet_nilai dan berulang quiet_dobel,
    /// keduanya ditolak invalid_quiet di real_main
    /// sebelum menulis (bukan idempoten usul
    /// Artemis). Bareng --json ditolak
    /// invalid_quiet_json sesudah bentuk quiet
    /// diperiksa, jadi skema JSON tidak berubah dan
    /// field quiet tidak tampil di JSON (Ran).
    /// Bareng --verify dan --dry-run sah. Tanpa
    /// flag perilaku lama persis.
    quiet: bool,
    quiet_dobel: bool,
    quiet_nilai: bool,
    /// Rincian (--verbose/-v, run 28 Des 11.01, tim
    /// Zeus+Aegir+Ra, kontrak Aegir/Ra/Kratos/Ran/
    /// Vor): diagnostik rincian per sumber
    /// (sumber/folder/branch/commit/jumlah commit),
    /// output, dan commit gabungan atau rencana
    /// dry-run/verify ke stderr saja. Stdout manusia
    /// dan JSON persis sama seperti tanpa flag, dan
    /// field verbose tidak tampil di JSON. Sah
    /// bareng --json (stdout tetap murni), --verify,
    /// dan --dry-run. Tanpa nilai dan sekali saja;
    /// bernilai dicatat verbose_nilai dan berulang
    /// verbose_dobel, keduanya ditolak
    /// invalid_verbose di real_main sebelum menulis.
    /// Bareng --quiet/-q ditolak
    /// invalid_verbose_quiet, termasuk gabungan
    /// -vq/-qv yang dibaca sebagai dua flag itu.
    /// Presedensi: bentuk verbose yang salah
    /// dilaporkan lebih dulu, konflik quiet
    /// sesudahnya. Kegagalan flag ini sendiri tidak
    /// mengeluarkan diagnostik verbose, dan verbose
    /// tidak pernah mencetak sukses palsu. Tanpa
    /// flag perilaku lama persis.
    verbose: bool,
    verbose_dobel: bool,
    verbose_nilai: bool,
    /// Warna keluaran manusia (--color[=<always|auto|
    /// never>], run 28 Des 12.01, kontrak kepala
    /// Aegir, masukan Hephaestus/Gefjun): telanjang
    /// berarti always seperti git, nilai lain dan
    /// pengulangan ditolak invalid_color sebelum
    /// menulis. Bawaan auto: warna hanya kalau
    /// keluaran tujuannya terminal (stdout buat
    /// ringkasan, stderr buat verbose/error dinilai
    /// terpisah), NO_COLOR ada (nilai apa pun,
    /// termasuk kosong) atau TERM=dumb mematikan
    /// auto, sedangkan always menang atas keduanya.
    /// Yang diwarnai cuma label mode/status/error
    /// (beres, Dry run, verify lolos/GAGAL, verbose:,
    /// waduh), data seperti path/nama/hash/nilai
    /// tetap polos, kode invalid_... tetap teks
    /// polos yang bisa dicari mesin, dan tiap kode
    /// ANSI ditutup reset sebelum data sesudahnya.
    /// Bareng --json stdout JSON murni tanpa ANSI
    /// dan tanpa field color; bareng --quiet/
    /// --verbose/--verify/--dry-run sah (quiet tetap
    /// menekan ringkasan, error stderr tetap bisa
    /// berwarna). Tanpa flag dan bukan terminal
    /// perilaku lama persis byte-for-byte.
    color: ModeWarna,
    color_dobel: bool,
    color_nilai_salah: bool,
    /// Kemajuan tahap (--progress/--no-progress, run
    /// 28 Des 13.01, tim Zeus+Aegir+Ra, kontrak
    /// kepala Aegir+Ra, core Poseidon+Mani): baris
    /// teks polos per tahap ke stderr saja, format
    /// "hiji: progress <tahap>/<total> <label>",
    /// tanpa ANSI dan tanpa carriage return, label
    /// dry-run menyebut dry-run, dan baris done
    /// terakhir cuma kalau benar-benar sukses
    /// (gagal tidak ada done palsu, galat tetap
    /// baris terakhir). Tanpa flag kemajuan cuma
    /// tampil kalau stderr terminal dan tidak
    /// --quiet; --progress memaksa tampil juga ke
    /// berkas, --no-progress mematikan di terminal
    /// maupun berkas. Tanpa flag dan stderr bukan
    /// terminal keluaran lama persis byte-for-byte.
    /// Tanpa nilai dan masing-masing sekali saja,
    /// tidak boleh dua-duanya: bernilai, berulang,
    /// dan dua-duanya ditolak invalid_progress di
    /// real_main sebelum menulis, presedensi bentuk
    /// menurut token malformed pertama seperti flag
    /// lain, baru sesudahnya konflik --progress
    /// bareng --quiet/-q ditolak
    /// invalid_progress_quiet (--no-progress bareng
    /// --quiet sah). Sah bareng --json (stdout satu
    /// JSON murni, field progress tidak tampil di
    /// JSON), --verbose, --color (baris kemajuan
    /// tetap polos), --verify, dan --dry-run. Exit
    /// code tidak berubah, dan kegagalan awal
    /// sebelum pekerjaan mulai tidak mengeluarkan
    /// baris kemajuan sama sekali.
    progress: bool,
    progress_dobel: bool,
    progress_nilai: bool,
    no_progress: bool,
    no_progress_dobel: bool,
    no_progress_nilai: bool,
    progress_keduanya: bool,
    /// Bentuk/nilai salah pertama di antara
    /// --color/--quiet/--verbose/--progress/
    /// --no-progress menurut urutan tokennya
    /// (kontrak Aegir): "color_nilai",
    /// "color_dobel", "quiet_nilai", "quiet_dobel",
    /// "verbose_nilai", "verbose_dobel",
    /// "progress_nilai", "progress_dobel",
    /// "no_progress_nilai", "no_progress_dobel",
    /// atau "progress_keduanya". Pengulangan
    /// --color malformed pada kemunculan keduanya,
    /// dan --progress bareng --no-progress malformed
    /// pada token kedua dari pasangan itu. Error
    /// bentuk dilaporkan menurut token malformed
    /// pertama ini, baru sesudahnya konflik
    /// (verbose+quiet, progress+quiet, quiet+json).
    bentuk_salah_pertama: Option<&'static str>,
    message: Option<String>,
    /// Berkas pesan commit gabungan (--message-file/-F);
    /// isinya dibaca dan divalidasi sebelum menulis lalu
    /// menjadi message efektif, path-nya tampil di JSON.
    message_file: Option<String>,
    /// Path absolut --message-file, diselesaikan
    /// sekali dari cwd awal saat parse (run 28 Des
    /// 23.01, audit path relatif argumen berkas/
    /// folder): bentuk mentah di atas yang tampil
    /// di JSON/ringkasan/error, bentuk ini yang
    /// dibaca, jadi worker --jobs dan folder
    /// output/sumber tidak pernah menafsir ulang
    /// path relatifnya. Symlink berkas pesan
    /// diikuti seperti git commit -F (dibaca
    /// sekali sebelum menulis); yang menolak
    /// symlink tetap --template dan tujuan
    /// --bundle, karena keduanya menulis/menyalin.
    message_file_abs: Option<PathBuf>,
    /// Berkas template pesan commit gabungan
    /// (--message-template, run 28 Des 09.01, tim
    /// Zeus+Aegir+Ra, core Poseidon/Mani/Horus):
    /// isi berkas UTF-8 jadi pesan gabungan, atau
    /// isi awal editor bareng --edit. Beda dari
    /// --template folder repo. Tidak boleh bareng
    /// --message/--message-file/--verify, berulang
    /// dicatat message_template_dobel, semuanya
    /// ditolak invalid_message_template sebelum
    /// menulis (preseden flag Hiji, bukan kode
    /// invalid_message_file usul Poseidon atau
    /// message_template_* usul Mani). Placeholder
    /// di template tidak diganti. JSON
    /// message_template path persis argumen atau
    /// null, sejajar message_file (bukan boolean
    /// usul Mani), message isi efektifnya.
    message_template: Option<String>,
    /// Path absolut --message-template dari cwd
    /// awal saat parse, sejajar message_file_abs:
    /// mentah tampil, absolut yang dibaca sekali
    /// sebelum worker --jobs/editor/output.
    message_template_abs: Option<PathBuf>,
    message_template_dobel: bool,
    /// Izinkan pesan commit gabungan kosong
    /// (--allow-empty-message, run 28 Des 07.01,
    /// kontrak kepala Aegir): hanya mengizinkan
    /// kekosongan dari --message/--message-file
    /// (termasuk yang jadi kosong sesudah
    /// --cleanup), tidak memaksa kosong; tanpa
    /// --message/--message-file pesan bawaan tetap
    /// seperti lama. Pesan kosong hasil gabungan
    /// hanya berisi blok/trailer otomatis
    /// (Hiji-Log bila --log, trailer kustom,
    /// Co-authored-by, Hiji-Source, Signed-off-by).
    /// Tanpa nilai; --allow-empty-message=<apa pun>
    /// dicatat allow_empty_message_nilai dan
    /// berulang dicatat allow_empty_message_dobel,
    /// keduanya ditolak invalid_allow_empty_message
    /// di real_main sebelum menulis, sama seperti
    /// bareng --verify. Verify hasil berpesan
    /// kosong tanpa flag ini tetap jalan selama
    /// trailer/folder/merge/fsck benar.
    allow_empty_message: bool,
    allow_empty_message_dobel: bool,
    allow_empty_message_nilai: bool,
    /// Buka editor buat pesan commit gabungan
    /// (--edit/-e, run 28 Des 08.01, tim
    /// Zeus+Aegir+Ra, core Hephaestus/Ran/Osiris):
    /// editor dipilih seperti git (GIT_EDITOR,
    /// core.editor, VISUAL, EDITOR, terakhir vi,
    /// di Windows notepad), dijalankan lewat shell
    /// supaya perintah berargumen seperti
    /// "code --wait" jalan, isi awalnya --message
    /// bila ada atau pesan bawaan gabungan, plus
    /// baris komentar petunjuk # yang dibuang dari
    /// pesan akhir kecuali --cleanup=verbatim.
    /// Tanpa nilai; --edit=<apa pun> dan -e<apa pun>
    /// dicatat edit_nilai dan berulang dicatat
    /// edit_dobel, keduanya ditolak invalid_edit
    /// di real_main sebelum menulis, sama seperti
    /// bareng --verify dan --message-file. Berulang
    /// ditolak mengikuti preseden flag Hiji lain
    /// (usul Hephaestus idempoten tidak diambil).
    /// --dry-run tidak membuka editor, cuma
    /// mencatat niatnya (JSON edit:true). Editor
    /// dibuka sesudah semua validasi dan cek output
    /// lolos, sebelum folder output dibuat, jadi
    /// editor gagal (edit_failed) tidak
    /// meninggalkan output setengah jadi dan repo
    /// sumber tidak berubah. Pesan hasil edit
    /// divalidasi persis --message: kosong ditolak
    /// kecuali --allow-empty-message, baris palsu
    /// Hiji-Source: ditolak invalid_message
    /// (preseden --message, usul Hephaestus membuang
    /// diam-diam tidak diambil), --cleanup berlaku
    /// sesudah edit, dan blok otomatis/trailer
    /// (--log, --trailer, --co-author, --signoff,
    /// Hiji-Source) ditempel sesudahnya seperti
    /// biasa. Tanpa flag perilaku lama persis,
    /// JSON edit:false.
    edit: bool,
    edit_dobel: bool,
    edit_nilai: bool,
    author: Option<String>,
    committer: Option<String>,
    date: Option<String>,
    /// Tanggal author/committer terpisah; di real_main
    /// diselesaikan jadi nilai efektif per sisi: flag
    /// spesifik > --date > GIT_AUTHOR_DATE/GIT_COMMITTER_DATE.
    author_date: Option<String>,
    committer_date: Option<String>,
    /// Nilai mentah --trailer "kunci=nilai" sesuai urutan flag;
    /// divalidasi di real_main sebelum apa pun diperiksa/ditulis.
    trailers: Vec<String>,
    /// Nilai mentah --signoff berulang: Some("Nama <email>")
    /// eksplisit, None telanjang (--signoff/-s tanpa nilai)
    /// yang memakai identitas author yang berlaku.
    /// Divalidasi, diuraikan, dan didedupe di real_main
    /// sebelum apa pun ditulis.
    signoffs: Vec<Option<String>>,
    /// Nilai mentah --co-author berulang "Nama <email>";
    /// divalidasi dan didedupe di real_main sebelum menulis.
    co_authors: Vec<String>,
    /// Tanda tangan commit gabungan: None tanpa flag (perilaku
    /// lama, config git yang menentukan), Some(None) --gpg-sign,
    /// Some(Some(keyid)) --gpg-sign=<keyid>; --no-gpg-sign
    /// disimpan sebagai gpg_sign_off. Flag terakhir yang menang.
    gpg_sign: Option<Option<String>>,
    gpg_sign_off: bool,
    /// Format tanda tangan (--signing-format openpgp|ssh|x509);
    /// None berarti ikut config gpg.format. Format saja tidak
    /// menyalakan tanda tangan (Sol): yang menyalakan tetap
    /// --gpg-sign atau config commit.gpgsign.
    signing_format: Option<String>,
    /// Nama branch hasil gabungan (--output-branch); None
    /// berarti bawaan main. Flag berulang ditolak parse.
    output_branch: Option<String>,
    /// Remote origin hasil gabungan (--origin); dipasang
    /// sebagai config saja, tanpa fetch dan tanpa push.
    /// Flag berulang ditolak parse.
    origin: Option<String>,
    /// Nilai mentah --remote "nama=url" berulang, urutan
    /// flag dipertahankan; divalidasi di real_main sebelum
    /// apa pun diperiksa/ditulis (invalid_remote /
    /// duplicate_remote). Dipasang sesudah gabungan jadi,
    /// config saja, tanpa fetch dan tanpa push.
    remotes: Vec<String>,
    /// Nama tag beranotasi (--tag) yang menunjuk commit
    /// gabungan (kontrak kepala Aegir: beranotasi, bukan
    /// tag ringan usul Zeus); None tanpa flag. Flag
    /// berulang dicatat tag_dobel supaya ditolak
    /// invalid_tag di real_main, bukan error parse polos.
    tag: Option<String>,
    tag_dobel: bool,
    /// Pesan tag beranotasi kustom (--tag-message,
    /// kontrak Aegir 27 Des 16.01); wajib bareng --tag,
    /// None tanpa flag (pesan tag = subjek commit).
    /// Berulang dicatat supaya ditolak invalid_tag_message.
    tag_message: Option<String>,
    tag_message_dobel: bool,
    /// Header encoding commit gabungan (--encoding,
    /// kontrak Kratos/Thoth/Ra/Vor 27 Des 17.01); nama
    /// disimpan persis seperti diberikan, validasi
    /// sesudah normalisasi kecil. Berulang dicatat
    /// supaya ditolak invalid_encoding.
    encoding: Option<String>,
    encoding_dobel: bool,
    /// Mode pembersihan pesan commit gabungan (--cleanup,
    /// kontrak Aegir 27 Des 18.01): default, strip,
    /// whitespace, verbatim, atau scissors, huruf kecil
    /// persis. None tanpa flag (perilaku lama persis).
    /// Berulang dicatat supaya ditolak invalid_cleanup.
    cleanup: Option<String>,
    cleanup_dobel: bool,
    /// Ringkasan commit per sumber di badan pesan
    /// (--log / --log=<n>, kontrak kepala Aegir 27 Des
    /// 19.01): nilai mentah n, --log telanjang disimpan
    /// "20" (bawaan git merge --log). Bentuk spasi
    /// --log <n> tidak didukung: angka sesudah --log
    /// terbaca repo, supaya --log telanjang tetap sah.
    /// None tanpa flag. Berulang dicatat supaya ditolak
    /// invalid_log.
    log: Option<String>,
    log_dobel: bool,
    /// Nilai mentah --config "kunci=nilai" berulang
    /// (kontrak kepala Aegir 27 Des 20.01): dipasang
    /// sebagai config lokal repo output sesudah commit
    /// gabungan jadi, jadi tidak mengubah commitnya.
    /// Divalidasi di real_main sebelum apa pun
    /// diperiksa/ditulis; kunci berbahaya ditolak
    /// invalid_config. Duplikat terakhir yang menang.
    configs: Vec<String>,
    /// Deskripsi repo hasil (--description, kontrak
    /// kepala Aegir 27 Des 22.01): ditulis ke
    /// .git/description sesudah gabungan berhasil,
    /// tidak masuk pesan commit/trailer. Sekali saja
    /// (kontrak Aegir menang atas usul Gefjun
    /// terakhir-menang); berulang dicatat supaya
    /// ditolak invalid_description. Nilai diawali
    /// strip lewat bentuk spasi dicatat terpisah
    /// supaya ditolak invalid_description dan
    /// diarahkan ke bentuk --description=<teks>,
    /// yang isinya tetap divalidasi penuh.
    description: Option<String>,
    description_dobel: bool,
    description_strip_spasi: bool,
    /// Format objek repo hasil (--object-format
    /// sha1|sha256, run 27 Des 23.01): None tanpa flag,
    /// format efektif mengikuti sumber lokal bila semua
    /// sama, campuran ditolak invalid_object_format
    /// sebelum menulis. Berulang dicatat supaya ditolak
    /// invalid_object_format, bukan error parse polos.
    object_format: Option<String>,
    object_format_dobel: bool,
    /// Format efektif hasil penyelesaian di real_main;
    /// bawaan sha1 perilaku lama, diisi sebelum
    /// dry-run/gabung supaya JSON dan git init sama.
    object_format_efektif: String,
    /// Repo hasil bare (--bare, kontrak kepala Zeus +
    /// core Hephaestus/Thoth 28 Des 00.01): folder
    /// output adalah repo bare itu sendiri, tanpa
    /// folder kerja/checkout, HEAD menunjuk branch
    /// hasil, bisa di-clone, core.bare=true. Tanpa
    /// nilai; --bare=<apa pun> dicatat bare_nilai dan
    /// berulang dicatat bare_dobel, keduanya ditolak
    /// invalid_bare di real_main sebelum menulis,
    /// sama seperti bareng --verify. Verify atas
    /// hasil bare tanpa flag ini tetap jalan.
    bare: bool,
    bare_dobel: bool,
    bare_nilai: bool,
    /// Folder template (--template, run 28 Des 01.01):
    /// isi folder disalin rekursif ke direktori git
    /// hasil sesudah gabungan, seperti git init
    /// --template. Sekali saja; berulang dicatat
    /// supaya ditolak invalid_template. Entri terlarang
    /// (config, HEAD, objects, refs, dst), symlink,
    /// berkas khusus, dan lewat batas ditolak sebelum
    /// menulis. Flag eksplisit --description/--config/
    /// --origin/--remote tetap menang karena ditulis
    /// sesudah template disalin.
    template: Option<String>,
    /// Path absolut --template dari cwd awal saat
    /// parse, sejajar output_abs: mentah tampil di
    /// JSON/ringkasan, absolut yang divalidasi
    /// (termasuk guard saling-di-dalam lawan
    /// output) dan disalin sesudah gabungan.
    template_abs: Option<PathBuf>,
    template_dobel: bool,
    /// Git-dir terpisah (--separate-git-dir <folder>,
    /// run 28 Des 02.01): folder kerja output berisi
    /// berkas .git penunjuk, repo sebenarnya (HEAD,
    /// objects, refs, config, description, template,
    /// remote, tag) di folder git-dir terpisah,
    /// seperti git init --separate-git-dir. Sekali
    /// saja; berulang dicatat supaya ditolak
    /// invalid_separate_git_dir, sama seperti bareng
    /// --bare/--verify dan semua bentuk tidak sah
    /// lain, sebelum menulis apa pun. Verify atas
    /// hasil separate tanpa flag ini tetap jalan:
    /// git menemukan git-dir dari berkas penunjuk.
    separate_git_dir: Option<String>,
    separate_git_dir_dobel: bool,
    /// Path absolut ternormalisasi git-dir hasil
    /// penyelesaian validasi di real_main (relatif
    /// dihitung dari direktori kerja pemanggil,
    /// symlink awalan ikut teresolusi); dipakai
    /// git init, template, description, dan
    /// pembersihan gagal tengah.
    separate_git_dir_abs: Option<PathBuf>,
    /// Git-dir sudah ada sebagai folder kosong
    /// sebelum run ini: gagal tengah membersihkan
    /// isinya saja, foldernya tidak dihapus.
    separate_git_dir_sudah_ada: bool,
    /// Tanpa checkout (--no-checkout, run 28 Des
    /// 03.01): repo hasil berisi .git (atau berkas
    /// penunjuk dengan --separate-git-dir) dan HEAD
    /// branch hasil, folder kerja kosong selain .git,
    /// index terisi sesuai HEAD dan entrinya ditandai
    /// assume-unchanged supaya git status bersih
    /// walau berkas kerja belum ada; checkout manual
    /// (git checkout ./git restore .) mengisi folder
    /// kerja persis gabungan, sesudahnya bit
    /// assume-unchanged dibersihkan supaya perubahan
    /// terbaca lagi. Tanpa nilai; --no-checkout=<apa
    /// pun> dicatat no_checkout_nilai dan berulang
    /// dicatat no_checkout_dobel, keduanya ditolak
    /// invalid_no_checkout di real_main sebelum
    /// menulis, sama seperti bareng --bare/--verify.
    /// Verify atas hasil --no-checkout tanpa flag ini
    /// tetap jalan: verify membaca objek/trailer.
    no_checkout: bool,
    no_checkout_dobel: bool,
    no_checkout_nilai: bool,
    /// Izin berbagi repo hasil (--shared, run 28 Des
    /// 04.01): seperti git init --shared. Telanjang
    /// berarti group; nilai hanya bentuk sama-dengan
    /// --shared=<mode> (false/true/umask/group/all/
    /// world/everybody atau oktal empat digit diawali
    /// 0), bentuk spasi ditolak karena ambigu dengan
    /// argumen repo. Nilai mentah disimpan di sini,
    /// dinormalkan di real_main (true->group,
    /// world/everybody->all, oktal persis) dan semua
    /// pelanggaran ditolak invalid_shared sebelum
    /// menulis, sama seperti bareng --verify dan
    /// berulang. Tanpa flag None: perilaku lama umask,
    /// JSON shared:null. Verify hasil shared tanpa
    /// flag ini tetap jalan dan tidak menuntut izin.
    shared: Option<String>,
    shared_dobel: bool,
    shared_spasi: bool,
    /// Format penyimpanan ref hasil
    /// (--ref-format=<files|reftable>, run 28 Des
    /// 05.01): diteruskan persis ke git init
    /// --ref-format=<nilai>, jadi files adalah
    /// penyimpanan ref berkas biasa dan reftable
    /// tabel ref biner git. Nilai hanya bentuk
    /// sama-dengan; telanjang dicatat
    /// ref_format_telanjang, bentuk spasi
    /// --ref-format <nilai> dicatat ref_format_spasi,
    /// berulang ref_format_dobel, dan nilai lain
    /// (termasuk kosong dan kapitalisasi lain)
    /// semuanya ditolak invalid_ref_format di
    /// real_main sebelum menulis, sama seperti
    /// bareng --verify. Tanpa flag None: git init
    /// tanpa argumen ini, format bawaan git di mesin
    /// itu yang dipakai. JSON dry-run/gabung/verify
    /// selalu membawa ref_format files/reftable/
    /// unknown (rencana, hasil yang terbaca dari repo
    /// output, dan per sumber), tidak pernah null.
    /// Verify hasil reftable tanpa flag ini tetap
    /// jalan selama git yang membaca mendukung
    /// reftable.
    ref_format: Option<String>,
    ref_format_dobel: bool,
    ref_format_spasi: bool,
    ref_format_telanjang: bool,
    /// Nilai mentah --note "<teks>" berulang (run
    /// 28 Des 06.01, kontrak kepala Aegir): tiap
    /// note satu baris jadi paragraf terpisah di
    /// satu git note pada commit gabungan di
    /// refs/notes/commits, ditempel sesudah commit
    /// gabungan sebelum tag, tidak mengubah
    /// commit/pesan/trailernya. Urutan flag
    /// dipertahankan. Divalidasi di real_main
    /// sebelum apa pun diperiksa/ditulis (maks 16
    /// note, tiap maks 2000 karakter, total maks
    /// 8000; kosong/spasi saja, karakter kontrol
    /// termasuk baris baru dan tab, dan baris
    /// diawali Hiji-Source: ditolak invalid_note,
    /// sama seperti bareng --verify). Nilai diawali
    /// strip lewat bentuk spasi dicatat terpisah
    /// supaya ditolak invalid_note dan diarahkan ke
    /// bentuk --note=<teks>, pola --description.
    /// Bareng --bare/--separate-git-dir/
    /// --no-checkout/--shared/--ref-format/
    /// --template boleh: notes ref hidup di
    /// git-dir hasil. Verify hasil ber-note tanpa
    /// flag ini tetap jalan dan tidak menuntut note.
    notes: Vec<String>,
    notes_strip_spasi: bool,
    /// Pesan reflog commit gabungan
    /// (--reflog-message <teks>, run 28 Des 14.01,
    /// kontrak kepala Aegir/Ra + core
    /// Artemis/Ran/Tefnut): satu baris maks 1024
    /// karakter sesudah tepi dipangkas, nilai
    /// terpangkas yang dipakai/ditampilkan, jadi
    /// pesan entri reflog commit gabungan di branch
    /// hasil dan HEAD repo hasil (padanan manual
    /// GIT_REFLOG_ACTION). Sekali saja; berulang
    /// dicatat supaya ditolak invalid_reflog_message.
    /// Nilai diawali strip lewat bentuk spasi dicatat
    /// terpisah supaya ditolak invalid_reflog_message
    /// dan diarahkan ke bentuk
    /// --reflog-message=<teks>, pola --description.
    /// Bareng --verify ditolak kode yang sama;
    /// --dry-run menampilkan rencana tanpa menulis.
    /// Tanpa flag None: perilaku lama persis, JSON
    /// hanya bertambah reflog_message:null.
    reflog_message: Option<String>,
    reflog_message_dobel: bool,
    reflog_message_strip_spasi: bool,
    /// Batas kedalaman riwayat sumber remote
    /// (--depth <n> / --depth=<n>, run 28 Des
    /// 15.01, tim Zeus+Aegir+Ra, masukan Poseidon/
    /// Mani/Ran/Heimdall/Persephone/Horus/Fuxi/
    /// Sekhmet/Vor/Sol/Nanna/Gna/Bestla/Osiris):
    /// nilai mentah flag, dinormalkan di real_main
    /// jadi desimal bilangan bulat positif
    /// 1..=2147483647. Hanya fetch sumber remote
    /// yang dibatasi (git fetch --depth=<n>, n
    /// tingkat riwayat terbaru dari head sumber);
    /// sumber lokal tidak dipotong riwayatnya dan
    /// tidak diubah jadi shallow, cuma diperingatkan
    /// di stderr bahwa --depth tidak diterapkan ke
    /// sumber itu. Hasil yang depth-nya benar-benar
    /// diterapkan ke fetch remote dicatat trailer
    /// Hiji-Depth: <n> di commit gabungan supaya
    /// --verify melaporkan dangkal apa adanya dan
    /// tidak pernah mengklaim riwayat utuh. Tanpa
    /// flag None: perilaku lama persis, JSON hanya
    /// bertambah depth:null. Berulang dicatat
    /// depth_dobel, nilai hilang depth_hilang,
    /// keduanya ditolak invalid_depth di real_main
    /// sebelum menulis, sama seperti nilai bukan
    /// bilangan bulat positif, bareng --verify, dan
    /// bareng --unshallow (hiji tidak punya flag
    /// --unshallow; tokennya dicatat unshallow
    /// supaya ditolak invalid_depth dengan pesan
    /// jelas, bukan opsi tidak dikenal).
    depth: Option<String>,
    depth_dobel: bool,
    depth_hilang: bool,
    unshallow: bool,
    /// Filter partial clone sumber remote
    /// (--filter <spec> / --filter=<spec>, run
    /// 28 Des 17.01, tim Zeus+Aegir+Ra, kontrak
    /// Kratos/Artemis/Persephone/Heimdall/Ran/
    /// Mani/Nanna/Gefjun/Osiris/Isis/Horus):
    /// spec hanya dari daftar putih blob:none,
    /// tree:0, blob:limit=<ukuran positif>.
    /// Hanya fetch sumber remote yang disaring;
    /// sumber lokal diambil penuh dengan
    /// peringatan stderr. Hasil yang filternya
    /// benar-benar diterapkan dicatat trailer
    /// Hiji-Filter dan konfigurasi promisor
    /// per sumber supaya objek yang belum ada
    /// bisa diambil susulan; verify melaporkan
    /// parsial, tidak pernah mengklaim utuh.
    /// Tanpa flag None, JSON filter:null.
    /// Berulang/nilai hilang/bareng --verify
    /// ditolak invalid_filter sebelum menulis.
    filter: Option<String>,
    filter_dobel: bool,
    filter_hilang: bool,
    /// Pengambilan sumber paralel (--jobs <n> /
    /// --jobs=<n>, run 28 Des 16.01): nilai mentah
    /// flag, dinormalkan di real_main jadi bilangan
    /// bulat 1..=16. Bawaan 1: sumber diambil satu
    /// per satu persis perilaku lama. Di atas 1,
    /// maks n sumber diambil bersamaan, masing-
    /// masing ke repo staging sementara sendiri
    /// (fetch konkuren ke repo output yang sama
    /// berebut shallow.lock/FETCH_HEAD dan bisa
    /// gagal), lalu hasilnya diimpor ke output
    /// berurutan menurut urutan masukan, jadi
    /// parent commit gabungan, trailer
    /// Hiji-Source, folder, dan urutan pesan persis
    /// sama dengan --jobs 1, bukan urutan selesai.
    /// Satu sumber gagal: error menyebut sumber
    /// itu (yang pertama menurut urutan masukan),
    /// staging dibersihkan, dan output setengah
    /// jadi dibersihkan pemanggil seperti biasa,
    /// tanpa sukses palsu. Berulang dicatat
    /// jobs_dobel, nilai hilang jobs_hilang,
    /// keduanya ditolak invalid_jobs di real_main
    /// sebelum menulis, sama seperti nilai di luar
    /// 1..=16 dan bareng --verify. --dry-run sah:
    /// rencana menyebut jobs-nya, tidak mengambil
    /// apa pun. JSON dry-run dan gabung selalu
    /// membawa jobs integer (bawaan 1).
    jobs: Option<String>,
    jobs_dobel: bool,
    jobs_hilang: bool,
    /// Batas waktu ambil sumber remote
    /// (--timeout <detik> / --timeout=<detik>,
    /// run 28 Des 18.01, tim Zeus+Aegir+Ra,
    /// masukan Mazu/Takemikazuchi/Vishnu/
    /// Erlang/Jord/Susanoo/Izanami/Fujin/
    /// Izanagi/Raijin): detik bilangan bulat
    /// 1..=86400 per sumber remote, dihitung
    /// sejak fetch sumber itu mulai (bukan
    /// total, deterministik bareng --jobs).
    /// Fetch yang lewat batas diputus (proses
    /// git dibunuh dan ditunggu, tidak ada
    /// yatim), error menyebut sumber + detik,
    /// output dibersihkan pemanggil, tidak
    /// jatuh diam-diam tanpa timeout. Sumber
    /// lokal tidak dibatasi, diperingatkan di
    /// stderr. Trailer Hiji-Timeout hanya
    /// bila benar diterapkan ke fetch remote.
    /// Tanpa flag None, JSON timeout:null.
    /// Berulang/nilai hilang/bareng --verify
    /// ditolak invalid_timeout sebelum menulis.
    timeout: Option<String>,
    timeout_dobel: bool,
    timeout_hilang: bool,
    /// Ulangi ambil sumber remote yang gagal
    /// sementara (--retry <n> / --retry=<n>,
    /// run 28 Des 19.01, tim Zeus+Aegir+Ra,
    /// masukan Apollo/Loki/Wukong/Ares/Bestla/
    /// Sol/Fuxi/Shu): n = jumlah percobaan ulang
    /// sesudah percobaan pertama, 0..=5, sekali
    /// saja. Hanya kegagalan sementara remote
    /// (jaringan/timeout/server) yang diulang
    /// jeda naik 1/3/7/15/31 detik; kegagalan
    /// pasti (auth, repo/branch tidak ada,
    /// shallow) dan sumber lokal tidak diulang.
    /// Trailer Hiji-Retry bila flag diterapkan
    /// ke sumber remote (termasuk 0 eksplisit).
    /// Tanpa flag None, JSON retry:null.
    /// Berulang/nilai hilang/bareng --verify
    /// ditolak invalid_retry sebelum menulis.
    retry: Option<String>,
    retry_dobel: bool,
    retry_hilang: bool,
    /// Batasi ambil sumber remote ke satu
    /// keluarga IP (--ipv4/-4 atau --ipv6/-6,
    /// run 28 Des 21.01, tim Zeus+Aegir+Ra,
    /// masukan Poseidon/Persephone/Jord/
    /// Susanoo/Izanami/Fujin/Osiris/Sekhmet/
    /// Takemikazuchi): bentuk sah persis empat
    /// itu, tanpa nilai, sekali saja total;
    /// pengulangan termasuk alias sama,
    /// keduanya bareng, dan bentuk =nilai atau
    /// gabungan pendek rusak dicatat di sini
    /// lalu ditolak invalid_ip_version di
    /// real_main sebelum menulis, sama seperti
    /// bareng --verify. -4/-6 diteruskan ke
    /// semua fetch sumber remote; penentuan
    /// branch/head sumber remote juga dibatasi
    /// (probe fetch terbatas, karena git
    /// ls-remote tidak menerima -4/-6).
    /// Sumber lokal tidak kena; semua sumber
    /// lokal diperingatkan satu baris stderr
    /// dan lanjut. Trailer Hiji-IP-Version
    /// hanya bila minimal satu sumber remote
    /// benar-benar diambil. Tanpa flag None,
    /// JSON ip_version:null; verify selalu
    /// null karena flag ditolak bareng verify.
    /// Gagal jaringan tidak jatuh diam-diam
    /// ke keluarga IP lain.
    ip_version: Option<u8>,
    ip_version_dobel: bool,
    ip_version_nilai: bool,
    /// Berkas git bundle hasil gabungan
    /// (--bundle <berkas> / --bundle=<berkas>,
    /// run 28 Des 20.01, tim Zeus+Aegir+Ra,
    /// masukan Kratos/Artemis/Varuna/Ran/Mani/
    /// Brahma/Chandra): sekali saja, dibuat
    /// sesudah merge commit dari repo hasil,
    /// memuat HEAD + branch hasil + tag hasil
    /// bila --tag, bukan --all. Tujuan yang
    /// sudah ada/folder/symlink, parent tidak
    /// ada, di dalam output, atau di dalam
    /// sumber lokal ditolak invalid_bundle
    /// sebelum menulis. Tidak dicatat di
    /// trailer (path lokal jangan bocor ke
    /// riwayat). Tanpa flag None, JSON
    /// bundle:null. Bareng --verify tanpa
    /// argumen posisi/output bentuknya beda
    /// (run 29 Des 00.01, tim Zeus+Aegir+Ra):
    /// berkas bundle yang sudah ada diperiksa
    /// langsung di repo bare sementara, hanya
    /// dibaca dan tidak diubah, symlink
    /// diikuti seperti argumen berkas input
    /// lain; verify folder biasa tetap
    /// bundle:null.
    bundle: Option<String>,
    /// Bentuk sah --verify --bundle <berkas>:
    /// verify + bundle tanpa argumen posisi
    /// dan tanpa --output. Folder/branch
    /// sumber dibaca dari trailer Hiji-Source
    /// di dalam bundle, bukan dari argumen.
    bundle_verify: bool,
    /// --verify + --bundle tapi masih membawa
    /// argumen posisi atau --output: ditolak
    /// invalid_bundle di real_main (berkode
    /// JSON), bukan error parse polos, supaya
    /// script tahu bentuk yang benar.
    bundle_verify_salah_bentuk: bool,
    /// --nama/--nama-a/--nama-b/--branch/
    /// --branch-a/--branch-b disebut: sah di
    /// verify folder, tapi di verify bundle
    /// ditolak invalid_bundle karena folder
    /// dan branch acuan dari trailer.
    nama_branch_disebut: bool,
    /// Path absolut --bundle dari cwd awal saat
    /// parse, sejajar output_abs: mentah tampil di
    /// JSON/ringkasan, absolut yang dicek lawan
    /// output/git-dir/template/sumber dan yang
    /// ditulis git bundle dari dalam output.
    bundle_abs: Option<PathBuf>,
    bundle_dobel: bool,
    bundle_hilang: bool,
    /// Arsip .tar/.tar.gz/.tgz/.zip/.tar.xz/
    /// .tar.zst/.tar.bz2/.tar.lz4/.tar.br/
    /// .tar.lzma/.tar.7z/.tar.zpaq/.tar.rz/
    /// .tar.lzo/.tar.lz/.tar.lrz/.txz/.tbz2/.tzst/.tlz/.tbz pohon
    /// commit gabungan
    /// (--archive <berkas> / --archive=<berkas>,
    /// run 29 Des 13.01 + 14.01 + 15.01 + 16.01 +
    /// 21.01 + 30 Des 00.01 + 02.01 + 03.01 + 04.01 +
    /// 05.01 + 06.01 + 07.01 + 08.01 + 09.01 +
    /// 10.01 + 11.01, tim
    /// Zeus+Aegir+Ra): sekali saja, dibuat
    /// sesudah commit gabungan dari OID commit
    /// itu persis (bukan HEAD), isi pohonnya
    /// tanpa .git dan tanpa riwayat. Hanya nama
    /// berakhiran dua puluh satu akhiran itu dengan nama
    /// dasar tidak kosong yang diterima; huruf
    /// besar/kecil akhiran bebas (run 29 Des
    /// 22.01 + 30 Des 00.01: .ZIP/.Tar.Gz/.tar.XZ/
    /// .tar.BZ2/.TXZ/.TBZ2/.TZST/.TLZ/.TBZ setara bentuk
    /// huruf kecilnya, nama berkas dan JSON tetap
    /// persis seperti diberikan), akhiran
    /// menentukan format tanpa flag format, .tgz
    /// alias pendek tar+gzip, .txz alias pendek
    /// tar+xz, .tbz2 dan .tbz alias pendek
    /// tar+bzip2 yang sama, dan .tzst alias
    /// pendek tar+zstd yang sama
    /// bukan format baru, dan akhiran
    /// bertumpuk yang
    /// membingungkan (.tar.tgz, .tgz.zip,
    /// .tar.gz.zip, .tar.xz.zip, .tar.zst.zip,
    /// .tar.bz2.zip, .tar.bz2.tgz, .tar.lz4.zip,
    /// .tar.lz4.tgz, .tar.br.zip, .tar.br.tgz,
    /// .tar.lzma.zip, .tar.lzma.tgz, .tar.7z.zip,
    /// .tar.7z.tgz, .tar.tar.7z, .tar.zpaq.zip,
    /// .tar.zpaq.tgz, .tar.tar.zpaq, .tar.rz.zip,
    /// .tar.rz.tgz, .tar.tar.rz, .tar.lzo.zip,
    /// .tar.lzo.tgz, .tar.tar.lzo, .tar.lz.zip,
    /// .tar.lz.tgz, .tar.tar.lz, .tar.txz,
    /// .txz.zip, .tar.tbz2, .tbz2.zip,
    /// .tbz2.tgz, .tbz2.txz, .tbz2.gz, .tar.tzst,
    /// .tzst.zip, .tzst.tgz, .tzst.txz,
    /// .tzst.tbz2, .tzst.gz, .tar.tbz, .tbz.zip,
    /// .tbz.tgz, .tbz.txz, .tbz.tbz2, .tbz.tzst,
    /// .tbz.tlz, .tbz.gz, .zip.xz,
    /// dalam
    /// kapitalisasi apa pun)
    /// ditolak. Byte kompresi tidak
    /// dijanjikan sama antar jalan/mesin. Git
    /// yang tidak mendukung tar.gz/tgz/zip, atau
    /// mesin tanpa format git
    /// tar.xz/tar.zst/tar.bz2/tar.lz4/tar.br/
    /// tar.lzma/tar.7z/tar.zpaq/tar.rz/tar.lzo/tar.lz/tar.lrz dan tanpa alat
    /// xz/zstd/bzip2/lz4/brotli/xz/7zz/7z/7za/zpaq/rzip/lzop/lzip/lrzip di
    /// PATH, gagal
    /// archive_format_unsupported sebelum berkas
    /// tujuan dibuat, tidak pernah diam-diam
    /// jatuh ke format lain. Zip pohon kosong
    /// sah, symlink zip tidak dijamin jadi
    /// symlink di Windows. Tujuan meniru
    /// validasi --bundle (belum ada, bukan
    /// folder/symlink, induk ada, di luar
    /// output/git-dir terpisah/template/sumber
    /// lokal, dan tidak sama dengan tujuan
    /// --bundle), semuanya ditolak
    /// invalid_archive sebelum menulis, sama
    /// seperti bareng --verify. export-ignore
    /// dan export-subst dari .gitattributes
    /// dihormati git archive apa adanya, identik
    /// kedua puluh satu akhiran. Submodule cuma gitlink
    /// tanpa isi, symlink cuma tautannya tanpa
    /// mengikuti target, dan berkas LFS cuma
    /// pointer-nya: arsip tidak mengklaim
    /// ketiganya ikut. Tidak dicatat di trailer.
    /// Tanpa flag None, JSON archive:null;
    /// dengan flag path persis seperti diberikan
    /// (bentuk string, bukan objek status usul
    /// Bestla, dan tanpa field format tambahan).
    archive: Option<String>,
    /// Path absolut --archive dari cwd awal saat
    /// parse, sejajar bundle_abs: mentah tampil
    /// di JSON/ringkasan, absolut yang dicek dan
    /// ditulis.
    archive_abs: Option<PathBuf>,
    archive_dobel: bool,
    archive_hilang: bool,
    /// Awalan folder di dalam arsip
    /// (--archive-prefix <nama> /
    /// --archive-prefix=<nama>): None tanpa
    /// flag berarti nama folder output + '/',
    /// Some("") berarti tanpa awalan sama
    /// sekali, Some(nama) awalan kustom yang
    /// dinormalkan berakhir satu '/'. Absolut,
    /// segmen .. atau ., segmen kosong,
    /// backslash, karakter kontrol, dan awalan
    /// .git ditolak invalid_archive sebelum
    /// menulis (Artemis). Cuma sah bareng
    /// --archive; sendiri, berulang, nilai
    /// hilang, dan bareng --verify juga
    /// invalid_archive.
    archive_prefix: Option<String>,
    archive_prefix_dobel: bool,
    archive_prefix_hilang: bool,
    /// Pendamping pemeriksa arsip
    /// (--archive-sha256, sejak 0.74.0): tanpa
    /// nilai, cuma sah bareng --archive, sekali
    /// saja, bukan --verify. Sesudah arsip jadi,
    /// tulis <path arsip>.sha256 satu baris
    /// format sha256sum standar
    /// "<hex>  <nama berkas arsip saja>" supaya
    /// sha256sum -c jalan dari folder arsip.
    /// Tujuan pendamping yang sudah ada
    /// (berkas/symlink termasuk putus/folder)
    /// dan tabrakan bundle/output/git-dir
    /// terpisah/template/sumber lokal ditolak
    /// invalid_archive_sha256 sebelum menulis.
    /// Dry-run cuma menampilkan rencana. JSON
    /// archive_sha256 path turunan persis atau
    /// null (verify selalu null). Gagal tengah
    /// menulis pendamping: pendamping sebagian,
    /// arsip run ini, dan output dibersihkan
    /// berkode archive_failed.
    archive_sha256: bool,
    archive_sha256_dobel: bool,
    archive_sha256_nilai: bool,
    /// Ringkasan isi pohon gabungan (--stat,
    /// run 29 Des 18.01, tim Zeus+Aegir+Ra):
    /// sekali saja tanpa nilai. Angka dihitung
    /// dari pohon commit gabungan lawan pohon
    /// kosong (Mani: basis netral, bukan lawan
    /// sumber pertama), total + per folder
    /// sumber, berkas biner dihitung berkas
    /// tanpa baris. --dry-run stat null dengan
    /// baris rencana (tidak mengarang angka
    /// sebelum gabungan jadi). --verify
    /// menerimanya (run 29 Des 19.01): stat
    /// dihitung dari pohon commit yang
    /// diverifikasi. Gagal hitung yang diminta
    /// eksplisit = kegagalan berkode exit 1 di
    /// kedua mode (run 29 Des 20.01, kratos):
    /// stat_failed di verify,
    /// stat_failed_after_merge sesudah gabung,
    /// hasil dan vonis dipertahankan; verify
    /// yang juga gagal tetap utama dan exit
    /// code-nya yang menang (wukong). Tanpa flag
    /// perilaku lama persis kecuali field
    /// JSON stat:null.
    stat: bool,
    stat_dobel: bool,
    stat_nilai: bool,
    /// Pindai folder sumber (--from <folder>,
    /// sejak 0.75.0): semua repo git yang jadi
    /// anak langsung folder itu digabung satu
    /// jalan, urut nama folder anak, nama folder
    /// hasil dari nama repo seperti daftar manual.
    /// Pindaian jalan saat parse (baca saja) dan
    /// kegagalannya disimpan di from_gagal supaya
    /// ditolak berkode di real_main sebelum
    /// menulis, bukan error parse polos. Bentuk
    /// mentah tampil di JSON field from, bentuk
    /// absolut buat cek output di dalam folder
    /// sumber. Sekali saja, wajib bareng
    /// --output, tanpa argumen posisi, tanpa
    /// --nama/--branch, dan bukan --verify;
    /// semuanya ditolak invalid_from. Repo yang
    /// sama dua kali (symlink/worktree ke repo
    /// yang sama) duplicate_source, output di
    /// dalam folder sumber output_inside_source.
    from: Option<String>,
    from_abs: Option<PathBuf>,
    from_dobel: bool,
    from_hilang: bool,
    from_salah_bentuk: Option<String>,
    from_gagal: Option<(&'static str, String)>,
}

/// Satu flag resmi hiji buat completion shell
/// (--completion <bash|zsh|fish>, run 29 Des 10.01,
/// tim Zeus+Aegir+Ra, kontrak core Wukong/Kratos/
/// Poseidon/Artemis/Apollo/Omoikane/Nezha/Horus/
/// Sekhmet/Jord/Ran/Nuwa/Sol): tabel FLAG_RESIMI di
/// bawah ini satu sumber kebenaran daftar flag buat
/// ketiga skrip completion, urutannya persis urutan
/// daftar Options di --help dan tidak berubah antar
/// panggilan (deterministik). Tes unit
/// completion_memuat_semua_flag_help_dan_tabel
/// mengekstrak flag dari baris Options --help dan
/// gagal kalau ada flag help yang tidak ada di tabel
/// atau di skrip mana pun, jadi flag baru wajib
/// masuk tabel ini sekalian. --unshallow sengaja
/// tidak ada: itu bukan flag resmi, parser hanya
/// mengenalnya buat menolaknya berkode.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum NilaiFlag {
    /// Tanpa nilai, mis. --json.
    Tanpa,
    /// Nilai wajib, bentuk spasi dan --flag=nilai
    /// (kecuali --ref-format yang equals saja).
    Wajib,
    /// Nilai opsional bentuk equals saja,
    /// mis. --color[=<always|auto|never>].
    Opsional,
}

struct FlagResmi {
    nama: &'static str,
    pendek: Option<&'static str>,
    nilai: NilaiFlag,
    berulang: bool,
    /// Nama nilai buat petunjuk completion.
    petunjuk: &'static str,
    /// Pilihan nilai tetap dipisah spasi, kosong
    /// kalau nilainya bebas.
    pilihan: &'static str,
    /// Nilainya berkas/folder: completion berkas.
    berkas: bool,
    keterangan: &'static str,
}

const fn fr(
    nama: &'static str,
    pendek: Option<&'static str>,
    nilai: NilaiFlag,
    berulang: bool,
    petunjuk: &'static str,
    pilihan: &'static str,
    berkas: bool,
    keterangan: &'static str,
) -> FlagResmi {
    FlagResmi { nama, pendek, nilai, berulang, petunjuk, pilihan, berkas, keterangan }
}

use NilaiFlag::{Opsional, Tanpa, Wajib};

const FLAG_RESIMI: &[FlagResmi] = &[
    fr("--output", Some("-o"), Wajib, false, "folder", "", true, "Output folder (multi-repository form)"),
    fr("--from", None, Wajib, false, "folder", "", true, "Merge every git repository directly inside this folder in one run, in folder-name order, each landing in a folder named after its repository; only direct children are scanned, not the folder itself or repositories nested deeper, plain folders and files are ignored, and bare repositories and linked worktrees count; requires an output folder, no positional repositories, no custom folder-name or branch flags, once only, and not with verify mode, refused with invalid_from otherwise; a folder with fewer than two repositories is refused with invalid_from, the same repository twice (for example through a symlink or a second worktree) with duplicate_source, an output folder inside the source folder with output_inside_source, two repositories whose destination folder names differ only in capitalisation or are the same after full Unicode case folding (such as stra\u{df}e beside STRASSE, or Greek final sigma \u{3c2} beside \u{3c3}; full case folding since 0.86.0) with path_case_collision, two repositories whose destination folder names are the same after Unicode NFKC compatibility normalisation (such as \u{fb01}le beside file, or full-width \u{ff21}\u{ff30}\u{ff29} beside api; since 0.85.0) with path_normalization_collision, and a repository whose destination folder name is not portable (.git in any capitalisation, a Windows reserved name such as CON or con.txt, a console device name CONIN$/CONOUT$, or a name that becomes .git or one of those reserved names after Unicode NFKC compatibility normalisation (such as full-width \u{ff23}\u{ff2f}\u{ff2e}, \u{ff23}\u{ff2f}\u{ff2e}.txt, COM\u{b9}, or \u{ff0e}\u{ff47}\u{ff49}\u{ff54}; since 0.83.0), a name whose Unicode NFKC compatibility normalisation contains a character Windows forbids in file names (< > : \" | ? * / \\) or ends in a dot or space (such as full-width a\u{ff1f}b, a\u{ff0e}, or a\u{ff0f}..\u{ff0f}.git; since 0.84.0), a name containing a character Windows forbids in file names (< > : \" | ? *), or a name ending in a dot or space, or a name containing an invisible or blank-looking character (U+00AD, U+034F, U+061C, U+115F, U+1160, U+17B4, U+17B5, U+180B-U+180F, U+200B, U+200E, U+200F, U+202A-U+202E, U+2060, U+2066-U+206F, U+3164, U+FEFF, U+FFA0, or U+200C/U+200D at either end of the name, or an orphan variation selector (U+FE00-U+FE0F or U+E0100-U+E01EF at the start of the name, after a space, dot, hyphen, or underscore, or after another variation selector or U+200C/U+200D), or an orphan combining mark (at the start of the name or after a space, dot, hyphen, or underscore))) with invalid_folder_name, all before anything is written; merge and dry-run JSON carry from as the folder exactly as given, or null without this flag; available since 0.75.0, and older versions refuse this flag as unknown"),
    fr("--nama-a", None, Wajib, false, "folder", "", false, "Folder name for repo A"),
    fr("--nama-b", None, Wajib, false, "folder", "", false, "Folder name for repo B"),
    fr("--nama", None, Wajib, true, "folder", "", false, "Folder name for the next source (repeatable); destination folder names that differ only in capitalisation or are the same after full Unicode case folding (such as stra\u{df}e beside STRASSE, or Greek final sigma \u{3c2} beside \u{3c3}; full case folding since 0.86.0), whether set explicitly or derived from the repository name or URL, are refused with path_case_collision before anything is written, because they collide on case-insensitive filesystems and the result would not be portable, and this applies on Linux too; destination folder names that are the same after Unicode NFKC compatibility normalisation (for example caf\u{e9} with U+00E9 beside cafe plus combining U+0301, \u{fb01}le beside file, or full-width \u{ff21}\u{ff30}\u{ff29} beside api; compatibility pairs since 0.85.0), including when they also differ in capitalisation, are refused with path_normalization_collision before anything is written, because normalisation-insensitive filesystems and tools that apply compatibility normalisation treat them as one name; normalisation and case folding are only comparison keys and a single name that collides with nothing is never rewritten; confusable/homoglyph look-alikes from Cyrillic and Greek scripts in an explicit limited table (such as Cyrillic \u{430}pi beside api; since 0.87.0) are refused with path_confusable_collision, and pairs outside that table are not checked; non-portable destination folder names (.git in any capitalisation, the Windows reserved names CON/PRN/AUX/NUL/COM1-9/LPT1-9 and the console device names CONIN$/CONOUT$ with or without an extension, or a name that becomes .git or one of those reserved names after Unicode NFKC compatibility normalisation (such as full-width \u{ff23}\u{ff2f}\u{ff2e}, \u{ff23}\u{ff2f}\u{ff2e}.txt, COM\u{b9}, or \u{ff0e}\u{ff47}\u{ff49}\u{ff54}; since 0.83.0), a name whose Unicode NFKC compatibility normalisation contains a character Windows forbids in file names (< > : \" | ? * / \\) or ends in a dot or space (such as full-width a\u{ff1f}b, a\u{ff0e}, or a\u{ff0f}..\u{ff0f}.git; since 0.84.0), names containing a character Windows forbids in file names (< > : \" | ? *), and names ending in a dot or space, or a name containing an invisible or blank-looking character (U+00AD, U+034F, U+061C, U+115F, U+1160, U+17B4, U+17B5, U+180B-U+180F, U+200B, U+200E, U+200F, U+202A-U+202E, U+2060, U+2066-U+206F, U+3164, U+FEFF, U+FFA0, or U+200C/U+200D at either end of the name, or an orphan variation selector (U+FE00-U+FE0F or U+E0100-U+E01EF at the start of the name, after a space, dot, hyphen, or underscore, or after another variation selector or U+200C/U+200D), or an orphan combining mark (at the start of the name or after a space, dot, hyphen, or underscore))) are refused with invalid_folder_name before anything is written; verify mode does not check any of these"),
    fr("--branch-a", None, Wajib, false, "branch", "", false, "Branch of repo A"),
    fr("--branch-b", None, Wajib, false, "branch", "", false, "Branch of repo B"),
    fr("--branch", None, Wajib, true, "branch", "", false, "Branch for the next source (repeatable)"),
    fr("--message", Some("-m"), Wajib, false, "text", "", false, "Custom merge commit message"),
    fr("--message-file", Some("-F"), Wajib, false, "path", "", true, "Read the merge commit message from a file"),
    fr("--message-template", None, Wajib, false, "path", "", true, "Read the merge commit message from a template file"),
    fr("--allow-empty-message", None, Tanpa, false, "", "", false, "Allow an empty merge commit message"),
    fr("--edit", Some("-e"), Tanpa, false, "", "", false, "Open an editor for the merge commit message"),
    fr("--author", None, Wajib, false, "name-email", "", false, "Merge commit author"),
    fr("--committer", None, Wajib, false, "name-email", "", false, "Merge commit committer"),
    fr("--date", None, Wajib, false, "rfc3339", "", false, "Merge commit author and committer date"),
    fr("--author-date", None, Wajib, false, "rfc3339", "", false, "Merge commit author date only"),
    fr("--committer-date", None, Wajib, false, "rfc3339", "", false, "Merge commit committer date only"),
    fr("--trailer", None, Wajib, true, "key=value", "", false, "Custom merge commit trailer (repeatable)"),
    fr("--signoff", Some("-s"), Opsional, true, "name-email", "", false, "Signed-off-by line for the merge commit (repeatable)"),
    fr("--co-author", None, Wajib, true, "name-email", "", false, "Co-authored-by line for the merge commit (repeatable)"),
    fr("--gpg-sign", Some("-S"), Opsional, false, "key-id", "", false, "GPG-sign the merge commit"),
    fr("--no-gpg-sign", None, Tanpa, false, "", "", false, "Do not GPG-sign the merge commit"),
    fr("--signing-format", None, Wajib, false, "format", "openpgp ssh x509", false, "Signature format for the merge commit"),
    fr("--output-branch", None, Wajib, false, "branch", "", false, "Name of the branch that receives the merged result"),
    fr("--origin", None, Wajib, false, "url", "", false, "Record this URL as the origin remote"),
    fr("--remote", None, Wajib, true, "name=url", "", false, "Record an extra named remote (repeatable)"),
    fr("--tag", None, Wajib, false, "name", "", false, "Annotated tag pointing at the merge commit"),
    fr("--tag-message", None, Wajib, false, "text", "", false, "Custom annotated tag message"),
    fr("--encoding", None, Wajib, false, "name", "", false, "Encoding header for the merge commit"),
    fr("--cleanup", None, Wajib, false, "mode", "default strip whitespace verbatim scissors", false, "Clean up the merge commit message"),
    fr("--log", None, Opsional, false, "n", "", false, "Add a Hiji-Log block to the merge commit message"),
    fr("--config", None, Wajib, true, "key=value", "", false, "Set a local git config entry in the merged repository (repeatable)"),
    fr("--description", None, Wajib, false, "text", "", false, "Description of the merged repository"),
    fr("--object-format", None, Wajib, false, "format", "sha1 sha256", false, "Object format of the merged repository"),
    fr("--bare", None, Tanpa, false, "", "", false, "Create the merged repository as a bare repository"),
    fr("--template", None, Wajib, false, "folder", "", true, "Copy a template folder into the merged repository"),
    fr("--separate-git-dir", None, Wajib, false, "folder", "", true, "Keep the git directory in a separate folder"),
    fr("--no-checkout", None, Tanpa, false, "", "", false, "Create the merged repository without checking out the working tree"),
    fr("--shared", None, Opsional, false, "mode", "false true umask group all world everybody", false, "Share the merged repository git directory permissions"),
    fr("--ref-format", None, Wajib, false, "format", "files reftable", false, "Reference storage format of the merged repository; a reftable source is read through the local git and needs git 2.45 or newer, an older git is refused with ref_format_unsupported"),
    fr("--note", None, Wajib, true, "text", "", false, "Git note attached to the merge commit (repeatable)"),
    fr("--reflog-message", None, Wajib, false, "text", "", false, "Reflog message for the merge commit entry"),
    fr("--depth", None, Wajib, false, "n", "", false, "Limit how much history is fetched from remote sources"),
    fr("--filter", None, Wajib, false, "spec", "blob:none tree:0 blob:limit=", false, "Fetch remote sources as a partial clone"),
    fr("--jobs", None, Wajib, false, "n", "", false, "Fetch or copy the sources in parallel"),
    fr("--timeout", None, Wajib, false, "seconds", "", false, "Limit how long fetching each remote source may take"),
    fr("--retry", None, Wajib, false, "n", "", false, "Retry fetching a remote source that fails temporarily"),
    fr("--ipv4", Some("-4"), Tanpa, false, "", "", false, "Fetch remote sources over IPv4 only"),
    fr("--ipv6", Some("-6"), Tanpa, false, "", "", false, "Fetch remote sources over IPv6 only"),
    fr("--bundle", None, Wajib, false, "file", "", true, "Also write a git bundle of the merged repository"),
    fr("--archive", None, Wajib, false, "file", "", true, "Also write a .tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz archive of the merged tree without .git; archive endings are case-insensitive, so .ZIP, .Tar.Gz, .TGZ, .TXZ, .TBZ2, .TZST, .TLZ, and .TBZ are equivalent to their lower-case forms"),
    fr("--archive-prefix", None, Wajib, false, "prefix", "", false, "Folder prefix inside the archive, empty for none"),
    fr("--archive-sha256", None, Tanpa, false, "", "", false, "Also write a <archive>.sha256 companion file next to the --archive file, one standard sha256sum line naming the archive file only, so sha256sum -c works from the archive folder; only together with --archive, once only, without a value, and not with verify mode, refused with invalid_archive_sha256 otherwise; the companion destination must not exist yet and must not collide with the bundle, output, separate git directory, template, or a local source; a dry run only shows the planned companion path; available since 0.74.0, and older versions refuse this flag as unknown"),
    fr("--stat", None, Tanpa, false, "", "", false, "Print a summary of the merged tree against the empty tree (basis empty_tree), after a merge or while verifying in one run; if counting fails the command exits 1 with stat_failed (stat_failed_after_merge after a merge) while the merged result and the verify verdict are kept; repeated or valued use is refused with invalid_stat"),
    fr("--quiet", Some("-q"), Tanpa, false, "", "", false, "Suppress the human success summary; failures, including a failed --stat count, still go to stderr"),
    fr("--verbose", Some("-v"), Tanpa, false, "", "", false, "Print extra diagnostics to stderr only"),
    fr("--color", None, Opsional, false, "mode", "always auto never", false, "Colour the human output labels"),
    fr("--progress", None, Tanpa, false, "", "", false, "Show plain stage progress lines on stderr"),
    fr("--no-progress", None, Tanpa, false, "", "", false, "Never show stage progress lines"),
    fr("--dry-run", None, Tanpa, false, "", "", false, "Print the merge plan and exit without writing anything"),
    fr("--verify", None, Tanpa, false, "", "", false, "Check a merged output against its sources and exit; add --stat for the merged-tree summary in the same run, where a failed count exits 1 with stat_failed"),
    fr("--strict", None, Tanpa, false, "", "", false, "With --verify, fail on changed folders or moved sources"),
    fr("--json", None, Tanpa, false, "", "", false, "Print one JSON object instead of text"),
    fr("--completion", None, Wajib, false, "shell", "bash zsh fish", false, "Print a shell completion script to stdout and exit"),
    fr("--man", None, Tanpa, false, "", "", false, "Print the manual page (roff) to stdout and exit"),
    fr("--version", None, Tanpa, false, "", "", false, "Show version"),
    fr("--help", Some("-h"), Tanpa, false, "", "", false, "Show help"),
];

/// Flag yang nilainya kata berikutnya (bentuk
/// spasi), buat pemindaian awal --completion:
/// token sesudah flag ini adalah nilai, bukan
/// flag, jadi --message --completion tetap pesan
/// biasa. --ref-format equals saja, jadi tidak
/// ikut; nilai opsional juga equals saja.
fn flag_butuh_nilai_spasi(token: &str) -> bool {
    FLAG_RESIMI.iter().any(|f| {
        f.nilai == Wajib
            && f.nama != "--ref-format"
            && (token == f.nama || f.pendek == Some(token))
    })
}

/// Skrip completion bash dari FLAG_RESIMI,
/// mandiri tanpa paket bash-completion: cuma
/// COMP_WORDS/COMP_CWORD/COMPREPLY/compgen bawaan
/// bash. Nilai tetap disarankan sesudah flag
/// berargumen dan sesudah bentuk equals, berkas
/// buat flag berkas dan argumen repo, flag resmi
/// lengkap buat kata diawali tanda minus.
fn skrip_completion_bash() -> String {
    let mut flags = String::new();
    for f in FLAG_RESIMI {
        flags.push_str(f.nama);
        flags.push(' ');
        if let Some(p) = f.pendek {
            flags.push_str(p);
            flags.push(' ');
        }
    }
    let mut s = String::new();
    s.push_str("# hiji completion for bash, generated by hiji itself; do not edit by hand.\n");
    s.push_str("_hiji() {\n");
    s.push_str("    local cur prev\n");
    s.push_str("    cur=\"${COMP_WORDS[COMP_CWORD]}\"\n");
    s.push_str("    prev=\"\"\n");
    s.push_str("    if (( COMP_CWORD > 0 )); then prev=\"${COMP_WORDS[COMP_CWORD-1]}\"; fi\n");
    s.push_str(&format!("    local flags=\"{}\"\n", flags.trim_end()));
    s.push_str("    case \"$prev\" in\n");
    for f in FLAG_RESIMI {
        if f.nilai != Wajib || f.nama == "--ref-format" {
            continue;
        }
        let mut pola = f.nama.to_string();
        if let Some(p) = f.pendek {
            pola.push('|');
            pola.push_str(p);
        }
        if !f.pilihan.is_empty() {
            s.push_str(&format!(
                "        {pola}) COMPREPLY=( $(compgen -W \"{}\" -- \"$cur\") ); return ;;\n",
                f.pilihan
            ));
        } else if f.nama == "--archive" {
            // Hanya dua puluh satu akhiran arsip yang sah
            // (Mani/Sol), tidak peka huruf besar/
            // kecil lewat kelas huruf (run 22.01,
            // Gna): folder tetap disarankan buat
            // navigasi, berkas lain tidak.
            s.push_str(&format!(
                "        {pola}) COMPREPLY=(); local _hiji_f; while IFS= read -r _hiji_f; do COMPREPLY+=(\"$_hiji_f\"); done < <(compgen -d -- \"$cur\"); while IFS= read -r _hiji_f; do case \"$_hiji_f\" in *.[tT][aA][rR]|*.[tT][aA][rR].[gG][zZ]|*.[tT][gG][zZ]|*.[zZ][iI][pP]|*.[tT][aA][rR].[xX][zZ]|*.[tT][aA][rR].[zZ][sS][tT]|*.[tT][aA][rR].[bB][zZ]2|*.[tT][aA][rR].[lL][zZ]4|*.[tT][aA][rR].[bB][rR]|*.[tT][aA][rR].[lL][zZ][mM][aA]|*.[tT][aA][rR].7[zZ]|*.[tT][aA][rR].[zZ][pP][aA][qQ]|*.[tT][aA][rR].[rR][zZ]|*.[tT][aA][rR].[lL][zZ][oO]|*.[tT][aA][rR].[lL][zZ]|*.[tT][aA][rR].[lL][rR][zZ]|*.[tT][xX][zZ]|*.[tT][bB][zZ]2|*.[tT][zZ][sS][tT]|*.[tT][lL][zZ]|*.[tT][bB][zZ]) [[ -d $_hiji_f ]] || COMPREPLY+=(\"$_hiji_f\");; esac; done < <(compgen -f -- \"$cur\"); return ;;\n"
            ));
        } else if f.berkas {
            s.push_str(&format!(
                "        {pola}) COMPREPLY=( $(compgen -f -- \"$cur\") ); return ;;\n"
            ));
        } else {
            s.push_str(&format!("        {pola}) COMPREPLY=(); return ;;\n"));
        }
    }
    s.push_str("    esac\n");
    s.push_str("    case \"$cur\" in\n");
    for f in FLAG_RESIMI {
        if f.pilihan.is_empty() {
            continue;
        }
        let kandidat: Vec<String> = f
            .pilihan
            .split(' ')
            .map(|p| format!("{}={p}", f.nama))
            .collect();
        s.push_str(&format!(
            "        {}=*) COMPREPLY=( $(compgen -W \"{}\" -- \"$cur\") ); return ;;\n",
            f.nama,
            kandidat.join(" ")
        ));
    }
    s.push_str("        -*) COMPREPLY=( $(compgen -W \"$flags\" -- \"$cur\") ); return ;;\n");
    s.push_str("        *) COMPREPLY=( $(compgen -f -- \"$cur\") ); return ;;\n");
    s.push_str("    esac\n");
    s.push_str("}\n");
    s.push_str("complete -F _hiji hiji\n");
    s
}

/// Skrip completion zsh dari FLAG_RESIMI: satu
/// _arguments, flag berulang diawali *, nilai
/// opsional bentuk equals, pilihan tetap dan
/// berkas sesuai tabel, argumen posisi repo.
fn skrip_completion_zsh() -> String {
    let mut s = String::new();
    s.push_str("#compdef hiji\n");
    s.push_str("# hiji completion for zsh, generated by hiji itself; do not edit by hand.\n");
    s.push_str("_hiji() {\n");
    s.push_str("    local -a opts\n");
    s.push_str("    opts=(\n");
    for f in FLAG_RESIMI {
        let ulang = if f.berulang { "*" } else { "" };
        let mut bentuk = vec![f.nama.to_string()];
        if let Some(p) = f.pendek {
            bentuk.push(p.to_string());
        }
        for b in bentuk {
            let entri = match f.nilai {
                Tanpa => format!("{ulang}{b}[{}]", f.keterangan),
                Wajib | Opsional => {
                    let sama = if f.nilai == Opsional || f.nama == "--ref-format" {
                        "="
                    } else {
                        ""
                    };
                    let aksi = if !f.pilihan.is_empty() {
                        format!("({})", f.pilihan)
                    } else if f.nama == "--archive" {
                        // Hanya dua puluh satu akhiran arsip sah
                        // (Mani/Sol), kelas huruf supaya
                        // kapitalisasi apa pun disarankan
                        // (run 22.01, Gna).
                        "_files -g \"*.[tT][aA][rR](-.) *.[tT][aA][rR].[gG][zZ](-.) *.[tT][gG][zZ](-.) *.[zZ][iI][pP](-.) *.[tT][aA][rR].[xX][zZ](-.) *.[tT][aA][rR].[zZ][sS][tT](-.) *.[tT][aA][rR].[bB][zZ]2(-.) *.[tT][aA][rR].[lL][zZ]4(-.) *.[tT][aA][rR].[bB][rR](-.) *.[tT][aA][rR].[lL][zZ][mM][aA](-.) *.[tT][aA][rR].7[zZ](-.) *.[tT][aA][rR].[zZ][pP][aA][qQ](-.) *.[tT][aA][rR].[rR][zZ](-.) *.[tT][aA][rR].[lL][zZ][oO](-.) *.[tT][aA][rR].[lL][zZ](-.) *.[tT][aA][rR].[lL][rR][zZ](-.) *.[tT][xX][zZ](-.) *.[tT][bB][zZ]2(-.) *.[tT][zZ][sS][tT](-.) *.[tT][lL][zZ](-.) *.[tT][bB][zZ](-.)\"".to_string()
                    } else if f.berkas {
                        "_files".to_string()
                    } else {
                        String::new()
                    };
                    format!("{ulang}{b}{sama}[{}]:{}:{}", f.keterangan, f.petunjuk, aksi)
                }
            };
            s.push_str(&format!("        '{entri}'\n"));
        }
    }
    s.push_str("        '*:repository:_files'\n");
    s.push_str("    )\n");
    s.push_str("    _arguments -s -S $opts\n");
    s.push_str("}\n");
    s.push_str("_hiji \"$@\"\n");
    s
}

/// Skrip completion fish dari FLAG_RESIMI: satu
/// baris complete per flag. Nilai wajib ditandai
/// -r, berkas dibiarkan lengkap berkas, nilai
/// bebas dan pilihan tetap ditandai -f; nilai
/// opsional equals saja tidak ditandai -r supaya
/// fish tidak menyarankan bentuk spasi yang
/// memang ditolak hiji.
fn skrip_completion_fish() -> String {
    let mut s = String::new();
    s.push_str("# hiji completion for fish, generated by hiji itself; do not edit by hand.\n");
    // Daftar flag persis bentuk panjangnya, karena
    // baris complete fish menulisnya sebagai -l nama.
    let mut baris_flag = String::from("# Flags:");
    for f in FLAG_RESIMI {
        if baris_flag.len() > 72 {
            s.push_str(&baris_flag);
            s.push('\n');
            baris_flag = String::from("#");
        }
        baris_flag.push(' ');
        baris_flag.push_str(f.nama);
        if let Some(p) = f.pendek {
            baris_flag.push(' ');
            baris_flag.push_str(p);
        }
    }
    s.push_str(&baris_flag);
    s.push('\n');
    for f in FLAG_RESIMI {
        let mut baris = format!("complete -c hiji -l {}", &f.nama[2..]);
        if let Some(p) = f.pendek {
            baris.push_str(&format!(" -s {}", &p[1..]));
        }
        if f.nilai == Wajib {
            baris.push_str(" -r");
            if f.nama == "--archive" {
                // Hanya dua puluh satu akhiran arsip yang sah
                // (Mani/Sol): matikan lengkap berkas
                // bawaan, saring akhiran lewat
                // __fish_complete_suffix. Semua
                // varian kapitalisasi kedua puluh satu akhiran
                // didaftar (run 22.01 + 30 Des 00.01,
                // Gna), supaya
                // berkas .ZIP/.Tar.Gz ikut disarankan
                // sama seperti bentuk huruf kecilnya.
                let mut akhiran = String::new();
                for dasar in [".tar", ".tar.gz", ".tgz", ".zip", ".tar.xz", ".tar.zst", ".tar.bz2", ".tar.lz4", ".tar.br", ".tar.lzma", ".tar.7z", ".tar.zpaq", ".tar.rz", ".tar.lzo", ".tar.lz", ".tar.lrz", ".txz", ".tbz2", ".tzst", ".tlz", ".tbz"] {
                    let huruf: Vec<usize> = dasar
                        .char_indices()
                        .filter(|(_, c)| c.is_ascii_alphabetic())
                        .map(|(i, _)| i)
                        .collect();
                    for topeng in 0..(1usize << huruf.len()) {
                        let mut varian = dasar.to_string();
                        for (bit, i) in huruf.iter().enumerate() {
                            if topeng & (1 << bit) != 0 {
                                varian.replace_range(
                                    *i..*i + 1,
                                    &dasar[*i..*i + 1].to_ascii_uppercase(),
                                );
                            }
                        }
                        akhiran.push(' ');
                        akhiran.push_str(&varian);
                    }
                }
                baris.push_str(&format!(
                    " -f -a '(__fish_complete_suffix{akhiran})'"
                ));
            } else if !f.berkas {
                baris.push_str(" -f");
            }
            if !f.pilihan.is_empty() {
                baris.push_str(&format!(" -a '{}'", f.pilihan));
            }
        }
        if f.nilai == Opsional && !f.pilihan.is_empty() {
            // Pilihan nilai opsional tetap disebut di
            // keterangan, karena bentuk spasinya memang
            // tidak sah buat disarankan fish.
            baris.push_str(&format!(" -d '{} (={})'\n", f.keterangan, f.pilihan));
        } else {
            baris.push_str(&format!(" -d '{}'\n", f.keterangan));
        }
        s.push_str(&baris);
    }
    s
}

fn skrip_completion(shell: &str) -> String {
    match shell {
        "bash" => skrip_completion_bash(),
        "zsh" => skrip_completion_zsh(),
        _ => skrip_completion_fish(),
    }
}

/// Tangani --completion paling awal di main,
/// sebelum parse_args, discovery repo, baca
/// config, preflight git, dan inisialisasi output
/// apa pun: jalan di folder bukan repo tanpa git
/// pun sukses dan tidak menulis berkas apa pun.
/// Mode tunggal persis: cuma
/// `hiji --completion <bash|zsh|fish>` atau
/// bentuk equals-nya; digabung flag/argumen lain
/// apa pun (termasuk --json/--verify/--dry-run),
/// shell lain atau huruf besar, dan nilai hilang
/// ditolak invalid_completion di stderr dengan
/// exit nonzero dan stdout kosong, sebelum
/// menulis apa pun. Token --completion yang jadi
/// nilai flag lain (mis. --message --completion)
/// bukan mode ini dan diteruskan ke parser biasa.
/// None berarti bukan mode completion.
fn completion_dari_argumen() -> Option<ExitCode> {
    let args: Vec<String> = env::args().skip(1).collect();
    let mut i = 0;
    let mut ketemu = false;
    while i < args.len() {
        let token = args[i].as_str();
        if token == "--completion" || token.starts_with("--completion=") {
            ketemu = true;
            break;
        }
        if flag_butuh_nilai_spasi(token) {
            i += 2;
            continue;
        }
        i += 1;
    }
    if !ketemu {
        return None;
    }
    let shell: Option<&str> = match args.as_slice() {
        [flag, nilai] if flag == "--completion" => Some(nilai.as_str()),
        [flag] if flag.starts_with("--completion=") => {
            Some(&flag["--completion=".len()..])
        }
        _ => None,
    };
    match shell {
        Some(s @ ("bash" | "zsh" | "fish")) => {
            print!("{}", skrip_completion(s));
            let _ = std::io::stdout().flush();
            Some(ExitCode::SUCCESS)
        }
        Some(_) => {
            eprintln!(
                "waduh, --completion shell-nya cuma bash, zsh, atau fish persis huruf kecil (invalid_completion)"
            );
            Some(ExitCode::FAILURE)
        }
        None => {
            eprintln!(
                "waduh, --completion dipakai sendiri persis: hiji --completion <bash|zsh|fish>, tanpa flag atau argumen lain (invalid_completion)"
            );
            Some(ExitCode::FAILURE)
        }
    }
}

/// Tanggal tetap di baris .TH halaman manual
/// (--man, run 29 Des 11.01, tim Zeus+Aegir+Ra,
/// kontrak Hephaestus/Loki/Heimdall/Thoth/Bestla/
/// Set/Nanna/Gna/Fuxi/Shu/Vor/Izanagi): konstanta
/// rilis yang hanya diubah manual, bukan tanggal
/// hari ini atau tanggal build, supaya keluaran
/// --man deterministik byte per byte untuk versi
/// yang sama. Versinya sendiri dari versi crate.
const TANGGAL_MAN: &str = "2026-12-30";

/// Escape teks bebas jadi teks roff aman, sekali
/// jalan: backslash jadi \e, tanda hubung jadi \-
/// (minus asli, tetap bisa dicari sebagai flag),
/// non-ASCII jadi \[uXXXX] supaya stdout murni
/// ASCII tanpa tergantung locale, dan tiap baris
/// hasil yang diawali titik atau apostrof diberi
/// awalan \& supaya tidak terbaca makro. Urutan
/// ini tidak meng-escape ulang hasil escape-nya
/// sendiri, karena pemindaian per karakter sumber.
fn escape_roff(teks: &str) -> String {
    let mut hasil = String::new();
    for baris in teks.split('\n') {
        if !hasil.is_empty() {
            hasil.push('\n');
        }
        let mut terescape = String::new();
        for c in baris.chars() {
            match c {
                '\\' => terescape.push_str("\\e"),
                '-' => terescape.push_str("\\-"),
                c if c.is_ascii() => terescape.push(c),
                c => terescape.push_str(&format!("\\[u{:04X}]", c as u32)),
            }
        }
        if terescape.starts_with('.') || terescape.starts_with('\'') {
            hasil.push_str("\\&");
        }
        hasil.push_str(&terescape);
    }
    hasil
}

/// Bentuk sintaks satu flag di OPTIONS halaman
/// manual, diturunkan dari FLAG_RESIMI yang sama
/// dengan completion: bentuk pendek ikut, nilai
/// wajib memakai petunjuk tabel, nilai opsional
/// bentuk equals, flag berulang ditandai ... .
fn sintaks_flag_man(f: &FlagResmi) -> String {
    let mut s = String::new();
    if let Some(p) = f.pendek {
        s.push_str(p);
        s.push_str(", ");
    }
    s.push_str(f.nama);
    match f.nilai {
        Tanpa => {}
        Wajib => {
            if f.nama == "--ref-format" {
                s.push_str(&format!("=<{}>", f.petunjuk));
            } else {
                s.push_str(&format!(" <{}>", f.petunjuk));
            }
        }
        Opsional => s.push_str(&format!("[=<{}>]", f.petunjuk)),
    }
    if f.berulang {
        s.push_str(" ...");
    }
    s
}

/// Contoh di EXAMPLES halaman manual: sintaks
/// persis yang diterima parser saat ini. Tes unit
/// man_memuat_semua_flag_help_dan_contoh_sah
/// memeriksa tiap flag contoh ada di FLAG_RESIMI,
/// jadi contoh basi bikin tes gagal.
const CONTOH_MAN: &[&str] = &[
    "hiji repo-a repo-b merged",
    "hiji --output merged repo-a repo-b repo-c",
    "hiji --output merged --from repos",
    "hiji --output merged --from repos --dry-run --json",
    "hiji repo-a repo-b merged --bundle merged.bundle",
    "hiji repo-a repo-b merged --archive merged.tar",
    "hiji repo-a repo-b merged --archive merged.tar.gz",
    "hiji repo-a repo-b merged --archive merged.tgz",
    "hiji repo-a repo-b merged --archive merged.zip",
    "hiji repo-a repo-b merged --archive merged.tar.xz",
    "hiji repo-a repo-b merged --archive merged.tar.zst",
    "hiji repo-a repo-b merged --archive merged.tar.bz2",
    "hiji repo-a repo-b merged --archive merged.tar.lz4",
    "hiji repo-a repo-b merged --archive merged.tar.br",
    "hiji repo-a repo-b merged --archive merged.tar.lzma",
    "hiji repo-a repo-b merged --archive merged.tar.7z",
    "hiji repo-a repo-b merged --archive merged.tar.zpaq",
    "hiji repo-a repo-b merged --archive merged.tar.rz",
    "hiji repo-a repo-b merged --archive merged.tar.lzo",
    "hiji repo-a repo-b merged --archive merged.tar.lz",
    "hiji repo-a repo-b merged --archive merged.tar.lrz",
    "hiji repo-a repo-b merged --archive merged.txz",
    "hiji repo-a repo-b merged --archive merged.tbz2",
    "hiji repo-a repo-b merged --archive merged.tzst",
    "hiji repo-a repo-b merged --archive merged.tlz",
    "hiji repo-a repo-b merged --archive merged.tbz",
    "hiji repo-a repo-b merged --archive merged.tar --archive-sha256",
    "hiji repo-a repo-b merged --archive merged.Tar.Gz --json",
    "hiji repo-a repo-b merged --stat --json",
    "hiji --verify merged repo-a repo-b",
    "hiji --verify --stat --json merged repo-a repo-b",
    "hiji --verify --bundle merged.bundle",
    "hiji --dry-run --json repo-a repo-b merged",
    "hiji --completion bash > hiji.bash",
    "hiji --man > hiji.1",
];

/// Halaman manual roff hiji.1 dari FLAG_RESIMI:
/// OPTIONS satu entri .TP per flag tabel resmi,
/// urutan persis tabel (sama dengan --help), tanpa
/// daftar flag tulis tangan kedua yang bisa basi.
/// Deterministik: versi dari versi crate, tanggal
/// konstanta TANGGAL_MAN, tanpa tanggal hari ini.
fn halaman_man() -> String {
    let mut s = String::new();
    s.push_str(&format!(
        ".TH HIJI 1 \"{}\" \"hiji {}\" \"User Commands\"\n",
        TANGGAL_MAN,
        env!("CARGO_PKG_VERSION")
    ));
    s.push_str(".SH NAME\n");
    s.push_str("hiji \\- merge git repositories into one, preserving every commit history\n");
    s.push_str(".SH SYNOPSIS\n");
    for bentuk in [
        "hiji <repo-a> <repo-b> <output-folder> [options]",
        "hiji --output <output-folder> <repo-1> <repo-2> [repo-3 ...] [options]",
        "hiji --verify <output-folder> <repo-1> <repo-2> [repo-3 ...] [options]",
        "hiji --verify --bundle <file> [options]",
        "hiji --completion <bash|zsh|fish>",
        "hiji --man",
        "hiji --help",
        "hiji --version",
    ] {
        s.push_str(&escape_roff(bentuk));
        s.push_str("\n.br\n");
    }
    s.push_str(".SH DESCRIPTION\n");
    for paragraf in [
        "hiji merges two or more git repositories into one new repository. Each source lands in its own folder inside the output repository, and a merge commit joins the source histories, so every original commit stays reachable and traceable from the result. Destination folder names that differ only in capitalisation or are the same after full Unicode case folding (such as stra\u{df}e beside STRASSE, or Greek final sigma \u{3c2} beside \u{3c3}; full case folding since 0.86.0) are refused with path_case_collision before anything is written, because they collide on case-insensitive filesystems, destination folder names that are the same after Unicode NFKC compatibility normalisation (such as \u{fb01}le beside file, or full-width \u{ff21}\u{ff30}\u{ff29} beside api; since 0.85.0) are refused with path_normalization_collision before anything is written, because normalisation-insensitive filesystems treat them as one name, and non-portable destination folder names (.git in any capitalisation, the Windows reserved names CON/PRN/AUX/NUL/COM1-9/LPT1-9 and the console device names CONIN$/CONOUT$ with or without an extension, or a name that becomes .git or one of those reserved names after Unicode NFKC compatibility normalisation (such as full-width \u{ff23}\u{ff2f}\u{ff2e}, \u{ff23}\u{ff2f}\u{ff2e}.txt, COM\u{b9}, or \u{ff0e}\u{ff47}\u{ff49}\u{ff54}; since 0.83.0), a name whose Unicode NFKC compatibility normalisation contains a character Windows forbids in file names (< > : \" | ? * / \\) or ends in a dot or space (such as full-width a\u{ff1f}b, a\u{ff0e}, or a\u{ff0f}..\u{ff0f}.git; since 0.84.0), names containing a character Windows forbids in file names (< > : \" | ? *), and names ending in a dot or space, or a name containing an invisible or blank-looking character (U+00AD, U+034F, U+061C, U+115F, U+1160, U+17B4, U+17B5, U+180B-U+180F, U+200B, U+200E, U+200F, U+202A-U+202E, U+2060, U+2066-U+206F, U+3164, U+FEFF, U+FFA0, or U+200C/U+200D at either end of the name, or an orphan variation selector (U+FE00-U+FE0F or U+E0100-U+E01EF at the start of the name, after a space, dot, hyphen, or underscore, or after another variation selector or U+200C/U+200D), or an orphan combining mark (at the start of the name or after a space, dot, hyphen, or underscore))) are refused with invalid_folder_name; confusable/homoglyph look-alikes from Cyrillic and Greek scripts in an explicit limited table (such as Cyrillic \u{430}pi beside api; since 0.87.0) are refused with path_confusable_collision and pairs outside that table are not checked, and --verify does not check any of these.",
        "Sources may be local folders or remote URLs. hiji never pushes anything and never modifies a source repository; publishing the merged result is left to you. Remotes recorded with --origin or --remote are only written into the merged repository's config, without fetching from or pushing to them.",
        "With --dry-run, hiji prints the merge plan and exits without writing anything. With --verify, hiji checks an existing merged output (or a bundle file) against its sources and exits without changing it. With --json, the result or failure is printed as one JSON object on stdout.",
        "The --completion and --man forms stand alone: each prints to stdout and exits, needs no repository and no git, reads no config, and writes no file. Redirect stdout yourself to install a completion script or this manual page.",
    ] {
        s.push_str(&escape_roff(paragraf));
        s.push_str("\n.PP\n");
    }
    s.push_str(".SH OPTIONS\n");
    for f in FLAG_RESIMI {
        s.push_str(".TP\n");
        s.push_str(&format!("\\fB{}\\fR\n", escape_roff(&sintaks_flag_man(f))));
        let mut keterangan = f.keterangan.to_string();
        if !f.pilihan.is_empty() {
            keterangan.push_str(&format!(". One of: {}", f.pilihan.replace(' ', ", ")));
        }
        if f.berulang && !keterangan.to_lowercase().contains("repeatable") {
            keterangan.push_str(" (repeatable)");
        }
        keterangan.push('.');
        s.push_str(&escape_roff(&keterangan));
        s.push('\n');
    }
    s.push_str(".SH EXAMPLES\n");
    s.push_str(".EX\n");
    for contoh in CONTOH_MAN {
        s.push_str(&escape_roff(contoh));
        s.push('\n');
    }
    s.push_str(".EE\n");
    s.push_str(".SH \"EXIT STATUS\"\n");
    s.push_str(".TP\n0\n");
    s.push_str(&escape_roff(
        "Success: the merge, dry run, verification, completion script, manual page, help, or version completed.",
    ));
    s.push_str("\n.TP\n1\n");
    s.push_str(&escape_roff(
        "Failure. The reason is printed on stderr with a stable error code such as invalid_man or invalid_completion (invalid_* codes name the refused flag or input); with --json the failure is one JSON object on stdout instead. Refused input is rejected before anything is written.",
    ));
    s.push_str("\n.SH \"SEE ALSO\"\n");
    s.push_str(".BR git (1),\n.BR man (1)\n");
    s
}

/// Tangani --man paling awal di main, sebelum
/// parse_args, discovery repo, baca config,
/// preflight git, dan inisialisasi output apa pun,
/// sejajar completion_dari_argumen: jalan di folder
/// bukan repo tanpa git pun sukses dan tidak
/// menulis berkas apa pun. Mode tunggal persis:
/// cuma `hiji --man`; digabung flag/argumen lain
/// apa pun (termasuk --json/--verify/--dry-run/
/// --completion), diulang, dan bentuk --man=...
/// ditolak invalid_man di stderr dengan exit
/// nonzero dan stdout kosong, sebelum menulis apa
/// pun. Token --man yang jadi nilai flag lain
/// (mis. --message --man) bukan mode ini dan
/// diteruskan ke parser biasa. Pipa stdout yang
/// ditutup lebih awal gagal bersih tanpa panic.
/// None berarti bukan mode manual.
fn man_dari_argumen() -> Option<ExitCode> {
    let args: Vec<String> = env::args().skip(1).collect();
    let mut i = 0;
    let mut ketemu = false;
    while i < args.len() {
        let token = args[i].as_str();
        if token == "--man" || token.starts_with("--man=") {
            ketemu = true;
            break;
        }
        if flag_butuh_nilai_spasi(token) {
            i += 2;
            continue;
        }
        i += 1;
    }
    if !ketemu {
        return None;
    }
    if args.as_slice() == ["--man"] {
        let mut stdout = std::io::stdout().lock();
        match stdout
            .write_all(halaman_man().as_bytes())
            .and_then(|()| stdout.flush())
        {
            Ok(()) => Some(ExitCode::SUCCESS),
            Err(_) => Some(ExitCode::FAILURE),
        }
    } else {
        eprintln!(
            "waduh, --man dipakai sendiri persis: hiji --man, tanpa nilai, flag, atau argumen lain (invalid_man)"
        );
        Some(ExitCode::FAILURE)
    }
}

fn usage() -> &'static str {
    "Usage: hiji <repo-a> <repo-b> <output-folder> [--nama-a <folder>] [--nama-b <folder>] [--branch-a <branch>] [--branch-b <branch>] [--message <text>] [--message-file <path>] [--message-template <path>] [--allow-empty-message] [--edit] [--author <name-email>] [--committer <name-email>] [--date <rfc3339>] [--author-date <rfc3339>] [--committer-date <rfc3339>] [--trailer <key=value>]... [--signoff[=<name-email>]]... [--co-author <name-email>]... [--gpg-sign[=<key-id>]] [--no-gpg-sign] [--signing-format <openpgp|ssh|x509>] [--output-branch <branch>] [--origin <url>] [--remote <name=url>]... [--tag <name>] [--tag-message <text>] [--encoding <name>] [--cleanup <mode>] [--log[=<n>]] [--config <key=value>]... [--description <text>] [--object-format <sha1|sha256>] [--bare] [--template <folder>] [--separate-git-dir <folder>] [--no-checkout] [--shared[=<mode>]] [--ref-format=<files|reftable>] [--note <text>]... [--reflog-message <text>] [--depth <n>] [--filter <spec>] [--jobs <n>] [--timeout <seconds>] [--retry <n>] [--ipv4|--ipv6] [--bundle <file>] [--archive <file>] [--archive-prefix <prefix>] [--archive-sha256] [--stat] [--quiet] [--verbose] [--color[=<always|auto|never>]] [--progress|--no-progress] [--dry-run] [--json]\n       hiji --output <output-folder> <repo-1> <repo-2> [repo-3 ...] [--from <folder>] [--nama <folder>]... [--branch <branch>]... [--message <text>] [--message-file <path>] [--message-template <path>] [--allow-empty-message] [--edit] [--author <name-email>] [--committer <name-email>] [--date <rfc3339>] [--author-date <rfc3339>] [--committer-date <rfc3339>] [--trailer <key=value>]... [--signoff[=<name-email>]]... [--co-author <name-email>]... [--gpg-sign[=<key-id>]] [--no-gpg-sign] [--signing-format <openpgp|ssh|x509>] [--output-branch <branch>] [--origin <url>] [--remote <name=url>]... [--tag <name>] [--tag-message <text>] [--encoding <name>] [--cleanup <mode>] [--log[=<n>]] [--config <key=value>]... [--description <text>] [--object-format <sha1|sha256>] [--bare] [--template <folder>] [--separate-git-dir <folder>] [--no-checkout] [--shared[=<mode>]] [--ref-format=<files|reftable>] [--note <text>]... [--reflog-message <text>] [--depth <n>] [--filter <spec>] [--jobs <n>] [--timeout <seconds>] [--retry <n>] [--ipv4|--ipv6] [--bundle <file>] [--archive <file>] [--archive-prefix <prefix>] [--archive-sha256] [--stat] [--quiet] [--verbose] [--color[=<always|auto|never>]] [--progress|--no-progress] [--dry-run] [--json]
       hiji --verify <output-folder> <repo-1> <repo-2> [repo-3 ...] [--nama <folder>]... [--branch <branch>]... [--stat] [--strict] [--quiet] [--verbose] [--color[=<always|auto|never>]] [--progress|--no-progress] [--json]\n       hiji --verify --bundle <file> [--strict] [--quiet] [--verbose] [--color[=<always|auto|never>]] [--progress|--no-progress] [--json]\n       hiji --completion <bash|zsh|fish>\n       hiji --man\n\nMerge two or more git repositories into one, preserving every commit history.\nEach source lands in its own folder inside the output repository.\nDestination folder names that differ only in capitalisation or\nare the same after full Unicode case folding (such as\nstra\u{df}e beside STRASSE, or Greek final sigma \u{3c2} beside\n\u{3c3}; full case folding since 0.86.0) are refused with\npath_case_collision before anything is written, and\ndestination folder names that are the same after Unicode NFKC\ncompatibility normalisation (such as \u{fb01}le beside file;\nsince 0.85.0) are refused with path_normalization_collision\nbefore anything is written, and non-portable destination folder names (.git in any capitalisation,\nthe Windows reserved names CON/PRN/AUX/NUL/COM1-9/LPT1-9 and\nthe console device names CONIN$/CONOUT$ with or without an\nextension, or a name that becomes .git or one of those reserved names after Unicode NFKC compatibility normalisation (such as full-width \u{ff23}\u{ff2f}\u{ff2e}, \u{ff23}\u{ff2f}\u{ff2e}.txt, COM\u{b9}, or \u{ff0e}\u{ff47}\u{ff49}\u{ff54}; since 0.83.0), a name whose Unicode NFKC\ncompatibility normalisation contains a character Windows\nforbids in file names (< > : \" | ? * / \\) or ends in a\ndot or space (such as full-width a\u{ff1f}b, a\u{ff0e}, or\na\u{ff0f}..\u{ff0f}.git; since 0.84.0), names containing a character Windows forbids in\nfile names (< > : \" | ? *), and names ending in a dot or\nspace, or a name containing an invisible or blank-looking character (U+00AD, U+034F, U+061C, U+115F, U+1160, U+17B4, U+17B5, U+180B-U+180F, U+200B, U+200E, U+200F, U+202A-U+202E, U+2060, U+2066-U+206F, U+3164, U+FEFF, U+FFA0, or U+200C/U+200D at either end of the name, or an orphan variation selector (U+FE00-U+FE0F or U+E0100-U+E01EF at the start of the name, after a space, dot, hyphen, or underscore, or after another variation selector or U+200C/U+200D), or an orphan combining mark (at the start of the name or after a space, dot, hyphen, or underscore))) are refused with invalid_folder_name.\nIn the multi-repository form, --nama and --branch may be repeated;\nthey apply to the sources in the order given.\n\nOptions:\n  -o, --output <folder>  Output folder (multi-repository form)\n  --from <folder>        Merge every git repository directly inside <folder> in one run, like hiji --output merged --from repos: only direct children are scanned (not <folder> itself and not repositories nested deeper), plain folders and files inside are ignored, bare repositories and linked worktrees count as repositories, sources are taken in folder-name order so the same folder always merges in the same order, and each repository lands in a folder named after it exactly as when listed by hand (a trailing .git is dropped from the folder name). Available since 0.75.0, and older versions refuse this flag as unknown before writing anything. It requires --output and replaces the positional repository list: giving positional repositories as well, giving it without --output, repeating it, a missing value, and combining it with --nama/--nama-a/--nama-b/--branch/--branch-a/--branch-b (folder names come from the repository names and each source uses its own main branch) or with --verify are refused with invalid_from before anything is written. A missing folder, a folder that is not a folder, and a folder holding fewer than two repositories directly inside are refused with invalid_from too, the same repository found twice (for example through a symlink or a second worktree of one repository) is refused with duplicate_source, and an output folder that is <folder> itself or inside it is refused with output_inside_source, so a merge never writes into the folder it scanned, two repositories whose destination folder names differ only in capitalisation or are the same after full Unicode case folding (such as stra\u{df}e beside STRASSE, or Greek final sigma \u{3c2} beside \u{3c3}; full case folding since 0.86.0) are refused with path_case_collision before anything is written, because they collide on case-insensitive filesystems and the result would not be portable, two repositories whose destination folder names are the same after Unicode NFKC compatibility normalisation (such as \u{fb01}le beside file, or full-width \u{ff21}\u{ff30}\u{ff29} beside api; since 0.85.0) are refused with path_normalization_collision before anything is written, because normalisation-insensitive filesystems treat them as one name, and a repository whose destination folder name is not portable (.git in any capitalisation, a Windows reserved name such as CON or con.txt, a console device name CONIN$/CONOUT$, or a name that becomes .git or one of those reserved names after Unicode NFKC compatibility normalisation (such as full-width \u{ff23}\u{ff2f}\u{ff2e}, \u{ff23}\u{ff2f}\u{ff2e}.txt, COM\u{b9}, or \u{ff0e}\u{ff47}\u{ff49}\u{ff54}; since 0.83.0), a name whose Unicode NFKC compatibility normalisation contains a character Windows forbids in file names (< > : \" | ? * / \\) or ends in a dot or space (such as full-width a\u{ff1f}b, a\u{ff0e}, or a\u{ff0f}..\u{ff0f}.git; since 0.84.0), a name containing a character Windows forbids in file names (< > : \" | ? *), or a name ending in a dot or space, or a name containing an invisible or blank-looking character (U+00AD, U+034F, U+061C, U+115F, U+1160, U+17B4, U+17B5, U+180B-U+180F, U+200B, U+200E, U+200F, U+202A-U+202E, U+2060, U+2066-U+206F, U+3164, U+FEFF, U+FFA0, or U+200C/U+200D at either end of the name, or an orphan variation selector (U+FE00-U+FE0F or U+E0100-U+E01EF at the start of the name, after a space, dot, hyphen, or underscore, or after another variation selector or U+200C/U+200D), or an orphan combining mark (at the start of the name or after a space, dot, hyphen, or underscore))) is refused with invalid_folder_name before anything is written. Every other merge option still works, including --dry-run and --json: merge and dry-run JSON carry from as the folder exactly as given (null without this flag) and list the scanned sources in order, and a dry run writes nothing. Verify the result by listing the repositories as usual, without --from (not with --verify)\n  --nama-a <folder>      Folder name for repo A (default: repo name)\n  --nama-b <folder>      Folder name for repo B (default: repo name)\n  --nama <folder>        Folder name for the next source (repeatable); destination folder names that differ only in capitalisation or are the same after full Unicode case folding (such as stra\u{df}e beside STRASSE, or Greek final sigma \u{3c2} beside \u{3c3}; full case folding since 0.86.0), whether set with --nama or derived from the repository name or URL, are refused with path_case_collision before anything is written, because they collide on case-insensitive filesystems and the result would not be portable, and this applies on Linux too; destination folder names that are the same after Unicode NFKC compatibility normalisation (for example caf\u{e9} with U+00E9 beside cafe plus combining U+0301, \u{fb01}le beside file, or full-width \u{ff21}\u{ff30}\u{ff29} beside api; compatibility pairs since 0.85.0), including when they also differ in capitalisation, are refused with path_normalization_collision before anything is written, because normalisation-insensitive filesystems and tools that apply compatibility normalisation treat them as one name; normalisation and case folding are only comparison keys and a single name that collides with nothing is never rewritten; confusable/homoglyph look-alikes from Cyrillic and Greek scripts in an explicit limited table (such as Cyrillic \u{430}pi beside api; since 0.87.0) are refused with path_confusable_collision, and pairs outside that table are not checked; non-portable destination folder names (.git in any capitalisation, the Windows reserved names CON/PRN/AUX/NUL/COM1-9/LPT1-9 and the console device names CONIN$/CONOUT$ with or without an extension, or a name that becomes .git or one of those reserved names after Unicode NFKC compatibility normalisation (such as full-width \u{ff23}\u{ff2f}\u{ff2e}, \u{ff23}\u{ff2f}\u{ff2e}.txt, COM\u{b9}, or \u{ff0e}\u{ff47}\u{ff49}\u{ff54}; since 0.83.0), a name whose Unicode NFKC compatibility normalisation contains a character Windows forbids in file names (< > : \" | ? * / \\) or ends in a dot or space (such as full-width a\u{ff1f}b, a\u{ff0e}, or a\u{ff0f}..\u{ff0f}.git; since 0.84.0), names containing a character Windows forbids in file names (< > : \" | ? *), and names ending in a dot or space, or a name containing an invisible or blank-looking character (U+00AD, U+034F, U+061C, U+115F, U+1160, U+17B4, U+17B5, U+180B-U+180F, U+200B, U+200E, U+200F, U+202A-U+202E, U+2060, U+2066-U+206F, U+3164, U+FEFF, U+FFA0, or U+200C/U+200D at either end of the name, or an orphan variation selector (U+FE00-U+FE0F or U+E0100-U+E01EF at the start of the name, after a space, dot, hyphen, or underscore, or after another variation selector or U+200C/U+200D), or an orphan combining mark (at the start of the name or after a space, dot, hyphen, or underscore))) are refused with invalid_folder_name before anything is written; --verify does not check any of these\n  --branch-a <branch>    Branch of repo A (default: its main branch)\n  --branch-b <branch>    Branch of repo B (default: its main branch)\n  --branch <branch>      Branch for the next source (repeatable)\n  --message <text>       Custom merge commit message (Hiji-Source trailers are still appended; can combine with --edit; not with --verify)
  -F, --message-file <path>  Read the merge commit message from a UTF-8 file, like git commit -F (not with --message, --edit, or --verify; - reads the message from stdin once, also under --dry-run; stdin is consumed)\n  --message-template <path>  Read the merge commit message from a UTF-8 template file, like git commit --template; with --edit the template is the editor's starting text (not with --message, --message-file, or --verify; placeholders are left as-is; this is different from --template, the repository template folder)\n  --allow-empty-message  Allow an empty merge commit message, like git commit --allow-empty-message: an empty or whitespace-only --message or --message-file, and a message that becomes empty after --cleanup, are accepted instead of refused, and the merge commit message then holds only the automatic blocks and trailers (the Hiji-Log block with --log, custom --trailer lines, Co-authored-by, Signed-off-by, and the Hiji-Source trailers; the plain source list is not added). It only permits emptiness: without --message and --message-file the default message is used exactly as before, and a non-empty message is unchanged. A fake Hiji-Source: line and control characters are still refused, and a missing or unreadable --message-file keeps its usual failure. Once only and without a value; --allow-empty-message=<anything>, repeating it, and combining it with --verify are refused with invalid_allow_empty_message before anything is written. Verify an empty-message result without this flag, as usual (not with --verify)\n  -e, --edit             Open an editor for the merge commit message, like git commit --edit. The editor is chosen like git: GIT_EDITOR, then core.editor from git config, then VISUAL, then EDITOR, then vi (notepad on Windows); empty values are skipped, and the command runs through a shell so an editor with arguments such as \"code --wait\" works. The editor starts with the --message text when given, otherwise the default merge message, plus # instruction lines that are removed from the final message (except with --cleanup=verbatim, which keeps the text exactly, instruction lines included, so delete them yourself there); a # in the middle of a line is kept. --message may be an empty draft to fill in the editor. The edited message is validated exactly like --message: empty or whitespace-only is refused unless --allow-empty-message is given, and a fake Hiji-Source: line or control characters are refused with invalid_message. --cleanup applies after the edit, and the automatic blocks and trailers (the source list or Hiji-Log block, custom --trailer lines, Co-authored-by, Signed-off-by, and Hiji-Source) are appended after the edited message as usual. An editor that exits non-zero or cannot be started fails with edit_failed before the output folder is created, so no half-made output is left and the sources are unchanged; stdout stays pure JSON, the editor runs on the terminal. --dry-run never opens the editor, it only records the intent (edit:true in JSON, message as given or null). Once only and without a value; --edit=<anything>, repeating it, and combining it with --verify or --message-file are refused with invalid_edit before anything is written. Verify an edited result without this flag, as usual (not with --verify)
  --author <name-email>  Merge commit author, as \"Name <email>\" (default: hiji <hiji@localhost>; not with --verify)
  --committer <name-email>  Merge commit committer, as \"Name <email>\" (default: hiji <hiji@localhost>; not with --verify)
  --date <rfc3339>       Merge commit author and committer date, ISO 8601 with time zone, e.g. 2026-12-27T01:01:00+07:00 (not with --verify)
  --author-date <rfc3339>  Merge commit author date only; wins over --date and GIT_AUTHOR_DATE for the author side (not with --verify)
  --committer-date <rfc3339>  Merge commit committer date only; wins over --date and GIT_COMMITTER_DATE for the committer side (not with --verify)
  --trailer <key=value>  Custom merge commit trailer, repeatable, written before the Hiji-Source trailers (Hiji- keys are reserved; not with --verify)
  -s, --signoff[=<name-email>]  Signed-off-by line for the merge commit, repeatable, written as the last line of the trailer block, after custom trailers, Co-authored-by, and the Hiji-Source trailers; exact duplicates collapse to one, including an identical manual --trailer Signed-off-by line. Without a value it uses the author identity in effect (--author, else GIT_AUTHOR_NAME/EMAIL, else --config user.name/user.email from this run, else git config user.name/user.email; --committer never determines it); with a value, --signoff=\"Name <email>\" or --signoff \"Name <email>\" (not with --verify)\n  --co-author <name-email>  Co-authored-by line for the merge commit, repeatable, written after custom trailers and before the Hiji-Source and Signed-off-by trailers; exact duplicates collapse to one; also --co-author=\"Name <email>\" (not with --verify)\n  --gpg-sign[=<key-id>]  GPG-sign the merge commit (default key when no key id; not with --verify)
  --no-gpg-sign          Do not GPG-sign the merge commit, even if git config asks for it (not with --verify)
  --signing-format <openpgp|ssh|x509>  Signature format for the merge commit, like git config gpg.format; the flag wins over config. It only chooses the format: signing itself still needs --gpg-sign or commit.gpgsign. For ssh, --gpg-sign=<path> names the key file (not with --verify)
  --output-branch <branch>  Name of the branch that receives the merged result (default: main; not with --verify)
  --origin <url>         Record this URL as the merged repository's origin remote, without fetching or pushing (not with --verify)
  --remote <name=url>    Record an extra named remote in the merged repository, repeatable, also --remote=<name=url>, without fetching or pushing. Names use letters/digits plus . _ -, start with a letter or digit, contain no \"..\", and do not end in \".lock\"; duplicate names (case-insensitive) are refused, and --remote origin=... cannot combine with --origin. Accepted URLs: https/http/ssh/git URLs, scp-like user@host:path, and explicit local paths (/abs, ./rel, ../rel, ~/rel); bare paths, other schemes such as file:/ftp:/ext::, embedded passwords, userinfo on http/https, and token/password query parameters are refused (not with --verify)
  --tag <name>           Annotated tag pointing at the merge commit, tagger and date following the merge committer, message from the merge commit subject; also --tag=<name>, once only (not with --verify)
  --tag-message <text>   Custom annotated tag message, requires --tag; also --tag-message=<text>, once only, at most 4096 characters (not with --verify)
  --encoding <name>      Encoding header for the merge commit, like git config i18n.commitEncoding; also --encoding=<name>, once only, stored exactly as given. Known names only: utf-8, utf-16, utf-16le, utf-16be, utf-32, utf-32le, utf-32be, iso-8859-1 to iso-8859-15 (except 12), windows-1250 to windows-1258, shift_jis, euc-jp, iso-2022-jp, gb2312, gbk, gb18030, big5, euc-kr, koi8-r, koi8-u, ascii, us-ascii; case-insensitive and _ counts as - when checking (not with --verify)
  --cleanup <mode>       Clean up the merge commit message, like git commit --cleanup; also --cleanup=<mode>, once only. Modes, exactly in lower case: default and whitespace keep # comment lines, strip removes them, verbatim keeps the message exactly as given, scissors cuts everything from the scissors line down and strips the rest. Trailing spaces and tabs, repeated blank lines, and blank lines at the edges are tidied except in verbatim; trailers hiji appends are never removed (not with --verify)
  --log[=<n>]            Add a Hiji-Log block to the merge commit message body: the newest <n> commits of each source, newest first, in source order (default 20, from 1 to 100). Only --log and --log=<n> are supported; a separate number after --log is read as a repository. An empty source is recorded as empty instead of failing. The block replaces the source list and sits before the trailers (not with --verify)
  --config <key=value>   Set a local git config entry in the merged repository after the merge commit is created, repeatable, also --config=<key=value>; at most 32 entries, values at most 1024 characters. Section and key names are case-insensitive (shown lower-cased in JSON), subsections keep their case, and a repeated key keeps the last value. Keys that run commands, include other files, redirect remotes or URLs, weaken transport security, or break the repository are refused (for example alias.*, core.hookspath, core.fsmonitor, core.pager, core.sshcommand, core.gitproxy, credential.helper and credential.*.helper, include.path, includeif.*.path, protocol.allow and protocol.*.allow, diff.*.command, diff.*.textconv, merge.*.driver, filter.*.clean, filter.*.smudge, filter.*.process, remote.*.url, url.*.insteadof, extensions.*); the full list is in the README. Explicit hiji flags still win for the merge commit itself, because the config is written after it; a bare --signoff may take its identity from --config user.name/user.email when neither --author nor GIT_AUTHOR_NAME/GIT_AUTHOR_EMAIL provides one (not with --verify)
  --description <text>   Description of the merged repository, written to .git/description after the merge succeeds; also --description=<text>, once only. At most 4096 characters, may span multiple lines, must not be empty or whitespace only, no control characters except newline and tab, and no line may start with a trailer pattern (key: value, including the Hiji- namespace). Text starting with a dash uses the --description=<text> form. It is not part of the merge commit message or trailers, --verify does not check it, and without the flag the default .git/description is left untouched (not with --verify)\n  --object-format <sha1|sha256>  Object format of the merged repository, like git init --object-format; also --object-format=<sha1|sha256>, once only. Without the flag the format follows the local sources when they all agree; mixing sha1 and sha256 sources, or a flag that disagrees with a known local source, is refused before anything is written. A remote source format is not known before fetching, so without the flag sha1 is used and a mismatched remote fails at fetch time (not with --verify)\n  --bare                 Create the merged repository as a bare repository: the output folder itself is the bare repository (core.bare=true), with no working tree or checkout, HEAD pointing at the output branch (--output-branch, default main), ready to clone from. All companion flags still work: --description writes the description file at the root of the bare repository, --origin/--remote/--config write its local config, and --tag points at the merge commit. Once only and without a value; --bare=<anything>, repeating --bare, and combining it with --verify are refused with invalid_bare before anything is written. Verify a bare result without this flag, as usual (not with --verify)
  --template <folder>    Copy a template folder into the merged repository's git directory after the merge succeeds, like git init --template; also --template=<folder>, once only. The contents land in .git/ (or the root of a bare repository), so hooks/, info/, and description from the template apply to the result; file permissions are kept where the platform allows. Top-level entries named config, HEAD, objects, refs, packed-refs, reftable, index, shallow, commondir, gitdir, worktrees, or modules are refused, as are symlinks, special files, an empty or missing folder, more than 1000 files, a file over 4 MiB, over 16 MiB in total, nesting deeper than 16, and case-insensitive name collisions, all with invalid_template before anything is written. Explicit --description, --config, --origin, and --remote flags still win over template files; --verify does not check the template (not with --verify)
  --separate-git-dir <folder>  Keep the merged repository's git directory in a separate folder, like git init --separate-git-dir; also --separate-git-dir=<folder>, once only. The output folder is the working tree with the merged checkout, and its .git is a small file pointing at the separate git directory, where HEAD, objects, refs, config, description, template files, remotes, and tags live; --template, --description, --config, --origin, --remote, and --tag all apply there, and explicit flags still win over template files. The folder must not exist yet (its parent folder must exist) or must be an existing empty folder, and it must not be the output folder, inside it, contain it, or be the same as or inside a local source folder. Relative paths are taken from the current directory; spaces and unicode are fine. Combining it with --bare or --verify, repeating it, or any of those folder problems is refused with invalid_separate_git_dir before anything is written. Verify a separate result without this flag, as usual (not with --verify)
  --no-checkout          Create the merged repository without checking out the working tree, like git clone --no-checkout: the output folder contains only .git (or the .git pointer file with --separate-git-dir), HEAD points at the output branch (--output-branch, default main), and the index matches HEAD with its entries marked assume-unchanged, so git status is clean instead of listing every file as deleted. Check the files out later with git checkout . or git restore . inside the output folder, then clear the assume-unchanged marks (git ls-files -z | git update-index -z --no-assume-unchanged --stdin) so later edits are seen again. All companion flags still work: --separate-git-dir, --template, --description, --config, --origin/--remote, and --tag apply in the git directory as usual, and explicit flags still win over template files. Once only and without a value; --no-checkout=<anything>, repeating --no-checkout, and combining it with --bare or --verify are refused with invalid_no_checkout before anything is written. Verify a --no-checkout result without this flag, as usual (not with --verify)
  --shared[=<mode>]      Share the merged repository's git directory permissions, like git init --shared. Bare --shared means group; a value only takes the equals form --shared=<mode>, because a separate value word would be ambiguous with a repository argument. Modes: false, true (= group), umask, group, all, world and everybody (= all), or a four-digit octal starting with 0 such as 0660 (the owner must keep read and write, as git requires; 0000 behaves like umask, as in git). The mode is recorded as core.sharedRepository (group as 1, all as 2, octal as given with execute bits folded away by git, nothing for false/umask) and applied to the git directory only, including a separate git directory and the root of a bare repository: group adds group read/write (and setgid on folders), all also adds other read (execute on folders and executable files), an octal mode is exact, and false/umask keep the usual umask behaviour. Working-tree files are not changed, template files are clamped to the requested mode, and explicit flags still win over template files and over a --config core.sharedRepository entry. On Windows the mode is accepted and recorded, but unix permissions are not applied and no ACL is changed; the summary says so. Once only; repeating it, a separate value word, an unknown mode, and combining it with --verify are refused with invalid_shared before anything is written. Verify a shared result without this flag, as usual; --verify does not check permissions (not with --verify)
  --ref-format=<files|reftable>  Reference storage format of the merged repository, like git init --ref-format: files keeps references as plain files and packed-refs, reftable stores them in git's binary reftable tables (.git/reftable, or reftable/ at the root of a bare repository or in a separate git directory). The value only takes the equals form --ref-format=<files|reftable>, once only; a separate value word would be ambiguous with a repository argument. Every companion flag still works (--bare, --separate-git-dir, --no-checkout, --shared, --template, --description, --config, --remote, --tag), and the explicit flag wins over template files and --config entries (extensions.* config keys are refused as usual). Reftable needs a recent enough git: when the git on this machine cannot create the requested format, the merge fails with ref_format_failed and the half-made output is cleaned up instead of silently falling back to files, and older git tools may not be able to read a reftable result at all. Repeating it, the bare or separate-word form, any other value (including empty or different capitalization), and combining it with --verify are refused with invalid_ref_format before anything is written. JSON reports always carry ref_format as files, reftable, or unknown: the planned output format in a dry run, the format read back from the merged repository after a merge and in --verify, and each source's own ref_format (unknown for remote sources that cannot be checked locally); a local source or verified output whose extensions.refstorage value is empty, duplicated, or unrecognized is refused with invalid_ref_storage before anything is written, never silently treated as files. A reftable source is read through the local git like any other source and may be mixed with files sources; the merged output keeps the local git default format unless this flag is given. With a git older than 2.45, which cannot read reftable at all, a reftable source (or a reftable repository given to --verify) is refused with ref_format_unsupported in merge, --dry-run, and --verify, in text and JSON, before anything is written; update Git and run again. Verify a reftable result without this flag, as usual (not with --verify)
  --note <text>          Git note attached to the merge commit, repeatable, also --note=<text>; every --note is one line and becomes its own paragraph, in flag order, in a single git note on the merge commit at refs/notes/commits, readable with git notes show in the merged repository, attached after the merge commit and before any tag, without changing the merge commit, its message, or its trailers. Exact duplicate notes collapse to one paragraph, first occurrence kept, and the limits count after that collapse: at most 16 notes, each at most 2000 characters and 8000 characters in total; empty or whitespace-only notes, control characters (including newline and tab, so one --note is always one line), and a note starting with Hiji-Source: are refused. Text starting with a dash uses the --note=<text> form. The note commit follows the merge commit committer identity and date, like --tag. Every companion flag still works (--bare, --separate-git-dir, --no-checkout, --shared, --ref-format, --template), because the notes ref lives in the resulting git directory. A branch push does not carry the notes ref along: push refs/notes/commits separately when publishing. Refused notes and combining --note with --verify fail with invalid_note before anything is checked or written, and a git notes failure mid-merge fails with note_failed and cleans the half-made output (and separate git directory) up. Verify a result with notes without this flag, as usual; --verify does not check or require notes (not with --verify)
  --reflog-message <text>  Reflog message for the merge commit entry on the output branch and HEAD in the merged repository, the manual-git equivalent of setting GIT_REFLOG_ACTION for the merge; also --reflog-message=<text>, once only. One line, at most 1024 characters after trimming, must not be empty or whitespace only, and no control characters (including newline, carriage return, and tab); leading and trailing whitespace is trimmed and the trimmed text is what is stored and shown. Text starting with a dash uses the --reflog-message=<text> form. Read it back with git reflog show --format=%gs in the merged repository. The explicit flag wins over a GIT_REFLOG_ACTION already set in the environment, and only the merge commit reflog entry gets this message: tag and notes reflogs do not. With --bare the branch and HEAD reflog entries are still created with this message (without the flag a bare result keeps git's default of no reflogs), with --separate-git-dir the reflog lives in the separate git directory, and --tag and --note still work. --dry-run shows the planned message and writes nothing. Without the flag behaviour is exactly as before, except merge and dry-run JSON gain a reflog_message:null field. Repeating it, an empty or over-long or control-character text, a dash-leading text in the separate-word form, and combining it with --verify are refused with invalid_reflog_message before anything is written: hiji --reflog-message \"merge for release\", hiji --reflog-message=-penting, hiji --dry-run --reflog-message \"merge for release\" are all fine. --verify does not check the reflog (not with --verify)\n
  --depth <n>            Limit how much history is fetched from remote sources, like git clone --depth: also --depth=<n>, once only, a positive whole number from 1 to 2147483647, so --depth 50 fetches the newest 50 levels of history from each remote source head. Only remote sources are limited: a local source is fetched in full, is not cut, and is not turned shallow, and hiji warns on stderr that --depth does not apply to it. The result of a depth-limited remote fetch is shallow and is NOT a complete history: older commits that were not fetched are simply not in the merged repository, and no size or percentage saving is promised. When the limit was actually applied to a remote fetch, the merge commit records a Hiji-Depth: <n> trailer, and --verify then reports the result honestly as shallow (dangkal) instead of claiming complete history; a shallow output without that trailer still fails verification as before. If a remote or protocol cannot serve a shallow fetch, the merge fails clearly and never silently falls back to a full fetch. Without the flag behaviour is exactly as before, except merge, dry-run, and verify JSON gain a depth:null field; with it, merge and dry-run JSON carry the positive integer. A missing, non-numeric, zero, negative, fractional, or overflowing value, repeating the flag, and combining it with --verify or --unshallow are refused with invalid_depth before anything is written: hiji --depth 50, hiji --depth=50, and hiji --dry-run --depth 50 are all fine. Hiji has no --unshallow flag: deepen a shallow source in the source repository first (git fetch --unshallow there), then merge without --depth for full history. Verify a depth result without this flag, as usual (not with --verify)\n
  --filter <spec>        Fetch remote sources as a partial clone, like git clone --filter: also --filter=<spec>, once only. Supported specs are exactly blob:none (no blobs up front), tree:0 (no trees or blobs up front), and blob:limit=<size> (skip blobs larger than <size>, a positive whole number with an optional k, m, or g suffix, for example blob:limit=1m); anything else is refused with invalid_filter before anything is written, and the spec is never passed to git unchecked. The same spec applies to every remote source; a local source is fetched in full and hiji warns on stderr that --filter does not apply to it. A filtered result is partial and is NOT complete: objects that were filtered out are missing until something needs them, and then git fetches them lazily from the promisor remote hiji records for each filtered source, so checkout and history browsing can need network access to that source and can fail offline. No size or time saving is promised. When the filter was actually applied to a remote fetch, the merge commit records a Hiji-Filter: <spec> trailer and --verify reports the result honestly as partial instead of claiming completeness. If a remote or protocol cannot serve a filtered fetch, the merge fails clearly and never silently falls back to a full fetch. Without the flag behaviour is exactly as before, except merge, dry-run, and verify JSON gain a filter:null field; with it, merge and dry-run JSON carry the spec string. A missing, empty, unknown, or repeated value, and combining it with --verify, are refused with invalid_filter before anything is written: hiji --filter=blob:none, hiji --filter blob:none, and hiji --dry-run --filter=blob:none are all fine. Verify a filtered result without this flag, as usual (not with --verify)\n  --jobs <n>             Fetch or copy the sources in parallel, at most <n> at a time; also --jobs=<n>, once only, a whole number from 1 to 16, so --jobs 4 fetches up to four sources at once. The default is 1, which fetches one source at a time exactly as before. The merged result is identical whatever <n> is: merge-commit parents, Hiji-Source trailers, folders, and message order all follow the order the sources were given, never the order they finished in. Each source is fetched into its own temporary staging repository inside the output git directory and then imported into the output in input order, and the staging copies are removed before the merge finishes, so a parallel merge needs temporary disk space for those copies on top of the result itself. Parallel fetching mainly helps when several remote sources are slow to reach; local sources may not get any faster, and no time saving is promised. If one source fails, the error names that source, the half-made output is cleaned up, and the exit code is non-zero, with no fake success. --dry-run only records the planned number and fetches nothing. In --json output the dry-run plan and the merge result always carry a jobs integer (1 without the flag), and stdout stays one pure JSON object; --verbose diagnostics stay on stderr. A missing, non-numeric, zero, negative, fractional, or over-16 value, repeating the flag, and combining it with --verify are refused with invalid_jobs before anything is written: hiji --jobs 4, hiji --jobs=4, and hiji --dry-run --jobs 4 are all fine. Relative source and output paths are resolved from the folder hiji is started in, whatever the --jobs value, and so are relative --message-file, --message-template, --template, --bundle, --archive, and --separate-git-dir paths: they are resolved once from that starting folder, never from a source repository or the output folder. Every one of those paths is shown in summaries and JSON exactly as given, not rewritten to an absolute path. A symlink given to --message-file or --message-template is followed and the file is read once before anything is written; --template and the --bundle and --archive destinations keep refusing symlinks. Verify a parallel merge result without this flag, as usual (not with --verify)\n  --timeout <seconds>    Limit how long fetching each remote source may take: also --timeout=<seconds>, once only, a whole number of seconds from 1 to 86400, so --timeout 30 gives each remote source at most 30 seconds, counted from when that source's fetch starts, not a total across sources, so it stays deterministic with --jobs. A fetch that runs past the limit is aborted, the error names the source and the limit, the half-made output is cleaned up, and hiji never silently retries without the limit. Local sources are not limited and hiji warns on stderr that --timeout does not apply to them. The timeout only aborts a fetch that takes too long; it does not make fetching faster and no time saving is promised. When the limit was actually applied to a remote fetch, the merge commit records a Hiji-Timeout: <seconds> trailer. Without the flag behaviour is exactly as before, except merge, dry-run, and verify JSON gain a timeout:null field; with it, merge and dry-run JSON carry the integer. A missing, non-numeric, zero, negative, fractional, or over-86400 value, repeating the flag, and combining it with --verify are refused with invalid_timeout before anything is written: hiji --timeout 30, hiji --timeout=30, and hiji --dry-run --timeout 30 are all fine. Verify a timeout result without this flag, as usual (not with --verify)\n  --retry <n>            Retry fetching a remote source that fails temporarily: also --retry=<n>, once only, a whole number from 0 to 5, meaning n extra attempts after the first, so --retry 2 tries at most three times in total and --retry 0 is one attempt exactly as without the flag. Only temporary remote failures are retried (connection dropped, temporary DNS failure, fetch timeout, server error), with a rising wait of 1, 3, 7, 15, then 31 seconds between attempts, logged one line per retry on stderr so stdout JSON stays pure; --timeout still limits each attempt on its own. Failures that cannot succeed on a retry (authentication refused, repository or branch not found, shallow source) are never retried, and local sources are never retried either: hiji warns on stderr that --retry does not apply to them. Retrying does not make fetching faster and no time saving is promised; if every attempt fails, hiji fails naming the source and the number of attempts, the half-made output is cleaned up, and there is no fake success. The merged result is identical to a merge that succeeded first time: same parents, trailers, folders, and source order. When the flag was applied to a remote source, the merge commit records a Hiji-Retry: <n> trailer (including an explicit 0). Without the flag behaviour is exactly as before, except merge, dry-run, and verify JSON gain a retry:null field; with it, merge and dry-run JSON carry the integer and verify JSON reads it back from the trailer. A missing, non-numeric, negative, fractional, over-5, or repeated value, and combining it with --verify, are refused with invalid_retry before anything is written: hiji --retry 2, hiji --retry=2, and hiji --dry-run --retry 2 are all fine. Verify a retry result without this flag, as usual (not with --verify)\n  -4, --ipv4 / -6, --ipv6  Fetch remote sources over IPv4 only (-4, --ipv4) or IPv6 only (-6, --ipv6), like git fetch -4/-6: exactly one of the four forms, once only, without a value, so hiji --ipv4 <remote-a> <remote-b> <output> and hiji -6 --json <remote-a> <remote-b> <output> are fine, while repeating it (including the alias, such as -4 --ipv4), combining both families, a value form such as --ipv4=true or -4=1, a combined short form such as -46, and combining it with --verify are refused with invalid_ip_version before anything is written. The limit applies to every fetch of a remote source and to resolving a remote source's branch and head before fetching: git ls-remote does not accept -4/-6, so hiji resolves those with a restricted fetch probe into a temporary repository instead of an unrestricted ls-remote, and --timeout, --retry, and --jobs keep applying to each attempt and source as usual. Local sources are not affected and are fetched as usual; when every source is local hiji warns once on stderr that the limit does not apply and carries on, and no Hiji-IP-Version trailer is recorded. When at least one remote source was actually fetched under the limit, the merge commit records a Hiji-IP-Version: 4 or Hiji-IP-Version: 6 trailer. Be honest about the limit: it only restricts how hiji itself fetches remote sources; it does not filter repository contents, history, or addresses written inside a repository, and a proxy, an external transport, a redirect, an SSH or credential helper, or lazy promisor fetching after a --filter merge can still resolve or connect outside this limit. If a remote has no address in the chosen family the fetch fails and hiji never silently falls back to the other family. Without the flag behaviour is exactly as before, except merge, dry-run, and verify JSON gain an ip_version:null field; with it, merge and dry-run JSON carry the integer 4 or 6, and verify JSON always reports ip_version:null because verify does not fetch under this flag. Verify an --ipv4/--ipv6 result without this flag, as usual (not with --verify)\n  --bundle <file>        Also write a git bundle of the merged repository to <file> after the merge commit is created, so the result can be moved or cloned without a server: also --bundle=<file>, once only. The bundle contains HEAD, the output branch, and the --tag tag when one is made, with the full history behind them, so git clone <file> gives a repository whose history reaches every source head. The destination must not exist yet, must not be a folder or symlink, its parent folder must exist, and it must not be inside the output folder, inside a local source, or inside the --template folder; anything else is refused with invalid_bundle before anything is written. The bundle path is not recorded in the merge commit message or trailers, so a local path never leaks into the history. Warning: a bundle is a copy of the repository history and is not encrypted; anyone who gets the file gets that history, so treat it like the repository itself. Without the flag behaviour is exactly as before, except merge, dry-run, and folder-verify JSON gain a bundle:null field; with it, merge and dry-run JSON carry the path exactly as given, bundle-verify JSON carries it too with output null, and --dry-run never creates the file. If writing the bundle fails, the partial bundle file is removed and the half-made output is cleaned up like other late failures, so the merge can simply be repeated. Repeating the flag and a missing value are refused with invalid_bundle before anything is written. With --verify and no positional arguments or --output, --bundle instead checks an existing bundle file directly, without a manual clone: hiji --verify --bundle <file> imports the bundle into a temporary bare repository (no checkout, no network, no hooks; the temporary repository is removed afterwards), proves the merge commit in the result ref history (HEAD when present, otherwise the single branch, otherwise the single tag), that its parents match the Hiji-Source trailers per source in order, that every source history is reachable, whether each source folder matches or changed, and that git fsck --full passes. The bundle file is only read and never changed, a symlink to it is followed like other explicit input files, and a relative path is resolved once from the starting folder while summaries and JSON show it exactly as given. Verify JSON keeps the usual verify shape with bundle set to that path and output null; each source entry carries folder, branch, and commit from the trailer with repo and moved null, because the bundle does not record where the sources live now. A missing file fails with bundle_not_found, a file that is not a git bundle (including a folder) with bundle_invalid, a damaged or truncated bundle with bundle_corrupt, a bundle that needs prerequisite commits outside the file with bundle_prerequisite_missing, and a sound bundle without Hiji-Source trailers (for example one made before trailers existed) with trailer_missing; none of them passes partially, and the exit code is the same non-zero as a failed folder verify. Positional arguments, --output, --dry-run, and --nama/--branch with this form are refused with invalid_bundle, and merge-only flags keep their usual verify refusals. Passing proves the bundle contents are consistent; it does not prove who made it, because trailers are claims inside the commit, and it does not cover submodule contents, the Git LFS objects behind any pointer files, or symlink targets: Git LFS pointer files, submodule entries (gitlinks), and symlinks (mode 120000) in the bundle tree are detected and reported exactly like folder verify (text warning with aggregate symlink counts per target kind, JSON lfs_pointers, submodules, and symlinks objects with path, target_kind, and target_sha256, raw targets never shown), but the objects and contents they reference are not downloaded or checked for existence or integrity and symlink targets are not followed, so a passing bundle is not proof its LFS objects, submodule contents, or symlink targets are available (see the README Limitations). The same 100-entry display limit, <name>_total/<name>_truncated JSON fields, and text summary lines apply here as in folder verify, with strict failures still from the full scan\n
  --archive <file>       Also write a .tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz archive of the merged tree to <file> after the merge commit is created, for sharing the final files without the .git folder: also --archive=<file>, once only. The ending picks the format and there is no format flag: a name ending in .tar writes a plain tar, a name ending in .tar.gz writes the same tar gzip-compressed (usually smaller to share, with no size or ratio promised, and the gzip bytes are not promised identical between runs or git versions even for the same tree), a name ending in .tgz writes that same gzip-compressed tar under the shorter .tgz alias (not a different format; the .tgz bytes are likewise not promised identical between runs or git versions even for the same tree), a name ending in .zip writes a zip archive of the same tree (the zip bytes are likewise not promised identical between runs, git versions, or time zones even for the same tree; only the entry paths, contents, and prefix are the same), a name ending in .tar.xz writes the same tar XZ-compressed, a name ending in .txz writes that same XZ-compressed tar under the shorter .txz alias (not a different format; available since 0.68.0, and older versions refuse the ending), a name ending in .tar.zst writes the same tar Zstandard-compressed, a name ending in .tzst writes that same Zstandard-compressed tar under the shorter .tzst alias (not a different format; available since 0.70.0, and older versions refuse the ending), a name ending in .tar.bz2 writes the same tar bzip2-compressed, a name ending in .tbz2 writes that same bzip2-compressed tar under the shorter .tbz2 alias (not a different format; available since 0.69.0, and older versions refuse the ending), a name ending in .tbz writes that same bzip2-compressed tar under the older shorter .tbz alias (not a different format; available since 0.72.0, and older versions refuse the ending; some recipient tools do not recognise the .tbz ending automatically even though the contents are the same tar+bzip2, so open it by forcing bzip2, for example with tar -tjf, or choose .tar.bz2 for the most explicit name), a name ending in .tar.lz4 writes the same tar LZ4-compressed, and a name ending in .tar.br writes the same tar Brotli-compressed, a name ending in .tar.lzma writes the same tar compressed in the legacy LZMA-Alone format (not the modern .xz container renamed), a name ending in .tlz writes that same LZMA-Alone-compressed tar under the shorter .tlz alias (not a different format; available since 0.71.0, and older versions refuse the ending), a name ending in .tar.7z writes the same tar inside a 7z archive as a single hiji.tar entry, a name ending in .tar.zpaq writes the same tar inside a ZPAQ archive, and a name ending in .tar.rz writes the same tar rzip-compressed, and a name ending in .tar.lzo writes the same tar LZO-compressed with lzop, and a name ending in .tar.lz writes the same tar lzip-compressed, and a name ending in .tar.lrz writes the same tar lrzip-compressed (available since 0.73.0, and older versions refuse the ending; for these twelve endings and the .txz, .tbz2, .tzst, .tlz, and .tbz aliases of four of them, the entry paths, contents, and prefix are the same as the other endings, while the compressed bytes, size, and speed are not promised identical or better between runs, machines, git versions, or compressor versions even for the same tree, and the recipient needs a tool that can open that format; choose .zip for the widest built-in opener support, .tar.zst or .tzst when the recipient has Zstandard tooling, .tar.xz when the recipient has XZ tooling, .tar.bz2, .tbz2, or .tbz when the recipient has bzip2 tooling, .tar.lz4 when the recipient has LZ4 tooling, .tar.br when the recipient has Brotli tooling, .tar.lzma or .tlz when the recipient has an LZMA-capable extractor, .tar.7z when the recipient has a 7z-compatible extractor, .tar.zpaq when the recipient has a ZPAQ-compatible extractor, .tar.rz when the recipient has rzip tooling, .tar.lzo when the recipient has lzop tooling, and .tar.lz when the recipient has lzip tooling, and .tar.lrz when the recipient has lrzip tooling; none of a .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz archive is promised to open with a built-in tar alone). For .tar.xz and its .txz alias, .tar.zst and its .tzst alias, .tar.bz2 and its .tbz2 and .tbz aliases, .tar.lz4, .tar.br, .tar.lzma and its .tlz alias, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, and .tar.lrz, hiji uses the tar.xz, tar.zst, tar.bz2, tar.lz4, tar.br, tar.lzma, tar.7z, tar.zpaq, tar.rz, tar.lzo, tar.lz, or tar.lrz archive format when the local git provides one (see git archive --list), and otherwise pipes the same tar through the xz, zstd, bzip2, lz4, brotli, or xz command when that tool is on PATH (zstd with ZSTD_CLEVEL and ZSTD_NBTHREADS cleared from its environment so nothing outside can change the level or thread count, bzip2 at the pinned level 6, brotli at the pinned quality 6, and for .tar.lzma xz at the pinned --format=lzma -6 --compress --stdout --threads=1 with XZ_DEFAULTS and XZ_OPT cleared from its environment so nothing outside can change the format or limits), or for .tar.7z through the first of 7zz, 7z, or 7za found on PATH, run without a shell at the pinned arguments a -t7z -sihiji.tar -so -mx=6 -mmt=1 -mtm=off -y -bso0 -bsp0 with the tar on stdin and the archive on stdout, so the destination name and prefix never become tool arguments, for .tar.zpaq through the zpaq command found on PATH, run without a shell at the pinned arguments add - - -method 3 -threads 1 with the tar on stdin and the archive on stdout, for .tar.rz through the rzip command found on PATH, run without a shell at the pinned arguments -6 - with the tar on stdin and the archive on stdout and RZIP cleared from its environment, or for .tar.lzo through the lzop command found on PATH, run without a shell at the pinned arguments -6 -c - with the tar on stdin and the archive on stdout and LZOP and LZOP_OPT cleared from its environment, or for .tar.lz through the lzip command found on PATH, run without a shell at the pinned arguments -c -q -6 with the tar on stdin and the archive on stdout and LZIP cleared from its environment, or for .tar.lrz through the lrzip command on PATH, run without a shell at the pinned arguments -Q -L 6 -p 1 - with the tar on stdin and the archive on stdout and LRZIP pinned to NOCONFIG in its environment so no lrzip.conf can change the level or behaviour, so the destination name and prefix never become tool arguments either. Archive endings are case-insensitive; .ZIP, .Tar.Gz, and .TGZ are equivalent to their lower-case forms, and so are .TAR, .TAR.GZ, .tar.XZ, .tar.ZST, .tar.BZ2, .tar.LZ4, .tar.BR, .tar.LZMA, .tar.7Z, .tar.ZPAQ, .tar.RZ, .tar.LZO, .tar.LZ, .tar.LRZ, .TXZ, .TBZ2, .TZST, .TLZ, and .TBZ for the other endings. The file name must end in .tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz in any capitalisation, with a name before that ending, and the file is written and reported exactly as given, capitalisation included. Stacked endings such as .tar.tgz, .tgz.zip, .tar.gz.zip, .tar.gz.tgz, .tar.xz.zip, .tar.zst.zip, .tar.xz.tgz, .tar.zst.tgz, .tar.bz2.zip, .tar.bz2.tgz, .tar.lz4.zip, .tar.lz4.tgz, .tar.br.zip, .tar.br.tgz, .tar.lzma.zip, .tar.lzma.tgz, .tar.7z.zip, .tar.7z.tgz, .tar.tar.7z, .tar.zpaq.zip, .tar.zpaq.tgz, .tar.tar.zpaq, .tar.rz.zip, .tar.rz.tgz, .tar.tar.rz, .tar.lzo.zip, .tar.lzo.tgz, .tar.tar.lzo, .tar.lz.zip, .tar.lz.tgz, .tar.tar.lz, .tar.lrz.zip, .tar.lrz.tgz, .tar.tar.lrz, .tar.lrz.txz, .tar.lrz.tbz2, .tar.lrz.tzst, .tar.lrz.tlz, .tar.lrz.tbz, .tar.txz, .txz.zip, .txz.tgz, .txz.gz, .tar.tbz2, .tbz2.zip, .tbz2.tgz, .tbz2.txz, .tbz2.gz, .tar.tzst, .tzst.zip, .tzst.tgz, .tzst.txz, .tzst.tbz2, .tzst.gz, .tar.tlz, .tlz.zip, .tlz.tgz, .tlz.txz, .tlz.tbz2, .tlz.tzst, .tlz.gz, .tar.tbz, .tbz.zip, .tbz.tgz, .tbz.txz, .tbz.tbz2, .tbz.tzst, .tbz.tlz, and .tbz.gz (in any capitalisation), .zip.gz, .gz alone, .xz, .zst, .bz2, .lz4, .br, .lzma, .7z, .zpaq, .rz, .lzo, .lz, or .lrz alone, .zip.xz, .tar.xz.gz, .tar.bz2.gz, .tar.lz4.gz, .tar.br.gz, .tar.lzma.gz, .tar.7z.gz, .tar.zpaq.gz, .tar.rz.gz, .tar.lzo.gz, .tar.lz.gz, .tar.lrz.gz, any other ending, no ending, a trailing dot or space after the ending, and a file named exactly one of those endings or with only dots before it (such as .ZIP or ..zip) are all refused with invalid_archive before anything is written. If the git on this machine does not support the tar.gz, tgz, or zip archive format, or neither git nor an xz, zstd, bzip2, lz4, brotli, or xz command on PATH can write the requested tar.xz, tar.zst (a .tzst name is that same tar.zst format under its alias and needs Zstandard tooling when git provides no tar.zst format), tar.bz2 (a .tbz2 or .tbz name is that same tar.bz2 format under its alias and needs bzip2 tooling when git provides no tar.bz2 format), tar.lz4, tar.br, or tar.lzma (a .tlz name is that same tar.lzma format under its alias and needs LZMA tooling when git provides no tar.lzma format) format, neither git nor a 7zz, 7z, or 7za command on PATH can write the requested tar.7z format, or neither git nor a zpaq command on PATH can write the requested tar.zpaq format, neither git nor an rzip command on PATH can write the requested tar.rz format, or neither git nor an lzop command on PATH can write the requested tar.lzo format, or neither git nor a lzip command on PATH can write the requested tar.lz format, or neither git nor an lrzip command on PATH can write the requested tar.lrz format, the merge fails with archive_format_unsupported before the archive file is created and never silently falls back to another format under that name; use a .tar name there instead. An empty merged tree, or one where export-ignore removes every file, still produces a valid archive holding only the prefix folder entry in a .zip. The archive is made with git archive from the merge commit itself, so it holds a snapshot of that commit's file tree: no .git folder, no commit history, and no proof of where the sources came from. Unlike --bundle, which carries the Git objects and history for cloning or --verify, an archive only carries the final files. Entries sit under a folder prefix by default (the output folder name plus /, see --archive-prefix), so extracting it does not scatter files into the destination folder. The .gitattributes rules in the merged tree are honoured exactly as git archive honours them: a path marked export-ignore is left out of the archive even though it stays in the merged repository, and a file marked export-subst has its format placeholders (such as $Format:%H$) replaced with data from the merge commit, so the archive is not always byte-identical to the merged tree. Submodule contents do not travel: a submodule entry is only a gitlink pointing at a commit in another repository, and the archive holds no files under that path. A symlink is stored as a link with its target string and the target is never followed, so the file or folder it points at is not included; in a .zip opened on Windows a symlink is not guaranteed to be recreated as a symlink and may become a plain text file holding the target, so use a tar ending when symlinks must be preserved. A Git LFS pointer file is stored as the small pointer text itself, not the large file behind it. The destination must not exist yet, must not be a folder or symlink, its parent folder must exist, and it must not be inside the output folder, inside the separate git directory, inside a local source, or inside the --template folder, and it must not be the same file as the --bundle destination; anything else is refused with invalid_archive before anything is written. A relative path is resolved once from the folder hiji is started in, and summaries and JSON show it exactly as given. The archive path is not recorded in the merge commit message or trailers. Warning: an archive is a plain copy of the final files and is not encrypted; anyone who gets the file can read its contents, so treat it like the files themselves. Without the flag behaviour is exactly as before, except merge, dry-run, and verify JSON gain archive:null and archive_sha256:null fields; with it, merge and dry-run JSON carry the path exactly as given as a plain string, and --dry-run shows the planned path and prefix and never creates the file. If writing the archive fails partway, the partial archive file is removed and the half-made output is cleaned up like other late failures (archive_failed), so the merge can simply be repeated. Repeating the flag, a missing value, and combining it with --verify are refused with invalid_archive before anything is written; verify a merged result without this flag, as usual (not with --verify)
  --archive-prefix <prefix>  Folder prefix for the entries inside the --archive file (.tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz): also --archive-prefix=<prefix>, once only, and only together with --archive. Without this flag the prefix is the output folder name plus /, so every entry sits under that folder. A custom prefix such as --archive-prefix rilis/v1 puts every entry under rilis/v1/ instead (one trailing / is added when missing), and --archive-prefix= (an empty value) means no prefix at all, so entries sit at the top of the archive for machine consumption. An absolute prefix, a .. or . segment, an empty segment such as a//b, a backslash, control characters including newline, and a prefix that is .git or starts with .git/ are refused with invalid_archive before anything is written; a dangerous prefix is never silently cleaned into a different one. Giving this flag without --archive, repeating it, a missing value, and combining it with --verify are also refused with invalid_archive before anything is written, and --dry-run shows the final prefix without creating anything (not with --verify)
  --archive-sha256       Also write a companion checksum file next to the --archive file, named by appending .sha256 to the archive path exactly as given, holding one standard sha256sum line \"<hex>  <archive file name only>\" (two spaces, file name only, no folder), so the recipient can run sha256sum -c <archive>.sha256 from the archive folder and detect a damaged or changed archive; the checksum only proves the archive bytes match the companion, not who made either file. Available since 0.74.0, and older versions refuse this flag as unknown before writing anything. Once only and without a value, and only together with --archive: giving it without --archive, repeating it, giving it a value such as --archive-sha256=x, and combining it with --verify are refused with invalid_archive_sha256 before anything is written. The companion destination must not exist yet (a file, a symlink including a broken one, or a folder there is refused with invalid_archive_sha256 before anything is written, and an existing companion is never overwritten or followed), and it must not be the same file as the --bundle destination or sit inside the output folder, the separate git directory, a local source, or the --template folder. Merge and dry-run JSON carry archive_sha256 as the companion path derived exactly from the archive path as given, or null without this flag; verify JSON always reports archive_sha256:null. --dry-run shows the planned companion path and never creates the archive or the companion. If writing the companion fails partway, the partial companion and the archive from this run are removed and the half-made output is cleaned up like other late failures (archive_failed), so the merge can simply be repeated (not with --verify)
  --stat                 Print a summary of the merged tree: total files, inserted and deleted lines, and binary files, plus the same numbers per source folder, in input order. After a merge it summarizes the new merge commit; with --verify it summarizes, in the same run, the tree of the merge commit being verified, so one CI step proves the merge and reports its size: hiji --verify --stat --json merged repo-a repo-b. The numbers count the contents of that tree against the empty tree (basis empty_tree), not the change against any one source, so deletions are 0 and insertions are the text lines present in the tree; a binary file counts as one file with no lines, an empty source folder reports 0 files, and an empty merged tree reports a valid zero summary. Identical statistics can come from different contents, and --stat by itself does not prove which sources were used, that the merge is complete, or where the contents originated; that proof is the verify verdict printed above the summary. The count is taken from the commit object with pinned git settings (core.autocrlf=false, core.eol=lf, diff.algorithm=myers, diff.indentHeuristic=false, --numstat -z --no-renames --no-ext-diff --no-textconv, no external diff driver or textconv, system/global git config and attributes ignored), so the same tree gives the same numbers on any machine. Once only and without a value; --stat=<anything> and repeating it are refused with invalid_stat before anything is checked or written. With --json the result carries a top-level stat object of the same shape in merge and verify modes {\"basis\":\"empty_tree\",\"tree_commit\":sha,\"tree_source\":\"merge_commit\"|\"verified_merge\"|\"head_unproven\"|\"trailer_unproven\",\"total\":{\"files\":N,\"insertions\":N,\"deletions\":0,\"binary_files\":N},\"per_source\":[{\"folder\":name,\"files\":N,\"insertions\":N,\"deletions\":0,\"binary_files\":N}],\"warnings\":[]} naming the commit whose tree was counted: verified_merge when the Hiji-Source trailers and parents prove it, head_unproven for an older result without trailers, trailer_unproven when trailers exist but the parents do not match. Without the flag every JSON form carries stat:null instead. Text verify prints the verdict first, then the evidence, then the labelled stat summary last. If verify fails but the tree can still be read, the summary is still shown and the exit code stays the verify failure; if no tree can be read (missing output, not a repository, no commits) stat stays null. If counting itself fails, the explicitly requested summary has failed, so the command exits 1 even when the merge or the verify itself succeeded: JSON ok is false with a failures entry coded stat_failed in verify mode (stat_failed_after_merge after a merge), stat still carries total:null with that code in warnings and no partial numbers, and the merged result, any --bundle/--archive companions, and the verify verdict are kept and reported as they are, so the merge never needs repeating just for the summary; when verify itself also fails, both failures are reported, the verify failure first, and the exit code stays the verify failure. Text prints the merge or verify verdict first and the stat failure after it. With --dry-run nothing is written and no numbers are invented: text shows a planned stat line and JSON carries stat:null with dry_run:true, because the merged tree does not exist yet; --verify --stat --dry-run is refused with invalid_verify_dry_run, --verify --stat --archive with invalid_archive, and --verify --bundle with --stat with invalid_bundle. --quiet still prints the stat lines (only the rest of the summary is suppressed), and when counting fails --quiet still shows the stat failure on stderr with exit 1, and --stat combines freely with --json and --verbose, and with --bundle and --archive in merge mode: hiji repo-a repo-b merged --stat --json, hiji --verify merged repo-a repo-b --stat\n  -q, --quiet            Suppress the human success summary on stdout, like git commit --quiet: a successful merge, --dry-run, or --verify prints nothing and exits 0, while errors still go to stderr with the same exit code as without the flag. Once only and without a value; --quiet=<anything>, -q<anything>, and repeating it are refused with invalid_quiet before anything is written, and combining it with --json is refused with invalid_quiet_json (the JSON schema is unchanged and has no quiet field). Combining it with --verify or --dry-run is fine: hiji --quiet, hiji -q, hiji --verify --quiet
  -v, --verbose          Print extra diagnostics to stderr only: per source the repository, folder, branch, head commit, and commit count, plus the output folder and the merge commit (for --dry-run, the plan and a clear note that nothing will be written; for --verify, the checks that passed). Stdout is exactly the same as without the flag, human text and JSON alike, and the JSON schema is unchanged with no verbose field, so hiji --verbose, hiji -v, hiji --verbose --json, hiji --verify --verbose, and hiji --dry-run --verbose are all fine. Once only and without a value; --verbose=<anything>, -v<anything> (other than the combined -vq/-qv below), and repeating it are refused with invalid_verbose before anything is written, and combining it with --quiet/-q, including -vq and -qv, is refused with invalid_verbose_quiet (a wrongly shaped verbose is reported first). Errors still go to stderr with the same exit code, and a refused verbose flag prints no diagnostics of its own
  --color[=<always|auto|never>]  Colour the human output labels, like git --color: bare --color means --color=always, --color=never never colours, and the default --color=auto colours only when the destination is a terminal (stdout for the summary, stderr for verbose diagnostics and errors, judged separately), unless NO_COLOR is set (any value, including empty) or TERM=dumb, both of which switch auto off; --color=always wins over NO_COLOR and TERM=dumb. Only mode/status/error labels are coloured (the success word, Dry run, verify pass/fail, the verbose: prefix, and the error prefix); paths, names, hashes, and values stay plain and every colour is closed with a reset. With --json, stdout stays one pure JSON object with no ANSI codes and no color field, while verbose diagnostics on stderr follow the stderr colour decision. Combining it with --quiet, --verbose, --verify, or --dry-run is fine: hiji --color, hiji --color=always, hiji --color=never, hiji --verify --color=always, hiji --dry-run --color=never. A separate value word is not taken (write --color=always, not --color always). Once only; any other value (including empty or different capitalization) and repeating it are refused with invalid_color before anything is written
  --progress             Show plain stage progress lines on stderr, like git --progress: one \"hiji: progress <stage>/<total> <label>\" line per stage (merge: validating inputs, initializing output repository, fetching sources, creating merge commit, finishing output, done; --verify: validating inputs, checking output repository, resolving sources, checking folders and merge commit, checking object integrity, done; --dry-run: validating inputs (dry-run), planning merge (dry-run), done (dry-run, nothing written)). Without the flag progress shows only when stderr is a terminal and --quiet is not given; --progress forces it even when stderr is a file or pipe. Lines are plain text with no ANSI codes and no carriage returns, even with --color=always, and the final done line appears only on success: a failure leaves the error as the last line, with no fake done. Stdout is unchanged, human text and JSON alike, and the JSON schema is unchanged with no progress field, so hiji --progress, hiji --progress --json, hiji --verify --progress, and hiji --dry-run --progress are all fine. Once only and without a value; --progress=<anything>, repeating it, and combining it with --no-progress are refused with invalid_progress before anything is written, and combining it with --quiet/-q is refused with invalid_progress_quiet (a wrongly shaped flag is reported first). An early failure prints no progress at all, and with --json its stdout stays one pure JSON object with the usual failures code and stderr stays empty
  --no-progress          Never show stage progress lines, like git --no-progress, neither on a terminal nor to a file; stdout, JSON, and exit codes are unchanged and there is no progress field in JSON. Combining it with --quiet/-q, --verbose, --color, --verify, --dry-run, or --json is fine: hiji --no-progress, hiji --no-progress --quiet, hiji --verify --no-progress, hiji --dry-run --no-progress --json. Once only and without a value; --no-progress=<anything>, repeating it, and combining it with --progress are refused with invalid_progress before anything is written
  --dry-run              Print the merge plan and exit without writing anything. Every mode (merge, --dry-run, --verify, and --verify --bundle) first checks that git can be run: hiji requires an executable `git` on PATH, and if git is missing or cannot be run the command fails before writing anything with code git_unavailable in JSON and text, exit non-zero, no output created and any existing output left unchanged; argument errors are still reported first, and there is no overall minimum git version, features that need a newer git are gated per feature
  --verify               Check a merged output against its sources and exit; with --bundle <file> and no positional arguments, check that bundle file directly instead (see --bundle). Git LFS pointer files in the merged tree are detected and reported (text warning, JSON lfs_pointers with path, oid, and size) because the LFS objects behind them are not downloaded or verified; without --strict that is a warning only, and a file with the exact LFS pointer header but a broken oid or size fails as invalid_lfs_pointer either way. Submodule entries (gitlinks, mode 160000) in the merged tree are likewise detected and reported (text warning, JSON submodules array with path and commit, always present and empty when there are none) because the submodule contents live in another repository and are not fetched or verified, with or without a .gitmodules file; without --strict that is a warning only. Symlinks (mode 120000) in the merged tree are likewise detected and reported (text warning with aggregate counts per target kind only, JSON symlinks array of objects with path, target_kind, and target_sha256, always present and empty when there are none, raw targets never shown) because their targets are not followed or verified, whether they point at a file, a folder, nowhere, an absolute path, or outside the repository; target_kind is one of relative_inside, relative_outside, absolute, broken_or_missing, or unreadable, classified lexically from the target string stored in the tree without following it or touching the filesystem outside the tree, and target_sha256 is the SHA-256 of that exact target string (null when the target blob cannot be read), only a marker for comparing reports, not proof the target exists, can be read, or is safe; a broken symlink is not object corruption and without --strict that is a warning only. Each of the lfs_pointers, invalid_lfs_pointers, submodules, and symlinks lists shows at most 100 entries sorted by path, with <name>_total and <name>_truncated fields always present in JSON and a total/shown/truncated summary line in text; --strict and invalid-pointer failures still come from the full scan, even when the entry that causes them is beyond the 100 shown, and an incomplete scan is reported separately from truncation. Add --stat to also print the merged-tree summary (basis empty_tree) in the same run, below the verdict in text and as the top-level stat object in JSON; a failed verify still shows the summary when the tree can be read and keeps its failure exit code, a counting failure alone exits 1 with stat_failed while the verdict is kept, and both together report the verify failure first\n  --strict               With --verify: fail if a merged folder changed or a source moved since the merge (empty sources still pass; requires the Hiji-Source trailers), fail with lfs_pointer_unverified if the merged tree contains Git LFS pointer files, because their objects are not verified here, and fail with submodule_gitlink_unverified if the merged tree contains submodule entries (gitlinks), because their contents are not verified here, and fail with symlink_unverified if the merged tree contains symlinks, because their targets are not followed or verified here; a healthy repository that uses Git LFS, submodules, or symlinks therefore fails strict verify on purpose, until those objects and contents are fetched and checked separately and the symlinks are reviewed by hand. With --verify --bundle, a changed folder, LFS pointers, submodule gitlinks, and symlinks fail the same way; source movement cannot be checked from a bundle alone\n  --json                 Print one JSON object instead of text (merge, --dry-run, or --verify)\n  --completion <bash|zsh|fish>  Print a shell completion script for bash, zsh, or fish (exactly, lower case) to stdout and exit; also --completion=<shell>. It stands alone: combining it with any other flag or argument, including --json, --verify, or --dry-run, or naming any other shell is refused with invalid_completion before anything is written. It needs no repository and no git, reads no config, and writes no file; redirect stdout to a file yourself to install it (see the README)\n  --man                  Print the manual page (roff, hiji.1) to stdout and exit. It stands alone: combining it with any other flag or argument, including --json, --verify, --dry-run, or --completion, repeating it, or giving it a value (--man=<anything>) is refused with invalid_man before anything is written. It needs no repository and no git, reads no config, and writes no file; redirect stdout to a file yourself to install the page (see the README)\n  --version              Show version\n  -h, --help             Show this help"
}

/// Git-dir sebuah anak folder --from kalau anak
/// itu repo git: folder .git berisi HEAD, berkas
/// .git penunjuk gitdir (worktree/submodule), atau
/// tata letak bare (HEAD + objects/ + refs/).
/// None berarti bukan repo dan anak itu dilewati;
/// berkas .git berformat gitdir: yang targetnya
/// hilang adalah repo rusak, jadi galat berkode,
/// bukan dilewati diam-diam.
fn git_dir_anak_from(anak: &Path, nama: &str) -> Result<Option<PathBuf>, (&'static str, String)> {
    let dotgit = anak.join(".git");
    if dotgit.is_dir() {
        if dotgit.join("HEAD").is_file() {
            return Ok(Some(dotgit));
        }
        return Ok(None);
    }
    if dotgit.is_file() {
        let isi = fs::read_to_string(&dotgit).unwrap_or_default();
        let baris = isi.lines().next().unwrap_or("").trim();
        if let Some(target) = baris.strip_prefix("gitdir:") {
            let target = target.trim();
            let tujuan = if Path::new(target).is_absolute() {
                PathBuf::from(target)
            } else {
                anak.join(target)
            };
            if tujuan.is_dir() && tujuan.join("HEAD").is_file() {
                return Ok(Some(tujuan));
            }
            return Err((
                "invalid_from",
                format!(
                    "waduh, repo '{nama}' di dalam folder --from berkas .git-nya menunjuk gitdir '{target}' yang tidak ada atau rusak, perbaiki repo itu atau keluarkan dari folder sumber, tidak ada yang kuubah"
                ),
            ));
        }
        return Ok(None);
    }
    if anak.join("HEAD").is_file()
        && anak.join("objects").is_dir()
        && anak.join("refs").is_dir()
    {
        return Ok(Some(anak.to_path_buf()));
    }
    Ok(None)
}

/// Pindai folder --from (sejak 0.75.0): repo git
/// anak langsung saja, urut nama folder anak
/// (byte-wise, deterministik), folder/berkas polos
/// dilewati, repo bersarang lebih dalam dan folder
/// sumber itu sendiri tidak ikut. Repo yang sama
/// dua kali kedeteksi dari path kanonik anak dan
/// git-common-dir-nya, jadi symlink ke repo
/// tetangga dan worktree kedua dari repo yang sama
/// ditolak duplicate_source. Kurang dari dua repo
/// ditolak invalid_from. Hasil path sumber bentuk
/// "<folder persis seperti diberikan>/<nama anak>"
/// supaya JSON/trailer sejajar daftar manual.
fn pindai_from(folder: &str) -> Result<Vec<String>, (&'static str, String)> {
    if folder.is_empty() {
        return Err((
            "invalid_from",
            "waduh, --from butuh nama folder sumber, mis. hiji --output merged --from repos".to_string(),
        ));
    }
    let akar = Path::new(folder);
    if !akar.exists() {
        return Err((
            "invalid_from",
            format!("waduh, folder --from '{folder}' tidak ditemukan, periksa path-nya, tidak ada yang kuubah"),
        ));
    }
    if !akar.is_dir() {
        return Err((
            "invalid_from",
            format!("waduh, --from '{folder}' bukan folder, kasih folder yang berisi repo-repo yang mau digabung, tidak ada yang kuubah"),
        ));
    }
    let entri = fs::read_dir(akar).map_err(|e| {
        (
            "invalid_from",
            format!("waduh, folder --from '{folder}' tidak bisa dibaca: {e}, tidak ada yang kuubah"),
        )
    })?;
    // (nama anak, path anak, git-common-dir kanonik)
    let mut kandidat: Vec<(String, PathBuf, PathBuf)> = Vec::new();
    for e in entri {
        let e = e.map_err(|err| {
            (
                "invalid_from",
                format!("waduh, isi folder --from '{folder}' tidak bisa dibaca: {err}, tidak ada yang kuubah"),
            )
        })?;
        let anak = e.path();
        if !anak.is_dir() {
            continue;
        }
        let nama = match e.file_name().into_string() {
            Ok(n) => n,
            Err(_) => {
                // Nama bukan UTF-8: repo di situ tidak
                // bisa disebut di JSON/trailer, jadi
                // ditolak terang-terangan; bukan repo
                // dilewati seperti folder polos lain.
                if git_dir_anak_from(&anak, "?")?.is_some() {
                    return Err((
                        "invalid_from",
                        format!("waduh, ada repo dengan nama folder bukan UTF-8 di dalam --from '{folder}', ganti nama folder repo itu dulu, tidak ada yang kuubah"),
                    ));
                }
                continue;
            }
        };
        if nama == ".git" {
            continue;
        }
        let Some(git_dir) = git_dir_anak_from(&anak, &nama)? else {
            continue;
        };
        // Git-common-dir: worktree menunjuk git-dir
        // sendiri yang berkas commondir-nya menunjuk
        // git-dir utama, jadi dua worktree satu repo
        // ketahuan sama. Tanpa berkas itu git-dir
        // sendiri yang dipakai.
        let umum = match fs::read_to_string(git_dir.join("commondir")) {
            Ok(isi) => {
                let target = isi.trim();
                if Path::new(target).is_absolute() {
                    PathBuf::from(target)
                } else {
                    git_dir.join(target)
                }
            }
            Err(_) => git_dir,
        };
        kandidat.push((nama, anak, path_absolut(&umum)));
    }
    kandidat.sort_by(|a, b| a.0.cmp(&b.0));
    let mut terlihat: Vec<(String, PathBuf, PathBuf)> = Vec::new();
    for (nama, anak, umum) in &kandidat {
        let anak_kanon = path_absolut(anak);
        if let Some((nama_lama, _, _)) = terlihat
            .iter()
            .find(|(_, anak_lama, umum_lama)| *anak_lama == anak_kanon || umum_lama == umum)
        {
            return Err((
                "duplicate_source",
                format!(
                    "waduh, repo '{nama_lama}' dan '{nama}' di dalam folder --from '{folder}' adalah repo yang sama (symlink atau worktree dari repo yang sama), keluarkan salah satu dari folder sumber, tidak ada yang kuubah"
                ),
            ));
        }
        terlihat.push((nama.clone(), anak_kanon, umum.clone()));
    }
    if kandidat.is_empty() {
        return Err((
            "invalid_from",
            format!("waduh, tidak ada repo git langsung di dalam folder --from '{folder}', hiji hanya memindai anak langsung folder itu (bukan folder itu sendiri atau repo bersarang lebih dalam), tidak ada yang kuubah"),
        ));
    }
    if kandidat.len() == 1 {
        return Err((
            "invalid_from",
            format!("waduh, cuma satu repo ('{}') langsung di dalam folder --from '{folder}', butuh minimal dua repo buat digabung, tidak ada yang kuubah", kandidat[0].0),
        ));
    }
    let awalan = folder.trim_end_matches(['/', '\\']);
    Ok(kandidat
        .iter()
        .map(|(nama, _, _)| format!("{awalan}/{nama}"))
        .collect())
}

fn parse_args() -> Result<Args, String> {
    let mut pos: Vec<String> = Vec::new();
    let mut output: Option<PathBuf> = None;
    let mut nama_a = None;
    let mut nama_b = None;
    let mut branch_a = None;
    let mut branch_b = None;
    let mut nama_list: Vec<String> = Vec::new();
    let mut branch_list: Vec<String> = Vec::new();
    let mut message: Option<String> = None;
    let mut message_file: Option<String> = None;
    let mut message_template: Option<String> = None;
    let mut message_template_dobel = false;
    let mut allow_empty_message = false;
    let mut allow_empty_message_dobel = false;
    let mut allow_empty_message_nilai = false;
    let mut edit = false;
    let mut edit_dobel = false;
    let mut edit_nilai = false;
    let mut author: Option<String> = None;
    let mut committer: Option<String> = None;
    let mut date: Option<String> = None;
    let mut author_date: Option<String> = None;
    let mut committer_date: Option<String> = None;
    let mut trailers: Vec<String> = Vec::new();
    let mut signoffs: Vec<Option<String>> = Vec::new();
    let mut co_authors: Vec<String> = Vec::new();
    let mut gpg_sign: Option<Option<String>> = None;
    let mut gpg_sign_off = false;
    let mut signing_format: Option<String> = None;
    let mut output_branch: Option<String> = None;
    let mut origin: Option<String> = None;
    let mut remotes: Vec<String> = Vec::new();
    let mut tag: Option<String> = None;
    let mut tag_dobel = false;
    let mut tag_message: Option<String> = None;
    let mut tag_message_dobel = false;
    let mut encoding: Option<String> = None;
    let mut encoding_dobel = false;
    let mut cleanup: Option<String> = None;
    let mut cleanup_dobel = false;
    let mut log: Option<String> = None;
    let mut log_dobel = false;
    let mut configs: Vec<String> = Vec::new();
    let mut description: Option<String> = None;
    let mut description_dobel = false;
    let mut description_strip_spasi = false;
    let mut object_format: Option<String> = None;
    let mut object_format_dobel = false;
    let mut bare = false;
    let mut bare_dobel = false;
    let mut bare_nilai = false;
    let mut template: Option<String> = None;
    let mut template_dobel = false;
    let mut separate_git_dir: Option<String> = None;
    let mut separate_git_dir_dobel = false;
    let mut no_checkout = false;
    let mut no_checkout_dobel = false;
    let mut no_checkout_nilai = false;
    let mut shared: Option<String> = None;
    let mut shared_dobel = false;
    let mut shared_spasi = false;
    let mut ref_format: Option<String> = None;
    let mut ref_format_dobel = false;
    let mut ref_format_spasi = false;
    let mut ref_format_telanjang = false;
    let mut notes: Vec<String> = Vec::new();
    let mut notes_strip_spasi = false;
    let mut reflog_message: Option<String> = None;
    let mut reflog_message_dobel = false;
    let mut reflog_message_strip_spasi = false;
    let mut depth: Option<String> = None;
    let mut depth_dobel = false;
    let mut depth_hilang = false;
    let mut filter: Option<String> = None;
    let mut filter_dobel = false;
    let mut filter_hilang = false;
    let mut unshallow = false;
    let mut jobs: Option<String> = None;
    let mut jobs_dobel = false;
    let mut jobs_hilang = false;
    let mut timeout: Option<String> = None;
    let mut timeout_dobel = false;
    let mut timeout_hilang = false;
    let mut retry: Option<String> = None;
    let mut retry_dobel = false;
    let mut retry_hilang = false;
    let mut ip_version: Option<u8> = None;
    let mut ip_version_dobel = false;
    let mut ip_version_nilai = false;
    let mut bundle: Option<String> = None;
    let mut bundle_dobel = false;
    let mut bundle_hilang = false;
    let mut archive: Option<String> = None;
    let mut archive_dobel = false;
    let mut archive_hilang = false;
    let mut archive_prefix: Option<String> = None;
    let mut archive_prefix_dobel = false;
    let mut archive_prefix_hilang = false;
    let mut archive_sha256 = false;
    let mut archive_sha256_dobel = false;
    let mut archive_sha256_nilai = false;
    let mut stat = false;
    let mut stat_dobel = false;
    let mut stat_nilai = false;
    let mut from: Option<String> = None;
    let mut from_dobel = false;
    let mut from_hilang = false;
    let mut dry_run = false;
    let mut verify = false;
    let mut strict = false;
    let mut json = false;
    let mut quiet = false;
    let mut quiet_dobel = false;
    let mut quiet_nilai = false;
    let mut verbose = false;
    let mut verbose_dobel = false;
    let mut verbose_nilai = false;
    let mut color = ModeWarna::Auto;
    let mut color_sudah = false;
    let mut color_dobel = false;
    let mut color_nilai_salah = false;
    let mut progress = false;
    let mut progress_dobel = false;
    let mut progress_nilai = false;
    let mut no_progress = false;
    let mut no_progress_dobel = false;
    let mut no_progress_nilai = false;
    let mut progress_keduanya = false;
    let mut bentuk_salah_pertama: Option<&'static str> = None;

    let mut it = env::args().skip(1).peekable();
    while let Some(arg) = it.next() {
        match arg.as_str() {
            "--help" | "-h" => return Err(usage().to_string()),
            "--version" => return Err(format!("hiji {}", env!("CARGO_PKG_VERSION"))),
            "--output" | "-o" => {
                output = Some(PathBuf::from(
                    it.next().ok_or("waduh, --output butuh nama folder")?,
                ))
            }
            "--nama-a" => nama_a = Some(it.next().ok_or("waduh, --nama-a butuh nama folder")?),
            "--nama-b" => nama_b = Some(it.next().ok_or("waduh, --nama-b butuh nama folder")?),
            "--nama" => nama_list.push(it.next().ok_or("waduh, --nama butuh nama folder")?),
            "--branch-a" => branch_a = Some(it.next().ok_or("waduh, --branch-a butuh nama branch")?),
            "--branch-b" => branch_b = Some(it.next().ok_or("waduh, --branch-b butuh nama branch")?),
            "--branch" => branch_list.push(it.next().ok_or("waduh, --branch butuh nama branch")?),
            "--message" | "-m" => {
                message = Some(it.next().ok_or("waduh, --message butuh teks pesan")?)
            }
            "--message-file" | "-F" => {
                if message_file.is_some() {
                    return Err("waduh, --message-file cuma boleh disebut sekali".to_string());
                }
                message_file = Some(it.next().ok_or("waduh, --message-file butuh path berkas pesan")?);
            }
            s if s.starts_with("--message-file=") => {
                if message_file.is_some() {
                    return Err("waduh, --message-file cuma boleh disebut sekali".to_string());
                }
                message_file = Some(s["--message-file=".len()..].to_string());
            }
            s if s.starts_with("-F") && s.len() > 2 => {
                if message_file.is_some() {
                    return Err("waduh, --message-file cuma boleh disebut sekali".to_string());
                }
                message_file = Some(s[2..].to_string());
            }
            "--message-template" => {
                if message_template.is_some() { message_template_dobel = true; }
                let v = it.next().ok_or("waduh, --message-template butuh path berkas template")?;
                if message_template.is_none() { message_template = Some(v); }
            }
            s if s.starts_with("--message-template=") => {
                if message_template.is_some() { message_template_dobel = true; }
                if message_template.is_none() {
                    message_template = Some(s["--message-template=".len()..].to_string());
                }
            }
            "--allow-empty-message" => {
                if allow_empty_message { allow_empty_message_dobel = true; } else { allow_empty_message = true; }
            }
            s if s.starts_with("--allow-empty-message=") => {
                // --allow-empty-message tanpa nilai;
                // bentuk bernilai dicatat supaya ditolak
                // invalid_allow_empty_message di
                // real_main, bukan error parse polos.
                allow_empty_message = true;
                allow_empty_message_nilai = true;
            }
            "--edit" | "-e" => {
                if edit { edit_dobel = true; } else { edit = true; }
            }
            s if s.starts_with("--edit=") => {
                // --edit tanpa nilai; bentuk bernilai
                // dicatat supaya ditolak invalid_edit
                // di real_main, bukan error parse polos.
                edit = true;
                edit_nilai = true;
            }
            s if s.starts_with("-e") && s.len() > 2 => {
                // -e menempel nilai juga tanpa nilai;
                // dicatat sama seperti --edit=<apa pun>.
                edit = true;
                edit_nilai = true;
            }
            "--author" => {
                author = Some(it.next().ok_or("waduh, --author butuh bentuk \"Nama <email>\"")?)
            }
            "--committer" => {
                committer = Some(it.next().ok_or("waduh, --committer butuh bentuk \"Nama <email>\"")?)
            }
            "--date" => {
                if date.is_some() {
                    return Err("waduh, --date cuma boleh disebut sekali".to_string());
                }
                date = Some(it.next().ok_or("waduh, --date butuh tanggal ISO 8601 berzona waktu, mis. 2026-12-27T01:01:00+07:00")?)
            }
            s if s.starts_with("--date=") => {
                if date.is_some() {
                    return Err("waduh, --date cuma boleh disebut sekali".to_string());
                }
                date = Some(s["--date=".len()..].to_string());
            }
            "--author-date" => {
                if author_date.is_some() {
                    return Err("waduh, --author-date cuma boleh disebut sekali".to_string());
                }
                author_date = Some(it.next().ok_or("waduh, --author-date butuh tanggal ISO 8601 berzona waktu, mis. 2026-12-27T01:01:00+07:00")?)
            }
            s if s.starts_with("--author-date=") => {
                if author_date.is_some() {
                    return Err("waduh, --author-date cuma boleh disebut sekali".to_string());
                }
                author_date = Some(s["--author-date=".len()..].to_string());
            }
            "--committer-date" => {
                if committer_date.is_some() {
                    return Err("waduh, --committer-date cuma boleh disebut sekali".to_string());
                }
                committer_date = Some(it.next().ok_or("waduh, --committer-date butuh tanggal ISO 8601 berzona waktu, mis. 2026-12-27T01:01:00+07:00")?)
            }
            s if s.starts_with("--committer-date=") => {
                if committer_date.is_some() {
                    return Err("waduh, --committer-date cuma boleh disebut sekali".to_string());
                }
                committer_date = Some(s["--committer-date=".len()..].to_string());
            }
            "--trailer" => {
                trailers.push(it.next().ok_or("waduh, --trailer butuh bentuk kunci=nilai")?)
            }
            "--signoff" | "-s" => {
                // Telanjang tidak menelan token berikutnya
                // (Sol): -s --dry-run dan -s <repo> aman.
                // Bentuk lama --signoff "Nama <email>" tetap
                // sah: token berikutnya hanya ditelan kalau
                // mirip percobaan identitas (mengandung <, @,
                // spasi, atau kosong), bukan nama repo polos.
                let eksplisit = match it.peek() {
                    Some(n) if n.is_empty()
                        || n.trim().is_empty()
                        || n.contains('<')
                        || n.contains('@')
                        || n.contains(char::is_whitespace) =>
                    {
                        Some(it.next().unwrap())
                    }
                    _ => None,
                };
                signoffs.push(eksplisit);
            }
            s if s.starts_with("--signoff=") => {
                signoffs.push(Some(s["--signoff=".len()..].to_string()));
            }
            s if s.starts_with("-s") && s.len() > 2 => {
                return Err(
                    "waduh, -s tidak menerima nilai menempel; pakai -s saja buat identitas yang berlaku, atau --signoff=\"Nama <email>\""
                        .to_string(),
                );
            }
            "--co-author" => {
                let v = it.next().ok_or("waduh, --co-author butuh bentuk \"Nama <email>\"")?;
                if v.starts_with('-') {
                    return Err("waduh, nilai --co-author diawali strip pakai bentuk --co-author=\"Nama <email>\"".to_string());
                }
                co_authors.push(v);
            }
            s if s.starts_with("--co-author=") => {
                co_authors.push(s["--co-author=".len()..].to_string());
            }
            "--gpg-sign" | "-S" => { gpg_sign = Some(None); gpg_sign_off = false; }
            "--no-gpg-sign" => { gpg_sign = None; gpg_sign_off = true; }
            s if s.starts_with("--gpg-sign=") => {
                gpg_sign = Some(Some(s["--gpg-sign=".len()..].to_string()));
                gpg_sign_off = false;
            }
            s if s.starts_with("-S") && s.len() > 2 => {
                gpg_sign = Some(Some(s[2..].to_string()));
                gpg_sign_off = false;
            }
            "--signing-format" => {
                if signing_format.is_some() {
                    return Err("waduh, --signing-format cuma boleh disebut sekali".to_string());
                }
                signing_format = Some(
                    it.next().ok_or("waduh, --signing-format butuh openpgp, ssh, atau x509")?,
                );
            }
            s if s.starts_with("--signing-format=") => {
                if signing_format.is_some() {
                    return Err("waduh, --signing-format cuma boleh disebut sekali".to_string());
                }
                signing_format = Some(s["--signing-format=".len()..].to_string());
            }
            "--output-branch" => {
                if output_branch.is_some() {
                    return Err("waduh, --output-branch cuma boleh disebut sekali".to_string());
                }
                output_branch = Some(
                    it.next().ok_or("waduh, --output-branch butuh nama branch")?,
                );
            }
            s if s.starts_with("--output-branch=") => {
                if output_branch.is_some() {
                    return Err("waduh, --output-branch cuma boleh disebut sekali".to_string());
                }
                output_branch = Some(s["--output-branch=".len()..].to_string());
            }
            "--origin" => {
                if origin.is_some() {
                    return Err("waduh, --origin cuma boleh disebut sekali".to_string());
                }
                origin = Some(it.next().ok_or("waduh, --origin butuh url repo tujuan")?);
            }
            s if s.starts_with("--origin=") => {
                if origin.is_some() {
                    return Err("waduh, --origin cuma boleh disebut sekali".to_string());
                }
                origin = Some(s["--origin=".len()..].to_string());
            }
            "--remote" => {
                remotes.push(it.next().ok_or("waduh, --remote butuh bentuk nama=url, mis. --remote upstream=https://contoh.id/repo.git")?)
            }
            s if s.starts_with("--remote=") => {
                remotes.push(s["--remote=".len()..].to_string());
            }
            "--tag-message" => {
                let v = it.next().ok_or("waduh, --tag-message butuh teks pesan tag")?;
                if tag_message.is_some() { tag_message_dobel = true; } else { tag_message = Some(v); }
            }
            s if s.starts_with("--tag-message=") => {
                let v = s["--tag-message=".len()..].to_string();
                if tag_message.is_some() { tag_message_dobel = true; } else { tag_message = Some(v); }
            }
            "--tag" => {
                let v = it.next().ok_or("waduh, --tag butuh nama tag")?;
                if tag.is_some() { tag_dobel = true; } else { tag = Some(v); }
            }
            s if s.starts_with("--tag=") => {
                let v = s["--tag=".len()..].to_string();
                if tag.is_some() { tag_dobel = true; } else { tag = Some(v); }
            }
            "--encoding" => {
                let v = it.next().ok_or("waduh, --encoding butuh nama encoding, mis. utf-8")?;
                if encoding.is_some() { encoding_dobel = true; } else { encoding = Some(v); }
            }
            s if s.starts_with("--encoding=") => {
                let v = s["--encoding=".len()..].to_string();
                if encoding.is_some() { encoding_dobel = true; } else { encoding = Some(v); }
            }
            "--cleanup" => {
                let v = it.next().ok_or("waduh, --cleanup butuh mode: default, strip, whitespace, verbatim, atau scissors")?;
                if cleanup.is_some() { cleanup_dobel = true; } else { cleanup = Some(v); }
            }
            s if s.starts_with("--cleanup=") => {
                let v = s["--cleanup=".len()..].to_string();
                if cleanup.is_some() { cleanup_dobel = true; } else { cleanup = Some(v); }
            }
            "--log" => {
                // Telanjang = 20 per sumber (git merge --log);
                // token berikutnya tidak ditelan, jadi
                // --log 5 membaca 5 sebagai repo.
                if log.is_some() { log_dobel = true; } else { log = Some("20".to_string()); }
            }
            s if s.starts_with("--log=") => {
                let v = s["--log=".len()..].to_string();
                if log.is_some() { log_dobel = true; } else { log = Some(v); }
            }
            "--config" => {
                configs.push(it.next().ok_or("waduh, --config butuh bentuk kunci=nilai, mis. --config user.name=\"Nama Kamu\"")?)
            }
            s if s.starts_with("--config=") => {
                configs.push(s["--config=".len()..].to_string());
            }
            "--description" => {
                let v = it.next().ok_or("waduh, --description butuh teks deskripsi repo hasil")?;
                // Nilai diawali strip lewat bentuk spasi
                // dicatat, ditolak invalid_description di
                // real_main: teks begitu pakai bentuk
                // --description=<teks> supaya tidak tertukar
                // flag lain.
                if v.starts_with('-') { description_strip_spasi = true; }
                if description.is_some() { description_dobel = true; } else { description = Some(v); }
            }
            s if s.starts_with("--description=") => {
                let v = s["--description=".len()..].to_string();
                if description.is_some() { description_dobel = true; } else { description = Some(v); }
            }
            "--object-format" => {
                let v = it.next().ok_or("waduh, --object-format butuh sha1 atau sha256")?;
                if object_format.is_some() { object_format_dobel = true; } else { object_format = Some(v); }
            }
            s if s.starts_with("--object-format=") => {
                let v = s["--object-format=".len()..].to_string();
                if object_format.is_some() { object_format_dobel = true; } else { object_format = Some(v); }
            }
            "--bare" => {
                if bare { bare_dobel = true; } else { bare = true; }
            }
            s if s.starts_with("--bare=") => {
                // --bare tanpa nilai; bentuk bernilai
                // dicatat supaya ditolak invalid_bare di
                // real_main, bukan error parse polos.
                bare = true;
                bare_nilai = true;
            }
            "--template" => {
                let v = it.next().ok_or("waduh, --template butuh folder template")?;
                if template.is_some() { template_dobel = true; } else { template = Some(v); }
            }
            s if s.starts_with("--template=") => {
                let v = s["--template=".len()..].to_string();
                if template.is_some() { template_dobel = true; } else { template = Some(v); }
            }
            "--separate-git-dir" => {
                let v = it.next().ok_or("waduh, --separate-git-dir butuh folder git-dir")?;
                if separate_git_dir.is_some() { separate_git_dir_dobel = true; } else { separate_git_dir = Some(v); }
            }
            s if s.starts_with("--separate-git-dir=") => {
                let v = s["--separate-git-dir=".len()..].to_string();
                if separate_git_dir.is_some() { separate_git_dir_dobel = true; } else { separate_git_dir = Some(v); }
            }
            "--no-checkout" => {
                if no_checkout { no_checkout_dobel = true; } else { no_checkout = true; }
            }
            s if s.starts_with("--no-checkout=") => {
                // --no-checkout tanpa nilai; bentuk
                // bernilai dicatat supaya ditolak
                // invalid_no_checkout di real_main,
                // bukan error parse polos.
                no_checkout = true;
                no_checkout_nilai = true;
            }
            "--shared" => {
                // Telanjang = group, token berikutnya
                // tidak ditelan sebagai nilai. Bentuk
                // spasi --shared <mode> ditolak
                // invalid_shared di real_main karena
                // ambigu dengan argumen repo: kata mode
                // yang sah persis sesudah --shared, atau
                // kata polos apa pun sesudah daftar
                // argumen posisional sudah lengkap,
                // dicatat sebagai percobaan bentuk spasi
                // (repo bernama persis kata mode ditaruh
                // sebelum --shared atau ditulis ./group).
                let posisional_lengkap = if verify {
                    pos.len() >= 3
                } else if output.is_some() {
                    pos.len() >= 2
                } else {
                    pos.len() >= 3
                };
                let spasi = match it.peek() {
                    Some(n) if !n.starts_with('-')
                        && (posisional_lengkap || mode_shared_dikenal(n)) =>
                    {
                        true
                    }
                    _ => false,
                };
                if spasi {
                    it.next();
                    shared_spasi = true;
                }
                if shared.is_some() { shared_dobel = true; } else { shared = Some("group".to_string()); }
            }
            s if s.starts_with("--shared=") => {
                let v = s["--shared=".len()..].to_string();
                if shared.is_some() { shared_dobel = true; } else { shared = Some(v); }
            }
            "--ref-format" => {
                // Nilai hanya bentuk sama-dengan
                // --ref-format=<files|reftable>.
                // Telanjang ditolak, dan bentuk spasi
                // --ref-format <nilai> ditolak karena
                // ambigu dengan argumen repo: kata
                // files/reftable persis sesudahnya,
                // atau kata polos apa pun sesudah
                // daftar argumen posisional lengkap,
                // dicatat sebagai percobaan bentuk
                // spasi dan ditelan supaya penolakannya
                // berkode invalid_ref_format di
                // real_main, bukan error parse polos
                // (repo bernama persis files/reftable
                // ditaruh sebelum flag ini atau ditulis
                // ./files).
                let posisional_lengkap = if verify {
                    pos.len() >= 3
                } else if output.is_some() {
                    pos.len() >= 2
                } else {
                    pos.len() >= 3
                };
                let spasi = match it.peek() {
                    Some(n) if !n.starts_with('-')
                        && (posisional_lengkap
                            || matches!(n.as_str(), "files" | "reftable")) =>
                    {
                        true
                    }
                    _ => false,
                };
                if ref_format.is_some() || ref_format_spasi || ref_format_telanjang {
                    ref_format_dobel = true;
                }
                if spasi {
                    it.next();
                    ref_format_spasi = true;
                } else {
                    ref_format_telanjang = true;
                }
            }
            s if s.starts_with("--ref-format=") => {
                let v = s["--ref-format=".len()..].to_string();
                if ref_format.is_some() || ref_format_spasi || ref_format_telanjang {
                    ref_format_dobel = true;
                } else {
                    ref_format = Some(v);
                }
            }
            "--note" => {
                let v = it.next().ok_or("waduh, --note butuh teks catatan")?;
                // Nilai diawali strip lewat bentuk spasi
                // dicatat, ditolak invalid_note di
                // real_main: teks begitu pakai bentuk
                // --note=<teks> supaya tidak tertukar
                // flag lain, pola --description.
                if v.starts_with('-') { notes_strip_spasi = true; }
                notes.push(v);
            }
            s if s.starts_with("--note=") => {
                notes.push(s["--note=".len()..].to_string());
            }
            "--reflog-message" => {
                let v = it.next().ok_or("waduh, --reflog-message butuh teks pesan reflog")?;
                // Nilai diawali strip lewat bentuk spasi
                // dicatat, ditolak invalid_reflog_message
                // di real_main: teks begitu pakai bentuk
                // --reflog-message=<teks> supaya tidak
                // tertukar flag lain, pola --description.
                if v.starts_with('-') { reflog_message_strip_spasi = true; }
                if reflog_message.is_some() { reflog_message_dobel = true; } else { reflog_message = Some(v); }
            }
            s if s.starts_with("--reflog-message=") => {
                let v = s["--reflog-message=".len()..].to_string();
                if reflog_message.is_some() { reflog_message_dobel = true; } else { reflog_message = Some(v); }
            }
            "--depth" => {
                // Nilai hilang (flag terakhir) dicatat
                // supaya ditolak invalid_depth di
                // real_main, bukan error parse polos,
                // jadi --json tetap satu objek berkode.
                // Token berikutnya selalu diambil jadi
                // nilai, termasuk yang diawali strip
                // (negatif/bukan angka), supaya semuanya
                // ditolak invalid_depth yang sama.
                match it.next() {
                    Some(v) => {
                        if depth.is_some() { depth_dobel = true; } else { depth = Some(v); }
                    }
                    None => {
                        if depth.is_some() { depth_dobel = true; }
                        depth_hilang = true;
                    }
                }
            }
            s if s.starts_with("--depth=") => {
                let v = s["--depth=".len()..].to_string();
                if depth.is_some() { depth_dobel = true; } else { depth = Some(v); }
            }
            "--unshallow" => {
                // Hiji tidak punya flag --unshallow;
                // dicatat supaya ditolak invalid_depth
                // dengan pesan jelas di real_main,
                // terutama bareng --depth yang maksudnya
                // bertentangan.
                unshallow = true;
            }
            s if s.starts_with("--unshallow=") => {
                unshallow = true;
            }
            "--filter" => {
                // Sama seperti --depth: nilai hilang
                // dicatat supaya ditolak invalid_filter
                // di real_main, token berikutnya selalu
                // diambil jadi nilai termasuk yang
                // diawali strip, supaya semuanya
                // ditolak kode yang sama (Mani).
                match it.next() {
                    Some(v) => {
                        if filter.is_some() { filter_dobel = true; } else { filter = Some(v); }
                    }
                    None => {
                        if filter.is_some() { filter_dobel = true; }
                        filter_hilang = true;
                    }
                }
            }
            s if s.starts_with("--filter=") => {
                let v = s["--filter=".len()..].to_string();
                if filter.is_some() { filter_dobel = true; } else { filter = Some(v); }
            }
            "--jobs" => {
                // Sama seperti --depth: nilai hilang
                // dicatat supaya ditolak invalid_jobs
                // di real_main, bukan error parse
                // polos, dan token berikutnya selalu
                // diambil jadi nilai, termasuk yang
                // diawali strip, supaya negatif dan
                // bukan angka ditolak kode yang sama.
                match it.next() {
                    Some(v) => {
                        if jobs.is_some() { jobs_dobel = true; } else { jobs = Some(v); }
                    }
                    None => {
                        if jobs.is_some() { jobs_dobel = true; }
                        jobs_hilang = true;
                    }
                }
            }
            s if s.starts_with("--jobs=") => {
                let v = s["--jobs=".len()..].to_string();
                if jobs.is_some() { jobs_dobel = true; } else { jobs = Some(v); }
            }
            "--timeout" => {
                // Sama seperti --jobs: nilai hilang
                // dicatat supaya ditolak
                // invalid_timeout di real_main.
                match it.next() {
                    Some(v) => {
                        if timeout.is_some() { timeout_dobel = true; } else { timeout = Some(v); }
                    }
                    None => {
                        if timeout.is_some() { timeout_dobel = true; }
                        timeout_hilang = true;
                    }
                }
            }
            s if s.starts_with("--timeout=") => {
                let v = s["--timeout=".len()..].to_string();
                if timeout.is_some() { timeout_dobel = true; } else { timeout = Some(v); }
            }
            "--retry" => {
                match it.next() {
                    Some(v) => {
                        if retry.is_some() { retry_dobel = true; } else { retry = Some(v); }
                    }
                    None => {
                        if retry.is_some() { retry_dobel = true; }
                        retry_hilang = true;
                    }
                }
            }
            s if s.starts_with("--retry=") => {
                let v = s["--retry=".len()..].to_string();
                if retry.is_some() { retry_dobel = true; } else { retry = Some(v); }
            }
            "--ipv4" | "-4" | "--ipv6" | "-6" => {
                // Sekali saja total: pengulangan
                // termasuk alias sama dan kedua
                // keluarga bareng sama-sama dicatat
                // dobel, ditolak invalid_ip_version
                // di real_main, tidak ada pemenang
                // berdasarkan urutan (Poseidon).
                if ip_version.is_some() {
                    ip_version_dobel = true;
                } else {
                    ip_version = Some(if arg == "--ipv4" || arg == "-4" { 4 } else { 6 });
                }
            }
            s if s.starts_with("--ipv4=")
                || s.starts_with("--ipv6=")
                || s.starts_with("-4=")
                || s.starts_with("-6=")
                || (s.len() > 2
                    && s.starts_with('-')
                    && (s.as_bytes()[1] == b'4' || s.as_bytes()[1] == b'6')) =>
            {
                // Bentuk bernilai dan gabungan
                // pendek rusak (-46, -44, -4v):
                // dicatat supaya ditolak
                // invalid_ip_version di real_main
                // (JSON berkode bila --json), bukan
                // ditebak dan bukan error parse
                // polos (Sekhmet/Fujin).
                ip_version_nilai = true;
            }
            "--bundle" => {
                match it.next() {
                    Some(v) => {
                        if bundle.is_some() { bundle_dobel = true; } else { bundle = Some(v); }
                    }
                    None => {
                        if bundle.is_some() { bundle_dobel = true; }
                        bundle_hilang = true;
                    }
                }
            }
            s if s.starts_with("--bundle=") => {
                let v = s["--bundle=".len()..].to_string();
                if bundle.is_some() { bundle_dobel = true; } else { bundle = Some(v); }
            }
            "--archive" => {
                match it.next() {
                    Some(v) => {
                        if archive.is_some() { archive_dobel = true; } else { archive = Some(v); }
                    }
                    None => {
                        if archive.is_some() { archive_dobel = true; }
                        archive_hilang = true;
                    }
                }
            }
            s if s.starts_with("--archive-prefix=") => {
                // Bentuk equals dicek sebelum
                // --archive= supaya awalan yang lebih
                // panjang menang; nilai kosong sah dan
                // berarti tanpa awalan (Artemis).
                let v = s["--archive-prefix=".len()..].to_string();
                if archive_prefix.is_some() { archive_prefix_dobel = true; } else { archive_prefix = Some(v); }
            }
            "--archive-prefix" => {
                match it.next() {
                    Some(v) => {
                        if archive_prefix.is_some() { archive_prefix_dobel = true; } else { archive_prefix = Some(v); }
                    }
                    None => {
                        if archive_prefix.is_some() { archive_prefix_dobel = true; }
                        archive_prefix_hilang = true;
                    }
                }
            }
            "--archive-sha256" => {
                if archive_sha256 { archive_sha256_dobel = true; } else { archive_sha256 = true; }
            }
            s if s.starts_with("--archive-sha256=") => {
                // --archive-sha256 tanpa nilai; bentuk
                // bernilai dicatat supaya ditolak
                // invalid_archive_sha256 di real_main,
                // bukan error parse polos.
                if archive_sha256 { archive_sha256_dobel = true; }
                archive_sha256 = true;
                archive_sha256_nilai = true;
            }
            s if s.starts_with("--archive=") => {
                let v = s["--archive=".len()..].to_string();
                if archive.is_some() { archive_dobel = true; } else { archive = Some(v); }
            }
            "--verbose" | "-v" => {
                if verbose {
                    verbose_dobel = true;
                    if bentuk_salah_pertama.is_none() { bentuk_salah_pertama = Some("verbose_dobel"); }
                } else { verbose = true; }
            }
            "-vq" | "-qv" => {
                // Gabungan sah dibaca sebagai dua flag:
                // konfliknya ditolak invalid_verbose_quiet
                // di real_main, bukan nilai menempel.
                // Pengulangan komponennya malformed pada
                // token ini, urut hurufnya.
                let urut: [bool; 2] = if arg == "-vq" { [true, false] } else { [false, true] };
                for komponen_verbose in urut {
                    if komponen_verbose {
                        if verbose {
                            verbose_dobel = true;
                            if bentuk_salah_pertama.is_none() { bentuk_salah_pertama = Some("verbose_dobel"); }
                        } else { verbose = true; }
                    } else if quiet {
                        quiet_dobel = true;
                        if bentuk_salah_pertama.is_none() { bentuk_salah_pertama = Some("quiet_dobel"); }
                    } else { quiet = true; }
                }
            }
            s if s.starts_with("--verbose=") => {
                // --verbose tanpa nilai; bentuk bernilai
                // dicatat supaya ditolak invalid_verbose
                // di real_main, bukan error parse polos.
                if bentuk_salah_pertama.is_none() {
                    bentuk_salah_pertama = Some(if verbose { "verbose_dobel" } else { "verbose_nilai" });
                }
                verbose = true;
                verbose_nilai = true;
            }
            "-vv" => {
                // -v berulang dalam satu token.
                if bentuk_salah_pertama.is_none() { bentuk_salah_pertama = Some("verbose_dobel"); }
                verbose = true;
                verbose_dobel = true;
            }
            s if s.starts_with("-v") && s.len() > 2 => {
                // -v menempel nilai juga tanpa nilai;
                // dicatat sama seperti --verbose=<apa pun>.
                if bentuk_salah_pertama.is_none() {
                    bentuk_salah_pertama = Some(if verbose { "verbose_dobel" } else { "verbose_nilai" });
                }
                verbose = true;
                verbose_nilai = true;
            }
            "--quiet" | "-q" => {
                if quiet {
                    quiet_dobel = true;
                    if bentuk_salah_pertama.is_none() { bentuk_salah_pertama = Some("quiet_dobel"); }
                } else { quiet = true; }
            }
            s if s.starts_with("--quiet=") => {
                // --quiet tanpa nilai; bentuk bernilai
                // dicatat supaya ditolak invalid_quiet
                // di real_main, bukan error parse polos.
                if bentuk_salah_pertama.is_none() {
                    bentuk_salah_pertama = Some(if quiet { "quiet_dobel" } else { "quiet_nilai" });
                }
                quiet = true;
                quiet_nilai = true;
            }
            s if s.starts_with("-q") && s.len() > 2 => {
                // -q menempel nilai juga tanpa nilai;
                // dicatat sama seperti --quiet=<apa pun>.
                if bentuk_salah_pertama.is_none() {
                    bentuk_salah_pertama = Some(if quiet { "quiet_dobel" } else { "quiet_nilai" });
                }
                quiet = true;
                quiet_nilai = true;
            }
            "--color" => {
                // Telanjang berarti always, seperti git.
                // Pengulangan malformed pada kemunculan
                // kedua ini; mode pertama tetap berlaku
                // buat mewarnai errornya sendiri.
                if color_sudah {
                    color_dobel = true;
                    if bentuk_salah_pertama.is_none() { bentuk_salah_pertama = Some("color_dobel"); }
                } else {
                    color_sudah = true;
                    color = ModeWarna::Always;
                }
            }
            s if s.starts_with("--color=") => {
                let nilai = &s["--color=".len()..];
                if color_sudah {
                    color_dobel = true;
                    if bentuk_salah_pertama.is_none() { bentuk_salah_pertama = Some("color_dobel"); }
                } else {
                    color_sudah = true;
                    match nilai {
                        "always" => color = ModeWarna::Always,
                        "auto" => color = ModeWarna::Auto,
                        "never" => color = ModeWarna::Never,
                        _ => {
                            color_nilai_salah = true;
                            if bentuk_salah_pertama.is_none() { bentuk_salah_pertama = Some("color_nilai"); }
                        }
                    }
                }
            }
            "--progress" => {
                // Sekali saja dan tidak bareng
                // --no-progress: pengulangan dan token
                // kedua pasangan itu malformed di token
                // ini, ditolak invalid_progress di
                // real_main sebelum menulis.
                if progress {
                    progress_dobel = true;
                    if bentuk_salah_pertama.is_none() { bentuk_salah_pertama = Some("progress_dobel"); }
                } else if no_progress {
                    progress = true;
                    progress_keduanya = true;
                    if bentuk_salah_pertama.is_none() { bentuk_salah_pertama = Some("progress_keduanya"); }
                } else { progress = true; }
            }
            s if s.starts_with("--progress=") => {
                // --progress tanpa nilai; bentuk
                // bernilai dicatat supaya ditolak
                // invalid_progress di real_main, bukan
                // error parse polos.
                if bentuk_salah_pertama.is_none() {
                    bentuk_salah_pertama = Some(if progress { "progress_dobel" } else { "progress_nilai" });
                }
                if progress { progress_dobel = true; }
                if no_progress { progress_keduanya = true; }
                progress = true;
                progress_nilai = true;
            }
            "--no-progress" => {
                if no_progress {
                    no_progress_dobel = true;
                    if bentuk_salah_pertama.is_none() { bentuk_salah_pertama = Some("no_progress_dobel"); }
                } else if progress {
                    no_progress = true;
                    progress_keduanya = true;
                    if bentuk_salah_pertama.is_none() { bentuk_salah_pertama = Some("progress_keduanya"); }
                } else { no_progress = true; }
            }
            s if s.starts_with("--no-progress=") => {
                // --no-progress tanpa nilai; dicatat
                // sama seperti --progress=<apa pun>.
                if bentuk_salah_pertama.is_none() {
                    bentuk_salah_pertama = Some(if no_progress { "no_progress_dobel" } else { "no_progress_nilai" });
                }
                if no_progress { no_progress_dobel = true; }
                if progress { progress_keduanya = true; }
                no_progress = true;
                no_progress_nilai = true;
            }
            "--from" => {
                match it.next() {
                    Some(v) => {
                        if from.is_some() { from_dobel = true; } else { from = Some(v); }
                    }
                    None => {
                        if from.is_some() { from_dobel = true; }
                        from_hilang = true;
                    }
                }
            }
            s if s.starts_with("--from=") => {
                let v = s["--from=".len()..].to_string();
                if from.is_some() { from_dobel = true; } else { from = Some(v); }
            }
            "--stat" => {
                if stat { stat_dobel = true; } else { stat = true; }
            }
            s if s.starts_with("--stat=") => {
                if stat { stat_dobel = true; }
                stat = true;
                stat_nilai = true;
            }
            "--dry-run" => dry_run = true,
            "--verify" => verify = true,
            "--strict" => strict = true,
            "--json" => json = true,
            s if s.starts_with("--") => return Err(format!("waduh, opsi {s} tidak dikenal\n{}", usage())),
            _ => pos.push(arg),
        }
    }

    // --verify --bundle <berkas> tanpa argumen
    // posisi/--output adalah bentuk verify
    // bundle; --verify + --bundle yang masih
    // membawa posisi/--output diteruskan ke
    // real_main supaya ditolak invalid_bundle
    // berkode, bukan error parse polos.
    let bundle_disebut = bundle.is_some() || bundle_dobel || bundle_hilang;
    let bundle_verify = verify && bundle.is_some() && pos.is_empty() && output.is_none();
    let bundle_verify_salah_bentuk =
        verify && bundle_disebut && (!pos.is_empty() || output.is_some());
    let nama_branch_disebut = nama_a.is_some()
        || nama_b.is_some()
        || branch_a.is_some()
        || branch_b.is_some()
        || !nama_list.is_empty()
        || !branch_list.is_empty();
    // --from menggantikan daftar repo posisi:
    // pindaiannya jalan di sini (baca saja) dan
    // kegagalan bentuk/pindai disimpan supaya
    // ditolak berkode di real_main, sejajar
    // bundle_verify_salah_bentuk di atas.
    let from_disebut = from.is_some() || from_dobel || from_hilang;
    let mut from_salah_bentuk: Option<String> = None;
    let mut from_gagal: Option<(&'static str, String)> = None;
    let (repos, output) = if from_disebut && verify {
        let out = output
            .clone()
            .unwrap_or_else(|| pos.first().map(PathBuf::from).unwrap_or_default());
        let repos = if pos.len() > 1 { pos[1..].to_vec() } else { Vec::new() };
        (repos, out)
    } else if from_disebut {
        if !pos.is_empty() {
            from_salah_bentuk = Some(
                "waduh, --from tidak bisa bareng daftar repo posisi, --from sudah memindai repo di dalam foldernya; pakai hiji --output <folder-output> --from <folder-sumber> tanpa repo posisi".to_string(),
            );
        }
        match output.clone() {
            Some(out) => {
                let repos = if from_salah_bentuk.is_none() {
                    match from.as_deref().map(pindai_from) {
                        Some(Ok(r)) => r,
                        Some(Err(e)) => {
                            from_gagal = Some(e);
                            Vec::new()
                        }
                        None => Vec::new(),
                    }
                } else {
                    Vec::new()
                };
                (repos, out)
            }
            None => {
                if from_salah_bentuk.is_none() {
                    from_salah_bentuk = Some(
                        "waduh, --from wajib bareng --output <folder-output>, mis. hiji --output merged --from repos".to_string(),
                    );
                }
                (Vec::new(), PathBuf::new())
            }
        }
    } else if verify && (bundle_verify || bundle_verify_salah_bentuk) {
        // Sumber/output tidak dipakai di bentuk
        // ini; nilai seadanya hanya supaya Args
        // utuh, penolakan salah bentuk di
        // real_main sebelum apa pun diperiksa.
        let out = output
            .clone()
            .unwrap_or_else(|| pos.first().map(PathBuf::from).unwrap_or_default());
        let repos = if pos.len() > 1 { pos[1..].to_vec() } else { Vec::new() };
        (repos, out)
    } else if verify {
        if output.is_some() || pos.len() < 3 {
            return Err(format!(
                "waduh, verify bentuknya: hiji --verify <output> <repo-1> <repo-2> [...] atau hiji --verify --bundle <berkas>\n{}",
                usage()
            ));
        }
        let out = PathBuf::from(pos[0].clone());
        (pos[1..].to_vec(), out)
    } else { match output {
        Some(out) => {
            if pos.len() < 2 {
                return Err(format!(
                    "waduh, butuh minimal dua repo buat digabung\n{}",
                    usage()
                ));
            }
            (pos, out)
        }
        None => {
            if pos.len() > 3 {
                return Err(format!(
                    "waduh, gabung lebih dari dua repo pakai --output <folder> di depan daftar repo\n{}",
                    usage()
                ));
            }
            if pos.len() != 3 {
                return Err(format!("waduh, argumennya kurang atau kelebihan\n{}", usage()));
            }
            let out = PathBuf::from(pos[2].clone());
            (vec![pos[0].clone(), pos[1].clone()], out)
        }
    } };
    // --nama/--branch berulang wajib sejajar penuh dengan daftar
    // repo atau kosong sama sekali, supaya tidak geser diam-diam
    // kalau satu repo lupa diberi nama/branch (masukan Kratos).
    if !bundle_verify
        && !bundle_verify_salah_bentuk
        && !from_disebut
        && ((!nama_list.is_empty() && nama_list.len() != repos.len())
            || (!branch_list.is_empty() && branch_list.len() != repos.len()))
    {
        return Err(
            "waduh, --nama/--branch berulang harus sejajar penuh dengan jumlah repo, atau kosong sama sekali"
                .to_string(),
        );
    }

    let sources = repos
        .into_iter()
        .enumerate()
        .map(|(i, repo)| Source {
            repo,
            nama: nama_list.get(i).cloned().or_else(|| match i {
                0 => nama_a.clone(),
                1 => nama_b.clone(),
                _ => None,
            }),
            branch: branch_list.get(i).cloned().or_else(|| match i {
                0 => branch_a.clone(),
                1 => branch_b.clone(),
                _ => None,
            }),
        })
        .collect();
    let output_abs = path_absolut(&output);
    // Semua argumen berkas/folder diselesaikan
    // jadi absolut sekali di sini, dari cwd awal
    // pemanggilan, sebelum validasi/worker --jobs
    // apa pun (run 28 Des 23.01): bentuk mentah
    // tetap disimpan buat JSON/ringkasan/error,
    // bentuk absolut yang dipakai kerja. Nilai
    // khusus seperti --message-file - atau kosong
    // tetap ditolak dari bentuk mentahnya di
    // validasi, bentuk absolutnya tidak dipakai.
    let message_file_abs = message_file
        .as_deref()
        .map(|v| path_absolut(Path::new(v)));
    let message_template_abs = message_template
        .as_deref()
        .map(|v| path_absolut(Path::new(v)));
    let template_abs = template
        .as_deref()
        .map(|v| path_absolut(Path::new(v)));
    let bundle_abs = bundle
        .as_deref()
        .map(|v| path_absolut(Path::new(v)));
    let archive_abs = archive
        .as_deref()
        .map(|v| path_absolut(Path::new(v)));
    let separate_git_dir_abs = separate_git_dir
        .as_deref()
        .map(|v| path_absolut(Path::new(v)));
    let from_abs = from
        .as_deref()
        .map(|v| path_absolut(Path::new(v)));
    Ok(Args {
        sources,
        output,
        output_abs,
        dry_run,
        verify,
        strict,
        json,
        quiet,
        quiet_dobel,
        quiet_nilai,
        verbose,
        verbose_dobel,
        verbose_nilai,
        color,
        color_dobel,
        color_nilai_salah,
        progress,
        progress_dobel,
        progress_nilai,
        no_progress,
        no_progress_dobel,
        no_progress_nilai,
        progress_keduanya,
        bentuk_salah_pertama,
        message,
        message_file,
        message_file_abs,
        message_template,
        message_template_abs,
        message_template_dobel,
        allow_empty_message,
        allow_empty_message_dobel,
        allow_empty_message_nilai,
        edit,
        edit_dobel,
        edit_nilai,
        author,
        committer,
        date,
        author_date,
        committer_date,
        trailers,
        signoffs,
        co_authors,
        gpg_sign,
        gpg_sign_off,
        signing_format,
        output_branch,
        origin,
        remotes,
        tag,
        tag_dobel,
        tag_message,
        tag_message_dobel,
        encoding,
        encoding_dobel,
        cleanup,
        cleanup_dobel,
        log,
        log_dobel,
        configs,
        description,
        description_dobel,
        description_strip_spasi,
        object_format,
        object_format_dobel,
        object_format_efektif: "sha1".to_string(),
        bare,
        bare_dobel,
        bare_nilai,
        template,
        template_abs,
        template_dobel,
        separate_git_dir,
        separate_git_dir_dobel,
        separate_git_dir_abs,
        separate_git_dir_sudah_ada: false,
        no_checkout,
        no_checkout_dobel,
        no_checkout_nilai,
        shared,
        shared_dobel,
        shared_spasi,
        ref_format,
        ref_format_dobel,
        ref_format_spasi,
        ref_format_telanjang,
        notes,
        notes_strip_spasi,
        reflog_message,
        reflog_message_dobel,
        reflog_message_strip_spasi,
        depth,
        depth_dobel,
        depth_hilang,
        unshallow,
        filter,
        filter_dobel,
        filter_hilang,
        jobs,
        jobs_dobel,
        jobs_hilang,
        timeout,
        timeout_dobel,
        timeout_hilang,
        retry,
        retry_dobel,
        retry_hilang,
        ip_version,
        ip_version_dobel,
        ip_version_nilai,
        bundle,
        bundle_verify,
        bundle_verify_salah_bentuk,
        nama_branch_disebut,
        bundle_abs,
        bundle_dobel,
        bundle_hilang,
        archive,
        archive_abs,
        archive_dobel,
        archive_hilang,
        archive_prefix,
        archive_prefix_dobel,
        archive_prefix_hilang,
        archive_sha256,
        archive_sha256_dobel,
        archive_sha256_nilai,
        stat,
        stat_dobel,
        stat_nilai,
        from,
        from_abs,
        from_dobel,
        from_hilang,
        from_salah_bentuk,
        from_gagal,
    })
}

/// Bentuk JSON rencana tanda tangan, konsisten preseden
/// author/date/message: null tanpa flag, true --gpg-sign tanpa
/// keyid, string keyid, false --no-gpg-sign.
fn gpg_sign_json(args: &Args) -> String {
    if args.gpg_sign_off {
        return "false".to_string();
    }
    match &args.gpg_sign {
        None => "null".to_string(),
        Some(None) => "true".to_string(),
        Some(Some(key)) => json_str(key),
    }
}

/// signing_format JSON: null tanpa flag (pilihan eksplisit
/// saja, bukan tebakan config, Sol), string formatnya dengan flag.
fn signing_format_json(args: &Args) -> String {
    match &args.signing_format {
        None => "null".to_string(),
        Some(f) => json_str(f),
    }
}

/// Branch hasil efektif: flag --output-branch atau bawaan
/// main (kontrak Aegir: JSON dry-run/gabung selalu menampilkan
/// nama efektif ini, bukan null).
fn output_branch_efektif(args: &Args) -> &str {
    args.output_branch.as_deref().unwrap_or("main")
}


fn origin_json(args: &Args) -> String {
    args.origin
        .as_deref()
        .map(json_str)
        .unwrap_or_else(|| "null".to_string())
}

/// Field "remotes" JSON dry-run dan gabung: array objek
/// name/url, [] tanpa flag apa pun. Entri origin dari
/// --origin tampil pertama, lalu --remote sesuai urutan
/// flag (kontrak Thoth).
fn remotes_json(args: &Args, remotes: &[(String, String)]) -> String {
    let mut isi: Vec<String> = Vec::new();
    if let Some(origin) = &args.origin {
        isi.push(format!(
            "{{\"name\":{},\"url\":{}}}",
            json_str("origin"),
            json_str(origin)
        ));
    }
    for (nama, url) in remotes {
        isi.push(format!(
            "{{\"name\":{},\"url\":{}}}",
            json_str(nama),
            json_str(url)
        ));
    }
    format!("[{}]", isi.join(","))
}

/// tag JSON: nama tag persis seperti argumen, null tanpa
/// flag, sama di dry-run dan gabung (kontrak Aegir).
fn tag_json(args: &Args) -> String {
    args.tag
        .as_deref()
        .map(json_str)
        .unwrap_or_else(|| "null".to_string())
}

/// tag_message JSON: teks persis seperti argumen, null
/// tanpa flag walau --tag diberikan (kontrak Aegir/Thoth).
fn tag_message_json(args: &Args) -> String {
    args.tag_message
        .as_deref()
        .map(json_str)
        .unwrap_or_else(|| "null".to_string())
}

/// Validasi --tag-message (kontrak Aegir 27 Des 16.01):
/// tidak kosong/spasi saja, maks 4096 karakter, karakter
/// kontrol selain newline dan tab ditolak, baris diawali
/// Hiji-Source: ditolak supaya tidak menyamar jadi catatan
/// sumber (Heimdall: variasi huruf dan spasi awal juga).
fn validasi_tag_message(pesan: &str) -> Result<(), String> {
    let rusak = pesan.trim().is_empty()
        || pesan.chars().count() > 4096
        || pesan.chars().any(|c| c.is_control() && c != '\n' && c != '\t')
        || pesan.lines().any(|baris| {
            baris.trim_start().to_ascii_lowercase().starts_with("hiji-source:")
        });
    if rusak {
        return Err("waduh, --tag-message tidak sah: isi tidak boleh kosong, maks 4096 karakter, tanpa karakter kontrol selain baris baru dan tab, dan tanpa baris Hiji-Source:".to_string());
    }
    Ok(())
}

/// encoding JSON: nama persis seperti argumen, null
/// tanpa flag, sama di dry-run dan gabung (Thoth).
fn encoding_json(args: &Args) -> String {
    args.encoding
        .as_deref()
        .map(json_str)
        .unwrap_or_else(|| "null".to_string())
}

/// Nama encoding yang dikenal (kontrak Kratos: nama
/// ngarang ditolak, bukan diteruskan ke git). Bentuk
/// ternormalisasi: huruf kecil, _ menjadi -.
const ENCODING_DIKENAL: &[&str] = &[
    "utf-8", "utf-16", "utf-16le", "utf-16be", "utf-32", "utf-32le", "utf-32be",
    "iso-8859-1", "iso-8859-2", "iso-8859-3", "iso-8859-4", "iso-8859-5",
    "iso-8859-6", "iso-8859-7", "iso-8859-8", "iso-8859-9", "iso-8859-10",
    "iso-8859-11", "iso-8859-13", "iso-8859-14", "iso-8859-15",
    "windows-1250", "windows-1251", "windows-1252", "windows-1253",
    "windows-1254", "windows-1255", "windows-1256", "windows-1257",
    "windows-1258", "shift-jis", "euc-jp", "iso-2022-jp", "gb2312", "gbk",
    "gb18030", "big5", "euc-kr", "koi8-r", "koi8-u", "ascii", "us-ascii",
];

/// Validasi --encoding sebelum menulis: tidak kosong,
/// maks 64 karakter, tanpa spasi/karakter kontrol/
/// baris baru, dan nama dikenal sesudah normalisasi
/// kecil (lowercase, _ menjadi -). Nama aslinya tetap
/// disimpan persis buat header dan JSON (Thoth).
fn validasi_encoding(nama: &str) -> Result<(), String> {
    let normal = nama.to_ascii_lowercase().replace('_', "-");
    let rusak = nama.is_empty()
        || nama.chars().count() > 64
        || nama.chars().any(|c| c.is_control() || c.is_whitespace())
        || !ENCODING_DIKENAL.contains(&normal.as_str());
    if rusak {
        return Err("waduh, --encoding tidak sah: pakai nama encoding yang dikenal (mis. utf-8, iso-8859-1, shift_jis; daftar lengkap di --help), maks 64 karakter, tanpa spasi atau karakter kontrol".to_string());
    }
    Ok(())
}

/// cleanup JSON: mode persis seperti argumen, null
/// tanpa flag, sama di dry-run dan gabung (Aegir).
fn cleanup_json(args: &Args) -> String {
    args.cleanup
        .as_deref()
        .map(json_str)
        .unwrap_or_else(|| "null".to_string())
}

/// Mode --cleanup yang sah, huruf kecil persis seperti
/// git commit --cleanup (kontrak Aegir). Mode karangan
/// seperti always/on-success, huruf besar, dan kosong
/// ditolak invalid_cleanup sebelum menulis apa pun.
const CLEANUP_DIKENAL: &[&str] = &["default", "strip", "whitespace", "verbatim", "scissors"];

fn validasi_cleanup(mode: &str) -> Result<(), String> {
    if CLEANUP_DIKENAL.contains(&mode) {
        Ok(())
    } else {
        Err("waduh, --cleanup tidak sah: pakai default, strip, whitespace, verbatim, atau scissors, huruf kecil persis".to_string())
    }
}

/// log JSON: angka n efektif, null tanpa flag, sama di
/// dry-run dan gabung (kontrak Aegir). Usul field
/// log_entries/invalid_log_count (Nanna) tidak diambil:
/// kontrak kepala hanya "log".
fn log_json(args: &Args) -> String {
    log_efektif(args)
        .map(|n| n.to_string())
        .unwrap_or_else(|| "null".to_string())
}

/// n --log efektif sesudah validasi; None tanpa flag.
fn log_efektif(args: &Args) -> Option<u32> {
    args.log.as_deref().and_then(|v| validasi_log(v).ok())
}

/// Validasi nilai --log=<n> (kontrak Aegir + batas
/// Poseidon): angka polos 1..=100 saja. Nol, negatif,
/// bukan angka, kosong, dan di atas 100 ditolak
/// invalid_log sebelum menulis apa pun.
fn validasi_log(nilai: &str) -> Result<u32, String> {
    let sah = !nilai.is_empty()
        && nilai.bytes().all(|b| b.is_ascii_digit())
        && nilai
            .parse::<u32>()
            .map(|n| (1..=100).contains(&n))
            .unwrap_or(false);
    if sah {
        Ok(nilai.parse().expect("nilai --log sudah diperiksa"))
    } else {
        Err("waduh, --log tidak sah: pakai --log saja (20 per sumber) atau --log=<n> dengan n angka 1 sampai 100, contoh --log=5; bentuk spasi --log <n> tidak didukung, angka sesudah --log terbaca repo".to_string())
    }
}


/// Kunci --config yang ditolak (kontrak kepala Aegir
/// 27 Des 20.01): kunci yang menjalankan perintah,
/// meng-include berkas lain, mengalihkan remote/URL,
/// melemahkan keamanan transport, atau merusak repo
/// hasil. Perbandingan tidak peka kapitalisasi pada
/// section dan nama kunci; subsection apa pun ikut
/// kena (mis. credential.*.helper, diff.*.command).
/// Daftar ini cerminan persis daftar di README.
fn kunci_config_berbahaya(section: &str, kunci: &str) -> bool {
    // Section yang seluruh kuncinya ditolak.
    if matches!(section, "alias" | "extensions" | "pager") {
        return true;
    }
    // trace2.*Target menulis berkas tujuan pelacakan.
    if section == "trace2" && kunci.ends_with("target") {
        return true;
    }
    let daftar: &[(&str, &[&str])] = &[
        // Perintah yang dijalankan git, hook, include,
        // dan pengalihan repo/identitas objek.
        ("core", &[
            "fsmonitor", "pager", "sshcommand", "gitproxy", "hookspath",
            "askpass", "editor", "attributesfile",
            "alternateobjectdirectories", "alternaterefsdirectories",
            "alternaterefscommand",
            // Merusak/mengalihkan repo hasil itu sendiri.
            "bare", "worktree", "repositoryformatversion",
        ]),
        ("credential", &["helper"]),
        ("include", &["path"]),
        ("includeif", &["path"]),
        ("protocol", &["allow"]),
        ("diff", &["command", "textconv", "external"]),
        ("difftool", &["cmd", "path"]),
        ("mergetool", &["cmd", "path"]),
        ("merge", &["driver"]),
        ("filter", &["clean", "smudge", "process"]),
        ("interactive", &["difffilter"]),
        ("sequence", &["editor"]),
        ("gpg", &["program", "defaultkeycommand"]),
        ("uploadpack", &["packobjectshook"]),
        ("init", &["templatedir"]),
        ("browser", &["cmd", "path"]),
        ("man", &["cmd", "path"]),
        ("web", &["browser"]),
        ("sendemail", &["smtpserver"]),
        ("imap", &["tunnel"]),
        // Pengalihan tujuan push/fetch dan URL: --origin
        // yang sah tidak boleh ditimpa diam-diam, dan
        // kata sandi tertanam tidak boleh menyusup.
        ("remote", &["url", "pushurl", "proxy"]),
        ("url", &["insteadof", "pushinsteadof"]),
        ("submodule", &["url", "update"]),
        // Keamanan transport.
        ("http", &["proxy", "sslverify", "extraheader"]),
        ("https", &["proxy"]),
    ];
    daftar
        .iter()
        .any(|(sec, kunci_daftar)| *sec == section && kunci_daftar.contains(&kunci))
}

/// Validasi --config berulang (kontrak kepala Aegir):
/// bentuk kunci=nilai, maks 32 entri mentah, kunci
/// maks 512 karakter, nilai maks 1024 karakter tanpa
/// karakter kontrol selain tab. Kunci sah git config:
/// section.key atau section.subsection.key; section
/// dan kunci alfanumerik + strip (kunci diawali
/// huruf, seperti git), subsection bebas kecuali
/// kosong dan karakter kontrol/newline. Section dan
/// kunci tidak peka kapitalisasi dan dinormalkan
/// huruf kecil seperti git; subsection peka
/// kapitalisasi dan dipertahankan persis. Duplikat
/// kunci yang sama: nilai terakhir yang menang,
/// seperti git. Hasil akhir terurut kunci buat JSON
/// dan pemasangan yang deterministik.
fn validasi_config(mentah: &[String]) -> Result<Vec<(String, String)>, String> {
    let rusak = |alasan: String| Err(format!("waduh, --config {alasan}"));
    if mentah.len() > 32 {
        return rusak("maks 32 entri".to_string());
    }
    let mut hasil: Vec<(String, String)> = Vec::new();
    for entri in mentah {
        let Some((kunci, nilai)) = entri.split_once('=') else {
            return rusak(format!(
                "'{entri}' bentuknya kunci=nilai, mis. --config user.name=\"Nama Kamu\""
            ));
        };
        if kunci.chars().count() > 512 {
            return rusak("kunci maks 512 karakter".to_string());
        }
        if nilai.chars().count() > 1024
            || nilai.chars().any(|c| c.is_control() && c != '\t')
        {
            return rusak(format!(
                "nilai '{kunci}' maks 1024 karakter dan tanpa karakter kontrol selain tab"
            ));
        }
        // Section sebelum titik pertama, kunci sesudah
        // titik terakhir, subsection di tengahnya (boleh
        // mengandung titik, mis. branch.rilis/1.2.remote).
        let (Some(titik_awal), Some(titik_akhir)) =
            (kunci.find('.'), kunci.rfind('.'))
        else {
            return rusak(format!(
                "kunci '{kunci}' bentuknya section.key atau section.subsection.key, mis. user.name"
            ));
        };
        let section = &kunci[..titik_awal];
        let nama_kunci = &kunci[titik_akhir + 1..];
        let subsection = if titik_awal == titik_akhir {
            None
        } else {
            Some(&kunci[titik_awal + 1..titik_akhir])
        };
        let section_sah = !section.is_empty()
            && section.chars().next().is_some_and(|c| c.is_ascii_alphanumeric())
            && section
                .chars()
                .all(|c| c.is_ascii_alphanumeric() || c == '-');
        let kunci_sah = !nama_kunci.is_empty()
            && nama_kunci.chars().next().is_some_and(|c| c.is_ascii_alphabetic())
            && nama_kunci
                .chars()
                .all(|c| c.is_ascii_alphanumeric() || c == '-');
        let subsection_sah = subsection.is_none_or(|sub| {
            !sub.is_empty() && !sub.chars().any(|c| c.is_control())
        });
        if !section_sah || !kunci_sah || !subsection_sah {
            return rusak(format!(
                "kunci '{kunci}' tidak sah: section dan kunci alfanumerik/strip saja (kunci diawali huruf), subsection tidak boleh kosong atau berisi karakter kontrol"
            ));
        }
        let section_kecil = section.to_ascii_lowercase();
        let kunci_kecil = nama_kunci.to_ascii_lowercase();
        if kunci_config_berbahaya(&section_kecil, &kunci_kecil) {
            return rusak(format!(
                "kunci '{kunci}' ditolak: kunci yang menjalankan perintah, meng-include berkas lain, mengalihkan remote/URL, melemahkan keamanan transport, atau merusak repo tidak dipasang hiji; daftar lengkapnya di README"
            ));
        }
        let kunci_normal = match subsection {
            Some(sub) => format!("{section_kecil}.{sub}.{kunci_kecil}"),
            None => format!("{section_kecil}.{kunci_kecil}"),
        };
        // Terakhir menang: entri lama kunci sama dibuang.
        hasil.retain(|(k, _)| k != &kunci_normal);
        hasil.push((kunci_normal, nilai.to_string()));
    }
    hasil.sort_by(|a, b| a.0.cmp(&b.0));
    Ok(hasil)
}

/// Field "config" JSON dry-run dan gabung: objek hasil
/// akhir terurut kunci, {} tanpa flag (kontrak Aegir).
fn config_json(configs: &[(String, String)]) -> String {
    let isi: Vec<String> = configs
        .iter()
        .map(|(kunci, nilai)| format!("{}:{}", json_str(kunci), json_str(nilai)))
        .collect();
    format!("{{{}}}", isi.join(","))
}

/// Nilai satu kunci dari hasil akhir --config, buat
/// identitas --signoff telanjang (user.name/user.email).
fn config_nilai<'a>(configs: &'a [(String, String)], kunci: &str) -> Option<&'a str> {
    configs
        .iter()
        .find(|(k, _)| k == kunci)
        .map(|(_, v)| v.as_str())
}

/// description JSON: teks persis seperti argumen, null
/// tanpa flag, sama di dry-run dan gabung (kontrak
/// Aegir). Newline akhir yang ditambahkan saat menulis
/// .git/description tidak ikut tampil di sini.
fn description_json(args: &Args) -> String {
    args.description
        .as_deref()
        .map(json_str)
        .unwrap_or_else(|| "null".to_string())
}

/// template JSON: path persis seperti argumen, null
/// tanpa flag, sama di dry-run dan gabung (preseden
/// description; skema rumit usul Gna ditolak).
fn template_json(args: &Args) -> String {
    args.template
        .as_deref()
        .map(json_str)
        .unwrap_or_else(|| "null".to_string())
}

/// Entri tingkat atas template yang tidak boleh ada:
/// template tidak boleh menimpa config, HEAD, objek,
/// ref, atau penanda struktur repo hasil (Poseidon).
const TEMPLATE_TERLARANG: &[&str] = &[
    "config", "head", "objects", "refs", "packed-refs", "reftable", "index",
    "shallow", "commondir", "gitdir", "worktrees", "modules",
];

/// Jalan folder template rekursif sambil memvalidasi:
/// kumpulkan (path relatif, path sumber, ukuran)
/// berkas reguler dan daftar folder relatif. Symlink,
/// berkas khusus, nama bertabrakan case-insensitive
/// dalam satu folder, kedalaman >16, berkas >4 MiB,
/// total >16 MiB, dan >1000 berkas ditolak. Dipakai
/// validasi sebelum menulis dan penyalinan sesudah
/// gabungan, jadi yang disalin persis yang divalidasi.
fn kumpulkan_template(
    akar: &Path,
) -> Result<(Vec<PathBuf>, Vec<(PathBuf, PathBuf, u64)>), String> {
    fn jalan(
        akar: &Path,
        rel: &Path,
        dalam: usize,
        folders: &mut Vec<PathBuf>,
        berkas: &mut Vec<(PathBuf, PathBuf, u64)>,
        total: &mut u64,
    ) -> Result<(), String> {
        if dalam > 16 {
            return Err("waduh, --template bersarang lebih dari 16 tingkat".to_string());
        }
        let mut terlihat: Vec<String> = Vec::new();
        let mut entri: Vec<_> = fs::read_dir(akar.join(rel))
            .map_err(|e| format!("waduh, folder --template tidak bisa dibaca: {e}"))?
            .collect::<Result<_, _>>()
            .map_err(|e| format!("waduh, folder --template tidak bisa dibaca: {e}"))?;
        entri.sort_by_key(|e| e.file_name());
        for e in entri {
            let nama = e.file_name();
            let nama_str = nama.to_string_lossy().to_string();
            let kunci = nama_str.to_ascii_lowercase();
            if terlihat.contains(&kunci) {
                return Err(format!(
                    "waduh, --template punya nama bertabrakan '{nama_str}' dalam satu folder (tidak peka kapitalisasi)"
                ));
            }
            terlihat.push(kunci);
            if rel.as_os_str().is_empty()
                && TEMPLATE_TERLARANG.contains(&nama_str.to_ascii_lowercase().as_str())
            {
                return Err(format!(
                    "waduh, --template tidak boleh memuat '{nama_str}' di tingkat atas, itu bagian repo hasil yang tidak boleh ditimpa template"
                ));
            }
            let rel_baru = rel.join(&nama);
            let meta = fs::symlink_metadata(e.path())
                .map_err(|err| format!("waduh, isi --template tidak bisa dibaca: {err}"))?;
            let jenis = meta.file_type();
            if jenis.is_symlink() {
                return Err(format!(
                    "waduh, --template tidak boleh memuat symlink '{}'",
                    rel_baru.display()
                ));
            }
            if jenis.is_dir() {
                folders.push(rel_baru.clone());
                jalan(akar, &rel_baru, dalam + 1, folders, berkas, total)?;
            } else if jenis.is_file() {
                let ukuran = meta.len();
                if ukuran > 4 * 1024 * 1024 {
                    return Err(format!(
                        "waduh, berkas --template '{}' lebih dari 4 MiB",
                        rel_baru.display()
                    ));
                }
                *total += ukuran;
                if *total > 16 * 1024 * 1024 {
                    return Err("waduh, isi --template total lebih dari 16 MiB".to_string());
                }
                berkas.push((rel_baru, e.path(), ukuran));
                if berkas.len() > 1000 {
                    return Err("waduh, --template memuat lebih dari 1000 berkas".to_string());
                }
            } else {
                return Err(format!(
                    "waduh, --template tidak boleh memuat berkas khusus '{}'",
                    rel_baru.display()
                ));
            }
        }
        Ok(())
    }
    let mut folders = Vec::new();
    let mut berkas = Vec::new();
    let mut total = 0u64;
    jalan(akar, Path::new(""), 0, &mut folders, &mut berkas, &mut total)?;
    if berkas.is_empty() {
        return Err("waduh, folder --template kosong, tidak ada berkas buat disalin".to_string());
    }
    Ok((folders, berkas))
}

/// Validasi --template sebelum menulis: folder harus
/// ada dan folder (bukan symlink), isinya lolos
/// kumpulkan_template, dan template tidak boleh di
/// dalam folder output atau sebaliknya. Bentuk
/// mentah cuma buat pesan error dan cek symlink
/// akarnya; isi dan guard memakai path absolut
/// hasil resolusi cwd awal (template_abs/output_abs).
fn validasi_template(
    template: &str,
    template_abs: &Path,
    output_abs: &Path,
) -> Result<(), String> {
    if template.trim().is_empty() {
        return Err("waduh, --template butuh folder template".to_string());
    }
    let akar = Path::new(template);
    let meta = fs::symlink_metadata(akar).map_err(|_| {
        format!("waduh, folder --template '{template}' tidak ditemukan")
    })?;
    if meta.file_type().is_symlink() || !meta.is_dir() {
        return Err(format!(
            "waduh, --template '{template}' bukan folder"
        ));
    }
    // Guard saling-di-dalam memakai path absolut
    // ternormalisasi dua-duanya (path_absolut saat
    // parse: . dan .. dilipat, symlink awalan yang
    // sudah ada teresolusi). Dulu output yang belum
    // ada cuma ditempel ke cwd apa adanya, jadi
    // output di dalam template yang ditulis
    // ../cwd/template/out atau lewat symlink
    // induk lolos guard ini (run 28 Des 23.01).
    if template_abs.starts_with(output_abs) || output_abs.starts_with(template_abs) {
        return Err(
            "waduh, folder --template dan folder output tidak boleh saling di dalam".to_string(),
        );
    }
    kumpulkan_template(template_abs)?;
    Ok(())
}

/// Salin isi template ke direktori git hasil. Isi
/// dikumpulkan dan divalidasi ulang di sini, jadi
/// template yang berubah sesudah validasi awal tetap
/// tidak bisa menyelipkan symlink/entri terlarang.
/// Berkas non-terlarang yang sudah ada (mis.
/// hooks/*.sample, description bawaan) ditimpa
/// template seperti git init; flag eksplisit ditulis
/// sesudah ini dan tetap menang.
fn salin_template(
    template_abs: &Path,
    git_dir: &Path,
    shared: Option<&str>,
) -> Result<(), String> {
    let akar = template_abs;
    let (folders, berkas) = kumpulkan_template(akar)
        .map_err(|e| format!("waduh, template gabungan gagal disalin, output setengah jadi dibersihkan, aman diulang: {e}"))?;
    let gagal_izin = |e: String| {
        format!("waduh, template gabungan gagal disalin, output setengah jadi dibersihkan, aman diulang: {e}")
    };
    for rel in &folders {
        fs::create_dir_all(git_dir.join(rel)).map_err(|e| {
            format!("waduh, template gabungan gagal disalin, output setengah jadi dibersihkan, aman diulang: {e}")
        })?;
    }
    for (rel, sumber, _) in &berkas {
        let tujuan = git_dir.join(rel);
        if let Some(induk) = tujuan.parent() {
            fs::create_dir_all(induk).map_err(|e| {
                format!("waduh, template gabungan gagal disalin, output setengah jadi dibersihkan, aman diulang: {e}")
            })?;
        }
        fs::copy(sumber, &tujuan).map_err(|e| {
            format!("waduh, template gabungan gagal disalin, output setengah jadi dibersihkan, aman diulang: {e}")
        })?;
        // Dengan --shared izin salinan template
        // dijepit ke mode yang diminta, meniru git
        // init --template --shared: hooks 0777 jadi
        // 0775 di group dan 0750 di 0640, tidak pernah
        // lebih longgar dari modenya. Folder template
        // sumber tidak diubah; yang diubah cuma
        // salinannya di direktori git hasil. Tanpa
        // --shared izin sumber dipertahankan seperti
        // sebelumnya.
        if let Some(mode) = shared {
            #[cfg(unix)]
            let execute = {
                use std::os::unix::fs::PermissionsExt;
                fs::metadata(sumber)
                    .map(|m| m.permissions().mode() & 0o111 != 0)
                    .unwrap_or(false)
            };
            #[cfg(not(unix))]
            let execute = false;
            pasang_izin_shared(&tujuan, mode, false, execute).map_err(gagal_izin)?;
        }
    }
    if let Some(mode) = shared {
        for rel in &folders {
            pasang_izin_shared(&git_dir.join(rel), mode, true, true).map_err(gagal_izin)?;
        }
    }
    Ok(())
}

/// separate_git_dir JSON: path persis seperti
/// argumen, null tanpa flag, sama di dry-run dan
/// gabung (preseden template).
fn separate_git_dir_json(args: &Args) -> String {
    args.separate_git_dir
        .as_deref()
        .map(json_str)
        .unwrap_or_else(|| "null".to_string())
}

/// Kata mode --shared yang dikenal, buat mengenali
/// percobaan bentuk spasi di parse_args. Oktal sah
/// bentuknya empat digit diawali 0.
fn mode_shared_dikenal(nilai: &str) -> bool {
    matches!(
        nilai,
        "false" | "true" | "umask" | "group" | "all" | "world" | "everybody"
    ) || (nilai.len() == 4
        && nilai.starts_with('0')
        && nilai.bytes().all(|b| (b'0'..=b'7').contains(&b)))
}

/// Normalisasi nilai --shared (kontrak kepala Aegir
/// 28 Des 04.01): telanjang sudah disimpan "group"
/// oleh parse_args, true menjadi group,
/// all/world/everybody menjadi all, false/umask
/// tetap, oktal empat digit diawali 0 persis seperti
/// diberikan. Oktal bukan nol wajib menyisakan baca
/// + tulis pemilik, persis aturan git init --shared
/// yang menolak 0400/0200/0004 sebelum membuat apa
/// pun; 0000 sah dan berperilaku seperti umask,
/// sama seperti git. Huruf besar dan mode karangan
/// ditolak.
fn normalisasi_shared(nilai: &str) -> Result<String, String> {
    match nilai {
        "false" | "umask" | "group" | "all" => Ok(nilai.to_string()),
        "true" => Ok("group".to_string()),
        "world" | "everybody" => Ok("all".to_string()),
        _ if nilai.len() == 4
            && nilai.starts_with('0')
            && nilai.bytes().all(|b| (b'0'..=b'7').contains(&b)) =>
        {
            let mode = u32::from_str_radix(nilai, 8).expect("oktal sudah diperiksa");
            if mode != 0 && mode & 0o600 != 0o600 {
                return Err(format!(
                    "waduh, --shared={nilai} tidak sah: mode oktal wajib menyisakan baca dan tulis buat pemilik (mis. 0660 atau 0640), persis aturan git init --shared; 0000 berperilaku seperti umask"
                ));
            }
            Ok(nilai.to_string())
        }
        _ => Err(format!(
            "waduh, --shared={nilai} tidak sah: pakai --shared saja (group) atau --shared=<mode> dengan mode false, true, umask, group, all, world, everybody, atau oktal empat digit diawali 0 seperti 0660; bentuk spasi --shared <mode> tidak didukung karena ambigu dengan argumen repo"
        )),
    }
}

/// shared JSON: mode efektif ternormalisasi, null
/// tanpa flag, sama di dry-run dan gabung (kontrak
/// Aegir).
fn shared_json(args: &Args) -> String {
    args.shared
        .as_deref()
        .map(json_str)
        .unwrap_or_else(|| "null".to_string())
}

/// Nilai --ref-format yang sah persis: files atau
/// reftable huruf kecil semua. Kosong, kapitalisasi
/// lain, dan nilai karangan ditolak invalid_ref_format
/// di real_main sebelum menulis.
fn ref_format_sah(nilai: &str) -> bool {
    matches!(nilai, "files" | "reftable")
}

/// Klasifikasi nilai extensions.refstorage yang
/// terbaca dari config repo (run 29 Des 07.01,
/// kontrak Poseidon/Nanna): kunci tidak ada berarti
/// format files bawaan git, satu nilai persis
/// "files"/"reftable" berarti format itu. Nilai
/// lain apa pun — kosong, kapitalisasi lain, nilai
/// karangan, atau kunci disebut lebih dari sekali
/// (termasuk duplikat yang sama) — ambigu dan
/// ditolak, tidak pernah ditebak jadi files.
fn klasifikasi_refstorage(nilai: &[String]) -> Result<&'static str, String> {
    match nilai {
        [] => Ok("files"),
        [satu] if satu == "files" => Ok("files"),
        [satu] if satu == "reftable" => Ok("reftable"),
        _ => Err(format!(
            "extensions.refstorage bernilai {} yang tidak dikenal atau ambigu",
            nilai
                .iter()
                .map(|v| format!("'{v}'"))
                .collect::<Vec<_>>()
                .join(", ")
        )),
    }
}

/// Hasil baca format ref satu repo lokal: format
/// yang pasti, nilai config yang ambigu (wajib
/// ditolak praflight sebelum menulis), atau repo
/// yang tidak bisa dibaca sama sekali (bukan repo,
/// config rusak, git tidak jalan) yang vonisnya
/// diserahkan ke pemeriksaan lain yang sudah ada.
enum RefFormatRepo {
    Pasti(&'static str),
    Ambigu(String),
    TidakTerbaca,
}

/// Baca format penyimpanan ref repo lokal dari
/// config repo itu sendiri lewat perintah git
/// (git config --local --get-all
/// extensions.refstorage), tidak pernah membaca
/// .git/refs atau packed-refs langsung, jadi repo
/// reftable terbaca sama jujurnya dengan files.
/// --null membedakan nilai kosong dari kunci yang
/// tidak ada; kunci tidak ada (exit 1) berarti
/// files bawaan. Repo bare dan git-dir terpisah
/// terbaca lewat path repo-nya seperti biasa.
/// Keluaran `git --version` yang masuk akal:
/// awalan persis "git version " lalu token versi
/// berawalan angka.titik.angka (mis. 2.43.0,
/// 2.43.0.windows.1, 2.39.3 (Apple Git-146)).
/// Tanpa syarat versi minimum menyeluruh
/// (Artemis): git lama yang bisa jalan tetap
/// diterima, fitur yang butuh git baru digerbangi
/// per fitur seperti --ref-format=reftable.
fn versi_git_sah(teks: &str) -> bool {
    let Some(sisa) = teks.trim().strip_prefix("git version ") else {
        return false;
    };
    let token = sisa.split_whitespace().next().unwrap_or("");
    let mut bagian = token.split('.');
    let angka = |b: Option<&str>| {
        b.is_some_and(|b| !b.is_empty() && b.chars().all(|c| c.is_ascii_digit()))
    };
    angka(bagian.next()) && angka(bagian.next())
}

/// Preflight git (run 29 Des 08.01, tim
/// Zeus+Aegir+Ra, masukan Kratos/Ran/Nezha/
/// Fuxi/Apollo/Jord/Tefnut/Nuwa/Poseidon):
/// satu probe `git --version` berbatas waktu
/// sebelum mode apa pun membuka bundle, membuat
/// folder, atau menulis apa pun. Git tidak ada
/// di PATH, tidak bisa dieksekusi, keluar bukan
/// nol, keluarannya tidak masuk akal, atau
/// menggantung melewati batas semuanya satu
/// vonis git_unavailable di pemanggil, bukan
/// kode per kasus. Probe ini hanya membuktikan
/// git bisa dijalankan dan mengaku versi yang
/// masuk akal; kerusakan subperintah lain tetap
/// error masing-masing, tidak disembunyikan.
fn preflight_git() -> Result<(), String> {
    // Hasil probe disimpan sekali per proses:
    // validasi awal, pembaca format ref, dan
    // gerbang dispatch memakai vonis yang sama,
    // jadi git menggantung hanya membayar batas
    // waktu sekali, bukan per pemeriksaan.
    // Ketersediaan git tidak berubah di tengah
    // satu run; git yang rusak sesudah probe
    // lolos tetap gagal di perintahnya sendiri.
    static HASIL: std::sync::OnceLock<Result<(), String>> =
        std::sync::OnceLock::new();
    HASIL.get_or_init(preflight_git_sekali).clone()
}

fn preflight_git_sekali() -> Result<(), String> {
    let mut anak = Command::new("git")
        .arg("--version")
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .map_err(|e| format!("git tidak bisa dijalankan: {e}"))?;
    let mulai = std::time::Instant::now();
    loop {
        match anak.try_wait() {
            Ok(Some(_)) => break,
            Ok(None) => {
                if mulai.elapsed() > std::time::Duration::from_secs(10) {
                    let _ = anak.kill();
                    let _ = anak.wait();
                    return Err(
                        "git --version menggantung melewati 10 detik".to_string(),
                    );
                }
                std::thread::sleep(std::time::Duration::from_millis(10));
            }
            Err(e) => {
                return Err(format!("git --version tidak bisa ditunggu: {e}"));
            }
        }
    }
    let out = anak
        .wait_with_output()
        .map_err(|e| format!("git --version tidak bisa dibaca: {e}"))?;
    if !out.status.success() {
        return Err(format!(
            "git --version keluar dengan status {}",
            out.status
        ));
    }
    let teks = String::from_utf8_lossy(&out.stdout);
    if versi_git_sah(&teks) {
        Ok(())
    } else {
        Err("git --version keluarannya tidak masuk akal".to_string())
    }
}

fn ref_format_repo(path: &Path) -> RefFormatRepo {
    // Git yang tidak sehat tidak boleh memvonis
    // format apa pun: exit 1 dari shim gagal bukan
    // bukti kunci config tidak ada, dan jawaban
    // sampah bukan bukti config ambigu. Vonisnya
    // diserahkan ke preflight git_unavailable.
    if preflight_git().is_err() {
        return RefFormatRepo::TidakTerbaca;
    }
    let out = Command::new("git")
        .args([
            "config",
            "--local",
            "--null",
            "--get-all",
            "extensions.refstorage",
        ])
        .current_dir(path)
        .env("GIT_NO_REPLACE_OBJECTS", "1")
        .output();
    let out = match out {
        Ok(out) => out,
        Err(_) => return RefFormatRepo::TidakTerbaca,
    };
    match out.status.code() {
        // Kunci tidak ada: format files bawaan git.
        Some(1) => RefFormatRepo::Pasti("files"),
        Some(0) => {
            let teks = String::from_utf8_lossy(&out.stdout);
            let mut nilai: Vec<String> =
                teks.split('\0').map(|v| v.to_string()).collect();
            // Pemisah NUL terakhir bukan nilai kosong.
            if nilai.last().is_some_and(|v| v.is_empty()) {
                nilai.pop();
            }
            match klasifikasi_refstorage(&nilai) {
                Ok(format) => RefFormatRepo::Pasti(format),
                Err(sebab) => RefFormatRepo::Ambigu(sebab),
            }
        }
        // Git menolak membuka repo ini sama sekali.
        // Sebab yang menentukan di sini: repo
        // reftable di git yang lebih tua dari 2.45
        // ditolak git sebagai ekstensi tidak dikenal,
        // jadi `git config` pun gagal dan formatnya
        // tidak terbaca lewat git. Cadangannya
        // membaca extensions.refstorage langsung dari
        // berkas config git-dir repo itu (bukan dari
        // .git/refs), hanya untuk memvonis format
        // atau keambiguan; repo yang bukan repo dan
        // config rusak tanpa kunci itu tetap
        // TidakTerbaca dan diserahkan ke pemeriksaan
        // lain seperti sebelumnya.
        _ => ref_format_dari_berkas_config(path),
    }
}

/// Git-dir repo di path ini atau leluhurnya, meniru
/// penemuan repo git seperlunya buat cadangan baca
/// config: `.git` folder, `.git` berkas berisi
/// `gitdir: <path>` (worktree/submodule), atau path
/// itu sendiri repo bare (config + HEAD di akar).
/// None bila tidak ketemu; tidak pernah menebak.
fn git_dir_dari(path: &Path) -> Option<PathBuf> {
    let mut kini = Some(path);
    while let Some(dir) = kini {
        let titik_git = dir.join(".git");
        if titik_git.is_dir() {
            return Some(titik_git);
        }
        if titik_git.is_file() {
            let isi = fs::read_to_string(&titik_git).ok()?;
            let tujuan = isi.trim().strip_prefix("gitdir:")?.trim();
            if tujuan.is_empty() {
                return None;
            }
            let tujuan = Path::new(tujuan);
            return Some(if tujuan.is_absolute() {
                tujuan.to_path_buf()
            } else {
                dir.join(tujuan)
            });
        }
        kini = dir.parent();
    }
    if path.join("config").is_file() && path.join("HEAD").is_file() {
        return Some(path.to_path_buf());
    }
    None
}

/// Nilai extensions.refstorage dari teks config git,
/// urutan kemunculan dipertahankan. Parser sengaja
/// sempit: hanya bagian [extensions] tanpa
/// sub-bagian, kunci refstorage (keduanya tidak peka
/// huruf seperti git), nilai sesudah `=` dipangkas
/// spasi dan komentar ;/# di luar kutip, kutip
/// ganda sederhana dibuka. Kunci tanpa `=` bernilai
/// "true" seperti git. Bentuk yang lebih rumit
/// (escape, sambungan baris) terbaca apa adanya dan
/// akan divonis ambigu oleh klasifikasi, tidak
/// pernah ditebak jadi files/reftable.
fn nilai_refstorage_dari_config(teks: &str) -> Vec<String> {
    let mut nilai = Vec::new();
    let mut di_extensions = false;
    for baris in teks.lines() {
        let baris = baris.trim();
        if baris.is_empty() || baris.starts_with(';') || baris.starts_with('#') {
            continue;
        }
        if baris.starts_with('[') {
            let dalam = baris
                .trim_start_matches('[')
                .split(']')
                .next()
                .unwrap_or("")
                .trim();
            di_extensions = dalam.eq_ignore_ascii_case("extensions");
            continue;
        }
        if !di_extensions {
            continue;
        }
        let (kunci, sisa) = match baris.split_once('=') {
            Some((k, v)) => (k.trim(), Some(v)),
            None => (baris, None),
        };
        if !kunci.eq_ignore_ascii_case("refstorage") {
            continue;
        }
        let Some(sisa) = sisa else {
            nilai.push("true".to_string());
            continue;
        };
        // Buang komentar di luar kutip, lalu buka
        // kutip ganda pembungkus sederhana.
        let mut bersih = String::new();
        let mut dalam_kutip = false;
        for c in sisa.chars() {
            match c {
                '"' => dalam_kutip = !dalam_kutip,
                ';' | '#' if !dalam_kutip => break,
                _ => bersih.push(c),
            }
        }
        nilai.push(bersih.trim().to_string());
    }
    nilai
}

/// Cadangan baca format ref dari berkas config
/// git-dir, hanya dipakai saat git setempat menolak
/// membuka repo itu (lihat ref_format_repo). Kunci
/// tidak ada di sini bukan bukti files — git gagal
/// karena sebab lain — jadi tetap TidakTerbaca.
fn ref_format_dari_berkas_config(path: &Path) -> RefFormatRepo {
    let Some(git_dir) = git_dir_dari(path) else {
        return RefFormatRepo::TidakTerbaca;
    };
    let Ok(teks) = fs::read_to_string(git_dir.join("config")) else {
        return RefFormatRepo::TidakTerbaca;
    };
    let nilai = nilai_refstorage_dari_config(&teks);
    if nilai.is_empty() {
        return RefFormatRepo::TidakTerbaca;
    }
    match klasifikasi_refstorage(&nilai) {
        Ok(format) => RefFormatRepo::Pasti(format),
        Err(sebab) => RefFormatRepo::Ambigu(sebab),
    }
}

/// Pasangan (mayor, minor) dari keluaran
/// `git --version`, None bila bentuknya tidak
/// masuk akal (pola sama dengan versi_git_sah).
fn versi_git_mayor_minor(teks: &str) -> Option<(u32, u32)> {
    let sisa = teks.trim().strip_prefix("git version ")?;
    let token = sisa.split_whitespace().next()?;
    let mut bagian = token.split('.');
    let mayor: u32 = bagian.next()?.parse().ok()?;
    let minor: u32 = bagian.next()?.parse().ok()?;
    Some((mayor, minor))
}

/// Reftable sebagai format penyimpanan ref masuk
/// git 2.45; git lebih tua menolak repo reftable
/// sebagai ekstensi tidak dikenal dan tidak bisa
/// membacanya sama sekali.
fn versi_git_mendukung_reftable(teks: &str) -> Option<bool> {
    versi_git_mayor_minor(teks).map(|versi| versi >= (2, 45))
}

/// Apakah git setempat bisa membaca repo reftable:
/// Some(true/false) dari `git --version`, None bila
/// git tidak bisa dijalankan atau versinya tidak
/// terbaca — vonis itu milik preflight
/// git_unavailable, bukan penolakan format.
fn git_setempat_mendukung_reftable() -> Option<bool> {
    if preflight_git().is_err() {
        return None;
    }
    let out = Command::new("git").arg("--version").output().ok()?;
    if !out.status.success() {
        return None;
    }
    versi_git_mendukung_reftable(&String::from_utf8_lossy(&out.stdout))
}

/// ref_format satu sumber buat JSON: sumber lokal
/// yang terbaca dilaporkan format pastinya
/// (files/reftable), sumber remote dan sumber yang
/// tidak bisa dicek lokal dilaporkan "unknown"
/// apa adanya, tidak dikarang. Nilai ambigu sudah
/// ditolak praflight sebelum JSON sukses dibuat,
/// jadi di sini ikut unknown saja.
fn ref_format_sumber_json(repo: &str) -> String {
    let repo = normalkan_repo(repo);
    let format = if Path::new(&repo).is_dir() {
        match ref_format_repo(Path::new(&repo)) {
            RefFormatRepo::Pasti(format) => format,
            _ => "unknown",
        }
    } else {
        "unknown"
    };
    json_str(format)
}

/// ref_format output yang sudah ada (hasil gabung
/// dan verify): dibaca dari repo hasil itu
/// sendiri, bukan diasumsikan dari permintaan;
/// yang tidak terbaca dilaporkan "unknown".
fn ref_format_output_json(output: &Path) -> String {
    let format = match ref_format_repo(output) {
        RefFormatRepo::Pasti(format) => format,
        _ => "unknown",
    };
    json_str(format)
}

/// Format ref rencana output buat dry-run dan JSON
/// gagal sebelum output dibuat: flag --ref-format
/// bila disebut, selain itu format bawaan git di
/// mesin ini (GIT_DEFAULT_REF_FORMAT, lalu config
/// init.defaultRefFormat global/sistem, lalu files
/// bawaan git). Nilai bawaan yang tidak dikenal
/// dilaporkan "unknown", bukan ditebak files.
fn ref_format_rencana(args: &Args) -> String {
    if let Some(format) = &args.ref_format {
        return format.clone();
    }
    // Tanpa flag, format bawaan hanya bisa dibaca
    // dari git yang sehat; git tidak tersedia
    // dilaporkan unknown, bukan ditebak files.
    if preflight_git().is_err() {
        return "unknown".to_string();
    }
    if let Ok(nilai) = env::var("GIT_DEFAULT_REF_FORMAT") {
        if !nilai.is_empty() {
            return if ref_format_sah(&nilai) {
                nilai
            } else {
                "unknown".to_string()
            };
        }
    }
    for lingkup in ["--global", "--system"] {
        let out = Command::new("git")
            .args(["config", lingkup, "--get", "init.defaultRefFormat"])
            .output();
        if let Ok(out) = out {
            if out.status.success() {
                let nilai = String::from_utf8_lossy(&out.stdout).trim().to_string();
                if !nilai.is_empty() {
                    return if ref_format_sah(&nilai) {
                        nilai
                    } else {
                        "unknown".to_string()
                    };
                }
            }
        }
    }
    "files".to_string()
}

/// ref_format JSON rencana (dry-run): selalu
/// string files/reftable/unknown, tidak pernah
/// null.
fn ref_format_json(args: &Args) -> String {
    json_str(&ref_format_rencana(args))
}

/// Nilai core.sharedRepository yang ditulis git buat
/// mode ternormalisasi ini, None bila git tidak
/// menulis kuncinya (false/umask/0000). Dicek nyata
/// ke git init --shared di mesin ini: group -> 1,
/// all -> 2, oktal persis dengan bit execute
/// dilipat (0770 -> 0660, 0777 -> 0666).
fn shared_config_git(mode: &str) -> Option<String> {
    match mode {
        "group" => Some("1".to_string()),
        "all" => Some("2".to_string()),
        "false" | "umask" => None,
        oktal => {
            let nilai = u32::from_str_radix(oktal, 8).unwrap_or(0) & 0o666;
            if nilai == 0 {
                None
            } else {
                Some(format!("{nilai:04o}"))
            }
        }
    }
}

/// Izin satu entri direktori git menurut mode
/// --shared ternormalisasi, meniru persis git
/// (dicek nyata git init --shared di beberapa umask):
/// basis folder/berkas execute 0777 dan berkas biasa
/// 0666 dipotong umask, lalu group menambah bit grup
/// (folder 02770, berkas 0660) dan all menambah grup
/// plus baca orang lain (folder 02775, berkas 0664,
/// tanpa tulis orang lain), false/umask/0000 basis
/// umask saja, dan oktal persis: berkas mode & 0666,
/// folder/execute bit execute mengikuti bit baca
/// (0640 -> folder 02750, berkas 0640), setgid folder
/// bila bit grup mode oktal tidak nol (0604 ->
/// folder 0705 tanpa setgid).
fn izin_shared(mode: &str, folder: bool, execute: bool, umask: u32) -> u32 {
    let basis = if folder || execute { 0o777 } else { 0o666 };
    let basis = basis & !umask;
    match mode {
        "group" => {
            let tambah = if folder || execute { 0o770 } else { 0o660 };
            let hasil = basis | tambah;
            if folder { hasil | 0o2000 } else { hasil }
        }
        "all" => {
            let tambah = if folder || execute { 0o775 } else { 0o664 };
            let hasil = basis | tambah;
            if folder { hasil | 0o2000 } else { hasil }
        }
        "false" | "umask" => basis,
        oktal => {
            let nilai = u32::from_str_radix(oktal, 8).unwrap_or(0);
            if nilai == 0 {
                return basis;
            }
            let berkas = nilai & 0o666;
            if folder || execute {
                let hasil = berkas | ((berkas & 0o444) >> 2);
                if folder && nilai & 0o070 != 0 {
                    hasil | 0o2000
                } else {
                    hasil
                }
            } else {
                berkas
            }
        }
    }
}

/// Catatan jujur Windows buat ringkasan (masukan
/// Hephaestus): mode diterima dan dicatat di config,
/// izin unix tidak diterapkan dan ACL tidak diubah.
/// Parameter windows eksplisit supaya catatannya bisa
/// dites di platform mana pun.
fn catatan_shared_windows(mode: Option<&str>, windows: bool) -> Option<String> {
    match (mode, windows) {
        (Some(mode), true) => Some(format!(
            "catatan: di Windows izin unix --shared={mode} tidak diterapkan dan ACL tidak diubah; core.sharedRepository tetap dicatat di config repo hasil"
        )),
        _ => None,
    }
}

/// Umask proses sekarang di unix, dibaca dengan
/// umask(0) lalu langsung dikembalikan; hiji satu
/// utas dan tidak ada berkas dibuat di antaranya.
#[cfg(unix)]
fn umask_sekarang() -> u32 {
    extern "C" {
        fn umask(mask: u32) -> u32;
    }
    unsafe {
        let lama = umask(0);
        umask(lama);
        lama
    }
}

/// Pasang izin --shared ke satu entri direktori git
/// hasil (template/description/config yang ditulis
/// hiji sendiri; entri buatan git sudah diatur git
/// lewat core.sharedRepository). Di Windows tidak
/// ada izin unix yang dipasang, ringkasan menyebut
/// itu apa adanya.
#[cfg(unix)]
fn pasang_izin_shared(path: &Path, mode: &str, folder: bool, execute: bool) -> Result<(), String> {
    use std::os::unix::fs::PermissionsExt;
    let izin = izin_shared(mode, folder, execute, umask_sekarang());
    fs::set_permissions(path, fs::Permissions::from_mode(izin))
        .map_err(|e| format!("izin {} tidak bisa dipasang: {e}", path.display()))
}

#[cfg(not(unix))]
fn pasang_izin_shared(
    _path: &Path,
    _mode: &str,
    _folder: bool,
    _execute: bool,
) -> Result<(), String> {
    Ok(())
}

/// Validasi --separate-git-dir sebelum menulis apa
/// pun: nilai tidak kosong, folder git-dir belum ada
/// (induknya wajib ada dan folder) atau sudah ada
/// sebagai folder kosong, dan tidak sama/di dalam
/// output, output tidak di dalam git-dir, tidak
/// sama/di dalam folder sumber lokal mana pun, dan
/// tidak saling di dalam folder --template.
/// Perbandingan memakai path absolut ternormalisasi
/// (path_absolut: relatif dari direktori kerja
/// pemanggil, . dan .. dilipat, symlink awalan yang
/// sudah ada ikut teresolusi), jadi symlink yang
/// sesudah resolusi nyata masuk output/sumber ikut
/// ditolak. Mengembalikan (path absolut, sudah ada
/// sebagai folder kosong).
fn validasi_separate_git_dir(
    args: &Args,
) -> Result<(PathBuf, bool), String> {
    let nilai = args
        .separate_git_dir
        .as_deref()
        .expect("validasi separate hanya dipanggil dengan flag");
    if nilai.trim().is_empty() || nilai.chars().any(|c| c.is_control()) {
        return Err("waduh, --separate-git-dir butuh folder git-dir".to_string());
    }
    let git_dir_abs = args
        .separate_git_dir_abs
        .clone()
        .expect("separate_git_dir_abs terisi bareng flag");
    let output_abs = args.output_abs.clone();
    if git_dir_abs == output_abs
        || git_dir_abs.starts_with(&output_abs)
        || output_abs.starts_with(&git_dir_abs)
    {
        return Err(format!(
            "waduh, folder --separate-git-dir '{nilai}' dan folder output tidak boleh sama atau saling di dalam"
        ));
    }
    for src in &args.sources {
        let repo = normalkan_repo(&src.repo);
        if !Path::new(&repo).is_dir() {
            continue;
        }
        let sumber_abs = path_absolut(Path::new(&repo));
        if git_dir_abs == sumber_abs || git_dir_abs.starts_with(&sumber_abs) {
            return Err(format!(
                "waduh, folder --separate-git-dir '{nilai}' sama dengan atau di dalam repo sumber '{}', pilih folder git-dir di luar repo sumber",
                src.repo
            ));
        }
    }
    // Git-dir dan folder template tidak boleh saling
    // di dalam: template disalin ke git-dir sesudah
    // gabungan, git-dir di dalam template akan ikut
    // tersalin ke dirinya sendiri.
    if let Some(template_abs) = &args.template_abs {
        if git_dir_abs.starts_with(template_abs)
            || template_abs.starts_with(&git_dir_abs)
        {
            return Err(format!(
                "waduh, folder --separate-git-dir '{nilai}' dan folder --template tidak boleh sama atau saling di dalam"
            ));
        }
    }
    match fs::metadata(&git_dir_abs) {
        Ok(meta) => {
            if !meta.is_dir() {
                return Err(format!(
                    "waduh, --separate-git-dir '{nilai}' sudah ada dan bukan folder, pilih folder git-dir lain"
                ));
            }
            let mut isi = fs::read_dir(&git_dir_abs).map_err(|e| {
                format!("waduh, folder --separate-git-dir '{nilai}' tidak bisa dibaca: {e}")
            })?;
            if isi.next().is_some() {
                return Err(format!(
                    "waduh, folder --separate-git-dir '{nilai}' sudah berisi, kosongkan dulu atau pilih folder lain, tidak ada yang kuubah"
                ));
            }
            Ok((git_dir_abs, true))
        }
        Err(_) => {
            let induk_ada = git_dir_abs
                .parent()
                .map(|induk| induk.is_dir())
                .unwrap_or(false);
            if !induk_ada {
                return Err(format!(
                    "waduh, folder induk --separate-git-dir '{nilai}' tidak ada, buat dulu folder induknya atau pilih path lain"
                ));
            }
            Ok((git_dir_abs, false))
        }
    }
}

/// object_format JSON: format efektif yang benar-benar
/// dipakai git init, selalu string sha1/sha256, sama di
/// dry-run dan gabung.
fn object_format_json(args: &Args) -> String {
    json_str(&args.object_format_efektif)
}

/// Format objek sumber lokal yang diketahui, None buat
/// remote atau path yang bukan repo: git sendiri yang
/// menjawab, tidak ditebak dari panjang sha.
fn format_sumber_lokal(repo: &str) -> Option<String> {
    let repo = normalkan_repo(repo);
    if !Path::new(&repo).is_dir() {
        return None;
    }
    git(&["rev-parse", "--show-object-format"], Some(Path::new(&repo)))
        .ok()
        .map(|v| v.trim().to_string())
        .filter(|v| v == "sha1" || v == "sha256")
}

/// Baris yang diawali pola trailer "kunci: nilai"
/// (kontrak Loki): kunci huruf awal lalu huruf/angka/
/// strip, boleh ada spasi sebelum titik dua seperti
/// yang dibaca git interpret-trailers, lalu spasi/tab
/// dan nilai tidak kosong. Namespace Hiji- lebih
/// ketat: kunci berawalan Hiji- (kapitalisasi apa
/// pun) diikuti titik dua ditolak apa pun sesudahnya,
/// termasuk tanpa spasi dan tanpa nilai, supaya
/// deskripsi tidak menyamar jadi catatan sumber
/// Hiji-Source. Spasi/tab awal baris tidak
/// menyelamatkan. Baris seperti URL (https://...)
/// dan jam (12:30) bukan pola trailer.
fn baris_mirip_trailer(baris: &str) -> bool {
    let s = baris.trim_start();
    let mut karakter = s.char_indices();
    match karakter.next() {
        Some((_, c)) if c.is_ascii_alphabetic() => {}
        _ => return false,
    }
    let mut akhir_kunci = 1;
    for (i, c) in karakter {
        if c.is_ascii_alphanumeric() || c == '-' {
            akhir_kunci = i + c.len_utf8();
        } else {
            break;
        }
    }
    let kunci = &s[..akhir_kunci];
    let sisa = s[akhir_kunci..].trim_start_matches([' ', '\t']);
    let Some(sesudah) = sisa.strip_prefix(':') else {
        return false;
    };
    if kunci.to_ascii_lowercase().starts_with("hiji-") {
        return true;
    }
    sesudah.starts_with([' ', '\t']) && !sesudah.trim().is_empty()
}

/// Validasi --description (kontrak kepala Aegir
/// 27 Des 22.01, kasus Loki/Gefjun): isi boleh
/// multi-baris maks 4096 karakter, kosong/spasi saja
/// ditolak, karakter kontrol selain newline dan tab
/// ditolak, dan baris berpola trailer ditolak.
/// Unicode, emoji, kutip, dan backslash sah utuh.
/// Pesan error tidak menggemakan masukan supaya
/// karakter kontrol tidak ikut bocor ke output.
fn validasi_description(teks: &str) -> Result<(), String> {
    let rusak = teks.trim().is_empty()
        || teks.chars().count() > 4096
        || teks.chars().any(|c| c.is_control() && c != '\n' && c != '\t')
        || teks.lines().any(baris_mirip_trailer);
    if rusak {
        return Err("waduh, --description tidak sah: isi tidak boleh kosong, maks 4096 karakter, tanpa karakter kontrol selain baris baru dan tab, dan tanpa baris berpola trailer (kunci: nilai, termasuk namespace Hiji-)".to_string());
    }
    Ok(())
}

/// Subjek commit buat blok Hiji-Log: karakter kontrol
/// diganti spasi, dipotong maks 120 karakter ditambah
/// elipsis bila lebih, satu baris saja. Selalu ditulis
/// terindentasi dua spasi + "- " oleh pemanggil,
/// sehingga subjek mirip trailer tidak bisa menyuntikkan
/// trailer palsu (kontrak Aegir).
fn subjek_bersih(subjek: &str) -> String {
    let bersih: String = subjek
        .chars()
        .map(|c| if c.is_control() { ' ' } else { c })
        .collect();
    let bersih = bersih.trim();
    if bersih.chars().count() > 120 {
        let potong: String = bersih.chars().take(120).collect();
        format!("{potong}…")
    } else {
        bersih.to_string()
    }
}

/// Garis gunting persis seperti git: di mode scissors
/// semua dari garis ini ke bawah dibuang, di mode lain
/// garis ini baris komentar biasa.
const GARIS_GUNTING: &str = "# ------------------------ >8 ------------------------";

/// Bersihkan pesan commit gabungan menurut mode
/// --cleanup (kontrak Aegir). Karakter komentar tetap #
/// apa pun config git lokal; # di tengah baris bukan
/// komentar. Hanya pesan yang disentuh: trailer yang
/// ditempel hiji sesudahnya tidak pernah ikut terhapus.
/// default sama dengan whitespace karena hiji tidak
/// membuka editor. Hasil mode selain verbatim berakhir
/// tepat satu newline, atau kosong kalau tidak ada isi
/// yang tersisa (pemanggil menolaknya invalid_message).
fn bersihkan_pesan(pesan: &str, mode: &str) -> String {
    if mode == "verbatim" {
        // Tidak diubah sama sekali, hanya newline akhir
        // ditambah bila belum ada supaya blok sesudahnya
        // terpisah.
        if pesan.is_empty() || pesan.ends_with('\n') {
            return pesan.to_string();
        }
        return format!("{pesan}\n");
    }
    let isi = if mode == "scissors" {
        // Buang garis gunting dan semua di bawahnya,
        // sisanya diperlakukan seperti strip.
        let mut sisa: Vec<&str> = Vec::new();
        for baris in pesan.lines() {
            if baris == GARIS_GUNTING {
                break;
            }
            sisa.push(baris);
        }
        sisa.join("\n")
    } else {
        pesan.to_string()
    };
    let buang_komentar = mode == "strip" || mode == "scissors";
    let mut hasil: Vec<&str> = Vec::new();
    for baris in isi.lines() {
        if buang_komentar && baris.starts_with('#') {
            continue;
        }
        let baris = baris.trim_end_matches([' ', '\t']);
        if baris.is_empty() {
            // Baris kosong berurutan dirapatkan jadi satu,
            // baris kosong di awal dibuang.
            if hasil.last().is_some_and(|b: &&str| !b.is_empty()) {
                hasil.push("");
            }
        } else {
            hasil.push(baris);
        }
    }
    while hasil.last().is_some_and(|b| b.is_empty()) {
        hasil.pop();
    }
    if hasil.is_empty() {
        String::new()
    } else {
        format!("{}\n", hasil.join("\n"))
    }
}

/// message_file JSON: path persis seperti argumen (Mani),
/// null tanpa flag; message tetap isi efektifnya.
fn message_file_json(args: &Args) -> String {
    args.message_file
        .as_deref()
        .map(json_str)
        .unwrap_or_else(|| "null".to_string())
}

/// Baca berkas --message-file sebelum apa pun ditulis
/// (Poseidon/Mani/Horus 27 Des 13.01; stdin run 29 Des 12.01): '-' membaca stdin sekali maks 64 KiB+1,
/// bukan berkas biasa ditolak, maks 64 KiB, wajib UTF-8,
/// CRLF dinormalkan, lalu validasi sama persis --message
/// (kosong, >10.000 karakter, trailer Hiji-Source palsu,
/// karakter kontrol). Berkas kosong/spasi saja diterima
/// hanya dengan --allow-empty-message
/// (izinkan_kosong); berkas tidak ada/tidak terbaca
/// tetap gagal seperti lama apa pun flagnya. Dengan
/// --cleanup isi mentah dikembalikan apa adanya
/// (sesudah CRLF dinormalkan) supaya mode seperti
/// verbatim tidak kepotong trim lama, dan pesan yang
/// jadi kosong sesudah cleanup ditolak invalid_message
/// oleh pemanggil (atau diterima kosong dengan
/// --allow-empty-message), bukan invalid_message_file.
fn baca_message_file(
    path: &str,
    path_abs: &Path,
    cleanup_ada: bool,
    izinkan_kosong: bool,
) -> Result<String, String> {
    if path == "-" {
        // Stdin dibaca sekali, maks 64 KiB+1 byte
        // (poseidon): byte ke-65537 membuktikan
        // terlalu besar tanpa membaca tanpa batas.
        // TTY diberi peringatan stderr dulu
        // (osiris) supaya tidak menggantung diam;
        // stdout JSON tetap bersih.
        let mut stdin = std::io::stdin();
        if stdin.is_terminal() {
            eprintln!("hiji: membaca pesan commit dari terminal; akhiri dengan Ctrl-D (Ctrl-Z lalu Enter di Windows)");
        }
        let mut buf = Vec::new();
        stdin
            .by_ref()
            .take(64 * 1024 + 1)
            .read_to_end(&mut buf)
            .map_err(|_| "waduh, --message-file '-' tidak bisa dibaca".to_string())?;
        if buf.len() > 64 * 1024 {
            return Err(format!(
                "waduh, --message-file '-' kepanjangan (lebih dari {} byte, maks 65536)",
                64 * 1024
            ));
        }
        let isi = String::from_utf8(buf).map_err(|_| {
            "waduh, --message-file '-' bukan teks UTF-8 yang sah".to_string()
        })?;
        let isi = isi.replace("\r\n", "\n");
        if cleanup_ada {
            periksa_pesan(&isi, true)
                .map_err(|e| e.replace("--message", "--message-file"))?;
            return Ok(isi);
        }
        return validasi_pesan(&isi, izinkan_kosong)
            .map_err(|e| e.replace("--message", "--message-file"));
    }
    if path.is_empty() {
        return Err("waduh, --message-file pathnya kosong".to_string());
    }
    // Dibaca dari path absolut hasil resolusi cwd
    // awal; pesan error tetap menyebut bentuk
    // mentah argumennya. Symlink diikuti (metadata
    // dan read_to_string menembus tautan), sama
    // seperti git commit -F.
    let meta = fs::metadata(path_abs)
        .map_err(|_| format!("waduh, --message-file '{path}' tidak ketemu"))?;
    if !meta.is_file() {
        return Err(format!("waduh, --message-file '{path}' bukan berkas biasa"));
    }
    if meta.len() > 64 * 1024 {
        return Err(format!(
            "waduh, --message-file '{path}' kepanjangan ({} byte, maks 65536)",
            meta.len()
        ));
    }
    let isi = fs::read_to_string(path_abs).map_err(|e| {
        if e.kind() == std::io::ErrorKind::InvalidData {
            format!("waduh, --message-file '{path}' bukan teks UTF-8 yang sah")
        } else {
            format!("waduh, --message-file '{path}' tidak bisa dibaca")
        }
    })?;
    let isi = isi.replace("\r\n", "\n");
    if cleanup_ada {
        periksa_pesan(&isi, true)
            .map_err(|e| e.replace("--message", "--message-file"))?;
        Ok(isi)
    } else {
        validasi_pesan(&isi, izinkan_kosong)
            .map_err(|e| e.replace("--message", "--message-file"))
    }
}

/// message_template JSON: path persis seperti
/// argumen, null tanpa flag, sejajar message_file.
fn message_template_json(args: &Args) -> String {
    args.message_template
        .as_deref()
        .map(json_str)
        .unwrap_or_else(|| "null".to_string())
}

/// Baca berkas --message-template: aturan berkas
/// sama persis --message-file (maks 64 KiB, UTF-8,
/// CRLF dinormalkan, validasi --message), pesan
/// error menyebut --message-template. Kosong
/// diterima hanya dengan --allow-empty-message
/// atau sebagai draf editor (--edit).
fn baca_message_template(
    path: &str,
    path_abs: &Path,
    cleanup_ada: bool,
    izinkan_kosong: bool,
) -> Result<String, String> {
    if path == "-" {
        return Err("waduh, --message-template - (stdin) tidak didukung, kasih path berkas templat".to_string());
    }
    baca_message_file(path, path_abs, cleanup_ada, izinkan_kosong)
        .map_err(|e| e.replace("--message-file", "--message-template"))
}

/// Pilih editor seperti git (kontrak --edit):
/// GIT_EDITOR, lalu core.editor dari git config,
/// VISUAL, EDITOR, terakhir vi (Windows: notepad,
/// karena vi tidak bisa dianggap ada di sana).
/// Nilai kosong/spasi saja dilewati ke pilihan
/// berikutnya. Perintah boleh berargumen seperti
/// "code --wait": dijalankan lewat shell di
/// perintah_editor, tidak dipecah naif per spasi.
fn editor_dipilih_dari(
    git_editor: Option<String>,
    core_editor: Option<String>,
    visual: Option<String>,
    editor: Option<String>,
    windows: bool,
) -> String {
    for calon in [git_editor, core_editor, visual, editor] {
        if let Some(perintah) = calon {
            let perintah = perintah.trim();
            if !perintah.is_empty() {
                return perintah.to_string();
            }
        }
    }
    if windows {
        "notepad".to_string()
    } else {
        "vi".to_string()
    }
}

/// Editor yang berlaku run ini. core.editor dibaca
/// lewat git config dari direktori kerja pemanggil
/// seperti git sendiri; --config core.editor run ini
/// tidak ikut, config itu baru dipasang di repo
/// hasil sesudah gabungan jadi.
fn editor_dipilih() -> String {
    editor_dipilih_dari(
        env::var("GIT_EDITOR").ok(),
        config_git("core.editor"),
        env::var("VISUAL").ok(),
        env::var("EDITOR").ok(),
        cfg!(windows),
    )
}

/// Isi awal berkas editor: pesan yang akan dipakai
/// (--message bila ada, kalau tidak pesan bawaan
/// gabungan), baris kosong, lalu baris komentar
/// petunjuk # yang dibuang dari pesan akhir
/// kecuali --cleanup=verbatim.
fn isi_awal_editor(pesan: &str) -> String {
    let mut isi = pesan.to_string();
    if !isi.is_empty() && !isi.ends_with('\n') {
        isi.push('\n');
    }
    if !isi.ends_with("\n\n") {
        isi.push('\n');
    }
    isi.push_str(
        "# Edit the merge commit message above.\n\
         # Lines starting with # are removed from the final message,\n\
         # except with --cleanup=verbatim, which keeps the text exactly\n\
         # as written, these lines included.\n\
         # The source list (or Hiji-Log block) and the trailers,\n\
         # including Hiji-Source:, are appended automatically after\n\
         # your message; do not add a Hiji-Source: line yourself.\n",
    );
    isi
}

/// Proses pesan hasil edit jadi pesan efektif:
/// CRLF dinormalkan LF, baris komentar # dibuang
/// (kecuali --cleanup=verbatim mempertahankan
/// persis, baris petunjuk ikut kalau tidak dihapus
/// sendiri), # di tengah baris isi dipertahankan,
/// lalu --cleanup berlaku sesudah edit seperti
/// pesan lain dan validasi persis --message:
/// kosong/spasi ditolak kecuali
/// --allow-empty-message, baris palsu
/// Hiji-Source: dan karakter kontrol ditolak
/// (preseden --message; usul Hephaestus membuang
/// trailer palsu diam-diam tidak diambil).
/// Mode scissors memotong di garis gunting dulu
/// sebelum komentar dibuang, supaya isi di bawah
/// garis tidak ikut tersisa.
fn proses_pesan_edit(
    mentah: &str,
    cleanup: Option<&str>,
    izinkan_kosong: bool,
) -> Result<String, String> {
    let mentah = mentah.replace("\r\n", "\n");
    let tanpa_komentar = |teks: &str| {
        teks.lines()
            .filter(|baris| !baris.starts_with('#'))
            .collect::<Vec<_>>()
            .join("\n")
    };
    let ganti_nama = |e: String| e.replace("--message", "pesan hasil --edit");
    match cleanup {
        Some("verbatim") => {
            periksa_pesan(&mentah, true).map_err(ganti_nama)?;
            let bersih = bersihkan_pesan(&mentah, "verbatim");
            if bersih.trim().is_empty() {
                if izinkan_kosong {
                    Ok(String::new())
                } else {
                    Err("waduh, pesan hasil --edit kosong, kasih teks pesan commit-nya atau pakai --allow-empty-message".to_string())
                }
            } else {
                Ok(bersih)
            }
        }
        Some(mode) => {
            let dasar = if mode == "scissors" {
                let terpotong: Vec<&str> = mentah
                    .lines()
                    .take_while(|baris| *baris != GARIS_GUNTING)
                    .collect();
                tanpa_komentar(&terpotong.join("\n"))
            } else {
                tanpa_komentar(&mentah)
            };
            periksa_pesan(&dasar, true).map_err(ganti_nama)?;
            let bersih = bersihkan_pesan(&dasar, mode);
            if bersih.trim().is_empty() {
                if izinkan_kosong {
                    Ok(String::new())
                } else {
                    Err(format!(
                        "waduh, pesan hasil --edit jadi kosong sesudah --cleanup {mode}, kasih teks pesan yang tersisa sesudah dibersihkan atau pakai --allow-empty-message"
                    ))
                }
            } else {
                Ok(bersih)
            }
        }
        None => validasi_pesan(&tanpa_komentar(&mentah), izinkan_kosong).map_err(ganti_nama),
    }
}

/// Perintah editor lewat shell seperti git, berkas
/// pesan ditempel sebagai argumen terakhir, jadi
/// editor berargumen seperti "code --wait" jalan
/// apa adanya dan path berkas tidak dipecah spasi.
#[cfg(not(windows))]
fn perintah_editor(editor: &str, path: &Path) -> Command {
    let mut cmd = Command::new("sh");
    cmd.arg("-c")
        .arg(format!("{editor} \"$@\""))
        .arg(editor)
        .arg(path);
    cmd
}

/// Windows: lewat cmd /C, path berkas dikutip;
/// editor bawaan notepad. Jalur ini tidak bisa
/// dibuktikan dari VM linux, hanya dirilis apa
/// adanya seperti biner platform lain.
#[cfg(windows)]
fn perintah_editor(editor: &str, path: &Path) -> Command {
    let mut cmd = Command::new("cmd");
    cmd.arg("/C")
        .arg(format!("{editor} \"{}\"", path.display()));
    cmd
}

/// Editor jalan di terminal, bukan di stdout hiji,
/// supaya stdout tetap JSON murni dengan --json:
/// /dev/tty dipakai buat ketiganya bila ada; tanpa
/// terminal (skrip/CI) stdin/stderr diwarisi dan
/// keluaran editor dialihkan ke stderr.
#[cfg(unix)]
fn pasang_stdio_editor(cmd: &mut Command) {
    if let Ok(tty) = fs::OpenOptions::new().read(true).write(true).open("/dev/tty") {
        if let (Ok(masuk), Ok(keluar)) = (tty.try_clone(), tty.try_clone()) {
            cmd.stdin(masuk).stdout(keluar).stderr(tty);
            return;
        }
    }
    cmd.stdin(Stdio::inherit()).stderr(Stdio::inherit());
    match fs::OpenOptions::new().write(true).open("/dev/stderr") {
        Ok(stderr) => {
            cmd.stdout(stderr);
        }
        Err(_) => {
            cmd.stdout(Stdio::inherit());
        }
    }
}

#[cfg(not(unix))]
fn pasang_stdio_editor(cmd: &mut Command) {
    cmd.stdin(Stdio::inherit())
        .stdout(Stdio::inherit())
        .stderr(Stdio::inherit());
}

/// Buka editor buat pesan awal, kembalikan teks
/// hasil edit mentah. Berkas sementara unik di
/// folder sementara sistem, selalu dibersihkan
/// sesudahnya. Editor tidak ditemukan, keluar
/// bukan nol, menghapus berkasnya, atau hasilnya
/// bukan UTF-8: gagal dengan pesan yang menyebut
/// editor gabungan gagal (kode edit_failed di
/// pemanggil, preseden kegagalan tengah *_failed);
/// output belum dibuat saat ini jalan, jadi tidak
/// ada output setengah jadi dan sumber utuh.
fn jalankan_editor(pesan_awal: &str) -> Result<String, String> {
    let editor = editor_dipilih();
    let gagal = |alasan: String| {
        format!(
            "waduh, editor gabungan gagal ({editor}): {alasan}; output belum dibuat, repo sumber tidak berubah, aman diulang"
        )
    };
    let mut path = None;
    for percobaan in 0..100 {
        let cap = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0);
        let calon = env::temp_dir().join(format!(
            "hiji-edit-{}-{cap}-{percobaan}.txt",
            std::process::id()
        ));
        match fs::OpenOptions::new()
            .write(true)
            .create_new(true)
            .open(&calon)
        {
            Ok(mut berkas) => {
                if let Err(e) = berkas.write_all(isi_awal_editor(pesan_awal).as_bytes()) {
                    let _ = fs::remove_file(&calon);
                    return Err(gagal(format!(
                        "berkas pesan sementara tidak bisa ditulis: {e}"
                    )));
                }
                path = Some(calon);
                break;
            }
            Err(e) if e.kind() == std::io::ErrorKind::AlreadyExists => continue,
            Err(e) => {
                return Err(gagal(format!(
                    "berkas pesan sementara tidak bisa dibuat: {e}"
                )))
            }
        }
    }
    let Some(path) = path else {
        return Err(gagal(
            "berkas pesan sementara tidak bisa dibuat".to_string(),
        ));
    };
    let hasil = (|| -> Result<String, String> {
        let mut cmd = perintah_editor(&editor, &path);
        pasang_stdio_editor(&mut cmd);
        let status = cmd
            .status()
            .map_err(|e| gagal(format!("editor tidak bisa dijalankan: {e}")))?;
        if !status.success() {
            return Err(gagal(format!("editor keluar dengan {status}")));
        }
        fs::read_to_string(&path).map_err(|e| {
            if e.kind() == std::io::ErrorKind::InvalidData {
                gagal("pesan hasil edit bukan teks UTF-8 yang sah".to_string())
            } else {
                gagal(
                    "berkas pesan hasil edit tidak terbaca, mungkin terhapus editor"
                        .to_string(),
                )
            }
        })
    })();
    let _ = fs::remove_file(&path);
    hasil
}

/// Validasi URL --origin (kontrak Aegir, kasus Kratos/Vor
/// 27 Des 11.01) sebelum apa pun ditulis: kosong, spasi atau
/// karakter kontrol, lebih dari 2048, dan awalan strip
/// ditolak. Skema yang diterima https, ssh, git, file,
/// bentuk scp git@host:path, dan path lokal. Transport
/// helper seperti ext:: ditolak karena bisa menjalankan
/// perintah. Kata sandi tertanam di userinfo URL ditolak:
/// origin tersimpan di config repo, rahasia tidak boleh
/// ikut tersimpan atau tercetak. Semua pelanggaran kode
/// invalid_origin, output tidak dibuat.
fn validasi_origin(url: &str) -> Result<(), String> {
    let rusak = |alasan: &str| Err(format!("waduh, --origin {alasan}"));
    if url.is_empty() {
        return rusak("tidak boleh kosong");
    }
    if url.chars().count() > 2048 {
        return rusak("kepanjangan, maks 2048 karakter");
    }
    if url.starts_with('-') {
        return rusak("tidak boleh diawali strip");
    }
    if url.chars().any(|c| c.is_whitespace() || c.is_control()) {
        return rusak("tidak boleh berisi spasi atau karakter kontrol");
    }
    if let Some((skema, sisa)) = url.split_once("://") {
        if !matches!(skema, "https" | "ssh" | "git" | "file") {
            return rusak("skemanya tidak didukung, pakai https, ssh, git, file, bentuk git@host:path, atau path lokal");
        }
        let authority = sisa.split('/').next().unwrap_or("");
        if authority.is_empty() && skema != "file" {
            return rusak("hostnya kosong");
        }
        if let Some((userinfo, _host)) = authority.rsplit_once('@') {
            if userinfo.contains(':') {
                return rusak("tidak boleh berisi kata sandi tertanam, origin tersimpan di config repo");
            }
        }
        return Ok(());
    }
    if url.contains("::") {
        return rusak("transport helper seperti ext:: tidak didukung");
    }
    Ok(())
}

/// Validasi URL satu --remote sebelum apa pun ditulis
/// (masukan Apollo/Shu): kosong, spasi/karakter kontrol,
/// awalan "-" atau "=", skema selain https/http/ssh/git
/// (file:/ftp:/ext:: dan transport helper lain ditolak),
/// kata sandi tertanam di userinfo, userinfo pada
/// http/https, dan token/kata sandi di query ditolak;
/// remote tersimpan di config repo, rahasia tidak boleh
/// ikut tersimpan atau tercetak (url tidak pernah
/// disebut di pesan error). Diterima: URL
/// https/http/ssh/git, bentuk scp user@host:path, dan
/// path lokal eksplisit (/abs, ./rel, ../rel, ~/rel).
/// Path telanjang tanpa skema/scp ditolak. Beda dari
/// --origin yang perilaku lamanya tidak berubah.
fn validasi_url_remote(url: &str) -> Result<(), String> {
    let rusak = |alasan: &str| Err(format!("waduh, --remote url {alasan}"));
    if url.is_empty() {
        return rusak("tidak boleh kosong");
    }
    if url.starts_with('-') || url.starts_with('=') {
        return rusak("tidak boleh diawali strip atau sama-dengan");
    }
    if url.chars().any(|c| c.is_whitespace() || c.is_control()) {
        return rusak("tidak boleh berisi spasi atau karakter kontrol");
    }
    // Token/kata sandi di query (dan fragmen) tidak boleh
    // tersimpan di config repo.
    let ekor = url
        .find(['?', '#'])
        .map(|i| &url[i + 1..])
        .unwrap_or("")
        .to_ascii_lowercase();
    if ["token=", "access_token=", "password="]
        .iter()
        .any(|kunci| ekor.contains(kunci))
    {
        return rusak("tidak boleh berisi token atau kata sandi di query, remote tersimpan di config repo");
    }
    // Path lokal eksplisit diterima apa adanya.
    if (url.starts_with('/') && !url.starts_with("//"))
        || url.starts_with("./")
        || url.starts_with("../")
        || url.starts_with("~/")
    {
        return Ok(());
    }
    if let Some((skema, sisa)) = url.split_once("://") {
        let skema_kecil = skema.to_ascii_lowercase();
        if !matches!(skema_kecil.as_str(), "https" | "http" | "ssh" | "git") {
            return rusak("skemanya tidak didukung, pakai https, http, ssh, git, bentuk user@host:path, atau path lokal eksplisit (/abs, ./rel, ../rel, ~/rel)");
        }
        let authority = sisa.split(['/', '?', '#']).next().unwrap_or("");
        let host = match authority.rsplit_once('@') {
            Some((userinfo, host)) => {
                if userinfo.is_empty() || userinfo.contains(':') {
                    return rusak("tidak boleh berisi kata sandi tertanam, remote tersimpan di config repo");
                }
                if matches!(skema_kecil.as_str(), "http" | "https") {
                    return rusak("tidak boleh berisi userinfo pada http/https, kredensial tidak boleh tersimpan di config repo");
                }
                host
            }
            None => authority,
        };
        let host_sah = if let Some(sisa_host) = host.strip_prefix('[') {
            // Host IPv6 [..] dengan port opsional.
            match sisa_host.split_once(']') {
                Some((dalam, ekor_host)) => {
                    !dalam.is_empty()
                        && dalam
                            .chars()
                            .all(|c| c.is_ascii_hexdigit() || matches!(c, ':' | '.'))
                        && (ekor_host.is_empty()
                            || ekor_host
                                .strip_prefix(':')
                                .is_some_and(|port| {
                                    !port.is_empty()
                                        && port.bytes().all(|b| b.is_ascii_digit())
                                }))
                }
                None => false,
            }
        } else {
            let (nama_host, port) = match host.split_once(':') {
                Some((nama_host, port)) => (nama_host, Some(port)),
                None => (host, None),
            };
            !nama_host.is_empty()
                && nama_host
                    .chars()
                    .next()
                    .is_some_and(|c| c.is_ascii_alphanumeric())
                && nama_host
                    .chars()
                    .all(|c| c.is_ascii_alphanumeric() || matches!(c, '.' | '_' | '-'))
                && port.is_none_or(|port| {
                    !port.is_empty() && port.bytes().all(|b| b.is_ascii_digit())
                })
        };
        if !host_sah {
            return rusak("hostnya tidak sah");
        }
        return Ok(());
    }
    // Transport helper seperti ext:: bisa menjalankan
    // perintah; bentuk scp ber-IPv6 user@[::1]:path sah.
    if url.contains("::") && !(url.contains("@[") && url.contains("]:")) {
        return rusak("transport helper seperti ext:: tidak didukung");
    }
    // Bentuk scp user@host:path.
    if let Some((pengguna, sisa)) = url.split_once('@') {
        if let Some((host, path)) = sisa.split_once(':') {
            let pengguna_sah = !pengguna.is_empty()
                && pengguna
                    .chars()
                    .all(|c| c.is_ascii_alphanumeric() || matches!(c, '.' | '_' | '-' | '%'));
            let host_sah = if host.starts_with('[') && host.ends_with(']') {
                host.len() > 2
                    && host[1..host.len() - 1]
                        .chars()
                        .all(|c| c.is_ascii_hexdigit() || matches!(c, ':' | '.'))
            } else {
                !host.is_empty()
                    && host
                        .chars()
                        .next()
                        .is_some_and(|c| c.is_ascii_alphanumeric())
                    && host
                        .chars()
                        .all(|c| c.is_ascii_alphanumeric() || matches!(c, '.' | '_' | '-'))
            };
            if pengguna_sah && host_sah && !path.is_empty() {
                return Ok(());
            }
        }
    }
    rusak("tidak sah, pakai url https/http/ssh/git, bentuk user@host:path, atau path lokal eksplisit (/abs, ./rel, ../rel, ~/rel); path telanjang dan skema lain seperti file:/ftp: ditolak")
}

/// Validasi semua --remote sebelum apa pun diperiksa
/// atau ditulis (Apollo): pisah hanya di "=" pertama,
/// jadi url boleh berisi "=". Nama sah
/// [A-Za-z0-9][A-Za-z0-9._-]*, tanpa "..", tidak
/// berakhiran ".lock". Semua entri divalidasi dulu,
/// baru duplikat diperiksa: nama dobel tidak peka
/// kapitalisasi dan --remote origin=... bareng
/// --origin ditolak duplicate_remote, sisanya
/// invalid_remote. Urutan flag dipertahankan.
fn validasi_remote(
    mentah: &[String],
    origin_ada: bool,
) -> Result<Vec<(String, String)>, (&'static str, String)> {
    let mut hasil: Vec<(String, String)> = Vec::new();
    for entri in mentah {
        let Some((nama, url)) = entri.split_once('=') else {
            return Err((
                "invalid_remote",
                "waduh, --remote bentuknya nama=url, mis. --remote upstream=https://contoh.id/repo.git"
                    .to_string(),
            ));
        };
        let nama_sah = !nama.is_empty()
            && nama
                .chars()
                .next()
                .is_some_and(|c| c.is_ascii_alphanumeric())
            && nama
                .chars()
                .all(|c| c.is_ascii_alphanumeric() || matches!(c, '.' | '_' | '-'))
            && !nama.contains("..")
            && !nama.to_ascii_lowercase().ends_with(".lock");
        if !nama_sah {
            return Err((
                "invalid_remote",
                "waduh, --remote nama remote tidak sah: pakai huruf/angka plus titik, garis bawah, atau strip, diawali huruf/angka, tanpa \"..\", dan tidak berakhiran \".lock\""
                    .to_string(),
            ));
        }
        if let Err(e) = validasi_url_remote(url) {
            return Err(("invalid_remote", e));
        }
        hasil.push((nama.to_string(), url.to_string()));
    }
    let mut terlihat: Vec<String> = Vec::new();
    for (nama, _) in &hasil {
        let kunci = nama.to_ascii_lowercase();
        if terlihat.contains(&kunci) {
            return Err((
                "duplicate_remote",
                format!(
                    "waduh, --remote nama '{nama}' dipakai dua kali, nama remote tidak peka kapitalisasi; sebut sekali saja"
                ),
            ));
        }
        terlihat.push(kunci);
    }
    if origin_ada
        && hasil
            .iter()
            .any(|(nama, _)| nama.eq_ignore_ascii_case("origin"))
    {
        return Err((
            "duplicate_remote",
            "waduh, --remote origin=... bentrok dengan --origin, pakai salah satu saja buat remote origin"
                .to_string(),
        ));
    }
    Ok(hasil)
}

/// Validasi nama branch hasil setara git check-ref-format
/// refs/heads/<nama> (kontrak Aegir) plus dua penolakan
/// bentuk kanonis: awalan refs/heads/ ditolak (Artemis, satu
/// bentuk saja) dan awalan '-' ditolak supaya tidak terbaca
/// flag. Semua pelanggaran gagal sebelum menulis.
fn validasi_output_branch(nama: &str) -> Result<(), String> {
    let rusak = nama.is_empty()
        || nama.len() > 255
        || nama.starts_with('-')
        || nama.starts_with("refs/heads/")
        || nama.eq_ignore_ascii_case("head")
        || nama == "@"
        || nama.contains("..")
        || nama.contains("@{")
        || nama.starts_with('/')
        || nama.ends_with('/')
        || nama.contains("//")
        || nama.ends_with('.')
        || nama.chars().any(|c| {
            c.is_whitespace()
                || c.is_control()
                || matches!(c, '~' | '^' | ':' | '?' | '*' | '[' | '\\')
        })
        || nama
            .split('/')
            .any(|k| k.starts_with('.') || k.ends_with(".lock"));
    if rusak {
        return Err(format!(
            "waduh, --output-branch '{nama}' bukan nama branch git yang sah, contoh sah: main, develop, rilis/0.16"
        ));
    }
    Ok(())
}

/// Validasi nama --tag setara git check-ref-format
/// refs/tags/<nama> (kontrak kepala Aegir) plus penolakan
/// bentuk kanonis: awalan refs/tags/ penuh ditolak (satu
/// bentuk saja), awalan '-' ditolak supaya tidak terbaca
/// flag, HEAD kapitalisasi apa pun ditolak, maks 255 byte,
/// dan nama yang sama persis dengan branch output ditolak
/// (Zeus/Loki: satu nama tidak boleh menunjuk dua ref yang
/// membingungkan di hasil gabungan). Semua pelanggaran
/// kode invalid_tag, gagal sebelum menulis apa pun.
fn validasi_tag(nama: &str, branch_output: &str) -> Result<(), String> {
    let rusak = nama.is_empty()
        || nama.len() > 255
        || nama.starts_with('-')
        || nama.starts_with("refs/tags/")
        || nama.eq_ignore_ascii_case("head")
        || nama == branch_output
        || nama.contains("..")
        || nama.contains("@{")
        || nama.starts_with('/')
        || nama.ends_with('/')
        || nama.contains("//")
        || nama.ends_with('.')
        || nama.chars().any(|c| {
            c.is_whitespace()
                || c.is_control()
                || matches!(c, '~' | '^' | ':' | '?' | '*' | '[' | '\\')
        })
        || nama
            .split('/')
            .any(|k| k.starts_with('.') || k.ends_with(".lock"));
    if rusak {
        return Err(format!(
            "waduh, --tag '{nama}' bukan nama tag git yang sah atau sama dengan branch output, contoh sah: rilis-2026.12, v1.0"
        ));
    }
    Ok(())
}

/// Keyid --gpg-sign=<keyid> divalidasi sebelum menulis (kontrak
/// Aegir): bentuk aman saja, lalu kunci rahasianya harus ada di
/// gpg. Tanpa keyid, kunci bawaan git yang dipakai; kalau
/// user.signingkey terpasang, kunci itu yang diperiksa. Dry-run
/// hanya memvalidasi, tidak menandatangani dan tidak memicu
/// prompt passphrase.
fn validasi_gpg_sign(args: &Args) -> Result<(), String> {
    // Format efektif: flag menang lawan config gpg.format
    // (Hephaestus), tanpa flag config yang menentukan, bawaan
    // git openpgp.
    let format = match &args.signing_format {
        Some(f) => f.clone(),
        None => git(&["config", "--get", "gpg.format"], None)
            .ok()
            .map(|v| v.trim().to_lowercase())
            .filter(|v| !v.is_empty())
            .unwrap_or_else(|| "openpgp".to_string()),
    };
    let Some(key_opt) = &args.gpg_sign else { return Ok(()) };
    let key = match key_opt {
        Some(k) => Some(k.trim().to_string()),
        None => git(&["config", "--get", "user.signingkey"], None)
            .ok()
            .map(|v| v.trim().to_string())
            .filter(|v| !v.is_empty()),
    };
    match format.as_str() {
        "ssh" => {
            // Kunci ssh adalah berkas: --gpg-sign=<path> atau
            // user.signingkey. Tanpa keduanya tanda tangan pasti
            // gagal di tengah, jadi ditolak sebelum menulis.
            let Some(path) = key else {
                return Err("waduh, tanda tangan ssh butuh berkas kunci: pakai --gpg-sign=<path kunci ssh> atau pasang user.signingkey; belum ada yang kutulis".to_string());
            };
            let expanded = if let Some(rest) = path.strip_prefix("~/") {
                match std::env::var_os("HOME") {
                    Some(home) => Path::new(&home).join(rest),
                    None => PathBuf::from(&path),
                }
            } else {
                PathBuf::from(&path)
            };
            if !expanded.is_file() {
                return Err(format!(
                    "waduh, berkas kunci ssh '{path}' tidak ketemu, periksa path-nya; belum ada yang kutulis"
                ));
            }
        }
        "x509" => {
            let Some(key) = key else {
                return Err("waduh, tanda tangan x509 butuh kunci: pakai --gpg-sign=<keyid> atau pasang user.signingkey; belum ada yang kutulis".to_string());
            };
            let ada = Command::new("gpgsm")
                .args(["--batch", "--list-secret-keys", &key])
                .output()
                .map(|o| o.status.success() && !o.stdout.is_empty())
                .unwrap_or(false);
            if !ada {
                return Err(format!(
                    "waduh, kunci rahasia x509 '{key}' tidak ketemu lewat gpgsm, periksa keyid-nya; belum ada yang kutulis"
                ));
            }
        }
        _ => {
            // openpgp (dan format config asing diteruskan ke git
            // apa adanya seperti perilaku lama).
            if let Some(key) = key {
                if key.is_empty()
                    || key.len() > 128
                    || !key.chars().all(|c| c.is_ascii_alphanumeric() || "._@+-".contains(c))
                {
                    return Err(format!(
                        "waduh, keyid --gpg-sign '{key}' bentuknya tidak aman, pakai keyid atau sidik jari kunci gpg kamu"
                    ));
                }
                let ada = Command::new("gpg")
                    .args(["--batch", "--list-secret-keys", "--with-colons", &key])
                    .output()
                    .map(|o| o.status.success() && String::from_utf8_lossy(&o.stdout).contains("sec:"))
                    .unwrap_or(false);
                if !ada {
                    return Err(format!(
                        "waduh, kunci rahasia gpg '{key}' tidak ketemu, periksa keyid-nya atau buat kuncinya dulu; belum ada yang kutulis"
                    ));
                }
            }
        }
    }
    Ok(())
}

/// Pesan commit gabungan kustom: tidak boleh kosong
/// kecuali --allow-empty-message (izinkan_kosong,
/// kontrak kepala Aegir), dan tidak boleh memuat
/// baris mirip trailer Hiji-Source (masukan Aegir):
/// trailer asli ditempel hiji sendiri sesudah pesan,
/// jadi baris palsu di pesan user cuma bikin acuan
/// verify kabur, flag kosong tidak mengubah itu.
/// Hasilnya pesan ter-trim; kosong yang diizinkan
/// jadi string kosong persis buat JSON dan commit.
fn validasi_pesan(pesan: &str, izinkan_kosong: bool) -> Result<String, String> {
    periksa_pesan(pesan, izinkan_kosong)?;
    Ok(pesan.trim().to_string())
}

/// Pemeriksaan pesan tanpa mengubah isinya. Dengan
/// --cleanup kekosongan ditunda (tunda_kosong): pesan
/// mentah dipertahankan buat dibersihkan menurut mode,
/// dan yang jadi kosong sesudahnya ditolak
/// invalid_message oleh pemanggil kecuali
/// --allow-empty-message. Trailer palsu Hiji-Source:
/// dan karakter kontrol selain baris baru dan tab
/// tetap ditolak walau kekosongan diizinkan/ditunda.
fn periksa_pesan(pesan: &str, tunda_kosong: bool) -> Result<(), String> {
    let bersih = pesan.trim();
    if bersih.is_empty() && !tunda_kosong {
        return Err("waduh, --message kosong, kasih teks pesan commit-nya".to_string());
    }
    if bersih.chars().count() > 10_000 {
        return Err(
            "waduh, --message kepanjangan, maks 10.000 karakter".to_string(),
        );
    }
    if pesan
        .chars()
        .any(|c| c.is_control() && c != '\n' && c != '\t')
    {
        return Err(
            "waduh, --message tidak boleh berisi karakter kontrol selain baris baru dan tab"
                .to_string(),
        );
    }
    if bersih
        .lines()
        .any(|l| l.trim_start().starts_with("Hiji-Source:"))
    {
        return Err(
            "waduh, --message tidak boleh memuat baris Hiji-Source:, trailer itu ditempel hiji otomatis"
                .to_string(),
        );
    }
    Ok(())
}

/// Author commit gabungan dari --author "Nama <email>": nama dan
/// email dipisah dan dinormalkan. Ditolak sebelum menulis kalau
/// bentuknya rusak: nama kosong, email tanpa @, kurung sudut atau
/// karakter kontrol nyasar, kepanjangan. Nama unicode dan email
/// plus-addressing sah; domain tanpa titik (a@localhost) juga sah,
/// sama seperti git sendiri.
fn validasi_identitas(flag: &str, nilai: &str) -> Result<(String, String), String> {
    let bersih = nilai.trim();
    let gagal = || {
        format!("waduh, {flag} bentuknya \"Nama <email>\", mis. {flag} \"Nama Kamu <kamu@example.com>\"")
    };
    let Some((nama, sisa)) = bersih.split_once('<') else {
        return Err(gagal());
    };
    let Some(email) = sisa.strip_suffix('>') else {
        return Err(gagal());
    };
    let nama = nama.trim();
    let email = email.trim();
    if nama.is_empty()
        || nama.chars().count() > 128
        || nama.chars().any(|c| c.is_control() || matches!(c, '<' | '>'))
        || email.is_empty()
        || email.chars().count() > 254
        || email.chars().any(|c| c.is_control() || c.is_whitespace() || matches!(c, '<' | '>'))
    {
        return Err(gagal());
    }
    let mut bagian = email.split('@');
    let (Some(lokal), Some(domain), None) = (bagian.next(), bagian.next(), bagian.next()) else {
        return Err(gagal());
    };
    if lokal.is_empty()
        || domain.is_empty()
        || domain.starts_with(['.', '-'])
        || domain.ends_with(['.', '-'])
        || domain.contains("..")
        || !domain
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || matches!(c, '.' | '-' | '_'))
    {
        return Err(gagal());
    }
    Ok((nama.to_string(), email.to_string()))
}


/// Tanggal commit gabungan dari --date: ISO 8601 lengkap berzona
/// waktu (putusan Aegir). Tanpa zona hasil beda antar mesin, jadi
/// ditolak; tanggal kalender tidak ada (30 Februari) dan sebelum
/// epoch juga ditolak sebelum menulis. Kembalikan (ternormalisasi,
/// epoch detik, zona git +HHMM). Tanggal masa depan dibiarkan:
/// git mengizinkan dan bisa disengaja buat tes.
fn validasi_tanggal(tanggal: &str, flag: &str) -> Result<(String, i64, String), String> {
    let gagal = || {
        format!("waduh, {flag} bentuknya ISO 8601 berzona waktu, mis. 2026-12-27T01:01:00+07:00 atau 2026-12-26T18:01:00Z")
    };
    let t = tanggal.trim();
    let b = t.as_bytes();
    // YYYY-MM-DDTHH:MM:SS lalu Z atau +HH:MM / -HH:MM, persis.
    if b.len() != 20 && b.len() != 25 {
        return Err(gagal());
    }
    let angka = |i: usize, n: usize| -> Result<i64, String> {
        let mut v: i64 = 0;
        for k in 0..n {
            if !b[i + k].is_ascii_digit() {
                return Err(gagal());
            }
            v = v * 10 + (b[i + k] - b'0') as i64;
        }
        Ok(v)
    };
    if b[4] != b'-' || b[7] != b'-' || b[10] != b'T' || b[13] != b':' || b[16] != b':' {
        return Err(gagal());
    }
    let (tahun, bulan, hari) = (angka(0, 4)?, angka(5, 2)?, angka(8, 2)?);
    let (jam, menit, detik) = (angka(11, 2)?, angka(14, 2)?, angka(17, 2)?);
    let kabisat = tahun % 4 == 0 && (tahun % 100 != 0 || tahun % 400 == 0);
    let hari_bulan = [31, if kabisat { 29 } else { 28 }, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
    if !(1..=12).contains(&bulan)
        || hari < 1
        || hari > hari_bulan[(bulan - 1) as usize]
        || jam > 23
        || menit > 59
        || detik > 59
    {
        return Err(gagal());
    }
    let (tanda, zh, zm) = if b.len() == 20 {
        if b[19] != b'Z' {
            return Err(gagal());
        }
        (1i64, 0i64, 0i64)
    } else {
        if (b[19] != b'+' && b[19] != b'-') || b[22] != b':' {
            return Err(gagal());
        }
        (if b[19] == b'-' { -1 } else { 1 }, angka(20, 2)?, angka(23, 2)?)
    };
    if zh > 23 || zm > 59 {
        return Err(gagal());
    }
    // Hari sejak epoch, algoritma days-from-civil (Howard Hinnant).
    let y = if bulan <= 2 { tahun - 1 } else { tahun };
    let era = if y >= 0 { y } else { y - 399 } / 400;
    let yoe = y - era * 400;
    let mp = (bulan + 9) % 12;
    let doy = (153 * mp + 2) / 5 + hari - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    let hari_epoch = era * 146_097 + doe - 719_468;
    let epoch = hari_epoch * 86_400 + jam * 3600 + menit * 60 + detik
        - tanda * (zh * 3600 + zm * 60);
    if epoch < 0 {
        return Err(format!("waduh, {flag} sebelum 1970-01-01T00:00:00Z tidak diterima, timestamp negatif tidak aman lintas alat"));
    }
    let zona = format!("{}{:02}{:02}", if tanda < 0 { "-" } else { "+" }, zh, zm);
    let normal = format!(
        "{:04}-{:02}-{:02}T{:02}:{:02}:{:02}{}{:02}:{:02}",
        tahun, bulan, hari, jam, menit, detik,
        if tanda < 0 { "-" } else { "+" }, zh, zm
    );
    Ok((normal, epoch, zona))
}

/// Trailer kustom commit gabungan dari --trailer kunci=nilai
/// berulang (kontrak kepala Aegir + core Loki/Gefjun). Urutan dan
/// kunci dobel dipertahankan (Co-authored-by memang lazim berulang),
/// tapi namespace Hiji- kapitalisasi apa pun dicadangkan buat
/// trailer internal, termasuk Hiji-Source palsu. Kunci: huruf awal,
/// lalu huruf/angka/strip, maks 64 karakter. Nilai: tidak kosong,
/// tanpa newline/karakter kontrol, tidak diawali spasi, maks 512
/// karakter, boleh berisi sama-dengan. Maks 16 trailer dan total
/// panjang semua nilai flag maks 4096 karakter. Semua pelanggaran
/// ditolak sebelum apa pun ditulis; pesan error tidak menggemakan
/// masukan user supaya karakter kontrol tidak ikut bocor ke output.
fn validasi_trailer(mentah: &[String]) -> Result<Vec<(String, String)>, String> {
    if mentah.len() > 16 {
        return Err("waduh, --trailer maks 16 trailer".to_string());
    }
    if mentah.iter().map(|t| t.chars().count()).sum::<usize>() > 4096 {
        return Err(
            "waduh, total semua --trailer kepanjangan, maks 4096 karakter".to_string(),
        );
    }
    let mut hasil = Vec::with_capacity(mentah.len());
    for t in mentah {
        let Some((kunci, nilai)) = t.split_once('=') else {
            return Err(
                "waduh, --trailer bentuknya kunci=nilai, mis. --trailer \"Rilis=0.12.0\""
                    .to_string(),
            );
        };
        if kunci.eq_ignore_ascii_case("co-authored-by") {
            return Err(
                "waduh, trailer Co-authored-by pakai --co-author \"Nama <email>\" supaya identitasnya tervalidasi"
                    .to_string(),
            );
        }
        if kunci.to_ascii_lowercase().starts_with("hiji-") {
            return Err(
                "waduh, kunci --trailer berawalan Hiji- dicadangkan buat trailer internal hiji"
                    .to_string(),
            );
        }
        let mut karakter = kunci.chars();
        let kunci_sah = kunci.chars().count() <= 64
            && karakter.next().is_some_and(|c| c.is_ascii_alphabetic())
            && karakter.all(|c| c.is_ascii_alphanumeric() || c == '-');
        if !kunci_sah {
            return Err(
                "waduh, kunci --trailer harus diawali huruf, lalu huruf/angka/strip saja, maks 64 karakter"
                    .to_string(),
            );
        }
        if nilai.is_empty()
            || nilai.chars().count() > 512
            || nilai.starts_with(' ')
            || nilai.chars().any(|c| c.is_control())
        {
            return Err(
                "waduh, nilai --trailer tidak boleh kosong, diawali spasi, atau berisi newline/karakter kontrol, maks 512 karakter"
                    .to_string(),
            );
        }
        hasil.push((kunci.to_string(), nilai.to_string()));
    }
    Ok(hasil)
}

/// Identitas author yang berlaku buat --signoff telanjang
/// (run 29 Des 17.01, Hephaestus/Nuwa): sepasang utuh per
/// tingkat, tidak dicampur per field supaya nama satu orang
/// tidak berpasangan dengan email orang lain. Urutan: flag
/// --author, environment GIT_AUTHOR_NAME+EMAIL, --config
/// user.name+user.email run ini, lalu config git yang
/// berlaku user.name+user.email. Tingkat yang sebagian
/// terisi gagal menyebut field yang kurang dan tidak turun
/// ke tingkat bawahnya, termasuk --config yang cuma memasok
/// satu dari pasangan. --committer dan identitas bawaan
/// hiji@localhost tidak menentukan: signoff pernyataan
/// orang yang menggabungkan, bukan alatnya.
/// Ok(None) = tidak ada identitas sama sekali.
fn identitas_berlaku(
    author: Option<&str>,
    env_nama: Option<String>,
    env_email: Option<String>,
    config_flag: (Option<String>, Option<String>),
    config: impl Fn(&str) -> Option<String>,
) -> Result<Option<String>, String> {
    if let Some(a) = author {
        let (nama, email) = validasi_identitas("--author", a)?;
        return Ok(Some(format!("{nama} <{email}>")));
    }
    let pasangan = |nama: Option<String>,
                    email: Option<String>,
                    label_nama: &str,
                    label_email: &str|
     -> Result<Option<String>, String> {
        let nama = nama.filter(|v| !v.trim().is_empty());
        let email = email.filter(|v| !v.trim().is_empty());
        match (nama, email) {
            (Some(n), Some(e)) => {
                let (n, e) = validasi_identitas("--signoff", &format!("{n} <{e}>"))?;
                Ok(Some(format!("{n} <{e}>")))
            }
            (Some(_), None) => Err(format!(
                "waduh, identitas --signoff sebagian: {label_email} belum diatur, lengkapi pasangan {label_nama} dan {label_email} atau pakai --signoff=\"Nama <email>\""
            )),
            (None, Some(_)) => Err(format!(
                "waduh, identitas --signoff sebagian: {label_nama} belum diatur, lengkapi pasangan {label_nama} dan {label_email} atau pakai --signoff=\"Nama <email>\""
            )),
            (None, None) => Ok(None),
        }
    };
    if env_nama.is_some() || env_email.is_some() {
        return pasangan(
            env_nama,
            env_email,
            "GIT_COMMITTER_NAME",
            "GIT_COMMITTER_EMAIL",
        );
    }
    if config_flag.0.is_some() || config_flag.1.is_some() {
        return pasangan(
            config_flag.0,
            config_flag.1,
            "--config user.name",
            "--config user.email",
        );
    }
    pasangan(
        config("user.name"),
        config("user.email"),
        "git config user.name",
        "git config user.email",
    )
}

/// Baca satu nilai config git; None kalau tidak terpasang.
fn config_git(kunci: &str) -> Option<String> {
    let out = Command::new("git")
        .args(["config", "--get", kunci])
        .output()
        .ok()?;
    if !out.status.success() {
        return None;
    }
    let nilai = String::from_utf8_lossy(&out.stdout).trim().to_string();
    if nilai.is_empty() { None } else { Some(nilai) }
}

/// Baris Signed-off-by commit gabungan dari --signoff berulang
/// (kontrak kepala Aegir, kode galat run 29 Des 17.01
/// Persephone): format sama seperti author/committer, maks 16
/// signoff dan 256 karakter per signoff, nama mengandung
/// Hiji-Source: ditolak supaya trailer internal tidak bisa
/// dipalsukan, duplikat persis jadi satu baris urutan pertama
/// dipertahankan. Semua pelanggaran ditolak sebelum menulis.
/// Galatnya membawa kode: identitas hilang/rusak berkode
/// invalid_signoff_identity sejajar invalid_author/
/// invalid_committer, batas jumlah/panjang invalid_signoff.
fn validasi_signoff(
    mentah: &[Option<String>],
    identitas_berlaku: Option<&str>,
) -> Result<Vec<String>, (&'static str, String)> {
    if mentah.len() > 16 {
        return Err(("invalid_signoff", "waduh, --signoff maks 16 signoff".to_string()));
    }
    let mut hasil: Vec<String> = Vec::new();
    for t in mentah {
        let t = match t {
            Some(t) => t.as_str(),
            None => identitas_berlaku.ok_or((
                "invalid_signoff_identity",
                "waduh, --signoff tanpa nilai butuh identitas author yang berlaku: atur --author, GIT_AUTHOR_NAME dan GIT_AUTHOR_EMAIL, --config user.name dan user.email, atau git config user.name dan user.email; atau pakai --signoff=\"Nama <email>\"".to_string(),
            ))?,
        };
        if t.chars().count() > 256 {
            return Err(("invalid_signoff", "waduh, --signoff maks 256 karakter per signoff".to_string()));
        }
        let (nama, email) = validasi_identitas("--signoff", t)
            .map_err(|e| ("invalid_signoff_identity", e))?;
        if nama.to_ascii_lowercase().contains("hiji-source:") {
            return Err((
                "invalid_signoff_identity",
                "waduh, nama --signoff tidak boleh mengandung Hiji-Source:, trailer itu ditempel hiji otomatis"
                    .to_string(),
            ));
        }
        let baris = format!("{nama} <{email}>");
        if !hasil.contains(&baris) {
            hasil.push(baris);
        }
    }
    Ok(hasil)
}

/// Buang trailer kustom manual yang persis sama dengan baris
/// --signoff (run 29 Des 17.01, Ares): kunci Signed-off-by
/// kapitalisasi apa pun dan nilai yang sama sesudah spasi
/// dinormalkan adalah duplikat, disisakan baris --signoff di
/// akhir blok trailer, perintah tidak ditolak. Nama sama
/// email beda adalah penandatangan lain, keduanya
/// dipertahankan. Tanpa --signoff trailer manual utuh persis
/// perilaku lama.
fn buang_duplikat_signoff_manual(
    trailers: Vec<(String, String)>,
    signoffs: &[String],
) -> Vec<(String, String)> {
    if signoffs.is_empty() {
        return trailers;
    }
    trailers
        .into_iter()
        .filter(|(kunci, nilai)| {
            !(kunci.eq_ignore_ascii_case("signed-off-by")
                && signoffs
                    .iter()
                    .any(|s| s == &nilai.split_whitespace().collect::<Vec<_>>().join(" ")))
        })
        .collect()
}

/// Field "signoffs" buat JSON dry-run dan gabung: urutan sama
/// seperti flag sesudah dedupe, [] tanpa flag (kontrak Aegir).
fn signoffs_json(signoffs: &[String]) -> String {
    let isi: Vec<String> = signoffs.iter().map(|v| json_str(v)).collect();
    format!("[{}]", isi.join(","))
}

/// Field "signoff" buat JSON dry-run dan gabung (run 29 Des
/// 17.01, Ran): baris trailer persis seperti yang masuk
/// commit, "Signed-off-by: Nama <email>", beberapa signoff
/// digabung baris baru dalam satu string; null tanpa flag.
/// Field "signoffs" lama dipertahankan apa adanya.
fn signoff_json(signoffs: &[String]) -> String {
    if signoffs.is_empty() {
        "null".to_string()
    } else {
        json_str(
            &signoffs
                .iter()
                .map(|v| format!("Signed-off-by: {v}"))
                .collect::<Vec<_>>()
                .join("\n"),
        )
    }
}

/// Baris Co-authored-by dari --co-author berulang (kontrak
/// Zeus/Aegir): format identitas sama author, maks 16 sesudah
/// dedupe dan 256 karakter per nilai, nama mengandung
/// Hiji-Source: ditolak, duplikat persis jadi satu urutan
/// pertama dipertahankan. Semua ditolak sebelum menulis.
fn validasi_co_author(mentah: &[String]) -> Result<Vec<String>, String> {
    let mut hasil: Vec<String> = Vec::new();
    for t in mentah {
        if t.chars().count() > 256 {
            return Err("waduh, --co-author maks 256 karakter per co-author".to_string());
        }
        let (nama, email) = validasi_identitas("--co-author", t)?;
        if nama.to_ascii_lowercase().contains("hiji-source:") {
            return Err(
                "waduh, nama --co-author tidak boleh mengandung Hiji-Source:, trailer itu ditempel hiji otomatis"
                    .to_string(),
            );
        }
        let baris = format!("{nama} <{email}>");
        if !hasil.contains(&baris) {
            hasil.push(baris);
        }
    }
    if hasil.len() > 16 {
        return Err("waduh, --co-author maks 16 co-author".to_string());
    }
    Ok(hasil)
}

/// Field "co_authors" JSON dry-run dan gabung: array string
/// sesudah dedupe, [] tanpa flag (kontrak Aegir/Jord).
fn co_authors_json(co_authors: &[String]) -> String {
    let isi: Vec<String> = co_authors.iter().map(|v| json_str(v)).collect();
    format!("[{}]", isi.join(","))
}

/// Catatan git notes commit gabungan dari --note
/// berulang (kontrak kepala Aegir 28 Des 06.01):
/// urutan flag dipertahankan, tiap note satu baris
/// jadi paragraf terpisah di satu git note.
/// Maks 16 note, tiap maks 2000 karakter, total
/// maks 8000 karakter, duplikat persis dilipat
/// jadi satu paragraf urutan pertama (batas 16
/// dan total dihitung sesudah dedupe, pola
/// --co-author). Kosong/spasi saja ditolak,
/// karakter kontrol termasuk baris baru dan tab
/// ditolak (satu --note selalu satu baris, jadi
/// paragrafnya tidak bisa diselundupkan), dan
/// note diawali Hiji-Source: (variasi huruf dan
/// spasi awal juga) ditolak supaya tidak menyamar
/// jadi catatan sumber. Semua pelanggaran ditolak
/// sebelum apa pun diperiksa/ditulis; pesan error
/// tidak menggemakan masukan user.
fn validasi_note(mentah: &[String]) -> Result<Vec<String>, String> {
    for t in mentah {
        if t.chars().count() > 2000 {
            return Err("waduh, --note maks 2000 karakter per note".to_string());
        }
        if t.trim().is_empty() {
            return Err("waduh, --note tidak boleh kosong atau spasi saja".to_string());
        }
        if t.chars().any(|c| c.is_control()) {
            return Err(
                "waduh, --note satu baris saja: tanpa karakter kontrol, baris baru, atau tab; paragraf berikutnya pakai --note lagi"
                    .to_string(),
            );
        }
        if t.trim_start().to_ascii_lowercase().starts_with("hiji-source:") {
            return Err(
                "waduh, --note tidak boleh diawali Hiji-Source:, trailer itu ditempel hiji otomatis di pesan commit"
                    .to_string(),
            );
        }
    }
    // Duplikat persis dilipat jadi satu paragraf,
    // urutan pertama dipertahankan (masukan core
    // Artemis/Mani/Tefnut, pola --co-author):
    // batas 16 note dan total 8000 karakter
    // dihitung sesudah dedupe, yang benar-benar
    // menempel di git note.
    let mut hasil: Vec<String> = Vec::new();
    for t in mentah {
        if !hasil.contains(t) {
            hasil.push(t.clone());
        }
    }
    if hasil.len() > 16 {
        return Err("waduh, --note maks 16 note".to_string());
    }
    if hasil.iter().map(|t| t.chars().count()).sum::<usize>() > 8000 {
        return Err("waduh, total semua --note kepanjangan, maks 8000 karakter".to_string());
    }
    Ok(hasil)
}

/// Field "notes" JSON dry-run dan gabung: array teks
/// sesuai urutan flag, [] tanpa flag, sejajar
/// trailers/signoffs/co_authors.
fn notes_json(notes: &[String]) -> String {
    let isi: Vec<String> = notes.iter().map(|v| json_str(v)).collect();
    format!("[{}]", isi.join(","))
}

/// Pesan reflog commit gabungan dari
/// --reflog-message (kontrak kepala Aegir/Ra + core
/// Artemis/Ran/Tefnut 28 Des 14.01): satu baris,
/// tepi teks dipangkas dan nilai terpangkas yang
/// dipakai/ditampilkan. Kosong/spasi saja, karakter
/// kontrol apa pun di teks mentah (termasuk baris
/// baru, CR, dan tab, jadi satu pesan selalu satu
/// baris reflog), dan lebih dari 1024 karakter
/// sesudah pemangkasan ditolak sebelum apa pun
/// diperiksa/ditulis. Pesan error tidak menggemakan
/// masukan user supaya karakter kontrol tidak ikut
/// bocor ke output.
fn validasi_reflog_message(teks: &str) -> Result<String, String> {
    if teks.chars().any(|c| c.is_control()) {
        return Err(
            "waduh, --reflog-message satu baris saja: tanpa karakter kontrol, baris baru, CR, atau tab"
                .to_string(),
        );
    }
    let terpangkas = teks.trim();
    if terpangkas.is_empty() {
        return Err("waduh, --reflog-message tidak boleh kosong atau spasi saja".to_string());
    }
    if terpangkas.chars().count() > 1024 {
        return Err("waduh, --reflog-message maks 1024 karakter".to_string());
    }
    Ok(terpangkas.to_string())
}

/// Field "reflog_message" JSON dry-run dan gabung:
/// teks terpangkas, null tanpa flag, sama di
/// keduanya (preseden description).
fn reflog_message_json(args: &Args) -> String {
    args.reflog_message
        .as_deref()
        .map(json_str)
        .unwrap_or_else(|| "null".to_string())
}

/// Field "bundle" buat JSON dry-run dan gabung:
/// path persis argumen, null tanpa flag (preseden
/// message/author). Verify selalu null: bundle
/// tidak dicatat di riwayat (Mani).
/// Field from JSON gabung/dry-run: folder --from
/// persis seperti diberikan, null tanpa flag.
fn from_json(args: &Args) -> String {
    args.from
        .as_deref()
        .map(json_str)
        .unwrap_or_else(|| "null".to_string())
}

fn bundle_json(args: &Args) -> String {
    args.bundle
        .as_deref()
        .map(json_str)
        .unwrap_or_else(|| "null".to_string())
}

/// Tujuan --bundle yang sah (Ran/Chandra): belum
/// ada (termasuk symlink putus), parent folder
/// ada, tidak di dalam output/git-dir terpisah/
/// folder --template, tidak di dalam sumber
/// lokal. Semua dicek sebelum menulis apa pun.
/// Di dalam template ditolak (run 28 Des 23.01):
/// bundle ditulis sebelum template disalin, jadi
/// berkas bundle di dalam template akan ikut
/// tersalin ke direktori git hasil.
fn validasi_bundle(args: &Args) -> Result<(), String> {
    let Some(teks) = &args.bundle else { return Ok(()) };
    if teks.trim().is_empty() || teks.chars().any(|c| c.is_control()) {
        return Err("waduh, --bundle butuh path berkas bundle, mis. --bundle hasil.bundle".to_string());
    }
    let tujuan = Path::new(teks);
    if fs::symlink_metadata(tujuan).is_ok() {
        return Err(format!(
            "waduh, berkas bundle {teks} sudah ada, pilih nama lain, tidak ada yang kuubah"
        ));
    }
    let parent = tujuan.parent().filter(|p| !p.as_os_str().is_empty());
    if let Some(parent) = parent {
        if !parent.is_dir() {
            return Err(format!(
                "waduh, folder tujuan bundle {} tidak ada, buat dulu atau pilih path lain",
                parent.display()
            ));
        }
    }
    // Guard memakai path absolut hasil resolusi
    // cwd awal (bundle_abs/output_abs/dst), jadi
    // ejaan ../ atau symlink induk tidak bisa
    // menyelipkan bundle ke folder terlarang.
    // Cek sudah-ada/symlink di atas tetap bentuk
    // mentah: symlink putus di cwd harus tertolak
    // sebagai sudah ada, bukan diikuti ke targetnya.
    let tujuan_abs = args
        .bundle_abs
        .clone()
        .expect("bundle_abs terisi bareng bundle");
    let di_dalam = |akar_abs: &Path| {
        tujuan_abs == akar_abs || tujuan_abs.starts_with(akar_abs)
    };
    if di_dalam(&args.output_abs) {
        return Err("waduh, berkas bundle tidak boleh di dalam folder output, pilih path di luar output".to_string());
    }
    if let Some(git_dir_abs) = &args.separate_git_dir_abs {
        if di_dalam(git_dir_abs) {
            return Err("waduh, berkas bundle tidak boleh di dalam git-dir terpisah, pilih path lain".to_string());
        }
    }
    if let Some(template_abs) = &args.template_abs {
        if di_dalam(template_abs) {
            return Err("waduh, berkas bundle tidak boleh di dalam folder --template, pilih path di luar template".to_string());
        }
    }
    for src in &args.sources {
        let repo = normalkan_repo(&src.repo);
        if sumber_lokal(&repo) && di_dalam(&path_absolut(Path::new(&repo))) {
            return Err(format!(
                "waduh, berkas bundle tidak boleh di dalam sumber lokal '{}', pilih path di luar sumber",
                src.repo
            ));
        }
    }
    Ok(())
}

/// Field "archive" buat JSON dry-run dan gabung:
/// path persis argumen sebagai string, null tanpa
/// flag (Bestla disederhanakan dari objek status
/// jadi string/null sejajar bundle). Verify juga
/// null: arsip tidak dicatat di riwayat dan flag
/// ini ditolak bareng --verify.
fn archive_json(args: &Args) -> String {
    args.archive
        .as_deref()
        .map(json_str)
        .unwrap_or_else(|| "null".to_string())
}

/// Path pendamping --archive-sha256 persis
/// turunan path arsip yang diberikan: path arsip
/// apa adanya ditambah ".sha256". None tanpa
/// flag atau tanpa --archive (bentuk itu ditolak
/// invalid_archive_sha256 sebelum menulis).
fn archive_sha256_path(args: &Args) -> Option<String> {
    if !args.archive_sha256 {
        return None;
    }
    args.archive.as_deref().map(|a| format!("{a}.sha256"))
}

/// Path absolut pendamping dari archive_abs,
/// akhiran ".sha256" ditempel ke nama berkasnya
/// (bukan mengganti ekstensi).
fn archive_sha256_abs(args: &Args) -> Option<PathBuf> {
    if !args.archive_sha256 {
        return None;
    }
    args.archive_abs.as_ref().map(|abs| {
        let mut nama = abs.as_os_str().to_os_string();
        nama.push(".sha256");
        PathBuf::from(nama)
    })
}

/// Field "archive_sha256" buat JSON gabung,
/// dry-run, dan verify: path pendamping persis
/// turunan path arsip yang diberikan, null tanpa
/// flag, dan verify selalu null karena flag ini
/// ditolak bareng --verify (sejak 0.74.0).
fn archive_sha256_json(args: &Args) -> String {
    if args.verify {
        return "null".to_string();
    }
    archive_sha256_path(args)
        .as_deref()
        .map(json_str)
        .unwrap_or_else(|| "null".to_string())
}

/// Buang arsip buatan run ini beserta pendamping
/// sha256-nya bila flagnya diberikan: kegagalan
/// akhir sesudah arsip jadi (bundle, template,
/// description) tidak meninggalkan pasangan
/// setengah jadi yang bisa disangka berhasil.
fn buang_archive_dan_pendamping(args: &Args) {
    if let Some(archive_abs) = &args.archive_abs {
        let _ = fs::remove_file(archive_abs);
    }
    if let Some(pendamping_abs) = archive_sha256_abs(args) {
        let _ = fs::remove_file(pendamping_abs);
    }
}

/// Hitungan --stat satu kelompok berkas
/// (total atau satu folder sumber).
#[derive(Default, Clone, Copy)]
struct HitunganStat {
    files: u64,
    insertions: u64,
    deletions: u64,
    binary_files: u64,
}

/// Urai keluaran git diff --numstat -z lawan
/// pohon kosong: tiap entri
/// "<tambah>\t<hapus>\t<path>\0", biner
/// "-\t-\t<path>". Path diatribusikan ke
/// folder sumber terpanjang yang jadi awalan
/// "folder/"-nya; berkas di luar semua folder
/// (tidak terjadi pada pohon gabungan hiji)
/// tetap masuk total saja. Murni, dites unit.
fn urai_numstat_stat(
    data: &[u8],
    nama: &[String],
) -> (HitunganStat, Vec<HitunganStat>) {
    let mut total = HitunganStat::default();
    let mut per: Vec<HitunganStat> = nama.iter().map(|_| HitunganStat::default()).collect();
    for entri in data.split(|b| *b == 0) {
        if entri.is_empty() {
            continue;
        }
        let mut bagian = entri.splitn(3, |b| *b == b'\t');
        let (Some(tambah), Some(hapus), Some(path)) =
            (bagian.next(), bagian.next(), bagian.next())
        else {
            continue;
        };
        let biner = tambah == b"-" || hapus == b"-";
        let angka = |b: &[u8]| -> u64 {
            std::str::from_utf8(b)
                .ok()
                .and_then(|t| t.trim().parse::<u64>().ok())
                .unwrap_or(0)
        };
        let (ins, del) = if biner { (0, 0) } else { (angka(tambah), angka(hapus)) };
        let tambah_ke = |h: &mut HitunganStat| {
            h.files = h.files.saturating_add(1);
            h.insertions = h.insertions.saturating_add(ins);
            h.deletions = h.deletions.saturating_add(del);
            if biner {
                h.binary_files = h.binary_files.saturating_add(1);
            }
        };
        tambah_ke(&mut total);
        let path_teks = String::from_utf8_lossy(path);
        let mut terbaik: Option<usize> = None;
        for (i, folder) in nama.iter().enumerate() {
            if path_teks
                .strip_prefix(folder.as_str())
                .is_some_and(|sisa| sisa.starts_with('/'))
                && terbaik.is_none_or(|j| folder.len() > nama[j].len())
            {
                terbaik = Some(i);
            }
        }
        if let Some(i) = terbaik {
            tambah_ke(&mut per[i]);
        }
    }
    (total, per)
}

/// Hitung --stat dari pohon commit gabungan
/// lawan pohon kosong (Mani), pengaturan git
/// dipaku (Varuna): autocrlf/eol/algoritma
/// diff tetap, --no-renames --no-ext-diff
/// --no-textconv, driver eksternal tidak
/// diteruskan, config sistem/global dan
/// atribut global diabaikan. Pohon kosong
/// dibuat git mktree di repo hasil (objek
/// pohon kosong standar formatnya).
fn hitung_stat(
    output: &Path,
    commit: &str,
    nama: &[String],
) -> Result<(HitunganStat, Vec<HitunganStat>), String> {
    let kosong = git_bytes(&["mktree"], Some(output), Some(b""))?;
    let kosong = String::from_utf8_lossy(&kosong).trim().to_string();
    let mut cmd = Command::new("git");
    cmd.args([
        "-c", "core.autocrlf=false",
        "-c", "core.eol=lf",
        "-c", "diff.algorithm=myers",
        "-c", "diff.indentHeuristic=false",
        "-c", "core.attributesFile=",
        "diff", "--numstat", "-z", "--no-renames",
        "--no-ext-diff", "--no-textconv",
        &kosong, commit,
    ]);
    cmd.current_dir(output);
    cmd.env("GIT_NO_REPLACE_OBJECTS", "1");
    cmd.env("GIT_CONFIG_NOSYSTEM", "1");
    cmd.env("GIT_ATTR_NOSYSTEM", "1");
    cmd.env_remove("GIT_EXTERNAL_DIFF");
    // Config global mesin tidak boleh mengubah
    // angka: arahkan ke berkas kosong sekali
    // pakai di folder temp sistem.
    let config_kosong = env::temp_dir().join(format!(
        "hiji-stat-config-kosong-{}",
        std::process::id()
    ));
    let _ = fs::write(&config_kosong, b"");
    cmd.env("GIT_CONFIG_GLOBAL", &config_kosong);
    let hasil = cmd
        .output()
        .map_err(|e| format!("waduh, git tidak bisa dijalankan: {e}"));
    let _ = fs::remove_file(&config_kosong);
    let out = hasil?;
    if !out.status.success() {
        return Err(String::from_utf8_lossy(&out.stderr).trim().to_string());
    }
    Ok(urai_numstat_stat(&out.stdout, nama))
}

fn hitungan_stat_json(h: &HitunganStat) -> String {
    format!(
        "{{\"files\":{},\"insertions\":{},\"deletions\":{},\"binary_files\":{}}}",
        h.files, h.insertions, h.deletions, h.binary_files
    )
}

/// Field "stat" JSON gabung/verify: null tanpa
/// --stat; objek basis pohon kosong dengan
/// flag, bentuk sama di kedua mode (Heimdall/
/// Sol), menyebut commit pohonnya dan asal
/// labelnya (Bestla: verified_merge bila
/// trailer + parent membuktikan commit
/// gabungan, head_unproven hasil lama tanpa
/// trailer, trailer_unproven trailer ada tapi
/// parent tidak cocok, merge_commit mode
/// gabung). Bentuk objek dipertahankan bila
/// hitungan gagal: total null, per_source
/// kosong, warnings memuat kodenya
/// (stat_failed_after_merge sesudah gabung,
/// stat_failed di verify), tanpa angka
/// sebagian (varuna: sebagian gagal =
/// seluruh stat gagal); kegagalannya sendiri
/// dilaporkan pemanggil di failures + exit 1,
/// bukan peringatan saja (run 29 Des 20.01).
fn stat_json(
    args: &Args,
    nama: &[String],
    hasil: Option<&Result<(HitunganStat, Vec<HitunganStat>), String>>,
    pohon: Option<(&str, &str)>,
    kode_gagal: &str,
) -> String {
    if !args.stat {
        return "null".to_string();
    }
    let (tree_commit, tree_source) = match pohon {
        Some((commit, sumber)) => (json_str(commit), json_str(sumber)),
        None => ("null".to_string(), "null".to_string()),
    };
    match hasil {
        Some(Ok((total, per))) => {
            let per_json: Vec<String> = nama
                .iter()
                .zip(per.iter())
                .map(|(folder, h)| {
                    format!(
                        "{{\"folder\":{},\"files\":{},\"insertions\":{},\"deletions\":{},\"binary_files\":{}}}",
                        json_str(folder),
                        h.files, h.insertions, h.deletions, h.binary_files
                    )
                })
                .collect();
            format!(
                "{{\"basis\":\"empty_tree\",\"tree_commit\":{},\"tree_source\":{},\"total\":{},\"per_source\":[{}],\"warnings\":[]}}",
                tree_commit,
                tree_source,
                hitungan_stat_json(total),
                per_json.join(",")
            )
        }
        _ => format!(
            "{{\"basis\":\"empty_tree\",\"tree_commit\":{},\"tree_source\":{},\"total\":null,\"per_source\":[],\"warnings\":[{}]}}",
            tree_commit,
            tree_source,
            json_str(kode_gagal)
        ),
    }
}

/// Baris teks --stat; kosong tanpa flag supaya
/// ringkasan lama persis. Label menyebut basis
/// empty_tree dan commit pohonnya persis
/// (Loki/Bestla/Sekhmet: ringkasan ukuran
/// pohon, bukan bukti asal/kelengkapan).
fn stat_baris_teks(
    args: &Args,
    nama: &[String],
    hasil: Option<&Result<(HitunganStat, Vec<HitunganStat>), String>>,
    label_pohon: &str,
    teks_gagal: &str,
) -> String {
    if !args.stat {
        return String::new();
    }
    match hasil {
        Some(Ok((total, per))) => {
            let mut s = format!(
                "\n- stat: {} berkas, +{}/-{} baris, {} biner (basis empty_tree, isi {label_pohon} lawan pohon kosong, bukan perubahan lawan sumber mana pun dan bukan bukti asal atau kelengkapan gabungan; biner dihitung berkas tanpa baris)",
                total.files, total.insertions, total.deletions, total.binary_files
            );
            for (folder, h) in nama.iter().zip(per.iter()) {
                s.push_str(&format!(
                    "\n  stat: {folder}/ {} berkas, +{}/-{} baris, {} biner",
                    h.files, h.insertions, h.deletions, h.binary_files
                ));
            }
            s
        }
        _ => format!("\n- stat: tidak tersedia ({teks_gagal})"),
    }
}

/// --stat diminta eksplisit tapi gagal
/// dihitung: kegagalan berkode exit 1, bukan
/// peringatan (kratos). Tanpa flag hasil None
/// dan tidak pernah gagal; --dry-run tidak
/// sampai sini, stat-nya null rencana saja
/// (nanna); pohon kosong Ok nol sah (mani).
fn stat_gagal(
    hasil: &Option<Result<(HitunganStat, Vec<HitunganStat>), String>>,
) -> bool {
    matches!(hasil, Some(Err(_)))
}

/// Awalan folder final di dalam arsip (Artemis):
/// --archive-prefix kosong berarti tanpa awalan,
/// awalan kustom yang sudah dinormalkan
/// validasi_archive_prefix dipakai apa adanya,
/// dan tanpa flag nama folder output + '/'.
/// Nama folder diambil dari output_abs hasil
/// resolusi cwd awal, jadi output "." atau
/// "a/../hasil" tetap menyebut folder hasil
/// sebenarnya.
fn archive_prefix_efektif(args: &Args) -> String {
    match &args.archive_prefix {
        Some(prefix) => prefix.clone(),
        None => {
            let nama = args
                .output_abs
                .file_name()
                .map(|n| n.to_string_lossy().to_string())
                .filter(|n| !n.is_empty())
                .unwrap_or_else(|| "merged".to_string());
            format!("{nama}/")
        }
    }
}

/// Awalan --archive-prefix yang sah (Artemis):
/// kosong berarti tanpa awalan; selain itu
/// segmen folder relatif biasa dan hasilnya
/// dinormalkan berakhir tepat satu '/'.
/// Absolut (termasuk bentuk drive Windows),
/// segmen .. atau ., segmen kosong, backslash,
/// karakter kontrol termasuk baris baru, dan
/// awalan .git ditolak; path berbahaya tidak
/// diam-diam dibersihkan jadi path lain.
fn validasi_archive_prefix(teks: &str) -> Result<String, String> {
    let rusak = || {
        "waduh, --archive-prefix butuh awalan folder relatif biasa, mis. --archive-prefix rilis/v1, atau --archive-prefix= buat tanpa awalan; awalan absolut, .., ., segmen kosong, backslash, karakter kontrol, dan .git tidak boleh"
            .to_string()
    };
    if teks.is_empty() {
        return Ok(String::new());
    }
    if teks.chars().any(|c| c.is_control())
        || teks.contains('\\')
        || teks.starts_with('/')
    {
        return Err(rusak());
    }
    let byte = teks.as_bytes();
    if byte.len() >= 2 && byte[0].is_ascii_alphabetic() && byte[1] == b':' {
        return Err(rusak());
    }
    // Satu '/' di akhir adalah bentuk normal,
    // bukan segmen kosong; dua '/' di akhir
    // menyisakan segmen kosong dan ditolak.
    let inti = teks.strip_suffix('/').unwrap_or(teks);
    if inti.is_empty() {
        return Err(rusak());
    }
    let segmen: Vec<&str> = inti.split('/').collect();
    if segmen
        .iter()
        .any(|seg| seg.is_empty() || *seg == "." || *seg == "..")
        || segmen.first() == Some(&".git")
    {
        return Err(rusak());
    }
    Ok(format!("{inti}/"))
}

/// Format arsip dari akhiran nama berkas
/// (Kratos/Persephone/Thoth run 14.01,
/// Hephaestus/Artemis run 15.01, Kratos/Wukong/
/// Isis run 16.01, Hephaestus/Poseidon/Loki/
/// Ran/Jord/Sol/Mani/Fuxi/Sekhmet/Izanagi/Nuwa
/// run 21.01, Kratos/Thoth/Ares/Wukong/Nanna/
/// Gna/Set/Bestla/Tefnut/Chandra/Varuna/Osiris
/// run 22.01, .tar.bz2 run 30 Des 00.01,
/// .tar.lz4 run 30 Des 01.01, .tar.br run
/// 30 Des 02.01, .tar.lzma run 30 Des 03.01,
/// .tar.7z run 30 Des 04.01, .tar.zpaq run
/// 30 Des 05.01, .tar.rz run 30 Des 06.01,
/// .tar.lzo run 30 Des 07.01, .tar.lz run
/// 30 Des 08.01, tim
/// Zeus+Aegir+Ra):
/// dua puluh satu akhiran .tar, .tar.gz, .tgz, .zip,
/// .tar.xz, .tar.zst, .tar.bz2, .tar.lz4,
/// .tar.br, .tar.lzma, .tar.7z, .tar.zpaq,
/// .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2,
/// .tzst, .tlz, .tbz dengan nama
/// dasar tidak kosong, dicocokkan dari yang
/// terpanjang dan tidak peka huruf besar/kecil
/// ASCII saja (Varuna): .ZIP = zip, .Tar.Gz =
/// tar.gz, .TGZ = tgz, .tar.XZ = tar.xz,
/// .tar.ZST = tar.zst, .tar.BZ2 = tar.bz2,
/// .tar.LZ4 = tar.lz4, .tar.BR = tar.br,
/// .tar.LZMA = tar.lzma, .tar.7Z = tar.7z,
/// .tar.ZPAQ = tar.zpaq, .tar.RZ = tar.rz,
/// .tar.LZO = tar.lzo, .tar.LZ = tar.lz,
/// .TXZ = tar.xz, .TBZ2 = tar.bz2,
/// .TZST = tar.zst, .TLZ = tar.lzma,
/// .TBZ = tar.bz2;
/// aksara mirip Unicode
/// tidak ikut dilipat. Hanya pencocokan
/// akhirannya yang dinormalkan; nama berkas,
/// path JSON, dan ringkasan tetap persis
/// seperti diberikan, label format kanonis
/// huruf kecil, dan tidak ada field format
/// JSON baru (Set/Gna). .txz alias pendek
/// tar.xz, .tbz2 dan .tbz alias pendek
/// tar.bz2 yang sama, dan .tzst alias
/// pendek tar.zst yang sama
/// persis (run 30 Des 09.01 + 10.01 + 11.01,
/// preseden .tgz alias tar.gz): format
/// kanonisnya tar.xz/tar.bz2/tar.zst, jadi label,
/// format git, dan pipa kompresornya persis
/// jalur akhiran panjangnya. .tgz alias pendek
/// tar+gzip yang sama persis, diteruskan ke
/// git archive apa adanya supaya git tanpa
/// dukungan tgz gagal
/// archive_format_unsupported dan tidak jatuh
/// ke tar polos (Wukong/Ares). Akhiran
/// bertumpuk yang membingungkan ditolak apa
/// adanya dalam kapitalisasi apa pun, tidak
/// ditebak dari akhiran terakhirnya:
/// .tar.tgz, .tgz.zip, .tar.gz.zip,
/// .tar.gz.tgz, .tar.xz.zip, .tar.zst.zip,
/// .tar.xz.tgz, .tar.zst.tgz, .tar.bz2.zip,
/// .tar.bz2.tgz, .tar.lz4.zip, .tar.lz4.tgz,
/// .tar.br.zip, .tar.br.tgz, .tar.lzma.zip,
/// .tar.lzma.tgz, .tar.7z.zip, .tar.7z.tgz,
/// .tar.tar.7z, .tar.zpaq.zip, .tar.zpaq.tgz,
/// .tar.tar.zpaq, .tar.rz.zip, .tar.rz.tgz,
/// .tar.tar.rz, .tar.lzo.zip, .tar.lzo.tgz,
/// .tar.tar.lzo, .tar.lz.zip, .tar.lz.tgz,
/// .tar.tar.lz, .tar.txz, .txz.zip,
/// .txz.tgz, .tar.tbz2, .tbz2.zip,
/// .tbz2.tgz, .tbz2.txz, .tbz2.gz, .tar.tzst,
/// .tzst.zip, .tzst.tgz, .tzst.txz,
/// .tzst.tbz2, .tzst.gz, .tar.tbz, .tbz.zip,
/// .tbz.tgz, .tbz.txz, .tbz.tbz2, .tbz.tzst,
/// .tbz.tlz, .tbz.gz bukan
/// format sah, begitu juga
/// .zip.gz, .gz/.xz/.zst/.bz2/.lz4/.br/.lzma/
/// .7z/.zpaq/.rz/.lzo/.lz saja, .zip.xz, .tar.xz.gz,
/// .tar.bz2.gz, .tar.lz4.gz, .tar.br.gz,
/// .tar.lzma.gz, .tar.7z.gz, .tar.zpaq.gz,
/// .tar.rz.gz, .tar.lzo.gz, .tar.lz.gz,
/// spasi/titik ekor, nama
/// persis kedua puluh satu akhiran itu dalam
/// kapitalisasi apa pun, dan nama yang cuma
/// titik sebelum akhirannya (..zip, ..tar.gz,
/// Tefnut). Sebaliknya .tar.zip adalah zip,
/// .hidden.tgz, .hidden.zip, .hidden.tar.xz,
/// .hidden.tar.bz2, .hidden.tar.lz4,
/// .hidden.tar.br, .hidden.tar.lzma,
/// .hidden.tar.7z, .hidden.tar.zpaq,
/// .hidden.tar.rz, .hidden.tar.lzo,
/// .hidden.tar.lz, .hidden.txz, .hidden.tbz2,
/// .hidden.tzst, .hidden.tlz, .hidden.tbz,
/// hasil..ZIP (nama dasar "hasil."), dan
/// arsip.zip.zip sah, sama seperti aturan
/// akhiran lama. Akhiran adalah satu-satunya
/// penentu format, tanpa flag format.
fn format_archive(teks: &str) -> Option<&'static str> {
    if teks.ends_with('/') {
        return None;
    }
    let nama = Path::new(teks).file_name()?.to_str()?;
    // Normalisasi ASCII saja buat pencocokan;
    // nama aslinya tidak pernah diubah (Varuna).
    let kecil = nama.to_ascii_lowercase();
    if [
        ".tar.tgz",
        ".tgz.zip",
        ".tar.gz.zip",
        ".tar.gz.tgz",
        ".tar.xz.zip",
        ".tar.zst.zip",
        ".tar.xz.tgz",
        ".tar.zst.tgz",
        ".tar.bz2.zip",
        ".tar.bz2.tgz",
        ".tar.lz4.zip",
        ".tar.lz4.tgz",
        ".tar.br.zip",
        ".tar.br.tgz",
        ".tar.lzma.zip",
        ".tar.lzma.tgz",
        ".tar.7z.zip",
        ".tar.7z.tgz",
        ".tar.tar.7z",
        ".tar.zpaq.zip",
        ".tar.zpaq.tgz",
        ".tar.tar.zpaq",
        ".tar.rz.zip",
        ".tar.rz.tgz",
        ".tar.tar.rz",
        ".tar.lzo.zip",
        ".tar.lzo.tgz",
        ".tar.tar.lzo",
        ".tar.lz.zip",
        ".tar.lz.tgz",
        ".tar.tar.lz",
        ".tar.txz",
        ".txz.zip",
        ".txz.tgz",
        ".tgz.txz",
        ".zip.txz",
        ".tar.gz.txz",
        ".tar.xz.txz",
        ".tar.zst.txz",
        ".tar.bz2.txz",
        ".tar.lz4.txz",
        ".tar.br.txz",
        ".tar.lzma.txz",
        ".tar.7z.txz",
        ".tar.zpaq.txz",
        ".tar.rz.txz",
        ".tar.lzo.txz",
        ".tar.lz.txz",
        ".tar.tbz2",
        ".tbz2.zip",
        ".tbz2.tgz",
        ".tbz2.txz",
        ".tgz.tbz2",
        ".zip.tbz2",
        ".txz.tbz2",
        ".tar.gz.tbz2",
        ".tar.xz.tbz2",
        ".tar.zst.tbz2",
        ".tar.bz2.tbz2",
        ".tar.lz4.tbz2",
        ".tar.br.tbz2",
        ".tar.lzma.tbz2",
        ".tar.7z.tbz2",
        ".tar.zpaq.tbz2",
        ".tar.rz.tbz2",
        ".tar.lzo.tbz2",
        ".tar.lz.tbz2",
        ".tar.tzst",
        ".tzst.zip",
        ".tzst.tgz",
        ".tzst.txz",
        ".tzst.tbz2",
        ".tgz.tzst",
        ".zip.tzst",
        ".txz.tzst",
        ".tbz2.tzst",
        ".tar.gz.tzst",
        ".tar.xz.tzst",
        ".tar.zst.tzst",
        ".tar.bz2.tzst",
        ".tar.lz4.tzst",
        ".tar.br.tzst",
        ".tar.lzma.tzst",
        ".tar.7z.tzst",
        ".tar.zpaq.tzst",
        ".tar.rz.tzst",
        ".tar.lzo.tzst",
        ".tar.lz.tzst",
        ".tar.tlz",
        ".tlz.zip",
        ".tlz.tgz",
        ".tlz.txz",
        ".tlz.tbz2",
        ".tlz.tzst",
        ".tgz.tlz",
        ".zip.tlz",
        ".txz.tlz",
        ".tbz2.tlz",
        ".tzst.tlz",
        ".tar.gz.tlz",
        ".tar.xz.tlz",
        ".tar.zst.tlz",
        ".tar.bz2.tlz",
        ".tar.lz4.tlz",
        ".tar.br.tlz",
        ".tar.lzma.tlz",
        ".tar.7z.tlz",
        ".tar.zpaq.tlz",
        ".tar.rz.tlz",
        ".tar.lzo.tlz",
        ".tar.lz.tlz",
        ".tar.tbz",
        ".tbz.zip",
        ".tbz.tgz",
        ".tbz.txz",
        ".tbz.tbz2",
        ".tbz.tzst",
        ".tbz.tlz",
        ".tgz.tbz",
        ".zip.tbz",
        ".txz.tbz",
        ".tbz2.tbz",
        ".tzst.tbz",
        ".tlz.tbz",
        ".tar.gz.tbz",
        ".tar.xz.tbz",
        ".tar.zst.tbz",
        ".tar.bz2.tbz",
        ".tar.lz4.tbz",
        ".tar.br.tbz",
        ".tar.lzma.tbz",
        ".tar.7z.tbz",
        ".tar.zpaq.tbz",
        ".tar.rz.tbz",
        ".tar.lzo.tbz",
        ".tar.lz.tbz",
        ".tar.lrz.zip",
        ".tar.lrz.tgz",
        ".tar.tar.lrz",
        ".tar.lrz.txz",
        ".tar.lrz.tbz2",
        ".tar.lrz.tzst",
        ".tar.lrz.tlz",
        ".tar.lrz.tbz",
    ]
    .iter()
    .any(|tumpuk| kecil.ends_with(tumpuk))
    {
        return None;
    }
    for (akhiran, format) in [
        (".tar.gz", "tar.gz"),
        (".tar.xz", "tar.xz"),
        // .txz alias pendek tar.xz yang sama
        // persis (run 30 Des 09.01, preseden
        // .tgz alias tar.gz): format kanonisnya
        // tar.xz, jadi label tar+xz, format git
        // tar.xz bila terdaftar, dan pipa xz
        // argv -c yang sama persis; dicocokkan
        // sesudah .tar.xz yang lebih panjang.
        (".txz", "tar.xz"),
        (".tar.zst", "tar.zst"),
        // .tzst alias pendek tar.zst yang sama
        // persis (run 30 Des 11.01, preseden
        // .tgz/.txz/.tbz2): format kanonisnya
        // tar.zst, jadi label tar+zstd, format
        // git tar.zst bila terdaftar, dan pipa
        // zstd argv -q -c yang sama persis;
        // dicocokkan sesudah .tar.zst yang lebih
        // panjang.
        (".tzst", "tar.zst"),
        (".tar.bz2", "tar.bz2"),
        // .tbz2 alias pendek tar.bz2 yang sama
        // persis (run 30 Des 10.01, preseden
        // .tgz/.txz): format kanonisnya tar.bz2,
        // jadi label tar+bzip2, format git
        // tar.bz2 bila terdaftar, dan pipa bzip2
        // argv -6 -c yang sama persis; dicocokkan
        // sesudah .tar.bz2 yang lebih panjang.
        (".tbz2", "tar.bz2"),
        // .tbz alias lama tar.bz2 yang sama
        // persis (run 30 Des 14.01, preseden
        // .tbz2): format kanonisnya tar.bz2,
        // jadi label tar+bzip2, format git
        // tar.bz2 bila terdaftar, dan pipa bzip2
        // argv -6 -c yang sama persis; dicocokkan
        // sesudah .tbz2 yang lebih panjang supaya
        // .tbz2 tidak pernah tertangkap sebagai
        // .tbz plus sisa 2 (Poseidon).
        (".tbz", "tar.bz2"),
        (".tar.lz4", "tar.lz4"),
        (".tar.br", "tar.br"),
        (".tar.lzma", "tar.lzma"),
        // .tlz alias pendek tar.lzma yang sama
        // persis (run 30 Des 13.01, preseden
        // .tgz/.txz/.tbz2/.tzst/.tlz): format
        // kanonisnya tar.lzma, jadi label dan
        // pipa xz --format=lzma yang sama;
        // dicocokkan sesudah .tar.lzma yang
        // lebih panjang.
        (".tlz", "tar.lzma"),
        (".tar.7z", "tar.7z"),
        (".tar.zpaq", "tar.zpaq"),
        (".tar.rz", "tar.rz"),
        (".tar.lzo", "tar.lzo"),
        (".tar.lz", "tar.lz"),
        // .tar.lrz (run 30 Des 15.01, tim
        // Zeus+Aegir+Ra): format kanonis tar.lrz,
        // label tar+lrzip, format git tar.lrz bila
        // terdaftar, selain itu pipa lrzip argv
        // dipaku; .lrz saja dan bertumpuk
        // .tar.lrz.zip/.tar.lrz.tgz/.tar.tar.lrz
        // ditolak invalid_archive (Kratos).
        (".tar.lrz", "tar.lrz"),
        (".tgz", "tgz"),
        (".tar", "tar"),
        (".zip", "zip"),
    ] {
        if let Some(dasar) = kecil.strip_suffix(akhiran) {
            // Nama dasar wajib ada dan bukan cuma
            // titik (Tefnut): .ZIP dan ..zip
            // ditolak, .hasil.ZIP dan hasil..ZIP sah.
            if !dasar.is_empty() && !dasar.bytes().all(|b| b == b'.') {
                return Some(format);
            }
            return None;
        }
    }
    None
}

/// Label manusia format arsip buat ringkasan dan
/// rencana dry-run (Thoth/Bestla): "tar",
/// "tar+gzip" (.tar.gz dan alias .tgz sama),
/// "zip", "tar+xz", "tar+zstd", atau
/// "tar+bzip2", "tar+lz4", "tar+brotli",
/// "tar+lzma", "tar+7z", "tar+zpaq",
/// "tar+rzip", "tar+lzop", atau "tar+lzip"
/// turunan
/// path, JSON tetap path persis/null tanpa
/// field format (Gna/Set).
fn label_archive(teks: &str) -> &'static str {
    match format_archive(teks) {
        Some("tar.gz") | Some("tgz") => "tar+gzip",
        Some("zip") => "zip",
        Some("tar.xz") => "tar+xz",
        Some("tar.zst") => "tar+zstd",
        Some("tar.bz2") => "tar+bzip2",
        Some("tar.lz4") => "tar+lz4",
        Some("tar.br") => "tar+brotli",
        Some("tar.lzma") => "tar+lzma",
        Some("tar.7z") => "tar+7z",
        Some("tar.zpaq") => "tar+zpaq",
        Some("tar.rz") => "tar+rzip",
        Some("tar.lzo") => "tar+lzop",
        Some("tar.lz") => "tar+lzip",
        Some("tar.lrz") => "tar+lrzip",
        _ => "tar",
    }
}

/// Alat kompresor luar buat format yang tidak
/// disediakan git bawaan (run 21.01, tar.bz2
/// run 30 Des 00.01, tar.lz4 run 30 Des 01.01,
/// tar.br run 30 Des 02.01, tar.lzma run
/// 30 Des 03.01, tar.7z run 30 Des 04.01,
/// tar.zpaq run 30 Des 05.01, tar.rz run
/// 30 Des 06.01, tar.lzo run 30 Des 07.01,
/// tar.lz run 30 Des 08.01):
/// tar.xz dialirkan
/// lewat `xz -c`, tar.zst lewat `zstd -q -c`,
/// tar.bz2 lewat `bzip2 -6 -c` (tingkat dipaku
/// 6), tar.lz4 lewat `lz4 -q -c`, tar.br lewat
/// `brotli -q 6 -c` (kualitas dipaku 6,
/// Izanagi), tar.lzma lewat `xz --format=lzma
/// -6 --compress --stdout --threads=1`
/// (LZMA-Alone usang, Thoth), tar.7z lewat
/// 7zz/7z/7za pertama di PATH, tar.zpaq lewat
/// zpaq di PATH, tar.rz lewat rzip di PATH,
/// tar.lzo lewat lzop di PATH, tar.lz lewat
/// lzip di PATH, kedua belasnya
/// membaca tar dari stdin dan menulis hasil
/// kompresinya ke stdout tanpa shell dan
/// tanpa env ZSTD_CLEVEL/ZSTD_NBTHREADS/
/// BZIP/BZIP2/XZ_DEFAULTS/XZ_OPT/RZIP/
/// LZOP/LZOP_OPT/LZIP
/// (Osiris/Thoth/Set). Format lain None:
/// tar/tar.gz/tgz/zip selalu urusan git archive
/// sendiri.
fn kandidat_kompresor_archive(
    format: &str,
) -> &'static [(&'static str, &'static [&'static str])] {
    match format {
        "tar.xz" => &[("xz", &["-c"])],
        "tar.zst" => &[("zstd", &["-q", "-c"])],
        // Tingkat bzip2 dipaku eksplisit di 6
        // (Varuna run 30 Des 00.01): satu aliran
        // encoder, tanpa flush/reset per entri.
        "tar.bz2" => &[("bzip2", &["-6", "-c"])],
        // lz4 membaca tar dari stdin dan menulis
        // frame LZ4 ke stdout; -q membungkam info
        // kemajuannya, nama berkas/isi tidak pernah
        // jadi argumen (run 30 Des 01.01).
        "tar.lz4" => &[("lz4", &["-q", "-c"])],
        // Kualitas brotli dipaku eksplisit di 6
        // (Izanagi run 30 Des 02.01), bukan bawaan
        // alat yang mengejar ukuran terkecil dan
        // bisa berubah antarversi; tanpa janji
        // ukuran/kecepatan lebih baik dari format
        // lain. brotli membaca tar dari stdin dan
        // menulis hasil Brotli ke stdout; nama
        // berkas/isi tidak pernah jadi argumen.
        "tar.br" => &[("brotli", &["-q", "6", "-c"])],
        // Format LZMA-Alone usang eksplisit, bukan
        // wadah xz modern diganti nama (Thoth run
        // 30 Des 03.01): argv dipaku persis
        // --format=lzma -6 --compress --stdout
        // --threads=1, tar dari stdin, hasil ke
        // stdout; nama berkas/prefix tidak pernah
        // jadi argumen xz (Set), dan XZ_DEFAULTS/
        // XZ_OPT dibuang di kedua jalur spawn
        // supaya env luar tidak menyuntikkan opsi
        // (Thoth/Set). Level -6 seimbang; byte
        // antarversi xz tidak dijanjikan identik,
        // yang sama isi tar hasil dekompresinya.
        "tar.lzma" => &[(
            "xz",
            &[
                "--format=lzma",
                "-6",
                "--compress",
                "--stdout",
                "--threads=1",
            ],
        )],
        // tar.7z (run 30 Des 04.01, Hephaestus/
        // Loki): kandidat berurutan 7zz, 7z, 7za,
        // yang pertama ada di PATH yang dipakai
        // dan tidak dicoba bergantian sesudah
        // gagal tengah jalan (Heimdall). Argv
        // dipaku persis a -t7z -sihiji.tar -so
        // -mx=6 -mmt=1 -mtm=off -y -bso0 -bsp0:
        // tar masuk stdin sebagai satu entri
        // bernama hiji.tar, arsip 7z keluar
        // stdout ke berkas tujuan yang dibuka
        // hiji sendiri, jadi nama tujuan/prefix
        // tidak pernah jadi argumen bebas dan
        // nama berawalan strip tidak bisa jadi
        // opsi. -mx=6 sejajar brotli -q 6,
        // -mmt=1/-mtm=off menjaga keluaran
        // sedeterministik mungkin.
        "tar.7z" => &[
            ("7zz", ARGUMEN_7Z),
            ("7z", ARGUMEN_7Z),
            ("7za", ARGUMEN_7Z),
        ],
        // tar.zpaq (run 30 Des 05.01, tim
        // Zeus+Aegir+Ra): satu alat zpaq di PATH,
        // argv dipaku persis add - - -method 3
        // -threads 1, tar masuk stdin (berkas "-")
        // dan arsip ZPAQ keluar stdout (arsip "-")
        // ke berkas tujuan yang dibuka hiji
        // sendiri, jadi nama tujuan/prefix tidak
        // pernah jadi argumen bebas dan nama
        // berawalan strip tidak bisa jadi opsi.
        // -method 3 level tengah (0..5; 4 dan 5
        // jauh lebih lambat), -threads 1 menjaga
        // keluaran sedeterministik mungkin; byte
        // antarversi alat tidak dijanjikan identik.
        "tar.zpaq" => &[("zpaq", ARGUMEN_ZPAQ)],
        // tar.rz (run 30 Des 06.01, tim
        // Zeus+Aegir+Ra): satu alat rzip di PATH,
        // argv dipaku persis -6 -, tar masuk stdin
        // (berkas "-") dan arsip rzip keluar
        // stdout ke berkas tujuan yang dibuka
        // hiji sendiri, jadi nama tujuan/prefix
        // tidak pernah jadi argumen bebas dan
        // nama berawalan strip tidak bisa jadi
        // opsi. Level -6 seimbang sejajar format
        // lain; RZIP dibuang di kedua jalur spawn
        // supaya env luar tidak menyuntikkan opsi.
        // Byte antarversi alat tidak dijanjikan
        // identik; rzip asli belum terbukti di VM
        // run ini, kontrak proses dibuktikan stub
        // terkendali di tes-hiji.sh bagian 97.
        "tar.rz" => &[("rzip", ARGUMEN_RZIP)],
        // tar.lzo (run 30 Des 07.01, tim
        // Zeus+Aegir+Ra): satu alat lzop di PATH,
        // argv dipaku persis -6 -c -, tar masuk
        // stdin (berkas "-") dan arsip LZO keluar
        // stdout (-c) ke berkas tujuan yang dibuka
        // hiji sendiri, jadi nama tujuan/prefix
        // tidak pernah jadi argumen bebas dan
        // nama berawalan strip tidak bisa jadi
        // opsi. Level -6 sejajar format lain;
        // LZOP dan LZOP_OPT dibuang di kedua jalur
        // spawn supaya env luar tidak
        // menyuntikkan opsi. Byte antarversi alat
        // tidak dijanjikan identik; lzop asli
        // belum terbukti di VM run ini, kontrak
        // proses dibuktikan stub terkendali di
        // tes-hiji.sh bagian 98.
        "tar.lzo" => &[("lzop", ARGUMEN_LZOP)],
        // tar.lz (run 30 Des 08.01, tim
        // Zeus+Aegir+Ra): satu alat lzip di PATH,
        // argv dipaku persis -c -q -6, tar masuk
        // stdin dan arsip lzip keluar stdout
        // (-c) ke berkas tujuan yang dibuka hiji
        // sendiri, jadi nama tujuan/prefix tidak
        // pernah jadi argumen bebas dan nama
        // berawalan strip tidak bisa jadi opsi.
        // Level -6 sejajar format lain; LZIP
        // dibuang di kedua jalur spawn supaya env
        // luar tidak menyuntikkan opsi. Akhiran
        // bertumpuk .tar.lz.zip/.tar.lz.tgz/
        // .tar.tar.lz dan .lz saja ditolak sama
        // seperti semua akhiran sebelumnya demi
        // konsistensi, tidak ditebak dari akhiran
        // terakhirnya. Byte antarversi alat tidak
        // dijanjikan identik; lzip asli belum
        // terbukti di VM run ini, kontrak proses
        // dibuktikan stub terkendali di
        // tes-hiji.sh bagian 99.
        "tar.lz" => &[("lzip", ARGUMEN_LZIP)],
        // tar.lrz (run 30 Des 15.01, tim
        // Zeus+Aegir+Ra): satu alat lrzip di PATH,
        // argv dipaku persis -Q -L 6 -p 1 -, tar
        // masuk stdin (berkas "-") dan arsip lrzip
        // keluar stdout ke berkas tujuan yang
        // dibuka hiji sendiri, jadi nama
        // tujuan/prefix tidak pernah jadi argumen
        // bebas dan nama berawalan strip tidak
        // bisa jadi opsi (Ares/Fuxi). Level -L 6
        // sejajar format lain, -p 1 satu thread,
        // -Q membungkam keluaran konsol. Env LRZIP
        // dipaku NOCONFIG di jalur spawn supaya
        // lrzip.conf di folder kerja/$HOME tidak
        // bisa mengubah level/perilaku dari luar
        // (Ares); sekadar membuang LRZIP tidak
        // cukup karena config tetap terbaca.
        // Byte antarversi alat tidak dijanjikan
        // identik; lrzip asli belum terbukti di VM
        // run ini, kontrak proses dibuktikan stub
        // terkendali di tes-hiji.sh bagian 105.
        "tar.lrz" => &[("lrzip", ARGUMEN_LRZIP)],
        _ => &[],
    }
}

/// Argv dipaku alat 7z/7zz/7za (Hephaestus run
/// 30 Des 04.01), tanpa shell, tanpa argumen
/// nama berkas sama sekali.
const ARGUMEN_7Z: &[&str] = &[
    "a",
    "-t7z",
    "-sihiji.tar",
    "-so",
    "-mx=6",
    "-mmt=1",
    "-mtm=off",
    "-y",
    "-bso0",
    "-bsp0",
];

/// Argv dipaku alat zpaq (run 30 Des 05.01),
/// tanpa shell, tanpa argumen nama berkas
/// sama sekali: arsip "-" ke stdout, berkas
/// "-" dari stdin, level -method 3, satu
/// thread.
const ARGUMEN_ZPAQ: &[&str] = &[
    "add",
    "-",
    "-",
    "-method",
    "3",
    "-threads",
    "1",
];

/// Argv dipaku alat rzip (run 30 Des 06.01),
/// tanpa shell, tanpa argumen nama berkas
/// sama sekali: level -6, berkas "-" dari
/// stdin, arsip ke stdout.
const ARGUMEN_RZIP: &[&str] = &["-6", "-"];

/// Argv dipaku alat lzop (run 30 Des 07.01),
/// tanpa shell, tanpa argumen nama berkas
/// sama sekali: level -6, -c ke stdout,
/// berkas "-" dari stdin.
const ARGUMEN_LZOP: &[&str] = &["-6", "-c", "-"];

/// Argv dipaku alat lzip (run 30 Des 08.01),
/// tanpa shell, tanpa argumen nama berkas
/// sama sekali: -c ke stdout, -q membungkam
/// info, level -6, tar dari stdin.
const ARGUMEN_LZIP: &[&str] = &["-c", "-q", "-6"];

/// Argv dipaku alat lrzip (run 30 Des 15.01),
/// tanpa shell, tanpa argumen nama berkas
/// sama sekali: -Q membungkam konsol, level
/// -L 6, -p 1 satu thread, berkas "-" dari
/// stdin, arsip ke stdout.
const ARGUMEN_LRZIP: &[&str] = &["-Q", "-L", "6", "-p", "1", "-"];

/// Kandidat pertama kompresor format itu, buat
/// tes; pemilihan nyata jalan lewat
/// kandidat_kompresor_archive.
#[cfg(test)]
fn kompresor_archive(format: &str) -> Option<(&'static str, &'static [&'static str])> {
    kandidat_kompresor_archive(format).first().copied()
}

/// Pesan archive_format_unsupported khusus
/// .tar.7z (Sekhmet run 30 Des 04.01): kalimat
/// yang sama di teks dan message JSON, akhiran
/// dinormalkan .tar.7z, menyebut ketiga alat
/// dan jaminan tidak ada berkas dibuat.
const PESAN_TAR7Z_TIDAK_DIDUKUNG: &str = "format .tar.7z tidak didukung Git setempat dan executable 7z, 7zz, atau 7za tidak ditemukan di PATH; tidak ada berkas yang dibuat. Pasang salah satu alat itu atau pilih akhiran arsip lain.";

/// Pesan archive_format_unsupported khusus
/// .tar.zpaq (run 30 Des 05.01): kalimat yang
/// sama di teks dan message JSON, akhiran
/// dinormalkan .tar.zpaq, menyebut alat zpaq
/// dan jaminan tidak ada berkas dibuat.
const PESAN_TARZPAQ_TIDAK_DIDUKUNG: &str = "format .tar.zpaq tidak didukung Git setempat dan executable zpaq tidak ditemukan di PATH; tidak ada berkas yang dibuat. Pasang alat itu atau pilih akhiran arsip lain.";

/// Pesan archive_format_unsupported khusus
/// .tar.rz (run 30 Des 06.01): kalimat yang
/// sama di teks dan message JSON, akhiran
/// dinormalkan .tar.rz, menyebut alat rzip
/// dan jaminan tidak ada berkas dibuat.
const PESAN_TARRZ_TIDAK_DIDUKUNG: &str = "format .tar.rz tidak didukung Git setempat dan executable rzip tidak ditemukan di PATH; tidak ada berkas yang dibuat. Pasang alat itu atau pilih akhiran arsip lain.";

/// Pesan archive_format_unsupported khusus
/// .tar.lzo (run 30 Des 07.01): kalimat yang
/// sama di teks dan message JSON, akhiran
/// dinormalkan .tar.lzo, menyebut alat lzop
/// dan jaminan tidak ada berkas dibuat.
const PESAN_TARLZO_TIDAK_DIDUKUNG: &str = "format .tar.lzo tidak didukung Git setempat dan executable lzop tidak ditemukan di PATH; tidak ada berkas yang dibuat. Pasang alat itu atau pilih akhiran arsip lain.";

/// Pesan archive_format_unsupported khusus
/// .tar.lz (run 30 Des 08.01): kalimat yang
/// sama di teks dan message JSON, akhiran
/// dinormalkan .tar.lz, menyebut alat lzip
/// dan jaminan tidak ada berkas dibuat.
const PESAN_TARLZ_TIDAK_DIDUKUNG: &str = "format .tar.lz tidak didukung Git setempat dan executable lzip tidak ditemukan di PATH; tidak ada berkas yang dibuat. Pasang alat itu atau pilih akhiran arsip lain.";

/// Pesan archive_format_unsupported khusus
/// .tar.lrz (run 30 Des 15.01): kalimat yang
/// sama di teks dan message JSON, akhiran
/// dinormalkan .tar.lrz, menyebut alat lrzip
/// dan jaminan tidak ada berkas dibuat
/// (Poseidon).
const PESAN_TARLRZ_TIDAK_DIDUKUNG: &str = "format .tar.lrz tidak didukung Git setempat dan executable lrzip tidak ditemukan di PATH; tidak ada berkas yang dibuat. Pasang alat itu atau pilih akhiran arsip lain.";

/// Alat ada sebagai berkas bisa dieksekusi di
/// PATH warisan (Loki run 30 Des 04.01): buat
/// 7zz/7z/7za/zpaq/rzip/lzop/lzip/lrzip ketersediaan dicek
/// dari PATH tanpa menjalankannya (tanpa
/// mengandalkan --version tiap varian), urutan
/// kandidat yang menentukan alat mana yang
/// dipakai.
fn alat_di_path(alat: &str) -> bool {
    let Some(path) = env::var_os("PATH") else {
        return false;
    };
    for folder in env::split_paths(&path) {
        let kandidat = folder.join(alat);
        if berkas_bisa_dieksekusi(&kandidat) {
            return true;
        }
        #[cfg(windows)]
        for akhiran in [".exe", ".bat", ".cmd", ".com"] {
            if berkas_bisa_dieksekusi(&folder.join(format!("{alat}{akhiran}"))) {
                return true;
            }
        }
    }
    false
}

fn berkas_bisa_dieksekusi(path: &Path) -> bool {
    let Ok(meta) = fs::metadata(path) else {
        return false;
    };
    if !meta.is_file() {
        return false;
    }
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        meta.permissions().mode() & 0o111 != 0
    }
    #[cfg(not(unix))]
    {
        true
    }
}

/// Alat kompresor benar-benar ada dan bisa
/// dijalankan di PATH (run 21.01, Poseidon):
/// dicek dengan --version sebelum berkas tujuan
/// arsip dibuat, supaya mesin tanpa git format
/// tar.xz/tar.zst/tar.bz2/tar.lz4/tar.br/
/// tar.lzma/tar.7z/tar.zpaq/tar.rz/tar.lzo/tar.lz/tar.lrz dan tanpa xz/zstd/
/// bzip2/lz4/brotli/xz/7zz/7z/7za/zpaq/rzip/lzop/lzip/lrzip gagal
/// archive_format_unsupported tanpa berkas
/// sebagian, bukan gagal di tengah penulisan.
fn kompresor_tersedia(alat: &str) -> bool {
    if matches!(alat, "7zz" | "7z" | "7za" | "zpaq" | "rzip" | "lzop" | "lzip" | "lrzip") {
        return alat_di_path(alat);
    }
    Command::new(alat)
        .arg("--version")
        // ZSTD_CLEVEL/ZSTD_NBTHREADS dan
        // BZIP/BZIP2 dari env bisa mengubah
        // tingkat/utas zstd dan menyuntikkan
        // opsi ke bzip2; dibuang selalu (Osiris).
        .env_remove("ZSTD_CLEVEL")
        .env_remove("ZSTD_NBTHREADS")
        .env_remove("BZIP")
        .env_remove("BZIP2")
        .env_remove("XZ_DEFAULTS")
        .env_remove("XZ_OPT")
        .env_remove("7Z")
        .env_remove("_7Z")
        .env_remove("P7ZIP")
        .env_remove("RZIP")
        .env_remove("LZOP")
        .env_remove("LZOP_OPT")
        .env_remove("LZIP")
        .env_remove("LRZIP")
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .map(|status| status.success())
        .unwrap_or(false)
}

/// Stderr git archive yang berarti format itu
/// tidak didukung git setempat
/// (Persephone/Artemis), mis. "Unknown archive
/// format 'zip'". Deteksi dari kegagalan git
/// archive itu sendiri, bukan nomor versi git.
fn archive_format_tidak_didukung(stderr: &str, format: &str) -> bool {
    let kecil = stderr.to_lowercase();
    kecil.contains(format)
        && (kecil.contains("unknown")
            || kecil.contains("unsupported")
            || kecil.contains("not supported"))
}

/// Tujuan --archive yang sah (Ran/Nuwa/Gna/Set
/// meniru --bundle persis, Hephaestus/Kratos
/// soal format): nama berakhiran .tar, .tar.gz,
/// .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2,
/// .tar.lz4, .tar.br, .tar.lzma, .tar.7z,
/// .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, atau .tbz dalam
/// kapitalisasi apa pun dengan nama dasar tidak
/// kosong,
/// belum ada
/// (termasuk symlink putus, folder, berkas
/// khusus), induk ada sebagai folder, tidak di
/// dalam output/git-dir terpisah/folder
/// --template/sumber lokal, dan tidak sama
/// dengan tujuan --bundle. Semua dicek sebelum
/// menulis apa pun, dry-run ikut memvalidasi
/// tanpa membuat berkas.
fn validasi_archive(args: &Args) -> Result<(), String> {
    let Some(teks) = &args.archive else { return Ok(()) };
    if teks.trim().is_empty() || teks.chars().any(|c| c.is_control()) {
        return Err(
            "waduh, --archive butuh path berkas .tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, atau .tbz, mis. --archive hasil.tar.lrz".to_string(),
        );
    }
    // Hanya dua puluh satu akhiran, kapitalisasi bebas,
    // dengan nama dasar tidak kosong
    // (Kratos/Persephone/Hephaestus/Isis run
    // 21.01, tim Zeus+Aegir+Ra run 22.01 dan
    // 30 Des 00.01): .ZIP/.Tar.Gz/.TGZ/.tar.XZ/
    // .tar.ZST/.tar.BZ2/.TXZ/.TBZ2/.TZST/.TLZ/.TBZ setara bentuk huruf
    // kecilnya; .tar.tgz, .tgz.zip,
    // .tar.gz.zip, .zip.gz, .gz/.xz/.zst/.bz2
    // saja, .tar.xz.zip, .tar.zst.zip,
    // .tar.bz2.zip, .tar.bz2.tgz, .tar.lz4.zip,
    // .tar.lz4.tgz, .tar.br.zip, .tar.br.tgz,
    // .tar.lzma.zip, .tar.lzma.tgz, .tar.7z.zip,
    // .tar.7z.tgz, .tar.tar.7z, .tar.zpaq.zip,
    // .tar.zpaq.tgz, .tar.tar.zpaq, .tar.rz.zip,
    // .tar.rz.tgz, .tar.tar.rz, .tar.lzo.zip,
    // .tar.lzo.tgz, .tar.tar.lzo, .tar.lz.zip,
    // .tar.lz.tgz, .tar.tar.lz, .tar.txz,
    // .txz.zip, .tar.tbz2, .tbz2.zip,
    // .tbz2.tgz, .tbz2.txz, .tbz2.gz, .tar.tzst,
    // .tzst.zip, .tzst.tgz, .tzst.txz,
    // .tzst.tbz2, .tzst.gz, .tar.tbz, .tbz.zip,
    // .tbz.tgz, .tbz.txz, .tbz.tbz2, .tbz.tzst,
    // .tbz.tlz, .tbz.gz, .zip.xz,
    // .tar.xz.gz, .tar.bz2.gz, .tar.lz4.gz,
    // .tar.br.gz, .tar.lzma.gz, .tar.7z.gz,
    // .tar.zpaq.gz, .tar.rz.gz, .tar.lzo.gz, .tar.lz.gz,
    // .lzma/.7z/.zpaq/.rz/.lzo/.lz saja,
    // ekstensi asing, tanpa ekstensi,
    // titik/spasi sesudah akhiran, nama persis
    // kedua puluh satu akhiran, dan nama cuma titik
    // sebelum akhiran semuanya ditolak
    // invalid_archive yang sama sebelum output
    // dibuat, dry-run dan gabung sepakat
    // (Bestla/Wukong). Tidak ada flag format
    // eksplisit.
    if format_archive(teks).is_none() {
        return Err(format!(
            "waduh, berkas arsip {teks} harus berakhiran .tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, atau .tbz (huruf besar/kecil akhiran bebas, mis. .ZIP, .Tar.Gz, .tar.XZ, .tar.BZ2, .tar.LZ4, .tar.BR, .tar.LZMA, .tar.7Z, .tar.ZPAQ, .tar.RZ, .tar.LZO, .tar.LZ, .tar.LRZ, .TXZ, .TBZ2, .TZST, .TLZ, .TBZ) dengan nama sebelum akhiran itu, mis. --archive hasil.tar, --archive hasil.tar.gz, --archive hasil.tgz, --archive hasil.zip, --archive hasil.tar.xz, --archive hasil.tar.zst, --archive hasil.tar.bz2, --archive hasil.tar.lz4, --archive hasil.tar.br, --archive hasil.tar.lzma, --archive hasil.tar.7z, --archive hasil.tar.zpaq, --archive hasil.tar.rz, --archive hasil.tar.lzo, atau --archive hasil.tar.lz, --archive hasil.tar.lrz, --archive hasil.txz, --archive hasil.tbz2, --archive hasil.tzst, --archive hasil.tlz, atau --archive hasil.tbz; format lain seperti .RAR, .tar.tgz, .tgz.zip, .tar.gz.zip, .tar.xz.zip, .tar.bz2.zip, .tar.lz4.zip, .tar.br.zip, .tar.lzma.zip, .tar.7z.zip, .tar.tar.7z, .tar.zpaq.zip, .tar.tar.zpaq, .tar.rz.zip, .tar.tar.rz, .tar.lzo.zip, .tar.tar.lzo, .tar.lz.zip, .tar.tar.lz, .tgz.lz4, .tgz.br, .tgz.lzma, .tgz.zpaq, .tgz.rz, .tgz.lzo, .tgz.lz, .tgz.lrz, .tar.lrz.zip, .tar.lrz.tgz, .tar.tar.lrz, .tar.txz, .txz.zip, .txz.tgz, .txz.gz, .tar.tbz2, .tbz2.zip, .tbz2.tgz, .tbz2.txz, .tbz2.gz, .tar.tzst, .tzst.zip, .tzst.tgz, .tzst.txz, .tzst.tbz2, .tzst.gz, .tar.tlz, .tlz.zip, .tlz.tgz, .tlz.txz, .tlz.tbz2, .tlz.tzst, .tlz.gz, .tar.tbz, .tbz.zip, .tbz.tgz, .tbz.txz, .tbz.tbz2, .tbz.tzst, .tbz.tlz, .tbz.gz, .zip.xz, dan .zst/.bz2/.lz4/.br/.lzma/.7z/.zpaq/.rz/.lzo/.lz/.lrz saja tidak didukung"
        ));
    }
    let tujuan = Path::new(teks);
    if fs::symlink_metadata(tujuan).is_ok() {
        return Err(format!(
            "waduh, berkas arsip {teks} sudah ada, pilih nama lain, tidak ada yang kuubah"
        ));
    }
    let parent = tujuan.parent().filter(|p| !p.as_os_str().is_empty());
    if let Some(parent) = parent {
        if !parent.is_dir() {
            return Err(format!(
                "waduh, folder tujuan arsip {} tidak ada, buat dulu atau pilih path lain",
                parent.display()
            ));
        }
    }
    // Guard memakai path absolut hasil resolusi
    // cwd awal (archive_abs/output_abs/dst), jadi
    // ejaan ../ atau symlink induk tidak bisa
    // menyelipkan arsip ke folder terlarang.
    // Cek sudah-ada/symlink di atas tetap bentuk
    // mentah, persis --bundle: symlink putus di
    // cwd tertolak sebagai sudah ada, bukan
    // diikuti ke targetnya.
    let tujuan_abs = args
        .archive_abs
        .clone()
        .expect("archive_abs terisi bareng archive");
    if let Some(bundle_abs) = &args.bundle_abs {
        if tujuan_abs == *bundle_abs {
            return Err(
                "waduh, berkas arsip tidak boleh sama dengan berkas --bundle, pilih path yang beda"
                    .to_string(),
            );
        }
    }
    let di_dalam = |akar_abs: &Path| {
        tujuan_abs == akar_abs || tujuan_abs.starts_with(akar_abs)
    };
    if di_dalam(&args.output_abs) {
        return Err(
            "waduh, berkas arsip tidak boleh di dalam folder output, pilih path di luar output"
                .to_string(),
        );
    }
    if let Some(git_dir_abs) = &args.separate_git_dir_abs {
        if di_dalam(git_dir_abs) {
            return Err(
                "waduh, berkas arsip tidak boleh di dalam git-dir terpisah, pilih path lain"
                    .to_string(),
            );
        }
    }
    if let Some(template_abs) = &args.template_abs {
        if di_dalam(template_abs) {
            return Err(
                "waduh, berkas arsip tidak boleh di dalam folder --template, pilih path di luar template"
                    .to_string(),
            );
        }
    }
    for src in &args.sources {
        let repo = normalkan_repo(&src.repo);
        if sumber_lokal(&repo) && di_dalam(&path_absolut(Path::new(&repo))) {
            return Err(format!(
                "waduh, berkas arsip tidak boleh di dalam sumber lokal '{}', pilih path di luar sumber",
                src.repo
            ));
        }
    }
    Ok(())
}

/// Tujuan pendamping --archive-sha256 yang sah
/// (sejak 0.74.0): belum ada sama sekali
/// (berkas, symlink termasuk symlink putus, atau
/// folder di tujuan ditolak sebelum menulis apa
/// pun, pendamping lama tidak pernah ditimpa atau
/// diikuti), tidak sama dengan tujuan --bundle,
/// dan tidak di dalam output/git-dir
/// terpisah/template/sumber lokal, persis aturan
/// tujuan arsip. Semua penolakan di sini berkode
/// invalid_archive_sha256 di pemanggil.
fn validasi_archive_sha256(args: &Args) -> Result<(), String> {
    let Some(pendamping) = archive_sha256_path(args) else {
        return Ok(());
    };
    let tujuan_abs = archive_sha256_abs(args).expect("pendamping absolut terisi bareng flag");
    if fs::symlink_metadata(&tujuan_abs).is_ok() {
        return Err(format!(
            "waduh, berkas pendamping sha256 {pendamping} sudah ada, pilih nama arsip lain, tidak ada yang kuubah"
        ));
    }
    if let Some(bundle_abs) = &args.bundle_abs {
        if tujuan_abs == *bundle_abs {
            return Err(
                "waduh, berkas pendamping sha256 tidak boleh sama dengan berkas --bundle, pilih path yang beda"
                    .to_string(),
            );
        }
    }
    let di_dalam = |akar_abs: &Path| tujuan_abs == akar_abs || tujuan_abs.starts_with(akar_abs);
    if di_dalam(&args.output_abs) {
        return Err(
            "waduh, berkas pendamping sha256 tidak boleh di dalam folder output, pilih path arsip di luar output"
                .to_string(),
        );
    }
    if let Some(git_dir_abs) = &args.separate_git_dir_abs {
        if di_dalam(git_dir_abs) {
            return Err(
                "waduh, berkas pendamping sha256 tidak boleh di dalam git-dir terpisah, pilih path arsip lain"
                    .to_string(),
            );
        }
    }
    if let Some(template_abs) = &args.template_abs {
        if di_dalam(template_abs) {
            return Err(
                "waduh, berkas pendamping sha256 tidak boleh di dalam folder --template, pilih path arsip di luar template"
                    .to_string(),
            );
        }
    }
    for src in &args.sources {
        let repo = normalkan_repo(&src.repo);
        if sumber_lokal(&repo) && di_dalam(&path_absolut(Path::new(&repo))) {
            return Err(format!(
                "waduh, berkas pendamping sha256 tidak boleh di dalam sumber lokal '{}', pilih path arsip di luar sumber",
                src.repo
            ));
        }
    }
    Ok(())
}

/// Nilai --depth yang sah: bilangan bulat positif
/// desimal 1..=2147483647 (batas int git buat
/// --depth), tanpa tanda, spasi, pecahan, atau
/// karakter lain. Nol, negatif, bukan angka,
/// pecahan, dan meluap semuanya ditolak sebelum
/// apa pun diperiksa/ditulis (Ran). Nilai tidak
/// digemakan di pesan error supaya karakter
/// kontrol dari masukan tidak ikut bocor.
fn validasi_depth(teks: &str) -> Result<u64, String> {
    let rusak = || {
        "waduh, --depth butuh bilangan bulat positif 1 sampai 2147483647, mis. --depth 50 buat 50 tingkat riwayat terbaru sumber remote"
            .to_string()
    };
    if teks.is_empty() || !teks.bytes().all(|b| b.is_ascii_digit()) {
        return Err(rusak());
    }
    match teks.parse::<u64>() {
        Ok(n) if (1..=2_147_483_647).contains(&n) => Ok(n),
        _ => Err(rusak()),
    }
}

/// Depth efektif sesudah normalisasi real_main:
/// None tanpa flag, Some(n) bilangan bulat
/// positifnya. Nilai mentah yang belum
/// dinormalkan tidak pernah sampai sini dari
/// jalur gabung/dry-run.
fn depth_efektif(args: &Args) -> Option<u64> {
    args.depth.as_deref().and_then(|v| v.parse::<u64>().ok())
}

/// Field "depth" JSON dry-run, gabung, dan verify:
/// integer positif bila --depth diberikan atau
/// trailer Hiji-Depth tercatat, null tanpa flag
/// (Heimdall), sama di ketiganya.
fn depth_json(nilai: Option<u64>) -> String {
    nilai.map(|n| n.to_string()).unwrap_or_else(|| "null".to_string())
}

/// Nilai --jobs yang sah: bilangan bulat desimal
/// 1..=16, tanpa tanda, spasi, pecahan, atau
/// karakter lain. Nol, negatif, bukan angka,
/// pecahan, dan di atas 16 semuanya ditolak
/// sebelum apa pun diperiksa/ditulis. Nilai tidak
/// digemakan di pesan error supaya karakter
/// kontrol dari masukan tidak ikut bocor.
fn validasi_jobs(teks: &str) -> Result<u32, String> {
    let rusak = || {
        "waduh, --jobs butuh bilangan bulat 1 sampai 16, mis. --jobs 4 buat mengambil maks 4 sumber bersamaan"
            .to_string()
    };
    if teks.is_empty() || !teks.bytes().all(|b| b.is_ascii_digit()) {
        return Err(rusak());
    }
    match teks.parse::<u32>() {
        Ok(n) if (1..=16).contains(&n) => Ok(n),
        _ => Err(rusak()),
    }
}

/// Jobs efektif sesudah normalisasi real_main:
/// 1 tanpa flag (perilaku lama persis, satu
/// sumber sekali jalan), n dengan --jobs n.
/// Field "jobs" JSON dry-run dan gabung selalu
/// integer ini, bawaan 1.
fn jobs_efektif(args: &Args) -> u32 {
    args.jobs
        .as_deref()
        .and_then(|v| v.parse::<u32>().ok())
        .filter(|n| (1..=16).contains(n))
        .unwrap_or(1)
}

/// Nilai --timeout yang sah: detik bilangan
/// bulat desimal 1..=86400 (Jord), tanpa
/// tanda/spasi/pecahan. Nilai tidak digemakan.
fn validasi_timeout(teks: &str) -> Result<u64, String> {
    let rusak = || {
        "waduh, --timeout butuh detik bilangan bulat 1 sampai 86400, mis. --timeout 30 buat maks 30 detik per sumber remote"
            .to_string()
    };
    if teks.is_empty() || !teks.bytes().all(|b| b.is_ascii_digit()) {
        return Err(rusak());
    }
    match teks.parse::<u64>() {
        Ok(n) if (1..=86_400).contains(&n) => Ok(n),
        _ => Err(rusak()),
    }
}

fn timeout_efektif(args: &Args) -> Option<u64> {
    args.timeout.as_deref().and_then(|v| v.parse::<u64>().ok())
}

fn timeout_json(nilai: Option<u64>) -> String {
    nilai.map(|n| n.to_string()).unwrap_or_else(|| "null".to_string())
}

/// Peringatan stderr sumber lokal bareng
/// --timeout (Vishnu): batas hanya buat fetch
/// remote, sumber lokal diambil seperti biasa.
fn peringatan_timeout_lokal(args: &Args) {
    let Some(n) = timeout_efektif(args) else { return };
    for (i, src) in args.sources.iter().enumerate() {
        let repo = normalkan_repo(&src.repo);
        if sumber_lokal(&repo) {
            eprintln!(
                "hiji: peringatan: --timeout {n} tidak diterapkan ke sumber lokal {} '{}': batas waktu hanya buat mengambil sumber remote",
                i + 1,
                src.repo
            );
        }
    }
}

/// Baca trailer Hiji-Timeout dari footer pesan
/// commit gabungan (Fujin): Some(detik) bila
/// tercatat sah, None tanpa trailer/rusak.
fn baca_timeout_trailer(pesan: &str) -> Option<u64> {
    let footer = pesan.rsplit("\n\n").next().unwrap_or("");
    for baris in footer.lines() {
        if let Some(sisa) = baris.trim().strip_prefix("Hiji-Timeout:") {
            return validasi_timeout(sisa.trim()).ok();
        }
    }
    None
}

fn validasi_retry(teks: &str) -> Result<u64, String> {
    let rusak = || {
        "waduh, --retry butuh bilangan bulat 0 sampai 5, mis. --retry 2 buat maks dua percobaan ulang sesudah percobaan pertama"
            .to_string()
    };
    if teks.is_empty() || !teks.bytes().all(|b| b.is_ascii_digit()) {
        return Err(rusak());
    }
    match teks.parse::<u64>() {
        Ok(n) if n <= 5 => Ok(n),
        _ => Err(rusak()),
    }
}

fn retry_efektif(args: &Args) -> Option<u64> {
    args.retry.as_deref().and_then(|v| v.parse::<u64>().ok())
}

/// Jeda sebelum percobaan ulang ke-n (1-based):
/// 1, 3, 7, 15, 31 detik (Wukong).
fn jeda_retry(percobaan_ulang: u64) -> u64 {
    (1u64 << percobaan_ulang.min(5)) - 1
}

/// Kegagalan pasti tidak diulang (Loki/Sol):
/// auth ditolak, repo/branch tidak ada, shallow.
/// Selain itu dianggap sementara (jaringan,
/// timeout, server) dan layak diulang.
fn kegagalan_pasti(pesan: &str) -> bool {
    let p = pesan.to_lowercase();
    [
        "authentication failed",
        "permission denied",
        "access denied",
        "repository not found",
        "does not appear to be a git repository",
        "remote branch",
        "transport 'file' not allowed",
        "shallow",
        "tidak ada di repo",
    ]
    .iter()
    .any(|t| p.contains(t))
}

fn peringatan_retry_lokal(args: &Args) {
    let Some(n) = retry_efektif(args) else { return };
    for (i, src) in args.sources.iter().enumerate() {
        if sumber_lokal(&normalkan_repo(&src.repo)) {
            eprintln!(
                "hiji: peringatan: --retry {n} tidak diterapkan ke sumber lokal {} '{}': pengulangan hanya buat mengambil sumber remote",
                i + 1,
                src.repo
            );
        }
    }
}

fn baca_retry_trailer(pesan: &str) -> Option<u64> {
    let footer = pesan.rsplit("\n\n").next().unwrap_or("");
    for baris in footer.lines() {
        if let Some(sisa) = baris.trim().strip_prefix("Hiji-Retry:") {
            return validasi_retry(sisa.trim()).ok();
        }
    }
    None
}

fn ip_version_efektif(args: &Args) -> Option<u8> {
    args.ip_version
}

/// Flag git yang diteruskan ke fetch sumber
/// remote persis bentuk pendeknya
/// (Persephone): 4 -> "-4", 6 -> "-6".
fn ip_flag(n: u8) -> &'static str {
    if n == 6 { "-6" } else { "-4" }
}

/// Peringatan stderr satu baris bila
/// --ipv4/--ipv6 diberikan tapi semua sumber
/// lokal: batas keluarga IP hanya buat
/// mengambil sumber remote, gabungan tetap
/// lanjut dan trailer tidak ditulis
/// (Poseidon). Campuran lokal+remote tidak
/// diperingatkan di sini karena batasnya
/// benar-benar diterapkan ke sumber remote.
fn peringatan_ip_lokal(args: &Args) {
    let Some(n) = ip_version_efektif(args) else { return };
    if !args.sources.is_empty()
        && args
            .sources
            .iter()
            .all(|src| sumber_lokal(&normalkan_repo(&src.repo)))
    {
        eprintln!(
            "hiji: peringatan: --ipv{n} tidak diterapkan karena semua sumber lokal: batas keluarga IP hanya buat mengambil sumber remote"
        );
    }
}

/// Hasil probe sumber remote ber- --ipv4/--ipv6:
/// daftar branch (nama, sha head) dan sha
/// HEAD remote bila ada. Branch utama adalah
/// branch yang sha-nya sama dengan sha HEAD;
/// bila beberapa branch menunjuk commit yang
/// sama, yang pertama menurut urutan ref
/// dipakai (commit dan riwayatnya sama,
/// cuma nama branch tercatat yang bisa beda
/// dari HEAD remote).
struct ProbeRemote {
    heads: Vec<(String, String)>,
    head: Option<String>,
}

/// Folder probe sementara yang selalu
/// dibersihkan, sukses maupun gagal.
struct FolderProbe(PathBuf);

impl Drop for FolderProbe {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

/// Baca daftar ref probe dari keluaran
/// for-each-ref "<sha>\t<refname>".
fn baca_ref_probe(teks: &str) -> ProbeRemote {
    let mut heads: Vec<(String, String)> = Vec::new();
    let mut head: Option<String> = None;
    for baris in teks.lines() {
        let Some((sha, refname)) = baris.split_once('\t') else {
            continue;
        };
        if refname == "refs/hiji-probe/HEAD" {
            head = Some(sha.trim().to_string());
        } else if let Some(branch) = refname.strip_prefix("refs/hiji-probe/heads/") {
            heads.push((branch.to_string(), sha.trim().to_string()));
        }
    }
    ProbeRemote { heads, head }
}

/// Probe sumber remote dengan keluarga IP
/// dibatasi. git ls-remote tidak menerima
/// -4/-6 (unknown switch), jadi penentuan
/// branch/head sumber remote tidak boleh
/// lewat ls-remote tanpa batas: sebagai
/// gantinya fetch terbatas -4/-6 ke repo
/// bare sementara (depth 1, blob:none bila
/// server melayani; server yang tidak
/// melayani filter memperingatkan lalu
/// mengirim apa adanya, tetap keluarga IP
/// yang sama, tidak pernah jatuh ke
/// keluarga lain). Probe dibersihkan
/// sesudahnya; --timeout membatasi tiap
/// fetch probe seperti fetch sumbernya.
/// Error timeout diteruskan berawalan
/// HIJI_TIMEOUT: supaya pemanggil
/// memetakannya sama seperti fetch biasa.
fn probe_remote(
    repo: &str,
    ip: u8,
    timeout: Option<u64>,
    format: &str,
) -> Result<ProbeRemote, String> {
    static URUT: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);
    let cap = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_nanos())
        .unwrap_or(0);
    let urut = URUT.fetch_add(1, std::sync::atomic::Ordering::SeqCst);
    let folder = FolderProbe(env::temp_dir().join(format!(
        "hiji-probe-{}-{cap}-{urut}",
        std::process::id()
    )));
    let format_arg = format!("--object-format={format}");
    git(
        &[
            "init",
            "--quiet",
            "--bare",
            &format_arg,
            &folder.0.to_string_lossy(),
        ],
        None,
    )?;
    let ambil = |refspec: &str, depth: bool| -> Result<(), String> {
        let mut args: Vec<&str> = vec!["fetch", "--quiet", "--no-tags", ip_flag(ip)];
        if depth {
            args.push("--depth=1");
        }
        args.push("--filter=blob:none");
        args.push(repo);
        args.push(refspec);
        match timeout {
            Some(detik) => git_timeout(&args, Some(&folder.0), detik).map(|_| ()),
            None => git(&args, Some(&folder.0)).map(|_| ()),
        }
    };
    // Fetch wildcard ber-depth dari repo
    // kosong gagal diam (exit 1 tanpa pesan),
    // padahal repo kosong bukan kegagalan
    // jaringan: ulangi probe tanpa depth,
    // tetap keluarga IP yang sama. Timeout
    // tidak diulang, batasnya tetap berlaku.
    match ambil("+refs/heads/*:refs/hiji-probe/heads/*", true) {
        Ok(()) => {}
        Err(e) if e.starts_with("HIJI_TIMEOUT:") => return Err(e),
        Err(_) => ambil("+refs/heads/*:refs/hiji-probe/heads/*", false)?,
    }
    // HEAD remote yang belum lahir (repo
    // kosong) atau tidak ada bukan kegagalan
    // jaringan: dicatat head None, pemanggil
    // yang memutuskan kosong/tidak ketemu.
    match ambil("+HEAD:refs/hiji-probe/HEAD", true) {
        Ok(()) => {}
        Err(e) if e.contains("couldn't find remote ref HEAD") => {}
        Err(e) => return Err(e),
    }
    let daftar = git(
        &[
            "for-each-ref",
            "--format=%(objectname)%09%(refname)",
            "refs/hiji-probe/",
        ],
        Some(&folder.0),
    )?;
    Ok(baca_ref_probe(&daftar))
}

/// Sha head branch sumber buat dry-run:
/// sumber remote ber- --ipv4/--ipv6 lewat
/// probe terbatas (ls-remote tidak menerima
/// -4/-6), selain itu ls-remote seperti
/// lama persis. None bila branch tidak ada.
fn head_sumber(
    repo: &str,
    branch: &str,
    ip: Option<u8>,
    timeout: Option<u64>,
    format: &str,
) -> Result<Option<String>, String> {
    if let Some(n) = ip.filter(|_| !sumber_lokal(repo)) {
        let probe = probe_remote(repo, n, timeout, format)?;
        return Ok(probe
            .heads
            .into_iter()
            .find(|(nama, _)| nama == branch)
            .map(|(_, sha)| sha));
    }
    let pola = format!("refs/heads/{branch}");
    let hasil = git(&["ls-remote", repo, &pola], None)?;
    Ok(hasil.lines().find_map(|l| {
        let mut bagian = l.split_whitespace();
        let sha = bagian.next()?;
        (bagian.next() == Some(pola.as_str())).then(|| sha.to_string())
    }))
}

/// Sumber ini lokal atau remote buat --depth:
/// folder lokal yang ada berarti lokal (diambil
/// penuh, tidak dipotong); selain itu remote
/// (URL https/ssh/git/file://, scp-like, atau
/// path yang tidak ada dan nanti gagal diambil
/// seperti biasa).
fn sumber_lokal(repo: &str) -> bool {
    Path::new(repo).is_dir()
}

/// Peringatan stderr sumber lokal bareng --depth:
/// depth hanya membatasi fetch remote, sumber
/// lokal diambil penuh dan tidak diubah jadi
/// shallow (Poseidon). Stdout manusia/JSON tidak
/// disentuh; peringatan tetap tampil bareng
/// --quiet karena quiet cuma menekan ringkasan
/// sukses, bukan peringatan.
fn peringatan_depth_lokal(args: &Args) {
    let Some(n) = depth_efektif(args) else { return };
    for (i, src) in args.sources.iter().enumerate() {
        let repo = normalkan_repo(&src.repo);
        if sumber_lokal(&repo) {
            eprintln!(
                "hiji: peringatan: --depth {n} tidak diterapkan ke sumber lokal {} '{}': riwayat lokal diambil penuh, tidak dipotong dan tidak diubah jadi shallow",
                i + 1,
                src.repo
            );
        }
    }
}

/// Baca trailer Hiji-Depth dari blok footer pesan
/// commit gabungan: Some(n) bila tercatat sah,
/// None tanpa trailer atau nilainya rusak.
/// Hanya footer yang dibaca, sama seperti
/// baca_trailer, jadi baris mirip di badan pesan
/// bukan catatan sah (Persephone).
fn baca_depth_trailer(pesan: &str) -> Option<u64> {
    let footer = pesan.rsplit("\n\n").next().unwrap_or("");
    for baris in footer.lines() {
        if let Some(sisa) = baris.trim().strip_prefix("Hiji-Depth:") {
            return validasi_depth(sisa.trim()).ok();
        }
    }
    None
}

/// Repo ini shallow atau tidak, apa adanya dari
/// git; gagal baca dianggap tidak shallow supaya
/// jalur lama yang bicara.
/// Spec --filter yang sah, daftar putih persis
/// (Kratos/Mani): blob:none, tree:0, atau
/// blob:limit=<ukuran> dengan ukuran bilangan
/// bulat positif dan akhiran k/m/g opsional
/// (huruf kecil/besar). Dinormalkan: angka tanpa
/// nol di depan, akhiran huruf kecil. Kosong,
/// spasi, karakter kontrol, awalan strip, dan
/// spec lain apa pun ditolak sebelum menulis;
/// nilai tidak digemakan di pesan error.
fn validasi_filter(teks: &str) -> Result<String, String> {
    let rusak = || {
        "waduh, --filter cuma menerima blob:none, tree:0, atau blob:limit=<ukuran> mis. --filter=blob:none atau --filter=blob:limit=1m"
            .to_string()
    };
    match teks {
        "blob:none" | "tree:0" => return Ok(teks.to_string()),
        _ => {}
    }
    let Some(ukuran) = teks.strip_prefix("blob:limit=") else {
        return Err(rusak());
    };
    let (angka, akhiran) = match ukuran.chars().last() {
        Some(c) if "kmgKMG".contains(c) => (
            &ukuran[..ukuran.len() - 1],
            c.to_ascii_lowercase().to_string(),
        ),
        _ => (ukuran, String::new()),
    };
    if angka.is_empty() || !angka.bytes().all(|b| b.is_ascii_digit()) {
        return Err(rusak());
    }
    match angka.parse::<u64>() {
        Ok(n) if n >= 1 => Ok(format!("blob:limit={n}{akhiran}")),
        _ => Err(rusak()),
    }
}

/// Filter efektif sesudah normalisasi real_main.
fn filter_efektif(args: &Args) -> Option<&str> {
    args.filter.as_deref()
}

/// Field "filter" JSON dry-run, gabung, verify:
/// string spec bila diberikan atau trailer
/// Hiji-Filter tercatat, null tanpa flag (Ran).
fn filter_json(nilai: Option<&str>) -> String {
    nilai.map(json_str).unwrap_or_else(|| "null".to_string())
}

/// Peringatan stderr sumber lokal bareng
/// --filter (Persephone): filter hanya menyaring
/// fetch remote, sumber lokal diambil penuh.
fn peringatan_filter_lokal(args: &Args) {
    let Some(spec) = filter_efektif(args) else { return };
    for (i, src) in args.sources.iter().enumerate() {
        let repo = normalkan_repo(&src.repo);
        if sumber_lokal(&repo) {
            eprintln!(
                "hiji: peringatan: --filter {spec} tidak diterapkan ke sumber lokal {} '{}': isi lokal diambil penuh, tidak disaring",
                i + 1,
                src.repo
            );
        }
    }
}

/// Baca trailer Hiji-Filter dari footer pesan
/// commit gabungan (Heimdall): Some(spec) bila
/// tercatat sah, None tanpa trailer/rusak.
fn baca_filter_trailer(pesan: &str) -> Option<String> {
    let footer = pesan.rsplit("\n\n").next().unwrap_or("");
    for baris in footer.lines() {
        if let Some(sisa) = baris.trim().strip_prefix("Hiji-Filter:") {
            return validasi_filter(sisa.trim()).ok();
        }
    }
    None
}

/// Catat promisor remote buat satu sumber remote
/// yang filternya benar-benar diterapkan, supaya
/// objek yang belum ada bisa diambil susulan
/// dari sumber itu (Osiris). Nama remote
/// hiji-promisor-<label>, url sumber apa adanya.
fn catat_promisor(output: &Path, label: &str, repo: &str, spec: &str) -> Result<(), String> {
    let nama = format!("hiji-promisor-{label}");
    git(&["config", &format!("remote.{nama}.url"), repo], Some(output))?;
    git(&["config", &format!("remote.{nama}.promisor"), "true"], Some(output))?;
    git(
        &["config", &format!("remote.{nama}.partialclonefilter"), spec],
        Some(output),
    )?;
    Ok(())
}

fn repo_shallow(output: &Path) -> bool {
    git(&["rev-parse", "--is-shallow-repository"], Some(output))
        .map(|v| v == "true")
        .unwrap_or(false)
}

/// Daftar commit batas shallow repo output dari
/// berkas shallow-nya; kosong bila tidak shallow
/// atau berkasnya tidak terbaca.
fn batas_shallow(output: &Path) -> Vec<String> {
    let Ok(path) = git(&["rev-parse", "--git-path", "shallow"], Some(output)) else {
        return Vec::new();
    };
    let path = Path::new(path.trim());
    let path = if path.is_absolute() {
        path.to_path_buf()
    } else {
        output.join(path)
    };
    fs::read_to_string(path)
        .map(|isi| {
            isi.lines()
                .map(|l| l.trim().to_string())
                .filter(|l| !l.is_empty())
                .collect()
        })
        .unwrap_or_default()
}

/// Jalankan git, kembalikan stdout. Error berisi stderr git apa adanya.
fn git(args: &[&str], cwd: Option<&Path>) -> Result<String, String> {
    git_env(args, cwd, &[])
}

fn git_env(args: &[&str], cwd: Option<&Path>, envs: &[(&str, &str)]) -> Result<String, String> {
    // Gerbang preflight yang sama: pemeriksaan
    // awal yang menyentuh git sebelum dispatch
    // (mis. format objek sumber lokal) tidak
    // boleh menggantung/menelan vonis
    // git_unavailable; sesudah probe lolos ini
    // cuma membaca hasil tersimpan.
    preflight_git()
        .map_err(|e| format!("waduh, git tidak bisa dijalankan: {e}"))?;
    let mut cmd = Command::new("git");
    cmd.args(args);
    if let Some(dir) = cwd {
        cmd.current_dir(dir);
    }
    cmd.env("GIT_NO_REPLACE_OBJECTS", "1");
    for (k, v) in envs {
        if env::var_os(k).is_none() {
            cmd.env(k, v);
        }
    }
    let out = cmd
        .output()
        .map_err(|e| format!("waduh, git tidak bisa dijalankan: {e}"))?;
    if out.status.success() {
        Ok(String::from_utf8_lossy(&out.stdout).trim().to_string())
    } else {
        let err = String::from_utf8_lossy(&out.stderr).trim().to_string();
        Err(if err.is_empty() {
            format!("waduh, perintah git {} gagal", args.join(" "))
        } else {
            err
        })
    }
}

/// Seperti git_env, tapi environment yang diberikan selalu dipasang,
/// menang lawan environment proses: dipakai buat --author eksplisit,
/// pilihan user di baris perintah tidak boleh kalah diam-diam dari
/// GIT_AUTHOR_NAME yang kebetulan terpasang di shell-nya.
fn git_env_force(args: &[&str], cwd: Option<&Path>, envs: &[(&str, &str)]) -> Result<String, String> {
    // Gerbang preflight yang sama: pemeriksaan
    // awal yang menyentuh git sebelum dispatch
    // (mis. format objek sumber lokal) tidak
    // boleh menggantung/menelan vonis
    // git_unavailable; sesudah probe lolos ini
    // cuma membaca hasil tersimpan.
    preflight_git()
        .map_err(|e| format!("waduh, git tidak bisa dijalankan: {e}"))?;
    let mut cmd = Command::new("git");
    cmd.args(args);
    if let Some(dir) = cwd {
        cmd.current_dir(dir);
    }
    cmd.env("GIT_NO_REPLACE_OBJECTS", "1");
    for (k, v) in envs {
        cmd.env(k, v);
    }
    let out = cmd
        .output()
        .map_err(|e| format!("waduh, git tidak bisa dijalankan: {e}"))?;
    if out.status.success() {
        Ok(String::from_utf8_lossy(&out.stdout).trim().to_string())
    } else {
        let err = String::from_utf8_lossy(&out.stderr).trim().to_string();
        Err(if err.is_empty() {
            format!("waduh, perintah git {} gagal", args.join(" "))
        } else {
            err
        })
    }
}

/// Jalankan git dengan batas waktu detik
/// (--timeout): lewat batas proses git dibunuh
/// lalu ditunggu sampai benar-benar mati, jadi
/// tidak ada proses yatim yang memegang kunci
/// (Izanagi). Error timeout berawalan penanda
/// HIJI_TIMEOUT: supaya pemanggil memetakannya
/// ke pesan + kode fetch_timeout.
fn git_timeout(args: &[&str], cwd: Option<&Path>, detik: u64) -> Result<String, String> {
    let mut cmd = Command::new("git");
    cmd.args(args);
    if let Some(dir) = cwd {
        cmd.current_dir(dir);
    }
    cmd.env("GIT_NO_REPLACE_OBJECTS", "1");
    cmd.stdout(Stdio::piped()).stderr(Stdio::piped());
    let mut anak = cmd
        .spawn()
        .map_err(|e| format!("waduh, git tidak bisa dijalankan: {e}"))?;
    let mulai = std::time::Instant::now();
    let batas = std::time::Duration::from_secs(detik);
    loop {
        match anak.try_wait() {
            Ok(Some(_)) => break,
            Ok(None) => {
                if mulai.elapsed() >= batas {
                    let _ = anak.kill();
                    let _ = anak.wait();
                    return Err(format!("HIJI_TIMEOUT:{detik}"));
                }
                std::thread::sleep(std::time::Duration::from_millis(20));
            }
            Err(e) => return Err(format!("waduh, git tidak bisa dijalankan: {e}")),
        }
    }
    let out = anak
        .wait_with_output()
        .map_err(|e| format!("waduh, git tidak bisa dijalankan: {e}"))?;
    if out.status.success() {
        Ok(String::from_utf8_lossy(&out.stdout).trim().to_string())
    } else {
        let err = String::from_utf8_lossy(&out.stderr).trim().to_string();
        Err(if err.is_empty() {
            format!("waduh, perintah git {} gagal", args.join(" "))
        } else {
            err
        })
    }
}

/// Jalankan git dengan stdin/stdout mentah (byte), buat
/// membaca dan menulis ulang objek commit apa adanya
/// tanpa trim/lossy seperti git().
fn git_bytes(args: &[&str], cwd: Option<&Path>, stdin: Option<&[u8]>) -> Result<Vec<u8>, String> {
    git_bytes_env_force(args, cwd, stdin, &[])
}

/// Seperti git_bytes, tapi environment yang diberikan
/// selalu dipasang: dipakai pindaian LFS verify bundle
/// supaya HOME/config repo sementara yang sama dengan
/// pemeriksaan bundle lain yang berlaku.
fn git_bytes_env_force(
    args: &[&str],
    cwd: Option<&Path>,
    stdin: Option<&[u8]>,
    envs: &[(&str, &str)],
) -> Result<Vec<u8>, String> {
    let mut cmd = Command::new("git");
    cmd.args(args);
    if let Some(dir) = cwd {
        cmd.current_dir(dir);
    }
    cmd.env("GIT_NO_REPLACE_OBJECTS", "1");
    for (k, v) in envs {
        cmd.env(k, v);
    }
    cmd.stdin(Stdio::piped()).stdout(Stdio::piped()).stderr(Stdio::piped());
    let mut anak = cmd
        .spawn()
        .map_err(|e| format!("waduh, git tidak bisa dijalankan: {e}"))?;
    if let Some(data) = stdin {
        anak.stdin
            .take()
            .expect("stdin git terpasang")
            .write_all(data)
            .map_err(|e| format!("waduh, gagal menulis ke git: {e}"))?;
    }
    let out = anak
        .wait_with_output()
        .map_err(|e| format!("waduh, git tidak bisa dijalankan: {e}"))?;
    if out.status.success() {
        Ok(out.stdout)
    } else {
        let err = String::from_utf8_lossy(&out.stderr).trim().to_string();
        Err(if err.is_empty() {
            format!("waduh, perintah git {} gagal", args.join(" "))
        } else {
            err
        })
    }
}

/// Pastikan header "encoding <nama>" persis ada di objek
/// commit mentah. commit-tree lewat -c i18n.commitEncoding
/// sudah menulisnya, kecuali keluarga utf-8 yang dianggap
/// bawaan git lalu dihilangkan; yang hilang disisipkan
/// sesudah baris committer dan objeknya ditulis ulang.
/// Commit bertanda tangan tidak ditulis ulang (tanda
/// tangannya bakal rusak): di situ git hanya menghilangkan
/// utf-8 yang memang bawaan, encoding lain sudah persis.
fn pastikan_header_encoding(output: &Path, sha: &str, encoding: &str) -> Result<String, String> {
    let raw = git_bytes(&["cat-file", "commit", sha], Some(output), None)?;
    let Some(pemisah) = raw.windows(2).position(|w| w == b"\n\n") else {
        return Ok(sha.to_string());
    };
    let kepala = &raw[..pemisah];
    let baris_persis = format!("encoding {encoding}");
    let mut baris: Vec<&[u8]> = kepala.split(|b| *b == b'\n').collect();
    if baris.iter().any(|b| *b == baris_persis.as_bytes()) {
        return Ok(sha.to_string());
    }
    if baris
        .iter()
        .any(|b| b.starts_with(b"gpgsig ") || b.starts_with(b"gpgsig-sha256 "))
    {
        return Ok(sha.to_string());
    }
    baris.retain(|b| !b.starts_with(b"encoding "));
    let posisi = baris
        .iter()
        .position(|b| b.starts_with(b"committer "))
        .map(|i| i + 1)
        .unwrap_or(baris.len());
    baris.insert(posisi, baris_persis.as_bytes());
    let mut baru = baris.join(&b'\n');
    baru.extend_from_slice(&raw[pemisah..]);
    let hasil = git_bytes(
        &["hash-object", "-t", "commit", "-w", "--stdin"],
        Some(output),
        Some(&baru),
    )?;
    Ok(String::from_utf8_lossy(&hasil).trim().to_string())
}

/// Awalan verbatim Windows dari canonicalize
/// (\\?\C:\... atau \\?\UNC\server\share) dibuang
/// jadi bentuk biasa (C:\... atau \\server\share):
/// git membaca bentuk verbatim sebagai nama host
/// remote dan menolaknya (hostname contains invalid
/// characters, terbukti di CI Windows run 29 Des
/// 23.01), sedangkan bentuk biasa adalah path lokal
/// yang sama. Path lain tidak disentuh.
fn buang_awalan_verbatim_windows(path: &str) -> String {
    if let Some(sisa) = path.strip_prefix(r"\\?\UNC\") {
        return format!(r"\\{sisa}");
    }
    if let Some(sisa) = path.strip_prefix(r"\\?\") {
        return sisa.to_string();
    }
    path.to_string()
}

/// Path lokal yang ada dibuat absolut supaya aman setelah pindah folder.
/// URL dibiarkan apa adanya.
fn normalkan_repo(repo: &str) -> String {
    let p = Path::new(repo);
    if p.exists() {
        if let Ok(abs) = fs::canonicalize(p) {
            return buang_awalan_verbatim_windows(&abs.to_string_lossy());
        }
    }
    repo.to_string()
}

/// Path absolut ternormalisasi buat perbandingan
/// guard: bagian yang sudah ada di-canonicalize
/// (symlink ikut), sisanya ditempel apa adanya
/// sesudah . dan .. dilipat.
fn path_absolut(path: &Path) -> PathBuf {
    path_absolut_dalam(path, 0)
}

fn path_absolut_dalam(path: &Path, dalam: usize) -> PathBuf {
    let absolut = if path.is_absolute() {
        path.to_path_buf()
    } else {
        env::current_dir()
            .unwrap_or_else(|_| PathBuf::from("."))
            .join(path)
    };
    let mut bersih = PathBuf::new();
    for komponen in absolut.components() {
        match komponen {
            std::path::Component::CurDir => {}
            std::path::Component::ParentDir => {
                bersih.pop();
            }
            lain => bersih.push(lain.as_os_str()),
        }
    }
    // Canonicalize awalan terpanjang yang ada supaya
    // symlink di tengah path ikut terhitung.
    let mut awalan = bersih.clone();
    let mut sisa: Vec<std::ffi::OsString> = Vec::new();
    loop {
        if let Ok(kanon) = fs::canonicalize(&awalan) {
            let mut hasil = kanon;
            for bagian in sisa.iter().rev() {
                hasil.push(bagian);
            }
            return PathBuf::from(buang_awalan_verbatim_windows(
                &hasil.to_string_lossy(),
            ));
        }
        // Symlink menggantung (target belum ada) tidak
        // bisa di-canonicalize, tapi tujuan nyatanya
        // tetap harus ikut perbandingan guard: ikuti
        // tautannya secara leksikal lalu normalkan
        // ulang. Batas kedalaman buat lingkaran symlink.
        if dalam < 40 {
            if let Ok(meta) = fs::symlink_metadata(&awalan) {
                if meta.file_type().is_symlink() {
                    if let Ok(target) = fs::read_link(&awalan) {
                        let mut gabung = if target.is_absolute() {
                            target
                        } else {
                            awalan
                                .parent()
                                .map(|induk| induk.join(&target))
                                .unwrap_or(target)
                        };
                        for bagian in sisa.iter().rev() {
                            gabung.push(bagian);
                        }
                        return path_absolut_dalam(&gabung, dalam + 1);
                    }
                }
            }
        }
        match awalan.file_name() {
            Some(nama) => {
                sisa.push(nama.to_os_string());
                awalan.pop();
            }
            None => return bersih,
        }
    }
}

/// Output sama dengan atau di dalam repo sumber lokal
/// ditolak sebelum menulis: gabungan tidak boleh
/// menimpa/mengotori sumbernya sendiri. Sumber
/// remote atau yang tidak ada sebagai folder lokal
/// dilewati, jalur error lamanya yang bicara.
fn output_di_dalam_sumber(output: &Path, sources: &[Source]) -> Option<String> {
    let output_abs = path_absolut(output);
    for src in sources {
        let repo = normalkan_repo(&src.repo);
        if !Path::new(&repo).is_dir() {
            continue;
        }
        let sumber_abs = path_absolut(Path::new(&repo));
        if output_abs == sumber_abs || output_abs.starts_with(&sumber_abs) {
            return Some(src.repo.clone());
        }
    }
    None
}

/// Nama folder default dari nama repo: ambil segmen terakhir, buang akhiran .git.
fn nama_default(repo: &str) -> String {
    let bersih = repo.trim_end_matches('/');
    let bersih = bersih.strip_suffix(".git").unwrap_or(bersih);
    let segmen = bersih
        .rsplit(['/', ':'])
        .next()
        .unwrap_or("repo")
        .trim();
    let mut nama: String = segmen
        .chars()
        .map(|c| {
            if c.is_alphanumeric() || c == '-' || c == '_' || c == '.' {
                c
            } else {
                '-'
            }
        })
        .collect();
    while nama.starts_with('.') || nama.starts_with('-') {
        nama.remove(0);
    }
    if nama.is_empty() || nama == ".git" {
        "repo".to_string()
    } else {
        nama
    }
}

/// Nama folder tujuan yang tidak portabel
/// (sejak 0.78.0, tim Zeus+Aegir+Ra): yang
/// diperiksa nama tujuan akhir sesudah pemetaan
/// --nama dan penurunan nama dari repo atau URL
/// (Ares/Gna), bukan nama mentah sumber, dan
/// hanya nama folder hasil gabungan itu, bukan
/// isi pohon sumber seperti .gitmodules
/// (Hephaestus). Ditolak sebelum apa pun
/// ditulis, juga di Linux, dengan kode lama
/// invalid_folder_name (Poseidon): .git dalam
/// kapitalisasi apa pun (yang persis huruf
/// kecil sudah ditolak sebelum ini, sekarang
/// .GIT/.Git ikut), nama cadangan Windows
/// CON/PRN/AUX/NUL/COM1-9/LPT1-9 tanpa peka
/// kapital termasuk dengan ekstensi seperti
/// con.txt atau NUL.tar.gz (batang sebelum
/// titik pertama yang dibandingkan), nama
/// berakhir titik atau spasi yang di Windows
/// terpotong diam-diam, dan sejak 0.79.0 juga
/// nama berisi karakter yang dilarang Windows
/// di nama berkas (< > : " | ? *) serta nama
/// perangkat konsol CONIN$/CONOUT$ tanpa peka
/// kapital termasuk berekstensi seperti
/// conout$.txt (Ares/Poseidon/Gna), dan sejak
/// 0.81.0 nama berisi karakter tak terlihat
/// pengatur arah teks/zero-width daftar
/// eksplisit di validasi_nama, diperluas
/// 0.82.0 ke karakter tak terlihat/kosong
/// lain dan variation selector di awal nama. Karakter
/// kontrol sudah ditolak di cabang pertama di
/// semua mode sejak sebelum ini, jadi tidak
/// didobel di sini. Nama mirip tapi sah seperti
/// console, con-foo, conin, conout, com10,
/// spasi di tengah, dan Unicode tetap lolos:
/// yang dibandingkan nama cadangan utuh dan
/// karakter terlarang persis, bukan awalan
/// atau kemiripan (Fuxi). COM0/LPT0 lolos:
/// daftar nama cadangan Win32 hanya memuat
/// COM1-9/LPT1-9, COM0/LPT0 hanya diblokir
/// layanan sinkronisasi tertentu. Sejak
/// 0.83.0 nama yang sesudah normalisasi
/// kompatibilitas NFKC persis menjadi .git
/// atau nama cadangan itu (termasuk batang
/// berekstensi, mis. huruf lebar penuh
/// \u{ff23}\u{ff2f}\u{ff2e}.txt, COM\u{b9}.log,
/// \u{ff0e}\u{ff47}\u{ff49}\u{ff54}) ikut ditolak
/// invalid_folder_name sebelum menulis, pesan
/// menyebut bentuk NFKC-nya karena nama aslinya
/// sendiri bukan nama cadangan (Poseidon/Fuxi);
/// NFKC hanya kunci perbandingan, nama asli
/// tidak pernah ditulis ulang (Hephaestus).
/// Nama lebar penuh/beraksen yang hasil
/// NFKC-nya bukan cadangan (mis.
/// \u{ff52}\u{ff45}\u{ff50}\u{ff4f}, caf\u{e9}),
/// COM0/LPT0, dan COM\u{b9}\u{2070} yang menjadi
/// COM10 tetap lolos: yang ditolak kesetaraan
/// persis hasil NFKC, bukan kemiripan sebagian
/// atau pemakaian Unicode-nya (Gna/Isis).
/// Sejak 0.84.0 nama yang bentuk NFKC-nya
/// mengandung karakter terlarang Windows
/// (< > : " | ? * / \) atau berakhir titik/
/// spasi ikut ditolak invalid_folder_name
/// sebelum menulis (mis. a\u{ff1f}b menjadi
/// a?b, a\u{ff0e} menjadi a., dan
/// a\u{ff0f}..\u{ff0f}.git menjadi a/../.git,
/// masukan Tefnut), pesan menyebut nama asli
/// dan bentuk NFKC-nya. Pemeriksaan ini jalan
/// sesudah aturan lama (karakter terlarang/
/// titik-spasi ekor mentah, cadangan mentah
/// dan sesudah NFKC), jadi nama yang sudah
/// ditolak aturan lama tetap dapat pesan lama
/// yang persis, tidak didobel pesan NFKC yang
/// membingungkan. Nama lebar penuh yang hasil
/// NFKC-nya sah tetap lolos apa adanya, dan
/// nama turunan yang sudah direduksi penurunan
/// lama (mis. a\u{ff1f}b dari URL menjadi a-b)
/// tidak berubah perilakunya karena yang
/// diperiksa tetap nama tujuan akhir.
/// Pemeriksaan portabel ini tidak
/// ikut --verify (hasil lama yang sudah ada
/// tetap bisa diverifikasi apa adanya);
/// penolakan lama yang persis ".git" tetap
/// berlaku di semua mode seperti sebelumnya.
/// Batang nama (sebelum titik pertama) adalah
/// nama cadangan Windows persis, tanpa peka
/// kapital: CON/PRN/AUX/NUL/COM1-9/LPT1-9 dan
/// perangkat konsol CONIN$/CONOUT$. COM0/LPT0
/// dan COM10 bukan cadangan Win32.
fn nama_cadangan_windows(batang: &str) -> bool {
    ["CON", "PRN", "AUX", "NUL", "CONIN$", "CONOUT$"]
        .iter()
        .any(|c| batang.eq_ignore_ascii_case(c))
        || (batang.len() == 4
            && batang.is_ascii()
            && (batang[..3].eq_ignore_ascii_case("COM")
                || batang[..3].eq_ignore_ascii_case("LPT"))
            && matches!(batang.as_bytes()[3], b'1'..=b'9'))
}

fn validasi_nama(nama: &str, label: &str, portabel: bool) -> Result<(), String> {
    if nama.is_empty()
        || nama == "."
        || nama == ".."
        || nama.contains('/')
        || nama.contains('\\')
        || nama.chars().any(|c| c.is_control())
    {
        return Err(format!(
            "waduh, nama folder {label} '{nama}' tidak valid, pakai satu nama folder saja tanpa garis miring"
        ));
    }
    if nama.eq_ignore_ascii_case(".git") && (portabel || nama == ".git") {
        return Err(format!(
            "waduh, nama folder {label} '{nama}' tidak portabel: '.git' dalam kapitalisasi apa pun adalah folder metadata git hasil gabungan, kasih nama folder lain ya, tidak ada yang kuubah"
        ));
    }
    if portabel {
        // Karakter tak terlihat/kosong (sejak
        // 0.81.0, diperluas 0.82.0, tim
        // Zeus+Aegir+Ra): daftar code point
        // eksplisit saja, tidak dibuang/disanitasi
        // diam-diam (Hephaestus), pesan menyebut
        // code point dan posisinya karena glyph-nya
        // tidak kelihatan (Poseidon/Fuxi). Sebagian
        // karakter ini punya fungsi ortografi sah
        // di konteks lain; penolakan di nama folder
        // tujuan ini pilihan kejelasan/portabilitas
        // nama, bukan deteksi penipuan atau
        // anti-penyamaran lengkap (Hephaestus).
        // ZWNJ/ZWJ (U+200C/U+200D) sah di tengah
        // nama buat ortografi Persia/Arab/Indic dan
        // emoji gabungan, jadi hanya ditolak di
        // ujung nama (Hephaestus/Isis); variation
        // selector (U+FE00-U+FE0F, U+E0100-U+E01EF)
        // hanya ditolak bila yatim: di awal nama,
        // sesudah spasi/titik/hubung/garis bawah,
        // atau sesudah VS/ZWNJ/ZWJ lain, karena
        // tanpa karakter dasar sebelumnya tidak ada
        // yang diubah tampilannya; sesudah karakter
        // dasar tetap lolos. Tanda gabung
        // (combining mark, tabel Unicode crate yang
        // sama) juga hanya ditolak bila yatim di
        // awal/sesudah pemisah itu; menempel pada
        // huruf dasar (aksen NFD) tetap lolos
        // (Tefnut/Gna). Aksara kanan-ke-kiri polos
        // tanpa kontrol tetap lolos.
        let aksara: Vec<char> = nama.chars().collect();
        let jumlah = aksara.len();
        if let Some((i, k)) = aksara.iter().enumerate().find(|(i, c)| {
            let c = **c;
            let sebelum = if *i == 0 { None } else { Some(aksara[i - 1]) };
            let yatim = matches!(sebelum, None | Some(' ' | '.' | '-' | '_'));
            matches!(
                c,
                '\u{ad}'
                    | '\u{34f}'
                    | '\u{61c}'
                    | '\u{115f}'
                    | '\u{1160}'
                    | '\u{17b4}'
                    | '\u{17b5}'
                    | '\u{180b}'..='\u{180f}'
                    | '\u{200b}'
                    | '\u{200e}'
                    | '\u{200f}'
                    | '\u{202a}'..='\u{202e}'
                    | '\u{2060}'
                    | '\u{2066}'..='\u{206f}'
                    | '\u{3164}'
                    | '\u{feff}'
                    | '\u{ffa0}'
            ) || (matches!(c, '\u{200c}' | '\u{200d}')
                && (*i == 0 || *i + 1 == jumlah))
                || (matches!(
                        c,
                        '\u{fe00}'..='\u{fe0f}'
                            | '\u{e0100}'..='\u{e01ef}'
                    ) && (yatim
                        || matches!(
                            sebelum,
                            Some('\u{200c}' | '\u{200d}')
                        )
                        || matches!(
                            sebelum,
                            Some('\u{fe00}'..='\u{fe0f}'
                                | '\u{e0100}'..='\u{e01ef}')
                        )))
                || (yatim
                    && unicode_normalization::char::is_combining_mark(c))
        }) {
            return Err(format!(
                "waduh, nama folder {label} '{nama}' tidak portabel: karakter tak terlihat U+{:04X} di posisi {} bisa menyamar nama folder di terminal dan log; kasih nama folder lain ya, tidak ada yang kuubah",
                *k as u32,
                i + 1
            ));
        }
        if let Some(k) = nama
            .chars()
            .find(|c| matches!(c, '<' | '>' | ':' | '"' | '|' | '?' | '*'))
        {
            return Err(format!(
                "waduh, nama folder {label} '{nama}' tidak portabel: karakter '{k}' dilarang Windows di nama berkas (< > : \" | ? *), hasil gabungannya tidak bisa dibuka di sana; kasih nama folder lain ya, tidak ada yang kuubah"
            ));
        }
        let batang = nama.split('.').next().unwrap_or(nama);
        if nama_cadangan_windows(batang) {
            return Err(format!(
                "waduh, nama folder {label} '{nama}' tidak portabel: '{batang}' adalah nama cadangan Windows (CON/PRN/AUX/NUL/COM1-9/LPT1-9/CONIN$/CONOUT$, ekstensi tidak menolong), hasil gabungannya tidak bisa dibuka di sana; kasih nama folder lain ya, tidak ada yang kuubah"
            ));
        }
        // Nama yang baru menjadi .git/cadangan
        // sesudah NFKC (sejak 0.83.0): batang
        // sebelum titik pertama yang dibandingkan
        // buat cadangan, kesetaraan persis buat
        // .git, kapitalisasi tidak peka, dan
        // titik/spasi ekor hasil NFKC ikut
        // dilipat karena Windows memotongnya
        // diam-diam. Bentuk polos yang sama
        // persis sudah ditolak cabang di atas.
        // Bentuk NFKC yang sama dipakai lagi di
        // bawah buat karakter terlarang dan
        // titik/spasi ekor sesudah NFKC (0.84.0).
        // Nama yang baru menjadi .git/cadangan
        // sesudah pemetaan confusable (sejak
        // 0.87.0, Tefnut): mis. c Kiril + "on"
        // tampak persis CON di terminal. Hanya
        // kesetaraan persis sesudah pemetaan,
        // nama Kiril/Yunani lain tetap lolos.
        let bentuk_confusable =
            petakan_confusable(&lipatan_penuh(nama));
        if bentuk_confusable != lipatan_penuh(nama) {
            let batang_confusable = bentuk_confusable
                .split('.')
                .next()
                .unwrap_or(&bentuk_confusable);
            let utuh_confusable = bentuk_confusable
                .trim_end_matches(['.', ' ']);
            if utuh_confusable == ".git"
                || nama_cadangan_windows(batang_confusable)
            {
                return Err(format!(
                    "waduh, nama folder {label} '{nama}' tidak portabel: sesudah pemetaan huruf mirip (confusable) Kiril/Yunani ke Latin namanya menjadi '{bentuk_confusable}', setara nama cadangan Windows atau '.git' (CON/PRN/AUX/NUL/COM1-9/LPT1-9/CONIN$/CONOUT$, ekstensi tidak menolong) dan tampak sama di terminal; kasih nama folder lain ya, tidak ada yang kuubah"
                ));
            }
        }
        let bentuk_nfkc: String = nama.nfkc().collect();
        if bentuk_nfkc != nama {
            let batang_nfkc = bentuk_nfkc
                .split('.')
                .next()
                .unwrap_or(&bentuk_nfkc)
                .trim_end_matches(' ');
            let utuh_nfkc =
                bentuk_nfkc.trim_end_matches(['.', ' ']);
            if utuh_nfkc.eq_ignore_ascii_case(".git")
                || nama_cadangan_windows(batang_nfkc)
            {
                return Err(format!(
                    "waduh, nama folder {label} '{nama}' tidak portabel: sesudah normalisasi NFKC namanya menjadi '{bentuk_nfkc}', setara nama cadangan Windows atau '.git' (CON/PRN/AUX/NUL/COM1-9/LPT1-9/CONIN$/CONOUT$, ekstensi tidak menolong), hasil gabungannya tidak bisa dibuka di sana; kasih nama folder lain ya, tidak ada yang kuubah"
                ));
            }
        }
        if nama.ends_with('.') || nama.ends_with(' ') {
            return Err(format!(
                "waduh, nama folder {label} '{nama}' tidak portabel: nama berakhir titik atau spasi terpotong diam-diam di Windows; kasih nama folder lain ya, tidak ada yang kuubah"
            ));
        }
        // Karakter terlarang dan titik/spasi
        // ekor yang baru muncul sesudah NFKC
        // (sejak 0.84.0, masukan Tefnut): mis.
        // a\u{ff1f}b menjadi a?b, a\u{ff0e}
        // menjadi a., a\u{ff0f}..\u{ff0f}.git
        // menjadi a/../.git. Sengaja sesudah
        // semua aturan lama di atas, jadi nama
        // yang sudah ditolak aturan lama (mis.
        // a?b atau foo. mentah) tetap dapat
        // pesan lama persis dan tidak didobel
        // pesan NFKC; bentuk yang sama persis
        // dengan nama aslinya juga sudah
        // tercakup aturan lama itu. Nama lebar
        // penuh yang hasil NFKC-nya sah lolos
        // apa adanya: NFKC hanya kunci
        // perbandingan, tidak pernah ditulis.
        if bentuk_nfkc != nama {
            if let Some(k) = bentuk_nfkc.chars().find(|c| {
                matches!(
                    c,
                    '<' | '>' | ':' | '"' | '|' | '?' | '*' | '/' | '\\'
                )
            }) {
                return Err(format!(
                    "waduh, nama folder {label} '{nama}' tidak portabel: sesudah normalisasi NFKC namanya menjadi '{bentuk_nfkc}', yang mengandung karakter '{k}' yang dilarang Windows di nama berkas (< > : \" | ? * / \\), hasil gabungannya tidak bisa dibuka di sana; kasih nama folder lain ya, tidak ada yang kuubah"
                ));
            }
            if bentuk_nfkc.ends_with('.') || bentuk_nfkc.ends_with(' ') {
                return Err(format!(
                    "waduh, nama folder {label} '{nama}' tidak portabel: sesudah normalisasi NFKC namanya menjadi '{bentuk_nfkc}', yang berakhir titik atau spasi yang terpotong diam-diam di Windows; kasih nama folder lain ya, tidak ada yang kuubah"
                ));
            }
        }
    }
    Ok(())
}

/// Jenis bentrok antar nama folder tujuan akhir:
/// hanya kapitalisasi, hanya normalisasi, atau
/// keduanya. Jenis menentukan kode galat dan
/// redaksi pesan, supaya pasangan yang beda byte
/// tidak diklaim hanya beda kapital (Poseidon).
#[derive(Debug, PartialEq, Eq)]
enum BentrokNama {
    Kapital,
    Normalisasi,
    NormalisasiDanKapital,
    Confusable,
}

/// Bentuk NFKC satu nama, hanya sebagai kunci
/// perbandingan: byte nama pengguna tidak pernah
/// diubah, diganti, atau ditulis ulang, dan nama
/// tunggal yang bentuk NFKC-nya berubah tetap
/// lolos apa adanya selama tidak bentrok dan
/// tidak kena aturan portabel lama
/// (Hephaestus/Apollo).
fn bentuk_nfkc(nama: &str) -> String {
    nama.nfkc().collect()
}

/// Lipatan kapital penuh Unicode satu nama
/// (sejak 0.86.0): bukan huruf kecil biasa,
/// jadi \u{df} dan \u{1e9e} sama-sama menjadi
/// ss, sigma akhir \u{3c2} dan sigma kapital
/// \u{3a3} sama-sama menjadi \u{3c3}, dan
/// bentuk yang hasil lipatannya lebih dari
/// satu huruf ikut tertangkap. Dihitung crate
/// caseless (tabel CaseFolding Unicode 16.0.0,
/// dijaga tes versi_unicode_tabel_lipatan
/// supaya README ikut diperbarui bila crate
/// naik): tabel lipatan bukan hal yang aman
/// ditulis dan dirawat tangan, sama seperti
/// tabel normalisasi. Huruf kecil std sesudah
/// lipatan tidak mengubah pasangan yang sama
/// sesudah lipatan penuh (hasil lipatan yang
/// masih kapital, mis. Cherokee, sama-sama
/// diturunkan di kedua nama), dan menutup
/// huruf yang lahir sesudah tabel caseless
/// supaya pasangan kapital barunya tetap
/// tertangkap sederhana. Hanya kunci
/// perbandingan: nama tunggal tidak pernah
/// ditulis ulang menjadi bentuk lipatannya.
fn lipatan_penuh(nama: &str) -> String {
    caseless::default_case_fold_str(nama).to_lowercase()
}

/// Kunci bentrok satu nama: NFKC, lalu lipatan
/// kapital penuh, lalu NFKC lagi supaya hasil
/// pelipatan yang berbentuk terurai atau
/// kompatibilitas ikut ternormalisasi. Hanya
/// kunci perbandingan, tidak pernah ditulis.
fn kunci_bentrok_nama(nama: &str) -> String {
    lipatan_penuh(&bentuk_nfkc(nama))
        .as_str()
        .nfkc()
        .collect()
}

/// Tabel confusable eksplisit terbatas
/// (sejak 0.87.0, tim Zeus+Aegir+Ra): huruf
/// mirip umum Kiril dan Yunani dipetakan ke
/// huruf Latin yang menyerupainya, sesudah
/// NFKC dan lipatan kapital penuh jadi cukup
/// bentuk kecilnya. Ini BUKAN skeleton
/// Unicode penuh (UTS #39): pasangan di luar
/// tabel ini tetap lolos dan ditulis jujur
/// di README (Gna). Digit/tanda mirip sesama
/// ASCII (l/1/I, O/0) di luar cakupan (Isis).
/// Tabel statis kecil, tanpa dependensi baru
/// (Fuxi). Hanya kunci perbandingan: nama
/// tunggal yang tidak bentrok tidak pernah
/// ditulis ulang (Poseidon).
const CONFUSABLE: &[(char, char)] = &[
    // Kiril yang menyerupai Latin
    ('\u{430}', 'a'), ('\u{435}', 'e'), ('\u{43e}', 'o'),
    ('\u{440}', 'p'), ('\u{441}', 'c'), ('\u{445}', 'x'),
    ('\u{443}', 'y'), ('\u{43a}', 'k'), ('\u{43c}', 'm'),
    ('\u{43d}', 'h'), ('\u{432}', 'b'), ('\u{442}', 't'),
    ('\u{456}', 'i'), ('\u{458}', 'j'), ('\u{455}', 's'),
    ('\u{4bb}', 'h'), ('\u{450}', 'e'),
    // Yunani yang menyerupai Latin
    ('\u{3b1}', 'a'), ('\u{3b5}', 'e'), ('\u{3bf}', 'o'),
    ('\u{3c1}', 'p'), ('\u{3c4}', 't'), ('\u{3bd}', 'v'),
    ('\u{3ba}', 'k'), ('\u{3c7}', 'x'), ('\u{3b9}', 'i'),
    ('\u{3c5}', 'u'), ('\u{3c9}', 'w'),
];

fn petakan_confusable(nama: &str) -> String {
    nama.chars()
        .map(|c| {
            CONFUSABLE
                .iter()
                .find(|(dari, _)| *dari == c)
                .map(|(_, ke)| *ke)
                .unwrap_or(c)
        })
        .collect()
}

/// Kunci confusable: pipa yang sama dengan
/// kunci bentrok (NFKC, lipatan kapital
/// penuh, NFKC) lalu pemetaan tabel di atas
/// (Hephaestus), jadi pasangan yang juga
/// beda kapitalisasi atau normalisasi tetap
/// tertangkap sebagai confusable bila
/// pemetaannya yang menyamakan.
fn kunci_confusable(nama: &str) -> String {
    petakan_confusable(&kunci_bentrok_nama(nama))
}

/// Daftar code point satu nama buat pesan galat:
/// dua nama yang sama sesudah normalisasi tampak
/// persis sama di terminal, jadi glyph saja tidak
/// cukup buat membedakannya (Fuxi/Isis).
fn daftar_codepoint(nama: &str) -> String {
    nama.chars()
        .map(|c| format!("U+{:04X}", c as u32))
        .collect::<Vec<_>>()
        .join(" ")
}

/// Bentrok antar nama folder tujuan akhir
/// (kapital sejak 0.77.0, normalisasi Unicode
/// sejak 0.80.0, ekuivalensi kompatibilitas
/// NFKC antar nama sejak 0.85.0, lipatan
/// kapital penuh sejak 0.86.0, tim
/// Zeus+Aegir+Ra): dua folder
/// sumber yang namanya hanya beda kapitalisasi
/// (mis. Foo dan foo) bertabrakan di filesystem
/// yang tidak peka kapitalisasi (bawaan Windows
/// dan macOS), dan dua nama yang sama sesudah
/// normalisasi NFKC (mis. caf\u{e9} dengan U+00E9
/// tunggal lawan cafe + aksen gabung U+0301,
/// ligatur \u{fb01}le lawan file, atau lebar
/// penuh \u{ff21}\u{ff30}\u{ff29} lawan api)
/// bertabrakan di filesystem yang tidak peka
/// normalisasi (bawaan macOS) atau alat yang
/// menerapkan normalisasi kompatibilitas, jadi
/// hasil
/// gabungan tidak portabel dan ditolak sebelum
/// apa pun ditulis, juga di Linux tempat kedua
/// nama sebenarnya sah berdampingan: penolakan
/// ini pilihan portabilitas, bukan kebenaran
/// universal (Hephaestus). Yang dibandingkan
/// nama tujuan akhir sesudah pemetaan --nama
/// (termasuk --nama-a/--nama-b) dan penurunan
/// nama dari repo atau URL atau --from, bukan
/// nama mentah sumber (Gna/Fuxi); folder
/// --output tidak ikut dibandingkan
/// (Hephaestus). Nama turunan sudah direduksi
/// penurunan lama ke huruf/angka/-/_/. sehingga
/// aksen gabung di nama folder sumber menjadi
/// '-' dan tidak lagi bentrok; yang ditolak
/// hanya bentrok nama tujuan akhirnya.
/// Normalisasi hanya kunci perbandingan:
/// nama tunggal berbentuk NFD atau yang bentuk
/// NFKC-nya berubah (mis. ligatur atau lebar
/// penuh) yang tidak bentrok diterima persis
/// byte-nya tanpa diubah, selama tidak kena
/// aturan portabel lama soal nama cadangan
/// Windows, .git, dan karakter terlarang
/// (Apollo/Hephaestus). NFKC dihitung crate
/// unicode-normalization (tabel Unicode 18.0.0,
/// dijaga tes versi_unicode_tabel_normalisasi
/// supaya README ikut diperbarui bila crate
/// naik): keputusan lama di 0.77.0 bahwa
/// dependensi buat normalisasi tidak sepadan
/// gugur begitu penolakan normalisasi jadi
/// fitur wajib, karena tabel dekomposisi dan
/// komposisi bukan hal yang aman ditulis dan
/// dirawat tangan. Sejak 0.86.0 lipatan
/// kapitalnya lipatan penuh Unicode, bukan
/// huruf kecil biasa: \u{df} lawan ss, \u{1e9e}
/// lawan ss, stra\u{df}e lawan STRASSE, sigma
/// akhir \u{3c2} lawan \u{3c3}, dan \u{3a3} lawan
/// \u{3c2} ditolak sebagai bentrok kapital,
/// karena alat dan filesystem yang melipat
/// kapital penuh memperlakukan keduanya satu
/// nama. Lipatan hanya kunci perbandingan:
/// nama tunggal \u{df} atau \u{3c2} yang tidak
/// bentrok lolos persis byte-nya, tidak
/// ditulis ulang menjadi ss atau \u{3c3}.
/// Batas jujur: ekuivalensi kanonis dan
/// kompatibilitas NFKC, lipatan kapital
/// penuh, dan sejak 0.87.0 tabel confusable
/// eksplisit terbatas Kiril/Yunani lawan
/// Latin (bukan skeleton Unicode penuh;
/// pasangan di luar tabel tetap lolos). Pasangan yang hanya sama
/// sesudah NFKC sekaligus pelipatan kapital
/// (mis. \u{c9} lawan e + U+0301, atau lebar
/// penuh \u{ff21}\u{ff30}\u{ff29} lawan api) ikut
/// ditolak sebagai bentrok normalisasi
/// (Tefnut/Isis).
/// Nama yang sama persis bukan urusan fungsi
/// ini: duplikat persis dan bentrok nama persis
/// diperiksa lebih dulu dengan kodenya sendiri.
/// Balikan pasangan nama pertama yang
/// bertabrakan, urutan sumber, beserta jenisnya.
fn bentrok_nama_tujuan(
    nama: &[String],
) -> Option<(&str, &str, BentrokNama)> {
    let kunci = kunci_bentrok_nama;
    let mut terlihat: Vec<(String, &str)> = Vec::new();
    for calon in nama {
        let kunci_calon = kunci(calon);
        match terlihat.iter().find(|(k, _)| *k == kunci_calon) {
            Some((_, lama)) if *lama != calon.as_str() => {
                // Klasifikasi menjaga kode lama:
                // pasangan yang juga butuh NFKC
                // buat jadi sama (bentuk NFKC salah
                // satu nama berubah, mis. ligatur
                // lawan kapital semua atau lebar
                // penuh SS lawan \u{df}) tetap bentrok
                // normalisasi, bukan digeser jadi
                // bentrok kapital hanya karena
                // lipatan penuhnya juga sama.
                // Bentrok kapital murni: sama
                // sesudah huruf kecil lama, atau
                // sama sesudah lipatan penuh tanpa
                // NFKC mengubah nama mana pun
                // (\u{df} lawan ss, \u{3c2} lawan
                // \u{3c3}).
                let jenis = if bentuk_nfkc(lama) == bentuk_nfkc(calon) {
                    BentrokNama::Normalisasi
                } else if lama.to_lowercase() == calon.to_lowercase()
                    || (lipatan_penuh(lama) == lipatan_penuh(calon)
                        && bentuk_nfkc(lama) == *lama
                        && bentuk_nfkc(calon) == calon.as_str())
                {
                    BentrokNama::Kapital
                } else {
                    BentrokNama::NormalisasiDanKapital
                };
                return Some((lama, calon, jenis));
            }
            Some(_) => {}
            None => terlihat.push((kunci_calon, calon)),
        }
    }
    // Putaran confusable (sejak 0.87.0) hanya
    // bila putaran kapital/normalisasi bersih,
    // jadi kode pasangan lama tidak bergeser.
    // Bentrok hanya bila pemetaan tabel yang
    // menyamakan: nama Kiril/Yunani utuh tanpa
    // pasangan yang sama sesudah pemetaan
    // tetap lolos (Poseidon).
    let mut terlihat: Vec<(String, &str)> = Vec::new();
    for calon in nama {
        let kunci_calon = kunci_confusable(calon);
        match terlihat.iter().find(|(k, _)| *k == kunci_calon) {
            Some((_, lama)) if *lama != calon.as_str() => {
                return Some((lama, calon, BentrokNama::Confusable));
            }
            Some(_) => {}
            None => terlihat.push((kunci_calon, calon)),
        }
    }
    None
}

/// Tentukan branch: yang diminta dicek keberadaannya,
/// kalau tidak diminta ambil branch utama dari HEAD sumber.
fn tentukan_branch(
    repo: &str,
    diminta: &Option<String>,
    label: &str,
    timeout: Option<u64>,
    ip: Option<u8>,
    format: &str,
) -> Result<String, String> {
    // --ipv4/--ipv6 sumber remote: penentuan
    // branch juga dibatasi keluarga IP yang
    // sama, lewat probe fetch terbatas
    // karena git ls-remote tidak menerima
    // -4/-6 (Persephone/Takemikazuchi).
    // Sumber lokal tidak kena dan jalan
    // ls-remote lokal seperti lama persis.
    if let Some(n) = ip.filter(|_| !sumber_lokal(repo)) {
        let probe = probe_remote(repo, n, timeout, format).map_err(|e| {
            if e.starts_with("HIJI_TIMEOUT:") {
                let detik = timeout.unwrap_or(0);
                format!(
                    "waduh, mengambil repo {label} '{repo}' melewati --timeout {detik} detik, fetch-nya diputus; hiji tidak diam-diam mengulang tanpa batas waktu"
                )
            } else {
                format!(
                    "waduh, repo {label} '{repo}' tidak ditemukan atau tidak bisa diakses: {e}"
                )
            }
        })?;
        if let Some(branch) = diminta {
            if probe.heads.iter().any(|(nama, _)| nama == branch) {
                return Ok(branch.clone());
            }
            return Err(format!(
                "waduh, branch '{branch}' tidak ada di repo {label} '{repo}'"
            ));
        }
        if let Some(head) = &probe.head {
            if let Some((branch, _)) =
                probe.heads.iter().find(|(_, sha)| sha == head)
            {
                return Ok(branch.clone());
            }
        }
        return Err(format!(
            "waduh, branch utama repo {label} '{repo}' tidak ketemu, repo kosong atau HEAD-nya aneh, coba sebut branch-nya pakai --branch"
        ));
    }
    // --timeout juga membatasi ls-remote penentu
    // branch sumber remote: tanpa ini sumber
    // lambat menggantung sebelum fetch dimulai.
    let ls_remote = |args: &[&str]| -> Result<String, String> {
        match timeout.filter(|_| !sumber_lokal(repo)) {
            Some(detik) => git_timeout(args, None, detik).map_err(|e| {
                if e.starts_with("HIJI_TIMEOUT:") {
                    format!(
                        "waduh, mengambil repo {label} '{repo}' melewati --timeout {detik} detik, fetch-nya diputus; hiji tidak diam-diam mengulang tanpa batas waktu"
                    )
                } else {
                    e
                }
            }),
            None => git(args, None),
        }
    };
    if let Some(branch) = diminta {
        let pola = format!("refs/heads/{branch}");
        let hasil = ls_remote(&["ls-remote", "--heads", repo, &pola]).map_err(|e| {
            format!("waduh, repo {label} '{repo}' tidak ditemukan atau tidak bisa diakses: {e}")
        })?;
        // ls-remote mencocokkan pola ekor, jadi pastikan ref-nya persis.
        let ada = hasil
            .lines()
            .any(|l| l.split_whitespace().nth(1) == Some(pola.as_str()));
        if !ada {
            return Err(format!(
                "waduh, branch '{branch}' tidak ada di repo {label} '{repo}'"
            ));
        }
        return Ok(branch.clone());
    }
    let hasil = ls_remote(&["ls-remote", "--symref", repo, "HEAD"]).map_err(|e| {
        format!("waduh, repo {label} '{repo}' tidak ditemukan atau tidak bisa diakses: {e}")
    })?;
    for baris in hasil.lines() {
        // format: ref: refs/heads/main<TAB>HEAD (pemisahnya tab, bukan spasi)
        if let Some(sisa) = baris.strip_prefix("ref: refs/heads/") {
            if let Some(branch) = sisa.split_whitespace().next() {
                return Ok(branch.to_string());
            }
        }
    }
    Err(format!(
        "waduh, branch utama repo {label} '{repo}' tidak ketemu, repo kosong atau HEAD-nya aneh, coba sebut branch-nya pakai --branch"
    ))
}

struct HasilRepo {
    branch: String,
    /// Head sumber; None buat sumber kosong (nol commit)
    /// yang hanya diterima bareng --log (dan dikenali
    /// --verify dari trailernya). Tanpa --log sumber
    /// kosong tetap gagal seperti perilaku lama.
    commit: Option<String>,
    jumlah_commit: String,
}

/// Repo tanpa ref sama sekali = kosong, nol commit.
/// Repo tidak terjangkau bukan kosong: ls-remote gagal
/// dan jalur error lama yang bicara.
fn repo_kosong(
    repo: &str,
    ip: Option<u8>,
    timeout: Option<u64>,
    format: &str,
) -> bool {
    // Sumber remote ber- --ipv4/--ipv6 dicek
    // lewat probe terbatas yang sama, bukan
    // ls-remote tanpa batas. Probe gagal
    // (tidak terjangkau) bukan kosong, jalur
    // error biasa yang bicara sesudahnya.
    if let Some(n) = ip.filter(|_| !sumber_lokal(repo)) {
        return probe_remote(repo, n, timeout, format)
            .map(|probe| probe.heads.is_empty() && probe.head.is_none())
            .unwrap_or(false);
    }
    git(&["ls-remote", repo], None)
        .map(|h| h.trim().is_empty())
        .unwrap_or(false)
}

/// Nama branch sumber kosong: yang diminta user, else
/// branch HEAD lokal bila repo lokal, else main.
fn branch_kosong(repo: &str, diminta: &Option<String>) -> String {
    if let Some(b) = diminta {
        return b.clone();
    }
    if Path::new(repo).is_dir() {
        if let Ok(b) = git(&["symbolic-ref", "--short", "HEAD"], Some(Path::new(repo))) {
            if !b.trim().is_empty() {
                return b.trim().to_string();
            }
        }
    }
    "main".to_string()
}

/// Fetch satu repo ke ref sementara di output, kembalikan commit head-nya.
/// Depth Some(n) hanya membatasi fetch sumber
/// remote (git fetch --depth=<n>): sumber lokal
/// diambil penuh seperti lama, tidak dipotong dan
/// tidak diubah jadi shallow (Poseidon), dan
/// peringatannya dicetak pemanggil. Remote atau
/// protokol yang tidak bisa melayani fetch
/// dangkal gagal jelas di sini, tidak pernah
/// diam-diam jatuh ke fetch penuh (Horus/Fuxi).
fn fetch_repo(
    output: &Path,
    repo: &str,
    branch_diminta: &Option<String>,
    label: &str,
    izinkan_kosong: bool,
    depth: Option<u64>,
    filter: Option<&str>,
    timeout: Option<u64>,
    retry: Option<u64>,
    ip: Option<u8>,
) -> Result<HasilRepo, String> {
    // --retry hanya sumber remote, hanya kegagalan
    // sementara; tiap percobaan ulang mulai dari
    // keadaan yang sama, hasil akhir identik
    // (Shu). Log per percobaan ke stderr saja
    // (Fuxi), stdout JSON tetap murni.
    let maks_ulang = if sumber_lokal(repo) { 0 } else { retry.unwrap_or(0) };
    let mut ulang = 0u64;
    loop {
        match fetch_repo_sekali(
            output, repo, branch_diminta, label, izinkan_kosong, depth, filter, timeout, ip,
        ) {
            Ok(h) => return Ok(h),
            Err(e) => {
                if ulang >= maks_ulang || kegagalan_pasti(&e) {
                    if maks_ulang > 0 && ulang > 0 {
                        return Err(format!(
                            "{e} (sudah dicoba {} kali, --retry {maks_ulang})",
                            ulang + 1
                        ));
                    }
                    return Err(e);
                }
                ulang += 1;
                let jeda = jeda_retry(ulang);
                eprintln!(
                    "hiji: retry source={repo} attempt={}/{maks_ulang} delay={jeda}s",
                    ulang
                );
                std::thread::sleep(std::time::Duration::from_secs(jeda));
            }
        }
    }
}

fn fetch_repo_sekali(
    output: &Path,
    repo: &str,
    branch_diminta: &Option<String>,
    label: &str,
    izinkan_kosong: bool,
    depth: Option<u64>,
    filter: Option<&str>,
    timeout: Option<u64>,
    ip: Option<u8>,
) -> Result<HasilRepo, String> {
    // Format objek repo tujuan buat probe
    // --ipv4/--ipv6: probe harus seformat
    // dengan sumber remote-nya, sama seperti
    // fetch aslinya ke repo tujuan ini.
    let format = git(&["rev-parse", "--show-object-format"], Some(output))
        .unwrap_or_else(|_| "sha1".to_string());
    // Sumber lokal shallow riwayatnya kepotong; gabung dari situ
    // tidak bisa membuktikan riwayat utuh, tolak dengan jelas
    // sebelum fetch (masukan Aegir).
    if Path::new(repo).is_dir()
        && git(&["rev-parse", "--is-shallow-repository"], Some(Path::new(repo)))
            .map(|v| v == "true")
            .unwrap_or(false)
    {
        return Err(format!(
            "waduh, repo {label} '{repo}' shallow, riwayatnya kepotong; ambil dulu riwayat penuhnya (git fetch --unshallow) baru gabung"
        ));
    }
    // Sumber kosong bareng --log (atau saat --verify
    // memeriksa hasil berlog) bukan kegagalan: dicatat
    // empty, tanpa folder dan tanpa parent (Aegir).
    if izinkan_kosong && repo_kosong(repo, ip, timeout, &format) {
        let branch = branch_kosong(repo, branch_diminta);
        if branch.starts_with('-')
            || branch.chars().any(|c| c.is_control() || c.is_whitespace())
        {
            return Err(format!(
                "waduh, branch '{branch}' tidak ada di repo {label} '{repo}'"
            ));
        }
        return Ok(HasilRepo {
            branch,
            commit: None,
            jumlah_commit: "0".to_string(),
        });
    }
    let branch = tentukan_branch(repo, branch_diminta, label, timeout, ip, &format)?;
    let refspec = format!("+refs/heads/{branch}:refs/hiji/{label}");
    // --depth cuma buat sumber remote: folder
    // lokal yang ada diambil penuh persis lama.
    let depth_remote = depth.filter(|_| !sumber_lokal(repo));
    // --filter sama: hanya fetch remote yang
    // disaring partial clone, lokal penuh
    // (Persephone). Server yang tidak bisa
    // melayani filter gagal jelas, tidak pernah
    // diam-diam jatuh ke fetch penuh (Horus).
    let filter_remote = filter.filter(|_| !sumber_lokal(repo));
    let depth_arg;
    let filter_arg;
    // --ipv4/--ipv6 cuma buat fetch sumber
    // remote: -4/-6 diteruskan persis ke git
    // fetch, sumber lokal diambil seperti
    // lama tanpa flag ini (Persephone).
    let ip_remote = ip.filter(|_| !sumber_lokal(repo));
    let mut fetch_args: Vec<&str> = vec!["fetch", "--quiet", "--no-tags"];
    if let Some(n) = ip_remote {
        fetch_args.push(ip_flag(n));
    }
    if let Some(n) = depth_remote {
        depth_arg = format!("--depth={n}");
        fetch_args.push(&depth_arg);
    }
    if let Some(spec) = filter_remote {
        filter_arg = format!("--filter={spec}");
        fetch_args.push(&filter_arg);
    }
    fetch_args.push(repo);
    fetch_args.push(&refspec);
    // --timeout hanya buat fetch remote, per
    // sumber sejak fetch ini mulai (Vishnu).
    let timeout_remote = timeout.filter(|_| !sumber_lokal(repo));
    let hasil_fetch = match timeout_remote {
        Some(detik) => git_timeout(&fetch_args, Some(output), detik),
        None => git(&fetch_args, Some(output)),
    };
    hasil_fetch.map_err(|e| {
        if let Some(detik) = e.strip_prefix("HIJI_TIMEOUT:") {
            return format!(
                "waduh, mengambil repo {label} '{repo}' melewati --timeout {detik} detik, fetch-nya diputus; hiji tidak diam-diam mengulang tanpa batas waktu"
            );
        }
        match (depth_remote, filter_remote) {
        (None, None) if ip_remote.is_some() => format!(
            "waduh, gagal mengambil repo {label} '{repo}' dengan --ipv{}: {e}; remote-nya mungkin tidak punya alamat keluarga IP itu, dan hiji tidak diam-diam jatuh ke keluarga IP lain sebagai gantinya",
            ip_remote.expect("ip_remote ada di cabang ini")
        ),
        (Some(n), _) => format!(
            "waduh, gagal mengambil repo {label} '{repo}' dengan --depth {n}: {e}; remote atau protokolnya mungkin tidak mendukung fetch dangkal, dan hiji tidak diam-diam mengambil riwayat penuh sebagai gantinya"
        ),
        (None, Some(spec)) => format!(
            "waduh, gagal mengambil repo {label} '{repo}' dengan --filter {spec}: {e}; remote atau protokolnya mungkin tidak mendukung partial clone, dan hiji tidak diam-diam mengambil isi penuh sebagai gantinya"
        ),
        (None, None) => format!("waduh, gagal mengambil repo {label} '{repo}': {e}"),
        }
    })?;
    // Filter benar-benar diterapkan ke fetch
    // remote: catat promisor-nya di repo tujuan
    // supaya objek yang belum ada bisa diambil
    // susulan dari sumber ini (Osiris). Di
    // staging --jobs catatan ini ikut terbuang
    // bersama staging; pemanggil mencatat ulang
    // di output sesudah impor.
    if let Some(spec) = filter_remote {
        catat_promisor(output, label, repo, spec)?;
    }
    let refname = format!("refs/hiji/{label}^{{commit}}");
    let commit = git(&["rev-parse", &refname], Some(output))?;
    let jumlah = git(&["rev-list", "--count", &commit], Some(output))?;
    Ok(HasilRepo {
        branch,
        commit: Some(commit),
        jumlah_commit: jumlah,
    })
}

/// Ambil semua sumber ke repo output, hasil
/// sejajar urutan masukan. --jobs 1 (bawaan)
/// persis jalur lama: fetch_repo satu per satu
/// langsung ke output. Di atas 1, maks n sumber
/// diambil bersamaan, masing-masing ke repo
/// staging bare sementara sendiri di dalam
/// direktori git output: fetch konkuren ke repo
/// yang sama berebut shallow.lock dan FETCH_HEAD
/// dan terbukti bisa gagal, jadi tidak dipakai.
/// Sesudah semua staging selesai, tiap sumber
/// diimpor ke output berurutan menurut urutan
/// masukan (fetch dari staging-nya, dengan
/// --depth yang sama bila depth memang diterapkan
/// ke sumber remote itu, supaya batas shallow
/// hasil persis sama), jadi parent commit
/// gabungan, trailer Hiji-Source, folder, dan
/// urutan pesan identik dengan --jobs 1, bukan
/// urutan selesai. Satu sumber gagal: semua
/// pekerja ditunggu selesai, error yang pertama
/// menurut urutan masukan dikembalikan (menyebut
/// sumbernya), staging dibersihkan, dan output
/// setengah jadi dibersihkan pemanggil, tanpa
/// sukses palsu. Staging selalu dibersihkan
/// sebelum fungsi ini kembali, sukses maupun
/// gagal.
fn ambil_sumber(args: &Args) -> Result<Vec<HasilRepo>, String> {
    // Operasi selalu path absolut dari cwd awal
    // (args.output_abs), bukan bentuk relatif
    // user: staging di bawah git-dir output dan
    // impor staging (cwd di output) tidak boleh
    // menafsir ulang path relatif. Sumber lokal
    // relatif juga diselesaikan jadi absolut
    // sekali di sini, sebelum worker --jobs
    // jalan, bukan di dalam tiap worker.
    let output = &args.output_abs;
    let repos: Vec<String> = args
        .sources
        .iter()
        .map(|src| normalkan_repo(&src.repo))
        .collect();
    let jobs = jobs_efektif(args);
    if jobs <= 1 || args.sources.len() <= 1 {
        let mut hasil: Vec<HasilRepo> = Vec::new();
        for (i, src) in args.sources.iter().enumerate() {
            let repo = &repos[i];
            hasil.push(fetch_repo(
                output,
                repo,
                &src.branch,
                &format!("{}", i + 1),
                args.log.is_some(),
                depth_efektif(args),
                filter_efektif(args),
                timeout_efektif(args),
                retry_efektif(args),
                ip_version_efektif(args),
            )?);
        }
        return Ok(hasil);
    }

    let git_dir = if args.bare {
        output.to_path_buf()
    } else if let Some(git_dir_abs) = &args.separate_git_dir_abs {
        git_dir_abs.clone()
    } else {
        output.join(".git")
    };
    let cap = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_nanos())
        .unwrap_or(0);
    let staging = git_dir.join(format!("hiji-jobs-{}-{cap}", std::process::id()));
    let bersihkan_staging = |staging: &Path| -> Result<(), String> {
        fs::remove_dir_all(staging).map_err(|e| {
            format!(
                "waduh, staging pengambilan paralel {} gagal dibersihkan: {e}",
                staging.display()
            )
        })
    };
    if let Err(e) = fs::create_dir_all(&staging) {
        return Err(format!(
            "waduh, staging pengambilan paralel {} gagal dibuat: {e}",
            staging.display()
        ));
    }

    // Pekerja terbatas: n utas, tiap utas mengambil
    // indeks sumber berikutnya yang belum dikerjakan,
    // jadi yang jalan bersamaan tidak pernah lebih
    // dari n dan sumber lambat tidak menahan antrean
    // di belakangnya. Hasil disimpan per indeks.
    let jumlah = args.sources.len();
    let berikut = std::sync::atomic::AtomicUsize::new(0);
    let slot: std::sync::Mutex<Vec<Option<Result<HasilRepo, String>>>> =
        std::sync::Mutex::new((0..jumlah).map(|_| None).collect());
    let pekerja = (jobs as usize).min(jumlah);
    let format_arg = format!("--object-format={}", args.object_format_efektif);
    std::thread::scope(|lingkup| {
        for _ in 0..pekerja {
            lingkup.spawn(|| loop {
                let i = berikut.fetch_add(1, std::sync::atomic::Ordering::SeqCst);
                if i >= jumlah {
                    break;
                }
                let src = &args.sources[i];
                let repo = &repos[i];
                let label = format!("{}", i + 1);
                let stage_i = staging.join(&label);
                let hasil_i = (|| -> Result<HasilRepo, String> {
                    git(
                        &[
                            "init",
                            "--quiet",
                            "--bare",
                            &format_arg,
                            &stage_i.to_string_lossy(),
                        ],
                        None,
                    )
                    .map_err(|e| {
                        format!(
                            "waduh, gagal mengambil repo {label} '{}': staging paralel gagal disiapkan: {e}",
                            src.repo
                        )
                    })?;
                    fetch_repo(
                        &stage_i,
                        repo,
                        &src.branch,
                        &label,
                        args.log.is_some(),
                        depth_efektif(args),
                        filter_efektif(args),
                        timeout_efektif(args),
                        retry_efektif(args),
                        ip_version_efektif(args),
                    )
                })();
                slot.lock().expect("slot hasil jobs")[i] = Some(hasil_i);
            });
        }
    });

    let mut hasil: Vec<HasilRepo> = Vec::new();
    let mut slot = slot.into_inner().expect("slot hasil jobs");
    for (i, isi) in slot.drain(..).enumerate() {
        match isi {
            Some(Ok(h)) => hasil.push(h),
            Some(Err(e)) => {
                let _ = bersihkan_staging(&staging);
                return Err(e);
            }
            None => {
                let _ = bersihkan_staging(&staging);
                return Err(format!(
                    "waduh, gagal mengambil repo {} '{}': pekerja paralelnya tidak selesai",
                    i + 1,
                    args.sources[i].repo
                ));
            }
        }
    }

    // Impor berurutan urutan masukan: ref sementara
    // refs/hiji/<label> yang sama seperti jalur
    // --jobs 1, commit head yang sama, dan batas
    // shallow yang sama buat sumber remote
    // ber-depth.
    let impor = || -> Result<(), String> {
        for (i, src) in args.sources.iter().enumerate() {
            let Some(commit) = &hasil[i].commit else {
                continue;
            };
            let label = format!("{}", i + 1);
            let refspec = format!("+refs/hiji/{label}:refs/hiji/{label}");
            let stage_i = staging.join(&label);
            let stage_str = stage_i.to_string_lossy().to_string();
            let depth_remote =
                depth_efektif(args).filter(|_| !sumber_lokal(&repos[i]));
            let depth_arg;
            let mut fetch_args: Vec<&str> = vec!["fetch", "--quiet", "--no-tags"];
            if let Some(n) = depth_remote {
                depth_arg = format!("--depth={n}");
                fetch_args.push(&depth_arg);
            }
            fetch_args.push(&stage_str);
            fetch_args.push(&refspec);
            git(&fetch_args, Some(output)).map_err(|e| {
                format!("waduh, gagal mengambil repo {label} '{}': {e}", src.repo)
            })?;
            let terimpor = git(
                &["rev-parse", &format!("refs/hiji/{label}^{{commit}}")],
                Some(output),
            )
            .map_err(|e| {
                format!("waduh, gagal mengambil repo {label} '{}': {e}", src.repo)
            })?;
            if terimpor != *commit {
                return Err(format!(
                    "waduh, gagal mengambil repo {label} '{}': head hasil impor paralel tidak sama dengan head sumber",
                    src.repo
                ));
            }
            // Promisor sumber remote berfilter
            // dicatat di output (catatan di staging
            // ikut terbuang), url sumber aslinya.
            if let Some(spec) =
                filter_efektif(args).filter(|_| !sumber_lokal(&repos[i]))
            {
                catat_promisor(output, &label, &repos[i], spec)?;
            }
        }
        Ok(())
    };
    if let Err(e) = impor() {
        let _ = bersihkan_staging(&staging);
        return Err(e);
    }
    bersihkan_staging(&staging)?;
    Ok(hasil)
}

/// Blok Hiji-Log badan pesan commit gabungan (kontrak
/// Aegir): urutan sumber = urutan argumen, commit
/// terbaru dulu, n per sumber dari commit lokal yang
/// benar-benar digabung pada sha sumber (sudah terfetch
/// ke output, bukan fetch diam-diam lain). Sumber
/// kosong satu baris empty. Commit lebih sedikit dari n
/// tampil semua tanpa pengisi.
fn blok_log(
    output: &Path,
    nama: &[String],
    hasil: &[HasilRepo],
    n: u32,
) -> Result<String, String> {
    let mut baris: Vec<String> = vec!["Hiji-Log:".to_string()];
    for (i, h) in hasil.iter().enumerate() {
        match &h.commit {
            None => baris.push(format!(
                "- {} ({}, empty): tidak ada commit",
                nama[i], h.branch
            )),
            Some(sha) => {
                let batas = format!("-{n}");
                let daftar = git(
                    &["log", &batas, "--format=%h%x1f%s", sha],
                    Some(output),
                )?;
                let mut entri: Vec<(String, String)> = Vec::new();
                for l in daftar.lines() {
                    let (pendek, subjek) = l.split_once('\u{1f}').unwrap_or((l, ""));
                    entri.push((pendek.to_string(), subjek_bersih(subjek)));
                }
                let pendek_head = entri
                    .first()
                    .map(|(p, _)| p.clone())
                    .unwrap_or_else(|| sha[..7.min(sha.len())].to_string());
                baris.push(format!(
                    "- {} ({}, {}):",
                    nama[i], h.branch, pendek_head
                ));
                for (pendek, subjek) in entri {
                    if subjek.is_empty() {
                        baris.push(format!("  - {pendek}"));
                    } else {
                        baris.push(format!("  - {pendek} {subjek}"));
                    }
                }
            }
        }
    }
    Ok(baris.join("\n"))
}

fn kerjakan(
    args: &Args,
    nama: &[String],
    trailers: &[(String, String)],
    signoffs: &[String],
    co_authors: &[String],
    configs: &[(String, String)],
    remotes: &[(String, String)],
    notes: &[String],
) -> Result<(String, bool), String> {
    // Nilai kedua: --stat eksplisit gagal
    // dihitung sesudah gabungan jadi. Itu
    // kegagalan exit 1 berkode
    // stat_failed_after_merge, tapi BUKAN Err
    // di sini: Err pemanggil membersihkan
    // output setengah jadi, padahal commit
    // gabungan dan pendamping bundle/archive
    // sudah sah dan wajib dipertahankan utuh
    // (ares/set, run 29 Des 20.01).
    // Operasi path absolut dari cwd awal;
    // tampilan/JSON tetap bentuk asli user
    // (args.output), lihat output_abs.
    let output = &args.output_abs;

    // Kemajuan gabung tahap 2 dari 6: tahap 1
    // (validating inputs) dicetak pemanggil sesudah
    // semua validasi dan cek output lolos, tahap 6
    // (done) cuma sesudah fungsi ini sukses.
    cetak_progress(args, 2, 6, "initializing output repository");
    let format_arg_init = format!("--object-format={}", args.object_format_efektif);
    // --bare: folder output adalah repo bare itu
    // sendiri (git init --bare memasang core.bare=true,
    // tanpa folder kerja/checkout); HEAD di bawah
    // menunjuk branch hasil seperti biasa.
    let mut init_args: Vec<&str> = vec!["init", "--quiet"];
    if args.bare {
        init_args.push("--bare");
    }
    init_args.push(&format_arg_init);
    // --separate-git-dir: git sendiri yang membuat
    // folder git-dir dan berkas .git penunjuk di
    // folder kerja output berisi path absolut
    // ternormalisasi ini; semua perintah git
    // berikutnya jalan dari output seperti biasa
    // dan mendarat di git-dir sebenarnya.
    let separate_arg;
    if let Some(git_dir_abs) = &args.separate_git_dir_abs {
        separate_arg = format!("--separate-git-dir={}", git_dir_abs.display());
        init_args.push(&separate_arg);
    }
    // --shared diteruskan ke git init persis mode
    // ternormalisasinya: git sendiri yang menulis
    // core.sharedRepository dan mengatur izin
    // direktori git (termasuk git-dir terpisah dan
    // akar repo bare), dan config itu membuat semua
    // perintah git berikutnya di repo hasil (fetch,
    // commit, tag, config, index) ikut mode yang
    // sama. Berkas folder kerja tidak disentuh git
    // maupun hiji. Tanpa flag tidak ada argumen ini,
    // perilaku lama umask persis.
    let shared_arg;
    if let Some(mode) = &args.shared {
        shared_arg = format!("--shared={mode}");
        init_args.push(&shared_arg);
    }
    // --ref-format diteruskan ke git init persis
    // nilai yang diminta: git sendiri yang membuat
    // penyimpanan ref files atau reftable (termasuk
    // di akar repo bare dan git-dir terpisah) dan
    // mencatat extensions.refstorage bila perlu.
    // Flag eksplisit ini menang lawan template dan
    // --config: template disalin sesudahnya dan
    // entri config/refs/reftable tingkat atasnya
    // ditolak, kunci config extensions.* juga
    // ditolak sebelum menulis. Tanpa flag tidak ada
    // argumen ini, perilaku lama persis. Git yang
    // terlalu lama buat format yang diminta gagal
    // di sini berkode ref_format_failed (pemetaan
    // kode_gagal_gabung), output setengah jadi
    // dibersihkan pemanggil, dan tidak ada jatuh
    // diam-diam ke files.
    let ref_format_arg;
    if let Some(format) = &args.ref_format {
        ref_format_arg = format!("--ref-format={format}");
        init_args.push(&ref_format_arg);
    }
    let output_str = output.to_string_lossy();
    init_args.push(&output_str);
    git(&init_args, None).map_err(|e| match &args.ref_format {
        Some(format) => format!(
            "waduh, git init --ref-format={format} gagal, git di mesin ini mungkin terlalu lama buat format ref {format}; output setengah jadi dibersihkan, aman diulang dengan git yang lebih baru, dan hasilnya tidak diam-diam diganti files: {e}"
        ),
        None => e,
    })?;
    let branch_hasil = format!("refs/heads/{}", output_branch_efektif(args));
    git(&["symbolic-ref", "HEAD", &branch_hasil], Some(output))?;

    cetak_progress(args, 3, 6, "fetching sources");
    // --depth tidak diterapkan ke sumber lokal:
    // peringatkan di stderr sebelum fetch, stdout
    // manusia/JSON tetap persis bentuknya.
    peringatan_depth_lokal(args);
    peringatan_filter_lokal(args);
    peringatan_timeout_lokal(args);
    peringatan_retry_lokal(args);
    peringatan_ip_lokal(args);
    // --jobs: bawaan 1 jalur lama persis; di atas
    // itu sumber diambil paralel terbatas lalu
    // diimpor urutan masukan (ambil_sumber), hasil
    // identik dengan --jobs 1.
    let hasil: Vec<HasilRepo> = ambil_sumber(args)?;

    cetak_progress(args, 4, 6, "creating merge commit");
    let tree = if args.bare {
        // Repo bare tidak punya index/folder kerja,
        // read-tree/write-tree menolak jalan di situ.
        // Tree gabungan dibangun plumbing mktree: satu
        // entri folder per sumber menunjuk tree head
        // sumbernya, persis isi index jalur biasa.
        // Sumber kosong dan sumber bertree kosong
        // tidak menyumbang folder, sama seperti
        // read-tree --prefix atas tree kosong.
        let mut entri = String::new();
        for (i, h) in hasil.iter().enumerate() {
            if let Some(commit) = &h.commit {
                if git(&["ls-tree", commit], Some(output))?.is_empty() {
                    continue;
                }
                let tree_sumber =
                    git(&["rev-parse", &format!("{commit}^{{tree}}")], Some(output))?;
                entri.push_str(&format!("040000 tree {tree_sumber}\t{}\n", nama[i]));
            }
        }
        let hasil_mktree = git_bytes(&["mktree"], Some(output), Some(entri.as_bytes()))?;
        String::from_utf8_lossy(&hasil_mktree).trim().to_string()
    } else {
        // Isi index: tree tiap sumber di bawah foldernya sendiri.
        for (i, h) in hasil.iter().enumerate() {
            // Sumber kosong tidak menyumbang folder.
            if let Some(commit) = &h.commit {
                let prefix = format!("--prefix={}/", nama[i]);
                git(&["read-tree", &prefix, commit], Some(output))?;
            }
        }
        git(&["write-tree"], Some(output))?
    };

    // Commit gabungan berparent head semua sumber, jadi riwayat
    // tiap repo tetap bisa ditelusuri dari commit ini.
    let daftar: Vec<String> = args
        .sources
        .iter()
        .enumerate()
        .map(|(i, src)| format!("{}: {} (branch {})", nama[i], src.repo, hasil[i].branch))
        .collect();
    // Trailer catatan sumber: folder, branch, dan sha head tiap
    // sumber saat digabung. --verify memakai trailer ini sebagai
    // acuan, jadi sumber yang bergerak sesudah gabung tidak bikin
    // verify gagal palsu. Folder boleh berisi spasi; pembaca trailer
    // mengambil sha dan branch dari kanan.
    let trailer: Vec<String> = (0..args.sources.len())
        .map(|i| {
            format!(
                "Hiji-Source: {} {} {}",
                nama[i],
                hasil[i].branch,
                hasil[i].commit.as_deref().unwrap_or("empty")
            )
        })
        .collect();
    let judul = match &args.message {
        Some(m) => m.clone(),
        None => format!("Hiji: gabung repo {}", nama.join(" dan ")),
    };
    // Trailer kustom user ditulis "Kunci: nilai" sebelum blok
    // Hiji-Source, jadi trailer internal selalu terakhir dan
    // tetap satu blok footer; pembaca trailer verify hanya
    // mengambil baris Hiji-Source, trailer kustom diabaikan.
    let mut footer: Vec<String> = trailers
        .iter()
        .map(|(kunci, nilai)| format!("{kunci}: {nilai}"))
        .collect();
    // Co-authored-by sesudah trailer kustom, sebelum
    // Hiji-Source (Zeus/Aegir). Signed-off-by ditempel
    // paling akhir blok trailer sesudah semua trailer
    // Hiji- di bawah (run 29 Des 17.01, Hephaestus), jadi
    // git interpret-trailers membacanya di blok terakhir.
    footer.extend(co_authors.iter().map(|v| format!("Co-authored-by: {v}")));
    footer.extend(trailer);
    // Trailer Hiji-Depth dicatat hanya bila
    // --depth benar-benar diterapkan ke fetch
    // sumber remote yang tidak kosong: hasil
    // begitu dangkal dan tidak boleh diklaim
    // riwayat utuh, dan --verify membaca trailer
    // ini buat melaporkannya apa adanya
    // (Persephone). Semua sumber lokal atau kosong
    // berarti tidak ada fetch yang dibatasi, jadi
    // tidak ada trailer dan riwayatnya memang
    // penuh seperti lama.
    let depth_diterapkan = depth_efektif(args).is_some()
        && args.sources.iter().enumerate().any(|(i, src)| {
            !sumber_lokal(&normalkan_repo(&src.repo)) && hasil[i].commit.is_some()
        });
    if depth_diterapkan {
        footer.push(format!(
            "Hiji-Depth: {}",
            depth_efektif(args).expect("depth diterapkan berarti flag ada")
        ));
    }
    // Trailer Hiji-Filter sama: hanya bila filter
    // benar-benar diterapkan ke fetch remote
    // tidak kosong, supaya verify melaporkan
    // parsial apa adanya (Heimdall).
    let filter_diterapkan = filter_efektif(args).is_some()
        && args.sources.iter().enumerate().any(|(i, src)| {
            !sumber_lokal(&normalkan_repo(&src.repo)) && hasil[i].commit.is_some()
        });
    if filter_diterapkan {
        footer.push(format!(
            "Hiji-Filter: {}",
            filter_efektif(args).expect("filter diterapkan berarti flag ada")
        ));
    }
    // Trailer Hiji-Timeout sama: hanya bila
    // batas benar-benar diterapkan ke fetch
    // remote tidak kosong (Fujin).
    let timeout_diterapkan = timeout_efektif(args).is_some()
        && args.sources.iter().enumerate().any(|(i, src)| {
            !sumber_lokal(&normalkan_repo(&src.repo)) && hasil[i].commit.is_some()
        });
    if timeout_diterapkan {
        footer.push(format!(
            "Hiji-Timeout: {}",
            timeout_efektif(args).expect("timeout diterapkan berarti flag ada")
        ));
    }
    // Trailer Hiji-Retry: flag diterapkan ke
    // sumber remote tidak kosong, termasuk
    // --retry 0 eksplisit (Bestla).
    let retry_diterapkan = retry_efektif(args).is_some()
        && args.sources.iter().enumerate().any(|(i, src)| {
            !sumber_lokal(&normalkan_repo(&src.repo)) && hasil[i].commit.is_some()
        });
    if retry_diterapkan {
        footer.push(format!(
            "Hiji-Retry: {}",
            retry_efektif(args).expect("retry diterapkan berarti flag ada")
        ));
    }
    // Trailer Hiji-IP-Version: hanya bila
    // --ipv4/--ipv6 benar-benar diterapkan
    // ke fetch minimal satu sumber remote
    // tidak kosong (Susanoo). Semua sumber
    // lokal atau kosong berarti batas itu
    // tidak mengenai pengambilan apa pun,
    // jadi tidak ada trailer dan ketiadaannya
    // berarti tidak dibatasi/tidak diketahui.
    let ip_diterapkan = ip_version_efektif(args).is_some()
        && args.sources.iter().enumerate().any(|(i, src)| {
            !sumber_lokal(&normalkan_repo(&src.repo)) && hasil[i].commit.is_some()
        });
    if ip_diterapkan {
        footer.push(format!(
            "Hiji-IP-Version: {}",
            ip_version_efektif(args).expect("ip diterapkan berarti flag ada")
        ));
    }
    footer.extend(signoffs.iter().map(|v| format!("Signed-off-by: {v}")));
    // Dengan --cleanup pesan dibersihkan menurut mode
    // (pesan kustom sudah dibersihkan di real_main,
    // pengulangan di sini idempoten dan menutup pesan
    // bawaan), lalu daftar sumber dan blok trailer
    // ditempel sesudahnya utuh. Pemisah satu baris kosong
    // kecuali verbatim yang sudah berakhir baris kosong
    // dipertahankan persis. Tanpa flag format lama persis.
    // Urutan badan (Aegir): pesan sesudah cleanup, baris
    // kosong, blok Hiji-Log (menggantikan daftar sumber
    // lama), baris kosong, lalu footer trailer kustom,
    // Co-authored-by, Hiji-Source, Signed-off-by. Blok
    // ditempel sesudah cleanup, jadi cleanup tidak
    // pernah menghapus blok log maupun trailer.
    let badan = match log_efektif(args) {
        Some(n) => blok_log(output, nama, &hasil, n)?,
        None => daftar.join("\n"),
    };
    // Pesan kosong yang diizinkan --allow-empty-message
    // (kontrak kepala Aegir): commit hanya berisi blok/
    // trailer otomatis, yaitu blok Hiji-Log bila --log
    // lalu footer trailer kustom, Co-authored-by,
    // Hiji-Source, Signed-off-by. Daftar sumber polos
    // tidak ditempel, supaya subjeknya tidak diam-diam
    // jadi baris sumber pertama; trailer Hiji-Source
    // tetap acuan verify seperti biasa. Tanpa
    // --message/--message-file judul bawaan tidak
    // kosong, jadi flag saja tidak memaksa kosong.
    let pesan_kosong = args.allow_empty_message
        && args
            .message
            .as_deref()
            .is_some_and(|m| m.trim().is_empty());
    let pesan = if pesan_kosong {
        if log_efektif(args).is_some() {
            format!("{}\n\n{}", badan, footer.join("\n"))
        } else {
            footer.join("\n")
        }
    } else {
        match &args.cleanup {
            Some(mode) => {
                let judul = bersihkan_pesan(&judul, mode);
                let pemisah = if judul.ends_with("\n\n") { "" } else { "\n" };
                format!("{judul}{pemisah}{}\n\n{}", badan, footer.join("\n"))
            }
            None => format!("{}\n\n{}\n\n{}", judul, badan, footer.join("\n")),
        }
    };
    // Format eksplisit diteruskan ke git supaya config
    // gpg.format lokal tidak menyusup (Hephaestus).
    let format_arg;
    let mut cmd: Vec<&str> = Vec::new();
    if let Some(f) = &args.signing_format {
        format_arg = format!("gpg.format={f}");
        cmd.push("-c");
        cmd.push(&format_arg);
    }
    // Header encoding commit gabungan persis nama yang
    // diberikan; utf-8 yang dihilangkan git disisipkan
    // sesudahnya oleh pastikan_header_encoding.
    let encoding_arg;
    if let Some(enc) = &args.encoding {
        encoding_arg = format!("i18n.commitEncoding={enc}");
        cmd.push("-c");
        cmd.push(&encoding_arg);
    }
    cmd.push("commit-tree");
    cmd.push(&tree);
    for h in &hasil {
        if let Some(commit) = &h.commit {
            cmd.push("-p");
            cmd.push(commit);
        }
    }
    // Tanda tangan commit gabungan: -S[keyid] atau
    // --no-gpg-sign yang mengalahkan config commit.gpgsign.
    // Tanpa flag tidak ditambah apa pun, perilaku lama persis.
    let gpg_arg;
    if args.gpg_sign_off {
        cmd.push("--no-gpg-sign");
    } else if let Some(key_opt) = &args.gpg_sign {
        gpg_arg = match key_opt {
            Some(key) => format!("-S{}", key.trim()),
            None => "-S".to_string(),
        };
        cmd.push(&gpg_arg);
    }
    cmd.push("-m");
    cmd.push(&pesan);
    // Tanpa --author perilaku lama persis (hiji <hiji@localhost>,
    // environment shell boleh menimpa). Dengan --author, nama dan
    // email itu jadi author saja dan menang lawan environment,
    // karena itu pilihan eksplisit user; committer tetap hiji,
    // jujur soal siapa yang membuat commit gabungannya dan
    // membedakannya dari commit biasa user (vonis Hephaestus).
    // --date memasang author date dan committer date sekaligus
    // (putusan Aegir) supaya gabungan bisa diulang persis; format
    // internal git "@epoch zona" tidak ambigu. Flag eksplisit
    // menang lawan environment, sama seperti --author.
    // Tanggal efektif per sisi sudah diselesaikan di
    // real_main (spesifik > --date > environment); di sini
    // tinggal dipasang terpisah, tidak disalin antar sisi.
    let tanggal_git = |d: &Option<String>| {
        d.as_ref().map(|d| {
            let (_, epoch, zona) =
                validasi_tanggal(d, "--date").expect("tanggal sudah divalidasi sebelum menulis");
            format!("@{epoch} {zona}")
        })
    };
    let tanggal_author_git = tanggal_git(&args.author_date);
    let tanggal_committer_git = tanggal_git(&args.committer_date);
    let (nama_author, email_author) = match &args.author {
        Some(author) => validasi_identitas("--author", author).expect("author sudah divalidasi sebelum menulis"),
        None => ("hiji".to_string(), "hiji@localhost".to_string()),
    };
    // --committer sama: eksplisit menang lawan environment dan
    // config lokal buat committer saja, author tidak ikut berubah.
    // Tanpa flag committer tetap hiji <hiji@localhost> perilaku lama.
    let (nama_committer, email_committer) = match &args.committer {
        Some(committer) => validasi_identitas("--committer", committer)
            .expect("committer sudah divalidasi sebelum menulis"),
        None => ("hiji".to_string(), "hiji@localhost".to_string()),
    };
    let mut env_commit: Vec<(&str, &str)> = vec![
        ("GIT_AUTHOR_NAME", &nama_author),
        ("GIT_AUTHOR_EMAIL", &email_author),
        ("GIT_COMMITTER_NAME", &nama_committer),
        ("GIT_COMMITTER_EMAIL", &email_committer),
    ];
    if let Some(t) = &tanggal_author_git {
        env_commit.push(("GIT_AUTHOR_DATE", t));
    }
    if let Some(t) = &tanggal_committer_git {
        env_commit.push(("GIT_COMMITTER_DATE", t));
    }
    let hasil_commit = if args.author.is_some()
        || args.committer.is_some()
        || args.author_date.is_some()
        || args.committer_date.is_some()
    {
        git_env_force(&cmd, Some(output), &env_commit)
    } else {
        git_env(&cmd, Some(output), &env_commit)
    };
    let commit_gabung = match hasil_commit {
        Ok(c) => c,
        Err(e) if args.gpg_sign.is_some() => {
            return Err(format!(
                "waduh, tanda tangan gpg commit gabungan gagal, output setengah jadi dibersihkan, aman diulang: {e}"
            ));
        }
        Err(e) => return Err(e),
    };
    let commit_gabung = match &args.encoding {
        Some(enc) => pastikan_header_encoding(output, &commit_gabung, enc)?,
        None => commit_gabung,
    };

    cetak_progress(args, 5, 6, "finishing output");
    // --reflog-message: pesan entri reflog commit
    // gabungan di branch hasil dan HEAD dipasang
    // eksplisit lewat update-ref -m, jadi %gs kedua
    // reflog persis teks terpangkas. Audit git asli
    // 28 Des 14.01: GIT_REFLOG_ACTION lingkungan
    // tidak menyentuh update-ref plumbing (entri
    // tanpa pesan), jadi env saja tidak cukup dan
    // flag eksplisit ini menang lawan env yang sudah
    // terisi. Env tidak dipasang hiji ke perintah
    // lain: reflog notes tetap pesan standar git dan
    // tag tidak punya reflog, jadi pesan ini hanya
    // entri commit gabungan, bukan tag/notes.
    // --bare: repo bare bawaan git tanpa reflog sama
    // sekali, jadi core.logAllRefUpdates=true hanya
    // untuk perintah update-ref ini (-c tidak
    // persisten di config hasil) supaya entri branch
    // dan HEAD benar-benar tercipta dengan pesan
    // itu, terbukti uji git asli; tanpa flag repo
    // bare tetap tanpa reflog seperti lama.
    // --separate-git-dir jalan apa adanya: perintah
    // dari output mendarat di git-dir terpisah.
    match &args.reflog_message {
        Some(pesan) if args.bare => git(
            &[
                "-c",
                "core.logAllRefUpdates=true",
                "update-ref",
                "-m",
                pesan,
                "HEAD",
                &commit_gabung,
            ],
            Some(output),
        )?,
        Some(pesan) => git(
            &["update-ref", "-m", pesan, "HEAD", &commit_gabung],
            Some(output),
        )?,
        None => git(&["update-ref", "HEAD", &commit_gabung], Some(output))?,
    };
    // Checkout hasil cuma buat repo berfolder kerja;
    // repo bare memang tidak punya checkout.
    // --no-checkout melewati checkout: folder kerja
    // tetap kosong selain .git (atau berkas penunjuk
    // separate), index sudah terisi persis tree HEAD
    // dari read-tree di atas. Entrinya ditandai
    // assume-unchanged supaya git status bersih,
    // bukan semua berkas terhapus, dan checkout
    // manual (git checkout ./git restore .) tetap
    // bisa mengisi folder kerja persis gabungan;
    // sesudah checkout bit itu dibersihkan pemakai
    // (disebut di ringkasan/README) supaya perubahan
    // terbaca lagi. Daftar berkas lewat ls-files -z
    // mentah supaya nama spasi/unicode/non-UTF8 aman.
    if args.no_checkout {
        let daftar = git_bytes(&["ls-files", "-z"], Some(output), None)?;
        if !daftar.is_empty() {
            git_bytes(
                &["update-index", "-z", "--assume-unchanged", "--stdin"],
                Some(output),
                Some(&daftar),
            )?;
        }
    } else if !args.bare {
        if args.reflog_message.is_some() {
            // Checkout tanpa menggerakkan HEAD: reset
            // --hard akan menambah entri reflog HEAD
            // sendiri ("reset: moving to HEAD", atau
            // GIT_REFLOG_ACTION lingkungan) di atas
            // entri commit gabungan, jadi folder kerja
            // diisi restore dari HEAD yang tidak
            // menyentuh reflog. Index sudah persis tree
            // HEAD dari read-tree di atas; index kosong
            // (semua sumber kosong) tidak ada yang
            // direstore dan pathspec :/ akan gagal.
            let daftar = git_bytes(&["ls-files", "-z"], Some(output), None)?;
            if !daftar.is_empty() {
                git(
                    &["restore", "--source=HEAD", "--staged", "--worktree", "--", ":/"],
                    Some(output),
                )?;
            }
        } else {
            git(&["reset", "--quiet", "--hard", "HEAD"], Some(output))?;
        }
    }
    // --origin hanya mencatat remote di config: tidak fetch,
    // tidak push, tidak menyentuh jaringan sama sekali, jadi
    // URL yang belum terjangkau tetap lolos gabung (Aegir).
    if let Some(origin) = &args.origin {
        git(&["remote", "add", "origin", origin], Some(output))?;
    }
    // --remote sama: config saja sesudah gabungan jadi,
    // tanpa fetch dan tanpa push, urutan flag. Gagal di
    // sini = remote_failed dan output dibersihkan
    // pemanggil, aman diulang.
    for (nama_remote, url_remote) in remotes {
        if let Err(e) = git(
            &["remote", "add", nama_remote, url_remote],
            Some(output),
        ) {
            return Err(format!(
                "waduh, remote gabungan gagal dipasang ({nama_remote}), output setengah jadi dibersihkan, aman diulang: {e}"
            ));
        }
    }
    // --note: satu git note menempel di commit
    // gabungan (kontrak kepala Aegir), sesudah
    // commit gabungan jadi dan sebelum tag, di
    // refs/notes/commits persis: --ref eksplisit
    // supaya config/environment notes ref tidak
    // mengalihkannya diam-diam. Tiap --note satu
    // -m jadi paragraf terpisah urutan flag.
    // Commit, pesan, dan trailer gabungan tidak
    // berubah. Identitas dan tanggal commit note
    // mengikuti committer commit gabungan yang
    // benar-benar tercatat, dibaca balik dari
    // commitnya seperti tagger --tag, jadi
    // --committer/--date ikut berlaku. Bareng
    // --bare/--separate-git-dir/--no-checkout/
    // --shared/--ref-format/--template tetap
    // jalan: notes ref hidup di git-dir hasil dan
    // perintah ini jalan dari output seperti
    // perintah git lain, sebelum template disalin
    // (hooks template tidak ikut jalan). Gagal di
    // sini = note_failed dan output (plus git-dir
    // terpisah) dibersihkan pemanggil, aman diulang.
    if !notes.is_empty() {
        let tempel_note = (|| -> Result<(), String> {
            let committer = git(
                &["show", "-s", "--format=%cn%x1f%ce%x1f%ct%x1f%ci", &commit_gabung],
                Some(output),
            )?;
            let mut bagian = committer.split('\u{1f}');
            let (Some(nama_note), Some(email_note), Some(epoch), Some(tanggal)) =
                (bagian.next(), bagian.next(), bagian.next(), bagian.next())
            else {
                return Err("committer commit gabungan tidak terbaca".to_string());
            };
            let zona = tanggal.rsplit(' ').next().unwrap_or("+0000");
            let tanggal_note = format!("@{epoch} {zona}");
            let mut cmd: Vec<&str> = vec!["notes", "--ref", "refs/notes/commits", "add"];
            for note in notes {
                cmd.push("-m");
                cmd.push(note);
            }
            cmd.push(&commit_gabung);
            git_env_force(
                &cmd,
                Some(output),
                &[
                    ("GIT_AUTHOR_NAME", nama_note),
                    ("GIT_AUTHOR_EMAIL", email_note),
                    ("GIT_AUTHOR_DATE", &tanggal_note),
                    ("GIT_COMMITTER_NAME", nama_note),
                    ("GIT_COMMITTER_EMAIL", email_note),
                    ("GIT_COMMITTER_DATE", &tanggal_note),
                ],
            )?;
            Ok(())
        })();
        if let Err(e) = tempel_note {
            return Err(format!(
                "waduh, note gabungan gagal ditempel, output setengah jadi dibersihkan, aman diulang: {e}"
            ));
        }
    }

    // --tag: tag beranotasi menunjuk commit gabungan
    // (kontrak kepala Aegir). Tagger dan tanggal tag
    // mengikuti committer commit gabungan yang benar-benar
    // tercatat (flag --committer, environment, atau bawaan
    // hiji, dan tanggal committer efektifnya), dibaca balik
    // dari commitnya supaya persis sama, bukan ditebak dari
    // flag. Pesan tag = subjek pesan commit gabungan
    // menurut git sendiri (%s). --no-sign: tag beranotasi
    // polos, config tag.gpgsign tidak ikut campur. Gagal di
    // sini = tag_failed dan output dibersihkan pemanggil,
    // aman diulang.
    if let Some(tag) = &args.tag {
        let buat_tag = (|| -> Result<(), String> {
            let subjek = git(
                &["show", "-s", "--format=%s", &commit_gabung],
                Some(output),
            )?;
            let committer = git(
                &["show", "-s", "--format=%cn%x1f%ce%x1f%ct%x1f%ci", &commit_gabung],
                Some(output),
            )?;
            let mut bagian = committer.split('\u{1f}');
            let (Some(nama_tagger), Some(email_tagger), Some(epoch), Some(tanggal)) =
                (bagian.next(), bagian.next(), bagian.next(), bagian.next())
            else {
                return Err("committer commit gabungan tidak terbaca".to_string());
            };
            let zona = tanggal.rsplit(' ').next().unwrap_or("+0000");
            let tanggal_tagger = format!("@{epoch} {zona}");
            let pesan_tag = args.tag_message.as_deref().unwrap_or(&subjek);
            git_env_force(
                &["tag", "-a", "--no-sign", "-m", pesan_tag, tag, &commit_gabung],
                Some(output),
                &[
                    ("GIT_COMMITTER_NAME", nama_tagger),
                    ("GIT_COMMITTER_EMAIL", email_tagger),
                    ("GIT_COMMITTER_DATE", &tanggal_tagger),
                ],
            )?;
            Ok(())
        })();
        if let Err(e) = buat_tag {
            return Err(format!(
                "waduh, tag gabungan gagal dibuat, output setengah jadi dibersihkan, aman diulang: {e}"
            ));
        }
    }

    // --config dipasang paling akhir, sesudah commit
    // gabungan, origin, dan tag jadi (kontrak Aegir):
    // config tidak mengubah commit gabungan, dan flag
    // eksplisit hiji (--author/--committer/--date/
    // --gpg-sign/--origin/--encoding dst) tetap menang
    // buat gabungan run ini. Kunci yang bisa menimpa
    // origin atau menjalankan perintah sudah ditolak
    // validasi_config sebelum menulis. Gagal di sini =
    // config_failed dan output dibersihkan pemanggil,
    // aman diulang.
    for (kunci, nilai) in configs {
        if let Err(e) = git(&["config", "--local", kunci, nilai], Some(output)) {
            return Err(format!(
                "waduh, config gabungan gagal dipasang ({kunci}), output setengah jadi dibersihkan, aman diulang: {e}"
            ));
        }
    }

    // Flag --shared eksplisit menang lawan --config
    // core.sharedRepository: config dipasang sesudah
    // gabungan dan bisa menimpa nilai yang ditulis
    // git init, jadi nilai mode yang diminta
    // ditegaskan lagi di sini, sebelum template
    // disalin, supaya tetap tidak ada perintah git
    // sesudah hooks template terpasang (atau kuncinya
    // dicabut buat false/umask/0000, persis keadaan
    // yang dibuat git init). Izin berkas config
    // dijepit sekalian, karena penulisan config
    // dengan nilai timpaan bisa melonggarkannya;
    // template memang dilarang memuat config, jadi
    // izin ini tidak berubah lagi sesudahnya.
    if let Some(mode) = &args.shared {
        if configs.iter().any(|(k, _)| k == "core.sharedrepository") {
            let hasil = match shared_config_git(mode) {
                Some(nilai) => {
                    git(&["config", "--local", "core.sharedRepository", &nilai], Some(output))
                }
                None => git(
                    &["config", "--local", "--unset", "core.sharedRepository"],
                    Some(output),
                )
                .or_else(|_| Ok(String::new())),
            };
            if let Err(e) = hasil {
                return Err(format!(
                    "waduh, config gabungan gagal dipasang (core.sharedRepository), output setengah jadi dibersihkan, aman diulang: {e}"
                ));
            }
        }
        let git_dir = if args.bare {
            output.to_path_buf()
        } else if let Some(git_dir_abs) = &args.separate_git_dir_abs {
            git_dir_abs.clone()
        } else {
            output.join(".git")
        };
        pasang_izin_shared(&git_dir.join("config"), mode, false, false).map_err(|e| {
            format!(
                "waduh, config gabungan gagal dipasang (core.sharedRepository), output setengah jadi dibersihkan, aman diulang: {e}"
            )
        })?;
    }

    // --archive dibuat sesudah merge commit, tag,
    // dan config jadi, sebelum bundle dan sebelum
    // template disalin (tidak ada perintah git
    // sesudah hooks template terpasang). Yang
    // diarsipkan OID commit gabungan eksplisit
    // commit_gabung, bukan HEAD/branch/tag yang
    // bisa bergeser (Izanagi), jadi bare,
    // no-checkout, dan separate-git-dir tetap
    // mengarsip pohon yang benar. git archive
    // menghormati export-ignore/export-subst
    // .gitattributes pohon itu apa adanya (Loki);
    // submodule cuma gitlink tanpa isi, symlink
    // cuma tautannya, berkas LFS cuma pointer-nya
    // (Heimdall, dicatat di ringkasan/README/help,
    // tanpa field warnings baru). Berkas tujuan
    // dibuat eksklusif create_new: tujuan yang
    // muncul selama gabungan tidak ditimpa dan
    // tidak dihapus, sedangkan arsip parsial
    // buatan run ini dibuang saat gagal dan
    // output dibersihkan pemanggil (Jord/Ran),
    // berkode archive_failed (Jord). Akhiran
    // .tar.gz/.tgz/.zip memakai
    // --format=tar.gz/tgz/zip git yang sama
    // (isi/prefix/export-ignore/subst/submodule/
    // symlink/LFS persis .tar, Heimdall/Tefnut;
    // .tgz alias pendek tar+gzip, bukan format
    // baru, Ares/Varuna; zip pohon kosong tetap
    // sah, Nuwa). Akhiran .tar.xz/.tar.zst (run
    // 29 Des 21.01, Hephaestus/Poseidon/Loki/Ran/
    // Jord/Sol/Mani/Fuxi/Sekhmet/Izanagi/Nuwa)
    // dan .tar.bz2 (run 30 Des 00.01),
    // .tar.lz4 (run 30 Des 01.01), serta
    // .tar.br (run 30 Des 02.01),
    // .tar.lzma (run 30 Des 03.01),
    // .tar.7z (run 30 Des 04.01), serta
    // .tar.zpaq (run 30 Des 05.01),
    // .tar.rz (run 30 Des 06.01), dan
    // .tar.lzo (run 30 Des 07.01), dan
    // .tar.lz (run 30 Des 08.01, tim
    // Zeus+Aegir+Ra): git tidak menyediakan
    // tar.xz/tar.zst/tar.bz2/tar.lz4/tar.br/
    // tar.lzma/tar.7z/tar.zpaq/tar.rz/tar.lzo/tar.lz/tar.lrz
    // bawaan, jadi format
    // itu dipakai apa adanya bila git setempat
    // mendaftarkannya (format kustom
    // tar.<format>.command, terlihat di git
    // archive --list); bila tidak, tar yang sama
    // persis dialirkan lewat alat
    // xz/zstd/bzip2/lz4/brotli/xz/7zz/7z/7za/zpaq/
    // rzip/lzop/lzip/lrzip di PATH (zstd dengan
    // ZSTD_CLEVEL/ZSTD_NBTHREADS dibuang,
    // bzip2 tingkat dipaku 6, brotli
    // kualitas dipaku 6, tar.lzma xz
    // --format=lzma -6 --compress --stdout
    // --threads=1 dengan XZ_DEFAULTS/XZ_OPT
    // dibuang, tar.7z kandidat 7zz lalu 7z
    // lalu 7za argv dipaku Hephaestus, tar.zpaq
    // zpaq argv dipaku add - - -method 3
    // -threads 1, tar.rz rzip argv dipaku -6 -
    // dengan RZIP dibuang, tar.lzo lzop argv
    // dipaku -6 -c - dengan LZOP/LZOP_OPT
    // dibuang, tar.lz lzip argv dipaku
    // -c -q -6 dengan LZIP dibuang). Bila
    // keduanya tidak ada, gagal
    // archive_format_unsupported sebelum berkas
    // tujuan dibuat dan tidak pernah diam-diam
    // jatuh ke format lain berlabel nama itu
    // (Poseidon); isi pohon kedua puluh satu akhiran sama,
    // byte/ukuran/kecepatan kompresi tidak
    // dijanjikan (Jord/Fuxi).
    // Alat yang benar-benar dipakai dicatat buat
    // ringkasan (Loki run 30 Des 04.01): 7z palsu
    // di awal PATH tidak dipakai diam-diam tanpa
    // tercatat namanya.
    let mut alat_archive_dipakai: Option<&'static str> = None;
    if let Some(archive) = &args.archive {
        let tujuan_abs = args
            .archive_abs
            .clone()
            .expect("archive_abs terisi bareng archive");
        let prefix = archive_prefix_efektif(args);
        let format = format_archive(archive).expect("format arsip sudah divalidasi");
        let mut arsip_dibuat = false;
        let hasil_arsip = (|| -> Result<(), String> {
            // Dukungan format dicek sebelum berkas
            // tujuan dibuat (Poseidon): --list yang
            // sukses tanpa format itu berarti git
            // setempat tidak bisa menulisnya; buat
            // tar.xz/tar.zst/tar.bz2/tar.lz4/tar.br/
            // tar.lzma/tar.7z/tar.zpaq/tar.rz/tar.lzo/tar.lz/tar.lrz alat kompresor
            // di PATH
            // jadi jalur kedua, dan tanpa keduanya
            // gagal berkode di sini, bukan sesudah
            // berkas parsial terlanjur ada. --list
            // yang gagal sendiri diteruskan ke
            // percobaan arsip asli, yang stderr-nya
            // tetap diperiksa (Persephone/Artemis).
            let mut pipa_kompresor: Option<(&'static str, &'static [&'static str])> = None;
            if format != "tar" {
                if let Ok(daftar) = Command::new("git")
                    .args(["archive", "--list"])
                    .current_dir(output)
                    .output()
                {
                    if daftar.status.success()
                        && !String::from_utf8_lossy(&daftar.stdout)
                            .lines()
                            .any(|b| b.trim() == format)
                    {
                        // Kandidat dicoba berurutan
                        // sebelum berkas dibuat, yang
                        // pertama tersedia yang dipakai
                        // (tar.7z: 7zz, 7z, 7za;
                        // Hephaestus). Sesudah aliran
                        // mulai tidak ada coba ulang
                        // alat berikutnya (Heimdall).
                        let kandidat = kandidat_kompresor_archive(format);
                        match kandidat
                            .iter()
                            .find(|(alat, _)| kompresor_tersedia(alat))
                        {
                            Some((alat, argumen)) => {
                                pipa_kompresor = Some((*alat, *argumen));
                            }
                            None if format == "tar.7z" => {
                                return Err(PESAN_TAR7Z_TIDAK_DIDUKUNG.to_string());
                            }
                            None if format == "tar.zpaq" => {
                                return Err(PESAN_TARZPAQ_TIDAK_DIDUKUNG.to_string());
                            }
                            None if format == "tar.rz" => {
                                return Err(PESAN_TARRZ_TIDAK_DIDUKUNG.to_string());
                            }
                            None if format == "tar.lzo" => {
                                return Err(PESAN_TARLZO_TIDAK_DIDUKUNG.to_string());
                            }
                            None if format == "tar.lz" => {
                                return Err(PESAN_TARLZ_TIDAK_DIDUKUNG.to_string());
                            }
                            None if format == "tar.lrz" => {
                                return Err(PESAN_TARLRZ_TIDAK_DIDUKUNG.to_string());
                            }
                            None if !kandidat.is_empty() => {
                                let alat = kandidat[0].0;
                                return Err(format!(
                                    "format arsip {format} tidak didukung git setempat (git archive --list tidak memuat {format}) dan alat {alat} tidak ditemukan atau tidak bisa dijalankan di PATH, pakai nama .tar saja di mesin ini atau pasang {alat} dulu"
                                ));
                            }
                            None => {
                                return Err(format!(
                                    "format arsip {format} tidak didukung git setempat (git archive --list tidak memuat {format}), pakai nama .tar saja di mesin ini"
                                ));
                            }
                        }
                    }
                }
            }
            if let Some((alat, _)) = pipa_kompresor {
                alat_archive_dipakai = Some(alat);
            } else if format == "tar.7z" {
                alat_archive_dipakai = Some("format git tar.7z");
            } else if format == "tar.zpaq" {
                alat_archive_dipakai = Some("format git tar.zpaq");
            } else if format == "tar.rz" {
                alat_archive_dipakai = Some("format git tar.rz");
            } else if format == "tar.lzo" {
                alat_archive_dipakai = Some("format git tar.lzo");
            } else if format == "tar.lz" {
                alat_archive_dipakai = Some("format git tar.lz");
            } else if format == "tar.lrz" {
                alat_archive_dipakai = Some("format git tar.lrz");
            }
            let berkas = fs::OpenOptions::new()
                .write(true)
                .create_new(true)
                .open(&tujuan_abs)
                .map_err(|e| format!("tujuan arsip tidak bisa dibuat eksklusif: {e}"))?;
            arsip_dibuat = true;
            if let Some((alat, argumen)) = pipa_kompresor {
                // Tar yang sama persis seperti
                // --format=tar dialirkan ke kompresor:
                // prefix/export-ignore/export-subst/
                // submodule/symlink/LFS tidak berubah,
                // yang beda cuma bungkus kompresinya
                // (Loki/Jord). Stderr git dibaca di
                // utas sendiri supaya pipa stderr yang
                // penuh tidak mengunci aliran tar.
                let mut cmd_git = Command::new("git");
                cmd_git.args(["archive", "--format=tar"]);
                if !prefix.is_empty() {
                    cmd_git.arg(format!("--prefix={prefix}"));
                }
                cmd_git.arg(&commit_gabung);
                cmd_git.current_dir(output);
                cmd_git.env("GIT_NO_REPLACE_OBJECTS", "1");
                cmd_git.stdout(Stdio::piped());
                cmd_git.stderr(Stdio::piped());
                let mut anak_git = cmd_git
                    .spawn()
                    .map_err(|e| format!("git archive tidak bisa dijalankan: {e}"))?;
                let mut stderr_git = anak_git.stderr.take().expect("stderr git dipipa");
                let utas_stderr = std::thread::spawn(move || {
                    let mut teks = String::new();
                    let _ = stderr_git.read_to_string(&mut teks);
                    teks
                });
                let stdout_git = anak_git.stdout.take().expect("stdout git dipipa");
                let mut perintah_kompresor = Command::new(alat);
                perintah_kompresor.args(argumen);
                if alat == "lrzip" {
                    // LRZIP=NOCONFIG memaksa lrzip
                    // mengabaikan lrzip.conf (folder
                    // kerja, /etc/lrzip, $HOME/.lrzip)
                    // supaya level/perilaku hanya dari
                    // argv dipaku hiji (Ares run
                    // 30 Des 15.01).
                    perintah_kompresor.env("LRZIP", "NOCONFIG");
                }
                let anak_kompresor = perintah_kompresor
                    .env_remove("ZSTD_CLEVEL")
                    .env_remove("ZSTD_NBTHREADS")
                    .env_remove("BZIP")
                    .env_remove("BZIP2")
                    .env_remove("XZ_DEFAULTS")
                    .env_remove("XZ_OPT")
                    .env_remove("7Z")
                    .env_remove("_7Z")
                    .env_remove("P7ZIP")
                    .env_remove("RZIP")
                    .env_remove("LZOP")
                    .env_remove("LZOP_OPT")
                    .env_remove("LZIP")
                    .stdin(Stdio::from(stdout_git))
                    .stdout(Stdio::from(berkas))
                    .stderr(Stdio::piped())
                    .spawn();
                let anak_kompresor = match anak_kompresor {
                    Ok(anak) => anak,
                    Err(e) => {
                        let _ = anak_git.kill();
                        let _ = anak_git.wait();
                        let _ = utas_stderr.join();
                        if e.kind() == std::io::ErrorKind::NotFound {
                            if format == "tar.7z" {
                                return Err(PESAN_TAR7Z_TIDAK_DIDUKUNG.to_string());
                            }
                            if format == "tar.zpaq" {
                                return Err(PESAN_TARZPAQ_TIDAK_DIDUKUNG.to_string());
                            }
                            if format == "tar.rz" {
                                return Err(PESAN_TARRZ_TIDAK_DIDUKUNG.to_string());
                            }
                            if format == "tar.lzo" {
                                return Err(PESAN_TARLZO_TIDAK_DIDUKUNG.to_string());
                            }
                            if format == "tar.lz" {
                                return Err(PESAN_TARLZ_TIDAK_DIDUKUNG.to_string());
                            }
                            if format == "tar.lrz" {
                                return Err(PESAN_TARLRZ_TIDAK_DIDUKUNG.to_string());
                            }
                            return Err(format!(
                                "format arsip {format} tidak didukung git setempat dan alat {alat} tidak ditemukan di PATH, pakai nama .tar saja di mesin ini atau pasang {alat} dulu"
                            ));
                        }
                        return Err(format!("alat {alat} tidak bisa dijalankan: {e}"));
                    }
                };
                let out_kompresor = anak_kompresor
                    .wait_with_output()
                    .map_err(|e| format!("alat {alat} tidak selesai: {e}"))?;
                let status_git = anak_git
                    .wait()
                    .map_err(|e| format!("git archive tidak selesai: {e}"))?;
                let err_git = utas_stderr.join().unwrap_or_default();
                if status_git.success() && out_kompresor.status.success() {
                    return Ok(());
                }
                let err_kompresor =
                    String::from_utf8_lossy(&out_kompresor.stderr).trim().to_string();
                let err_git = err_git.trim().to_string();
                // Kompresor yang gagal duluan membuat
                // git kena pipa putus; pesan kompresor
                // yang menentukan, pesan git menyusul
                // bila ada dan beda.
                let pesan = match (err_kompresor.is_empty(), err_git.is_empty()) {
                    (false, false) => format!("{err_kompresor}; git archive: {err_git}"),
                    (false, true) => err_kompresor,
                    (true, false) => err_git,
                    (true, true) => format!("git archive atau alat {alat} gagal tanpa pesan"),
                };
                // Alat dan status keluar/sinyalnya
                // disebut apa adanya (Heimdall run
                // 30 Des 04.01), kedua proses sudah
                // ditunggu sampai selesai di atas
                // dan tidak ada coba ulang alat lain.
                return Err(format!(
                    "alat {alat} berakhir dengan {} dan git archive berakhir dengan {}: {pesan}",
                    out_kompresor.status, status_git
                ));
            }
            let mut cmd = Command::new("git");
            cmd.args(["archive", &format!("--format={format}")]);
            if !prefix.is_empty() {
                cmd.arg(format!("--prefix={prefix}"));
            }
            cmd.arg(&commit_gabung);
            cmd.current_dir(output);
            cmd.env("GIT_NO_REPLACE_OBJECTS", "1");
            cmd.stdout(Stdio::from(berkas));
            cmd.stderr(Stdio::piped());
            let anak = cmd
                .spawn()
                .map_err(|e| format!("git archive tidak bisa dijalankan: {e}"))?;
            let out = anak
                .wait_with_output()
                .map_err(|e| format!("git archive tidak selesai: {e}"))?;
            if out.status.success() {
                Ok(())
            } else {
                let err = String::from_utf8_lossy(&out.stderr).trim().to_string();
                if format != "tar" && archive_format_tidak_didukung(&err, format) {
                    Err(format!(
                        "format arsip {format} tidak didukung git setempat, pakai nama .tar saja di mesin ini: {err}"
                    ))
                } else if err.is_empty() {
                    Err("git archive gagal tanpa pesan".to_string())
                } else {
                    Err(err)
                }
            }
        })();
        if let Err(e) = hasil_arsip {
            if e == PESAN_TAR7Z_TIDAK_DIDUKUNG || e == PESAN_TARZPAQ_TIDAK_DIDUKUNG || e == PESAN_TARRZ_TIDAK_DIDUKUNG || e == PESAN_TARLZO_TIDAK_DIDUKUNG || e == PESAN_TARLZ_TIDAK_DIDUKUNG {
                // Kalimat khusus persis, sama di
                // teks dan message JSON, tanpa
                // bungkus tambahan.
                if arsip_dibuat {
                    let _ = fs::remove_file(&tujuan_abs);
                }
                return Err(e);
            }
            if e.contains("tidak didukung git setempat") {
                if arsip_dibuat {
                    let _ = fs::remove_file(&tujuan_abs);
                }
                return Err(format!(
                    "waduh, arsip gabungan gagal dibuat di {archive}: {e}; tidak ada berkas arsip yang ditinggalkan dan output setengah jadi dibersihkan, aman diulang dengan nama .tar"
                ));
            }
            if arsip_dibuat {
                let _ = fs::remove_file(&tujuan_abs);
                return Err(format!(
                    "waduh, arsip gabungan gagal dibuat di {archive}, berkas parsial dibuang dan output setengah jadi dibersihkan, aman diulang: {e}"
                ));
            }
            return Err(format!(
                "waduh, arsip gabungan gagal dibuat di {archive} karena tujuannya sudah ada atau muncul selama gabungan, berkas yang sudah ada itu tidak kuubah dan output setengah jadi dibersihkan, aman diulang: {e}"
            ));
        }
    }

    // Pendamping --archive-sha256 ditulis sesudah
    // arsip run ini jadi, sebelum bundle: hash
    // arsip streaming lalu berkas pendamping
    // eksklusif. Gagal di sini pendamping sebagian
    // sudah dibuang tulis_pendamping_sha256, arsip
    // run ini dibuang di sini, output dibersihkan
    // pemanggil, berkode archive_failed dari pesan
    // "arsip gabungan gagal" yang sama.
    if args.archive_sha256 {
        if let Some(archive_abs) = &args.archive_abs {
            if let Err(e) = tulis_pendamping_sha256(args, archive_abs) {
                let _ = fs::remove_file(archive_abs);
                return Err(e);
            }
        }
    }

    // --bundle dibuat sesudah merge commit, tag,
    // dan config jadi, sebelum template disalin
    // (tidak ada perintah git sesudah hooks
    // template terpasang). Isi eksplisit HEAD +
    // branch hasil + tag hasil, bukan --all
    // (Varuna): remote/config/description tidak
    // ikut, riwayat di belakang ref itu utuh.
    // Gagal di sini berkas bundle parsial
    // dibuang dan output dibersihkan pemanggil,
    // aman diulang seperti kegagalan akhir lain.
    if let Some(bundle) = &args.bundle {
        let tujuan_abs = args
            .bundle_abs
            .clone()
            .expect("bundle_abs terisi bareng bundle");
        let branch_ref = format!("refs/heads/{}", output_branch_efektif(args));
        let mut bundle_args: Vec<&str> = vec!["bundle", "create"];
        let tujuan_str = tujuan_abs.to_string_lossy().to_string();
        bundle_args.push(&tujuan_str);
        bundle_args.push("HEAD");
        bundle_args.push(&branch_ref);
        let tag_ref;
        if let Some(tag) = &args.tag {
            tag_ref = format!("refs/tags/{tag}");
            bundle_args.push(&tag_ref);
        }
        if let Err(e) = git(&bundle_args, Some(output)) {
            let _ = fs::remove_file(&tujuan_abs);
            // Arsip yang sudah jadi run ini ikut
            // dibuang: kegagalan akhir tidak
            // meninggalkan hasil setengah jadi yang
            // bisa disangka berhasil.
            buang_archive_dan_pendamping(args);
            return Err(format!(
                "waduh, bundle gabungan gagal dibuat di {bundle}, berkas parsial dibuang dan output setengah jadi dibersihkan, aman diulang: {e}"
            ));
        }
    }

    // Format ref hasil dibaca dari repo output di
    // sini, sebelum template disalin: sesudah hooks
    // template terpasang tidak boleh ada perintah
    // git hiji lagi di output, termasuk git config
    // pembaca extensions.refstorage ini. Template
    // tidak bisa membawa config dan --config
    // extensions.* ditolak, jadi nilainya tidak
    // berubah sesudah titik ini.
    let ref_format_hasil = ref_format_output_json(output);

    // --template disalin sesudah commit gabungan,
    // checkout, origin/remote/tag, dan config jadi,
    // sebelum description: hooks template tidak ikut
    // jalan selama gabungan dan tidak ada perintah
    // git hiji sesudah hooks template terpasang.
    // Flag eksplisit tetap menang: config/origin/
    // remote menulis config yang memang dilarang ada
    // di template, tag menulis refs yang juga
    // dilarang, dan --description ditulis sesudah
    // template. Gagal di sini = template_failed dan
    // output dibersihkan pemanggil, aman diulang.
    if let Some(template_abs) = &args.template_abs {
        let git_dir = if args.bare {
            output.to_path_buf()
        } else if let Some(git_dir_abs) = &args.separate_git_dir_abs {
            git_dir_abs.clone()
        } else {
            output.join(".git")
        };
        if let Err(e) = salin_template(template_abs, &git_dir, args.shared.as_deref()) {
            buang_archive_dan_pendamping(args);
            if let Some(bundle_abs) = &args.bundle_abs {
                let _ = fs::remove_file(bundle_abs);
            }
            return Err(e);
        }
    }

    // --description ditulis paling akhir, sesudah
    // gabungan benar-benar jadi (kontrak Aegir): isi
    // persis argumen ke berkas description repo
    // (.git/description, atau description di akar
    // repo bare), ditambah newline akhir bila belum
    // ada. Tidak masuk pesan commit, trailer, atau
    // Hiji-Source. Tanpa flag berkas bawaan git init
    // tidak disentuh sama sekali. Gagal di sini =
    // description_failed dan output dibersihkan
    // pemanggil, aman diulang.
    if let Some(description) = &args.description {
        let isi = if description.ends_with('\n') {
            description.clone()
        } else {
            format!("{description}\n")
        };
        let path_description = if args.bare {
            output.join("description")
        } else if let Some(git_dir_abs) = &args.separate_git_dir_abs {
            git_dir_abs.join("description")
        } else {
            output.join(".git").join("description")
        };
        if let Err(e) = fs::write(&path_description, isi) {
            buang_archive_dan_pendamping(args);
            if let Some(bundle_abs) = &args.bundle_abs {
                let _ = fs::remove_file(bundle_abs);
            }
            return Err(format!(
                "waduh, description gabungan gagal ditulis, output setengah jadi dibersihkan, aman diulang: {e}"
            ));
        }
        // Dengan --shared izin description dijepit ke
        // mode yang diminta juga, sama seperti salinan
        // template di atas.
        if let Some(mode) = &args.shared {
            if let Err(e) = pasang_izin_shared(&path_description, mode, false, false) {
                buang_archive_dan_pendamping(args);
                if let Some(bundle_abs) = &args.bundle_abs {
                    let _ = fs::remove_file(bundle_abs);
                }
                return Err(format!(
                    "waduh, description gabungan gagal ditulis, output setengah jadi dibersihkan, aman diulang: {e}"
                ));
            }
        }
    }

    // --verbose: gabungan benar-benar jadi (commit
    // gabungan, tag, config, template, description
    // semua sudah terpasang), baru diagnostik rincian
    // per sumber + output + commit gabungan dicetak
    // ke stderr. Stdout manusia/JSON di bawah persis
    // sama seperti tanpa flag, JSON tanpa field
    // verbose. Gagal di tengah tidak sampai sini,
    // jadi tidak ada sukses palsu.
    if args.verbose {
        let mut verbose_baris = vec![format!("output: {}", args.output.display())];
        for (i, src) in args.sources.iter().enumerate() {
            verbose_baris.push(verbose_sumber(
                i,
                &src.repo,
                &nama[i],
                &hasil[i].branch,
                hasil[i].commit.as_deref().unwrap_or("empty"),
                &hasil[i].jumlah_commit,
            ));
        }
        if let Some(n) = depth_efektif(args) {
            verbose_baris.push(format!(
                "depth: {n} (remote sources only, local sources fetched in full; result is shallow, not complete history)"
            ));
        }
        if args.jobs.is_some() {
            verbose_baris.push(format!(
                "jobs: {} (sources fetched at most {} at a time, merged in input order)",
                jobs_efektif(args),
                jobs_efektif(args)
            ));
        }
        verbose_baris.push(format!("merge commit: {commit_gabung}"));
        cetak_verbose(args, &verbose_baris);
    }

    // --stat dihitung terakhir, sesudah commit
    // gabungan dan pendamping bundle/archive
    // jadi (set); gagal hitung menggagalkan
    // perintah exit 1 berkode
    // stat_failed_after_merge tanpa membuang
    // hasil yang sudah tercommit (kratos/ares).
    let stat_hasil = if args.stat {
        Some(hitung_stat(output, &commit_gabung, nama))
    } else {
        None
    };

    if args.json {
        let sumber_json: Vec<String> = args
            .sources
            .iter()
            .enumerate()
            .map(|(i, src)| {
                format!(
                    "{{\"folder\":{},\"repo\":{},\"ref_format\":{},\"branch\":{},\"commit\":{},\"commits\":{}}}",
                    json_str(&nama[i]),
                    json_str(&src.repo),
                    ref_format_sumber_json(&src.repo),
                    json_str(&hasil[i].branch),
                    hasil[i]
                        .commit
                        .as_deref()
                        .map(json_str)
                        .unwrap_or_else(|| "null".to_string()),
                    hasil[i]
                        .jumlah_commit
                        .parse::<u64>()
                        .map(|n| n.to_string())
                        .unwrap_or_else(|_| "null".to_string())
                )
            })
            .collect();
        return Ok((format!(
            "{{\"ok\":{},\"output\":{},\"from\":{},\"output_branch\":{},\"origin\":{},\"remotes\":{},\"tag\":{},\"tag_message\":{},\"encoding\":{},\"cleanup\":{},\"log\":{},\"config\":{},\"description\":{},\"object_format\":{},\"bare\":{},\"template\":{},\"separate_git_dir\":{},\"no_checkout\":{},\"shared\":{},\"ref_format\":{},\"merge_commit\":{},\"message\":{},\"message_file\":{},\"message_template\":{},\"allow_empty_message\":{},\"edit\":{},\"author\":{},\"committer\":{},\"date\":{},\"author_date\":{},\"committer_date\":{},\"trailers\":{},\"signoffs\":{},\"signoff\":{},\"co_authors\":{},\"notes\":{},\"reflog_message\":{},\"depth\":{},\"filter\":{},\"jobs\":{},\"timeout\":{},\"retry\":{},\"ip_version\":{},\"bundle\":{},\"archive\":{},\"archive_sha256\":{},\"stat\":{},\"gpg_sign\":{},\"signing_format\":{},\"sources\":[{}],\"failures\":[{}]}}",
            !stat_gagal(&stat_hasil),
            json_str(&args.output.display().to_string()),
            from_json(args),
            json_str(output_branch_efektif(args)),
            origin_json(args),
            remotes_json(args, remotes),
            tag_json(args),
                    tag_message_json(args),
                    encoding_json(args),
                    cleanup_json(args),
                    log_json(args),
                    config_json(configs),
                    description_json(args),
                    object_format_json(args),
                    args.bare,
                    template_json(args),
                    separate_git_dir_json(args),
                    args.no_checkout,
                    shared_json(args),
                    ref_format_hasil,
            json_str(&commit_gabung),
            args.message
                .as_deref()
                .map(json_str)
                .unwrap_or_else(|| "null".to_string()),
            message_file_json(args),
            message_template_json(args),
            args.allow_empty_message,
            args.edit,
            args.author
                .as_deref()
                .map(json_str)
                .unwrap_or_else(|| "null".to_string()),
            args.committer
                .as_deref()
                .map(json_str)
                .unwrap_or_else(|| "null".to_string()),
            args.date
                .as_deref()
                .map(json_str)
                .unwrap_or_else(|| "null".to_string()),
            args.author_date
                .as_deref()
                .map(json_str)
                .unwrap_or_else(|| "null".to_string()),
            args.committer_date
                .as_deref()
                .map(json_str)
                .unwrap_or_else(|| "null".to_string()),
            trailers_json(trailers),
            signoffs_json(signoffs),
            signoff_json(signoffs),
            co_authors_json(co_authors),
            notes_json(notes),
            reflog_message_json(args),
            depth_json(depth_efektif(args)),
            filter_json(filter_efektif(args)),
            jobs_efektif(args),
            timeout_json(timeout_efektif(args)),
            timeout_json(retry_efektif(args)),
            timeout_json(ip_version_efektif(args).map(|n| n as u64)),
            bundle_json(args),
            archive_json(args),
            archive_sha256_json(args),
            stat_json(args, nama, stat_hasil.as_ref(), Some((&commit_gabung, "merge_commit")), "stat_failed_after_merge"),
            gpg_sign_json(args),
            signing_format_json(args),
            sumber_json.join(","),
            if stat_gagal(&stat_hasil) {
                format!(
                    "{{\"code\":\"stat_failed_after_merge\",\"message\":{}}}",
                    json_str("gabungan berhasil dan hasilnya dipertahankan, tetapi ringkasan --stat yang diminta eksplisit gagal dihitung (stat_failed_after_merge); angka sebagian tidak disajikan, jangan ulangi gabungan hanya buat stat")
                )
            } else {
                String::new()
            }
        ), stat_gagal(&stat_hasil)));
    }
    let baris: Vec<String> = args
        .sources
        .iter()
        .enumerate()
        .map(|(i, src)| {
            format!(
                "- {}/ dari {} (branch {}, {} commit, head {})",
                nama[i],
                src.repo,
                hasil[i].branch,
                hasil[i].jumlah_commit,
                hasil[i]
                    .commit
                    .as_deref()
                    .map(|c| &c[..8.min(c.len())])
                    .unwrap_or("empty")
            )
        })
        .collect();
    // Petunjuk bare menyebut repo bare apa adanya:
    // tidak ada folder kerja buat cd/status, jalan
    // masuknya clone; push dari repo bare pakai
    // git -C, tetap manual.
    let petunjuk = if args.bare {
        let asal = match &args.origin {
            Some(origin) => format!(
                "origin sudah tercatat sebagai {origin}, tanpa fetch dan tanpa push. kalau mau push sendiri:\ngit -C {} push -u origin {}",
                args.output.display(),
                output_branch_efektif(args)
            ),
            None => match remotes
                .iter()
                .find(|(nama_remote, _)| nama_remote.eq_ignore_ascii_case("origin"))
            {
                Some((nama_remote, url_remote)) => format!(
                    "{nama_remote} sudah tercatat sebagai {url_remote}, tanpa fetch dan tanpa push. kalau mau push sendiri:\ngit -C {} push -u {nama_remote} {}",
                    args.output.display(),
                    output_branch_efektif(args)
                ),
                None => format!(
                    "kalau mau push sendiri:\ngit -C {} remote add origin <url-repo-baru>\ngit -C {} push -u origin {}",
                    args.output.display(),
                    args.output.display(),
                    output_branch_efektif(args)
                ),
            },
        };
        format!(
            "ini repo bare, tidak ada folder kerja/checkout di dalamnya. buat kerja, clone dulu:\ngit clone {} <folder-kerja>\n{asal}",
            args.output.display()
        )
    } else { match &args.origin {
        Some(origin) => format!(
            "origin sudah tercatat sebagai {origin}, tanpa fetch dan tanpa push. kalau mau push sendiri:\ncd {}\ngit push -u origin {}",
            args.output.display(),
            output_branch_efektif(args)
        ),
        // Origin lewat --remote origin=... juga sudah
        // tercatat, petunjuknya jangan menyuruh menambah
        // origin lagi.
        None => match remotes
            .iter()
            .find(|(nama_remote, _)| nama_remote.eq_ignore_ascii_case("origin"))
        {
            Some((nama_remote, url_remote)) => format!(
                "{nama_remote} sudah tercatat sebagai {url_remote}, tanpa fetch dan tanpa push. kalau mau push sendiri:\ncd {}\ngit push -u {nama_remote} {}",
                args.output.display(),
                output_branch_efektif(args)
            ),
            None => format!(
                "kalau mau push sendiri:\ncd {}\ngit remote add origin <url-repo-baru>\ngit push -u origin {}",
                args.output.display(),
                output_branch_efektif(args)
            ),
        },
    } };
    let tag_baris = match &args.tag {
        Some(tag) => format!("\n- tag beranotasi {tag} menunjuk commit gabungan"),
        None => String::new(),
    };
    let config_baris = if configs.is_empty() {
        String::new()
    } else {
        let kunci: Vec<&str> = configs.iter().map(|(k, _)| k.as_str()).collect();
        format!("\n- config lokal terpasang: {}", kunci.join(", "))
    };
    let remote_baris = if remotes.is_empty() {
        String::new()
    } else {
        let isi: Vec<String> = remotes
            .iter()
            .map(|(nama_remote, url_remote)| format!("{nama_remote} ({url_remote})"))
            .collect();
        format!("\n- remote terpasang: {}", isi.join(", "))
    };
    let template_baris = match &args.template {
        Some(t) => format!(
            "\n- template {t} tersalin ke {}",
            if args.bare {
                "akar repo bare"
            } else if args.separate_git_dir.is_some() {
                "git-dir terpisah"
            } else {
                ".git/"
            }
        ),
        None => String::new(),
    };
    let separate_baris = match &args.separate_git_dir {
        Some(g) => format!(
            "\n- git-dir terpisah di {g}, folder kerja di atas berisi berkas .git penunjuk ke sana"
        ),
        None => String::new(),
    };
    // Baris checkout cuma tampil dengan --no-checkout
    // supaya keluaran teks tanpa flag tetap persis
    // lama; isinya petunjuk checkout manual dan
    // membersihkan bit assume-unchanged sesudahnya.
    let no_checkout_baris = if args.no_checkout {
        format!(
            "\n- checkout: tidak (--no-checkout), folder kerja kosong selain .git dan index sesuai HEAD, git status bersih. buat mengisi berkasnya: cd {} && git checkout . lalu bersihkan tanda assume-unchanged supaya perubahan terbaca lagi: git ls-files -z | git update-index -z --no-assume-unchanged --stdin",
            args.output.display()
        )
    } else {
        String::new()
    };
    let description_baris = match &args.description {
        Some(teks) => format!(
            "\n- description terpasang di {}: {}",
            if args.bare {
                "description (akar repo bare)"
            } else if args.separate_git_dir.is_some() {
                "description (git-dir terpisah)"
            } else {
                ".git/description"
            },
            teks.lines()
                .find(|baris| !baris.trim().is_empty())
                .unwrap_or("")
        ),
        None => String::new(),
    };
    // Baris shared cuma tampil dengan --shared supaya
    // keluaran teks tanpa flag tetap persis lama;
    // di Windows catatannya jujur izin unix tidak
    // diterapkan (Hephaestus).
    let shared_baris = match &args.shared {
        Some(mode) => {
            let config = match shared_config_git(mode) {
                Some(nilai) => format!("core.sharedRepository={nilai}"),
                None => "tanpa core.sharedRepository, izin ikut umask".to_string(),
            };
            let catatan = catatan_shared_windows(Some(mode), cfg!(windows))
                .map(|c| format!("\n- {c}"))
                .unwrap_or_default();
            format!(
                "\n- shared: {mode} ({config}), izin {} diatur mode ini, berkas folder kerja tidak diubah{catatan}",
                if args.bare {
                    "akar repo bare"
                } else if args.separate_git_dir.is_some() {
                    "git-dir terpisah"
                } else {
                    ".git/"
                }
            )
        }
        None => String::new(),
    };
    // Baris ref format cuma tampil dengan
    // --ref-format supaya keluaran teks tanpa flag
    // tetap persis lama.
    // Baris note cuma tampil dengan --note supaya
    // keluaran teks tanpa flag tetap persis lama.
    let note_baris = if notes.is_empty() {
        String::new()
    } else {
        format!(
            "\n- note: {} catatan git notes menempel di commit gabungan (refs/notes/commits, baca pakai git notes show; push branch tidak ikut membawa notes ref, push refs/notes/commits terpisah)",
            notes.len()
        )
    };
    // Baris reflog cuma tampil dengan
    // --reflog-message supaya keluaran teks tanpa
    // flag tetap persis lama.
    let reflog_baris = match &args.reflog_message {
        Some(pesan) => format!(
            "\n- reflog: pesan entri commit gabungan di branch {} dan HEAD: {pesan} (baca pakai git reflog show --format=%gs)",
            output_branch_efektif(args)
        ),
        None => String::new(),
    };
    // Baris pesan kosong cuma tampil dengan
    // --allow-empty-message supaya keluaran teks
    // tanpa flag tetap persis lama.
    let allow_empty_message_baris = if args.allow_empty_message {
        "\n- pesan commit gabungan kosong diizinkan (--allow-empty-message)"
    } else {
        ""
    };
    // Baris edit cuma tampil dengan --edit supaya
    // keluaran teks tanpa flag tetap persis lama.
    let edit_baris = if args.edit {
        "\n- pesan commit gabungan diedit lewat editor (--edit)"
    } else {
        ""
    };
    let ref_format_baris = match &args.ref_format {
        Some(format) => format!(
            "\n- ref format: {format} (penyimpanan ref {}, diteruskan ke git init --ref-format={format})",
            if format == "reftable" {
                "tabel reftable biner"
            } else {
                "berkas ref biasa"
            }
        ),
        None => String::new(),
    };
    // Baris depth cuma tampil dengan --depth dan
    // jujur soal keadaan repo hasil apa adanya:
    // shallow berarti riwayat remote terpotong di
    // batas depth dan hasil ini bukan riwayat
    // utuh; tidak shallow berarti batas itu tidak
    // memotong apa pun kali ini (riwayat remote
    // tidak lebih dalam dari batasnya, atau semua
    // sumber lokal yang diambil penuh). Tanpa
    // janji hemat persen/byte (Sekhmet/Vor).
    let hasil_shallow = depth_efektif(args).is_some() && repo_shallow(output);
    let depth_baris = match depth_efektif(args) {
        Some(n) if hasil_shallow => format!(
            "\n- depth: {n} (riwayat sumber remote dibatasi maks {n} tingkat terbaru, repo hasil shallow/dangkal dan BUKAN riwayat utuh: commit yang lebih tua dari batas itu tidak ada di repo ini, trailer Hiji-Depth: {n} tercatat di commit gabungan)"
        ),
        Some(n) => format!(
            "\n- depth: {n} diminta, tapi repo hasil tidak shallow: batas itu tidak memotong riwayat apa pun kali ini (riwayat sumber remote tidak lebih dalam dari {n} tingkat, atau semua sumber lokal yang diambil penuh)"
        ),
        None => String::new(),
    };
    // Baris jobs cuma tampil dengan --jobs supaya
    // keluaran teks tanpa flag tetap persis lama;
    // urutan gabungan tetap urutan masukan.
    let bundle_baris = match &args.bundle {
        Some(bundle) => format!(
            "\n- bundle: {bundle} (git bundle berisi HEAD, branch {}, dan tag hasil bila ada, riwayat utuh di belakangnya; clone pakai git clone {bundle}; bundle tidak terenkripsi, perlakukan seperti repo-nya sendiri)",
            output_branch_efektif(args)
        ),
        None => String::new(),
    };
    // Baris arsip cuma tampil dengan --archive
    // supaya keluaran teks tanpa flag tetap
    // persis lama; isinya jujur soal potret pohon
    // tanpa .git/riwayat, aturan ekspor, dan
    // batas submodule/symlink/LFS (Heimdall).
    let archive_baris = match &args.archive {
        Some(archive) => {
            let prefix = archive_prefix_efektif(args);
            let awalan = if prefix.is_empty() {
                "tanpa awalan folder".to_string()
            } else {
                format!("awalan folder {prefix}")
            };
            let catatan_alat = match alat_archive_dipakai {
                Some(alat) => format!("; ditulis lewat {alat}"),
                None => String::new(),
            };
            let pendamping = match archive_sha256_path(args) {
                Some(path) => format!(
                    "; pendamping sha256: {path} (satu baris sha256sum, periksa dengan sha256sum -c dari folder arsip)"
                ),
                None => String::new(),
            };
            format!(
                "\n- arsip: {archive} ({} pohon commit gabungan tanpa .git dan tanpa riwayat commit, {awalan}{catatan_alat}; export-ignore/export-subst .gitattributes dihormati, jadi berkas bisa terbuang atau isinya tersubstitusi; isi submodule tidak ikut, symlink cuma tautannya tanpa mengikuti target, berkas LFS cuma pointer-nya{pendamping}; arsip tidak terenkripsi, perlakukan seperti berkasnya sendiri)",
                label_archive(archive)
            )
        }
        None => String::new(),
    };
    let jobs_baris = if args.jobs.is_some() {
        format!(
            "\n- jobs: {} (sumber diambil maks {} bersamaan, digabung urutan masukan, hasil sama dengan --jobs 1)",
            jobs_efektif(args),
            jobs_efektif(args)
        )
    } else {
        String::new()
    };
    let filter_baris = match filter_efektif(args) {
        Some(spec) => format!(
            "\n- filter: {spec} (sumber remote diambil partial clone, repo hasil parsial dan BUKAN isi utuh: objek yang tersaring belum ada sampai dibutuhkan lalu diambil susulan dari promisor sumbernya, jadi checkout dan telusur riwayat bisa butuh jaringan dan bisa gagal offline; trailer Hiji-Filter: {spec} tercatat bila filter benar-benar diterapkan)"
        ),
        None => String::new(),
    };
    let frasa_riwayat = if hasil_shallow {
        "riwayat yang terambil bisa ditelusuri pakai git log, sebatas batas depth di atas"
    } else {
        "riwayat lama bisa ditelusuri pakai git log"
    };
    let stat_baris = stat_baris_teks(
        args,
        nama,
        stat_hasil.as_ref(),
        &format!(
            "pohon commit gabungan {}",
            &commit_gabung[..8.min(commit_gabung.len())]
        ),
        "gagal [stat_failed_after_merge]: ringkasan --stat yang diminta eksplisit tidak dapat dihitung, jadi perintah berakhir bukan nol; commit gabungan sudah jadi dan tetap sah, jangan ulangi gabungan hanya buat stat",
    );
    // Vonis gabungan tampil dulu, kegagalan stat
    // sesudahnya di baris stat (tefnut); kata
    // pembuka tidak mengklaim keseluruhan beres
    // bila stat gagal.
    Ok((format!(
        "{}, repo gabungan{} jadi di {}\n{}\n- commit gabungan {} berparent semua head di atas, {frasa_riwayat}{tag_baris}{config_baris}{remote_baris}{template_baris}{description_baris}{separate_baris}{no_checkout_baris}{shared_baris}{ref_format_baris}{note_baris}{reflog_baris}{depth_baris}{filter_baris}{jobs_baris}{bundle_baris}{archive_baris}{stat_baris}{allow_empty_message_baris}{edit_baris}\n\nprogram ini tidak push. {petunjuk}",
        if stat_gagal(&stat_hasil) {
            "gabungan berhasil"
        } else {
            "beres"
        },
        if args.bare { " bare" } else { "" },
        args.output.display(),
        baris.join("\n"),
        &commit_gabung[..8.min(commit_gabung.len())],
    ), stat_gagal(&stat_hasil)))
}

/// Baca trailer Hiji-Source dari pesan commit: (folder, branch, sha).
/// Sha dan branch diambil dari kanan supaya folder boleh berisi spasi.
fn baca_trailer(pesan: &str) -> Vec<(String, String, String)> {
    // Hanya blok terakhir (footer) yang dibaca; baris mirip trailer
    // di badan pesan bukan acuan sah (masukan Poseidon).
    let footer = pesan.rsplit("\n\n").next().unwrap_or("");
    let mut hasil = Vec::new();
    for baris in footer.lines() {
        let Some(sisa) = baris.trim().strip_prefix("Hiji-Source:") else {
            continue;
        };
        let bagian: Vec<&str> = sisa.trim().rsplitn(3, ' ').collect();
        if bagian.len() == 3
            && (bagian[0] == "empty"
                || (bagian[0].len() >= 7
                    && bagian[0].chars().all(|c| c.is_ascii_hexdigit())))
        {
            let folder = bagian[2].trim();
            if folder.is_empty()
                || folder.contains('/')
                || folder.contains('\\')
                || folder == ".."
                || folder.starts_with('-')
            {
                continue;
            }
            hasil.push((
                folder.to_string(),
                bagian[1].to_string(),
                bagian[0].to_string(),
            ));
        }
    }
    hasil
}


/// Escape string buat JSON tanpa dependensi tambahan.
fn json_escape(s: &str) -> String {
    let mut out = String::with_capacity(s.len() + 2);
    for c in s.chars() {
        match c {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if (c as u32) < 0x20 => out.push_str(&format!("\\u{:04x}", c as u32)),
            c => out.push(c),
        }
    }
    out
}

fn json_str(s: &str) -> String {
    format!("\"{}\"", json_escape(s))
}

/// Field "trailers" buat JSON dry-run dan gabung: urutan sama
/// seperti flag, kunci dobel dipertahankan, tanpa flag "[]".
fn trailers_json(trailers: &[(String, String)]) -> String {
    let isi: Vec<String> = trailers
        .iter()
        .map(|(kunci, nilai)| {
            format!(
                "{{\"key\":{},\"value\":{}}}",
                json_str(kunci),
                json_str(nilai)
            )
        })
        .collect();
    format!("[{}]", isi.join(","))
}

/// Satu objek JSON buat kegagalan sebelum verify sempat jalan,
/// supaya stdout tetap JSON murni buat script/CI.
fn json_gagal_awal_strict(
    output: &Path,
    kode: &str,
    pesan: &str,
    strict: bool,
    archive: &str,
    archive_sha256: &str,
) -> String {
    format!(
        "{{\"ok\":false,\"strict\":{},\"depth\":null,\"filter\":null,\"timeout\":null,\"retry\":null,\"ip_version\":null,\"bundle\":null,\"archive\":{},\"archive_sha256\":{},\"stat\":null,\"output\":{},\"ref_format\":{},\"reference\":null,\"merge_commit\":null,\"integrity\":{{\"fsck\":\"skipped\"}},{},{},{},\"sources\":[],\"failures\":[{{\"code\":{},\"message\":{}}}]}}",
        strict,
        archive,
        archive_sha256,
        json_str(&output.display().to_string()),
        if output.is_dir() {
            ref_format_output_json(output)
        } else {
            json_str("unknown")
        },
        lfs_json(&HasilPindaiLfs::kosong_belum_dipindai()),
        submodules_json(&HasilPindaiSubmodule::kosong_belum_dipindai()),
        symlinks_json(&HasilPindaiSymlink::kosong_belum_dipindai()),
        json_str(kode),
        json_str(pesan)
    )
}

/// Kegagalan awal verify bundle: skema verify
/// yang sama, field bundle path persis seperti
/// diberikan dan output null (tidak ada folder
/// output di bentuk ini). Salah bentuk yang
/// masih membawa posisi output menampilkan
/// output itu apa adanya.
fn json_gagal_awal_bundle(args: &Args, kode: &str, pesan: &str) -> String {
    format!(
        "{{\"ok\":false,\"strict\":{},\"depth\":null,\"filter\":null,\"timeout\":null,\"retry\":null,\"ip_version\":null,\"bundle\":{},\"archive\":{},\"archive_sha256\":{},\"stat\":null,\"output\":{},\"ref_format\":\"unknown\",\"reference\":null,\"merge_commit\":null,\"integrity\":{{\"fsck\":\"skipped\"}},{},{},{},\"sources\":[],\"failures\":[{{\"code\":{},\"message\":{}}}]}}",
        args.strict,
        bundle_json(args),
        archive_json(args),
        archive_sha256_json(args),
        if args.bundle_verify {
            "null".to_string()
        } else {
            json_str(&args.output.display().to_string())
        },
        lfs_json(&HasilPindaiLfs::kosong_belum_dipindai()),
        submodules_json(&HasilPindaiSubmodule::kosong_belum_dipindai()),
        symlinks_json(&HasilPindaiSymlink::kosong_belum_dipindai()),
        json_str(kode),
        json_str(pesan)
    )
}

/// Satu objek JSON buat kegagalan --dry-run --json.
fn json_gagal_dry(
    output: &Path,
    kode: &str,
    pesan: &str,
    ref_format: &str,
    archive: &str,
    archive_sha256: &str,
) -> String {
    format!(
        "{{\"ok\":false,\"dry_run\":true,\"output\":{},\"ref_format\":{},\"archive\":{},\"archive_sha256\":{},\"stat\":null,\"sources\":[],\"merge_parent_count\":null,\"failures\":[{{\"code\":{},\"message\":{}}}]}}",
        json_str(&output.display().to_string()),
        ref_format,
        archive,
        archive_sha256,
        json_str(kode),
        json_str(pesan)
    )
}

/// Satu objek JSON buat kegagalan gabung --json, bentuknya sejajar
/// verify --json: ok, output, merge_commit, sources, failures.
fn json_gagal_gabung(
    output: &Path,
    kode: &str,
    pesan: &str,
    ref_format: &str,
    archive: &str,
    archive_sha256: &str,
) -> String {
    format!(
        "{{\"ok\":false,\"output\":{},\"ref_format\":{},\"archive\":{},\"archive_sha256\":{},\"stat\":null,\"merge_commit\":null,\"sources\":[],\"failures\":[{{\"code\":{},\"message\":{}}}]}}",
        json_str(&output.display().to_string()),
        ref_format,
        archive,
        archive_sha256,
        json_str(kode),
        json_str(pesan)
    )
}

/// Kegagalan awal (duplikat, nama bentrok/tidak valid): JSON sesuai
/// mode kalau --json, selain itu teks manusia seperti sebelumnya.
fn gagal_awal(args: &Args, kode: &str, pesan: String) -> String {
    // Verify menang atas dry-run: gabungan
    // keduanya ditolak sebagai verify (mis.
    // --verify --bundle --dry-run), jadi
    // bentuk JSON-nya bentuk verify.
    if args.json && args.verify && args.bundle.is_some() {
        json_gagal_awal_bundle(args, kode, &pesan)
    } else if args.json && args.verify {
        json_gagal_awal_strict(&args.output, kode, &pesan, args.strict, &archive_json(args), &archive_sha256_json(args))
    } else if args.json && args.dry_run {
        json_gagal_dry(&args.output, kode, &pesan, &ref_format_json(args), &archive_json(args), &archive_sha256_json(args))
    } else if args.json {
        json_gagal_gabung(&args.output, kode, &pesan, &ref_format_json(args), &archive_json(args), &archive_sha256_json(args))
    } else {
        pesan
    }
}

/// Kode kegagalan gabung dari pesan errornya, sejajar kode dry-run
/// buat sebab yang sama.
fn kode_gagal_gabung(pesan: &str) -> &'static str {
    if pesan.contains("melewati --timeout") {
        "fetch_timeout"
    } else if pesan.contains("note gabungan gagal") {
        "note_failed"
    } else if pesan.contains("git init --ref-format=") {
        "ref_format_failed"
    } else if pesan.contains("shallow") {
        "shallow_source"
    } else if pesan.contains("tidak ada di repo") || pesan.contains("tidak ketemu") {
        "branch_not_found"
    } else if pesan.contains("remote gabungan gagal") {
        "remote_failed"
    } else if pesan.contains("config gabungan gagal") {
        "config_failed"
    } else if pesan.contains("template gabungan gagal") {
        "template_failed"
    } else if pesan.contains("description gabungan gagal") {
        "description_failed"
    } else if pesan.to_lowercase().contains("tidak didukung git setempat") {
        "archive_format_unsupported"
    } else if pesan.contains("arsip gabungan gagal") {
        "archive_failed"
    } else if pesan.contains("bundle gabungan gagal") {
        "bundle_failed"
    } else if pesan.contains("tag gabungan gagal") {
        "tag_failed"
    } else if pesan.contains("tanda tangan gpg") {
        "gpg_sign_failed"
    } else if pesan.contains("tidak ditemukan atau tidak bisa diakses")
        || pesan.contains("gagal mengambil repo")
    {
        "source_unavailable"
    } else {
        "merge_failed"
    }
}

/// --dry-run --json: selesaikan tiap sumber (branch, head, jumlah
/// commit lokal) dan periksa output, tanpa menulis apa pun.
/// Jumlah commit sumber remote null: tidak ada fetch di dry-run,
/// jadi angkanya memang tidak diketahui, bukan ditebak.
fn dry_run_json(
    args: &Args,
    nama: &[String],
    trailers: &[(String, String)],
    signoffs: &[String],
    co_authors: &[String],
    configs: &[(String, String)],
    remotes: &[(String, String)],
    notes: &[String],
) -> Result<String, String> {
    let output = &args.output_abs;
    if output.exists() && !output.is_dir() {
        let pesan = format!(
            "waduh, {} sudah ada dan bukan folder, pilih folder output lain",
            args.output.display()
        );
        return Err(json_gagal_dry(&args.output, "output_not_folder", &pesan, &ref_format_json(args), &archive_json(args), &archive_sha256_json(args)));
    }
    if output.is_dir() {
        match fs::read_dir(output) {
            Ok(mut isi) => {
                if isi.next().is_some() {
                    let pesan = format!(
                        "waduh, folder output {} sudah berisi, kosongkan dulu atau pilih folder lain, tidak ada yang kuubah",
                        args.output.display()
                    );
                    return Err(json_gagal_dry(&args.output, "output_not_empty", &pesan, &ref_format_json(args), &archive_json(args), &archive_sha256_json(args)));
                }
            }
            Err(e) => {
                let pesan = format!("waduh, folder output tidak bisa dibaca: {e}");
                return Err(json_gagal_dry(&args.output, "output_not_folder", &pesan, &ref_format_json(args), &archive_json(args), &archive_sha256_json(args)));
            }
        }
    }

    let mut sumber_json: Vec<String> = Vec::new();
    // Baris --verbose sejajar sumber_json, dicetak ke
    // stderr sesudah semua sumber teresolusi; stdout
    // JSON persis sama dan tanpa field verbose.
    let mut verbose_baris = vec![
        "dry-run plan: nothing will be written".to_string(),
        format!("output: {}", args.output.display()),
    ];
    for (i, src) in args.sources.iter().enumerate() {
        let repo = normalkan_repo(&src.repo);
        let label = format!("{}", i + 1);
        if Path::new(&repo).is_dir()
            && git(&["rev-parse", "--is-shallow-repository"], Some(Path::new(&repo)))
                .map(|v| v == "true")
                .unwrap_or(false)
        {
            let pesan = format!(
                "waduh, repo {label} '{}' shallow, riwayatnya kepotong; ambil dulu riwayat penuhnya (git fetch --unshallow) baru gabung",
                src.repo
            );
            return Err(json_gagal_dry(&args.output, "shallow_source", &pesan, &ref_format_json(args), &archive_json(args), &archive_sha256_json(args)));
        }
        // Sumber kosong bareng --log: dicatat empty di
        // rencana, commit null, nol commit, tanpa menulis.
        if args.log.is_some()
            && repo_kosong(
                &repo,
                ip_version_efektif(args),
                timeout_efektif(args),
                &args.object_format_efektif,
            )
        {
            sumber_json.push(format!(
                "{{\"folder\":{},\"repo\":{},\"ref_format\":{},\"branch\":{},\"commit\":null,\"commits\":0}}",
                json_str(&nama[i]),
                json_str(&src.repo),
                ref_format_sumber_json(&src.repo),
                json_str(&branch_kosong(&repo, &src.branch))
            ));
            verbose_baris.push(verbose_sumber(
                i,
                &src.repo,
                &nama[i],
                &branch_kosong(&repo, &src.branch),
                "empty",
                "0",
            ));
            continue;
        }
        let branch = match tentukan_branch(
            &repo,
            &src.branch,
            &label,
            timeout_efektif(args),
            ip_version_efektif(args),
            &args.object_format_efektif,
        ) {
            Ok(b) => b,
            Err(e) => {
                // Branch disebut tapi tidak ada, atau repo kosong
                // tanpa branch utama: branch_not_found. Selain itu
                // sumbernya yang tidak bisa diakses.
                let kode = if e.contains("melewati --timeout") {
                    "fetch_timeout"
                } else if e.contains("tidak ada di repo") || e.contains("tidak ketemu") {
                    "branch_not_found"
                } else {
                    "source_unavailable"
                };
                return Err(json_gagal_dry(&args.output, kode, &e, &ref_format_json(args), &archive_json(args), &archive_sha256_json(args)));
            }
        };
        // Sha head branch: sumber remote
        // ber- --ipv4/--ipv6 lewat probe
        // terbatas, selain itu ls-remote
        // seperti lama (head_sumber).
        let commit = match head_sumber(
            &repo,
            &branch,
            ip_version_efektif(args),
            timeout_efektif(args),
            &args.object_format_efektif,
        ) {
            Ok(c) => c,
            Err(e) => {
                let pesan = format!(
                    "waduh, repo {label} '{}' tidak ditemukan atau tidak bisa diakses: {e}",
                    src.repo
                );
                return Err(json_gagal_dry(&args.output, "source_unavailable", &pesan, &ref_format_json(args), &archive_json(args), &archive_sha256_json(args)));
            }
        };
        let Some(commit) = commit else {
            let pesan = format!(
                "waduh, branch '{branch}' tidak ada di repo {label} '{}'",
                src.repo
            );
            return Err(json_gagal_dry(&args.output, "branch_not_found", &pesan, &ref_format_json(args), &archive_json(args), &archive_sha256_json(args)));
        };
        let commits = if Path::new(&repo).is_dir() {
            git(&["rev-list", "--count", &commit], Some(Path::new(&repo)))
                .ok()
                .and_then(|v| v.parse::<u64>().ok())
        } else {
            None
        };
        sumber_json.push(format!(
            "{{\"folder\":{},\"repo\":{},\"ref_format\":{},\"branch\":{},\"commit\":{},\"commits\":{}}}",
            json_str(&nama[i]),
            json_str(&src.repo),
            ref_format_sumber_json(&src.repo),
            json_str(&branch),
            json_str(&commit),
            commits
                .map(|n| n.to_string())
                .unwrap_or_else(|| "null".to_string())
        ));
        verbose_baris.push(verbose_sumber(
            i,
            &src.repo,
            &nama[i],
            &branch,
            &commit,
            &commits
                .map(|n| n.to_string())
                .unwrap_or_else(|| "unknown".to_string()),
        ));
    }
    if let Some(n) = depth_efektif(args) {
        verbose_baris.push(format!(
            "depth: {n} (remote sources only, local sources fetched in full; planned result is shallow, not complete history)"
        ));
    }
    if let Some(spec) = filter_efektif(args) {
        verbose_baris.push(format!(
            "filter: {spec} (remote sources only, local sources fetched in full; planned result is partial, not complete)"
        ));
    }
    if args.jobs.is_some() {
        verbose_baris.push(format!(
            "jobs: {} (sources would be fetched at most {} at a time, merged in input order; dry-run fetches nothing)",
            jobs_efektif(args),
            jobs_efektif(args)
        ));
    }
    verbose_baris.push("merge commit: not created (dry-run, nothing written)".to_string());
    cetak_verbose(args, &verbose_baris);
    // --depth tidak diterapkan ke sumber lokal:
    // peringatan stderr, stdout JSON tetap murni.
    peringatan_depth_lokal(args);
    peringatan_filter_lokal(args);
    peringatan_timeout_lokal(args);
    peringatan_retry_lokal(args);
    peringatan_ip_lokal(args);

    Ok(format!(
        "{{\"ok\":true,\"dry_run\":true,\"output\":{},\"from\":{},\"output_branch\":{},\"origin\":{},\"remotes\":{},\"tag\":{},\"tag_message\":{},\"encoding\":{},\"cleanup\":{},\"log\":{},\"config\":{},\"description\":{},\"object_format\":{},\"bare\":{},\"template\":{},\"separate_git_dir\":{},\"no_checkout\":{},\"shared\":{},\"ref_format\":{},\"message\":{},\"message_file\":{},\"message_template\":{},\"allow_empty_message\":{},\"edit\":{},\"author\":{},\"committer\":{},\"date\":{},\"author_date\":{},\"committer_date\":{},\"trailers\":{},\"signoffs\":{},\"signoff\":{},\"co_authors\":{},\"notes\":{},\"reflog_message\":{},\"depth\":{},\"filter\":{},\"jobs\":{},\"timeout\":{},\"retry\":{},\"ip_version\":{},\"bundle\":{},\"archive\":{},\"archive_sha256\":{},\"stat\":null,\"gpg_sign\":{},\"signing_format\":{},\"sources\":[{}],\"merge_parent_count\":{},\"failures\":[]}}",
        json_str(&args.output.display().to_string()),
        from_json(args),
        json_str(output_branch_efektif(args)),
        origin_json(args),
        remotes_json(args, remotes),
        tag_json(args),
                    tag_message_json(args),
                    encoding_json(args),
                    cleanup_json(args),
                    log_json(args),
                    config_json(configs),
                    description_json(args),
                    object_format_json(args),
                    args.bare,
                    template_json(args),
                    separate_git_dir_json(args),
                    args.no_checkout,
                    shared_json(args),
                    ref_format_json(args),
        args.message
            .as_deref()
            .map(json_str)
            .unwrap_or_else(|| "null".to_string()),
        message_file_json(args),
        message_template_json(args),
        args.allow_empty_message,
        args.edit,
        args.author
            .as_deref()
            .map(json_str)
            .unwrap_or_else(|| "null".to_string()),
        args.committer
            .as_deref()
            .map(json_str)
            .unwrap_or_else(|| "null".to_string()),
        args.date
            .as_deref()
            .map(json_str)
            .unwrap_or_else(|| "null".to_string()),
        args.author_date
            .as_deref()
            .map(json_str)
            .unwrap_or_else(|| "null".to_string()),
        args.committer_date
            .as_deref()
            .map(json_str)
            .unwrap_or_else(|| "null".to_string()),
        trailers_json(trailers),
        signoffs_json(signoffs),
        signoff_json(signoffs),
        co_authors_json(co_authors),
        notes_json(notes),
        reflog_message_json(args),
        depth_json(depth_efektif(args)),
        filter_json(filter_efektif(args)),
        jobs_efektif(args),
        timeout_json(timeout_efektif(args)),
        timeout_json(retry_efektif(args)),
        timeout_json(ip_version_efektif(args).map(|n| n as u64)),
        bundle_json(args),
        archive_json(args),
        archive_sha256_json(args),
        gpg_sign_json(args),
        signing_format_json(args),
        sumber_json.join(","),
        args.sources.len()
    ))
}

/// Batas entri yang ditampilkan per kategori di
/// laporan verify (run 29 Des 05.01): daftar JSON
/// dan teks manusia maks segini entri terurut path,
/// total sebenarnya selalu dilaporkan terpisah, dan
/// vonis strict/invalid tetap dari pindaian penuh.
/// Satu titik bersama ini dipakai folder verify
/// dan bundle verify lewat fungsi *_json dan
/// terapkan_* yang sama.
const BATAS_TAMPIL_VERIFY: usize = 100;

/// Field pendamping batas tampil buat JSON verify:
/// <nama>_total dan <nama>_truncated selalu hadir,
/// termasuk saat daftarnya kosong atau tepat di
/// batas (truncated false). Terpotongnya daftar
/// tampil beda dari pindaian tidak lengkap, yang
/// dilaporkan terpisah.
fn pendamping_batas_json(nama: &str, total: usize) -> String {
    format!(
        ",\"{nama}_total\":{total},\"{nama}_truncated\":{}",
        total > BATAS_TAMPIL_VERIFY
    )
}

/// Baris ringkasan batas tampil buat teks manusia:
/// total pindaian penuh, yang ditampilkan, dan
/// yang terpotong dari daftar tampil.
fn ringkasan_batas_teks(label: &str, total: usize) -> String {
    let tampil = total.min(BATAS_TAMPIL_VERIFY);
    format!(
        "- ringkasan {label}: total {total}, ditampilkan {tampil}, terpotong {}",
        total - tampil
    )
}

/// Satu berkas pointer Git LFS sah di pohon hasil
/// gabungan (run 29 Des 01.01, tim Zeus+Aegir+Ra,
/// masukan Kratos/Artemis/Anubis/Ran/Jord/Gefjun/
/// Mani/Vor/Osiris/Isis/Horus/Poseidon). Objek LFS
/// di balik pointer tidak ikut terverifikasi:
/// yang dilaporkan keberadaan pointer-nya saja.
struct PointerLfs {
    path: String,
    oid: String,
    size: u64,
}

/// Pointer rusak: baris pertama persis header
/// pointer Git LFS, tapi oid/size-nya tidak sah
/// (Isis). Bukan pointer valid dan bukan berkas
/// biasa: header menunjukkan berkas memang
/// dimaksudkan sebagai pointer, jadi identitas
/// objeknya yang tidak bisa dipercaya membuat
/// verify gagal di mode biasa maupun strict.
struct PointerLfsRusak {
    path: String,
    alasan: &'static str,
}

struct HasilPindaiLfs {
    pointer: Vec<PointerLfs>,
    rusak: Vec<PointerLfsRusak>,
    /// False bila ada kandidat yang tidak bisa
    /// dibaca (blob hilang tersaring, ls-tree
    /// gagal): bukan "tidak ada pointer", tapi
    /// "tidak bisa diperiksa penuh" (Ran).
    lengkap: bool,
    sebab_tidak_lengkap: Option<String>,
}

impl HasilPindaiLfs {
    fn kosong_belum_dipindai() -> Self {
        HasilPindaiLfs {
            pointer: Vec::new(),
            rusak: Vec::new(),
            lengkap: false,
            sebab_tidak_lengkap: None,
        }
    }
}

/// Klasifikasi isi berkas kecil sebagai pointer
/// Git LFS. None = bukan pointer (baris pertama
/// bukan header persis, jadi teks yang sekadar
/// menyebut LFS tidak salah tuduh). Some(Ok) =
/// pointer sah: baris pertama persis header,
/// baris oid sha256: diikuti tepat 64 heksadesimal
/// kecil, baris size bilangan desimal nonnegatif
/// yang muat di u64; urutan oid/size boleh
/// tertukar dan baris ekstensi kunci-nilai lain
/// diabaikan (Kratos, format pointer memang
/// mengizinkan ekstensi). Some(Err(alasan)) =
/// header persis tapi sisanya rusak (Isis):
/// missing_oid, missing_size, invalid_oid,
/// invalid_size, atau invalid_line buat baris
/// yang tidak berbentuk kunci-nilai. Akhir baris
/// CRLF diterima sebagai terminator, isi barisnya
/// tetap harus persis.
fn klasifikasi_pointer_lfs(isi: &[u8]) -> Option<Result<(String, u64), &'static str>> {
    const HEADER: &[u8] = b"version https://git-lfs.github.com/spec/v1";
    let mut baris_baris: Vec<&[u8]> = isi.split(|b| *b == b'\n').collect();
    // Newline penutup menghasilkan potongan kosong
    // terakhir; itu bukan baris isi.
    if baris_baris.last().map(|b| b.is_empty()).unwrap_or(false) {
        baris_baris.pop();
    }
    fn bersih<'a>(baris: &'a [u8]) -> &'a [u8] {
        baris.strip_suffix(b"\r").unwrap_or(baris)
    }
    let Some(pertama) = baris_baris.first() else {
        return None;
    };
    if bersih(pertama) != HEADER {
        return None;
    }
    let mut oid: Option<String> = None;
    let mut size: Option<u64> = None;
    for mentah in &baris_baris[1..] {
        let baris = bersih(mentah);
        let Some(pemisah) = baris.iter().position(|b| *b == b' ') else {
            return Some(Err("invalid_line"));
        };
        let (kunci, nilai) = (&baris[..pemisah], &baris[pemisah + 1..]);
        if kunci.is_empty()
            || !kunci
                .iter()
                .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || *b == b'-')
            || nilai.is_empty()
        {
            return Some(Err("invalid_line"));
        }
        match kunci {
            b"oid" => {
                if oid.is_some() {
                    return Some(Err("invalid_oid"));
                }
                let Some(hex) = nilai.strip_prefix(b"sha256:") else {
                    return Some(Err("invalid_oid"));
                };
                if hex.len() != 64
                    || !hex
                        .iter()
                        .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(b))
                {
                    return Some(Err("invalid_oid"));
                }
                oid = Some(String::from_utf8_lossy(hex).into_owned());
            }
            b"size" => {
                if size.is_some()
                    || !nilai.iter().all(|b| b.is_ascii_digit())
                {
                    return Some(Err("invalid_size"));
                }
                match String::from_utf8_lossy(nilai).parse::<u64>() {
                    Ok(n) => size = Some(n),
                    Err(_) => return Some(Err("invalid_size")),
                }
            }
            // Baris ekstensi pointer (mis. ext-...)
            // diabaikan, bukan bukti rusak.
            _ => {}
        }
    }
    match (oid, size) {
        (Some(oid), Some(size)) => Some(Ok((oid, size))),
        (None, _) => Some(Err("missing_oid")),
        (_, None) => Some(Err("missing_size")),
    }
}

/// Pindai pohon hasil gabungan mencari pointer
/// Git LFS tanpa membaca working tree, yang bisa
/// sudah ter-smudge jadi berkas asli (Gefjun):
/// metadata dari git ls-tree -r -z -l, kandidat
/// hanya blob reguler (100644/100755) berukuran
/// < 1024 byte sesuai batas format pointer,
/// isinya dibaca batch dan OID yang sama
/// didedupe. Symlink dan submodule (gitlink)
/// dilewati, .gitattributes tidak dijadikan
/// gerbang saringan. Berkas >= 1024 byte tidak
/// pernah dibuka, jadi berkas besar yang diawali
/// teks mirip header tidak dituduh. Kandidat yang
/// blob-nya hilang (mis. tersaring --filter)
/// membuat pindaian tidak lengkap, bukan bersih.
fn pindai_pointer_lfs(
    jalankan: &dyn Fn(&[&str], Option<&[u8]>) -> Result<Vec<u8>, String>,
    pohon: &str,
) -> HasilPindaiLfs {
    let mut hasil = HasilPindaiLfs {
        pointer: Vec::new(),
        rusak: Vec::new(),
        lengkap: true,
        sebab_tidak_lengkap: None,
    };
    let tidak_lengkap = |hasil: &mut HasilPindaiLfs, sebab: String| {
        hasil.lengkap = false;
        if hasil.sebab_tidak_lengkap.is_none() {
            hasil.sebab_tidak_lengkap = Some(sebab);
        }
    };
    let daftar = match jalankan(&["ls-tree", "-r", "-z", "-l", pohon], None) {
        Ok(d) => d,
        Err(e) => {
            let ringkas = e.lines().next().unwrap_or("git ls-tree gagal");
            tidak_lengkap(&mut hasil, format!("pohon hasil tidak bisa didaftar: {ringkas}"));
            return hasil;
        }
    };
    // Kandidat per OID blob: satu pointer yang
    // muncul di banyak path dibaca sekali, semua
    // path tetap dilaporkan.
    let mut kandidat: Vec<(String, Vec<String>)> = Vec::new();
    for entri in daftar.split(|b| *b == 0) {
        if entri.is_empty() {
            continue;
        }
        let Some(tab) = entri.iter().position(|b| *b == b'\t') else {
            tidak_lengkap(&mut hasil, "entri pohon hasil tidak terbaca".to_string());
            continue;
        };
        let (meta, path_mentah) = (&entri[..tab], &entri[tab + 1..]);
        let kolom: Vec<&[u8]> = meta
            .split(|b| *b == b' ')
            .filter(|k| !k.is_empty())
            .collect();
        if kolom.len() != 4 {
            tidak_lengkap(&mut hasil, "entri pohon hasil tidak terbaca".to_string());
            continue;
        }
        let (mode, jenis, oid_blob, ukuran) = (kolom[0], kolom[1], kolom[2], kolom[3]);
        if jenis != b"blob" || (mode != b"100644" && mode != b"100755") {
            continue;
        }
        let path = String::from_utf8_lossy(path_mentah).into_owned();
        let ukuran: Option<u64> = String::from_utf8_lossy(ukuran).parse().ok();
        let Some(ukuran) = ukuran else {
            // Ukuran "-" pada blob reguler berarti
            // blob-nya tidak ada di repo ini.
            tidak_lengkap(
                &mut hasil,
                format!("blob {path} tidak ada di repo ini, isinya tidak bisa diperiksa"),
            );
            continue;
        };
        if ukuran >= 1024 {
            continue;
        }
        let oid_blob = String::from_utf8_lossy(oid_blob).into_owned();
        match kandidat.iter_mut().find(|(o, _)| *o == oid_blob) {
            Some((_, paths)) => paths.push(path),
            None => kandidat.push((oid_blob, vec![path])),
        }
    }
    if kandidat.is_empty() {
        return hasil;
    }
    let masukan: Vec<u8> = kandidat
        .iter()
        .flat_map(|(oid, _)| format!("{oid}\n").into_bytes())
        .collect();
    let keluaran = match jalankan(&["cat-file", "--batch"], Some(&masukan)) {
        Ok(k) => k,
        Err(e) => {
            let ringkas = e.lines().next().unwrap_or("git cat-file gagal");
            tidak_lengkap(
                &mut hasil,
                format!("isi berkas kecil di pohon hasil tidak bisa dibaca: {ringkas}"),
            );
            return hasil;
        }
    };
    // Keluaran batch per permintaan berurutan:
    // "<oid> blob <ukuran>\n<isi>\n" atau
    // "<oid> missing\n".
    let mut posisi = 0usize;
    for (oid_blob, paths) in &kandidat {
        let Some(akhir_baris) = keluaran[posisi..].iter().position(|b| *b == b'\n') else {
            tidak_lengkap(&mut hasil, "keluaran git cat-file terpotong".to_string());
            break;
        };
        let kepala = String::from_utf8_lossy(&keluaran[posisi..posisi + akhir_baris])
            .into_owned();
        posisi += akhir_baris + 1;
        let kolom: Vec<&str> = kepala.split_whitespace().collect();
        if kolom.len() == 2 && kolom[1] == "missing" {
            tidak_lengkap(
                &mut hasil,
                format!(
                    "blob {} tidak ada di repo ini, isinya tidak bisa diperiksa",
                    paths[0]
                ),
            );
            continue;
        }
        let ukuran_isi: Option<usize> = if kolom.len() == 3 && kolom[1] == "blob" {
            kolom[2].parse().ok()
        } else {
            None
        };
        let Some(ukuran_isi) = ukuran_isi else {
            tidak_lengkap(&mut hasil, "keluaran git cat-file tidak terbaca".to_string());
            break;
        };
        if posisi
            .checked_add(ukuran_isi)
            .map(|akhir| akhir >= keluaran.len())
            .unwrap_or(true)
        {
            tidak_lengkap(&mut hasil, "keluaran git cat-file terpotong".to_string());
            break;
        }
        let isi = &keluaran[posisi..posisi + ukuran_isi];
        // Satu newline pemisah sesudah isi.
        posisi += ukuran_isi + 1;
        match klasifikasi_pointer_lfs(isi) {
            None => {}
            Some(Ok((oid, size))) => {
                for path in paths {
                    hasil.pointer.push(PointerLfs {
                        path: path.clone(),
                        oid: oid.clone(),
                        size,
                    });
                }
            }
            Some(Err(alasan)) => {
                for path in paths {
                    hasil.rusak.push(PointerLfsRusak {
                        path: path.clone(),
                        alasan,
                    });
                }
            }
        }
        let _ = oid_blob;
    }
    hasil.pointer.sort_by(|a, b| a.path.cmp(&b.path));
    hasil.rusak.sort_by(|a, b| a.path.cmp(&b.path));
    hasil
}

/// Path buat teks manusia: karakter kontrol
/// (termasuk newline dari nama berkas) di-escape
/// supaya path tidak menyisipkan baris palsu ke
/// laporan (Poseidon). JSON memakai json_str.
fn path_teks_aman(path: &str) -> String {
    let mut out = String::with_capacity(path.len());
    for c in path.chars() {
        match c {
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            '\\' => out.push_str("\\\\"),
            c if (c as u32) < 0x20 => out.push_str(&format!("\\u{:04x}", c as u32)),
            c => out.push(c),
        }
    }
    out
}

/// Field JSON LFS verify, sejajar field verify
/// lain dan selalu hadir walau kosong (Poseidon),
/// dengan rincian oid/size per pointer (Ran,
/// Anubis, Horus). Daftar dipotong
/// BATAS_TAMPIL_VERIFY entri pertama urut path,
/// count dan lfs_pointers_total selalu total
/// sebenarnya, truncated hanya bila melebihi
/// batas; invalid_lfs_pointers sama.
fn lfs_json(hasil: &HasilPindaiLfs) -> String {
    let mut pointer: Vec<&PointerLfs> = hasil.pointer.iter().collect();
    pointer.sort_by(|a, b| a.path.cmp(&b.path));
    let mut rusak: Vec<&PointerLfsRusak> = hasil.rusak.iter().collect();
    rusak.sort_by(|a, b| a.path.cmp(&b.path));
    let paths: Vec<String> = pointer
        .iter()
        .take(BATAS_TAMPIL_VERIFY)
        .map(|p| json_str(&p.path))
        .collect();
    let pointers: Vec<String> = pointer
        .iter()
        .take(BATAS_TAMPIL_VERIFY)
        .map(|p| {
            format!(
                "{{\"path\":{},\"oid\":{},\"size\":{},\"verification\":\"not_verified\"}}",
                json_str(&p.path),
                json_str(&format!("sha256:{}", p.oid)),
                p.size
            )
        })
        .collect();
    let rusak_json: Vec<String> = rusak
        .iter()
        .take(BATAS_TAMPIL_VERIFY)
        .map(|p| {
            format!(
                "{{\"path\":{},\"reason\":{}}}",
                json_str(&p.path),
                json_str(p.alasan)
            )
        })
        .collect();
    format!(
        "\"lfs_pointers\":{{\"count\":{},\"paths\":[{}],\"pointers\":[{}],\"truncated\":{},\"scan_complete\":{}}}{},\"invalid_lfs_pointers\":{{\"count\":{},\"entries\":[{}],\"truncated\":{}}}{}",
        hasil.pointer.len(),
        paths.join(","),
        pointers.join(","),
        hasil.pointer.len() > BATAS_TAMPIL_VERIFY,
        hasil.lengkap,
        pendamping_batas_json("lfs_pointers", hasil.pointer.len()),
        hasil.rusak.len(),
        rusak_json.join(","),
        hasil.rusak.len() > BATAS_TAMPIL_VERIFY,
        pendamping_batas_json("invalid_lfs_pointers", hasil.rusak.len())
    )
}

/// Terapkan hasil pindaian LFS ke laporan teks
/// dan daftar kegagalan verify (biasa dan bundle
/// sama persis, Ran): pointer sah tanpa strict
/// lolos dengan peringatan Mani, strict gagal
/// berkode lfs_pointer_unverified (Artemis);
/// pointer rusak selalu gagal berkode
/// invalid_lfs_pointer (Isis, tidak dicampur
/// kode strict); pindaian tidak lengkap
/// dilaporkan apa adanya dan strict
/// menggagalkannya berkode lfs_scan_incomplete
/// (Ran).
fn terapkan_lfs(
    hasil: &HasilPindaiLfs,
    strict: bool,
    baris: &mut Vec<String>,
    gagal: &mut Vec<(&'static str, String)>,
) {
    if !hasil.pointer.is_empty() {
        let mut peringatan = format!(
            "- Peringatan: ditemukan {} berkas pointer Git LFS di pohon hasil; objek LFS-nya tidak ikut terverifikasi, jadi verifikasi riwayat tetap lolos, tetapi isi berkas besar tersebut belum terbukti utuh.",
            hasil.pointer.len()
        );
        if strict {
            peringatan.push_str(" Dalam mode strict, temuan ini membuat verifikasi gagal.");
        }
        baris.push(peringatan);
        let mut pointer_urut: Vec<&PointerLfs> = hasil.pointer.iter().collect();
        pointer_urut.sort_by(|a, b| a.path.cmp(&b.path));
        for p in pointer_urut.iter().take(BATAS_TAMPIL_VERIFY) {
            baris.push(format!(
                "- pointer LFS: {} (oid sha256:{}, size {})",
                path_teks_aman(&p.path),
                p.oid,
                p.size
            ));
        }
        baris.push(ringkasan_batas_teks("pointer LFS", hasil.pointer.len()));
        if strict {
            let contoh: Vec<String> = hasil
                .pointer
                .iter()
                .take(3)
                .map(|p| path_teks_aman(&p.path))
                .collect();
            gagal.push((
                "lfs_pointer_unverified",
                format!(
                    "ditemukan {} berkas pointer Git LFS di pohon hasil (mis. {}); objek LFS-nya tidak ikut terverifikasi (strict)",
                    hasil.pointer.len(),
                    contoh.join(", ")
                ),
            ));
        }
    }
    if !hasil.rusak.is_empty() {
        let mut rusak_urut: Vec<&PointerLfsRusak> = hasil.rusak.iter().collect();
        rusak_urut.sort_by(|a, b| a.path.cmp(&b.path));
        for p in rusak_urut.iter().take(BATAS_TAMPIL_VERIFY) {
            baris.push(format!(
                "- pointer LFS rusak: {} ({})",
                path_teks_aman(&p.path),
                p.alasan
            ));
        }
        baris.push(ringkasan_batas_teks(
            "pointer LFS rusak",
            hasil.rusak.len(),
        ));
        let contoh: Vec<String> = hasil
            .rusak
            .iter()
            .take(3)
            .map(|p| format!("{} ({})", path_teks_aman(&p.path), p.alasan))
            .collect();
        gagal.push((
            "invalid_lfs_pointer",
            format!(
                "ditemukan {} berkas berheader pointer Git LFS tapi oid/size-nya tidak sah (mis. {}), identitas objek LFS-nya tidak bisa dipercaya",
                hasil.rusak.len(),
                contoh.join(", ")
            ),
        ));
    }
    if !hasil.lengkap {
        if let Some(sebab) = &hasil.sebab_tidak_lengkap {
            baris.push(format!(
                "- Peringatan: pindaian pointer Git LFS tidak bisa diperiksa penuh: {sebab}; ketiadaan pointer di laporan ini bukan bukti pohon hasil bersih dari pointer LFS.{}",
                if strict {
                    " Dalam mode strict, ketidakpastian ini membuat verifikasi gagal."
                } else {
                    ""
                }
            ));
            if strict {
                gagal.push((
                    "lfs_scan_incomplete",
                    format!(
                        "pindaian pointer Git LFS tidak bisa diperiksa penuh: {sebab} (strict)"
                    ),
                ));
            }
        }
    }
}

/// Satu entri submodule (gitlink) di pohon hasil
/// gabungan (run 29 Des 02.01, tim Zeus+Aegir+Ra,
/// masukan Hephaestus/Loki/Vishnu/Kratos/Bestla/
/// Nezha/Omoikane/Fuxi/Nuwa/Ymir/Sol/Tefnut). Isi
/// submodule hidup di repo lain dan tidak ikut
/// terverifikasi: yang dilaporkan keberadaan
/// gitlink-nya saja, sejajar pointer Git LFS.
struct GitlinkSubmodule {
    path: String,
    commit: String,
}

struct HasilPindaiSubmodule {
    gitlink: Vec<GitlinkSubmodule>,
    /// False bila pohon hasil tidak bisa didaftar
    /// atau ada entri yang tidak terbaca: bukan
    /// "tidak ada submodule", tapi "tidak bisa
    /// diperiksa penuh", sejajar pindaian LFS.
    lengkap: bool,
    sebab_tidak_lengkap: Option<String>,
}

impl HasilPindaiSubmodule {
    fn kosong_belum_dipindai() -> Self {
        HasilPindaiSubmodule {
            gitlink: Vec::new(),
            lengkap: false,
            sebab_tidak_lengkap: None,
        }
    }
}

/// Urai keluaran git ls-tree -r -z menjadi daftar
/// gitlink submodule: hanya entri mode persis
/// 160000 bertipe commit (Hephaestus), path
/// lengkap dari akar pohon hasil, jadi gitlink
/// di akar hasil maupun di dalam folder sumber
/// sama-sama ketemu (Kratos). .gitmodules tidak
/// dijadikan gerbang: gitlink tanpa .gitmodules
/// tetap dilaporkan (Loki). Commit yang ditunjuk
/// gitlink tidak dicari di repo hasil: ketiadaannya
/// normal buat submodule, bukan korupsi (Nezha),
/// dan fsck memang tidak menuntutnya. Tiap path
/// dilaporkan sekali saja walau entri dobel
/// (Kratos), urut abjad path.
fn urai_gitlink_submodule(daftar: &[u8]) -> HasilPindaiSubmodule {
    let mut hasil = HasilPindaiSubmodule {
        gitlink: Vec::new(),
        lengkap: true,
        sebab_tidak_lengkap: None,
    };
    let tidak_lengkap = |hasil: &mut HasilPindaiSubmodule, sebab: String| {
        hasil.lengkap = false;
        if hasil.sebab_tidak_lengkap.is_none() {
            hasil.sebab_tidak_lengkap = Some(sebab);
        }
    };
    for entri in daftar.split(|b| *b == 0) {
        if entri.is_empty() {
            continue;
        }
        let Some(tab) = entri.iter().position(|b| *b == b'\t') else {
            tidak_lengkap(&mut hasil, "entri pohon hasil tidak terbaca".to_string());
            continue;
        };
        let (meta, path_mentah) = (&entri[..tab], &entri[tab + 1..]);
        let kolom: Vec<&[u8]> = meta
            .split(|b| *b == b' ')
            .filter(|k| !k.is_empty())
            .collect();
        if kolom.len() != 3 {
            tidak_lengkap(&mut hasil, "entri pohon hasil tidak terbaca".to_string());
            continue;
        }
        let (mode, jenis, commit) = (kolom[0], kolom[1], kolom[2]);
        if mode == b"160000" && jenis == b"commit" {
            let path = String::from_utf8_lossy(path_mentah).into_owned();
            if !hasil.gitlink.iter().any(|g| g.path == path) {
                hasil.gitlink.push(GitlinkSubmodule {
                    path,
                    commit: String::from_utf8_lossy(commit).into_owned(),
                });
            }
        } else if mode == b"160000" || jenis == b"commit" {
            // Mode gitlink tapi tipe bukan commit,
            // atau sebaliknya: entri pohon tidak
            // wajar, jangan ditebak maksudnya.
            tidak_lengkap(
                &mut hasil,
                format!(
                    "entri {} di pohon hasil mode/tipe-nya tidak wajar",
                    String::from_utf8_lossy(path_mentah)
                ),
            );
        }
    }
    hasil.gitlink.sort_by(|a, b| a.path.cmp(&b.path));
    hasil
}

/// Pindai pohon hasil gabungan mencari entri
/// submodule (gitlink) tanpa membaca working
/// tree dan tanpa mengambil isi submodule-nya:
/// metadata dari git ls-tree -r -z saja. Pohon
/// yang tidak bisa didaftar membuat pindaian
/// tidak lengkap, bukan bersih.
fn pindai_gitlink_submodule(
    jalankan: &dyn Fn(&[&str], Option<&[u8]>) -> Result<Vec<u8>, String>,
    pohon: &str,
) -> HasilPindaiSubmodule {
    match jalankan(&["ls-tree", "-r", "-z", pohon], None) {
        Ok(daftar) => urai_gitlink_submodule(&daftar),
        Err(e) => {
            let ringkas = e.lines().next().unwrap_or("git ls-tree gagal");
            HasilPindaiSubmodule {
                gitlink: Vec::new(),
                lengkap: false,
                sebab_tidak_lengkap: Some(format!(
                    "pohon hasil tidak bisa didaftar: {ringkas}"
                )),
            }
        }
    }
}

/// Field JSON submodule verify: array submodules
/// selalu hadir, [] bila tidak ada (Bestla),
/// terpisah dari lfs_pointers (Fuxi). Tiap entri
/// path lengkap, commit yang ditunjuk gitlink,
/// dan verification not_verified, karena isi
/// submodule-nya tidak diperiksa di sini.
fn submodules_json(hasil: &HasilPindaiSubmodule) -> String {
    let mut gitlink: Vec<&GitlinkSubmodule> = hasil.gitlink.iter().collect();
    gitlink.sort_by(|a, b| a.path.cmp(&b.path));
    let entri: Vec<String> = gitlink
        .iter()
        .take(BATAS_TAMPIL_VERIFY)
        .map(|g| {
            format!(
                "{{\"path\":{},\"commit\":{},\"verification\":\"not_verified\"}}",
                json_str(&g.path),
                json_str(&g.commit)
            )
        })
        .collect();
    format!(
        "\"submodules\":[{}]{}",
        entri.join(","),
        pendamping_batas_json("submodules", hasil.gitlink.len())
    )
}

/// Terapkan hasil pindaian submodule ke laporan
/// teks dan daftar kegagalan verify (biasa dan
/// bundle sama persis, Omoikane): gitlink tanpa
/// strict lolos dengan peringatan (Loki), strict
/// gagal berkode submodule_gitlink_unverified
/// (Vishnu); pindaian tidak lengkap dilaporkan
/// apa adanya dan strict menggagalkannya berkode
/// submodule_scan_incomplete, sejajar LFS.
fn terapkan_submodule(
    hasil: &HasilPindaiSubmodule,
    strict: bool,
    baris: &mut Vec<String>,
    gagal: &mut Vec<(&'static str, String)>,
) {
    if !hasil.gitlink.is_empty() {
        let mut peringatan = format!(
            "- Peringatan: ditemukan {} entri submodule (gitlink) di pohon hasil; isi submodule-nya tidak ikut terverifikasi, jadi verifikasi riwayat tetap lolos, tetapi isi submodule tersebut belum terbukti utuh.",
            hasil.gitlink.len()
        );
        if strict {
            peringatan.push_str(" Dalam mode strict, temuan ini membuat verifikasi gagal.");
        }
        baris.push(peringatan);
        let mut gitlink_urut: Vec<&GitlinkSubmodule> =
            hasil.gitlink.iter().collect();
        gitlink_urut.sort_by(|a, b| a.path.cmp(&b.path));
        for g in gitlink_urut.iter().take(BATAS_TAMPIL_VERIFY) {
            baris.push(format!(
                "- submodule: {} (commit {})",
                path_teks_aman(&g.path),
                g.commit
            ));
        }
        baris.push(ringkasan_batas_teks("submodule", hasil.gitlink.len()));
        if strict {
            let contoh: Vec<String> = hasil
                .gitlink
                .iter()
                .take(3)
                .map(|g| path_teks_aman(&g.path))
                .collect();
            gagal.push((
                "submodule_gitlink_unverified",
                format!(
                    "ditemukan {} entri submodule (gitlink) di pohon hasil (mis. {}); isi submodule-nya tidak ikut terverifikasi (strict)",
                    hasil.gitlink.len(),
                    contoh.join(", ")
                ),
            ));
        }
    }
    if !hasil.lengkap {
        if let Some(sebab) = &hasil.sebab_tidak_lengkap {
            baris.push(format!(
                "- Peringatan: pindaian entri submodule (gitlink) tidak bisa diperiksa penuh: {sebab}; ketiadaan submodule di laporan ini bukan bukti pohon hasil bersih dari submodule.{}",
                if strict {
                    " Dalam mode strict, ketidakpastian ini membuat verifikasi gagal."
                } else {
                    ""
                }
            ));
            if strict {
                gagal.push((
                    "submodule_scan_incomplete",
                    format!(
                        "pindaian entri submodule (gitlink) tidak bisa diperiksa penuh: {sebab} (strict)"
                    ),
                ));
            }
        }
    }
}


/// Batas ukuran blob target symlink yang dibaca
/// buat klasifikasi (Kratos): target path wajar
/// jauh di bawah ini; blob lebih besar tidak
/// dibaca penuh dan dilaporkan unreadable.
const BATAS_BLOB_SYMLINK: u64 = 4096;

/// Satu symlink di pohon hasil gabungan beserta
/// klasifikasi targetnya (run 29 Des 04.01, tim
/// Zeus+Aegir+Ra, masukan Hephaestus/Loki/Vishnu/
/// Kratos/Bestla/Sol/Nezha/Omoikane/Tefnut/Nuwa).
/// Target mentah tidak pernah disimpan di struct
/// ini, jadi tidak bisa bocor ke JSON, teks, atau
/// pesan error (Loki): yang ada hanya path
/// symlink-nya, target_kind leksikal, dan hash
/// SHA-256 string target persis buat membandingkan
/// dua laporan, bukan bukti target ada atau aman.
struct EntriSymlink {
    path: String,
    target_kind: &'static str,
    /// None bila blob target tidak terbaca
    /// (hilang, kelewat batas, cat-file gagal);
    /// hash karangan tidak dibuat (Bestla).
    target_sha256: Option<String>,
}

/// Hasil pindaian symlink di pohon hasil gabungan.
/// Target symlink tidak diikuti dan isinya tidak
/// diverifikasi: klasifikasi target_kind murni
/// metadata diagnostik dan tidak mengubah vonis
/// (Vishnu). Symlink putus, absolut, atau menunjuk
/// keluar repo bukan korupsi objek: blob-nya sah
/// di pohon, jadi fsck tidak menggagalkannya dan
/// verify biasa pun tidak.
struct HasilPindaiSymlink {
    entri: Vec<EntriSymlink>,
    /// False bila pohon hasil tidak bisa didaftar,
    /// ada entri yang tidak terbaca, atau blob
    /// target symlink tidak bisa diperoleh: bukan
    /// "tidak ada symlink", tapi "tidak bisa
    /// diperiksa penuh", sejajar pindaian LFS
    /// dan submodule.
    lengkap: bool,
    sebab_tidak_lengkap: Option<String>,
}

impl HasilPindaiSymlink {
    fn kosong_belum_dipindai() -> Self {
        HasilPindaiSymlink {
            entri: Vec::new(),
            lengkap: false,
            sebab_tidak_lengkap: None,
        }
    }
}

/// Kandidat symlink dari ls-tree sebelum blob
/// targetnya dibaca: path lengkap, OID blob, dan
/// ukuran blob menurut ls-tree -l (None bila
/// git menandai "-" alias blob tidak ada).
struct KandidatSymlink {
    path: String,
    oid: String,
    ukuran: Option<u64>,
}

/// Hasil urai ls-tree buat pindaian symlink:
/// kandidat mode 120000 plus semua path entri
/// pohon (termasuk folder tersirat dari awalan
/// path) buat cek keberadaan target relatif
/// secara leksikal, tanpa menyentuh filesystem.
struct UraiPohonSymlink {
    kandidat: Vec<KandidatSymlink>,
    semua_path: std::collections::HashSet<String>,
    lengkap: bool,
    sebab_tidak_lengkap: Option<String>,
}

/// Urai keluaran git ls-tree -r -z -l menjadi
/// kandidat symlink: hanya entri mode persis
/// 120000 bertipe blob, path lengkap dari akar
/// pohon hasil, jadi symlink di akar hasil maupun
/// di dalam folder sumber sama-sama ketemu.
/// Parsing -z aman buat path ber-spasi/newline
/// (Kratos). Tiap path dilaporkan sekali saja
/// walau entri dobel, dan dua path berbeda yang
/// menunjuk blob target yang sama tetap dua
/// entri: dedupe per path di sini, dedupe baca
/// blob per OID nanti di pindai_symlink.
fn urai_symlink(daftar: &[u8]) -> UraiPohonSymlink {
    let mut hasil = UraiPohonSymlink {
        kandidat: Vec::new(),
        semua_path: std::collections::HashSet::new(),
        lengkap: true,
        sebab_tidak_lengkap: None,
    };
    let tidak_lengkap = |hasil: &mut UraiPohonSymlink, sebab: String| {
        hasil.lengkap = false;
        if hasil.sebab_tidak_lengkap.is_none() {
            hasil.sebab_tidak_lengkap = Some(sebab);
        }
    };
    for entri in daftar.split(|b| *b == 0) {
        if entri.is_empty() {
            continue;
        }
        let Some(tab) = entri.iter().position(|b| *b == b'\t') else {
            tidak_lengkap(&mut hasil, "entri pohon hasil tidak terbaca".to_string());
            continue;
        };
        let (meta, path_mentah) = (&entri[..tab], &entri[tab + 1..]);
        let kolom: Vec<&[u8]> = meta
            .split(|b| *b == b' ')
            .filter(|k| !k.is_empty())
            .collect();
        if kolom.len() != 4 {
            tidak_lengkap(&mut hasil, "entri pohon hasil tidak terbaca".to_string());
            continue;
        }
        let (mode, jenis, oid, ukuran) = (kolom[0], kolom[1], kolom[2], kolom[3]);
        let path = String::from_utf8_lossy(path_mentah).into_owned();
        // Semua entri pohon dan folder tersiratnya
        // dicatat buat cek target relatif di dalam
        // pohon (Hephaestus/Nezha).
        hasil.semua_path.insert(path.clone());
        let mut awalan = String::new();
        let komponen: Vec<&str> = path.split('/').collect();
        for bagian in &komponen[..komponen.len().saturating_sub(1)] {
            if !awalan.is_empty() {
                awalan.push('/');
            }
            awalan.push_str(bagian);
            hasil.semua_path.insert(awalan.clone());
        }
        if mode == b"120000" && jenis == b"blob" {
            if !hasil.kandidat.iter().any(|k| k.path == path) {
                hasil.kandidat.push(KandidatSymlink {
                    path,
                    oid: String::from_utf8_lossy(oid).into_owned(),
                    ukuran: String::from_utf8_lossy(ukuran).parse().ok(),
                });
            }
        } else if mode == b"120000" {
            // Mode symlink tapi tipe bukan blob:
            // entri pohon tidak wajar, jangan
            // ditebak maksudnya.
            tidak_lengkap(
                &mut hasil,
                "entri symlink di pohon hasil mode/tipe-nya tidak wajar".to_string(),
            );
        }
    }
    hasil.kandidat.sort_by(|a, b| a.path.cmp(&b.path));
    hasil
}

/// SHA-256 heksadesimal dari byte persis, tanpa
/// dependensi tambahan (Cargo.toml memang tanpa
/// dependensi). Dipakai buat hash string target
/// symlink persis seperti tersimpan, tanpa
/// normalisasi dan tanpa newline tambahan
/// (Hephaestus/Loki/Nezha). Bentuk streaming-nya
/// (Sha256 bertahap) dipakai pendamping
/// --archive-sha256 supaya arsip besar tidak
/// dimuat utuh.
struct Sha256 {
    h: [u32; 8],
    sisa: [u8; 64],
    sisa_len: usize,
    total: u64,
}

impl Sha256 {
    fn baru() -> Self {
        Sha256 {
            h: [
                0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c,
                0x1f83d9ab, 0x5be0cd19,
            ],
            sisa: [0; 64],
            sisa_len: 0,
            total: 0,
        }
    }

    fn blok(&mut self, blok: &[u8]) {
        const K: [u32; 64] = [
            0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1,
            0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
            0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786,
            0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
            0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147,
            0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
            0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
            0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
            0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a,
            0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
            0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
        ];
        debug_assert_eq!(blok.len(), 64);
        let mut w = [0u32; 64];
        for i in 0..16 {
            w[i] = u32::from_be_bytes([
                blok[i * 4],
                blok[i * 4 + 1],
                blok[i * 4 + 2],
                blok[i * 4 + 3],
            ]);
        }
        for i in 16..64 {
            let s0 = w[i - 15].rotate_right(7) ^ w[i - 15].rotate_right(18)
                ^ (w[i - 15] >> 3);
            let s1 = w[i - 2].rotate_right(17) ^ w[i - 2].rotate_right(19)
                ^ (w[i - 2] >> 10);
            w[i] = w[i - 16]
                .wrapping_add(s0)
                .wrapping_add(w[i - 7])
                .wrapping_add(s1);
        }
        let (mut a, mut b, mut c, mut d, mut e, mut f, mut g, mut hh) = (
            self.h[0], self.h[1], self.h[2], self.h[3], self.h[4], self.h[5], self.h[6],
            self.h[7],
        );
        for i in 0..64 {
            let s1 = e.rotate_right(6) ^ e.rotate_right(11) ^ e.rotate_right(25);
            let ch = (e & f) ^ ((!e) & g);
            let t1 = hh
                .wrapping_add(s1)
                .wrapping_add(ch)
                .wrapping_add(K[i])
                .wrapping_add(w[i]);
            let s0 = a.rotate_right(2) ^ a.rotate_right(13) ^ a.rotate_right(22);
            let maj = (a & b) ^ (a & c) ^ (b & c);
            let t2 = s0.wrapping_add(maj);
            hh = g;
            g = f;
            f = e;
            e = d.wrapping_add(t1);
            d = c;
            c = b;
            b = a;
            a = t1.wrapping_add(t2);
        }
        self.h[0] = self.h[0].wrapping_add(a);
        self.h[1] = self.h[1].wrapping_add(b);
        self.h[2] = self.h[2].wrapping_add(c);
        self.h[3] = self.h[3].wrapping_add(d);
        self.h[4] = self.h[4].wrapping_add(e);
        self.h[5] = self.h[5].wrapping_add(f);
        self.h[6] = self.h[6].wrapping_add(g);
        self.h[7] = self.h[7].wrapping_add(hh);
    }

    fn tambah(&mut self, mut data: &[u8]) {
        self.total = self.total.wrapping_add(data.len() as u64);
        if self.sisa_len > 0 {
            let perlu = 64 - self.sisa_len;
            let ambil = perlu.min(data.len());
            self.sisa[self.sisa_len..self.sisa_len + ambil].copy_from_slice(&data[..ambil]);
            self.sisa_len += ambil;
            data = &data[ambil..];
            if self.sisa_len == 64 {
                let blok = self.sisa;
                self.blok(&blok);
                self.sisa_len = 0;
            }
        }
        while data.len() >= 64 {
            self.blok(&data[..64]);
            data = &data[64..];
        }
        if !data.is_empty() {
            self.sisa[..data.len()].copy_from_slice(data);
            self.sisa_len = data.len();
        }
    }

    fn selesai(mut self) -> String {
        let bit_len = self.total.wrapping_mul(8);
        self.tambah(&[0x80]);
        while self.sisa_len != 56 {
            self.tambah(&[0]);
        }
        // Panjang bit ditempel manual supaya total
        // tidak ikut bertambah lewat tambah().
        self.sisa[56..64].copy_from_slice(&bit_len.to_be_bytes());
        let blok = self.sisa;
        self.blok(&blok);
        self.h.iter().map(|x| format!("{x:08x}")).collect()
    }
}

fn sha256_hex(data: &[u8]) -> String {
    let mut hasher = Sha256::baru();
    hasher.tambah(data);
    hasher.selesai()
}

/// SHA-256 heksadesimal isi berkas, dibaca
/// streaming per potongan supaya arsip besar
/// tidak dimuat utuh ke memori (pendamping
/// --archive-sha256 sejak 0.74.0).
fn sha256_berkas_hex(path: &Path) -> std::io::Result<String> {
    let mut berkas = fs::File::open(path)?;
    let mut hasher = Sha256::baru();
    let mut potongan = [0u8; 65536];
    loop {
        let n = berkas.read(&mut potongan)?;
        if n == 0 {
            break;
        }
        hasher.tambah(&potongan[..n]);
    }
    Ok(hasher.selesai())
}

/// Satu baris pendamping format sha256sum
/// standar: "<hex>  <nama berkas saja>\n" (dua
/// spasi, nama saja tanpa folder) supaya
/// sha256sum -c jalan dari folder arsip. Nama
/// ber-backslash di-escape persis cara GNU
/// sha256sum: baris diawali backslash dan tiap
/// backslash nama digandakan. Newline di nama
/// tidak bisa sampai sini: path --archive
/// berkarakter kontrol sudah ditolak validasi.
fn baris_sha256sum(hex: &str, nama_berkas: &str) -> String {
    if nama_berkas.contains('\\') {
        format!("\\{hex}  {}\n", nama_berkas.replace('\\', "\\\\"))
    } else {
        format!("{hex}  {nama_berkas}\n")
    }
}

/// Tulis pendamping --archive-sha256 sesudah
/// arsip run ini jadi: hash arsip streaming,
/// lalu berkas pendamping dibuat eksklusif
/// create_new (pendamping yang muncul selama
/// gabungan tidak ditimpa dan tidak dihapus).
/// Gagal di tengah: pendamping sebagian buatan
/// run ini dibuang di sini, arsip dan output
/// dibersihkan pemanggil berkode archive_failed.
fn tulis_pendamping_sha256(args: &Args, archive_abs: &Path) -> Result<(), String> {
    let archive = args.archive.as_deref().unwrap_or_default();
    let pendamping = archive_sha256_path(args).unwrap_or_default();
    let pendamping_abs =
        archive_sha256_abs(args).expect("pendamping absolut terisi bareng flag");
    let nama_berkas = Path::new(archive)
        .file_name()
        .map(|n| n.to_string_lossy().into_owned())
        .unwrap_or_else(|| archive.to_string());
    let hex = sha256_berkas_hex(archive_abs).map_err(|e| {
        format!(
            "waduh, arsip gabungan gagal dibuat di {archive}: pendamping sha256 {pendamping} gagal dihitung dari arsipnya, arsip run ini dibuang dan output setengah jadi dibersihkan, aman diulang: {e}"
        )
    })?;
    let mut berkas = fs::OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(&pendamping_abs)
        .map_err(|e| {
            if e.kind() == std::io::ErrorKind::AlreadyExists {
                format!(
                    "waduh, arsip gabungan gagal dibuat di {archive}: pendamping sha256 {pendamping} sudah ada atau muncul selama gabungan, berkas yang sudah ada itu tidak kuubah, arsip run ini dibuang dan output setengah jadi dibersihkan, aman diulang dengan nama arsip lain: {e}"
                )
            } else {
                format!(
                    "waduh, arsip gabungan gagal dibuat di {archive}: pendamping sha256 {pendamping} tidak bisa dibuat, arsip run ini dibuang dan output setengah jadi dibersihkan, aman diulang: {e}"
                )
            }
        })?;
    let hasil_tulis = berkas
        .write_all(baris_sha256sum(&hex, &nama_berkas).as_bytes())
        .and_then(|()| berkas.flush());
    drop(berkas);
    if let Err(e) = hasil_tulis {
        let _ = fs::remove_file(&pendamping_abs);
        return Err(format!(
            "waduh, arsip gabungan gagal dibuat di {archive}: pendamping sha256 {pendamping} gagal ditulis, pendamping sebagian dan arsip run ini dibuang dan output setengah jadi dibersihkan, aman diulang: {e}"
        ));
    }
    Ok(())
}

/// Klasifikasi target symlink secara leksikal dari
/// string target persis dan direktori symlink-nya
/// di pohon hasil (Hephaestus/Nezha/Omoikane):
/// target tidak diikuti, filesystem di luar pohon
/// tidak disentuh, dan symlink perantara tidak
/// dirantai, jadi relative_inside hanya membuktikan
/// posisi leksikal target pertama. Pemisah path
/// git adalah /; backslash karakter nama biasa
/// kecuali pola drive Windows dan UNC.
fn klasifikasi_target_symlink(
    path_symlink: &str,
    target: &[u8],
    semua_path: &std::collections::HashSet<String>,
) -> &'static str {
    if target.is_empty() {
        // Target kosong terbaca sebagai string
        // kosong: bukan relative_inside (Loki).
        return "broken_or_missing";
    }
    if target.contains(&0) {
        return "unreadable";
    }
    let Ok(target) = std::str::from_utf8(target) else {
        return "unreadable";
    };
    let byte = target.as_bytes();
    let drive_windows = byte.len() >= 3
        && byte[0].is_ascii_alphabetic()
        && byte[1] == b':'
        && (byte[2] == b'/' || byte[2] == b'\\');
    if target.starts_with('/') || target.starts_with("\\\\") || drive_windows {
        // Keberadaan target absolut tidak diperiksa
        // dan targetnya tidak ditampilkan (Loki).
        return "absolute";
    }
    // Normalisasi leksikal: mulai dari folder
    // symlink di pohon, komponen . dan kosong
    // dibuang, .. membatalkan komponen sebelumnya,
    // .. yang melewati akar menandai keluar pohon
    // dan tidak dipotong diam-diam (Hephaestus).
    let mut tumpukan: Vec<&str> = path_symlink
        .split('/')
        .collect::<Vec<_>>()
        .split_last()
        .map(|(_, folder)| {
            folder
                .iter()
                .copied()
                .filter(|k| !k.is_empty() && *k != ".")
                .collect()
        })
        .unwrap_or_default();
    let mut keluar = false;
    for komponen in target.split('/') {
        match komponen {
            "" | "." => {}
            ".." => {
                if tumpukan.pop().is_none() {
                    keluar = true;
                }
            }
            nama => tumpukan.push(nama),
        }
    }
    if keluar {
        // relative_outside menang atas broken:
        // keberadaan di luar pohon tidak diperiksa,
        // jadi tidak disebut putus (Nezha).
        return "relative_outside";
    }
    let ternormalisasi = tumpukan.join("/");
    if ternormalisasi.is_empty() || semua_path.contains(&ternormalisasi) {
        "relative_inside"
    } else {
        "broken_or_missing"
    }
}

/// Pindai pohon hasil gabungan mencari symlink dan
/// klasifikasikan targetnya tanpa membaca working
/// tree dan tanpa mengikuti target: metadata dari
/// git ls-tree -r -z -l, string target hanya dari
/// blob mode 120000 lewat cat-file --batch, OID
/// yang sama didedupe, blob kelewat batas tidak
/// dibaca penuh (Kratos). Blob yang tidak bisa
/// diperoleh jadi unreadable dengan hash null dan
/// pindaian tidak lengkap, bukan korupsi; sebab
/// tidak lengkap ditulis generik supaya target
/// mentah tidak pernah ikut terbawa pesan git.
fn pindai_symlink(
    jalankan: &dyn Fn(&[&str], Option<&[u8]>) -> Result<Vec<u8>, String>,
    pohon: &str,
) -> HasilPindaiSymlink {
    let daftar = match jalankan(&["ls-tree", "-r", "-z", "-l", pohon], None) {
        Ok(d) => d,
        Err(_) => {
            return HasilPindaiSymlink {
                entri: Vec::new(),
                lengkap: false,
                sebab_tidak_lengkap: Some(
                    "pohon hasil tidak bisa didaftar".to_string(),
                ),
            };
        }
    };
    let urai = urai_symlink(&daftar);
    let mut lengkap = urai.lengkap;
    let mut sebab = urai.sebab_tidak_lengkap.clone();
    let tandai_tidak_lengkap = |lengkap: &mut bool,
                                sebab: &mut Option<String>,
                                pesan: &str| {
        *lengkap = false;
        if sebab.is_none() {
            *sebab = Some(pesan.to_string());
        }
    };
    // Blob per OID: Some(isi) bila terbaca dalam
    // batas, None bila tidak bisa diperoleh.
    let mut blob_per_oid: Vec<(String, Option<Vec<u8>>)> = Vec::new();
    let mut diminta: Vec<String> = Vec::new();
    for kandidat in &urai.kandidat {
        if blob_per_oid.iter().any(|(o, _)| *o == kandidat.oid) {
            continue;
        }
        let oid_sah = (kandidat.oid.len() == 40 || kandidat.oid.len() == 64)
            && kandidat.oid.bytes().all(|b| b.is_ascii_hexdigit());
        match kandidat.ukuran {
            Some(ukuran) if ukuran <= BATAS_BLOB_SYMLINK && oid_sah => {
                diminta.push(kandidat.oid.clone());
                blob_per_oid.push((kandidat.oid.clone(), None));
            }
            Some(_) if oid_sah => {
                tandai_tidak_lengkap(
                    &mut lengkap,
                    &mut sebab,
                    "blob target symlink melebihi batas ukuran yang dibaca",
                );
                blob_per_oid.push((kandidat.oid.clone(), None));
            }
            _ => {
                tandai_tidak_lengkap(
                    &mut lengkap,
                    &mut sebab,
                    "blob target symlink tidak bisa dibaca",
                );
                blob_per_oid.push((kandidat.oid.clone(), None));
            }
        }
    }
    if !diminta.is_empty() {
        let masukan: Vec<u8> = diminta
            .iter()
            .flat_map(|oid| format!("{oid}\n").into_bytes())
            .collect();
        match jalankan(&["cat-file", "--batch"], Some(&masukan)) {
            Ok(keluaran) => {
                // Keluaran batch per permintaan
                // berurutan: "<oid> blob <ukuran>\n
                // <isi>\n" atau "<oid> missing\n".
                let mut posisi = 0usize;
                for oid in &diminta {
                    let Some(akhir_baris) =
                        keluaran[posisi..].iter().position(|b| *b == b'\n')
                    else {
                        tandai_tidak_lengkap(
                            &mut lengkap,
                            &mut sebab,
                            "keluaran git cat-file terpotong",
                        );
                        break;
                    };
                    let kepala = String::from_utf8_lossy(
                        &keluaran[posisi..posisi + akhir_baris],
                    )
                    .into_owned();
                    posisi += akhir_baris + 1;
                    let kolom: Vec<&str> = kepala.split_whitespace().collect();
                    if kolom.len() == 2 && kolom[0] == oid && kolom[1] == "missing" {
                        tandai_tidak_lengkap(
                            &mut lengkap,
                            &mut sebab,
                            "blob target symlink tidak bisa dibaca",
                        );
                        continue;
                    }
                    let ukuran_isi: Option<usize> =
                        if kolom.len() == 3 && kolom[0] == oid && kolom[1] == "blob" {
                            kolom[2].parse().ok()
                        } else {
                            None
                        };
                    let Some(ukuran_isi) = ukuran_isi else {
                        tandai_tidak_lengkap(
                            &mut lengkap,
                            &mut sebab,
                            "keluaran git cat-file tidak terbaca",
                        );
                        break;
                    };
                    // Newline pemisah sesudah isi wajib
                    // ada; tanpa itu keluaran terpotong
                    // dan posisi tidak boleh melewati
                    // akhir buffer (audit run 04).
                    if posisi
                        .checked_add(ukuran_isi)
                        .map(|akhir| akhir >= keluaran.len())
                        .unwrap_or(true)
                    {
                        tandai_tidak_lengkap(
                            &mut lengkap,
                            &mut sebab,
                            "keluaran git cat-file terpotong",
                        );
                        break;
                    }
                    let isi = &keluaran[posisi..posisi + ukuran_isi];
                    // Satu newline pemisah sesudah isi.
                    posisi += ukuran_isi + 1;
                    if ukuran_isi as u64 > BATAS_BLOB_SYMLINK {
                        tandai_tidak_lengkap(
                            &mut lengkap,
                            &mut sebab,
                            "blob target symlink melebihi batas ukuran yang dibaca",
                        );
                        continue;
                    }
                    if let Some((_, slot)) =
                        blob_per_oid.iter_mut().find(|(o, _)| o == oid)
                    {
                        *slot = Some(isi.to_vec());
                    }
                }
            }
            Err(_) => {
                tandai_tidak_lengkap(
                    &mut lengkap,
                    &mut sebab,
                    "blob target symlink tidak bisa dibaca",
                );
            }
        }
    }
    let entri: Vec<EntriSymlink> = urai
        .kandidat
        .iter()
        .map(|kandidat| {
            let isi = blob_per_oid
                .iter()
                .find(|(o, _)| *o == kandidat.oid)
                .and_then(|(_, isi)| isi.as_deref());
            match isi {
                Some(target) => EntriSymlink {
                    path: kandidat.path.clone(),
                    target_kind: klasifikasi_target_symlink(
                        &kandidat.path,
                        target,
                        &urai.semua_path,
                    ),
                    target_sha256: Some(sha256_hex(target)),
                },
                None => EntriSymlink {
                    path: kandidat.path.clone(),
                    target_kind: "unreadable",
                    target_sha256: None,
                },
            }
        })
        .collect();
    HasilPindaiSymlink {
        entri,
        lengkap,
        sebab_tidak_lengkap: sebab,
    }
}

/// Field JSON symlink verify: array symlinks
/// selalu hadir, [] bila tidak ada, terpisah dari
/// submodules dan lfs_pointers (Bestla). Tiap
/// entri objek path, target_kind, dan
/// target_sha256 (hex atau null), urut path
/// stabil maks BATAS_TAMPIL_VERIFY entri, tanpa
/// target mentah; total dan terpotongnya di
/// field pendamping.
fn symlinks_json(hasil: &HasilPindaiSymlink) -> String {
    let mut entri_urut: Vec<&EntriSymlink> = hasil.entri.iter().collect();
    entri_urut.sort_by(|a, b| a.path.cmp(&b.path));
    let entri: Vec<String> = entri_urut
        .iter()
        .take(BATAS_TAMPIL_VERIFY)
        .map(|e| {
            format!(
                "{{\"path\":{},\"target_kind\":{},\"target_sha256\":{}}}",
                json_str(&e.path),
                json_str(e.target_kind),
                e.target_sha256
                    .as_deref()
                    .map(json_str)
                    .unwrap_or_else(|| "null".to_string())
            )
        })
        .collect();
    format!(
        "\"symlinks\":[{}]{}",
        entri.join(","),
        pendamping_batas_json("symlinks", hasil.entri.len())
    )
}

/// Terapkan hasil pindaian symlink ke laporan
/// teks dan daftar kegagalan verify (biasa dan
/// bundle sama persis, Omoikane): teks manusia
/// hanya ringkasan agregat per target_kind tanpa
/// target, hash, atau daftar entri (Tefnut),
/// detail per entri tetap di JSON. Vonis tidak
/// berubah (Vishnu): symlink tanpa strict lolos
/// dengan peringatan, strict gagal berkode
/// symlink_unverified termasuk relative_inside;
/// pindaian tidak lengkap dilaporkan apa adanya
/// dan strict menggagalkannya berkode
/// symlink_scan_incomplete, sejajar LFS dan
/// submodule.
fn terapkan_symlink(
    hasil: &HasilPindaiSymlink,
    strict: bool,
    baris: &mut Vec<String>,
    gagal: &mut Vec<(&'static str, String)>,
) {
    if !hasil.entri.is_empty() {
        let mut peringatan = format!(
            "- Peringatan: ditemukan {} symlink di pohon hasil; target symlink-nya tidak diikuti dan tidak ikut terverifikasi, jadi verifikasi riwayat tetap lolos, tetapi tujuan symlink tersebut belum terbukti ada atau aman.",
            hasil.entri.len()
        );
        if strict {
            peringatan.push_str(" Dalam mode strict, temuan ini membuat verifikasi gagal.");
        }
        baris.push(peringatan);
        baris.push(format!(
            "- symlink belum terverifikasi: {}",
            hasil.entri.len()
        ));
        for kind in [
            "relative_inside",
            "relative_outside",
            "absolute",
            "broken_or_missing",
            "unreadable",
        ] {
            let jumlah = hasil
                .entri
                .iter()
                .filter(|e| e.target_kind == kind)
                .count();
            if jumlah > 0 {
                baris.push(format!("  {kind}: {jumlah}"));
            }
        }
        baris.push(ringkasan_batas_teks("symlink", hasil.entri.len()));
        if strict {
            gagal.push((
                "symlink_unverified",
                format!(
                    "ditemukan {} symlink di pohon hasil; target symlink-nya tidak diikuti dan tidak ikut terverifikasi (strict)",
                    hasil.entri.len()
                ),
            ));
        }
    }
    if !hasil.lengkap {
        if let Some(sebab) = &hasil.sebab_tidak_lengkap {
            baris.push(format!(
                "- Peringatan: pindaian symlink tidak bisa diperiksa penuh: {sebab}; ketiadaan symlink di laporan ini bukan bukti pohon hasil bersih dari symlink.{}",
                if strict {
                    " Dalam mode strict, ketidakpastian ini membuat verifikasi gagal."
                } else {
                    ""
                }
            ));
            if strict {
                gagal.push((
                    "symlink_scan_incomplete",
                    format!(
                        "pindaian symlink tidak bisa diperiksa penuh: {sebab} (strict)"
                    ),
                ));
            }
        }
    }
}

/// Kualifikasi kalimat utama verify yang lolos
/// tapi belum membuktikan isi di balik pointer
/// LFS, gitlink submodule, dan/atau symlink:
/// None bila ketiganya bersih dan pindaiannya
/// lengkap, jadi kalimat "utuh" hanya dipakai
/// saat memang tidak ada yang belum
/// terverifikasi.
fn kualifikasi_belum_terverifikasi(
    lfs: &HasilPindaiLfs,
    submodule: &HasilPindaiSubmodule,
    symlink: &HasilPindaiSymlink,
) -> Option<String> {
    let mut bagian: Vec<&str> = Vec::new();
    if !lfs.pointer.is_empty() || !lfs.lengkap {
        bagian.push("pointer Git LFS di pohon hasil belum terverifikasi objeknya");
    }
    if !submodule.gitlink.is_empty() || !submodule.lengkap {
        bagian.push("entri submodule (gitlink) di pohon hasil belum terverifikasi isinya");
    }
    if !symlink.entri.is_empty() || !symlink.lengkap {
        bagian.push("symlink di pohon hasil belum terverifikasi targetnya");
    }
    if bagian.is_empty() {
        None
    } else {
        Some(format!("{}, bukan isi utuh", bagian.join(" dan ")))
    }
}

/// Verify lolos: teks vonis + bukti + baris
/// stat apa adanya. Bila --stat eksplisit
/// gagal dihitung, teks yang sama jadi Err
/// (exit 1, stderr) supaya CI tidak mengira
/// angka yang diminta tersedia (kratos);
/// --quiet cukup satu baris kegagalan di
/// stderr, vonis lolosnya tetap disebut
/// (nanna). Tanpa kegagalan stat Ok seperti
/// lama, senyap --quiet pemanggil berlaku.
fn hasil_verify_lolos(
    args: &Args,
    teks: String,
    stat_gagal_verify: bool,
) -> Result<String, String> {
    if !stat_gagal_verify {
        return Ok(teks);
    }
    if args.quiet {
        return Err(format!(
            "error[stat_failed]: verify lolos buat {}, tetapi ringkasan --stat yang diminta eksplisit gagal dihitung; hasil yang diverifikasi tidak diubah",
            args.output.display()
        ));
    }
    Err(teks)
}

/// Periksa hasil gabungan terhadap sumbernya: commit gabungan berparent
/// semua head sumber, riwayat tiap sumber terjangkau dari HEAD output,
/// dan tree folder tiap sumber cocok dengan tree head sumbernya.
/// Folder yang berubah sesudah gabung dilaporkan, bukan digagalkan.
/// Ref sementara refs/hiji-verify/* dibersihkan lagi di akhir.
fn verifikasi(args: &Args, nama: &[String]) -> Result<String, String> {
    // Kemajuan verify tahap 2 dari 6: tahap 1
    // (validating inputs) dicetak pemanggil sesudah
    // semua validasi awal lolos, tahap 6 (done)
    // cuma kalau verify benar-benar lolos.
    cetak_progress(args, 2, 6, "checking output repository");
    let output = &args.output_abs;
    if !output.is_dir() {
        let pesan = format!(
            "waduh, folder output {} tidak ada, tidak ada yang bisa diverifikasi",
            args.output.display()
        );
        return Err(if args.json {
            json_gagal_awal_strict(&args.output, "output_missing", &pesan, args.strict, &archive_json(args), &archive_sha256_json(args))
        } else {
            pesan
        });
    }
    if git(&["rev-parse", "--git-dir"], Some(output)).is_err() {
        let pesan = format!("waduh, {} bukan repo git", args.output.display());
        return Err(if args.json {
            json_gagal_awal_strict(&args.output, "output_not_repo", &pesan, args.strict, &archive_json(args), &archive_sha256_json(args))
        } else {
            pesan
        });
    }
    let head = match git(&["rev-parse", "HEAD^{commit}"], Some(output)) {
        Ok(h) => h,
        Err(_) => {
            let pesan = format!("waduh, {} belum punya commit", args.output.display());
            return Err(if args.json {
                json_gagal_awal_strict(&args.output, "output_no_commits", &pesan, args.strict, &archive_json(args), &archive_sha256_json(args))
            } else {
                pesan
            });
        }
    };

    let mut baris: Vec<String> = Vec::new();
    let mut gagal: Vec<(&'static str, String)> = Vec::new();
    let mut sumber_json: Vec<String> = Vec::new();
    // Baris --verbose per sumber, dicetak ke stderr
    // sesudah semua pemeriksaan selesai; stdout
    // manusia/JSON persis sama, tanpa field verbose.
    let mut verbose_sumber_baris: Vec<String> = Vec::new();

    // Cari commit gabungan bertrailer Hiji-Source yang foldernya
    // persis daftar folder sumber, urut. Trailer jadi acuan utama:
    // sha di trailer adalah head sumber saat digabung. Trailer
    // Hiji-Depth di commit yang sama dibaca sekalian supaya
    // keadaan shallow dinilai jujur di bawah (Persephone).
    // Pemindaian ini baca-saja, jadi urutannya sebelum fetch
    // sumber tidak mengubah apa pun yang teramati.
    let merges = git(&["rev-list", "--merges", &head], Some(output)).unwrap_or_default();
    let mut commit_gabung: Option<String> = None;
    let mut acuan_trailer: Vec<String> = Vec::new();
    let mut depth_trailer: Option<u64> = None;
    let mut filter_trailer: Option<String> = None;
    let mut timeout_trailer: Option<u64> = None;
    let mut retry_trailer: Option<u64> = None;
    // Pass pertama commit merge seperti perilaku lama;
    // pass kedua semua commit, karena gabungan dengan
    // sumber kosong bisa berparent satu atau nol
    // sehingga bukan commit merge.
    let semua = git(&["rev-list", &head], Some(output)).unwrap_or_default();
    for calon in [merges.lines().collect::<Vec<_>>(), semua.lines().collect()] {
        for m in calon {
            let pesan = git(&["log", "-1", "--format=%B", m], Some(output)).unwrap_or_default();
            let trailer = baca_trailer(&pesan);
            if trailer.len() == nama.len()
                && trailer.iter().enumerate().all(|(i, t)| t.0 == nama[i])
            {
                commit_gabung = Some(m.to_string());
                acuan_trailer = trailer.into_iter().map(|t| t.2).collect();
                depth_trailer = baca_depth_trailer(&pesan);
                filter_trailer = baca_filter_trailer(&pesan);
                timeout_trailer = baca_timeout_trailer(&pesan);
                retry_trailer = baca_retry_trailer(&pesan);
                break;
            }
        }
        if commit_gabung.is_some() {
            break;
        }
    }
    let pakai_trailer = commit_gabung.is_some();

    // Repo shallow riwayatnya kepotong, bukti utuh
    // tidak bisa diberikan. Hasil --depth memang
    // dangkal dan trailer Hiji-Depth-nya tercatat:
    // itu bukan kegagalan, tapi dilaporkan dangkal
    // apa adanya dan tidak pernah diklaim utuh
    // (Persephone). Shallow tanpa trailer depth
    // tetap gagal output_shallow seperti lama.
    let output_shallow = repo_shallow(output);
    let batas = if output_shallow {
        batas_shallow(output)
    } else {
        Vec::new()
    };
    if output_shallow && depth_trailer.is_none() {
        gagal.push(("output_shallow", "repo output shallow, riwayatnya kepotong".to_string()));
    }
    if let Some(n) = depth_trailer {
        if output_shallow {
            baris.push(format!(
                "- riwayat dangkal: trailer Hiji-Depth: {n} tercatat dan repo output shallow, yang terverifikasi cuma riwayat sedalam batas itu, BUKAN riwayat utuh"
            ));
        } else {
            baris.push(format!(
                "- trailer Hiji-Depth: {n} tercatat, tapi repo output sekarang tidak shallow; riwayat yang ada di repo diperiksa apa adanya"
            ));
        }
    }

    if let Some(spec) = &filter_trailer {
        baris.push(format!(
            "- isi parsial: trailer Hiji-Filter: {spec} tercatat, objek yang tersaring belum tentu ada di repo ini dan diambil susulan dari promisor sumbernya saat dibutuhkan, BUKAN isi utuh"
        ));
    }

    // Ambil head sumber sekarang (buat info bergerak/tidak dan
    // sebagai acuan cadangan hasil gabungan lama tanpa trailer).
    // Fetch penuh ke repo dangkal tidak meng-unshallow-nya:
    // batas shallow yang tercatat tetap batasnya, jadi verify
    // tidak diam-diam melengkapi riwayat hasil --depth.
    cetak_progress(args, 3, 6, "resolving sources");
    let mut sekarang: Vec<Option<HasilRepo>> = Vec::new();
    for (i, src) in args.sources.iter().enumerate() {
        let repo = normalkan_repo(&src.repo);
        match fetch_repo(output, &repo, &src.branch, &format!("verify-{}", i + 1), true, None, None, None, None, None) {
            Ok(h) => sekarang.push(Some(h)),
            Err(e) => {
                gagal.push(("source_unavailable", format!("sumber {} tidak bisa diambil: {e}", src.repo)));
                sekarang.push(None);
            }
        }
    }

    // Strict mewajibkan trailer (Heimdall): tanpa trailer acuan
    // cuma head sekarang, sumber bergerak tidak bisa dibuktikan.
    if args.strict && !pakai_trailer {
        gagal.push((
            "trailer_missing",
            "strict butuh trailer Hiji-Source di commit gabungan, hasil lama tanpa trailer tidak bisa dibuktikan tidak bergerak".to_string(),
        ));
    }
    if pakai_trailer {
        baris.push(
            "- acuan: trailer Hiji-Source di commit gabungan (head sumber saat digabung)"
                .to_string(),
        );
    }

    cetak_progress(args, 4, 6, "checking folders and merge commit");
    let mut acuan: Vec<String> = Vec::new();
    for (i, src) in args.sources.iter().enumerate() {
        let Some(h) = &sekarang[i] else {
            verbose_sumber_baris.push(verbose_sumber(
                i,
                &src.repo,
                &nama[i],
                "unknown",
                "unknown",
                "unknown",
            ));
            sumber_json.push(format!(
                "{{\"folder\":{},\"repo\":{},\"ref_format\":{},\"branch\":null,\"commit\":null,\"commits\":null,\"reachable\":false,\"shallow\":null,\"folder_status\":\"unknown\",\"moved\":false,\"status\":\"failed\"}}",
                json_str(&nama[i]),
                json_str(&src.repo),
                ref_format_sumber_json(&src.repo)
            ));
            acuan.push(String::new());
            continue;
        };
        let sha = if pakai_trailer {
            acuan_trailer[i].clone()
        } else {
            h.commit.clone().unwrap_or_else(|| "empty".to_string())
        };
        let bergerak_sumber = pakai_trailer
            && h.commit.as_deref().unwrap_or("empty") != sha.as_str();
        let head_sekarang = h
            .commit
            .as_deref()
            .map(|c| &c[..8.min(c.len())])
            .unwrap_or("empty");
        // Acuan empty: sumber nol commit saat digabung
        // bareng --log. Bukan kegagalan; folder memang
        // tidak ada, riwayat tidak ada yang dijangkau.
        // Sumber yang sesudahnya terisi = bergerak.
        if sha == "empty" {
            let folder_ada =
                git(&["rev-parse", &format!("{head}:{}", nama[i])], Some(output)).is_ok();
            let folder_status = if folder_ada { "changed" } else { "empty" };
            if args.strict && folder_ada {
                gagal.push((
                    "folder_changed",
                    format!("folder {}/ berubah sesudah gabung (strict)", nama[i]),
                ));
            }
            if args.strict && bergerak_sumber {
                gagal.push((
                    "source_moved",
                    format!(
                        "sumber {} bergerak sejak gabung, head sekarang {} (strict)",
                        src.repo, head_sekarang
                    ),
                ));
            }
            let bergerak = if bergerak_sumber {
                format!(", sumber bergerak sejak gabung (head sekarang {head_sekarang})")
            } else {
                String::new()
            };
            baris.push(format!(
                "- {}/ dari {} (branch {}, 0 commit): sumber kosong saat digabung, {}{}",
                nama[i],
                src.repo,
                h.branch,
                if folder_ada {
                    "folder ada tapi berubah sesudah gabung"
                } else {
                    "folder memang tidak ada"
                },
                bergerak
            ));
            verbose_sumber_baris.push(verbose_sumber(
                i,
                &src.repo,
                &nama[i],
                &h.branch,
                "empty",
                "0",
            ));
            sumber_json.push(format!(
                "{{\"folder\":{},\"repo\":{},\"ref_format\":{},\"branch\":{},\"commit\":null,\"commits\":0,\"reachable\":true,\"shallow\":false,\"folder_status\":{},\"moved\":{},\"status\":{}}}",
                json_str(&nama[i]),
                json_str(&src.repo),
                ref_format_sumber_json(&src.repo),
                json_str(&h.branch),
                json_str(folder_status),
                bergerak_sumber,
                json_str(if folder_status == "empty" && !(args.strict && bergerak_sumber) {
                    "empty"
                } else if args.strict && (folder_ada || bergerak_sumber) {
                    "failed"
                } else {
                    "ok"
                })
            ));
            acuan.push(sha);
            continue;
        }
        // sha acuan harus benar-benar ada di repo output; trailer
        // yang menunjuk objek tidak dikenal = trailer rusak/palsu.
        if git(&["rev-parse", &format!("{sha}^{{commit}}")], Some(output)).is_err() {
            gagal.push((
                "trailer_unknown_object",
                format!(
                    "sha acuan {} buat folder {}/ tidak ada di repo output",
                    &sha[..8.min(sha.len())],
                    nama[i]
                ),
            ));
            verbose_sumber_baris.push(verbose_sumber(
                i,
                &src.repo,
                &nama[i],
                &h.branch,
                &sha,
                "unknown",
            ));
            sumber_json.push(format!(
                "{{\"folder\":{},\"repo\":{},\"ref_format\":{},\"branch\":{},\"commit\":{},\"commits\":null,\"reachable\":false,\"shallow\":null,\"folder_status\":\"unknown\",\"moved\":{},\"status\":\"failed\"}}",
                json_str(&nama[i]),
                json_str(&src.repo),
                ref_format_sumber_json(&src.repo),
                json_str(&h.branch),
                json_str(&sha),
                bergerak_sumber
            ));
            acuan.push(sha);
            continue;
        }
        let terjangkau = git(&["merge-base", "--is-ancestor", &sha, &head], Some(output)).is_ok();
        let tree_folder = git(&["rev-parse", &format!("{head}:{}", nama[i])], Some(output));
        let tree_sumber = git(&["rev-parse", &format!("{sha}^{{tree}}")], Some(output));
        const TREE_KOSONG: &str = "4b825dc642cb6eb9a060e54bf8d69288fbee4904";
        let (status_folder, folder_status) = match (&tree_folder, &tree_sumber) {
            (Err(_), Ok(b)) if b == TREE_KOSONG => {
                ("sumber kosong, folder memang tidak ada".to_string(), "empty")
            }
            (Ok(a), Ok(b)) if a == b => ("folder cocok persis".to_string(), "match"),
            (Ok(_), Ok(_)) => (
                "folder ada tapi isinya berubah sesudah gabung".to_string(),
                "changed",
            ),
            _ => {
                gagal.push((
                    "folder_missing",
                    format!("folder {}/ tidak ada di output", nama[i]),
                ));
                ("folder TIDAK ADA".to_string(), "missing")
            }
        };
        if args.strict && folder_status == "changed" {
            gagal.push((
                "folder_changed",
                format!("folder {}/ berubah sesudah gabung (strict)", nama[i]),
            ));
        }
        if args.strict && bergerak_sumber {
            gagal.push((
                "source_moved",
                format!(
                    "sumber {} bergerak sejak gabung, head sekarang {} (strict)",
                    src.repo, head_sekarang
                ),
            ));
        }
        if !terjangkau {
            gagal.push((
                "history_unreachable",
                format!("riwayat {} tidak terjangkau dari HEAD output", src.repo),
            ));
        }
        let jumlah = git(&["rev-list", "--count", &sha], Some(output))
            .unwrap_or_else(|_| h.jumlah_commit.clone());
        let bergerak = if bergerak_sumber {
            format!(
                ", sumber bergerak sejak gabung (head sekarang {})",
                head_sekarang
            )
        } else {
            String::new()
        };
        // Sumber ini dangkal di repo output bila
        // commit batas shallow adalah leluhur sha
        // acuannya: riwayat di bawah batas itu
        // memang tidak ada di repo ini, jadi tidak
        // boleh disebut utuh (Persephone). Sumber
        // lokal yang diambil penuh dalam gabungan
        // campuran tidak kena batas itu dan tetap
        // dilaporkan utuh apa adanya.
        let dangkal_sumber = output_shallow
            && batas.iter().any(|b| {
                git(&["merge-base", "--is-ancestor", b, &sha], Some(output)).is_ok()
            });
        let frasa_riwayat = if !terjangkau {
            "TIDAK terjangkau".to_string()
        } else if dangkal_sumber {
            match depth_trailer {
                Some(n) => format!("dangkal terjangkau (depth {n}, bukan utuh)"),
                None => "dangkal terjangkau (bukan utuh)".to_string(),
            }
        } else {
            "utuh".to_string()
        };
        baris.push(format!(
            "- {}/ dari {} (branch {}, {} commit): riwayat {}, {}{}",
            nama[i],
            src.repo,
            h.branch,
            jumlah,
            frasa_riwayat,
            status_folder,
            bergerak
        ));
        verbose_sumber_baris.push(verbose_sumber(
            i,
            &src.repo,
            &nama[i],
            &h.branch,
            &sha,
            &jumlah,
        ));
        sumber_json.push(format!(
            "{{\"folder\":{},\"repo\":{},\"ref_format\":{},\"branch\":{},\"commit\":{},\"commits\":{},\"reachable\":{},\"shallow\":{},\"folder_status\":{},\"moved\":{},\"status\":{}}}",
            json_str(&nama[i]),
            json_str(&src.repo),
            ref_format_sumber_json(&src.repo),
            json_str(&h.branch),
            json_str(&sha),
            jumlah.parse::<u64>().map(|n| n.to_string()).unwrap_or_else(|_| "null".to_string()),
            terjangkau,
            dangkal_sumber,
            json_str(folder_status),
            bergerak_sumber,
            json_str(if folder_status == "empty" {
                "empty"
            } else if args.strict
                && (folder_status == "changed" || bergerak_sumber)
            {
                "failed"
            } else if terjangkau && folder_status != "missing" {
                "ok"
            } else {
                "failed"
            })
        ));
        acuan.push(sha);
    }

    // commit gabungan berparent persis semua sha acuan
    let mut ketemu = false;
    let mut merge_sha: Option<String> = None;
    let calon: Vec<&str> = match &commit_gabung {
        Some(m) => vec![m.as_str()],
        None => merges.lines().collect(),
    };
    for m in calon {
        let parents = git(&["rev-list", "--parents", "-n", "1", m], Some(output))
            .unwrap_or_default();
        let daftar: Vec<&str> = parents.split_whitespace().skip(1).collect();
        let parent_diharapkan = acuan.iter().filter(|a| *a != "empty").count();
        if daftar.len() == parent_diharapkan
            && acuan
                .iter()
                .all(|h| h == "empty" || daftar.contains(&h.as_str()))
        {
            ketemu = true;
            merge_sha = Some(m.to_string());
            baris.push(format!(
                "- commit gabungan {} berparent {} head sumber",
                &m[..8.min(m.len())],
                parent_diharapkan
            ));
            break;
        }
    }
    if !ketemu {
        gagal.push((
            "merge_commit_not_found",
            "commit gabungan berparent semua head sumber tidak ketemu di riwayat HEAD"
                .to_string(),
        ));
    }

    for i in 0..args.sources.len() {
        let _ = git(
            &["update-ref", "-d", &format!("refs/hiji/verify-{}", i + 1)],
            Some(output),
        );
    }

    // Integritas objek: riwayat yang terjangkau belum tentu utuh
    // kalau objeknya rusak atau hilang di disk. fsck --full
    // memeriksa hash dan keterhubungan semua objek; dangling
    // (objek lepas yang memang wajar sesudah fetch/rebase) tidak
    // dilaporkan dan tidak menggagalkan. Dijalankan sesudah ref
    // sementara verify dibersihkan supaya ref itu tidak ikut
    // menutupi objek yang sebenarnya tidak terjangkau.
    // --no-reflogs: reflog ref sementara yang sudah dibersihkan
    // tidak boleh menggagalkan repo yang sebenarnya sehat.
    cetak_progress(args, 5, 6, "checking object integrity");
    let mut fsck_ok = false;
    match git(
        &["fsck", "--full", "--no-progress", "--no-dangling", "--no-reflogs"],
        Some(output),
    ) {
        Ok(_) => {
            fsck_ok = true;
            baris.push("- integritas objek: git fsck --full lolos".to_string())
        }
        Err(e) => {
            let ringkas: Vec<&str> = e.lines().take(5).collect();
            gagal.push((
                "fsck_failed",
                format!(
                    "integritas objek gagal (git fsck --full): {}",
                    ringkas.join("; ")
                ),
            ));
        }
    }

    // Pointer Git LFS di pohon HEAD hasil: objek
    // LFS-nya tidak ikut terverifikasi, jadi
    // dilaporkan apa adanya; strict menggagalkan
    // pointer sah, pointer rusak selalu gagal.
    let hasil_lfs = pindai_pointer_lfs(
        &|argumen, stdin| git_bytes(argumen, Some(output), stdin),
        &head,
    );
    terapkan_lfs(&hasil_lfs, args.strict, &mut baris, &mut gagal);

    // Entri submodule (gitlink) di pohon HEAD
    // hasil: isi submodule-nya hidup di repo lain
    // dan tidak ikut terverifikasi, jadi
    // dilaporkan apa adanya sejajar pointer LFS;
    // strict menggagalkannya.
    let hasil_submodule = pindai_gitlink_submodule(
        &|argumen, stdin| git_bytes(argumen, Some(output), stdin),
        &head,
    );
    terapkan_submodule(&hasil_submodule, args.strict, &mut baris, &mut gagal);

    // Symlink di pohon HEAD hasil: targetnya tidak
    // diikuti dan tidak ikut terverifikasi, jadi
    // dilaporkan apa adanya sejajar pointer LFS
    // dan gitlink submodule; strict
    // menggagalkannya. Symlink putus bukan
    // korupsi objek, fsck di atas tetap lolos.
    let hasil_symlink = pindai_symlink(
        &|argumen, stdin| git_bytes(argumen, Some(output), stdin),
        &head,
    );
    terapkan_symlink(&hasil_symlink, args.strict, &mut baris, &mut gagal);

    // --stat bareng --verify (run 29 Des 19.01):
    // satu jalan CI, bukti gabungan + ringkasan
    // ukuran pohon yang sama. Stat dihitung dari
    // pohon commit gabungan bertrailer yang
    // diverifikasi (Hephaestus), hasil lama tanpa
    // trailer dari commit berparent cocok atau
    // HEAD dan disebut belum terbukti (Bestla).
    // Verify gagal stat tetap tampil bila pohon
    // terbaca dan exit code tetap gagal verify
    // (Poseidon/Fuxi). Gagal hitung stat yang
    // diminta eksplisit bukan peringatan lagi:
    // kegagalan berkode stat_failed exit 1
    // (kratos, run 29 Des 20.01), vonis verify
    // dipertahankan apa adanya; verify yang
    // juga gagal tetap utama, kedua kegagalan
    // dilaporkan vonis dulu baru stat, exit
    // code verify yang menang (wukong/tefnut).
    // Pohon kosong stat nol sah, folder kosong
    // tetap tampil nol urutan sumber (Nuwa/
    // Hephaestus). Tanpa flag tidak dihitung.
    let commit_stat = commit_gabung
        .clone()
        .or_else(|| merge_sha.clone())
        .unwrap_or_else(|| head.clone());
    let sumber_pohon_stat = if pakai_trailer && merge_sha.is_some() {
        "verified_merge"
    } else if pakai_trailer {
        "trailer_unproven"
    } else {
        "head_unproven"
    };
    let stat_hasil_verify = if args.stat {
        Some(hitung_stat(output, &commit_stat, nama))
    } else {
        None
    };
    let label_pohon_stat = {
        let pendek = &commit_stat[..8.min(commit_stat.len())];
        let dasar = match sumber_pohon_stat {
            "verified_merge" => {
                format!("pohon commit gabungan {pendek} yang diverifikasi trailer Hiji-Source")
            }
            "trailer_unproven" => format!(
                "pohon commit bertrailer {pendek} yang belum terbukti commit gabungannya"
            ),
            _ => format!(
                "pohon commit {pendek} hasil lama tanpa trailer, belum terbukti commit gabungannya"
            ),
        };
        if commit_stat != head {
            format!(
                "{dasar} (bukan HEAD sekarang {})",
                &head[..8.min(head.len())]
            )
        } else {
            dasar
        }
    };
    let stat_baris_verify = stat_baris_teks(
        args,
        nama,
        stat_hasil_verify.as_ref(),
        &label_pohon_stat,
        "gagal [stat_failed]: ringkasan --stat yang diminta eksplisit tidak dapat dihitung, jadi perintah berakhir bukan nol; angka sebagian tidak disajikan",
    );
    // Vonis verify sendiri, sebelum kegagalan
    // stat ikut daftar gagal: kata vonis di teks
    // dan verbose tetap vonis verify, sedangkan
    // ok/failures/exit JSON memuat stat_failed
    // sesudah kegagalan verify mana pun.
    let verify_lolos = gagal.is_empty();
    let stat_gagal_verify = stat_gagal(&stat_hasil_verify);
    if stat_gagal_verify {
        gagal.push((
            "stat_failed",
            if verify_lolos {
                "verify lolos, tetapi ringkasan --stat yang diminta eksplisit gagal dihitung (stat_failed); angka sebagian tidak disajikan".to_string()
            } else {
                "ringkasan --stat yang diminta eksplisit gagal dihitung (stat_failed); angka sebagian tidak disajikan".to_string()
            },
        ));
    }

    // --verbose verify: rincian per sumber + output +
    // commit gabungan + pemeriksaan yang lolos ke
    // stderr saja. Verify gagal disebut gagal apa
    // adanya dengan kodenya, tidak pernah lolos
    // palsu; stdout dan exit code tidak berubah.
    if args.verbose {
        let mut verbose_baris = vec![format!("output: {}", args.output.display())];
        verbose_baris.extend(verbose_sumber_baris);
        if let Some(n) = depth_trailer {
            verbose_baris.push(format!(
                "depth: {n} (trailer Hiji-Depth, output shallow: {output_shallow}; shallow history is not complete history)"
            ));
        }
        verbose_baris.push(format!(
            "merge commit: {}",
            merge_sha.as_deref().unwrap_or("unknown")
        ));
        verbose_baris.push(format!(
            "lfs pointers: {} (invalid: {}, scan complete: {}; LFS objects are not verified)",
            hasil_lfs.pointer.len(),
            hasil_lfs.rusak.len(),
            hasil_lfs.lengkap
        ));
        verbose_baris.push(format!(
            "submodules: {} (scan complete: {}; submodule contents are not verified)",
            hasil_submodule.gitlink.len(),
            hasil_submodule.lengkap
        ));
        verbose_baris.push(format!(
            "symlinks: {} (scan complete: {}; symlink targets are not followed or verified)",
            hasil_symlink.entri.len(),
            hasil_symlink.lengkap
        ));
        if args.stat {
            verbose_baris.push(format!(
                "stat: basis=empty_tree tree_commit={} tree_source={} counted={} (tree size summary only, not proof of origin or completeness)",
                commit_stat,
                sumber_pohon_stat,
                matches!(stat_hasil_verify, Some(Ok(_)))
            ));
        }
        if verify_lolos {
            verbose_baris.push(format!(
                "verify checks passed: reference={}, history reachable, folders checked, merge commit parents, fsck ok",
                if pakai_trailer { "trailer" } else { "current_heads" }
            ));
        } else {
            let kode: Vec<&str> = gagal.iter().map(|(k, _)| *k).collect();
            verbose_baris.push(format!("verify checks failed: {}", kode.join(", ")));
        }
        cetak_verbose(args, &verbose_baris);
    }

    // Teks verify: vonis paling atas, bukti,
    // stat berlabel paling bawah (Loki). Buat
    // bentuk lolos stat ditempel sesudah bukti
    // di baris; bentuk gagal ditempel sesudah
    // daftar kegagalan di bawah.
    if verify_lolos && !stat_baris_verify.is_empty() {
        baris.push(stat_baris_verify.trim_start_matches('\n').to_string());
    }

    if args.json {
        let failures: Vec<String> = gagal
            .iter()
            .map(|(kode, pesan)| {
                format!(
                    "{{\"code\":{},\"message\":{}}}",
                    json_str(kode),
                    json_str(pesan)
                )
            })
            .collect();
        let objek = format!(
            "{{\"ok\":{},\"strict\":{},\"depth\":{},\"filter\":{},\"timeout\":{},\"retry\":{},\"ip_version\":null,\"bundle\":null,\"archive\":null,\"archive_sha256\":null,\"stat\":{},\"output\":{},\"ref_format\":{},\"reference\":{},\"merge_commit\":{},\"integrity\":{{\"fsck\":{}}},{},{},{},\"sources\":[{}],\"failures\":[{}]}}",
            gagal.is_empty(),
            args.strict,
            depth_json(depth_trailer),
            filter_json(filter_trailer.as_deref()),
            timeout_json(timeout_trailer),
            timeout_json(retry_trailer),
            stat_json(
                args,
                nama,
                stat_hasil_verify.as_ref(),
                Some((&commit_stat, sumber_pohon_stat)),
                "stat_failed",
            ),
            json_str(&args.output.display().to_string()),
            ref_format_output_json(output),
            json_str(if pakai_trailer { "trailer" } else { "current_heads" }),
            merge_sha.as_deref().map(json_str).unwrap_or_else(|| "null".to_string()),
            json_str(if fsck_ok { "ok" } else { "fail" }),
            lfs_json(&hasil_lfs),
            submodules_json(&hasil_submodule),
            symlinks_json(&hasil_symlink),
            sumber_json.join(","),
            failures.join(",")
        );
        return if gagal.is_empty() { Ok(objek) } else { Err(objek) };
    }
    if verify_lolos {
        // Hasil --depth yang shallow lolos sebatas
        // riwayat yang terambil, tidak pernah
        // disebut utuh (Persephone).
        if let Some(spec) = &filter_trailer {
            let teks = format!(
                "verify{} lolos (parsial, filter {spec}, bukan isi utuh), {} terverifikasi sebatas objek yang ada dan promisor sumbernya dari {} sumber\n{}",
                if args.strict { " strict" } else { "" },
                args.output.display(),
                args.sources.len(),
                baris.join("\n")
            );
            return hasil_verify_lolos(args, teks, stat_gagal_verify);
        }
        if output_shallow {
            if let Some(n) = depth_trailer {
                let teks = format!(
                    "verify{} lolos (dangkal, depth {n}, bukan riwayat utuh), {} terverifikasi sebatas riwayat yang terambil dari {} sumber\n{}",
                    if args.strict { " strict" } else { "" },
                    args.output.display(),
                    args.sources.len(),
                    baris.join("\n")
                );
                return hasil_verify_lolos(args, teks, stat_gagal_verify);
            }
        }
        if let Some(kualifikasi) =
            kualifikasi_belum_terverifikasi(&hasil_lfs, &hasil_submodule, &hasil_symlink)
        {
            let teks = format!(
                "verify{} lolos ({kualifikasi}), {} terverifikasi sebatas riwayat dan folder dari {} sumber\n{}",
                if args.strict { " strict" } else { "" },
                args.output.display(),
                args.sources.len(),
                baris.join("\n")
            );
            return hasil_verify_lolos(args, teks, stat_gagal_verify);
        }
        let teks = format!(
            "verify{} lolos, {} utuh terhadap {} sumber\n{}",
            if args.strict { " strict" } else { "" },
            args.output.display(),
            args.sources.len(),
            baris.join("\n")
        );
        hasil_verify_lolos(args, teks, stat_gagal_verify)
    } else {
        Err(format!(
            "verify{} GAGAL buat {}\n{}\nyang gagal:\n{}{}",
            if args.strict { " strict" } else { "" },
            args.output.display(),
            baris.join("\n"),
            gagal
                .iter()
                .map(|(_, g)| format!("- {g}"))
                .collect::<Vec<_>>()
                .join("\n"),
            stat_baris_verify
        ))
    }
}

/// Repo bare sementara verify bundle: unik per
/// run, dibersihkan saat guard jatuh di semua
/// jalur, hanya folder buatan run ini yang
/// dihapus. Gagal bersih dilaporkan ke stderr
/// dengan path sisanya, bukan diam-diam.
struct RepoSementaraBundle(PathBuf);

impl Drop for RepoSementaraBundle {
    fn drop(&mut self) {
        if self.0.exists() && fs::remove_dir_all(&self.0).is_err() && self.0.exists() {
            eprintln!(
                "waduh, repo sementara verify bundle {} tidak bisa dibersihkan, hapus manual ya",
                self.0.display()
            );
        }
    }
}

/// Header bundle yang dibaca sendiri sebelum
/// git menyentuhnya: ref yang dibawa,
/// prasyarat, dan format objek v3. Dari sini
/// bukan-bundle, bundle terpotong di header,
/// dan bundle berprasyarat dibedakan berkode,
/// bukan ditebak dari pesan git.
struct HeaderBundle {
    refs: Vec<(String, String)>,
    prasyarat: Vec<String>,
    object_format: Option<String>,
}

fn baca_header_bundle(
    berkas: &Path,
    teks: &str,
) -> Result<HeaderBundle, (&'static str, String)> {
    use std::io::{BufRead, BufReader};
    let bukan_bundle = || {
        (
            "bundle_invalid",
            format!(
                "waduh, {teks} bukan berkas bundle git, verify bundle butuh berkas hasil --bundle"
            ),
        )
    };
    let rusak = |sebab: &str| {
        (
            "bundle_corrupt",
            format!("waduh, bundle {teks} rusak atau terpotong: {sebab}"),
        )
    };
    let file = fs::File::open(berkas).map_err(|e| {
        if e.kind() == std::io::ErrorKind::NotFound {
            (
                "bundle_not_found",
                format!(
                    "waduh, berkas bundle {teks} tidak ada, tidak ada yang bisa diverifikasi"
                ),
            )
        } else {
            (
                "bundle_unreadable",
                format!("waduh, berkas bundle {teks} tidak bisa dibaca: {e}"),
            )
        }
    })?;
    let mut pembaca = BufReader::new(file);
    let mut baris = String::new();
    let mut total_byte = 0usize;
    let mut baca_baris = |pembaca: &mut BufReader<fs::File>,
                          baris: &mut String|
     -> Result<usize, (&'static str, String)> {
        baris.clear();
        let n = pembaca
            .read_line(baris)
            .map_err(|e| rusak(&format!("header tidak bisa dibaca: {e}")))?;
        total_byte += n;
        if total_byte > 16 * 1024 * 1024 {
            return Err(rusak("header bundle kelewat besar"));
        }
        Ok(n)
    };
    if baca_baris(&mut pembaca, &mut baris)? == 0 {
        return Err(bukan_bundle());
    }
    let tanda = baris.trim_end_matches(['\n', '\r']);
    if tanda != "# v2 git bundle" && tanda != "# v3 git bundle" {
        return Err(bukan_bundle());
    }
    let mut header = HeaderBundle {
        refs: Vec::new(),
        prasyarat: Vec::new(),
        object_format: None,
    };
    loop {
        if baca_baris(&mut pembaca, &mut baris)? == 0 {
            return Err(rusak("header tidak ditutup baris kosong"));
        }
        let isi = baris.trim_end_matches(['\n', '\r']);
        if isi.is_empty() {
            break;
        }
        if let Some(kemampuan) = isi.strip_prefix('@') {
            if let Some(format) = kemampuan.strip_prefix("object-format=") {
                if format != "sha1" && format != "sha256" {
                    return Err(bukan_bundle());
                }
                header.object_format = Some(format.to_string());
            }
            continue;
        }
        if let Some(sisa) = isi.strip_prefix('-') {
            let oid = sisa.split_whitespace().next().unwrap_or_default();
            if oid.len() < 40 || !oid.chars().all(|c| c.is_ascii_hexdigit()) {
                return Err(rusak("baris prasyarat di header tidak sah"));
            }
            header.prasyarat.push(oid.to_string());
            continue;
        }
        let Some((oid, nama_ref)) = isi.split_once(' ') else {
            return Err(rusak("baris ref di header tidak sah"));
        };
        if oid.len() < 40
            || !oid.chars().all(|c| c.is_ascii_hexdigit())
            || nama_ref.is_empty()
            || nama_ref.chars().any(|c| c.is_control() || c == ' ')
        {
            return Err(rusak("baris ref di header tidak sah"));
        }
        header.refs.push((oid.to_string(), nama_ref.to_string()));
        if header.refs.len() > 100_000 {
            return Err(rusak("header bundle memuat ref kelewat banyak"));
        }
    }
    Ok(header)
}

/// Periksa berkas bundle hasil --bundle langsung
/// tanpa clone manual (run 29 Des 00.01, tim
/// Zeus+Aegir+Ra, masukan Hephaestus/Loki/
/// Vishnu/Heimdall/Bestla/Sol/Nezha/Susanoo/
/// Omoikane/Tefnut/Nuwa/Shu): isi bundle diambil
/// ke repo bare sementara unik tanpa checkout,
/// jaringan, dan hook, lalu commit gabungan
/// bertrailer Hiji-Source di riwayat ref hasil
/// (HEAD bila ada, selain itu satu-satunya
/// branch, selain itu satu-satunya tag)
/// dibuktikan parent-nya cocok trailer per
/// sumber berurutan, riwayat tiap sumber
/// terjangkau, tree folder cocok/berubah seperti
/// verify biasa, dan fsck --full jalan atas
/// semua objek yang dibawa bundle. Berkas
/// bundle hanya dibaca dari path absolut hasil
/// resolusi cwd awal dan tidak diubah; symlink
/// diikuti seperti argumen berkas input lain.
/// Bundle rusak/terpotong/bukan bundle/tanpa
/// trailer/berprasyarat gagal berkode
/// snake_case, tidak pernah lolos sebagian.
/// Ini membuktikan konsistensi isi bundle,
/// bukan keaslian pembuatnya: trailer tetap
/// klaim di dalam commit.
fn verifikasi_bundle(args: &Args) -> Result<String, String> {
    cetak_progress(args, 2, 6, "checking bundle");
    let teks = args.bundle.clone().unwrap_or_default();
    let berkas = args
        .bundle_abs
        .clone()
        .expect("bundle_abs terisi bareng bundle");
    let gagal_awal_bundle = |kode: &str, pesan: String| -> String {
        if args.json {
            json_gagal_awal_bundle(args, kode, &pesan)
        } else {
            pesan
        }
    };
    // Symlink diikuti (metadata, bukan
    // symlink_metadata): berkas input yang
    // ditunjuk eksplisit, sejajar --message-file.
    // Folder/FIFO/perangkat ditolak sebelum
    // dibuka supaya tidak menggantung.
    match fs::metadata(&berkas) {
        Ok(meta) if meta.is_file() => {}
        Ok(_) => {
            return Err(gagal_awal_bundle(
                "bundle_invalid",
                format!(
                    "waduh, {teks} bukan berkas bundle git (folder atau berkas khusus), verify bundle butuh berkas hasil --bundle"
                ),
            ));
        }
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => {
            return Err(gagal_awal_bundle(
                "bundle_not_found",
                format!(
                    "waduh, berkas bundle {teks} tidak ada, tidak ada yang bisa diverifikasi"
                ),
            ));
        }
        Err(e) => {
            return Err(gagal_awal_bundle(
                "bundle_unreadable",
                format!("waduh, berkas bundle {teks} tidak bisa dibaca: {e}"),
            ));
        }
    }
    let header = match baca_header_bundle(&berkas, &teks) {
        Ok(h) => h,
        Err((kode, pesan)) => return Err(gagal_awal_bundle(kode, pesan)),
    };
    if !header.prasyarat.is_empty() {
        return Err(gagal_awal_bundle(
            "bundle_prerequisite_missing",
            format!(
                "waduh, bundle {teks} butuh {} commit prasyarat di luar berkasnya (pertama {}), riwayat utuh tidak bisa dibuktikan dari bundle ini saja",
                header.prasyarat.len(),
                &header.prasyarat[0][..8.min(header.prasyarat[0].len())]
            ),
        ));
    }
    // Ref hasil: HEAD menang bila ada, selain
    // itu tepat satu branch, selain itu tepat
    // satu tag (bundle hanya tag tetap bisa
    // dibuktikan). Lebih dari satu kandidat
    // tanpa HEAD ambigu dan tidak ditebak.
    let cabang: Vec<&str> = header
        .refs
        .iter()
        .map(|(_, r)| r.as_str())
        .filter(|r| r.starts_with("refs/heads/"))
        .collect();
    let tag: Vec<&str> = header
        .refs
        .iter()
        .map(|(_, r)| r.as_str())
        .filter(|r| r.starts_with("refs/tags/"))
        .collect();
    let ref_hasil: &str = if header.refs.iter().any(|(_, r)| r == "HEAD") {
        "HEAD"
    } else if cabang.len() == 1 {
        cabang[0]
    } else if cabang.is_empty() && tag.len() == 1 {
        tag[0]
    } else if cabang.is_empty() && tag.is_empty() {
        return Err(gagal_awal_bundle(
            "bundle_invalid",
            format!(
                "waduh, bundle {teks} tidak memuat ref hasil (HEAD, branch, atau tag), tidak ada commit gabungan yang bisa dibuktikan"
            ),
        ));
    } else {
        return Err(gagal_awal_bundle(
            "bundle_invalid",
            format!(
                "waduh, bundle {teks} memuat lebih dari satu ref hasil tanpa HEAD, ambigu mana hasil gabungannya dan tidak ditebak"
            ),
        ));
    };
    let ref_hasil_impor = if ref_hasil == "HEAD" {
        "refs/hiji-verify/HEAD".to_string()
    } else {
        format!("refs/hiji-verify/{}", &ref_hasil["refs/".len()..])
    };

    // Repo bare sementara unik, tanpa template
    // dan hook, konfigurasi pengguna tidak ikut
    // campur (HOME diarahkan ke folder sementara
    // itu sendiri, config sistem dimatikan).
    let mut repo_sementara: Option<RepoSementaraBundle> = None;
    for percobaan in 0..100u32 {
        let cap = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or_default();
        let calon = env::temp_dir().join(format!(
            "hiji-verify-bundle-{}-{cap}-{percobaan}",
            std::process::id()
        ));
        match fs::create_dir(&calon) {
            Ok(()) => {
                repo_sementara = Some(RepoSementaraBundle(calon));
                break;
            }
            Err(e) if e.kind() == std::io::ErrorKind::AlreadyExists => continue,
            Err(e) => {
                return Err(gagal_awal_bundle(
                    "bundle_temp_failed",
                    format!(
                        "waduh, repo sementara buat verify bundle {teks} tidak bisa dibuat: {e}"
                    ),
                ));
            }
        }
    }
    let Some(repo_sementara) = repo_sementara else {
        return Err(gagal_awal_bundle(
            "bundle_temp_failed",
            format!(
                "waduh, repo sementara buat verify bundle {teks} tidak bisa dibuat, nama uniknya bentrok terus"
            ),
        ));
    };
    let sementara = repo_sementara.0.clone();
    let sementara_str = sementara.to_string_lossy().to_string();
    let tanpa_hook = format!(
        "core.hooksPath={}",
        sementara.join("no-hooks").to_string_lossy()
    );
    let git_bundle = |argumen: &[&str]| -> Result<String, String> {
        git_env_force(
            argumen,
            Some(&sementara),
            &[
                ("GIT_CONFIG_NOSYSTEM", "1"),
                ("HOME", &sementara_str),
                ("XDG_CONFIG_HOME", &sementara_str),
                ("GIT_TERMINAL_PROMPT", "0"),
            ],
        )
    };
    let mut init_args: Vec<&str> = vec![
        "-c",
        "init.defaultBranch=main",
        "init",
        "--bare",
        "--quiet",
        "--template=",
    ];
    let format_arg;
    if let Some(format) = &header.object_format {
        format_arg = format!("--object-format={format}");
        init_args.push(&format_arg);
    }
    init_args.push(&sementara_str);
    if let Err(e) = git_env_force(
        &init_args,
        None,
        &[
            ("GIT_CONFIG_NOSYSTEM", "1"),
            ("HOME", &sementara_str),
            ("XDG_CONFIG_HOME", &sementara_str),
            ("GIT_TERMINAL_PROMPT", "0"),
        ],
    ) {
        return Err(gagal_awal_bundle(
            "bundle_temp_failed",
            format!(
                "waduh, repo sementara buat verify bundle {teks} tidak bisa dibuat: {e}"
            ),
        ));
    }
    // Ambil semua ref bundle ke namespace
    // verifikasi khusus, tanpa checkout dan
    // tanpa jaringan: sumbernya berkas lokal
    // yang ditunjuk eksplisit, jadi transport
    // file diizinkan khusus panggilan ini.
    let berkas_str = berkas.to_string_lossy().to_string();
    let mut fetch_args: Vec<&str> = vec![
        "-c",
        "protocol.file.allow=always",
        "-c",
        &tanpa_hook,
        "fetch",
        "--quiet",
        "--no-tags",
        "--force",
        &berkas_str,
    ];
    if header.refs.iter().any(|(_, r)| r.starts_with("refs/")) {
        fetch_args.push("+refs/*:refs/hiji-verify/*");
    }
    if header.refs.iter().any(|(_, r)| r == "HEAD") {
        fetch_args.push("HEAD:refs/hiji-verify/HEAD");
    }
    if let Err(e) = git_bundle(&fetch_args) {
        let ringkas: Vec<&str> = e.lines().take(3).collect();
        return Err(gagal_awal_bundle(
            "bundle_corrupt",
            format!(
                "waduh, bundle {teks} rusak atau terpotong, isinya tidak bisa diambil utuh: {}",
                ringkas.join("; ")
            ),
        ));
    }
    let ujung = match git_bundle(&[
        "rev-parse",
        &format!("{ref_hasil_impor}^{{commit}}"),
    ]) {
        Ok(u) => u,
        Err(_) => {
            return Err(gagal_awal_bundle(
                "bundle_invalid",
                format!(
                    "waduh, ref hasil {ref_hasil} di bundle {teks} tidak menunjuk commit, tidak ada commit gabungan yang bisa dibuktikan"
                ),
            ));
        }
    };

    cetak_progress(args, 3, 6, "reading merge trailers");
    // Commit gabungan bertrailer pertama di
    // riwayat ref hasil, sejajar verify biasa
    // yang memindai riwayat HEAD. Trailer
    // kurang dari dua bukan hasil gabungan
    // hiji (minimal dua sumber).
    let riwayat = git_bundle(&[
        "log",
        "--format=%H%x1f%B%x1e",
        &ref_hasil_impor,
    ])
    .unwrap_or_default();
    let mut commit_gabung: Option<String> = None;
    let mut trailer_sumber: Vec<(String, String, String)> = Vec::new();
    let mut pesan_gabung = String::new();
    for catatan in riwayat.split('\u{1e}') {
        let Some((sha, pesan)) = catatan.trim_start_matches('\n').split_once('\u{1f}')
        else {
            continue;
        };
        let trailer = baca_trailer(pesan);
        if trailer.len() >= 2 {
            commit_gabung = Some(sha.trim().to_string());
            trailer_sumber = trailer;
            pesan_gabung = pesan.to_string();
            break;
        }
    }
    let depth_trailer = if commit_gabung.is_some() {
        baca_depth_trailer(&pesan_gabung)
    } else {
        None
    };
    let filter_trailer = if commit_gabung.is_some() {
        baca_filter_trailer(&pesan_gabung)
    } else {
        None
    };
    let timeout_trailer = if commit_gabung.is_some() {
        baca_timeout_trailer(&pesan_gabung)
    } else {
        None
    };
    let retry_trailer = if commit_gabung.is_some() {
        baca_retry_trailer(&pesan_gabung)
    } else {
        None
    };

    cetak_progress(args, 4, 6, "checking folders and merge commit");
    let mut baris: Vec<String> = vec![format!(
        "- bundle: {teks} (dibaca langsung tanpa clone manual, berkas tidak diubah)"
    )];
    let mut gagal: Vec<(&'static str, String)> = Vec::new();
    let mut sumber_json: Vec<String> = Vec::new();
    let mut verbose_sumber_baris: Vec<String> = Vec::new();
    let output_shallow = repo_shallow(&sementara);
    let batas = if output_shallow {
        batas_shallow(&sementara)
    } else {
        Vec::new()
    };
    if output_shallow && depth_trailer.is_none() {
        gagal.push((
            "bundle_shallow",
            "bundle shallow, riwayatnya kepotong".to_string(),
        ));
    }
    if let Some(n) = depth_trailer {
        if output_shallow {
            baris.push(format!(
                "- riwayat dangkal: trailer Hiji-Depth: {n} tercatat dan bundle shallow, yang terverifikasi cuma riwayat sedalam batas itu, BUKAN riwayat utuh"
            ));
        } else {
            baris.push(format!(
                "- trailer Hiji-Depth: {n} tercatat, tapi bundle sekarang tidak shallow; riwayat yang ada di bundle diperiksa apa adanya"
            ));
        }
    }
    if let Some(spec) = &filter_trailer {
        baris.push(format!(
            "- isi parsial: trailer Hiji-Filter: {spec} tercatat, objek yang tersaring belum tentu ada di bundle ini, BUKAN isi utuh"
        ));
    }

    let mut merge_sha: Option<String> = None;
    if let Some(gabung) = &commit_gabung {
        baris.push(
            "- acuan: trailer Hiji-Source di commit gabungan (head sumber saat digabung)"
                .to_string(),
        );
        // Folder trailer dobel bukan hasil hiji
        // yang sah, jangan dibuktikan setengah.
        let mut folder_terlihat: Vec<&str> = Vec::new();
        for (folder, _, _) in &trailer_sumber {
            if folder_terlihat.contains(&folder.as_str()) {
                gagal.push((
                    "trailer_invalid",
                    format!("trailer Hiji-Source folder {folder}/ disebut dua kali"),
                ));
            }
            folder_terlihat.push(folder.as_str());
        }
        // Parent commit gabungan wajib persis
        // sha trailer sumber tidak kosong, dalam
        // urutan trailer yang sama.
        let parents = git_bundle(&["rev-list", "--parents", "-n", "1", gabung])
            .unwrap_or_default();
        let daftar_parent: Vec<&str> =
            parents.split_whitespace().skip(1).collect();
        let diharapkan: Vec<&str> = trailer_sumber
            .iter()
            .map(|t| t.2.as_str())
            .filter(|sha| *sha != "empty")
            .collect();
        if daftar_parent == diharapkan {
            merge_sha = Some(gabung.clone());
            baris.push(format!(
                "- commit gabungan {} berparent {} head sumber",
                &gabung[..8.min(gabung.len())],
                diharapkan.len()
            ));
        } else {
            gagal.push((
                "merge_commit_not_found",
                format!(
                    "parent commit gabungan {} tidak cocok trailer Hiji-Source per sumber (trailer {}, parent {})",
                    &gabung[..8.min(gabung.len())],
                    diharapkan
                        .iter()
                        .map(|s| &s[..8.min(s.len())])
                        .collect::<Vec<_>>()
                        .join(", "),
                    daftar_parent
                        .iter()
                        .map(|s| &s[..8.min(s.len())])
                        .collect::<Vec<_>>()
                        .join(", ")
                ),
            ));
        }
        for (i, (folder, branch, sha)) in trailer_sumber.iter().enumerate() {
            if sha == "empty" {
                let folder_ada =
                    git_bundle(&["rev-parse", &format!("{ujung}:{folder}")]).is_ok();
                let folder_status = if folder_ada { "changed" } else { "empty" };
                if args.strict && folder_ada {
                    gagal.push((
                        "folder_changed",
                        format!("folder {folder}/ berubah sesudah gabung (strict)"),
                    ));
                }
                baris.push(format!(
                    "- {folder}/ (branch {branch}, 0 commit): sumber kosong saat digabung, {}",
                    if folder_ada {
                        "folder ada tapi berubah sesudah gabung"
                    } else {
                        "folder memang tidak ada"
                    }
                ));
                verbose_sumber_baris.push(verbose_sumber(
                    i, "bundle", folder, branch, "empty", "0",
                ));
                sumber_json.push(format!(
                    "{{\"folder\":{},\"repo\":null,\"ref_format\":\"unknown\",\"branch\":{},\"commit\":null,\"commits\":0,\"reachable\":true,\"shallow\":false,\"folder_status\":{},\"moved\":null,\"status\":{}}}",
                    json_str(folder),
                    json_str(branch),
                    json_str(folder_status),
                    json_str(if folder_status == "empty" {
                        "empty"
                    } else if args.strict {
                        "failed"
                    } else {
                        "ok"
                    })
                ));
                continue;
            }
            if git_bundle(&["rev-parse", &format!("{sha}^{{commit}}")]).is_err() {
                gagal.push((
                    "trailer_unknown_object",
                    format!(
                        "sha acuan {} buat folder {folder}/ tidak ada di bundle",
                        &sha[..8.min(sha.len())]
                    ),
                ));
                verbose_sumber_baris.push(verbose_sumber(
                    i, "bundle", folder, branch, sha, "unknown",
                ));
                sumber_json.push(format!(
                    "{{\"folder\":{},\"repo\":null,\"ref_format\":\"unknown\",\"branch\":{},\"commit\":{},\"commits\":null,\"reachable\":false,\"shallow\":null,\"folder_status\":\"unknown\",\"moved\":null,\"status\":\"failed\"}}",
                    json_str(folder),
                    json_str(branch),
                    json_str(sha)
                ));
                continue;
            }
            let terjangkau =
                git_bundle(&["merge-base", "--is-ancestor", sha, gabung]).is_ok();
            let tree_folder = git_bundle(&["rev-parse", &format!("{ujung}:{folder}")]);
            let tree_sumber = git_bundle(&["rev-parse", &format!("{sha}^{{tree}}")]);
            const TREE_KOSONG: &str = "4b825dc642cb6eb9a060e54bf8d69288fbee4904";
            let (status_folder, folder_status) = match (&tree_folder, &tree_sumber) {
                (Err(_), Ok(b)) if b == TREE_KOSONG => {
                    ("sumber kosong, folder memang tidak ada".to_string(), "empty")
                }
                (Ok(a), Ok(b)) if a == b => {
                    ("folder cocok persis".to_string(), "match")
                }
                (Ok(_), Ok(_)) => (
                    "folder ada tapi isinya berubah sesudah gabung".to_string(),
                    "changed",
                ),
                _ => {
                    gagal.push((
                        "folder_missing",
                        format!("folder {folder}/ tidak ada di bundle"),
                    ));
                    ("folder TIDAK ADA".to_string(), "missing")
                }
            };
            if args.strict && folder_status == "changed" {
                gagal.push((
                    "folder_changed",
                    format!("folder {folder}/ berubah sesudah gabung (strict)"),
                ));
            }
            if !terjangkau {
                gagal.push((
                    "history_unreachable",
                    format!(
                        "riwayat folder {folder}/ tidak terjangkau dari commit gabungan"
                    ),
                ));
            }
            let jumlah = git_bundle(&["rev-list", "--count", sha])
                .ok()
                .and_then(|v| v.parse::<u64>().ok());
            if jumlah.is_none() {
                gagal.push((
                    "history_unreachable",
                    format!(
                        "riwayat folder {folder}/ tidak bisa ditelusuri utuh di bundle"
                    ),
                ));
            }
            let dangkal_sumber = output_shallow
                && batas.iter().any(|b| {
                    git_bundle(&["merge-base", "--is-ancestor", b, sha]).is_ok()
                });
            let frasa_riwayat = if !terjangkau {
                "TIDAK terjangkau".to_string()
            } else if dangkal_sumber {
                match depth_trailer {
                    Some(n) => format!("dangkal terjangkau (depth {n}, bukan utuh)"),
                    None => "dangkal terjangkau (bukan utuh)".to_string(),
                }
            } else {
                "utuh".to_string()
            };
            baris.push(format!(
                "- {folder}/ (branch {branch}, {} commit): riwayat {}, {}",
                jumlah
                    .map(|n| n.to_string())
                    .unwrap_or_else(|| "unknown".to_string()),
                frasa_riwayat,
                status_folder
            ));
            verbose_sumber_baris.push(verbose_sumber(
                i,
                "bundle",
                folder,
                branch,
                sha,
                &jumlah
                    .map(|n| n.to_string())
                    .unwrap_or_else(|| "unknown".to_string()),
            ));
            sumber_json.push(format!(
                "{{\"folder\":{},\"repo\":null,\"ref_format\":\"unknown\",\"branch\":{},\"commit\":{},\"commits\":{},\"reachable\":{},\"shallow\":{},\"folder_status\":{},\"moved\":null,\"status\":{}}}",
                json_str(folder),
                json_str(branch),
                json_str(sha),
                jumlah
                    .map(|n| n.to_string())
                    .unwrap_or_else(|| "null".to_string()),
                terjangkau,
                dangkal_sumber,
                json_str(folder_status),
                json_str(if folder_status == "empty" {
                    "empty"
                } else if args.strict && folder_status == "changed" {
                    "failed"
                } else if terjangkau && folder_status != "missing" && jumlah.is_some() {
                    "ok"
                } else {
                    "failed"
                })
            ));
        }
    } else {
        gagal.push((
            "trailer_missing",
            format!(
                "bundle {teks} sah sebagai bundle git, tapi tidak ada commit gabungan bertrailer Hiji-Source di riwayat ref hasilnya, jadi tidak bisa dibuktikan sebagai hasil hiji"
            ),
        ));
    }

    cetak_progress(args, 5, 6, "checking object integrity");
    let mut fsck_ok = false;
    match git_bundle(&[
        "-c",
        &tanpa_hook,
        "fsck",
        "--full",
        "--no-progress",
        "--no-dangling",
        "--no-reflogs",
    ]) {
        Ok(_) => {
            fsck_ok = true;
            baris.push("- integritas objek: git fsck --full lolos".to_string());
        }
        Err(e) => {
            let ringkas: Vec<&str> = e.lines().take(5).collect();
            gagal.push((
                "fsck_failed",
                format!(
                    "integritas objek gagal (git fsck --full): {}",
                    ringkas.join("; ")
                ),
            ));
        }
    }

    // Pointer Git LFS di pohon ujung bundle, cara
    // dan aturan yang sama persis dengan verify
    // biasa (Ran): bundle tidak membawa objek
    // LFS-nya, jadi yang dibuktikan pointer-nya
    // ada di pohon, bukan objeknya tersedia.
    let hasil_lfs = pindai_pointer_lfs(
        &|argumen, stdin| {
            git_bytes_env_force(
                argumen,
                Some(&sementara),
                stdin,
                &[
                    ("GIT_CONFIG_NOSYSTEM", "1"),
                    ("HOME", &sementara_str),
                    ("XDG_CONFIG_HOME", &sementara_str),
                    ("GIT_TERMINAL_PROMPT", "0"),
                ],
            )
        },
        &ujung,
    );
    terapkan_lfs(&hasil_lfs, args.strict, &mut baris, &mut gagal);

    // Entri submodule (gitlink) di pohon ujung
    // bundle, cara dan aturan yang sama persis
    // dengan verify biasa (Omoikane): bundle tidak
    // membawa isi submodule-nya, jadi yang
    // dibuktikan gitlink-nya ada di pohon, bukan
    // isinya tersedia.
    let hasil_submodule = pindai_gitlink_submodule(
        &|argumen, stdin| {
            git_bytes_env_force(
                argumen,
                Some(&sementara),
                stdin,
                &[
                    ("GIT_CONFIG_NOSYSTEM", "1"),
                    ("HOME", &sementara_str),
                    ("XDG_CONFIG_HOME", &sementara_str),
                    ("GIT_TERMINAL_PROMPT", "0"),
                ],
            )
        },
        &ujung,
    );
    terapkan_submodule(&hasil_submodule, args.strict, &mut baris, &mut gagal);

    // Symlink di pohon ujung bundle, cara dan
    // aturan yang sama persis dengan verify biasa
    // (Ran): yang dibuktikan symlink-nya ada di
    // pohon, targetnya tidak diikuti dan tidak
    // diperiksa.
    let hasil_symlink = pindai_symlink(
        &|argumen, stdin| {
            git_bytes_env_force(
                argumen,
                Some(&sementara),
                stdin,
                &[
                    ("GIT_CONFIG_NOSYSTEM", "1"),
                    ("HOME", &sementara_str),
                    ("XDG_CONFIG_HOME", &sementara_str),
                    ("GIT_TERMINAL_PROMPT", "0"),
                ],
            )
        },
        &ujung,
    );
    terapkan_symlink(&hasil_symlink, args.strict, &mut baris, &mut gagal);

    if args.verbose {
        let mut verbose_baris = vec![format!("bundle: {teks}")];
        verbose_baris.extend(verbose_sumber_baris);
        if let Some(n) = depth_trailer {
            verbose_baris.push(format!(
                "depth: {n} (trailer Hiji-Depth, bundle shallow: {output_shallow}; shallow history is not complete history)"
            ));
        }
        verbose_baris.push(format!(
            "merge commit: {}",
            merge_sha.as_deref().unwrap_or("unknown")
        ));
        verbose_baris.push(format!(
            "lfs pointers: {} (invalid: {}, scan complete: {}; LFS objects are not verified)",
            hasil_lfs.pointer.len(),
            hasil_lfs.rusak.len(),
            hasil_lfs.lengkap
        ));
        verbose_baris.push(format!(
            "submodules: {} (scan complete: {}; submodule contents are not verified)",
            hasil_submodule.gitlink.len(),
            hasil_submodule.lengkap
        ));
        verbose_baris.push(format!(
            "symlinks: {} (scan complete: {}; symlink targets are not followed or verified)",
            hasil_symlink.entri.len(),
            hasil_symlink.lengkap
        ));
        if gagal.is_empty() {
            verbose_baris.push(
                "verify checks passed: reference=trailer, history reachable, folders checked, merge commit parents, fsck ok"
                    .to_string(),
            );
        } else {
            let kode: Vec<&str> = gagal.iter().map(|(k, _)| *k).collect();
            verbose_baris.push(format!("verify checks failed: {}", kode.join(", ")));
        }
        cetak_verbose(args, &verbose_baris);
    }

    if args.json {
        let failures: Vec<String> = gagal
            .iter()
            .map(|(kode, pesan)| {
                format!(
                    "{{\"code\":{},\"message\":{}}}",
                    json_str(kode),
                    json_str(pesan)
                )
            })
            .collect();
        let objek = format!(
            "{{\"ok\":{},\"strict\":{},\"depth\":{},\"filter\":{},\"timeout\":{},\"retry\":{},\"ip_version\":null,\"bundle\":{},\"archive\":null,\"archive_sha256\":null,\"stat\":null,\"output\":null,\"ref_format\":\"unknown\",\"reference\":{},\"merge_commit\":{},\"integrity\":{{\"fsck\":{}}},{},{},{},\"sources\":[{}],\"failures\":[{}]}}",
            gagal.is_empty(),
            args.strict,
            depth_json(depth_trailer),
            filter_json(filter_trailer.as_deref()),
            timeout_json(timeout_trailer),
            timeout_json(retry_trailer),
            json_str(&teks),
            if commit_gabung.is_some() {
                json_str("trailer")
            } else {
                "null".to_string()
            },
            merge_sha
                .as_deref()
                .map(json_str)
                .unwrap_or_else(|| "null".to_string()),
            json_str(if fsck_ok { "ok" } else { "fail" }),
            lfs_json(&hasil_lfs),
            submodules_json(&hasil_submodule),
            symlinks_json(&hasil_symlink),
            sumber_json.join(","),
            failures.join(",")
        );
        return if gagal.is_empty() {
            Ok(objek)
        } else {
            Err(objek)
        };
    }
    if gagal.is_empty() {
        if let Some(spec) = &filter_trailer {
            return Ok(format!(
                "verify{} lolos (parsial, filter {spec}, bukan isi utuh), bundle {} terverifikasi sebatas objek yang ada dari {} sumber\n{}",
                if args.strict { " strict" } else { "" },
                teks,
                trailer_sumber.len(),
                baris.join("\n")
            ));
        }
        if output_shallow {
            if let Some(n) = depth_trailer {
                return Ok(format!(
                    "verify{} lolos (dangkal, depth {n}, bukan riwayat utuh), bundle {} terverifikasi sebatas riwayat yang terbawa dari {} sumber\n{}",
                    if args.strict { " strict" } else { "" },
                    teks,
                    trailer_sumber.len(),
                    baris.join("\n")
                ));
            }
        }
        if let Some(kualifikasi) =
            kualifikasi_belum_terverifikasi(&hasil_lfs, &hasil_submodule, &hasil_symlink)
        {
            return Ok(format!(
                "verify{} lolos ({kualifikasi}), bundle {} terverifikasi sebatas riwayat dan folder dari {} sumber\n{}",
                if args.strict { " strict" } else { "" },
                teks,
                trailer_sumber.len(),
                baris.join("\n")
            ));
        }
        Ok(format!(
            "verify{} lolos, bundle {} utuh terhadap {} sumber\n{}",
            if args.strict { " strict" } else { "" },
            teks,
            trailer_sumber.len(),
            baris.join("\n")
        ))
    } else {
        Err(format!(
            "verify{} GAGAL buat bundle {}\n{}\nyang gagal:\n{}",
            if args.strict { " strict" } else { "" },
            teks,
            baris.join("\n"),
            gagal
                .iter()
                .map(|(_, g)| format!("- {g}"))
                .collect::<Vec<_>>()
                .join("\n")
        ))
    }
}

fn bersihkan(output: &Path, dibuat_baru: bool) {
    if dibuat_baru {
        let _ = fs::remove_dir_all(output);
    } else if let Ok(entries) = fs::read_dir(output) {
        for e in entries.flatten() {
            let p = e.path();
            if p.is_dir() {
                let _ = fs::remove_dir_all(&p);
            } else {
                let _ = fs::remove_file(&p);
            }
        }
    }
}

/// Satu baris diagnostik --verbose per sumber:
/// sumber, folder, branch, commit head, dan jumlah
/// commit, format tetap supaya gampang dibaca script
/// dari stderr. Commit/jumlah yang memang tidak
/// diketahui ditulis unknown, sumber kosong empty/0,
/// tidak pernah ditebak.
fn verbose_sumber(
    i: usize,
    repo: &str,
    folder: &str,
    branch: &str,
    commit: &str,
    commits: &str,
) -> String {
    format!(
        "source {}: repo={} folder={} branch={} commit={} commits={}",
        i + 1,
        repo,
        folder,
        branch,
        commit,
        commits
    )
}

/// Cetak diagnostik --verbose ke stderr saja, satu
/// baris berawalan "verbose: " per baris. Stdout
/// manusia dan JSON tidak disentuh sama sekali, dan
/// tanpa --verbose tidak ada yang dicetak, jadi
/// perilaku lama persis. Hanya dipanggil sesudah
/// pekerjaan yang dilaporkan benar-benar selesai
/// (gabung jadi, rencana dry-run, verify selesai
/// diperiksa), tidak pernah buat sukses palsu dan
/// tidak buat kegagalan flag verbose sendiri.
fn cetak_verbose(args: &Args, baris: &[String]) {
    if args.verbose {
        // Label verbose: ikut keputusan warna stderr;
        // isi diagnostik (path/nama/hash) tetap polos
        // dan reset menutup warna sebelum isinya.
        let label = if warna_stderr(args) {
            "\u{1b}[1;36mverbose:\u{1b}[0m"
        } else {
            "verbose:"
        };
        for b in baris {
            eprintln!("{label} {b}");
        }
    }
}

/// Keputusan kemajuan murni: --progress memaksa,
/// --no-progress mematikan, tanpa keduanya cuma
/// kalau stderr terminal dan tidak --quiet (senyap
/// memang berarti tidak ada baris kemajuan bawaan;
/// --progress eksplisit bareng --quiet sudah
/// ditolak invalid_progress_quiet lebih dulu).
fn progress_aktif(progress: bool, no_progress: bool, quiet: bool, stderr_terminal: bool) -> bool {
    if progress {
        true
    } else if no_progress {
        false
    } else {
        stderr_terminal && !quiet
    }
}

/// Satu baris kemajuan teks polos format Mani:
/// tanpa ANSI, tanpa carriage return, label tahap
/// apa adanya.
fn baris_progress(tahap: u32, total: u32, label: &str) -> String {
    format!("hiji: progress {tahap}/{total} {label}")
}

/// Cetak baris kemajuan ke stderr saja kalau
/// keputusannya aktif; stdout manusia/JSON tidak
/// disentuh sama sekali dan tidak ada field
/// progress di JSON. Baris done cuma dicetak
/// pemanggil sesudah pekerjaan benar-benar
/// sukses, jadi gagal tidak pernah ber-done palsu.
fn cetak_progress(args: &Args, tahap: u32, total: u32, label: &str) {
    if progress_aktif(
        args.progress,
        args.no_progress,
        args.quiet,
        std::io::stderr().is_terminal(),
    ) {
        eprintln!("{}", baris_progress(tahap, total, label));
    }
}

/// Keputusan warna murni: always selalu, never tidak
/// pernah, auto cuma kalau tujuannya terminal dan
/// NO_COLOR tidak ada dan TERM bukan dumb.
fn warna_aktif(mode: ModeWarna, terminal: bool, no_color_ada: bool, term_dumb: bool) -> bool {
    match mode {
        ModeWarna::Always => true,
        ModeWarna::Never => false,
        ModeWarna::Auto => terminal && !no_color_ada && !term_dumb,
    }
}

fn warna_stdout(args: &Args) -> bool {
    warna_aktif(
        args.color,
        std::io::stdout().is_terminal(),
        env::var_os("NO_COLOR").is_some(),
        env::var("TERM").map(|t| t == "dumb").unwrap_or(false),
    )
}

fn warna_stderr(args: &Args) -> bool {
    warna_aktif(
        args.color,
        std::io::stderr().is_terminal(),
        env::var_os("NO_COLOR").is_some(),
        env::var("TERM").map(|t| t == "dumb").unwrap_or(false),
    )
}

/// Warnai label status di awal ringkasan manusia
/// stdout saja; JSON (diawali {) dan teks kosong
/// (--quiet) tidak disentuh, data sesudah label
/// tetap polos.
fn warnai_ringkasan(args: &Args, teks: String) -> String {
    if teks.is_empty() || teks.starts_with('{') || !warna_stdout(args) {
        return teks;
    }
    if let Some(sisa) = teks.strip_prefix("beres") {
        return format!("\u{1b}[1;32mberes\u{1b}[0m{sisa}");
    }
    if let Some(sisa) = teks.strip_prefix("Dry run") {
        return format!("\u{1b}[1;33mDry run\u{1b}[0m{sisa}");
    }
    if teks.starts_with("verify") {
        if let Some(pos) = teks.find(" lolos") {
            let akhir = pos + " lolos".len();
            return format!("\u{1b}[1;32m{}\u{1b}[0m{}", &teks[..akhir], &teks[akhir..]);
        }
    }
    teks
}

/// Warnai awalan error manusia di stderr saja; JSON
/// berkode (diawali {), usage, dan version tidak
/// disentuh, kode invalid_... di dalam JSON tetap
/// teks polos, dan data sesudah label tetap polos.
/// Error tanpa label dikenal dapat label error:
/// berwarna di depan pesannya yang utuh.
fn warnai_error(args: &Args, teks: String) -> String {
    if teks.starts_with('{')
        || teks.starts_with("Usage:")
        || teks.starts_with("hiji ")
        || !warna_stderr(args)
    {
        return teks;
    }
    if let Some(sisa) = teks.strip_prefix("waduh") {
        return format!("\u{1b}[1;31mwaduh\u{1b}[0m{sisa}");
    }
    if teks.starts_with("verify") {
        if let Some(pos) = teks.find(" GAGAL") {
            let akhir = pos + " GAGAL".len();
            return format!("\u{1b}[1;31m{}\u{1b}[0m{}", &teks[..akhir], &teks[akhir..]);
        }
    }
    format!("\u{1b}[1;31merror:\u{1b}[0m {teks}")
}

/// Rincian sumber buat --dry-run manusia --verbose:
/// selesaikan branch/head/jumlah commit tiap sumber
/// tanpa menulis apa pun, sejajar resolusi dry-run
/// --json. Rencana manusia sendiri tidak memeriksa
/// sumber, jadi resolusi di sini sebisa-bisanya:
/// sumber yang tidak teresolusi dilaporkan apa
/// adanya (commit=unknown, note=unresolved) dan
/// rencana di stdout serta exit code tetap persis
/// seperti tanpa --verbose. Jumlah commit sumber
/// remote unknown: dry-run tidak fetch.
fn verbose_dry_run(args: &Args, nama: &[String]) -> Vec<String> {
    let mut baris = vec![
        "dry-run plan: nothing will be written".to_string(),
        format!("output: {}", args.output.display()),
    ];
    for (i, src) in args.sources.iter().enumerate() {
        let repo = normalkan_repo(&src.repo);
        if args.log.is_some()
            && repo_kosong(
                &repo,
                ip_version_efektif(args),
                timeout_efektif(args),
                &args.object_format_efektif,
            )
        {
            baris.push(verbose_sumber(
                i,
                &src.repo,
                &nama[i],
                &branch_kosong(&repo, &src.branch),
                "empty",
                "0",
            ));
            continue;
        }
        let teresolusi = tentukan_branch(
            &repo,
            &src.branch,
            &format!("{}", i + 1),
            timeout_efektif(args),
            ip_version_efektif(args),
            &args.object_format_efektif,
        )
        .ok()
        .and_then(|branch| {
            let commit = head_sumber(
                &repo,
                &branch,
                ip_version_efektif(args),
                timeout_efektif(args),
                &args.object_format_efektif,
            )
            .ok()??;
                let commits = if Path::new(&repo).is_dir() {
                    git(&["rev-list", "--count", &commit], Some(Path::new(&repo)))
                        .ok()
                        .and_then(|v| v.parse::<u64>().ok())
                        .map(|n| n.to_string())
                        .unwrap_or_else(|| "unknown".to_string())
                } else {
                    "unknown".to_string()
                };
                Some((branch, commit, commits))
            });
        match teresolusi {
            Some((branch, commit, commits)) => {
                baris.push(verbose_sumber(i, &src.repo, &nama[i], &branch, &commit, &commits))
            }
            None => baris.push(format!(
                "{} note=unresolved",
                verbose_sumber(
                    i,
                    &src.repo,
                    &nama[i],
                    src.branch.as_deref().unwrap_or("unknown"),
                    "unknown",
                    "unknown",
                )
            )),
        }
    }
    if let Some(n) = depth_efektif(args) {
        baris.push(format!(
            "depth: {n} (remote sources only, local sources fetched in full; planned result is shallow, not complete history)"
        ));
    }
    if args.jobs.is_some() {
        baris.push(format!(
            "jobs: {} (sources would be fetched at most {} at a time, merged in input order; dry-run fetches nothing)",
            jobs_efektif(args),
            jobs_efektif(args)
        ));
    }
    baris.push("merge commit: not created (dry-run, nothing written)".to_string());
    baris
}

/// Ringkasan sukses manusia: dengan --quiet jadi
/// string kosong (main tidak mencetak apa pun,
/// stdout benar-benar 0 byte), tanpa flag teksnya
/// persis lama. Error tidak lewat sini.
fn senyap(args: &Args, teks: String) -> String {
    if !args.quiet {
        return teks;
    }
    if !args.stat {
        return String::new();
    }
    // --quiet + --stat (Ares): ringkasan manusia
    // ditekan, baris stat yang diminta eksplisit
    // tetap tampil.
    teks.lines()
        .filter(|b| {
            let t = b.trim_start();
            t.starts_with("- stat:") || t.starts_with("stat:")
        })
        .map(|b| b.trim_start().trim_start_matches("- ").to_string())
        .collect::<Vec<_>>()
        .join("\n")
}

fn real_main() -> Result<String, String> {
    let mut args = parse_args()?;
    // Pewarnaan terpusat di titik keluar: ringkasan
    // manusia stdout dan error manusia stderr saja,
    // JSON/usage/version persis lama. Verbose sudah
    // dicetak di dalam dengan keputusan stderr yang
    // sama. Tanpa warna teksnya tidak berubah sama
    // sekali.
    match real_main_dalam(&mut args) {
        Ok(teks) => Ok(warnai_ringkasan(&args, teks)),
        Err(teks) => Err(warnai_error(&args, teks)),
    }
}

fn real_main_dalam(args: &mut Args) -> Result<String, String> {

    // Presedensi bentuk/nilai --color/--quiet/
    // --verbose/--progress/--no-progress (kontrak
    // kepala Aegir): error bentuk
    // dilaporkan menurut token malformed pertama,
    // pengulangan --color malformed pada kemunculan
    // keduanya, dan konflik baru sesudah bentuk
    // beres. Semuanya sebelum memeriksa apa pun,
    // output dan sumber belum disentuh, dan
    // kegagalan flag ini sendiri tidak mengeluarkan
    // diagnostik verbose dan tanpa baris kemajuan.
    // Bareng --json kegagalan awal tetap satu objek
    // JSON berkode di stdout tanpa field
    // color/quiet/verbose/progress, stderr kosong,
    // kemajuan belum mulai; tanpa --json error
    // manusia di stderr.
    let bentuk_salah = args.bentuk_salah_pertama.or_else(|| {
        // Cadangan kalau ada penanda dobel/nilai yang
        // lolos pencatatan urutan token.
        if args.color_nilai_salah {
            Some("color_nilai")
        } else if args.color_dobel {
            Some("color_dobel")
        } else if args.verbose_dobel {
            Some("verbose_dobel")
        } else if args.verbose_nilai {
            Some("verbose_nilai")
        } else if args.quiet_dobel {
            Some("quiet_dobel")
        } else if args.quiet_nilai {
            Some("quiet_nilai")
        } else if args.progress_keduanya {
            Some("progress_keduanya")
        } else if args.progress_dobel {
            Some("progress_dobel")
        } else if args.progress_nilai {
            Some("progress_nilai")
        } else if args.no_progress_dobel {
            Some("no_progress_dobel")
        } else if args.no_progress_nilai {
            Some("no_progress_nilai")
        } else {
            None
        }
    });
    if let Some(jenis) = bentuk_salah {
        let (kode, pesan) = match jenis {
            "color_nilai" => (
                "invalid_color",
                "waduh, --color nilainya cuma always, auto, atau never, pakai --color=<always|auto|never> atau --color saja buat always".to_string(),
            ),
            "color_dobel" => (
                "invalid_color",
                "waduh, --color cuma boleh disebut sekali".to_string(),
            ),
            "verbose_dobel" => (
                "invalid_verbose",
                "waduh, --verbose/-v cuma boleh disebut sekali".to_string(),
            ),
            "verbose_nilai" => (
                "invalid_verbose",
                "waduh, --verbose/-v tanpa nilai, pakai --verbose atau -v saja".to_string(),
            ),
            "quiet_dobel" => (
                "invalid_quiet",
                "waduh, --quiet/-q cuma boleh disebut sekali".to_string(),
            ),
            "progress_nilai" => (
                "invalid_progress",
                "waduh, --progress tanpa nilai, pakai --progress saja".to_string(),
            ),
            "progress_dobel" => (
                "invalid_progress",
                "waduh, --progress cuma boleh disebut sekali".to_string(),
            ),
            "no_progress_nilai" => (
                "invalid_progress",
                "waduh, --no-progress tanpa nilai, pakai --no-progress saja".to_string(),
            ),
            "no_progress_dobel" => (
                "invalid_progress",
                "waduh, --no-progress cuma boleh disebut sekali".to_string(),
            ),
            "progress_keduanya" => (
                "invalid_progress",
                "waduh, --progress dan --no-progress tidak bisa bareng; pilih satu".to_string(),
            ),
            _ => (
                "invalid_quiet",
                "waduh, --quiet/-q tanpa nilai, pakai --quiet atau -q saja".to_string(),
            ),
        };
        return Err(gagal_awal(&*args, kode, pesan));
    }

    // Konflik sesudah bentuk: --verbose bareng
    // --quiet/-q (termasuk -vq/-qv) ditolak
    // invalid_verbose_quiet, lalu --progress bareng
    // --quiet/-q ditolak invalid_progress_quiet
    // (--no-progress bareng --quiet sah), lalu
    // --quiet bareng --json ditolak
    // invalid_quiet_json supaya skema JSON tidak
    // berubah. --color tidak berkonflik dengan
    // apa pun: sah bareng
    // --quiet/--verbose/--verify/--dry-run/--json,
    // dan --progress/--no-progress sah bareng
    // --json/--verbose/--color/--verify/--dry-run.
    if args.verbose && args.quiet {
        return Err(gagal_awal(
            &*args,
            "invalid_verbose_quiet",
            "waduh, --verbose/-v tidak bisa bareng --quiet/-q; pilih rincian di stderr atau senyap".to_string(),
        ));
    }
    if args.progress && args.quiet {
        return Err(gagal_awal(
            &*args,
            "invalid_progress_quiet",
            "waduh, --progress tidak bisa bareng --quiet/-q; pilih kemajuan di stderr atau senyap, atau pakai --no-progress bareng --quiet".to_string(),
        ));
    }
    if args.quiet && args.json {
        return Err(gagal_awal(
            &*args,
            "invalid_quiet_json",
            "waduh, --quiet/-q tidak bisa bareng --json; pilih senyap manusia atau satu objek JSON".to_string(),
        ));
    }

    // --from cuma buat gabung/dry-run (sejak
    // 0.75.0): bareng --verify, berulang, nilai
    // hilang, bareng --nama/--branch, bentuk salah
    // (repo posisi atau tanpa --output), dan hasil
    // pindai gagal (folder tidak ada/bukan folder/
    // kurang dari dua repo) ditolak invalid_from,
    // repo sama dua kali duplicate_source, dan
    // output sama dengan atau di dalam folder
    // sumber output_inside_source, semuanya sebelum
    // memeriksa atau menulis apa pun. Verify hasil
    // --from tanpa flag ini, sebut repo-nya seperti
    // biasa.
    if args.from.is_some() || args.from_dobel || args.from_hilang {
        if args.verify {
            return Err(gagal_awal(
                &*args,
                "invalid_from",
                "waduh, --from cuma buat gabung atau --dry-run, bukan --verify; verify hasil --from sebut repo-nya satu-satu tanpa --from".to_string(),
            ));
        }
        if args.from_dobel {
            return Err(gagal_awal(
                &*args,
                "invalid_from",
                "waduh, --from cuma boleh disebut sekali".to_string(),
            ));
        }
        if args.from_hilang {
            return Err(gagal_awal(
                &*args,
                "invalid_from",
                "waduh, --from butuh nama folder sumber, mis. hiji --output merged --from repos".to_string(),
            ));
        }
        if args.nama_branch_disebut {
            return Err(gagal_awal(
                &*args,
                "invalid_from",
                "waduh, --nama/--branch tidak bisa bareng --from; nama folder hasil dari nama repo dan tiap sumber memakai branch utamanya sendiri, atau sebut repo-nya satu-satu tanpa --from buat nama/branch kustom".to_string(),
            ));
        }
        if let Some(pesan) = &args.from_salah_bentuk {
            return Err(gagal_awal(&*args, "invalid_from", pesan.clone()));
        }
        if let Some((kode, pesan)) = &args.from_gagal {
            return Err(gagal_awal(&*args, kode, pesan.clone()));
        }
        if let (Some(folder), Some(folder_abs)) = (&args.from, &args.from_abs) {
            if args.output_abs == *folder_abs || args.output_abs.starts_with(folder_abs) {
                return Err(gagal_awal(
                    &*args,
                    "output_inside_source",
                    format!(
                        "waduh, folder output {} sama dengan atau di dalam folder sumber --from '{folder}', pilih folder output di luar folder sumber, tidak ada yang kuubah",
                        args.output.display()
                    ),
                ));
            }
        }
    }

    // --edit cuma buat gabung/dry-run; bareng
    // --verify, bareng --message-file, berulang, dan
    // bentuk bernilai --edit=<apa pun>/-e<apa pun>
    // semuanya ditolak invalid_edit sebelum
    // memeriksa apa pun, output dan sumber belum
    // disentuh sama sekali. Blok ini paling awal
    // supaya gabungan --verify/--message-file +
    // --edit selalu berkode invalid_edit. Berulang
    // ditolak mengikuti preseden flag Hiji lain,
    // bukan idempoten usul Hephaestus: editor cukup
    // dibuka sekali, sebut flagnya sekali. Bareng
    // --message boleh: editor membuka isi --message
    // sebagai draf. Verify hasil edit tanpa flag
    // ini jalan seperti biasa.
    if args.edit || args.edit_dobel || args.edit_nilai {
        if args.verify {
            return Err(gagal_awal(
                &args,
                "invalid_edit",
                "waduh, --edit cuma buat gabung atau --dry-run, bukan --verify; verify hasil edit tanpa --edit saja".to_string(),
            ));
        }
        if args.edit_dobel {
            return Err(gagal_awal(
                &args,
                "invalid_edit",
                "waduh, --edit cuma boleh disebut sekali, editor dibuka sekali saja".to_string(),
            ));
        }
        if args.edit_nilai {
            return Err(gagal_awal(
                &args,
                "invalid_edit",
                "waduh, --edit tanpa nilai, pakai --edit atau -e saja".to_string(),
            ));
        }
        if args.message_file.is_some() {
            return Err(gagal_awal(
                &args,
                "invalid_edit",
                "waduh, --edit tidak bisa bareng --message-file; pakai --message sebagai draf yang dibuka editor, atau --edit saja buat pesan bawaan".to_string(),
            ));
        }
    }

    // --allow-empty-message cuma buat gabung/dry-run;
    // bareng --verify, berulang, dan bentuk bernilai
    // --allow-empty-message=<apa pun> semuanya ditolak
    // invalid_allow_empty_message sebelum memeriksa
    // apa pun, output dan sumber belum disentuh sama
    // sekali (kontrak kepala Aegir). Blok ini paling
    // awal supaya gabungan --verify +
    // --allow-empty-message selalu berkode
    // invalid_allow_empty_message. Verify hasil
    // berpesan kosong tanpa flag ini jalan seperti
    // biasa di verifikasi(): yang dibaca trailer,
    // folder, merge, dan fsck, bukan kekosongan pesan.
    if args.allow_empty_message
        || args.allow_empty_message_dobel
        || args.allow_empty_message_nilai
    {
        if args.verify {
            return Err(gagal_awal(
                &args,
                "invalid_allow_empty_message",
                "waduh, --allow-empty-message cuma buat gabung atau --dry-run, bukan --verify; verify hasil berpesan kosong tanpa --allow-empty-message saja".to_string(),
            ));
        }
        if args.allow_empty_message_dobel {
            return Err(gagal_awal(
                &args,
                "invalid_allow_empty_message",
                "waduh, --allow-empty-message cuma boleh disebut sekali".to_string(),
            ));
        }
        if args.allow_empty_message_nilai {
            return Err(gagal_awal(
                &args,
                "invalid_allow_empty_message",
                "waduh, --allow-empty-message tanpa nilai, pakai --allow-empty-message saja".to_string(),
            ));
        }
    }

    // --depth cuma buat gabung/dry-run; bareng
    // --verify, berulang, nilai hilang, nilai bukan
    // bilangan bulat positif (bukan angka, nol,
    // negatif, pecahan, meluap), dan bareng
    // --unshallow semuanya ditolak invalid_depth
    // sebelum memeriksa apa pun, output dan sumber
    // belum disentuh sama sekali (Ran/Gna/Bestla).
    // Hiji tidak punya flag --unshallow: tokennya
    // ditolak kode yang sama dengan pesan jelas,
    // sendiri maupun bareng --depth yang maksudnya
    // bertentangan. Nilai dinormalkan jadi desimal
    // persis supaya JSON integer, fetch, trailer,
    // dan ringkasan memakai angka yang sama.
    // Verify hasil --depth tanpa flag ini jalan
    // seperti biasa dan membaca trailer
    // Hiji-Depth buat laporan dangkalnya.
    if args.depth.is_some() || args.depth_dobel || args.depth_hilang || args.unshallow {
        if args.verify && (args.depth.is_some() || args.depth_dobel || args.depth_hilang) {
            return Err(gagal_awal(
                &args,
                "invalid_depth",
                "waduh, --depth cuma buat gabung atau --dry-run, bukan --verify; verify hasil --depth tanpa --depth saja, verify membaca trailer Hiji-Depth dan melaporkan dangkal apa adanya".to_string(),
            ));
        }
        if args.depth_dobel {
            return Err(gagal_awal(
                &args,
                "invalid_depth",
                "waduh, --depth cuma boleh disebut sekali".to_string(),
            ));
        }
        if args.depth_hilang {
            return Err(gagal_awal(
                &args,
                "invalid_depth",
                "waduh, --depth butuh bilangan bulat positif, mis. --depth 50 buat 50 tingkat riwayat terbaru sumber remote".to_string(),
            ));
        }
        if args.unshallow && args.depth.is_some() {
            return Err(gagal_awal(
                &args,
                "invalid_depth",
                "waduh, --depth tidak bisa bareng --unshallow: hiji tidak punya flag --unshallow, dan membatasi kedalaman bertentangan dengan mengambil riwayat penuh; pakai --depth <n> buat dangkal, atau tanpa --depth buat riwayat penuh".to_string(),
            ));
        }
        if args.unshallow {
            return Err(gagal_awal(
                &args,
                "invalid_depth",
                "waduh, hiji tidak punya flag --unshallow; sumber shallow ambil penuh dulu di repo sumbernya (git fetch --unshallow di sana), lalu gabung tanpa --depth".to_string(),
            ));
        }
        if let Some(teks) = &args.depth {
            match validasi_depth(teks) {
                Ok(n) => args.depth = Some(n.to_string()),
                Err(e) => return Err(gagal_awal(&*args, "invalid_depth", e)),
            }
        }
    }

    // --filter cuma buat gabung/dry-run; bareng
    // --verify, berulang, nilai hilang, dan spec
    // di luar daftar putih ditolak invalid_filter
    // sebelum memeriksa apa pun (Artemis/Mani).
    // Spec dinormalkan supaya JSON, fetch,
    // trailer, dan ringkasan memakai teks sama.
    if args.filter.is_some() || args.filter_dobel || args.filter_hilang {
        if args.verify {
            return Err(gagal_awal(
                &args,
                "invalid_filter",
                "waduh, --filter cuma buat gabung atau --dry-run, bukan --verify; verify hasil --filter tanpa --filter saja, verify membaca trailer Hiji-Filter dan melaporkan parsial apa adanya".to_string(),
            ));
        }
        if args.filter_dobel {
            return Err(gagal_awal(
                &args,
                "invalid_filter",
                "waduh, --filter cuma boleh disebut sekali".to_string(),
            ));
        }
        if args.filter_hilang {
            return Err(gagal_awal(
                &args,
                "invalid_filter",
                "waduh, --filter butuh spec blob:none, tree:0, atau blob:limit=<ukuran>, mis. --filter=blob:none".to_string(),
            ));
        }
        if let Some(teks) = &args.filter {
            match validasi_filter(teks) {
                Ok(spec) => args.filter = Some(spec),
                Err(e) => return Err(gagal_awal(&*args, "invalid_filter", e)),
            }
        }
    }

    // --jobs cuma buat gabung/dry-run; bareng
    // --verify, berulang, nilai hilang, dan nilai
    // di luar bilangan bulat 1..=16 (bukan angka,
    // nol, negatif, pecahan, di atas 16) semuanya
    // ditolak invalid_jobs sebelum memeriksa apa
    // pun, output dan sumber belum disentuh sama
    // sekali, mengikuti preseden --depth persis.
    // Nilai dinormalkan jadi desimal persis supaya
    // JSON integer, pengambilan paralel, dan
    // ringkasan memakai angka yang sama. Tanpa
    // flag jobs efektif 1, perilaku lama persis.
    // Verify hasil --jobs tanpa flag ini jalan
    // seperti biasa: hasilnya identik --jobs 1.
    if args.jobs.is_some() || args.jobs_dobel || args.jobs_hilang {
        if args.verify {
            return Err(gagal_awal(
                &args,
                "invalid_jobs",
                "waduh, --jobs cuma buat gabung atau --dry-run, bukan --verify; verify hasil --jobs tanpa --jobs saja, hasilnya sama dengan --jobs 1".to_string(),
            ));
        }
        if args.jobs_dobel {
            return Err(gagal_awal(
                &args,
                "invalid_jobs",
                "waduh, --jobs cuma boleh disebut sekali".to_string(),
            ));
        }
        if args.jobs_hilang {
            return Err(gagal_awal(
                &args,
                "invalid_jobs",
                "waduh, --jobs butuh bilangan bulat 1 sampai 16, mis. --jobs 4 buat mengambil maks 4 sumber bersamaan".to_string(),
            ));
        }
        if let Some(teks) = &args.jobs {
            match validasi_jobs(teks) {
                Ok(n) => args.jobs = Some(n.to_string()),
                Err(e) => return Err(gagal_awal(&*args, "invalid_jobs", e)),
            }
        }
    }

    // --timeout cuma buat gabung/dry-run; bareng
    // --verify, berulang, nilai hilang, dan nilai
    // di luar detik 1..=86400 ditolak
    // invalid_timeout sebelum memeriksa apa pun
    // (Mazu/Jord), preseden --jobs persis.
    if args.timeout.is_some() || args.timeout_dobel || args.timeout_hilang {
        if args.verify {
            return Err(gagal_awal(
                &args,
                "invalid_timeout",
                "waduh, --timeout cuma buat gabung atau --dry-run, bukan --verify; verify hasil --timeout tanpa --timeout saja".to_string(),
            ));
        }
        if args.timeout_dobel {
            return Err(gagal_awal(
                &args,
                "invalid_timeout",
                "waduh, --timeout cuma boleh disebut sekali".to_string(),
            ));
        }
        if args.timeout_hilang {
            return Err(gagal_awal(
                &args,
                "invalid_timeout",
                "waduh, --timeout butuh detik bilangan bulat 1 sampai 86400, mis. --timeout 30".to_string(),
            ));
        }
        if let Some(teks) = &args.timeout {
            match validasi_timeout(teks) {
                Ok(n) => args.timeout = Some(n.to_string()),
                Err(e) => return Err(gagal_awal(&*args, "invalid_timeout", e)),
            }
        }
    }

    // --retry cuma buat gabung/dry-run; bareng
    // --verify, berulang, nilai hilang, dan nilai
    // di luar 0..=5 ditolak invalid_retry sebelum
    // memeriksa apa pun (Apollo/Nuwa).
    if args.retry.is_some() || args.retry_dobel || args.retry_hilang {
        if args.verify {
            return Err(gagal_awal(
                &args,
                "invalid_retry",
                "waduh, --retry cuma buat gabung atau --dry-run, bukan --verify; verify hasil --retry tanpa --retry saja".to_string(),
            ));
        }
        if args.retry_dobel {
            return Err(gagal_awal(
                &args,
                "invalid_retry",
                "waduh, --retry cuma boleh disebut sekali".to_string(),
            ));
        }
        if args.retry_hilang {
            return Err(gagal_awal(
                &args,
                "invalid_retry",
                "waduh, --retry butuh bilangan bulat 0 sampai 5, mis. --retry 2".to_string(),
            ));
        }
        if let Some(teks) = &args.retry {
            match validasi_retry(teks) {
                Ok(n) => args.retry = Some(n.to_string()),
                Err(e) => return Err(gagal_awal(&*args, "invalid_retry", e)),
            }
        }
    }

    // --ipv4/--ipv6 cuma buat gabung/dry-run;
    // bareng --verify, bentuk bernilai atau
    // gabungan pendek rusak, pengulangan
    // termasuk alias sama, dan kedua keluarga
    // bareng semuanya ditolak
    // invalid_ip_version sebelum memeriksa
    // apa pun (Poseidon/Jord/Sekhmet).
    if args.ip_version.is_some() || args.ip_version_dobel || args.ip_version_nilai {
        if args.verify {
            return Err(gagal_awal(
                &args,
                "invalid_ip_version",
                "waduh, --ipv4/--ipv6 cuma buat gabung atau --dry-run, bukan --verify; verify hasil --ipv4/--ipv6 tanpa flag itu saja".to_string(),
            ));
        }
        if args.ip_version_nilai {
            return Err(gagal_awal(
                &args,
                "invalid_ip_version",
                "waduh, --ipv4/--ipv6 tanpa nilai, bentuknya persis --ipv4, -4, --ipv6, atau -6".to_string(),
            ));
        }
        if args.ip_version_dobel {
            return Err(gagal_awal(
                &args,
                "invalid_ip_version",
                "waduh, --ipv4/--ipv6 cuma boleh disebut sekali total, pengulangan termasuk alias sama dan kedua keluarga bareng tidak boleh".to_string(),
            ));
        }
    }

    // --stat buat gabung, --dry-run (rencana),
    // dan --verify folder (run 29 Des 19.01,
    // satu jalan CI). Berulang dan bentuk
    // bernilai ditolak invalid_stat sebelum
    // memeriksa apa pun (Ares/Tefnut/Ran);
    // --verify --stat --dry-run ditolak
    // invalid_verify_dry_run (Ran: dry-run
    // mensimulasikan gabungan baru, verify+stat
    // membaca hasil yang sudah ada).
    // --verify --archive tetap invalid_archive
    // dan --verify --bundle --stat tetap
    // invalid_bundle di bloknya masing-masing.
    if args.stat || args.stat_dobel || args.stat_nilai {
        if args.stat_dobel {
            return Err(gagal_awal(
                &args,
                "invalid_stat",
                "waduh, --stat cuma boleh disebut sekali".to_string(),
            ));
        }
        if args.stat_nilai {
            return Err(gagal_awal(
                &args,
                "invalid_stat",
                "waduh, --stat tanpa nilai, tulis --stat saja".to_string(),
            ));
        }
        if args.verify && args.dry_run {
            return Err(gagal_awal(
                &args,
                "invalid_verify_dry_run",
                "waduh, --verify --stat tidak bisa bareng --dry-run: verify membaca hasil gabungan yang sudah ada, dry-run mensimulasikan gabungan baru; pakai hiji --verify --stat <output> <repo...> buat bukti + ringkasan, atau --dry-run --stat buat rencana gabungan".to_string(),
            ));
        }
    }

    // --archive-sha256 cuma pendamping --archive
    // (sejak 0.74.0): tanpa --archive, berulang,
    // bentuk bernilai, dan bareng --verify
    // semuanya ditolak invalid_archive_sha256
    // sebelum memeriksa/menulis apa pun, supaya
    // tidak ada pendamping yatim tanpa arsip run
    // ini. Blok ini sebelum blok --archive supaya
    // gabungan --verify + --archive-sha256 selalu
    // berkode invalid_archive_sha256. Tujuan
    // pendamping divalidasi di blok --archive
    // sesudah tujuan arsipnya sendiri sah.
    if args.archive_sha256 || args.archive_sha256_dobel || args.archive_sha256_nilai {
        if args.archive_sha256_dobel {
            return Err(gagal_awal(
                &args,
                "invalid_archive_sha256",
                "waduh, --archive-sha256 cuma boleh disebut sekali".to_string(),
            ));
        }
        if args.archive_sha256_nilai {
            return Err(gagal_awal(
                &args,
                "invalid_archive_sha256",
                "waduh, --archive-sha256 tanpa nilai, tulis --archive-sha256 saja bareng --archive".to_string(),
            ));
        }
        if args.verify {
            return Err(gagal_awal(
                &args,
                "invalid_archive_sha256",
                "waduh, --archive-sha256 cuma buat gabung atau --dry-run bareng --archive, bukan --verify; verify hasil gabungan tanpa --archive-sha256 saja, pendamping tidak diverifikasi hiji".to_string(),
            ));
        }
        if args.archive.is_none() {
            return Err(gagal_awal(
                &args,
                "invalid_archive_sha256",
                "waduh, --archive-sha256 cuma boleh bareng --archive <berkas arsip>, pendampingnya ditulis di samping arsip yang dibuat run ini".to_string(),
            ));
        }
    }

    // --archive cuma buat gabung/dry-run; bareng
    // --verify, berulang, nilai hilang, prefix
    // sendiri/berulang/nilai hilang/prefix tidak
    // sah, dan tujuan tidak sah semuanya ditolak
    // invalid_archive sebelum memeriksa/menulis
    // apa pun (Hephaestus/Artemis/Ran/Nuwa).
    // Prefix kustom dinormalkan di sini (berakhir
    // satu '/', kosong tetap kosong) supaya
    // rencana dry-run, ringkasan, dan git archive
    // memakai awalan final yang sama persis.
    // Blok ini sebelum blok --bundle supaya
    // tujuan arsip yang sama dengan tujuan bundle
    // berkode invalid_archive. Verify hasil
    // ber-arsip tanpa flag ini jalan seperti
    // biasa; arsipnya sendiri tidak diverifikasi.
    if args.archive.is_some()
        || args.archive_dobel
        || args.archive_hilang
        || args.archive_prefix.is_some()
        || args.archive_prefix_dobel
        || args.archive_prefix_hilang
    {
        if args.verify {
            return Err(gagal_awal(
                &args,
                "invalid_archive",
                "waduh, --archive cuma buat gabung atau --dry-run, bukan --verify; verify hasil gabungan tanpa --archive saja, arsip tidak diverifikasi hiji".to_string(),
            ));
        }
        if args.archive_dobel {
            return Err(gagal_awal(
                &args,
                "invalid_archive",
                "waduh, --archive cuma boleh disebut sekali".to_string(),
            ));
        }
        if args.archive_hilang {
            return Err(gagal_awal(
                &args,
                "invalid_archive",
                "waduh, --archive butuh path berkas .tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, atau .tbz, mis. --archive hasil.tar.lrz".to_string(),
            ));
        }
        if args.archive_prefix_dobel {
            return Err(gagal_awal(
                &args,
                "invalid_archive",
                "waduh, --archive-prefix cuma boleh disebut sekali".to_string(),
            ));
        }
        if args.archive_prefix_hilang {
            return Err(gagal_awal(
                &args,
                "invalid_archive",
                "waduh, --archive-prefix butuh awalan folder, mis. --archive-prefix rilis/v1, atau --archive-prefix= buat tanpa awalan".to_string(),
            ));
        }
        if args.archive.is_none() {
            return Err(gagal_awal(
                &args,
                "invalid_archive",
                "waduh, --archive-prefix cuma boleh bareng --archive <berkas.tar|berkas.tar.gz|berkas.tgz|berkas.zip|berkas.tar.xz|berkas.tar.zst|berkas.tar.bz2|berkas.tar.lz4|berkas.tar.br|berkas.tar.lzma|berkas.tar.7z|berkas.tar.zpaq|berkas.tar.rz|berkas.tar.lzo|berkas.tar.lz|berkas.tar.lrz|berkas.txz|berkas.tbz2|berkas.tzst|berkas.tlz|berkas.tbz>".to_string(),
            ));
        }
        if let Some(prefix) = &args.archive_prefix {
            match validasi_archive_prefix(prefix) {
                Ok(normal) => args.archive_prefix = Some(normal),
                Err(e) => return Err(gagal_awal(&*args, "invalid_archive", e)),
            }
        }
        if let Err(e) = validasi_archive(&args) {
            return Err(gagal_awal(&*args, "invalid_archive", e));
        }
        if args.archive_sha256 {
            if let Err(e) = validasi_archive_sha256(&args) {
                return Err(gagal_awal(&*args, "invalid_archive_sha256", e));
            }
        }
        // Dry-run .tar.7z/.tar.zpaq/.tar.rz/.tar.lzo/.tar.lz tetap
        // memvalidasi ketersediaan format git/alat
        // (Sol run 30 Des 04.01, run 05.01, run
        // 06.01, run 07.01, run 08.01): tanpa
        // format git tar.7z/tar.zpaq/tar.rz/
        // tar.lzo/tar.lz/tar.lrz dan tanpa
        // 7zz/7z/7za/zpaq/rzip/lzop/lzip/lrzip di PATH hasilnya
        // archive_format_unsupported, bukan
        // pura-pura berhasil; berkas arsip dan
        // output tetap tidak dibuat.
        if args.dry_run {
            if let Some(format_dry) = args.archive.as_deref().and_then(format_archive) {
                let pesan_dry = match format_dry {
                    "tar.7z" => Some(PESAN_TAR7Z_TIDAK_DIDUKUNG),
                    "tar.zpaq" => Some(PESAN_TARZPAQ_TIDAK_DIDUKUNG),
                    "tar.rz" => Some(PESAN_TARRZ_TIDAK_DIDUKUNG),
                    "tar.lzo" => Some(PESAN_TARLZO_TIDAK_DIDUKUNG),
                    "tar.lz" => Some(PESAN_TARLZ_TIDAK_DIDUKUNG),
                    "tar.lrz" => Some(PESAN_TARLRZ_TIDAK_DIDUKUNG),
                    _ => None,
                };
                if let Some(pesan_dry) = pesan_dry {
                    let alat_ada = kandidat_kompresor_archive(format_dry)
                        .iter()
                        .any(|(alat, _)| kompresor_tersedia(alat));
                    let git_punya = Command::new("git")
                        .args(["archive", "--list"])
                        .output()
                        .map(|daftar| {
                            daftar.status.success()
                                && String::from_utf8_lossy(&daftar.stdout)
                                    .lines()
                                    .any(|b| b.trim() == format_dry)
                        })
                        .unwrap_or(false);
                    if !alat_ada && !git_punya {
                        return Err(gagal_awal(
                            &*args,
                            "archive_format_unsupported",
                            pesan_dry.to_string(),
                        ));
                    }
                }
            }
        }
    }

    // --bundle buat gabung/dry-run menulis
    // berkas baru; bareng --verify tanpa
    // argumen posisi/output memeriksa berkas
    // bundle yang sudah ada langsung (run
    // 29 Des 00.01). Berulang, nilai hilang,
    // salah bentuk, dan tujuan gabung tidak
    // sah ditolak invalid_bundle sebelum
    // memeriksa/menulis apa pun (Kratos/Ran).
    // Flag gabung lain bareng --verify sudah
    // ditolak bloknya masing-masing berkode
    // sendiri; yang tersisa di sini --dry-run
    // dan --nama/--branch yang memang tidak
    // punya kode penolakan verify sendiri.
    if args.bundle.is_some() || args.bundle_dobel || args.bundle_hilang {
        if args.bundle_dobel {
            return Err(gagal_awal(
                &args,
                "invalid_bundle",
                "waduh, --bundle cuma boleh disebut sekali".to_string(),
            ));
        }
        if args.bundle_hilang {
            return Err(gagal_awal(
                &args,
                "invalid_bundle",
                "waduh, --bundle butuh path berkas bundle, mis. --bundle hasil.bundle".to_string(),
            ));
        }
        if args.verify {
            if args.bundle_verify_salah_bentuk {
                return Err(gagal_awal(
                    &args,
                    "invalid_bundle",
                    "waduh, verify bundle bentuknya: hiji --verify --bundle <berkas>, tanpa argumen posisi sumber/output dan tanpa --output; verify folder bentuknya hiji --verify <output> <repo-1> <repo-2> [...] tanpa --bundle".to_string(),
                ));
            }
            if args.dry_run {
                return Err(gagal_awal(
                    &args,
                    "invalid_bundle",
                    "waduh, --dry-run tidak bisa bareng --verify --bundle; verify bundle langsung saja, tidak ada yang ditulis".to_string(),
                ));
            }
            if args.stat {
                return Err(gagal_awal(
                    &args,
                    "invalid_bundle",
                    "waduh, --stat tidak bisa bareng --verify --bundle; verify bundle tanpa --stat saja, atau verify folder hasil gabungannya dengan hiji --verify --stat <output> <repo...> buat bukti + ringkasan pohon".to_string(),
                ));
            }
            if args.nama_branch_disebut {
                return Err(gagal_awal(
                    &args,
                    "invalid_bundle",
                    "waduh, --nama/--branch tidak dipakai di verify bundle; folder dan branch sumber dibaca dari trailer Hiji-Source di dalam bundle".to_string(),
                ));
            }
            let teks = args.bundle.as_deref().unwrap_or_default();
            if teks.trim().is_empty() || teks.chars().any(|c| c.is_control()) {
                return Err(gagal_awal(
                    &args,
                    "invalid_bundle",
                    "waduh, --bundle butuh path berkas bundle, mis. --bundle hasil.bundle".to_string(),
                ));
            }
        } else if let Err(e) = validasi_bundle(&args) {
            return Err(gagal_awal(&*args, "invalid_bundle", e));
        }
    }

    // --reflog-message cuma buat gabung/dry-run;
    // bareng --verify (satu kode saja,
    // invalid_reflog_message, pesan menyebut
    // verify), berulang, nilai diawali strip lewat
    // bentuk spasi, dan isi tidak sah semuanya
    // ditolak invalid_reflog_message sebelum
    // memeriksa apa pun, output dan sumber belum
    // disentuh sama sekali (kontrak kepala
    // Aegir/Ra). Blok ini sebelum blok --note
    // supaya gabungan --verify + --reflog-message
    // selalu berkode invalid_reflog_message. Nilai
    // terpangkas disimpan balik supaya JSON,
    // rencana dry-run, ringkasan, dan reflog
    // memakai teks yang sama persis. Verify hasil
    // ber-reflog-message tanpa flag ini jalan
    // seperti biasa dan tidak memeriksa reflog.
    if args.reflog_message.is_some()
        || args.reflog_message_dobel
        || args.reflog_message_strip_spasi
    {
        if args.verify {
            return Err(gagal_awal(
                &args,
                "invalid_reflog_message",
                "waduh, --reflog-message cuma buat gabung atau --dry-run, bukan --verify; verify hasil ber-reflog-message tanpa --reflog-message saja, --verify tidak memeriksa reflog".to_string(),
            ));
        }
        if args.reflog_message_dobel {
            return Err(gagal_awal(
                &args,
                "invalid_reflog_message",
                "waduh, --reflog-message cuma boleh disebut sekali".to_string(),
            ));
        }
        if args.reflog_message_strip_spasi {
            return Err(gagal_awal(
                &args,
                "invalid_reflog_message",
                "waduh, nilai --reflog-message diawali strip pakai bentuk --reflog-message=<teks>".to_string(),
            ));
        }
        if let Some(teks) = &args.reflog_message {
            match validasi_reflog_message(teks) {
                Ok(terpangkas) => args.reflog_message = Some(terpangkas),
                Err(e) => return Err(gagal_awal(&*args, "invalid_reflog_message", e)),
            }
        }
    }

    // --note cuma buat gabung/dry-run; bareng
    // --verify, nilai diawali strip lewat bentuk
    // spasi, dan semua pelanggaran isi ditolak
    // invalid_note sebelum memeriksa apa pun,
    // output dan sumber belum disentuh sama sekali
    // (kontrak kepala Aegir). Blok ini paling awal
    // supaya gabungan --verify + --note selalu
    // berkode invalid_note. Verify hasil ber-note
    // tanpa flag ini jalan seperti biasa dan tidak
    // menuntut note apa pun.
    let notes = if !args.notes.is_empty() || args.notes_strip_spasi {
        if args.verify {
            return Err(gagal_awal(
                &args,
                "invalid_note",
                "waduh, --note cuma buat gabung atau --dry-run, bukan --verify; verify hasil ber-note tanpa --note saja".to_string(),
            ));
        }
        if args.notes_strip_spasi {
            return Err(gagal_awal(
                &args,
                "invalid_note",
                "waduh, nilai --note diawali strip pakai bentuk --note=<teks>".to_string(),
            ));
        }
        match validasi_note(&args.notes) {
            Ok(n) => n,
            Err(e) => return Err(gagal_awal(&*args, "invalid_note", e)),
        }
    } else {
        Vec::new()
    };

    // --ref-format cuma buat gabung/dry-run; bareng
    // --verify, berulang, telanjang, bentuk spasi,
    // dan nilai selain files/reftable persis
    // (termasuk kosong dan kapitalisasi lain)
    // semuanya ditolak invalid_ref_format sebelum
    // memeriksa apa pun, output dan sumber belum
    // disentuh sama sekali. Blok ini paling awal
    // supaya gabungan --verify + --ref-format
    // selalu berkode invalid_ref_format. Verify
    // hasil reftable tanpa flag ini jalan seperti
    // biasa selama git yang membaca mendukung
    // reftable.
    if args.ref_format.is_some()
        || args.ref_format_dobel
        || args.ref_format_spasi
        || args.ref_format_telanjang
    {
        if args.verify {
            return Err(gagal_awal(
                &args,
                "invalid_ref_format",
                "waduh, --ref-format cuma buat gabung atau --dry-run, bukan --verify; verify hasil reftable tanpa --ref-format saja".to_string(),
            ));
        }
        if args.ref_format_dobel {
            return Err(gagal_awal(
                &args,
                "invalid_ref_format",
                "waduh, --ref-format cuma boleh disebut sekali".to_string(),
            ));
        }
        if args.ref_format_spasi {
            return Err(gagal_awal(
                &args,
                "invalid_ref_format",
                "waduh, nilai --ref-format cuma bentuk sama-dengan, mis. --ref-format=files atau --ref-format=reftable; bentuk spasi --ref-format <nilai> ambigu dengan argumen repo".to_string(),
            ));
        }
        if args.ref_format_telanjang {
            return Err(gagal_awal(
                &args,
                "invalid_ref_format",
                "waduh, --ref-format butuh nilai bentuk sama-dengan, mis. --ref-format=files atau --ref-format=reftable".to_string(),
            ));
        }
        if let Some(format) = &args.ref_format {
            if !ref_format_sah(format) {
                return Err(gagal_awal(
                    &args,
                    "invalid_ref_format",
                    format!(
                        "waduh, --ref-format={format} tidak sah: pakai --ref-format=files atau --ref-format=reftable persis huruf kecil"
                    ),
                ));
            }
        }
    }

    // --shared cuma buat gabung/dry-run; bareng
    // --verify (kontrak kepala Aegir menang atas usul
    // kode invalid_shared_with_verify), berulang,
    // bentuk spasi, dan mode tidak sah semuanya
    // ditolak invalid_shared sebelum memeriksa apa
    // pun, output dan sumber belum disentuh sama
    // sekali. Blok ini paling awal supaya gabungan
    // --verify + --shared selalu berkode
    // invalid_shared. Nilai dinormalkan di sini
    // (true->group, world/everybody->all, oktal
    // persis) supaya JSON, git init, dan ringkasan
    // memakai mode efektif yang sama. Verify hasil
    // shared tanpa flag ini jalan seperti biasa dan
    // tidak menuntut izin apa pun.
    if args.shared.is_some() || args.shared_dobel || args.shared_spasi {
        if args.verify {
            return Err(gagal_awal(
                &args,
                "invalid_shared",
                "waduh, --shared cuma buat gabung atau --dry-run, bukan --verify; verify hasil shared tanpa --shared saja".to_string(),
            ));
        }
        if args.shared_dobel {
            return Err(gagal_awal(
                &args,
                "invalid_shared",
                "waduh, --shared cuma boleh disebut sekali".to_string(),
            ));
        }
        if args.shared_spasi {
            return Err(gagal_awal(
                &args,
                "invalid_shared",
                "waduh, nilai --shared cuma bentuk sama-dengan, mis. --shared=group atau --shared=0660; bentuk spasi --shared <mode> ambigu dengan argumen repo".to_string(),
            ));
        }
        if let Some(mode) = &args.shared {
            match normalisasi_shared(mode) {
                Ok(normal) => args.shared = Some(normal),
                Err(e) => return Err(gagal_awal(&*args, "invalid_shared", e)),
            }
        }
    }

    // --no-checkout cuma buat gabung/dry-run; bareng
    // --verify, bareng --bare, berulang, dan bentuk
    // bernilai --no-checkout=<apa pun> semuanya
    // ditolak invalid_no_checkout sebelum memeriksa
    // apa pun, output dan sumber belum disentuh sama
    // sekali. Blok ini paling awal supaya gabungan
    // --bare/--verify + --no-checkout berkode
    // invalid_no_checkout. Verify atas hasil
    // --no-checkout tanpa flag ini jalan seperti
    // biasa di verifikasi(): yang dibaca objek dan
    // trailer, bukan berkas kerja.
    if args.no_checkout || args.no_checkout_dobel || args.no_checkout_nilai {
        if args.verify {
            return Err(gagal_awal(
                &args,
                "invalid_no_checkout",
                "waduh, --no-checkout cuma buat gabung atau --dry-run, bukan --verify; verify hasil --no-checkout tanpa --no-checkout saja".to_string(),
            ));
        }
        if args.bare || args.bare_dobel || args.bare_nilai {
            return Err(gagal_awal(
                &args,
                "invalid_no_checkout",
                "waduh, --no-checkout tidak bisa bareng --bare, repo bare memang tidak punya folder kerja".to_string(),
            ));
        }
        if args.no_checkout_dobel {
            return Err(gagal_awal(
                &args,
                "invalid_no_checkout",
                "waduh, --no-checkout cuma boleh disebut sekali".to_string(),
            ));
        }
        if args.no_checkout_nilai {
            return Err(gagal_awal(
                &args,
                "invalid_no_checkout",
                "waduh, --no-checkout tanpa nilai, pakai --no-checkout saja".to_string(),
            ));
        }
    }

    // --separate-git-dir cuma buat gabung/dry-run;
    // bareng --verify, bareng --bare, berulang, dan
    // folder git-dir tidak sah semuanya ditolak
    // invalid_separate_git_dir sebelum memeriksa apa
    // pun, output dan sumber belum disentuh sama
    // sekali. Blok ini sebelum blok --bare supaya
    // gabungan --bare + --separate-git-dir berkode
    // invalid_separate_git_dir. Verify atas hasil
    // separate tanpa flag ini jalan seperti biasa di
    // verifikasi(): git menemukan git-dir dari berkas
    // .git penunjuk di folder kerja.
    if args.separate_git_dir.is_some() || args.separate_git_dir_dobel {
        if args.verify {
            return Err(gagal_awal(
                &args,
                "invalid_separate_git_dir",
                "waduh, --separate-git-dir cuma buat gabung atau --dry-run, bukan --verify; verify hasil separate tanpa --separate-git-dir saja".to_string(),
            ));
        }
        if args.bare || args.bare_dobel || args.bare_nilai {
            return Err(gagal_awal(
                &args,
                "invalid_separate_git_dir",
                "waduh, --separate-git-dir tidak bisa bareng --bare, repo bare tidak punya folder kerja".to_string(),
            ));
        }
        if args.separate_git_dir_dobel {
            return Err(gagal_awal(
                &args,
                "invalid_separate_git_dir",
                "waduh, --separate-git-dir cuma boleh disebut sekali".to_string(),
            ));
        }
        match validasi_separate_git_dir(&*args) {
            Ok((git_dir_abs, sudah_ada)) => {
                args.separate_git_dir_abs = Some(git_dir_abs);
                args.separate_git_dir_sudah_ada = sudah_ada;
            }
            Err(e) => return Err(gagal_awal(&*args, "invalid_separate_git_dir", e)),
        }
    }

    // --bare cuma buat gabung/dry-run; bareng
    // --verify, berulang, dan bentuk bernilai
    // --bare=<apa pun> semuanya ditolak invalid_bare
    // sebelum memeriksa apa pun, output dan sumber
    // belum disentuh sama sekali (kontrak Thoth:
    // kode spesifik invalid_bare, pola flag lain).
    // Verify atas hasil bare tanpa flag ini jalan
    // seperti biasa di verifikasi().
    if args.bare || args.bare_dobel || args.bare_nilai {
        if args.verify {
            return Err(gagal_awal(
                &args,
                "invalid_bare",
                "waduh, --bare cuma buat gabung atau --dry-run, bukan --verify; verify hasil bare tanpa --bare saja".to_string(),
            ));
        }
        if args.bare_dobel {
            return Err(gagal_awal(
                &args,
                "invalid_bare",
                "waduh, --bare cuma boleh disebut sekali".to_string(),
            ));
        }
        if args.bare_nilai {
            return Err(gagal_awal(
                &args,
                "invalid_bare",
                "waduh, --bare tanpa nilai, pakai --bare saja".to_string(),
            ));
        }
    }

    // --template cuma buat gabung/dry-run; bareng
    // --verify, berulang, dan isi tidak sah semuanya
    // ditolak invalid_template sebelum menulis.
    // --verify tidak memeriksa template hasil gabungan.
    if args.template.is_some() || args.template_dobel {
        if args.verify {
            return Err(gagal_awal(
                &args,
                "invalid_template",
                "waduh, --template cuma buat gabung atau --dry-run, bukan --verify".to_string(),
            ));
        }
        if args.template_dobel {
            return Err(gagal_awal(
                &args,
                "invalid_template",
                "waduh, --template cuma boleh disebut sekali".to_string(),
            ));
        }
        if let Some(template) = &args.template {
            let template_abs = args
                .template_abs
                .as_deref()
                .expect("template_abs terisi bareng template");
            if let Err(e) = validasi_template(template, template_abs, &args.output_abs) {
                return Err(gagal_awal(&*args, "invalid_template", e));
            }
        }
    }

    // --description cuma buat gabung/dry-run; bareng
    // --verify, berulang, nilai diawali strip lewat
    // bentuk spasi, dan isi tidak sah semuanya ditolak
    // invalid_description sebelum memeriksa apa pun,
    // output dan sumber belum disentuh sama sekali
    // (kontrak kepala Aegir). --verify tidak memeriksa
    // .git/description hasil gabungan.
    if args.description.is_some() || args.description_dobel || args.description_strip_spasi {
        if args.verify {
            return Err(gagal_awal(
                &args,
                "invalid_description",
                "waduh, --description cuma buat gabung atau --dry-run, bukan --verify".to_string(),
            ));
        }
        if args.description_dobel {
            return Err(gagal_awal(
                &args,
                "invalid_description",
                "waduh, --description cuma boleh disebut sekali".to_string(),
            ));
        }
        if args.description_strip_spasi {
            return Err(gagal_awal(
                &args,
                "invalid_description",
                "waduh, nilai --description diawali strip pakai bentuk --description=<teks>".to_string(),
            ));
        }
        if let Some(teks) = &args.description {
            if let Err(e) = validasi_description(teks) {
                return Err(gagal_awal(&*args, "invalid_description", e));
            }
        }
    }

    // --object-format cuma buat gabung/dry-run; bareng
    // --verify, berulang, nilai selain sha1/sha256,
    // campuran format sumber lokal, dan flag yang beda
    // dari sumber lokal yang diketahui semuanya ditolak
    // invalid_object_format sebelum menulis. Tanpa flag
    // format efektif mengikuti sumber lokal bila semua
    // yang diketahui sama; sumber remote formatnya
    // belum diketahui sebelum fetch, jadi tanpa sumber
    // lokal yang diketahui bawaan sha1 perilaku lama
    // dan remote beda format gagal jujur saat fetch.
    if args.object_format.is_some() || args.object_format_dobel {
        if args.verify {
            return Err(gagal_awal(
                &args,
                "invalid_object_format",
                "waduh, --object-format cuma buat gabung atau --dry-run, bukan --verify".to_string(),
            ));
        }
        if args.object_format_dobel {
            return Err(gagal_awal(
                &args,
                "invalid_object_format",
                "waduh, --object-format cuma boleh disebut sekali".to_string(),
            ));
        }
        if let Some(f) = &args.object_format {
            if f != "sha1" && f != "sha256" {
                return Err(gagal_awal(
                    &args,
                    "invalid_object_format",
                    "waduh, --object-format cuma sha1 atau sha256".to_string(),
                ));
            }
        }
    }
    if !args.verify {
        let diketahui: Vec<String> = args
            .sources
            .iter()
            .filter_map(|src| format_sumber_lokal(&src.repo))
            .collect();
        if diketahui.iter().any(|f| f != &diketahui[0]) {
            return Err(gagal_awal(
                &args,
                "invalid_object_format",
                "waduh, repo sumber campur format objek sha1 dan sha256, riwayat beda format tidak bisa digabung jadi satu repo".to_string(),
            ));
        }
        if let (Some(flag), Some(sumber)) = (&args.object_format, diketahui.first()) {
            if flag != sumber {
                return Err(gagal_awal(
                    &args,
                    "invalid_object_format",
                    format!(
                        "waduh, --object-format {flag} beda dari format repo sumber {sumber}, gabungan beda format tidak bisa dibuat"
                    ),
                ));
            }
        }
        args.object_format_efektif = args
            .object_format
            .clone()
            .or_else(|| diketahui.first().cloned())
            .unwrap_or_else(|| "sha1".to_string());
    }

    // Format penyimpanan ref sumber lokal dan output
    // verify dibaca dari extensions.refstorage config
    // repo masing-masing sebelum apa pun ditulis
    // (run 29 Des 07.01): nilai aneh, kosong, atau
    // duplikat ambigu ditolak invalid_ref_storage di
    // sini, tidak diam-diam dianggap files. Sumber
    // remote tidak bisa dicek lokal dan dilaporkan
    // unknown di JSON, bukan ditolak; sumber lokal
    // yang bukan repo diserahkan ke pemeriksaan
    // sumber yang sudah ada. Sumber reftable yang sah
    // digabung lewat perintah git seperti biasa
    // (fetch plumbing), tidak pernah dibaca dari
    // .git/refs langsung, dan campuran sumber files
    // + reftable diterima; hasil memakai format
    // bawaan git setempat kecuali --ref-format
    // disebut. Repo reftable hanya bisa dibaca lewat
    // git setempat, jadi git lebih tua dari 2.45
    // ditolak berkode ref_format_unsupported di sini
    // untuk gabung, dry-run, dan verify (teks dan
    // JSON sama), sebelum apa pun ditulis, bukan
    // gagal generik di tengah fetch.
    let git_bisa_reftable = git_setempat_mendukung_reftable();
    for (i, src) in args.sources.iter().enumerate() {
        let repo = normalkan_repo(&src.repo);
        if Path::new(&repo).is_dir() {
            match ref_format_repo(Path::new(&repo)) {
                RefFormatRepo::Ambigu(sebab) => {
                    return Err(gagal_awal(
                        &args,
                        "invalid_ref_storage",
                        format!(
                            "waduh, repo {} '{}' {sebab}: perbaiki extensions.refstorage di config repo itu jadi files atau reftable, hiji tidak menebak format ref-nya dan tidak ada yang ditulis",
                            i + 1,
                            src.repo
                        ),
                    ));
                }
                RefFormatRepo::Pasti("reftable") if git_bisa_reftable == Some(false) => {
                    return Err(gagal_awal(
                        &args,
                        "ref_format_unsupported",
                        format!(
                            "waduh, repo {} '{}' memakai format ref reftable, tapi git di mesin ini lebih tua dari 2.45 dan tidak bisa membacanya: hiji membaca repo sumber lewat git setempat, jadi perbarui Git ke 2.45 atau lebih baru lalu coba lagi; tidak ada yang ditulis",
                            i + 1,
                            src.repo
                        ),
                    ));
                }
                _ => {}
            }
        }
    }
    if args.verify && args.bundle.is_none() && args.output_abs.is_dir() {
        match ref_format_repo(&args.output_abs) {
            RefFormatRepo::Ambigu(sebab) => {
                return Err(gagal_awal(
                    &args,
                    "invalid_ref_storage",
                    format!(
                        "waduh, output {} {sebab}: perbaiki extensions.refstorage di config repo itu jadi files atau reftable, hiji tidak menebak format ref-nya dan tidak ada yang ditulis",
                        args.output.display()
                    ),
                ));
            }
            RefFormatRepo::Pasti("reftable") if git_bisa_reftable == Some(false) => {
                return Err(gagal_awal(
                    &args,
                    "ref_format_unsupported",
                    format!(
                        "waduh, output {} memakai format ref reftable, tapi git di mesin ini lebih tua dari 2.45 dan tidak bisa membacanya: hiji membaca repo lewat git setempat, jadi perbarui Git ke 2.45 atau lebih baru lalu coba lagi; tidak ada yang ditulis",
                        args.output.display()
                    ),
                ));
            }
            _ => {}
        }
    }

    // --config cuma buat gabung/dry-run; bareng --verify
    // dan semua pelanggaran format/kunci berbahaya
    // ditolak invalid_config sebelum memeriksa apa pun,
    // output dan sumber belum disentuh (kontrak Aegir).
    // Divalidasi paling awal supaya identitas --signoff
    // telanjang bisa memakai pasangan user.name/user.email
    // dari --config run ini.
    let configs = if args.verify && !args.configs.is_empty() {
        return Err(gagal_awal(
            &args,
            "invalid_config",
            "waduh, --config cuma buat gabung atau --dry-run, bukan --verify".to_string(),
        ));
    } else {
        match validasi_config(&args.configs) {
            Ok(c) => c,
            Err(e) => return Err(gagal_awal(&*args, "invalid_config", e)),
        }
    };

    // --cleanup cuma buat gabung/dry-run; bareng --verify,
    // berulang, dan mode tidak sah ditolak invalid_cleanup
    // sebelum memeriksa apa pun, output dan sumber belum
    // disentuh sama sekali (kontrak Aegir).
    if args.cleanup.is_some() || args.cleanup_dobel {
        if args.verify {
            return Err(gagal_awal(
                &args,
                "invalid_cleanup",
                "waduh, --cleanup cuma buat gabung atau --dry-run, bukan --verify".to_string(),
            ));
        }
        if args.cleanup_dobel {
            return Err(gagal_awal(
                &args,
                "invalid_cleanup",
                "waduh, --cleanup cuma boleh disebut sekali".to_string(),
            ));
        }
        if let Some(mode) = &args.cleanup {
            if let Err(e) = validasi_cleanup(mode) {
                return Err(gagal_awal(&*args, "invalid_cleanup", e));
            }
        }
    }

    // --log cuma buat gabung/dry-run; bareng --verify,
    // berulang, dan n di luar 1..=100 ditolak
    // invalid_log sebelum memeriksa apa pun, output dan
    // sumber belum disentuh (kontrak Aegir/Poseidon).
    if args.log.is_some() || args.log_dobel {
        if args.verify {
            return Err(gagal_awal(
                &args,
                "invalid_log",
                "waduh, --log cuma buat gabung atau --dry-run, bukan --verify".to_string(),
            ));
        }
        if args.log_dobel {
            return Err(gagal_awal(
                &args,
                "invalid_log",
                "waduh, --log cuma boleh disebut sekali".to_string(),
            ));
        }
        if let Some(nilai) = &args.log {
            if let Err(e) = validasi_log(nilai) {
                return Err(gagal_awal(&*args, "invalid_log", e));
            }
        }
    }

    // --strict cuma bareng --verify (kontrak Aegir); tanpa
    // verify ditolak invalid_strict sebelum apa pun disentuh.
    if args.strict && !args.verify {
        let pesan = "waduh, --strict cuma bareng --verify".to_string();
        return Err(if args.json {
            json_gagal_awal_strict(&args.output, "invalid_strict", &pesan, true, &archive_json(args), &archive_sha256_json(args))
        } else {
            pesan
        });
    }

    // --trailer cuma buat gabung/dry-run; bareng --verify ditolak
    // invalid_trailer sebelum memeriksa apa pun (output/sumber
    // belum disentuh), dan semua pelanggaran format juga gagal
    // sebelum menulis apa pun. Dengan --json kegagalannya satu
    // objek bersih berkode invalid_trailer, termasuk mode verify.
    let mut trailers = if args.verify && !args.trailers.is_empty() {
        let pesan =
            "waduh, --trailer cuma buat gabung atau --dry-run, bukan --verify".to_string();
        return Err(gagal_awal(&*args, "invalid_trailer", pesan));
    } else {
        match validasi_trailer(&args.trailers) {
            Ok(t) => t,
            Err(e) => return Err(gagal_awal(&*args, "invalid_trailer", e)),
        }
    };

    // --signoff cuma buat gabung/dry-run; bareng --verify ditolak
    // invalid_signoff sebelum memeriksa apa pun, identitas
    // hilang/rusak invalid_signoff_identity sebelum menulis
    // (kontrak Aegir, run 29 Des 17.01 Persephone/Poseidon).
    let signoffs = if args.verify && !args.signoffs.is_empty() {
        let pesan =
            "waduh, --signoff cuma buat gabung atau --dry-run, bukan --verify".to_string();
        return Err(gagal_awal(&*args, "invalid_signoff", pesan));
    } else {
        // Identitas berlaku hanya dicari kalau ada --signoff
        // telanjang; tanpa itu perilaku lama persis dan config
        // git yang rusak tidak ikut menggagalkan gabungan.
        // --author rusak tetap invalid_author walau --signoff
        // telanjang memakainya, bukan invalid_signoff_identity.
        if args.signoffs.iter().any(|s| s.is_none()) {
            if let Some(a) = &args.author {
                if let Err(e) = validasi_identitas("--author", a) {
                    return Err(gagal_awal(&*args, "invalid_author", e));
                }
            }
        }
        let berlaku = if args.signoffs.iter().any(|s| s.is_none()) {
            match identitas_berlaku(
                args.author.as_deref(),
                env::var("GIT_AUTHOR_NAME").ok(),
                env::var("GIT_AUTHOR_EMAIL").ok(),
                (
                    config_nilai(&configs, "user.name").map(str::to_string),
                    config_nilai(&configs, "user.email").map(str::to_string),
                ),
                config_git,
            ) {
                Ok(v) => v,
                Err(e) => return Err(gagal_awal(&*args, "invalid_signoff_identity", e)),
            }
        } else {
            None
        };
        match validasi_signoff(&args.signoffs, berlaku.as_deref()) {
            Ok(v) => v,
            Err((kode, e)) => return Err(gagal_awal(&*args, kode, e)),
        }
    };
    // Duplikat persis --trailer Signed-off-by manual dengan
    // --signoff disisakan satu baris --signoff (Ares).
    trailers = buang_duplikat_signoff_manual(trailers, &signoffs);

    // --co-author cuma buat gabung/dry-run; bareng --verify
    // ditolak invalid_co_author sebelum memeriksa apa pun.
    let co_authors = if args.verify && !args.co_authors.is_empty() {
        let pesan =
            "waduh, --co-author cuma buat gabung atau --dry-run, bukan --verify".to_string();
        return Err(gagal_awal(&*args, "invalid_co_author", pesan));
    } else {
        match validasi_co_author(&args.co_authors) {
            Ok(v) => v,
            Err(e) => return Err(gagal_awal(&*args, "invalid_co_author", e)),
        }
    };

    // --message-template dibaca sebelum apa pun
    // ditulis; tidak boleh bareng --message,
    // --message-file, atau --verify, dan berulang
    // ditolak, semuanya invalid_message_template.
    // Bareng --edit boleh: isi template jadi draf
    // editor (kosong boleh sebagai draf), hasil
    // edit divalidasi seperti --message. Bareng
    // --template folder repo boleh, flag beda.
    if args.message_template_dobel {
        return Err(gagal_awal(
            &args,
            "invalid_message_template",
            "waduh, --message-template cuma boleh disebut sekali".to_string(),
        ));
    }
    if let Some(path) = args.message_template.clone() {
        if args.verify {
            return Err(gagal_awal(
                &args,
                "invalid_message_template",
                "waduh, --message-template cuma buat gabung atau --dry-run, bukan --verify".to_string(),
            ));
        }
        if args.message.is_some() || args.message_file.is_some() {
            return Err(gagal_awal(
                &args,
                "invalid_message_template",
                "waduh, --message-template tidak boleh bareng --message atau --message-file; satu sumber pesan saja".to_string(),
            ));
        }
        match baca_message_template(
            &path,
            args.message_template_abs
                .as_deref()
                .expect("message_template_abs terisi bareng flag"),
            args.cleanup.is_some(),
            args.allow_empty_message || args.edit,
        ) {
            Ok(bersih) => args.message = Some(bersih),
            Err(e) => {
                // Isi template yang melanggar aturan
                // pesan (trailer palsu, kontrol, terlalu
                // panjang) berkode invalid_message
                // seperti --message; masalah berkasnya
                // invalid_message_template.
                let kode = if e.contains("Hiji-Source:")
                    || e.contains("karakter kontrol")
                    || e.contains("maks 10.000 karakter")
                {
                    "invalid_message"
                } else {
                    "invalid_message_template"
                };
                return Err(gagal_awal(&*args, kode, e));
            }
        }
    }

    // --message-file dibaca sebelum apa pun ditulis; tidak
    // boleh bareng --message (dua sumber pesan, tidak ada
    // yang menang diam-diam, Poseidon) atau --verify.
    if let Some(path) = args.message_file.clone() {
        if args.verify {
            return Err(gagal_awal(
                &args,
                "invalid_message_file",
                "waduh, --message-file cuma buat gabung atau --dry-run, bukan --verify".to_string(),
            ));
        }
        if args.message.is_some() {
            return Err(gagal_awal(
                &args,
                "invalid_message_file",
                "waduh, --message dan --message-file tidak boleh dipakai bersamaan".to_string(),
            ));
        }
        match baca_message_file(
            &path,
            args.message_file_abs
                .as_deref()
                .expect("message_file_abs terisi bareng flag"),
            args.cleanup.is_some(),
            args.allow_empty_message,
        ) {
            Ok(bersih) => args.message = Some(bersih),
            Err(e) => return Err(gagal_awal(&*args, "invalid_message_file", e)),
        }
    }

    // --message cuma buat gabung/dry-run; pesannya divalidasi
    // sebelum apa pun ditulis, kegagalan JSON berkode
    // invalid_message (masukan Aegir).
    if let Some(m) = &args.message {
        if args.verify {
            return Err(gagal_awal(
                &args,
                "invalid_message",
                "waduh, --message cuma buat gabung atau --dry-run, bukan --verify".to_string(),
            ));
        }
        if args.edit {
            // --message cuma draf yang dibuka editor:
            // kekosongan, trailer palsu, dan isi lain
            // divalidasi pada hasil edit di bawah,
            // bukan drafnya, jadi draf kosong bisa
            // diisi di editor. --dry-run tidak membuka
            // editor dan mencatat draf apa adanya.
        } else if args.cleanup.is_some() {
            // Pesan mentah dipertahankan buat --cleanup;
            // trim lama tidak boleh memotong verbatim.
            if let Err(e) = periksa_pesan(m, true) {
                return Err(gagal_awal(&*args, "invalid_message", e));
            }
        } else {
            match validasi_pesan(m, args.allow_empty_message) {
                Ok(bersih) => args.message = Some(bersih),
                Err(e) => return Err(gagal_awal(&*args, "invalid_message", e)),
            }
        }
    }

    // Cleanup diterapkan ke pesan kustom sebelum apa pun
    // ditulis, trailer ditempel sesudahnya di kerjakan
    // dan tidak pernah ikut terhapus. Pesan yang jadi
    // kosong sesudah cleanup gagal invalid_message,
    // bukan invalid_cleanup (kontrak Aegir), kecuali
    // --allow-empty-message: kekosongan itu diterima
    // dan dinormalkan jadi string kosong persis buat
    // JSON dan commit. Tanpa --message pesan bawaan
    // dibersihkan di kerjakan dan flag kosong tidak
    // memaksanya jadi kosong.
    let cleanup_pesan = if args.edit { None } else { args.cleanup.clone() };
    if let (Some(mode), Some(m)) = (cleanup_pesan, args.message.clone()) {
        let bersih = bersihkan_pesan(&m, &mode);
        if bersih.trim().is_empty() {
            if args.allow_empty_message {
                args.message = Some(String::new());
            } else {
                return Err(gagal_awal(
                    &args,
                    "invalid_message",
                    format!("waduh, --message jadi kosong sesudah --cleanup {mode}, kasih teks pesan yang tersisa sesudah dibersihkan"),
                ));
            }
        } else {
            args.message = Some(bersih);
        }
    }

    // --author sama seperti --message: cuma gabung/dry-run, divalidasi
    // dan dinormalkan sebelum apa pun ditulis, kode invalid_author.
    if let Some(a) = &args.author {
        if args.verify {
            return Err(gagal_awal(
                &args,
                "invalid_author",
                "waduh, --author cuma buat gabung atau --dry-run, bukan --verify".to_string(),
            ));
        }
        match validasi_identitas("--author", a) {
            Ok((nama, email)) => args.author = Some(format!("{nama} <{email}>")),
            Err(e) => return Err(gagal_awal(&*args, "invalid_author", e)),
        }
    }

    // --committer sama seperti --author: cuma gabung/dry-run,
    // divalidasi dan dinormalkan sebelum apa pun ditulis,
    // kode invalid_committer.
    if let Some(c) = &args.committer {
        if args.verify {
            return Err(gagal_awal(
                &args,
                "invalid_committer",
                "waduh, --committer cuma buat gabung atau --dry-run, bukan --verify".to_string(),
            ));
        }
        match validasi_identitas("--committer", c) {
            Ok((nama, email)) => args.committer = Some(format!("{nama} <{email}>")),
            Err(e) => return Err(gagal_awal(&*args, "invalid_committer", e)),
        }
    }

    // --date sama seperti --author: cuma gabung/dry-run,
    // divalidasi dan dinormalkan sebelum apa pun ditulis,
    // kode invalid_date.
    if let Some(d) = &args.date {
        if args.verify {
            return Err(gagal_awal(
                &args,
                "invalid_date",
                "waduh, --date cuma buat gabung atau --dry-run, bukan --verify".to_string(),
            ));
        }
        match validasi_tanggal(d, "--date") {
            Ok((normal, _, _)) => args.date = Some(normal),
            Err(e) => return Err(gagal_awal(&*args, "invalid_date", e)),
        }
    }

    // --author-date/--committer-date (kontrak Aegir, kasus
    // Loki/Gefjun): per sisi flag spesifik menang lawan
    // --date, --date menang lawan environment
    // GIT_AUTHOR_DATE/GIT_COMMITTER_DATE, environment menang
    // lawan waktu sekarang. Satu sisi saja tidak menyalin ke
    // sisi lain. Environment yang terpasang tapi rusak
    // (bukan ISO 8601 berzona) gagal kode sisi masing-masing
    // sebelum menulis, bukan diam-diam diteruskan ke git.
    // Bareng --verify ketiganya ditolak; verify tidak membaca
    // environment tanggal sama sekali. Nilai efektif disimpan
    // kembali ke args.author_date/committer_date supaya JSON
    // dry-run dan gabung menampilkan nilai yang benar-benar
    // dipakai, null bila tidak ada sumber tanggal sisi itu.
    for (flag, kode, env_nama, slot) in [
        ("--author-date", "invalid_author_date", "GIT_AUTHOR_DATE", 0usize),
        ("--committer-date", "invalid_committer_date", "GIT_COMMITTER_DATE", 1usize),
    ] {
        let spesifik = if slot == 0 { args.author_date.clone() } else { args.committer_date.clone() };
        if let Some(d) = &spesifik {
            if args.verify {
                return Err(gagal_awal(
                    &args,
                    kode,
                    format!("waduh, {flag} cuma buat gabung atau --dry-run, bukan --verify"),
                ));
            }
            match validasi_tanggal(d, flag) {
                Ok((normal, _, _)) => {
                    if slot == 0 { args.author_date = Some(normal) } else { args.committer_date = Some(normal) }
                }
                Err(e) => return Err(gagal_awal(&*args, kode, e)),
            }
        } else if !args.verify {
            if let Some(d) = &args.date {
                let d = d.clone();
                if slot == 0 { args.author_date = Some(d) } else { args.committer_date = Some(d) }
            } else if let Ok(d) = env::var(env_nama) {
                match validasi_tanggal(&d, env_nama) {
                    Ok((normal, _, _)) => {
                        if slot == 0 { args.author_date = Some(normal) } else { args.committer_date = Some(normal) }
                    }
                    Err(e) => return Err(gagal_awal(&*args, kode, e)),
                }
            }
        }
    }

    // --signing-format cuma openpgp/ssh/x509, cuma buat
    // gabung/dry-run; nilai lain invalid_signing_format
    // sebelum apa pun disentuh (Sol/Hephaestus).
    if let Some(f) = &args.signing_format {
        if args.verify || !matches!(f.as_str(), "openpgp" | "ssh" | "x509") {
            return Err(gagal_awal(
                &args,
                "invalid_signing_format",
                format!("waduh, --signing-format '{f}' tidak sah, pakai openpgp, ssh, atau x509, dan cuma buat gabung atau --dry-run, bukan --verify"),
            ));
        }
    }

    // --gpg-sign/--no-gpg-sign cuma buat gabung/dry-run; bareng
    // --verify ditolak invalid_gpg_sign sebelum memeriksa apa pun
    // (Aegir), keyid yang tidak ada invalid_gpg_key sebelum menulis.
    if args.gpg_sign.is_some() || args.gpg_sign_off {
        if args.verify {
            return Err(gagal_awal(
                &args,
                "invalid_gpg_sign",
                "waduh, --gpg-sign/--no-gpg-sign cuma buat gabung atau --dry-run, bukan --verify".to_string(),
            ));
        }
        if let Err(e) = validasi_gpg_sign(&*args) {
            return Err(gagal_awal(&*args, "invalid_gpg_key", e));
        }
    }

    // --output-branch cuma buat gabung/dry-run; bareng --verify
    // ditolak invalid_output_branch sebelum memeriksa apa pun
    // (Aegir), nama rusak juga gagal sebelum menulis. Verify
    // hasil ber-branch apa pun tetap lolos, tidak menuntut main.
    if let Some(b) = &args.output_branch {
        if args.verify {
            return Err(gagal_awal(
                &args,
                "invalid_output_branch",
                "waduh, --output-branch cuma buat gabung atau --dry-run, bukan --verify".to_string(),
            ));
        }
        if let Err(e) = validasi_output_branch(b) {
            return Err(gagal_awal(&*args, "invalid_output_branch", e));
        }
    }

    // --origin cuma buat gabung/dry-run; bareng --verify
    // ditolak invalid_origin sebelum memeriksa apa pun
    // (Aegir), URL rusak dan origin yang sama persis dengan
    // salah satu sumber juga gagal sebelum menulis (Kratos:
    // push manual nanti bisa menimpa repo sumber).
    if let Some(origin) = &args.origin {
        if args.verify {
            return Err(gagal_awal(
                &args,
                "invalid_origin",
                "waduh, --origin cuma buat gabung atau --dry-run, bukan --verify".to_string(),
            ));
        }
        if let Err(e) = validasi_origin(origin) {
            return Err(gagal_awal(&*args, "invalid_origin", e));
        }
        let kunci_origin = origin
            .trim_end_matches('/')
            .trim_end_matches(".git")
            .to_string();
        for src in &args.sources {
            let kunci = normalkan_repo(&src.repo)
                .trim_end_matches('/')
                .trim_end_matches(".git")
                .to_string();
            if kunci == kunci_origin {
                return Err(gagal_awal(
                    &args,
                    "invalid_origin",
                    "waduh, --origin sama persis dengan salah satu repo sumber, push nanti bisa menimpa sumbernya; pakai url repo tujuan yang beda".to_string(),
                ));
            }
        }
    }

    // --remote cuma buat gabung/dry-run; bareng --verify
    // ditolak invalid_remote sebelum memeriksa apa pun,
    // dan semua nama/url/duplikat divalidasi sebelum
    // menulis apa pun (Apollo/Thoth/Shu).
    let remotes = if args.verify && !args.remotes.is_empty() {
        return Err(gagal_awal(
            &args,
            "invalid_remote",
            "waduh, --remote cuma buat gabung atau --dry-run, bukan --verify".to_string(),
        ));
    } else {
        match validasi_remote(&args.remotes, args.origin.is_some()) {
            Ok(r) => r,
            Err((kode, e)) => return Err(gagal_awal(&*args, kode, e)),
        }
    };

    // --tag-message wajib bareng --tag, sekali saja, isi
    // sah, dan tidak bareng --verify; semuanya ditolak
    // invalid_tag_message sebelum menulis (kontrak Aegir).
    if args.tag_message.is_some() || args.tag_message_dobel {
        if args.verify {
            return Err(gagal_awal(
                &args,
                "invalid_tag_message",
                "waduh, --tag-message cuma buat gabung atau --dry-run, bukan --verify".to_string(),
            ));
        }
        if args.tag_message_dobel {
            return Err(gagal_awal(
                &args,
                "invalid_tag_message",
                "waduh, --tag-message cuma boleh disebut sekali".to_string(),
            ));
        }
        if args.tag.is_none() {
            return Err(gagal_awal(
                &args,
                "invalid_tag_message",
                "waduh, --tag-message wajib bareng --tag, pesan tag tanpa tag tidak dibuatkan tag diam-diam".to_string(),
            ));
        }
        if let Some(pesan) = &args.tag_message {
            if let Err(e) = validasi_tag_message(pesan) {
                return Err(gagal_awal(&*args, "invalid_tag_message", e));
            }
        }
    }

    // --tag cuma buat gabung/dry-run; bareng --verify,
    // berulang, nama rusak, dan nama sama dengan branch
    // output semuanya ditolak invalid_tag sebelum memeriksa
    // atau menulis apa pun (kontrak Aegir, Zeus/Loki).
    if args.tag.is_some() || args.tag_dobel {
        if args.verify {
            return Err(gagal_awal(
                &args,
                "invalid_tag",
                "waduh, --tag cuma buat gabung atau --dry-run, bukan --verify".to_string(),
            ));
        }
        if args.tag_dobel {
            return Err(gagal_awal(
                &args,
                "invalid_tag",
                "waduh, --tag cuma boleh disebut sekali".to_string(),
            ));
        }
        if let Some(tag) = &args.tag {
            if let Err(e) = validasi_tag(tag, output_branch_efektif(&*args)) {
                return Err(gagal_awal(&*args, "invalid_tag", e));
            }
        }
    }

    // --encoding cuma buat gabung/dry-run; bareng
    // --verify, berulang, dan nama tidak sah/tidak dikenal
    // ditolak invalid_encoding sebelum memeriksa atau
    // menulis apa pun (kontrak Kratos/Thoth/Ra/Vor).
    if args.encoding.is_some() || args.encoding_dobel {
        if args.verify {
            return Err(gagal_awal(
                &args,
                "invalid_encoding",
                "waduh, --encoding cuma buat gabung atau --dry-run, bukan --verify".to_string(),
            ));
        }
        if args.encoding_dobel {
            return Err(gagal_awal(
                &args,
                "invalid_encoding",
                "waduh, --encoding cuma boleh disebut sekali".to_string(),
            ));
        }
        if let Some(enc) = &args.encoding {
            if let Err(e) = validasi_encoding(enc) {
                return Err(gagal_awal(&*args, "invalid_encoding", e));
            }
        }
    }

    // Repo yang sama dua kali (termasuk beda bentuk path lokal) ditolak
    // sebelum apa pun ditulis.
    let mut terlihat: Vec<String> = Vec::new();
    for src in &args.sources {
        let kunci = normalkan_repo(&src.repo)
            .trim_end_matches('/')
            .trim_end_matches(".git")
            .to_string();
        if terlihat.contains(&kunci) {
            return Err(gagal_awal(
                &args,
                "duplicate_source",
                format!(
                    "waduh, repo '{}' dimasukkan dua kali, sebut sekali saja",
                    src.repo
                ),
            ));
        }
        terlihat.push(kunci);
    }

    // Nama folder: eksplisit dipakai apa adanya dan tidak boleh bentrok,
    // default dari nama repo, bentrok default dibuat beda berurutan.
    let mut nama: Vec<String> = Vec::new();
    for (i, src) in args.sources.iter().enumerate() {
        let eksplisit = src.nama.is_some();
        let mut calon = src
            .nama
            .clone()
            .unwrap_or_else(|| nama_default(&src.repo));
        // Pemeriksaan portabel (0.78.0) hanya
        // buat gabungan baru, termasuk --dry-run
        // dan --json; --verify memeriksa hasil
        // yang sudah ada apa adanya.
        if let Err(e) = validasi_nama(&calon, &format!("{}", i + 1), !args.verify) {
            return Err(gagal_awal(&*args, "invalid_folder_name", e));
        }
        if nama.contains(&calon) {
            if eksplisit {
                return Err(gagal_awal(
                    &args,
                    "folder_name_collision",
                    format!(
                        "waduh, nama folder '{calon}' dipakai dua kali, kasih nama yang beda ya"
                    ),
                ));
            }
            let dasar = calon.clone();
            let mut n = 2;
            while nama.contains(&calon) {
                calon = format!("{dasar}-{n}");
                n += 1;
            }
        }
        nama.push(calon);
    }

    // Bentrok kapital dan normalisasi Unicode
    // antar nama folder tujuan akhir (kapital
    // sejak 0.77.0, normalisasi sejak 0.80.0,
    // kompatibilitas NFKC antar nama sejak
    // 0.85.0, lipatan kapital penuh sejak
    // 0.86.0):
    // satu pemeriksaan bersama di sini menutup
    // gabung biasa, --nama/--nama-a/--nama-b,
    // --from (sumbernya sudah teresolusi saat
    // parse), --dry-run, dan --json, semuanya
    // sebelum preflight git, editor, dan
    // pembuatan output apa pun (Apollo/Poseidon).
    // Urutannya sesudah duplikat persis dan
    // bentrok nama persis di atas, jadi nama sama
    // persis tetap berkode lama. --verify tidak
    // ikut: hasil lama yang foldernya bentrok
    // kapital atau normalisasi saja tetap bisa
    // diverifikasi apa adanya, penolakan ini
    // hanya buat gabungan baru. Folder --output
    // tidak dibandingkan.
    if !args.verify {
        if let Some((lama, baru, jenis)) = bentrok_nama_tujuan(&nama) {
            let (kode, pesan) = match jenis {
                BentrokNama::Kapital => (
                    "path_case_collision",
                    format!(
                        "waduh, nama folder '{lama}' dan '{baru}' sama sesudah lipatan kapital penuh Unicode menjadi '{}', di filesystem yang tidak peka kapitalisasi (bawaan Windows dan macOS) keduanya bertabrakan dan hasil gabungannya tidak portabel; kasih salah satunya nama folder yang benar-benar beda (pakai --nama, atau ganti nama repo sumbernya kalau pakai --from), tidak ada yang kuubah",
                        kunci_bentrok_nama(lama)
                    ),
                ),
                BentrokNama::Normalisasi => (
                    "path_normalization_collision",
                    format!(
                        "waduh, nama folder '{lama}' ({}) dan '{baru}' ({}) berbeda byte tetapi sama sesudah normalisasi Unicode NFKC menjadi '{}', di filesystem yang tidak peka normalisasi (bawaan macOS) atau alat yang menerapkan normalisasi kompatibilitas keduanya bertabrakan dan hasil gabungannya tidak portabel; kasih salah satunya nama folder yang benar-benar beda (pakai --nama, atau ganti nama repo sumbernya kalau pakai --from), tidak ada yang kuubah",
                        daftar_codepoint(lama),
                        daftar_codepoint(baru),
                        bentuk_nfkc(lama)
                    ),
                ),
                BentrokNama::Confusable => (
                    "path_confusable_collision",
                    format!(
                        "waduh, nama folder '{lama}' ({}) dan '{baru}' ({}) berbeda byte tetapi sama sesudah pemetaan huruf mirip (confusable) Kiril/Yunani ke Latin menjadi '{}', di terminal dan log keduanya tampak sama dan gampang tertukar; kasih salah satunya nama folder yang benar-benar beda (pakai --nama, atau ganti nama repo sumbernya kalau pakai --from), tidak ada yang kuubah",
                        daftar_codepoint(lama),
                        daftar_codepoint(baru),
                        kunci_confusable(lama)
                    ),
                ),
                BentrokNama::NormalisasiDanKapital => (
                    "path_normalization_collision",
                    format!(
                        "waduh, nama folder '{lama}' ({}) dan '{baru}' ({}) berbeda byte dan kapitalisasi tetapi sama sesudah normalisasi Unicode NFKC dan lipatan kapital penuh Unicode menjadi '{}', di filesystem yang tidak peka normalisasi dan kapitalisasi (bawaan macOS) atau alat yang menerapkan normalisasi kompatibilitas keduanya bertabrakan dan hasil gabungannya tidak portabel; kasih salah satunya nama folder yang benar-benar beda (pakai --nama, atau ganti nama repo sumbernya kalau pakai --from), tidak ada yang kuubah",
                        daftar_codepoint(lama),
                        daftar_codepoint(baru),
                        kunci_bentrok_nama(lama)
                    ),
                ),
            };
            return Err(gagal_awal(&args, kode, pesan));
        }
    }

    // Preflight git (run 29 Des 08.01): sesudah
    // semua validasi argumen di atas (argumen
    // rusak tetap error argumen walau git tidak
    // ada, Kratos), sebelum verify membuka
    // bundle, dry-run menampilkan rencana, atau
    // gabung memeriksa/membuat output. Semua mode
    // gagal total berkode git_unavailable, JSON
    // tetap satu objek bersih bentuk mode itu,
    // teks menyebut git perlu dipasang dan ada
    // di PATH tanpa mengarang path/versi, exit
    // nonzero, output tidak tercipta dan output
    // lama tidak dihapus/ditimpa/diubah; konflik
    // output lama baru dilaporkan run berikutnya
    // sesudah git tersedia (Nezha/Ran/Fuxi).
    if preflight_git().is_err() {
        return Err(gagal_awal(
            &args,
            "git_unavailable",
            "waduh, git tidak ditemukan atau tidak bisa dijalankan (git_unavailable): pasang Git dan pastikan `git` tersedia di PATH, lalu coba lagi; tidak ada output yang dibuat atau diubah".to_string(),
        ));
    }

    if args.verify {
        // Kemajuan verify tahap 1 dari 6, sesudah
        // semua validasi awal lolos; done cuma kalau
        // verifikasi() benar-benar lolos, gagal
        // galatnya tetap baris terakhir.
        cetak_progress(&*args, 1, 6, "validating inputs");
        let hasil_verify = if args.bundle_verify {
            verifikasi_bundle(&*args)
        } else {
            verifikasi(&*args, &nama)
        };
        return match hasil_verify {
            Ok(teks) => {
                cetak_progress(&*args, 6, 6, "done");
                Ok(senyap(&*args, teks))
            }
            Err(e) => Err(e),
        };
    }

    // Guard lama: output sama dengan atau di dalam
    // repo sumber lokal ditolak sebelum menulis,
    // gabungan (bare atau bukan) tidak boleh
    // menimpa/mengotori sumbernya sendiri.
    if let Some(sumber) = output_di_dalam_sumber(&args.output, &args.sources) {
        return Err(gagal_awal(
            &args,
            "output_inside_source",
            format!(
                "waduh, folder output {} sama dengan atau di dalam repo sumber '{sumber}', pilih folder output di luar repo sumber, tidak ada yang kuubah",
                args.output.display()
            ),
        ));
    }

    if args.dry_run {
        // Kemajuan dry-run 3 tahap, labelnya menyebut
        // dry-run; done cuma sesudah rencana benar-
        // benar jadi, dan tidak ada yang ditulis.
        cetak_progress(&*args, 1, 3, "validating inputs (dry-run)");
        cetak_progress(&*args, 2, 3, "planning merge (dry-run)");
        if args.json {
            return match dry_run_json(&*args, &nama, &trailers, &signoffs, &co_authors, &configs, &remotes, &notes) {
                Ok(teks) => {
                    cetak_progress(&*args, 3, 3, "done (dry-run, nothing written)");
                    Ok(teks)
                }
                Err(e) => Err(e),
            };
        }
        let baris: Vec<String> = args
            .sources
            .iter()
            .enumerate()
            .map(|(i, src)| {
                format!(
                    "  repo {} : {} (branch: {}) -> {}/{}",
                    i + 1,
                    src.repo,
                    src.branch.as_deref().unwrap_or("main branch of the source"),
                    args.output.display(),
                    nama[i]
                )
            })
            .collect();
        let pesan_baris = match &args.message {
            Some(m) => format!("\n  message: {}", m.lines().next().unwrap_or("")),
            None => String::new(),
        };
        // Baris pesan kosong cuma tampil dengan
        // --allow-empty-message supaya teks dry-run
        // tanpa flag tetap persis lama.
        let allow_empty_message_baris = if args.allow_empty_message {
            "\n  allow empty message: yes (--allow-empty-message, dry-run tidak menulis)"
        } else {
            ""
        };
        // Baris edit cuma tampil dengan --edit;
        // dry-run tidak membuka editor, cuma
        // mencatat niatnya.
        let edit_baris = if args.edit {
            "\n  edit: yes (--edit, editor dibuka saat gabung, dry-run tidak membuka editor)"
        } else {
            ""
        };
        let author_baris = match &args.author {
            Some(a) => format!("\n  author : {a}"),
            None => String::new(),
        };
        let committer_baris = match &args.committer {
            Some(c) => format!("\n  committer: {c}"),
            None => String::new(),
        };
        let gpg_baris = if args.gpg_sign_off {
            "\n  gpg sign: off (--no-gpg-sign)".to_string()
        } else {
            match &args.gpg_sign {
                Some(Some(k)) => format!("\n  gpg sign: key {k}"),
                Some(None) => "\n  gpg sign: default key".to_string(),
                None => String::new(),
            }
        };
        let format_baris = match &args.signing_format {
            Some(f) => format!("\n  signing format: {f}"),
            None => String::new(),
        };
        let branch_baris = format!("\n  output branch: {}", output_branch_efektif(&*args));
        let tag_baris = match &args.tag {
            Some(tag) => format!("\n  tag: {tag} (annotated, pointing at the merge commit)"),
            None => String::new(),
        };
        let tag_message_baris = match &args.tag_message {
            Some(pesan) => format!("\n  tag message: {}", pesan.lines().next().unwrap_or("")),
            None => String::new(),
        };
        let encoding_baris = match &args.encoding {
            Some(enc) => format!("\n  encoding: {enc}"),
            None => String::new(),
        };
        let cleanup_baris = match &args.cleanup {
            Some(mode) => format!("\n  cleanup: {mode}"),
            None => String::new(),
        };
        let log_baris = match log_efektif(&*args) {
            Some(n) => format!("\n  log: {n} newest commits per source in the merge message"),
            None => String::new(),
        };
        let config_baris = if configs.is_empty() {
            String::new()
        } else {
            let isi: Vec<String> = configs
                .iter()
                .map(|(k, v)| format!("{k}={v}"))
                .collect();
            format!("\n  config: {} (dipasang sesudah gabungan, dry-run tidak menulis)", isi.join(", "))
        };
        let description_baris = match &args.description {
            Some(teks) => format!(
                "\n  description: {} (ditulis ke {} sesudah gabungan, dry-run tidak menulis)",
                teks.lines()
                    .find(|baris| !baris.trim().is_empty())
                    .unwrap_or(""),
                if args.bare {
                    "description di akar repo bare"
                } else if args.separate_git_dir.is_some() {
                    "description di git-dir terpisah"
                } else {
                    ".git/description"
                }
            ),
            None => String::new(),
        };
        let origin_baris = match &args.origin {
            Some(o) => format!("\n  origin: {o} (dicatat saja, tanpa fetch/push)"),
            None => String::new(),
        };
        let remote_baris = if remotes.is_empty() {
            String::new()
        } else {
            let isi: Vec<String> = remotes
                .iter()
                .map(|(nama_remote, url_remote)| format!("{nama_remote}={url_remote}"))
                .collect();
            format!(
                "\n  remotes: {} (dicatat saja, tanpa fetch/push)",
                isi.join(", ")
            )
        };
        let date_baris = match &args.date {
            Some(d) => format!("\n  date   : {d}"),
            None => String::new(),
        };
        let author_date_baris = match &args.author_date {
            Some(d) => format!("\n  author date: {d}"),
            None => String::new(),
        };
        let committer_date_baris = match &args.committer_date {
            Some(d) => format!("\n  committer date: {d}"),
            None => String::new(),
        };
        // Baris bare selalu tampil di dry-run teks:
        // ya dengan --bare, tidak tanpanya.
        let template_baris = match &args.template {
            Some(t) => format!(
                "\n  template: {t} (disalin ke {} sesudah gabungan, dry-run tidak menulis)",
                if args.bare {
                    "akar repo bare"
                } else if args.separate_git_dir.is_some() {
                    "git-dir terpisah"
                } else {
                    ".git/"
                }
            ),
            None => String::new(),
        };
        let separate_baris = match &args.separate_git_dir {
            Some(g) => format!(
                "\n  separate git dir: {g} (git-dir terpisah, folder kerja berisi berkas .git penunjuk, dry-run tidak menulis)"
            ),
            None => String::new(),
        };
        // Baris checkout cuma tampil dengan
        // --no-checkout (checkout: tidak) supaya teks
        // dry-run tanpa flag tetap persis lama.
        let checkout_baris = if args.no_checkout {
            "\n  checkout: tidak (--no-checkout, folder kerja kosong selain .git, index sesuai HEAD)".to_string()
        } else {
            String::new()
        };
        // Baris shared cuma tampil dengan --shared
        // supaya teks dry-run tanpa flag tetap persis
        // lama; catatan Windows ikut tampil di sini.
        let shared_baris = match &args.shared {
            Some(mode) => {
                let catatan = catatan_shared_windows(Some(mode), cfg!(windows))
                    .map(|c| format!("\n  {c}"))
                    .unwrap_or_default();
                format!(
                    "\n  shared: {mode} (izin direktori git hasil diatur mode ini, dry-run tidak menulis){catatan}"
                )
            }
            None => String::new(),
        };
        // Baris ref format cuma tampil dengan
        // --ref-format supaya teks dry-run tanpa
        // flag tetap persis lama.
        let ref_format_baris = match &args.ref_format {
            Some(format) => format!(
                "\n  ref format: {format} (diteruskan ke git init --ref-format={format}, dry-run tidak menulis)"
            ),
            None => String::new(),
        };
        // Baris notes cuma tampil dengan --note dan
        // menyebut jumlahnya, supaya teks dry-run
        // tanpa flag tetap persis lama.
        let notes_baris = if notes.is_empty() {
            String::new()
        } else {
            format!(
                "\n  notes: {} catatan git notes akan menempel di commit gabungan (refs/notes/commits, dry-run tidak menulis)",
                notes.len()
            )
        };
        // Baris reflog cuma tampil dengan
        // --reflog-message dan menyebut pesan
        // terpangkasnya, supaya teks dry-run tanpa
        // flag tetap persis lama.
        let reflog_baris = match &args.reflog_message {
            Some(pesan) => format!(
                "\n  reflog message: {pesan} (entri reflog commit gabungan di branch hasil dan HEAD, dry-run tidak menulis)"
            ),
            None => String::new(),
        };
        // Baris depth cuma tampil dengan --depth
        // dan jujur rencananya dangkal, bukan
        // riwayat utuh; sumber lokal diambil penuh.
        let depth_baris = match depth_efektif(&*args) {
            Some(n) => format!(
                "\n  depth: {n} (riwayat sumber remote dibatasi maks {n} tingkat terbaru, hasil dangkal/shallow dan bukan riwayat utuh; sumber lokal diambil penuh, dry-run tidak menulis)"
            ),
            None => String::new(),
        };
        // Baris jobs cuma tampil dengan --jobs
        // supaya teks dry-run tanpa flag tetap
        // persis lama; dry-run tidak mengambil
        // sumber apa pun.
        let filter_baris = match filter_efektif(&*args) {
            Some(spec) => format!(
                "\n  filter: {spec} (sumber remote diambil partial clone, hasil parsial dan bukan isi utuh; sumber lokal diambil penuh, dry-run tidak menulis)"
            ),
            None => String::new(),
        };
        let jobs_baris = if args.jobs.is_some() {
            format!(
                "\n  jobs: {} (sumber akan diambil maks {} bersamaan, digabung urutan masukan; dry-run tidak mengambil apa pun)",
                jobs_efektif(&*args),
                jobs_efektif(&*args)
            )
        } else {
            String::new()
        };
        // Baris arsip cuma tampil dengan --archive
        // dan menyebut prefix final persis
        // (Artemis); dry-run tidak membuat berkas.
        let archive_baris = match &args.archive {
            Some(archive) => {
                let prefix = archive_prefix_efektif(&*args);
                let awalan = if prefix.is_empty() {
                    "tanpa awalan folder".to_string()
                } else {
                    format!("awalan folder {prefix}")
                };
                let pendamping = match archive_sha256_path(&*args) {
                    Some(path) => format!(
                        "; pendamping sha256: {path} (satu baris sha256sum, sha256sum -c dari folder arsip; dry-run tidak menulis)"
                    ),
                    None => String::new(),
                };
                format!(
                    "\n  archive: {archive} ({} pohon commit gabungan tanpa .git dan tanpa riwayat, {awalan}; export-ignore/export-subst dihormati, isi submodule tidak ikut, symlink cuma tautannya, berkas LFS cuma pointer-nya{pendamping}; dry-run tidak menulis)",
                    label_archive(archive)
                )
            }
            None => String::new(),
        };
        let from_baris = match &args.from {
            Some(f) => format!("\n  from   : {f} ({} repo anak langsung, urut nama folder; dry-run tidak menulis)", args.sources.len()),
            None => String::new(),
        };
        let stat_baris = if args.stat {
            "\n  stat: planned (isi pohon gabungan lawan pohon kosong akan dihitung sesudah commit gabungan jadi; dry-run tidak menulis dan tidak mengarang angka, JSON stat:null)".to_string()
        } else {
            String::new()
        };
        let frasa_riwayat = if depth_efektif(&*args).is_some() {
            "merge commit with remote history limited by --depth, not complete history"
        } else {
            "merge commit with every history"
        };
        let bare_baris = format!(
            "\n  bare: {}",
            if args.bare { "ya" } else { "tidak" }
        );
        // --verbose dry-run manusia: rincian sumber
        // hasil resolusi tanpa menulis ke stderr,
        // rencana di stdout persis sama seperti tanpa
        // flag (verbose_dry_run sebisa-bisanya, sumber
        // tidak teresolusi dilaporkan apa adanya).
        if args.verbose {
            cetak_verbose(&*args, &verbose_dry_run(&*args, &nama));
        }
        // --depth tidak diterapkan ke sumber lokal:
        // peringatan stderr, rencana stdout tetap.
        peringatan_depth_lokal(&*args);
        peringatan_filter_lokal(&*args);
        peringatan_timeout_lokal(&*args);
        peringatan_ip_lokal(&*args);
        cetak_progress(&*args, 3, 3, "done (dry-run, nothing written)");
        return Ok(senyap(&*args, format!(
            "Dry run - nothing will be written.\n{}\n  output : {} (new {}git repository, {frasa_riwayat}){}{}{}{}{}{}{}{}{}{}{}{}{}{}{}{}{}{}{}{}{}{}{}{}{}{}{}{}{}{}{}{}{}{}",
            baris.join("\n"),
            args.output.display(),
            if args.bare { "bare " } else { "" },
            pesan_baris,
            allow_empty_message_baris,
            edit_baris,
            author_baris,
            committer_baris,
            date_baris,
            author_date_baris,
            committer_date_baris,
            gpg_baris,
            format_baris,
            branch_baris,
            origin_baris,
            remote_baris,
            tag_baris,
            tag_message_baris,
            encoding_baris,
            cleanup_baris,
            log_baris,
            config_baris,
            description_baris,
            template_baris,
            bare_baris,
            separate_baris,
            checkout_baris,
            shared_baris,
            ref_format_baris,
            notes_baris,
            reflog_baris,
            depth_baris,
            filter_baris,
            jobs_baris,
            archive_baris,
            stat_baris,
            from_baris,
        )));
    }

    // Output: file ditolak, folder berisi ditolak, folder kosong boleh,
    // belum ada dibuatkan sesudah editor (bila
    // --edit) selesai, supaya editor gagal atau
    // pesan hasil edit ditolak tidak meninggalkan
    // output setengah jadi.
    // Cek/buat/bersihkan output pakai path
    // absolut dari cwd awal; pesan dan JSON
    // gagal tetap menyebut bentuk asli user.
    // Folder kosong yang sudah ada sebelumnya
    // cuma dibersihkan isinya saat gagal tengah
    // (bersihkan dibuat_baru=false), folder
    // user tidak dihapus.
    let output = &args.output_abs;
    let dibuat_baru = if output.exists() {
        if !output.is_dir() {
            return Err(gagal_awal(
                &args,
                "output_not_folder",
                format!(
                    "waduh, {} sudah ada dan bukan folder, pilih folder output lain",
                    args.output.display()
                ),
            ));
        }
        let mut isi = fs::read_dir(output).map_err(|e| {
            gagal_awal(
                &args,
                "output_not_folder",
                format!("waduh, folder output tidak bisa dibaca: {e}"),
            )
        })?;
        if isi.next().is_some() {
            return Err(gagal_awal(
                &args,
                "output_not_empty",
                format!(
                    "waduh, folder output {} sudah berisi, kosongkan dulu atau pilih folder lain, tidak ada yang kuubah",
                    args.output.display()
                ),
            ));
        }
        false
    } else {
        true
    };

    // --edit: editor dibuka sesudah semua validasi
    // dan cek output lolos, sebelum folder output
    // dibuat dan sebelum sumber disentuh. Isi awal
    // --message bila ada, kalau tidak pesan bawaan
    // gabungan persis subjek bawaan kerjakan.
    // Hasil edit jadi args.message efektif (makna
    // field message JSON yang sama: badan pesan
    // sebelum blok otomatis/trailer), jadi blok
    // --log, daftar sumber, trailer kustom,
    // Co-authored-by, Hiji-Source, dan
    // Signed-off-by ditempel sesudahnya seperti
    // biasa. Editor gagal berkode edit_failed,
    // pesan hasil edit rusak berkode
    // invalid_message, keduanya tanpa output.
    if args.edit {
        let pesan_awal = args
            .message
            .clone()
            .unwrap_or_else(|| format!("Hiji: gabung repo {}", nama.join(" dan ")));
        let hasil_edit = match jalankan_editor(&pesan_awal) {
            Ok(teks) => teks,
            Err(e) => return Err(gagal_awal(&*args, "edit_failed", e)),
        };
        match proses_pesan_edit(
            &hasil_edit,
            args.cleanup.as_deref(),
            args.allow_empty_message,
        ) {
            Ok(efektif) => args.message = Some(efektif),
            Err(e) => return Err(gagal_awal(&*args, "invalid_message", e)),
        }
    }

    if dibuat_baru {
        fs::create_dir_all(output).map_err(|e| {
            gagal_awal(
                &args,
                "output_unwritable",
                format!("waduh, folder output tidak bisa dibuat: {e}"),
            )
        })?;
    }

    // Kemajuan gabung tahap 1 dari 6, sesudah semua
    // validasi, cek output, dan editor lolos;
    // tahap 2-5 dicetak kerjakan(), done cuma
    // sesudah gabungan benar-benar jadi.
    cetak_progress(&*args, 1, 6, "validating inputs");
    match kerjakan(&*args, &nama, &trailers, &signoffs, &co_authors, &configs, &remotes, &notes) {
        Ok((ringkasan, stat_gagal_sesudah_gabung)) => {
            if stat_gagal_sesudah_gabung {
                // Gabungan + pendamping sudah jadi dan
                // dipertahankan utuh (ares/set): jangan
                // bersihkan output, jangan bungkus ulang
                // JSON-nya. Exit 1 berkode
                // stat_failed_after_merge di dalam
                // ringkasan; --quiet satu baris
                // kegagalan ke stderr (nanna), JSON
                // tetap satu objek di stdout.
                Err(if args.quiet && !args.json {
                    format!(
                        "error[stat_failed_after_merge]: gabungan berhasil dan hasil di {} dipertahankan, tetapi ringkasan --stat yang diminta eksplisit gagal dihitung; jangan ulangi gabungan hanya buat stat",
                        args.output.display()
                    )
                } else {
                    ringkasan
                })
            } else {
                cetak_progress(&*args, 6, 6, "done");
                Ok(senyap(&*args, ringkasan))
            }
        }
        Err(e) => {
            // Gagal di tengah: bersihkan hasil setengah jadi supaya bisa diulang.
            bersihkan(output, dibuat_baru);
            // Git-dir terpisah buatan run ini ikut
            // dibersihkan; folder kosong yang sudah ada
            // sebelumnya cuma dibersihkan isinya,
            // foldernya tidak dihapus (bersihkan dengan
            // dibuat_baru=false), sama seperti output.
            if let Some(git_dir_abs) = &args.separate_git_dir_abs {
                bersihkan(git_dir_abs, !args.separate_git_dir_sudah_ada);
            }
            Err(if args.json {
                let kode = kode_gagal_gabung(&e);
                // Kegagalan .tar.7z/.tar.zpaq/.tar.rz/.tar.lzo/.tar.lz tidak
                // menerbitkan arsip apa pun, JSON
                // archive:null (Heimdall run 30 Des
                // 04.01, run 05.01, run 06.01, run 07.01,
                // run 08.01).
                let archive_gagal = if matches!(
                    args.archive.as_deref().and_then(format_archive),
                    Some("tar.7z") | Some("tar.zpaq") | Some("tar.rz") | Some("tar.lzo") | Some("tar.lz") | Some("tar.lrz")
                )
                    && matches!(kode, "archive_failed" | "archive_format_unsupported")
                {
                    "null".to_string()
                } else {
                    archive_json(args)
                };
                // Kegagalan akhir sesudah arsip dan
                // pendampingnya jadi membuang keduanya,
                // jadi archive_sha256:null; kegagalan
                // lebih awal menampilkan path rencana
                // persis seperti archive.
                let archive_sha256_gagal = if matches!(
                    kode,
                    "archive_failed"
                        | "archive_format_unsupported"
                        | "bundle_failed"
                        | "template_failed"
                        | "description_failed"
                ) {
                    "null".to_string()
                } else {
                    archive_sha256_json(args)
                };
                json_gagal_gabung(
                    &args.output,
                    kode,
                    &e,
                    &ref_format_json(args),
                    &archive_gagal,
                    &archive_sha256_gagal,
                )
            } else {
                e
            })
        }
    }
}

fn main() -> ExitCode {
    // OsString diimpor supaya argumen non-UTF8 tidak bikin panik di tempat lain.
    let _ = OsString::new();
    // --man dan --completion paling awal, sebelum
    // parser dan pemeriksaan apa pun (lihat
    // man_dari_argumen dan completion_dari_argumen).
    if let Some(kode) = man_dari_argumen() {
        return kode;
    }
    if let Some(kode) = completion_dari_argumen() {
        return kode;
    }
    match real_main() {
        Ok(ringkasan) => {
            // --quiet: ringkasan kosong, stdout 0 byte.
            if !ringkasan.is_empty() {
                println!("{ringkasan}");
            }
            ExitCode::SUCCESS
        }
        Err(e) if e.starts_with("Usage:") || e.starts_with("hiji ") => {
            println!("{e}");
            ExitCode::SUCCESS
        }
        Err(e) if e.starts_with('{') => {
            // Kegagalan --json: stdout tetap satu objek JSON.
            println!("{e}");
            ExitCode::FAILURE
        }
        Err(e) => {
            eprintln!("{e}");
            ExitCode::FAILURE
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{
        KODE_GALAT,
        baca_trailer, bentrok_nama_tujuan, BentrokNama, daftar_codepoint, lipatan_penuh, validasi_nama, buang_duplikat_signoff_manual, json_escape, nama_default, signoff_json,
        signoffs_json, trailers_json,
        co_authors_json, identitas_berlaku, validasi_co_author, validasi_identitas,
        validasi_pesan, validasi_signoff,
        validasi_tanggal,
        validasi_encoding, validasi_origin, validasi_remote, validasi_output_branch, validasi_tag, validasi_tag_message, validasi_trailer,
        bersihkan_pesan, validasi_cleanup, GARIS_GUNTING,
        subjek_bersih, validasi_log, validasi_config, config_json, config_nilai,
        validasi_description, output_di_dalam_sumber, Source, pindai_from,
        normalisasi_shared, izin_shared, shared_config_git, catatan_shared_windows,
        ref_format_sah, klasifikasi_refstorage, validasi_note, notes_json, validasi_reflog_message,
        validasi_depth, baca_depth_trailer, depth_json, validasi_filter, baca_filter_trailer,
        filter_json, validasi_jobs, validasi_timeout, baca_timeout_trailer,
        validasi_retry, jeda_retry, kegagalan_pasti, baca_retry_trailer,
        ip_flag, baca_ref_probe,
        editor_dipilih_dari, isi_awal_editor, proses_pesan_edit,
        warna_aktif, ModeWarna, progress_aktif, baris_progress,
        klasifikasi_pointer_lfs, path_teks_aman, urai_gitlink_submodule,
        submodules_json, urai_symlink, symlinks_json, sha256_hex,
        klasifikasi_target_symlink, pindai_symlink, terapkan_symlink,
        lfs_json, terapkan_lfs, terapkan_submodule, PointerLfs,
        versi_git_sah, versi_git_mendukung_reftable, nilai_refstorage_dari_config,
        buang_awalan_verbatim_windows,
        usage, skrip_completion, FLAG_RESIMI,
        halaman_man, escape_roff, sintaks_flag_man, CONTOH_MAN, TANGGAL_MAN,
        validasi_archive_prefix, format_archive, label_archive, urai_numstat_stat,
        baris_sha256sum, sha256_berkas_hex, Sha256,
        archive_format_tidak_didukung, kompresor_archive, kandidat_kompresor_archive,
        PointerLfsRusak, HasilPindaiLfs, GitlinkSubmodule,
        HasilPindaiSubmodule, EntriSymlink, HasilPindaiSymlink,
    };
    use std::path::Path;


    #[test]
    fn pindai_from_urut_dan_saringan() {
        // Pindaian --from struktural: repo palsu cukup
        // .git/HEAD atau tata letak bare, tanpa git.
        let akar = std::env::temp_dir().join(format!(
            "hiji-tes-from-{}",
            std::process::id()
        ));
        let _ = std::fs::remove_dir_all(&akar);
        let buat = |rel: &str| {
            let d = akar.join(rel);
            std::fs::create_dir_all(d.join(".git")).unwrap();
            std::fs::write(d.join(".git/HEAD"), "ref: refs/heads/main\n").unwrap();
        };
        buat("sumber/zeta");
        buat("sumber/alfa");
        // Bare: HEAD + objects/ + refs/ di anak itu sendiri.
        let bare = akar.join("sumber/gamma.git");
        std::fs::create_dir_all(bare.join("objects")).unwrap();
        std::fs::create_dir_all(bare.join("refs")).unwrap();
        std::fs::write(bare.join("HEAD"), "ref: refs/heads/main\n").unwrap();
        // Folder polos, berkas, dan repo bersarang dilewati.
        std::fs::create_dir_all(akar.join("sumber/polos")).unwrap();
        buat("sumber/polos/bersarang");
        std::fs::write(akar.join("sumber/catatan.txt"), "x").unwrap();
        let sumber = akar.join("sumber").to_string_lossy().to_string();
        let hasil = pindai_from(&sumber).unwrap();
        assert_eq!(
            hasil,
            vec![
                format!("{sumber}/alfa"),
                format!("{sumber}/gamma.git"),
                format!("{sumber}/zeta"),
            ]
        );
        // Kosong dan satu repo ditolak invalid_from.
        std::fs::create_dir_all(akar.join("kosong")).unwrap();
        let kosong = akar.join("kosong").to_string_lossy().to_string();
        assert_eq!(pindai_from(&kosong).unwrap_err().0, "invalid_from");
        std::fs::create_dir_all(akar.join("satu/only/.git")).unwrap();
        std::fs::write(akar.join("satu/only/.git/HEAD"), "ref: refs/heads/main\n").unwrap();
        let satu = akar.join("satu").to_string_lossy().to_string();
        assert_eq!(pindai_from(&satu).unwrap_err().0, "invalid_from");
        // Folder hilang dan bukan folder invalid_from.
        assert_eq!(pindai_from(&format!("{sumber}/tidak-ada")).unwrap_err().0, "invalid_from");
        assert_eq!(
            pindai_from(&format!("{sumber}/catatan.txt")).unwrap_err().0,
            "invalid_from"
        );
        // Symlink ke repo tetangga duplicate_source.
        #[cfg(unix)]
        {
            std::os::unix::fs::symlink(akar.join("sumber/alfa"), akar.join("sumber/dupe")).unwrap();
            assert_eq!(pindai_from(&sumber).unwrap_err().0, "duplicate_source");
        }
        let _ = std::fs::remove_dir_all(&akar);
    }

    #[test]
    fn stat_urai_numstat() {
        let nama = vec!["repo-a".to_string(), "repo-b".to_string()];
        let data = b"3\t0\trepo-a/a.txt\0-\t-\trepo-a/bin.dat\02\t0\trepo-b/b.txt\0";
        let (total, per) = urai_numstat_stat(data, &nama);
        assert_eq!((total.files, total.insertions, total.deletions, total.binary_files), (3, 5, 0, 1));
        assert_eq!((per[0].files, per[0].insertions, per[0].binary_files), (2, 3, 1));
        assert_eq!((per[1].files, per[1].insertions, per[1].binary_files), (1, 2, 0));
        let (total, per) = urai_numstat_stat(b"", &nama);
        assert_eq!(total.files, 0);
        assert_eq!(per[0].files, 0);
    }

    #[test]
    fn versi_git_pola_masuk_akal() {
        for sah in [
            "git version 2.43.0\n",
            "git version 2.43.0.windows.1",
            "git version 2.39.3 (Apple Git-146)",
            "git version 1.7.10",
        ] {
            assert!(versi_git_sah(sah), "{sah}");
        }
        for buruk in [
            "",
            "sampah",
            "git version",
            "git version banana",
            "git version 2",
            "git version 2.x",
            "Git version 2.43.0",
            "git 2.43.0",
        ] {
            assert!(!versi_git_sah(buruk), "{buruk}");
        }
    }

    #[test]
    fn timeout_validasi_dan_trailer() {
        assert_eq!(validasi_timeout("30"), Ok(30));
        assert_eq!(validasi_timeout("1"), Ok(1));
        assert_eq!(validasi_timeout("86400"), Ok(86400));
        for buruk in ["", "0", "-1", "1.5", "abc", "86401", " 30", "+30"] {
            assert!(validasi_timeout(buruk).is_err(), "{buruk}");
        }
        let pesan = "judul\n\nHiji-Source: a main abc\nHiji-Timeout: 30";
        assert_eq!(baca_timeout_trailer(pesan), Some(30));
        assert_eq!(baca_timeout_trailer("judul\n\nHiji-Timeout: ngarang"), None);
        assert_eq!(baca_timeout_trailer("Hiji-Timeout: 30\n\nHiji-Source: a main abc"), None);
        assert_eq!(validasi_retry("0"), Ok(0));
        assert_eq!(validasi_retry("5"), Ok(5));
        assert!(validasi_retry("6").is_err());
        assert!(validasi_retry("-1").is_err());
        assert!(validasi_retry("").is_err());
        assert_eq!(jeda_retry(1), 1);
        assert_eq!(jeda_retry(2), 3);
        assert_eq!(jeda_retry(3), 7);
        assert!(kegagalan_pasti("fatal: Authentication failed"));
        assert!(kegagalan_pasti("repo shallow, riwayatnya kepotong"));
        assert!(!kegagalan_pasti("fatal: unable to connect: Connection timed out"));
        // pembungkus generik git juga muncul di kegagalan
        // sementara, bukan bukti kegagalan pasti
        assert!(!kegagalan_pasti("connection reset\nfatal: Could not read from remote repository."));
        assert_eq!(baca_retry_trailer("judul\n\nHiji-Retry: 2"), Some(2));
        assert_eq!(baca_retry_trailer("judul\n\nHiji-Retry: 9"), None);
        assert_eq!(ip_flag(4), "-4");
        assert_eq!(ip_flag(6), "-6");
        let probe = baca_ref_probe(
            "abc123\trefs/hiji-probe/HEAD\nabc123\trefs/hiji-probe/heads/main\ndef456\trefs/hiji-probe/heads/fitur/x\n",
        );
        assert_eq!(probe.head.as_deref(), Some("abc123"));
        assert_eq!(
            probe.heads,
            vec![
                ("main".to_string(), "abc123".to_string()),
                ("fitur/x".to_string(), "def456".to_string()),
            ]
        );
        let kosong = baca_ref_probe("");
        assert!(kosong.heads.is_empty() && kosong.head.is_none());
    }

    #[test]
    fn nama_dari_url_ssh_dan_https() {
        assert_eq!(nama_default("git@github.com:org/repo.git"), "repo");
        assert_eq!(nama_default("ssh://git@github.com/org/repo.git"), "repo");
        assert_eq!(nama_default("ssh://git@host:2222/org/repo.git"), "repo");
        assert_eq!(nama_default("git@github.com:org/repo"), "repo");
        assert_eq!(nama_default("https://github.com/org/repo.git/"), "repo");
        assert_eq!(nama_default("https://github.com/org/my.repo_v2"), "my.repo_v2");
        assert_eq!(nama_default("/home/user/proyek/undangi"), "undangi");
    }

    #[test]
    fn bentrok_nama_tujuan_kapital_dan_normalisasi() {
        let nama = |daftar: &[&str]| -> Vec<String> {
            daftar.iter().map(|n| n.to_string()).collect()
        };
        // Hanya beda kapital: bentrok kapital,
        // pasangan pertama urutan sumber yang
        // dilaporkan.
        assert_eq!(
            bentrok_nama_tujuan(&nama(&["Foo", "bar", "foo"])),
            Some(("Foo", "foo", BentrokNama::Kapital))
        );
        assert_eq!(
            bentrok_nama_tujuan(&nama(&["foo", "FOO"])),
            Some(("foo", "FOO", BentrokNama::Kapital))
        );
        // Lipatan Unicode, bukan ASCII saja:
        // \u{c4}/\u{e4} dan \u{3a3}/\u{3c3}
        // sama-sama ketangkap.
        assert_eq!(
            bentrok_nama_tujuan(&nama(&["\u{c4}rger", "\u{e4}rger"])),
            Some(("\u{c4}rger", "\u{e4}rger", BentrokNama::Kapital))
        );
        assert_eq!(
            bentrok_nama_tujuan(&nama(&["\u{3a3}", "\u{3c3}"])),
            Some(("\u{3a3}", "\u{3c3}", BentrokNama::Kapital))
        );
        // Sama sesudah normalisasi NFC (sejak
        // 0.80.0): caf\u{e9} precomposed lawan
        // cafe + aksen gabung, dua urutan, dan
        // pasangan di posisi kedua-ketiga dari
        // tiga nama tetap ketangkap.
        assert_eq!(
            bentrok_nama_tujuan(&nama(&["caf\u{e9}", "cafe\u{301}"])),
            Some(("caf\u{e9}", "cafe\u{301}", BentrokNama::Normalisasi))
        );
        assert_eq!(
            bentrok_nama_tujuan(&nama(&["cafe\u{301}", "caf\u{e9}"])),
            Some(("cafe\u{301}", "caf\u{e9}", BentrokNama::Normalisasi))
        );
        assert_eq!(
            bentrok_nama_tujuan(&nama(&["bar", "caf\u{e9}", "cafe\u{301}"])),
            Some(("caf\u{e9}", "cafe\u{301}", BentrokNama::Normalisasi))
        );
        // Contoh lain Ares: \u{c5} lawan A +
        // ring gabung, tanda angstrom U+212B yang
        // ekuivalen kanonis dengan \u{c5}, Hangul
        // suku kata lawan jamo terurai, dan urutan
        // aksen gabung yang tertukar tetap sama
        // sesudah NFC.
        assert_eq!(
            bentrok_nama_tujuan(&nama(&["\u{c5}", "A\u{30a}"])),
            Some(("\u{c5}", "A\u{30a}", BentrokNama::Normalisasi))
        );
        assert_eq!(
            bentrok_nama_tujuan(&nama(&["\u{212b}", "\u{c5}"])),
            Some(("\u{212b}", "\u{c5}", BentrokNama::Normalisasi))
        );
        assert_eq!(
            bentrok_nama_tujuan(&nama(&["\u{ac00}", "\u{1100}\u{1161}"])),
            Some(("\u{ac00}", "\u{1100}\u{1161}", BentrokNama::Normalisasi))
        );
        assert_eq!(
            bentrok_nama_tujuan(&nama(&["a\u{315}\u{300}", "\u{e0}\u{315}"])),
            Some(("a\u{315}\u{300}", "\u{e0}\u{315}", BentrokNama::Normalisasi))
        );
        // Gabungan beda kapital dan normalisasi
        // ikut ditolak sebagai bentrok
        // normalisasi (Tefnut/Isis).
        assert_eq!(
            bentrok_nama_tujuan(&nama(&["\u{c9}", "e\u{301}"])),
            Some(("\u{c9}", "e\u{301}", BentrokNama::NormalisasiDanKapital))
        );
        assert_eq!(
            bentrok_nama_tujuan(&nama(&["CAF\u{c9}", "cafe\u{301}"])),
            Some(("CAF\u{c9}", "cafe\u{301}", BentrokNama::NormalisasiDanKapital))
        );
        // Beda nama beneran: lolos, termasuk
        // caf\u{e9} lawan cafe tanpa aksen
        // (Ares) dan nama NFD tunggal yang tidak
        // bentrok (Apollo: tidak diubah).
        assert_eq!(bentrok_nama_tujuan(&nama(&["Foo", "bar"])), None);
        assert_eq!(bentrok_nama_tujuan(&nama(&["Foo", "Foo-2"])), None);
        assert_eq!(
            bentrok_nama_tujuan(&nama(&["caf\u{e9}", "cafe"])),
            None
        );
        assert_eq!(bentrok_nama_tujuan(&nama(&["cafe\u{301}"])), None);
        assert_eq!(
            bentrok_nama_tujuan(&nama(&["cafe\u{301}", "tujuan-b"])),
            None
        );
        // Ekuivalensi kompatibilitas NFKC antar
        // nama (sejak 0.85.0): ligatur lawan huruf
        // biasa dan lebar penuh lawan ASCII sama
        // persis bentuk NFKC-nya, sedangkan lebar
        // penuh kapital lawan ASCII huruf kecil
        // dan ligatur lawan kapital semua hanya
        // sama sesudah NFKC sekaligus pelipatan
        // kapital.
        assert_eq!(
            bentrok_nama_tujuan(&nama(&["\u{fb01}le", "file"])),
            Some(("\u{fb01}le", "file", BentrokNama::Normalisasi))
        );
        assert_eq!(
            bentrok_nama_tujuan(&nama(&["file", "\u{fb01}le"])),
            Some(("file", "\u{fb01}le", BentrokNama::Normalisasi))
        );
        assert_eq!(
            bentrok_nama_tujuan(&nama(&[
                "\u{ff21}\u{ff30}\u{ff29}",
                "API"
            ])),
            Some((
                "\u{ff21}\u{ff30}\u{ff29}",
                "API",
                BentrokNama::Normalisasi
            ))
        );
        assert_eq!(
            bentrok_nama_tujuan(&nama(&[
                "\u{ff21}\u{ff30}\u{ff29}",
                "api"
            ])),
            Some((
                "\u{ff21}\u{ff30}\u{ff29}",
                "api",
                BentrokNama::NormalisasiDanKapital
            ))
        );
        assert_eq!(
            bentrok_nama_tujuan(&nama(&["\u{fb01}le", "FILE"])),
            Some((
                "\u{fb01}le",
                "FILE",
                BentrokNama::NormalisasiDanKapital
            ))
        );
        // Nama tunggal yang bentuk NFKC-nya
        // berubah dan pasangan yang bentuk
        // NFKC-nya tetap beda: lolos, nama asli
        // tidak ditulis ulang.
        assert_eq!(
            bentrok_nama_tujuan(&nama(&["\u{fb01}le"])),
            None
        );
        assert_eq!(
            bentrok_nama_tujuan(&nama(&[
                "\u{ff21}\u{ff30}\u{ff29}",
                "tujuan-b"
            ])),
            None
        );
        assert_eq!(
            bentrok_nama_tujuan(&nama(&["\u{fb01}le", "files"])),
            None
        );
        // Lipatan kapital penuh (sejak 0.86.0):
        // pasangan yang huruf kecil biasa tidak
        // samakan sekarang bentrok kapital,
        // dua urutan dan di tengah nama.
        assert_eq!(lipatan_penuh("\u{df}"), "ss");
        assert_eq!(lipatan_penuh("\u{1e9e}"), "ss");
        assert_eq!(lipatan_penuh("\u{3c2}"), "\u{3c3}");
        assert_eq!(lipatan_penuh("\u{3a3}"), "\u{3c3}");
        for (a, b) in [
            ("\u{df}", "ss"),
            ("ss", "\u{df}"),
            ("\u{1e9e}", "ss"),
            ("\u{df}", "SS"),
            ("stra\u{df}e", "STRASSE"),
            ("STRASSE", "stra\u{df}e"),
            ("stra\u{df}e", "strasse"),
            ("\u{3c2}", "\u{3c3}"),
            ("\u{3c3}", "\u{3c2}"),
            ("\u{3a3}", "\u{3c2}"),
            ("\u{3c2}", "\u{3a3}"),
            ("\u{3bf}\u{3a3}", "\u{3bf}\u{3c3}"),
            ("\u{3bf}\u{3a3}", "\u{3bf}\u{3c2}"),
            // Lipatan penuh lain: iota subscript
            // Yunani dan Cherokee kapital/kecil
            // sama-sama satu nama sesudah lipatan.
            ("\u{1fb3}", "\u{3b1}\u{3b9}"),
            ("\u{1f88}", "\u{1f00}\u{3b9}"),
            ("\u{13a0}", "\u{ab70}"),
        ] {
            assert_eq!(
                bentrok_nama_tujuan(&nama(&[a, b])),
                Some((a, b, BentrokNama::Kapital)),
                "{a} lawan {b}"
            );
        }
        // Pasangan yang juga butuh NFKC buat jadi
        // sama tetap bentrok normalisasi, tidak
        // digeser jadi bentrok kapital: lebar
        // penuh SS lawan \u{df}, ligatur lawan
        // kapital semua, mu mikro lawan Mu
        // kapital, s panjang lawan S kapital.
        for (a, b) in [
            ("\u{ff33}\u{ff33}", "\u{df}"),
            ("\u{fb01}le", "FILE"),
            ("\u{b5}", "\u{39c}"),
            ("\u{17f}", "S"),
        ] {
            assert_eq!(
                bentrok_nama_tujuan(&nama(&[a, b])),
                Some((a, b, BentrokNama::NormalisasiDanKapital)),
                "{a} lawan {b}"
            );
        }
        // Nama tunggal \u{df}/\u{3c2} dan pasangan
        // yang bentuk lipatannya tetap beda:
        // lolos, nama asli tidak ditulis ulang.
        assert_eq!(bentrok_nama_tujuan(&nama(&["\u{df}"])), None);
        assert_eq!(bentrok_nama_tujuan(&nama(&["\u{3c2}"])), None);
        assert_eq!(
            bentrok_nama_tujuan(&nama(&["\u{df}", "\u{3c2}"])),
            None
        );
        assert_eq!(
            bentrok_nama_tujuan(&nama(&["\u{df}", "sss"])),
            None
        );
        assert_eq!(
            bentrok_nama_tujuan(&nama(&["stra\u{df}e", "strase"])),
            None
        );
        assert_eq!(
            bentrok_nama_tujuan(&nama(&["\u{3c2}", "\u{3c3}x"])),
            None
        );
        // Confusable tabel terbatas (0.87.0):
        // a Kiril lawan a Latin bentrok, nama
        // Kiril utuh tanpa pasangan lolos, dan
        // pasangan di luar tabel tetap lolos.
        assert_eq!(
            bentrok_nama_tujuan(&nama(&["\u{430}pi", "api"])),
            Some(("\u{430}pi", "api", BentrokNama::Confusable))
        );
        assert_eq!(
            bentrok_nama_tujuan(&nama(&["\u{3bf}mega", "omega"])),
            Some(("\u{3bf}mega", "omega", BentrokNama::Confusable))
        );
        assert_eq!(
            bentrok_nama_tujuan(&nama(&["\u{430}\u{43f}\u{438}", "api"])),
            None
        );
        assert_eq!(
            bentrok_nama_tujuan(&nama(&["\u{430}pi", "web"])),
            None
        );
        // Sama persis bukan bentrok di sini: kode
        // duplikat/bentrok persis yang bicara
        // lebih dulu, fungsi ini diam.
        assert_eq!(bentrok_nama_tujuan(&nama(&["Foo", "Foo"])), None);
        assert_eq!(
            bentrok_nama_tujuan(&nama(&["caf\u{e9}", "caf\u{e9}"])),
            None
        );
        // Code point buat pesan galat: glyph NFC
        // dan NFD tampak sama, daftar ini yang
        // membedakannya (Fuxi/Isis).
        assert_eq!(
            daftar_codepoint("caf\u{e9}"),
            "U+0063 U+0061 U+0066 U+00E9"
        );
        assert_eq!(
            daftar_codepoint("cafe\u{301}"),
            "U+0063 U+0061 U+0066 U+0065 U+0301"
        );
    }

    #[test]
    fn versi_unicode_tabel_normalisasi() {
        // README menyebut versi Unicode tabel NFKC
        // apa adanya; naikkan crate berarti tes
        // ini gagal dan README wajib ikut
        // diperbarui pada perubahan yang sama.
        assert_eq!(unicode_normalization::UNICODE_VERSION, (18, 0, 0));
    }

    #[test]
    fn versi_unicode_tabel_lipatan() {
        // README menyebut versi Unicode tabel
        // lipatan kapital penuh apa adanya;
        // naikkan crate berarti tes ini gagal
        // dan README wajib ikut diperbarui pada
        // perubahan yang sama.
        assert_eq!(caseless::UNICODE_VERSION, (16, 0, 0));
    }

    #[test]
    fn nama_folder_tidak_portabel() {
        // Ditolak buat gabungan baru (portabel):
        // .git kapitalisasi apa pun, cadangan
        // Windows termasuk berekstensi, berakhir
        // titik/spasi.
        for rusak in [
            ".git", ".GIT", ".Git", "CON", "con", "con.txt", "Con.TXT",
            "PRN", "AUX", "NUL", "nul.tar.gz", "COM1", "com9", "LPT1",
            "LPT9", "lpt9.txt", "foo.", "foo ", "con.", "CON ",
            "a<b", "a>b", "a:b", "a\"b", "a|b", "a?b", "a*b",
            "<", "CONIN$", "conin$", "ConOut$.txt", "conout$.tar.gz",
            "a\u{1}b", "api\u{200b}", "\u{202e}api", "a\u{2066}b",
            "a\u{61c}b", "a\u{200e}b", "a\u{2060}b", "\u{feff}api",
            "\u{200c}api", "api\u{200d}",
            "a\u{ad}b", "a\u{34f}b", "a\u{115f}b", "a\u{1160}b",
            "a\u{17b4}b", "a\u{17b5}b", "a\u{180b}b", "a\u{180f}b",
            "a\u{206a}b", "a\u{206f}b", "a\u{3164}b", "a\u{ffa0}b",
            "\u{fe00}api", "\u{fe0f}api", "\u{e0100}api",
            "\u{e01ef}api", "a \u{fe0f}", "a-\u{fe0f}b",
            "a.\u{fe0f}b", "a_\u{fe0f}b",
            "\u{2764}\u{fe0f}\u{fe0f}", "a\u{200c}\u{fe0f}b",
            "\u{301}api", "a \u{301}", "a-\u{301}b",
            "a.\u{301}b", "a_\u{301}b",
            // Menjadi .git/cadangan sesudah NFKC
            // (sejak 0.83.0), termasuk berekstensi.
            "\u{ff23}\u{ff2f}\u{ff2e}",
            "\u{ff43}\u{ff4f}\u{ff4e}",
            "C\u{ff2f}N",
            "\u{ff23}\u{ff2f}\u{ff2e}.txt",
            "\u{ff23}\u{ff2f}\u{ff2e}\u{ff0e}txt",
            "COM\u{b9}", "COM\u{b9}.log",
            "\u{ff2c}\u{ff30}\u{ff34}\u{ff19}",
            "\u{ff23}\u{ff2f}\u{ff2e}\u{ff29}\u{ff2e}\u{ff04}",
            "CONIN\u{ff04}",
            "\u{ff0e}\u{ff47}\u{ff49}\u{ff54}",
            "\u{24b8}\u{24c4}\u{24c3}",
            "\u{1d402}\u{1d40e}\u{1d40d}",
            // Bentuk NFKC mengandung karakter
            // terlarang Windows atau berakhir
            // titik/spasi (sejak 0.84.0, masukan
            // Tefnut): lebar penuh dan bentuk
            // kecil lain yang terurai ke karakter
            // terlarang, garis miring yang
            // membentuk lintasan, dan ekor titik/
            // spasi hasil normalisasi.
            "a\u{ff1f}b", "a\u{ff0e}",
            "a\u{ff0f}..\u{ff0f}.git",
            "a\u{ff1c}b", "a\u{ff1e}b", "a\u{ff1a}b",
            "a\u{ff02}b", "a\u{ff5c}b", "a\u{ff0a}b",
            "a\u{ff3c}b", "a\u{ff0f}b",
            "\u{fe68}a", "a\u{fe56}b",
            "repo\u{3000}", "a\u{2025}", "a\u{2026}",
            "\u{ff0e}\u{ff0e}",
        ] {
            assert!(validasi_nama(rusak, "1", true).is_err(), "{rusak:?}");
        }
        // Lolos: mirip tapi bukan cadangan persis.
        // COM0/LPT0 lolos karena daftar Win32 hanya
        // COM1-9/LPT1-9, COM\u{b9}\u{2070} menjadi
        // COM10 sesudah NFKC, dan nama lebar
        // penuh/beraksen yang hasil NFKC-nya bukan
        // cadangan tetap lolos apa adanya.
        for sah in [
            "console", "com10", "COM0", "LPT0", ".github", ".gitmodules",
            "git", "con-2", "auxiliary", "com", "lpt", "foo.bar",
            "con-foo", "conin", "conout", "conin$backup", "my-conin$",
            "repo saya", "caf\u{e9}", "\u{65e5}\u{672c}\u{8a9e}",
            "repo (1)", "a$b+c=d,e;f[g]@h#i%j!k~l'm",
            "\u{ff52}\u{ff45}\u{ff50}\u{ff4f}",
            // Lebar penuh yang hasil NFKC-nya sah
            // tetap lolos apa adanya (0.84.0),
            // termasuk spasi ideografik di tengah
            // yang menjadi spasi biasa di tengah.
            "\u{ff41}\u{ff42}\u{ff43}-\u{ff11}\u{ff12}\u{ff13}",
            "a\u{ff0d}b", "repo\u{3000}saya",
            "\u{ff43}\u{ff41}\u{ff46}\u{e9}",
            "COM\u{b9}\u{2070}", "LPT\u{b9}\u{2070}",
            "\u{ff23}\u{ff2f}\u{ff2d}\u{ff10}",
            "\u{ff23}\u{ff2f}\u{ff2e}\u{ff33}",
            "\u{fb01}le", "\u{e9}\u{e9}",
            "a\u{200c}b", "a\u{200d}b",
            "a\u{fe0f}", "\u{2764}\u{fe0f}",
            "cafe\u{301}", "re\u{301}sume\u{301}",
            "tie\u{302}\u{301}ng",
            "\u{845b}\u{e0100}", "\u{3b1}\u{3b2}\u{3b3}",
        ] {
            assert!(validasi_nama(sah, "1", true).is_ok(), "{sah:?}");
        }
        // Nama turunan URL sesudah satu akhiran
        // .git sah dilepas tetap tertangkap kalau
        // hasilnya nama cadangan (Fuxi).
        assert_eq!(nama_default("https://contoh.invalid/org/CON.git"), "CON");
        assert!(validasi_nama(
            &nama_default("https://contoh.invalid/org/CON.git"),
            "1",
            true
        )
        .is_err());
        assert!(validasi_nama(
            &nama_default("https://contoh.invalid/org/con.txt.git"),
            "1",
            true
        )
        .is_err());
        // Nama turunan yang sudah direduksi
        // penurunan lama tetap seperti
        // sebelumnya (0.84.0): karakter lebar
        // penuh terlarang di nama repo menjadi
        // '-' sebelum diperiksa, jadi hasil
        // akhirnya sah dan tidak ditolak ulang.
        assert_eq!(
            nama_default("https://contoh.invalid/org/a\u{ff1f}b.git"),
            "a-b"
        );
        assert!(validasi_nama(
            &nama_default("https://contoh.invalid/org/a\u{ff1f}b.git"),
            "1",
            true
        )
        .is_ok());
        assert!(validasi_nama(
            &nama_default("a\u{ff0f}..\u{ff0f}.git"),
            "1",
            true
        )
        .is_ok());
        // --verify tidak ikut pemeriksaan portabel:
        // hasil lama apa adanya tetap bisa
        // diverifikasi, kecuali penolakan lama
        // yang persis ".git" tetap berlaku.
        for lama in [".GIT", "CON", "con.txt", "foo.", "foo ", "a<b", "CONIN$", "api\u{200b}", "a\u{3164}b", "\u{fe0f}api", "\u{ff23}\u{ff2f}\u{ff2e}", "COM\u{b9}", "\u{ff0e}\u{ff47}\u{ff49}\u{ff54}", "a\u{ff1f}b", "a\u{ff0e}", "a\u{ff0f}..\u{ff0f}.git"] {
            assert!(validasi_nama(lama, "1", false).is_ok(), "{lama:?}");
        }
        assert!(validasi_nama(".git", "1", false).is_err());
        // Pesan galat NFKC menyebut nama asli dan
        // bentuk hasil normalisasinya.
        for (nama, bentuk) in [
            ("\u{ff23}\u{ff2f}\u{ff2e}", "CON"),
            ("COM\u{b9}.log", "COM1.log"),
            ("\u{ff0e}\u{ff47}\u{ff49}\u{ff54}", ".git"),
            // Karakter terlarang/ekor titik-spasi
            // sesudah NFKC (0.84.0) juga menyebut
            // nama asli dan bentuk NFKC-nya.
            ("a\u{ff1f}b", "a?b"),
            ("a\u{ff0e}", "a."),
            ("a\u{ff0f}..\u{ff0f}.git", "a/../.git"),
            ("repo\u{3000}", "repo "),
        ] {
            let galat = validasi_nama(nama, "1", true).unwrap_err();
            assert!(galat.contains(nama), "{galat}");
            assert!(galat.contains(bentuk), "{galat}");
            assert!(galat.contains("NFKC"), "{galat}");
        }
        // Yang sudah ditolak aturan lama tetap
        // dapat pesan lama persis, tidak didobel
        // pesan NFKC yang membingungkan (0.84.0):
        // karakter terlarang mentah dan titik
        // ekor mentah menang walau bentuk NFKC
        // namanya juga bermasalah.
        for lama in ["a?b", "foo.", "foo ", "\u{ff41}?\u{ff42}", "a\u{ff1f}b."] {
            let galat = validasi_nama(lama, "1", true).unwrap_err();
            assert!(!galat.contains("NFKC"), "{galat}");
        }
    }

    #[test]
    fn json_escape_aman() {
        assert_eq!(json_escape("a\"b\\c\nd"), "a\\\"b\\\\c\\nd");
        assert_eq!(json_escape("biasa saja"), "biasa saja");
    }

    #[test]
    fn pesan_kustom_validasi() {
        assert_eq!(validasi_pesan("  gabung buat rilis  ", false).unwrap(), "gabung buat rilis");
        assert_eq!(
            validasi_pesan("judul\n\nisi multi-baris", false).unwrap(),
            "judul\n\nisi multi-baris"
        );
        assert!(validasi_pesan("", false).is_err());
        assert!(validasi_pesan("   \n  ", false).is_err());
        // --allow-empty-message hanya mengizinkan
        // kekosongan: kosong/spasi jadi string kosong
        // persis, isi tetap utuh ter-trim.
        assert_eq!(validasi_pesan("", true).unwrap(), "");
        assert_eq!(validasi_pesan("   \n\t ", true).unwrap(), "");
        assert_eq!(validasi_pesan("  judul  ", true).unwrap(), "judul");
        assert!(validasi_pesan("judul\n\nHiji-Source: a main abc", false).is_err());
        assert!(validasi_pesan("  Hiji-Source: a main abc", false).is_err());
        // trailer palsu dan karakter kontrol tetap
        // ditolak walau kekosongan diizinkan; baris
        // baru dan tab tetap sah.
        assert!(validasi_pesan("judul\n\nHiji-Source: a main abc", true).is_err());
        assert!(validasi_pesan("kontrol\u{7}bel", true).is_err());
        assert!(validasi_pesan("kontrol\u{7}bel", false).is_err());
        assert!(validasi_pesan("\u{7}", true).is_err());
        assert!(validasi_pesan("judul\n\nisi\ttab", true).is_ok());
        // menyebut trailer di tengah kalimat bukan baris trailer
        assert!(validasi_pesan("catatan soal Hiji-Source: tetap otomatis", false).is_ok());
        assert!(validasi_pesan(&"x".repeat(10_001), false).is_err());
        assert!(validasi_pesan(&"x".repeat(10_001), true).is_err());
    }

    #[test]
    fn origin_validasi() {
        for sah in [
            "https://github.com/org/merged.git",
            "https://pengguna@github.com/org/merged.git",
            "ssh://git@github.com/org/merged.git",
            "git@github.com:org/merged.git",
            "git://github.com/org/merged.git",
            "file:///tmp/merged.git",
            "/tmp/merged.git",
            "../merged.git",
        ] {
            assert!(validasi_origin(sah).is_ok(), "{sah}");
        }
        for rusak in [
            "",
            "-https://github.com/org/merged.git",
            "https://github.com/org/merged repo.git",
            "https://pengguna:sandi@github.com/org/merged.git",
            "ext::sh -c sesuatu",
            "fd::17",
            "ftp://github.com/org/merged.git",
            "https:///org/merged.git",
        ] {
            assert!(validasi_origin(rusak).is_err(), "{rusak}");
        }
        assert!(validasi_origin(&"x".repeat(2049)).is_err());
    }

    #[test]
    fn remote_validasi() {
        let sah = |daftar: &[&str]| {
            validasi_remote(
                &daftar.iter().map(|v| v.to_string()).collect::<Vec<_>>(),
                false,
            )
        };
        // Urutan flag dipertahankan, pisah hanya di "="
        // pertama sehingga url boleh berisi "=".
        assert_eq!(
            sah(&[
                "upstream=https://contoh.id/repo.git?x=1",
                "mirror=git@github.com:org/cermin.git",
            ])
            .unwrap(),
            vec![
                (
                    "upstream".to_string(),
                    "https://contoh.id/repo.git?x=1".to_string()
                ),
                (
                    "mirror".to_string(),
                    "git@github.com:org/cermin.git".to_string()
                ),
            ]
        );
        for entri in [
            "a=http://contoh.id/repo.git",
            "a=ssh://git@contoh.id/repo.git",
            "a=git://contoh.id/repo.git",
            "a=git@contoh.id:org/repo.git",
            "a=/abs/repo.git",
            "a=./rel/repo.git",
            "a=../rel/repo.git",
            "a=~/rel/repo.git",
            "origin=https://contoh.id/repo.git",
            "x_y-z.1=https://contoh.id/repo.git",
        ] {
            assert!(sah(&[entri]).is_ok(), "{entri}");
        }
        for entri in [
            "tanpa-sama-dengan",
            "=https://contoh.id/repo.git",
            "kosong=",
            "-buruk=https://contoh.id/repo.git",
            ".buruk=https://contoh.id/repo.git",
            "_buruk=https://contoh.id/repo.git",
            "buruk..nama=https://contoh.id/repo.git",
            "buruk.lock=https://contoh.id/repo.git",
            "buruk/nama=https://contoh.id/repo.git",
            "a=ext::perintah",
            "a=file:///tmp/repo.git",
            "a=file:/tmp/repo.git",
            "a=ftp://contoh.id/repo.git",
            "a=https://pengguna:sandi@contoh.id/repo.git",
            "a=https://token@contoh.id/repo.git",
            "a=http://pengguna@contoh.id/repo.git",
            "a=ssh://pengguna:sandi@contoh.id/repo.git",
            "a=https://contoh.id/repo.git?token=rahasia",
            "a=https://contoh.id/repo.git?access_token=rahasia",
            "a=https://contoh.id/repo.git?password=rahasia",
            "a=https://contoh.id/repo.git?TOKEN=rahasia",
            "a=-https://contoh.id/repo.git",
            "a==https://contoh.id/repo.git",
            "a=https://contoh.id/repo spasi.git",
            "a=https://contoh.id/repo\t.git",
            "a=repo-telanjang.git",
            "a=rel/path.git",
            "a=host:path.git",
            "a=~pengguna/repo.git",
            "a=//contoh.id/repo.git",
        ] {
            let (kode, _) = sah(&[entri]).unwrap_err();
            assert_eq!(kode, "invalid_remote", "{entri}");
        }
        // Duplikat tidak peka kapitalisasi.
        let (kode, _) = sah(&[
            "upstream=https://contoh.id/a.git",
            "UPSTREAM=https://contoh.id/b.git",
        ])
        .unwrap_err();
        assert_eq!(kode, "duplicate_remote");
        // --remote origin=... bareng --origin bentrok.
        let (kode, _) = validasi_remote(
            &["Origin=https://contoh.id/repo.git".to_string()],
            true,
        )
        .unwrap_err();
        assert_eq!(kode, "duplicate_remote");
    }

    #[test]
    fn output_branch_validasi() {
        for sah in ["main", "develop", "rilis/0.16", "gabungan-repo-a", "fitur/gabung"] {
            assert!(validasi_output_branch(sah).is_ok(), "{sah}");
        }
        for rusak in [
            "", "rilis 0.16", "rilis..baru", "/rilis", "rilis/", "rilis//baru",
            "rilis.lock", "HEAD", "head", "@", "a@{b}", "-rilis", "refs/heads/main",
            ".rilis", "rilis.", "a~b", "a^b", "a:b", "a?b", "a*b", "a[b", "a\\b",
        ] {
            assert!(validasi_output_branch(rusak).is_err(), "{rusak}");
        }
        assert!(validasi_output_branch(&"x".repeat(256)).is_err());
    }

    #[test]
    fn tag_message_validasi() {
        for sah in ["Rilis 0.24.0", "baris satu\n\nbaris dua\ttab", "-foo"] {
            assert!(validasi_tag_message(sah).is_ok(), "{sah}");
        }
        assert!(validasi_tag_message(&"x".repeat(4096)).is_ok());
        for rusak in [
            "", "   ", "\n\t ", "Hiji-Source: folder abc", "  hiji-source: folder abc",
            "pesan\nHIJI-SOURCE: folder abc", "kontrol\u{7}bel",
        ] {
            assert!(validasi_tag_message(rusak).is_err(), "{rusak:?}");
        }
        assert!(validasi_tag_message(&"x".repeat(4097)).is_err());
    }

    #[test]
    fn encoding_validasi() {
        for sah in [
            "utf-8", "UTF-8", "utf_8", "Shift_JIS", "shift-jis", "iso-8859-1",
            "ISO-8859-15", "windows-1252", "gb18030", "big5", "koi8-u",
            "us-ascii", "ascii", "utf-32be", "euc-kr",
        ] {
            assert!(validasi_encoding(sah).is_ok(), "{sah}");
        }
        for rusak in [
            "", "utf 8", "utf-8\n", "kontrol\u{7}", "ngarang-xyz",
            "iso-8859-12", "iso-8859-16", "windows-1259", "utf-7",
        ] {
            assert!(validasi_encoding(rusak).is_err(), "{rusak:?}");
        }
        assert!(validasi_encoding(&"x".repeat(65)).is_err());
    }

    #[test]
    fn cleanup_validasi() {
        for sah in ["default", "strip", "whitespace", "verbatim", "scissors"] {
            assert!(validasi_cleanup(sah).is_ok(), "{sah}");
        }
        for rusak in ["", "STRIP", "Strip", "always", "on-success", "strip ", " strip", "ngarang"] {
            assert!(validasi_cleanup(rusak).is_err(), "{rusak:?}");
        }
    }

    #[test]
    fn cleanup_bersihkan_pesan() {
        let mentah = "# komentar awal\njudul  \nperbaiki #123\n\n\n# komentar tengah\nisi\t \n\n\n";
        // strip: komentar dibuang, # tengah baris utuh,
        // spasi akhir dibuang, kosong dirapatkan/dibuang
        // di tepi, berakhir tepat satu newline.
        assert_eq!(
            bersihkan_pesan(mentah, "strip"),
            "judul\nperbaiki #123\n\nisi\n"
        );
        // whitespace dan default: komentar dipertahankan.
        let harap_ws = "# komentar awal\njudul\nperbaiki #123\n\n# komentar tengah\nisi\n";
        assert_eq!(bersihkan_pesan(mentah, "whitespace"), harap_ws);
        assert_eq!(bersihkan_pesan(mentah, "default"), harap_ws);
        // verbatim: persis, newline akhir ditambah bila belum ada.
        assert_eq!(bersihkan_pesan(mentah, "verbatim"), mentah);
        assert_eq!(bersihkan_pesan("judul  \n# komentar", "verbatim"), "judul  \n# komentar\n");
        assert_eq!(bersihkan_pesan("\n\n  judul\n\n\n", "verbatim"), "\n\n  judul\n\n\n");
        // scissors: dari garis gunting ke bawah dibuang,
        // sisanya strip; beda dari strip yang hanya
        // membuang baris komentarnya saja.
        let gunting = format!("judul\n# catatan\n{GARIS_GUNTING}\ndiff yang dibuang\n# komentar bawah\n");
        assert_eq!(bersihkan_pesan(&gunting, "scissors"), "judul\n");
        assert_eq!(
            bersihkan_pesan(&gunting, "strip"),
            "judul\ndiff yang dibuang\n"
        );
        // Di mode lain garis gunting baris komentar biasa:
        // whitespace mempertahankannya dan isi di bawahnya.
        assert_eq!(
            bersihkan_pesan(&gunting, "whitespace"),
            format!("judul\n# catatan\n{GARIS_GUNTING}\ndiff yang dibuang\n# komentar bawah\n")
        );
        // Komentar semua di strip/scissors jadi kosong;
        // whitespace mempertahankannya.
        assert_eq!(bersihkan_pesan("# satu\n# dua\n", "strip"), "");
        assert_eq!(bersihkan_pesan("# satu\n# dua\n", "whitespace"), "# satu\n# dua\n");
        assert_eq!(bersihkan_pesan(&format!("{GARIS_GUNTING}\nisi\n"), "scissors"), "");
        // Baris berisi spasi saja jadi baris kosong lalu dirapatkan.
        assert_eq!(bersihkan_pesan("judul\n   \n\t\nisi\n", "strip"), "judul\n\nisi\n");
        // # sesudah spasi awal bukan komentar.
        assert_eq!(bersihkan_pesan("judul\n  # bukan komentar\n", "strip"), "judul\n  # bukan komentar\n");
    }

    #[test]
    fn tag_validasi() {
        for sah in ["rilis-2026.12", "v1.0", "rilis/2026.12", "a{b}", "a]b", "@", "head/foo", "Main"] {
            assert!(validasi_tag(sah, "main").is_ok(), "{sah}");
        }
        for rusak in [
            "", "ada spasi", "tab\tdi", "a~1", "a^1", "a:b", "a?b", "a*b", "a[b", "a\\b",
            "a..b", "a@{b}", "/depan", "belakang/", "a//b", ".depan", "a/.titik",
            "a.lock", "a/b.lock/c", "akhir.", "HEAD", "head", "Head", "-strip",
            "refs/tags/v1", "main",
        ] {
            assert!(validasi_tag(rusak, "main").is_err(), "{rusak}");
        }
        assert!(validasi_tag(&"x".repeat(255), "main").is_ok());
        assert!(validasi_tag(&"x".repeat(256), "main").is_err());
        // sama dengan branch output kustom juga ditolak,
        // main sah kalau branch outputnya bukan main
        assert!(validasi_tag("develop", "develop").is_err());
        assert!(validasi_tag("main", "develop").is_ok());
    }

    #[test]
    fn tanggal_validasi() {
        assert_eq!(
            validasi_tanggal("1970-01-01T00:00:00Z", "--date").unwrap(),
            ("1970-01-01T00:00:00+00:00".to_string(), 0, "+0000".to_string())
        );
        // 2026-12-27T01:01:00+07:00 = 2026-12-26T18:01:00Z
        assert_eq!(
            validasi_tanggal("2026-12-27T01:01:00+07:00", "--date").unwrap().1,
            validasi_tanggal("2026-12-26T18:01:00Z", "--date").unwrap().1
        );
        assert!(validasi_tanggal("2024-02-29T12:00:00Z", "--date").is_ok());
        for buruk in [
            "",
            "2026-12-27",
            "2026-12-27T01:01:00",
            "2026-02-30T01:01:00Z",
            "2023-02-29T01:01:00Z",
            "2026-13-01T01:01:00Z",
            "2026-12-27T24:01:00Z",
            "2026-12-27T01:01:60Z",
            "2026-12-27T01:01:00+0700",
            "1969-12-31T23:59:59Z",
            "1970-01-01T00:30:00+01:00",
            "besok pagi",
            "2026-12-27T01:01:00+24:00",
            "2026-12-27 01:01:00+07:00",
            "2026-12-27t01:01:00z",
            "2026-12-31T23:59:60+07:00",
        ] {
            assert!(validasi_tanggal(buruk, "--date").is_err(), "{buruk}");
        }
    }

    #[test]
    fn author_validasi() {
        assert_eq!(
            validasi_identitas("--author", "Nama Kamu <kamu@example.com>").unwrap(),
            ("Nama Kamu".to_string(), "kamu@example.com".to_string())
        );
        assert_eq!(
            validasi_identitas("--committer", "  Sinta \u{1f338} <sinta+rilis@sub.example.co.id>  ").unwrap().1,
            "sinta+rilis@sub.example.co.id"
        );
        assert!(validasi_identitas("--author", "Hiji <hiji@localhost>").is_ok());
        for buruk in [
            "",
            "Nama Kamu",
            "Nama Kamu kamu@example.com",
            "<kamu@example.com>",
            "Nama <bukan-email>",
            "Nama <a@b@c.com>",
            "Nama <@example.com>",
            "Nama <kamu@>",
            "Nama <kamu@example..com>",
            "Nama <kamu spasi@example.com>",
            "Nama <kamu@example.com> sisa",
            "Nama\nBaru <kamu@example.com>",
            "Nama <kamu@example.com",
        ] {
            assert!(validasi_identitas("--committer", buruk).is_err(), "{buruk}");
        }
    }

    #[test]
    fn trailer_kustom_validasi() {
        let mentah = |daftar: &[&str]| {
            daftar.iter().map(|s| s.to_string()).collect::<Vec<_>>()
        };
        // urutan dan kunci dobel dipertahankan, nilai boleh berisi =
        assert_eq!(
            validasi_trailer(&mentah(&[
                "Rilis=0.12.0",
                "Peninjau=Sinta <sinta@example.com>",
                "Peninjau=Bima <bima@example.com>",
                "Catatan=a=b",
            ]))
            .unwrap(),
            vec![
                ("Rilis".to_string(), "0.12.0".to_string()),
                (
                    "Peninjau".to_string(),
                    "Sinta <sinta@example.com>".to_string()
                ),
                (
                    "Peninjau".to_string(),
                    "Bima <bima@example.com>".to_string()
                ),
                ("Catatan".to_string(), "a=b".to_string()),
            ]
        );
        assert_eq!(validasi_trailer(&[]).unwrap(), Vec::new());
        assert_eq!(trailers_json(&[]), "[]");
        assert_eq!(
            trailers_json(&[("Rilis".to_string(), "0.12.0".to_string())]),
            "[{\"key\":\"Rilis\",\"value\":\"0.12.0\"}]"
        );
        // batas persis masih sah: kunci 64, nilai 512, 16 trailer,
        // total 4096 (8 x "K=" + 510 karakter = 8 x 512)
        assert!(validasi_trailer(&mentah(&[&format!("{}=nilai", "K".repeat(64))])).is_ok());
        assert!(validasi_trailer(&mentah(&[&format!("Kunci={}", "x".repeat(512))])).is_ok());
        let enam_belas: Vec<String> = (1..=16).map(|i| format!("Kunci{i}=nilai")).collect();
        assert!(validasi_trailer(&enam_belas).is_ok());
        let total_pas: Vec<String> = (0..8).map(|_| format!("K={}", "x".repeat(510))).collect();
        assert!(validasi_trailer(&total_pas).is_ok());
        let mut total_lewat = total_pas.clone();
        total_lewat[0].push('x');
        assert!(validasi_trailer(&total_lewat).is_err());
        let tujuh_belas: Vec<String> = (1..=17).map(|i| format!("Kunci{i}=nilai")).collect();
        assert!(validasi_trailer(&tujuh_belas).is_err());
        for buruk in [
            "tanpa-sama-dengan",
            "=nilai",
            "1Kunci=nilai",
            "-Kunci=nilai",
            "Kunci_rusak=nilai",
            "Kunci rusak=nilai",
            "Kunci=",
            "Kunci= nilai",
            "Kunci=nilai\nbaris-baru",
            "Kunci=nilai\rbaris",
            "Kunci=nilai\tbukan-spasi",
            "Kunci=nilai\u{1}",
            // namespace Hiji- kapitalisasi apa pun dicadangkan
            "Hiji-Source=palsu",
            "hiji-source=palsu",
            "HIJI-APA-SAJA=palsu",
            "HiJi-X=palsu",
        ] {
            assert!(
                validasi_trailer(&mentah(&[buruk])).is_err(),
                "{buruk:?}"
            );
        }
        assert!(validasi_trailer(&mentah(&[&format!("{}=nilai", "K".repeat(65))])).is_err());
        assert!(validasi_trailer(&mentah(&[&format!("Kunci={}", "x".repeat(513))])).is_err());
        // satu yang rusak di antara yang sah tetap menggagalkan semua
        assert!(validasi_trailer(&mentah(&["Rilis=0.12.0", "Hiji-Source=palsu"])).is_err());
    }

    #[test]
    fn trailer_folder_boleh_spasi() {
        let pesan = "Hiji: gabung repo a dan b\n\nHiji-Source: folder saya main 0123456789abcdef0123456789abcdef01234567\nHiji-Source: b fitur/x fedcba9876543210fedcba9876543210fedcba98\n";
        let t = baca_trailer(pesan);
        assert_eq!(t.len(), 2);
        assert_eq!(t[0].0, "folder saya");
        assert_eq!(t[0].1, "main");
        assert_eq!(t[1].1, "fitur/x");
        assert!(baca_trailer("tidak ada trailer").is_empty());
        // trailer di badan pesan, bukan footer: bukan acuan
        assert!(baca_trailer(
            "judul\n\nHiji-Source: a main 0123456789abcdef0123456789abcdef01234567\n\nparagraf penutup"
        )
        .is_empty());
        // folder kabur ditolak
        assert!(baca_trailer(
            "judul\n\nHiji-Source: ../a main 0123456789abcdef0123456789abcdef01234567"
        )
        .is_empty());
        assert!(baca_trailer("Hiji-Source: a main bukanhex!").is_empty());
        // trailer kustom sebelum blok Hiji-Source diabaikan verify
        let dengan_kustom = "Hiji: gabung repo a dan b\n\nRilis: 0.12.0\nCo-authored-by: Sinta <sinta@example.com>\nHiji-Source: a main 0123456789abcdef0123456789abcdef01234567\nHiji-Source: b main fedcba9876543210fedcba9876543210fedcba98\n";
        let t = baca_trailer(dengan_kustom);
        assert_eq!(t.len(), 2);
        assert_eq!(t[0].0, "a");
        assert_eq!(t[1].0, "b");
    }

    #[test]
    fn signoff_validasi() {
        let mentah = |daftar: &[&str]| {
            daftar.iter().map(|s| Some(s.to_string())).collect::<Vec<_>>()
        };
        // urutan dipertahankan, duplikat persis jadi satu, trim tepi
        assert_eq!(
            validasi_signoff(&mentah(&[
                "Penulis <penulis@example.com>",
                " Peninjau <peninjau@example.com> ",
                "Penulis <penulis@example.com>",
            ]), None)
            .unwrap(),
            vec![
                "Penulis <penulis@example.com>".to_string(),
                "Peninjau <peninjau@example.com>".to_string(),
            ]
        );
        assert_eq!(validasi_signoff(&[], None).unwrap(), Vec::<String>::new());
        assert_eq!(signoffs_json(&[]), "[]");
        assert_eq!(
            signoffs_json(&["Penulis <penulis@example.com>".to_string()]),
            "[\"Penulis <penulis@example.com>\"]"
        );
        // field signoff: baris trailer persis, null tanpa flag
        assert_eq!(signoff_json(&[]), "null");
        assert_eq!(
            signoff_json(&["Penulis <penulis@example.com>".to_string()]),
            "\"Signed-off-by: Penulis <penulis@example.com>\""
        );
        assert_eq!(
            signoff_json(&[
                "Penulis <penulis@example.com>".to_string(),
                "Peninjau <peninjau@example.com>".to_string(),
            ]),
            "\"Signed-off-by: Penulis <penulis@example.com>\\nSigned-off-by: Peninjau <peninjau@example.com>\""
        );
        // identitas rusak berkode invalid_signoff_identity,
        // batas jumlah invalid_signoff
        assert_eq!(
            validasi_signoff(&mentah(&["Penulis <>"]), None).unwrap_err().0,
            "invalid_signoff_identity"
        );
        assert_eq!(
            validasi_signoff(&[None], None).unwrap_err().0,
            "invalid_signoff_identity"
        );
        // duplikat manual persis dibuang, email beda dipertahankan
        let manual = vec![
            ("Rilis".to_string(), "1.0".to_string()),
            ("signed-off-by".to_string(), "Penulis  <penulis@example.com>".to_string()),
            ("Signed-off-by".to_string(), "Penulis <lain@example.com>".to_string()),
        ];
        assert_eq!(
            buang_duplikat_signoff_manual(
                manual.clone(),
                &["Penulis <penulis@example.com>".to_string()],
            ),
            vec![
                ("Rilis".to_string(), "1.0".to_string()),
                ("Signed-off-by".to_string(), "Penulis <lain@example.com>".to_string()),
            ]
        );
        assert_eq!(buang_duplikat_signoff_manual(manual.clone(), &[]), manual);
        for buruk in [
            "",
            "   ",
            "Penulis",
            "Penulis penulis@example.com",
            "<penulis@example.com>",
            "Penulis <>",
            "Hiji-Source: a <a@example.com>",
            "hiji-source: a <a@example.com>",
            "Penulis\nBaru <penulis@example.com>",
        ] {
            assert!(validasi_signoff(&mentah(&[buruk]), None).is_err(), "{buruk}");
        }
        // batas: 17 signoff dan satu signoff lewat 256 karakter
        let banyak: Vec<Option<String>> = (0..17)
            .map(|i| Some(format!("Nama{i} <nama{i}@example.com>")))
            .collect();
        assert!(validasi_signoff(&banyak, None).is_err());
        let panjang = format!("{} <a@example.com>", "N".repeat(250));
        assert!(validasi_signoff(&[Some(panjang)], None).is_err());
    }

    #[test]
    fn co_author_validasi() {
        assert_eq!(
            validasi_co_author(&[
                "Siti Nura\u{ef}ni <siti@example.com>".to_string(),
                "Bima <bima@example.com>".to_string(),
                "Siti Nura\u{ef}ni <siti@example.com>".to_string(),
            ])
            .unwrap(),
            vec![
                "Siti Nura\u{ef}ni <siti@example.com>".to_string(),
                "Bima <bima@example.com>".to_string(),
            ]
        );
        assert_eq!(validasi_co_author(&[]).unwrap(), Vec::<String>::new());
        assert_eq!(co_authors_json(&[]), "[]");
        for buruk in [
            "",
            "Nama saja",
            "Nama <>",
            "<email@example.com>",
            "Nama\nCo-authored-by: Palsu <p@example.com>",
            "Hiji-Source: a main abc <x@example.com>",
        ] {
            assert!(validasi_co_author(&[buruk.to_string()]).is_err(), "{buruk}");
        }
        let banyak: Vec<String> = (0..17)
            .map(|i| format!("Orang {i} <orang{i}@example.com>"))
            .collect();
        assert!(validasi_co_author(&banyak).is_err());
        assert!(validasi_trailer(&["Co-authored-by=Sinta <sinta@example.com>".to_string()]).is_err());
    }

    #[test]
    fn signoff_telanjang_identitas_berlaku() {
        let tanpa_config = |_: &str| None;
        // flag author menang lawan environment dan config
        assert_eq!(
            identitas_berlaku(
                Some("Flag <flag@example.com>"),
                Some("Env".into()),
                Some("env@example.com".into()),
                (None, None),
                |_| Some("Config".into()),
            )
            .unwrap(),
            Some("Flag <flag@example.com>".to_string())
        );
        // environment sepasang menang lawan config
        assert_eq!(
            identitas_berlaku(
                None,
                Some("Env".into()),
                Some("env@example.com".into()),
                (Some("FlagConfig".into()), Some("flagconfig@example.com".into())),
                |k| Some(if k == "user.name" { "Config" } else { "config@example.com" }.into()),
            )
            .unwrap(),
            Some("Env <env@example.com>".to_string())
        );
        // environment sebagian gagal, tidak dicampur config
        assert!(identitas_berlaku(
            None,
            Some("Env".into()),
            None,
            (Some("FlagConfig".into()), Some("flagconfig@example.com".into())),
            |k| Some(if k == "user.name" { "Config" } else { "config@example.com" }.into()),
        )
        .is_err());
        assert!(identitas_berlaku(None, None, Some("env@example.com".into()), (None, None), tanpa_config).is_err());
        // config sepasang dipakai, sebagian gagal, kosong None
        assert_eq!(
            identitas_berlaku(None, None, None, (None, None), |k| {
                Some(if k == "user.name" { "Config" } else { "config@example.com" }.into())
            })
            .unwrap(),
            Some("Config <config@example.com>".to_string())
        );
        assert!(identitas_berlaku(None, None, None, (None, None), |k| {
            if k == "user.name" { Some("Config".into()) } else { None }
        })
        .is_err());
        assert_eq!(
            identitas_berlaku(None, None, None, (None, None), tanpa_config).unwrap(),
            None
        );
        // --config sepasang memasok identitas bila flag dan
        // environment tidak ada, menang lawan config git
        // yang berlaku; environment menang lawan --config
        // (kasus environment di atas), flag menang lawan
        // semuanya (kasus pertama).
        assert_eq!(
            identitas_berlaku(
                None,
                None,
                None,
                (Some("Dari Config".into()), Some("dari@config.id".into())),
                |k| Some(if k == "user.name" { "Config" } else { "config@example.com" }.into()),
            )
            .unwrap(),
            Some("Dari Config <dari@config.id>".to_string())
        );
        // --config sebagian gagal sepasang utuh, tidak
        // dicampur config git yang berlaku
        assert!(identitas_berlaku(
            None,
            None,
            None,
            (Some("Dari Config".into()), None),
            |k| Some(if k == "user.name" { "Config" } else { "config@example.com" }.into()),
        )
        .is_err());
        assert!(identitas_berlaku(
            None,
            None,
            None,
            (None, Some("dari@config.id".into())),
            tanpa_config,
        )
        .is_err());
        // telanjang terurai di posisinya, duplikat dengan
        // eksplisit yang sama jadi satu urutan pertama
        assert_eq!(
            validasi_signoff(
                &[
                    Some("Penulis <penulis@example.com>".into()),
                    None,
                    Some("Config <config@example.com>".into()),
                ],
                Some("Config <config@example.com>"),
            )
            .unwrap(),
            vec![
                "Penulis <penulis@example.com>".to_string(),
                "Config <config@example.com>".to_string(),
            ]
        );
        // telanjang tanpa identitas berlaku gagal
        assert!(validasi_signoff(&[None], None).is_err());
    }

    #[test]
    fn config_validasi() {
        let mentah = |daftar: &[&str]| {
            daftar.iter().map(|s| s.to_string()).collect::<Vec<_>>()
        };
        // tanpa flag: kosong, JSON {}
        assert_eq!(validasi_config(&[]).unwrap(), Vec::new());
        assert_eq!(config_json(&[]), "{}");
        // terurut kunci, section/kunci huruf kecil,
        // subsection dipertahankan, nilai boleh berisi =
        let hasil = validasi_config(&mentah(&[
            "user.name=Nama Kamu",
            "Pull.Rebase=true",
            "branch.Feature/X.remote=origin",
            "hiji.catatan=a=b",
        ]))
        .unwrap();
        assert_eq!(
            hasil,
            vec![
                ("branch.Feature/X.remote".to_string(), "origin".to_string()),
                ("hiji.catatan".to_string(), "a=b".to_string()),
                ("pull.rebase".to_string(), "true".to_string()),
                ("user.name".to_string(), "Nama Kamu".to_string()),
            ]
        );
        assert_eq!(
            config_json(&hasil),
            "{\"branch.Feature/X.remote\":\"origin\",\"hiji.catatan\":\"a=b\",\"pull.rebase\":\"true\",\"user.name\":\"Nama Kamu\"}"
        );
        assert_eq!(config_nilai(&hasil, "user.name"), Some("Nama Kamu"));
        assert_eq!(config_nilai(&hasil, "user.email"), None);
        // duplikat tidak peka kapitalisasi section/kunci:
        // terakhir menang, satu entri saja
        assert_eq!(
            validasi_config(&mentah(&["user.name=Pertama", "User.NAME=Terakhir"]))
                .unwrap(),
            vec![("user.name".to_string(), "Terakhir".to_string())]
        );
        // subsection peka kapitalisasi seperti git
        assert_eq!(
            validasi_config(&mentah(&[
                "branch.Fitur.remote=origin",
                "branch.fitur.remote=upstream",
            ]))
            .unwrap()
            .len(),
            2
        );
        // nilai kosong dan tab sah
        assert!(validasi_config(&mentah(&["pull.rebase=", "user.name=A\tB"])).is_ok());
        // batas persis: 32 entri, nilai 1024
        let tiga_puluh_dua: Vec<String> =
            (1..=32).map(|i| format!("hiji.k{i}=v")).collect();
        assert!(validasi_config(&tiga_puluh_dua).is_ok());
        let mut tiga_puluh_tiga = tiga_puluh_dua.clone();
        tiga_puluh_tiga.push("hiji.k33=v".to_string());
        assert!(validasi_config(&tiga_puluh_tiga).is_err());
        assert!(validasi_config(&mentah(&[&format!("user.name={}", "x".repeat(1024))])).is_ok());
        assert!(validasi_config(&mentah(&[&format!("user.name={}", "x".repeat(1025))])).is_err());
        // kunci berbahaya kontrak + sekelas, kapitalisasi
        // apa pun, subsection apa pun
        for berbahaya in [
            "core.fsmonitor=perintah",
            "Core.Pager=less",
            "core.sshCommand=ssh -i kunci",
            "core.gitProxy=proxy",
            "core.hooksPath=/tmp/hooks",
            "core.askPass=perintah",
            "core.editor=perintah",
            "core.attributesFile=/tmp/attr",
            "core.alternateObjectDirectories=/tmp/obj",
            "core.alternateRefsCommand=perintah",
            "core.bare=true",
            "core.worktree=/tmp/lain",
            "credential.helper=store",
            "credential.https://contoh.id.helper=store",
            "protocol.allow=always",
            "protocol.ext.allow=always",
            "include.path=/tmp/lain.gitconfig",
            "includeIf.gitdir:/tmp/.path=/tmp/lain.gitconfig",
            "diff.kustom.command=perintah",
            "diff.kustom.textconv=perintah",
            "diff.external=perintah",
            "merge.kustom.driver=perintah %O %A %B",
            "filter.lfs.clean=perintah",
            "filter.lfs.smudge=perintah",
            "filter.lfs.process=perintah",
            "alias.st=status",
            "ALIAS.ci=commit",
            "pager.log=less",
            "extensions.objectFormat=sha256",
            "remote.origin.url=https://contoh.id/repo.git",
            "remote.origin.pushurl=https://contoh.id/repo.git",
            "remote.origin.proxy=perintah",
            "url.https://contoh.id/.insteadOf=gh:",
            "submodule.lib.url=https://contoh.id/lib.git",
            "submodule.lib.update=!perintah",
            "http.proxy=http://proxy.contoh.id:8080",
            "https.proxy=http://proxy.contoh.id:8080",
            "http.sslVerify=false",
            "http.extraHeader=Authorization: rahasia",
            "gpg.program=perintah",
            "gpg.ssh.program=perintah",
            "gpg.ssh.defaultKeyCommand=perintah",
            "interactive.diffFilter=perintah",
            "sequence.editor=perintah",
            "difftool.vimdiff.cmd=perintah",
            "mergetool.vimdiff.cmd=perintah",
            "init.templateDir=/tmp/template",
            "uploadpack.packObjectsHook=perintah",
            "trace2.eventTarget=/tmp/trace",
            "browser.firefox.cmd=perintah",
            "man.viewer.cmd=perintah",
            "web.browser=perintah",
            "sendemail.smtpServer=/usr/sbin/sendmail",
            "imap.tunnel=perintah",
        ] {
            assert!(
                validasi_config(&mentah(&[berbahaya])).is_err(),
                "{berbahaya}"
            );
        }
        // kunci rusak / bentuk rusak
        for rusak in [
            "",
            "tanpa-sama-dengan",
            "user=tanpa-titik",
            "=nilai",
            ".name=Nama",
            "user.=Nama",
            "user..name=Nama",
            "user_name.x=v",
            "user.na_me=v",
            "user.1name=v",
            "-user.name=v",
            "user na.me=v",
            "user.name=Nama\nBaru",
            "user.name=Nama\rBaru",
            "user.name=kontrol\u{7}bel",
            "branch.sub\nline.remote=origin",
        ] {
            assert!(validasi_config(&mentah(&[rusak])).is_err(), "{rusak:?}");
        }
        assert!(validasi_config(&mentah(&[&format!("{}.k=v", "s".repeat(512))])).is_err());
        // satu berbahaya di antara yang sah menggagalkan semua
        assert!(validasi_config(&mentah(&["user.name=Nama", "alias.st=status"])).is_err());
    }

    #[test]
    fn log_validasi() {
        assert_eq!(validasi_log("1").unwrap(), 1);
        assert_eq!(validasi_log("20").unwrap(), 20);
        assert_eq!(validasi_log("100").unwrap(), 100);
        assert_eq!(validasi_log("007").unwrap(), 7);
        for rusak in ["", "0", "-1", "101", "abc", "5.0", "+5", " 5", "5 ", "99999999999999999999"] {
            assert!(validasi_log(rusak).is_err(), "{rusak}");
        }
    }

    #[test]
    fn subjek_log_bersih() {
        assert_eq!(subjek_bersih("judul biasa"), "judul biasa");
        // kontrol jadi spasi, satu baris
        assert_eq!(subjek_bersih("judul\u{7}bel\ttab"), "judul bel tab");
        // persis 120 tidak dipotong, 121 dipotong + elipsis
        assert_eq!(subjek_bersih(&"x".repeat(120)), "x".repeat(120));
        assert_eq!(
            subjek_bersih(&"x".repeat(121)),
            format!("{}…", "x".repeat(120))
        );
        // trailer palsu tetap teks subjek, indentasi pemanggil yang menjaga
        assert_eq!(
            subjek_bersih("Hiji-Source: palsu main abc1234"),
            "Hiji-Source: palsu main abc1234"
        );
    }

    #[test]
    fn description_validasi() {
        for sah in [
            "Repo gabungan buat rilis",
            "baris satu\n\nbaris dua\ttab",
            "-foo",
            "- deskripsi diawali strip",
            "Deskripsi \"berkutip\" dan backslash \\ utuh 🎉 é",
            "https://contoh.id/repo",
            "12:30 mulai",
            "tanpa pola trailer sama sekali",
        ] {
            assert!(validasi_description(sah).is_ok(), "{sah:?}");
        }
        assert!(validasi_description(&"x".repeat(4096)).is_ok());
        for rusak in [
            "",
            "   ",
            "\n\t ",
            "kontrol\u{7}bel",
            "crlf\r\nbaris",
            "Hiji-Source: folder main abc1234",
            "hiji-source:folder main abc1234",
            "  HIJI-Custom: nilai",
            "pesan\nCo-authored-by: Nama <nama@contoh.id>",
            "Signed-off-by: Nama <nama@contoh.id>",
            "Catatan: nilai",
            "Kunci:\tnilai",
            "Kunci : nilai",
        ] {
            assert!(validasi_description(rusak).is_err(), "{rusak:?}");
        }
        assert!(validasi_description(&"x".repeat(4097)).is_err());
    }

    #[test]
    fn trailer_sumber_kosong() {
        let pesan = "judul\n\nHiji-Log:\n- gamma (main, empty): tidak ada commit\n\nHiji-Source: repo-a main abc1234def\nHiji-Source: gamma main empty";
        assert_eq!(
            baca_trailer(pesan),
            vec![
                ("repo-a".to_string(), "main".to_string(), "abc1234def".to_string()),
                ("gamma".to_string(), "main".to_string(), "empty".to_string()),
            ]
        );
    }
    #[test]
    fn output_di_dalam_sumber_ditolak() {
        // Guard --bare/gabung: output sama dengan atau
        // di dalam sumber lokal kena, saudara kandung
        // dan sumber remote/tidak ada lolos guard.
        // Folder sementara sistem, bukan "/tmp" harfiah:
        // di Windows path itu bukan folder dan guard
        // melewatinya, tes rilis Windows gagal (01.01).
        let tmp = std::env::temp_dir();
        let sumber = vec![Source {
            repo: tmp.display().to_string(),
            nama: None,
            branch: None,
        }];
        assert!(output_di_dalam_sumber(&tmp, &sumber).is_some());
        assert!(
            output_di_dalam_sumber(&tmp.join("hiji-hasil-bare-tes"), &sumber).is_some()
        );
        assert!(
            output_di_dalam_sumber(
                &tmp.join("..").join(tmp.file_name().unwrap()).join("hiji-hasil-bare-tes"),
                &sumber
            )
            .is_some()
        );
        let jauh = vec![Source {
            repo: "https://contoh.id/repo.git".to_string(),
            nama: None,
            branch: None,
        }];
        assert!(
            output_di_dalam_sumber(&tmp.join("hiji-hasil-bare-tes"), &jauh).is_none()
        );
    }

    #[test]
    fn shared_normalisasi_dan_penolakan() {
        // Kontrak Aegir: true->group, world/everybody
        // ->all, false/umask tetap, oktal persis.
        assert_eq!(normalisasi_shared("true").unwrap(), "group");
        assert_eq!(normalisasi_shared("group").unwrap(), "group");
        assert_eq!(normalisasi_shared("world").unwrap(), "all");
        assert_eq!(normalisasi_shared("everybody").unwrap(), "all");
        assert_eq!(normalisasi_shared("all").unwrap(), "all");
        assert_eq!(normalisasi_shared("false").unwrap(), "false");
        assert_eq!(normalisasi_shared("umask").unwrap(), "umask");
        assert_eq!(normalisasi_shared("0660").unwrap(), "0660");
        assert_eq!(normalisasi_shared("0000").unwrap(), "0000");
        assert_eq!(normalisasi_shared("0777").unwrap(), "0777");
        for buruk in ["ngarang", "GROUP", "Group", "", "660", "06600", "0680", "group=x", "1", "2"] {
            assert!(normalisasi_shared(buruk).is_err(), "{buruk}");
        }
        // Oktal tanpa baca+tulis pemilik ditolak git
        // juga, jadi ditolak di sini sebelum menulis.
        for buruk in ["0400", "0200", "0004", "0111", "0600 "] {
            assert!(normalisasi_shared(buruk).is_err(), "{buruk}");
        }
        assert_eq!(shared_config_git("group").as_deref(), Some("1"));
        assert_eq!(shared_config_git("all").as_deref(), Some("2"));
        assert_eq!(shared_config_git("0660").as_deref(), Some("0660"));
        assert_eq!(shared_config_git("0770").as_deref(), Some("0660"));
        assert_eq!(shared_config_git("0777").as_deref(), Some("0666"));
        assert_eq!(shared_config_git("false"), None);
        assert_eq!(shared_config_git("umask"), None);
        assert_eq!(shared_config_git("0000"), None);
    }

    #[test]
    fn ref_format_nilai_sah_persis() {
        // Kontrak Aegir: hanya files/reftable huruf
        // kecil persis; kosong, kapitalisasi lain, dan
        // nilai karangan ditolak sebelum menulis.
        assert!(ref_format_sah("files"));
        assert!(ref_format_sah("reftable"));
        for buruk in ["", "Files", "FILES", "Reftable", "REFTABLE", "ngarang", "file", "reftables", " files", "files ", "files=x"] {
            assert!(!ref_format_sah(buruk), "{buruk}");
        }
    }

    #[test]
    fn shared_izin_meniru_git() {
        // Angka dicek nyata git init --shared di mesin
        // ini (git 2.43.0) pada beberapa umask:
        // (mode, folder, execute, umask) -> izin.
        let kasus: &[(&str, bool, bool, u32, u32)] = &[
            ("group", true, true, 0o022, 0o2775),
            ("group", false, false, 0o022, 0o664),
            ("group", false, true, 0o022, 0o775),
            ("group", true, true, 0o077, 0o2770),
            ("group", false, false, 0o077, 0o660),
            ("group", true, true, 0o000, 0o2777),
            ("group", false, false, 0o007, 0o660),
            ("all", true, true, 0o022, 0o2775),
            ("all", false, false, 0o022, 0o664),
            ("all", true, true, 0o027, 0o2775),
            ("all", false, false, 0o077, 0o664),
            ("all", false, true, 0o007, 0o775),
            ("false", true, true, 0o022, 0o755),
            ("false", false, false, 0o022, 0o644),
            ("umask", true, true, 0o077, 0o700),
            ("0000", false, false, 0o022, 0o644),
            ("0660", true, true, 0o022, 0o2770),
            ("0660", false, false, 0o077, 0o660),
            ("0640", true, true, 0o022, 0o2750),
            ("0640", false, false, 0o022, 0o640),
            ("0640", false, true, 0o022, 0o750),
            ("0600", true, true, 0o022, 0o700),
            ("0604", true, true, 0o022, 0o705),
            ("0604", false, false, 0o022, 0o604),
            ("0644", true, true, 0o022, 0o2755),
            ("0777", true, true, 0o022, 0o2777),
            ("0777", false, false, 0o022, 0o666),
            ("0620", true, true, 0o022, 0o2720),
        ];
        for (mode, folder, execute, umask, harap) in kasus {
            assert_eq!(
                izin_shared(mode, *folder, *execute, *umask),
                *harap,
                "{mode} folder={folder} execute={execute} umask={umask:o}"
            );
        }
    }

    #[test]
    fn shared_catatan_windows_jujur() {
        // Hephaestus: di Windows mode diterima dan
        // dicatat, izin unix tidak diterapkan, ACL
        // tidak diubah; ringkasan menyebut itu.
        let catatan = catatan_shared_windows(Some("group"), true).unwrap();
        assert!(catatan.contains("Windows"), "{catatan}");
        assert!(catatan.contains("tidak diterapkan"), "{catatan}");
        assert!(catatan.contains("ACL tidak diubah"), "{catatan}");
        assert!(catatan_shared_windows(Some("group"), false).is_none());
        assert!(catatan_shared_windows(None, true).is_none());
    }
    #[test]
    fn note_validasi() {
        let sah = |daftar: &[&str]| {
            validasi_note(&daftar.iter().map(|v| v.to_string()).collect::<Vec<_>>())
        };
        // Urutan dipertahankan, unicode/emoji/kutip/
        // backslash dan awalan strip apa adanya.
        assert_eq!(
            sah(&["catatan rilis", "dua \u{1f600} \"kutip\" \\ miring", "-penting"]).unwrap(),
            vec![
                "catatan rilis".to_string(),
                "dua \u{1f600} \"kutip\" \\ miring".to_string(),
                "-penting".to_string(),
            ]
        );
        // Duplikat persis dilipat, urutan pertama.
        assert_eq!(
            sah(&["satu", "dua", "satu", "dua"]).unwrap(),
            vec!["satu".to_string(), "dua".to_string()]
        );
        // Batas 16 dan total dihitung sesudah dedupe.
        let tujuh_belas_sama = vec!["sama".to_string(); 17];
        assert_eq!(validasi_note(&tujuh_belas_sama).unwrap().len(), 1);
        let enam_belas: Vec<String> = (0..16).map(|i| format!("note {i}")).collect();
        assert!(validasi_note(&enam_belas).is_ok());
        let tujuh_belas: Vec<String> = (0..17).map(|i| format!("note {i}")).collect();
        assert!(validasi_note(&tujuh_belas).is_err());
        assert!(sah(&[&"x".repeat(2000)]).is_ok());
        assert!(sah(&[&"x".repeat(2001)]).is_err());
        let total_pas: Vec<String> = (0..4).map(|i| format!("{i}{}", "x".repeat(1999))).collect();
        assert!(validasi_note(&total_pas).is_ok());
        let total_lewat: Vec<String> = (0..4).map(|i| format!("{i}{}", "x".repeat(2000))).collect();
        // 4 x 2001 karakter: per note sudah lewat.
        assert!(validasi_note(&total_lewat).is_err());
        let total_lewat2: Vec<String> = (0..5).map(|i| format!("{i}{}", "x".repeat(1999))).collect();
        assert!(validasi_note(&total_lewat2).is_err());
        for rusak in [
            "", "   ", "satu\ndua", "tab\tdi tengah", "kontrol\u{7}bel",
            "Hiji-Source: folder main abc", "  hiji-source: folder main abc",
            "HIJI-SOURCE: folder main abc",
        ] {
            assert!(sah(&[rusak]).is_err(), "{rusak:?}");
        }
        // Menyebut Hiji-Source di tengah kalimat sah.
        assert!(sah(&["catatan soal Hiji-Source: tetap otomatis"]).is_ok());
        assert_eq!(notes_json(&[]), "[]");
        assert_eq!(
            notes_json(&["satu".to_string(), "dua \"x\"".to_string()]),
            "[\"satu\",\"dua \\\"x\\\"\"]"
        );
    }
    #[test]
    fn reflog_message_validasi() {
        // Tepi dipangkas, nilai terpangkas yang
        // dipakai; unicode/emoji/kutip/backslash dan
        // awalan strip apa adanya.
        assert_eq!(
            validasi_reflog_message("  gabung buat rilis  ").unwrap(),
            "gabung buat rilis"
        );
        assert_eq!(
            validasi_reflog_message("-penting \u{1f600} \"kutip\" \\ miring").unwrap(),
            "-penting \u{1f600} \"kutip\" \\ miring"
        );
        assert_eq!(validasi_reflog_message(&"x".repeat(1024)).unwrap().len(), 1024);
        // Spasi tepi tidak ikut batas 1024.
        assert!(validasi_reflog_message(&format!("  {}  ", "x".repeat(1024))).is_ok());
        for rusak in [
            "", "   ", "satu\ndua", "satu\rdua", "tab\tdi tengah",
            "kontrol\u{7}bel", "\t", "tepi\n",
        ] {
            assert!(validasi_reflog_message(rusak).is_err(), "{rusak:?}");
        }
        assert!(validasi_reflog_message(&"x".repeat(1025)).is_err());
    }
    #[test]
    fn edit_pilihan_editor_dan_pesan() {
        // Urutan seperti git: GIT_EDITOR, core.editor,
        // VISUAL, EDITOR, terakhir vi/notepad; nilai
        // kosong/spasi dilewati, argumen dipertahankan.
        let pilih = |g: Option<&str>, c: Option<&str>, v: Option<&str>, e: Option<&str>, w: bool| {
            editor_dipilih_dari(
                g.map(str::to_string),
                c.map(str::to_string),
                v.map(str::to_string),
                e.map(str::to_string),
                w,
            )
        };
        assert_eq!(
            pilih(Some("code --wait"), Some("nano"), Some("vim"), Some("vi"), false),
            "code --wait"
        );
        assert_eq!(pilih(None, Some("nano"), Some("vim"), None, false), "nano");
        assert_eq!(pilih(Some("  "), None, Some("vim"), Some("nano"), false), "vim");
        assert_eq!(pilih(None, None, None, Some("nano"), false), "nano");
        assert_eq!(pilih(None, None, None, None, false), "vi");
        assert_eq!(pilih(None, None, None, None, true), "notepad");
        assert_eq!(pilih(Some(""), Some(""), Some(""), Some(""), true), "notepad");

        // Isi awal: pesan, baris kosong, komentar #.
        let awal = isi_awal_editor("judul draf");
        assert!(awal.starts_with("judul draf\n\n# Edit the merge commit message"), "{awal}");
        assert!(isi_awal_editor("").starts_with("\n# Edit"), "draf kosong");
        assert!(isi_awal_editor("judul\n\n").starts_with("judul\n\n# Edit"));

        // Komentar # dibuang, # di tengah baris sah,
        // CRLF dinormalkan, unicode/emoji utuh.
        assert_eq!(
            proses_pesan_edit("judul # tetap\r\n\r\nisi 🎉 é\r\n# komentar\r\n", None, false)
                .unwrap(),
            "judul # tetap\n\nisi 🎉 é"
        );
        // Editor tidak mengubah apa pun: pesan awal
        // dipakai, komentar petunjuk hilang.
        assert_eq!(
            proses_pesan_edit(&isi_awal_editor("Hiji: gabung repo a dan b"), None, false)
                .unwrap(),
            "Hiji: gabung repo a dan b"
        );
        // Baris panjang sah.
        let panjang = "x".repeat(5000);
        assert_eq!(
            proses_pesan_edit(&panjang, None, false).unwrap(),
            panjang
        );
        // Kosong/spasi/komentar saja ditolak kecuali
        // --allow-empty-message.
        for kosong in ["", "   \n\t\n", "# cuma komentar\n# lagi\n"] {
            assert!(proses_pesan_edit(kosong, None, false).is_err(), "{kosong:?}");
            assert_eq!(proses_pesan_edit(kosong, None, true).unwrap(), "");
        }
        // Trailer palsu ditolak preseden --message,
        // bukan dibuang diam-diam; di baris komentar
        // ikut terbuang bersama komentarnya.
        assert!(proses_pesan_edit(
            "judul\n\nHiji-Source: a main abc\n",
            None,
            false
        )
        .is_err());
        assert_eq!(
            proses_pesan_edit("judul\n# Hiji-Source: a main abc\n", None, false).unwrap(),
            "judul"
        );
        // Karakter kontrol ditolak.
        assert!(proses_pesan_edit("judul\u{7}bel", None, false).is_err());

        // --cleanup sesudah edit: verbatim mempertahankan
        // persis termasuk komentar, mode lain komentar
        // petunjuk tetap dibuang langkah edit, scissors
        // memotong isi di bawah garis gunting.
        assert_eq!(
            proses_pesan_edit("judul\n# komentar\n", Some("verbatim"), false).unwrap(),
            "judul\n# komentar\n"
        );
        assert_eq!(
            proses_pesan_edit("judul\n# komentar\n", Some("whitespace"), false).unwrap(),
            "judul\n"
        );
        assert_eq!(
            proses_pesan_edit("judul\n# komentar\n", Some("default"), false).unwrap(),
            "judul\n"
        );
        let gunting = format!("judul\n{GARIS_GUNTING}\nisi bawah\n# komentar\n");
        assert_eq!(
            proses_pesan_edit(&gunting, Some("scissors"), false).unwrap(),
            "judul\n"
        );
        // Cleanup jadi kosong: ditolak kecuali flag kosong.
        assert!(proses_pesan_edit("# saja\n", Some("strip"), false).is_err());
        assert_eq!(
            proses_pesan_edit("# saja\n", Some("strip"), true).unwrap(),
            ""
        );
    }
    #[test]
    fn depth_validasi_bilangan_bulat_positif() {
        // Sah: positif desimal, termasuk batas
        // atas int git dan nol di depan yang
        // dinormalkan jadi angkanya.
        assert_eq!(validasi_depth("1").unwrap(), 1);
        assert_eq!(validasi_depth("50").unwrap(), 50);
        assert_eq!(validasi_depth("007").unwrap(), 7);
        assert_eq!(validasi_depth("2147483647").unwrap(), 2_147_483_647);
        // Rusak: kosong, nol, negatif, pecahan,
        // bukan angka, tanda plus, spasi, dan
        // meluap di atas batas maupun u64.
        for rusak in [
            "", "0", "00", "-1", "-50", "1.5", "50.0", "abc", "5a", "a5",
            "+5", " 5", "5 ", "5 0", "2147483648", "99999999999999999999",
            "18446744073709551616",
        ] {
            assert!(validasi_depth(rusak).is_err(), "{rusak:?}");
        }
        // JSON: integer positif atau null.
        assert_eq!(depth_json(Some(50)), "50");
        assert_eq!(depth_json(None), "null");
    }

    #[test]
    fn filter_validasi_daftar_putih() {
        assert_eq!(validasi_filter("blob:none").unwrap(), "blob:none");
        assert_eq!(validasi_filter("tree:0").unwrap(), "tree:0");
        assert_eq!(validasi_filter("blob:limit=1m").unwrap(), "blob:limit=1m");
        assert_eq!(validasi_filter("blob:limit=0100K").unwrap(), "blob:limit=100k");
        assert_eq!(validasi_filter("blob:limit=5").unwrap(), "blob:limit=5");
        for rusak in [
            "", " ", "blob", "blob:all", "tree:1", "blob:limit=", "blob:limit=0",
            "blob:limit=-1", "blob:limit=1.5m", "blob:limit=1x", "blob:limit=1 m",
            "--upload-pack=evil", "-blob:none", " blob:none", "blob:none ",
            "blob:none\ntree:0", "sparse:oid=abc",
        ] {
            assert!(validasi_filter(rusak).is_err(), "{rusak:?}");
        }
        assert_eq!(filter_json(Some("blob:none")), "\"blob:none\"");
        assert_eq!(filter_json(None), "null");
        let pesan = "judul\n\nHiji-Source: a main abc\nHiji-Filter: blob:none";
        assert_eq!(baca_filter_trailer(pesan).as_deref(), Some("blob:none"));
        assert_eq!(baca_filter_trailer("judul\n\nHiji-Filter: ngarang"), None);
    }

    #[test]
    fn jobs_validasi_1_sampai_16() {
        // Sah: 1..=16 desimal, nol di depan
        // dinormalkan jadi angkanya.
        assert_eq!(validasi_jobs("1").unwrap(), 1);
        assert_eq!(validasi_jobs("4").unwrap(), 4);
        assert_eq!(validasi_jobs("04").unwrap(), 4);
        assert_eq!(validasi_jobs("16").unwrap(), 16);
        // Rusak: kosong, nol, negatif, pecahan,
        // bukan angka, tanda plus, spasi, di atas
        // 16, dan meluap.
        for rusak in [
            "", "0", "00", "-1", "-16", "1.5", "4.0", "abc", "4a", "a4",
            "+4", " 4", "4 ", "4 0", "17", "100", "99999999999999999999",
        ] {
            assert!(validasi_jobs(rusak).is_err(), "{rusak:?}");
        }
    }

    #[test]
    fn depth_trailer_dibaca_dari_footer() {
        let pesan = "Hiji: gabung repo a dan b\n\na: repo-a (branch main)\n\nHiji-Source: a main abc1234\nHiji-Depth: 2";
        assert_eq!(baca_depth_trailer(pesan), Some(2));
        // Tanpa trailer: None, verify lama jalan.
        assert_eq!(
            baca_depth_trailer("judul\n\nHiji-Source: a main abc1234"),
            None
        );
        // Baris mirip di badan bukan footer: bukan
        // catatan sah.
        assert_eq!(
            baca_depth_trailer("judul\n\nHiji-Depth: 2\n\nHiji-Source: a main abc1234"),
            None
        );
        // Nilai rusak di footer: None, shallow
        // tanpa trailer sah tetap gagal verify.
        assert_eq!(
            baca_depth_trailer("judul\n\nHiji-Source: a main abc1234\nHiji-Depth: 0"),
            None
        );
        assert_eq!(
            baca_depth_trailer("judul\n\nHiji-Source: a main abc1234\nHiji-Depth: abc"),
            None
        );
    }

    #[test]
    fn warna_keputusan_auto_always_never() {
        // always menang atas bukan-terminal, NO_COLOR,
        // dan TERM=dumb; never tidak pernah.
        assert!(warna_aktif(ModeWarna::Always, false, true, true));
        assert!(!warna_aktif(ModeWarna::Never, true, false, false));
        // auto cuma terminal tanpa NO_COLOR/TERM=dumb.
        assert!(warna_aktif(ModeWarna::Auto, true, false, false));
        assert!(!warna_aktif(ModeWarna::Auto, false, false, false));
        assert!(!warna_aktif(ModeWarna::Auto, true, true, false));
        assert!(!warna_aktif(ModeWarna::Auto, true, false, true));
    }
    #[test]
    fn progress_keputusan_dan_format_baris() {
        // --progress memaksa walau stderr berkas,
        // --no-progress mematikan walau terminal.
        assert!(progress_aktif(true, false, false, false));
        assert!(!progress_aktif(false, true, false, true));
        assert!(!progress_aktif(false, true, false, false));
        // Tanpa flag cuma terminal dan tidak senyap.
        assert!(progress_aktif(false, false, false, true));
        assert!(!progress_aktif(false, false, false, false));
        assert!(!progress_aktif(false, false, true, true));
        // Format Mani polos: tanpa ANSI, tanpa CR.
        assert_eq!(
            baris_progress(1, 6, "validating inputs"),
            "hiji: progress 1/6 validating inputs"
        );
        assert_eq!(
            baris_progress(3, 3, "done (dry-run, nothing written)"),
            "hiji: progress 3/3 done (dry-run, nothing written)"
        );
        assert!(!baris_progress(6, 6, "done").contains('\u{1b}'));
        assert!(!baris_progress(6, 6, "done").contains('\r'));
    }

    #[test]
    fn pointer_lfs_klasifikasi_ketat() {
        let oid = "a".repeat(64);
        let sah = format!(
            "version https://git-lfs.github.com/spec/v1\noid sha256:{oid}\nsize 123\n"
        );
        assert_eq!(
            klasifikasi_pointer_lfs(sah.as_bytes()),
            Some(Ok((oid.clone(), 123)))
        );
        // Urutan tertukar, ekstensi, CRLF, tanpa
        // newline penutup tetap sah.
        let tertukar = format!(
            "version https://git-lfs.github.com/spec/v1\r\nsize 0\r\next-0-foo bar\r\noid sha256:{oid}"
        );
        assert_eq!(
            klasifikasi_pointer_lfs(tertukar.as_bytes()),
            Some(Ok((oid.clone(), 0)))
        );
        // Bukan header persis: teks biasa, tidak
        // dituduh walau menyebut git-lfs.
        for palsu in [
            "version https://git-lfs.github.com/spec/v2\noid sha256:x\nsize 1\n",
            "catatan tentang git-lfs\nversion https://git-lfs.github.com/spec/v1\n",
            " version https://git-lfs.github.com/spec/v1\n",
            "",
            "halo\n",
        ] {
            assert_eq!(klasifikasi_pointer_lfs(palsu.as_bytes()), None, "{palsu:?}");
        }
        // Header persis tapi rusak: alasan persis.
        let rusak = [
            ("version https://git-lfs.github.com/spec/v1\nsize 1\n", "missing_oid"),
            (
                &format!("version https://git-lfs.github.com/spec/v1\noid sha256:{oid}\n"),
                "missing_size",
            ),
            (
                "version https://git-lfs.github.com/spec/v1\noid sha256:abc\nsize 1\n",
                "invalid_oid",
            ),
            (
                &format!(
                    "version https://git-lfs.github.com/spec/v1\noid sha256:{}\nsize 1\n",
                    "A".repeat(64)
                ),
                "invalid_oid",
            ),
            (
                &format!(
                    "version https://git-lfs.github.com/spec/v1\noid sha256:{oid}\nsize -1\n"
                ),
                "invalid_size",
            ),
            (
                &format!(
                    "version https://git-lfs.github.com/spec/v1\noid sha256:{oid}\nsize 99999999999999999999999\n"
                ),
                "invalid_size",
            ),
            (
                "version https://git-lfs.github.com/spec/v1\nCatatan: ini prosa bebas\n",
                "invalid_line",
            ),
            (
                &format!(
                    "version https://git-lfs.github.com/spec/v1\noid sha256:{oid}\noid sha256:{oid}\nsize 1\n"
                ),
                "invalid_oid",
            ),
        ];
        for (isi, alasan) in rusak {
            assert_eq!(
                klasifikasi_pointer_lfs(isi.as_bytes()),
                Some(Err(alasan)),
                "{isi:?}"
            );
        }
        // Path teks tidak menyisipkan baris palsu.
        assert_eq!(path_teks_aman("a/b\nc\\d"), "a/b\\nc\\\\d");
    }

    #[test]
    fn gitlink_submodule_urai_ketat() {
        // Mode persis 160000 tipe commit saja yang
        // dilaporkan, path lengkap termasuk akar
        // hasil; blob/tree/symlink dilewati.
        let daftar = b"100644 blob aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\tisi.txt\0\
            160000 commit 1111111111111111111111111111111111111111\tsub-akar\0\
            040000 tree bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\tfolder\0\
            120000 blob cccccccccccccccccccccccccccccccccccccccc\ttautan\0\
            160000 commit 2222222222222222222222222222222222222222\tfolder/sub/dalam\0";
        let hasil = urai_gitlink_submodule(daftar);
        assert!(hasil.lengkap);
        let paths: Vec<&str> = hasil.gitlink.iter().map(|g| g.path.as_str()).collect();
        assert_eq!(paths, ["folder/sub/dalam", "sub-akar"]);
        assert_eq!(hasil.gitlink[1].commit, "1".repeat(40));
        // Path dobel dilaporkan sekali saja.
        let dobel = b"160000 commit 1111111111111111111111111111111111111111\tsub\0\
            160000 commit 2222222222222222222222222222222222222222\tsub\0";
        let hasil = urai_gitlink_submodule(dobel);
        assert_eq!(hasil.gitlink.len(), 1);
        assert_eq!(hasil.gitlink[0].commit, "1".repeat(40));
        // Tanpa gitlink: lengkap dan JSON array kosong
        // tetap hadir.
        let kosong = urai_gitlink_submodule(b"100644 blob aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\tisi.txt\0");
        assert!(kosong.lengkap && kosong.gitlink.is_empty());
        assert_eq!(
            submodules_json(&kosong),
            "\"submodules\":[],\"submodules_total\":0,\"submodules_truncated\":false"
        );
        // Mode/tipe tidak wajar dan entri rusak:
        // pindaian tidak lengkap, bukan bersih.
        for buruk in [
            &b"160000 blob 1111111111111111111111111111111111111111\tsub\0"[..],
            &b"100644 commit 1111111111111111111111111111111111111111\tsub\0"[..],
            &b"entri-tanpa-tab\0"[..],
            &b"160000 commit\tsub\0"[..],
        ] {
            let hasil = urai_gitlink_submodule(buruk);
            assert!(!hasil.lengkap, "{buruk:?}");
            assert!(hasil.sebab_tidak_lengkap.is_some());
        }
    }

    #[test]
    fn symlink_urai_ketat() {
        // Mode persis 120000 tipe blob saja yang
        // dilaporkan, path lengkap termasuk akar
        // hasil dan path ber-spasi/newline; berkas
        // reguler, tree, dan gitlink dilewati. Dua
        // path berblob target sama tetap dua entri.
        // Format ls-tree -l: mode tipe oid ukuran.
        let daftar = b"100644 blob aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa      3\tisi.txt\0\
            120000 blob cccccccccccccccccccccccccccccccccccccccc      7\ttautan-akar\0\
            040000 tree bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb      -\tfolder\0\
            160000 commit 1111111111111111111111111111111111111111      -\tsub\0\
            120000 blob cccccccccccccccccccccccccccccccccccccccc      7\tfolder/tautan sama\0\
            120000 blob dddddddddddddddddddddddddddddddddddddddd      9\tfolder/aneh\nbaris\0";
        let hasil = urai_symlink(daftar);
        assert!(hasil.lengkap);
        let paths: Vec<&str> =
            hasil.kandidat.iter().map(|k| k.path.as_str()).collect();
        assert_eq!(
            paths,
            ["folder/aneh\nbaris", "folder/tautan sama", "tautan-akar"]
        );
        // Folder tersirat ikut tercatat buat cek
        // target relatif ke folder.
        assert!(hasil.semua_path.iter().any(|p| p == "folder"));
        assert!(hasil.semua_path.iter().any(|p| p == "isi.txt"));
        // Path dobel dilaporkan sekali saja.
        let dobel = b"120000 blob cccccccccccccccccccccccccccccccccccccccc      7\ttautan\0\
            120000 blob dddddddddddddddddddddddddddddddddddddddd      7\ttautan\0";
        let hasil = urai_symlink(dobel);
        assert_eq!(hasil.kandidat.len(), 1);
        assert_eq!(hasil.kandidat[0].path, "tautan");
        // Tanpa symlink: lengkap, kandidat kosong.
        let kosong = urai_symlink(
            b"100644 blob aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa      3\tisi.txt\0",
        );
        assert!(kosong.lengkap && kosong.kandidat.is_empty());
        // Mode/tipe tidak wajar dan entri rusak:
        // pindaian tidak lengkap, bukan bersih.
        for buruk in [
            &b"120000 tree cccccccccccccccccccccccccccccccccccccccc      -\ttautan\0"[..],
            &b"entri-tanpa-tab\0"[..],
            &b"120000 blob\ttautan\0"[..],
        ] {
            let hasil = urai_symlink(buruk);
            assert!(!hasil.lengkap, "{buruk:?}");
            assert!(hasil.sebab_tidak_lengkap.is_some());
        }
    }

    #[test]
    fn symlink_target_kind_dan_hash() {
        // SHA-256 vektor baku, termasuk string kosong.
        assert_eq!(
            sha256_hex(b""),
            "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
        );
        assert_eq!(
            sha256_hex(b"abc"),
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        );
        assert_eq!(
            sha256_hex(&vec![b'a'; 1000]),
            "41edece42d63e8d9bf515a9ba6932e1c20cbc9f5a5d134645adb5db1b9737ea3"
        );
        let semua: std::collections::HashSet<String> = [
            "isi.txt",
            "docs",
            "docs/readme.txt",
            "folder",
            "folder/isi.txt",
        ]
        .iter()
        .map(|p| p.to_string())
        .collect();
        let kasus: &[(&str, &[u8], &str)] = &[
            ("tautan", b"docs/readme.txt", "relative_inside"),
            ("folder/tautan", b"../isi.txt", "relative_inside"),
            ("tautan", b"docs", "relative_inside"),
            ("tautan", b"./isi.txt", "relative_inside"),
            ("folder/tautan", b"..", "relative_inside"),
            ("tautan", b"../luar.txt", "relative_outside"),
            ("folder/tautan", b"../../luar.txt", "relative_outside"),
            ("tautan", b"/etc/hostname", "absolute"),
            ("tautan", b"C:\\rahasia\\x", "absolute"),
            ("tautan", b"C:/rahasia/x", "absolute"),
            ("tautan", b"\\\\server\\share", "absolute"),
            ("tautan", b"tidak-ada.txt", "broken_or_missing"),
            ("tautan", b"", "broken_or_missing"),
            ("tautan", b"a\0b", "unreadable"),
            ("tautan", b"\xff\xfe", "unreadable"),
            // Backslash bukan pemisah path git.
            ("folder/tautan", b"..\\isi.txt", "broken_or_missing"),
        ];
        for (path, target, kind) in kasus {
            assert_eq!(
                klasifikasi_target_symlink(path, target, &semua),
                *kind,
                "{path} -> {target:?}"
            );
        }
        // Target berubah satu karakter saja, hash
        // berubah; string sama hash sama.
        assert_ne!(sha256_hex(b"isi.txt"), sha256_hex(b"./isi.txt"));
        assert_eq!(sha256_hex(b"isi.txt"), sha256_hex(b"isi.txt"));
    }

    #[test]
    fn symlink_pindai_blob_dedupe_dan_unreadable() {
        use std::cell::RefCell;
        // Dua path ber-OID sama dibaca sekali, blob
        // hilang jadi unreadable hash null, blob
        // kelewat batas tidak diminta ke cat-file.
        let oid_sama = "c".repeat(40);
        let oid_hilang = "d".repeat(40);
        let oid_besar = "e".repeat(40);
        let daftar = format!(
            "100644 blob {a}      3\tisi.txt\0\
             120000 blob {oid_sama}      7\ttautan-satu\0\
             120000 blob {oid_sama}      7\ttautan-dua\0\
             120000 blob {oid_hilang}      7\ttautan-hilang\0\
             120000 blob {oid_besar}   9999\ttautan-besar\0",
            a = "a".repeat(40)
        );
        let permintaan: RefCell<Vec<String>> = RefCell::new(Vec::new());
        let jalankan = |argumen: &[&str], stdin: Option<&[u8]>| {
            if argumen[0] == "ls-tree" {
                return Ok(daftar.clone().into_bytes());
            }
            let masukan = String::from_utf8_lossy(stdin.unwrap()).into_owned();
            permintaan.borrow_mut().push(masukan);
            Ok(format!(
                "{oid_sama} blob 7\nisi.txt\n{oid_hilang} missing\n"
            )
            .into_bytes())
        };
        let hasil = pindai_symlink(&jalankan, "HEAD");
        assert!(!hasil.lengkap);
        assert!(hasil.sebab_tidak_lengkap.is_some());
        let ringkas: Vec<(&str, &str, bool)> = hasil
            .entri
            .iter()
            .map(|e| {
                (
                    e.path.as_str(),
                    e.target_kind,
                    e.target_sha256.is_some(),
                )
            })
            .collect();
        assert_eq!(
            ringkas,
            [
                ("tautan-besar", "unreadable", false),
                ("tautan-dua", "relative_inside", true),
                ("tautan-hilang", "unreadable", false),
                ("tautan-satu", "relative_inside", true),
            ]
        );
        assert_eq!(
            hasil.entri[1].target_sha256,
            hasil.entri[3].target_sha256
        );
        // OID sama diminta sekali, OID besar tidak
        // diminta sama sekali, target mentah tidak
        // ada di JSON.
        let permintaan = permintaan.borrow();
        assert_eq!(permintaan.len(), 1);
        assert_eq!(permintaan[0].matches(&oid_sama).count(), 1);
        assert!(!permintaan[0].contains(&oid_besar));
        let json = symlinks_json(&hasil);
        assert!(!json.contains("isi.txt\""), "{json}");
        assert!(json.contains("\"target_kind\":\"relative_inside\""), "{json}");
        assert!(json.contains("\"target_sha256\":null"), "{json}");
        // Teks manusia agregat saja: tanpa daftar
        // path, tanpa hash; strict tetap berkode
        // symlink_unverified + scan_incomplete.
        let mut baris: Vec<String> = Vec::new();
        let mut gagal: Vec<(&'static str, String)> = Vec::new();
        terapkan_symlink(&hasil, true, &mut baris, &mut gagal);
        let teks = baris.join("\n");
        assert!(teks.contains("- symlink belum terverifikasi: 4"), "{teks}");
        assert!(teks.contains("  relative_inside: 2"), "{teks}");
        assert!(teks.contains("  unreadable: 2"), "{teks}");
        assert!(!teks.contains("tautan-satu"), "{teks}");
        let kode: Vec<&str> = gagal.iter().map(|(k, _)| *k).collect();
        assert_eq!(kode, ["symlink_unverified", "symlink_scan_incomplete"]);
        // Tanpa strict tidak ada kegagalan.
        let mut baris: Vec<String> = Vec::new();
        let mut gagal: Vec<(&'static str, String)> = Vec::new();
        terapkan_symlink(&hasil, false, &mut baris, &mut gagal);
        assert!(gagal.is_empty());
        // JSON kosong tetap array hadir.
        let kosong = pindai_symlink(
            &|_: &[&str], _: Option<&[u8]>| {
                Ok(b"100644 blob aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa      3\tisi.txt\0"
                    .to_vec())
            },
            "HEAD",
        );
        assert!(kosong.lengkap && kosong.entri.is_empty());
        assert_eq!(
            symlinks_json(&kosong),
            "\"symlinks\":[],\"symlinks_total\":0,\"symlinks_truncated\":false"
        );
    }

    #[test]
    fn batas_tampil_verify_100_dan_101() {
        // Tepat 100: semua tampil, truncated false.
        // 101: 100 tampil terurut path, total 101,
        // truncated true, strict/invalid tetap gagal
        // dari pindaian penuh, teks maks 100 entri +
        // ringkasan, pindaian tidak lengkap terpisah
        // dari pemotongan.
        for total in [100usize, 101] {
            let lfs = HasilPindaiLfs {
                pointer: (0..total)
                    .map(|i| PointerLfs {
                        path: format!("p{i:03}.bin"),
                        oid: "a".repeat(64),
                        size: 1,
                    })
                    .collect(),
                rusak: (0..total)
                    .map(|i| PointerLfsRusak {
                        path: format!("r{i:03}.bin"),
                        alasan: "missing_oid",
                    })
                    .collect(),
                lengkap: false,
                sebab_tidak_lengkap: Some("sebab uji".to_string()),
            };
            let json = lfs_json(&lfs);
            assert_eq!(json.matches("\"path\":\"p").count(), 100, "{json}");
            assert_eq!(json.matches("\"path\":\"r").count(), 100, "{json}");
            assert!(json.contains(&format!("\"lfs_pointers_total\":{total}")), "{json}");
            assert!(
                json.contains(&format!(
                    "\"lfs_pointers_truncated\":{}",
                    total > 100
                )),
                "{json}"
            );
            assert!(
                json.contains(&format!(
                    "\"invalid_lfs_pointers_total\":{total}"
                )),
                "{json}"
            );
            assert!(json.contains("\"scan_complete\":false"), "{json}");
            let mut baris = Vec::new();
            let mut gagal = Vec::new();
            terapkan_lfs(&lfs, true, &mut baris, &mut gagal);
            assert_eq!(
                baris.iter().filter(|b| b.starts_with("- pointer LFS:")).count(),
                100
            );
            assert_eq!(
                baris
                    .iter()
                    .filter(|b| b.starts_with("- pointer LFS rusak:"))
                    .count(),
                100
            );
            let teks = baris.join("\n");
            assert!(
                teks.contains(&format!(
                    "- ringkasan pointer LFS: total {total}, ditampilkan 100, terpotong {}",
                    total - 100
                )),
                "{teks}"
            );
            assert!(teks.contains("tidak bisa diperiksa penuh"), "{teks}");
            let kode: Vec<&str> = gagal.iter().map(|(k, _)| *k).collect();
            assert_eq!(
                kode,
                [
                    "lfs_pointer_unverified",
                    "invalid_lfs_pointer",
                    "lfs_scan_incomplete"
                ]
            );

            let sub = HasilPindaiSubmodule {
                gitlink: (0..total)
                    .rev()
                    .map(|i| GitlinkSubmodule {
                        path: format!("s{i:03}"),
                        commit: "1".repeat(40),
                    })
                    .collect(),
                lengkap: true,
                sebab_tidak_lengkap: None,
            };
            let json = submodules_json(&sub);
            assert_eq!(json.matches("\"path\":\"s").count(), 100, "{json}");
            assert!(json.contains("\"path\":\"s000\""), "{json}");
            assert!(!json.contains("\"path\":\"s100\""), "{json}");
            assert!(
                json.contains(&format!("\"submodules_total\":{total}")),
                "{json}"
            );
            assert!(
                json.contains(&format!(
                    "\"submodules_truncated\":{}",
                    total > 100
                )),
                "{json}"
            );
            let mut baris = Vec::new();
            let mut gagal = Vec::new();
            terapkan_submodule(&sub, true, &mut baris, &mut gagal);
            assert_eq!(
                baris.iter().filter(|b| b.starts_with("- submodule:")).count(),
                100
            );
            assert!(baris[1].contains("s000"), "{baris:?}");
            assert_eq!(gagal.len(), 1);
            assert_eq!(gagal[0].0, "submodule_gitlink_unverified");

            let sym = HasilPindaiSymlink {
                entri: (0..total)
                    .map(|i| EntriSymlink {
                        path: format!("t{i:03}"),
                        target_kind: "relative_inside",
                        target_sha256: Some("b".repeat(64)),
                    })
                    .collect(),
                lengkap: true,
                sebab_tidak_lengkap: None,
            };
            let json = symlinks_json(&sym);
            assert_eq!(json.matches("\"path\":\"t").count(), 100, "{json}");
            assert!(
                json.contains(&format!("\"symlinks_total\":{total}")),
                "{json}"
            );
            assert!(
                json.contains(&format!(
                    "\"symlinks_truncated\":{}",
                    total > 100
                )),
                "{json}"
            );
            let mut baris = Vec::new();
            let mut gagal = Vec::new();
            terapkan_symlink(&sym, true, &mut baris, &mut gagal);
            let teks = baris.join("\n");
            assert!(
                teks.contains(&format!(
                    "- ringkasan symlink: total {total}, ditampilkan 100, terpotong {}",
                    total - 100
                )),
                "{teks}"
            );
            assert_eq!(gagal.len(), 1);
            assert_eq!(gagal[0].0, "symlink_unverified");
        }
    }

    #[test]
    fn refstorage_klasifikasi() {
        // Kunci tidak ada: files bawaan git.
        assert_eq!(klasifikasi_refstorage(&[]), Ok("files"));
        assert_eq!(
            klasifikasi_refstorage(&["files".to_string()]),
            Ok("files")
        );
        assert_eq!(
            klasifikasi_refstorage(&["reftable".to_string()]),
            Ok("reftable")
        );
        // Kosong, kapitalisasi lain, karangan, dan
        // duplikat (termasuk yang sama) ambigu: ditolak,
        // tidak ditebak jadi files.
        for buruk in [
            vec!["".to_string()],
            vec!["Reftable".to_string()],
            vec!["FILES".to_string()],
            vec!["banana".to_string()],
            vec!["files".to_string(), "files".to_string()],
            vec!["files".to_string(), "reftable".to_string()],
            vec!["".to_string(), "files".to_string()],
        ] {
            assert!(klasifikasi_refstorage(&buruk).is_err(), "{buruk:?}");
        }
    }
    #[test]
    fn reftable_versi_dan_config_cadangan() {
        // Gerbang versi: reftable masuk git 2.45.
        for (teks, harap) in [
            ("git version 2.43.0", Some(false)),
            ("git version 2.44.1", Some(false)),
            ("git version 2.45.0", Some(true)),
            ("git version 2.50.1", Some(true)),
            ("git version 3.0.0", Some(true)),
            ("git version 2.47.1.windows.2", Some(true)),
            ("git version 2.39.3 (Apple Git-146)", Some(false)),
            ("sampah", None),
            ("git version banana", None),
        ] {
            assert_eq!(versi_git_mendukung_reftable(teks), harap, "{teks}");
        }
        // Cadangan baca config: hanya [extensions]
        // refstorage, urutan dan duplikat dipertahankan
        // buat klasifikasi, bagian lain diabaikan.
        let config = "[core]\n\trepositoryformatversion = 1\n[extensions]\n\trefstorage = reftable\n[remote \"x\"]\n\trefstorage = files\n";
        assert_eq!(nilai_refstorage_dari_config(config), vec!["reftable"]);
        let config = "[Extensions]\n RefStorage = \"files\" ; komentar\n[extensions]\nrefstorage=reftable # lain\n";
        assert_eq!(
            nilai_refstorage_dari_config(config),
            vec!["files", "reftable"]
        );
        assert_eq!(
            nilai_refstorage_dari_config("[extensions]\nrefstorage\n"),
            vec!["true"]
        );
        assert!(nilai_refstorage_dari_config("[core]\nbare = true\n").is_empty());
        assert!(nilai_refstorage_dari_config("").is_empty());
    }
    #[test]
    fn verbatim_windows_dibuang() {
        assert_eq!(
            buang_awalan_verbatim_windows(r"\\?\D:\a\_temp\repo"),
            r"D:\a\_temp\repo"
        );
        assert_eq!(
            buang_awalan_verbatim_windows(r"\\?\UNC\server\share\repo"),
            r"\\server\share\repo"
        );
        assert_eq!(buang_awalan_verbatim_windows("/home/x/repo"), "/home/x/repo");
        assert_eq!(
            buang_awalan_verbatim_windows(r"D:\a\repo"),
            r"D:\a\repo"
        );
        assert_eq!(
            buang_awalan_verbatim_windows("https://contoh.id/repo.git"),
            "https://contoh.id/repo.git"
        );
    }
    #[test]
    fn completion_memuat_semua_flag_help_dan_tabel() {
        // Ekstrak flag dari baris Options di --help:
        // baris diawali dua spasi lalu tanda minus,
        // bagian flag sebelum dua spasi berurutan.
        // Flag git yang disebut di dalam keterangan
        // (mis. --format) tidak ikut, karena bukan
        // flag hiji.
        let mut dari_help: Vec<String> = Vec::new();
        for baris in usage().lines() {
            let isi = baris.trim_start();
            if !baris.starts_with("  -") {
                continue;
            }
            let kepala = isi.split("  ").next().unwrap_or("");
            for token in kepala.split(|c: char| c.is_whitespace() || c == '/') {
                let token = token.trim_end_matches(',');
                if let Some(panjang) = token.strip_prefix("--") {
                    let nama = panjang
                        .split(['[', '='])
                        .next()
                        .unwrap_or("");
                    dari_help.push(format!("--{nama}"));
                }
            }
        }
        assert!(
            dari_help.len() >= 60,
            "ekstraksi flag help cuma {}: {dari_help:?}",
            dari_help.len()
        );
        assert!(dari_help.iter().any(|f| f == "--completion"));
        let skrip: Vec<(&str, String)> = ["bash", "zsh", "fish"]
            .iter()
            .map(|shell| (*shell, skrip_completion(shell)))
            .collect();
        // Setiap flag di help wajib ada di tabel dan
        // di ketiga skrip; flag baru yang lupa masuk
        // tabel bikin tes ini gagal.
        for flag in &dari_help {
            assert!(
                FLAG_RESIMI.iter().any(|f| f.nama == flag),
                "flag {flag} ada di --help tapi tidak ada di FLAG_RESIMI"
            );
            for (shell, isi) in &skrip {
                assert!(
                    isi.contains(flag.as_str()),
                    "flag {flag} dari --help tidak ada di completion {shell}"
                );
            }
        }
        // Sebaliknya setiap flag tabel wajib tampil
        // di help dan di ketiga skrip, bentuk pendek
        // ikut, dan kemunculan pertama urut persis
        // urutan tabel (deterministik, stabil).
        for (shell, isi) in &skrip {
            let mut posisi_terakhir = 0usize;
            for f in FLAG_RESIMI {
                assert!(
                    usage().contains(f.nama),
                    "flag tabel {} tidak ada di --help",
                    f.nama
                );
                // Kemunculan utuh pertama: --nama bukan
                // bagian dari --nama-a.
                let posisi = isi
                    .match_indices(f.nama)
                    .map(|(i, _)| i)
                    .find(|&i| {
                        isi[i + f.nama.len()..]
                            .chars()
                            .next()
                            .map(|c| !(c.is_ascii_alphanumeric() || c == '-'))
                            .unwrap_or(true)
                    })
                    .unwrap_or_else(|| panic!("flag {} tidak ada di completion {shell}", f.nama));
                assert!(
                    posisi >= posisi_terakhir,
                    "urutan flag {} di completion {shell} tidak stabil",
                    f.nama
                );
                posisi_terakhir = posisi;
                if let Some(p) = f.pendek {
                    assert!(
                        isi.contains(p),
                        "flag pendek {p} tidak ada di completion {shell}"
                    );
                }
            }
            // Deterministik: dua kali hasil sama persis
            // dan tidak dipotong.
            assert_eq!(*isi, skrip_completion(shell));
            assert!(isi.len() > 2000, "skrip {shell} kependekan: {}", isi.len());
            assert!(isi.ends_with('\n'));
        }
        // Pilihan nilai tetap ikut disarankan.
        for (shell, isi) in &skrip {
            for pilihan in ["bash", "zsh", "fish", "always", "reftable", "blob:none"] {
                assert!(
                    isi.contains(pilihan),
                    "pilihan {pilihan} tidak ada di completion {shell}"
                );
            }
        }
    }

    #[test]
    fn man_memuat_semua_flag_help_dan_contoh_sah() {
        // Ekstrak flag dari baris Options --help
        // persis seperti tes completion di atas.
        let mut dari_help: Vec<String> = Vec::new();
        for baris in usage().lines() {
            if !baris.starts_with("  -") {
                continue;
            }
            let kepala = baris.trim_start().split("  ").next().unwrap_or("");
            for token in kepala.split(|c: char| c.is_whitespace() || c == '/') {
                let token = token.trim_end_matches(',');
                if let Some(panjang) = token.strip_prefix("--") {
                    let nama = panjang.split(['[', '=']).next().unwrap_or("");
                    dari_help.push(format!("--{nama}"));
                }
            }
        }
        assert!(dari_help.iter().any(|f| f == "--man"));
        let man = halaman_man();
        // Tiap flag help ada di man (bentuk roff
        // \-\-nama) dan --man ada di completion+help.
        for flag in &dari_help {
            assert!(
                man.contains(&escape_roff(flag)),
                "flag {flag} dari --help tidak ada di --man"
            );
        }
        for shell in ["bash", "zsh", "fish"] {
            assert!(
                skrip_completion(shell).contains("--man"),
                "--man tidak ada di completion {shell}"
            );
        }
        // Sebaliknya OPTIONS man persis tabel resmi:
        // satu .TP per flag, urutan tabel, tanpa sisa
        // basi; keterangan tabel ikut tampil.
        let options = man
            .split(".SH OPTIONS\n")
            .nth(1)
            .and_then(|s| s.split(".SH EXAMPLES").next())
            .expect("bagian OPTIONS ada");
        assert_eq!(options.matches(".TP\n").count(), FLAG_RESIMI.len());
        let mut posisi_terakhir = 0usize;
        for f in FLAG_RESIMI {
            let kepala = format!("\\fB{}\\fR", escape_roff(&sintaks_flag_man(f)));
            let posisi = options
                .find(&kepala)
                .unwrap_or_else(|| panic!("flag {} tidak ada di OPTIONS man", f.nama));
            assert!(posisi >= posisi_terakhir, "urutan {} di man tidak stabil", f.nama);
            posisi_terakhir = posisi;
            assert!(
                options.contains(&escape_roff(f.keterangan)),
                "keterangan {} tidak ada di man",
                f.nama
            );
        }
        // Struktur roff wajib, versi crate di .TH,
        // tanggal konstanta tetap, deterministik,
        // murni ASCII, newline akhir, tanpa ANSI/NUL.
        assert!(man.starts_with(&format!(
            ".TH HIJI 1 \"{}\" \"hiji {}\" \"User Commands\"\n",
            TANGGAL_MAN,
            env!("CARGO_PKG_VERSION")
        )));
        for bagian in [
            ".SH NAME\n",
            ".SH SYNOPSIS\n",
            ".SH DESCRIPTION\n",
            ".SH OPTIONS\n",
            ".SH EXAMPLES\n",
            ".EX\n",
            ".EE\n",
            ".SH \"EXIT STATUS\"\n",
            ".SH \"SEE ALSO\"\n",
        ] {
            assert!(man.contains(bagian), "man tidak memuat {bagian:?}");
        }
        assert_eq!(man, halaman_man());
        assert!(man.is_ascii() && man.ends_with('\n'));
        assert!(!man.contains('\u{1b}') && !man.contains('\0'));
        // Tidak ada baris teks diawali titik/apostrof
        // tanpa \& (baris makro dikenal saja).
        for baris in man.lines() {
            if baris.starts_with('.') {
                let makro = baris.split_whitespace().next().unwrap_or("");
                assert!(
                    [".TH", ".SH", ".TP", ".PP", ".br", ".EX", ".EE", ".BR"].contains(&makro),
                    "baris makro asing di man: {baris}"
                );
            }
            assert!(!baris.starts_with('\''), "baris apostrof di man: {baris}");
        }
        // Contoh EXAMPLES hanya sintaks sah: tiap
        // token flag contoh ada di tabel resmi.
        for contoh in CONTOH_MAN {
            assert!(man.contains(&escape_roff(contoh)), "contoh {contoh} tidak di man");
            for token in contoh.split_whitespace() {
                if let Some(flag) = token.strip_prefix("--") {
                    let nama = format!("--{}", flag.split('=').next().unwrap_or(""));
                    assert!(
                        FLAG_RESIMI.iter().any(|f| f.nama == nama),
                        "contoh {contoh} memakai flag asing {nama}"
                    );
                }
            }
        }
    }

    #[test]
    fn archive_prefix_validasi() {
        // Kosong berarti tanpa awalan, kustom
        // dinormalkan berakhir satu '/'.
        assert_eq!(validasi_archive_prefix(""), Ok(String::new()));
        assert_eq!(
            validasi_archive_prefix("rilis/v1"),
            Ok("rilis/v1/".to_string())
        );
        assert_eq!(
            validasi_archive_prefix("rilis/v1/"),
            Ok("rilis/v1/".to_string())
        );
        assert_eq!(
            validasi_archive_prefix("hasil gabungan"),
            Ok("hasil gabungan/".to_string())
        );
        for buruk in [
            "/absolut",
            "C:\\rilis",
            "C:/rilis",
            "../keluar",
            "a/../../b",
            "a//b",
            "a//",
            ".",
            "./a",
            "a/.",
            ".git",
            ".git/hooks",
            "a\\b",
            "a\nb",
            "a\u{7}b",
            "/",
        ] {
            assert!(validasi_archive_prefix(buruk).is_err(), "{buruk:?}");
        }
    }

    #[test]
    fn archive_format_dari_akhiran() {
        // Akhiran menentukan format, tidak peka
        // huruf besar/kecil ASCII, nama dasar
        // tidak kosong dan bukan cuma titik (run
        // 14.01 + 15.01 + 16.01 + 21.01 + 22.01 +
        // 30 Des 00.01, tim Zeus+Aegir+Ra):
        // .ZIP/.Tar.Gz/.TGZ/.tar.XZ/.tar.ZST/
        // .tar.BZ2/.TXZ/.TBZ2/.TZST setara bentuk huruf kecilnya;
        // .tar.tgz/.tgz.zip/.tar.gz.zip/.zip.gz/
        // .gz saja/nama kosong/spasi ekor bukan
        // format sah, begitu juga .xz/.zst/.bz2
        // saja/.tar.xz.zip/.tar.zst.zip/
        // .tar.bz2.zip/.tar.bz2.tgz/.zip.xz/
        // .tar.xz.gz/.tar.bz2.gz/.tar.bz2.bz2;
        // .tar.zip zip, .hidden.tgz/.hidden.zip/
        // .hidden.tar.xz/.hidden.tar.bz2,
        // hasil..ZIP, dan .zip.zip sah.
        assert_eq!(format_archive("hasil.tar"), Some("tar"));
        assert_eq!(format_archive("hasil.tar.gz"), Some("tar.gz"));
        assert_eq!(format_archive("hasil.tgz"), Some("tgz"));
        assert_eq!(format_archive("hasil.zip"), Some("zip"));
        assert_eq!(format_archive("hasil.tar.xz"), Some("tar.xz"));
        assert_eq!(format_archive("hasil.tar.zst"), Some("tar.zst"));
        assert_eq!(format_archive("hasil.tar.bz2"), Some("tar.bz2"));
        assert_eq!(format_archive("hasil.tar.lz4"), Some("tar.lz4"));
        assert_eq!(format_archive("hasil.tar.br"), Some("tar.br"));
        assert_eq!(format_archive("hasil.tar.lzma"), Some("tar.lzma"));
        assert_eq!(format_archive("hasil.tar.7z"), Some("tar.7z"));
        assert_eq!(format_archive("hasil.tar.zpaq"), Some("tar.zpaq"));
        assert_eq!(format_archive("hasil.tar.rz"), Some("tar.rz"));
        assert_eq!(format_archive("hasil.tar.lzo"), Some("tar.lzo"));
        assert_eq!(format_archive("hasil.tar.lz"), Some("tar.lz"));
        // .tar.lrz format baru (run 30 Des 15.01):
        // format kanonis tar.lrz persis.
        assert_eq!(format_archive("hasil.tar.lrz"), Some("tar.lrz"));
        assert_eq!(format_archive("hasil.TAR.LRZ"), Some("tar.lrz"));
        assert_eq!(format_archive("hasil.Tar.LrZ"), Some("tar.lrz"));
        assert_eq!(format_archive(".hidden.tar.lrz"), Some("tar.lrz"));
        assert_eq!(format_archive("folder/hasil.tar.lrz"), Some("tar.lrz"));
        assert_eq!(format_archive("hasil akhir.tar.lrz"), Some("tar.lrz"));
        // .txz alias murni .tar.xz (run 30 Des
        // 09.01): format kanonis tar.xz persis.
        assert_eq!(format_archive("hasil.txz"), Some("tar.xz"));
        assert_eq!(format_archive(".hidden.txz"), Some("tar.xz"));
        assert_eq!(format_archive("folder/hasil.txz"), Some("tar.xz"));
        // .tbz2 alias murni .tar.bz2 (run 30 Des
        // 10.01): format kanonis tar.bz2 persis.
        assert_eq!(format_archive("hasil.tbz2"), Some("tar.bz2"));
        assert_eq!(format_archive(".hidden.tbz2"), Some("tar.bz2"));
        assert_eq!(format_archive("folder/hasil.tbz2"), Some("tar.bz2"));
        // .tzst alias murni .tar.zst (run 30 Des
        // 11.01): format kanonis tar.zst persis.
        assert_eq!(format_archive("hasil.tzst"), Some("tar.zst"));
        assert_eq!(format_archive(".hidden.tzst"), Some("tar.zst"));
        assert_eq!(format_archive("folder/hasil.tzst"), Some("tar.zst"));
        // .tlz alias murni .tar.lzma (run 30 Des
        // 13.01, preseden .tzst).
        assert_eq!(format_archive("hasil.tlz"), Some("tar.lzma"));
        assert_eq!(format_archive("hasil.TLZ"), Some("tar.lzma"));
        assert_eq!(format_archive(".hidden.tlz"), Some("tar.lzma"));
        assert_eq!(format_archive("folder/hasil.tlz"), Some("tar.lzma"));
        // .tbz alias lama murni .tar.bz2/.tbz2
        // (run 30 Des 14.01): format kanonis
        // tar.bz2 persis, .tbz2 tetap utuh.
        assert_eq!(format_archive("hasil.tbz"), Some("tar.bz2"));
        assert_eq!(format_archive("hasil.TBZ"), Some("tar.bz2"));
        assert_eq!(format_archive("hasil.TbZ"), Some("tar.bz2"));
        assert_eq!(format_archive(".hidden.tbz"), Some("tar.bz2"));
        assert_eq!(format_archive("folder/hasil.tbz"), Some("tar.bz2"));
        assert_eq!(format_archive("hasil akhir.tbz"), Some("tar.bz2"));
        assert_eq!(format_archive("hasil.tar.lzma"), Some("tar.lzma"));
        assert_eq!(format_archive("arsip.v1.tar.xz"), Some("tar.xz"));
        assert_eq!(format_archive("arsip hasil.tar.zst"), Some("tar.zst"));
        assert_eq!(format_archive("folder saya/x.tar.tar.gz"), Some("tar.gz"));
        assert_eq!(format_archive("./hasil.tar.gz"), Some("tar.gz"));
        assert_eq!(format_archive("hasil.tar.zip"), Some("zip"));
        assert_eq!(format_archive(".hidden.tgz"), Some("tgz"));
        assert_eq!(format_archive(".hidden.zip"), Some("zip"));
        assert_eq!(format_archive("arsip.zip.zip"), Some("zip"));
        assert_eq!(format_archive(".hidden.tar.xz"), Some("tar.xz"));
        assert_eq!(format_archive(".hidden.tar.zst"), Some("tar.zst"));
        assert_eq!(format_archive(".hidden.tar.bz2"), Some("tar.bz2"));
        assert_eq!(format_archive(".hidden.tar.lz4"), Some("tar.lz4"));
        assert_eq!(format_archive(".hidden.tar.br"), Some("tar.br"));
        assert_eq!(format_archive(".hidden.tar.lzma"), Some("tar.lzma"));
        assert_eq!(format_archive(".hidden.tar.7z"), Some("tar.7z"));
        assert_eq!(format_archive(".hidden.tar.zpaq"), Some("tar.zpaq"));
        assert_eq!(format_archive(".hidden.tar.rz"), Some("tar.rz"));
        assert_eq!(format_archive(".hidden.tar.lzo"), Some("tar.lzo"));
        assert_eq!(format_archive(".hidden.tar.lz"), Some("tar.lz"));
        assert_eq!(format_archive("folder/hasil.tar.lz4"), Some("tar.lz4"));
        assert_eq!(format_archive("folder/hasil.tar.br"), Some("tar.br"));
        assert_eq!(format_archive("folder/hasil.tar.lzma"), Some("tar.lzma"));
        assert_eq!(format_archive("folder/hasil.tar.7z"), Some("tar.7z"));
        assert_eq!(format_archive("folder/hasil.tar.zpaq"), Some("tar.zpaq"));
        assert_eq!(format_archive("folder/hasil.tar.rz"), Some("tar.rz"));
        assert_eq!(format_archive("folder/hasil.tar.lzo"), Some("tar.lzo"));
        assert_eq!(format_archive("folder/hasil.tar.lz"), Some("tar.lz"));
        assert_eq!(format_archive("folder/hasil.tar.bz2"), Some("tar.bz2"));
        assert_eq!(format_archive("folder/hasil.tar.xz"), Some("tar.xz"));
        // Kapitalisasi apa pun kedua puluh satu akhiran
        // setara bentuk huruf kecilnya (run 22.01).
        for (nama, format) in [
            ("hasil.TAR", "tar"),
            ("hasil.TaR", "tar"),
            ("hasil.TAR.GZ", "tar.gz"),
            ("hasil.Tar.Gz", "tar.gz"),
            ("hasil.tar.GZ", "tar.gz"),
            ("hasil.TGZ", "tgz"),
            ("hasil.TgZ", "tgz"),
            ("hasil.ZIP", "zip"),
            ("hasil.ZiP", "zip"),
            ("hasil.TAR.XZ", "tar.xz"),
            ("hasil.tar.XZ", "tar.xz"),
            ("hasil.TAR.ZST", "tar.zst"),
            ("hasil.tar.ZST", "tar.zst"),
            ("hasil.Tar.Zst", "tar.zst"),
            ("hasil.TAR.BZ2", "tar.bz2"),
            ("hasil.tar.BZ2", "tar.bz2"),
            ("hasil.Tar.Bz2", "tar.bz2"),
            ("hasil.TAR.LZ4", "tar.lz4"),
            ("hasil.tar.LZ4", "tar.lz4"),
            ("hasil.Tar.Lz4", "tar.lz4"),
            ("hasil.TAR.BR", "tar.br"),
            ("hasil.tar.BR", "tar.br"),
            ("hasil.Tar.Br", "tar.br"),
            ("hasil.TAR.LZMA", "tar.lzma"),
            ("hasil.tar.LZMA", "tar.lzma"),
            ("hasil.Tar.Lzma", "tar.lzma"),
            ("hasil.TAR.7Z", "tar.7z"),
            ("hasil.tar.7Z", "tar.7z"),
            ("hasil.Tar.7z", "tar.7z"),
            ("hasil.TAR.ZPAQ", "tar.zpaq"),
            ("hasil.tar.ZPAQ", "tar.zpaq"),
            ("hasil.Tar.Zpaq", "tar.zpaq"),
            ("hasil.TAR.RZ", "tar.rz"),
            ("hasil.tar.RZ", "tar.rz"),
            ("hasil.Tar.Rz", "tar.rz"),
            ("hasil.TAR.LZO", "tar.lzo"),
            ("hasil.tar.LZO", "tar.lzo"),
            ("hasil.Tar.Lzo", "tar.lzo"),
            ("hasil.TAR.LZ", "tar.lz"),
            ("hasil.tar.LZ", "tar.lz"),
            ("hasil.Tar.Lz", "tar.lz"),
            ("hasil.TAR.LRZ", "tar.lrz"),
            ("hasil.tar.LRZ", "tar.lrz"),
            ("hasil.Tar.Lrz", "tar.lrz"),
            ("hasil.TXZ", "tar.xz"),
            ("hasil.TxZ", "tar.xz"),
            ("hasil.TBZ2", "tar.bz2"),
            ("hasil.TbZ2", "tar.bz2"),
            ("hasil.TZST", "tar.zst"),
            ("hasil.TzSt", "tar.zst"),
            (".hasil.ZIP", "zip"),
            ("hasil..ZIP", "zip"),
            ("folder/HASIL.Tar.Gz", "tar.gz"),
        ] {
            assert_eq!(format_archive(nama), Some(format), "{nama:?}");
        }
        for buruk in [
            "hasil.tar.tgz",
            "hasil.tgz.zip",
            "hasil.zip.gz",
            "hasil.gz",
            ".tar",
            ".tar.gz",
            ".tgz",
            ".zip",
            "folder/.tar.gz",
            "folder/.tgz",
            "folder/.zip",
            "hasil.tar.gz ",
            "hasil.tgz ",
            "hasil.zip ",
            "hasil.tar.",
            "hasil.tgz.",
            "hasil.zip.",
            "hasil",
            "hasil.tar.gz/",
            "hasil.tgz/",
            "hasil.zip/",
            "hasil.xz",
            "hasil.zst",
            "hasil.tar.xz.zip",
            "hasil.tar.zst.zip",
            "hasil.tar.xz.tgz",
            "hasil.tar.zst.tgz",
            "hasil.zip.xz",
            "hasil.tar.xz.gz",
            "hasil.tar.xz.bak",
            ".tar.xz",
            ".tar.zst",
            "folder/.tar.xz",
            "folder/.tar.zst",
            "hasil.tar.xz ",
            "hasil.tar.zst ",
            "hasil.tar.xz.",
            "hasil.tar.zst.",
            "hasil.tar.xz/",
            "hasil.tar.zst/",
            "hasil.bz2",
            "hasil.tar.bz2.zip",
            "hasil.tar.bz2.tgz",
            "hasil.tar.bz2.gz",
            "hasil.tar.bz2.bz2",
            ".tar.bz2",
            "folder/.tar.bz2",
            "..tar.bz2",
            "hasil.tar.bz2 ",
            "hasil.tar.bz2.",
            "hasil.tar.bz2/",
            "hasil.lz4",
            "hasil.tar.lz4.zip",
            "hasil.tar.lz4.tgz",
            "hasil.tgz.lz4",
            "hasil.tar.lz4.gz",
            "hasil.tar.lz4.lz4",
            ".tar.lz4",
            "folder/.tar.lz4",
            "..tar.lz4",
            "hasil.tar.lz4 ",
            "hasil.tar.lz4.",
            "hasil.tar.lz4/",
            "hasil.br",
            "hasil.tar.br.zip",
            "hasil.tar.br.tgz",
            "hasil.tgz.br",
            "hasil.tar.br.gz",
            "hasil.tar.br.br",
            ".tar.br",
            "folder/.tar.br",
            "..tar.br",
            "hasil.tar.br ",
            "hasil.tar.br.",
            "hasil.tar.br/",
            "hasil.lzma",
            "hasil.tar.lzma.zip",
            "hasil.tar.lzma.tgz",
            "hasil.tgz.lzma",
            "hasil.tar.lzma.gz",
            "hasil.tar.lzma.lzma",
            ".tar.lzma",
            "folder/.tar.lzma",
            "..tar.lzma",
            "hasil.tar.lzma ",
            "hasil.tar.lzma.",
            "hasil.tar.lzma/",
            "hasil.7z",
            "hasil.tar.7z.zip",
            "hasil.tar.7z.tgz",
            "hasil.tar.tar.7z",
            "hasil.tgz.7z",
            "hasil.tar.7z.gz",
            "hasil.tar.7z.7z",
            ".tar.7z",
            "folder/.tar.7z",
            "..tar.7z",
            "hasil.tar.7z ",
            "hasil.tar.7z.",
            "hasil.tar.7z/",
            "hasil.zpaq",
            "hasil.tar.zpaq.zip",
            "hasil.tar.zpaq.tgz",
            "hasil.tar.tar.zpaq",
            "hasil.tgz.zpaq",
            "hasil.tar.zpaq.gz",
            "hasil.tar.zpaq.zpaq",
            "hasil.tar.7z.zpaq",
            "hasil.tar.zpaq.7z",
            ".tar.zpaq",
            "folder/.tar.zpaq",
            "..tar.zpaq",
            "hasil.tar.zpaq ",
            "hasil.tar.zpaq.",
            "hasil.tar.zpaq/",
            "hasil.rz",
            "hasil.tar.rz.zip",
            "hasil.tar.rz.tgz",
            "hasil.tar.tar.rz",
            "hasil.tgz.rz",
            "hasil.tar.rz.gz",
            "hasil.tar.rz.rz",
            "hasil.tar.zpaq.rz",
            "hasil.tar.rz.zpaq",
            ".tar.rz",
            "folder/.tar.rz",
            "..tar.rz",
            "hasil.tar.rz ",
            "hasil.tar.rz.",
            "hasil.tar.rz/",
            "hasil.lzo",
            "hasil.tar.lzo.zip",
            "hasil.tar.lzo.tgz",
            "hasil.tar.tar.lzo",
            "hasil.tgz.lzo",
            "hasil.tar.lzo.gz",
            "hasil.tar.lzo.lzo",
            "hasil.tar.rz.lzo",
            "hasil.tar.lzo.rz",
            ".tar.lzo",
            "folder/.tar.lzo",
            "..tar.lzo",
            "hasil.tar.lzo ",
            "hasil.tar.lzo.",
            "hasil.tar.lzo/",
            "hasil.Tar.Lzo.Zip",
            "hasil.Tar.Rz.Zip",
            "hasil.lz",
            "hasil.tar.lz.zip",
            "hasil.tar.lz.tgz",
            "hasil.tar.tar.lz",
            "hasil.tgz.lz",
            "hasil.tar.lz.gz",
            "hasil.tar.lz.lz",
            "hasil.tar.lzo.lz",
            "hasil.tar.lz.lzo",
            "hasil.tar.lzz",
            ".tar.lz",
            "folder/.tar.lz",
            "..tar.lz",
            "hasil.tar.lz ",
            "hasil.tar.lz.",
            "hasil.tar.lz/",
            "hasil.Tar.Lz.Zip",
            "hasil.lrz",
            "hasil.tar.lrz.zip",
            "hasil.tar.lrz.tgz",
            "hasil.tar.tar.lrz",
            "hasil.tgz.lrz",
            "hasil.tar.lrz.gz",
            "hasil.tar.lrz.lrz",
            "hasil.tar.lz.lrz",
            "hasil.tar.lrz.txz",
            "hasil.tar.lrz.tbz2",
            "hasil.tar.lrz.tzst",
            "hasil.tar.lrz.tlz",
            "hasil.tar.lrz.tbz",
            "hasil.tar.lrzz",
            ".tar.lrz",
            "folder/.tar.lrz",
            "..tar.lrz",
            "hasil.tar.lrz ",
            "hasil.tar.lrz.",
            "hasil.tar.lrz/",
            "hasil.Tar.Lrz.Zip",
            "hasil.tar.txz",
            "hasil.txz.zip",
            "hasil.txz.tgz",
            "hasil.txz.gz",
            "hasil.tgz.txz",
            "hasil.zip.txz",
            "hasil.tar.xz.txz",
            "hasil.tar.gz.txz",
            "hasil.tar.lz.txz",
            ".txz",
            "folder/.txz",
            "..txz",
            "hasil.txz ",
            "hasil.txz.",
            "hasil.txz/",
            "hasil.Tar.Txz",
            "hasil.TXZ.ZIP",
            "hasil.tar.tbz2",
            "hasil.tbz2.zip",
            "hasil.tbz2.tgz",
            "hasil.tbz2.txz",
            "hasil.tbz2.gz",
            "hasil.tgz.tbz2",
            "hasil.zip.tbz2",
            "hasil.txz.tbz2",
            "hasil.tar.bz2.tbz2",
            "hasil.tar.gz.tbz2",
            "hasil.tar.lz.tbz2",
            ".tbz2",
            "folder/.tbz2",
            "..tbz2",
            "hasil.tbz2 ",
            "hasil.tbz2.",
            "hasil.tbz2/",
            "hasil.Tar.Tbz2",
            "hasil.TBZ2.ZIP",
            "hasil.tar.tzst",
            "hasil.tzst.zip",
            "hasil.tzst.tgz",
            "hasil.tzst.txz",
            "hasil.tzst.tbz2",
            "hasil.tzst.gz",
            "hasil.tgz.tzst",
            "hasil.zip.tzst",
            "hasil.txz.tzst",
            "hasil.tbz2.tzst",
            "hasil.tar.zst.tzst",
            "hasil.tar.gz.tzst",
            "hasil.tar.lz.tzst",
            ".tzst",
            "folder/.tzst",
            "..tzst",
            "hasil.tzst ",
            "hasil.tzst.",
            "hasil.tzst/",
            "hasil.tar.tlz",
            "hasil.tlz.zip",
            "hasil.tlz.tgz",
            "hasil.tlz.txz",
            "hasil.tlz.tbz2",
            "hasil.tlz.tzst",
            "hasil.tlz.gz",
            ".tlz",
            "folder/.tlz",
            "..tlz",
            "hasil.tlz ",
            "hasil.tlz.",
            "hasil.tar.tbz",
            "hasil.tbz.zip",
            "hasil.tbz.tgz",
            "hasil.tbz.txz",
            "hasil.tbz.tbz2",
            "hasil.tbz.tzst",
            "hasil.tbz.tlz",
            "hasil.tbz.gz",
            "hasil.tgz.tbz",
            "hasil.zip.tbz",
            "hasil.txz.tbz",
            "hasil.tbz2.tbz",
            "hasil.tzst.tbz",
            "hasil.tlz.tbz",
            "hasil.tar.bz2.tbz",
            "hasil.tar.gz.tbz",
            "hasil.tar.lz.tbz",
            ".tbz",
            "folder/.tbz",
            "..tbz",
            "hasil.tbz ",
            "hasil.tbz.",
            "hasil.tbz/",
            "hasil.Tar.Tbz",
            "hasil.TBZ.ZIP",
            "hasil.Tar.Tzst",
            "hasil.TZST.ZIP",
            "hasil.Tar.Zpaq.Zip",
            "hasil.Tar.7Z.Zip",
            "hasil.Tar.Lzma.Zip",
            "hasil.Tar.Br.Zip",
            "hasil.Tar.Lz4.Zip",
            "hasil.Tar.Bz2.Zip",
            "hasil.TAR.GZ.ZIP",
            "hasil.tar.gz.zip",
            "hasil.tar.gz.tgz",
            "hasil.TAR.TGZ",
            "hasil.TGZ.ZIP",
            "hasil.Tar.Xz.Zip",
            "hasil.RAR",
            "hasil.ZIPX",
            "hasil.tar.gz.backup",
            ".ZIP",
            ".Tar.Gz",
            ".TGZ",
            ".TAR.XZ",
            "folder/.ZIP",
            "folder/..zip",
            "..zip",
            "..tar.gz",
            "...ZIP",
            "hasil.ZIP ",
            "hasil.ZIP.",
            "hasil.\u{ff5a}\u{ff49}\u{ff50}",
            "",
        ] {
            assert_eq!(format_archive(buruk), None, "{buruk:?}");
        }
        assert_eq!(label_archive("hasil.tar"), "tar");
        assert_eq!(label_archive("hasil.tar.gz"), "tar+gzip");
        assert_eq!(label_archive("hasil.tgz"), "tar+gzip");
        assert_eq!(label_archive("hasil.zip"), "zip");
        assert_eq!(label_archive("hasil.tar.xz"), "tar+xz");
        assert_eq!(label_archive("hasil.tar.zst"), "tar+zstd");
        assert_eq!(label_archive("hasil.tar.bz2"), "tar+bzip2");
        assert_eq!(label_archive("hasil.tar.lz4"), "tar+lz4");
        assert_eq!(label_archive("hasil.tar.br"), "tar+brotli");
        assert_eq!(label_archive("hasil.tar.lzma"), "tar+lzma");
        assert_eq!(label_archive("hasil.tar.7z"), "tar+7z");
        assert_eq!(label_archive("hasil.tar.zpaq"), "tar+zpaq");
        assert_eq!(label_archive("hasil.tar.rz"), "tar+rzip");
        assert_eq!(label_archive("hasil.tar.lzo"), "tar+lzop");
        assert_eq!(label_archive("hasil.tar.lz"), "tar+lzip");
        assert_eq!(label_archive("hasil.tar.lrz"), "tar+lrzip");
        // Label kanonis huruf kecil walau akhiran
        // huruf besar (Bestla/Thoth).
        assert_eq!(label_archive("hasil.Tar.Gz"), "tar+gzip");
        assert_eq!(label_archive("hasil.ZIP"), "zip");
        assert_eq!(label_archive("hasil.tar.XZ"), "tar+xz");
        assert_eq!(label_archive("hasil.tar.ZST"), "tar+zstd");
        assert_eq!(label_archive("hasil.tar.BZ2"), "tar+bzip2");
        assert_eq!(label_archive("hasil.tar.LZ4"), "tar+lz4");
        assert_eq!(label_archive("hasil.tar.BR"), "tar+brotli");
        assert_eq!(label_archive("hasil.tar.LZMA"), "tar+lzma");
        assert_eq!(label_archive("hasil.tar.7Z"), "tar+7z");
        assert_eq!(label_archive("hasil.tar.ZPAQ"), "tar+zpaq");
        assert_eq!(label_archive("hasil.tar.RZ"), "tar+rzip");
        assert_eq!(label_archive("hasil.tar.LZO"), "tar+lzop");
        assert_eq!(label_archive("hasil.tar.LZ"), "tar+lzip");
        assert_eq!(label_archive("hasil.tar.LRZ"), "tar+lrzip");
        assert_eq!(label_archive("hasil.txz"), "tar+xz");
        assert_eq!(label_archive("hasil.TXZ"), "tar+xz");
        assert_eq!(label_archive("hasil.tbz2"), "tar+bzip2");
        assert_eq!(label_archive("hasil.TBZ2"), "tar+bzip2");
        assert_eq!(label_archive("hasil.tbz"), "tar+bzip2");
        assert_eq!(label_archive("hasil.TBZ"), "tar+bzip2");
        assert_eq!(label_archive("hasil.tzst"), "tar+zstd");
        assert_eq!(label_archive("hasil.tlz"), "tar+lzma");
        assert_eq!(label_archive("hasil.TZST"), "tar+zstd");
        // Alat kompresor luar cuma buat sepuluh format
        // pipa; format lama tetap urusan git.
        // Tingkat bzip2 dipaku eksplisit -6
        // (Varuna) dan kualitas brotli dipaku
        // eksplisit 6 (Izanagi), bukan bawaan
        // alatnya.
        assert_eq!(kompresor_archive("tar.xz").map(|k| k.0), Some("xz"));
        assert_eq!(kompresor_archive("tar.zst").map(|k| k.0), Some("zstd"));
        assert_eq!(
            kompresor_archive("tar.bz2"),
            Some(("bzip2", &["-6", "-c"][..]))
        );
        assert_eq!(
            kompresor_archive("tar.lz4"),
            Some(("lz4", &["-q", "-c"][..]))
        );
        assert_eq!(
            kompresor_archive("tar.br"),
            Some(("brotli", &["-q", "6", "-c"][..]))
        );
        // LZMA-Alone usang dipaku eksplisit lewat
        // xz (Thoth/Set run 30 Des 03.01), bukan
        // wadah xz modern.
        assert_eq!(
            kompresor_archive("tar.lzma"),
            Some((
                "xz",
                &[
                    "--format=lzma",
                    "-6",
                    "--compress",
                    "--stdout",
                    "--threads=1"
                ][..]
            ))
        );
        // tar.7z kandidat berurutan 7zz, 7z, 7za
        // argv dipaku persis (Hephaestus/Loki run
        // 30 Des 04.01), tanpa nama berkas.
        assert_eq!(
            kandidat_kompresor_archive("tar.7z"),
            &[
                (
                    "7zz",
                    &[
                        "a", "-t7z", "-sihiji.tar", "-so", "-mx=6", "-mmt=1",
                        "-mtm=off", "-y", "-bso0", "-bsp0"
                    ][..]
                ),
                (
                    "7z",
                    &[
                        "a", "-t7z", "-sihiji.tar", "-so", "-mx=6", "-mmt=1",
                        "-mtm=off", "-y", "-bso0", "-bsp0"
                    ][..]
                ),
                (
                    "7za",
                    &[
                        "a", "-t7z", "-sihiji.tar", "-so", "-mx=6", "-mmt=1",
                        "-mtm=off", "-y", "-bso0", "-bsp0"
                    ][..]
                ),
            ][..]
        );
        // tar.zpaq satu alat zpaq argv dipaku
        // persis (run 30 Des 05.01), tanpa nama
        // berkas: arsip "-" stdout, berkas "-"
        // stdin, level -method 3, -threads 1.
        assert_eq!(
            kandidat_kompresor_archive("tar.zpaq"),
            &[("zpaq", &["add", "-", "-", "-method", "3", "-threads", "1"][..])][..]
        );
        // tar.rz satu alat rzip argv dipaku
        // persis (run 30 Des 06.01), tanpa nama
        // berkas: level -6, berkas "-" stdin,
        // arsip ke stdout.
        assert_eq!(
            kandidat_kompresor_archive("tar.rz"),
            &[("rzip", &["-6", "-"][..])][..]
        );
        // tar.lzo satu alat lzop argv dipaku
        // persis (run 30 Des 07.01), tanpa nama
        // berkas: level -6, -c stdout, berkas
        // "-" stdin.
        assert_eq!(
            kandidat_kompresor_archive("tar.lzo"),
            &[("lzop", &["-6", "-c", "-"][..])][..]
        );
        // tar.lz satu alat lzip argv dipaku
        // -c -q -6 (run 30 Des 08.01)
        assert_eq!(
            kandidat_kompresor_archive("tar.lz"),
            &[("lzip", &["-c", "-q", "-6"][..])][..]
        );
        // tar.lrz satu alat lrzip argv dipaku
        // -Q -L 6 -p 1 - (run 30 Des 15.01),
        // tanpa nama berkas: berkas "-" stdin,
        // arsip ke stdout, level 6, satu thread.
        assert_eq!(
            kandidat_kompresor_archive("tar.lrz"),
            &[("lrzip", &["-Q", "-L", "6", "-p", "1", "-"][..])][..]
        );
        assert_eq!(kompresor_archive("tar.gz"), None);
        assert_eq!(kompresor_archive("zip"), None);
        // Stderr git tanpa dukungan format dikenali
        // per format, kegagalan lain tidak salah
        // kode (Persephone/Artemis).
        assert!(archive_format_tidak_didukung(
            "fatal: Unknown archive format 'tar.gz'",
            "tar.gz"
        ));
        assert!(archive_format_tidak_didukung(
            "fatal: Unknown archive format 'tgz'",
            "tgz"
        ));
        assert!(archive_format_tidak_didukung(
            "fatal: Unknown archive format 'zip'",
            "zip"
        ));
        assert!(archive_format_tidak_didukung(
            "fatal: Unknown archive format 'tar.xz'",
            "tar.xz"
        ));
        assert!(archive_format_tidak_didukung(
            "fatal: Unknown archive format 'tar.zst'",
            "tar.zst"
        ));
        assert!(archive_format_tidak_didukung(
            "fatal: Unknown archive format 'tar.bz2'",
            "tar.bz2"
        ));
        assert!(archive_format_tidak_didukung(
            "fatal: Unknown archive format 'tar.lz4'",
            "tar.lz4"
        ));
        assert!(archive_format_tidak_didukung(
            "fatal: Unknown archive format 'tar.br'",
            "tar.br"
        ));
        assert!(archive_format_tidak_didukung(
            "fatal: Unknown archive format 'tar.lzma'",
            "tar.lzma"
        ));
        assert!(archive_format_tidak_didukung(
            "fatal: Unknown archive format 'tar.7z'",
            "tar.7z"
        ));
        assert!(archive_format_tidak_didukung(
            "fatal: Unknown archive format 'tar.zpaq'",
            "tar.zpaq"
        ));
        assert!(archive_format_tidak_didukung(
            "fatal: Unknown archive format 'tar.rz'",
            "tar.rz"
        ));
        assert!(archive_format_tidak_didukung(
            "fatal: Unknown archive format 'tar.lzo'",
            "tar.lzo"
        ));
        assert!(archive_format_tidak_didukung(
            "fatal: Unknown archive format 'tar.lz'",
            "tar.lz"
        ));
        assert!(archive_format_tidak_didukung(
            "fatal: Unknown archive format 'tar.lrz'",
            "tar.lrz"
        ));
        assert!(!archive_format_tidak_didukung(
            "fatal: not a git repository",
            "zip"
        ));
        // Semua permukaan resmi menyebut kedelapan belas
        // akhiran dan aturan tidak peka hurufnya
        // (Sol/Thoth/Ran/Gna): help, completion
        // ketiga shell (saringan akhiran ikut
        // menyarankan kapitalisasi apa pun), man
        // + contoh campuran.
        assert!(usage().contains(".tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz"));
        assert!(usage().contains(
            "Archive endings are case-insensitive; .ZIP, .Tar.Gz, and .TGZ are equivalent to their lower-case forms"
        ));
        assert!(skrip_completion("bash").contains(
            "*.[tT][aA][rR]|*.[tT][aA][rR].[gG][zZ]|*.[tT][gG][zZ]|*.[zZ][iI][pP]|*.[tT][aA][rR].[xX][zZ]|*.[tT][aA][rR].[zZ][sS][tT]|*.[tT][aA][rR].[bB][zZ]2|*.[tT][aA][rR].[lL][zZ]4|*.[tT][aA][rR].[bB][rR]|*.[tT][aA][rR].[lL][zZ][mM][aA]|*.[tT][aA][rR].7[zZ]|*.[tT][aA][rR].[zZ][pP][aA][qQ]|*.[tT][aA][rR].[rR][zZ]|*.[tT][aA][rR].[lL][zZ][oO]|*.[tT][aA][rR].[lL][zZ]|*.[tT][aA][rR].[lL][rR][zZ]|*.[tT][xX][zZ]|*.[tT][bB][zZ]2|*.[tT][zZ][sS][tT]|*.[tT][lL][zZ]|*.[tT][bB][zZ]"
        ));
        assert!(skrip_completion("zsh").contains("*.[tT][gG][zZ](-.)"));
        assert!(skrip_completion("zsh").contains("*.[zZ][iI][pP](-.)"));
        assert!(skrip_completion("zsh").contains("*.[tT][aA][rR].[xX][zZ](-.)"));
        assert!(skrip_completion("zsh").contains("*.[tT][aA][rR].[zZ][sS][tT](-.)"));
        assert!(skrip_completion("zsh").contains("*.[tT][aA][rR].[bB][zZ]2(-.)"));
        assert!(skrip_completion("zsh").contains("*.[tT][aA][rR].[lL][zZ]4(-.)"));
        assert!(skrip_completion("zsh").contains("*.[tT][aA][rR].[bB][rR](-.)"));
        assert!(skrip_completion("zsh").contains("*.[tT][aA][rR].[lL][zZ][mM][aA](-.)"));
        assert!(skrip_completion("zsh").contains("*.[tT][aA][rR].7[zZ](-.)"));
        assert!(skrip_completion("zsh").contains("*.[tT][aA][rR].[zZ][pP][aA][qQ](-.)"));
        assert!(skrip_completion("zsh").contains("*.[tT][aA][rR].[rR][zZ](-.)"));
        assert!(skrip_completion("zsh").contains("*.[tT][aA][rR].[lL][zZ][oO](-.)"));
        assert!(skrip_completion("zsh").contains("*.[tT][aA][rR].[lL][zZ](-.) *.[tT][aA][rR].[lL][rR][zZ](-.) *.[tT][xX][zZ](-.) *.[tT][bB][zZ]2(-.) *.[tT][zZ][sS][tT](-.) *.[tT][lL][zZ](-.) *.[tT][bB][zZ](-.)"));
        let fish = skrip_completion("fish");
        assert!(fish.contains("__fish_complete_suffix .tar"));
        assert!(fish.contains(" .Tar.Gz"));
        assert!(fish.contains(" .ZIP"));
        assert!(fish.contains(" .tar.XZ"));
        assert!(fish.contains(" .TAR.ZST"));
        assert!(fish.contains(" .tar.BZ2"));
        assert!(fish.contains(" .TAR.BZ2"));
        assert!(fish.contains(" .tar.LZ4"));
        assert!(fish.contains(" .TAR.LZ4"));
        assert!(fish.contains(" .tar.BR"));
        assert!(fish.contains(" .TAR.BR"));
        assert!(fish.contains(" .tar.LZMA"));
        assert!(fish.contains(" .TAR.LZMA"));
        assert!(fish.contains(" .tar.7z"));
        assert!(fish.contains(" .TAR.7Z"));
        assert!(fish.contains(" .tar.zpaq"));
        assert!(fish.contains(" .TAR.ZPAQ"));
        assert!(fish.contains(" .tar.rz"));
        assert!(fish.contains(" .TAR.RZ"));
        assert!(fish.contains(" .tar.lzo"));
        assert!(fish.contains(" .TAR.LZO"));
        assert!(fish.contains(" .tar.lz "));
        assert!(fish.contains(" .TAR.LZ"));
        assert!(fish.contains(" .txz "));
        assert!(fish.contains(" .TXZ"));
        assert!(fish.contains(" .tbz2 "));
        assert!(fish.contains(" .TBZ2"));
        assert!(fish.contains(" .tzst "));
        assert!(fish.contains(" .tlz "));
        assert!(fish.contains(" .tbz "));
        assert!(fish.contains(" .TBZ"));
        assert!(fish.contains(" .TZST"));
        let man = halaman_man();
        assert!(
            man.contains(".tar, .tar.gz, .tgz, .zip, .tar.xz, .tar.zst, .tar.bz2, .tar.lz4, .tar.br, .tar.lzma, .tar.7z, .tar.zpaq, .tar.rz, .tar.lzo, .tar.lz, .tar.lrz, .txz, .tbz2, .tzst, .tlz, or .tbz"),
            "man tanpa kedua puluh satu akhiran arsip"
        );
        assert!(man.contains("merged.tgz"), "man tanpa contoh .tgz");
        assert!(man.contains("merged.zip"), "man tanpa contoh .zip");
        assert!(man.contains("merged.tar.xz"), "man tanpa contoh .tar.xz");
        assert!(man.contains("merged.tar.zst"), "man tanpa contoh .tar.zst");
        assert!(man.contains("merged.tar.bz2"), "man tanpa contoh .tar.bz2");
        assert!(man.contains("merged.tar.lz4"), "man tanpa contoh .tar.lz4");
        assert!(man.contains("merged.tar.br"), "man tanpa contoh .tar.br");
        assert!(man.contains("merged.tar.lzma"), "man tanpa contoh .tar.lzma");
        assert!(man.contains("merged.tar.7z"), "man tanpa contoh .tar.7z");
        assert!(man.contains("merged.tar.zpaq"), "man tanpa contoh .tar.zpaq");
        assert!(man.contains("merged.tar.rz"), "man tanpa contoh .tar.rz");
        assert!(man.contains("merged.tar.lzo"), "man tanpa contoh .tar.lzo");
        assert!(man.contains("merged.tar.lz\n"), "man tanpa contoh .tar.lz");
        assert!(man.contains("merged.txz\n"), "man tanpa contoh .txz");
        assert!(man.contains("merged.tbz2\n"), "man tanpa contoh .tbz2");
        assert!(man.contains("merged.tzst\n"), "man tanpa contoh .tzst");
        assert!(man.contains("merged.tlz\n"), "man tanpa contoh .tlz");
        assert!(man.contains("merged.tbz\n"), "man tanpa contoh .tbz");
        assert!(
            man.contains("case\\-insensitive"),
            "man tanpa aturan akhiran tidak peka huruf"
        );
        assert!(
            man.contains("merged.Tar.Gz"),
            "man tanpa contoh akhiran campuran"
        );
    }

    #[test]
    fn escape_roff_benar() {
        assert_eq!(escape_roff("--gpg-sign"), "\\-\\-gpg\\-sign");
        assert_eq!(escape_roff(".git"), "\\&.git");
        assert_eq!(escape_roff("'kutip"), "\\&'kutip");
        assert_eq!(escape_roff("C:\\repo"), "C:\\erepo");
        assert_eq!(escape_roff("\\fB"), "\\efB");
        assert_eq!(escape_roff("\\-"), "\\e\\-");
        assert_eq!(escape_roff("--tag-message=<pesan>"), "\\-\\-tag\\-message=<pesan>");
        assert_eq!(escape_roff("caf\u{e9}"), "caf\\[u00E9]");
        assert_eq!(escape_roff("a\u{2014}b"), "a\\[u2014]b");
        assert_eq!(escape_roff("\u{1f600}"), "\\[u1F600]");
        assert_eq!(escape_roff(".\u{e9}"), "\\&.\\[u00E9]");
        assert_eq!(escape_roff("satu\n.dua\n'tiga"), "satu\n\\&.dua\n\\&'tiga");
        assert!(escape_roff("caf\u{e9} \u{1f600}").is_ascii());
    }
    #[test]
    fn archive_sha256_baris_dan_streaming() {
        // Format sha256sum standar: hex, dua spasi,
        // nama berkas saja, newline.
        assert_eq!(
            baris_sha256sum("abc123", "hasil.tar"),
            "abc123  hasil.tar\n"
        );
        // Backslash di nama di-escape cara GNU:
        // awalan backslash, backslash digandakan.
        assert_eq!(
            baris_sha256sum("abc123", r"a\b.tar"),
            "\\abc123  a\\\\b.tar\n"
        );
        // Streaming bertahap sama dengan sekali
        // jalan, termasuk melewati batas blok 64
        // dan potongan baca 64 KiB.
        let data: Vec<u8> = (0..200_000u32).map(|i| (i % 251) as u8).collect();
        let mut bertahap = Sha256::baru();
        for potongan in data.chunks(65_537) {
            bertahap.tambah(potongan);
        }
        assert_eq!(bertahap.selesai(), sha256_hex(&data));
        let path = std::env::temp_dir().join(format!(
            "hiji-tes-sha256-{}",
            std::process::id()
        ));
        std::fs::write(&path, &data).unwrap();
        let hasil = sha256_berkas_hex(&path).unwrap();
        let _ = std::fs::remove_file(&path);
        assert_eq!(hasil, sha256_hex(&data));
    }

    /// Tabel kode galat README lawan registri
    /// KODE_GALAT lawan literal kode di source
    /// (run 31 Des 2026 20.01, tim Zeus+Aegir+Ra,
    /// kontrak Apollo/Poseidon/Gna/Fuxi): tabel
    /// di antara penanda error-codes harus memuat
    /// persis kode registri, urutan sama, exit
    /// semua 1, tanpa dobel; tiap kode registri
    /// harus benar-benar muncul di source di luar
    /// registri itu sendiri (literal "kode" atau
    /// (kode) di pesan teks --man/--completion);
    /// dan tiap literal snake_case di source
    /// harus kode registri atau masuk daftar
    /// bukan-kode eksplisit di bawah, supaya kode
    /// baru yang lupa didokumentasikan langsung
    /// menggagalkan tes, bukan basi diam-diam.
    #[test]
    fn tabel_kode_galat_readme_konsisten() {
        let akar = std::path::Path::new(env!("CARGO_MANIFEST_DIR"));
        let readme = std::fs::read_to_string(akar.join("README.md"))
            .expect("README.md harus terbaca dari tes");
        let awal = readme
            .find("<!-- error-codes:start -->")
            .expect("penanda error-codes:start hilang dari README");
        let akhir = readme
            .find("<!-- error-codes:end -->")
            .expect("penanda error-codes:end hilang dari README");
        assert!(awal < akhir, "penanda tabel kode galat terbalik");
        let mut dari_readme: Vec<String> = Vec::new();
        for baris in readme[awal..akhir].lines() {
            let baris = baris.trim();
            if !baris.starts_with("| `") {
                continue;
            }
            let sel: Vec<&str> = baris.split('|').collect();
            assert_eq!(
                sel.len(),
                6,
                "baris tabel kode galat harus 4 kolom: {baris}"
            );
            let kode = sel[1].trim().trim_matches('`');
            assert_eq!(
                sel[2].trim(),
                "1",
                "exit kode {kode} di README harus 1"
            );
            assert!(
                !sel[3].trim().is_empty() && !sel[4].trim().is_empty(),
                "arti dan pemicu kode {kode} tidak boleh kosong"
            );
            dari_readme.push(kode.to_string());
        }
        let registri: Vec<String> =
            KODE_GALAT.iter().map(|k| k.to_string()).collect();
        assert_eq!(
            dari_readme, registri,
            "tabel kode galat README harus sama persis (isi dan urutan tahap) dengan KODE_GALAT"
        );

        // Source di luar modul tes dan di luar blok
        // registri itu sendiri.
        // Checkout Windows bisa CRLF: normalkan
        // dulu supaya pemisah modul tes ketemu.
        let source = std::fs::read_to_string(akar.join("src/main.rs"))
            .expect("src/main.rs harus terbaca dari tes")
            .replace("\r\n", "\n");
        let badan = source
            .split("\n#[cfg(test)]\nmod tests")
            .next()
            .expect("badan source sebelum modul tes");
        let reg_awal = badan
            .find("const KODE_GALAT")
            .expect("registri KODE_GALAT hilang dari source");
        let reg_akhir = badan[reg_awal..]
            .find("];")
            .map(|i| reg_awal + i + 2)
            .expect("blok registri KODE_GALAT tidak tertutup");
        let luar_registri = format!(
            "{}{}",
            &badan[..reg_awal],
            &badan[reg_akhir..]
        );
        for kode in KODE_GALAT {
            assert!(
                luar_registri.contains(&format!("\"{kode}\""))
                    || luar_registri.contains(&format!("({kode})")),
                "kode {kode} di registri tapi tidak pernah dikeluarkan source"
            );
        }

        // Literal snake_case murni di source: kode
        // registri, atau bukan kode (field JSON,
        // penanda bentuk internal, nilai target_kind
        // dan tree_source). Literal baru di luar
        // dua himpunan ini menggagalkan tes supaya
        // manusia memutuskan dia kode atau bukan.
        const BUKAN_KODE: &[&str] = &[
            "archive_sha256",
            "co_authors",
            "reflog_message",
            "lfs_pointers",
            "invalid_lfs_pointers",
            "color_dobel",
            "color_nilai",
            "verbose_dobel",
            "verbose_nilai",
            "quiet_dobel",
            "quiet_nilai",
            "progress_dobel",
            "progress_nilai",
            "progress_keduanya",
            "no_progress_dobel",
            "no_progress_nilai",
            "broken_or_missing",
            "relative_inside",
            "relative_outside",
            "merge_commit",
            "verified_merge",
            "head_unproven",
            "trailer_unproven",
            "current_heads",
        ];
        let chars: Vec<char> = luar_registri.chars().collect();
        let mut i = 0;
        while i < chars.len() {
            match chars[i] {
                '"' => {
                    // Literal string: kumpulkan isi
                    // mentah, hormati escape.
                    let mut isi = String::new();
                    i += 1;
                    while i < chars.len() && chars[i] != '"' {
                        if chars[i] == '\\' && i + 1 < chars.len() {
                            isi.push(chars[i]);
                            isi.push(chars[i + 1]);
                            i += 2;
                        } else {
                            isi.push(chars[i]);
                            i += 1;
                        }
                    }
                    i += 1;
                    let snake = isi.contains('_')
                        && isi
                            .chars()
                            .all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == '_')
                        && isi.chars().next().is_some_and(|c| c.is_ascii_lowercase());
                    if snake {
                        assert!(
                            KODE_GALAT.contains(&isi.as_str())
                                || BUKAN_KODE.contains(&isi.as_str()),
                            "literal {isi} di source belum terdaftar: kalau kode galat, masukkan KODE_GALAT dan tabel README; kalau bukan, masukkan BUKAN_KODE di tes ini"
                        );
                    }
                }
                '\'' => {
                    // Literal char ('x', '\"', '\\')
                    // dilewati supaya kutip di dalamnya
                    // tidak membuka string palsu;
                    // lifetime ('a) bukan char.
                    if i + 3 < chars.len()
                        && chars[i + 1] == '\\'
                        && chars[i + 3] == '\''
                    {
                        i += 4;
                    } else if i + 2 < chars.len() && chars[i + 2] == '\'' {
                        i += 3;
                    } else {
                        i += 1;
                    }
                }
                _ => i += 1,
            }
        }
    }
}
