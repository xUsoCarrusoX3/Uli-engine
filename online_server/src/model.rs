use bytes::Bytes;
use indexmap::IndexMap;
use parking_lot::Mutex;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::{HashMap, HashSet, VecDeque};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use std::time::{Duration, Instant};
use tokio::sync::{mpsc, watch};
use tokio::task::JoinHandle;

#[derive(Clone, Debug)]
pub enum OutMessage {
    Text(Arc<str>),
    Binary(Bytes),
    Ping,
    Pong(Bytes),
    Close(u16, String),
}

pub struct RateLimiter {
    buckets: HashMap<String, VecDeque<Instant>>,
}

impl Default for RateLimiter {
    fn default() -> Self {
        Self {
            buckets: HashMap::new(),
        }
    }
}

impl RateLimiter {
    pub fn allow(&mut self, bucket: &str, max: usize, window_ms: u64) -> bool {
        let now = Instant::now();
        let window = Duration::from_millis(window_ms);
        let cutoff = now.checked_sub(window).unwrap_or(now);
        let list = self.buckets.entry(bucket.to_string()).or_default();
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
        if self.buckets.len() > 64 {
            self.buckets
                .retain(|_, v| v.front().map(|t| *t > cutoff).unwrap_or(false));
        }
        true
    }
}

pub struct Client {
    pub id: String,
    pub ip: String,
    pub tx: mpsc::Sender<OutMessage>,
    closed: watch::Sender<bool>,
    pub verified: AtomicBool,
    pub cleaned: AtomicBool,
    pub connected_at: i64,
    pub name: Mutex<String>,
    pub platform: Mutex<String>,
    pub version: Mutex<String>,
    pub commit: Mutex<String>,
    pub source_hash: Mutex<String>,
    pub skin: Mutex<String>,
    pub allow_char_swap: AtomicBool,
    pub mute_sing_sounds: AtomicBool,
    pub can_seed: AtomicBool,
    pub voice_enabled: AtomicBool,
    pub supports_bg_sync: AtomicBool,
    pub drop_stream_cap: AtomicBool,
    pub account_name: Mutex<String>,
    pub account_lower: Mutex<Option<String>>,
    pub auth_token: Mutex<String>,
    pub room_id: Mutex<Option<String>>,
    pub rl: Mutex<RateLimiter>,
    pub instance_id: Mutex<String>,
    pub priv_active: AtomicBool,
    pub wt_ready: AtomicBool,
    pub server_update_pending: AtomicBool,
    pub server_update_sent: AtomicBool,
}

impl Client {
    pub fn new(id: String, ip: String, tx: mpsc::Sender<OutMessage>) -> Self {
        let (closed, _) = watch::channel(false);
        Self {
            id,
            ip,
            tx,
            closed,
            verified: AtomicBool::new(false),
            cleaned: AtomicBool::new(false),
            connected_at: crate::util::now_ms(),
            name: Mutex::new(String::new()),
            platform: Mutex::new("unknown".into()),
            version: Mutex::new(String::new()),
            commit: Mutex::new(String::new()),
            source_hash: Mutex::new(String::new()),
            skin: Mutex::new(String::new()),
            allow_char_swap: AtomicBool::new(true),
            mute_sing_sounds: AtomicBool::new(false),
            can_seed: AtomicBool::new(false),
            voice_enabled: AtomicBool::new(true),
            supports_bg_sync: AtomicBool::new(false),
            drop_stream_cap: AtomicBool::new(false),
            account_name: Mutex::new(String::new()),
            account_lower: Mutex::new(None),
            auth_token: Mutex::new(String::new()),
            room_id: Mutex::new(None),
            rl: Mutex::new(RateLimiter::default()),
            instance_id: Mutex::new(String::new()),
            priv_active: AtomicBool::new(false),
            wt_ready: AtomicBool::new(false),
            server_update_pending: AtomicBool::new(false),
            server_update_sent: AtomicBool::new(false),
        }
    }

    pub fn name(&self) -> String {
        self.name.lock().clone()
    }

    pub fn platform(&self) -> String {
        self.platform.lock().clone()
    }

    pub fn version(&self) -> String {
        self.version.lock().clone()
    }

    pub fn skin(&self) -> String {
        self.skin.lock().clone()
    }

    pub fn account_lower(&self) -> Option<String> {
        self.account_lower.lock().clone()
    }

    pub fn account_name(&self) -> String {
        self.account_name.lock().clone()
    }

    pub fn room_id(&self) -> Option<String> {
        self.room_id.lock().clone()
    }

    pub fn set_room_id(&self, room_id: Option<String>) {
        *self.room_id.lock() = room_id;
    }

    pub fn allow_char_swap(&self) -> bool {
        self.allow_char_swap.load(Ordering::Relaxed)
    }

    pub fn mute_sing_sounds(&self) -> bool {
        self.mute_sing_sounds.load(Ordering::Relaxed)
    }

    pub fn can_seed(&self) -> bool {
        self.can_seed.load(Ordering::Relaxed)
    }

    pub fn voice_enabled(&self) -> bool {
        self.voice_enabled.load(Ordering::Relaxed)
    }

    pub fn supports_bg_sync(&self) -> bool {
        self.supports_bg_sync.load(Ordering::Relaxed)
    }

    pub fn check_rate_limit(&self, bucket: &str, max: usize, window_ms: u64) -> bool {
        self.rl.lock().allow(bucket, max, window_ms)
    }

    pub fn send_text(&self, text: Arc<str>) -> bool {
        self.tx.try_send(OutMessage::Text(text)).is_ok()
    }

    pub fn send_json(&self, value: &Value) -> bool {
        match serde_json::to_string(value) {
            Ok(s) => self.send_text(Arc::from(s)),
            Err(_) => false,
        }
    }

    pub fn close(&self, code: u16, reason: &str) {
        let _ = self.closed.send_replace(true);
        let _ = self
            .tx
            .try_send(OutMessage::Close(code, reason.to_string()));
    }

    pub fn is_closed(&self) -> bool {
        *self.closed.borrow()
    }

    pub fn closed_rx(&self) -> watch::Receiver<bool> {
        self.closed.subscribe()
    }
}

#[derive(Clone, Serialize, Deserialize, Debug, Default)]
pub struct ManifestEntry {
    pub p: String,
    pub s: u64,
    pub c: String,
}

#[derive(Clone, Debug)]
pub struct Member {
    pub id: String,
    pub name: String,
    pub display_name: String,
    pub is_account: bool,
    pub username: String,
    pub platform: String,
    pub is_host: bool,
    pub is_spectator: bool,
    pub stealth: bool,
    pub bf_side: bool,
    pub slot_index: i64,
    pub skin: String,
    pub allow_char_swap: bool,
    pub mute_sing_sounds: bool,
    pub voice_enabled: bool,
    pub show_custom_skins: bool,
    pub muted_peer_ids: Vec<String>,
    pub hidden_skin_ids: Vec<String>,
    pub pending_skin_ids: Vec<String>,
    pub picking_skin: bool,
    pub ping: i64,
    pub mod_state: String,
    pub mod_percent: i64,
    pub mod_missing_files: i64,
    pub mod_missing_bytes: i64,
    pub ready: bool,
    pub lobby_ready: bool,
    pub ended: bool,
    pub left_match: bool,
    pub lobby_ox: f64,
    pub lobby_oy: f64,
    pub score: i64,
    pub misses: i64,
    pub accuracy: f64,
    pub sicks: i64,
    pub goods: i64,
    pub bads: i64,
    pub shits: i64,
    pub max_combo: i64,
    pub note_hits: i64,
    pub fps: i64,
    pub rating_fc: String,
}

impl Member {
    pub fn new(
        id: String,
        name: String,
        platform: String,
        is_host: bool,
        bf_side: bool,
        skin: String,
        is_account: bool,
        username: String,
    ) -> Self {
        Self {
            id,
            name,
            display_name: String::new(),
            is_account,
            username,
            platform,
            is_host,
            is_spectator: false,
            stealth: false,
            bf_side,
            slot_index: 0,
            skin,
            allow_char_swap: true,
            mute_sing_sounds: false,
            voice_enabled: true,
            show_custom_skins: true,
            muted_peer_ids: Vec::new(),
            hidden_skin_ids: Vec::new(),
            pending_skin_ids: Vec::new(),
            picking_skin: false,
            ping: 0,
            mod_state: "ready".into(),
            mod_percent: 100,
            mod_missing_files: 0,
            mod_missing_bytes: 0,
            ready: false,
            lobby_ready: true,
            ended: false,
            left_match: false,
            lobby_ox: 0.0,
            lobby_oy: 0.0,
            score: 0,
            misses: 0,
            accuracy: 100.0,
            sicks: 0,
            goods: 0,
            bads: 0,
            shits: 0,
            max_combo: 0,
            note_hits: 0,
            fps: 0,
            rating_fc: String::new(),
        }
    }

    pub fn reset_match_stats(&mut self) {
        self.score = 0;
        self.misses = 0;
        self.accuracy = 100.0;
        self.sicks = 0;
        self.goods = 0;
        self.bads = 0;
        self.shits = 0;
        self.max_combo = 0;
        self.note_hits = 0;
        self.rating_fc.clear();
        self.ended = false;
        self.left_match = false;
        self.ready = false;
    }

    pub fn to_value(&self, avatar_hash: Option<&str>) -> Value {
        let display = if self.display_name.is_empty() {
            format!("{}{}", if self.is_account { "@" } else { "~" }, self.name)
        } else {
            self.display_name.clone()
        };
        json!({
            "id": self.id,
            "name": self.name,
            "displayName": display,
            "isAccount": self.is_account,
            "avatarHash": avatar_hash.unwrap_or(""),
            "voiceDeafened": !self.voice_enabled,
            "mutedPeerIds": self.muted_peer_ids,
            "showCustomSkins": self.show_custom_skins,
            "hiddenSkinIds": self.hidden_skin_ids,
            "pendingSkinIds": self.pending_skin_ids,
            "platform": self.platform,
            "isHost": self.is_host,
            "isSpectator": self.is_spectator,
            "bfSide": self.bf_side,
            "slotIndex": self.slot_index,
            "skin": self.skin,
            "allowCharSwap": self.allow_char_swap,
            "muteSingSounds": self.mute_sing_sounds,
            "pickingSkin": self.picking_skin,
            "ping": self.ping,
            "modState": self.mod_state,
            "modPercent": self.mod_percent,
            "modMissingFiles": self.mod_missing_files,
            "modMissingBytes": self.mod_missing_bytes,
            "ready": self.ready,
            "lobbyReady": self.lobby_ready,
            "leftMatch": self.left_match,
            "ended": self.ended,
            "lobbyOx": self.lobby_ox,
            "lobbyOy": self.lobby_oy,
            "score": self.score,
            "misses": self.misses,
            "accuracy": self.accuracy,
        })
    }
}

#[derive(Clone, Debug)]
pub struct PeerSkin {
    pub owner_id: String,
    pub skin: String,
    pub skin_key: String,
    pub files: Vec<Value>,
    pub updated_at: i64,
}

#[derive(Clone, Debug)]
pub struct Transfer {
    pub transfer_id: String,
    pub room_id: String,
    pub host_id: String,
    pub guest_id: String,
    pub indices: Vec<usize>,
    pub total_bytes: u64,
    pub remaining_bytes: u64,
    pub queued: bool,
    pub is_guest_seed: bool,
    pub created_at: i64,
    pub is_peer_skin: bool,
    pub is_upload: bool,
    pub skin_key: String,
    pub host_endpoints: Vec<Value>,
    pub guest_endpoints: Vec<Value>,
}

#[derive(Clone, Debug)]
pub struct SeedWaiter {
    pub tr: Transfer,
}

pub struct Room {
    pub id: String,
    pub name: String,
    pub version: String,
    pub host_id: String,
    pub song_selector_id: String,
    pub song_provider_id: String,
    pub is_private: bool,
    pub password: String,
    pub max_players: usize,
    pub no_fail: bool,
    pub allow_skins: bool,
    pub disable_modcharts: bool,
    pub notes_only: bool,
    pub turn_countdown: bool,
    pub fair_play_lock: bool,
    pub disable_shaders: bool,
    pub shaders_policy: String,
    pub side_mode: String,
    pub has_modchart: bool,
    pub modchart_info: String,
    pub host_disable_note_rgb: bool,
    pub host_disable_note_rgb_pixel: bool,
    pub host_colorless_notes: bool,
    pub host_disable_splash_rgb: bool,
    pub host_note_color_scope: String,
    pub win_condition: String,
    pub sync_mode: String,
    pub stream_optimized: bool,
    pub stream_opt_extreme: bool,
    pub in_game: bool,
    pub match_started: bool,
    pub song: String,
    pub song_path: String,
    pub diff: String,
    pub diff_list: Vec<String>,
    pub mod_folder: String,
    pub mod_title: String,
    pub week_name: String,
    pub is_base_song: bool,
    pub is_codename: bool,
    pub is_vslice: bool,
    pub voice_track: String,
    pub port_keys: i64,
    pub overchart: i64,
    pub mirror_url: String,
    pub mirror_dl_url: String,
    pub chart_hash: String,
    pub manifest: Vec<ManifestEntry>,
    pub manifest_total_bytes: u64,
    pub members: IndexMap<String, Member>,
    pub banned_keys: HashSet<String>,
    pub verified_seeders: HashSet<String>,
    pub direct_host_only_guests: HashSet<String>,
    pub p2p_blocked_pairs: HashSet<String>,
    pub seed_waiters: HashMap<String, SeedWaiter>,
    pub peer_skins: HashMap<String, PeerSkin>,
    pub chat: VecDeque<Value>,
    pub ready_timer: Option<JoinHandle<()>>,
    pub end_timer: Option<JoinHandle<()>>,
    pub active_match_song: Option<String>,
    pub active_match_diff: String,
    pub active_match_mod_folder: String,
    pub active_match_win_condition: String,
    pub match_started_at: i64,
    pub last_start_payload: Option<Value>,
    pub created_at: i64,
}

impl Default for Room {
    fn default() -> Self {
        Self {
            id: String::new(),
            name: String::new(),
            version: String::new(),
            host_id: String::new(),
            song_selector_id: String::new(),
            song_provider_id: String::new(),
            is_private: false,
            password: String::new(),
            max_players: crate::util::MAX_ROOM_PLAYERS,
            no_fail: true,
            allow_skins: true,
            disable_modcharts: false,
            notes_only: false,
            turn_countdown: true,
            fair_play_lock: true,
            disable_shaders: false,
            shaders_policy: "on".into(),
            side_mode: "auto".into(),
            has_modchart: false,
            modchart_info: String::new(),
            host_disable_note_rgb: false,
            host_disable_note_rgb_pixel: false,
            host_colorless_notes: false,
            host_disable_splash_rgb: false,
            host_note_color_scope: "All".into(),
            win_condition: "score".into(),
            sync_mode: "song".into(),
            stream_optimized: false,
            stream_opt_extreme: false,
            in_game: false,
            match_started: false,
            song: String::new(),
            song_path: String::new(),
            diff: "Hard".into(),
            diff_list: vec!["Easy".into(), "Normal".into(), "Hard".into()],
            mod_folder: String::new(),
            mod_title: "Base Game".into(),
            week_name: String::new(),
            is_base_song: true,
            is_codename: false,
            is_vslice: false,
            voice_track: String::new(),
            port_keys: 0,
            overchart: 0,
            mirror_url: String::new(),
            mirror_dl_url: String::new(),
            chart_hash: String::new(),
            manifest: Vec::new(),
            manifest_total_bytes: 0,
            members: IndexMap::new(),
            banned_keys: HashSet::new(),
            verified_seeders: HashSet::new(),
            direct_host_only_guests: HashSet::new(),
            p2p_blocked_pairs: HashSet::new(),
            seed_waiters: HashMap::new(),
            peer_skins: HashMap::new(),
            chat: VecDeque::new(),
            ready_timer: None,
            end_timer: None,
            active_match_song: None,
            active_match_diff: String::new(),
            active_match_mod_folder: String::new(),
            active_match_win_condition: "score".into(),
            match_started_at: 0,
            last_start_payload: None,
            created_at: crate::util::now_ms(),
        }
    }
}

impl Room {
    pub fn active_players(&self) -> Vec<&Member> {
        self.members.values().filter(|m| !m.is_spectator).collect()
    }

    pub fn player_count(&self) -> usize {
        self.members.len()
    }

    pub fn is_abandoned(&self) -> bool {
        self.members.is_empty()
    }
}
