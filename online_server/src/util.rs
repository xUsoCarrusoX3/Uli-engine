use rand::Rng;
use serde_json::Value;
use sha2::{Digest, Sha256};
use std::env;

pub const PROTOCOL_VERSION: i64 = 1;
pub const MAX_MANIFEST_FILES: usize = 8000;
pub const MAX_SINGLE_FILE_BYTES: u64 = 256 * 1024 * 1024;
pub const MAX_MANIFEST_TOTAL_BYTES: u64 = 1024 * 1024 * 1024;
pub const MAX_ROOM_PLAYERS: usize = 8;
pub const MAX_CHAT_HISTORY: usize = 45;

pub fn now_ms() -> i64 {
    chrono::Utc::now().timestamp_millis()
}

pub fn now_iso() -> String {
    chrono::Utc::now().to_rfc3339_opts(chrono::SecondsFormat::Millis, true)
}

pub fn random_hex(bytes: usize) -> String {
    let mut rng = rand::thread_rng();
    let mut out = String::with_capacity(bytes * 2);
    for _ in 0..bytes * 2 {
        out.push_str(&format!("{:x}", rng.gen_range(0..16)));
    }
    out
}

pub fn make_id(len: usize) -> String {
    random_hex((len + 1) / 2)[..len].to_string()
}

pub fn make_room_code() -> String {
    const ALPHABET: &[u8] = b"ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
    let mut rng = rand::thread_rng();
    (0..6)
        .map(|_| ALPHABET[rng.gen_range(0..ALPHABET.len())] as char)
        .collect()
}

pub fn sha256_hex(s: &str) -> String {
    sha256_bytes(s.as_bytes())
}

pub fn sha256_bytes(bytes: &[u8]) -> String {
    let mut h = Sha256::new();
    h.update(bytes);
    hex::encode(h.finalize())
}

/// Mirrors Node `sanitizeText`: replaces control characters with spaces, trims, and
/// truncates. Node slices UTF-16 code units; using chars here is close enough for
/// protocol fields and avoids ever splitting a UTF-8 byte sequence.
pub fn sanitize_text(raw: &str, max_len: usize) -> String {
    let cleaned: String = raw
        .chars()
        .map(|c| if c.is_control() { ' ' } else { c })
        .collect();
    cleaned.trim().chars().take(max_len).collect()
}

pub fn sanitize_clean_text(raw: &str, max_len: usize) -> String {
    sanitize_text(raw, max_len)
}

pub fn sanitize_room_name(raw: &str) -> String {
    let s = raw
        .chars()
        .map(|c| if c.is_control() { ' ' } else { c })
        .collect::<String>()
        .trim()
        .to_string();
    let s = s.split_whitespace().collect::<Vec<_>>().join(" ");
    s.chars().take(32).collect()
}

pub fn strip_name_prefix(raw: &str) -> String {
    raw.trim_start_matches(|c| c == '@' || c == '~')
        .trim()
        .to_string()
}

pub fn sanitize_guest_base_name(raw: &str, fallback_id: &str) -> String {
    let mut cleaned = strip_name_prefix(&sanitize_text(raw, 24));
    if cleaned.is_empty() {
        let suffix: String = fallback_id.chars().take(4).collect();
        cleaned = format!(
            "Player{}",
            if suffix.is_empty() {
                "1".to_string()
            } else {
                suffix
            }
        );
    }
    cleaned
}

pub fn make_room_code_fallback() -> String {
    make_id(6).to_uppercase()
}

pub fn normalize_username(raw: &str) -> String {
    raw.trim().to_string()
}

pub fn validate_username(raw: &str) -> Result<(String, String), String> {
    let name = normalize_username(raw);
    let len = name.chars().count();
    if !(3..=20).contains(&len) {
        return Err("Username must be 3 to 20 characters.".into());
    }
    if !name
        .chars()
        .all(|c| c.is_ascii_alphanumeric() || matches!(c, '_' | '.' | '-'))
    {
        return Err("Username can only use letters, numbers, _ . -".into());
    }
    let lower = name.to_ascii_lowercase();
    if matches!(lower.as_str(), "guest" | "system" | "admin" | "server") {
        return Err("This username is reserved.".into());
    }
    Ok((name, lower))
}

pub fn validate_password(raw: &str) -> Result<(), String> {
    if raw.len() < 6 {
        return Err("Password must be at least 6 characters.".into());
    }
    if raw.len() > 72 {
        return Err("Password is too long (max 72 characters).".into());
    }
    Ok(())
}

pub fn normalize_client_version(raw: &str) -> String {
    raw.trim()
        .trim_start_matches('v')
        .trim_start_matches('V')
        .to_ascii_lowercase()
}

pub fn version_tuple(v: &str) -> (u64, u64, u64) {
    let core = v.split(['-', '+']).next().unwrap_or(v);
    let mut parts = core.split('.');
    let major = parts.next().and_then(|x| x.parse().ok()).unwrap_or(0);
    let minor = parts.next().and_then(|x| x.parse().ok()).unwrap_or(0);
    let patch = parts.next().and_then(|x| x.parse().ok()).unwrap_or(0);
    (major, minor, patch)
}

pub fn format_version_label(v: &str) -> String {
    let n = normalize_client_version(v);
    if n.is_empty() {
        "unknown".to_string()
    } else {
        format!("v{}", n)
    }
}

pub fn is_supported_client_version(raw: &str) -> bool {
    let v = normalize_client_version(raw);
    if v.is_empty() {
        return false;
    }
    version_tuple(&v) >= (5, 7, 0)
}

// Operators can populate custom release hashes/commits here or configure REQUIRE_OFFICIAL_HASH=1.
pub const OFFICIAL_RELEASE_SOURCE_HASHES: &[&str] = &[];
pub const OFFICIAL_RELEASE_COMMITS: &[&str] = &[];

pub fn require_official_hash() -> bool {
    env::var("REQUIRE_OFFICIAL_HASH")
        .map(|v| v.trim() == "1")
        .unwrap_or(false)
}

pub const REQUIRE_BUILD_SIG: bool = false;

pub fn is_admin_account(acc: Option<&crate::accounts::Account>) -> bool {
    acc.map(|a| a.role.trim().eq_ignore_ascii_case("admin"))
        .unwrap_or(false)
}

/// Matches Node `computeExpectedClientSig(ver, commit, sourceHash, platform)`.
pub fn compute_client_sig(
    version: &str,
    commit: &str,
    source_hash: &str,
    platform: &str,
) -> String {
    let salt = env::var("ULI_BUILD_SIG_SALT")
        .ok()
        .filter(|s| !s.is_empty())
        .or_else(|| env::var("CLIENT_SIG_SALT").ok().filter(|s| !s.is_empty()))
        .unwrap_or_default();
    sha256_hex(&format!(
        "{}:{}:{}:{}:{}",
        version, commit, source_hash, platform, salt
    ))
}

pub fn is_official_release_build(
    manifest: &Value,
    raw_version: &str,
    raw_commit: &str,
    raw_source_hash: &str,
    raw_platform: &str,
    raw_sig: &str,
) -> bool {
    if !is_supported_client_version(raw_version) {
        return false;
    }
    if !require_official_hash() && !REQUIRE_BUILD_SIG {
        return true;
    }
    let c = raw_commit.trim().to_lowercase();
    let h = raw_source_hash.trim().to_lowercase();
    if c.len() < 7 || h.len() != 64 {
        return false;
    }
    let m_hash = manifest
        .get("sourceHash")
        .and_then(Value::as_str)
        .unwrap_or("")
        .trim()
        .to_lowercase();
    let hash_ok = OFFICIAL_RELEASE_SOURCE_HASHES.contains(&h.as_str())
        || (m_hash.len() == 64 && m_hash == h);
    if !hash_ok {
        return false;
    }
    let expected_sig = compute_client_sig(raw_version, &c, &h, raw_platform);
    if !raw_sig.is_empty() && raw_sig == expected_sig {
        return true;
    }
    let m_commit = manifest
        .get("commit")
        .and_then(Value::as_str)
        .unwrap_or("")
        .trim()
        .to_lowercase();
    OFFICIAL_RELEASE_COMMITS
        .iter()
        .any(|ac| c.starts_with(ac) || ac.starts_with(c.as_str()))
        || (m_commit.len() >= 7 && (c.starts_with(&m_commit) || m_commit.starts_with(&c)))
}

pub fn is_latest_competitive_build(
    manifest: &Value,
    raw_version: &str,
    raw_commit: &str,
    raw_source_hash: &str,
    raw_platform: &str,
    raw_sig: &str,
) -> bool {
    if !is_supported_client_version(raw_version) {
        return false;
    }
    if !require_official_hash() && !REQUIRE_BUILD_SIG {
        return true;
    }
    let v = normalize_client_version(raw_version);
    let c = raw_commit.trim().to_lowercase();
    let h = raw_source_hash.trim().to_lowercase();
    if v.is_empty() || c.len() < 7 || h.len() != 64 {
        return false;
    }
    let has_manifest = manifest
        .get("version")
        .or_else(|| manifest.get("displayVersion"))
        .or_else(|| manifest.get("tag"))
        .and_then(Value::as_str)
        .map(|s| !s.trim().is_empty())
        .unwrap_or(false);
    if has_manifest {
        let m_ver = normalize_client_version(
            manifest
                .get("version")
                .or_else(|| manifest.get("tag"))
                .and_then(Value::as_str)
                .unwrap_or(""),
        );
        let m_disp = normalize_client_version(
            manifest
                .get("displayVersion")
                .and_then(Value::as_str)
                .unwrap_or(""),
        );
        if (!m_ver.is_empty() || !m_disp.is_empty()) && v != m_ver && v != m_disp {
            return false;
        }
        let m_hash = manifest
            .get("sourceHash")
            .and_then(Value::as_str)
            .unwrap_or("")
            .trim()
            .to_lowercase();
        let hash_ok = OFFICIAL_RELEASE_SOURCE_HASHES.contains(&h.as_str())
            || (m_hash.len() == 64 && m_hash == h);
        if !hash_ok {
            return false;
        }
        let m_commit = manifest
            .get("commit")
            .and_then(Value::as_str)
            .unwrap_or("")
            .trim()
            .to_lowercase();
        let commit_ok = OFFICIAL_RELEASE_COMMITS
            .iter()
            .any(|ac| c.starts_with(ac) || ac.starts_with(c.as_str()))
            || (m_commit.len() >= 7 && (c.starts_with(&m_commit) || m_commit.starts_with(&c)));
        if !commit_ok {
            return false;
        }
        if !raw_sig.is_empty() || REQUIRE_BUILD_SIG {
            let expected_sig = compute_client_sig(raw_version, &c, &h, raw_platform);
            if raw_sig != expected_sig {
                return false;
            }
        }
        return true;
    }
    is_official_release_build(manifest, raw_version, &c, &h, raw_platform, raw_sig)
}

pub fn value_str<'a>(v: &'a Value, key: &str) -> &'a str {
    v.get(key).and_then(Value::as_str).unwrap_or("")
}

pub fn value_f64(v: &Value, key: &str) -> Option<f64> {
    v.get(key).and_then(Value::as_f64).filter(|n| n.is_finite())
}

pub fn value_i64(v: &Value, key: &str) -> Option<i64> {
    match v.get(key)? {
        Value::Number(n) => n.as_f64().filter(|x| x.is_finite()).map(|x| x as i64),
        _ => None,
    }
}

pub fn value_bool(v: &Value, key: &str) -> Option<bool> {
    v.get(key).and_then(Value::as_bool)
}

pub fn clamp_i64(v: i64, lo: i64, hi: i64) -> i64 {
    v.max(lo).min(hi)
}

pub const ALLOWED_MANIFEST_EXTS: &[&str] = &[
    ".png", ".jpg", ".jpeg", ".webp", ".bmp", ".xml", ".txt", ".json", ".lang", ".ini", ".cfg",
    ".csv", ".md", ".dat", ".ogg", ".wav", ".mp3", ".flac", ".lua", ".hx", ".hxc", ".frag",
    ".vert", ".glsl", ".ttf", ".otf", ".fnt", ".mp4", ".webm", ".mov", ".mkv", ".vdim",
];

pub fn is_safe_manifest_path(rel: &str) -> bool {
    if rel.is_empty() || rel.len() > 240 {
        return false;
    }
    if rel.contains('\0') || rel.contains('\\') || rel.contains(':') {
        return false;
    }
    if rel.starts_with('/') || rel.ends_with('/') {
        return false;
    }
    for part in rel.split('/') {
        if part.is_empty() || part == "." || part == ".." || part.starts_with('.') {
            return false;
        }
    }
    let lower = rel.to_lowercase();
    let dot_idx = lower.rfind('.');
    let slash_idx = lower.rfind('/');
    match dot_idx {
        Some(d) if Some(d) > slash_idx => ALLOWED_MANIFEST_EXTS.contains(&&lower[d..]),
        _ => false,
    }
}

pub fn valid_p2p_drop_url(url: &str) -> bool {
    valid_p2p_drop_url_with_hosts(url, &[])
}

pub fn valid_p2p_drop_url_with_hosts(url: &str, allowed_hosts: &[String]) -> bool {
    static RE: std::sync::LazyLock<regex::Regex> = std::sync::LazyLock::new(|| {
        regex::Regex::new(r#"^https://(([a-z0-9-]+\.)?(uguu\.se|x0\.at|0x0\.st|catbox\.moe|tmpfiles\.org))/[^\s<>"']{1,180}$"#).unwrap()
    });
    if RE.is_match(url) {
        return true;
    }
    if allowed_hosts.is_empty() || !url.starts_with("https://") || url.len() > 240 {
        return false;
    }
    if url.contains("..")
        || url.chars().any(|c| c.is_whitespace() || c == '<' || c == '>' || c == '"' || c == '\'' || c == '@')
    {
        return false;
    }
    let rest = &url["https://".len()..];
    let Some((authority, path)) = rest.split_once('/') else {
        return false;
    };
    if path.is_empty() {
        return false;
    }
    let host = match authority.split_once(':') {
        Some((h, port_s)) => {
            if port_s.is_empty() || !port_s.chars().all(|c| c.is_ascii_digit()) {
                return false;
            }
            match port_s.parse::<u16>() {
                Ok(p) if p >= 1 => h,
                _ => return false,
            }
        }
        None => authority,
    };
    let host_low = host.to_ascii_lowercase();
    allowed_hosts.iter().any(|ah| ah.eq_ignore_ascii_case(&host_low))
}

pub fn token_hash(token: &str) -> String {
    sha256_hex(token.trim())
}

pub fn sanitize_ip_hash(raw: &str) -> String {
    raw.chars()
        .filter(|c| c.is_ascii_hexdigit())
        .map(|c| c.to_ascii_lowercase())
        .take(24)
        .collect()
}

pub fn safe_username(raw: &str) -> String {
    raw.trim()
        .trim_start_matches('@')
        .to_ascii_lowercase()
        .chars()
        .take(20)
        .collect()
}

pub fn image_mime_ext(buf: &[u8]) -> Option<(&'static str, &'static str, u32, u32)> {
    const MIN_DIM: u32 = 16;
    const MAX_DIM: u32 = 256;
    if buf.len() < 64 || buf.len() > crate::accounts::MAX_AVATAR_BYTES {
        return None;
    }
    if buf.len() >= 24
        && buf[0..8] == [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        && &buf[12..16] == b"IHDR"
    {
        let w = u32::from_be_bytes([buf[16], buf[17], buf[18], buf[19]]);
        let h = u32::from_be_bytes([buf[20], buf[21], buf[22], buf[23]]);
        if !(MIN_DIM..=MAX_DIM).contains(&w) || !(MIN_DIM..=MAX_DIM).contains(&h) {
            return None;
        }
        return Some(("image/png", "png", w, h));
    }
    if buf.len() >= 3 && buf[0] == 0xFF && buf[1] == 0xD8 && buf[2] == 0xFF {
        let mut off = 2usize;
        while off + 4 < buf.len() {
            if buf[off] != 0xFF {
                break;
            }
            while off < buf.len() && buf[off] == 0xFF {
                off += 1;
            }
            if off >= buf.len() {
                break;
            }
            let marker = buf[off];
            off += 1;
            if marker == 0xD9 || marker == 0xDA {
                break;
            }
            if marker == 0x01 || (0xD0..=0xD7).contains(&marker) {
                continue;
            }
            if off + 2 > buf.len() {
                break;
            }
            let seg_len = u16::from_be_bytes([buf[off], buf[off + 1]]) as usize;
            if seg_len < 2 || off + seg_len > buf.len() {
                break;
            }
            if matches!(marker, 0xC0 | 0xC1 | 0xC2 | 0xC3) && seg_len >= 7 && off + 7 <= buf.len() {
                let h = u16::from_be_bytes([buf[off + 3], buf[off + 4]]) as u32;
                let w = u16::from_be_bytes([buf[off + 5], buf[off + 6]]) as u32;
                if !(MIN_DIM..=MAX_DIM).contains(&w) || !(MIN_DIM..=MAX_DIM).contains(&h) {
                    return None;
                }
                return Some(("image/jpeg", "jpg", w, h));
            }
            off += seg_len;
        }
    }
    None
}

/// Validates a safe external http(s) mirror link while rejecting control/quote chars,
/// non-http schemes, and local/private hosts. Keeps competitive fairness checks strict elsewhere.
pub fn sanitize_external_mirror_url(raw: &str) -> String {
    let s = raw.trim();
    if s.len() < 10 || s.len() > 1024 {
        return String::new();
    }
    if s.bytes()
        .any(|b| b <= 32 || b == 127 || matches!(b, b'"' | b'\'' | b'`' | b'\\' | b'<' | b'>'))
    {
        return String::new();
    }
    let Ok(parsed) = url::Url::parse(s) else {
        return String::new();
    };
    if parsed.scheme() != "http" && parsed.scheme() != "https" {
        return String::new();
    }
    let Some(host_raw) = parsed.host_str() else {
        return String::new();
    };
    let host = host_raw.to_ascii_lowercase();
    if host.len() < 3
        || !host.contains('.')
        || host.starts_with('.')
        || host.ends_with('.')
        || host == "localhost"
        || host.ends_with(".localhost")
        || host.starts_with("127.")
        || host.starts_with("10.")
        || host.starts_with("192.168.")
        || host.starts_with("169.254.")
        || host == "0.0.0.0"
        || host.starts_with('[')
    {
        return String::new();
    }
    s.to_string()
}
