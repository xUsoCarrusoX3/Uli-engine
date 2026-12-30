use crate::config::{ServerConfig, WtMode};
use crate::model::OutMessage;
use crate::state::AppState;
use base64::engine::general_purpose::URL_SAFE_NO_PAD;
use base64::Engine;
use hmac::{Hmac, Mac};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use sha2::Sha256;
use std::collections::HashMap;
use std::net::SocketAddr;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::Arc;
use std::time::{Duration, SystemTime, UNIX_EPOCH};
use tokio::sync::{mpsc, RwLock};
use wtransport::endpoint::IncomingSession;
use wtransport::{Connection, Endpoint, Identity, ServerConfig as WtServerConfig, VarInt};

type HmacSha256 = Hmac<Sha256>;

const MAX_STREAM_FRAME: usize = 16 * 1024 * 1024;
const MAX_TRANSFER_CHUNK: usize = 32 * 1024 * 1024;
const MAX_DATAGRAM_BINARY: usize = 1150;
const TICKET_TTL_SECS: u64 = 6 * 3600;

#[derive(Debug, Serialize, Deserialize)]
struct TicketClaims {
    #[serde(rename = "roomId")]
    room_id: String,
    #[serde(rename = "playerId")]
    player_id: String,
    exp: u64,
}

enum RelayMsg {
    Datagram(Vec<u8>),
    StreamMsg(Vec<u8>),
    TransferChunk(Vec<u8>),
}

struct Peer {
    _player_id: String,
    tx: mpsc::UnboundedSender<RelayMsg>,
}

type Rooms = Arc<RwLock<HashMap<String, HashMap<u64, Peer>>>>;

#[derive(Clone)]
pub struct WtConfig {
    pub endpoint_url: Option<String>,
    pub secret: Option<String>,
    pub cert_sha256: Option<String>,
    pub allow_dev_tickets: bool,
    pub mode: WtMode,
    pub active: bool,
    pub ws_enabled: bool,
    pub net_policy: crate::config::NetPolicy,
}

impl WtConfig {
    pub fn from_server_config(cfg: &ServerConfig) -> Self {
        Self {
            endpoint_url: cfg.wt_endpoint.clone(),
            secret: cfg.wt_secret.clone(),
            cert_sha256: cfg.wt_cert_sha256.clone(),
            allow_dev_tickets: cfg.wt_allow_dev,
            mode: if cfg.wt_enabled {
                cfg.wt_mode
            } else {
                WtMode::Off
            },
            active: false,
            ws_enabled: cfg.ws_enabled,
            net_policy: cfg.net_policy.clone(),
        }
    }

    pub fn mint_ticket(&self, room_id: &str, player_id: &str) -> Option<String> {
        let secret = self.secret.as_deref()?;
        let now = SystemTime::now().duration_since(UNIX_EPOCH).ok()?.as_secs();
        let claims = TicketClaims {
            room_id: room_id.to_string(),
            player_id: player_id.to_string(),
            exp: now + TICKET_TTL_SECS,
        };
        let payload = serde_json::to_vec(&claims).ok()?;
        let payload_b64 = URL_SAFE_NO_PAD.encode(payload);
        let mut mac = HmacSha256::new_from_slice(secret.as_bytes()).ok()?;
        mac.update(payload_b64.as_bytes());
        let sig_b64 = URL_SAFE_NO_PAD.encode(mac.finalize().into_bytes());
        Some(format!("{}.{}", payload_b64, sig_b64))
    }

    pub fn mint_drop_token(&self, player_id: &str) -> Option<String> {
        if self.net_policy.drop_relay_url.is_empty() {
            return None;
        }
        let secret = self.secret.as_deref()?;
        let now = SystemTime::now().duration_since(UNIX_EPOCH).ok()?.as_secs();
        let payload = serde_json::to_vec(&json!({
            "p": player_id,
            "exp": now + 12 * 3600,
        }))
        .ok()?;
        let payload_b64 = URL_SAFE_NO_PAD.encode(payload);
        let mut mac = HmacSha256::new_from_slice(secret.as_bytes()).ok()?;
        mac.update(payload_b64.as_bytes());
        let sig_b64 = URL_SAFE_NO_PAD.encode(mac.finalize().into_bytes());
        Some(format!("{}.{}", payload_b64, sig_b64))
    }
}

fn get_query_param(path: &str, name: &str) -> Option<String> {
    let q = path.split_once('?')?.1;
    for pair in q.split('&') {
        if let Some((k, v)) = pair.split_once('=') {
            if k == name {
                return Some(percent_decode(v));
            }
        }
    }
    None
}

fn percent_decode(s: &str) -> String {
    let bytes = s.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' && i + 2 < bytes.len() {
            if let Ok(hex_s) = std::str::from_utf8(&bytes[i + 1..i + 3]) {
                if let Ok(v) = u8::from_str_radix(hex_s, 16) {
                    out.push(v);
                    i += 3;
                    continue;
                }
            }
        }
        out.push(bytes[i]);
        i += 1;
    }
    String::from_utf8_lossy(&out).into_owned()
}

pub fn verify_ticket(ticket: &str, secret: &str) -> Option<(String, String)> {
    let (payload_b64, sig_b64) = ticket.split_once('.')?;
    let sig_bytes = URL_SAFE_NO_PAD.decode(sig_b64.trim_end_matches('=')).ok()?;
    let mut mac = HmacSha256::new_from_slice(secret.as_bytes()).ok()?;
    mac.update(payload_b64.as_bytes());
    mac.verify_slice(&sig_bytes).ok()?;
    let payload_bytes = URL_SAFE_NO_PAD.decode(payload_b64.trim_end_matches('=')).ok()?;
    let claims: TicketClaims = serde_json::from_slice(&payload_bytes).ok()?;
    let now = SystemTime::now().duration_since(UNIX_EPOCH).ok()?.as_secs();
    if claims.exp < now {
        return None;
    }
    if claims.room_id.is_empty()
        || claims.room_id.len() > 32
        || claims.player_id.is_empty()
        || claims.player_id.len() > 64
    {
        return None;
    }
    Some((claims.room_id, claims.player_id))
}

fn authorize_request(path: &str, cfg: &WtConfig) -> Option<(String, String)> {
    if let Some(secret) = cfg.secret.as_deref() {
        if let Some(ticket) = get_query_param(path, "ticket") {
            return verify_ticket(&ticket, secret);
        }
        if !cfg.allow_dev_tickets {
            return None;
        }
    }
    if cfg.allow_dev_tickets {
        let room = get_query_param(path, "room").unwrap_or_else(|| "DEV".to_string());
        let player = get_query_param(path, "player").unwrap_or_else(|| "anon".to_string());
        return Some((room, player));
    }
    None
}

async fn handle_session(incoming: IncomingSession, peer_id: u64, rooms: Rooms, cfg: Arc<WtConfig>) {
    let session_req = match incoming.await {
        Ok(r) => r,
        Err(e) => {
            tracing::warn!("[wt-edge] incoming error: {e}");
            return;
        }
    };
    let (room_id, player_id) = match authorize_request(session_req.path(), &cfg) {
        Some(pair) => pair,
        None => {
            tracing::warn!("[wt-edge] rejected unauthorized session path={}", session_req.path());
            session_req.forbidden().await;
            return;
        }
    };
    let conn: Arc<Connection> = match session_req.accept().await {
        Ok(c) => Arc::new(c),
        Err(e) => {
            tracing::warn!("[wt-edge] accept failed: {e}");
            return;
        }
    };

    let (tx, mut rx) = mpsc::unbounded_channel::<RelayMsg>();
    {
        let mut map = rooms.write().await;
        map.entry(room_id.clone()).or_default().insert(
            peer_id,
            Peer {
                _player_id: player_id.clone(),
                tx: tx.clone(),
            },
        );
    }
    tracing::info!(
        "[wt-edge] +peer id={} player={} room={} remote={}",
        peer_id,
        player_id,
        room_id,
        conn.remote_address()
    );

    let (mut ctrl_send, mut ctrl_recv) = match conn.accept_bi().await {
        Ok(pair) => pair,
        Err(e) => {
            tracing::warn!("[wt-edge] peer {peer_id} no ctrl bi stream: {e}");
            cleanup_peer(&rooms, &room_id, peer_id).await;
            return;
        }
    };

    let out_conn = conn.clone();
    let out_task = tokio::spawn(async move {
        while let Some(msg) = rx.recv().await {
            match msg {
                RelayMsg::Datagram(data) => {
                    let _ = out_conn.send_datagram(data);
                }
                RelayMsg::StreamMsg(data) => {
                    if data.len() <= MAX_STREAM_FRAME {
                        let hdr = (data.len() as u32).to_le_bytes();
                        if ctrl_send.write_all(&hdr).await.is_err()
                            || ctrl_send.write_all(&data).await.is_err()
                        {
                            break;
                        }
                    }
                }
                RelayMsg::TransferChunk(data) => {
                    if data.len() <= MAX_TRANSFER_CHUNK {
                        let c = out_conn.clone();
                        tokio::spawn(async move {
                            if let Ok(op) = c.open_uni().await {
                                if let Ok(mut s) = op.await {
                                    let _ = s.write_all(&data).await;
                                    let _ = s.finish().await;
                                }
                            }
                        });
                    }
                }
            }
        }
    });

    let dg_conn = conn.clone();
    let dg_rooms = rooms.clone();
    let dg_room_id = room_id.clone();
    let dg_tx = tx.clone();
    let dg_task = tokio::spawn(async move {
        while let Ok(dg) = dg_conn.receive_datagram().await {
            let payload = dg.payload().to_vec();
            if payload.starts_with(b"PING") {
                let mut pong = Vec::with_capacity(payload.len());
                pong.extend_from_slice(b"PONG");
                pong.extend_from_slice(&payload[4..]);
                let _ = dg_tx.send(RelayMsg::Datagram(pong));
                continue;
            }
            broadcast(&dg_rooms, &dg_room_id, peer_id, RelayMsg::Datagram(payload)).await;
        }
    });

    let st_rooms = rooms.clone();
    let st_room_id = room_id.clone();
    let st_tx = tx.clone();
    let st_task = tokio::spawn(async move {
        let mut len_buf = [0u8; 4];
        loop {
            if ctrl_recv.read_exact(&mut len_buf).await.is_err() {
                break;
            }
            let msg_len = u32::from_le_bytes(len_buf) as usize;
            if msg_len == 0 || msg_len > MAX_STREAM_FRAME {
                break;
            }
            let mut payload = vec![0u8; msg_len];
            if ctrl_recv.read_exact(&mut payload).await.is_err() {
                break;
            }
            if payload.starts_with(b"PING") {
                let mut pong = Vec::with_capacity(payload.len());
                pong.extend_from_slice(b"PONG");
                pong.extend_from_slice(&payload[4..]);
                let _ = st_tx.send(RelayMsg::StreamMsg(pong));
                continue;
            }
            broadcast(&st_rooms, &st_room_id, peer_id, RelayMsg::StreamMsg(payload)).await;
        }
    });

    let uni_conn = conn.clone();
    let uni_rooms = rooms.clone();
    let uni_room_id = room_id.clone();
    let uni_task = tokio::spawn(async move {
        while let Ok(mut recv) = uni_conn.accept_uni().await {
            let r_map = uni_rooms.clone();
            let r_id = uni_room_id.clone();
            tokio::spawn(async move {
                let mut data = Vec::new();
                let mut tmp = [0u8; 16384];
                loop {
                    match recv.read(&mut tmp).await {
                        Ok(Some(n)) => {
                            if data.len() + n > MAX_TRANSFER_CHUNK {
                                return;
                            }
                            data.extend_from_slice(&tmp[..n]);
                        }
                        Ok(None) => break,
                        Err(_) => return,
                    }
                }
                if !data.is_empty() {
                    broadcast(&r_map, &r_id, peer_id, RelayMsg::TransferChunk(data)).await;
                }
            });
        }
    });

    let _ = conn.closed().await;
    dg_task.abort();
    st_task.abort();
    uni_task.abort();
    out_task.abort();
    cleanup_peer(&rooms, &room_id, peer_id).await;
    tracing::info!("[wt-edge] -peer id={peer_id} player={player_id} room={room_id}");
}

async fn broadcast(rooms: &Rooms, room_id: &str, sender_id: u64, msg: RelayMsg) {
    let map = rooms.read().await;
    if let Some(peers) = map.get(room_id) {
        for (id, peer) in peers.iter() {
            if *id == sender_id {
                continue;
            }
            let _ = match &msg {
                RelayMsg::Datagram(d) => peer.tx.send(RelayMsg::Datagram(d.clone())),
                RelayMsg::StreamMsg(d) => peer.tx.send(RelayMsg::StreamMsg(d.clone())),
                RelayMsg::TransferChunk(d) => peer.tx.send(RelayMsg::TransferChunk(d.clone())),
            };
        }
    }
}

async fn cleanup_peer(rooms: &Rooms, room_id: &str, peer_id: u64) {
    let mut map = rooms.write().await;
    if let Some(peers) = map.get_mut(room_id) {
        peers.remove(&peer_id);
        if peers.is_empty() {
            map.remove(room_id);
        }
    }
}

/// Shared-room WebTransport session: reuses the exact same `AppState`, `Client`,
/// `rooms`, JSON handlers, and binary voice relay as WebSocket connections.
async fn handle_shared_session(incoming: IncomingSession, state: Arc<AppState>, cfg: Arc<WtConfig>) {
    let session_req = match incoming.await {
        Ok(r) => r,
        Err(e) => {
            tracing::warn!("[wt-shared] incoming error: {e}");
            return;
        }
    };
    if let (Some(secret), Some(ticket)) = (
        cfg.secret.as_deref(),
        get_query_param(session_req.path(), "ticket"),
    ) {
        if verify_ticket(&ticket, secret).is_none() {
            tracing::warn!("[wt-shared] rejected invalid ticket path={}", session_req.path());
            session_req.forbidden().await;
            return;
        }
    }
    let conn: Arc<Connection> = match session_req.accept().await {
        Ok(c) => Arc::new(c),
        Err(e) => {
            tracing::warn!("[wt-shared] accept failed: {e}");
            return;
        }
    };
    let ip = conn.remote_address().ip().to_string();
    let (client, mut rx) = match crate::register_client(&state, &ip) {
        Ok(pair) => pair,
        Err((code, reason)) => {
            conn.close(VarInt::from_u32(code as u32), reason.as_bytes());
            return;
        }
    };
    client.wt_ready.store(true, Ordering::Relaxed);
    tracing::info!(
        "[wt-shared] +client id={} remote={}",
        client.id,
        conn.remote_address()
    );

    let (mut ctrl_send, mut ctrl_recv) = match conn.accept_bi().await {
        Ok(pair) => pair,
        Err(e) => {
            tracing::warn!("[wt-shared] client {} no ctrl bi stream: {e}", client.id);
            crate::cleanup_client(&state, &client);
            return;
        }
    };

    let (ctrl_pong_tx, mut ctrl_pong_rx) = mpsc::channel::<Vec<u8>>(32);
    let out_conn = conn.clone();
    let mut out_task = tokio::spawn(async move {
        loop {
            tokio::select! {
                Some(pong) = ctrl_pong_rx.recv() => {
                    if pong.len() <= MAX_STREAM_FRAME {
                        let hdr = (pong.len() as u32).to_le_bytes();
                        if ctrl_send.write_all(&hdr).await.is_err()
                            || ctrl_send.write_all(&pong).await.is_err()
                        {
                            break;
                        }
                    }
                }
                msg = rx.recv() => {
                    let Some(msg) = msg else { break; };
                    match msg {
                        OutMessage::Text(text) => {
                            let data = text.as_bytes();
                            if data.len() <= MAX_STREAM_FRAME {
                                let hdr = (data.len() as u32).to_le_bytes();
                                if ctrl_send.write_all(&hdr).await.is_err()
                                    || ctrl_send.write_all(data).await.is_err()
                                {
                                    break;
                                }
                            }
                        }
                        OutMessage::Binary(b) => {
                            if b.len() <= MAX_DATAGRAM_BINARY {
                                let _ = out_conn.send_datagram(b.to_vec());
                            } else if b.len() <= MAX_TRANSFER_CHUNK {
                                let c = out_conn.clone();
                                tokio::spawn(async move {
                                    if let Ok(op) = c.open_uni().await {
                                        if let Ok(mut s) = op.await {
                                            let _ = s.write_all(&b).await;
                                            let _ = s.finish().await;
                                        }
                                    }
                                });
                            }
                        }
                        OutMessage::Ping => {
                            let _ = out_conn.send_datagram(b"PING".to_vec());
                        }
                        OutMessage::Pong(b) => {
                            if b.len() <= MAX_DATAGRAM_BINARY {
                                let _ = out_conn.send_datagram(b.to_vec());
                            }
                        }
                        OutMessage::Close(code, reason) => {
                            let frame = json!({ "t": "close", "code": code, "reason": reason }).to_string();
                            let bytes = frame.as_bytes();
                            let hdr = (bytes.len() as u32).to_le_bytes();
                            let _ = ctrl_send.write_all(&hdr).await;
                            let _ = ctrl_send.write_all(bytes).await;
                            out_conn.close(VarInt::from_u32(code as u32), reason.as_bytes());
                            break;
                        }
                    }
                }
                else => break,
            }
        }
    });

    let dg_conn = conn.clone();
    let dg_state = state.clone();
    let dg_client = client.clone();
    let dg_task = tokio::spawn(async move {
        while let Ok(dg) = dg_conn.receive_datagram().await {
            let payload = dg.payload();
            if payload.starts_with(b"PING") {
                let mut pong = Vec::with_capacity(payload.len());
                pong.extend_from_slice(b"PONG");
                pong.extend_from_slice(&payload[4..]);
                let _ = dg_conn.send_datagram(pong);
                continue;
            }
            if payload.len() <= crate::MAX_BINARY_CHUNK_BYTES {
                crate::handle_binary_voice(&dg_state, &dg_client, &payload);
            }
        }
    });

    let mut closed_rx = client.closed_rx();
    let mut len_buf = [0u8; 4];
    loop {
        tokio::select! {
            _ = closed_rx.changed() => {
                if *closed_rx.borrow() { break; }
            }
            _ = conn.closed() => break,
            res = ctrl_recv.read_exact(&mut len_buf) => {
                if res.is_err() { break; }
                let msg_len = u32::from_le_bytes(len_buf) as usize;
                if msg_len == 0 || msg_len > MAX_STREAM_FRAME {
                    break;
                }
                let mut payload = vec![0u8; msg_len];
                if ctrl_recv.read_exact(&mut payload).await.is_err() {
                    break;
                }
                if payload.starts_with(b"PING") {
                    let mut pong = Vec::with_capacity(payload.len());
                    pong.extend_from_slice(b"PONG");
                    pong.extend_from_slice(&payload[4..]);
                    let _ = ctrl_pong_tx.try_send(pong);
                    continue;
                }
                if matches!(payload.first(), Some(0x02 | 0x03)) {
                    crate::handle_binary_voice(&state, &client, &payload);
                    continue;
                }
                if let Ok(parsed) = serde_json::from_slice::<Value>(&payload) {
                    crate::handlers::handle_json(state.clone(), client.clone(), parsed).await;
                }
            }
        }
    }

    dg_task.abort();
    let _ = tokio::time::timeout(Duration::from_millis(500), &mut out_task).await;
    out_task.abort();
    let cid = client.id.clone();
    crate::cleanup_client(&state, &client);
    tracing::info!("[wt-shared] -client id={cid}");
}

/// Starts the embedded wtransport server when enabled in `ServerConfig`.
/// In `WtMode::Shared`, sessions plug directly into `AppState` and share rooms with WebSocket.
/// In `WtMode::Relay`, sessions use the standalone ticket-authenticated UDP relay.
pub async fn spawn_with_state(server_cfg: &ServerConfig, state: Arc<AppState>) -> (bool, Option<String>) {
    if !server_cfg.wt_enabled || server_cfg.wt_mode == WtMode::Off {
        return (false, server_cfg.wt_cert_sha256.clone());
    }
    let Some(bind_s) = server_cfg.wt_bind.as_deref().map(str::trim).filter(|s| !s.is_empty()) else {
        return (false, server_cfg.wt_cert_sha256.clone());
    };
    let bind: SocketAddr = match bind_s.parse() {
        Ok(a) => a,
        Err(e) => {
            tracing::error!("[wt] invalid bind={bind_s}: {e}; disabling embedded WT");
            return (false, server_cfg.wt_cert_sha256.clone());
        }
    };

    let mut out_hash = server_cfg.wt_cert_sha256.clone();
    let identity = match (
        server_cfg.wt_cert.as_deref().filter(|s| !s.is_empty()),
        server_cfg.wt_key.as_deref().filter(|s| !s.is_empty()),
    ) {
        (Some(c), Some(k)) => match Identity::load_pemfiles(c, k).await {
            Ok(id) => id,
            Err(e) => {
                tracing::error!("[wt] failed to load PEM cert/key: {e}; disabling embedded WT");
                return (false, out_hash);
            }
        },
        _ => {
            let id = match Identity::self_signed(["localhost", "127.0.0.1"]) {
                Ok(id) => id,
                Err(e) => {
                    tracing::error!("[wt] self-signed cert error: {e}; disabling embedded WT");
                    return (false, out_hash);
                }
            };
            let leaf = &id.certificate_chain().as_slice()[0];
            let raw_hex: String = leaf
                .hash()
                .as_ref()
                .iter()
                .map(|b| format!("{b:02x}"))
                .collect();
            tracing::info!("[wt] self-signed cert WT_CERT_SHA256={raw_hex}");
            out_hash = Some(raw_hex);
            id
        }
    };

    let base_cfg = state.wt_cfg.read().clone();
    if server_cfg.wt_mode == WtMode::Relay && base_cfg.secret.is_none() && !base_cfg.allow_dev_tickets {
        tracing::warn!("[wt-relay] neither WT_SHARED_SECRET nor WT_ALLOW_DEV=1 set; sessions will be rejected");
    }

    let wt_server_cfg = WtServerConfig::builder()
        .with_bind_address(bind)
        .with_identity(identity)
        .keep_alive_interval(Some(Duration::from_secs(5)))
        .max_idle_timeout(Some(Duration::from_secs(30)))
        .expect("invalid idle timeout")
        .build();

    let server = match Endpoint::server(wt_server_cfg) {
        Ok(s) => s,
        Err(e) => {
            tracing::error!("[wt] failed to bind UDP {bind}: {e}; disabling embedded WT");
            return (false, out_hash);
        }
    };
    let mode = server_cfg.wt_mode;
    tracing::info!(
        "[wt] embedded WebTransport server listening on udp://{bind} (mode={})",
        mode.as_str()
    );

    let cfg = Arc::new(base_cfg);
    match mode {
        WtMode::Shared => {
            tokio::spawn(async move {
                loop {
                    let incoming = server.accept().await;
                    tokio::spawn(handle_shared_session(incoming, state.clone(), cfg.clone()));
                }
            });
        }
        WtMode::Relay => {
            let rooms: Rooms = Arc::new(RwLock::new(HashMap::new()));
            let next_peer = Arc::new(AtomicU64::new(1));
            tokio::spawn(async move {
                loop {
                    let incoming = server.accept().await;
                    let pid = next_peer.fetch_add(1, Ordering::Relaxed);
                    tokio::spawn(handle_session(incoming, pid, rooms.clone(), cfg.clone()));
                }
            });
        }
        WtMode::Off => return (false, out_hash),
    }

    (true, out_hash)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::accounts::AccountStore;
    use crate::competitive_store::CompetitiveStore;
    use crate::github_sync::GithubSync;
    use wtransport::tls::Sha256Digest;
    use wtransport::ClientConfig;

    #[tokio::test]
    async fn shared_ws_and_wt_clients_share_room_and_chat() {
        let dir = std::env::temp_dir().join(format!("uli-wt-shared-{}", uuid::Uuid::new_v4()));
        let _ = std::fs::create_dir_all(&dir);
        let cfg = ServerConfig {
            data_dir: dir.to_string_lossy().into_owned(),
            ws_enabled: true,
            wt_enabled: true,
            wt_mode: WtMode::Shared,
            wt_bind: Some("127.0.0.1:0".to_string()),
            ..ServerConfig::default()
        };
        let github = GithubSync::from_env();
        let accounts = AccountStore::init(&cfg.data_dir, github.clone());
        let competitive = CompetitiveStore::init(&cfg.data_dir, github.clone()).await;
        let wt_cfg = WtConfig::from_server_config(&cfg);
        let state = Arc::new(AppState::new(
            accounts,
            competitive,
            github,
            wt_cfg,
            json!({}),
        ));

        // Bind an ephemeral UDP port by grabbing the cert and starting Endpoint directly.
        let id = Identity::self_signed(["localhost", "127.0.0.1"]).unwrap();
        let cert_bytes: [u8; 32] = *id.certificate_chain().as_slice()[0].hash().as_ref();
        let server = Endpoint::server(
            WtServerConfig::builder()
                .with_bind_address("127.0.0.1:0".parse().unwrap())
                .with_identity(id)
                .build(),
        )
        .unwrap();
        let local_port = server.local_addr().unwrap().port();
        let st_srv = state.clone();
        let cfg_srv = Arc::new(state.wt_cfg.read().clone());
        let srv_task = tokio::spawn(async move {
            let incoming = server.accept().await;
            handle_shared_session(incoming, st_srv, cfg_srv).await;
        });

        // Simulated WebSocket client sharing the exact same AppState.
        let (ws_client, mut ws_rx) = crate::register_client(&state, "127.0.0.1").unwrap();
        ws_client.verified.store(true, Ordering::Relaxed);
        *ws_client.name.lock() = "WsUser".into();
        *ws_client.version.lock() = "v5.6.2".into();
        crate::handlers::handle_json(
            state.clone(),
            ws_client.clone(),
            json!({ "t": "createRoom", "name": "SharedRoom", "maxPlayers": 4 }),
        )
        .await;
        let mut room_id = String::new();
        while let Ok(msg) = ws_rx.try_recv() {
            if let OutMessage::Text(t) = msg {
                if let Ok(v) = serde_json::from_str::<Value>(&t) {
                    if v.get("t").and_then(Value::as_str) == Some("roomJoined") {
                        room_id = v["roomId"].as_str().unwrap_or("").to_string();
                    }
                }
            }
        }
        assert!(!room_id.is_empty(), "WS client must receive joined roomId");

        // Real WebTransport client joining the same room.
        let client_cfg = ClientConfig::builder()
            .with_bind_default()
            .with_server_certificate_hashes([Sha256Digest::new(cert_bytes)])
            .build();
        let conn = Endpoint::client(client_cfg)
            .unwrap()
            .connect(format!("https://127.0.0.1:{local_port}/"))
            .await
            .unwrap();
        let (mut send, mut recv) = conn.open_bi().await.unwrap().await.unwrap();

        async fn wt_send_json(send: &mut wtransport::SendStream, v: Value) {
            let b = serde_json::to_vec(&v).unwrap();
            send.write_all(&(b.len() as u32).to_le_bytes()).await.unwrap();
            send.write_all(&b).await.unwrap();
        }
        async fn wt_recv_json(recv: &mut wtransport::RecvStream) -> Value {
            let mut hdr = [0u8; 4];
            recv.read_exact(&mut hdr).await.unwrap();
            let len = u32::from_le_bytes(hdr) as usize;
            let mut buf = vec![0u8; len];
            recv.read_exact(&mut buf).await.unwrap();
            serde_json::from_slice(&buf).unwrap()
        }

        // Authenticate WT client with owner-less version hello (REQUIRE_OFFICIAL_HASH=0 only in test process).
        std::env::set_var("REQUIRE_OFFICIAL_HASH", "0");
        wt_send_json(
            &mut send,
            json!({
                "t": "hello",
                "name": "WtUser",
                "version": "5.6.2",
                "platform": "Linux",
                "protocol": 1
            }),
        )
        .await;
        let hello = tokio::time::timeout(Duration::from_secs(5), wt_recv_json(&mut recv))
            .await
            .unwrap();
        assert_eq!(hello["t"].as_str(), Some("welcome"));

        wt_send_json(&mut send, json!({ "t": "joinRoom", "roomId": room_id })).await;
        let mut wt_joined = false;
        for _ in 0..8 {
            let msg = tokio::time::timeout(Duration::from_secs(5), wt_recv_json(&mut recv))
                .await
                .unwrap();
            if msg["t"].as_str() == Some("roomJoined") {
                wt_joined = true;
                break;
            }
        }
        assert!(wt_joined, "WT client must join WS-created room");

        // WS sends chat; WT must receive it from the shared room!
        crate::handlers::handle_json(
            state.clone(),
            ws_client.clone(),
            json!({ "t": "chat", "text": "hola-desde-ws" }),
        )
        .await;
        let mut saw_chat = false;
        for _ in 0..8 {
            let msg = tokio::time::timeout(Duration::from_secs(5), wt_recv_json(&mut recv))
                .await
                .unwrap();
            if msg["t"].as_str() == Some("chat") && msg["text"].as_str() == Some("hola-desde-ws") {
                saw_chat = true;
                break;
            }
        }
        assert!(saw_chat, "WT client must receive WS chat inside shared room");

        // Both clients must live in the exact same room.
        {
            let room_arc = state.rooms.get(&room_id).unwrap().clone();
            let room = room_arc.lock();
            assert_eq!(room.members.len(), 2, "room must contain both WS and WT peers");
        }

        // Verify WT datagram PING -> PONG works too.
        conn.send_datagram(b"PING123".to_vec()).unwrap();
        let pong = tokio::time::timeout(Duration::from_secs(5), conn.receive_datagram())
            .await
            .unwrap()
            .unwrap();
        assert_eq!(pong.payload().as_ref(), b"PONG123");

        conn.close(VarInt::from_u32(0), b"done");
        let _ = tokio::time::timeout(Duration::from_secs(3), srv_task).await;
        crate::cleanup_client(&state, &ws_client);
        let _ = std::fs::remove_dir_all(&dir);
    }
}
