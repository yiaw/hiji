use std::env;
use std::ffi::OsString;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::{Command, ExitCode};

struct Args {
    repo_a: String,
    repo_b: String,
    output: PathBuf,
    nama_a: Option<String>,
    nama_b: Option<String>,
    branch_a: Option<String>,
    branch_b: Option<String>,
    dry_run: bool,
}

fn usage() -> &'static str {
    "Usage: hiji <repo-a> <repo-b> <output-folder> [--nama-a <folder>] [--nama-b <folder>] [--branch-a <branch>] [--branch-b <branch>] [--dry-run]\n\nMerge two git repositories into one, preserving both commit histories.\nEach source lands in its own folder inside the output repository.\n\nOptions:\n  --nama-a <folder>    Folder name for repo A (default: repo name)\n  --nama-b <folder>    Folder name for repo B (default: repo name)\n  --branch-a <branch>  Branch of repo A (default: its main branch)\n  --branch-b <branch>  Branch of repo B (default: its main branch)\n  --dry-run            Print the merge plan and exit without writing anything\n  --version            Show version\n  -h, --help           Show this help"
}

fn parse_args() -> Result<Args, String> {
    let mut pos: Vec<String> = Vec::new();
    let mut nama_a = None;
    let mut nama_b = None;
    let mut branch_a = None;
    let mut branch_b = None;
    let mut dry_run = false;

    let mut it = env::args().skip(1);
    while let Some(arg) = it.next() {
        match arg.as_str() {
            "--help" | "-h" => return Err(usage().to_string()),
            "--version" => return Err(format!("hiji {}", env!("CARGO_PKG_VERSION"))),
            "--nama-a" => nama_a = Some(it.next().ok_or("waduh, --nama-a butuh nama folder")?),
            "--nama-b" => nama_b = Some(it.next().ok_or("waduh, --nama-b butuh nama folder")?),
            "--branch-a" => branch_a = Some(it.next().ok_or("waduh, --branch-a butuh nama branch")?),
            "--branch-b" => branch_b = Some(it.next().ok_or("waduh, --branch-b butuh nama branch")?),
            "--dry-run" => dry_run = true,
            s if s.starts_with("--") => return Err(format!("waduh, opsi {s} tidak dikenal\n{}", usage())),
            _ => pos.push(arg),
        }
    }
    if pos.len() != 3 {
        return Err(format!("waduh, argumennya kurang atau kelebihan\n{}", usage()));
    }
    Ok(Args {
        repo_a: pos[0].clone(),
        repo_b: pos[1].clone(),
        output: PathBuf::from(&pos[2]),
        nama_a,
        nama_b,
        branch_a,
        branch_b,
        dry_run,
    })
}

/// Jalankan git, kembalikan stdout. Error berisi stderr git apa adanya.
fn git(args: &[&str], cwd: Option<&Path>) -> Result<String, String> {
    git_env(args, cwd, &[])
}

fn git_env(args: &[&str], cwd: Option<&Path>, envs: &[(&str, &str)]) -> Result<String, String> {
    let mut cmd = Command::new("git");
    cmd.args(args);
    if let Some(dir) = cwd {
        cmd.current_dir(dir);
    }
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

/// Path lokal yang ada dibuat absolut supaya aman setelah pindah folder.
/// URL dibiarkan apa adanya.
fn normalkan_repo(repo: &str) -> String {
    let p = Path::new(repo);
    if p.exists() {
        if let Ok(abs) = fs::canonicalize(p) {
            return abs.to_string_lossy().to_string();
        }
    }
    repo.to_string()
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

fn validasi_nama(nama: &str, label: &str) -> Result<(), String> {
    if nama.is_empty()
        || nama == "."
        || nama == ".."
        || nama == ".git"
        || nama.contains('/')
        || nama.contains('\\')
    {
        return Err(format!(
            "waduh, nama folder {label} '{nama}' tidak valid, pakai satu nama folder saja tanpa garis miring"
        ));
    }
    Ok(())
}

/// Tentukan branch: yang diminta dicek keberadaannya,
/// kalau tidak diminta ambil branch utama dari HEAD sumber.
fn tentukan_branch(repo: &str, diminta: &Option<String>, label: &str) -> Result<String, String> {
    if let Some(branch) = diminta {
        let pola = format!("refs/heads/{branch}");
        let hasil = git(&["ls-remote", "--heads", repo, &pola], None).map_err(|e| {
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
    let hasil = git(&["ls-remote", "--symref", repo, "HEAD"], None).map_err(|e| {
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
        "waduh, branch utama repo {label} '{repo}' tidak ketemu, repo kosong atau HEAD-nya aneh, coba sebut branch-nya pakai --branch-{label}"
    ))
}

struct HasilRepo {
    branch: String,
    commit: String,
    jumlah_commit: String,
}

/// Fetch satu repo ke ref sementara di output, kembalikan commit head-nya.
fn fetch_repo(
    output: &Path,
    repo: &str,
    branch_diminta: &Option<String>,
    label: &str,
) -> Result<HasilRepo, String> {
    let branch = tentukan_branch(repo, branch_diminta, label)?;
    let refspec = format!("+refs/heads/{branch}:refs/hiji/{label}");
    git(
        &["fetch", "--quiet", "--no-tags", repo, &refspec],
        Some(output),
    )
    .map_err(|e| format!("waduh, gagal mengambil repo {label} '{repo}': {e}"))?;
    let refname = format!("refs/hiji/{label}^{{commit}}");
    let commit = git(&["rev-parse", &refname], Some(output))?;
    let jumlah = git(&["rev-list", "--count", &commit], Some(output))?;
    Ok(HasilRepo {
        branch,
        commit,
        jumlah_commit: jumlah,
    })
}

fn kerjakan(args: &Args, nama_a: &str, nama_b: &str) -> Result<String, String> {
    let repo_a = normalkan_repo(&args.repo_a);
    let repo_b = normalkan_repo(&args.repo_b);
    let output = &args.output;

    git(&["init", "--quiet", &output.to_string_lossy()], None)?;
    git(
        &["symbolic-ref", "HEAD", "refs/heads/main"],
        Some(output),
    )?;

    let a = fetch_repo(output, &repo_a, &args.branch_a, "a")?;
    let b = fetch_repo(output, &repo_b, &args.branch_b, "b")?;

    // Isi index: tree A di bawah folder nama_a, tree B di bawah folder nama_b.
    let prefix_a = format!("--prefix={nama_a}/");
    git(&["read-tree", &prefix_a, &a.commit], Some(output))?;
    let prefix_b = format!("--prefix={nama_b}/");
    git(&["read-tree", &prefix_b, &b.commit], Some(output))?;

    let tree = git(&["write-tree"], Some(output))?;

    // Commit gabungan berparent head A dan head B, jadi riwayat
    // kedua repo tetap bisa ditelusuri dari commit ini.
    let pesan = format!(
        "Hiji: gabung repo {nama_a} dan {nama_b}\n\n{nama_a}: {} (branch {})\n{nama_b}: {} (branch {})",
        args.repo_a, a.branch, args.repo_b, b.branch
    );
    let commit_gabung = git_env(
        &[
            "commit-tree",
            &tree,
            "-p",
            &a.commit,
            "-p",
            &b.commit,
            "-m",
            &pesan,
        ],
        Some(output),
        &[
            ("GIT_AUTHOR_NAME", "hiji"),
            ("GIT_AUTHOR_EMAIL", "hiji@localhost"),
            ("GIT_COMMITTER_NAME", "hiji"),
            ("GIT_COMMITTER_EMAIL", "hiji@localhost"),
        ],
    )?;

    git(&["update-ref", "HEAD", &commit_gabung], Some(output))?;
    git(&["reset", "--quiet", "--hard", "HEAD"], Some(output))?;

    Ok(format!(
        "beres, repo gabungan jadi di {}\n\
         - {nama_a}/ dari {} (branch {}, {} commit, head {})\n\
         - {nama_b}/ dari {} (branch {}, {} commit, head {})\n\
         - commit gabungan {} berparent kedua head di atas, riwayat lama bisa ditelusuri pakai git log\n\
         \n\
         program ini tidak push. kalau mau push sendiri:\n\
         cd {}\n\
         git remote add origin <url-repo-baru>\n\
         git push -u origin main",
        output.display(),
        args.repo_a,
        a.branch,
        a.jumlah_commit,
        &a.commit[..8.min(a.commit.len())],
        args.repo_b,
        b.branch,
        b.jumlah_commit,
        &b.commit[..8.min(b.commit.len())],
        &commit_gabung[..8.min(commit_gabung.len())],
        output.display(),
    ))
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

fn real_main() -> Result<String, String> {
    let args = parse_args()?;

    // Nama folder: eksplisit dipakai apa adanya, default dari nama repo,
    // bentrok default dibuat beda dengan akhiran -b, -2, dan seterusnya.
    let eksplisit_a = args.nama_a.is_some();
    let eksplisit_b = args.nama_b.is_some();
    let nama_a = args
        .nama_a
        .clone()
        .unwrap_or_else(|| nama_default(&args.repo_a));
    let mut nama_b = args
        .nama_b
        .clone()
        .unwrap_or_else(|| nama_default(&args.repo_b));
    validasi_nama(&nama_a, "a")?;
    validasi_nama(&nama_b, "b")?;
    if nama_a == nama_b {
        if eksplisit_a && eksplisit_b {
            return Err(format!(
                "waduh, --nama-a dan --nama-b sama-sama '{nama_a}', kasih nama yang beda ya"
            ));
        }
        let dasar = format!("{nama_b}-b");
        nama_b = dasar.clone();
        let mut n = 2;
        while nama_b == nama_a {
            nama_b = format!("{dasar}-{n}");
            n += 1;
        }
    }

    if args.dry_run {
        return Ok(format!(
            "Dry run - nothing will be written.\n  repo A : {} (branch: {}) -> {}/{}\n  repo B : {} (branch: {}) -> {}/{}\n  output : {} (new git repository, merge commit with both histories)",
            args.repo_a,
            args.branch_a.as_deref().unwrap_or("main branch of the source"),
            args.output.display(), nama_a,
            args.repo_b,
            args.branch_b.as_deref().unwrap_or("main branch of the source"),
            args.output.display(), nama_b,
            args.output.display(),
        ));
    }

    // Output: file ditolak, folder berisi ditolak, folder kosong boleh,
    // belum ada dibuatkan.
    let output = &args.output;
    let dibuat_baru = if output.exists() {
        if !output.is_dir() {
            return Err(format!(
                "waduh, {} sudah ada dan bukan folder, pilih folder output lain",
                output.display()
            ));
        }
        let mut isi = fs::read_dir(output)
            .map_err(|e| format!("waduh, folder output tidak bisa dibaca: {e}"))?;
        if isi.next().is_some() {
            return Err(format!(
                "waduh, folder output {} sudah berisi, kosongkan dulu atau pilih folder lain, tidak ada yang kuubah",
                output.display()
            ));
        }
        false
    } else {
        fs::create_dir_all(output)
            .map_err(|e| format!("waduh, folder output tidak bisa dibuat: {e}"))?;
        true
    };

    match kerjakan(&args, &nama_a, &nama_b) {
        Ok(ringkasan) => Ok(ringkasan),
        Err(e) => {
            // Gagal di tengah: bersihkan hasil setengah jadi supaya bisa diulang.
            bersihkan(output, dibuat_baru);
            Err(e)
        }
    }
}

fn main() -> ExitCode {
    // OsString diimpor supaya argumen non-UTF8 tidak bikin panik di tempat lain.
    let _ = OsString::new();
    match real_main() {
        Ok(ringkasan) => {
            println!("{ringkasan}");
            ExitCode::SUCCESS
        }
        Err(e) if e.starts_with("Usage:") || e.starts_with("hiji ") => {
            println!("{e}");
            ExitCode::SUCCESS
        }
        Err(e) => {
            eprintln!("{e}");
            ExitCode::FAILURE
        }
    }
}
