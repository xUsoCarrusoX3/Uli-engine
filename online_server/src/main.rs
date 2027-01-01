#![recursion_limit = "512"]

mod accounts;
mod admin_nsfw;
mod compat_hub;
mod competitive;
mod competitive_store;
mod config;
mod github_sync;
mod handlers;
mod model;
mod state;
mod util;
mod wt_edge;

use accounts::AccountStore;
use axum::{
    body::{Body, Bytes},
    extract::{
        ws::{CloseFrame, Message, WebSocket, WebSocketUpgrade},
        ConnectInfo, DefaultBodyLimit, FromRequestParts, Request, State,
    },
    http::{
        header::{CACHE_CONTROL, CONTENT_TYPE},
        HeaderMap, HeaderValue, StatusCode,
    },
    response::{IntoResponse, Response},
    routing::{get, post},
    Json, Router,
};
use competitive_store::CompetitiveStore;
use futures_util::{SinkExt, StreamExt};
use github_sync::GithubSync;
use model::{Client, OutMessage};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use state::{AppState, HELLO_TIMEOUT_MS};
use std::collections::VecDeque;
use std::net::SocketAddr;
use std::sync::atomic::Ordering;
use std::sync::Arc;
use std::time::{Duration, Instant};
use tokio::net::TcpListener;
use tower_http::cors::{Any, CorsLayer};

const MAX_GLOBAL_CLIENTS: usize = 1200;
const MAX_CONNS_PER_IP: usize = 6;
const MAX_NEW_CONNS_PER_IP_60S: usize = 18;
const MAX_IDLE_GUESTS_PER_IP: usize = 6;
const SOFT_GLOBAL_GUEST_SHED: usize = 400;
const MANIFEST_REFRESH_MS: u64 = 45 * 1000;
const MAX_BINARY_CHUNK_BYTES: usize = 524288;

#[tokio::main]
async fn main() {
    tracing_subscriber::fmt()
        .with_env_filter(
            tracing_subscriber::EnvFilter::try_from_default_env()
                .unwrap_or_else(|_| "uli_online_server=info,tower_http=warn".into()),
        )
        .init();

    let cfg = config::ServerConfig::load();
    if let Some(p) = cfg.config_path.as_deref() {
        tracing::info!("[config] loaded {p}");
    }
    let data_dir = cfg.data_dir.clone();
    let github = GithubSync::from_env();
    let accounts = AccountStore::init(&data_dir, github.clone());
    let _ = accounts.hydrate_from_github().await;
    let _saver = accounts.clone().spawn_saver();
    let competitive = CompetitiveStore::init(&data_dir, github.clone()).await;

    let wt_cfg = wt_edge::WtConfig::from_server_config(&cfg);
    let manifest = load_local_manifest();
    let state = Arc::new(AppState::new(
        accounts.clone(),
        competitive.clone(),
        github.clone(),
        wt_cfg,
        manifest,
    ));

    let (wt_active, cert_hash) = wt_edge::spawn_with_state(&cfg, state.clone()).await;
    {
        let mut guard = state.wt_cfg.write();
        guard.active = wt_active;
        if let Some(ch) = cert_hash {
            guard.cert_sha256 = Some(ch);
        }
        if !wt_active {
            guard.mode = config::WtMode::Off;
        }
    }

    spawn_background_tasks(state.clone());

    let app = Router::new()
        .route("/", get(root))
        .route("/health", get(health_route))
        .route("/rooms", get(rooms_http))
        .route("/api/avatar/{user}", get(avatar_http))
        .route("/api/avatar-pending/{user}", get(compat_hub::avatar_pending_http))
        .route("/api/report-evidence/{id}", get(compat_hub::report_evidence_http))
        .route("/api/suggestions/active", get(suggestions_active))
        .route("/api/suggestions/reply", post(suggestions_reply))
        .route("/api/bug-report", post(bug_report))
        .route("/api/auto-report", post(compat_hub::auto_report))
        .route("/api/bug-reports", get(compat_hub::bug_reports_list))
        .route(
            "/api/drop",
            post(compat_hub::drop_upload).layer(DefaultBodyLimit::max(17 * 1024 * 1024)),
        )
        .route("/api/drop/{id}", get(compat_hub::drop_download))
        // Compat routes
        .route("/api/server/info", get(compat_hub::server_info))
        .route("/api/server-info", get(compat_hub::server_info))
        .route("/api/user/info", get(compat_hub::user_info))
        .route("/api/account/profile-hue", post(compat_hub::account_profile_hue))
        .route("/api/top/song", get(compat_hub::top_song))
        .route("/api/top/players", get(compat_hub::top_players_compat))
        .route("/api/score/replay", get(compat_hub::score_replay_compat))
        .route("/api/front", get(compat_hub::front))
        .route("/api/sez", post(compat_hub::sez))
        .route("/api/search/mods", get(compat_hub::search_mods))
        // Hub routes
        .route("/api/hub/overview", get(compat_hub::hub_overview))
        .route("/api/hub/player", get(compat_hub::hub_player))
        .route("/api/hub/charts", get(compat_hub::hub_charts))
        // Competitive routes
        .route("/api/competitive/chart/{hash}", get(compat_hub::comp_chart))
        .route("/api/competitive/leaderboard", get(compat_hub::comp_leaderboard))
        .route("/api/competitive/top-players", get(compat_hub::comp_top_players))
        .route("/api/competitive/replay/{score_id}", get(compat_hub::comp_replay))
        .route(
            "/api/competitive/comments",
            get(compat_hub::comp_comments_get).post(compat_hub::comp_comments_post),
        )
        .route(
            "/api/competitive/comments/delete",
            post(compat_hub::comp_comments_delete),
        )
        .route("/api/competitive/mod-index", post(compat_hub::comp_mod_index))
        .route("/api/competitive/mod-match", post(compat_hub::comp_mod_match))
        .route(
            "/api/competitive/score/submit",
            post(compat_hub::comp_score_submit).layer(DefaultBodyLimit::max(4 * 1024 * 1024)),
        )
        .route("/api/competitive/report", post(compat_hub::comp_report))
        .route(
            "/api/competitive/admin/reports",
            get(compat_hub::comp_admin_reports),
        )
        .route(
            "/api/competitive/admin/chart-rank",
            post(compat_hub::comp_admin_chart_rank),
        )
        .route(
            "/api/competitive/admin/update-score",
            post(compat_hub::comp_admin_update_score),
        )
        .route(
            "/api/competitive/admin/delete-score",
            post(compat_hub::comp_admin_delete_score),
        )
        .route(
            "/api/competitive/admin/resolve-report",
            post(compat_hub::comp_admin_resolve_report),
        )
        .route(
            "/api/competitive/admin/ban-user",
            post(compat_hub::comp_admin_ban_user),
        )
        .route(
            "/api/competitive/admin/unban-user",
            post(compat_hub::comp_admin_unban_user),
        )
        // Admin panel (ADMIN_PANEL_PATH, default /admin)
        .fallback(admin_nsfw::handle_admin_fallback)
        .layer(
            CorsLayer::new()
                .allow_origin(Any)
                .allow_methods(Any)
                .allow_headers(Any),
        )
        .layer(DefaultBodyLimit::max(128 * 1024))
        .with_state(state.clone());

    let accounts_shutdown = accounts.clone();
    let comp_shutdown = competitive.clone();
    let result = if cfg.ws_enabled {
        let listener = TcpListener::bind((cfg.ws_bind.as_str(), cfg.ws_port))
            .await
            .expect("failed to bind port");
        tracing::info!(
            "[Ulisegas Online Server (Rust)] Listening on ws://{}:{} (protocol v{}, maxPlayers={}, github={}, wt={})",
            cfg.ws_bind,
            cfg.ws_port,
            util::PROTOCOL_VERSION,
            util::MAX_ROOM_PLAYERS,
            github.label(),
            state.wt_cfg.read().mode.as_str()
        );
        axum::serve(
            listener,
            app.into_make_service_with_connect_info::<SocketAddr>(),
        )
        .with_graceful_shutdown(shutdown_signal())
        .await
    } else {
        tracing::info!(
            "[Ulisegas Online Server (Rust)] WebSocket disabled; running WebTransport-only (mode={}, github={})",
            state.wt_cfg.read().mode.as_str(),
            github.label()
        );
        shutdown_signal().await;
        Ok(())
    };

    tracing::info!("[Ulisegas Online Server] Shutting down, flushing backups...");
    let flush = tokio::task::spawn_blocking(move || {
        accounts_shutdown.save_now();
        comp_shutdown.save_local_now();
    });
    let _ = tokio::time::timeout(Duration::from_secs(8), flush).await;
    if let Err(e) = result {
        tracing::error!("server error: {e}");
    }
}

async fn shutdown_signal() {
    let ctrl_c = async {
        let _ = tokio::signal::ctrl_c().await;
    };
    #[cfg(unix)]
    let terminate = async {
        if let Ok(mut sig) =
            tokio::signal::unix::signal(tokio::signal::unix::SignalKind::terminate())
        {
            sig.recv().await;
        }
    };
    #[cfg(not(unix))]
    let terminate = std::future::pending::<()>();
    tokio::select! {
        _ = ctrl_c => {},
        _ = terminate => {},
    }
}

fn load_local_manifest() -> Value {
    if let Ok(path) = std::env::var("VERSION_JSON") {
        if let Ok(raw) = std::fs::read_to_string(path) {
            if let Ok(v) = serde_json::from_str::<Value>(&raw) {
                if v.is_object() {
                    return v;
                }
            }
        }
    }
    for p in ["version.json", "../version.json", "online_server/version.json"] {
        if let Ok(raw) = std::fs::read_to_string(p) {
            if let Ok(v) = serde_json::from_str::<Value>(&raw) {
                if v.is_object() {
                    return v;
                }
            }
        }
    }
    json!({})
}

fn spawn_background_tasks(state: Arc<AppState>) {
    let st = state.clone();
    tokio::spawn(async move {
        let mut tick = tokio::time::interval(Duration::from_secs(30));
        loop {
            tick.tick().await;
            st.reap_transfers();
            st.broadcast_server_stats();
            st.bug_report_dupes
                .lock()
                .retain(|_, ts| util::now_ms().saturating_sub(*ts) < 3_600_000);
            st.bug_report_ip_hits.lock().retain(|_, list| {
                let now = Instant::now();
                while let Some(t) = list.front() {
                    if now.duration_since(*t) > Duration::from_secs(86_400) {
                        list.pop_front();
                    } else {
                        break;
                    }
                }
                !list.is_empty()
            });
        }
    });

    let st = state;
    tokio::spawn(async move {
        let client = match reqwest::Client::builder()
            .timeout(Duration::from_secs(8))
            .user_agent("uli-online-server-rust")
            .build()
        {
            Ok(c) => c,
            Err(_) => return,
        };
        let urls = [
            "https://raw.githubusercontent.com/xUsoCarrusoX3/Uli-engine/main/version.json",
            "https://github.com/xUsoCarrusoX3/Uli-engine/releases/latest/download/version.json",
        ];
        loop {
            for url in &urls {
                let Ok(resp) = client.get(*url).send().await else {
                    continue;
                };
                if !resp.status().is_success() {
                    continue;
                }
                if let Ok(v) = resp.json::<Value>().await {
                    if v.is_object() {
                        st.update_manifest(v);
                        break;
                    }
                }
            }
            tokio::time::sleep(Duration::from_millis(MANIFEST_REFRESH_MS)).await;
        }
    });
}

fn get_client_ip(headers: &HeaderMap, fallback: Option<SocketAddr>) -> String {
    if let Some(xff) = headers.get("x-forwarded-for").and_then(|v| v.to_str().ok()) {
        let first = xff.split(',').next().unwrap_or("").trim();
        if !first.is_empty() {
            return util::sanitize_text(first, 64);
        }
    }
    fallback
        .map(|a| a.ip().to_string())
        .unwrap_or_else(|| "unknown".to_string())
}

async fn health_route(State(state): State<Arc<AppState>>) -> Response {
    health_json(&state)
}

async fn root(State(state): State<Arc<AppState>>, req: Request) -> Response {
    let (mut parts, _body) = req.into_parts();
    let is_ws = parts
        .headers
        .get("upgrade")
        .and_then(|v| v.to_str().ok())
        .map(|v| v.eq_ignore_ascii_case("websocket"))
        .unwrap_or(false);
    if is_ws {
        let fallback = parts
            .extensions
            .get::<ConnectInfo<SocketAddr>>()
            .map(|c| c.0);
        let ip = get_client_ip(&parts.headers, fallback);
        match WebSocketUpgrade::from_request_parts(&mut parts, &state).await {
            Ok(ws) => ws
                .max_message_size(2 * 1024 * 1024)
                .max_frame_size(2 * 1024 * 1024)
                .on_upgrade(move |socket| serve_socket(socket, state, ip)),
            Err(_) => (StatusCode::BAD_REQUEST, "bad_websocket").into_response(),
        }
    } else {
        health_json(&state)
    }
}

fn health_json(state: &Arc<AppState>) -> Response {
    let (ver, commit) = state.latest_manifest_info();
    let latest_version = if ver.is_empty() {
        Value::Null
    } else {
        Value::String(ver)
    };
    let latest_commit = if commit.is_empty() {
        Value::Null
    } else {
        Value::String(commit)
    };
    let (active_count, active_bytes) = state.get_active_transfer_stats();
    let mod_ok = admin_nsfw::moderation_configured();
    let wt_info = state.wt_cfg.read().clone();
    let mut transports: Vec<&'static str> = Vec::new();
    if wt_info.ws_enabled {
        transports.push("websocket");
    }
    if wt_info.mode != config::WtMode::Off || wt_info.endpoint_url.is_some() {
        transports.push("webtransport");
    }
    let body = json!({
        "ok": true,
        "name": "Ulisegas Online Server",
        "runtime": "rust",
        "protocol": util::PROTOCOL_VERSION,
        "latestVersion": latest_version,
        "latestCommit": latest_commit,
        "maxPlayersPerRoom": util::MAX_ROOM_PLAYERS,
        "clients": state.clients.len(),
        "rooms": state.count_visible_rooms(),
        "activeTransfers": active_count,
        "queuedTransfers": state.queued_transfer_count(),
        "activeTransferMB": ((active_bytes as f64 / 1_048_576.0) * 100.0).round() / 100.0,
        "maxTransferBudgetMB": 500,
        "accounts": state.accounts.get_status_info(),
        "avatarModeration": {
            "provider": if mod_ok { "custom" } else { "stub" },
            "autoApi": mod_ok,
            "customConfigured": mod_ok,
        },
        "transports": transports,
        "wtEnabled": wt_info.active || wt_info.endpoint_url.is_some(),
        "wtMode": wt_info.mode.as_str(),
        "netPolicy": wt_info.net_policy.to_json(),
        "netStats": state.accounts.get_net_stats(),
        "uptimeSec": state.started_at.elapsed().as_secs(),
    });
    Json(body).into_response()
}

async fn rooms_http(State(state): State<Arc<AppState>>) -> Response {
    Json(json!({ "ok": true, "rooms": state.serialize_public_rooms() })).into_response()
}

async fn avatar_http(
    State(state): State<Arc<AppState>>,
    axum::extract::Path(raw_user): axum::extract::Path<String>,
    headers: HeaderMap,
    axum::extract::Query(params): axum::extract::Query<std::collections::HashMap<String, String>>,
) -> Response {
    let raw = raw_user
        .trim()
        .trim_start_matches('@')
        .trim()
        .to_lowercase();
    if params.get("pending").map(|s| s.as_str()) == Some("1") {
        let tok = params
            .get("token")
            .map(String::as_str)
            .or_else(|| headers.get("x-uli-token").and_then(|v| v.to_str().ok()))
            .unwrap_or("")
            .trim();
        let viewer = if tok.is_empty() {
            None
        } else {
            state.accounts.verify_token(tok)
        };
        let allowed = viewer
            .as_ref()
            .map(|a| a.username_lower == raw || state.is_privileged_account(a))
            .unwrap_or(false);
        if !allowed {
            return (StatusCode::FORBIDDEN, "forbidden").into_response();
        }
        let Some(acc) = state.accounts.get_account(&raw) else {
            return (StatusCode::NOT_FOUND, "not_found").into_response();
        };
        if acc.avatar_pending_hash.is_empty() {
            return (StatusCode::NOT_FOUND, "not_found").into_response();
        }
        let Some(blob) = state
            .accounts
            .load_avatar_blob_async("pend", &acc.username_lower)
            .await
        else {
            return (StatusCode::NOT_FOUND, "not_found").into_response();
        };
        let mut resp = Response::new(Body::from(blob.bytes));
        *resp.status_mut() = StatusCode::OK;
        if let Ok(v) = HeaderValue::from_str(&blob.mime) {
            resp.headers_mut().insert(CONTENT_TYPE, v);
        }
        resp.headers_mut()
            .insert(CACHE_CONTROL, HeaderValue::from_static("private, no-store"));
        resp.headers_mut()
            .insert("x-content-type-options", HeaderValue::from_static("nosniff"));
        return resp;
    }

    let Some(acc) = (if raw.is_empty() {
        None
    } else {
        state.accounts.get_account(&raw)
    }) else {
        return (StatusCode::NOT_FOUND, "not_found").into_response();
    };
    if acc.avatar_hash.is_empty() {
        return (StatusCode::NOT_FOUND, "not_found").into_response();
    }
    let Some(blob) = state
        .accounts
        .load_avatar_blob_async("pub", &acc.username_lower)
        .await
    else {
        return (StatusCode::NOT_FOUND, "not_found").into_response();
    };
    let v = params.get("v").map(|s| s.as_str()).unwrap_or("");
    let cache = if !v.is_empty() && v == acc.avatar_hash {
        "public, max-age=31536000, immutable"
    } else {
        "public, max-age=120"
    };
    let mut resp = Response::new(Body::from(blob.bytes));
    *resp.status_mut() = StatusCode::OK;
    let h = resp.headers_mut();
    if let Ok(v) = HeaderValue::from_str(&blob.mime) {
        h.insert(CONTENT_TYPE, v);
    }
    h.insert(CACHE_CONTROL, HeaderValue::from_static(cache));
    h.insert(
        "x-content-type-options",
        HeaderValue::from_static("nosniff"),
    );
    resp
}

async fn suggestions_active(
    State(state): State<Arc<AppState>>,
    axum::extract::Query(params): axum::extract::Query<std::collections::HashMap<String, String>>,
) -> Response {
    let dev = params
        .get("deviceId")
        .map(|s| util::sanitize_text(s, 64))
        .unwrap_or_default();
    let list = state.accounts.get_active_suggestions(&dev);
    let mut resp = Json(json!({ "ok": true, "suggestions": list })).into_response();
    resp.headers_mut()
        .insert(CACHE_CONTROL, HeaderValue::from_static("no-store"));
    resp
}

fn json_string_field(v: &Value, key: &str) -> String {
    match v.get(key) {
        Some(Value::String(s)) => s.clone(),
        Some(Value::Number(n)) => n.to_string(),
        Some(Value::Bool(b)) => b.to_string(),
        _ => String::new(),
    }
}

async fn suggestions_reply(State(state): State<Arc<AppState>>, body: Bytes) -> Response {
    if body.len() > 4096 {
        return (
            StatusCode::PAYLOAD_TOO_LARGE,
            Json(json!({ "ok": false, "error": "Payload too large." })),
        )
            .into_response();
    }
    let parsed: Value = match serde_json::from_slice(&body) {
        Ok(v @ Value::Object(_)) => v,
        _ => {
            return (
                StatusCode::BAD_REQUEST,
                Json(json!({ "ok": false, "error": "Invalid JSON." })),
            )
                .into_response();
        }
    };
    let sid = json_string_field(&parsed, "suggestionId");
    let dev = json_string_field(&parsed, "deviceId");
    let author = parsed
        .get("author")
        .and_then(Value::as_str)
        .unwrap_or("Guest");
    let platform = parsed
        .get("platform")
        .and_then(Value::as_str)
        .unwrap_or("Unknown");
    let text = parsed.get("text").and_then(Value::as_str).unwrap_or("");
    let res = state
        .accounts
        .submit_suggestion_reply(&sid, &dev, author, platform, text);
    let status = if res.get("ok").and_then(Value::as_bool) == Some(true) {
        StatusCode::OK
    } else {
        StatusCode::BAD_REQUEST
    };
    (status, Json(res)).into_response()
}

async fn bug_report(
    State(state): State<Arc<AppState>>,
    ConnectInfo(addr): ConnectInfo<SocketAddr>,
    headers: HeaderMap,
    body: Bytes,
) -> Response {
    let ip = get_client_ip(&headers, Some(addr));
    {
        let now = Instant::now();
        let mut map = state.bug_report_ip_hits.lock();
        if map.len() > 10000 {
            map.clear();
        }
        let rec: &mut VecDeque<Instant> = map.entry(ip.clone()).or_default();
        let day_ago = Duration::from_secs(86_400);
        while let Some(t) = rec.front() {
            if now.duration_since(*t) > day_ago {
                rec.pop_front();
            } else {
                break;
            }
        }
        if rec.len() >= 5 {
            return (
                StatusCode::TOO_MANY_REQUESTS,
                Json(json!({ "ok": false, "error": "Daily report limit reached (5/day). Try again tomorrow." })),
            )
                .into_response();
        }
        let quarter_ago = Duration::from_secs(900);
        let recent = rec
            .iter()
            .filter(|t| now.duration_since(**t) <= quarter_ago)
            .count();
        if recent >= 2 {
            return (
                StatusCode::TOO_MANY_REQUESTS,
                Json(json!({ "ok": false, "error": "Please wait 15 minutes before sending another bug report." })),
            )
                .into_response();
        }
        rec.push_back(now);
    }
    if body.len() > 16384 {
        return (
            StatusCode::PAYLOAD_TOO_LARGE,
            Json(json!({ "ok": false, "error": "Payload too large." })),
        )
            .into_response();
    }
    let parsed: Value = match serde_json::from_slice(&body) {
        Ok(v @ Value::Object(_)) => v,
        _ => {
            return (
                StatusCode::BAD_REQUEST,
                Json(json!({ "ok": false, "error": "Invalid JSON." })),
            )
                .into_response();
        }
    };
    let version = util::sanitize_text(
        parsed
            .get("version")
            .and_then(Value::as_str)
            .unwrap_or("unknown"),
        40,
    );
    let platform = util::sanitize_text(
        parsed
            .get("platform")
            .and_then(Value::as_str)
            .unwrap_or("unknown"),
        64,
    );
    let comment = util::sanitize_text(
        parsed.get("comment").and_then(Value::as_str).unwrap_or(""),
        500,
    );
    let crash_log: String = json_string_field(&parsed, "crashLog")
        .chars()
        .take(6000)
        .collect::<String>()
        .trim()
        .to_string();
    if crash_log.chars().count() < 4 && comment.chars().count() < 4 {
        return (
            StatusCode::BAD_REQUEST,
            Json(json!({ "ok": false, "error": "Empty report." })),
        )
            .into_response();
    }
    let sig_src = format!("{}|{}", ip, crash_log.chars().take(400).collect::<String>());
    let sig = hex::encode(Sha256::digest(sig_src.as_bytes()));
    let sig = &sig[..16];
    let now_ms = util::now_ms();
    {
        let mut dupes = state.bug_report_dupes.lock();
        if let Some(prev) = dupes.get(sig) {
            if now_ms.saturating_sub(*prev) < 3_600_000 {
                return (
                    StatusCode::OK,
                    Json(json!({ "ok": true, "deduplicated": true, "message": "Report already received." })),
                )
                    .into_response();
            }
        }
        if dupes.len() > 500 {
            dupes.clear();
        }
        dupes.insert(sig.to_string(), now_ms);
    }
    let report = json!({
        "id": format!("br_{}", util::make_id(8)),
        "ts": util::now_iso(),
        "reporter": util::sanitize_text(parsed.get("reporter").and_then(Value::as_str).unwrap_or("Anonymous"), 28),
        "kind": util::sanitize_text(parsed.get("kind").and_then(Value::as_str).unwrap_or("crash"), 24),
        "version": version,
        "platform": platform,
        "comment": comment,
        "crashLog": crash_log,
    });
    let report_id = report["id"].as_str().unwrap_or("").to_string();
    {
        let mut reports = state.bug_reports.lock();
        reports.insert(0, report.clone());
        if reports.len() > 100 {
            reports.truncate(100);
        }
    }
    state.accounts.add_bug_report(report);
    Json(json!({ "ok": true, "id": report_id })).into_response()
}

async fn send_ws_close(socket: &mut WebSocket, code: u16, reason: &'static str) {
    let _ = socket
        .send(Message::Close(Some(CloseFrame {
            code: code.into(),
            reason: reason.into(),
        })))
        .await;
}

pub(crate) fn register_client(
    state: &Arc<AppState>,
    ip: &str,
) -> Result<(Arc<Client>, tokio::sync::mpsc::Receiver<OutMessage>), (u16, &'static str)> {
    if !state.check_ip_rate(ip, "wsOpen", MAX_NEW_CONNS_PER_IP_60S, 60_000) {
        return Err((1008, "Connection rate limit"));
    }

    if state.clients.len() >= SOFT_GLOBAL_GUEST_SHED {
        let mut evicted = 0;
        let candidates: Vec<Arc<Client>> = state
            .clients
            .iter()
            .filter(|e| {
                let c = e.value();
                c.room_id().is_none() && c.account_lower().is_none() && !c.is_closed()
            })
            .map(|e| e.value().clone())
            .collect();
        for c in candidates {
            c.close(1013, "Server busy");
            evicted += 1;
            if evicted >= 8 {
                break;
            }
        }
    }

    let same_ip_idle: Vec<Arc<Client>> = state
        .clients
        .iter()
        .filter(|e| {
            let c = e.value();
            c.ip == ip && c.room_id().is_none() && c.account_lower().is_none() && !c.is_closed()
        })
        .map(|e| e.value().clone())
        .collect();
    if same_ip_idle.len() >= MAX_IDLE_GUESTS_PER_IP {
        if let Some(oldest) = same_ip_idle.iter().min_by_key(|c| c.connected_at) {
            tracing::info!("[ws:kick] id={} ip={} code=1008 reason=replaced_idle_guest", oldest.id, ip);
            oldest.close(1008, "Replaced by newer idle session");
        }
    }

    if state.clients.len() >= MAX_GLOBAL_CLIENTS {
        tracing::warn!("[ws:reject] ip={ip} code=1013 reason=server_full");
        return Err((1013, "Server full"));
    }
    if state.ip_connection_count(ip) >= MAX_CONNS_PER_IP {
        tracing::warn!("[ws:reject] ip={ip} code=1008 reason=too_many_conns_ip");
        return Err((1008, "Too many connections from this IP"));
    }

    state.inc_ip_connection(ip);
    let id = util::make_id(10);
    let (tx, rx) = tokio::sync::mpsc::channel::<OutMessage>(512);
    let client = Arc::new(Client::new(id.clone(), ip.to_string(), tx));
    *client.name.lock() = format!("Player{}", id.chars().take(4).collect::<String>());
    state.clients.insert(id, client.clone());

    let hello_client = client.clone();
    tokio::spawn(async move {
        tokio::time::sleep(Duration::from_millis(HELLO_TIMEOUT_MS)).await;
        if !hello_client.verified.load(Ordering::Relaxed) && !hello_client.is_closed() {
            hello_client.close(4008, "Handshake timeout");
        }
    });

    Ok((client, rx))
}

pub(crate) fn cleanup_client(state: &Arc<AppState>, client: &Arc<Client>) {
    if client.cleaned.swap(true, Ordering::Relaxed) {
        return;
    }
    state.leave_room(client, false);
    state.detach_client_account(client, true);
    state.clients.remove(&client.id);
    state.dec_ip_connection(&client.ip);
    state.broadcast_server_stats();
}

async fn serve_socket(mut socket: WebSocket, state: Arc<AppState>, ip: String) {
    let (client, mut rx) = match register_client(&state, &ip) {
        Ok(pair) => pair,
        Err((code, reason)) => {
            send_ws_close(&mut socket, code, reason).await;
            return;
        }
    };

    let (mut sender, mut receiver) = socket.split();
    let mut writer = tokio::spawn(async move {
        let mut ping_tick = tokio::time::interval(Duration::from_secs(20));
        ping_tick.tick().await;
        loop {
            tokio::select! {
                _ = ping_tick.tick() => {
                    if sender.send(Message::Ping(Bytes::new())).await.is_err() {
                        break;
                    }
                }
                opt = rx.recv() => {
                    let Some(msg) = opt else { break; };
                    let out = match msg {
                        OutMessage::Text(s) => Message::Text(s.to_string().into()),
                        OutMessage::Binary(b) => Message::Binary(b),
                        OutMessage::Ping => Message::Ping(Bytes::new()),
                        OutMessage::Pong(b) => Message::Pong(b),
                        OutMessage::Close(code, reason) => {
                            let _ = sender
                                .send(Message::Close(Some(CloseFrame {
                                    code: code.into(),
                                    reason: reason.into(),
                                })))
                                .await;
                            break;
                        }
                    };
                    if sender.send(out).await.is_err() {
                        break;
                    }
                }
            }
        }
    });

    let started = Instant::now();
    let mut close_reason = "eof";
    let mut peer_close_code: Option<u16> = None;
    let mut ws_err_msg = String::new();
    let mut closed_rx = client.closed_rx();
    loop {
        tokio::select! {
            _ = closed_rx.changed() => {
                if *closed_rx.borrow() {
                    close_reason = "server_closed";
                    break;
                }
            }
            msg = futures_util::StreamExt::next(&mut receiver) => {
                match msg {
                    Some(Ok(Message::Text(text))) => {
                        if let Ok(parsed) = serde_json::from_str::<Value>(text.as_str()) {
                            handlers::handle_json(state.clone(), client.clone(), parsed).await;
                        }
                    }
                    Some(Ok(Message::Binary(data))) => {
                        if data.len() <= MAX_BINARY_CHUNK_BYTES {
                            handle_binary_voice(&state, &client, &data);
                        }
                    }
                    Some(Ok(Message::Close(frame))) => {
                        close_reason = "peer_close";
                        peer_close_code = frame.map(|f| f.code);
                        break;
                    }
                    None => {
                        close_reason = "eof";
                        break;
                    }
                    Some(Ok(_)) => {}
                    Some(Err(e)) => {
                        close_reason = "ws_err";
                        ws_err_msg = e.to_string();
                        break;
                    }
                }
            }
        }
    }

    let dur_sec = started.elapsed().as_secs();
    let room_label = client.room_id().unwrap_or_else(|| "-".to_string());
    let verified = client.verified.load(Ordering::Relaxed);
    if ws_err_msg.is_empty() {
        tracing::info!(
            "[ws:close] id={} ip={} room={} dur={}s verified={} reason={} code={:?}",
            client.id, client.ip, room_label, dur_sec, verified, close_reason, peer_close_code
        );
    } else {
        tracing::info!(
            "[ws:close] id={} ip={} room={} dur={}s verified={} reason={} err={}",
            client.id, client.ip, room_label, dur_sec, verified, close_reason, util::sanitize_text(&ws_err_msg, 120)
        );
    }

    let _ = tokio::time::timeout(Duration::from_millis(500), &mut writer).await;
    writer.abort();
    cleanup_client(&state, &client);
}

pub(crate) fn handle_binary_voice(state: &Arc<AppState>, client: &Arc<Client>, data: &[u8]) {
    if !client.verified.load(Ordering::Relaxed) || !client.voice_enabled() {
        return;
    }
    if data.len() < 8 || data.len() > 384 {
        return;
    }
    let opcode = data[0];
    if opcode != 0x02 && opcode != 0x03 {
        return;
    }
    let Some(room_id) = client.room_id() else {
        return;
    };
    let Some(room_arc) = state.rooms.get(&room_id).map(|r| r.clone()) else {
        return;
    };
    if !client.check_rate_limit("voicePkt", 70, 1000) {
        return;
    }
    let id_bytes = client.id.as_bytes();
    if id_bytes.is_empty() || id_bytes.len() > 48 {
        return;
    }
    let room = room_arc.lock();
    if !room.members.contains_key(&client.id) {
        return;
    }
    if opcode == 0x03 {
        let target_count = data[1] as usize;
        if !(1..=16).contains(&target_count) {
            return;
        }
        let mut pos = 2usize;
        let mut targets = Vec::with_capacity(target_count);
        for _ in 0..target_count {
            if pos >= data.len() {
                return;
            }
            let tlen = data[pos] as usize;
            pos += 1;
            if tlen == 0 || tlen > 48 || pos + tlen > data.len() {
                return;
            }
            let target = String::from_utf8_lossy(&data[pos..pos + tlen]).to_string();
            pos += tlen;
            targets.push(target);
        }
        let payload_len = data.len() - pos;
        if !(10..=180).contains(&payload_len) {
            return;
        }
        let mut out = Vec::with_capacity(2 + id_bytes.len() + payload_len);
        out.push(0x02);
        out.push(id_bytes.len() as u8);
        out.extend_from_slice(id_bytes);
        out.extend_from_slice(&data[pos..]);
        for tid in targets {
            if tid == client.id || !room.members.contains_key(&tid) {
                continue;
            }
            if let Some(peer) = state.clients.get(&tid).map(|c| c.clone()) {
                if peer.voice_enabled() && !peer.is_closed() {
                    let _ = peer
                        .tx
                        .try_send(OutMessage::Binary(bytes::Bytes::from(out.clone())));
                }
            }
        }
        return;
    }
    let mut out = Vec::with_capacity(2 + id_bytes.len() + data.len() - 1);
    out.push(0x02);
    out.push(id_bytes.len() as u8);
    out.extend_from_slice(id_bytes);
    out.extend_from_slice(&data[1..]);
    let ids: Vec<String> = room
        .members
        .keys()
        .filter(|id| *id != &client.id)
        .cloned()
        .collect();
    for cid in ids {
        if let Some(peer) = state.clients.get(&cid).map(|c| c.clone()) {
            if peer.voice_enabled() && !peer.is_closed() {
                let _ = peer
                    .tx
                    .try_send(OutMessage::Binary(bytes::Bytes::from(out.clone())));
            }
        }
    }
}
