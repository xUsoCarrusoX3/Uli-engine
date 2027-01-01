use std::collections::VecDeque;
use std::ffi::{CStr, CString};
use std::os::raw::{c_char, c_int};
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::sync::atomic::{AtomicBool, AtomicI32, Ordering};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::Duration;

use rustls::crypto::ring;
use sha2::{Digest, Sha256};
use tokio::runtime::Runtime;
use tokio::sync::mpsc;
use wtransport::endpoint::ConnectOptions;
use wtransport::tls::Sha256Digest;
use wtransport::{ClientConfig, Endpoint, VarInt};

const MAX_STREAM_FRAME: usize = 16 * 1024 * 1024;
const MAX_TRANSFER_CHUNK: usize = 32 * 1024 * 1024;

// Uli Engine WebTransport event codes
const ULI_EVT_NONE: c_int = 0;
const ULI_EVT_CONNECTED: c_int = 1;
const ULI_EVT_DISCONNECTED: c_int = 2;
const ULI_EVT_DATAGRAM: c_int = 3;
const ULI_EVT_STREAM_MSG: c_int = 4;
const ULI_EVT_TRANSFER_CHUNK: c_int = 5;
const ULI_EVT_ERROR: c_int = 6;

// Colyseus H3 event codes (exact match to colyseus_h3.cpp)
const H3_EVT_NONE: c_int = 0;
const H3_EVT_CONNECTED: c_int = 1;
const H3_EVT_DISCONNECTED: c_int = 2;
const H3_EVT_STREAM_OPENED: c_int = 3;
const H3_EVT_DATA: c_int = 4;
const H3_EVT_STREAM_ABORTED: c_int = 5;

static RUNTIME: OnceLock<Runtime> = OnceLock::new();
static CRYPTO_INIT: OnceLock<()> = OnceLock::new();

fn ensure_runtime() -> &'static Runtime {
    CRYPTO_INIT.get_or_init(|| {
        let _ = ring::default_provider().install_default();
    });
    RUNTIME.get_or_init(|| {
        tokio::runtime::Builder::new_multi_thread()
            .worker_threads(2)
            .enable_all()
            .thread_name("uli-wt")
            .build()
            .expect("failed to start uli-wt tokio runtime")
    })
}

fn cstr_to_string(ptr: *const c_char) -> String {
    if ptr.is_null() {
        return String::new();
    }
    unsafe { CStr::from_ptr(ptr) }
        .to_string_lossy()
        .into_owned()
}

fn parse_sha256_hex(hex: &str) -> Option<[u8; 32]> {
    let clean: String = hex.chars().filter(|c| c.is_ascii_hexdigit()).collect();
    if clean.len() != 64 {
        return None;
    }
    let mut out = [0u8; 32];
    for i in 0..32 {
        out[i] = u8::from_str_radix(&clean[i * 2..i * 2 + 2], 16).ok()?;
    }
    Some(out)
}

fn sha256_from_pem_file(path: &str) -> Result<[u8; 32], String> {
    let pem = std::fs::read_to_string(path).map_err(|e| format!("read cert failed: {e}"))?;
    let mut b64 = String::new();
    let mut inside = false;
    for line in pem.lines() {
        let t = line.trim();
        if t.starts_with("-----BEGIN CERTIFICATE-----") {
            inside = true;
            continue;
        }
        if t.starts_with("-----END CERTIFICATE-----") {
            break;
        }
        if inside {
            b64.push_str(t);
        }
    }
    if b64.is_empty() {
        return Err("no CERTIFICATE block found in PEM".to_string());
    }
    let der = decode_base64_std(&b64).ok_or_else(|| "invalid base64 in PEM".to_string())?;
    let mut hasher = Sha256::new();
    hasher.update(&der);
    let digest = hasher.finalize();
    let mut out = [0u8; 32];
    out.copy_from_slice(&digest);
    Ok(out)
}

fn decode_base64_std(input: &str) -> Option<Vec<u8>> {
    fn val(b: u8) -> Option<u8> {
        match b {
            b'A'..=b'Z' => Some(b - b'A'),
            b'a'..=b'z' => Some(b - b'a' + 26),
            b'0'..=b'9' => Some(b - b'0' + 52),
            b'+' => Some(62),
            b'/' => Some(63),
            _ => None,
        }
    }
    let bytes: Vec<u8> = input
        .bytes()
        .filter(|b| !b.is_ascii_whitespace())
        .collect();
    let mut out = Vec::with_capacity(bytes.len() * 3 / 4);
    let mut i = 0;
    while i + 3 < bytes.len() {
        let a = val(bytes[i])?;
        let b = val(bytes[i + 1])?;
        out.push((a << 2) | (b >> 4));
        if bytes[i + 2] != b'=' {
            let c = val(bytes[i + 2])?;
            out.push((b << 4) | (c >> 2));
            if bytes[i + 3] != b'=' {
                let d = val(bytes[i + 3])?;
                out.push((c << 6) | d);
            }
        }
        i += 4;
    }
    Some(out)
}

fn build_client_config(
    cert_sha256_hex: Option<&str>,
    pinned_pem_file: Option<&str>,
    skip_verify: bool,
) -> Result<ClientConfig, String> {
    let base = ClientConfig::builder().with_bind_default();
    let transport = if let Some(hex) = cert_sha256_hex.filter(|s| !s.trim().is_empty()) {
        let bytes = parse_sha256_hex(hex).ok_or_else(|| "invalid cert_sha256_hex".to_string())?;
        base.with_server_certificate_hashes([Sha256Digest::new(bytes)])
    } else if let Some(pem_path) = pinned_pem_file.filter(|s| !s.trim().is_empty()) {
        let bytes = sha256_from_pem_file(pem_path)?;
        base.with_server_certificate_hashes([Sha256Digest::new(bytes)])
    } else if skip_verify {
        base.with_no_cert_validation()
    } else {
        base.with_native_certs()
    };
    Ok(transport
        .keep_alive_interval(Some(Duration::from_secs(5)))
        .max_idle_timeout(Some(Duration::from_secs(30)))
        .map_err(|e| format!("invalid idle timeout: {e}"))?
        .build())
}

fn append_ticket(url: &str, ticket: &str) -> String {
    if ticket.is_empty() {
        return url.to_string();
    }
    let sep = if url.contains('?') { '&' } else { '?' };
    let mut encoded = String::with_capacity(ticket.len() + 8);
    for b in ticket.bytes() {
        if b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_' | b'.' | b'~') {
            encoded.push(b as char);
        } else {
            encoded.push_str(&format!("%{b:02X}"));
        }
    }
    format!("{url}{sep}ticket={encoded}")
}

struct RawEvent {
    kind: c_int,
    code: c_int,
    msg: String,
    data: Vec<u8>,
}

enum OutCmd {
    Datagram(Vec<u8>),
    StreamMsg(Vec<u8>),
    TransferChunk(Vec<u8>),
    RawStream(Vec<u8>),
    Close(u32, String),
}

struct SharedState {
    events: Mutex<VecDeque<RawEvent>>,
    current_data: Mutex<Vec<u8>>,
    current_offset: Mutex<usize>,
    last_code: AtomicI32,
    last_msg: Mutex<CString>,
    conn_state: AtomicI32, // 0=connecting, 1=open, 2=closed, 3=error
    destroyed: AtomicBool,
}

impl SharedState {
    fn new() -> Arc<Self> {
        Arc::new(Self {
            events: Mutex::new(VecDeque::new()),
            current_data: Mutex::new(Vec::new()),
            current_offset: Mutex::new(0),
            last_code: AtomicI32::new(0),
            last_msg: Mutex::new(CString::new("").unwrap()),
            conn_state: AtomicI32::new(0),
            destroyed: AtomicBool::new(false),
        })
    }

    fn push(&self, evt: RawEvent) {
        if self.destroyed.load(Ordering::Acquire) {
            return;
        }
        if let Ok(mut q) = self.events.lock() {
            if q.len() >= 4096 {
                q.pop_front();
            }
            q.push_back(evt);
        }
    }

    fn set_error(&self, code: c_int, msg: impl Into<String>) {
        let s = msg.into();
        self.last_code.store(code, Ordering::Release);
        if let Ok(mut m) = self.last_msg.lock() {
            *m = CString::new(s.replace('\0', " ")).unwrap_or_else(|_| CString::new("error").unwrap());
        }
    }

    fn pop(&self) -> c_int {
        let evt = match self.events.lock() {
            Ok(mut q) => match q.pop_front() {
                Some(e) => e,
                None => return 0,
            },
            Err(_) => return 0,
        };
        if !evt.msg.is_empty() || evt.code != 0 {
            self.set_error(evt.code, evt.msg);
        }
        if !evt.data.is_empty() {
            if let (Ok(mut buf), Ok(mut off)) = (self.current_data.lock(), self.current_offset.lock()) {
                *buf = evt.data;
                *off = 0;
            }
        } else if matches!(evt.kind, ULI_EVT_DATAGRAM | ULI_EVT_STREAM_MSG | ULI_EVT_TRANSFER_CHUNK) {
            if let (Ok(mut buf), Ok(mut off)) = (self.current_data.lock(), self.current_offset.lock()) {
                buf.clear();
                *off = 0;
            }
        }
        evt.kind
    }

    fn available(&self) -> c_int {
        let buf = match self.current_data.lock() {
            Ok(b) => b,
            Err(_) => return 0,
        };
        let off = match self.current_offset.lock() {
            Ok(o) => *o,
            Err(_) => return 0,
        };
        buf.len().saturating_sub(off) as c_int
    }

    fn read(&self, dst: *mut u8, cap: c_int) -> c_int {
        if dst.is_null() || cap <= 0 {
            return 0;
        }
        let buf = match self.current_data.lock() {
            Ok(b) => b,
            Err(_) => return 0,
        };
        let mut off = match self.current_offset.lock() {
            Ok(o) => o,
            Err(_) => return 0,
        };
        let rem = buf.len().saturating_sub(*off);
        if rem == 0 {
            return 0;
        }
        let n = rem.min(cap as usize);
        unsafe {
            std::ptr::copy_nonoverlapping(buf.as_ptr().add(*off), dst, n);
        }
        *off += n;
        n as c_int
    }

    fn message_ptr(&self) -> *const c_char {
        static EMPTY: &[u8] = b"\0";
        match self.last_msg.lock() {
            Ok(m) => m.as_ptr(),
            Err(_) => EMPTY.as_ptr() as *const c_char,
        }
    }
}

pub struct WtHandle {
    state: Arc<SharedState>,
    tx: mpsc::UnboundedSender<OutCmd>,
}

async fn run_uli_session(
    url: String,
    origin: String,
    config: ClientConfig,
    state: Arc<SharedState>,
    mut rx: mpsc::UnboundedReceiver<OutCmd>,
) {
    let endpoint = match Endpoint::client(config) {
        Ok(e) => e,
        Err(e) => {
            state.conn_state.store(3, Ordering::Release);
            state.push(RawEvent {
                kind: ULI_EVT_ERROR,
                code: -1,
                msg: format!("endpoint init failed: {e}"),
                data: Vec::new(),
            });
            return;
        }
    };

    let mut req = ConnectOptions::builder(url);
    if !origin.is_empty() {
        req = req.add_header("Origin", origin);
    }

    let conn = match endpoint.connect(req.build()).await {
        Ok(c) => Arc::new(c),
        Err(e) => {
            state.conn_state.store(3, Ordering::Release);
            state.push(RawEvent {
                kind: ULI_EVT_ERROR,
                code: -2,
                msg: format!("connect failed: {e}"),
                data: Vec::new(),
            });
            return;
        }
    };

    // Open primary bidirectional control/chat stream
    let (mut ctrl_send, mut ctrl_recv) = match conn.open_bi().await {
        Ok(op) => match op.await {
            Ok(pair) => pair,
            Err(e) => {
                state.conn_state.store(3, Ordering::Release);
                state.push(RawEvent {
                    kind: ULI_EVT_ERROR,
                    code: -3,
                    msg: format!("open_bi failed: {e}"),
                    data: Vec::new(),
                });
                return;
            }
        },
        Err(e) => {
            state.conn_state.store(3, Ordering::Release);
            state.push(RawEvent {
                kind: ULI_EVT_ERROR,
                code: -3,
                msg: format!("open_bi failed: {e}"),
                data: Vec::new(),
            });
            return;
        }
    };

    state.conn_state.store(1, Ordering::Release);
    state.push(RawEvent {
        kind: ULI_EVT_CONNECTED,
        code: 0,
        msg: String::new(),
        data: Vec::new(),
    });

    // Task: receive unreliable datagrams
    let dg_conn = conn.clone();
    let dg_state = state.clone();
    let dg_task = tokio::spawn(async move {
        while !dg_state.destroyed.load(Ordering::Acquire) {
            match dg_conn.receive_datagram().await {
                Ok(dg) => dg_state.push(RawEvent {
                    kind: ULI_EVT_DATAGRAM,
                    code: 0,
                    msg: String::new(),
                    data: dg.payload().to_vec(),
                }),
                Err(_) => break,
            }
        }
    });

    // Task: receive framed control/chat messages on primary bi stream
    let ctrl_state = state.clone();
    let ctrl_task = tokio::spawn(async move {
        let mut len_buf = [0u8; 4];
        while !ctrl_state.destroyed.load(Ordering::Acquire) {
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
            ctrl_state.push(RawEvent {
                kind: ULI_EVT_STREAM_MSG,
                code: 0,
                msg: String::new(),
                data: payload,
            });
        }
    });

    // Task: accept incoming unidirectional mod-transfer streams
    let uni_conn = conn.clone();
    let uni_state = state.clone();
    let uni_task = tokio::spawn(async move {
        while !uni_state.destroyed.load(Ordering::Acquire) {
            let mut recv = match uni_conn.accept_uni().await {
                Ok(s) => s,
                Err(_) => break,
            };
            let chunk_state = uni_state.clone();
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
                    chunk_state.push(RawEvent {
                        kind: ULI_EVT_TRANSFER_CHUNK,
                        code: 0,
                        msg: String::new(),
                        data,
                    });
                }
            });
        }
    });

    // Main outbound loop (also exits immediately when the QUIC connection closes)
    loop {
        let cmd = tokio::select! {
            _ = conn.closed() => break,
            maybe_cmd = rx.recv() => match maybe_cmd {
                Some(c) => c,
                None => break,
            }
        };
        match cmd {
            OutCmd::Datagram(data) => {
                if let Err(wtransport::error::SendDatagramError::NotConnected) = conn.send_datagram(data) {
                    break;
                }
            }
            OutCmd::StreamMsg(data) => {
                if data.len() <= MAX_STREAM_FRAME {
                    let hdr = (data.len() as u32).to_le_bytes();
                    if ctrl_send.write_all(&hdr).await.is_err()
                        || ctrl_send.write_all(&data).await.is_err()
                    {
                        break;
                    }
                }
            }
            OutCmd::TransferChunk(data) => {
                if data.len() <= MAX_TRANSFER_CHUNK {
                    let t_conn = conn.clone();
                    tokio::spawn(async move {
                        if let Ok(op) = t_conn.open_uni().await {
                            if let Ok(mut s) = op.await {
                                let _ = s.write_all(&data).await;
                                let _ = s.finish().await;
                            }
                        }
                    });
                }
            }
            OutCmd::RawStream(_) => {}
            OutCmd::Close(code, reason) => {
                conn.close(VarInt::from_u32(code), reason.as_bytes());
                break;
            }
        }
    }

    dg_task.abort();
    ctrl_task.abort();
    uni_task.abort();

    if state.conn_state.load(Ordering::Acquire) != 3 {
        state.conn_state.store(2, Ordering::Release);
    }
    state.push(RawEvent {
        kind: ULI_EVT_DISCONNECTED,
        code: 0,
        msg: String::new(),
        data: Vec::new(),
    });
}

async fn run_colyseus_h3_session(
    url: String,
    origin: String,
    config: ClientConfig,
    state: Arc<SharedState>,
    mut rx: mpsc::UnboundedReceiver<OutCmd>,
) {
    let endpoint = match Endpoint::client(config) {
        Ok(e) => e,
        Err(e) => {
            state.conn_state.store(3, Ordering::Release);
            state.push(RawEvent {
                kind: H3_EVT_DISCONNECTED,
                code: -1,
                msg: format!("endpoint init failed: {e}"),
                data: Vec::new(),
            });
            return;
        }
    };

    let mut req = ConnectOptions::builder(url);
    if !origin.is_empty() {
        req = req.add_header("Origin", origin);
    }

    let conn = match endpoint.connect(req.build()).await {
        Ok(c) => Arc::new(c),
        Err(e) => {
            state.conn_state.store(3, Ordering::Release);
            state.push(RawEvent {
                kind: H3_EVT_DISCONNECTED,
                code: -2,
                msg: format!("connect failed: {e}"),
                data: Vec::new(),
            });
            return;
        }
    };

    state.conn_state.store(1, Ordering::Release);
    state.push(RawEvent {
        kind: H3_EVT_CONNECTED,
        code: 0,
        msg: String::new(),
        data: Vec::new(),
    });

    // Colyseus H3 server opens a bidirectional stream to the client
    let (mut send_stream, mut recv_stream) = tokio::select! {
        res = conn.accept_bi() => match res {
            Ok(pair) => pair,
            Err(e) => {
                state.conn_state.store(2, Ordering::Release);
                state.push(RawEvent {
                    kind: H3_EVT_DISCONNECTED,
                    code: -3,
                    msg: format!("stream accept failed: {e}"),
                    data: Vec::new(),
                });
                return;
            }
        },
        cmd = rx.recv() => {
            if let Some(OutCmd::Close(code, reason)) = cmd {
                conn.close(VarInt::from_u32(code), reason.as_bytes());
            }
            state.conn_state.store(2, Ordering::Release);
            state.push(RawEvent {
                kind: H3_EVT_DISCONNECTED,
                code: 0,
                msg: String::new(),
                data: Vec::new(),
            });
            return;
        }
    };

    state.push(RawEvent {
        kind: H3_EVT_STREAM_OPENED,
        code: 0,
        msg: String::new(),
        data: Vec::new(),
    });

    let read_state = state.clone();
    let read_task = tokio::spawn(async move {
        let mut buf = [0u8; 16384];
        while !read_state.destroyed.load(Ordering::Acquire) {
            match recv_stream.read(&mut buf).await {
                Ok(Some(n)) => {
                    read_state.push(RawEvent {
                        kind: H3_EVT_DATA,
                        code: 0,
                        msg: String::new(),
                        data: buf[..n].to_vec(),
                    });
                }
                Ok(None) => {
                    read_state.push(RawEvent {
                        kind: H3_EVT_DISCONNECTED,
                        code: 0,
                        msg: String::new(),
                        data: Vec::new(),
                    });
                    break;
                }
                Err(e) => {
                    read_state.push(RawEvent {
                        kind: H3_EVT_STREAM_ABORTED,
                        code: -4,
                        msg: format!("WebTransport stream aborted: {e}"),
                        data: Vec::new(),
                    });
                    break;
                }
            }
        }
    });

    while let Some(cmd) = rx.recv().await {
        match cmd {
            OutCmd::RawStream(data) => {
                if send_stream.write_all(&data).await.is_err() {
                    break;
                }
            }
            OutCmd::Close(code, reason) => {
                conn.close(VarInt::from_u32(code), reason.as_bytes());
                break;
            }
            _ => {}
        }
    }

    read_task.abort();
    state.conn_state.store(2, Ordering::Release);
}

// =========================================================================
// Uli Engine WebTransport C ABI
// =========================================================================

#[no_mangle]
pub extern "C" fn uli_wt_create(
    url: *const c_char,
    origin: *const c_char,
    ticket: *const c_char,
    cert_sha256_hex: *const c_char,
    skip_cert_verify: c_int,
) -> *mut WtHandle {
    catch_unwind(AssertUnwindSafe(|| {
        let base_url = cstr_to_string(url);
        let origin_s = cstr_to_string(origin);
        let ticket_s = cstr_to_string(ticket);
        let hash_s = cstr_to_string(cert_sha256_hex);
        let state = SharedState::new();
        let (tx, rx) = mpsc::unbounded_channel();

        let full_url = append_ticket(&base_url, &ticket_s);
        let cfg = match build_client_config(
            if hash_s.is_empty() { None } else { Some(&hash_s) },
            None,
            skip_cert_verify != 0,
        ) {
            Ok(c) => c,
            Err(e) => {
                state.conn_state.store(3, Ordering::Release);
                state.push(RawEvent {
                    kind: ULI_EVT_ERROR,
                    code: -1,
                    msg: e,
                    data: Vec::new(),
                });
                return Box::into_raw(Box::new(WtHandle { state, tx }));
            }
        };

        let rt = ensure_runtime();
        let st = state.clone();
        rt.spawn(run_uli_session(full_url, origin_s, cfg, st, rx));
        Box::into_raw(Box::new(WtHandle { state, tx }))
    }))
    .unwrap_or(std::ptr::null_mut())
}

#[no_mangle]
pub extern "C" fn uli_wt_state(handle: *mut WtHandle) -> c_int {
    if handle.is_null() {
        return 3;
    }
    let h = unsafe { &*handle };
    h.state.conn_state.load(Ordering::Acquire)
}

#[no_mangle]
pub extern "C" fn uli_wt_poll(handle: *mut WtHandle) -> c_int {
    if handle.is_null() {
        return ULI_EVT_NONE;
    }
    let h = unsafe { &*handle };
    catch_unwind(AssertUnwindSafe(|| h.state.pop())).unwrap_or(ULI_EVT_NONE)
}

#[no_mangle]
pub extern "C" fn uli_wt_event_len(handle: *mut WtHandle) -> c_int {
    if handle.is_null() {
        return 0;
    }
    let h = unsafe { &*handle };
    h.state.available()
}

#[no_mangle]
pub extern "C" fn uli_wt_event_read(handle: *mut WtHandle, dst: *mut u8, cap: c_int) -> c_int {
    if handle.is_null() {
        return 0;
    }
    let h = unsafe { &*handle };
    h.state.read(dst, cap)
}

#[no_mangle]
pub extern "C" fn uli_wt_send_datagram(handle: *mut WtHandle, data: *const u8, len: c_int) -> c_int {
    if handle.is_null() || data.is_null() || len < 0 {
        return -1;
    }
    let h = unsafe { &*handle };
    let slice = unsafe { std::slice::from_raw_parts(data, len as usize) };
    if h.tx.send(OutCmd::Datagram(slice.to_vec())).is_ok() { 0 } else { -1 }
}

#[no_mangle]
pub extern "C" fn uli_wt_send_stream_msg(handle: *mut WtHandle, data: *const u8, len: c_int) -> c_int {
    if handle.is_null() || data.is_null() || len <= 0 || len as usize > MAX_STREAM_FRAME {
        return -1;
    }
    let h = unsafe { &*handle };
    let slice = unsafe { std::slice::from_raw_parts(data, len as usize) };
    if h.tx.send(OutCmd::StreamMsg(slice.to_vec())).is_ok() { 0 } else { -1 }
}

#[no_mangle]
pub extern "C" fn uli_wt_send_transfer_chunk(handle: *mut WtHandle, data: *const u8, len: c_int) -> c_int {
    if handle.is_null() || data.is_null() || len <= 0 || len as usize > MAX_TRANSFER_CHUNK {
        return -1;
    }
    let h = unsafe { &*handle };
    let slice = unsafe { std::slice::from_raw_parts(data, len as usize) };
    if h.tx.send(OutCmd::TransferChunk(slice.to_vec())).is_ok() { 0 } else { -1 }
}

#[no_mangle]
pub extern "C" fn uli_wt_code(handle: *mut WtHandle) -> c_int {
    if handle.is_null() {
        return 0;
    }
    let h = unsafe { &*handle };
    h.state.last_code.load(Ordering::Acquire)
}

#[no_mangle]
pub extern "C" fn uli_wt_message(handle: *mut WtHandle) -> *const c_char {
    static EMPTY: &[u8] = b"\0";
    if handle.is_null() {
        return EMPTY.as_ptr() as *const c_char;
    }
    let h = unsafe { &*handle };
    h.state.message_ptr()
}

#[no_mangle]
pub extern "C" fn uli_wt_close(handle: *mut WtHandle, code: c_int, reason: *const c_char) {
    if handle.is_null() {
        return;
    }
    let h = unsafe { &*handle };
    let _ = h.tx.send(OutCmd::Close(code.max(0) as u32, cstr_to_string(reason)));
}

#[no_mangle]
pub extern "C" fn uli_wt_destroy(handle: *mut WtHandle) {
    if handle.is_null() {
        return;
    }
    let h = unsafe { Box::from_raw(handle) };
    h.state.destroyed.store(true, Ordering::Release);
    let _ = h.tx.send(OutCmd::Close(0, String::new()));
}

// =========================================================================
// Drop-in Colyseus H3 C ABI (matches colyseus-haxe origin/h3)
// =========================================================================

#[no_mangle]
pub extern "C" fn colyseus_h3_create(
    url: *const c_char,
    origin: *const c_char,
    skip_certificate_validation: c_int,
    _ca_cert_file: *const c_char,
    pinned_certificate_file: *const c_char,
) -> *mut WtHandle {
    catch_unwind(AssertUnwindSafe(|| {
        let url_s = cstr_to_string(url);
        let origin_s = cstr_to_string(origin);
        let pin_s = cstr_to_string(pinned_certificate_file);
        let state = SharedState::new();
        let (tx, rx) = mpsc::unbounded_channel();

        let cfg = match build_client_config(
            None,
            if pin_s.is_empty() { None } else { Some(&pin_s) },
            skip_certificate_validation != 0,
        ) {
            Ok(c) => c,
            Err(e) => {
                state.conn_state.store(3, Ordering::Release);
                state.push(RawEvent {
                    kind: H3_EVT_DISCONNECTED,
                    code: -1,
                    msg: e,
                    data: Vec::new(),
                });
                return Box::into_raw(Box::new(WtHandle { state, tx }));
            }
        };

        let rt = ensure_runtime();
        let st = state.clone();
        rt.spawn(run_colyseus_h3_session(url_s, origin_s, cfg, st, rx));
        Box::into_raw(Box::new(WtHandle { state, tx }))
    }))
    .unwrap_or(std::ptr::null_mut())
}

#[no_mangle]
pub extern "C" fn colyseus_h3_poll(handle: *mut WtHandle) -> c_int {
    if handle.is_null() {
        return H3_EVT_NONE;
    }
    let h = unsafe { &*handle };
    catch_unwind(AssertUnwindSafe(|| h.state.pop())).unwrap_or(H3_EVT_NONE)
}

#[no_mangle]
pub extern "C" fn colyseus_h3_available(handle: *mut WtHandle) -> c_int {
    uli_wt_event_len(handle)
}

#[no_mangle]
pub extern "C" fn colyseus_h3_read(handle: *mut WtHandle, dest: *mut u8, capacity: c_int) -> c_int {
    uli_wt_event_read(handle, dest, capacity)
}

#[no_mangle]
pub extern "C" fn colyseus_h3_write(handle: *mut WtHandle, data: *const u8, length: c_int) -> c_int {
    if handle.is_null() || length < 0 {
        return -1;
    }
    if length == 0 {
        return 0;
    }
    if data.is_null() {
        return -1;
    }
    let h = unsafe { &*handle };
    let slice = unsafe { std::slice::from_raw_parts(data, length as usize) };
    if h.tx.send(OutCmd::RawStream(slice.to_vec())).is_ok() { length } else { -1 }
}

#[no_mangle]
pub extern "C" fn colyseus_h3_code(handle: *mut WtHandle) -> c_int {
    uli_wt_code(handle)
}

#[no_mangle]
pub extern "C" fn colyseus_h3_message(handle: *mut WtHandle) -> *const c_char {
    uli_wt_message(handle)
}

#[no_mangle]
pub extern "C" fn colyseus_h3_close(handle: *mut WtHandle, code: c_int, reason: *const c_char) {
    uli_wt_close(handle, code, reason);
}

#[no_mangle]
pub extern "C" fn colyseus_h3_destroy(handle: *mut WtHandle) {
    uli_wt_destroy(handle);
}
