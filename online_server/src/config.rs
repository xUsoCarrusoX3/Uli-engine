use std::collections::HashMap;
use std::env;
use std::fs;
use std::path::Path;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum WtMode {
    Off,
    Shared,
    Relay,
}

impl WtMode {
    pub fn as_str(self) -> &'static str {
        match self {
            WtMode::Off => "off",
            WtMode::Shared => "shared",
            WtMode::Relay => "relay",
        }
    }

    fn parse(raw: &str) -> Option<Self> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "off" | "none" | "disabled" | "false" => Some(WtMode::Off),
            "shared" | "room" | "rooms" | "direct" => Some(WtMode::Shared),
            "relay" | "edge" => Some(WtMode::Relay),
            _ => None,
        }
    }
}

#[derive(Clone, Debug)]
pub struct NetPolicy {
    pub ping_source: String,
    pub transfer_policy: String,
    pub drop_relay_url: String,
    pub allowed_drop_hosts: Vec<String>,
    pub drop_mode: String,
    pub drop_part_mb: u32,
    pub drop_upload_concurrency: u32,
    pub drop_stream_chunk_kb: u32,
    pub drop_timeout_sec: u32,
    pub drop_progress_ms: u32,
    pub drop_fallback_to_store: bool,
    pub drop_compress: bool,
    pub ready_timeout_ms: u64,
}

impl Default for NetPolicy {
    fn default() -> Self {
        Self {
            ping_source: "control".to_string(),
            transfer_policy: "p2p_first".to_string(),
            drop_relay_url: String::new(),
            allowed_drop_hosts: Vec::new(),
            drop_mode: "store".to_string(),
            drop_part_mb: 10,
            drop_upload_concurrency: 3,
            drop_stream_chunk_kb: 128,
            drop_timeout_sec: 120,
            drop_progress_ms: 120,
            drop_fallback_to_store: true,
            drop_compress: true,
            ready_timeout_ms: 35_000,
        }
    }
}

impl NetPolicy {
    pub fn to_json(&self) -> serde_json::Value {
        serde_json::json!({
            "pingSource": self.ping_source,
            "transferPolicy": self.transfer_policy,
            "dropRelayUrl": self.drop_relay_url,
            "allowedDropHosts": self.allowed_drop_hosts,
            "dropMode": self.drop_mode,
            "dropPartMb": self.drop_part_mb,
            "dropUploadConcurrency": self.drop_upload_concurrency,
            "dropStreamChunkKb": self.drop_stream_chunk_kb,
            "dropTimeoutSec": self.drop_timeout_sec,
            "dropProgressMs": self.drop_progress_ms,
            "dropFallbackToStore": self.drop_fallback_to_store,
            "dropCompress": self.drop_compress,
            "readyTimeoutMs": self.ready_timeout_ms,
        })
    }
}

#[derive(Clone, Debug)]
pub struct ServerConfig {
    pub config_path: Option<String>,
    pub data_dir: String,
    pub ws_enabled: bool,
    pub ws_bind: String,
    pub ws_port: u16,
    pub wt_enabled: bool,
    pub wt_mode: WtMode,
    pub wt_bind: Option<String>,
    pub wt_endpoint: Option<String>,
    pub wt_secret: Option<String>,
    pub wt_cert: Option<String>,
    pub wt_key: Option<String>,
    pub wt_cert_sha256: Option<String>,
    pub wt_allow_dev: bool,
    pub net_policy: NetPolicy,
}

impl Default for ServerConfig {
    fn default() -> Self {
        Self {
            config_path: None,
            data_dir: "data".to_string(),
            ws_enabled: true,
            ws_bind: "0.0.0.0".to_string(),
            ws_port: 2567,
            wt_enabled: false,
            wt_mode: WtMode::Shared,
            wt_bind: None,
            wt_endpoint: None,
            wt_secret: None,
            wt_cert: None,
            wt_key: None,
            wt_cert_sha256: None,
            wt_allow_dev: false,
            net_policy: NetPolicy::default(),
        }
    }
}

impl ServerConfig {
    pub fn load() -> Self {
        let mut cfg = Self::default();
        let chosen_path = env::var("SERVER_CONFIG")
            .ok()
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty())
            .or_else(|| {
                if Path::new("config.toml").exists() {
                    Some("config.toml".to_string())
                } else {
                    None
                }
            });

        if let Some(path) = chosen_path {
            match fs::read_to_string(&path) {
                Ok(raw) => {
                    let kv = parse_simple_toml(&raw);
                    apply_file_map(&mut cfg, &kv);
                    cfg.config_path = Some(path);
                }
                Err(e) => {
                    tracing::warn!("[config] failed to read {path}: {e}; using defaults + env");
                }
            }
        }

        // Environment overrides (always take precedence over config file).
        if let Some(v) = env_non_empty("DATA_DIR") {
            cfg.data_dir = v;
        }
        if let Some(v) = env_bool("WS_ENABLED") {
            cfg.ws_enabled = v;
        }
        if let Some(v) = env_non_empty("WS_BIND") {
            cfg.ws_bind = v;
        }
        if let Some(v) = env_non_empty("PORT").and_then(|s| s.parse::<u16>().ok()) {
            cfg.ws_port = v;
        }
        if let Some(v) = env_non_empty("WT_BIND") {
            cfg.wt_bind = Some(v);
            cfg.wt_enabled = true;
        }
        if let Some(v) = env_bool("WT_ENABLED") {
            cfg.wt_enabled = v;
        }
        if let Some(v) = env_non_empty("WT_MODE").and_then(|s| WtMode::parse(&s)) {
            cfg.wt_mode = v;
            if v == WtMode::Off {
                cfg.wt_enabled = false;
            }
        }
        if let Some(v) = env_non_empty("WT_ENDPOINT").or_else(|| env_non_empty("WT_EDGE_URL")) {
            cfg.wt_endpoint = Some(v);
        }
        if let Some(v) = env_non_empty("WT_SHARED_SECRET") {
            cfg.wt_secret = Some(v);
        }
        if let Some(v) = env_non_empty("WT_CERT") {
            cfg.wt_cert = Some(v);
        }
        if let Some(v) = env_non_empty("WT_KEY") {
            cfg.wt_key = Some(v);
        }
        if let Some(v) = env_non_empty("WT_CERT_SHA256") {
            cfg.wt_cert_sha256 = Some(v.to_lowercase());
        }
        if let Some(v) = env_bool("WT_ALLOW_DEV") {
            cfg.wt_allow_dev = v;
        }
        if let Some(v) = env_non_empty("PING_SOURCE").and_then(|s| parse_ping_source(&s)) {
            cfg.net_policy.ping_source = v.to_string();
        }
        if let Some(v) = env_non_empty("TRANSFER_POLICY").and_then(|s| parse_transfer_policy(&s)) {
            cfg.net_policy.transfer_policy = v.to_string();
        }
        if let Some(v) = env_non_empty("DROP_RELAY_URL") {
            cfg.net_policy.drop_relay_url = sanitize_drop_relay_url(&v);
        }
        if let Some(v) = env_non_empty("ALLOWED_DROP_HOSTS_JSON") {
            cfg.net_policy.allowed_drop_hosts = parse_allowed_hosts_list(&v);
        }
        if let Some(v) = env_non_empty("DROP_MODE").and_then(|s| parse_drop_mode(&s)) {
            cfg.net_policy.drop_mode = v.to_string();
        }
        if let Some(v) = env_non_empty("DROP_PART_MB").and_then(|s| s.parse::<u32>().ok()) {
            cfg.net_policy.drop_part_mb = v.clamp(1, 16);
        }
        if let Some(v) = env_non_empty("DROP_UPLOAD_CONCURRENCY").and_then(|s| s.parse::<u32>().ok()) {
            cfg.net_policy.drop_upload_concurrency = v.clamp(1, 4);
        }
        if let Some(v) = env_non_empty("DROP_STREAM_CHUNK_KB").and_then(|s| s.parse::<u32>().ok()) {
            cfg.net_policy.drop_stream_chunk_kb = v.clamp(16, 512);
        }
        if let Some(v) = env_non_empty("DROP_TIMEOUT_SEC").and_then(|s| s.parse::<u32>().ok()) {
            cfg.net_policy.drop_timeout_sec = v.clamp(15, 300);
        }
        if let Some(v) = env_non_empty("DROP_PROGRESS_MS").and_then(|s| s.parse::<u32>().ok()) {
            cfg.net_policy.drop_progress_ms = v.clamp(50, 1000);
        }
        if let Some(v) = env_bool("DROP_FALLBACK_TO_STORE") {
            cfg.net_policy.drop_fallback_to_store = v;
        }
        if let Some(v) = env_bool("DROP_COMPRESS") {
            cfg.net_policy.drop_compress = v;
        }
        if let Some(v) = env_non_empty("READY_TIMEOUT_MS").and_then(|s| s.parse::<u64>().ok()) {
            cfg.net_policy.ready_timeout_ms = v.clamp(10_000, 120_000);
        }

        if cfg.wt_enabled && cfg.wt_bind.as_deref().unwrap_or("").trim().is_empty() {
            cfg.wt_bind = Some("0.0.0.0:4433".to_string());
        }
        if !cfg.wt_enabled || cfg.wt_mode == WtMode::Off {
            cfg.wt_mode = WtMode::Off;
            cfg.wt_enabled = false;
        }
        if !cfg.ws_enabled && !cfg.wt_enabled {
            tracing::warn!("[config] both websocket and webtransport disabled; forcing websocket=true");
            cfg.ws_enabled = true;
        }
        cfg
    }
}

fn env_non_empty(name: &str) -> Option<String> {
    env::var(name)
        .ok()
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
}

fn env_bool(name: &str) -> Option<bool> {
    env_non_empty(name).and_then(|v| parse_bool(&v))
}

fn parse_bool(raw: &str) -> Option<bool> {
    match raw.trim().to_ascii_lowercase().as_str() {
        "1" | "true" | "yes" | "on" => Some(true),
        "0" | "false" | "no" | "off" => Some(false),
        _ => None,
    }
}

fn strip_inline_comment(raw: &str) -> &str {
    let mut in_quote = false;
    let mut quote_ch = '\0';
    let mut escaped = false;
    for (idx, ch) in raw.char_indices() {
        if in_quote {
            if escaped {
                escaped = false;
                continue;
            }
            if ch == '\\' && quote_ch == '"' {
                escaped = true;
            } else if ch == quote_ch {
                in_quote = false;
            }
            continue;
        }
        if ch == '"' || ch == '\'' {
            in_quote = true;
            quote_ch = ch;
        } else if ch == '#' {
            return &raw[..idx];
        }
    }
    raw
}

fn unquote(raw: &str) -> String {
    let t = raw.trim();
    if t.len() >= 2 && ((t.starts_with('"') && t.ends_with('"')) || (t.starts_with('\'') && t.ends_with('\''))) {
        let inner = &t[1..t.len() - 1];
        if t.starts_with('"') {
            return inner.replace("\\\"", "\"").replace("\\\\", "\\");
        }
        return inner.to_string();
    }
    t.to_string()
}

fn parse_simple_toml(raw: &str) -> HashMap<String, String> {
    let mut map = HashMap::new();
    let mut section = String::new();
    for line in raw.lines() {
        let trimmed = strip_inline_comment(line).trim();
        if trimmed.is_empty() {
            continue;
        }
        if trimmed.starts_with('[') && trimmed.ends_with(']') {
            section = trimmed[1..trimmed.len() - 1].trim().to_ascii_lowercase();
            continue;
        }
        if let Some((k, v)) = trimmed.split_once('=') {
            let key = k.trim().to_ascii_lowercase();
            let val = unquote(v);
            let full_key = if section.is_empty() {
                key
            } else {
                format!("{section}.{key}")
            };
            map.insert(full_key, val);
        }
    }
    map
}

fn opt_non_empty(map: &HashMap<String, String>, key: &str) -> Option<String> {
    map.get(key)
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
}

fn apply_file_map(cfg: &mut ServerConfig, map: &HashMap<String, String>) {
    if let Some(v) = opt_non_empty(map, "server.data_dir") {
        cfg.data_dir = v;
    }
    if let Some(v) = map.get("websocket.enabled").and_then(|s| parse_bool(s)) {
        cfg.ws_enabled = v;
    }
    if let Some(v) = opt_non_empty(map, "websocket.bind") {
        cfg.ws_bind = v;
    }
    if let Some(v) = opt_non_empty(map, "websocket.port").and_then(|s| s.parse::<u16>().ok()) {
        cfg.ws_port = v;
    }
    if let Some(v) = map.get("webtransport.enabled").and_then(|s| parse_bool(s)) {
        cfg.wt_enabled = v;
    }
    if let Some(v) = opt_non_empty(map, "webtransport.mode").and_then(|s| WtMode::parse(&s)) {
        cfg.wt_mode = v;
    }
    if let Some(v) = opt_non_empty(map, "webtransport.bind") {
        cfg.wt_bind = Some(v);
    }
    if let Some(v) = opt_non_empty(map, "webtransport.endpoint") {
        cfg.wt_endpoint = Some(v);
    }
    if let Some(v) = opt_non_empty(map, "webtransport.shared_secret") {
        cfg.wt_secret = Some(v);
    }
    if let Some(v) = opt_non_empty(map, "webtransport.cert") {
        cfg.wt_cert = Some(v);
    }
    if let Some(v) = opt_non_empty(map, "webtransport.key") {
        cfg.wt_key = Some(v);
    }
    if let Some(v) = opt_non_empty(map, "webtransport.cert_sha256") {
        cfg.wt_cert_sha256 = Some(v.to_lowercase());
    }
    if let Some(v) = map.get("webtransport.allow_dev").and_then(|s| parse_bool(s)) {
        cfg.wt_allow_dev = v;
    }
    if let Some(v) = opt_non_empty(map, "net_policy.ping_source").and_then(|s| parse_ping_source(&s)) {
        cfg.net_policy.ping_source = v.to_string();
    }
    if let Some(v) = opt_non_empty(map, "net_policy.transfer_policy").and_then(|s| parse_transfer_policy(&s)) {
        cfg.net_policy.transfer_policy = v.to_string();
    }
    if let Some(v) = opt_non_empty(map, "net_policy.drop_relay_url") {
        cfg.net_policy.drop_relay_url = sanitize_drop_relay_url(&v);
    }
    if let Some(v) = opt_non_empty(map, "net_policy.allowed_drop_hosts") {
        cfg.net_policy.allowed_drop_hosts = parse_allowed_hosts_list(&v);
    }
    if let Some(v) = opt_non_empty(map, "net_policy.drop_mode").and_then(|s| parse_drop_mode(&s)) {
        cfg.net_policy.drop_mode = v.to_string();
    }
    if let Some(v) = opt_non_empty(map, "net_policy.drop_part_mb").and_then(|s| s.parse::<u32>().ok()) {
        cfg.net_policy.drop_part_mb = v.clamp(1, 16);
    }
    if let Some(v) = opt_non_empty(map, "net_policy.drop_upload_concurrency").and_then(|s| s.parse::<u32>().ok()) {
        cfg.net_policy.drop_upload_concurrency = v.clamp(1, 4);
    }
    if let Some(v) = opt_non_empty(map, "net_policy.drop_stream_chunk_kb").and_then(|s| s.parse::<u32>().ok()) {
        cfg.net_policy.drop_stream_chunk_kb = v.clamp(16, 512);
    }
    if let Some(v) = opt_non_empty(map, "net_policy.drop_timeout_sec").and_then(|s| s.parse::<u32>().ok()) {
        cfg.net_policy.drop_timeout_sec = v.clamp(15, 300);
    }
    if let Some(v) = opt_non_empty(map, "net_policy.drop_progress_ms").and_then(|s| s.parse::<u32>().ok()) {
        cfg.net_policy.drop_progress_ms = v.clamp(50, 1000);
    }
    if let Some(v) = map.get("net_policy.drop_fallback_to_store").and_then(|s| parse_bool(s)) {
        cfg.net_policy.drop_fallback_to_store = v;
    }
    if let Some(v) = map.get("net_policy.drop_compress").and_then(|s| parse_bool(s)) {
        cfg.net_policy.drop_compress = v;
    }
    if let Some(v) = opt_non_empty(map, "net_policy.ready_timeout_ms").and_then(|s| s.parse::<u64>().ok()) {
        cfg.net_policy.ready_timeout_ms = v.clamp(10_000, 120_000);
    }
}

fn parse_drop_mode(raw: &str) -> Option<&'static str> {
    match raw.trim().to_ascii_lowercase().as_str() {
        "store" | "parts" | "upload_then_download" | "batch" => Some("store"),
        "progressive" | "stream" | "pipe" | "live" => Some("progressive"),
        "auto" => Some("auto"),
        _ => None,
    }
}

fn parse_ping_source(raw: &str) -> Option<&'static str> {
    match raw.trim().to_ascii_lowercase().as_str() {
        "control" | "ws" | "websocket" => Some("control"),
        "edge" | "wt" | "webtransport" => Some("edge"),
        _ => None,
    }
}

fn parse_transfer_policy(raw: &str) -> Option<&'static str> {
    match raw.trim().to_ascii_lowercase().as_str() {
        "p2p_first" | "p2p" | "default" => Some("p2p_first"),
        "edge_first" | "edge" | "relay_first" => Some("edge_first"),
        "edge_only" | "relay_only" => Some("edge_only"),
        _ => None,
    }
}

fn sanitize_drop_relay_url(raw: &str) -> String {
    let s = raw.trim();
    if !s.starts_with("https://") {
        return String::new();
    }
    crate::util::sanitize_external_mirror_url(s)
}

fn clean_host_item(raw: &str) -> Option<String> {
    let h = raw.trim().trim_matches('"').trim_matches('\'').to_ascii_lowercase();
    if h.len() < 3
        || h.len() > 128
        || !h.contains('.')
        || h.starts_with('.')
        || h.ends_with('.')
        || h == "localhost"
        || h.ends_with(".localhost")
        || h.starts_with("127.")
        || h.starts_with("10.")
        || h.starts_with("192.168.")
        || h.starts_with("169.254.")
        || h == "0.0.0.0"
        || !h.chars().all(|c| c.is_ascii_alphanumeric() || c == '.' || c == '-')
    {
        return None;
    }
    Some(h)
}

fn parse_allowed_hosts_json(raw: &str) -> Vec<String> {
    let Ok(serde_json::Value::Array(arr)) = serde_json::from_str::<serde_json::Value>(raw) else {
        return Vec::new();
    };
    let mut out = Vec::new();
    for item in arr.into_iter().take(12) {
        if let Some(s) = item.as_str().and_then(clean_host_item) {
            if !out.contains(&s) {
                out.push(s);
            }
        }
    }
    out
}

fn parse_allowed_hosts_list(raw: &str) -> Vec<String> {
    let t = raw.trim();
    if t.starts_with('[') {
        return parse_allowed_hosts_json(t);
    }
    let mut out = Vec::new();
    for part in t.split(',').take(12) {
        if let Some(s) = clean_host_item(part) {
            if !out.contains(&s) {
                out.push(s);
            }
        }
    }
    out
}
