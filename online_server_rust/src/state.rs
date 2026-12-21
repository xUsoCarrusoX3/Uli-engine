use crate::accounts::{Account, AccountStore};
use crate::model::{Client, ManifestEntry, Member, OutMessage, PeerSkin, Room, Transfer};
use crate::util::{self, now_ms, sanitize_text};
use dashmap::DashMap;
use parking_lot::{Mutex, RwLock};
use rand::Rng;
use serde_json::{json, Value};
use std::collections::{HashMap, HashSet, VecDeque};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::Arc;
use std::time::{Duration, Instant};
use tokio::sync::{mpsc, Notify};

pub const MAX_GLOBAL_TRANSFERS: usize = 120;
pub const MAX_HOST_CONCURRENT_TRANSFERS: usize = 6;
pub const HOST_DIRECT_SLOTS_BEFORE_SEED: usize = 2;
pub const END_GRACE_MS: u64 = 6000;
pub const READY_TIMEOUT_MS: u64 = 75000;
pub const HELLO_TIMEOUT_MS: u64 = 6500;
pub const TRANSFER_TIMEOUT_MS: u64 = 10 * 60 * 1000;

#[derive(Default)]
pub struct TransferHub {
    pub transfers: HashMap<String, Transfer>,
    pub queue: VecDeque<String>,
}

#[derive(Clone, Debug, Default)]
struct LoginFailure {
    count: u32,
    last_fail_at: Option<Instant>,
    locked_until: Option<Instant>,
}

pub struct AppState {
    pub clients: DashMap<String, Arc<Client>>,
    pub rooms: DashMap<String, Arc<Mutex<Room>>>,
    pub transfers: Mutex<TransferHub>,
    pub transfer_seq: AtomicU64,
    pub accounts: Arc<AccountStore>,
    pub manifest: RwLock<Value>,
    pub started_at: Instant,
    pub ip_rate: Mutex<HashMap<String, VecDeque<Instant>>>,
    pub ip_connections: Mutex<HashMap<String, usize>>,
    pub login_failures: Mutex<HashMap<String, LoginFailure>>,
    pub online_users: Mutex<HashMap<String, HashSet<String>>>,
    pub report_target_cooldowns: Mutex<HashMap<String, i64>>,
    pub bug_report_ip_hits: Mutex<HashMap<String, VecDeque<Instant>>>,
    pub bug_report_dupes: Mutex<HashMap<String, i64>>,
    pub bug_reports: Mutex<Vec<Value>>,
    pub stats_notify: Notify,
}

impl AppState {
    pub fn new(accounts: Arc<AccountStore>, manifest: Value) -> Self {
        Self {
            clients: DashMap::new(),
            rooms: DashMap::new(),
            transfers: Mutex::new(TransferHub::default()),
            transfer_seq: AtomicU64::new(1),
            accounts,
            manifest: RwLock::new(manifest),
            started_at: Instant::now(),
            ip_rate: Mutex::new(HashMap::new()),
            ip_connections: Mutex::new(HashMap::new()),
            login_failures: Mutex::new(HashMap::new()),
            online_users: Mutex::new(HashMap::new()),
            report_target_cooldowns: Mutex::new(HashMap::new()),
            bug_report_ip_hits: Mutex::new(HashMap::new()),
            bug_report_dupes: Mutex::new(HashMap::new()),
            bug_reports: Mutex::new(Vec::new()),
            stats_notify: Notify::new(),
        }
    }

    // ---------------- IP / account security ----------------

    pub fn check_ip_rate(&self, ip: &str, bucket: &str, max: usize, window_ms: u64) -> bool {
        let key = format!("{}:{}", ip, bucket);
        let now = Instant::now();
        let cutoff = now
            .checked_sub(Duration::from_millis(window_ms))
            .unwrap_or(now);
        let mut map = self.ip_rate.lock();
        if map.len() > 10000 {
            map.clear();
        }
        let list = map.entry(key).or_default();
        while let Some(t) = list.front() {
            if *t <= cutoff {
                list.pop_front();
            } else {
                break;
            }
        }
        if list.len() >= max {
            return false;
        }
        list.push_back(now);
        true
    }

    pub fn get_account_lockout_remaining_ms(&self, username: &str) -> i64 {
        let key = username.trim().to_lowercase();
        if key.is_empty() {
            return 0;
        }
        let now = Instant::now();
        let mut map = self.login_failures.lock();
        let Some(rec) = map.get(&key) else {
            return 0;
        };
        if let Some(until) = rec.locked_until {
            if until > now {
                return until.duration_since(now).as_millis() as i64;
            }
        }
        if rec
            .last_fail_at
            .map(|t| now.duration_since(t) > Duration::from_secs(15 * 60))
            .unwrap_or(false)
        {
            map.remove(&key);
        }
        0
    }

    pub fn record_account_login_failure(&self, username: &str) {
        let key = username.trim().to_lowercase();
        if key.is_empty() {
            return;
        }
        let now = Instant::now();
        let mut map = self.login_failures.lock();
        if map.len() > 10000 {
            map.clear();
        }
        let rec = map.entry(key).or_default();
        if rec
            .last_fail_at
            .map(|t| now.duration_since(t) > Duration::from_secs(15 * 60))
            .unwrap_or(false)
        {
            rec.count = 0;
            rec.locked_until = None;
        }
        rec.count += 1;
        rec.last_fail_at = Some(now);
        if rec.count >= 5 {
            rec.locked_until = Some(now + Duration::from_secs(5 * 60));
            rec.count = 0;
        }
    }

    pub fn clear_account_login_failures(&self, username: &str) {
        let key = username.trim().to_lowercase();
        if !key.is_empty() {
            self.login_failures.lock().remove(&key);
        }
    }

    pub fn ip_connection_count(&self, ip: &str) -> usize {
        *self.ip_connections.lock().get(ip).unwrap_or(&0)
    }

    pub fn inc_ip_connection(&self, ip: &str) {
        let mut map = self.ip_connections.lock();
        *map.entry(ip.to_string()).or_insert(0) += 1;
    }

    pub fn dec_ip_connection(&self, ip: &str) {
        let mut map = self.ip_connections.lock();
        let cur = *map.get(ip).unwrap_or(&0);
        if cur <= 1 {
            map.remove(ip);
        } else {
            map.insert(ip.to_string(), cur - 1);
        }
    }

    pub fn client_count(&self) -> usize {
        self.clients.len()
    }

    // ---------------- Accounts / friends ----------------

    pub fn attach_client_account(&self, client: &Arc<Client>, acc: &Account, raw_token: &str) {
        if !raw_token.is_empty() {
            *client.auth_token.lock() = raw_token.to_string();
        }
        if let Some(prev) = client.account_lower() {
            if prev != acc.username_lower {
                self.detach_client_account(client, false);
            }
        }
        *client.account_lower.lock() = Some(acc.username_lower.clone());
        *client.account_name.lock() = acc.username.clone();
        *client.name.lock() = acc.username.clone();
        match acc.voice_consent {
            -1 => client.voice_enabled.store(false, Ordering::Relaxed),
            1 if client.voice_enabled.load(Ordering::Relaxed) => {
                client.voice_enabled.store(true, Ordering::Relaxed)
            }
            _ => {}
        }
        let cur_skin = client.skin();
        if !acc.skin.is_empty() && cur_skin.is_empty() {
            *client.skin.lock() = acc.skin.clone();
        } else if !cur_skin.is_empty() && acc.skin != cur_skin {
            self.accounts.update_skin(&acc.username_lower, &cur_skin);
        }
        self.online_users
            .lock()
            .entry(acc.username_lower.clone())
            .or_default()
            .insert(client.id.clone());
        if let Some(room_id) = client.room_id() {
            if let Some(room) = self.rooms.get(&room_id).map(|r| r.clone()) {
                let mut r = room.lock();
                if let Some(m) = r.members.get_mut(&client.id) {
                    m.name = client.name();
                    let sk = client.skin();
                    if !sk.is_empty() {
                        m.skin = sk;
                    }
                }
                let payload = self.serialize_room_state(&mut r);
                self.broadcast_room(&r, &payload, None);
            }
        }
        self.notify_friends_of_user(&acc.username_lower);
    }

    pub fn detach_client_account(&self, client: &Arc<Client>, notify: bool) {
        let Some(prev) = client.account_lower() else {
            return;
        };
        {
            let mut map = self.online_users.lock();
            if let Some(set) = map.get_mut(&prev) {
                set.remove(&client.id);
                if set.is_empty() {
                    map.remove(&prev);
                    drop(map);
                    self.accounts.touch_last_seen(&prev);
                }
            }
        }
        *client.account_lower.lock() = None;
        *client.account_name.lock() = String::new();
        if notify {
            client.auth_token.lock().clear();
        }
        if notify {
            self.notify_friends_of_user(&prev);
        }
    }

    pub fn get_online_clients_for_user(&self, lower: &str) -> Vec<Arc<Client>> {
        let ids: Vec<String> = self
            .online_users
            .lock()
            .get(lower)
            .map(|s| s.iter().cloned().collect())
            .unwrap_or_default();
        ids.into_iter()
            .filter_map(|id| self.clients.get(&id).map(|c| c.clone()))
            .filter(|c| !c.is_closed())
            .collect()
    }

    pub fn build_friends_payload(&self, acc: &Account) -> Value {
        let mut friends = Vec::new();
        for f_lower in &acc.friends {
            let Some(f_acc) = self.accounts.get_account(f_lower) else {
                continue;
            };
            let live = self.get_online_clients_for_user(f_lower);
            let mut status = "offline";
            let mut room_id = String::new();
            let mut room_name = String::new();
            let mut has_password = false;
            let mut song = String::new();
            if !live.is_empty() {
                status = "online";
                for lc in &live {
                    if let Some(rid) = lc.room_id() {
                        if let Some(room_arc) = self.rooms.get(&rid).map(|r| r.clone()) {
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
            let last_seen_at = f_acc.last_seen_at;
            let last_seen_ago_sec = if status == "offline" && last_seen_at > 0 {
                ((now_ms() - last_seen_at) / 1000).max(0)
            } else {
                0
            };
            friends.push(json!({
                "username": f_acc.username,
                "status": status,
                "roomId": room_id,
                "roomName": room_name,
                "hasPassword": has_password,
                "song": song,
                "skin": f_acc.skin,
                "bio": f_acc.bio,
                "avatarHash": f_acc.avatar_hash,
                "wins": f_acc.wins,
                "matches": f_acc.matches,
                "lastSeenAt": last_seen_at,
                "lastSeenAgoSec": last_seen_ago_sec,
            }));
        }
        let rank = |s: &str| match s {
            "lobby" => 0,
            "online" => 1,
            "ingame" => 2,
            "offline" => 3,
            _ => 9,
        };
        friends.sort_by(|a, b| {
            let ra = rank(a["status"].as_str().unwrap_or(""));
            let rb = rank(b["status"].as_str().unwrap_or(""));
            if ra != rb {
                ra.cmp(&rb)
            } else {
                let ua = a["username"].as_str().unwrap_or("");
                let ub = b["username"].as_str().unwrap_or("");
                ua.to_lowercase().cmp(&ub.to_lowercase())
            }
        });
        let incoming: Vec<Value> = acc
            .incoming
            .iter()
            .filter_map(|r| {
                self.accounts
                    .get_account(&r.u)
                    .map(|a| json!({"username": a.username, "at": r.at}))
            })
            .collect();
        let outgoing: Vec<Value> = acc
            .outgoing
            .iter()
            .filter_map(|r| {
                self.accounts
                    .get_account(&r.u)
                    .map(|a| json!({"username": a.username, "at": r.at}))
            })
            .collect();
        json!({
            "t": "friendsState",
            "loggedIn": true,
            "account": AccountStore::self_profile(acc),
            "friends": friends,
            "incoming": incoming,
            "outgoing": outgoing,
        })
    }

    pub fn push_friends_state_to_user(&self, lower: &str) {
        let Some(acc) = self.accounts.get_account(lower) else {
            return;
        };
        let live = self.get_online_clients_for_user(lower);
        if live.is_empty() {
            return;
        }
        let payload = self.build_friends_payload(&acc);
        for c in live {
            c.send_json(&payload);
        }
    }

    pub fn notify_friends_of_user(&self, lower: &str) {
        let Some(acc) = self.accounts.get_account(lower) else {
            return;
        };
        for f_lower in &acc.friends {
            self.push_friends_state_to_user(f_lower);
        }
    }

    pub fn broadcast_user_avatar_changed(&self, lower: &str, status: &str, message: &str) {
        let lower = lower.trim().to_lowercase();
        if lower.is_empty() {
            return;
        }
        let acc = self.accounts.get_account(&lower);
        let live = self.get_online_clients_for_user(&lower);
        let mut touched_rooms: HashSet<String> = HashSet::new();
        for lc in &live {
            if let Some(acc) = &acc {
                if !status.is_empty() {
                    lc.send_json(&json!({
                        "t": "avatarResult",
                        "ok": true,
                        "status": status,
                        "message": message,
                        "account": AccountStore::self_profile(acc),
                    }));
                }
            }
            if let Some(rid) = lc.room_id() {
                touched_rooms.insert(rid);
            }
        }
        for rid in touched_rooms {
            if let Some(room) = self.rooms.get(&rid).map(|r| r.clone()) {
                self.broadcast_room_state(&room);
            }
        }
        self.notify_friends_of_user(&lower);
    }

    // ---------------- Serialization helpers ----------------

    pub fn reassign_slots(room: &mut Room) {
        let mut bf = 0i64;
        let mut dad = 0i64;
        for m in room.members.values_mut() {
            if m.is_spectator {
                m.slot_index = -1;
            } else if m.bf_side {
                m.slot_index = bf;
                bf += 1;
            } else {
                m.slot_index = dad;
                dad += 1;
            }
        }
    }

    pub fn enforce_room_side_mode(&self, room: &mut Room) {
        if room.side_mode != "bf" && room.side_mode != "dad" {
            return;
        }
        let forced = room.side_mode == "bf";
        for m in room.members.values_mut() {
            if !m.is_spectator {
                m.bf_side = forced;
            }
        }
        Self::reassign_slots(room);
    }

    pub fn assign_room_display_names(&self, room: &mut Room) {
        let mut guest_counts: HashMap<String, usize> = HashMap::new();
        for m in room.members.values_mut() {
            let c = self.clients.get(&m.id).map(|x| x.clone());
            let is_acc = c
                .as_ref()
                .map(|c| c.account_lower().is_some())
                .unwrap_or(false);
            m.is_account = is_acc;
            if is_acc {
                let acc_name = sanitize_text(
                    &c.as_ref()
                        .map(|c| {
                            let n = c.account_name();
                            if n.is_empty() {
                                m.name.clone()
                            } else {
                                n
                            }
                        })
                        .unwrap_or_else(|| m.name.clone()),
                    24,
                );
                let acc_name = util::strip_name_prefix(&acc_name);
                m.username = acc_name.to_lowercase();
                m.name = acc_name.clone();
                m.display_name = format!("@{}", acc_name);
            } else {
                let base = util::sanitize_guest_base_name(&m.name, &m.id);
                m.name = base.clone();
                let key = base.to_lowercase();
                let cnt = guest_counts.entry(key).or_insert(0);
                *cnt += 1;
                let cnt = *cnt;
                m.display_name = if cnt > 1 {
                    format!("~{} ({})", base, cnt)
                } else {
                    format!("~{}", base)
                };
            }
        }
    }

    pub fn get_member_display_name(&self, room: &Room, member: Option<&Member>) -> String {
        let Some(m) = member else {
            return "Player".into();
        };
        if !m.display_name.is_empty() {
            return m.display_name.clone();
        }
        let is_acc = m.is_account;
        let base = if is_acc {
            let n = sanitize_text(&m.name, 24);
            util::strip_name_prefix(&n)
        } else {
            util::sanitize_guest_base_name(&m.name, &m.id)
        };
        let _ = room;
        format!("{}{}", if is_acc { "@" } else { "~" }, base)
    }

    pub fn serialize_member(&self, m: &Member) -> Value {
        let mut avatar_hash = String::new();
        if m.is_account {
            let lower = m.username.trim().to_lowercase();
            let lower = if lower.is_empty() {
                m.name.trim().to_lowercase()
            } else {
                lower
            };
            if !lower.is_empty() {
                avatar_hash = self.accounts.avatar_hash_for(&lower);
            }
        }
        m.to_value(Some(&avatar_hash))
    }

    pub fn serialize_room_state(&self, room: &mut Room) -> Value {
        self.assign_room_display_names(room);
        self.enforce_room_side_mode(room);
        Self::reassign_slots(room);
        let members: Vec<Value> = room
            .members
            .values()
            .map(|m| self.serialize_member(m))
            .collect();
        json!({
            "t": "roomState",
            "room": {
                "id": room.id,
                "name": room.name,
                "hostId": room.host_id,
                "songSelectorId": if room.song_selector_id.is_empty() { room.host_id.clone() } else { room.song_selector_id.clone() },
                "songProviderId": if room.song_provider_id.is_empty() { room.host_id.clone() } else { room.song_provider_id.clone() },
                "isPrivate": room.is_private,
                "hasPassword": !room.password.is_empty(),
                "maxPlayers": room.max_players,
                "noFail": room.no_fail,
                "allowSkins": room.allow_skins,
                "disableModcharts": room.disable_modcharts,
                "notesOnly": room.notes_only,
                "turnCountdown": room.turn_countdown,
                "fairPlayLock": room.fair_play_lock,
                "disableShaders": room.shaders_policy == "off",
                "shadersPolicy": room.shaders_policy,
                "sideMode": room.side_mode,
                "hasModchart": room.has_modchart,
                "modchartInfo": room.modchart_info,
                "hostDisableNoteRGB": room.host_disable_note_rgb,
                "hostDisableNoteRGBPixel": room.host_disable_note_rgb_pixel,
                "hostColorlessNotes": room.host_colorless_notes,
                "hostDisableSplashRGB": room.host_disable_splash_rgb,
                "hostNoteColorScope": room.host_note_color_scope,
                "winCondition": room.win_condition,
                "syncMode": room.sync_mode,
                "streamOptimized": room.stream_optimized,
                "streamOptExtreme": room.stream_opt_extreme,
                "inGame": room.in_game,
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
                "manifestCount": room.manifest.len(),
                "manifestTotalBytes": room.manifest_total_bytes,
                "members": members,
            }
        })
    }

    pub fn serialize_public_rooms(&self) -> Vec<Value> {
        let mut list = Vec::new();
        for entry in self.rooms.iter() {
            let room_arc = entry.value().clone();
            let room = room_arc.lock();
            if room.members.is_empty() {
                continue;
            }
            let host = room.members.get(&room.host_id);
            let mut active_players = 0usize;
            let mut total_visible = 0usize;
            for m in room.members.values() {
                total_visible += 1;
                if !m.is_spectator {
                    active_players += 1;
                }
            }
            let host_is_account = host.map(|h| h.is_account).unwrap_or(false);
            let host_avatar_hash = host
                .filter(|h| h.is_account)
                .map(|h| {
                    let lower = if !h.username.is_empty() {
                        h.username.clone()
                    } else {
                        h.name.to_lowercase()
                    };
                    self.accounts.avatar_hash_for(&lower)
                })
                .unwrap_or_default();
            list.push(json!({
                "id": room.id,
                "name": room.name,
                "hostName": host.map(|h| h.name.clone()).unwrap_or_else(|| "Host".into()),
                "hostIsAccount": host_is_account,
                "hostAvatarHash": host_avatar_hash,
                "song": if room.song.is_empty() { "No song selected".to_string() } else { room.song.clone() },
                "modFolder": room.mod_folder,
                "playerCount": active_players,
                "totalCount": total_visible,
                "maxPlayers": room.max_players,
                "inGame": room.in_game,
                "hasPassword": !room.password.is_empty(),
                "streamOptimized": room.stream_optimized,
                "syncMode": room.sync_mode,
                "winCondition": room.win_condition,
                "version": room.version,
            }));
        }
        list
    }

    // ---------------- Broadcast helpers ----------------

    pub fn broadcast_room(&self, room: &Room, payload: &Value, exclude_id: Option<&str>) {
        let text: Arc<str> = match serde_json::to_string(payload) {
            Ok(s) => Arc::from(s),
            Err(_) => return,
        };
        for cid in room.members.keys() {
            if exclude_id.map(|e| e == cid).unwrap_or(false) {
                continue;
            }
            if let Some(c) = self.clients.get(cid).map(|c| c.clone()) {
                c.send_text(text.clone());
            }
        }
    }

    pub fn broadcast_room_arc(
        &self,
        room: &Arc<Mutex<Room>>,
        payload: &Value,
        exclude_id: Option<&str>,
    ) {
        let ids: Vec<String> = {
            let r = room.lock();
            r.members.keys().cloned().collect()
        };
        let text: Arc<str> = match serde_json::to_string(payload) {
            Ok(s) => Arc::from(s),
            Err(_) => return,
        };
        for cid in ids {
            if exclude_id.map(|e| e == cid).unwrap_or(false) {
                continue;
            }
            if let Some(c) = self.clients.get(&cid).map(|c| c.clone()) {
                c.send_text(text.clone());
            }
        }
    }

    pub fn broadcast_room_state(&self, room: &Arc<Mutex<Room>>) {
        let payload = {
            let mut r = room.lock();
            self.serialize_room_state(&mut r)
        };
        self.broadcast_room_arc(room, &payload, None);
    }

    pub fn push_system_chat(&self, room: &mut Room, text: &str) {
        let msg = json!({
            "t": "chat",
            "from": "",
            "name": "System",
            "text": sanitize_text(text, 220),
            "system": true,
            "ts": now_ms(),
        });
        room.chat.push_back(msg.clone());
        while room.chat.len() > util::MAX_CHAT_HISTORY {
            room.chat.pop_front();
        }
        self.broadcast_room(room, &msg, None);
    }

    pub fn send_manifest_to_client(&self, room: &Room, client: &Arc<Client>) {
        if room.song.is_empty() {
            return;
        }
        client.send_json(&json!({
            "t": "songManifest",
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
            "syncMode": room.sync_mode,
            "streamOptimized": room.stream_optimized,
            "streamOptExtreme": room.stream_opt_extreme,
            "totalBytes": room.manifest_total_bytes,
            "files": room.manifest,
        }));
    }

    pub fn count_visible_rooms(&self) -> usize {
        self.rooms
            .iter()
            .filter(|e| {
                let r = e.value().lock();
                !r.members.is_empty()
            })
            .count()
    }

    pub fn broadcast_server_stats(&self) {
        let payload = json!({
            "t": "serverStats",
            "onlineCount": self.clients.len(),
            "roomCount": self.count_visible_rooms(),
        });
        for c in self.clients.iter() {
            let c = c.value().clone();
            if c.verified.load(Ordering::Relaxed) {
                c.send_json(&payload);
            }
        }
    }

    pub fn latest_manifest_info(&self) -> (String, String) {
        let m = self.manifest.read().clone();
        let ver = m["displayVersion"]
            .as_str()
            .or_else(|| m["version"].as_str())
            .or_else(|| m["tag"].as_str())
            .unwrap_or("")
            .to_string();
        let commit = m["commit"].as_str().unwrap_or("").to_string();
        (ver, commit)
    }

    pub fn update_manifest(&self, data: Value) {
        let prev = self.manifest.read().clone();
        let prev_commit = prev["commit"].as_str().unwrap_or("").to_string();
        let prev_ver = prev["displayVersion"]
            .as_str()
            .or_else(|| prev["version"].as_str())
            .unwrap_or("")
            .to_string();
        let next_commit = data["commit"].as_str().unwrap_or("").to_string();
        let next_ver = data["displayVersion"]
            .as_str()
            .or_else(|| data["version"].as_str())
            .unwrap_or("")
            .to_string();
        *self.manifest.write() = data;
        if (!prev_commit.is_empty() && !next_commit.is_empty() && prev_commit != next_commit)
            || (!prev_ver.is_empty() && !next_ver.is_empty() && prev_ver != next_ver)
        {
            self.notify_outdated_clients();
        }
    }

    pub fn notify_outdated_clients(&self) {
        let (latest_ver, _latest_commit) = self.latest_manifest_info();
        let latest_ver = if latest_ver.is_empty() {
            "new".to_string()
        } else {
            latest_ver
        };
        let clients: Vec<Arc<Client>> = self.clients.iter().map(|e| e.value().clone()).collect();
        for client in clients {
            if !client.verified.load(Ordering::Relaxed) {
                continue;
            }
            let raw_ver = client.version();
            if util::is_supported_client_version(&raw_ver) {
                continue;
            }
            let room = client
                .room_id()
                .and_then(|rid| self.rooms.get(&rid).map(|r| r.clone()));
            match room {
                None => {
                    client.server_update_pending.store(true, Ordering::Relaxed);
                }
                Some(room_arc) => {
                    let in_game = room_arc.lock().in_game;
                    if in_game {
                        if !client.server_update_pending.swap(true, Ordering::Relaxed) {
                            client.send_json(&json!({
                                "t": "serverUpdate",
                                "inGame": true,
                                "latestVersion": latest_ver,
                                "message": format!("Uli Engine updated ({}). Finish your song — the room will close afterward.", latest_ver),
                            }));
                        }
                    } else if !client.server_update_sent.swap(true, Ordering::Relaxed) {
                        client.server_update_pending.store(true, Ordering::Relaxed);
                        client.send_json(&json!({
                            "t": "serverUpdate",
                            "inGame": false,
                            "latestVersion": latest_ver,
                            "message": format!("Room closed because Uli Engine was updated ({}).", latest_ver),
                        }));
                        let c = client.clone();
                        tokio::spawn(async move {
                            tokio::time::sleep(Duration::from_millis(450)).await;
                            c.close(4003, "Server updated");
                        });
                    }
                }
            }
        }
    }

    // ---------------- Match helpers ----------------

    pub fn clear_match_timers(room: &mut Room) {
        if let Some(h) = room.ready_timer.take() {
            h.abort();
        }
        if let Some(h) = room.end_timer.take() {
            h.abort();
        }
    }

    pub fn check_all_players_ready(&self, room: &mut Room) {
        if !room.in_game || room.match_started {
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
                .map(|m| m.ready || m.left_match)
                .unwrap_or(false)
        });
        if !all_ready {
            return;
        }
        room.match_started = true;
        if let Some(h) = room.ready_timer.take() {
            h.abort();
        }
        let mut max_half_rtt = 0.0f64;
        for id in &active_ids {
            if let Some(m) = room.members.get(id) {
                if m.left_match {
                    continue;
                }
                let half = ((m.ping.max(0) as f64) * 0.5).min(350.0);
                if half > max_half_rtt {
                    max_half_rtt = half;
                }
            }
        }
        let now_ts = now_ms();
        let lead = ((max_half_rtt + 600.0).round() as i64).clamp(850, 1500);
        let start_at = now_ts + lead;
        room.match_started_at = start_at;
        let ids: Vec<String> = room.members.keys().cloned().collect();
        for cid in ids {
            let Some(m) = room.members.get(&cid) else {
                continue;
            };
            if m.left_match {
                continue;
            }
            let Some(c) = self.clients.get(&cid).map(|c| c.clone()) else {
                continue;
            };
            let my_half = ((m.ping.max(0) as f64) * 0.5).min(350.0);
            let start_delay = ((lead as f64 - my_half).round() as i64).max(50);
            c.send_json(&json!({
                "t": "startSong",
                "ts": now_ts,
                "serverTs": now_ts,
                "startAtServerMs": start_at,
                "startDelayMs": start_delay,
            }));
        }
    }

    fn finalize_match_locked(&self, room: &mut Room) -> Vec<String> {
        if !room.in_game {
            return Vec::new();
        }
        Self::clear_match_timers(room);
        room.in_game = false;
        room.match_started = false;
        room.last_start_payload = None;
        room.match_started_at = 0;
        self.assign_room_display_names(room);

        struct Row {
            id: String,
            name: String,
            display_name: String,
            is_account: bool,
            bf_side: bool,
            slot_index: i64,
            skin: String,
            score: i64,
            misses: i64,
            accuracy: f64,
            sicks: i64,
            goods: i64,
            bads: i64,
            shits: i64,
            max_combo: i64,
            rating_fc: String,
        }
        let mut results: Vec<Row> = room
            .members
            .values()
            .filter(|m| !m.is_spectator)
            .map(|m| Row {
                id: m.id.clone(),
                name: m.name.clone(),
                display_name: self.get_member_display_name(room, Some(m)),
                is_account: m.is_account,
                bf_side: m.bf_side,
                slot_index: m.slot_index,
                skin: m.skin.clone(),
                score: m.score,
                misses: m.misses,
                accuracy: m.accuracy,
                sicks: m.sicks,
                goods: m.goods,
                bads: m.bads,
                shits: m.shits,
                max_combo: m.max_combo,
                rating_fc: m.rating_fc.clone(),
            })
            .collect();
        let win_cond = if room.win_condition.is_empty() {
            "score".to_string()
        } else {
            room.win_condition.clone()
        };
        results.sort_by(|a, b| {
            let a_left = if a.rating_fc == "Left" { 1 } else { 0 };
            let b_left = if b.rating_fc == "Left" { 1 } else { 0 };
            if a_left != b_left {
                return a_left.cmp(&b_left);
            }
            match win_cond.as_str() {
                "accuracy" => {
                    if (b.accuracy - a.accuracy).abs() > 0.001 {
                        return b
                            .accuracy
                            .partial_cmp(&a.accuracy)
                            .unwrap_or(std::cmp::Ordering::Equal);
                    }
                    if a.misses != b.misses {
                        return a.misses.cmp(&b.misses);
                    }
                    b.score.cmp(&a.score)
                }
                "misses" => {
                    if a.misses != b.misses {
                        return a.misses.cmp(&b.misses);
                    }
                    if (b.accuracy - a.accuracy).abs() > 0.001 {
                        return b
                            .accuracy
                            .partial_cmp(&a.accuracy)
                            .unwrap_or(std::cmp::Ordering::Equal);
                    }
                    b.score.cmp(&a.score)
                }
                _ => {
                    if b.score != a.score {
                        return b.score.cmp(&a.score);
                    }
                    if (b.accuracy - a.accuracy).abs() > 0.001 {
                        return b
                            .accuracy
                            .partial_cmp(&a.accuracy)
                            .unwrap_or(std::cmp::Ordering::Equal);
                    }
                    a.misses.cmp(&b.misses)
                }
            }
        });

        let mut bf_team = 0i64;
        let mut dad_team = 0i64;
        for r in &results {
            if r.bf_side {
                bf_team += r.score;
            } else {
                dad_team += r.score;
            }
        }
        let any_notes = results.iter().any(|r| {
            r.sicks + r.goods + r.bads + r.shits + r.misses > 0 || r.score != 0 || r.max_combo > 0
        });
        let any_left = results.iter().any(|r| r.rating_fc == "Left");
        let no_contest_zero = !any_notes && any_left;
        let mut winner_id = String::new();
        if no_contest_zero {
            winner_id = "TIE".into();
        } else if results.len() >= 2 {
            let r0 = &results[0];
            let r1 = &results[1];
            let tied = if (r0.rating_fc == "Left") == (r1.rating_fc == "Left") {
                match win_cond.as_str() {
                    "accuracy" => {
                        (r0.accuracy - r1.accuracy).abs() <= 0.001
                            && r0.misses == r1.misses
                            && r0.score == r1.score
                    }
                    "misses" => {
                        r0.misses == r1.misses
                            && (r0.accuracy - r1.accuracy).abs() <= 0.001
                            && r0.score == r1.score
                    }
                    _ => {
                        r0.score == r1.score
                            && (r0.accuracy - r1.accuracy).abs() <= 0.001
                            && r0.misses == r1.misses
                    }
                }
            } else {
                false
            };
            winner_id = if tied { "TIE".into() } else { r0.id.clone() };
        } else if results.len() == 1 {
            winner_id = results[0].id.clone();
        }

        let mut notify_accounts: Vec<String> = Vec::new();
        if results.len() >= 2 && !no_contest_zero {
            for r in &results {
                if r.is_account && r.rating_fc != "Left" {
                    let lower = self
                        .clients
                        .get(&r.id)
                        .and_then(|c| c.account_lower())
                        .or_else(|| {
                            let n = r.name.to_lowercase();
                            if n.is_empty() {
                                None
                            } else {
                                Some(n)
                            }
                        });
                    if let Some(lower) = lower {
                        self.accounts.record_match_result(&lower, winner_id == r.id);
                        notify_accounts.push(lower);
                    }
                }
            }
        }

        for m in room.members.values_mut() {
            m.ready = false;
            m.ended = false;
            m.left_match = false;
            if let Some(c) = self.clients.get(&m.id).map(|c| c.clone()) {
                if let Some(lower) = c.account_lower() {
                    if !notify_accounts.contains(&lower) {
                        notify_accounts.push(lower);
                    }
                }
            }
        }

        let res_song = if room.active_match_song.as_deref().unwrap_or("").is_empty() {
            room.song.clone()
        } else {
            room.active_match_song.clone().unwrap_or_default()
        };
        let res_diff = if room.active_match_diff.is_empty() {
            room.diff.clone()
        } else {
            room.active_match_diff.clone()
        };
        let res_mod = if room.active_match_mod_folder.is_empty() {
            room.mod_folder.clone()
        } else {
            room.active_match_mod_folder.clone()
        };
        let res_win = if room.active_match_win_condition.is_empty() {
            win_cond.clone()
        } else {
            room.active_match_win_condition.clone()
        };
        room.active_match_song = Some(String::new());
        room.active_match_diff.clear();
        room.active_match_mod_folder.clear();
        room.active_match_win_condition.clear();

        let result_values: Vec<Value> = results
            .iter()
            .map(|r| {
                json!({
                    "id": r.id,
                    "name": r.name,
                    "displayName": r.display_name,
                    "isAccount": r.is_account,
                    "bfSide": r.bf_side,
                    "slotIndex": r.slot_index,
                    "skin": r.skin,
                    "score": r.score,
                    "misses": r.misses,
                    "accuracy": r.accuracy,
                    "sicks": r.sicks,
                    "goods": r.goods,
                    "bads": r.bads,
                    "shits": r.shits,
                    "maxCombo": r.max_combo,
                    "ratingFC": r.rating_fc,
                })
            })
            .collect();
        let msg = json!({
            "t": "matchResults",
            "song": res_song,
            "diff": res_diff,
            "modFolder": res_mod,
            "winCondition": res_win,
            "winnerId": winner_id,
            "bfTeamScore": bf_team,
            "dadTeamScore": dad_team,
            "results": result_values,
        });
        self.broadcast_room(room, &msg, None);
        let state = self.serialize_room_state(room);
        self.broadcast_room(room, &state, None);
        notify_accounts
    }

    pub fn finalize_match(self: &Arc<Self>, room: &Arc<Mutex<Room>>) -> Vec<String> {
        let accounts = {
            let mut r = room.lock();
            self.finalize_match_locked(&mut r)
        };
        for lower in accounts {
            self.push_friends_state_to_user(&lower);
        }
        let me = self.clone();
        tokio::spawn(async move {
            tokio::time::sleep(Duration::from_millis(1200)).await;
            me.notify_outdated_clients();
        });
        Vec::new()
    }

    pub fn check_all_players_ended(self: &Arc<Self>, room: &Arc<Mutex<Room>>) {
        let (in_game, active_empty, all_ended, any_finished, has_timer) = {
            let r = room.lock();
            if !r.in_game {
                return;
            }
            let active: Vec<&Member> = r.members.values().filter(|m| !m.is_spectator).collect();
            let active_empty = active.is_empty();
            let all_ended = !active_empty && active.iter().all(|m| m.ended);
            let any_finished = active.iter().any(|m| m.ended && !m.left_match);
            (
                r.in_game,
                active_empty,
                all_ended,
                any_finished,
                r.end_timer.is_some(),
            )
        };
        if active_empty {
            room.lock().in_game = false;
            return;
        }
        if all_ended {
            self.finalize_match(room);
        } else if any_finished && !has_timer && in_game {
            let me = self.clone();
            let room_arc = room.clone();
            let handle = tokio::spawn(async move {
                tokio::time::sleep(Duration::from_millis(END_GRACE_MS)).await;
                let should = {
                    let r = room_arc.lock();
                    r.in_game
                };
                if should {
                    me.finalize_match(&room_arc);
                }
            });
            let mut r = room.lock();
            if r.end_timer.is_none() {
                r.end_timer = Some(handle);
            }
        }
    }

    pub fn pick_fallback_song_provider(room: &Room, exclude_id: &str) -> String {
        if !room.host_id.is_empty() && room.host_id != exclude_id {
            if let Some(hm) = room.members.get(&room.host_id) {
                if hm.mod_state == "ready" {
                    return room.host_id.clone();
                }
            }
        }
        for m in room.members.values() {
            if m.id != exclude_id && !m.is_spectator && m.mod_state == "ready" {
                return m.id.clone();
            }
        }
        for m in room.members.values() {
            if m.id != exclude_id && m.mod_state == "ready" {
                return m.id.clone();
            }
        }
        if !room.host_id.is_empty()
            && room.host_id != exclude_id
            && room.members.contains_key(&room.host_id)
        {
            return room.host_id.clone();
        }
        for m in room.members.values() {
            if m.id != exclude_id {
                return m.id.clone();
            }
        }
        String::new()
    }

    pub fn leave_room(self: &Arc<Self>, client: &Arc<Client>, silent: bool) {
        let Some(room_id) = client.room_id() else {
            return;
        };
        client.set_room_id(None);
        self.cancel_transfers_for_client(&client.id, "left");
        if let Some(lower) = client.account_lower() {
            self.notify_friends_of_user(&lower);
        }
        let Some(room_arc) = self.rooms.get(&room_id).map(|r| r.clone()) else {
            return;
        };
        let mut host_changed = false;
        let mut should_remove_room = false;
        let mut should_check_ready = false;
        let mut should_check_ended = false;
        let mut display_name = String::new();
        {
            let mut room = room_arc.lock();
            let was_host = room.host_id == client.id;
            let member = room.members.shift_remove(&client.id);
            display_name = member
                .as_ref()
                .map(|m| self.get_member_display_name(&room, Some(m)))
                .unwrap_or_else(|| "Player".into());
            room.verified_seeders.remove(&client.id);
            room.direct_host_only_guests.remove(&client.id);
            room.peer_skins.remove(&client.id);
            if room.seed_waiters.contains_key(&client.id) {
                room.seed_waiters.remove(&client.id);
            }
            if room.members.is_empty() {
                Self::clear_match_timers(&mut room);
                should_remove_room = true;
            } else {
                if was_host {
                    host_changed = true;
                    let mut next_host_id: Option<String> = None;
                    if room.in_game {
                        for (id, m) in room.members.iter() {
                            if !m.is_spectator && !m.left_match {
                                next_host_id = Some(id.clone());
                                break;
                            }
                        }
                    }
                    if next_host_id.is_none() {
                        for (id, m) in room.members.iter() {
                            if !m.is_spectator {
                                next_host_id = Some(id.clone());
                                break;
                            }
                        }
                    }
                    if next_host_id.is_none() {
                        let first_id = room.members.keys().next().cloned();
                        if let Some(id) = first_id {
                            if let Some(m) = room.members.get_mut(&id) {
                                m.is_spectator = false;
                            }
                            next_host_id = Some(id);
                        }
                    }
                    if let Some(next_id) = next_host_id {
                        let prev_host = room.host_id.clone();
                        room.host_id = next_id.clone();
                        if let Some(m) = room.members.get_mut(&next_id) {
                            m.is_host = true;
                        }
                        if room.song_selector_id.is_empty() || room.song_selector_id == prev_host {
                            room.song_selector_id = next_id.clone();
                        }
                        let dn = room
                            .members
                            .get(&next_id)
                            .map(|m| self.get_member_display_name(&room, Some(m)))
                            .unwrap_or_else(|| "Player".into());
                        self.push_system_chat(&mut room, &format!("{} is now the room host.", dn));
                    }
                } else if room.song_selector_id == client.id {
                    room.song_selector_id = room.host_id.clone();
                    self.push_system_chat(&mut room, "Song Selector returned to Host.");
                }
                if was_host
                    || room.song_provider_id == client.id
                    || room.song_provider_id.is_empty()
                    || !room.members.contains_key(&room.song_provider_id)
                {
                    let next_provider = Self::pick_fallback_song_provider(&room, &client.id);
                    if !next_provider.is_empty() {
                        room.song_provider_id = next_provider;
                    }
                }
                if !silent && member.is_some() {
                    self.push_system_chat(&mut room, &format!("{} left the room.", display_name));
                }
                if room.in_game {
                    if !room.match_started {
                        should_check_ready = true;
                    } else {
                        let active_count =
                            room.members.values().filter(|m| !m.is_spectator).count();
                        if active_count <= 1 {
                            self.push_system_chat(&mut room, "Player disconnected during match.");
                        }
                        should_check_ended = true;
                    }
                }
                if should_check_ready {
                    self.check_all_players_ready(&mut room);
                }
            }
        }
        if should_remove_room {
            self.cancel_transfers_for_room(&room_id, "room_closed");
            self.rooms.remove(&room_id);
            return;
        }
        if host_changed {
            self.cancel_transfers_for_room(&room_id, "host_changed");
            let mut room = room_arc.lock();
            room.verified_seeders.clear();
            room.direct_host_only_guests.clear();
            for w in room.seed_waiters.values() {
                let _ = w;
            }
            room.seed_waiters.clear();
        }
        self.broadcast_room_state(&room_arc);
        if should_check_ended {
            self.check_all_players_ended(&room_arc);
        }
    }

    // ---------------- Swarm / transfers ----------------

    pub fn get_active_transfer_stats(&self) -> (usize, u64) {
        let hub = self.transfers.lock();
        let mut count = 0usize;
        let mut bytes = 0u64;
        for tr in hub.transfers.values() {
            if !tr.queued {
                count += 1;
                bytes += tr.remaining_bytes;
            }
        }
        (count, bytes)
    }

    pub fn queued_transfer_count(&self) -> usize {
        self.transfers.lock().queue.len()
    }

    fn remove_from_queue_locked(hub: &mut TransferHub, tid: &str) {
        if let Some(pos) = hub.queue.iter().position(|x| x == tid) {
            hub.queue.remove(pos);
        }
    }

    fn count_active_uploads_by_host_locked(hub: &TransferHub, host_id: &str) -> usize {
        hub.transfers
            .values()
            .filter(|tr| !tr.queued && tr.host_id == host_id)
            .count()
    }

    fn pick_idle_verified_seeder(&self, room: &Room, guest_id: &str) -> Option<String> {
        if room.verified_seeders.is_empty() {
            return None;
        }
        if room.direct_host_only_guests.contains(guest_id) {
            return None;
        }
        let hub = self.transfers.lock();
        let host_uploads = Self::count_active_uploads_by_host_locked;
        for sid in &room.verified_seeders {
            if sid.is_empty() || sid == guest_id || *sid == room.song_provider_id {
                continue;
            }
            let Some(mem) = room.members.get(sid) else {
                continue;
            };
            if mem.mod_state != "ready" {
                continue;
            }
            let Some(cand) = self.clients.get(sid).map(|c| c.clone()) else {
                continue;
            };
            if !cand.can_seed() || cand.is_closed() {
                continue;
            }
            if host_uploads(&hub, sid) >= 1 {
                continue;
            }
            return Some(sid.clone());
        }
        None
    }

    pub fn new_transfer_id(&self) -> String {
        let n = self.transfer_seq.fetch_add(1, Ordering::Relaxed);
        format!("tr_{:x}_{}", now_ms(), n)
    }

    pub fn dispatch_transfer(&self, room: &Arc<Mutex<Room>>, tr: Transfer, guest_id: &str) {
        let tid = tr.transfer_id.clone();
        let host_id = tr.host_id.clone();
        let queued: bool;
        {
            let mut hub = self.transfers.lock();
            hub.transfers.insert(tid.clone(), tr);
            let active_count = hub.transfers.values().filter(|t| !t.queued).count();
            let host_active = Self::count_active_uploads_by_host_locked(&hub, &host_id);
            if active_count < MAX_GLOBAL_TRANSFERS && host_active < MAX_HOST_CONCURRENT_TRANSFERS {
                if let Some(t) = hub.transfers.get_mut(&tid) {
                    t.queued = false;
                    t.created_at = now_ms();
                    let clone = t.clone();
                    drop(hub);
                    self.start_transfer_now(&clone);
                    return;
                }
                queued = false;
            } else {
                if let Some(t) = hub.transfers.get_mut(&tid) {
                    t.queued = true;
                }
                hub.queue.push_back(tid.clone());
                queued = true;
            }
        }
        if queued {
            let queue_len = self.queued_transfer_count();
            {
                let mut r = room.lock();
                if let Some(m) = r.members.get_mut(guest_id) {
                    m.mod_state = "downloading".into();
                    m.mod_percent = 0;
                }
                let in_game = r.in_game;
                let state = self.serialize_room_state(&mut r);
                self.broadcast_room(&r, &state, None);
                if !in_game {
                    let guest_name = r
                        .members
                        .get(guest_id)
                        .map(|m| m.name.clone())
                        .unwrap_or_else(|| "Player".into());
                    self.push_system_chat(
                        &mut r,
                        &format!(
                            "{} queued for P2P host slot (#{})...",
                            guest_name, queue_len
                        ),
                    );
                }
            }
        }
    }

    fn start_transfer_now(&self, tr: &Transfer) {
        let Some(room_arc) = self.rooms.get(&tr.room_id).map(|r| r.clone()) else {
            self.remove_transfer(&tr.transfer_id);
            return;
        };
        let Some(provider) = self.clients.get(&tr.host_id).map(|c| c.clone()) else {
            self.remove_transfer(&tr.transfer_id);
            return;
        };
        let Some(guest) = self.clients.get(&tr.guest_id).map(|c| c.clone()) else {
            self.remove_transfer(&tr.transfer_id);
            return;
        };
        {
            let mut room = room_arc.lock();
            if let Some(m) = room.members.get_mut(&guest.id) {
                m.mod_state = "downloading".into();
                m.mod_percent = 0;
            }
            guest.send_json(&json!({
                "t": "modTransferStarted",
                "transferId": tr.transfer_id,
                "modFolder": room.mod_folder,
                "fileCount": tr.indices.len(),
                "syncMode": room.sync_mode,
                "streamOptimized": room.stream_optimized,
                "streamOptExtreme": room.stream_opt_extreme,
                "isBaseSong": room.is_base_song,
                "isGuestSeed": tr.is_guest_seed,
                "silent": false,
            }));
            provider.send_json(&json!({
                "t": "modUploadStart",
                "transferId": tr.transfer_id,
                "guestId": guest.id,
                "guestName": guest.name(),
                "silent": false,
                "isGuestSeed": tr.is_guest_seed,
                "modFolder": room.mod_folder,
                "syncMode": room.sync_mode,
                "streamOptimized": room.stream_optimized,
                "streamOptExtreme": room.stream_opt_extreme,
                "files": tr.indices,
            }));
            let state = self.serialize_room_state(&mut room);
            self.broadcast_room(&room, &state, None);
            if !room.in_game {
                let seed_tag = if tr.is_guest_seed {
                    " (P2P assist)"
                } else {
                    ""
                };
                let provider_name = room
                    .members
                    .get(&provider.id)
                    .map(|m| self.get_member_display_name(&room, Some(m)))
                    .unwrap_or_else(|| provider.name());
                let guest_name = room
                    .members
                    .get(&guest.id)
                    .map(|m| self.get_member_display_name(&room, Some(m)))
                    .unwrap_or_else(|| guest.name());
                self.push_system_chat(
                    &mut room,
                    &format!(
                        "Syncing {} files from {}{} to {}...",
                        tr.indices.len(),
                        provider_name,
                        seed_tag,
                        guest_name
                    ),
                );
            }
        }
    }

    pub fn drain_transfer_queue(&self) {
        loop {
            let next = {
                let mut hub = self.transfers.lock();
                let active_count = hub.transfers.values().filter(|t| !t.queued).count();
                if active_count >= MAX_GLOBAL_TRANSFERS {
                    break;
                }
                let mut found: Option<(String, Transfer)> = None;
                let mut idx = 0usize;
                while idx < hub.queue.len() {
                    let tid = &hub.queue[idx];
                    let Some(tr) = hub.transfers.get(tid) else {
                        hub.queue.remove(idx);
                        continue;
                    };
                    let host_active = Self::count_active_uploads_by_host_locked(&hub, &tr.host_id);
                    if host_active >= MAX_HOST_CONCURRENT_TRANSFERS {
                        idx += 1;
                        continue;
                    }
                    let tid = tid.clone();
                    hub.queue.remove(idx);
                    if let Some(t) = hub.transfers.get_mut(&tid) {
                        t.queued = false;
                        t.created_at = now_ms();
                        found = Some((tid, t.clone()));
                    }
                    break;
                }
                found
            };
            match next {
                Some((_tid, tr)) => self.start_transfer_now(&tr),
                None => break,
            }
        }
    }

    pub fn remove_transfer(&self, tid: &str) -> Option<Transfer> {
        let mut hub = self.transfers.lock();
        Self::remove_from_queue_locked(&mut hub, tid);
        hub.transfers.remove(tid)
    }

    pub fn cancel_transfers_for_room(&self, room_id: &str, reason: &str) {
        let removed: Vec<Transfer> = {
            let mut hub = self.transfers.lock();
            let tids: Vec<String> = hub
                .transfers
                .iter()
                .filter(|(_, t)| t.room_id == room_id)
                .map(|(id, _)| id.clone())
                .collect();
            let mut out = Vec::new();
            for tid in tids {
                Self::remove_from_queue_locked(&mut hub, &tid);
                if let Some(t) = hub.transfers.remove(&tid) {
                    out.push(t);
                }
            }
            out
        };
        for tr in removed {
            let host = self.clients.get(&tr.host_id).map(|c| c.clone());
            let guest = self.clients.get(&tr.guest_id).map(|c| c.clone());
            if !tr.queued {
                if let Some(h) = host {
                    h.send_json(&json!({
                        "t": "modCancel",
                        "transferId": tr.transfer_id,
                        "reason": if tr.is_guest_seed { "silent_stop" } else { reason },
                        "silent": tr.is_guest_seed,
                    }));
                }
                if let Some(g) = guest {
                    g.send_json(&json!({
                        "t": "modCancel",
                        "transferId": tr.transfer_id,
                        "reason": reason,
                        "silent": false,
                    }));
                }
            }
        }
        self.drain_transfer_queue();
    }

    pub fn cancel_transfers_for_client(&self, client_id: &str, reason: &str) {
        if let Some(room_id) = self.clients.get(client_id).and_then(|c| c.room_id()) {
            if let Some(room) = self.rooms.get(&room_id).map(|r| r.clone()) {
                let mut r = room.lock();
                if reason != "replaced" {
                    r.verified_seeders.remove(client_id);
                }
                r.seed_waiters.remove(client_id);
            }
        }
        let removed: Vec<(Transfer, bool)> = {
            let mut hub = self.transfers.lock();
            let tids: Vec<String> = hub
                .transfers
                .iter()
                .filter(|(_, t)| t.host_id == client_id || t.guest_id == client_id)
                .map(|(id, _)| id.clone())
                .collect();
            let mut out = Vec::new();
            for tid in tids {
                Self::remove_from_queue_locked(&mut hub, &tid);
                if let Some(tr) = hub.transfers.remove(&tid) {
                    let is_guest_seed_host = tr.is_guest_seed && tr.host_id == client_id;
                    out.push((tr, is_guest_seed_host));
                }
            }
            out
        };
        for (tr, is_seed_host) in removed {
            if is_seed_host {
                if let Some(guest) = self.clients.get(&tr.guest_id).map(|c| c.clone()) {
                    guest.send_json(&json!({
                        "t": "modCancel",
                        "transferId": tr.transfer_id,
                        "reason": "p2p_retry",
                        "seedFallback": true,
                        "silent": false,
                    }));
                    if let Some(room) = self.rooms.get(&tr.room_id).map(|r| r.clone()) {
                        let mut r = room.lock();
                        r.direct_host_only_guests.insert(tr.guest_id.clone());
                        r.verified_seeders.remove(&tr.host_id);
                    }
                }
            } else {
                let other_id = if tr.host_id == client_id {
                    &tr.guest_id
                } else {
                    &tr.host_id
                };
                if let Some(other) = self.clients.get(other_id).map(|c| c.clone()) {
                    let to_host_silent = tr.is_guest_seed && other_id == &tr.host_id;
                    other.send_json(&json!({
                        "t": "modCancel",
                        "transferId": tr.transfer_id,
                        "reason": if to_host_silent { "silent_stop" } else { reason },
                        "silent": to_host_silent,
                    }));
                }
            }
        }
        self.drain_transfer_queue();
    }

    pub fn active_transfer_for_client(&self, client_id: &str) -> Option<Transfer> {
        let hub = self.transfers.lock();
        hub.transfers
            .values()
            .find(|t| !t.queued && (t.host_id == client_id || t.guest_id == client_id))
            .cloned()
    }

    pub fn ack_transfer(&self, transfer_id: &str, guest_id: &str, bytes: u64) -> Option<Transfer> {
        let mut hub = self.transfers.lock();
        let tr = hub.transfers.get_mut(transfer_id)?;
        if tr.guest_id != guest_id {
            return None;
        }
        tr.remaining_bytes = tr.remaining_bytes.saturating_sub(bytes);
        if tr.remaining_bytes == 0 {
            let tid = tr.transfer_id.clone();
            let done = hub.transfers.remove(&tid)?;
            Self::remove_from_queue_locked(&mut hub, &tid);
            Some(done)
        } else {
            None
        }
    }

    pub fn complete_transfer(&self, transfer_id: &str, reason: Option<&str>) {
        let removed = self.remove_transfer(transfer_id);
        if let Some(tr) = removed {
            if reason.is_some() {
                let host = self.clients.get(&tr.host_id).map(|c| c.clone());
                let guest = self.clients.get(&tr.guest_id).map(|c| c.clone());
                if let Some(h) = host {
                    h.send_json(&json!({
                        "t": "modCancel",
                        "transferId": tr.transfer_id,
                        "reason": reason.unwrap_or("cancelled"),
                        "silent": false,
                    }));
                }
                if let Some(g) = guest {
                    g.send_json(&json!({
                        "t": "modCancel",
                        "transferId": tr.transfer_id,
                        "reason": reason.unwrap_or("cancelled"),
                        "silent": false,
                    }));
                }
            }
        }
        self.drain_transfer_queue();
    }

    pub fn reap_transfers(&self) {
        let now = now_ms();
        let removed: Vec<Transfer> = {
            let mut hub = self.transfers.lock();
            let tids: Vec<String> = hub
                .transfers
                .iter()
                .filter(|(_, tr)| {
                    let host_alive = self.clients.contains_key(&tr.host_id);
                    let guest_alive = self.clients.contains_key(&tr.guest_id);
                    !host_alive || !guest_alive || now - tr.created_at > TRANSFER_TIMEOUT_MS as i64
                })
                .map(|(tid, _)| tid.clone())
                .collect();
            let mut removed = Vec::new();
            for tid in &tids {
                Self::remove_from_queue_locked(&mut hub, tid);
                if let Some(tr) = hub.transfers.remove(tid) {
                    removed.push(tr);
                }
            }
            removed
        };
        for tr in removed {
            let host = self.clients.get(&tr.host_id).map(|c| c.clone());
            let guest = self.clients.get(&tr.guest_id).map(|c| c.clone());
            if !tr.queued {
                if let Some(h) = host {
                    h.send_json(&json!({
                        "t": "modCancel",
                        "transferId": tr.transfer_id,
                        "reason": "timeout",
                        "silent": false,
                    }));
                }
                if let Some(g) = guest {
                    g.send_json(&json!({
                        "t": "modCancel",
                        "transferId": tr.transfer_id,
                        "reason": "timeout",
                        "silent": false,
                    }));
                }
            }
        }
        self.drain_transfer_queue();
    }

    pub fn try_pick_seeder_for_guest(&self, room_id: &str, guest_id: &str) -> Option<String> {
        let room_arc = self.rooms.get(room_id).map(|r| r.clone())?;
        let room = room_arc.lock();
        if room.direct_host_only_guests.contains(guest_id) {
            return None;
        }
        self.pick_idle_verified_seeder(&room, guest_id)
    }
}

pub fn make_room_code(rooms: &DashMap<String, Arc<Mutex<Room>>>) -> String {
    const ALPHABET: &[u8] = b"ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
    let mut rng = rand::thread_rng();
    for _ in 0..64 {
        let mut code = String::with_capacity(6);
        let bytes: [u8; 6] = rng.gen();
        for b in bytes {
            code.push(ALPHABET[(b as usize) % ALPHABET.len()] as char);
        }
        if !rooms.contains_key(&code) {
            return code;
        }
    }
    util::make_room_code_fallback()
}

pub fn now_server_ms(extra_ms: i64) -> i64 {
    now_ms() + extra_ms
}

#[allow(dead_code)]
pub fn make_peer_skin(owner_id: &str, skin: &str, skin_key: &str, files: Vec<Value>) -> PeerSkin {
    PeerSkin {
        owner_id: owner_id.to_string(),
        skin: skin.to_string(),
        skin_key: skin_key.to_string(),
        files,
        updated_at: now_ms(),
    }
}

#[allow(dead_code)]
pub fn manifest_entries_count(room: &Room) -> usize {
    room.manifest.len()
}

#[allow(dead_code)]
pub fn out_text(s: String) -> OutMessage {
    OutMessage::Text(std::sync::Arc::from(s))
}

#[allow(dead_code)]
pub fn client_channel() -> (mpsc::Sender<OutMessage>, mpsc::Receiver<OutMessage>) {
    mpsc::channel(512)
}

#[allow(dead_code)]
pub fn _unused_manifest_entry(_: &ManifestEntry) {}
