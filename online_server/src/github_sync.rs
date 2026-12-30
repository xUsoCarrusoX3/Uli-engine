use base64::engine::general_purpose::STANDARD as B64;
use base64::Engine;
use parking_lot::Mutex;
use serde_json::{json, Value};
use std::collections::HashSet;
use std::sync::Arc;
use std::time::Duration;
use tokio::sync::Mutex as AsyncMutex;

const ARCHIVE_SECTIONS: &[&str] = &[
    "bugs",
    "user_reports",
    "net_audit",
    "avatars",
    "accounts",
    "suggestions",
    "rooms",
    "ranked_reports",
    "ranked_scores",
    "ranked_charts",
];

const ARCHIVE_SENSITIVE_KEYS: &[&str] = &[
    "passwordhash",
    "passwordsalt",
    "salt",
    "hash",
    "tokens",
    "token",
    "email",
    "emailhash",
    "emailmasked",
    "resetcode",
    "resetcodehash",
    "iphashes",
    "targetiphash",
    "ip",
];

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
    http: reqwest::Client,
    write_lock: AsyncMutex<()>,
    last_error: Mutex<String>,
    accounts_sha: Mutex<Option<String>>,
    accounts_load_ok: Mutex<bool>,
    last_accounts_sync_at: Mutex<i64>,
    branch_ready: Mutex<bool>,
}

impl GithubSync {
    pub fn from_env() -> Arc<Self> {
        let token = std::env::var("GITHUB_BACKUP_TOKEN")
            .ok()
            .filter(|s| !s.trim().is_empty())
            .or_else(|| {
                std::env::var("GITHUB_TOKEN")
                    .ok()
                    .filter(|s| !s.trim().is_empty())
            })
            .unwrap_or_default()
            .trim()
            .to_string();
        let repo = std::env::var("GITHUB_BACKUP_REPO")
            .unwrap_or_default()
            .trim()
            .to_string();
        let branch = std::env::var("GITHUB_BACKUP_BRANCH")
            .unwrap_or_else(|_| "online-db".to_string())
            .trim()
            .to_string();
        let accounts_path = std::env::var("GITHUB_BACKUP_PATH")
            .unwrap_or_else(|_| "accounts-backup.json".to_string())
            .trim()
            .to_string();
        let api_base = std::env::var("GITHUB_API_BASE")
            .unwrap_or_else(|_| "https://api.github.com".to_string())
            .trim()
            .trim_end_matches('/')
            .to_string();

        let http = reqwest::Client::builder()
            .timeout(Duration::from_secs(12))
            .user_agent("UliEngine-OnlineServer-Rust/5.6")
            .build()
            .unwrap_or_else(|_| reqwest::Client::new());

        Arc::new(Self {
            token,
            repo,
            branch,
            accounts_path,
            api_base,
            http,
            write_lock: AsyncMutex::new(()),
            last_error: Mutex::new(String::new()),
            accounts_sha: Mutex::new(None),
            accounts_load_ok: Mutex::new(false),
            last_accounts_sync_at: Mutex::new(0),
            branch_ready: Mutex::new(false),
        })
    }

    pub fn is_ready(&self) -> bool {
        !self.token.is_empty() && self.repo.contains('/')
    }

    pub fn label(&self) -> String {
        if self.is_ready() {
            format!("{}@{}", self.repo, self.branch)
        } else {
            "disabled".to_string()
        }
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
            .trim_start_matches('/')
            .split('/')
            .map(encode_uri_component)
            .collect::<Vec<_>>()
            .join("/")
    }

    pub fn archive_sections() -> &'static [&'static str] {
        ARCHIVE_SECTIONS
    }

    pub async fn api_request(
        &self,
        method: reqwest::Method,
        api_path: &str,
        body: Option<&Value>,
    ) -> Result<GhResponse, String> {
        if !self.is_ready() {
            return Ok(GhResponse {
                status: 0,
                json: None,
                retry_after_ms: 0,
            });
        }
        let url = format!("{}{}", self.api_base, api_path);
        let mut req = self
            .http
            .request(method, url)
            .header("Authorization", format!("Bearer {}", self.token))
            .header("Accept", "application/vnd.github+json")
            .header("X-GitHub-Api-Version", "2022-11-28");
        if let Some(b) = body {
            req = req.json(b);
        }
        let resp = req.send().await.map_err(|e| e.to_string())?;
        let status = resp.status().as_u16();
        let retry_after_ms = resp
            .headers()
            .get("retry-after")
            .and_then(|v| v.to_str().ok())
            .and_then(|s| s.trim().parse::<u64>().ok())
            .map(|s| s.saturating_mul(1000))
            .unwrap_or(0);
        let txt = resp.text().await.unwrap_or_default();
        let json = if txt.is_empty() {
            None
        } else {
            serde_json::from_str::<Value>(&txt).ok()
        };
        Ok(GhResponse {
            status,
            json,
            retry_after_ms,
        })
    }

    pub async fn ensure_branch(&self, seed_json: &str) -> bool {
        if !self.is_ready() {
            return false;
        }
        if *self.branch_ready.lock() {
            return true;
        }
        let ref_path = format!(
            "/repos/{}/git/ref/heads/{}",
            self.repo,
            encode_uri_component(&self.branch)
        );
        let check = match self.api_request(reqwest::Method::GET, &ref_path, None).await {
            Ok(r) => r,
            Err(_) => return false,
        };
        if check.status == 200 {
            *self.branch_ready.lock() = true;
            return true;
        }
        if check.status != 404 {
            return false;
        }
        // Create isolated orphan branch matching Node accountStore.ensureGithubBackupBranch()
        let blob = self
            .api_request(
                reqwest::Method::POST,
                &format!("/repos/{}/git/blobs", self.repo),
                Some(&json!({
                    "content": B64.encode(seed_json.as_bytes()),
                    "encoding": "base64"
                })),
            )
            .await;
        let Ok(blob) = blob else { return false };
        let Some(blob_sha) = blob
            .json
            .as_ref()
            .and_then(|v| v.get("sha"))
            .and_then(Value::as_str)
            .filter(|_| blob.status == 201)
            .map(String::from)
        else {
            return false;
        };

        let tree = self
            .api_request(
                reqwest::Method::POST,
                &format!("/repos/{}/git/trees", self.repo),
                Some(&json!({
                    "tree": [{
                        "path": self.accounts_path,
                        "mode": "100644",
                        "type": "blob",
                        "sha": blob_sha
                    }]
                })),
            )
            .await;
        let Ok(tree) = tree else { return false };
        let Some(tree_sha) = tree
            .json
            .as_ref()
            .and_then(|v| v.get("sha"))
            .and_then(Value::as_str)
            .filter(|_| tree.status == 201)
            .map(String::from)
        else {
            return false;
        };

        let commit = self
            .api_request(
                reqwest::Method::POST,
                &format!("/repos/{}/git/commits", self.repo),
                Some(&json!({
                    "message": "Initialize Uli Engine online accounts backup branch",
                    "tree": tree_sha,
                    "parents": []
                })),
            )
            .await;
        let Ok(commit) = commit else { return false };
        let Some(commit_sha) = commit
            .json
            .as_ref()
            .and_then(|v| v.get("sha"))
            .and_then(Value::as_str)
            .filter(|_| commit.status == 201)
            .map(String::from)
        else {
            return false;
        };

        let create_ref = self
            .api_request(
                reqwest::Method::POST,
                &format!("/repos/{}/git/refs", self.repo),
                Some(&json!({
                    "ref": format!("refs/heads/{}", self.branch),
                    "sha": commit_sha
                })),
            )
            .await;
        let ok = matches!(create_ref, Ok(r) if r.status == 201 || r.status == 422);
        if ok {
            *self.branch_ready.lock() = true;
        }
        ok
    }

    pub async fn get_file_bytes(&self, repo_path: &str) -> Result<(u16, Option<(Vec<u8>, String)>), String> {
        if !self.is_ready() {
            return Ok((0, None));
        }
        let encoded = Self::encode_repo_path(repo_path);
        let api_path = format!(
            "/repos/{}/contents/{}?ref={}",
            self.repo,
            encoded,
            encode_uri_component(&self.branch)
        );
        let res = self.api_request(reqwest::Method::GET, &api_path, None).await?;
        if res.status != 200 {
            return Ok((res.status, None));
        }
        let Some(j) = res.json else {
            return Ok((res.status, None));
        };
        let sha = j
            .get("sha")
            .and_then(Value::as_str)
            .unwrap_or("")
            .to_string();
        let Some(content_raw) = j.get("content").and_then(Value::as_str) else {
            return Ok((res.status, None));
        };
        let cleaned: String = content_raw.chars().filter(|c| !c.is_whitespace()).collect();
        let bytes = B64.decode(cleaned.as_bytes()).map_err(|e| e.to_string())?;
        Ok((200, Some((bytes, sha))))
    }

    pub async fn get_file_text(&self, repo_path: &str) -> Result<(u16, Option<(String, String)>), String> {
        let (status, got) = self.get_file_bytes(repo_path).await?;
        if let Some((bytes, sha)) = got {
            let txt = String::from_utf8(bytes).map_err(|e| e.to_string())?;
            Ok((status, Some((txt, sha))))
        } else {
            Ok((status, None))
        }
    }

    pub async fn put_file_with_retry(
        &self,
        repo_path: &str,
        content_bytes: &[u8],
        message: &str,
        skip_if_exists: bool,
        known_sha: Option<String>,
        max_attempts: usize,
    ) -> Result<(bool, Option<String>, String), String> {
        if !self.is_ready() {
            return Ok((false, None, String::new()));
        }
        let _guard = self.write_lock.lock().await;
        let encoded = Self::encode_repo_path(repo_path);
        let api_path = format!("/repos/{}/contents/{}", self.repo, encoded);
        let get_path = format!("{}?ref={}", api_path, encode_uri_component(&self.branch));
        let b64 = B64.encode(content_bytes);
        let mut sha = known_sha.unwrap_or_default();
        let mut last_status = 0u16;

        for attempt in 0..max_attempts.max(1) {
            if skip_if_exists {
                if let Ok(existing) = self.api_request(reqwest::Method::GET, &get_path, None).await {
                    if existing.status == 200 {
                        let ex_sha = existing
                            .json
                            .as_ref()
                            .and_then(|v| v.get("sha"))
                            .and_then(Value::as_str)
                            .map(String::from);
                        return Ok((true, ex_sha, String::new()));
                    }
                    if existing.status != 404 && existing.status != 0 {
                        last_status = existing.status;
                        if existing.status == 429 || existing.status >= 500 {
                            let delay = retry_delay_ms(attempt, existing.retry_after_ms);
                            tokio::time::sleep(Duration::from_millis(delay)).await;
                            continue;
                        }
                        return Ok((false, None, String::new()));
                    }
                }
            } else if sha.is_empty() {
                if let Ok(existing) = self.api_request(reqwest::Method::GET, &get_path, None).await {
                    if existing.status == 200 {
                        if let Some(s) = existing
                            .json
                            .as_ref()
                            .and_then(|v| v.get("sha"))
                            .and_then(Value::as_str)
                        {
                            sha = s.to_string();
                        }
                    } else if existing.status != 404 && existing.status != 0 {
                        last_status = existing.status;
                        if existing.status == 429 || existing.status >= 500 {
                            let delay = retry_delay_ms(attempt, existing.retry_after_ms);
                            tokio::time::sleep(Duration::from_millis(delay)).await;
                            continue;
                        }
                    }
                }
            }

            let mut body = json!({
                "message": message,
                "content": b64,
                "branch": self.branch,
            });
            if !skip_if_exists && !sha.is_empty() {
                body["sha"] = json!(sha);
            }

            match self.api_request(reqwest::Method::PUT, &api_path, Some(&body)).await {
                Ok(put) => {
                    last_status = put.status;
                    if put.status == 200 || put.status == 201 {
                        let new_sha = put
                            .json
                            .as_ref()
                            .and_then(|v| v.get("content"))
                            .and_then(|c| c.get("sha"))
                            .and_then(Value::as_str)
                            .map(String::from);
                        let html_url = put
                            .json
                            .as_ref()
                            .and_then(|v| v.get("content"))
                            .and_then(|c| c.get("html_url"))
                            .and_then(Value::as_str)
                            .unwrap_or("")
                            .to_string();
                        return Ok((true, new_sha, html_url));
                    }
                    if put.status == 409 || put.status == 422 {
                        sha.clear();
                        if attempt + 1 < max_attempts {
                            let delay = retry_delay_ms(attempt, 0);
                            tokio::time::sleep(Duration::from_millis(delay)).await;
                            continue;
                        }
                        break;
                    }
                    if put.status == 429 || put.status >= 500 || put.status == 0 {
                        if attempt + 1 < max_attempts {
                            let delay = retry_delay_ms(attempt, put.retry_after_ms);
                            tokio::time::sleep(Duration::from_millis(delay)).await;
                            continue;
                        }
                        break;
                    }
                    let msg = put
                        .json
                        .as_ref()
                        .and_then(|v| v.get("message"))
                        .and_then(Value::as_str)
                        .unwrap_or("unknown");
                    return Err(format!("HTTP {}: {}", put.status, msg));
                }
                Err(err) => {
                    if attempt + 1 < max_attempts {
                        let delay = retry_delay_ms(attempt, 0);
                        tokio::time::sleep(Duration::from_millis(delay)).await;
                        continue;
                    }
                    return Err(err);
                }
            }
        }
        Err(format!("exhausted retries status={}", last_status))
    }

    pub async fn delete_file(&self, repo_path: &str, message: &str) {
        if !self.is_ready() {
            return;
        }
        let _guard = self.write_lock.lock().await;
        let encoded = Self::encode_repo_path(repo_path);
        let api_path = format!("/repos/{}/contents/{}", self.repo, encoded);
        let get_path = format!("{}?ref={}", api_path, encode_uri_component(&self.branch));
        let Ok(head) = self.api_request(reqwest::Method::GET, &get_path, None).await else {
            return;
        };
        if head.status != 200 {
            return;
        }
        let Some(sha) = head
            .json
            .as_ref()
            .and_then(|v| v.get("sha"))
            .and_then(Value::as_str)
            .map(String::from)
        else {
            return;
        };
        let _ = self
            .api_request(
                reqwest::Method::DELETE,
                &api_path,
                Some(&json!({
                    "message": message,
                    "sha": sha,
                    "branch": self.branch,
                })),
            )
            .await;
    }

    pub async fn put_avatar_file(&self, scope: &str, lower: &str, mime: &str, bytes: &[u8]) {
        if !self.is_ready() {
            return;
        }
        let ext = if mime == "image/png" { "png" } else { "jpg" };
        let other = if ext == "png" { "jpg" } else { "png" };
        let path = avatar_repo_path(scope, lower, ext);
        let other_path = avatar_repo_path(scope, lower, other);
        let _ = self
            .put_file_with_retry(
                &path,
                bytes,
                &format!("Update {} avatar for {}", scope, lower),
                false,
                None,
                3,
            )
            .await;
        self.delete_file(
            &other_path,
            &format!("Clean old {} avatar ext for {}", scope, lower),
        )
        .await;
    }

    pub async fn delete_avatar_files(&self, scope: &str, lower: &str) {
        if !self.is_ready() {
            return;
        }
        self.delete_file(
            &avatar_repo_path(scope, lower, "jpg"),
            &format!("Delete {} avatar for {}", scope, lower),
        )
        .await;
        self.delete_file(
            &avatar_repo_path(scope, lower, "png"),
            &format!("Delete {} avatar for {}", scope, lower),
        )
        .await;
    }

    pub async fn fetch_avatar_file(&self, scope: &str, lower: &str) -> Option<(Vec<u8>, String, String)> {
        if !self.is_ready() {
            return None;
        }
        for ext in ["jpg", "png"] {
            let repo_path = avatar_repo_path(scope, lower, ext);
            if let Ok((200, Some((bytes, _)))) = self.get_file_bytes(&repo_path).await {
                if bytes.len() >= 64 && bytes.len() <= crate::accounts::MAX_AVATAR_BYTES {
                    let mime = if ext == "png" {
                        "image/png"
                    } else {
                        "image/jpeg"
                    }
                    .to_string();
                    let hash = crate::util::sha256_bytes(&bytes)[..12].to_string();
                    return Some((bytes, mime, hash));
                }
            }
        }
        None
    }

    pub async fn archive_item(
        &self,
        section: &str,
        slug: &str,
        data: &Value,
        archived_by: &str,
        attachments: &[ArchiveAttachment],
    ) -> Value {
        let sec = section.trim().to_lowercase();
        if !ARCHIVE_SECTIONS.contains(&sec.as_str()) {
            return json!({ "ok": false, "error": format!("Invalid archive section: {}", sec) });
        }
        if !self.is_ready() {
            return json!({ "ok": false, "error": "GitHub backup token is not configured on the server." });
        }
        if !self.ensure_branch("{}").await {
            return json!({ "ok": false, "error": "Could not ensure GitHub backup branch." });
        }
        let day = crate::util::now_iso()[..10].to_string();
        let safe_slug = sanitize_archive_slug(slug, "item");
        let file_base = format!("{}_{}", day, safe_slug);
        let mut attached_paths = Vec::new();
        for att in attachments {
            if att.bytes.is_empty() {
                continue;
            }
            let ext = if att.mime == "image/png" {
                "png"
            } else if !att.ext.is_empty() {
                att.ext.as_str()
            } else {
                "jpg"
            };
            let suffix = sanitize_archive_slug(&att.suffix, "file");
            let bin_path = format!("archived/{}/{}_{}.{}", sec, file_base, suffix, ext);
            if let Ok((true, _, _)) = self
                .put_file_with_retry(
                    &bin_path,
                    &att.bytes,
                    &format!("archive({}): attach {}_{}.{}", sec, file_base, suffix, ext),
                    false,
                    None,
                    3,
                )
                .await
            {
                attached_paths.push(bin_path);
            }
        }
        let payload = json!({
            "archivedAt": crate::util::now_iso(),
            "archivedBy": crate::util::sanitize_clean_text(archived_by, 32),
            "section": sec,
            "itemId": if slug.is_empty() { safe_slug.as_str() } else { slug },
            "attachments": attached_paths,
            "data": sanitize_archive_value(data, 0),
        });
        let json_path = format!("archived/{}/{}.json", sec, file_base);
        let buf = serde_json::to_vec_pretty(&payload).unwrap_or_default();
        match self
            .put_file_with_retry(
                &json_path,
                &buf,
                &format!("archive({}): {}", sec, safe_slug),
                false,
                None,
                3,
            )
            .await
        {
            Ok((true, _, html_url)) => json!({
                "ok": true,
                "path": json_path,
                "branch": self.branch,
                "repo": self.repo,
                "htmlUrl": html_url,
                "attachments": attached_paths,
            }),
            Ok((false, _, _)) => json!({ "ok": false, "error": "GitHub archive failed" }),
            Err(e) => json!({ "ok": false, "error": format!("GitHub archive failed: {}", e) }),
        }
    }

    pub async fn list_archived(&self, raw_section: &str) -> Value {
        if !self.is_ready() {
            return json!({
                "ok": false,
                "error": "GitHub backup token is not configured.",
                "sections": ARCHIVE_SECTIONS,
                "files": []
            });
        }
        let sec = raw_section.trim().to_lowercase();
        if !sec.is_empty() && !ARCHIVE_SECTIONS.contains(&sec.as_str()) {
            return json!({
                "ok": false,
                "error": "Invalid archive section.",
                "sections": ARCHIVE_SECTIONS,
                "files": []
            });
        }
        let target = if sec.is_empty() {
            "archived".to_string()
        } else {
            format!("archived/{}", sec)
        };
        let encoded = Self::encode_repo_path(&target);
        let api_path = format!(
            "/repos/{}/contents/{}?ref={}",
            self.repo,
            encoded,
            encode_uri_component(&self.branch)
        );
        let res = match self.api_request(reqwest::Method::GET, &api_path, None).await {
            Ok(r) => r,
            Err(e) => {
                return json!({
                    "ok": false,
                    "error": format!("GitHub list failed: {}", e),
                    "sections": ARCHIVE_SECTIONS,
                    "files": []
                });
            }
        };
        if res.status == 404 {
            return json!({
                "ok": true,
                "section": sec,
                "sections": ARCHIVE_SECTIONS,
                "files": []
            });
        }
        let Some(arr) = res.json.as_ref().and_then(Value::as_array) else {
            return json!({
                "ok": false,
                "error": format!("GitHub API error: HTTP {}", res.status),
                "sections": ARCHIVE_SECTIONS,
                "files": []
            });
        };
        let mut items: Vec<Value> = arr
            .iter()
            .map(|f| {
                json!({
                    "name": f.get("name").and_then(Value::as_str).unwrap_or(""),
                    "path": f.get("path").and_then(Value::as_str).unwrap_or(""),
                    "type": f.get("type").and_then(Value::as_str).unwrap_or(""),
                    "size": f.get("size").and_then(Value::as_u64).unwrap_or(0),
                    "htmlUrl": f.get("html_url").and_then(Value::as_str).unwrap_or(""),
                })
            })
            .collect();
        items.sort_by(|a, b| {
            b["name"]
                .as_str()
                .unwrap_or("")
                .cmp(a["name"].as_str().unwrap_or(""))
        });
        json!({
            "ok": true,
            "section": sec,
            "sections": ARCHIVE_SECTIONS,
            "files": items
        })
    }

    pub async fn get_archived_file(&self, raw_path: &str) -> Value {
        if !self.is_ready() {
            return json!({ "ok": false, "error": "GitHub backup token is not configured." });
        }
        let clean = raw_path.trim().trim_start_matches('/');
        if !clean.starts_with("archived/") || clean.contains("..") || clean.contains('\\') {
            return json!({ "ok": false, "error": "Invalid archive file path." });
        }
        let encoded = Self::encode_repo_path(clean);
        let api_path = format!(
            "/repos/{}/contents/{}?ref={}",
            self.repo,
            encoded,
            encode_uri_component(&self.branch)
        );
        let res = match self.api_request(reqwest::Method::GET, &api_path, None).await {
            Ok(r) => r,
            Err(e) => return json!({ "ok": false, "error": format!("GitHub fetch failed: {}", e) }),
        };
        if res.status != 200 {
            let err = if res.status == 404 {
                "Archived file not found.".to_string()
            } else {
                format!("GitHub API error: HTTP {}", res.status)
            };
            return json!({ "ok": false, "error": err });
        }
        let Some(j) = res.json else {
            return json!({ "ok": false, "error": "Invalid GitHub response." });
        };
        let Some(content_raw) = j.get("content").and_then(Value::as_str) else {
            return json!({ "ok": false, "error": "Archived file content missing." });
        };
        let cleaned: String = content_raw.chars().filter(|c| !c.is_whitespace()).collect();
        let Ok(bytes) = B64.decode(cleaned.as_bytes()) else {
            return json!({ "ok": false, "error": "Invalid base64 archive file." });
        };
        let is_json = clean.to_lowercase().ends_with(".json");
        let content = if is_json {
            String::from_utf8_lossy(&bytes).into_owned()
        } else {
            format!("(binary file: {} bytes)", bytes.len())
        };
        json!({
            "ok": true,
            "path": clean,
            "isJson": is_json,
            "size": bytes.len(),
            "content": content,
            "htmlUrl": j.get("html_url").and_then(Value::as_str).unwrap_or(""),
        })
    }
}

pub fn avatar_repo_path(scope: &str, lower: &str, ext: &str) -> String {
    let safe: String = lower
        .trim()
        .to_lowercase()
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || matches!(c, '_' | '.' | '-') {
                c
            } else {
                '_'
            }
        })
        .collect();
    let dir = if scope == "pend" {
        "avatars/pending"
    } else {
        "avatars/public"
    };
    format!("{}/{}.{}", dir, safe, if ext == "png" { "png" } else { "jpg" })
}

fn retry_delay_ms(attempt: usize, retry_after_ms: u64) -> u64 {
    if retry_after_ms > 0 {
        return retry_after_ms.min(5000);
    }
    let exp = 250u64.saturating_mul(1u64 << attempt.min(4)).min(2500);
    let jitter = (crate::util::now_ms() as u64) % 200;
    exp + jitter
}

pub fn sanitize_archive_slug(raw: &str, fallback: &str) -> String {
    let mut out = String::new();
    let mut last_us = false;
    for c in raw.trim().chars() {
        if c.is_ascii_alphanumeric() || matches!(c, '.' | '_' | '-') {
            out.push(c);
            last_us = false;
        } else if !last_us {
            out.push('_');
            last_us = true;
        }
    }
    let trimmed = out.trim_matches('_').chars().take(48).collect::<String>();
    if trimmed.is_empty() {
        fallback.to_string()
    } else {
        trimmed
    }
}

fn sanitize_archive_value(val: &Value, depth: usize) -> Value {
    if depth > 8 || val.is_null() {
        return val.clone();
    }
    match val {
        Value::String(_) | Value::Number(_) | Value::Bool(_) => val.clone(),
        Value::Array(arr) => Value::Array(
            arr.iter()
                .map(|x| sanitize_archive_value(x, depth + 1))
                .collect(),
        ),
        Value::Object(map) => {
            let mut out = serde_json::Map::new();
            let sensitive: HashSet<&str> = ARCHIVE_SENSITIVE_KEYS.iter().copied().collect();
            for (k, v) in map {
                let kl = k.to_lowercase();
                if sensitive.contains(kl.as_str()) {
                    if kl == "targetiphash" && !v.is_null() && v.as_str() != Some("") {
                        out.insert("hasIpHash".into(), json!(true));
                    }
                    continue;
                }
                out.insert(k.clone(), sanitize_archive_value(v, depth + 1));
            }
            Value::Object(out)
        }
        Value::Null => Value::Null,
    }
}

pub fn encode_uri_component(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for b in s.bytes() {
        if b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_' | b'.' | b'~') {
            out.push(b as char);
        } else {
            out.push_str(&format!("%{:02X}", b));
        }
    }
    out
}
