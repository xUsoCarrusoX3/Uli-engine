use crate::util::{
    image_mime_ext, make_id, normalize_username, now_iso, now_ms, random_hex, sanitize_clean_text,
    sanitize_ip_hash, sanitize_text, sha256_hex, token_hash, validate_password, validate_username,
};
use parking_lot::Mutex;
use scrypt::Params;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::HashMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Arc;

pub const MAX_AVATAR_BYTES: usize = 16 * 1024;
const MAX_TOKENS_PER_USER: usize = 5;
const MAX_FRIENDS_PER_USER: usize = 100;
const MAX_PENDING_PER_USER: usize = 50;
const TOKEN_TTL_MS: i64 = 90 * 24 * 60 * 60 * 1000;
const MAX_USER_REPORTS: usize = 200;
const MAX_BUG_REPORTS: usize = 150;
const MAX_SUGGESTIONS: usize = 50;
const MAX_SUGGESTION_REPLIES: usize = 300;
const CLEAR_LOGS_EPOCH: &str = "2026-12-12-v451-clean";

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase", default)]
pub struct TokenEntry {
    pub h: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub exp: Option<i64>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase", default)]
pub struct FriendRequest {
    pub u: String,
    pub at: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase", default)]
pub struct Account {
    pub username: String,
    pub username_lower: String,
    pub pass_hash: String,
    pub created_at: i64,
    pub last_seen_at: i64,
    pub skin: String,
    pub bio: String,
    pub avatar_hash: String,
    pub avatar_pending_hash: String,
    pub avatar_pending_at: i64,
    pub avatar_reject_reason: String,
    pub avatar_updated_at: i64,
    pub voice_consent: i64,
    pub role: String,
    pub banned: bool,
    pub ban_reason: String,
    pub ban_at: i64,
    pub banned_by: String,
    pub ip_hashes: Vec<String>,
    pub wins: i64,
    pub matches: i64,
    pub friends: Vec<String>,
    pub incoming: Vec<FriendRequest>,
    pub outgoing: Vec<FriendRequest>,
    pub tokens: Vec<TokenEntry>,
}

impl Account {
    fn is_token_live(&self, h: &str, now: i64) -> bool {
        self.tokens
            .iter()
            .any(|t| t.h == h && t.exp.map(|e| e == 0 || e > now).unwrap_or(true))
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase", default)]
pub struct SuggestionResponse {
    pub id: String,
    pub device_id: String,
    pub author: String,
    pub platform: String,
    pub text: String,
    pub ts: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase", default)]
pub struct Suggestion {
    pub id: String,
    pub title: String,
    pub question: String,
    pub status: String,
    pub created_at: i64,
    pub created_by: String,
    pub answered_devices: Vec<String>,
    pub responses: Vec<SuggestionResponse>,
}

#[derive(Debug, Clone)]
pub struct AvatarBlob {
    pub bytes: Vec<u8>,
    pub mime: String,
    pub hash: String,
}

#[derive(Debug, Clone)]
pub struct AvatarOutcome {
    pub status: String,
    pub hash: String,
    pub account: Account,
    pub profile: Value,
}

#[derive(Debug, Clone)]
pub struct FriendOutcome {
    pub accepted: bool,
    pub target: Account,
}

pub enum VerifyTokenResult {
    Ok(Account),
    Banned(String),
    Invalid,
}

pub enum LoginResult {
    Ok { token: String, account: Account },
    Banned(String),
    Error(String),
}

pub struct StoreInner {
    pub accounts: HashMap<String, Account>,
    pub token_index: HashMap<String, String>,
    pub user_reports: Vec<Value>,
    pub banned_ips: HashMap<String, Value>,
    pub deleted_usernames: HashMap<String, Value>,
    pub bug_reports: Vec<Value>,
    pub suggestions: Vec<Suggestion>,
    pub net_stats: Value,
    pub net_audit: Vec<Value>,
    pub logs_cleared_epoch: String,
    pub avatar_cache: HashMap<String, AvatarBlob>,
}

fn default_net_stats() -> Value {
    json!({
        "p2pOk": 0,
        "p2pRecoveredAfterCloud": 0,
        "p2pFallbackCloud": 0,
        "p2pCancelledUser": 0,
        "cloudOk": 0,
        "cloudFailed": 0,
        "cloudCancelledUser": 0,
        "voiceP2pOk": 0,
        "voiceP2pRecovered": 0,
        "voiceWsFallback": 0
    })
}

pub struct AccountStore {
    inner: Mutex<StoreInner>,
    dirty: tokio::sync::Notify,
    data_dir: PathBuf,
    backup_file: PathBuf,
    avatars_dir: PathBuf,
}

pub fn hash_password(password: &str) -> String {
    let salt = random_hex(16);
    let mut out = [0u8; 64];
    let params = Params::new(14, 8, 1, 64).expect("valid scrypt params");
    let _ = scrypt::scrypt(password.as_bytes(), salt.as_bytes(), &params, &mut out);
    format!("scrypt${}${}", salt, hex::encode(out))
}

pub fn verify_password(password: &str, stored: &str) -> bool {
    let parts: Vec<&str> = stored.split('$').collect();
    if parts.len() != 3 || parts[0] != "scrypt" {
        return false;
    }
    let Ok(expected) = hex::decode(parts[2]) else {
        return false;
    };
    let mut out = vec![0u8; 64];
    let Ok(params) = Params::new(14, 8, 1, 64) else {
        return false;
    };
    if scrypt::scrypt(password.as_bytes(), parts[1].as_bytes(), &params, &mut out).is_err() {
        return false;
    }
    out.len() == expected.len()
        && out
            .iter()
            .zip(expected.iter())
            .fold(0u8, |acc, (a, b)| acc | (a ^ b))
            == 0
}

fn issue_token_fields(acc: &mut Account, token_index: &mut HashMap<String, String>) -> String {
    let now = now_ms();
    acc.tokens
        .retain(|t| !t.h.is_empty() && t.exp.map(|e| e == 0 || e > now).unwrap_or(true));
    while acc.tokens.len() >= MAX_TOKENS_PER_USER {
        let dropped = acc.tokens.remove(0);
        if !dropped.h.is_empty() {
            token_index.remove(&dropped.h);
        }
    }
    let token = random_hex(32);
    let h = token_hash(&token);
    acc.tokens.push(TokenEntry {
        h: h.clone(),
        exp: Some(now + TOKEN_TTL_MS),
    });
    acc.last_seen_at = now;
    token_index.insert(h, acc.username_lower.clone());
    token
}

fn sanitize_loaded_account(mut acc: Account) -> Option<Account> {
    if acc.username.is_empty() || acc.username_lower.is_empty() || acc.pass_hash.is_empty() {
        return None;
    }
    acc.username_lower = acc.username_lower.to_lowercase().chars().take(20).collect();
    acc.username = acc.username.chars().take(20).collect();
    let now = now_ms();
    acc.tokens
        .retain(|t| !t.h.is_empty() && t.exp.map(|e| e == 0 || e > now).unwrap_or(true));
    if acc.tokens.len() > MAX_TOKENS_PER_USER {
        let keep = acc.tokens.len() - MAX_TOKENS_PER_USER;
        acc.tokens.drain(0..keep);
    }
    acc.bio = sanitize_clean_text(&acc.bio, 200);
    acc.skin = acc.skin.chars().take(64).collect();
    acc.avatar_hash = sanitize_ip_hash(&acc.avatar_hash)
        .chars()
        .take(16)
        .collect();
    acc.avatar_pending_hash = sanitize_ip_hash(&acc.avatar_pending_hash)
        .chars()
        .take(16)
        .collect();
    acc.friends = dedup_lower(acc.friends, MAX_FRIENDS_PER_USER);
    acc.incoming.truncate(MAX_PENDING_PER_USER);
    acc.outgoing.truncate(MAX_PENDING_PER_USER);
    acc.voice_consent = if acc.voice_consent == 1 || acc.voice_consent == -1 {
        acc.voice_consent
    } else {
        0
    };
    if acc.banned {
        acc.tokens.clear();
    }
    Some(acc)
}

fn dedup_lower(list: Vec<String>, limit: usize) -> Vec<String> {
    let mut seen = std::collections::HashSet::new();
    let mut out = Vec::new();
    for item in list {
        let lower = item.to_lowercase();
        if seen.insert(lower.clone()) {
            out.push(lower);
            if out.len() >= limit {
                break;
            }
        }
    }
    out
}

fn sanitize_suggestion(mut s: Suggestion) -> Option<Suggestion> {
    s.id = sanitize_text(&s.id, 40)
        .chars()
        .filter(|c| c.is_ascii_alphanumeric() || *c == '_' || *c == '-')
        .collect();
    s.title = sanitize_text(&s.title, 80);
    s.question = sanitize_text(&s.question, 220);
    if s.id.is_empty() || s.title.is_empty() {
        return None;
    }
    if s.question.is_empty() {
        s.question = s.title.clone();
    }
    if s.status != "closed" {
        s.status = "active".into();
    }
    if s.created_at == 0 {
        s.created_at = now_ms();
    }
    if s.created_by.is_empty() {
        s.created_by = "admin".into();
    }
    s.answered_devices = s
        .answered_devices
        .into_iter()
        .map(|d| sanitize_text(&d, 64))
        .filter(|d| !d.is_empty())
        .take(MAX_SUGGESTION_REPLIES * 2)
        .collect();
    s.responses.truncate(MAX_SUGGESTION_REPLIES);
    Some(s)
}

fn valid_deleted_lower(raw: &str) -> String {
    raw.trim().to_lowercase().chars().take(24).collect()
}

impl AccountStore {
    pub fn init(data_dir: impl AsRef<Path>) -> Arc<Self> {
        let data_dir = data_dir.as_ref().to_path_buf();
        let _ = fs::create_dir_all(&data_dir);
        let store = Arc::new(Self {
            inner: Mutex::new(StoreInner {
                accounts: HashMap::new(),
                token_index: HashMap::new(),
                user_reports: Vec::new(),
                banned_ips: HashMap::new(),
                deleted_usernames: HashMap::new(),
                bug_reports: Vec::new(),
                suggestions: Vec::new(),
                net_stats: default_net_stats(),
                net_audit: Vec::new(),
                logs_cleared_epoch: String::new(),
                avatar_cache: HashMap::new(),
            }),
            dirty: tokio::sync::Notify::new(),
            backup_file: data_dir.join("accounts.json"),
            avatars_dir: data_dir.join("avatars"),
            data_dir,
        });
        store.load_local();
        store
    }

    pub fn data_dir(&self) -> &Path {
        &self.data_dir
    }

    fn load_local(&self) {
        let Ok(raw) = fs::read_to_string(&self.backup_file) else {
            self.save_now();
            return;
        };
        let Ok(parsed) = serde_json::from_str::<Value>(&raw) else {
            tracing::warn!("[AccountStore] Local backup contains invalid JSON; starting empty");
            return;
        };
        {
            let mut inner = self.inner.lock();
            if let Some(obj) = parsed.get("deletedUsernames").and_then(Value::as_object) {
                for (k, v) in obj {
                    let lower = valid_deleted_lower(k);
                    if lower.len() >= 3 {
                        inner.deleted_usernames.insert(lower, v.clone());
                    }
                }
            }
            let accounts_value = if parsed.is_array() {
                parsed.clone()
            } else {
                parsed
                    .get("accounts")
                    .cloned()
                    .unwrap_or(Value::Array(vec![]))
            };
            if let Some(arr) = accounts_value.as_array() {
                for item in arr {
                    if let Ok(acc) = serde_json::from_value::<Account>(item.clone()) {
                        if let Some(acc) = sanitize_loaded_account(acc) {
                            if !inner.deleted_usernames.contains_key(&acc.username_lower)
                                && !inner.accounts.contains_key(&acc.username_lower)
                            {
                                inner.accounts.insert(acc.username_lower.clone(), acc);
                            }
                        }
                    }
                }
            }
            for (lower, _) in inner.deleted_usernames.clone() {
                inner.accounts.remove(&lower);
            }
            if let Some(arr) = parsed.get("userReports").and_then(Value::as_array) {
                inner.user_reports = arr.iter().take(MAX_USER_REPORTS).cloned().collect();
            }
            if let Some(obj) = parsed.get("bannedIps").and_then(Value::as_object) {
                for (h, v) in obj {
                    let clean = sanitize_ip_hash(h);
                    if clean.len() >= 12 {
                        inner.banned_ips.insert(clean, v.clone());
                    }
                }
            }
            if let Some(arr) = parsed.get("bugReports").and_then(Value::as_array) {
                inner.bug_reports = arr.iter().take(MAX_BUG_REPORTS).cloned().collect();
            }
            if let Some(arr) = parsed.get("suggestions").and_then(Value::as_array) {
                inner.suggestions = arr
                    .iter()
                    .take(MAX_SUGGESTIONS)
                    .filter_map(|v| serde_json::from_value::<Suggestion>(v.clone()).ok())
                    .filter_map(sanitize_suggestion)
                    .collect();
            }
            if let Some(arr) = parsed.get("netAudit").and_then(Value::as_array) {
                inner.net_audit = arr.iter().take(250).cloned().collect();
            }
            if let Some(stats) = parsed.get("netStats").and_then(Value::as_object) {
                let mut merged = default_net_stats();
                for (k, v) in stats {
                    if let (Some(cur), Some(n)) =
                        (merged.get(k).and_then(Value::as_u64), v.as_u64())
                    {
                        if let Some(slot) = merged.get_mut(k) {
                            *slot = json!(n.max(cur));
                        }
                    }
                }
                inner.net_stats = merged;
            }
            if let Some(epoch) = parsed.get("logsClearedEpoch").and_then(Value::as_str) {
                inner.logs_cleared_epoch = epoch.to_string();
            }
            inner.token_index.clear();
            let now = now_ms();
            let mut token_adds: Vec<(String, String)> = Vec::new();
            for (lower, acc) in inner.accounts.iter_mut() {
                if acc.banned {
                    continue;
                }
                acc.tokens.retain(|t| {
                    !t.h.is_empty() && t.exp.map(|e| e == 0 || e > now).unwrap_or(true)
                });
                for t in &acc.tokens {
                    token_adds.push((t.h.clone(), lower.clone()));
                }
            }
            for (h, lower) in token_adds {
                inner.token_index.insert(h, lower);
            }
            if inner.logs_cleared_epoch != CLEAR_LOGS_EPOCH {
                inner.logs_cleared_epoch = CLEAR_LOGS_EPOCH.to_string();
                inner.bug_reports.clear();
                inner.net_audit.clear();
                inner.net_stats = default_net_stats();
            }
        }
        self.save_now();
    }

    fn snapshot_json(&self) -> String {
        let inner = self.inner.lock();
        let list: Vec<&Account> = inner.accounts.values().collect();
        let backup = json!({
            "version": 2,
            "updatedAt": now_iso(),
            "count": list.len(),
            "accounts": list,
            "userReports": inner.user_reports,
            "bannedIps": inner.banned_ips,
            "deletedUsernames": inner.deleted_usernames,
            "bugReports": inner.bug_reports,
            "suggestions": inner.suggestions,
            "netStats": inner.net_stats,
            "netAudit": inner.net_audit,
            "logsClearedEpoch": inner.logs_cleared_epoch,
        });
        serde_json::to_string_pretty(&backup).unwrap_or_else(|_| "{}".to_string())
    }

    /// Writes the backup atomically (tmp file + rename). Safe to call from a blocking task.
    pub fn save_now(&self) {
        if let Err(e) = fs::create_dir_all(&self.data_dir) {
            tracing::warn!("[AccountStore] create data dir failed: {e}");
            return;
        }
        let data = self.snapshot_json();
        let tmp = self.backup_file.with_extension("json.tmp");
        if let Err(e) = fs::write(&tmp, data) {
            tracing::warn!("[AccountStore] local backup write failed: {e}");
            return;
        }
        if let Err(e) = fs::rename(&tmp, &self.backup_file) {
            tracing::warn!("[AccountStore] local backup rename failed: {e}");
        }
    }

    pub fn notify_dirty(&self) {
        self.dirty.notify_one();
    }

    pub fn spawn_saver(self: Arc<Self>) -> tokio::task::JoinHandle<()> {
        tokio::spawn(async move {
            loop {
                self.dirty.notified().await;
                tokio::time::sleep(std::time::Duration::from_millis(80)).await;
                let store = self.clone();
                let _ = tokio::task::spawn_blocking(move || store.save_now()).await;
            }
        })
    }

    pub fn get_account(&self, username_or_lower: &str) -> Option<Account> {
        if username_or_lower.is_empty() {
            return None;
        }
        let lower = username_or_lower.trim().to_lowercase();
        self.inner.lock().accounts.get(&lower).cloned()
    }

    pub fn public_profile(acc: &Account) -> Value {
        json!({
            "username": acc.username,
            "skin": acc.skin,
            "bio": acc.bio,
            "avatarHash": acc.avatar_hash,
            "voiceConsent": if acc.voice_consent == 1 || acc.voice_consent == -1 { acc.voice_consent } else { 0 },
            "createdAt": acc.created_at,
            "wins": acc.wins,
            "matches": acc.matches,
            "friendsCount": acc.friends.len(),
            "incomingCount": acc.incoming.len(),
        })
    }

    pub fn self_profile(acc: &Account) -> Value {
        let mut v = Self::public_profile(acc);
        if let Some(obj) = v.as_object_mut() {
            obj.insert("avatarPendingHash".into(), json!(acc.avatar_pending_hash));
            obj.insert("avatarRejectReason".into(), json!(acc.avatar_reject_reason));
        }
        v
    }

    pub fn register(
        &self,
        raw_username: &str,
        raw_password: &str,
        initial_skin: &str,
    ) -> Result<(String, Account), String> {
        let (username, lower) = validate_username(raw_username)?;
        validate_password(raw_password)?;
        let now = now_ms();
        let acc = Account {
            username,
            username_lower: lower.clone(),
            pass_hash: hash_password(raw_password),
            created_at: now,
            last_seen_at: now,
            skin: initial_skin.chars().take(64).collect(),
            voice_consent: 0,
            ..Default::default()
        };
        let mut inner = self.inner.lock();
        if inner.deleted_usernames.contains_key(&lower) {
            return Err("This username is permanently unavailable.".into());
        }
        if inner.accounts.contains_key(&lower) {
            return Err("That username is already taken.".into());
        }
        let StoreInner {
            accounts,
            token_index,
            ..
        } = &mut *inner;
        let mut acc = acc;
        let token = issue_token_fields(&mut acc, token_index);
        accounts.insert(lower, acc.clone());
        drop(inner);
        self.notify_dirty();
        Ok((token, acc))
    }

    pub fn login(&self, raw_username: &str, raw_password: &str) -> LoginResult {
        let name = normalize_username(raw_username);
        if name.is_empty() {
            return LoginResult::Error("Enter your username and password.".into());
        }
        let lower = name.to_lowercase();
        let mut inner = self.inner.lock();
        let Some(acc) = inner.accounts.get(&lower).cloned() else {
            return LoginResult::Error("Invalid username or password.".into());
        };
        if !verify_password(raw_password, &acc.pass_hash) {
            return LoginResult::Error("Invalid username or password.".into());
        }
        if acc.banned {
            let msg = if acc.ban_reason.is_empty() {
                "This account has been banned.".to_string()
            } else {
                format!("Account banned: {}", acc.ban_reason)
            };
            return LoginResult::Banned(msg);
        }
        let StoreInner {
            accounts,
            token_index,
            ..
        } = &mut *inner;
        let acc = accounts.get_mut(&lower).expect("account exists");
        let token = issue_token_fields(acc, token_index);
        let account = acc.clone();
        drop(inner);
        self.notify_dirty();
        LoginResult::Ok { token, account }
    }

    pub fn verify_token_detailed(&self, raw_token: &str) -> VerifyTokenResult {
        if raw_token.len() < 24 {
            return VerifyTokenResult::Invalid;
        }
        let h = token_hash(raw_token);
        let mut inner = self.inner.lock();
        let Some(lower) = inner.token_index.get(&h).cloned() else {
            return VerifyTokenResult::Invalid;
        };
        let Some(acc) = inner.accounts.get(&lower).cloned() else {
            inner.token_index.remove(&h);
            return VerifyTokenResult::Invalid;
        };
        if acc.banned {
            return VerifyTokenResult::Banned(acc.ban_reason);
        }
        let now = now_ms();
        if !acc.is_token_live(&h, now) {
            inner.token_index.remove(&h);
            return VerifyTokenResult::Invalid;
        }
        drop(inner);
        // lastSeen updates are persisted by the debounced saver; no need to block here.
        VerifyTokenResult::Ok(acc)
    }

    pub fn logout_token(&self, raw_token: &str) {
        if raw_token.len() < 24 {
            return;
        }
        let h = token_hash(raw_token);
        let mut inner = self.inner.lock();
        let Some(lower) = inner.token_index.remove(&h) else {
            return;
        };
        if let Some(acc) = inner.accounts.get_mut(&lower) {
            acc.tokens.retain(|t| t.h != h);
        }
        drop(inner);
        self.notify_dirty();
    }

    pub fn update_skin(&self, username_lower: &str, skin: &str) {
        let lower = username_lower.to_lowercase();
        let mut inner = self.inner.lock();
        let Some(acc) = inner.accounts.get_mut(&lower) else {
            return;
        };
        let clean = skin.trim().chars().take(64).collect::<String>();
        if acc.skin == clean {
            return;
        }
        acc.skin = clean;
        acc.last_seen_at = now_ms();
        drop(inner);
        self.notify_dirty();
    }

    pub fn update_voice_consent(&self, username_lower: &str, accepted: bool) {
        let lower = username_lower.to_lowercase();
        let mut inner = self.inner.lock();
        let Some(acc) = inner.accounts.get_mut(&lower) else {
            return;
        };
        let val = if accepted { 1 } else { -1 };
        if acc.voice_consent == val {
            return;
        }
        acc.voice_consent = val;
        acc.last_seen_at = now_ms();
        drop(inner);
        self.notify_dirty();
    }

    pub fn record_match_result(&self, username_lower: &str, did_win: bool) {
        let lower = username_lower.to_lowercase();
        let mut inner = self.inner.lock();
        let Some(acc) = inner.accounts.get_mut(&lower) else {
            return;
        };
        acc.matches += 1;
        if did_win {
            acc.wins += 1;
        }
        acc.last_seen_at = now_ms();
        drop(inner);
        self.notify_dirty();
    }

    pub fn touch_last_seen(&self, username_lower: &str) {
        self.record_match_result(username_lower, false);
    }

    pub fn touch_last_seen_only(&self, username_lower: &str) {
        let lower = username_lower.to_lowercase();
        let mut inner = self.inner.lock();
        let Some(acc) = inner.accounts.get_mut(&lower) else {
            return;
        };
        acc.last_seen_at = now_ms();
        drop(inner);
        self.notify_dirty();
    }

    pub fn update_bio(&self, username_lower: &str, raw_bio: &str) -> Result<Value, String> {
        let lower = username_lower.to_lowercase();
        let mut inner = self.inner.lock();
        let Some(acc) = inner.accounts.get_mut(&lower) else {
            return Err("Account not found.".into());
        };
        acc.bio = sanitize_clean_text(raw_bio, 200);
        acc.last_seen_at = now_ms();
        let profile = Self::self_profile(acc);
        drop(inner);
        self.notify_dirty();
        Ok(profile)
    }

    pub fn add_friend(&self, from_lower: &str, raw_target: &str) -> Result<FriendOutcome, String> {
        let from_lower = from_lower.to_lowercase();
        let target_name = normalize_username(raw_target);
        if target_name.is_empty() {
            return Err("Enter a username to add.".into());
        }
        let target_lower = target_name.to_lowercase();
        let mut inner = self.inner.lock();
        if !inner.accounts.contains_key(&from_lower) {
            return Err("Sign in first to add friends.".into());
        }
        let Some(target) = inner.accounts.get(&target_lower).cloned() else {
            return Err(format!("User \"{target_name}\" not found."));
        };
        if target_lower == from_lower {
            return Err("You cannot add yourself.".into());
        }
        if inner
            .accounts
            .get(&from_lower)
            .map(|a| a.friends.contains(&target_lower))
            .unwrap_or(false)
        {
            return Err(format!("{} is already your friend.", target.username));
        }
        if inner
            .accounts
            .get(&from_lower)
            .map(|a| a.friends.len() >= MAX_FRIENDS_PER_USER)
            .unwrap_or(false)
        {
            return Err("Friend list limit reached.".into());
        }
        let had_incoming = inner
            .accounts
            .get(&from_lower)
            .map(|a| a.incoming.iter().any(|r| r.u == target_lower))
            .unwrap_or(false);
        if had_incoming {
            let target = self.accept_friend_inner(&mut inner, &from_lower, &target_lower)?;
            drop(inner);
            self.notify_dirty();
            return Ok(FriendOutcome {
                accepted: true,
                target,
            });
        }
        let me_outgoing = inner
            .accounts
            .get(&from_lower)
            .map(|a| a.outgoing.iter().any(|r| r.u == target_lower))
            .unwrap_or(false);
        if me_outgoing {
            return Err(format!(
                "Friend request already sent to {}.",
                target.username
            ));
        }
        if target.incoming.len() >= MAX_PENDING_PER_USER {
            return Err(format!(
                "{} has too many pending requests.",
                target.username
            ));
        }
        let now = now_ms();
        let StoreInner { accounts, .. } = &mut *inner;
        if let Some(me) = accounts.get_mut(&from_lower) {
            me.outgoing.push(FriendRequest {
                u: target_lower.clone(),
                at: now,
            });
        }
        if let Some(target_mut) = accounts.get_mut(&target_lower) {
            target_mut.incoming.push(FriendRequest {
                u: from_lower.clone(),
                at: now,
            });
        }
        drop(inner);
        self.notify_dirty();
        Ok(FriendOutcome {
            accepted: false,
            target,
        })
    }

    fn accept_friend_inner(
        &self,
        inner: &mut StoreInner,
        me_lower: &str,
        target_lower: &str,
    ) -> Result<Account, String> {
        let Some(me) = inner.accounts.get(me_lower).cloned() else {
            return Err("User not found.".into());
        };
        let Some(target) = inner.accounts.get(target_lower).cloned() else {
            return Err("User not found.".into());
        };
        if !me.incoming.iter().any(|r| r.u == target_lower) {
            return Err("No pending request from that user.".into());
        }
        let StoreInner { accounts, .. } = inner;
        if let Some(me) = accounts.get_mut(me_lower) {
            me.incoming.retain(|r| r.u != target_lower);
            me.outgoing.retain(|r| r.u != target_lower);
            if !me.friends.contains(&target_lower.to_string()) {
                me.friends.push(target_lower.to_string());
            }
        }
        if let Some(target_mut) = accounts.get_mut(target_lower) {
            target_mut.incoming.retain(|r| r.u != me_lower);
            target_mut.outgoing.retain(|r| r.u != me_lower);
            if !target_mut.friends.contains(&me_lower.to_string()) {
                target_mut.friends.push(me_lower.to_string());
            }
        }
        Ok(target)
    }

    pub fn accept_friend(&self, me_lower: &str, raw_target: &str) -> Result<Account, String> {
        let me_lower = me_lower.to_lowercase();
        let target_lower = raw_target.trim().to_lowercase();
        let mut inner = self.inner.lock();
        let target = self.accept_friend_inner(&mut inner, &me_lower, &target_lower)?;
        drop(inner);
        self.notify_dirty();
        Ok(target)
    }

    pub fn decline_friend(
        &self,
        me_lower: &str,
        raw_target: &str,
    ) -> Result<Option<Account>, String> {
        let me_lower = me_lower.to_lowercase();
        let target_lower = raw_target.trim().to_lowercase();
        let mut inner = self.inner.lock();
        let Some(me) = inner.accounts.get_mut(&me_lower) else {
            return Err("Not signed in.".into());
        };
        me.incoming.retain(|r| r.u != target_lower);
        me.outgoing.retain(|r| r.u != target_lower);
        let target = inner.accounts.get(&target_lower).cloned();
        if let Some(target_mut) = inner.accounts.get_mut(&target_lower) {
            target_mut.incoming.retain(|r| r.u != me_lower);
            target_mut.outgoing.retain(|r| r.u != me_lower);
        }
        drop(inner);
        self.notify_dirty();
        Ok(target)
    }

    pub fn remove_friend(
        &self,
        me_lower: &str,
        raw_target: &str,
    ) -> Result<Option<Account>, String> {
        let me_lower = me_lower.to_lowercase();
        let target_lower = raw_target.trim().to_lowercase();
        let mut inner = self.inner.lock();
        let Some(me) = inner.accounts.get_mut(&me_lower) else {
            return Err("Not signed in.".into());
        };
        me.friends.retain(|u| *u != target_lower);
        let target = inner.accounts.get(&target_lower).cloned();
        if let Some(target_mut) = inner.accounts.get_mut(&target_lower) {
            target_mut.friends.retain(|u| *u != me_lower);
        }
        drop(inner);
        self.notify_dirty();
        Ok(target)
    }

    pub fn change_password(
        &self,
        username_lower: &str,
        current_password: &str,
        new_password: &str,
    ) -> Result<(String, Account), String> {
        validate_password(new_password)?;
        let lower = username_lower.to_lowercase();
        let mut inner = self.inner.lock();
        let Some(acc) = inner.accounts.get(&lower).cloned() else {
            return Err("Account not found.".into());
        };
        if acc.banned {
            return Err("Account is banned.".into());
        }
        if !verify_password(current_password, &acc.pass_hash) {
            return Err("Current password is incorrect.".into());
        }
        let new_hash = hash_password(new_password);
        let StoreInner {
            accounts,
            token_index,
            ..
        } = &mut *inner;
        let acc = accounts.get_mut(&lower).expect("account exists");
        acc.pass_hash = new_hash;
        for t in &acc.tokens {
            token_index.remove(&t.h);
        }
        acc.tokens.clear();
        let token = issue_token_fields(acc, token_index);
        let account = acc.clone();
        drop(inner);
        self.notify_dirty();
        Ok((token, account))
    }

    pub fn is_username_deleted(&self, raw_name: &str) -> bool {
        let clean = sanitize_text(raw_name, 100)
            .trim_start_matches('@')
            .to_lowercase();
        !clean.is_empty() && self.inner.lock().deleted_usernames.contains_key(&clean)
    }

    pub fn avatar_hash_for(&self, lower: &str) -> String {
        self.inner
            .lock()
            .accounts
            .get(&lower.to_lowercase())
            .map(|a| a.avatar_hash.clone())
            .unwrap_or_default()
    }

    fn avatar_paths(&self, scope: &str, lower: &str) -> (PathBuf, PathBuf) {
        let safe: String = lower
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
        let pref = if scope == "pend" { "pend_" } else { "pub_" };
        (
            self.avatars_dir.join(format!("{pref}{safe}.bin")),
            self.avatars_dir.join(format!("{pref}{safe}.json")),
        )
    }

    fn cache_avatar(inner: &mut StoreInner, key: String, blob: AvatarBlob) {
        inner.avatar_cache.insert(key, blob);
        while inner.avatar_cache.len() > 300 {
            let Some(k) = inner.avatar_cache.keys().next().cloned() else {
                break;
            };
            inner.avatar_cache.remove(&k);
        }
    }

    fn save_avatar_blob_sync(
        &self,
        scope: &str,
        lower: &str,
        hash: &str,
        mime: &str,
        bytes: &[u8],
    ) {
        let key = format!(
            "{}:{}",
            if scope == "pend" { "pend" } else { "pub" },
            lower.to_lowercase()
        );
        {
            let mut inner = self.inner.lock();
            Self::cache_avatar(
                &mut inner,
                key,
                AvatarBlob {
                    bytes: bytes.to_vec(),
                    mime: mime.to_string(),
                    hash: hash.to_string(),
                },
            );
        }
        let _ = fs::create_dir_all(&self.avatars_dir);
        let (bin, meta) = self.avatar_paths(scope, lower);
        let _ = fs::write(&bin, bytes);
        let _ = fs::write(
            &meta,
            serde_json::to_string(&json!({ "hash": hash, "mime": mime })).unwrap_or_default(),
        );
    }

    fn delete_avatar_blob_sync(&self, scope: &str, lower: &str) {
        let key = format!(
            "{}:{}",
            if scope == "pend" { "pend" } else { "pub" },
            lower.to_lowercase()
        );
        self.inner.lock().avatar_cache.remove(&key);
        let (bin, meta) = self.avatar_paths(scope, lower);
        let _ = fs::remove_file(bin);
        let _ = fs::remove_file(meta);
    }

    pub fn validate_avatar_image_bytes(
        bytes: &[u8],
    ) -> Result<(&'static str, &'static str, u32, u32), String> {
        if bytes.len() < 64 {
            return Err("Image is empty or invalid.".into());
        }
        if bytes.len() > MAX_AVATAR_BYTES {
            return Err(format!(
                "Image exceeds {} KB limit.",
                MAX_AVATAR_BYTES / 1024
            ));
        }
        image_mime_ext(bytes).ok_or_else(|| "Only JPEG and PNG images are allowed.".to_string())
    }

    pub fn load_avatar_blob(&self, scope: &str, lower: &str) -> Option<AvatarBlob> {
        let clean = lower.trim().to_lowercase();
        if clean.is_empty() {
            return None;
        }
        let key = format!("{}:{}", if scope == "pend" { "pend" } else { "pub" }, clean);
        {
            let mut inner = self.inner.lock();
            if let Some(blob) = inner.avatar_cache.get(&key).cloned() {
                return Some(blob);
            }
        }
        let (bin, meta) = self.avatar_paths(scope, &clean);
        let bytes = fs::read(&bin).ok()?;
        let mut mime = "image/jpeg".to_string();
        let mut hash = sha256_hex(&String::from_utf8_lossy(&bytes))[..12].to_string();
        // Hash by bytes to match Node's sha256Hex(Buffer).
        use sha2::Digest;
        let mut h = sha2::Sha256::new();
        h.update(&bytes);
        hash = hex::encode(h.finalize())[..12].to_string();
        if let Ok(raw) = fs::read_to_string(&meta) {
            if let Ok(m) = serde_json::from_str::<Value>(&raw) {
                if let Some(x) = m.get("mime").and_then(Value::as_str) {
                    mime = x.to_string();
                }
                if let Some(x) = m.get("hash").and_then(Value::as_str) {
                    hash = x.to_string();
                }
            }
        }
        let blob = AvatarBlob { bytes, mime, hash };
        let mut inner = self.inner.lock();
        Self::cache_avatar(&mut inner, key, blob.clone());
        Some(blob)
    }

    pub fn submit_avatar(
        &self,
        username_lower: &str,
        bytes: &[u8],
        auto_approve: bool,
    ) -> Result<AvatarOutcome, String> {
        let lower = username_lower.to_lowercase();
        let acc = self
            .get_account(&lower)
            .ok_or_else(|| "Account not found.".to_string())?;
        let (mime, _ext, _w, _h) = Self::validate_avatar_image_bytes(bytes)?;
        let now = now_ms();
        if !auto_approve && acc.avatar_updated_at != 0 && now - acc.avatar_updated_at < 15000 {
            return Err("Please wait a few seconds before uploading another photo.".into());
        }
        let mut h = sha2::Sha256::new();
        use sha2::Digest;
        h.update(bytes);
        let hash = hex::encode(h.finalize())[..12].to_string();
        if auto_approve {
            self.save_avatar_blob_sync("pub", &lower, &hash, mime, bytes);
            self.delete_avatar_blob_sync("pend", &lower);
        } else {
            self.save_avatar_blob_sync("pend", &lower, &hash, mime, bytes);
        }
        let mut inner = self.inner.lock();
        let Some(acc) = inner.accounts.get_mut(&lower) else {
            return Err("Account not found.".into());
        };
        if auto_approve {
            acc.avatar_hash = hash.clone();
            acc.avatar_pending_hash.clear();
            acc.avatar_pending_at = 0;
            acc.avatar_reject_reason.clear();
        } else {
            acc.avatar_pending_hash = hash.clone();
            acc.avatar_pending_at = now;
            acc.avatar_reject_reason.clear();
        }
        acc.avatar_updated_at = now;
        let account = acc.clone();
        let profile = Self::self_profile(&account);
        drop(inner);
        self.notify_dirty();
        Ok(AvatarOutcome {
            status: if auto_approve { "approved" } else { "pending" }.into(),
            hash,
            account,
            profile,
        })
    }

    pub fn remove_avatar(
        &self,
        username_lower: &str,
        wipe_approved_only: bool,
    ) -> Result<(Account, Value), String> {
        let lower = username_lower.to_lowercase();
        let mut inner = self.inner.lock();
        let Some(acc) = inner.accounts.get(&lower).cloned() else {
            return Err("Account not found.".into());
        };
        drop(inner);
        self.delete_avatar_blob_sync("pub", &lower);
        if !wipe_approved_only {
            self.delete_avatar_blob_sync("pend", &lower);
        }
        let mut inner = self.inner.lock();
        let Some(acc) = inner.accounts.get_mut(&lower) else {
            return Err("Account not found.".into());
        };
        acc.avatar_hash.clear();
        if !wipe_approved_only {
            acc.avatar_pending_hash.clear();
            acc.avatar_pending_at = 0;
            acc.avatar_reject_reason.clear();
        }
        let account = acc.clone();
        let profile = Self::self_profile(&account);
        drop(inner);
        self.notify_dirty();
        Ok((account, profile))
    }

    pub fn get_active_suggestions(&self, device_id: &str) -> Vec<Value> {
        let dev = sanitize_clean_text(device_id, 64);
        let inner = self.inner.lock();
        inner
            .suggestions
            .iter()
            .filter(|s| s.status == "active")
            .filter(|s| dev.is_empty() || !s.answered_devices.iter().any(|d| d == &dev))
            .take(50)
            .map(|s| {
                json!({
                    "id": s.id,
                    "title": s.title,
                    "question": s.question,
                    "createdAt": s.created_at,
                })
            })
            .collect()
    }

    pub fn submit_suggestion_reply(
        &self,
        suggestion_id: &str,
        device_id: &str,
        author: &str,
        platform: &str,
        text: &str,
    ) -> Value {
        let dev: String = sanitize_clean_text(device_id, 64)
            .chars()
            .filter(|c| c.is_ascii_alphanumeric() || *c == '_' || *c == '-')
            .collect();
        if dev.len() < 6 {
            return json!({"ok": false, "error": "Invalid device ID."});
        }
        let text = sanitize_clean_text(text, 240);
        if text.is_empty() {
            return json!({"ok": false, "error": "Response cannot be empty."});
        }
        let mut inner = self.inner.lock();
        let Some(s) = inner.suggestions.iter_mut().find(|s| s.id == suggestion_id) else {
            return json!({"ok": false, "error": "Suggestion not found."});
        };
        if s.status != "active" {
            return json!({"ok": false, "error": "This suggestion is closed."});
        }
        if s.answered_devices.iter().any(|d| d == &dev) {
            let sid = s.id.clone();
            return json!({"ok": true, "alreadyAnswered": true, "suggestionId": sid});
        }
        s.answered_devices.push(dev.clone());
        s.responses.insert(
            0,
            SuggestionResponse {
                id: format!("sr_{}", random_hex(4)),
                device_id: dev,
                author: sanitize_clean_text(author, 32),
                platform: sanitize_clean_text(platform, 20),
                text,
                ts: now_ms(),
            },
        );
        s.responses.truncate(MAX_SUGGESTION_REPLIES);
        let sid = s.id.clone();
        drop(inner);
        self.notify_dirty();
        json!({"ok": true, "alreadyAnswered": false, "suggestionId": sid})
    }

    pub fn add_user_report(&self, rep: Value) -> Value {
        let item = json!({
            "id": rep.get("id").and_then(Value::as_str).filter(|s| !s.is_empty()).map(String::from).unwrap_or_else(|| format!("ur_{}", random_hex(4))),
            "ts": rep.get("ts").and_then(Value::as_str).map(String::from).unwrap_or_else(now_iso),
            "reporter": sanitize_clean_text(rep.get("reporter").and_then(Value::as_str).unwrap_or("Guest"), 28),
            "reporterLower": sanitize_clean_text(rep.get("reporterLower").and_then(Value::as_str).unwrap_or(""), 20).to_lowercase(),
            "target": sanitize_clean_text(rep.get("target").and_then(Value::as_str).unwrap_or(""), 28),
            "targetLower": sanitize_clean_text(rep.get("targetLower").and_then(Value::as_str).unwrap_or(""), 20).to_lowercase(),
            "targetSkin": sanitize_clean_text(rep.get("targetSkin").and_then(Value::as_str).unwrap_or(""), 64),
            "skinEvidenceHash": sanitize_ip_hash(rep.get("skinEvidenceHash").and_then(Value::as_str).unwrap_or("")).chars().take(16).collect::<String>(),
            "targetIpHash": sanitize_ip_hash(rep.get("targetIpHash").and_then(Value::as_str).unwrap_or("")),
            "reason": sanitize_clean_text(rep.get("reason").and_then(Value::as_str).unwrap_or(""), 400),
            "roomId": sanitize_clean_text(rep.get("roomId").and_then(Value::as_str).unwrap_or(""), 16),
            "roomName": sanitize_clean_text(rep.get("roomName").and_then(Value::as_str).unwrap_or(""), 40),
            "status": "open"
        });
        let mut inner = self.inner.lock();
        inner.user_reports.insert(0, item.clone());
        inner.user_reports.truncate(MAX_USER_REPORTS);
        drop(inner);
        self.notify_dirty();
        item
    }

    pub fn add_bug_report(&self, rep: Value) -> Value {
        let item = json!({
            "id": rep.get("id").and_then(Value::as_str).filter(|s| !s.is_empty()).map(String::from).unwrap_or_else(|| format!("br_{}", random_hex(4))),
            "ts": rep.get("ts").and_then(Value::as_str).map(String::from).unwrap_or_else(now_iso),
            "reporter": sanitize_clean_text(rep.get("reporter").and_then(Value::as_str).unwrap_or("Anonymous"), 28),
            "version": sanitize_clean_text(rep.get("version").and_then(Value::as_str).unwrap_or("unknown"), 40),
            "platform": sanitize_clean_text(rep.get("platform").and_then(Value::as_str).unwrap_or("unknown"), 64),
            "kind": sanitize_clean_text(rep.get("kind").and_then(Value::as_str).unwrap_or("bug"), 24),
            "comment": sanitize_clean_text(rep.get("comment").and_then(Value::as_str).unwrap_or(""), 500),
            "crashLog": rep.get("crashLog").and_then(Value::as_str).unwrap_or("").chars().take(6000).collect::<String>(),
        });
        let mut inner = self.inner.lock();
        inner.bug_reports.insert(0, item.clone());
        inner.bug_reports.truncate(MAX_BUG_REPORTS);
        drop(inner);
        self.notify_dirty();
        item
    }

    pub fn get_status_info(&self) -> Value {
        let count = self.inner.lock().accounts.len();
        json!({
            "accountsCount": count,
            "dbPrimary": "memory",
            "lastPgSyncAt": 0,
            "lastGithubSyncAt": 0,
            "githubLoadOk": false,
            "lastGithubError": ""
        })
    }

    pub fn get_net_stats(&self) -> Value {
        self.inner.lock().net_stats.clone()
    }
}

// Keep `make_id` imported for the helper API surface used by reports/handlers.
#[allow(dead_code)]
fn _keep_imports() -> String {
    make_id(8)
}
