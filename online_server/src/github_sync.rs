use parking_lot::Mutex;
use serde_json::{json, Value};
use std::sync::Arc;

/// Optional external storage/backup adapter stub for self-hosted deployments.
///
/// The public multiplayer template keeps accounts, rooms, and optional local files
/// in-memory / under `DATA_DIR`. Implement these methods if you want to plug in
/// your own database, object storage, or external backup service.
#[derive(Debug, Clone)]
pub struct GhResponse {
    pub status: u16,
    pub json: Option<Value>,
    pub retry_after_ms: u64,
}

#[derive(Debug, Clone)]
pub struct ArchiveAttachment {
    pub suffix: String,
    pub bytes: Vec<u8>,
    pub mime: String,
    pub ext: String,
}

pub struct GithubSync {
    pub token: String,
    pub repo: String,
    pub branch: String,
    pub accounts_path: String,
    pub api_base: String,
    last_error: Mutex<String>,
    accounts_sha: Mutex<Option<String>>,
    accounts_load_ok: Mutex<bool>,
    last_accounts_sync_at: Mutex<i64>,
}

impl GithubSync {
    pub fn from_env() -> Arc<Self> {
        Arc::new(Self {
            token: String::new(),
            repo: String::new(),
            branch: String::new(),
            accounts_path: String::new(),
            api_base: String::new(),
            last_error: Mutex::new(String::new()),
            accounts_sha: Mutex::new(None),
            accounts_load_ok: Mutex::new(true),
            last_accounts_sync_at: Mutex::new(0),
        })
    }

    pub fn is_ready(&self) -> bool {
        false
    }

    pub fn label(&self) -> String {
        "disabled".to_string()
    }

    pub fn last_error(&self) -> String {
        self.last_error.lock().clone()
    }

    pub fn accounts_load_ok(&self) -> bool {
        *self.accounts_load_ok.lock()
    }

    pub fn mark_accounts_load_ok(&self, ok: bool) {
        *self.accounts_load_ok.lock() = ok;
    }

    pub fn last_accounts_sync_at(&self) -> i64 {
        *self.last_accounts_sync_at.lock()
    }

    pub fn accounts_sha(&self) -> Option<String> {
        self.accounts_sha.lock().clone()
    }

    pub fn set_accounts_sha(&self, sha: Option<String>) {
        *self.accounts_sha.lock() = sha;
    }

    pub fn set_last_accounts_sync_now(&self) {
        *self.last_accounts_sync_at.lock() = crate::util::now_ms();
    }

    pub fn set_last_error(&self, err: impl Into<String>) {
        *self.last_error.lock() = err.into();
    }

    pub fn encode_repo_path(repo_path: &str) -> String {
        repo_path
            .split('/')
            .filter(|seg| !seg.is_empty())
            .map(encode_uri_component)
            .collect::<Vec<_>>()
            .join("/")
    }

    pub fn archive_sections() -> &'static [&'static str] {
        &[]
    }

    pub async fn api_request(
        &self,
        _method: reqwest::Method,
        _api_path: &str,
        _body: Option<&Value>,
    ) -> Result<GhResponse, String> {
        Err("external storage adapter disabled".to_string())
    }

    pub async fn ensure_branch(&self, _seed_json: &str) -> bool {
        false
    }

    pub async fn get_file_bytes(&self, _repo_path: &str) -> Result<(u16, Option<(Vec<u8>, String)>), String> {
        Ok((404, None))
    }

    pub async fn get_file_text(&self, _repo_path: &str) -> Result<(u16, Option<(String, String)>), String> {
        Ok((404, None))
    }

    pub async fn put_file_with_retry(
        &self,
        _repo_path: &str,
        _content_bytes: &[u8],
        _message: &str,
        _skip_if_exists: bool,
        _known_sha: Option<String>,
        _max_attempts: usize,
    ) -> Result<(bool, Option<String>, String), String> {
        Ok((false, None, "disabled".to_string()))
    }

    pub async fn delete_file(&self, _repo_path: &str, _message: &str) {}

    pub async fn put_avatar_file(&self, _scope: &str, _lower: &str, _mime: &str, _bytes: &[u8]) {}

    pub async fn delete_avatar_files(&self, _scope: &str, _lower: &str) {}

    pub async fn fetch_avatar_file(&self, _scope: &str, _lower: &str) -> Option<(Vec<u8>, String, String)> {
        None
    }

    pub async fn archive_item(
        &self,
        _section: &str,
        _slug: &str,
        _data: &Value,
        _archived_by: &str,
        _attachments: &[ArchiveAttachment],
    ) -> Value {
        json!({"ok": false, "error": "external storage adapter disabled"})
    }

    pub async fn list_archived(&self, _raw_section: &str) -> Value {
        json!({"ok": false, "error": "external storage adapter disabled", "items": []})
    }

    pub async fn get_archived_file(&self, _raw_path: &str) -> Value {
        json!({"ok": false, "error": "external storage adapter disabled"})
    }
}

pub fn avatar_repo_path(scope: &str, lower: &str, ext: &str) -> String {
    let clean_ext = ext.trim_start_matches('.').to_ascii_lowercase();
    format!("{}/{}.{}", scope, encode_uri_component(lower), clean_ext)
}

pub fn sanitize_archive_slug(raw: &str, fallback: &str) -> String {
    let cleaned: String = raw
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || c == '-' || c == '_' {
                c.to_ascii_lowercase()
            } else {
                '-'
            }
        })
        .collect();
    let trimmed = cleaned.trim_matches('-');
    if trimmed.is_empty() {
        fallback.to_string()
    } else {
        trimmed.chars().take(64).collect()
    }
}

pub fn encode_uri_component(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for b in s.bytes() {
        match b {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~' => {
                out.push(b as char);
            }
            _ => {
                out.push('%');
                out.push_str(&format!("{:02X}", b));
            }
        }
    }
    out
}
