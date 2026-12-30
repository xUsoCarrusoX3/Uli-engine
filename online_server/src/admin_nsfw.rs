use crate::state::AppState;
use axum::{
    extract::{Request, State},
    http::{header, HeaderMap, StatusCode},
    response::{IntoResponse, Response},
    Json,
};
use serde_json::json;
use std::sync::Arc;

pub fn get_configured_key() -> String {
    std::env::var("ADMIN_PANEL_KEY")
        .ok()
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
        .unwrap_or_default()
}

pub fn normalize_base_path() -> String {
    let raw = std::env::var("ADMIN_PANEL_PATH").unwrap_or_else(|_| "/admin".into());
    let s = raw.trim();
    if s.is_empty() || s == "/" {
        return "/admin".into();
    }
    let trimmed = s.trim_end_matches('/');
    if trimmed.starts_with('/') {
        trimmed.to_string()
    } else {
        format!("/{}", trimmed)
    }
}

pub fn timing_safe_str_eq(a: &str, b: &str) -> bool {
    let ab = a.as_bytes();
    let bb = b.as_bytes();
    if ab.len() != bb.len() {
        return false;
    }
    let mut diff: u8 = 0;
    for (&x, &y) in ab.iter().zip(bb.iter()) {
        diff |= x ^ y;
    }
    diff == 0
}

pub fn query_param(query: &str, name: &str) -> Option<String> {
    for pair in query.split('&') {
        if let Some((k, v)) = pair.split_once('=') {
            if k == name {
                return Some(v.to_string());
            }
        }
    }
    None
}

pub fn verify_key_from_request(headers: &HeaderMap, query: &str, configured_key: &str) -> bool {
    if configured_key.is_empty() {
        return false;
    }
    if let Some(hk) = headers.get("x-admin-key").and_then(|v| v.to_str().ok()) {
        if timing_safe_str_eq(hk.trim(), configured_key) {
            return true;
        }
    }
    if let Some(auth) = headers.get(header::AUTHORIZATION).and_then(|v| v.to_str().ok()) {
        let at = auth.trim();
        if at.len() > 7 && at[..7].eq_ignore_ascii_case("bearer ") {
            if timing_safe_str_eq(at[7..].trim(), configured_key) {
                return true;
            }
        }
    }
    if let Some(qk) = query_param(query, "key") {
        if timing_safe_str_eq(qk.trim(), configured_key) {
            return true;
        }
    }
    false
}

/// Generic admin panel route placeholder.
/// Plug your own moderation UI or API dashboard here using `ADMIN_PANEL_KEY` and `ADMIN_PANEL_PATH`.
/// Built-in moderation endpoints (`/api/competitive/admin/*`) authenticate via session token
/// (`x-uli-token`) and `account.role == "admin"`.
pub async fn handle_admin_fallback(State(_state): State<Arc<AppState>>, req: Request) -> Response {
    let base = normalize_base_path();
    let path = req.uri().path();
    if path == base || path.starts_with(&format!("{}/", base)) {
        let key = get_configured_key();
        if key.is_empty() {
            return (
                StatusCode::SERVICE_UNAVAILABLE,
                Json(json!({
                    "ok": false,
                    "error": "Admin panel not mounted. Set ADMIN_PANEL_KEY or use /api/competitive/admin/* with an admin account token."
                })),
            )
                .into_response();
        }
        let q = req.uri().query().unwrap_or("");
        if !verify_key_from_request(req.headers(), q, &key) {
            return (
                StatusCode::UNAUTHORIZED,
                Json(json!({ "ok": false, "error": "Unauthorized" })),
            )
                .into_response();
        }
        return Json(json!({
            "ok": true,
            "message": "Admin endpoint active (template stub). Mount your own dashboard here; see EXTENSION_UI_TEMPLATE.md."
        }))
        .into_response();
    }
    (
        StatusCode::NOT_FOUND,
        Json(json!({ "ok": false, "error": "Not found" })),
    )
        .into_response()
}

pub async fn archive_dispatch(
    _state: &Arc<AppState>,
    _section: &str,
    _ref_id: &str,
    _flush_all: bool,
    _actor: &str,
) -> serde_json::Value {
    json!({
        "ok": false,
        "error": "Archive dispatch hook is not configured in the public server template."
    })
}

pub fn moderation_configured() -> bool {
    false
}

/// Optional avatar moderation hook.
/// Replace with your preferred NSFW/image-moderation provider or manual review queue.
pub async fn moderate_avatar_image(_bytes: &[u8], _mime: &str) -> (String, String) {
    ("approved".into(), String::new())
}

/// Optional password-recovery email hook.
/// Wire SMTP or an HTTPS email API provider here if you enable email recovery.
pub async fn send_recovery_email_https(
    _to_email: &str,
    _username: &str,
    _code: &str,
) -> Result<(), String> {
    Err("Email recovery provider is not configured in the public server template.".into())
}
