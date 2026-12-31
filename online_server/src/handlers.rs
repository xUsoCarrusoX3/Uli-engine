use crate::accounts::{AccountStore, LoginResult, VerifyTokenResult};
use crate::model::{
    Client, ManifestEntry, Member, OutMessage, PeerSkin, RateLimiter, Room, SeedWaiter, Transfer,
};
use crate::state::{self, AppState, END_GRACE_MS, HELLO_TIMEOUT_MS, READY_TIMEOUT_MS};
use crate::util::{
    self, make_id, now_ms, sanitize_clean_text, sanitize_text, value_bool, value_i64,
};
use base64::Engine;
use parking_lot::Mutex;
use serde_json::{json, Value};
use std::sync::atomic::Ordering;
use std::sync::Arc;
use std::time::{Duration, Instant};

const HOST_DIRECT_SLOTS_BEFORE_SEED: usize = 2;
const SEED_WAIT_MS: u64 = 4000;

fn room_of(state: &Arc<AppState>, client: &Arc<Client>) -> Option<Arc<Mutex<Room>>> {
    let rid = client.room_id()?;
    state.rooms.get(&rid).map(|r| r.clone())
}

fn s(v: &Value, key: &str) -> String {
    v.get(key).and_then(Value::as_str).unwrap_or("").to_string()
}

fn b(v: &Value, key: &str) -> bool {
    value_bool(v, key).unwrap_or(false)
}

fn i(v: &Value, key: &str) -> i64 {
    value_i64(v, key).unwrap_or(0)
}

fn rl(client: &Client, bucket: &str, max: usize, window_ms: u64) -> bool {
    client.check_rate_limit(bucket, max, window_ms)
}

fn ip_rl(state: &AppState, client: &Client, bucket: &str, max: usize, window_ms: u64) -> bool {
    state.check_ip_rate(&client.ip, bucket, max, window_ms)
}

fn auth_fail(client: &Client, mode: &str, error: &str) {
    client.send_json(&json!({
        "t": "authResult",
        "ok": false,
        "mode": mode,
        "error": error,
    }));
}

fn check_bug_report_rate_limit(state: &AppState, ip: &str) -> Option<&'static str> {
    let now = Instant::now();
    let day_cutoff = now.checked_sub(Duration::from_secs(86400)).unwrap_or(now);
    let quarter_cutoff = now.checked_sub(Duration::from_secs(900)).unwrap_or(now);
    let mut map = state.bug_report_ip_hits.lock();
    if map.len() > 10000 {
        map.clear();
    }
    let rec = map.entry(ip.to_string()).or_default();
    while let Some(t) = rec.front() {
        if *t < day_cutoff {
            rec.pop_front();
        } else {
            break;
        }
    }
    if rec.len() >= 5 {
        return Some("Daily report limit reached (5/day). Try again tomorrow.");
    }
    let recent = rec.iter().filter(|t| **t >= quarter_cutoff).count();
    if recent >= 2 {
        return Some("Please wait 15 minutes before sending another bug report.");
    }
    rec.push_back(now);
    None
}

pub fn route_client_version(raw: &str) -> bool {
    util::is_supported_client_version(raw)
}

async fn handle_hello(state: Arc<AppState>, client: Arc<Client>, msg: Value) {
    let proto = match msg.get("protocol") {
        Some(Value::Number(n)) => n.as_i64().unwrap_or(0),
        Some(Value::String(v)) => v.trim().parse::<i64>().unwrap_or(0),
        _ => 0,
    };
    if proto != util::PROTOCOL_VERSION {
        client.send_json(&json!({
            "t": "error",
            "code": "PROTOCOL_MISMATCH",
            "message": format!("Protocol mismatch (client={}, server={}). Please update Ulisegas Engine.", proto, util::PROTOCOL_VERSION),
        }));
        let c = client.clone();
        tokio::spawn(async move {
            tokio::time::sleep(Duration::from_millis(150)).await;
            c.close(4000, "Protocol mismatch");
        });
        return;
    }
    let raw_platform = sanitize_text(
        &if s(&msg, "platform").is_empty() {
            "unknown".into()
        } else {
            s(&msg, "platform")
        },
        16,
    );
    let raw_version = sanitize_text(&s(&msg, "version"), 24);
    let raw_commit = sanitize_text(&s(&msg, "commit"), 16).to_lowercase();
    let raw_source_hash = sanitize_text(&s(&msg, "sourceHash"), 64).to_lowercase();
    let raw_sig = sanitize_text(&s(&msg, "sig"), 64).to_lowercase();
    let hello_tok = s(&msg, "authToken").trim().to_string();
    let hello_acc = if hello_tok.len() >= 24 {
        state.accounts.verify_token(&hello_tok)
    } else {
        None
    };
    let is_admin_bypass = util::is_admin_account(hello_acc.as_ref());

    if let Some(ban_reason) = state.accounts.is_ip_banned(&client.ip) {
        let priv_ok = hello_acc
            .as_ref()
            .map(|a| state.is_privileged_account(a))
            .unwrap_or(false);
        if !priv_ok {
            client.send_json(&json!({
                "t": "error",
                "code": "ACCOUNT_BANNED",
                "message": format!("You are banned from Uli Online: {}", ban_reason),
            }));
            let c = client.clone();
            tokio::spawn(async move {
                tokio::time::sleep(Duration::from_millis(180)).await;
                c.close(4003, "IP banned");
            });
            return;
        }
    }

    let manifest_snap = state.manifest.read().clone();
    if util::REQUIRE_BUILD_SIG && !is_admin_bypass {
        let expected_sig =
            util::compute_client_sig(&raw_version, &raw_commit, &raw_source_hash, &raw_platform);
        if raw_commit.is_empty()
            || raw_source_hash.is_empty()
            || raw_sig.is_empty()
            || raw_sig != expected_sig
        {
            client.send_json(&json!({
                "t": "error",
                "code": "OUTDATED_VERSION",
                "message": format!(
                    "Outdated or unverified build ({}). Only the latest official GitHub Release can connect to Ulisegas Online. Please update from the Main Menu.",
                    if raw_version.is_empty() { "unknown".to_string() } else { raw_version.clone() }
                ),
            }));
            let c = client.clone();
            tokio::spawn(async move {
                tokio::time::sleep(Duration::from_millis(150)).await;
                c.close(4001, "Outdated or unverified build");
            });
            return;
        }
    }

    if !is_admin_bypass
        && !util::is_official_release_build(
            &manifest_snap,
            &raw_version,
            &raw_commit,
            &raw_source_hash,
            &raw_platform,
            &raw_sig,
        )
    {
        client.send_json(&json!({
            "t": "error",
            "code": "OUTDATED_VERSION",
            "message": format!(
                "Update required! Only official Uli Engine v5.6.1 or newer builds can connect to Ulisegas Online (your build: {}). Please update from the Main Menu.",
                if raw_version.is_empty() { "unknown".to_string() } else { raw_version.clone() }
            ),
        }));
        let c = client.clone();
        tokio::spawn(async move {
            tokio::time::sleep(Duration::from_millis(800)).await;
            c.close(4001, "Outdated build (requires official v5.6.1+)");
        });
        return;
    }

    client.verified.store(true, Ordering::Relaxed);
    let instance_id = sanitize_text(&s(&msg, "instanceId"), 32);
    *client.instance_id.lock() = instance_id.clone();
    if instance_id.len() >= 8 {
        let victims: Vec<Arc<Client>> = state
            .clients
            .iter()
            .filter(|e| {
                e.key() != &client.id
                    && *e.value().instance_id.lock() == instance_id
                    && !e.value().is_closed()
                    && !e.value().cleaned.load(Ordering::Relaxed)
            })
            .map(|e| e.value().clone())
            .collect();
        for old in victims {
            old.cleaned.store(true, Ordering::Relaxed);
            old.verified.store(false, Ordering::Relaxed);
            state.leave_room(&old, false);
            state.detach_client_account(&old, true);
            state.clients.remove(&old.id);
            state.dec_ip_connection(&old.ip);
            old.close(4009, "Replaced by newer connection");
        }
    }
    let guest_name = util::sanitize_guest_base_name(&s(&msg, "name"), &client.id);
    *client.name.lock() = guest_name;
    *client.platform.lock() = raw_platform.clone();
    *client.version.lock() = raw_version;
    *client.commit.lock() = raw_commit;
    *client.source_hash.lock() = raw_source_hash;
    *client.skin.lock() = sanitize_text(&s(&msg, "skin"), 64);
    client.allow_char_swap.store(
        if msg.get("allowCharSwap").is_some() {
            b(&msg, "allowCharSwap")
        } else {
            true
        },
        Ordering::Relaxed,
    );
    client
        .mute_sing_sounds
        .store(b(&msg, "muteSingSounds"), Ordering::Relaxed);
    client
        .supports_bg_sync
        .store(b(&msg, "bgSync"), Ordering::Relaxed);
    client
        .drop_stream_cap
        .store(b(&msg, "dropStreamCap"), Ordering::Relaxed);
    client.can_seed.store(
        b(&msg, "canSeed") && raw_platform.to_lowercase() == "windows",
        Ordering::Relaxed,
    );

    let mut auth_expired = false;
    let mut auth_ban_msg = String::new();
    let raw_auth_token = s(&msg, "authToken").trim().to_string();
    if raw_auth_token.len() >= 24 {
        match state.accounts.verify_token_detailed(&raw_auth_token) {
            VerifyTokenResult::Ok(acc) => {
                state.attach_client_account(&client, &acc, &raw_auth_token);
            }
            VerifyTokenResult::Banned(reason) => {
                auth_ban_msg = if reason.is_empty() {
                    "Your account has been banned.".to_string()
                } else {
                    format!("Account banned: {}", reason)
                };
            }
            VerifyTokenResult::Invalid => auth_expired = true,
        }
    }
    let cur_acc = client
        .account_lower()
        .and_then(|l| state.accounts.get_account(&l));
    let (wt_ep, wt_ticket, wt_cert) = state.wt_join_fields("__lobby__", &client.id);
    let mut welcome = json!({
        "t": "welcome",
        "id": client.id,
        "name": client.name(),
        "protocol": util::PROTOCOL_VERSION,
        "serverTime": now_ms(),
        "onlineCount": state.get_unique_online_count(),
        "roomCount": state.count_visible_rooms(),
        "account": cur_acc.as_ref().map(AccountStore::public_profile),
        "authExpired": auth_expired,
        "maxManifestBytes": util::MAX_MANIFEST_TOTAL_BYTES,
        "maxSingleFileBytes": util::MAX_SINGLE_FILE_BYTES,
        "netPolicy": state.wt_cfg.read().net_policy.to_json(),
    });
    if let Some(ep) = wt_ep {
        welcome["wtEndpoint"] = json!(ep);
    }
    if let Some(tk) = wt_ticket {
        welcome["wtTicket"] = json!(tk);
    }
    if let Some(ch) = wt_cert {
        welcome["wtCertSha256"] = json!(ch);
    }
    if let Some(dt) = state.drop_upload_token(&client.id) {
        welcome["dropUploadToken"] = json!(dt);
    }
    client.send_json(&welcome);
    if !auth_ban_msg.is_empty() {
        client.send_json(&json!({
            "t": "authResult", "ok": false, "mode": "token", "banned": true,
            "error": auth_ban_msg,
        }));
    }
    let hello_dev_id = sanitize_text(&s(&msg, "deviceId"), 64);
    let active_suggs = state.accounts.get_active_suggestions(&hello_dev_id);
    if !active_suggs.is_empty() {
        client.send_json(&json!({
            "t": "suggestionsSync", "suggestions": active_suggs,
        }));
    }
    if let Some(acc) = cur_acc {
        client.send_json(&state.build_friends_payload(&acc));
        state.push_client_ui_sync(&client);
    }
    let online = state.clients.len();
    let delay = if online > 200 { 3000 } else { 800 };
    let state_for_stats = state.clone();
    tokio::spawn(async move {
        tokio::time::sleep(Duration::from_millis(delay)).await;
        state_for_stats.broadcast_server_stats();
    });
}

pub async fn handle_json(state: Arc<AppState>, client: Arc<Client>, msg: Value) {
    let Some(t) = msg.get("t").and_then(Value::as_str) else {
        return;
    };
    let t = t.to_string();
    if !rl(&client, "_all", 360, 1000) {
        return;
    }
    if !client.verified.load(Ordering::Relaxed) && t != "hello" {
        return;
    }
    match t.as_str() {
        "hello" => handle_hello(state, client, msg).await,
        "setName" => {
            if !rl(&client, "profile", 10, 10000) {
                return;
            }
            if client.account_lower().is_some() {
                return;
            }
            let nm = util::sanitize_guest_base_name(&s(&msg, "name"), &client.id);
            if !nm.is_empty() {
                *client.name.lock() = nm.clone();
                if let Some(rid) = client.room_id() {
                    if let Some(room_arc) = state.rooms.get(&rid).map(|r| r.clone()) {
                        let mut room = room_arc.lock();
                        if let Some(m) = room.members.get_mut(&client.id) {
                            m.name = nm;
                            let state_val = state.serialize_room_state(&mut room);
                            state.broadcast_room(&room, &state_val, None);
                        }
                    }
                }
            }
        }
        "setVoiceConsent" => {
            if !rl(&client, "profile", 12, 10000) {
                return;
            }
            let accepted = b(&msg, "accepted");
            client.voice_enabled.store(accepted, Ordering::Relaxed);
            if let Some(lower) = client.account_lower() {
                state.accounts.update_voice_consent(&lower, accepted);
            }
        }
        "setSkin" => {
            if !rl(&client, "profile", 12, 10000) {
                return;
            }
            let sk = sanitize_text(&s(&msg, "skin"), 64);
            *client.skin.lock() = sk.clone();
            if let Some(lower) = client.account_lower() {
                state.accounts.update_skin(&lower, &sk);
            }
            if msg.get("allowCharSwap").is_some() {
                client
                    .allow_char_swap
                    .store(b(&msg, "allowCharSwap"), Ordering::Relaxed);
            }
            if msg.get("muteSingSounds").is_some() {
                client
                    .mute_sing_sounds
                    .store(b(&msg, "muteSingSounds"), Ordering::Relaxed);
            }
            if let Some(rid) = client.room_id() {
                if let Some(room_arc) = state.rooms.get(&rid).map(|r| r.clone()) {
                    {
                        let mut room = room_arc.lock();
                        if let Some(m) = room.members.get_mut(&client.id) {
                            m.skin = sk;
                            if msg.get("allowCharSwap").is_some() {
                                m.allow_char_swap = b(&msg, "allowCharSwap");
                            }
                            if msg.get("muteSingSounds").is_some() {
                                m.mute_sing_sounds = b(&msg, "muteSingSounds");
                            }
                            m.picking_skin = false;
                        }
                        room.peer_skins.remove(&client.id);
                        let state_val = state.serialize_room_state(&mut room);
                        state.broadcast_room(&room, &state_val, None);
                    }
                    try_auto_start_match(&state, &room_arc);
                }
            }
        }
        "authRegister" => {
            if !rl(&client, "auth", 6, 600000) || !ip_rl(&state, &client, "register", 5, 3600000) {
                auth_fail(
                    &client,
                    "register",
                    "Too many registration attempts. Please wait a bit.",
                );
                return;
            }
            match state
                .accounts
                .register(
                    &s(&msg, "username"),
                    &s(&msg, "password"),
                    &client.skin(),
                )
                .await
            {
                Ok((token, acc)) => {
                    state.attach_client_account(&client, &acc, &token);
                    client.send_json(&json!({
                        "t": "authResult", "ok": true, "mode": "register",
                        "token": token, "account": AccountStore::self_profile(&acc),
                    }));
                    client.send_json(&state.build_friends_payload(&acc));
                }
                Err(e) => auth_fail(&client, "register", &e),
            }
        }
        "authLogin" => {
            if !rl(&client, "auth", 12, 600000) || !ip_rl(&state, &client, "login", 15, 600000) {
                auth_fail(
                    &client,
                    "login",
                    "Too many login attempts. Wait a few minutes.",
                );
                return;
            }
            let username = s(&msg, "username");
            let lock_ms = state.get_account_lockout_remaining_ms(&username);
            if lock_ms > 0 {
                let mins = ((lock_ms + 59999) / 60000).max(1);
                auth_fail(
                    &client,
                    "login",
                    &format!("Account temporarily locked. Try again in {} min.", mins),
                );
                return;
            }
            match state.accounts.login(&username, &s(&msg, "password")).await {
                LoginResult::Ok { token, account } => {
                    if let Some(ban_reason) = state.accounts.is_ip_banned(&client.ip) {
                        if !state.is_privileged_account(&account) {
                            client.send_json(&json!({
                                "t": "authResult", "ok": false, "mode": "login", "banned": true,
                                "error": format!("Network banned: {}", ban_reason),
                            }));
                            return;
                        }
                    }
                    state.clear_account_login_failures(&username);
                    state.attach_client_account(&client, &account, &token);
                    client.send_json(&json!({
                        "t": "authResult", "ok": true, "mode": "login",
                        "token": token, "account": AccountStore::self_profile(&account),
                    }));
                    client.send_json(&state.build_friends_payload(&account));
                    state.push_client_ui_sync(&client);
                }
                LoginResult::Banned(reason) => {
                    state.record_account_login_failure(&username);
                    auth_fail(
                        &client,
                        "login",
                        &if reason.is_empty() {
                            "Your account has been banned.".to_string()
                        } else {
                            format!("Account banned: {}", reason)
                        },
                    );
                }
                LoginResult::Error(e) => {
                    state.record_account_login_failure(&username);
                    auth_fail(&client, "login", &e);
                }
            }
        }
        "authTokenLogin" => {
            let raw_tok = s(&msg, "token").trim().to_string();
            match state.accounts.verify_token_detailed(&raw_tok) {
                VerifyTokenResult::Ok(acc) => {
                    if let Some(ban_reason) = state.accounts.is_ip_banned(&client.ip) {
                        if !state.is_privileged_account(&acc) {
                            client.send_json(&json!({
                                "t": "authResult", "ok": false, "mode": "token", "banned": true,
                                "error": format!("Network banned: {}", ban_reason),
                            }));
                            return;
                        }
                    }
                    state.attach_client_account(&client, &acc, &raw_tok);
                    client.send_json(&json!({
                        "t": "authResult", "ok": true, "mode": "token",
                        "token": raw_tok, "account": AccountStore::self_profile(&acc),
                    }));
                    client.send_json(&state.build_friends_payload(&acc));
                    state.push_client_ui_sync(&client);
                }
                VerifyTokenResult::Banned(reason) => {
                    client.send_json(&json!({
                        "t": "authResult", "ok": false, "mode": "token", "banned": true,
                        "error": if reason.is_empty() { "Your account has been banned.".to_string() } else { format!("Account banned: {}", reason) },
                    }));
                }
                VerifyTokenResult::Invalid => {
                    client.send_json(&json!({
                        "t": "authResult", "ok": false, "mode": "token",
                        "error": "Session expired. Please sign in again.",
                    }));
                }
            }
        }
        "authLogout" => {
            let stored_tok = client.auth_token.lock().clone();
            let msg_tok = s(&msg, "token").trim().to_string();
            let tok = if stored_tok.is_empty() {
                msg_tok
            } else {
                stored_tok
            };
            if !tok.is_empty() {
                state.accounts.logout_token(&tok);
            }
            client.auth_token.lock().clear();
            state.detach_client_account(&client, true);
            let guest = sanitize_text(
                &if s(&msg, "guestName").is_empty() {
                    format!("Player{}", &client.id[..client.id.len().min(4)])
                } else {
                    s(&msg, "guestName")
                },
                24,
            );
            let guest = if guest.is_empty() {
                format!("Player{}", &client.id[..client.id.len().min(4)])
            } else {
                guest
            };
            *client.name.lock() = guest.clone();
            if let Some(rid) = client.room_id() {
                if let Some(room_arc) = state.rooms.get(&rid).map(|r| r.clone()) {
                    let mut room = room_arc.lock();
                    if let Some(m) = room.members.get_mut(&client.id) {
                        m.name = guest;
                        let state_val = state.serialize_room_state(&mut room);
                        state.broadcast_room(&room, &state_val, None);
                    }
                }
            }
            client.send_json(&json!({
                "t": "authResult", "ok": true, "mode": "logout", "account": Value::Null,
            }));
            send_friends_null(&state, &client);
            client.send_json(&json!({ "t": "uiSync", "cfg": [], "slot": Value::Null }));
        }
        "authSetEmail" => {
            if !rl(&client, "auth", 8, 600000) || !ip_rl(&state, &client, "authEmail", 12, 600000) {
                auth_fail(&client, "setEmail", "Too many attempts. Wait a few minutes.");
                return;
            }
            let Some(lower) = client.account_lower() else {
                auth_fail(&client, "setEmail", "Sign in first to update your recovery email.");
                return;
            };
            match state
                .accounts
                .set_recovery_email(&lower, &s(&msg, "email"), &s(&msg, "currentPassword"))
                .await
            {
                Ok((profile, _)) => {
                    client.send_json(&json!({ "t": "authResult", "ok": true, "mode": "setEmail", "account": profile }));
                }
                Err(e) => auth_fail(&client, "setEmail", &e),
            }
        }
        "authRequestResetCode" => {
            if !rl(&client, "resetReq", 4, 600000) || !ip_rl(&state, &client, "resetReq", 6, 600000) {
                client.send_json(&json!({ "t": "resetCodeResult", "ok": false, "error": "Too many recovery attempts. Wait a few minutes." }));
                return;
            }
            match state.accounts.create_password_reset_code(&s(&msg, "identifier")) {
                Ok((username, email, masked, code)) => {
                    let c = client.clone();
                    tokio::spawn(async move {
                        match crate::admin_nsfw::send_recovery_email_https(&email, &username, &code).await {
                            Ok(()) => {
                                c.send_json(&json!({
                                    "t": "resetCodeResult", "ok": true,
                                    "message": format!("6-digit code sent to {}. Check inbox/spam.", masked),
                                }));
                            }
                            Err(e) => {
                                c.send_json(&json!({ "t": "resetCodeResult", "ok": false, "error": e }));
                            }
                        }
                    });
                }
                Err(e) => {
                    client.send_json(&json!({ "t": "resetCodeResult", "ok": false, "error": e }));
                }
            }
        }
        "authResetPasswordWithCode" => {
            if !rl(&client, "resetConfirm", 8, 600000) || !ip_rl(&state, &client, "resetConfirm", 12, 600000) {
                auth_fail(&client, "resetPassword", "Too many attempts. Wait a few minutes.");
                return;
            }
            match state
                .accounts
                .confirm_password_reset(
                    &s(&msg, "identifier"),
                    &s(&msg, "code"),
                    &s(&msg, "newPassword"),
                )
                .await
            {
                Ok((token, acc)) => {
                    state.attach_client_account(&client, &acc, &token);
                    client.send_json(&json!({
                        "t": "authResult", "ok": true, "mode": "resetPassword",
                        "token": token, "account": AccountStore::self_profile(&acc),
                    }));
                    client.send_json(&state.build_friends_payload(&acc));
                }
                Err(e) => auth_fail(&client, "resetPassword", &e),
            }
        }
        "authChangePassword" => {
            if !rl(&client, "auth", 6, 600000) || !ip_rl(&state, &client, "authPwd", 10, 600000) {
                auth_fail(
                    &client,
                    "changePassword",
                    "Too many attempts. Wait a few minutes.",
                );
                return;
            }
            let Some(lower) = client.account_lower() else {
                auth_fail(
                    &client,
                    "changePassword",
                    "Sign in first to change your password.",
                );
                return;
            };
            match state
                .accounts
                .change_password(
                    &lower,
                    &s(&msg, "currentPassword"),
                    &s(&msg, "newPassword"),
                )
                .await
            {
                Ok((token, acc)) => {
                    *client.auth_token.lock() = token.clone();
                    client.send_json(&json!({
                        "t": "authResult", "ok": true, "mode": "changePassword",
                        "token": token, "account": AccountStore::self_profile(&acc),
                    }));
                }
                Err(e) => auth_fail(&client, "changePassword", &e),
            }
        }
        "updateBio" => {
            if !rl(&client, "bio", 10, 60000) {
                auth_fail(
                    &client,
                    "bio",
                    "Wait a moment before updating your bio again.",
                );
                return;
            }
            let Some(lower) = client.account_lower() else {
                auth_fail(
                    &client,
                    "bio",
                    "Sign in first to save a profile description.",
                );
                return;
            };
            match state.accounts.update_bio(&lower, &s(&msg, "bio")) {
                Ok(profile) => {
                    client.send_json(&json!({
                        "t": "authResult", "ok": true, "mode": "bio", "account": profile,
                    }));
                    state.notify_friends_of_user(&lower);
                }
                Err(e) => auth_fail(&client, "bio", &e),
            }
        }
        "uploadAvatar" => {
            if !rl(&client, "avatar", 6, 300000) {
                client.send_json(&json!({
                    "t": "avatarResult", "ok": false,
                    "error": "Too many photo uploads. Please wait a few minutes.",
                }));
                return;
            }
            let Some(lower) = client.account_lower() else {
                client.send_json(&json!({
                    "t": "avatarResult", "ok": false,
                    "error": "Sign in first to set a profile photo.",
                }));
                return;
            };
            let raw_b64 = s(&msg, "data").trim().to_string();
            if raw_b64.is_empty() || raw_b64.len() > 26000 {
                client.send_json(&json!({
                    "t": "avatarResult", "ok": false,
                    "error": "Image is too large (max 16 KB after compression).",
                }));
                return;
            }
            let cleaned: String = raw_b64.chars().filter(|c| !c.is_whitespace()).collect();
            let buf = match base64::engine::general_purpose::STANDARD.decode(cleaned.as_bytes()) {
                Ok(b) => b,
                Err(_) => {
                    client.send_json(&json!({
                        "t": "avatarResult", "ok": false, "error": "Invalid image encoding.",
                    }));
                    return;
                }
            };
            let auto_approve = state.is_privileged_lower(Some(&lower));
            if auto_approve {
                match state.accounts.submit_avatar(&lower, &buf, true) {
                    Ok(out) => {
                        if let Ok((mime, _, _, _)) = AccountStore::validate_avatar_image_bytes(&buf) {
                            state.accounts.mirror_avatar_to_github("pub", &lower, mime, &buf);
                        }
                        let _ = out;
                        state.broadcast_user_avatar_changed(&lower, "approved", "Profile photo updated!");
                    }
                    Err(e) => {
                        client.send_json(&json!({ "t": "avatarResult", "ok": false, "error": e }));
                    }
                }
            } else {
                let mime = match AccountStore::validate_avatar_image_bytes(&buf) {
                    Ok((m, _, _, _)) => m,
                    Err(e) => {
                        client.send_json(&json!({ "t": "avatarResult", "ok": false, "error": e }));
                        return;
                    }
                };
                let st = state.clone();
                let c = client.clone();
                let l = lower.clone();
                tokio::spawn(async move {
                    let (decision, reason) = crate::admin_nsfw::moderate_avatar_image(&buf, mime).await;
                    if decision == "reject" {
                        c.send_json(&json!({
                            "t": "avatarResult", "ok": false,
                            "status": "rejected",
                            "error": reason,
                        }));
                        return;
                    }
                    let approve_now = decision == "approve";
                    match st.accounts.submit_avatar(&l, &buf, approve_now) {
                        Ok(_) => {
                            let scope = if approve_now { "pub" } else { "pend" };
                            st.accounts.mirror_avatar_to_github(scope, &l, mime, &buf);
                            if approve_now {
                                st.broadcast_user_avatar_changed(&l, "approved", "Profile photo approved!");
                            } else {
                                c.send_json(&json!({
                                    "t": "avatarResult", "ok": true, "status": "pending",
                                    "message": "Photo uploaded and queued for moderation review.",
                                    "account": st.accounts.get_account(&l).map(|a| AccountStore::self_profile(&a)),
                                }));
                            }
                        }
                        Err(e) => {
                            c.send_json(&json!({ "t": "avatarResult", "ok": false, "error": e }));
                        }
                    }
                });
            }
        }
        "removeAvatar" => {
            if !rl(&client, "avatar", 8, 60000) {
                return;
            }
            let Some(lower) = client.account_lower() else {
                client.send_json(&json!({
                    "t": "avatarResult", "ok": false, "error": "Sign in first.",
                }));
                return;
            };
            match state.accounts.remove_avatar(&lower, false) {
                Ok(_) => {
                    state.broadcast_user_avatar_changed(
                        &lower,
                        "removed",
                        "Profile photo removed.",
                    );
                }
                Err(e) => {
                    client.send_json(&json!({
                        "t": "avatarResult", "ok": false, "error": e,
                    }));
                }
            }
        }
        "getProfile" => {
            if !rl(&client, "profileLookup", 20, 30000) {
                return;
            }
            let target_name = sanitize_text(&s(&msg, "username").trim_start_matches('@'), 20);
            let Some(target) = state.accounts.get_account(&target_name) else {
                client.send_json(&json!({
                    "t": "userProfile", "ok": false, "error": "Account not found.",
                }));
                return;
            };
            let is_self = client
                .account_lower()
                .map(|l| l == target.username_lower)
                .unwrap_or(false);
            let mut prof = if is_self {
                AccountStore::self_profile(&target)
            } else {
                AccountStore::public_profile(&target)
            };
            let live = state.get_online_clients_for_user(&target.username_lower);
            let mut status = "offline";
            let mut room_id = String::new();
            let mut room_name = String::new();
            let mut has_password = false;
            let mut song = String::new();
            if !live.is_empty() {
                status = "online";
                for lc in &live {
                    if let Some(rid) = lc.room_id() {
                        if let Some(room_arc) = state.rooms.get(&rid).map(|r| r.clone()) {
                            let r = room_arc.lock();
                            if r.members.contains_key(&lc.id) {
                                status = if r.in_game { "ingame" } else { "lobby" };
                                room_id = r.id.clone();
                                room_name = if r.name.is_empty() {
                                    r.id.clone()
                                } else {
                                    r.name.clone()
                                };
                                has_password = !r.password.is_empty();
                                song = r.song.clone();
                                break;
                            }
                        }
                    }
                }
            }
            let me_acc = client
                .account_lower()
                .and_then(|l| state.accounts.get_account(&l));
            let is_friend = me_acc
                .as_ref()
                .map(|m| m.friends.contains(&target.username_lower))
                .unwrap_or(false);
            let has_pending_out = me_acc
                .as_ref()
                .map(|m| m.outgoing.iter().any(|r| r.u == target.username_lower))
                .unwrap_or(false);
            let has_pending_in = me_acc
                .as_ref()
                .map(|m| m.incoming.iter().any(|r| r.u == target.username_lower))
                .unwrap_or(false);
            let (global_rank, global_fp, avg_acc, _) =
                state.competitive.get_player_public_rank(&target.username_lower);
            let last_seen_at = target.last_seen_at;
            let last_seen_ago_sec = if status == "offline" && last_seen_at > 0 {
                ((now_ms() - last_seen_at) / 1000).max(0)
            } else {
                0
            };
            let role = if state.is_privileged_account(&target) { "admin" } else { "" };
            if let Some(obj) = prof.as_object_mut() {
                obj.insert("status".into(), json!(status));
                obj.insert("roomId".into(), json!(room_id));
                obj.insert("roomName".into(), json!(room_name));
                obj.insert("hasPassword".into(), json!(has_password));
                obj.insert("song".into(), json!(song));
                obj.insert("isFriend".into(), json!(is_friend));
                obj.insert("hasPendingOut".into(), json!(has_pending_out));
                obj.insert("hasPendingIn".into(), json!(has_pending_in));
                obj.insert("globalRank".into(), json!(global_rank));
                obj.insert("globalFP".into(), json!(global_fp));
                obj.insert("avgAccuracy".into(), json!(avg_acc));
                obj.insert("role".into(), json!(role));
                obj.insert("banned".into(), json!(target.banned));
                obj.insert("lastSeenAt".into(), json!(last_seen_at));
                obj.insert("lastSeenAgoSec".into(), json!(last_seen_ago_sec));
                obj.insert("profileHue".into(), json!(target.profile_hue.clamp(0, 360)));
            }
            client.send_json(&json!({
                "t": "userProfile", "ok": true, "profile": prof,
            }));
        }
        "reportUser" => {
            if !rl(&client, "userReportCooldown", 1, 90000) {
                client.send_json(&json!({
                    "t": "reportResult", "ok": false, "kind": "user",
                    "message": "Please wait ~1-2 minutes before sending another report.",
                }));
                return;
            }
            if !rl(&client, "userReport", 3, 600000)
                || !ip_rl(&state, &client, "userReport", 6, 3600000)
            {
                client.send_json(&json!({
                    "t": "reportResult", "ok": false, "kind": "user",
                    "message": "Too many user reports. Wait a bit before reporting again.",
                }));
                return;
            }
            let raw_target = sanitize_text(&s(&msg, "target"), 28);
            let clean_lower = raw_target
                .to_lowercase()
                .trim_start_matches(['@', '~'])
                .to_string();
            let reason = sanitize_text(&s(&msg, "reason"), 400);
            if clean_lower.is_empty() || reason.chars().count() < 4 {
                client.send_json(&json!({
                    "t": "reportResult", "ok": false, "kind": "user",
                    "message": "Enter a valid user and reason (min 4 chars).",
                }));
                return;
            }
            if client
                .account_lower()
                .map(|l| l == clean_lower)
                .unwrap_or(false)
            {
                client.send_json(&json!({
                    "t": "reportResult", "ok": false, "kind": "user",
                    "message": "You cannot report yourself.",
                }));
                return;
            }
            let reporter_key = client.account_lower().unwrap_or_else(|| client.id.clone());
            let dedupe_key = format!("{}|{}", reporter_key, clean_lower);
            let now = now_ms();
            {
                let mut map = state.report_target_cooldowns.lock();
                if map.len() > 600 {
                    map.retain(|_, ts| now - *ts < 1800000);
                }
                if let Some(prev) = map.get(&dedupe_key) {
                    if now - *prev < 1800000 {
                        client.send_json(&json!({
                            "t": "reportResult", "ok": false, "kind": "user",
                            "message": "You already reported this player recently. Wait 30 min before reporting them again.",
                        }));
                        return;
                    }
                }
                map.insert(dedupe_key.clone(), now);
            }
            let t_acc = state.accounts.get_account(&clean_lower);
            let room = client
                .room_id()
                .and_then(|rid| state.rooms.get(&rid).map(|r| (r.clone(), rid.clone())));
            let mut target_client: Option<Arc<Client>> = None;
            if let Some((room_arc, _)) = &room {
                let room_lock = room_arc.lock();
                let req_peer_id = sanitize_text(&s(&msg, "targetPeerId"), 32);
                if !req_peer_id.is_empty() && room_lock.members.contains_key(&req_peer_id) {
                    if let Some(c) = state.clients.get(&req_peer_id).map(|c| c.clone()) {
                        if c.id != client.id {
                            target_client = Some(c);
                        }
                    }
                }
                if target_client.is_none() {
                    for mid in room_lock.members.keys() {
                        let Some(cand) = state.clients.get(mid).map(|c| c.clone()) else {
                            continue;
                        };
                        if cand.id == client.id {
                            continue;
                        }
                        let c_name = cand.account_lower().unwrap_or_else(|| cand.name());
                        if c_name.to_lowercase() == clean_lower {
                            target_client = Some(cand);
                            break;
                        }
                    }
                }
            }
            let reported_skin = target_client
                .as_ref()
                .map(|c| sanitize_text(&c.skin(), 64))
                .filter(|s| !s.is_empty())
                .unwrap_or_else(|| sanitize_text(&s(&msg, "targetSkin"), 64));
            let (room_id, room_name) = match &room {
                Some((r, rid)) => {
                    let lock = r.lock();
                    (rid.clone(), lock.name.clone())
                }
                None => (String::new(), String::new()),
            };
            let reporter = if let Some(l) = client.account_lower() {
                let name = client.name();
                format!("@{}", if name.is_empty() { l } else { name })
            } else {
                format!("~{}", client.name())
            };
            state.accounts.add_user_report(json!({
                "id": format!("ur_{}", make_id(8)),
                "reporter": reporter,
                "reporterLower": client.account_lower().unwrap_or_default(),
                "target": t_acc.as_ref().map(|a| format!("@{}", a.username)).unwrap_or_else(|| raw_target.clone()),
                "targetLower": t_acc.as_ref().map(|a| a.username_lower.clone()).unwrap_or_else(|| clean_lower.clone()),
                "targetSkin": reported_skin,
                "skinEvidenceHash": "",
                "targetIpHash": "",
                "reason": reason,
                "roomId": room_id,
                "roomName": room_name,
            }));
            client.send_json(&json!({
                "t": "reportResult", "ok": true, "kind": "user",
                "message": "Report sent. Thank you for helping keep Uli Online safe!",
            }));
        }
        "submitBugReport" => {
            if let Some(err) = check_bug_report_rate_limit(&state, &client.ip) {
                client.send_json(&json!({
                    "t": "reportResult", "ok": false, "kind": "bug", "message": err,
                }));
                return;
            }
            let comment = sanitize_text(&s(&msg, "comment"), 500);
            let details_raw = if s(&msg, "details").is_empty() {
                s(&msg, "crashLog")
            } else {
                s(&msg, "details")
            };
            let details: String = details_raw.chars().take(6000).collect();
            let details = details.trim().to_string();
            if comment.chars().count() < 4 && details.chars().count() < 4 {
                client.send_json(&json!({
                    "t": "reportResult", "ok": false, "kind": "bug",
                    "message": "Please describe the bug (min 4 chars).",
                }));
                return;
            }
            let reporter = if let Some(l) = client.account_lower() {
                let name = client.name();
                format!("@{}", if name.is_empty() { l } else { name })
            } else {
                format!("~{}", client.name())
            };
            let _saved = state.accounts.add_bug_report(json!({
                "id": format!("br_{}", make_id(8)),
                "reporter": reporter,
                "version": sanitize_text(&if s(&msg, "version").is_empty() { client.version() } else { s(&msg, "version") }, 40),
                "platform": sanitize_text(&if s(&msg, "platform").is_empty() { client.platform() } else { s(&msg, "platform") }, 64),
                "kind": sanitize_text(&if s(&msg, "kind").is_empty() { "bug".into() } else { s(&msg, "kind") }, 24),
                "comment": comment,
                "crashLog": details,
            }));
            client.send_json(&json!({
                "t": "reportResult", "ok": true, "kind": "bug",
                "message": "Bug report received. Thank you!",
            }));
        }
        "suggestionReply" => {
            if !rl(&client, "suggestionReply", 10, 60000) {
                return;
            }
            let sg_id = sanitize_text(&s(&msg, "suggestionId"), 48);
            let dev_id = sanitize_text(&s(&msg, "deviceId"), 64);
            let text = sanitize_text(&s(&msg, "text"), 240);
            let author = if let Some(l) = client.account_lower() {
                format!("@{}", l)
            } else {
                let n = client.name();
                if n.is_empty() {
                    "Guest".into()
                } else {
                    n
                }
            };
            let plat = sanitize_text(
                &if s(&msg, "platform").is_empty() {
                    client.platform()
                } else {
                    s(&msg, "platform")
                },
                20,
            );
            let res = state
                .accounts
                .submit_suggestion_reply(&sg_id, &dev_id, &author, &plat, &text);
            client.send_json(&json!({
                "t": "suggestionReplyAck",
                "ok": res["ok"].as_bool().unwrap_or(false),
                "suggestionId": sg_id,
                "alreadyAnswered": res["alreadyAnswered"].as_bool().unwrap_or(false),
                "error": res["error"].as_str().unwrap_or(""),
            }));
        }
        "friendsList" => {
            if let Some(lower) = client.account_lower() {
                if let Some(acc) = state.accounts.get_account(&lower) {
                    client.send_json(&state.build_friends_payload(&acc));
                } else {
                    send_friends_null(&state, &client);
                }
            } else {
                send_friends_null(&state, &client);
            }
        }
        "friendAdd" => {
            if !rl(&client, "friends", 15, 60000) {
                return;
            }
            let Some(lower) = client.account_lower() else {
                client.send_json(&json!({
                    "t": "friendNotice", "ok": false, "message": "Sign in first to add friends.",
                }));
                return;
            };
            match state.accounts.add_friend(&lower, &s(&msg, "username")) {
                Ok(out) => {
                    state.push_friends_state_to_user(&lower);
                    state.push_friends_state_to_user(&out.target.username_lower);
                    client.send_json(&json!({
                        "t": "friendNotice", "ok": true,
                        "message": if out.accepted {
                            format!("{} is now your friend!", out.target.username)
                        } else {
                            format!("Friend request sent to {}.", out.target.username)
                        },
                    }));
                }
                Err(e) => {
                    client.send_json(&json!({
                        "t": "friendNotice", "ok": false, "message": e,
                    }));
                }
            }
        }
        "friendAccept" => {
            let Some(lower) = client.account_lower() else {
                return;
            };
            match state.accounts.accept_friend(&lower, &s(&msg, "username")) {
                Ok(target) => {
                    state.push_friends_state_to_user(&lower);
                    state.push_friends_state_to_user(&target.username_lower);
                    client.send_json(&json!({
                        "t": "friendNotice", "ok": true,
                        "message": format!("{} added to your friends!", target.username),
                    }));
                }
                Err(e) => {
                    client.send_json(&json!({
                        "t": "friendNotice", "ok": false, "message": e,
                    }));
                }
            }
        }
        "friendDecline" => {
            let Some(lower) = client.account_lower() else {
                return;
            };
            if let Ok(Some(target)) = state.accounts.decline_friend(&lower, &s(&msg, "username")) {
                state.push_friends_state_to_user(&lower);
                state.push_friends_state_to_user(&target.username_lower);
            }
        }
        "friendRemove" => {
            let Some(lower) = client.account_lower() else {
                return;
            };
            if let Ok(Some(target)) = state.accounts.remove_friend(&lower, &s(&msg, "username")) {
                state.push_friends_state_to_user(&lower);
                state.push_friends_state_to_user(&target.username_lower);
                client.send_json(&json!({
                    "t": "friendNotice", "ok": true, "message": "Friend removed.",
                }));
            }
        }
        "friendInvite" => {
            if !rl(&client, "invite", 10, 30000) {
                return;
            }
            let Some(lower) = client.account_lower() else {
                client.send_json(&json!({
                    "t": "friendNotice", "ok": false, "message": "Sign in first to invite friends.",
                }));
                return;
            };
            let Some(rid) = client.room_id() else {
                client.send_json(&json!({
                    "t": "friendNotice", "ok": false, "message": "Join or create a room first.",
                }));
                return;
            };
            let Some(room_arc) = state.rooms.get(&rid).map(|r| r.clone()) else {
                client.send_json(&json!({
                    "t": "friendNotice", "ok": false, "message": "Join or create a room first.",
                }));
                return;
            };
            let Some(me) = state.accounts.get_account(&lower) else {
                return;
            };
            let target_name = s(&msg, "username");
            let Some(target) = state.accounts.get_account(&target_name) else {
                client.send_json(&json!({
                    "t": "friendNotice", "ok": false, "message": "That user is not in your friends list.",
                }));
                return;
            };
            if !me.friends.contains(&target.username_lower) {
                client.send_json(&json!({
                    "t": "friendNotice", "ok": false, "message": "That user is not in your friends list.",
                }));
                return;
            }
            let live_targets = state.get_online_clients_for_user(&target.username_lower);
            if live_targets.is_empty() {
                client.send_json(&json!({
                    "t": "friendNotice", "ok": false,
                    "message": format!("{} is offline.", target.username),
                }));
                return;
            }
            let (room_id, room_name, password, song, diff, active_count, max_players) = {
                let r = room_arc.lock();
                let active = r.members.values().filter(|m| !m.is_spectator).count();
                (
                    r.id.clone(),
                    if r.name.is_empty() {
                        r.id.clone()
                    } else {
                        r.name.clone()
                    },
                    r.password.clone(),
                    r.song.clone(),
                    r.diff.clone(),
                    active,
                    r.max_players,
                )
            };
            if active_count >= max_players {
                client.send_json(&json!({
                    "t": "friendNotice", "ok": false,
                    "message": format!("Room is full ({}/{}).", active_count, max_players),
                }));
                return;
            }
            let inv = json!({
                "t": "roomInvite",
                "from": me.username,
                "roomId": room_id,
                "roomName": room_name,
                "password": password,
                "song": song,
                "diff": diff,
            });
            for tc in live_targets {
                tc.send_json(&inv);
            }
            client.send_json(&json!({
                "t": "friendNotice", "ok": true,
                "message": format!("Invited {} to the room!", target.username),
            }));
        }
        "skinPicking" => {
            if let Some(rid) = client.room_id() {
                if let Some(room_arc) = state.rooms.get(&rid).map(|r| r.clone()) {
                    let picking_val = b(&msg, "picking");
                    let mut changed = false;
                    {
                        let mut room = room_arc.lock();
                        if let Some(m) = room.members.get_mut(&client.id) {
                            m.picking_skin = picking_val;
                            let state_val = state.serialize_room_state(&mut room);
                            state.broadcast_room(&room, &state_val, None);
                            changed = true;
                        }
                    }
                    if changed && !picking_val {
                        try_auto_start_match(&state, &room_arc);
                    }
                }
            }
        }
        "ping" => {
            let server_ts = now_ms();
            if let Some(raw_ping) = msg.get("lastPing").and_then(Value::as_f64) {
                if raw_ping.is_finite() && raw_ping >= 0.0 {
                    let ping_ms = (raw_ping.round() as i64).min(9999);
                    if let Some(rid) = client.room_id() {
                        if let Some(room_arc) = state.rooms.get(&rid).map(|r| r.clone()) {
                            let mut room = room_arc.lock();
                            if let Some(m) = room.members.get_mut(&client.id) {
                                if (m.ping - ping_ms).abs() >= 4 || (m.ping == 0 && ping_ms > 0) {
                                    m.ping = ping_ms;
                                    let update = json!({
                                        "t": "pingUpdate", "id": client.id, "ping": ping_ms,
                                    });
                                    state.broadcast_room(&room, &update, None);
                                }
                            }
                        }
                    }
                }
            }
            let ts_val = if msg.get("ts").is_some() {
                msg["ts"].clone()
            } else {
                json!(server_ts)
            };
            let client_ts = if msg.get("clientTs").and_then(Value::as_f64).is_some() {
                msg["clientTs"].as_f64().unwrap_or(server_ts as f64)
            } else if msg.get("ts").and_then(Value::as_f64).is_some() {
                msg["ts"].as_f64().unwrap_or(server_ts as f64)
            } else {
                server_ts as f64
            };
            client.send_json(&json!({
                "t": "pong",
                "ts": ts_val,
                "clientTs": client_ts,
                "serverTs": server_ts,
                "onlineCount": state.clients.len(),
                "roomCount": state.rooms.len(),
            }));
        }
        "listRooms" => {
            if !rl(&client, "listRooms", 10, 10000) {
                return;
            }
            client.send_json(&json!({
                "t": "roomList",
                "rooms": state.serialize_public_rooms(),
                "onlineCount": state.clients.len(),
                "roomCount": state.count_visible_rooms(),
            }));
        }
        "createRoom" => handle_create_room(&state, &client, &msg),
        "joinRoom" => handle_join_room(&state, &client, &msg),
        "leaveRoom" => {
            state.leave_room(&client, false);
            client.send_json(&json!({ "t": "leftRoom" }));
        }
        "chat" => handle_chat(&state, &client, &msg),
        "swapSide" => handle_swap_side(&state, &client),
        "updateRoom" => handle_update_room(&state, &client, &msg),
        "setSongSelector" => handle_set_song_selector(&state, &client, &msg),
        "transferHost" => handle_transfer_host(&state, &client, &msg),
        "kickPlayer" => handle_kick_ban(&state, &client, &msg, false),
        "banPlayer" => handle_kick_ban(&state, &client, &msg, true),
        "setLobbyReady" => {
            if let Some(room_arc) = room_of(&state, &client) {
                let mut should_try_start = false;
                {
                    let mut room = room_arc.lock();
                    if !room.in_game {
                        if let Some(m) = room.members.get_mut(&client.id) {
                            if !m.is_spectator {
                                let ready_val = b(&msg, "ready");
                                m.lobby_ready = ready_val;
                                should_try_start = ready_val;
                                let st = state.serialize_room_state(&mut room);
                                state.broadcast_room(&room, &st, None);
                            }
                        }
                    }
                }
                if should_try_start {
                    try_auto_start_match(&state, &room_arc);
                }
            }
        }
        "lobbyPose" => {
            if !rl(&client, "lobbyPose", 36, 3000) {
                return;
            }
            if let Some(room_arc) = room_of(&state, &client) {
                let room = room_arc.lock();
                if room.in_game {
                    return;
                }
                let Some(m) = room.members.get(&client.id) else {
                    return;
                };
                if m.is_spectator {
                    return;
                }
                let dir = i(&msg, "dir");
                if dir < -1 || dir > 3 {
                    return;
                }
                state.broadcast_room(
                    &room,
                    &json!({ "t": "lobbyPose", "from": client.id, "dir": dir, "hold": b(&msg, "hold"), "miss": b(&msg, "miss") }),
                    Some(&client.id),
                );
            }
        }
        "voiceState" => {
            if let Some(room_arc) = room_of(&state, &client) {
                let mut resend_skins: Vec<Value> = Vec::new();
                {
                    let mut room = room_arc.lock();
                    let allow_skins = room.allow_skins;
                    let (prev_show, prev_hidden) = {
                        let Some(m) = room.members.get_mut(&client.id) else {
                            return;
                        };
                        let prev_show = m.show_custom_skins;
                        let prev_hidden = m.hidden_skin_ids.clone();
                        if let Some(v) = value_bool(&msg, "voiceEnabled") {
                            m.voice_enabled = v;
                        }
                        if let Some(v) = value_bool(&msg, "showCustomSkins") {
                            m.show_custom_skins = v;
                        }
                        let clean_vec = |key: &str| -> Option<Vec<String>> {
                            msg.get(key).and_then(Value::as_array).map(|arr| {
                                arr.iter()
                                    .take(16)
                                    .map(|v| {
                                        sanitize_text(
                                            &v.as_str()
                                                .map(|x| x.to_string())
                                                .unwrap_or_else(|| v.to_string()),
                                            32,
                                        )
                                    })
                                    .filter(|x| !x.is_empty())
                                    .collect()
                            })
                        };
                        if let Some(v) = clean_vec("mutedPeerIds") {
                            m.muted_peer_ids = v;
                        }
                        if let Some(v) = clean_vec("hiddenSkinIds") {
                            m.hidden_skin_ids = v;
                        }
                        if let Some(v) = clean_vec("pendingSkinIds") {
                            m.pending_skin_ids = v;
                        }
                        (prev_show, prev_hidden)
                    };
                    if allow_skins && !room.peer_skins.is_empty() {
                        let (now_show, now_hidden) = room
                            .members
                            .get(&client.id)
                            .map(|m| (m.show_custom_skins, m.hidden_skin_ids.clone()))
                            .unwrap_or((false, Vec::new()));
                        if now_show {
                            if !prev_show {
                                for pkg in room.peer_skins.values() {
                                    if pkg.owner_id != client.id
                                        && !now_hidden.iter().any(|h| h == &pkg.owner_id)
                                    {
                                        resend_skins.push(json!({
                                            "t": "peerSkinAvailable",
                                            "ownerId": pkg.owner_id,
                                            "skin": pkg.skin,
                                            "skinKey": pkg.skin_key,
                                            "files": pkg.files,
                                        }));
                                    }
                                }
                            } else {
                                for old_id in prev_hidden {
                                    if old_id != client.id
                                        && !now_hidden.iter().any(|h| h == &old_id)
                                    {
                                        if let Some(pkg) = room.peer_skins.get(&old_id) {
                                            resend_skins.push(json!({
                                                "t": "peerSkinAvailable",
                                                "ownerId": pkg.owner_id,
                                                "skin": pkg.skin,
                                                "skinKey": pkg.skin_key,
                                                "files": pkg.files,
                                            }));
                                        }
                                    }
                                }
                            }
                        }
                    }
                    let st = state.serialize_room_state(&mut room);
                    state.broadcast_room(&room, &st, None);
                }
                for pkt in resend_skins {
                    client.send_json(&pkt);
                }
            }
        }
        "voiceSpeak" => {
            if let Some(room_arc) = room_of(&state, &client) {
                let room = room_arc.lock();
                if room.members.contains_key(&client.id) {
                    let raw_lvl = msg.get("level").and_then(Value::as_f64).unwrap_or(0.0);
                    let lvl = if raw_lvl.is_finite() && raw_lvl > 0.0 {
                        ((raw_lvl * 100.0).round() / 100.0).min(1.0)
                    } else {
                        0.0
                    };
                    state.broadcast_room(
                        &room,
                        &json!({ "t": "voiceSpeak", "from": client.id, "level": lvl }),
                        Some(&client.id),
                    );
                }
            }
        }
        "lobbyEmote" => {
            if !rl(&client, "lobbyEmote", 16, 4000) {
                return;
            }
            if let Some(room_arc) = room_of(&state, &client) {
                let room = room_arc.lock();
                let Some(m) = room.members.get(&client.id) else {
                    return;
                };
                if m.is_spectator {
                    return;
                }
                let anim = sanitize_text(&s(&msg, "anim"), 48);
                if anim.is_empty() {
                    return;
                }
                state.broadcast_room(
                    &room,
                    &json!({ "t": "lobbyEmote", "from": client.id, "anim": anim }),
                    Some(&client.id),
                );
            }
        }
        "lobbyMove" => {
            if !rl(&client, "lobbyMove", 20, 3000) {
                return;
            }
            if let Some(room_arc) = room_of(&state, &client) {
                let mut room = room_arc.lock();
                if room.in_game {
                    return;
                }
                let Some(m) = room.members.get_mut(&client.id) else {
                    return;
                };
                if m.is_spectator {
                    return;
                }
                let ox = (msg.get("ox").and_then(Value::as_f64).unwrap_or(0.0).round() as i64)
                    .clamp(-420, 420) as f64;
                let oy = (msg.get("oy").and_then(Value::as_f64).unwrap_or(0.0).round() as i64)
                    .clamp(-240, 240) as f64;
                if m.lobby_ox == ox && m.lobby_oy == oy {
                    return;
                }
                m.lobby_ox = ox;
                m.lobby_oy = oy;
                state.broadcast_room(
                    &room,
                    &json!({ "t": "lobbyMove", "from": client.id, "ox": ox, "oy": oy }),
                    Some(&client.id),
                );
            }
        }
        "selectSong" => handle_select_song(&state, &client, &msg),
        "modStatus" => handle_mod_status(&state, &client, &msg),
        "resyncSong" => handle_resync_song(&state, &client),
        "modRequest" => handle_mod_request(&state, &client, &msg),
        "modAck" => handle_mod_ack(&state, &client, &msg),
        "modComplete" => handle_mod_complete(&state, &client, &msg),
        "p2pOffer" => handle_p2p_offer(&state, &client, &msg),
        "voiceOffer" => handle_voice_offer(&state, &client, &msg),
        "p2pFallback" => handle_p2p_fallback(&state, &client, &msg),
        "modSeedFallback" => handle_mod_seed_fallback(&state, &client, &msg),
        "peerSkinManifest" => handle_peer_skin_manifest(&state, &client, &msg),
        "requestPeerSkin" => handle_request_peer_skin(&state, &client, &msg),
        "p2pDropUrl" => handle_p2p_drop_url(&state, &client, &msg),
        "modCancel" => handle_mod_cancel(&state, &client, &msg),
        "startMatch" => handle_start_match(&state, &client, &msg),
        "playerReady" => handle_player_ready(&state, &client),
        "playerLoadFailed" => handle_player_load_failed(&state, &client, &msg),
        "noteHit" | "noteMiss" | "strumPlay" | "charPlay" => handle_gameplay(&state, &client, &msg),
        "clockSync" => handle_clock_sync(&state, &client, &msg),
        "mechKey" => handle_mech_key(&state, &client, &msg),
        "fpsUpdate" => handle_fps_update(&state, &client, &msg),
        "playerEnded" => handle_player_ended(&state, &client, &msg),
        "returnLobby" => handle_return_lobby(&state, &client),
        "wtReady" => {
            client.wt_ready.store(b(&msg, "ready"), Ordering::Relaxed);
        }
        "netAudit" => {
            if !rl(&client, "netAudit", 45, 60000) {
                return;
            }
            let ev: String = sanitize_text(&s(&msg, "ev"), 32)
                .chars()
                .filter(|c| c.is_ascii_alphanumeric() || *c == '_')
                .collect();
            let allowed = [
                "p2p_ok", "p2p_fallback_cloud", "p2p_cancelled_user",
                "cloud_ok", "cloud_failed", "cloud_cancelled_user",
                "voice_p2p_ok", "voice_p2p_recovered", "voice_ws_fallback",
            ];
            if !allowed.contains(&ev.as_str()) {
                return;
            }
            let who = if let Some(l) = client.account_lower() {
                let n = client.account_name();
                format!("@{}", if n.is_empty() { l } else { n })
            } else {
                format!("~{}", client.name())
            };
            let _ = state.accounts.add_net_audit(json!({
                "who": who,
                "ver": sanitize_text(&if s(&msg, "ver").is_empty() { client.version() } else { s(&msg, "ver") }, 24),
                "plat": sanitize_text(&if s(&msg, "plat").is_empty() { client.platform() } else { s(&msg, "plat") }, 24),
                "ev": ev,
                "role": sanitize_text(&s(&msg, "role"), 12),
                "mod": sanitize_text(&s(&msg, "mod"), 80),
                "song": sanitize_text(&s(&msg, "song"), 64),
                "room": sanitize_text(&if s(&msg, "room").is_empty() { client.room_id().unwrap_or_default() } else { s(&msg, "room") }, 12),
                "peer": sanitize_text(&s(&msg, "peer"), 28),
                "mb": msg.get("mb").cloned().unwrap_or(Value::Null),
                "sec": msg.get("sec").cloned().unwrap_or(Value::Null),
                "kbps": msg.get("kbps").cloned().unwrap_or(Value::Null),
                "re": sanitize_text(&s(&msg, "re"), 24),
                "afterCloud": b(&msg, "afterCloud"),
                "reason": sanitize_text(&s(&msg, "reason"), 160),
                "diag": sanitize_text(&s(&msg, "diag"), 180),
            }));
        }
        "p2pAutoReport" => {
            if !rl(&client, "p2pAutoRep", 4, 900000) || !ip_rl(&state, &client, "p2pAutoRep", 12, 86400000) {
                return;
            }
            let p_kind = sanitize_text(&if s(&msg, "kind").is_empty() { "p2p".into() } else { s(&msg, "kind") }, 20);
            let summary = sanitize_text(&s(&msg, "summary"), 260);
            let details: String = s(&msg, "details").chars().take(4000).collect::<String>().trim().to_string();
            if summary.chars().count() < 4 && details.chars().count() < 4 {
                return;
            }
            let reporter = if let Some(l) = client.account_lower() {
                format!("@{}", { let n = client.account_name(); if n.is_empty() { l } else { n } })
            } else {
                format!("~{}", client.name())
            };
            let saved = state.accounts.add_bug_report(json!({
                "id": format!("p2p_{}", make_id(8)),
                "reporter": reporter,
                "version": sanitize_text(&if s(&msg, "version").is_empty() { client.version() } else { s(&msg, "version") }, 40),
                "platform": sanitize_text(&if s(&msg, "platform").is_empty() { client.platform() } else { s(&msg, "platform") }, 64),
                "kind": format!("p2p_{}", p_kind),
                "comment": format!("[AUTO P2P] {}", summary),
                "crashLog": if details.is_empty() { summary.clone() } else { details },
            }));
            state.bug_reports.lock().insert(0, saved);
            state.bug_reports.lock().truncate(100);
        }
        "engineAutoReport" => {
            if !rl(&client, "engAutoRep", 6, 900000) || !ip_rl(&state, &client, "engAutoRep", 16, 86400000) {
                return;
            }
            let e_kind: String = sanitize_text(&s(&msg, "kind"), 20)
                .chars()
                .filter(|c| c.is_ascii_alphanumeric() || *c == '_' || *c == '-')
                .collect();
            let e_kind = if e_kind.is_empty() { "engine".into() } else { e_kind };
            let summary = sanitize_text(&s(&msg, "summary"), 260);
            let details: String = s(&msg, "details").chars().take(4000).collect::<String>().trim().to_string();
            if summary.chars().count() < 4 && details.chars().count() < 4 {
                return;
            }
            let sig = util::sha256_hex(&format!("{}|auto|{}|{}", client.ip, e_kind, summary.chars().take(140).collect::<String>()))[..16].to_string();
            let now = now_ms();
            {
                let mut dupes = state.bug_report_dupes.lock();
                if let Some(&prev) = dupes.get(&sig) {
                    if now - prev < 3_600_000 {
                        return;
                    }
                }
                if dupes.len() > 500 { dupes.clear(); }
                dupes.insert(sig, now);
            }
            let reporter = if let Some(l) = client.account_lower() {
                format!("@{}", { let n = client.account_name(); if n.is_empty() { l } else { n } })
            } else {
                format!("~{}", client.name())
            };
            let saved = state.accounts.add_bug_report(json!({
                "id": format!("auto_{}", make_id(8)),
                "reporter": reporter,
                "version": sanitize_text(&if s(&msg, "version").is_empty() { client.version() } else { s(&msg, "version") }, 40),
                "platform": sanitize_text(&if s(&msg, "platform").is_empty() { client.platform() } else { s(&msg, "platform") }, 64),
                "kind": format!("auto_{}", e_kind),
                "comment": format!("[AUTO {}] {}", e_kind.to_uppercase(), summary),
                "crashLog": if details.is_empty() { summary.clone() } else { details },
            }));
            state.bug_reports.lock().insert(0, saved);
            state.bug_reports.lock().truncate(100);
        }
        "uiSet" => {
            if !state.is_privileged_lower(client.account_lower().as_deref()) {
                return;
            }
            if s(&msg, "id") == "p_mode" {
                let next_val = b(&msg, "val");
                client.priv_active.store(next_val, Ordering::Relaxed);
                if let Some(lower) = client.account_lower() {
                    state.accounts.update_priv_active(&lower, next_val);
                    for other in state.get_online_clients_for_user(&lower) {
                        other.priv_active.store(next_val, Ordering::Relaxed);
                        state.push_client_ui_sync(&other);
                    }
                }
            }
        }
        "uiView" => {
            if !state.is_privileged_lower(client.account_lower().as_deref())
                || !client.priv_active.load(Ordering::Relaxed)
            {
                return;
            }
            if !rl(&client, "uiView", 25, 10000) {
                return;
            }
            client.send_json(&state.build_ui_view_payload(&s(&msg, "tab"), &s(&msg, "q"), ""));
        }
        "uiAct" => {
            if !state.is_privileged_lower(client.account_lower().as_deref())
                || !client.priv_active.load(Ordering::Relaxed)
            {
                return;
            }
            if !rl(&client, "uiAct", 25, 10000) {
                return;
            }
            handle_ui_act(state, client, msg).await;
        }
        "adminCloseRoom" => {
            if !state.is_privileged_lower(client.account_lower().as_deref())
                || !client.priv_active.load(Ordering::Relaxed)
            {
                return;
            }
            if !rl(&client, "uiAct", 25, 10000) {
                return;
            }
            let rid = sanitize_text(&s(&msg, "roomId"), 12).to_uppercase();
            let reason = sanitize_text(
                &if s(&msg, "reason").is_empty() {
                    "This room was closed by an administrator.".into()
                } else {
                    s(&msg, "reason")
                },
                180,
            );
            let actor = client.account_name();
            let actor = if actor.is_empty() { "admin" } else { actor.as_str() };
            let closed = state.force_close_room_by_id(&rid, &reason, actor);
            client.send_json(&json!({
                "t": "roomList",
                "rooms": state.serialize_public_rooms(),
                "onlineCount": state.get_unique_online_count(),
                "roomCount": state.count_visible_rooms(),
            }));
            match closed {
                Some(kicked) => {
                    client.send_json(&json!({
                        "t": "adminCloseRoomResult", "ok": true, "roomId": rid, "kickedCount": kicked,
                        "message": format!("Closed room [{}] ({} player(s) removed).", rid, kicked),
                    }));
                }
                None => {
                    client.send_json(&json!({
                        "t": "adminCloseRoomResult", "ok": false, "roomId": rid,
                        "message": "Room no longer exists.",
                    }));
                }
            }
        }
        _ => {}
    }
}

fn send_friends_null(state: &Arc<AppState>, client: &Arc<Client>) {
    let _ = state;
    client.send_json(&json!({
        "t": "friendsState", "loggedIn": false, "account": Value::Null,
        "friends": [], "incoming": [], "outgoing": [],
    }));
}

const MAX_GLOBAL_ROOMS: usize = 400;
const MAX_ROOM_PLAYERS: usize = 8;

fn mk_member(client: &Arc<Client>, is_host: bool, bf_side: bool, room_has_song: bool) -> Member {
    let name = client.name();
    let acc_lower = client.account_lower();
    let account_name = client.account_name();
    let mut m = Member::new(
        client.id.clone(),
        name,
        client.platform(),
        is_host,
        bf_side,
        client.skin(),
        acc_lower.is_some(),
        account_name,
    );
    m.allow_char_swap = client.allow_char_swap();
    m.mute_sing_sounds = client.mute_sing_sounds();
    m.voice_enabled = client.voice_enabled();
    m.lobby_ready = false;
    if !is_host && room_has_song {
        m.mod_state = "checking".into();
        m.mod_percent = 0;
    } else {
        m.mod_state = "ready".into();
        m.mod_percent = 100;
    }
    m
}

fn handle_create_room(state: &Arc<AppState>, client: &Arc<Client>, msg: &Value) {
    if !rl(client, "createRoom", 4, 60000) {
        client.send_json(&json!({
            "t": "error", "code": "RATE_LIMIT",
            "message": "Please wait a moment before creating another room.",
        }));
        return;
    }
    if state.rooms.len() >= MAX_GLOBAL_ROOMS {
        client.send_json(&json!({
            "t": "error", "code": "SERVER_FULL",
            "message": "Server room limit reached. Please try again shortly.",
        }));
        return;
    }
    let default_name = format!("{}'s Room", client.name());
    let mut room_name = sanitize_text(&s(msg, "roomName"), 36);
    if room_name.is_empty() {
        room_name = default_name.clone();
    }
    let room_name = if room_name.is_empty() {
        default_name
    } else {
        room_name
    };
    let norm = room_name.trim().to_lowercase();
    for existing in state.rooms.iter() {
        if existing.value().lock().name.trim().to_lowercase() == norm {
            client.send_json(&json!({
                "t": "error", "code": "ROOM_NAME_TAKEN",
                "message": "A room with that name already exists! Choose another name.",
            }));
            return;
        }
    }
    state.leave_room(client, true);
    let room_id = crate::state::make_room_code(&state.rooms);
    let password = sanitize_text(&s(msg, "password"), 24);
    let is_private = !password.is_empty();
    let no_fail = value_bool(msg, "noFail").unwrap_or(true);
    let allow_skins = value_bool(msg, "allowSkins").unwrap_or(true);
    let disable_modcharts = b(msg, "disableModcharts");
    let notes_only = b(msg, "notesOnly");
    let turn_countdown = value_bool(msg, "turnCountdown").unwrap_or(true);
    let fair_play_lock = value_bool(msg, "fairPlayLock").unwrap_or(true);
    let raw_sh = s(msg, "shadersPolicy").trim().to_lowercase();
    let shaders_policy = if raw_sh == "on" || raw_sh == "off" || raw_sh == "user" {
        raw_sh
    } else if b(msg, "disableShaders") {
        "off".to_string()
    } else {
        "on".to_string()
    };
    let disable_shaders = shaders_policy == "off";
    let scope = s(msg, "hostNoteColorScope");
    let host_note_color_scope = if scope == "Mods Only" || scope == "Base Game Only" {
        scope
    } else {
        "All".to_string()
    };
    let sync_mode = if s(msg, "syncMode") == "full" {
        "full"
    } else {
        "song"
    };
    let stream_optimized = b(msg, "streamOptimized");
    let stream_opt_extreme = stream_optimized && b(msg, "streamOptExtreme");
    let win_condition = match s(msg, "winCondition").as_str() {
        "accuracy" => "accuracy",
        "misses" => "misses",
        _ => "score",
    }
    .to_string();
    let mut req_max = value_i64(msg, "maxPlayers").unwrap_or(MAX_ROOM_PLAYERS as i64);
    if req_max < 2 {
        req_max = 2;
    }
    if req_max > MAX_ROOM_PLAYERS as i64 {
        req_max = MAX_ROOM_PLAYERS as i64;
    }
    let max_players = req_max as usize;
    let side_mode = match s(msg, "sideMode").as_str() {
        "bf" => "bf",
        "dad" => "dad",
        _ => "auto",
    }
    .to_string();
    let version = util::normalize_client_version(&client.version());
    let room = Room {
        id: room_id.clone(),
        name: room_name,
        version,
        host_id: client.id.clone(),
        song_selector_id: client.id.clone(),
        song_provider_id: client.id.clone(),
        is_private,
        password,
        max_players,
        no_fail,
        allow_skins,
        disable_modcharts,
        notes_only,
        turn_countdown,
        fair_play_lock,
        disable_shaders,
        shaders_policy,
        side_mode,
        has_modchart: false,
        modchart_info: String::new(),
        host_disable_note_rgb: b(msg, "hostDisableNoteRGB"),
        host_disable_note_rgb_pixel: b(msg, "hostDisableNoteRGBPixel"),
        host_colorless_notes: b(msg, "hostColorlessNotes"),
        host_disable_splash_rgb: b(msg, "hostDisableSplashRGB"),
        host_note_color_scope,
        win_condition,
        sync_mode: sync_mode.to_string(),
        stream_optimized,
        stream_opt_extreme,
        diff_list: vec!["Easy".into(), "Normal".into(), "Hard".into()],
        diff: "Hard".into(),
        created_at: now_ms(),
        ..Room::default()
    };
    let mut room = room;
    room.members
        .insert(client.id.clone(), mk_member(client, true, true, false));
    state
        .rooms
        .insert(room_id.clone(), Arc::new(Mutex::new(room)));
    client.set_room_id(Some(room_id.clone()));
    if let Some(lower) = client.account_lower() {
        state.notify_friends_of_user(&lower);
    }
    let (wt_ep, wt_ticket, wt_cert) = state.wt_join_fields(&room_id, &client.id);
    let mut joined = json!({
        "t": "roomJoined",
        "roomId": room_id,
        "isHost": true,
        "netPolicy": state.wt_cfg.read().net_policy.to_json(),
    });
    if let Some(ep) = wt_ep { joined["wtEndpoint"] = json!(ep); }
    if let Some(tk) = wt_ticket { joined["wtTicket"] = json!(tk); }
    if let Some(ch) = wt_cert { joined["wtCertSha256"] = json!(ch); }
    if let Some(dt) = state.drop_upload_token(&client.id) { joined["dropUploadToken"] = json!(dt); }
    client.send_json(&joined);
    if let Some(room_arc) = state.rooms.get(&room_id).map(|r| r.clone()) {
        state.broadcast_room_state(&room_arc);
        let mut room = room_arc.lock();
        state.push_system_chat(
            &mut room,
            &format!(
                "Room {} created (max {} players). Share the code to invite friends!",
                room_id, max_players
            ),
        );
    }
}

fn handle_join_room(state: &Arc<AppState>, client: &Arc<Client>, msg: &Value) {
    let code = sanitize_text(&s(msg, "roomId"), 16).to_uppercase();
    let Some(room_arc) = state.rooms.get(&code).map(|r| r.clone()) else {
        client.send_json(&json!({
            "t": "error", "code": "ROOM_NOT_FOUND",
            "message": format!("Room \"{}\" not found.", code),
        }));
        return;
    };
    {
        let room = room_arc.lock();
        let room_ver = util::normalize_client_version(&room.version);
        let client_ver = util::normalize_client_version(&client.version());
        let is_admin_bypass = state.is_privileged_lower(client.account_lower().as_deref());
        if !is_admin_bypass
            && !room_ver.is_empty()
            && !client_ver.is_empty()
            && room_ver != client_ver
            && !(util::is_supported_client_version(&room_ver)
                && util::is_supported_client_version(&client_ver))
        {
            client.send_json(&json!({
                "t": "error", "code": "VERSION_MISMATCH",
                "message": format!(
                    "Version mismatch: this room is on {}, but your game is on {}.",
                    room_ver, client_ver
                ),
            }));
            return;
        }
        let pass = sanitize_text(&s(msg, "password"), 24);
        if !room.password.is_empty() && pass != room.password {
            client.send_json(&json!({
                "t": "error", "code": "WRONG_PASSWORD",
                "message": "Incorrect room password.",
            }));
            return;
        }
        if room.in_game {
            client.send_json(&json!({
                "t": "error", "code": "MATCH_IN_PROGRESS",
                "message": "Match already in progress. Wait for it to finish.",
            }));
            return;
        }
        let ban_user = client.account_name().trim().to_lowercase();
        let ban_ip = client.ip.trim();
        if room.banned_keys.contains(&format!("id:{}", client.id))
            || (!ban_user.is_empty() && room.banned_keys.contains(&format!("u:{}", ban_user)))
            || (!ban_ip.is_empty() && room.banned_keys.contains(&format!("ip:{}", ban_ip)))
        {
            client.send_json(&json!({
                "t": "error", "code": "ROOM_BANNED",
                "message": "You are banned from this room.",
            }));
            return;
        }
        let my_user = client.account_name().trim().to_lowercase();
        if !my_user.is_empty() {
            let already = room
                .members
                .values()
                .any(|m| m.id != client.id && m.username.trim().to_lowercase() == my_user);
            if already {
                client.send_json(&json!({
                    "t": "error", "code": "ALREADY_IN_ROOM",
                    "message": "You are already in this room on another device.",
                }));
                return;
            }
        }
        let active_before = room.members.values().filter(|m| !m.is_spectator).count();
        if active_before >= room.max_players {
            client.send_json(&json!({
                "t": "error", "code": "ROOM_FULL",
                "message": format!("Room is full ({}/{}).", active_before, room.max_players),
            }));
            return;
        }
    }
    state.leave_room(client, true);
    let mut room = room_arc.lock();
    let active: Vec<&Member> = room.members.values().filter(|m| !m.is_spectator).collect();
    if active.len() >= room.max_players {
        client.send_json(&json!({
            "t": "error", "code": "ROOM_FULL",
            "message": format!("Room is full ({}/{}).", active.len(), room.max_players),
        }));
        return;
    }
    let bf_count = active.iter().filter(|m| m.bf_side).count();
    let dad_count = active.len() - bf_count;
    let bf_side = match room.side_mode.as_str() {
        "bf" => true,
        "dad" => false,
        _ => bf_count < dad_count,
    };
    let room_has_song = !room.song.is_empty();
    room.members.insert(
        client.id.clone(),
        mk_member(client, false, bf_side, room_has_song),
    );
    if room.song_provider_id.is_empty()
        || !room.members.contains_key(&room.song_provider_id)
        || room.song_provider_id == client.id
    {
        let fb = AppState::pick_fallback_song_provider(&room, &client.id);
        if !fb.is_empty() {
            room.song_provider_id = fb;
        }
    }
    client.set_room_id(Some(room.id.clone()));
    let notify_lower = client.account_lower();
    let (wt_ep, wt_ticket, wt_cert) = state.wt_join_fields(&room.id, &client.id);
    let mut joined = json!({
        "t": "roomJoined",
        "roomId": room.id,
        "isHost": false,
        "netPolicy": state.wt_cfg.read().net_policy.to_json(),
    });
    if let Some(ep) = wt_ep { joined["wtEndpoint"] = json!(ep); }
    if let Some(tk) = wt_ticket { joined["wtTicket"] = json!(tk); }
    if let Some(ch) = wt_cert { joined["wtCertSha256"] = json!(ch); }
    if let Some(dt) = state.drop_upload_token(&client.id) { joined["dropUploadToken"] = json!(dt); }
    client.send_json(&joined);
    for old in &room.chat {
        client.send_json(old);
    }
    let state_val = state.serialize_room_state(&mut room);
    state.broadcast_room(&room, &state_val, None);
    let display = {
        let m = room.members.get(&client.id);
        state.get_member_display_name(&room, m)
    };
    state.push_system_chat(&mut room, &format!("{} joined the room.", display));
    if !room.song.is_empty() {
        state.send_manifest_to_client(&room, client);
    }
    if !room.peer_skins.is_empty() && room.allow_skins {
        for pkg in room.peer_skins.values() {
            if pkg.owner_id != client.id {
                client.send_json(&json!({
                    "t": "peerSkinAvailable",
                    "ownerId": pkg.owner_id,
                    "skin": pkg.skin,
                    "skinKey": pkg.skin_key,
                    "files": pkg.files,
                }));
            }
        }
    }
    drop(room);
    if let Some(lower) = notify_lower {
        state.notify_friends_of_user(&lower);
    }
}

fn handle_chat(state: &Arc<AppState>, client: &Arc<Client>, msg: &Value) {
    if !rl(client, "chat", 5, 5000) {
        client.send_json(&json!({
            "t": "error", "code": "RATE_LIMIT",
            "message": "Chat rate limit reached. Slow down!",
        }));
        return;
    }
    let Some(room_arc) = room_of(state, client) else {
        return;
    };
    let mut room = room_arc.lock();
    if !room.members.contains_key(&client.id) {
        return;
    }
    let raw = sanitize_text(&s(msg, "text"), 1600);
    let words: Vec<&str> = raw.split_whitespace().collect();
    let text = if words.len() > 200 {
        let mut joined = words[..200].join(" ");
        if joined.chars().count() > 1600 {
            joined = joined.chars().take(1600).collect();
        }
        joined
    } else {
        raw
    };
    if text.is_empty() {
        return;
    }
    state.assign_room_display_names(&mut room);
    let member = room.members.get(&client.id).cloned();
    let is_account = member
        .as_ref()
        .map(|m| m.is_account)
        .unwrap_or_else(|| client.account_lower().is_some());
    let name = member
        .as_ref()
        .map(|m| m.name.clone())
        .unwrap_or_else(|| client.name());
    let display_name = state.get_member_display_name(&room, member.as_ref());
    let chat_obj = json!({
        "t": "chat",
        "from": client.id,
        "name": name,
        "displayName": display_name,
        "isAccount": is_account,
        "text": text,
        "system": false,
        "ts": now_ms(),
    });
    room.chat.push_back(chat_obj.clone());
    while room.chat.len() > 100 {
        room.chat.pop_front();
    }
    state.broadcast_room(&room, &chat_obj, None);
}

fn handle_swap_side(state: &Arc<AppState>, client: &Arc<Client>) {
    let Some(room_arc) = room_of(state, client) else {
        return;
    };
    let mut room = room_arc.lock();
    if room.in_game || room.side_mode == "bf" || room.side_mode == "dad" {
        return;
    }
    let Some(m) = room.members.get_mut(&client.id) else {
        return;
    };
    if m.is_spectator {
        return;
    }
    m.bf_side = !m.bf_side;
    AppState::reassign_slots(&mut room);
    let st = state.serialize_room_state(&mut room);
    state.broadcast_room(&room, &st, None);
}

fn reset_room_swarm(room: &mut Room) {
    room.verified_seeders.clear();
    room.seed_waiters.clear();
    room.direct_host_only_guests.clear();
    room.p2p_blocked_pairs.clear();
}

fn handle_update_room(state: &Arc<AppState>, client: &Arc<Client>, msg: &Value) {
    let Some(room_arc) = room_of(state, client) else {
        return;
    };
    let mut room = room_arc.lock();
    if room.host_id != client.id || room.in_game {
        return;
    }
    if let Some(v) = value_bool(msg, "isPrivate") {
        room.is_private = v;
    }
    if let Some(v) = value_bool(msg, "noFail") {
        room.no_fail = v;
    }
    if let Some(v) = value_bool(msg, "allowSkins") {
        room.allow_skins = v;
    }
    if let Some(v) = value_bool(msg, "disableModcharts") {
        room.disable_modcharts = v;
    }
    if let Some(v) = value_bool(msg, "notesOnly") {
        room.notes_only = v;
    }
    if let Some(v) = value_bool(msg, "turnCountdown") {
        room.turn_countdown = v;
    }
    if let Some(v) = value_bool(msg, "fairPlayLock") {
        room.fair_play_lock = v;
    }
    if msg.get("shadersPolicy").and_then(Value::as_str).is_some() {
        let sp = s(msg, "shadersPolicy").trim().to_lowercase();
        if sp == "user" || sp == "on" || sp == "off" {
            room.shaders_policy = sp.clone();
            room.disable_shaders = sp == "off";
        }
    } else if let Some(v) = value_bool(msg, "disableShaders") {
        room.disable_shaders = v;
        room.shaders_policy = if v { "off".into() } else { "on".into() };
    }
    let side = s(msg, "sideMode");
    if side == "auto" || side == "bf" || side == "dad" {
        room.side_mode = side;
        state.enforce_room_side_mode(&mut room);
    }
    if let Some(v) = value_bool(msg, "hostDisableNoteRGB") {
        room.host_disable_note_rgb = v;
    }
    if let Some(v) = value_bool(msg, "hostDisableNoteRGBPixel") {
        room.host_disable_note_rgb_pixel = v;
    }
    if let Some(v) = value_bool(msg, "hostColorlessNotes") {
        room.host_colorless_notes = v;
    }
    if let Some(v) = value_bool(msg, "hostDisableSplashRGB") {
        room.host_disable_splash_rgb = v;
    }
    let scope = s(msg, "hostNoteColorScope");
    if scope == "All" || scope == "Mods Only" || scope == "Base Game Only" {
        room.host_note_color_scope = scope;
    }
    if let Some(n) = msg.get("overchart").and_then(Value::as_f64) {
        if n.is_finite() {
            let v = n.round() as i64;
            room.overchart = if (1..=3).contains(&v) { v } else { 0 };
        }
    }
    let prev_mode = format!(
        "{}|{}|{}",
        room.sync_mode, room.stream_optimized as u8, room.stream_opt_extreme as u8
    );
    if let Some(v) = value_bool(msg, "streamOptimized") {
        room.stream_optimized = v;
    }
    if let Some(v) = value_bool(msg, "streamOptExtreme") {
        room.stream_opt_extreme = room.stream_optimized && v;
    }
    if !room.stream_optimized {
        room.stream_opt_extreme = false;
    }
    let sm = s(msg, "syncMode");
    if sm == "full" || sm == "song" {
        room.sync_mode = sm;
    }
    let next_mode = format!(
        "{}|{}|{}",
        room.sync_mode, room.stream_optimized as u8, room.stream_opt_extreme as u8
    );
    let mut cancelled_transfers = false;
    if prev_mode != next_mode {
        let rid = room.id.clone();
        state.cancel_transfers_for_room_no_drain(&rid, "settings_changed");
        reset_room_swarm(&mut room);
        cancelled_transfers = true;
    }
    let wc = s(msg, "winCondition");
    if wc == "score" || wc == "accuracy" || wc == "misses" {
        room.win_condition = wc;
    }
    if let Some(n) = msg.get("maxPlayers").and_then(Value::as_f64) {
        let v = (n.round() as i64).clamp(2, MAX_ROOM_PLAYERS as i64);
        room.max_players = v as usize;
    }
    if msg.get("roomName").and_then(Value::as_str).is_some() {
        let nm = sanitize_text(&s(msg, "roomName"), 36);
        if !nm.is_empty() {
            room.name = nm;
        }
    }
    if msg.get("password").and_then(Value::as_str).is_some() {
        let next_pass = sanitize_text(&s(msg, "password"), 24);
        room.is_private = !next_pass.is_empty();
        if next_pass != room.password {
            let had = !room.password.is_empty();
            room.password = next_pass;
            if !room.password.is_empty() {
                state.push_system_chat(
                    &mut room,
                    if had {
                        "Host updated the room password."
                    } else {
                        "Host set a room password."
                    },
                );
            } else if had {
                state.push_system_chat(
                    &mut room,
                    "Host removed the room password (room is now open).",
                );
            }
        }
    }
    let st = state.serialize_room_state(&mut room);
    state.broadcast_room(&room, &st, None);
    drop(room);
    if cancelled_transfers {
        state.drain_transfer_queue();
    }
}

fn handle_set_song_selector(state: &Arc<AppState>, client: &Arc<Client>, msg: &Value) {
    let Some(room_arc) = room_of(state, client) else {
        return;
    };
    let mut room = room_arc.lock();
    if room.host_id != client.id || room.in_game {
        return;
    }
    let target_id = sanitize_text(&s(msg, "targetId"), 32);
    if target_id.is_empty() || target_id == room.host_id || target_id == room.song_selector_id {
        room.song_selector_id = room.host_id.clone();
        state.push_system_chat(
            &mut room,
            &format!("{} reclaimed Song Selector.", client.name()),
        );
    } else {
        let Some(target) = room.members.get(&target_id) else {
            return;
        };
        if target.is_spectator {
            return;
        }
        let target_name = target.name.clone();
        room.song_selector_id = target_id;
        state.push_system_chat(
            &mut room,
            &format!("{} gave Song Picker to {}.", client.name(), target_name),
        );
    }
    let st = state.serialize_room_state(&mut room);
    state.broadcast_room(&room, &st, None);
}

fn handle_transfer_host(state: &Arc<AppState>, client: &Arc<Client>, msg: &Value) {
    let Some(room_arc) = room_of(state, client) else {
        return;
    };
    let mut room = room_arc.lock();
    if room.host_id != client.id || room.in_game {
        return;
    }
    let target_id = sanitize_text(&s(msg, "targetId"), 32);
    if target_id.is_empty() || target_id == room.host_id {
        return;
    }
    let Some(target) = room.members.get(&target_id) else {
        return;
    };
    if target.is_spectator {
        return;
    }
    let target_name = target.name.clone();
    let was_host_selector = room.song_selector_id == room.host_id;
    let prev_host_id = room.host_id.clone();
    if let Some(prev) = room.members.get_mut(&prev_host_id) {
        prev.is_host = false;
    }
    if let Some(t) = room.members.get_mut(&target_id) {
        t.is_host = true;
    }
    room.host_id = target_id;
    if was_host_selector {
        room.song_selector_id = room.host_id.clone();
    }
    state.push_system_chat(
        &mut room,
        &format!("{} transferred Host to {}.", client.name(), target_name),
    );
    let st = state.serialize_room_state(&mut room);
    state.broadcast_room(&room, &st, None);
}

fn handle_kick_ban(state: &Arc<AppState>, client: &Arc<Client>, msg: &Value, ban: bool) {
    let Some(room_arc) = room_of(state, client) else {
        return;
    };
    let mut room = room_arc.lock();
    if room.host_id != client.id {
        return;
    }
    if room.in_game {
        client.send_json(&json!({
            "t": "error", "code": "MATCH_IN_PROGRESS",
            "message": if ban {
                "Cannot ban players during an active match."
            } else {
                "Cannot kick players during an active match."
            },
        }));
        return;
    }
    let target_id = sanitize_text(&s(msg, "targetId"), 32);
    if target_id.is_empty() || target_id == client.id {
        return;
    }
    let Some(target_member) = room.members.get(&target_id) else {
        return;
    };
    let target_name = target_member.name.clone();
    let t_user_lower = target_member.name.trim().to_lowercase();
    let target_client = state.clients.get(&target_id).map(|c| c.clone());
    if ban {
        room.banned_keys.insert(format!("id:{}", target_id));
        let t_user = t_user_lower.clone();
        if !t_user.is_empty() {
            room.banned_keys.insert(format!("u:{}", t_user));
        }
        if let Some(tc) = &target_client {
            if !tc.ip.is_empty() {
                room.banned_keys.insert(format!("ip:{}", tc.ip));
            }
        }
    }
    state.cancel_transfers_for_client_locked(
        &mut room,
        &target_id,
        if ban { "banned" } else { "kicked" },
    );
    room.peer_skins.remove(&target_id);
    room.members.remove(&target_id);
    if let Some(tc) = &target_client {
        tc.set_room_id(None);
        tc.send_json(&json!({
            "t": "kicked",
            "banned": ban,
            "reason": format!(
                "You were {} from this room by {}.",
                if ban { "banned" } else { "kicked" },
                client.name()
            ),
        }));
    }
    if room.song_selector_id == target_id {
        room.song_selector_id = room.host_id.clone();
    }
    state.push_system_chat(
        &mut room,
        &format!(
            "{} was {} from the room by {}.",
            target_name,
            if ban { "banned" } else { "kicked" },
            client.name()
        ),
    );
    let st = state.serialize_room_state(&mut room);
    state.broadcast_room(&room, &st, None);
    drop(room);
    state.drain_transfer_queue();
    try_auto_start_match(state, &room_arc);
}

fn handle_select_song(state: &Arc<AppState>, client: &Arc<Client>, msg: &Value) {
    if !rl(client, "selectSong", 6, 15000) {
        client.send_json(&json!({
            "t": "error", "code": "RATE_LIMIT",
            "message": "Switching songs too fast. Wait a few seconds.",
        }));
        return;
    }
    let Some(room_arc) = room_of(state, client) else {
        return;
    };
    let mut room = room_arc.lock();
    let can_pick = room.host_id == client.id || room.song_selector_id == client.id;
    let picker_in_match = room.in_game
        && room
            .members
            .get(&client.id)
            .map(|m| !m.ended && !m.left_match && !m.is_spectator)
            .unwrap_or(false);
    if !can_pick || picker_in_match {
        return;
    }
    let rid = room.id.clone();
    state.cancel_transfers_for_room_no_drain(&rid, "song_changed");
    reset_room_swarm(&mut room);
    let prev_song_id = format!(
        "{}::{}::{}::{}",
        room.mod_folder, room.song_path, room.song, room.is_base_song as u8
    );
    let prev_diff = room.diff.clone();
    let prev_voice_track = room.voice_track.clone();
    let prev_port_keys = room.port_keys;
    let prev_overchart = room.overchart;
    let prev_sync_mode = room.sync_mode.clone();
    let prev_stream_opt = room.stream_optimized;
    let prev_stream_ext = room.stream_opt_extreme;
    room.song_provider_id = client.id.clone();
    room.song = sanitize_text(&s(msg, "song"), 96);
    room.song_path = sanitize_text(&s(msg, "songPath"), 96);
    let diff = sanitize_text(&s(msg, "diff"), 32);
    room.diff = if diff.is_empty() { "Hard".into() } else { diff };
    room.diff_list = match msg.get("diffList").and_then(Value::as_array) {
        Some(arr) => arr
            .iter()
            .take(16)
            .map(|d| {
                sanitize_text(
                    &d.as_str()
                        .map(|x| x.to_string())
                        .unwrap_or_else(|| d.to_string()),
                    32,
                )
            })
            .filter(|d| !d.is_empty())
            .collect(),
        None => vec!["Easy".into(), "Normal".into(), "Hard".into()],
    };
    room.mod_folder = sanitize_text(&s(msg, "modFolder"), 96);
    let mt = sanitize_text(&s(msg, "modTitle"), 96);
    room.mod_title = if mt.is_empty() {
        if room.mod_folder.is_empty() {
            "Base Game".into()
        } else {
            room.mod_folder.clone()
        }
    } else {
        mt
    };
    room.week_name = sanitize_text(&s(msg, "weekName"), 96);
    room.is_base_song = b(msg, "isBaseSong");
    let next_song_id = format!(
        "{}::{}::{}::{}",
        room.mod_folder, room.song_path, room.song, room.is_base_song as u8
    );
    if prev_song_id != next_song_id {
        for m in room.members.values_mut() {
            m.lobby_ox = 0.0;
            m.lobby_oy = 0.0;
        }
    }
    room.is_codename = b(msg, "isCodename");
    room.is_vslice = b(msg, "isVSlice");
    room.voice_track = sanitize_text(&s(msg, "voiceTrack"), 32).to_lowercase();
    let raw_pk = msg.get("portKeys").and_then(Value::as_f64).unwrap_or(0.0);
    let pk = if raw_pk.is_finite() {
        raw_pk.round() as i64
    } else {
        0
    };
    room.port_keys = if (1..=9).contains(&pk) { pk } else { 0 };
    let raw_oc = msg.get("overchart").and_then(Value::as_f64).unwrap_or(0.0);
    let oc = if raw_oc.is_finite() {
        raw_oc.round() as i64
    } else {
        0
    };
    room.overchart = if (1..=3).contains(&oc) { oc } else { 0 };
    room.has_modchart = b(msg, "hasModchart");
    room.modchart_info = sanitize_text(&s(msg, "modchartInfo"), 96);
    room.mirror_url = util::sanitize_external_mirror_url(&s(msg, "mirrorUrl"));
    let raw_dl = s(msg, "mirrorDlUrl");
    let raw_dl_trim = raw_dl.trim();
    if let Ok(re) = regex::Regex::new(r"(?i)^https?://(?:www\.)?gamebanana\.com/dl/(\d{1,12})(?:[?#].*)?$") {
        if let Some(cap) = re.captures(raw_dl_trim) {
            room.mirror_dl_url = format!("https://gamebanana.com/dl/{}", &cap[1]);
        } else if raw_dl_trim.contains("drive.google.com") {
            room.mirror_dl_url = crate::competitive::sanitize_mirror_url(raw_dl_trim);
        } else {
            room.mirror_dl_url.clear();
        }
    } else {
        room.mirror_dl_url.clear();
    }
    room.chart_hash = crate::competitive::normalize_sha256(&s(msg, "chartHash"));
    let sm = s(msg, "syncMode");
    if sm == "full" || sm == "song" {
        room.sync_mode = sm;
    }
    if let Some(v) = value_bool(msg, "streamOptimized") {
        room.stream_optimized = v;
    }
    if let Some(v) = value_bool(msg, "streamOptExtreme") {
        room.stream_opt_extreme = room.stream_optimized && v;
    }
    if !room.stream_optimized {
        room.stream_opt_extreme = false;
    }
    let mut clean_manifest: Vec<ManifestEntry> = Vec::new();
    let mut total: u64 = 0;
    if let Some(arr) = msg.get("manifest").and_then(Value::as_array) {
        for entry in arr {
            if clean_manifest.len() >= util::MAX_MANIFEST_FILES {
                break;
            }
            let Some(p) = entry.get("p").and_then(Value::as_str) else {
                continue;
            };
            if !util::is_safe_manifest_path(p) {
                continue;
            }
            let size = match entry.get("s") {
                Some(Value::Number(n)) => n.as_u64().unwrap_or(0),
                Some(Value::String(v)) => v.trim().parse::<u64>().unwrap_or(0),
                _ => 0,
            };
            if size > util::MAX_SINGLE_FILE_BYTES {
                continue;
            }
            if total.saturating_add(size) > util::MAX_MANIFEST_TOTAL_BYTES {
                continue;
            }
            let c = entry
                .get("c")
                .and_then(Value::as_str)
                .map(|x| x.chars().take(16).collect::<String>())
                .unwrap_or_default();
            clean_manifest.push(ManifestEntry {
                p: p.to_string(),
                s: size,
                c,
            });
            total += size;
        }
    }
    let prev_non_skin_sig: String = room
        .manifest
        .iter()
        .filter(|e| !e.p.to_lowercase().starts_with("_online_skins/"))
        .map(|e| format!("{}|{}|{}", e.p, e.s, e.c))
        .collect::<Vec<_>>()
        .join("\n");
    room.manifest = clean_manifest;
    room.manifest_total_bytes = total;
    let next_non_skin_sig: String = room
        .manifest
        .iter()
        .filter(|e| !e.p.to_lowercase().starts_with("_online_skins/"))
        .map(|e| format!("{}|{}|{}", e.p, e.s, e.c))
        .collect::<Vec<_>>()
        .join("\n");
    let same_song_and_mode = prev_song_id == next_song_id
        && prev_diff == room.diff
        && prev_voice_track == room.voice_track
        && prev_port_keys == room.port_keys
        && prev_overchart == room.overchart
        && prev_sync_mode == room.sync_mode
        && prev_stream_opt == room.stream_optimized
        && prev_stream_ext == room.stream_opt_extreme;
    let is_skin_only_refresh = same_song_and_mode
        && (b(msg, "isSkinRefresh") || (!prev_non_skin_sig.is_empty() && prev_non_skin_sig == next_non_skin_sig));
    let provider_id = room.song_provider_id.clone();
    for m in room.members.values_mut() {
        if !is_skin_only_refresh {
            m.lobby_ready = false;
        }
        if m.id == provider_id {
            m.mod_state = "ready".into();
            m.mod_percent = 100;
            m.mod_missing_files = 0;
            m.mod_missing_bytes = 0;
        } else if !is_skin_only_refresh || m.mod_state != "ready" {
            m.mod_state = "checking".into();
            m.mod_percent = 0;
            m.mod_missing_files = 0;
            m.mod_missing_bytes = 0;
        }
    }
    let st = state.serialize_room_state(&mut room);
    state.broadcast_room(&room, &st, None);
    let member_ids: Vec<String> = room.members.keys().cloned().collect();
    let song_name = room.song.clone();
    let diff_name = room.diff.clone();
    let is_base = room.is_base_song;
    let mod_title = room.mod_title.clone();
    let in_game = room.in_game;
    for cid in member_ids {
        if cid == provider_id {
            continue;
        }
        if let Some(gc) = state.clients.get(&cid).map(|c| c.clone()) {
            state.send_manifest_to_client(&room, &gc);
        }
    }
    if !in_game && !is_skin_only_refresh {
        let mode_tag = if is_base {
            "Base Game".to_string()
        } else {
            mod_title
        };
        state.push_system_chat(
            &mut room,
            &format!(
                "{} selected: {} [{}] ({})",
                client.name(),
                song_name,
                diff_name,
                mode_tag
            ),
        );
    }
    drop(room);
    state.drain_transfer_queue();
}

fn pick_idle_seeder(
    state: &AppState,
    room: &Room,
    guest_id: &str,
    exclude: Option<&std::collections::HashSet<String>>,
    ignore_direct_only: bool,
) -> Option<String> {
    if room.verified_seeders.is_empty() {
        return None;
    }
    let direct_only = !ignore_direct_only && room.direct_host_only_guests.contains(guest_id);
    if direct_only {
        return None;
    }
    for sid in &room.verified_seeders {
        if sid == guest_id || exclude.map(|e| e.contains(sid)).unwrap_or(false) {
            continue;
        }
        let Some(mem) = room.members.get(sid) else {
            continue;
        };
        if mem.is_spectator {
            continue;
        }
        if state.clients.get(sid).is_none() {
            continue;
        }
        if room
            .p2p_blocked_pairs
            .contains(&format!("{}->{}", sid, guest_id))
        {
            continue;
        }
        let active = state
            .transfers
            .lock()
            .transfers
            .values()
            .filter(|t| !t.queued && !t.is_peer_skin && t.host_id == *sid)
            .count();
        if active >= HOST_DIRECT_SLOTS_BEFORE_SEED {
            continue;
        }
        return Some(sid.clone());
    }
    None
}

fn wake_seed_waiters(state: &Arc<AppState>, room_arc: &Arc<Mutex<Room>>) {
    let waiters: Vec<SeedWaiter> = {
        let mut room = room_arc.lock();
        room.seed_waiters.drain().map(|(_, w)| w).collect()
    };
    if waiters.is_empty() {
        return;
    }
    for waiter in waiters {
        let mut tr = waiter.tr;
        let Some(guest) = state.clients.get(&tr.guest_id).map(|c| c.clone()) else {
            continue;
        };
        let seeder = {
            let room = room_arc.lock();
            if !room.members.contains_key(&tr.guest_id) {
                continue;
            }
            pick_idle_seeder(state, &room, &tr.guest_id, None, false)
        };
        if let Some(sid) = seeder {
            tr.host_id = sid;
            tr.is_guest_seed = true;
        } else {
            let prov = {
                let room = room_arc.lock();
                room.song_provider_id.clone()
            };
            if prov.is_empty() || prov == tr.guest_id || !state.clients.contains_key(&prov) {
                continue;
            }
            tr.host_id = prov;
            tr.is_guest_seed = false;
        }
        tr.queued = false;
        state.dispatch_transfer(room_arc, tr, &guest.id);
    }
}

fn handle_mod_status(state: &Arc<AppState>, client: &Arc<Client>, msg: &Value) {
    let Some(room_arc) = room_of(state, client) else {
        return;
    };
    let mut room = room_arc.lock();
    let Some(m) = room.members.get_mut(&client.id) else {
        return;
    };
    let st = s(msg, "state");
    let allowed = [
        "ready",
        "checking",
        "need_confirm",
        "downloading",
        "missing_base",
        "declined",
        "error",
    ];
    let st = if allowed.contains(&st.as_str()) {
        st
    } else {
        "checking".to_string()
    };
    m.mod_state = st.clone();
    if let Some(n) = msg.get("percent").and_then(Value::as_f64) {
        m.mod_percent = n.round().clamp(0.0, 100.0) as i64;
    }
    if let Some(n) = msg.get("missingFiles").and_then(Value::as_f64) {
        m.mod_missing_files = n.round().max(0.0) as i64;
    }
    if let Some(n) = msg.get("missingBytes").and_then(Value::as_f64) {
        m.mod_missing_bytes = n.round().max(0.0) as i64;
    }
    if st == "ready" {
        m.mod_percent = 100;
        m.mod_missing_files = 0;
        m.mod_missing_bytes = 0;
        let provider = room.song_provider_id.clone();
        if !room.is_base_song
            && !room.manifest.is_empty()
            && client.can_seed()
            && client.id != provider
        {
            room.verified_seeders.insert(client.id.clone());
        }
    }
    let state_val = state.serialize_room_state(&mut room);
    state.broadcast_room(&room, &state_val, None);
    drop(room);
    wake_seed_waiters(state, &room_arc);
    if st == "ready" {
        try_auto_start_match(state, &room_arc);
    }
}

fn handle_resync_song(state: &Arc<AppState>, client: &Arc<Client>) {
    if !rl(client, "resyncSong", 5, 15000) {
        client.send_json(&json!({
            "t": "modSyncRetry", "reason": "rate_limit", "delayMs": 3000,
        }));
        return;
    }
    let Some(room_arc) = room_of(state, client) else {
        return;
    };
    let mut room = room_arc.lock();
    if !room.members.contains_key(&client.id) || room.song.is_empty() {
        return;
    }
    if !room.song_provider_id.is_empty() && !room.members.contains_key(&room.song_provider_id) {
        let fb = AppState::pick_fallback_song_provider(&room, &client.id);
        if !fb.is_empty() {
            room.song_provider_id = fb;
        }
    }
    if client.id == room.song_provider_id {
        if let Some(m) = room.members.get_mut(&client.id) {
            if m.mod_state != "ready" {
                m.mod_state = "ready".into();
                m.mod_percent = 100;
                m.mod_missing_files = 0;
                m.mod_missing_bytes = 0;
                let st = state.serialize_room_state(&mut room);
                state.broadcast_room(&room, &st, None);
            }
        }
        return;
    }
    state.cancel_transfers_for_client_locked(&mut room, &client.id, "resync");
    if let Some(m) = room.members.get_mut(&client.id) {
        m.mod_state = "checking".into();
        m.mod_percent = 0;
        m.mod_missing_files = 0;
        m.mod_missing_bytes = 0;
    }
    let st = state.serialize_room_state(&mut room);
    state.broadcast_room(&room, &st, None);
    state.send_manifest_to_client(&room, client);
    drop(room);
    state.drain_transfer_queue();
}

fn handle_mod_request(state: &Arc<AppState>, client: &Arc<Client>, msg: &Value) {
    if !rl(client, "modRequest", 30, 15000) {
        client.send_json(&json!({
            "t": "modSyncRetry", "reason": "rate_limit", "delayMs": 2500,
        }));
        return;
    }
    let Some(room_arc) = room_of(state, client) else {
        return;
    };
    let mut room = room_arc.lock();
    if !room.members.contains_key(&client.id) {
        return;
    }
    if !room.song_provider_id.is_empty() && !room.members.contains_key(&room.song_provider_id) {
        let fb = AppState::pick_fallback_song_provider(&room, &client.id);
        if !fb.is_empty() {
            room.song_provider_id = fb;
        }
    }
    let mut provider_id = if !room.song_provider_id.is_empty() {
        room.song_provider_id.clone()
    } else {
        room.host_id.clone()
    };
    let mut provider = if provider_id != client.id {
        state.clients.get(&provider_id).map(|c| c.clone())
    } else {
        None
    };
    if client.id == provider_id {
        return;
    }
    if provider.is_none() {
        let fb = AppState::pick_fallback_song_provider(&room, &client.id);
        if !fb.is_empty() && fb != client.id {
            room.song_provider_id = fb.clone();
            provider_id = fb.clone();
            provider = state.clients.get(&fb).map(|c| c.clone());
        }
    }
    if provider.is_none() {
        if let Some(m) = room.members.get_mut(&client.id) {
            m.mod_state = "error".into();
            m.mod_percent = 0;
        }
        let st = state.serialize_room_state(&mut room);
        state.broadcast_room(&room, &st, None);
        client.send_json(&json!({
            "t": "modTransferUnavailable", "reason": "no_provider",
        }));
        return;
    }
    room.seed_waiters.remove(&client.id);
    state.cancel_transfers_for_client_locked(&mut room, &client.id, "replaced");
    let manifest_len = room.manifest.len();
    let mut indices: Vec<usize> = msg
        .get("files")
        .and_then(Value::as_array)
        .map(|arr| {
            arr.iter()
                .filter_map(|x| {
                    let n = match x {
                        Value::Number(n) => n.as_i64(),
                        Value::String(v) => v.trim().parse::<i64>().ok(),
                        _ => None,
                    }?;
                    if n >= 0 && (n as usize) < manifest_len {
                        Some(n as usize)
                    } else {
                        None
                    }
                })
                .collect()
        })
        .unwrap_or_default();
    indices.sort_unstable();
    indices.dedup();
    if indices.is_empty() {
        if let Some(m) = room.members.get_mut(&client.id) {
            m.mod_state = "ready".into();
            m.mod_percent = 100;
        }
        let provider_now = room.song_provider_id.clone();
        if !room.is_base_song
            && !room.manifest.is_empty()
            && client.can_seed()
            && client.id != provider_now
        {
            room.verified_seeders.insert(client.id.clone());
        }
        let state_val = state.serialize_room_state(&mut room);
        state.broadcast_room(&room, &state_val, None);
        drop(room);
        state.drain_transfer_queue();
        wake_seed_waiters(state, &room_arc);
        return;
    }
    let mut req_bytes: u64 = 0;
    for idx in &indices {
        if let Some(entry) = room.manifest.get(*idx) {
            req_bytes = req_bytes.saturating_add(entry.s);
        }
    }
    let mut tr = Transfer {
        transfer_id: format!("t_{}", make_id(8)),
        room_id: room.id.clone(),
        host_id: provider_id.clone(),
        guest_id: client.id.clone(),
        indices,
        total_bytes: req_bytes,
        remaining_bytes: req_bytes,
        queued: true,
        is_guest_seed: false,
        created_at: now_ms(),
        is_peer_skin: false,
        is_upload: false,
        skin_key: String::new(),
        host_endpoints: Vec::new(),
        guest_endpoints: Vec::new(),
    };
    let host_pair_blocked = room
        .p2p_blocked_pairs
        .contains(&format!("{}->{}", provider_id, client.id));
    let swarm_eligible = !room.is_base_song
        && !room.manifest.is_empty()
        && !room.mod_folder.is_empty()
        && (!room.direct_host_only_guests.contains(&client.id) || host_pair_blocked);
    let mut handled = false;
    if swarm_eligible {
        let host_active = state
            .transfers
            .lock()
            .transfers
            .values()
            .filter(|t| !t.queued && !t.is_peer_skin && t.host_id == provider_id)
            .count();
        if host_active >= HOST_DIRECT_SLOTS_BEFORE_SEED || host_pair_blocked {
            if let Some(seeder_id) =
                pick_idle_seeder(state, &room, &client.id, None, host_pair_blocked)
            {
                tr.host_id = seeder_id;
                tr.is_guest_seed = true;
                drop(room);
                state.dispatch_transfer(&room_arc, tr, &client.id);
                return;
            }
        }
        let has_downloading_peer = room
            .members
            .values()
            .any(|m| m.id != client.id && !m.is_spectator && m.mod_state == "downloading");
        if (host_active >= HOST_DIRECT_SLOTS_BEFORE_SEED || host_pair_blocked)
            && has_downloading_peer
        {
            if let Some(m) = room.members.get_mut(&client.id) {
                m.mod_state = "downloading".into();
                m.mod_percent = 0;
            }
            let st = state.serialize_room_state(&mut room);
            state.broadcast_room(&room, &st, None);
            room.seed_waiters
                .insert(client.id.clone(), SeedWaiter { tr: tr.clone() });
            handled = true;
            let state2 = state.clone();
            let room2 = room_arc.clone();
            let gid = client.id.clone();
            tokio::spawn(async move {
                tokio::time::sleep(Duration::from_millis(SEED_WAIT_MS)).await;
                let waiter = {
                    let mut room = room2.lock();
                    if !room.members.contains_key(&gid) {
                        return;
                    }
                    room.seed_waiters.remove(&gid).map(|w| w.tr)
                };
                let Some(mut tr) = waiter else {
                    return;
                };
                let seeder = {
                    let room = room2.lock();
                    pick_idle_seeder(&state2, &room, &gid, None, false)
                };
                if let Some(sid) = seeder {
                    tr.host_id = sid;
                    tr.is_guest_seed = true;
                } else {
                    let prov = {
                        let room = room2.lock();
                        let p = if room.song_provider_id.is_empty() {
                            room.host_id.clone()
                        } else {
                            room.song_provider_id.clone()
                        };
                        p
                    };
                    if prov.is_empty() || prov == gid || !state2.clients.contains_key(&prov) {
                        return;
                    }
                    tr.host_id = prov;
                    tr.is_guest_seed = false;
                }
                if state2.clients.contains_key(&gid) {
                    tr.queued = false;
                    state2.dispatch_transfer(&room2, tr, &gid);
                }
            });
        }
    }
    drop(room);
    state.drain_transfer_queue();
    if !handled {
        state.dispatch_transfer(&room_arc, tr, &client.id);
    }
}

fn handle_mod_ack(state: &Arc<AppState>, client: &Arc<Client>, msg: &Value) {
    let tid = s(msg, "transferId");
    let tr = {
        let hub = state.transfers.lock();
        match hub.transfers.get(&tid) {
            Some(t) if t.guest_id == client.id => Some(t.clone()),
            _ => None,
        }
    };
    let Some(tr) = tr else {
        return;
    };
    if let Some(host) = state.clients.get(&tr.host_id).map(|c| c.clone()) {
        host.send_json(&json!({
            "t": "modAck",
            "transferId": tid,
            "seq": msg.get("seq").cloned().unwrap_or_else(|| json!(0)),
            "receivedBytes": msg.get("receivedBytes").cloned().unwrap_or_else(|| json!(0)),
            "percent": msg.get("percent").cloned().unwrap_or_else(|| json!(0)),
        }));
    }
    if let Some(pct_raw) = msg.get("percent").and_then(Value::as_f64) {
        if let Some(room_arc) = room_of(state, client) {
            let mut room = room_arc.lock();
            let pct = pct_raw.round().clamp(0.0, 100.0) as i64;
            if let Some(m) = room.members.get_mut(&client.id) {
                if (m.mod_percent - pct).abs() >= 2 || pct == 100 {
                    m.mod_percent = pct;
                    state.broadcast_room(
                        &room,
                        &json!({ "t": "modProgress", "id": client.id, "percent": pct }),
                        None,
                    );
                }
            }
        }
    }
}

fn handle_mod_complete(state: &Arc<AppState>, client: &Arc<Client>, msg: &Value) {
    let tid = s(msg, "transferId");
    let tr = {
        let hub = state.transfers.lock();
        match hub.transfers.get(&tid) {
            Some(t) if t.host_id == client.id || t.guest_id == client.id => Some(t.clone()),
            _ => None,
        }
    };
    let Some(tr) = tr else {
        return;
    };
    if tr.is_peer_skin {
        if tr.host_id == client.id {
            if let Some(guest) = state.clients.get(&tr.guest_id).map(|c| c.clone()) {
                guest.send_json(&json!({
                    "t": "modUploadDone", "transferId": tid,
                }));
            }
        } else {
            state.remove_transfer(&tid);
        }
        return;
    }
    if tr.host_id == client.id {
        if let Some(guest) = state.clients.get(&tr.guest_id).map(|c| c.clone()) {
            guest.send_json(&json!({
                "t": "modUploadDone", "transferId": tid,
            }));
        }
        return;
    }
    if let Some(host) = state.clients.get(&tr.host_id).map(|c| c.clone()) {
        host.send_json(&json!({ "t": "modGuestDone", "transferId": tid }));
    }
    state.remove_transfer(&tid);
    state.drain_transfer_queue();
    if let Some(room_arc) = room_of(state, client) {
        let mut room = room_arc.lock();
        let member_changed = if let Some(m) = room.members.get_mut(&client.id) {
            m.mod_state = "ready".into();
            m.mod_percent = 100;
            m.mod_missing_files = 0;
            m.mod_missing_bytes = 0;
            true
        } else {
            false
        };
        if member_changed {
            let st = state.serialize_room_state(&mut room);
            state.broadcast_room(&room, &st, None);
            let in_game = room.in_game;
            let display = state.get_member_display_name(&room, room.members.get(&client.id));
            if !in_game {
                state.push_system_chat(&mut room, &format!("{} is ready!", display));
            }
        }
        let provider = room.song_provider_id.clone();
        if !room.is_base_song
            && !room.manifest.is_empty()
            && client.can_seed()
            && client.id != provider
        {
            room.verified_seeders.insert(client.id.clone());
        }
        drop(room);
        wake_seed_waiters(state, &room_arc);
    }
}

fn handle_p2p_offer(state: &Arc<AppState>, client: &Arc<Client>, msg: &Value) {
    if !rl(client, "p2pOffer", 80, 10000) {
        return;
    }
    let tid = s(msg, "transferId");
    let (tr, other_id, is_host, partner_eps) = {
        let hub = state.transfers.lock();
        let Some(tr) = hub.transfers.get(&tid).cloned() else {
            return;
        };
        if tr.host_id != client.id && tr.guest_id != client.id {
            return;
        }
        let other_id = if tr.host_id == client.id {
            tr.guest_id.clone()
        } else {
            tr.host_id.clone()
        };
        let is_host = tr.host_id == client.id;
        let partner_eps = if is_host {
            tr.guest_endpoints.clone()
        } else {
            tr.host_endpoints.clone()
        };
        (tr, other_id, is_host, partner_eps)
    };
    let clean = clean_endpoints(msg.get("endpoints"));
    if clean.is_empty() {
        let _ = tr;
        return;
    }
    let Some(other) = state.clients.get(&other_id).map(|c| c.clone()) else {
        return;
    };
    {
        let mut hub = state.transfers.lock();
        if let Some(t) = hub.transfers.get_mut(&tid) {
            if is_host {
                t.host_endpoints = clean.clone();
            } else {
                t.guest_endpoints = clean.clone();
            }
        }
    }
    other.send_json(&json!({
        "t": "p2pPeer", "transferId": tid, "endpoints": clean,
    }));
    if !partner_eps.is_empty() {
        client.send_json(&json!({
            "t": "p2pPeer", "transferId": tid, "endpoints": partner_eps,
        }));
    }
}

fn clean_endpoints(v: Option<&Value>) -> Vec<Value> {
    v.and_then(Value::as_array)
        .map(|arr| {
            arr.iter()
                .filter(|x| x.is_object())
                .take(4)
                .cloned()
                .collect()
        })
        .unwrap_or_default()
}

fn handle_voice_offer(state: &Arc<AppState>, client: &Arc<Client>, msg: &Value) {
    let Some(room_arc) = room_of(state, client) else {
        return;
    };
    if !rl(client, "voiceOffer", 20, 10000) {
        return;
    }
    let clean = clean_endpoints(msg.get("endpoints"));
    if clean.is_empty() {
        return;
    }
    let room = room_arc.lock();
    if !room.members.contains_key(&client.id) {
        return;
    }
    let target_id = {
        let t = s(msg, "to");
        let t = t.trim().to_string();
        if t.is_empty() {
            None
        } else {
            Some(t)
        }
    };
    if let Some(target_id) = target_id {
        if target_id != client.id && room.members.contains_key(&target_id) {
            if let Some(target) = state.clients.get(&target_id).map(|c| c.clone()) {
                target.send_json(&json!({
                    "t": "voicePeer", "from": client.id, "endpoints": clean,
                }));
            }
        }
    } else {
        let ids: Vec<String> = room
            .members
            .keys()
            .filter(|id| *id != &client.id)
            .cloned()
            .collect();
        for cid in ids {
            if let Some(peer) = state.clients.get(&cid).map(|c| c.clone()) {
                peer.send_json(&json!({
                    "t": "voicePeer", "from": client.id, "endpoints": clean,
                }));
            }
        }
    }
}

fn fallback_seed_transfer_to_host(state: &Arc<AppState>, tr: Transfer, reason: &str) {
    let Some(room_arc) = state.rooms.get(&tr.room_id).map(|r| r.clone()) else {
        state.remove_transfer(&tr.transfer_id);
        return;
    };
    let (host_id, old_host_id, guest_id, indices, total, rem, is_peer, skin_key) = {
        let room = room_arc.lock();
        (
            room.host_id.clone(),
            tr.host_id.clone(),
            tr.guest_id.clone(),
            tr.indices.clone(),
            tr.total_bytes,
            tr.remaining_bytes,
            tr.is_peer_skin,
            tr.skin_key.clone(),
        )
    };
    if is_peer {
        return;
    }
    if host_id.is_empty() || host_id == guest_id || !state.clients.contains_key(&host_id) {
        state.remove_transfer(&tr.transfer_id);
        if let Some(guest) = state.clients.get(&guest_id).map(|c| c.clone()) {
            guest.send_json(&json!({
                "t": "modCancel", "transferId": tr.transfer_id, "reason": "no_provider",
            }));
        }
        return;
    }
    if let Some(old_host) = state.clients.get(&old_host_id).map(|c| c.clone()) {
        if old_host_id != host_id {
            old_host.send_json(&json!({
                "t": "modCancel", "transferId": tr.transfer_id, "reason": reason,
                "silent": true,
            }));
        }
    }
    state.remove_transfer(&tr.transfer_id);
    let new_tr = Transfer {
        transfer_id: format!("t_{}", make_id(8)),
        room_id: tr.room_id,
        host_id: host_id.clone(),
        guest_id: guest_id.clone(),
        indices,
        total_bytes: total,
        remaining_bytes: rem,
        queued: true,
        is_guest_seed: false,
        created_at: now_ms(),
        is_peer_skin: false,
        is_upload: false,
        skin_key,
        host_endpoints: Vec::new(),
        guest_endpoints: Vec::new(),
    };
    if let Some(guest) = state.clients.get(&guest_id).map(|c| c.clone()) {
        state.dispatch_transfer(&room_arc, new_tr, &guest.id);
    }
}

fn handle_p2p_fallback(state: &Arc<AppState>, client: &Arc<Client>, msg: &Value) {
    if !rl(client, "p2pFallback", 30, 10000) {
        return;
    }
    let tid = s(msg, "transferId");
    let tr = {
        let hub = state.transfers.lock();
        match hub.transfers.get(&tid) {
            Some(t) if t.host_id == client.id || t.guest_id == client.id => Some(t.clone()),
            _ => None,
        }
    };
    let Some(tr) = tr else {
        return;
    };
    let room_arc = state.rooms.get(&tr.room_id).map(|r| r.clone());
    if let Some(room_arc) = &room_arc {
        let mut room = room_arc.lock();
        if !tr.is_guest_seed && !tr.is_peer_skin {
            room.p2p_blocked_pairs
                .insert(format!("{}->{}", tr.host_id, tr.guest_id));
            if !tr.is_guest_seed && !room.is_base_song && !tr.is_peer_skin && !tr.is_upload {
                let mut exclude = std::collections::HashSet::new();
                exclude.insert(tr.host_id.clone());
                if let Some(seeder) =
                    pick_idle_seeder(state, &room, &tr.guest_id, Some(&exclude), true)
                {
                    if let Some(guest) = state.clients.get(&tr.guest_id).map(|c| c.clone()) {
                        if let Some(old_host) = state.clients.get(&tr.host_id).map(|c| c.clone()) {
                            old_host.send_json(&json!({
                                "t": "modCancel", "transferId": tr.transfer_id,
                                "reason": "seed_handoff", "silent": true,
                            }));
                        }
                        state.remove_transfer(&tid);
                        let next_tr = Transfer {
                            transfer_id: format!("t_{}", make_id(8)),
                            room_id: room.id.clone(),
                            host_id: seeder,
                            guest_id: tr.guest_id.clone(),
                            indices: tr.indices.clone(),
                            total_bytes: tr.total_bytes,
                            remaining_bytes: tr.remaining_bytes,
                            queued: true,
                            is_guest_seed: true,
                            created_at: now_ms(),
                            is_peer_skin: false,
                            is_upload: false,
                            skin_key: String::new(),
                            host_endpoints: Vec::new(),
                            guest_endpoints: Vec::new(),
                        };
                        drop(room);
                        state.dispatch_transfer(room_arc, next_tr, &guest.id);
                        return;
                    }
                }
            }
        }
    }
    if tr.is_guest_seed {
        fallback_seed_transfer_to_host(state, tr, "p2p_fallback");
        return;
    }
    let other_id = if tr.host_id == client.id {
        tr.guest_id.clone()
    } else {
        tr.host_id.clone()
    };
    if let Some(other) = state.clients.get(&other_id).map(|c| c.clone()) {
        other.send_json(&json!({
            "t": "p2pFallback", "transferId": tid,
        }));
    }
}

fn handle_mod_seed_fallback(state: &Arc<AppState>, client: &Arc<Client>, msg: &Value) {
    let tid = s(msg, "transferId");
    let tr = {
        let hub = state.transfers.lock();
        match hub.transfers.get(&tid) {
            Some(t) if t.is_guest_seed && (t.host_id == client.id || t.guest_id == client.id) => {
                Some(t.clone())
            }
            _ => None,
        }
    };
    if let Some(tr) = tr {
        let reason = sanitize_text(&s(msg, "reason"), 48);
        let reason = if reason.is_empty() {
            "seed_fallback".to_string()
        } else {
            reason
        };
        fallback_seed_transfer_to_host(state, tr, &reason);
    }
}

fn handle_peer_skin_manifest(state: &Arc<AppState>, client: &Arc<Client>, msg: &Value) {
    if !rl(client, "peerSkinManifest", 8, 15000) {
        return;
    }
    let Some(room_arc) = room_of(state, client) else {
        return;
    };
    let mut room = room_arc.lock();
    if !room.allow_skins {
        return;
    }
    let skin = sanitize_text(&s(msg, "skin"), 64);
    let skin_key = sanitize_text(&s(msg, "skinKey"), 64)
        .chars()
        .filter(|c| c.is_ascii_alphanumeric() || matches!(c, '_' | '.' | '-'))
        .collect::<String>();
    let raw_files: Vec<Value> = msg
        .get("files")
        .and_then(Value::as_array)
        .map(|a| a.iter().take(32).cloned().collect())
        .unwrap_or_default();
    if skin.is_empty() || skin_key.is_empty() || raw_files.is_empty() {
        room.peer_skins.remove(&client.id);
        return;
    }
    let prefix = format!("_online_skins/{}/", skin_key.to_lowercase());
    let mut clean = Vec::new();
    let mut total: u64 = 0;
    for f in &raw_files {
        let Some(p_raw) = f.get("p").and_then(Value::as_str) else {
            continue;
        };
        let p = p_raw.replace('\\', "/").trim().to_string();
        if !p.to_lowercase().starts_with(&prefix) || p.contains("..") || p.len() > 220 {
            continue;
        }
        let s_raw = match f.get("s") {
            Some(Value::Number(n)) => n.as_u64().unwrap_or(0) as i64,
            Some(Value::String(v)) => v.trim().parse::<i64>().unwrap_or(0),
            _ => 0,
        };
        let s = s_raw.clamp(0, 25 * 1024 * 1024) as u64;
        total = total.saturating_add(s);
        if total > 25 * 1024 * 1024 {
            break;
        }
        let c = f
            .get("c")
            .and_then(Value::as_str)
            .map(|x| sanitize_text(x, 32))
            .unwrap_or_default();
        clean.push(json!({ "p": p, "s": s, "c": c }));
    }
    if clean.is_empty() {
        return;
    }
    let pkg = PeerSkin {
        owner_id: client.id.clone(),
        skin: skin.clone(),
        skin_key: skin_key.clone(),
        files: clean.clone(),
        updated_at: now_ms(),
    };
    room.peer_skins.insert(client.id.clone(), pkg);
    let ids: Vec<String> = room
        .members
        .keys()
        .filter(|id| *id != &client.id)
        .cloned()
        .collect();
    for mid in ids {
        if let Some(target) = state.clients.get(&mid).map(|c| c.clone()) {
            target.send_json(&json!({
                "t": "peerSkinAvailable",
                "ownerId": client.id,
                "skin": skin,
                "skinKey": skin_key,
                "files": clean,
            }));
        }
    }
}

fn handle_request_peer_skin(state: &Arc<AppState>, client: &Arc<Client>, msg: &Value) {
    if !rl(client, "requestPeerSkin", 12, 15000) {
        return;
    }
    let Some(room_arc) = room_of(state, client) else {
        return;
    };
    let room = room_arc.lock();
    if !room.allow_skins {
        return;
    }
    let owner_id = sanitize_text(&s(msg, "ownerId"), 32);
    let skin_key = sanitize_text(&s(msg, "skinKey"), 64)
        .chars()
        .filter(|c| c.is_ascii_alphanumeric() || matches!(c, '_' | '.' | '-'))
        .collect::<String>();
    if owner_id.is_empty() || owner_id == client.id || skin_key.is_empty() {
        return;
    }
    let Some(pkg) = room.peer_skins.get(&owner_id) else {
        return;
    };
    if pkg.skin_key != skin_key {
        return;
    }
    if !room.members.contains_key(&owner_id) {
        return;
    }
    let Some(owner) = state.clients.get(&owner_id).map(|c| c.clone()) else {
        return;
    };
    {
        let hub = state.transfers.lock();
        for existing in hub.transfers.values() {
            if existing.is_peer_skin
                && existing.host_id == owner_id
                && existing.guest_id == client.id
                && existing.skin_key == skin_key
            {
                return;
            }
        }
    }
    let tid = format!("sk_{}", make_id(8));
    let total_bytes: u64 = pkg
        .files
        .iter()
        .map(|f| match f.get("s") {
            Some(Value::Number(n)) => n.as_u64().unwrap_or(0),
            Some(Value::String(v)) => v.parse::<u64>().unwrap_or(0),
            _ => 0,
        })
        .sum();
    let tr = Transfer {
        transfer_id: tid.clone(),
        room_id: room.id.clone(),
        host_id: owner_id.clone(),
        guest_id: client.id.clone(),
        indices: Vec::new(),
        total_bytes,
        remaining_bytes: total_bytes,
        queued: false,
        is_guest_seed: false,
        created_at: now_ms(),
        is_peer_skin: true,
        is_upload: false,
        skin_key: skin_key.clone(),
        host_endpoints: Vec::new(),
        guest_endpoints: Vec::new(),
    };
    state.transfers.lock().transfers.insert(tid.clone(), tr);
    owner.send_json(&json!({
        "t": "peerSkinSend",
        "transferId": tid,
        "guestId": client.id,
        "skinKey": skin_key,
        "skin": pkg.skin,
    }));
    client.send_json(&json!({
        "t": "peerSkinRecv",
        "transferId": tid,
        "hostId": owner_id,
        "skinKey": skin_key,
        "skin": pkg.skin,
        "totalBytes": pkg.files.iter().map(|f| match f.get("s") {
            Some(Value::Number(n)) => n.as_u64().unwrap_or(0),
            Some(Value::String(v)) => v.parse::<u64>().unwrap_or(0),
            _ => 0,
        }).sum::<u64>(),
    }));
}

fn handle_p2p_drop_url(state: &Arc<AppState>, client: &Arc<Client>, msg: &Value) {
    let tid = s(msg, "transferId");
    let tr = {
        let hub = state.transfers.lock();
        hub.transfers
            .get(&tid)
            .filter(|t| t.host_id == client.id)
            .cloned()
    };
    let Some(tr) = tr else {
        return;
    };
    let url = msg.get("url").and_then(Value::as_str).unwrap_or("").trim();
    let allowed_drop_hosts = state.wt_cfg.read().net_policy.allowed_drop_hosts.clone();
    if !util::valid_p2p_drop_url_with_hosts(url, &allowed_drop_hosts) {
        return;
    }
    let part_idx = msg.get("partIdx").and_then(Value::as_i64).unwrap_or(0);
    let total_parts = msg.get("totalParts").and_then(Value::as_i64).unwrap_or(1);
    let is_stream = b(msg, "stream");
    let expected_bytes = msg.get("expectedBytes").and_then(Value::as_i64).unwrap_or(0);
    if let Some(guest) = state.clients.get(&tr.guest_id).map(|c| c.clone()) {
        let mut payload = json!({
            "t": "p2pDropUrl",
            "transferId": tid,
            "url": url,
            "partIdx": part_idx,
            "totalParts": total_parts,
        });
        if is_stream {
            if let Some(obj) = payload.as_object_mut() {
                obj.insert("stream".into(), json!(true));
                if expected_bytes > 0 {
                    obj.insert("expectedBytes".into(), json!(expected_bytes));
                }
            }
        }
        guest.send_json(&payload);
    }
}

fn handle_mod_cancel(state: &Arc<AppState>, client: &Arc<Client>, msg: &Value) {
    let tid = s(msg, "transferId");
    let tr = {
        let hub = state.transfers.lock();
        match hub.transfers.get(&tid) {
            Some(t) if t.host_id == client.id || t.guest_id == client.id => Some(t.clone()),
            _ => None,
        }
    };
    let Some(tr) = tr else {
        return;
    };
    let clean_reason = sanitize_text(&s(msg, "reason"), 64);
    let clean_reason = if clean_reason.is_empty() {
        "cancelled".to_string()
    } else {
        clean_reason
    };
    if tr.is_guest_seed && tr.host_id == client.id {
        fallback_seed_transfer_to_host(state, tr, &clean_reason);
        return;
    }
    let other_id = if tr.host_id == client.id {
        tr.guest_id.clone()
    } else {
        tr.host_id.clone()
    };
    if let Some(other) = state.clients.get(&other_id).map(|c| c.clone()) {
        let is_to_host_silent = tr.is_guest_seed && other_id == tr.host_id;
        other.send_json(&json!({
            "t": "modCancel",
            "transferId": tid,
            "reason": if is_to_host_silent { "silent_stop" } else { &clean_reason },
            "silent": is_to_host_silent,
        }));
    }
    state.remove_transfer(&tid);
    state.drain_transfer_queue();
    if let Some(room_arc) = state.rooms.get(&tr.room_id).map(|r| r.clone()) {
        let mut room = room_arc.lock();
        let guest_left = if let Some(guest) = room.members.get_mut(&tr.guest_id) {
            if guest.mod_state == "downloading" {
                guest.mod_state = "declined".into();
                guest.mod_percent = 0;
                true
            } else {
                false
            }
        } else {
            false
        };
        if guest_left {
            let st = state.serialize_room_state(&mut room);
            state.broadcast_room(&room, &st, None);
        }
        drop(room);
        wake_seed_waiters(state, &room_arc);
    }
}

fn handle_start_match(state: &Arc<AppState>, client: &Arc<Client>, msg: &Value) {
    let Some(room_arc) = room_of(state, client) else {
        return;
    };
    let mut room = room_arc.lock();
    if room.host_id != client.id || room.in_game {
        return;
    }
    if room.song.is_empty() {
        client.send_json(&json!({
            "t": "error", "code": "NO_SONG", "message": "Please select a song first!",
        }));
        return;
    }
    let active_ids: Vec<String> = room
        .members
        .iter()
        .filter(|(_, m)| !m.is_spectator)
        .map(|(id, _)| id.clone())
        .collect();
    let picking: Vec<String> = active_ids
        .iter()
        .filter_map(|id| {
            let m = room.members.get(id)?;
            if m.picking_skin {
                Some(m.name.clone())
            } else {
                None
            }
        })
        .collect();
    if !picking.is_empty() {
        client.send_json(&json!({
            "t": "error", "code": "PICKING_SKIN",
            "message": format!("Wait until {} finishes choosing a skin!", picking.join(", ")),
        }));
        return;
    }
    let not_ready: Vec<String> = active_ids
        .iter()
        .filter_map(|id| {
            let m = room.members.get(id)?;
            if m.mod_state != "ready" {
                Some(format!("{} ({})", m.name, m.mod_state))
            } else {
                None
            }
        })
        .collect();
    if !not_ready.is_empty() {
        client.send_json(&json!({
            "t": "error", "code": "PLAYERS_NOT_READY",
            "message": format!("Waiting for players to sync: {}", not_ready.join(", ")),
        }));
        return;
    }
    if let Some(hm) = room.members.get_mut(&client.id) {
        if !hm.is_spectator {
            hm.lobby_ready = true;
        }
    }
    let unready_guests: Vec<String> = active_ids
        .iter()
        .filter_map(|id| {
            let m = room.members.get(id)?;
            if !m.lobby_ready {
                Some(m.name.clone())
            } else {
                None
            }
        })
        .collect();
    if !unready_guests.is_empty() {
        client.send_json(&json!({
            "t": "error", "code": "PLAYERS_NOT_LOBBY_READY",
            "message": format!("Waiting for players to mark Ready: {}", unready_guests.join(", ")),
        }));
        return;
    }
    let side_mode = s(msg, "sideMode");
    if side_mode == "auto" || side_mode == "bf" || side_mode == "dad" {
        room.side_mode = side_mode;
    }
    room.seed_waiters.clear();
    if let Some(v) = value_bool(msg, "hostDisableNoteRGB") {
        room.host_disable_note_rgb = v;
    }
    if let Some(v) = value_bool(msg, "hostDisableNoteRGBPixel") {
        room.host_disable_note_rgb_pixel = v;
    }
    if let Some(v) = value_bool(msg, "hostColorlessNotes") {
        room.host_colorless_notes = v;
    }
    if let Some(v) = value_bool(msg, "hostDisableSplashRGB") {
        room.host_disable_splash_rgb = v;
    }
    let scope = s(msg, "hostNoteColorScope");
    if scope == "All" || scope == "Mods Only" || scope == "Base Game Only" {
        room.host_note_color_scope = scope;
    }
    if let Some(oc) = msg.get("overchart").and_then(Value::as_f64) {
        if oc.is_finite() {
            let raw = oc.round() as i64;
            room.overchart = if (1..=3).contains(&raw) { raw } else { 0 };
        }
    }
    let ids = launch_match_locked(state, &room_arc, &mut room, &active_ids);
    drop(room);
    for cid in ids {
        if let Some(mc) = state.clients.get(&cid).map(|c| c.clone()) {
            if let Some(lower) = mc.account_lower() {
                if !lower.trim().is_empty() {
                    state.notify_friends_of_user(&lower);
                }
            }
        }
    }
}

fn launch_match_locked(
    state: &Arc<AppState>,
    room_arc: &Arc<Mutex<Room>>,
    room: &mut Room,
    active_ids: &[String],
) -> Vec<String> {
    AppState::clear_match_timers(room);
    state.enforce_room_side_mode(room);
    AppState::reassign_slots(room);
    room.in_game = true;
    room.match_started = false;
    room.match_started_at = 0;
    room.active_match_song = Some(room.song.clone());
    room.active_match_diff = room.diff.clone();
    room.active_match_mod_folder = room.mod_folder.clone();
    room.active_match_win_condition = if room.win_condition.is_empty() {
        "score".into()
    } else {
        room.win_condition.clone()
    };
    for m in room.members.values_mut() {
        m.ready = false;
        m.lobby_ready = false;
        m.ended = false;
        m.left_match = false;
        m.score = 0;
        m.misses = 0;
        m.accuracy = 100.0;
        m.sicks = 0;
        m.goods = 0;
        m.bads = 0;
        m.shits = 0;
        m.max_combo = 0;
        m.note_hits = 0;
        m.rating_fc.clear();
    }
    let players: Vec<Value> = active_ids
        .iter()
        .filter_map(|id| room.members.get(id))
        .map(|m| state.serialize_member(m))
        .collect();
    let shaders_policy = if room.shaders_policy.is_empty() {
        if room.disable_shaders {
            "off".to_string()
        } else {
            "on".to_string()
        }
    } else {
        room.shaders_policy.clone()
    };
    let enter = json!({
        "t": "enterPlayState",
        "song": room.song,
        "songPath": room.song_path,
        "diff": room.diff,
        "diffList": room.diff_list,
        "modFolder": room.mod_folder,
        "modTitle": room.mod_title,
        "weekName": room.week_name,
        "isBaseSong": room.is_base_song,
        "isCodename": room.is_codename,
        "isVSlice": room.is_vslice,
        "voiceTrack": room.voice_track,
        "portKeys": if (1..=9).contains(&room.port_keys) { room.port_keys } else { 0 },
        "overchart": if (1..=3).contains(&room.overchart) { room.overchart } else { 0 },
        "syncMode": room.sync_mode,
        "streamOptimized": room.stream_optimized,
        "streamOptExtreme": room.stream_opt_extreme,
        "noFail": room.no_fail,
        "allowSkins": room.allow_skins,
        "disableModcharts": room.disable_modcharts,
        "notesOnly": room.notes_only,
        "turnCountdown": room.turn_countdown,
        "fairPlayLock": room.fair_play_lock,
        "disableShaders": shaders_policy == "off",
        "shadersPolicy": shaders_policy,
        "hostDisableNoteRGB": room.host_disable_note_rgb,
        "hostDisableNoteRGBPixel": room.host_disable_note_rgb_pixel,
        "hostColorlessNotes": room.host_colorless_notes,
        "hostDisableSplashRGB": room.host_disable_splash_rgb,
        "hostNoteColorScope": if room.host_note_color_scope.is_empty() { "All".to_string() } else { room.host_note_color_scope.clone() },
        "winCondition": if room.active_match_win_condition.is_empty() { "score".to_string() } else { room.active_match_win_condition.clone() },
        "songProviderId": if room.song_provider_id.is_empty() { room.host_id.clone() } else { room.song_provider_id.clone() },
        "players": players,
    });
    room.last_start_payload = Some(enter.clone());
    state.broadcast_room(room, &enter, None);
    let st = state.serialize_room_state(room);
    state.broadcast_room(room, &st, None);
    let ids: Vec<String> = room.members.keys().cloned().collect();
    let ready_timeout_ms = state.wt_cfg.read().net_policy.ready_timeout_ms.clamp(10_000, 120_000);
    let state2 = state.clone();
    let room2 = room_arc.clone();
    let handle = tokio::spawn(async move {
        tokio::time::sleep(Duration::from_millis(ready_timeout_ms)).await;
        let mut room = room2.lock();
        if room.in_game && !room.match_started {
            room.match_started = true;
            let now_ts = now_ms();
            room.match_started_at = now_ts + 650;
            let ids: Vec<String> = room
                .members
                .iter()
                .filter(|(_, m)| !m.left_match)
                .map(|(id, _)| id.clone())
                .collect();
            for cid in ids {
                if let Some(c) = state2.clients.get(&cid).map(|c| c.clone()) {
                    c.send_json(&json!({
                        "t": "startSong",
                        "ts": now_ts,
                        "serverTs": now_ts,
                        "startAtServerMs": now_ts + 650,
                        "startDelayMs": 650,
                        "forced": true,
                    }));
                }
            }
        }
    });
    room.ready_timer = Some(handle);
    ids
}

pub fn try_auto_start_match(state: &Arc<AppState>, room_arc: &Arc<Mutex<Room>>) {
    let notify_ids = {
        let mut room = room_arc.lock();
        if room.in_game || room.song.is_empty() {
            return;
        }
        let active_ids: Vec<String> = room
            .members
            .iter()
            .filter(|(_, m)| !m.is_spectator)
            .map(|(id, _)| id.clone())
            .collect();
        if active_ids.is_empty() {
            return;
        }
        let all_ready = active_ids.iter().all(|id| {
            room.members
                .get(id)
                .map(|m| m.lobby_ready && m.mod_state == "ready" && !m.picking_skin)
                .unwrap_or(false)
        });
        if !all_ready {
            return;
        }
        room.seed_waiters.clear();
        launch_match_locked(state, room_arc, &mut room, &active_ids)
    };
    for cid in notify_ids {
        if let Some(mc) = state.clients.get(&cid).map(|c| c.clone()) {
            if let Some(lower) = mc.account_lower() {
                if !lower.trim().is_empty() {
                    state.notify_friends_of_user(&lower);
                }
            }
        }
    }
}

fn handle_player_ready(state: &Arc<AppState>, client: &Arc<Client>) {
    let Some(room_arc) = room_of(state, client) else {
        return;
    };
    let mut room = room_arc.lock();
    if !room.in_game {
        return;
    }
    if let Some(m) = room.members.get_mut(&client.id) {
        m.ready = true;
    } else {
        return;
    }
    let active_ids: Vec<String> = room
        .members
        .iter()
        .filter(|(_, m)| !m.is_spectator)
        .map(|(id, _)| id.clone())
        .collect();
    let ready_count = active_ids
        .iter()
        .filter(|id| room.members.get(*id).map(|m| m.ready).unwrap_or(false))
        .count();
    let total = active_ids.len();
    state.broadcast_room(
        &room,
        &json!({ "t": "readyProgress", "readyCount": ready_count, "totalCount": total }),
        None,
    );
    state.check_all_players_ready(&mut room);
}

fn handle_player_load_failed(state: &Arc<AppState>, client: &Arc<Client>, msg: &Value) {
    let Some(room_arc) = room_of(state, client) else {
        return;
    };
    let mut room = room_arc.lock();
    if !room.in_game {
        return;
    }
    let reason = sanitize_text(&s(msg, "reason"), 96);
    let display = if let Some(m) = room.members.get_mut(&client.id) {
        if m.is_spectator {
            return;
        }
        m.left_match = true;
        m.ended = true;
        m.ready = true;
        m.rating_fc = "Failed".into();
        m.name.clone()
    } else {
        return;
    };
    let msg_txt = if reason.is_empty() {
        format!("{} failed to load chart.", display)
    } else {
        format!("{} failed to load chart ({}).", display, reason)
    };
    state.push_system_chat(&mut room, &msg_txt);

    let active_remaining: Vec<String> = room
        .members
        .iter()
        .filter(|(_, m)| !m.is_spectator && !m.left_match)
        .map(|(id, _)| id.clone())
        .collect();
    if !room.match_started && active_remaining.len() < 2 {
        AppState::clear_match_timers(&mut room);
        room.in_game = false;
        room.match_started = false;
        room.last_start_payload = None;
        room.match_started_at = 0;
        for m in room.members.values_mut() {
            m.ready = false;
            m.lobby_ready = false;
            m.ended = false;
            m.left_match = false;
        }
        state.broadcast_room(
            &room,
            &json!({ "t": "returnLobby", "reason": msg_txt }),
            None,
        );
        let st = state.serialize_room_state(&mut room);
        state.broadcast_room(&room, &st, None);
        return;
    }

    let ready_count = active_remaining
        .iter()
        .filter(|id| room.members.get(*id).map(|m| m.ready).unwrap_or(false))
        .count();
    state.broadcast_room(
        &room,
        &json!({ "t": "readyProgress", "readyCount": ready_count, "totalCount": active_remaining.len() }),
        None,
    );
    state.check_all_players_ready(&mut room);
    drop(room);
    state.check_all_players_ended(&room_arc);
}

fn handle_gameplay(state: &Arc<AppState>, client: &Arc<Client>, msg: &Value) {
    if !rl(client, "gameplay", 240, 1000) {
        return;
    }
    let Some(room_arc) = room_of(state, client) else {
        return;
    };
    let mut room = room_arc.lock();
    if !room.in_game {
        return;
    }
    let kind = s(msg, "t");
    let (bf_side, slot_index) = {
        let Some(m) = room.members.get_mut(&client.id) else {
            return;
        };
        if m.is_spectator {
            return;
        }
        if kind == "noteHit" || kind == "noteMiss" {
            m.note_hits += 1;
            if let Some(n) = msg.get("score").and_then(Value::as_f64) {
                m.score = n.round() as i64;
            }
            if let Some(n) = msg.get("misses").and_then(Value::as_f64) {
                m.misses = n.round() as i64;
            }
            if let Some(n) = msg.get("acc").and_then(Value::as_f64) {
                m.accuracy = n;
            }
            if let Some(n) = msg.get("maxCombo").and_then(Value::as_f64) {
                m.max_combo = m.max_combo.max(n.round() as i64);
            }
            if let Some(n) = msg.get("sicks").and_then(Value::as_f64) {
                m.sicks = n.round() as i64;
            }
            if let Some(n) = msg.get("goods").and_then(Value::as_f64) {
                m.goods = n.round() as i64;
            }
            if let Some(n) = msg.get("bads").and_then(Value::as_f64) {
                m.bads = n.round() as i64;
            }
            if let Some(n) = msg.get("shits").and_then(Value::as_f64) {
                m.shits = n.round() as i64;
            }
        }
        (m.bf_side, m.slot_index)
    };
    let mut out = msg.clone();
    if let Some(obj) = out.as_object_mut() {
        obj.insert("from".into(), json!(client.id));
        obj.insert("bfSide".into(), json!(bf_side));
        obj.insert("slotIndex".into(), json!(slot_index));
    }
    state.broadcast_room_selective_ws(&room, &out, Some(&client.id), client.wt_ready.load(Ordering::Relaxed));
}

async fn handle_ui_act(state: Arc<AppState>, client: Arc<Client>, msg: Value) {
    let act = s(&msg, "act").trim().to_string();
    let ref_id = sanitize_text(&s(&msg, "ref"), 64);
    let input_val = sanitize_text(&s(&msg, "input"), 220);
    let tab = s(&msg, "tab");
    let q = s(&msg, "q");
    let actor = {
        let a = client.account_name();
        if a.is_empty() { "admin".to_string() } else { a }
    };
    let mut notice = String::new();
    match act.as_str() {
        "av_ok" => match state.accounts.approve_avatar_async(&ref_id).await {
            Ok((acc, _)) => {
                state.broadcast_user_avatar_changed(&acc.username_lower, "approved", "Your profile photo was approved!");
                notice = format!("Approved avatar for @{}.", acc.username);
            }
            Err(e) => notice = e,
        },
        "av_no" => {
            let reason = if input_val.is_empty() { "Photo did not pass moderation review." } else { input_val.as_str() };
            match state.accounts.reject_avatar(&ref_id, reason) {
                Ok((acc, _)) => {
                    state.broadcast_user_avatar_changed(&acc.username_lower, "rejected", &format!("Profile photo rejected: {}", acc.avatar_reject_reason));
                    notice = format!("Rejected avatar for @{}.", acc.username);
                }
                Err(e) => notice = e,
            }
        }
        "av_del" => match state.accounts.remove_avatar(&ref_id, true) {
            Ok((acc, _)) => {
                state.broadcast_user_avatar_changed(&acc.username_lower, "removed", "Your profile photo was removed by a moderator.");
                notice = format!("Wiped avatar for @{}.", acc.username);
            }
            Err(e) => notice = e,
        },
        "u_res" => {
            if let Some(rep) = state.accounts.get_user_reports(200).into_iter().find(|r| r["id"].as_str() == Some(ref_id.as_str())) {
                let next = if rep["status"].as_str() == Some("open") { "resolved" } else { "open" };
                state.accounts.resolve_user_report(&ref_id, next);
                notice = format!("Report {} updated.", ref_id);
            }
        }
        "u_del" => {
            state.accounts.delete_user_report(&ref_id);
            notice = format!("Report {} deleted.", ref_id);
        }
        "u_ban" => {
            let rep = state.accounts.get_user_reports(200).into_iter().find(|r| r["id"].as_str() == Some(ref_id.as_str()));
            let tgt = rep.as_ref().and_then(|r| r["targetLower"].as_str()).unwrap_or(&ref_id).to_string();
            let live_ips: Vec<String> = state.get_online_clients_for_user(&tgt.to_lowercase()).into_iter().map(|c| c.ip.clone()).collect();
            let extra: Vec<String> = rep.as_ref().and_then(|r| r["targetIpHash"].as_str()).filter(|s| !s.is_empty()).map(|s| vec![s.to_string()]).unwrap_or_default();
            let reason = if input_val.is_empty() { "Reported misconduct" } else { input_val.as_str() };
            match state.accounts.ban_account(&tgt, reason, &actor, &live_ips, &extra) {
                Ok((acc, hashes)) => {
                    if rep.is_some() { state.accounts.resolve_user_report(&ref_id, "resolved"); }
                    state.kick_banned_account_sockets(&acc.username_lower, &acc.ban_reason, &hashes);
                    notice = format!("Banned @{}.", acc.username);
                }
                Err(e) if !extra.is_empty() => {
                    let added = state.accounts.ban_ip_hashes(&extra, reason, &tgt, &actor);
                    if rep.is_some() { state.accounts.resolve_user_report(&ref_id, "resolved"); }
                    state.kick_banned_account_sockets("", reason, &added);
                    notice = format!("IP-banned guest {}.", tgt);
                }
                Err(e) => notice = e,
            }
        }
        "b_del" => {
            state.accounts.delete_bug_report(&ref_id);
            state.bug_reports.lock().retain(|b| b["id"].as_str() != Some(ref_id.as_str()));
            notice = format!("Bug report {} deleted.", ref_id);
        }
        "b_clear" => {
            let n = state.accounts.clear_bug_reports();
            state.bug_reports.lock().clear();
            notice = format!("Cleared {} bug report(s).", n);
        }
        "b_arch" => {
            let res = crate::admin_nsfw::archive_dispatch(&state, "bugs", &ref_id, false, &actor).await;
            notice = if res["ok"].as_bool() == Some(true) { format!("Archived -> {}", res["path"].as_str().unwrap_or("")) } else { res["error"].as_str().unwrap_or("Archive failed.").to_string() };
        }
        "b_arch_all" => {
            let res = crate::admin_nsfw::archive_dispatch(&state, "bugs", "", true, &actor).await;
            notice = if res["ok"].as_bool() == Some(true) { format!("Archived -> {}", res["path"].as_str().unwrap_or("")) } else { res["error"].as_str().unwrap_or("Archive failed.").to_string() };
        }
        "u_arch" | "av_arch" | "a_arch" | "r_arch" | "sg_arch" => {
            let sec = match act.as_str() {
                "u_arch" => "user_reports",
                "av_arch" => "avatars",
                "a_arch" => "accounts",
                "r_arch" => "rooms",
                _ => "suggestions",
            };
            let res = crate::admin_nsfw::archive_dispatch(&state, sec, &ref_id, false, &actor).await;
            notice = if res["ok"].as_bool() == Some(true) { format!("Archived -> {}", res["path"].as_str().unwrap_or("")) } else { res["error"].as_str().unwrap_or("Archive failed.").to_string() };
        }
        "a_ban" => {
            let live_ips: Vec<String> = state.get_online_clients_for_user(&ref_id.to_lowercase()).into_iter().map(|c| c.ip.clone()).collect();
            let reason = if input_val.is_empty() { "Rule violation" } else { input_val.as_str() };
            match state.accounts.ban_account(&ref_id, reason, &actor, &live_ips, &[]) {
                Ok((acc, hashes)) => {
                    state.kick_banned_account_sockets(&acc.username_lower, &acc.ban_reason, &hashes);
                    notice = format!("Banned @{}.", acc.username);
                }
                Err(e) => notice = e,
            }
        }
        "a_unban" => match state.accounts.unban_account(&ref_id) {
            Ok((acc, _)) => notice = format!("Unbanned @{}.", acc.username),
            Err(e) => notice = e,
        },
        "a_del" | "a_reset" => {
            let want = if act == "a_del" { "DELETE" } else { "RESET" };
            if input_val.to_uppercase() != want {
                notice = format!("Cancelled — type {} exactly.", want);
            } else {
                match state.accounts.delete_account(&ref_id, &format!("Account {} by administrator", act), &actor, act == "a_del") {
                    Ok((orig, lower, reason, friends)) => {
                        state.kick_deleted_account_sockets(&lower, &reason);
                        for f in friends { state.push_friends_state_to_user(&f); }
                        notice = format!("{} @{}.", want, orig);
                    }
                    Err(e) => notice = e,
                }
            }
        }
        "r_close" => {
            let reason = if input_val.is_empty() { "Room closed by an administrator." } else { input_val.as_str() };
            notice = match state.force_close_room_by_id(&ref_id, reason, &actor) {
                Some(k) => format!("Closed room [{}] ({} player(s) removed).", ref_id, k),
                None => "Room no longer exists.".into(),
            };
        }
        "sg_create" => {
            let (title, question) = match input_val.split_once('|') {
                Some((a, b)) => (a.trim(), b.trim()),
                None => (input_val.as_str(), input_val.as_str()),
            };
            match state.accounts.create_suggestion(title, question, &actor) {
                Ok(sg) => {
                    let payload = json!({
                        "t": "suggestionPrompt",
                        "suggestion": { "id": sg.id, "title": sg.title, "question": sg.question, "createdAt": sg.created_at }
                    });
                    let mut cnt = 0usize;
                    for entry in state.clients.iter() {
                        let c = entry.value();
                        if c.verified.load(Ordering::Relaxed) && c.send_json(&payload) {
                            cnt += 1;
                        }
                    }
                    notice = format!("Suggestion created and pushed to {} online player(s).", cnt);
                }
                Err(e) => notice = e,
            }
        }
        "sg_open" => {
            client.send_json(&state.build_ui_view_payload(&format!("sugg_resp:{}", ref_id), "", "Viewing responses"));
            return;
        }
        "sg_back" => {
            client.send_json(&state.build_ui_view_payload("sugg", "", ""));
            return;
        }
        "sg_toggle" => {
            if let Some(cur) = state.accounts.get_suggestion_by_id(&ref_id) {
                let next = if cur.status == "active" { "closed" } else { "active" };
                state.accounts.set_suggestion_status(&ref_id, next);
                notice = format!("Suggestion {}.", next);
            } else {
                notice = "Suggestion not found.".into();
            }
        }
        "sg_del" => {
            state.accounts.delete_suggestion(&ref_id);
            client.send_json(&state.build_ui_view_payload("sugg", "", "Suggestion deleted."));
            return;
        }
        "g_msg" | "g_warn" => {
            if input_val.chars().count() < 2 {
                notice = "Message is too short.".into();
            } else {
                let kind = if act == "g_warn" { "warn" } else { "info" };
                let payload = json!({ "t": "globalNotice", "kind": kind, "message": input_val, "ts": now_ms() });
                let mut cnt = 0usize;
                for entry in state.clients.iter() {
                    let c = entry.value();
                    if c.verified.load(Ordering::Relaxed) && c.send_json(&payload) {
                        cnt += 1;
                    }
                }
                notice = format!("Global {} sent to {} player(s).", kind, cnt);
            }
        }
        _ => {}
    }
    client.send_json(&state.build_ui_view_payload(&tab, &q, &notice));
}

fn handle_clock_sync(state: &Arc<AppState>, client: &Arc<Client>, msg: &Value) {
    if !rl(client, "clockSync", 10, 4000) {
        return;
    }
    let Some(room_arc) = room_of(state, client) else {
        return;
    };
    let mut room = room_arc.lock();
    if !room.in_game || !room.match_started || room.host_id != client.id {
        return;
    }
    let pos = match msg.get("pos").and_then(Value::as_f64) {
        Some(n) if n.is_finite() && n >= 0.0 => n,
        _ => return,
    };
    let now_ts = now_ms();
    let srv_ts = match msg.get("serverTs").and_then(Value::as_f64) {
        Some(n) if n.is_finite() && n > 1_000_000_000_000.0 => n,
        _ => now_ts as f64,
    };
    let host_ping = room.members.get(&client.id).map(|m| m.ping).unwrap_or(0);
    state.broadcast_room(
        &room,
        &json!({
            "t": "clockSync",
            "pos": pos,
            "serverTs": srv_ts,
            "hostPing": host_ping,
            "ts": now_ts,
        }),
        Some(&client.id),
    );
}

fn handle_mech_key(state: &Arc<AppState>, client: &Arc<Client>, msg: &Value) {
    if !rl(client, "mechKey", 20, 4000) {
        return;
    }
    let Some(room_arc) = room_of(state, client) else {
        return;
    };
    let mut room = room_arc.lock();
    if !room.in_game {
        return;
    }
    let Some(m) = room.members.get(&client.id) else {
        return;
    };
    if m.is_spectator {
        return;
    }
    let key = sanitize_text(&s(msg, "key"), 16).to_uppercase();
    if key != "SPACE" && key != "SHIFT" {
        return;
    }
    let bf_side = m.bf_side;
    let slot_index = m.slot_index;
    state.broadcast_room(
        &room,
        &json!({
            "t": "mechKey",
            "from": client.id,
            "bfSide": bf_side,
            "slotIndex": slot_index,
            "key": key,
        }),
        Some(&client.id),
    );
}

fn handle_fps_update(state: &Arc<AppState>, client: &Arc<Client>, msg: &Value) {
    if !rl(client, "fpsUpdate", 12, 10000) {
        return;
    }
    let Some(room_arc) = room_of(state, client) else {
        return;
    };
    let mut room = room_arc.lock();
    if !room.in_game {
        return;
    }
    let Some(m) = room.members.get_mut(&client.id) else {
        return;
    };
    if m.is_spectator {
        return;
    }
    let raw_fps = msg
        .get("fps")
        .and_then(Value::as_f64)
        .filter(|n| n.is_finite())
        .map(|n| n.round() as i64)
        .unwrap_or(0);
    let clamped = raw_fps.clamp(0, 9999);
    m.fps = clamped;
    state.broadcast_room(
        &room,
        &json!({ "t": "fpsUpdate", "from": client.id, "fps": clamped }),
        Some(&client.id),
    );
}

fn handle_player_ended(state: &Arc<AppState>, client: &Arc<Client>, msg: &Value) {
    let Some(room_arc) = room_of(state, client) else {
        return;
    };
    let mut room = room_arc.lock();
    if !room.in_game {
        return;
    }
    let (is_left, display) = {
        let Some(m) = room.members.get_mut(&client.id) else {
            return;
        };
        if m.is_spectator {
            return;
        }
        if let Some(n) = msg.get("score").and_then(Value::as_f64) {
            m.score = n.round() as i64;
        }
        if let Some(n) = msg.get("misses").and_then(Value::as_f64) {
            m.misses = n.round() as i64;
        }
        if let Some(n) = msg.get("accuracy").and_then(Value::as_f64) {
            m.accuracy = n;
        }
        if let Some(n) = msg.get("sicks").and_then(Value::as_f64) {
            m.sicks = n.round() as i64;
        }
        if let Some(n) = msg.get("goods").and_then(Value::as_f64) {
            m.goods = n.round() as i64;
        }
        if let Some(n) = msg.get("bads").and_then(Value::as_f64) {
            m.bads = n.round() as i64;
        }
        if let Some(n) = msg.get("shits").and_then(Value::as_f64) {
            m.shits = n.round() as i64;
        }
        if let Some(n) = msg.get("maxCombo").and_then(Value::as_f64) {
            m.max_combo = n.round() as i64;
        }
        if let Some(rfc) = msg.get("ratingFC").and_then(Value::as_str) {
            m.rating_fc = sanitize_text(rfc, 16);
        }
        let is_left = msg
            .get("leftMatch")
            .map(|v| v.as_bool() == Some(true))
            .unwrap_or(false)
            || m.rating_fc == "Left";
        m.ended = true;
        m.left_match = is_left;
        if is_left {
            m.ready = true;
        }
        (is_left, String::new())
    };
    if is_left {
        let display = state.get_member_display_name(&room, room.members.get(&client.id));
        state.push_system_chat(&mut room, &format!("{} returned to lobby.", display));
        let st = state.serialize_room_state(&mut room);
        state.broadcast_room(&room, &st, None);
        if !room.match_started {
            state.check_all_players_ready(&mut room);
        }
    }
    drop(room);
    state.check_all_players_ended(&room_arc);
}

fn handle_return_lobby(state: &Arc<AppState>, client: &Arc<Client>) {
    let Some(room_arc) = room_of(state, client) else {
        return;
    };
    let mut room = room_arc.lock();
    if !room.in_game || room.host_id != client.id {
        return;
    }
    let host_is_active = room
        .members
        .get(&client.id)
        .map(|m| !m.is_spectator && !m.left_match)
        .unwrap_or(false);
    let active_ids: Vec<String> = room
        .members
        .iter()
        .filter(|(_, m)| !m.is_spectator)
        .map(|(id, _)| id.clone())
        .collect();
    let has_opponent_playing = room.match_started
        && host_is_active
        && active_ids.iter().any(|id| {
            id != &client.id && room.members.get(id).map(|m| !m.left_match).unwrap_or(false)
        });
    let any_pressed = active_ids.iter().any(|id| {
        room.members
            .get(id)
            .map(|m| {
                m.note_hits > 0
                    || m.sicks + m.goods + m.bads + m.shits + m.misses > 0
                    || m.score != 0
                    || m.max_combo > 0
            })
            .unwrap_or(false)
    });
    if has_opponent_playing && any_pressed {
        let display = if let Some(m) = room.members.get_mut(&client.id) {
            m.ended = true;
            m.left_match = true;
            m.rating_fc = "Left".into();
            m.name.clone()
        } else {
            String::new()
        };
        state.push_system_chat(
            &mut room,
            &format!("{} returned to lobby — opponent wins!", display),
        );
        drop(room);
        state.finalize_match(&room_arc);
        return;
    }
    AppState::clear_match_timers(&mut room);
    room.in_game = false;
    room.match_started = false;
    room.last_start_payload = None;
    room.match_started_at = 0;
    for m in room.members.values_mut() {
        m.ready = false;
        m.lobby_ready = false;
        m.ended = false;
        m.left_match = false;
    }
    state.broadcast_room(
        &room,
        &json!({ "t": "returnLobby", "reason": "Host returned to lobby." }),
        None,
    );
    let st = state.serialize_room_state(&mut room);
    state.broadcast_room(&room, &st, None);
}
