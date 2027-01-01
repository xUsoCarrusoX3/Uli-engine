use crate::accounts::Account;
use crate::admin_nsfw;
use crate::competitive;
use crate::state::AppState;
use crate::util;
use axum::{
    body::{Body, Bytes},
    extract::{ConnectInfo, Path, Query, State},
    http::{header, HeaderMap, HeaderValue, StatusCode},
    response::{IntoResponse, Response},
    Json,
};
use base64::engine::general_purpose::STANDARD as B64;
use base64::Engine;
use parking_lot::Mutex;
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::collections::{HashMap, VecDeque};
use std::fs;
use std::net::SocketAddr;
use std::path::PathBuf;
use std::sync::Arc;

const MAX_WALL_MESSAGES: usize = 30;
const WALL_MAX_LEN: usize = 240;
const WALL_COOLDOWN_MS: i64 = 8000;
const EMERGENCY_DROP_MAX_BYTES: usize = 16 * 1024 * 1024 + 16 * 1024;
const EMERGENCY_DROP_TOTAL_CAP: usize = 128 * 1024 * 1024;
const EMERGENCY_DROP_TTL_MS: i64 = 4 * 60 * 1000;

pub struct DropMeta {
    pub file: PathBuf,
    pub size: usize,
    pub expires_at: i64,
}

#[derive(Default)]
pub struct CompatState {
    pub wall_messages: Mutex<VecDeque<Value>>,
    pub wall_cooldown: Mutex<HashMap<String, i64>>,
    pub drops: Mutex<VecDeque<(String, DropMeta)>>,
}

fn sanitize_plain_text(raw: &str, max_len: usize) -> String {
    let mut cleaned = String::with_capacity(raw.len());
    let mut last_ws = true;
    for c in raw.chars() {
        let code = c as u32;
        if code <= 0x08 || code == 0x0B || code == 0x0C || (0x0E..=0x1F).contains(&code) || code == 0x7F {
            continue;
        }
        if c.is_whitespace() {
            if !last_ws {
                cleaned.push(' ');
                last_ws = true;
            }
        } else {
            cleaned.push(c);
            last_ws = false;
        }
    }
    cleaned.trim().chars().take(max_len).collect()
}

pub fn sanitize_https_url(raw: &str, max_len: usize) -> String {
    let s = raw.trim();
    if s.is_empty() || s.len() > max_len {
        return String::new();
    }
    let Ok(u) = url::Url::parse(s) else {
        return String::new();
    };
    if u.scheme() != "https" || !u.username().is_empty() || u.password().is_some() {
        return String::new();
    }
    u.to_string()
}

fn sanitize_hex_color(raw: &str, fallback: &str) -> String {
    let s = raw.trim();
    if s.len() == 7 && s.starts_with('#') && s[1..].chars().all(|c| c.is_ascii_hexdigit()) {
        s.to_lowercase()
    } else {
        fallback.to_string()
    }
}

pub fn normalize_hue(raw: f64) -> i64 {
    if !raw.is_finite() {
        return 0;
    }
    (raw.round() as i64).clamp(0, 360)
}

fn client_ip(headers: &HeaderMap, addr: Option<SocketAddr>) -> String {
    if let Some(xff) = headers.get("x-forwarded-for").and_then(|v| v.to_str().ok()) {
        let first = xff.split(',').next().unwrap_or("").trim();
        if !first.is_empty() {
            return util::sanitize_text(first, 64);
        }
    }
    addr.map(|a| a.ip().to_string())
        .unwrap_or_else(|| "unknown".into())
}

fn get_auth_account(state: &AppState, headers: &HeaderMap) -> Option<Account> {
    if let Some(tok) = headers.get("x-uli-token").and_then(|v| v.to_str().ok()) {
        let t = tok.trim();
        if !t.is_empty() {
            return state.accounts.verify_token(t);
        }
    }
    if std::env::var("ENABLE_LEGACY_BASIC_AUTH").as_deref() == Ok("1") {
        if let Some(auth) = headers.get(header::AUTHORIZATION).and_then(|v| v.to_str().ok()) {
            let at = auth.trim();
            if at.len() > 6 && at[..6].eq_ignore_ascii_case("basic ") {
                if let Ok(decoded) = B64.decode(at[6..].trim().as_bytes()) {
                    if let Ok(s) = String::from_utf8(decoded) {
                        if let Some((_, tok)) = s.split_once(':') {
                            let tt = tok.trim();
                            if !tt.is_empty() {
                                return state.accounts.verify_token(tt);
                            }
                        }
                    }
                }
            }
        }
    }
    None
}

fn send_json_with_etag(req_headers: &HeaderMap, obj: &Value, cache_control: &'static str) -> Response {
    let body = serde_json::to_vec(obj).unwrap_or_else(|_| b"{}".to_vec());
    let hash = hex::encode(Sha256::digest(&body));
    let etag = format!("\"{}\"", &hash[..32]);
    if let Some(inm) = req_headers.get(header::IF_NONE_MATCH).and_then(|v| v.to_str().ok()) {
        let matched = inm.split(',').any(|tok| {
            let t = tok.trim();
            let t = if t.len() >= 2 && (t.starts_with("W/") || t.starts_with("w/")) {
                &t[2..]
            } else {
                t
            };
            t == "*" || t == etag
        });
        if matched {
            let mut resp = StatusCode::NOT_MODIFIED.into_response();
            if let Ok(ev) = HeaderValue::from_str(&etag) {
                resp.headers_mut().insert(header::ETAG, ev);
            }
            resp.headers_mut()
                .insert(header::CACHE_CONTROL, HeaderValue::from_static(cache_control));
            return resp;
        }
    }
    let mut resp = Response::new(Body::from(body));
    *resp.status_mut() = StatusCode::OK;
    resp.headers_mut()
        .insert(header::CONTENT_TYPE, HeaderValue::from_static("application/json"));
    if let Ok(ev) = HeaderValue::from_str(&etag) {
        resp.headers_mut().insert(header::ETAG, ev);
    }
    resp.headers_mut()
        .insert(header::CACHE_CONTROL, HeaderValue::from_static(cache_control));
    resp
}

fn sanitize_button_descriptor(raw: &Value) -> Option<Value> {
    let obj = raw.as_object()?;
    let id = sanitize_plain_text(obj.get("id")?.as_str()?, 40);
    let label = sanitize_plain_text(obj.get("label")?.as_str()?, 28);
    if id.is_empty() || label.is_empty() {
        return None;
    }
    let action = obj.get("action")?.as_str()?;
    if !matches!(
        action,
        "openUrl" | "showToast" | "sendPacket" | "uiView" | "postEndpoint" | "installMod"
    ) {
        return None;
    }
    let raw_target = obj.get("target").and_then(Value::as_str).unwrap_or("");
    let target = if action == "openUrl" || action == "installMod" {
        sanitize_https_url(raw_target, if action == "installMod" { 500 } else { 300 })
    } else {
        sanitize_plain_text(raw_target, 240)
    };
    if action == "openUrl" && target.is_empty() {
        return None;
    }
    if action == "postEndpoint" && !target.starts_with("/api/") {
        return None;
    }
    if action == "installMod" && target.is_empty() {
        return None;
    }
    let mut out = json!({
        "id": id,
        "label": label,
        "action": action,
        "target": target,
    });
    if action == "installMod" {
        if let Some(rs) = obj.get("sha256").and_then(Value::as_str) {
            let clean = rs.trim().to_lowercase();
            if !clean.is_empty() {
                if clean.len() != 64 || !clean.chars().all(|c| c.is_ascii_hexdigit()) {
                    return None;
                }
                out["sha256"] = json!(clean);
            }
        }
    }
    if let Some(cf) = obj.get("confirm").and_then(Value::as_str) {
        let clean_cf = sanitize_plain_text(cf, 160);
        if !clean_cf.is_empty() {
            out["confirm"] = json!(clean_cf);
        }
    }
    if obj.get("danger").and_then(Value::as_bool) == Some(true) {
        out["danger"] = json!(true);
    }
    if let Some(pl) = obj.get("payload").and_then(Value::as_object) {
        let mut clean_pl = serde_json::Map::new();
        for (k, v) in pl.iter().take(8) {
            let ck = sanitize_plain_text(k, 32);
            if ck.is_empty() {
                continue;
            }
            if v.is_string() {
                clean_pl.insert(ck, json!(sanitize_plain_text(v.as_str().unwrap_or(""), 128)));
            } else if v.is_boolean() || v.is_number() {
                clean_pl.insert(ck, v.clone());
            }
        }
        if !clean_pl.is_empty() {
            out["payload"] = Value::Object(clean_pl);
        }
    }
    Some(out)
}

fn sanitize_mod_source_url(raw: &str) -> String {
    let t = raw.trim();
    if t.starts_with("/api/") {
        if t.len() > 240
            || t.contains("..")
            || t.contains('\\')
            || t.chars().any(|c| c.is_control() || c.is_whitespace() || c == '"' || c == '\'')
        {
            return String::new();
        }
        return t.to_string();
    }
    if t.to_ascii_lowercase().starts_with("https://") {
        let cleaned = util::sanitize_external_mirror_url(t);
        if cleaned.len() <= 300 {
            return cleaned;
        }
    }
    String::new()
}

fn build_server_mod_sources() -> Vec<Value> {
    std::env::var("SERVER_MOD_SOURCES_JSON")
        .ok()
        .and_then(|s| serde_json::from_str::<Vec<Value>>(&s).ok())
        .map(|arr| {
            arr.iter()
                .take(8)
                .filter_map(|item| {
                    let obj = item.as_object()?;
                    let id = sanitize_plain_text(obj.get("id")?.as_str()?, 32);
                    let label = sanitize_plain_text(obj.get("label")?.as_str()?, 24);
                    let url = sanitize_mod_source_url(obj.get("searchUrl")?.as_str()?);
                    if id.is_empty() || label.is_empty() || url.is_empty() {
                        return None;
                    }
                    Some(json!({
                        "id": id,
                        "label": label,
                        "searchUrl": url,
                        "replaceDefault": obj.get("replaceDefault").and_then(Value::as_bool) == Some(true),
                    }))
                })
                .collect()
        })
        .unwrap_or_default()
}

fn build_server_info(state: &AppState) -> Value {
    let custom_buttons: Vec<Value> = std::env::var("SERVER_CUSTOM_BUTTONS_JSON")
        .ok()
        .and_then(|s| serde_json::from_str::<Vec<Value>>(&s).ok())
        .map(|arr| {
            arr.iter()
                .take(256)
                .filter_map(sanitize_button_descriptor)
                .collect()
        })
        .unwrap_or_default();

    let allowed_mod_hosts: Vec<String> = std::env::var("SERVER_ALLOWED_MOD_HOSTS_JSON")
        .ok()
        .and_then(|s| serde_json::from_str::<Vec<String>>(&s).ok())
        .map(|arr| {
            arr.into_iter()
                .map(|h| {
                    h.trim()
                        .to_lowercase()
                        .trim_start_matches("*.")
                        .trim_end_matches('.')
                        .to_string()
                })
                .filter(|h| {
                    !h.is_empty()
                        && h.len() <= 180
                        && h.contains('.')
                        && !h.contains("..")
                        && h != "localhost"
                        && h.chars()
                            .all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == '.' || c == '-')
                })
                .take(64)
                .collect()
        })
        .unwrap_or_default();

    let auth_form: Value = std::env::var("SERVER_AUTH_FORM_JSON")
        .ok()
        .and_then(|s| serde_json::from_str::<Value>(&s).ok())
        .filter(|v| {
            v.get("fields")
                .and_then(Value::as_array)
                .map(|a| !a.is_empty())
                .unwrap_or(false)
        })
        .unwrap_or(Value::Null);

    let lobby_slot: Value = std::env::var("SERVER_LOBBY_SLOT_JSON")
        .ok()
        .and_then(|s| serde_json::from_str::<Value>(&s).ok())
        .and_then(|v| sanitize_button_descriptor(&v))
        .unwrap_or(Value::Null);

    let ui_layout: Value = std::env::var("SERVER_UI_LAYOUT_JSON")
        .ok()
        .and_then(|s| serde_json::from_str::<Value>(&s).ok())
        .and_then(|raw| {
            let obj = raw.as_object()?;
            let clamp = |v: Option<&Value>, lo: f64, hi: f64, fb: f64| -> f64 {
                v.and_then(Value::as_f64)
                    .filter(|n| n.is_finite())
                    .map(|n| n.clamp(lo, hi))
                    .unwrap_or(fb)
            };
            let clamp_opt = |v: Option<&Value>, lo: f64, hi: f64| -> Value {
                match v.and_then(Value::as_f64).filter(|n| n.is_finite()) {
                    Some(n) => json!(n.clamp(lo, hi)),
                    None => Value::Null,
                }
            };
            let layout_btns = |arr: Option<&Value>| -> Vec<Value> {
                arr.and_then(Value::as_array)
                    .map(|list| {
                        list.iter()
                            .take(12)
                            .filter_map(|rb| {
                                let mut b = sanitize_button_descriptor(rb)?;
                                b["x"] = json!(clamp(rb.get("x"), 0.0, 1232.0, 24.0));
                                b["y"] = json!(clamp(rb.get("y"), 0.0, 696.0, 640.0));
                                b["w"] = json!(clamp(rb.get("w"), 48.0, 360.0, 140.0).round() as i64);
                                b["h"] = json!(clamp(rb.get("h"), 24.0, 96.0, 38.0).round() as i64);
                                b["bg"] = json!(sanitize_hex_color(
                                    rb.get("bg").and_then(Value::as_str).unwrap_or(""),
                                    ""
                                ));
                                b["fg"] = json!(sanitize_hex_color(
                                    rb.get("fg").and_then(Value::as_str).unwrap_or(""),
                                    ""
                                ));
                                Some(b)
                            })
                            .collect()
                    })
                    .unwrap_or_default()
            };
            let room_val = obj.get("room").and_then(Value::as_object).map(|rr| {
                json!({
                    "dockOffsetY": clamp(rr.get("dockOffsetY"), -420.0, 220.0, 0.0),
                    "stageZoom": clamp_opt(rr.get("stageZoom"), 0.35, 2.2),
                    "stageCenterX": clamp_opt(rr.get("stageCenterX"), -1500.0, 3000.0),
                    "stageFloorY": clamp_opt(rr.get("stageFloorY"), -1000.0, 2000.0),
                    "stageFloorScreenY": clamp_opt(rr.get("stageFloorScreenY"), 120.0, 700.0),
                    "charScale": clamp(rr.get("charScale"), 0.25, 2.5, 1.0),
                    "charOffsetX": clamp(rr.get("charOffsetX"), -600.0, 600.0, 0.0),
                    "charOffsetY": clamp(rr.get("charOffsetY"), -600.0, 600.0, 0.0),
                    "showNameplates": rr.get("showNameplates").and_then(Value::as_bool) != Some(false),
                    "showChatBubbles": rr.get("showChatBubbles").and_then(Value::as_bool) != Some(false),
                    "showStage": rr.get("showStage").and_then(Value::as_bool) != Some(false),
                    "showDock": rr.get("showDock").and_then(Value::as_bool) != Some(false),
                })
            });
            Some(json!({
                "showHub": obj.get("showHub").and_then(Value::as_bool) != Some(false),
                "showLeaderboard": obj.get("showLeaderboard").and_then(Value::as_bool) != Some(false),
                "room": room_val,
                "menuButtons": layout_btns(obj.get("menuButtons")),
                "roomButtons": layout_btns(obj.get("roomButtons")),
            }))
        })
        .unwrap_or(Value::Null);

    let transports = if std::env::var("ENABLE_HTTP_POLL").as_deref() == Ok("1") {
        vec!["websocket", "http_poll"]
    } else {
        vec!["websocket"]
    };
    let legacy_basic = std::env::var("ENABLE_LEGACY_BASIC_AUTH").as_deref() == Ok("1");
    let net_policy_val = state.wt_cfg.read().net_policy.to_json();
    let update_manifest_url = std::env::var("UPDATE_MANIFEST_URL")
        .ok()
        .map(|s| sanitize_https_url(&s, 300))
        .unwrap_or_default();
    let mod_sources = build_server_mod_sources();

    json!({
        "ok": true,
        "name": sanitize_plain_text(&std::env::var("SERVER_NAME").unwrap_or_else(|_| "Uli Online Server".into()), 64),
        "description": sanitize_plain_text(&std::env::var("SERVER_DESCRIPTION").unwrap_or_else(|_| "Community Uli Engine server".into()), 200),
        "protocol": util::PROTOCOL_VERSION,
        "transports": transports,
        "netPolicy": net_policy_val,
        "updateManifestUrl": update_manifest_url,
        "theme": {
            "accent": sanitize_hex_color(&std::env::var("SERVER_THEME_ACCENT").unwrap_or_default(), "#3b82f6"),
            "background": sanitize_hex_color(&std::env::var("SERVER_THEME_BG").unwrap_or_default(), "#0b0e18"),
        },
        "rulesUrl": sanitize_https_url(&std::env::var("SERVER_RULES_URL").unwrap_or_default(), 300),
        "modsSearchUrl": sanitize_https_url(&std::env::var("SERVER_MODS_SEARCH_URL").unwrap_or_default(), 300),
        "modSources": mod_sources,
        "allowedModHosts": allowed_mod_hosts,
        "authForm": auth_form,
        "lobbySlot": lobby_slot,
        "customButtons": custom_buttons,
        "uiLayout": ui_layout,
        "features": {
            "periods": ["all", "week", "month"],
            "sideFilter": true,
            "keyRangeRanked": [4, 9],
            "wall": true,
            "modSearch": true,
            "profileHue": true,
            "legacyBasicAuth": legacy_basic,
        }
    })
}

// ---------------- Compat routes ----------------

pub async fn server_info(
    State(state): State<Arc<AppState>>,
    ConnectInfo(addr): ConnectInfo<SocketAddr>,
    headers: HeaderMap,
) -> Response {
    let ip = client_ip(&headers, Some(addr));
    if !state.check_ip_rate(&ip, "compatRead", 60, 60_000) {
        return (StatusCode::TOO_MANY_REQUESTS, Json(json!({ "ok": false, "error": "Too many requests" }))).into_response();
    }
    send_json_with_etag(&headers, &build_server_info(&state), "public, max-age=60, must-revalidate")
}

pub async fn user_info(
    State(state): State<Arc<AppState>>,
    ConnectInfo(addr): ConnectInfo<SocketAddr>,
    headers: HeaderMap,
    Query(q): Query<HashMap<String, String>>,
) -> Response {
    let ip = client_ip(&headers, Some(addr));
    if !state.check_ip_rate(&ip, "compatRead", 60, 60_000) {
        return (StatusCode::TOO_MANY_REQUESTS, Json(json!({ "ok": false, "error": "Too many requests" }))).into_response();
    }
    let raw = q
        .get("name")
        .map(|s| s.trim_start_matches('@').trim().to_lowercase())
        .unwrap_or_default();
    if raw.is_empty() || raw.len() > 32 {
        return (StatusCode::BAD_REQUEST, Json(json!({ "ok": false, "error": "Invalid username" }))).into_response();
    }
    let Some(acc) = state.accounts.get_account(&raw) else {
        return (StatusCode::NOT_FOUND, Json(json!({ "ok": false, "error": "User not found" }))).into_response();
    };
    let (global_rank, global_fp, _, _) = state.competitive.get_player_public_rank(&raw);
    let avg_acc = state.competitive.player_ranked_avg_accuracy(&raw);
    let avatar_url = if !acc.avatar_hash.is_empty() {
        format!("/api/avatar/{}", crate::github_sync::encode_uri_component(&raw))
    } else {
        String::new()
    };
    Json(json!({
        "ok": true,
        "name": acc.username,
        "bio": acc.bio,
        "points": global_fp,
        "globalRank": global_rank,
        "avgAccuracy": avg_acc,
        "profileHue": normalize_hue(acc.profile_hue as f64),
        "avatarUrl": avatar_url,
        "wins": acc.wins,
        "matches": acc.matches,
        "joinedAt": acc.created_at,
        "lastSeenAt": acc.last_seen_at,
    }))
    .into_response()
}

pub async fn account_profile_hue(
    State(state): State<Arc<AppState>>,
    ConnectInfo(addr): ConnectInfo<SocketAddr>,
    headers: HeaderMap,
    body: Bytes,
) -> Response {
    let ip = client_ip(&headers, Some(addr));
    if !state.check_ip_rate(&ip, "profileEdit", 15, 60_000) {
        return (StatusCode::TOO_MANY_REQUESTS, Json(json!({ "ok": false, "error": "Too many requests" }))).into_response();
    }
    let Some(acc) = get_auth_account(&state, &headers) else {
        return (StatusCode::UNAUTHORIZED, Json(json!({ "ok": false, "error": "Authentication required" }))).into_response();
    };
    let Ok(parsed) = serde_json::from_slice::<Value>(&body) else {
        return (StatusCode::BAD_REQUEST, Json(json!({ "ok": false, "error": "Invalid JSON" }))).into_response();
    };
    let hue = parsed
        .get("profileHue")
        .and_then(Value::as_f64)
        .map(normalize_hue)
        .unwrap_or(0);
    match state.accounts.update_profile_hue(&acc.username_lower, hue) {
        Ok(val) => Json(val).into_response(),
        Err(e) => (StatusCode::BAD_REQUEST, Json(json!({ "ok": false, "error": e }))).into_response(),
    }
}

pub async fn top_song(
    State(state): State<Arc<AppState>>,
    ConnectInfo(addr): ConnectInfo<SocketAddr>,
    headers: HeaderMap,
    Query(q): Query<HashMap<String, String>>,
) -> Response {
    let ip = client_ip(&headers, Some(addr));
    if !state.check_ip_rate(&ip, "compatRead", 60, 60_000) {
        return (StatusCode::TOO_MANY_REQUESTS, Json(json!({ "ok": false, "error": "Too many requests" }))).into_response();
    }
    let hash = q
        .get("song")
        .or_else(|| q.get("chartHash"))
        .map(String::as_str)
        .unwrap_or("");
    let page1 = q
        .get("page")
        .and_then(|s| s.parse::<i64>().ok())
        .map(|n| (n + 1).max(1) as usize)
        .unwrap_or(1);
    let keys = q.get("keys").and_then(|s| s.parse::<i64>().ok()).unwrap_or(0);
    let cat = q
        .get("category")
        .or_else(|| q.get("period"))
        .map(|s| s.to_lowercase())
        .unwrap_or_else(|| "all".into());
    let period = if cat == "week" || cat == "month" { cat.as_str() } else { "all" };
    let strum = q.get("strum").map(|s| s.trim()).unwrap_or("");
    let side_raw = q.get("side").map(|s| s.trim().to_lowercase()).unwrap_or_default();
    let side = if side_raw == "bf" || side_raw == "dad" {
        side_raw.as_str()
    } else if strum == "1" {
        "dad"
    } else if strum == "2" {
        "bf"
    } else {
        "all"
    };
    let mut board = state.competitive.get_leaderboard(hash, page1, keys, period, side, "fp");
    if board.get("ok").and_then(Value::as_bool) != Some(true) {
        return (StatusCode::BAD_REQUEST, Json(board)).into_response();
    }
    if let Some(arr) = board.get_mut("scores").and_then(Value::as_array_mut) {
        for s in arr {
            if let Some(obj) = s.as_object_mut() {
                let mu = obj.get("modUrl").and_then(Value::as_str).unwrap_or("").to_string();
                let sub = obj
                    .get("submittedAt")
                    .and_then(Value::as_i64)
                    .and_then(chrono::DateTime::from_timestamp_millis)
                    .map(|dt| dt.to_rfc3339_opts(chrono::SecondsFormat::Millis, true))
                    .unwrap_or_default();
                obj.insert("modURL".into(), json!(mu));
                obj.insert("submitted".into(), json!(sub));
            }
        }
    }
    Json(board).into_response()
}

pub async fn top_players_compat(
    State(state): State<Arc<AppState>>,
    ConnectInfo(addr): ConnectInfo<SocketAddr>,
    headers: HeaderMap,
    Query(q): Query<HashMap<String, String>>,
) -> Response {
    let ip = client_ip(&headers, Some(addr));
    if !state.check_ip_rate(&ip, "compatRead", 60, 60_000) {
        return (StatusCode::TOO_MANY_REQUESTS, Json(json!({ "ok": false, "error": "Too many requests" }))).into_response();
    }
    let page1 = q
        .get("page")
        .and_then(|s| s.parse::<i64>().ok())
        .map(|n| (n + 1).max(1) as usize)
        .unwrap_or(1);
    let cat = q.get("category").map(|s| s.to_lowercase()).unwrap_or_default();
    let category = if cat == "week" || cat == "month" { cat.as_str() } else { "all" };
    Json(state.competitive.get_top_players(page1, category)).into_response()
}

pub async fn score_replay_compat(
    State(state): State<Arc<AppState>>,
    ConnectInfo(addr): ConnectInfo<SocketAddr>,
    headers: HeaderMap,
    Query(q): Query<HashMap<String, String>>,
) -> Response {
    let ip = client_ip(&headers, Some(addr));
    if !state.check_ip_rate(&ip, "compReplay", 20, 60_000) {
        return (StatusCode::TOO_MANY_REQUESTS, Json(json!({ "ok": false, "error": "Too many requests" }))).into_response();
    }
    let sid = q.get("id").map(|s| s.trim()).unwrap_or("");
    match state.competitive.load_replay_json(sid).await {
        Some(rep) => Json(json!({ "ok": true, "replay": rep })).into_response(),
        None => (StatusCode::NOT_FOUND, Json(json!({ "ok": false, "error": "Replay not found" }))).into_response(),
    }
}

pub async fn front(
    State(state): State<Arc<AppState>>,
    ConnectInfo(addr): ConnectInfo<SocketAddr>,
    headers: HeaderMap,
) -> Response {
    let ip = client_ip(&headers, Some(addr));
    if !state.check_ip_rate(&ip, "compatRead", 60, 60_000) {
        return (StatusCode::TOO_MANY_REQUESTS, Json(json!({ "ok": false, "error": "Too many requests" }))).into_response();
    }
    let msgs: Vec<Value> = state.compat.wall_messages.lock().iter().cloned().collect();
    Json(json!({ "ok": true, "messages": msgs, "stats": {} })).into_response()
}

pub async fn sez(
    State(state): State<Arc<AppState>>,
    ConnectInfo(addr): ConnectInfo<SocketAddr>,
    headers: HeaderMap,
    body: Bytes,
) -> Response {
    let ip = client_ip(&headers, Some(addr));
    if !state.check_ip_rate(&ip, "wallPost", 10, 60_000) {
        return (StatusCode::TOO_MANY_REQUESTS, Json(json!({ "ok": false, "error": "Too many requests" }))).into_response();
    }
    let Some(acc) = get_auth_account(&state, &headers) else {
        return (StatusCode::UNAUTHORIZED, Json(json!({ "ok": false, "error": "Authentication required" }))).into_response();
    };
    let now = util::now_ms();
    {
        let cd = state.compat.wall_cooldown.lock();
        if let Some(&prev) = cd.get(&acc.username_lower) {
            if now - prev < WALL_COOLDOWN_MS {
                return (
                    StatusCode::TOO_MANY_REQUESTS,
                    Json(json!({ "ok": false, "error": "Please wait before posting again." })),
                )
                    .into_response();
            }
        }
    }
    let Ok(parsed) = serde_json::from_slice::<Value>(&body) else {
        return (StatusCode::BAD_REQUEST, Json(json!({ "ok": false, "error": "Invalid JSON" }))).into_response();
    };
    let raw_txt = parsed
        .get("message")
        .or_else(|| parsed.get("text"))
        .and_then(Value::as_str)
        .unwrap_or("");
    let text = sanitize_plain_text(raw_txt, WALL_MAX_LEN);
    if text.is_empty() {
        return (StatusCode::BAD_REQUEST, Json(json!({ "ok": false, "error": "Message cannot be empty" }))).into_response();
    }
    {
        let mut cd = state.compat.wall_cooldown.lock();
        cd.insert(acc.username_lower.clone(), now);
        if cd.len() > 500 {
            cd.retain(|_, ts| now - *ts <= WALL_COOLDOWN_MS * 4);
        }
    }
    let entry = json!({ "author": acc.username, "message": text, "createdAt": now });
    let mut wall = state.compat.wall_messages.lock();
    wall.push_front(entry.clone());
    while wall.len() > MAX_WALL_MESSAGES {
        wall.pop_back();
    }
    Json(json!({ "ok": true, "entry": entry })).into_response()
}

pub async fn search_mods(
    State(state): State<Arc<AppState>>,
    ConnectInfo(addr): ConnectInfo<SocketAddr>,
    headers: HeaderMap,
    Query(q): Query<HashMap<String, String>>,
) -> Response {
    let ip = client_ip(&headers, Some(addr));
    if !state.check_ip_rate(&ip, "compatRead", 60, 60_000) {
        return (StatusCode::TOO_MANY_REQUESTS, Json(json!({ "ok": false, "error": "Too many requests" }))).into_response();
    }
    let query = sanitize_plain_text(q.get("q").map(String::as_str).unwrap_or(""), 64).to_lowercase();
    let page = q.get("page").and_then(|s| s.parse::<usize>().ok()).unwrap_or(1).max(1);
    let page_size = 20usize;
    let mut mods: Vec<Value> = state
        .competitive
        .all_mods_snapshot()
        .into_iter()
        .filter_map(|m| {
            let url = sanitize_https_url(m.get("mirrorUrl").and_then(Value::as_str).unwrap_or(""), 300);
            if url.is_empty() {
                return None;
            }
            if !query.is_empty() && !url.to_lowercase().contains(&query) {
                return None;
            }
            let cnt = m.get("hashes").and_then(Value::as_array).map(|a| a.len()).unwrap_or(0);
            let upd = m.get("updatedAt").and_then(Value::as_i64).unwrap_or(0);
            Some(json!({ "mirrorUrl": url, "chartCount": cnt, "updatedAt": upd }))
        })
        .collect();
    mods.sort_by(|a, b| {
        b["chartCount"]
            .as_u64()
            .unwrap_or(0)
            .cmp(&a["chartCount"].as_u64().unwrap_or(0))
            .then_with(|| {
                b["updatedAt"]
                    .as_i64()
                    .unwrap_or(0)
                    .cmp(&a["updatedAt"].as_i64().unwrap_or(0))
            })
    });
    let total = mods.len();
    let start = (page - 1) * page_size;
    let slice = if start < total {
        mods[start..(start + page_size).min(total)].to_vec()
    } else {
        Vec::new()
    };
    Json(json!({ "ok": true, "total": total, "page": page, "mods": slice })).into_response()
}

// ---------------- Hub routes ----------------

pub async fn hub_overview(
    State(state): State<Arc<AppState>>,
    ConnectInfo(addr): ConnectInfo<SocketAddr>,
    headers: HeaderMap,
) -> Response {
    let ip = client_ip(&headers, Some(addr));
    if !state.check_ip_rate(&ip, "hubRead", 80, 60_000) {
        return (StatusCode::TOO_MANY_REQUESTS, Json(json!({ "ok": false, "error": "Too many requests" }))).into_response();
    }
    let (online_players, in_game_count, public_rooms) = state.hub_overview_snapshot();
    let recent: Vec<Value> = state
        .competitive
        .get_recent_scores(15)
        .into_iter()
        .map(|mut s| {
            let uname = s["player"].as_str().unwrap_or("").trim().to_lowercase();
            let a = state.accounts.get_account(&uname);
            s["avatarHash"] = json!(a.as_ref().map(|x| x.avatar_hash.as_str()).unwrap_or(""));
            s["banned"] = json!(a.as_ref().map(|x| x.banned).unwrap_or(false));
            s
        })
        .collect();
    let (total_charts, total_scores) = state.competitive.stats_counts();
    Json(json!({
        "ok": true,
        "onlineCount": online_players.len(),
        "inGameCount": in_game_count,
        "onlinePlayers": online_players.into_iter().take(80).collect::<Vec<_>>(),
        "publicRooms": public_rooms.into_iter().take(20).collect::<Vec<_>>(),
        "recentScores": recent,
        "totalCharts": total_charts,
        "totalScores": total_scores,
    }))
    .into_response()
}

pub async fn hub_player(
    State(state): State<Arc<AppState>>,
    ConnectInfo(addr): ConnectInfo<SocketAddr>,
    headers: HeaderMap,
    Query(q): Query<HashMap<String, String>>,
) -> Response {
    let ip = client_ip(&headers, Some(addr));
    if !state.check_ip_rate(&ip, "hubRead", 80, 60_000) {
        return (StatusCode::TOO_MANY_REQUESTS, Json(json!({ "ok": false, "error": "Too many requests" }))).into_response();
    }
    let target_name = util::sanitize_text(
        q.get("username")
            .map(|s| s.trim_start_matches('@'))
            .unwrap_or(""),
        20,
    );
    let Some(target) = state.accounts.get_account(&target_name) else {
        return (StatusCode::NOT_FOUND, Json(json!({ "ok": false, "error": "Account not found" }))).into_response();
    };
    let (status, room_id, room_name, has_pw, song) =
        state.live_status_for_user(&target.username_lower, true);
    let me_acc = get_auth_account(&state, &headers);
    let is_friend = me_acc
        .as_ref()
        .map(|m| m.friends.contains(&target.username_lower))
        .unwrap_or(false);
    let has_out = me_acc
        .as_ref()
        .map(|m| m.outgoing.iter().any(|r| r.u == target.username_lower))
        .unwrap_or(false);
    let has_in = me_acc
        .as_ref()
        .map(|m| m.incoming.iter().any(|r| r.u == target.username_lower))
        .unwrap_or(false);
    let (global_rank, global_fp, avg_acc, _) =
        state.competitive.get_player_public_rank(&target.username_lower);
    let last_seen_ago_sec = if status == "offline" && target.last_seen_at > 0 {
        ((util::now_ms() - target.last_seen_at) / 1000).max(0)
    } else {
        0
    };
    let page = q.get("page").and_then(|s| s.parse().ok()).unwrap_or(1);
    let sort = q.get("sort").map(String::as_str).unwrap_or("fp");
    let period = q.get("period").map(String::as_str).unwrap_or("all");
    let keys = q.get("keys").and_then(|s| s.parse().ok()).unwrap_or(0);
    let mut sp = state
        .competitive
        .get_player_scores(&target.username_lower, page, sort, period, keys);
    let viewer_is_admin = me_acc
        .as_ref()
        .map(|m| state.is_privileged_account(m))
        .unwrap_or(false);
    let mut profile_val = json!({
            "username": target.username,
            "skin": target.skin,
            "bio": target.bio,
            "avatarHash": target.avatar_hash,
            "createdAt": target.created_at,
            "wins": target.wins,
            "matches": target.matches,
            "status": status,
            "roomId": room_id,
            "roomName": room_name,
            "hasPassword": has_pw,
            "song": song,
            "isFriend": is_friend,
            "hasPendingOut": has_out,
            "hasPendingIn": has_in,
            "globalRank": global_rank,
            "globalFP": global_fp,
            "avgAccuracy": avg_acc,
            "plays": sp["totalPlays"],
            "role": if state.is_privileged_account(&target) { "admin" } else { "" },
            "banned": target.banned,
            "lastSeenAgoSec": last_seen_ago_sec,
        });
    if viewer_is_admin {
        let mut p_actions: Vec<Value> = Vec::new();
        if target.banned {
            p_actions.push(json!({
                "id": "unban_user",
                "label": "Unban",
                "action": "postEndpoint",
                "target": "/api/competitive/admin/unban-user",
                "confirm": format!("Unban @{} and clear linked IP bans?", target.username),
                "payload": { "username": target.username },
            }));
        } else if !state.is_privileged_account(&target) {
            p_actions.push(json!({
                "id": "ban_user",
                "label": "Ban User",
                "action": "postEndpoint",
                "target": "/api/competitive/admin/ban-user",
                "confirm": format!("Ban @{} and revoke active sessions?", target.username),
                "danger": true,
                "payload": { "username": target.username },
            }));
        }
        if !p_actions.is_empty() {
            profile_val["actions"] = json!(p_actions);
        }
        if let Some(arr) = sp.get_mut("scores").and_then(Value::as_array_mut) {
            for sc in arr {
                let sid = sc.get("id").and_then(Value::as_str).unwrap_or("").trim().to_string();
                if !sid.is_empty() {
                    sc["actions"] = json!([{
                        "id": "delete_score",
                        "label": "Del",
                        "action": "postEndpoint",
                        "target": "/api/competitive/admin/delete-score",
                        "confirm": "Delete this score/replay and recalculate player FP?",
                        "danger": true,
                        "payload": { "scoreId": sid },
                    }]);
                }
            }
        }
    }

    Json(json!({
        "ok": true,
        "profile": profile_val,
        "scores": sp["scores"],
        "totalScores": sp["total"],
        "page": sp["page"],
        "pageSize": sp["pageSize"],
    }))
    .into_response()
}

pub async fn hub_charts(
    State(state): State<Arc<AppState>>,
    ConnectInfo(addr): ConnectInfo<SocketAddr>,
    headers: HeaderMap,
    Query(q): Query<HashMap<String, String>>,
) -> Response {
    let ip = client_ip(&headers, Some(addr));
    if !state.check_ip_rate(&ip, "hubRead", 80, 60_000) {
        return (StatusCode::TOO_MANY_REQUESTS, Json(json!({ "ok": false, "error": "Too many requests" }))).into_response();
    }
    let query = q.get("q").map(String::as_str).unwrap_or("");
    let ranked = q.get("ranked").map(String::as_str).unwrap_or("all");
    let keys = q.get("keys").and_then(|s| s.parse().ok()).unwrap_or(0);
    let sort = q.get("sort").map(String::as_str).unwrap_or("plays");
    let page = q.get("page").and_then(|s| s.parse().ok()).unwrap_or(1);
    let mut res = state.competitive.list_charts(query, ranked, keys, sort, page);
    if let Some(arr) = res.get_mut("charts").and_then(Value::as_array_mut) {
        for ch in arr {
            let uname = ch["topPlayer"].as_str().unwrap_or("").trim().to_lowercase();
            let a = state.accounts.get_account(&uname);
            ch["topAvatarHash"] = json!(a.as_ref().map(|x| x.avatar_hash.as_str()).unwrap_or(""));
            ch["topBanned"] = json!(a.as_ref().map(|x| x.banned).unwrap_or(false));
        }
    }
    Json(res).into_response()
}

// ---------------- Competitive routes ----------------

fn check_latest_competitive_client(
    state: &AppState,
    headers: &HeaderMap,
    auth_acc: Option<&Account>,
) -> Result<(), Response> {
    if util::is_admin_account(auth_acc) {
        return Ok(());
    }
    let ver = headers.get("x-uli-version").and_then(|v| v.to_str().ok()).unwrap_or("").trim();
    let commit = headers.get("x-uli-commit").and_then(|v| v.to_str().ok()).unwrap_or("").trim();
    let hash = headers.get("x-uli-hash").and_then(|v| v.to_str().ok()).unwrap_or("").trim();
    let plat = headers.get("x-uli-platform").and_then(|v| v.to_str().ok()).unwrap_or("").trim();
    let sig = headers.get("x-uli-sig").and_then(|v| v.to_str().ok()).unwrap_or("").trim();
    let manifest = state.manifest.read().clone();
    if util::is_latest_competitive_build(&manifest, ver, commit, hash, plat, sig) {
        return Ok(());
    }
    let latest_label = {
        let raw = manifest
            .get("displayVersion")
            .or_else(|| manifest.get("version"))
            .or_else(|| manifest.get("tag"))
            .and_then(Value::as_str)
            .unwrap_or("");
        if raw.is_empty() {
            "latest".to_string()
        } else {
            util::format_version_label(raw)
        }
    };
    Err((
        StatusCode::UPGRADE_REQUIRED,
        Json(json!({
            "ok": false,
            "outdated": true,
            "latestVersion": latest_label,
            "error": format!("Update required ({}) to view leaderboards and earn FP.", latest_label),
        })),
    )
        .into_response())
}

pub async fn comp_chart(
    State(state): State<Arc<AppState>>,
    ConnectInfo(addr): ConnectInfo<SocketAddr>,
    headers: HeaderMap,
    Path(raw_hash): Path<String>,
) -> Response {
    let ip = client_ip(&headers, Some(addr));
    if !state.check_ip_rate(&ip, "compRead", 60, 60_000) {
        return (StatusCode::TOO_MANY_REQUESTS, Json(json!({ "ok": false, "error": "Too many requests" }))).into_response();
    }
    let h = competitive::normalize_sha256(&raw_hash);
    if h.is_empty() {
        return (StatusCode::BAD_REQUEST, Json(json!({ "ok": false, "error": "Invalid chart hash" }))).into_response();
    }
    let Some(chart) = state.competitive.get_chart(&h) else {
        return (StatusCode::NOT_FOUND, Json(json!({ "ok": false, "exists": false }))).into_response();
    };
    let ranked = state.competitive.is_chart_ranked_val(
        Some(&chart),
        chart.get("mirrorUrl").and_then(Value::as_str).unwrap_or(""),
    );
    Json(json!({
        "ok": true,
        "exists": true,
        "ranked": ranked,
        "chart": crate::competitive_store::CompetitiveStore::sanitize_public_chart(&chart),
    }))
    .into_response()
}

pub async fn comp_leaderboard(
    State(state): State<Arc<AppState>>,
    ConnectInfo(addr): ConnectInfo<SocketAddr>,
    headers: HeaderMap,
    Query(q): Query<HashMap<String, String>>,
) -> Response {
    let ip = client_ip(&headers, Some(addr));
    if !state.check_ip_rate(&ip, "compRead", 60, 60_000) {
        return (StatusCode::TOO_MANY_REQUESTS, Json(json!({ "ok": false, "error": "Too many requests" }))).into_response();
    }
    let acc = get_auth_account(&state, &headers);
    if let Err(resp) = check_latest_competitive_client(&state, &headers, acc.as_ref()) {
        return resp;
    }
    let hash = q.get("chartHash").map(String::as_str).unwrap_or("");
    let page = q.get("page").and_then(|s| s.parse().ok()).unwrap_or(1);
    let keys = q.get("keys").and_then(|s| s.parse().ok()).unwrap_or(0);
    let period = q.get("period").map(String::as_str).unwrap_or("all");
    let side = q.get("side").map(String::as_str).unwrap_or("all");
    let sort = q.get("sort").map(String::as_str).unwrap_or("fp");
    let mut board = state.competitive.get_leaderboard(hash, page, keys, period, side, sort);
    let viewer_is_admin = acc
        .as_ref()
        .map(|m| state.is_privileged_account(m))
        .unwrap_or(false);
    if let Some(arr) = board.get_mut("scores").and_then(Value::as_array_mut) {
        for s in arr {
            let uname = s["player"].as_str().unwrap_or("").trim().to_lowercase();
            let a = state.accounts.get_account(&uname);
            s["avatarHash"] = json!(a.as_ref().map(|x| x.avatar_hash.as_str()).unwrap_or(""));
            s["banned"] = json!(a.as_ref().map(|x| x.banned).unwrap_or(false));
            if viewer_is_admin {
                let sid = s.get("id").and_then(Value::as_str).unwrap_or("").trim().to_string();
                if !sid.is_empty() {
                    s["actions"] = json!([{
                        "id": "delete_score",
                        "label": "Del",
                        "action": "postEndpoint",
                        "target": "/api/competitive/admin/delete-score",
                        "confirm": "Delete this score/replay and recalculate player FP?",
                        "danger": true,
                        "payload": { "scoreId": sid },
                    }]);
                }
            }
        }
    }
    let st = if board.get("ok").and_then(Value::as_bool) == Some(true) {
        StatusCode::OK
    } else {
        StatusCode::BAD_REQUEST
    };
    (st, Json(board)).into_response()
}

pub async fn comp_top_players(
    State(state): State<Arc<AppState>>,
    ConnectInfo(addr): ConnectInfo<SocketAddr>,
    headers: HeaderMap,
    Query(q): Query<HashMap<String, String>>,
) -> Response {
    let ip = client_ip(&headers, Some(addr));
    if !state.check_ip_rate(&ip, "compRead", 60, 60_000) {
        return (StatusCode::TOO_MANY_REQUESTS, Json(json!({ "ok": false, "error": "Too many requests" }))).into_response();
    }
    let acc = get_auth_account(&state, &headers);
    if let Err(resp) = check_latest_competitive_client(&state, &headers, acc.as_ref()) {
        return resp;
    }
    let page = q.get("page").and_then(|s| s.parse().ok()).unwrap_or(1);
    let raw_cat = q.get("category").map(String::as_str).unwrap_or("all");
    let cat = if raw_cat == "week" || raw_cat == "month" { raw_cat } else { "all" };
    let mut tp = state.competitive.get_top_players(page, cat);
    if let Some(arr) = tp.get_mut("players").and_then(Value::as_array_mut) {
        for p in arr {
            let uname = p.get("player").or_else(|| p.get("username")).and_then(Value::as_str).unwrap_or("").trim().to_lowercase();
            let a = state.accounts.get_account(&uname);
            p["avatarHash"] = json!(a.as_ref().map(|x| x.avatar_hash.as_str()).unwrap_or(""));
            p["banned"] = json!(a.as_ref().map(|x| x.banned).unwrap_or(false));
        }
    }
    Json(tp).into_response()
}

pub async fn comp_replay(
    State(state): State<Arc<AppState>>,
    ConnectInfo(addr): ConnectInfo<SocketAddr>,
    headers: HeaderMap,
    Path(score_id): Path<String>,
) -> Response {
    let ip = client_ip(&headers, Some(addr));
    if !state.check_ip_rate(&ip, "compReplay", 20, 60_000) {
        return (StatusCode::TOO_MANY_REQUESTS, Json(json!({ "ok": false, "error": "Too many requests" }))).into_response();
    }
    match state.competitive.load_replay_json(&score_id).await {
        Some(rep) => Json(json!({ "ok": true, "replay": rep })).into_response(),
        None => (StatusCode::NOT_FOUND, Json(json!({ "ok": false, "error": "Replay not found" }))).into_response(),
    }
}

pub async fn comp_comments_get(
    State(state): State<Arc<AppState>>,
    ConnectInfo(addr): ConnectInfo<SocketAddr>,
    headers: HeaderMap,
    Query(q): Query<HashMap<String, String>>,
) -> Response {
    let ip = client_ip(&headers, Some(addr));
    if !state.check_ip_rate(&ip, "compRead", 60, 60_000) {
        return (StatusCode::TOO_MANY_REQUESTS, Json(json!({ "ok": false, "error": "Too many requests" }))).into_response();
    }
    let tt = q.get("targetType").map(String::as_str).unwrap_or("chart");
    let tid = q.get("targetId").map(String::as_str).unwrap_or("");
    let page = q.get("page").and_then(|s| s.parse().ok()).unwrap_or(1);
    Json(state.competitive.get_comments(tt, tid, page)).into_response()
}

pub async fn comp_mod_index(
    State(state): State<Arc<AppState>>,
    ConnectInfo(addr): ConnectInfo<SocketAddr>,
    headers: HeaderMap,
    body: Bytes,
) -> Response {
    let ip = client_ip(&headers, Some(addr));
    if !state.check_ip_rate(&ip, "modIndex", 12, 60_000) {
        return (StatusCode::TOO_MANY_REQUESTS, Json(json!({ "ok": false, "error": "Too many requests" }))).into_response();
    }
    let Some(_acc) = get_auth_account(&state, &headers) else {
        return (StatusCode::UNAUTHORIZED, Json(json!({ "ok": false, "error": "Authentication required" }))).into_response();
    };
    let Ok(parsed) = serde_json::from_slice::<Value>(&body) else {
        return (StatusCode::BAD_REQUEST, Json(json!({ "ok": false, "error": "Invalid JSON" }))).into_response();
    };
    let (st, payload) = state.competitive.index_mod_charts(&parsed);
    (StatusCode::from_u16(st).unwrap_or(StatusCode::BAD_REQUEST), Json(payload)).into_response()
}

pub async fn comp_mod_match(
    State(state): State<Arc<AppState>>,
    ConnectInfo(addr): ConnectInfo<SocketAddr>,
    headers: HeaderMap,
    body: Bytes,
) -> Response {
    let ip = client_ip(&headers, Some(addr));
    if !state.check_ip_rate(&ip, "modMatch", 30, 60_000) {
        return (StatusCode::TOO_MANY_REQUESTS, Json(json!({ "ok": false, "error": "Too many requests" }))).into_response();
    }
    let Ok(parsed) = serde_json::from_slice::<Value>(&body) else {
        return (StatusCode::BAD_REQUEST, Json(json!({ "ok": false, "error": "Invalid JSON" }))).into_response();
    };
    Json(state.competitive.match_mod_by_hashes(&parsed)).into_response()
}

pub async fn comp_score_submit(
    State(state): State<Arc<AppState>>,
    ConnectInfo(addr): ConnectInfo<SocketAddr>,
    headers: HeaderMap,
    body: Bytes,
) -> Response {
    let ip = client_ip(&headers, Some(addr));
    if !state.check_ip_rate(&ip, "compSubmit", 10, 60_000) {
        return (StatusCode::TOO_MANY_REQUESTS, Json(json!({ "ok": false, "error": "Too many requests" }))).into_response();
    }
    let acc = get_auth_account(&state, &headers);
    if let Err(resp) = check_latest_competitive_client(&state, &headers, acc.as_ref()) {
        return resp;
    }
    let Some(acc) = acc else {
        return (StatusCode::UNAUTHORIZED, Json(json!({ "ok": false, "error": "Authentication required" }))).into_response();
    };
    if body.len() > 4 * 1024 * 1024 {
        return (StatusCode::PAYLOAD_TOO_LARGE, Json(json!({ "ok": false, "error": "payload_too_large" }))).into_response();
    }
    let Ok(parsed) = serde_json::from_slice::<Value>(&body) else {
        return (StatusCode::BAD_REQUEST, Json(json!({ "ok": false, "error": "invalid_json" }))).into_response();
    };
    let (st, payload) = state.competitive.submit_score(&acc, &parsed).await;
    (StatusCode::from_u16(st).unwrap_or(StatusCode::BAD_REQUEST), Json(payload)).into_response()
}

pub async fn comp_comments_post(
    State(state): State<Arc<AppState>>,
    ConnectInfo(addr): ConnectInfo<SocketAddr>,
    headers: HeaderMap,
    body: Bytes,
) -> Response {
    let ip = client_ip(&headers, Some(addr));
    if !state.check_ip_rate(&ip, "compComment", 10, 60_000) {
        return (StatusCode::TOO_MANY_REQUESTS, Json(json!({ "ok": false, "error": "Too many requests" }))).into_response();
    }
    let Some(acc) = get_auth_account(&state, &headers) else {
        return (StatusCode::UNAUTHORIZED, Json(json!({ "ok": false, "error": "Authentication required" }))).into_response();
    };
    let Ok(parsed) = serde_json::from_slice::<Value>(&body) else {
        return (StatusCode::BAD_REQUEST, Json(json!({ "ok": false, "error": "Invalid JSON" }))).into_response();
    };
    let tt = parsed.get("targetType").and_then(Value::as_str).unwrap_or("");
    let tid = parsed.get("targetId").and_then(Value::as_str).unwrap_or("");
    let txt = parsed.get("text").and_then(Value::as_str).unwrap_or("");
    let at = parsed.get("at").and_then(Value::as_f64).unwrap_or(0.0);
    let (st, payload) = state.competitive.add_comment(&acc, tt, tid, txt, at);
    (StatusCode::from_u16(st).unwrap_or(StatusCode::BAD_REQUEST), Json(payload)).into_response()
}

pub async fn comp_comments_delete(
    State(state): State<Arc<AppState>>,
    ConnectInfo(addr): ConnectInfo<SocketAddr>,
    headers: HeaderMap,
    body: Bytes,
) -> Response {
    let ip = client_ip(&headers, Some(addr));
    if !state.check_ip_rate(&ip, "compDelComment", 15, 60_000) {
        return (StatusCode::TOO_MANY_REQUESTS, Json(json!({ "ok": false, "error": "Too many requests" }))).into_response();
    }
    let Some(acc) = get_auth_account(&state, &headers) else {
        return (StatusCode::UNAUTHORIZED, Json(json!({ "ok": false, "error": "Authentication required" }))).into_response();
    };
    let Ok(parsed) = serde_json::from_slice::<Value>(&body) else {
        return (StatusCode::BAD_REQUEST, Json(json!({ "ok": false, "error": "Invalid JSON" }))).into_response();
    };
    let cid = parsed.get("commentId").and_then(Value::as_str).unwrap_or("");
    let (st, payload) = state
        .competitive
        .delete_comment(&acc, state.is_privileged_account(&acc), cid);
    (StatusCode::from_u16(st).unwrap_or(StatusCode::BAD_REQUEST), Json(payload)).into_response()
}

pub async fn comp_report(
    State(state): State<Arc<AppState>>,
    ConnectInfo(addr): ConnectInfo<SocketAddr>,
    headers: HeaderMap,
    body: Bytes,
) -> Response {
    let ip = client_ip(&headers, Some(addr));
    if !state.check_ip_rate(&ip, "compReport", 5, 600_000) {
        return (StatusCode::TOO_MANY_REQUESTS, Json(json!({ "ok": false, "error": "Too many requests" }))).into_response();
    }
    let Some(acc) = get_auth_account(&state, &headers) else {
        return (StatusCode::UNAUTHORIZED, Json(json!({ "ok": false, "error": "Authentication required" }))).into_response();
    };
    let Ok(parsed) = serde_json::from_slice::<Value>(&body) else {
        return (StatusCode::BAD_REQUEST, Json(json!({ "ok": false, "error": "Invalid JSON" }))).into_response();
    };
    let tt = parsed.get("targetType").and_then(Value::as_str).unwrap_or("");
    let tid = parsed.get("targetId").and_then(Value::as_str).unwrap_or("");
    let reason = parsed.get("reason").and_then(Value::as_str).unwrap_or("");
    let (st, payload) = state.competitive.add_report(&acc, tt, tid, reason);
    (StatusCode::from_u16(st).unwrap_or(StatusCode::BAD_REQUEST), Json(payload)).into_response()
}

pub async fn comp_admin_reports(State(state): State<Arc<AppState>>, headers: HeaderMap) -> Response {
    let Some(acc) = get_auth_account(&state, &headers) else {
        return (StatusCode::FORBIDDEN, Json(json!({ "ok": false, "error": "Admin access required" }))).into_response();
    };
    if !state.is_privileged_account(&acc) {
        return (StatusCode::FORBIDDEN, Json(json!({ "ok": false, "error": "Admin access required" }))).into_response();
    }
    Json(json!({ "ok": true, "reports": state.competitive.all_reports_snapshot() })).into_response()
}

pub async fn comp_admin_chart_rank(
    State(state): State<Arc<AppState>>,
    headers: HeaderMap,
    body: Bytes,
) -> Response {
    let Some(acc) = get_auth_account(&state, &headers) else {
        return (StatusCode::FORBIDDEN, Json(json!({ "ok": false, "error": "Admin access required" }))).into_response();
    };
    if !state.is_privileged_account(&acc) {
        return (StatusCode::FORBIDDEN, Json(json!({ "ok": false, "error": "Admin access required" }))).into_response();
    }
    let Ok(parsed) = serde_json::from_slice::<Value>(&body) else {
        return (StatusCode::BAD_REQUEST, Json(json!({ "ok": false, "error": "Invalid JSON" }))).into_response();
    };
    let (st, payload) = state.competitive.set_chart_rank_admin(
        parsed.get("chartHash").and_then(Value::as_str).unwrap_or(""),
        parsed.get("mode").and_then(Value::as_str).unwrap_or(""),
    );
    (StatusCode::from_u16(st).unwrap_or(StatusCode::BAD_REQUEST), Json(payload)).into_response()
}

pub async fn comp_admin_update_score(
    State(state): State<Arc<AppState>>,
    headers: HeaderMap,
    body: Bytes,
) -> Response {
    let Some(acc) = get_auth_account(&state, &headers) else {
        return (StatusCode::FORBIDDEN, Json(json!({ "ok": false, "error": "Admin access required" }))).into_response();
    };
    if !state.is_privileged_account(&acc) {
        return (StatusCode::FORBIDDEN, Json(json!({ "ok": false, "error": "Admin access required" }))).into_response();
    }
    let Ok(parsed) = serde_json::from_slice::<Value>(&body) else {
        return (StatusCode::BAD_REQUEST, Json(json!({ "ok": false, "error": "Invalid JSON" }))).into_response();
    };
    let (st, payload) = state.competitive.update_score_admin(
        parsed.get("scoreId").and_then(Value::as_str).unwrap_or(""),
        &parsed,
    );
    (StatusCode::from_u16(st).unwrap_or(StatusCode::BAD_REQUEST), Json(payload)).into_response()
}

pub async fn comp_admin_delete_score(
    State(state): State<Arc<AppState>>,
    headers: HeaderMap,
    body: Bytes,
) -> Response {
    let Some(acc) = get_auth_account(&state, &headers) else {
        return (StatusCode::FORBIDDEN, Json(json!({ "ok": false, "error": "Admin access required" }))).into_response();
    };
    if !state.is_privileged_account(&acc) {
        return (StatusCode::FORBIDDEN, Json(json!({ "ok": false, "error": "Admin access required" }))).into_response();
    }
    let Ok(parsed) = serde_json::from_slice::<Value>(&body) else {
        return (StatusCode::BAD_REQUEST, Json(json!({ "ok": false, "error": "Invalid JSON" }))).into_response();
    };
    let (st, payload) = state
        .competitive
        .delete_score_admin(parsed.get("scoreId").and_then(Value::as_str).unwrap_or(""));
    (StatusCode::from_u16(st).unwrap_or(StatusCode::BAD_REQUEST), Json(payload)).into_response()
}

pub async fn comp_admin_resolve_report(
    State(state): State<Arc<AppState>>,
    headers: HeaderMap,
    body: Bytes,
) -> Response {
    let Some(acc) = get_auth_account(&state, &headers) else {
        return (StatusCode::FORBIDDEN, Json(json!({ "ok": false, "error": "Admin access required" }))).into_response();
    };
    if !state.is_privileged_account(&acc) {
        return (StatusCode::FORBIDDEN, Json(json!({ "ok": false, "error": "Admin access required" }))).into_response();
    }
    let Ok(parsed) = serde_json::from_slice::<Value>(&body) else {
        return (StatusCode::BAD_REQUEST, Json(json!({ "ok": false, "error": "Invalid JSON" }))).into_response();
    };
    let (st, payload) = state.competitive.resolve_report_admin(
        &acc.username,
        parsed.get("reportId").and_then(Value::as_str).unwrap_or(""),
        parsed.get("status").and_then(Value::as_str).unwrap_or("resolved"),
    );
    (StatusCode::from_u16(st).unwrap_or(StatusCode::BAD_REQUEST), Json(payload)).into_response()
}

pub async fn comp_admin_ban_user(
    State(state): State<Arc<AppState>>,
    headers: HeaderMap,
    body: Bytes,
) -> Response {
    let Some(acc) = get_auth_account(&state, &headers) else {
        return (StatusCode::FORBIDDEN, Json(json!({ "ok": false, "error": "Admin access required" }))).into_response();
    };
    if !state.is_privileged_account(&acc) {
        return (StatusCode::FORBIDDEN, Json(json!({ "ok": false, "error": "Admin access required" }))).into_response();
    }
    let Ok(parsed) = serde_json::from_slice::<Value>(&body) else {
        return (StatusCode::BAD_REQUEST, Json(json!({ "ok": false, "error": "Invalid JSON" }))).into_response();
    };
    let username = parsed
        .get("username")
        .and_then(Value::as_str)
        .unwrap_or("")
        .trim();
    if username.is_empty() {
        return (StatusCode::BAD_REQUEST, Json(json!({ "ok": false, "error": "Missing username" }))).into_response();
    }
    let reason = parsed
        .get("reason")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or("Rule violation");
    let live_ips: Vec<String> = state
        .get_online_clients_for_user(&username.to_lowercase())
        .into_iter()
        .map(|c| c.ip.clone())
        .filter(|ip| !ip.is_empty())
        .collect();
    match state
        .accounts
        .ban_account(username, reason, &acc.username, &live_ips, &[])
    {
        Ok((target, hashes)) => {
            state.kick_banned_account_sockets(&target.username_lower, &target.ban_reason, &hashes);
            Json(json!({ "ok": true, "message": format!("Banned @{}.", target.username) })).into_response()
        }
        Err(err) => (StatusCode::BAD_REQUEST, Json(json!({ "ok": false, "error": err }))).into_response(),
    }
}

pub async fn comp_admin_unban_user(
    State(state): State<Arc<AppState>>,
    headers: HeaderMap,
    body: Bytes,
) -> Response {
    let Some(acc) = get_auth_account(&state, &headers) else {
        return (StatusCode::FORBIDDEN, Json(json!({ "ok": false, "error": "Admin access required" }))).into_response();
    };
    if !state.is_privileged_account(&acc) {
        return (StatusCode::FORBIDDEN, Json(json!({ "ok": false, "error": "Admin access required" }))).into_response();
    }
    let Ok(parsed) = serde_json::from_slice::<Value>(&body) else {
        return (StatusCode::BAD_REQUEST, Json(json!({ "ok": false, "error": "Invalid JSON" }))).into_response();
    };
    let username = parsed
        .get("username")
        .and_then(Value::as_str)
        .unwrap_or("")
        .trim();
    if username.is_empty() {
        return (StatusCode::BAD_REQUEST, Json(json!({ "ok": false, "error": "Missing username" }))).into_response();
    }
    match state.accounts.unban_account(username) {
        Ok((target, _)) => {
            Json(json!({ "ok": true, "message": format!("Unbanned @{}.", target.username) })).into_response()
        }
        Err(err) => (StatusCode::BAD_REQUEST, Json(json!({ "ok": false, "error": err }))).into_response(),
    }
}

// ---------------- Moderation / Reports / Emergency Drop routes ----------------

pub async fn avatar_pending_http(
    State(state): State<Arc<AppState>>,
    Path(raw_user): Path<String>,
    headers: HeaderMap,
    Query(q): Query<HashMap<String, String>>,
) -> Response {
    let user = raw_user.trim().trim_start_matches('@').to_lowercase();
    let tok = q
        .get("token")
        .map(String::as_str)
        .or_else(|| headers.get("x-uli-token").and_then(|v| v.to_str().ok()))
        .unwrap_or("")
        .trim();
    let viewer = if tok.is_empty() { None } else { state.accounts.verify_token(tok) };
    let allowed = viewer
        .as_ref()
        .map(|a| a.username_lower == user || state.is_privileged_account(a))
        .unwrap_or(false);
    if !allowed {
        return (StatusCode::FORBIDDEN, "forbidden").into_response();
    }
    let Some(target) = state.accounts.get_account(&user) else {
        return (StatusCode::NOT_FOUND, "not_found").into_response();
    };
    if target.avatar_pending_hash.is_empty() {
        return (StatusCode::NOT_FOUND, "not_found").into_response();
    }
    let Some(blob) = state
        .accounts
        .load_avatar_blob_async("pend", &target.username_lower)
        .await
    else {
        return (StatusCode::NOT_FOUND, "not_found").into_response();
    };
    let mut resp = Response::new(Body::from(blob.bytes));
    *resp.status_mut() = StatusCode::OK;
    resp.headers_mut().insert(
        header::CONTENT_TYPE,
        HeaderValue::from_str(&blob.mime).unwrap_or(HeaderValue::from_static("image/jpeg")),
    );
    resp.headers_mut()
        .insert(header::CACHE_CONTROL, HeaderValue::from_static("private, no-store"));
    resp.headers_mut()
        .insert("x-content-type-options", HeaderValue::from_static("nosniff"));
    resp
}

pub async fn report_evidence_http(
    State(state): State<Arc<AppState>>,
    Path(rep_id): Path<String>,
    headers: HeaderMap,
    Query(q): Query<HashMap<String, String>>,
) -> Response {
    let tok = q
        .get("token")
        .map(String::as_str)
        .or_else(|| headers.get("x-uli-token").and_then(|v| v.to_str().ok()))
        .unwrap_or("")
        .trim();
    let viewer = if tok.is_empty() { None } else { state.accounts.verify_token(tok) };
    if !viewer.as_ref().map(|a| state.is_privileged_account(a)).unwrap_or(false) {
        return (StatusCode::FORBIDDEN, "forbidden").into_response();
    }
    let Some(rep) = state
        .accounts
        .get_user_reports(250)
        .into_iter()
        .find(|r| r.get("id").and_then(Value::as_str) == Some(rep_id.trim()))
    else {
        return (StatusCode::NOT_FOUND, "not_found").into_response();
    };
    let evh = rep.get("skinEvidenceHash").and_then(Value::as_str).unwrap_or("");
    if evh.is_empty() {
        return (StatusCode::NOT_FOUND, "not_found").into_response();
    }
    let Some(blob) = state.accounts.load_report_evidence(evh) else {
        return (StatusCode::NOT_FOUND, "not_found").into_response();
    };
    let mut resp = Response::new(Body::from(blob.bytes));
    *resp.status_mut() = StatusCode::OK;
    resp.headers_mut().insert(
        header::CONTENT_TYPE,
        HeaderValue::from_str(&blob.mime).unwrap_or(HeaderValue::from_static("image/jpeg")),
    );
    resp.headers_mut()
        .insert(header::CACHE_CONTROL, HeaderValue::from_static("private, max-age=3600"));
    resp.headers_mut()
        .insert("x-content-type-options", HeaderValue::from_static("nosniff"));
    resp
}

pub async fn auto_report(
    State(state): State<Arc<AppState>>,
    ConnectInfo(addr): ConnectInfo<SocketAddr>,
    headers: HeaderMap,
    body: Bytes,
) -> Response {
    let ip = client_ip(&headers, Some(addr));
    if !state.check_ip_rate(&ip, "engAutoRepHttp", 16, 86_400_000) {
        return (StatusCode::TOO_MANY_REQUESTS, Json(json!({ "ok": false, "error": "Rate limit exceeded." }))).into_response();
    }
    if body.len() > 16384 {
        return (StatusCode::PAYLOAD_TOO_LARGE, Json(json!({ "ok": false, "error": "Payload too large." }))).into_response();
    }
    let Ok(parsed) = serde_json::from_slice::<Value>(&body) else {
        return (StatusCode::BAD_REQUEST, Json(json!({ "ok": false, "error": "Invalid JSON." }))).into_response();
    };
    let version = util::sanitize_text(parsed.get("version").and_then(Value::as_str).unwrap_or("unknown"), 40);
    let platform = util::sanitize_text(parsed.get("platform").and_then(Value::as_str).unwrap_or("unknown"), 64);
    let kind = util::sanitize_text(parsed.get("kind").and_then(Value::as_str).unwrap_or("auto_engine"), 28);
    let comment = util::sanitize_text(parsed.get("comment").and_then(Value::as_str).unwrap_or(""), 300);
    let crash_log: String = parsed
        .get("crashLog")
        .and_then(Value::as_str)
        .unwrap_or("")
        .chars()
        .take(5000)
        .collect::<String>()
        .trim()
        .to_string();
    if crash_log.chars().count() < 4 && comment.chars().count() < 4 {
        return (StatusCode::BAD_REQUEST, Json(json!({ "ok": false, "error": "Empty report." }))).into_response();
    }
    let sig_src = format!("{}|auto|{}|{}", ip, kind, comment.chars().take(140).collect::<String>());
    let sig = util::sha256_hex(&sig_src)[..16].to_string();
    let now_ms = util::now_ms();
    {
        let mut dupes = state.bug_report_dupes.lock();
        if let Some(&prev) = dupes.get(&sig) {
            if now_ms - prev < 3_600_000 {
                return Json(json!({ "ok": true, "deduplicated": true })).into_response();
            }
        }
        if dupes.len() > 500 {
            dupes.clear();
        }
        dupes.insert(sig, now_ms);
    }
    let report = json!({
        "id": format!("auto_{}", util::make_id(8)),
        "ts": util::now_iso(),
        "reporter": util::sanitize_text(parsed.get("reporter").and_then(Value::as_str).unwrap_or("Anonymous"), 28),
        "kind": kind,
        "version": version,
        "platform": platform,
        "comment": comment,
        "crashLog": crash_log,
    });
    let rid = report["id"].as_str().unwrap_or("").to_string();
    state.bug_reports.lock().insert(0, report.clone());
    state.bug_reports.lock().truncate(100);
    state.accounts.add_bug_report(report);
    Json(json!({ "ok": true, "id": rid })).into_response()
}

pub async fn bug_reports_list(
    State(state): State<Arc<AppState>>,
    headers: HeaderMap,
    axum::extract::RawQuery(raw_q): axum::extract::RawQuery,
) -> Response {
    let key = admin_nsfw::get_configured_key();
    if key.is_empty()
        || !admin_nsfw::verify_key_from_request(&headers, raw_q.as_deref().unwrap_or(""), &key)
    {
        return (StatusCode::FORBIDDEN, Json(json!({ "ok": false, "error": "Forbidden" }))).into_response();
    }
    let persisted = state.accounts.get_bug_reports(100);
    let list = if !persisted.is_empty() {
        persisted
    } else {
        state.bug_reports.lock().iter().take(100).cloned().collect()
    };
    Json(json!({ "ok": true, "count": list.len(), "reports": list })).into_response()
}

fn prune_drops(state: &AppState) {
    let now = util::now_ms();
    let mut drops = state.compat.drops.lock();
    let mut total = 0usize;
    drops.retain(|(_, m)| {
        if m.expires_at <= now || !m.file.exists() {
            let _ = fs::remove_file(&m.file);
            false
        } else {
            total += m.size;
            true
        }
    });
    while total > EMERGENCY_DROP_TOTAL_CAP && !drops.is_empty() {
        if let Some((_, old)) = drops.pop_front() {
            let _ = fs::remove_file(&old.file);
            total = total.saturating_sub(old.size);
        }
    }
}

pub async fn drop_upload(
    State(state): State<Arc<AppState>>,
    ConnectInfo(addr): ConnectInfo<SocketAddr>,
    headers: HeaderMap,
    body: Bytes,
) -> Response {
    if std::env::var("ENABLE_EMERGENCY_DROP").as_deref() != Ok("1") {
        return (StatusCode::NOT_FOUND, "disabled").into_response();
    }
    let ip = client_ip(&headers, Some(addr));
    if !state.check_ip_rate(&ip, "emDrop", 24, 600_000) {
        return (StatusCode::TOO_MANY_REQUESTS, "rate_limited").into_response();
    }
    if body.len() > EMERGENCY_DROP_MAX_BYTES {
        return (StatusCode::PAYLOAD_TOO_LARGE, "too_large").into_response();
    }
    let mut payload: &[u8] = &body;
    let ct = headers
        .get(header::CONTENT_TYPE)
        .and_then(|v| v.to_str().ok())
        .unwrap_or("");
    if let Some(boundary) = extract_multipart_boundary(ct) {
        let Some(hdr_end) = find_bytes(payload, b"\r\n\r\n") else {
            return (StatusCode::BAD_REQUEST, "bad_multipart").into_response();
        };
        let body_start = hdr_end + 4;
        let marker = format!("\r\n--{}", boundary);
        let Some(rel_end) = rfind_bytes(&payload[body_start..], marker.as_bytes()) else {
            return (StatusCode::BAD_REQUEST, "empty_part").into_response();
        };
        payload = &payload[body_start..body_start + rel_end];
    }
    if payload.is_empty() || payload.len() > 16 * 1024 * 1024 {
        return (StatusCode::BAD_REQUEST, "invalid_size").into_response();
    }
    prune_drops(&state);
    let dir = std::env::temp_dir().join("uli-emergency-drops");
    let _ = fs::create_dir_all(&dir);
    let id = util::random_hex(12);
    let file = dir.join(format!("{}.upak", id));
    if fs::write(&file, payload).is_err() {
        return (StatusCode::INTERNAL_SERVER_ERROR, "write_failed").into_response();
    }
    state.compat.drops.lock().push_back((
        id.clone(),
        DropMeta {
            file,
            size: payload.len(),
            expires_at: util::now_ms() + EMERGENCY_DROP_TTL_MS,
        },
    ));
    let host = std::env::var("EMERGENCY_DROP_HOST")
        .ok()
        .filter(|s| !s.trim().is_empty())
        .or_else(|| headers.get(header::HOST).and_then(|v| v.to_str().ok()).map(String::from))
        .unwrap_or_else(|| "localhost:2567".into());
    let host = util::sanitize_text(&host, 96);
    (StatusCode::OK, format!("https://{}/api/drop/{}\n", host, id)).into_response()
}

pub async fn drop_download(
    State(state): State<Arc<AppState>>,
    Path(id): Path<String>,
) -> Response {
    if std::env::var("ENABLE_EMERGENCY_DROP").as_deref() != Ok("1") {
        return (StatusCode::NOT_FOUND, "disabled").into_response();
    }
    let clean = id.trim();
    if clean.len() != 24 || !clean.chars().all(|c| c.is_ascii_hexdigit() && !c.is_ascii_uppercase()) {
        return (StatusCode::NOT_FOUND, Json(json!({ "ok": false, "error": "not_found" }))).into_response();
    }
    prune_drops(&state);
    let file = {
        let drops = state.compat.drops.lock();
        drops
            .iter()
            .find(|(k, _)| k == clean)
            .map(|(_, m)| m.file.clone())
    };
    let Some(path) = file else {
        return (StatusCode::NOT_FOUND, Json(json!({ "ok": false, "error": "expired" }))).into_response();
    };
    let Ok(bytes) = fs::read(&path) else {
        return (StatusCode::NOT_FOUND, Json(json!({ "ok": false, "error": "expired" }))).into_response();
    };
    let mut resp = Response::new(Body::from(bytes));
    *resp.status_mut() = StatusCode::OK;
    resp.headers_mut().insert(
        header::CONTENT_TYPE,
        HeaderValue::from_static("application/octet-stream"),
    );
    resp.headers_mut()
        .insert(header::CACHE_CONTROL, HeaderValue::from_static("no-store"));
    resp
}

fn extract_multipart_boundary(ct: &str) -> Option<String> {
    let re = regex::Regex::new(r#"(?i)boundary=(?:"([^"]+)"|([^;\s]+))"#).ok()?;
    let caps = re.captures(ct)?;
    caps.get(1)
        .or_else(|| caps.get(2))
        .map(|m| m.as_str().to_string())
}

fn find_bytes(hay: &[u8], needle: &[u8]) -> Option<usize> {
    hay.windows(needle.len()).position(|w| w == needle)
}

fn rfind_bytes(hay: &[u8], needle: &[u8]) -> Option<usize> {
    hay.windows(needle.len()).rposition(|w| w == needle)
}
