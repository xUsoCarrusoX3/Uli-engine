use crate::accounts::Account;
use crate::competitive::{
    canonicalize_chart, compute_chart_hash, evaluate_chart_fairness, is_valid_mirror_url,
    normalize_sha256, resimulate_replay, sanitize_mirror_url, CanonicalChart,
};
use crate::github_sync::GithubSync;
use flate2::read::GzDecoder;
use flate2::write::GzEncoder;
use flate2::Compression;
use parking_lot::Mutex;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::{HashMap, HashSet, VecDeque};
use std::fs;
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::Duration;
use uuid::Uuid;

const COMMENT_MAX_LEN: usize = 400;
const COMMENT_COOLDOWN_MS: i64 = 8000;
const CHART_UPLOAD_COOLDOWN_MS: i64 = 5000;
const REPORT_COOLDOWN_MS: i64 = 30000;
const MAX_OPEN_REPORTS_PER_USER: usize = 5;
const MAX_STORED_CHARTS: usize = 5000;
const MAX_INDEXED_MODS: usize = 1000;
const MAX_HASHES_PER_MOD: usize = 300;
const MAX_GROUPS_PER_MOD: usize = 32;
const MAX_CHART_CACHE: usize = 48;
const MAX_PENDING_GITHUB: usize = 500;
const GITHUB_RETRY_BATCH: usize = 5;
const COOLDOWN_PRUNE_THRESHOLD: usize = 500;

const BASE_CHARTS_JSON: &str = include_str!("../baseCharts.json");

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase", default)]
pub struct CompState {
    pub charts: HashMap<String, Value>,
    pub mods: HashMap<String, Value>,
    pub scores: Vec<Value>,
    pub comments: Vec<Value>,
    pub reports: Vec<Value>,
}

struct RankCache {
    at_ms: i64,
    board: Vec<RankRow>,
    by_lower: HashMap<String, (usize, i64, f64, usize)>,
}

#[derive(Debug, Clone)]
struct RankRow {
    player: String,
    points: i64,
    plays: usize,
    avg_accuracy: f64,
}

struct Inner {
    state: CompState,
    chart_cache: VecDeque<(String, String)>,
    rank_cache: Option<RankCache>,
    user_comment_cd: HashMap<String, i64>,
    user_chart_cd: HashMap<String, i64>,
    user_report_cd: HashMap<String, i64>,
    github_state_sha: Option<String>,
    github_dirty: bool,
    pending_gh_charts: VecDeque<String>,
    pending_gh_replays: VecDeque<String>,
}

pub struct CompetitiveStore {
    inner: Mutex<Inner>,
    save_notify: tokio::sync::Notify,
    github_notify: tokio::sync::Notify,
    comp_dir: PathBuf,
    charts_dir: PathBuf,
    replays_dir: PathBuf,
    state_file: PathBuf,
    base_hashes: HashSet<String>,
    github: Arc<GithubSync>,
}

fn sanitize_plain_text(raw: &str, max_len: usize) -> String {
    let mut cleaned = String::with_capacity(raw.len());
    let mut last_ws = true;
    for c in raw.chars() {
        let code = c as u32;
        if (code <= 0x08) || code == 0x0B || code == 0x0C || (0x0E..=0x1F).contains(&code) || code == 0x7F {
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

fn load_base_hashes() -> HashSet<String> {
    let mut out = HashSet::new();
    if let Ok(Value::Object(map)) = serde_json::from_str::<Value>(BASE_CHARTS_JSON) {
        for k in map.keys() {
            let clean = normalize_sha256(k);
            if !clean.is_empty() {
                out.insert(clean);
            }
        }
    }
    out
}

fn prune_cd_map(map: &mut HashMap<String, i64>, max_age_ms: i64, now: i64) {
    if map.len() <= COOLDOWN_PRUNE_THRESHOLD {
        return;
    }
    map.retain(|_, ts| now - *ts <= max_age_ms);
}

fn js_round2(x: f64) -> f64 {
    if !x.is_finite() {
        return 0.0;
    }
    ((x * 100.0) + 0.5).floor() / 100.0
}

fn add_pending_bounded(q: &mut VecDeque<String>, key: &str) {
    if key.is_empty() || q.iter().any(|k| k == key) {
        return;
    }
    if q.len() >= MAX_PENDING_GITHUB {
        q.pop_front();
    }
    q.push_back(key.to_string());
}

fn clean_score_id(raw: &str) -> String {
    raw.chars()
        .filter(|c| c.is_ascii_hexdigit() || *c == '-')
        .collect()
}

impl CompetitiveStore {
    pub async fn init(data_dir: impl AsRef<Path>, github: Arc<GithubSync>) -> Arc<Self> {
        let comp_dir = data_dir.as_ref().join("competitive");
        let charts_dir = comp_dir.join("charts");
        let replays_dir = comp_dir.join("replays");
        let state_file = comp_dir.join("state.json");
        let _ = fs::create_dir_all(&charts_dir);
        let _ = fs::create_dir_all(&replays_dir);

        let mut loaded = CompState::default();
        if let Ok(raw) = fs::read_to_string(&state_file) {
            if let Ok(parsed) = serde_json::from_str::<CompState>(&raw) {
                loaded = parsed;
            }
        }

        let mut gh_sha = None;
        if github.is_ready() {
            if let Ok((200, Some((txt, sha)))) = github.get_file_text("competitive/state.json").await {
                if let Ok(parsed) = serde_json::from_str::<CompState>(&txt) {
                    loaded = parsed;
                    gh_sha = Some(sha);
                    tracing::info!(
                        "[CompetitiveStore] Hydrated from GitHub ({} charts, {} scores)",
                        loaded.charts.len(),
                        loaded.scores.len()
                    );
                }
            }
        }

        let store = Arc::new(Self {
            inner: Mutex::new(Inner {
                state: loaded,
                chart_cache: VecDeque::new(),
                rank_cache: None,
                user_comment_cd: HashMap::new(),
                user_chart_cd: HashMap::new(),
                user_report_cd: HashMap::new(),
                github_state_sha: gh_sha,
                github_dirty: false,
                pending_gh_charts: VecDeque::new(),
                pending_gh_replays: VecDeque::new(),
            }),
            save_notify: tokio::sync::Notify::new(),
            github_notify: tokio::sync::Notify::new(),
            comp_dir,
            charts_dir,
            replays_dir,
            state_file,
            base_hashes: load_base_hashes(),
            github,
        });

        store.spawn_workers();
        store
    }

    fn spawn_workers(self: &Arc<Self>) {
        // Local debounced writer
        let s1 = self.clone();
        tokio::spawn(async move {
            loop {
                s1.save_notify.notified().await;
                tokio::time::sleep(Duration::from_millis(600)).await;
                let s_blk = s1.clone();
                let _ = tokio::task::spawn_blocking(move || s_blk.save_local_now()).await;
                s1.github_notify.notify_one();
            }
        });

        // GitHub debounced state writer
        let s2 = self.clone();
        tokio::spawn(async move {
            loop {
                s2.github_notify.notified().await;
                if !s2.github.is_ready() {
                    continue;
                }
                tokio::time::sleep(Duration::from_secs(3)).await;
                s2.sync_state_to_github().await;
            }
        });

        // Boot catch-up + retry sweep every 60s
        if self.github.is_ready() {
            let s3 = self.clone();
            tokio::spawn(async move {
                s3.queue_boot_catchup();
                tokio::time::sleep(Duration::from_millis(1500)).await;
                let mut tick = tokio::time::interval(Duration::from_secs(60));
                loop {
                    tick.tick().await;
                    s3.run_github_retry_sweep().await;
                }
            });
        }
    }

    fn queue_boot_catchup(&self) {
        let mut g = self.inner.lock();
        let chart_keys: Vec<String> = g
            .state
            .charts
            .iter()
            .filter(|(_, rec)| rec.get("githubSynced").and_then(Value::as_bool) != Some(true))
            .map(|(h, _)| h.clone())
            .collect();
        for h in chart_keys {
            if self.charts_dir.join(format!("{}.json", h)).exists() {
                add_pending_bounded(&mut g.pending_gh_charts, &h);
            }
        }
        let replay_ids: Vec<String> = g
            .state
            .scores
            .iter()
            .filter(|s| {
                s.get("hasReplay").and_then(Value::as_bool) == Some(true)
                    && s.get("githubReplaySynced").and_then(Value::as_bool) != Some(true)
            })
            .filter_map(|s| s.get("id").and_then(Value::as_str).map(String::from))
            .collect();
        for id in replay_ids {
            let clean = clean_score_id(&id);
            if !clean.is_empty() && self.replays_dir.join(format!("{}.json.gz", clean)).exists() {
                add_pending_bounded(&mut g.pending_gh_replays, &clean);
            }
        }
    }

    async fn run_github_retry_sweep(&self) {
        if !self.github.is_ready() {
            return;
        }
        let (chart_batch, replay_batch, state_dirty) = {
            let g = self.inner.lock();
            (
                g.pending_gh_charts
                    .iter()
                    .take(GITHUB_RETRY_BATCH)
                    .cloned()
                    .collect::<Vec<_>>(),
                g.pending_gh_replays
                    .iter()
                    .take(GITHUB_RETRY_BATCH)
                    .cloned()
                    .collect::<Vec<_>>(),
                g.github_dirty,
            )
        };
        let mut changed = false;

        for h in chart_batch {
            let path = self.charts_dir.join(format!("{}.json", h));
            let Ok(txt) = fs::read_to_string(&path) else {
                self.inner.lock().pending_gh_charts.retain(|x| x != &h);
                continue;
            };
            let ok = self
                .github
                .put_file_with_retry(
                    &format!("charts/{}.json", h),
                    txt.as_bytes(),
                    &format!("chore(charts): add canonical chart {}", &h[..12.min(h.len())]),
                    true,
                    None,
                    4,
                )
                .await
                .map(|(ok, _, _)| ok)
                .unwrap_or(false);
            if ok {
                let mut g = self.inner.lock();
                if let Some(rec) = g.state.charts.get_mut(&h) {
                    if let Some(obj) = rec.as_object_mut() {
                        obj.insert("githubSynced".into(), json!(true));
                    }
                }
                g.pending_gh_charts.retain(|x| x != &h);
                changed = true;
            }
        }

        for id in replay_batch {
            let path = self.replays_dir.join(format!("{}.json.gz", id));
            let Ok(gz) = fs::read(&path) else {
                self.inner.lock().pending_gh_replays.retain(|x| x != &id);
                continue;
            };
            let ok = self
                .github
                .put_file_with_retry(
                    &format!("competitive/replays/{}.json.gz", id),
                    &gz,
                    &format!("chore(replays): add {}", &id[..8.min(id.len())]),
                    true,
                    None,
                    4,
                )
                .await
                .map(|(ok, _, _)| ok)
                .unwrap_or(false);
            if ok {
                let mut g = self.inner.lock();
                for s in &mut g.state.scores {
                    if s.get("id").and_then(Value::as_str) == Some(id.as_str()) {
                        if let Some(obj) = s.as_object_mut() {
                            obj.insert("githubReplaySynced".into(), json!(true));
                        }
                    }
                }
                g.pending_gh_replays.retain(|x| x != &id);
                changed = true;
            }
        }

        if changed || state_dirty {
            self.sync_state_to_github().await;
            if changed {
                let s = self.clone();
                let _ = s.save_local_now();
            }
        }
    }

    pub fn save_local_now(&self) {
        let _ = fs::create_dir_all(&self.comp_dir);
        let payload = {
            let g = self.inner.lock();
            serde_json::to_string(&g.state).unwrap_or_else(|_| "{}".into())
        };
        let tmp = self.state_file.with_extension("json.tmp");
        if fs::write(&tmp, payload).is_ok() {
            let _ = fs::rename(&tmp, &self.state_file);
        }
    }

    pub async fn sync_state_to_github(&self) -> bool {
        if !self.github.is_ready() {
            return false;
        }
        let (buf, sha) = {
            let mut g = self.inner.lock();
            g.github_dirty = false;
            (
                serde_json::to_vec(&g.state).unwrap_or_default(),
                g.github_state_sha.clone(),
            )
        };
        match self
            .github
            .put_file_with_retry(
                "competitive/state.json",
                &buf,
                "chore(competitive): backup state",
                false,
                sha,
                6,
            )
            .await
        {
            Ok((true, new_sha, _)) => {
                if let Some(s) = new_sha {
                    self.inner.lock().github_state_sha = Some(s);
                }
                true
            }
            _ => {
                self.inner.lock().github_dirty = true;
                false
            }
        }
    }

    fn schedule_save(&self) {
        self.inner.lock().github_dirty = true;
        self.save_notify.notify_one();
    }

    fn clone(&self) -> CompStateLite {
        CompStateLite {
            state_file: self.state_file.clone(),
            comp_dir: self.comp_dir.clone(),
            payload: serde_json::to_string(&self.inner.lock().state).unwrap_or_else(|_| "{}".into()),
        }
    }

    fn set_chart_cache(g: &mut Inner, hash: &str, canonical_json: &str) {
        if hash.is_empty() || canonical_json.is_empty() {
            return;
        }
        g.chart_cache.retain(|(h, _)| h != hash);
        g.chart_cache
            .push_back((hash.to_string(), canonical_json.to_string()));
        while g.chart_cache.len() > MAX_CHART_CACHE {
            g.chart_cache.pop_front();
        }
    }

    fn get_chart_cache(g: &mut Inner, hash: &str) -> Option<String> {
        let pos = g.chart_cache.iter().position(|(h, _)| h == hash)?;
        let item = g.chart_cache.remove(pos)?;
        let val = item.1.clone();
        g.chart_cache.push_back(item);
        Some(val)
    }

    pub fn is_chart_ranked_val(&self, chart_rec: Option<&Value>, mod_url: &str) -> bool {
        let Some(rec) = chart_rec else {
            return is_valid_mirror_url(mod_url);
        };
        if rec.get("adminUnranked").and_then(Value::as_bool) == Some(true) {
            return false;
        }
        if rec.get("adminRanked").and_then(Value::as_bool) == Some(true) {
            return true;
        }
        if let Some(h) = rec.get("chartHash").and_then(Value::as_str) {
            if self.base_hashes.contains(&normalize_sha256(h)) {
                return true;
            }
        }
        if let Some(v) = rec
            .get("fairness")
            .and_then(|f| f.get("verdict"))
            .and_then(Value::as_str)
        {
            if v == "unfair_spam" || v == "farm_trivial" {
                return false;
            }
        }
        let mirror = rec
            .get("mirrorUrl")
            .and_then(Value::as_str)
            .unwrap_or("");
        is_valid_mirror_url(mirror)
    }

    pub fn is_base_hash(&self, hash: &str) -> bool {
        self.base_hashes.contains(&normalize_sha256(hash))
    }

    pub fn sanitize_public_chart(chart: &Value) -> Value {
        json!({
            "chartHash": chart.get("chartHash").and_then(Value::as_str).unwrap_or(""),
            "song": chart.get("song").and_then(Value::as_str).unwrap_or("Unknown"),
            "difficulty": chart.get("difficulty").and_then(Value::as_str).unwrap_or("Normal"),
            "keys": chart.get("keys").and_then(Value::as_i64).unwrap_or(4),
            "lengthMs": chart.get("lengthMs").and_then(Value::as_i64).unwrap_or(0),
            "mirrorUrl": chart.get("mirrorUrl").and_then(Value::as_str).unwrap_or(""),
            "audioHash": chart.get("audioHash").and_then(Value::as_str).unwrap_or(""),
            "createdAt": chart.get("createdAt").and_then(Value::as_i64).unwrap_or(0),
            "verified": chart.get("adminRanked").and_then(Value::as_bool) == Some(true),
            "fairness": chart.get("fairness").cloned().unwrap_or(Value::Null),
        })
    }

    pub fn get_chart(&self, hash: &str) -> Option<Value> {
        let h = normalize_sha256(hash);
        if h.is_empty() {
            return None;
        }
        self.inner.lock().state.charts.get(&h).cloned()
    }

    pub fn stats_counts(&self) -> (usize, usize) {
        let g = self.inner.lock();
        (g.state.charts.len(), g.state.scores.len())
    }

    pub fn all_mods_snapshot(&self) -> Vec<Value> {
        self.inner.lock().state.mods.values().cloned().collect()
    }

    pub fn all_reports_snapshot(&self) -> Vec<Value> {
        self.inner.lock().state.reports.iter().take(100).cloned().collect()
    }

    pub fn all_scores_snapshot(&self) -> Vec<Value> {
        self.inner.lock().state.scores.clone()
    }

    pub fn all_charts_snapshot(&self) -> Vec<Value> {
        self.inner.lock().state.charts.values().cloned().collect()
    }

    pub fn get_chart_by_id(&self, hash: &str) -> Option<Value> {
        self.inner.lock().state.charts.get(hash).cloned()
    }

    pub fn get_score_by_id(&self, id: &str) -> Option<Value> {
        self.inner
            .lock()
            .state
            .scores
            .iter()
            .find(|s| s.get("id").and_then(Value::as_str) == Some(id))
            .cloned()
    }

    pub fn get_report_by_id(&self, id: &str) -> Option<Value> {
        self.inner
            .lock()
            .state
            .reports
            .iter()
            .find(|r| r.get("id").and_then(Value::as_str) == Some(id))
            .cloned()
    }

    pub fn player_ranked_avg_accuracy(&self, player_lower: &str) -> f64 {
        let g = self.inner.lock();
        let mut sum = 0.0;
        let mut cnt = 0usize;
        for s in &g.state.scores {
            if s.get("playerLower").and_then(Value::as_str) == Some(player_lower)
                && s.get("ranked").and_then(Value::as_bool) == Some(true)
            {
                sum += s.get("accuracy").and_then(Value::as_f64).unwrap_or(0.0);
                cnt += 1;
            }
        }
        if cnt > 0 {
            js_round2(sum / cnt as f64)
        } else {
            0.0
        }
    }

    async fn save_canonical_chart(&self, hash: &str, canonical_json: &str) {
        let _ = fs::create_dir_all(&self.charts_dir);
        {
            let mut g = self.inner.lock();
            Self::set_chart_cache(&mut g, hash, canonical_json);
        }
        let _ = fs::write(self.charts_dir.join(format!("{}.json", hash)), canonical_json);
        if self.github.is_ready() {
            let ok = self
                .github
                .put_file_with_retry(
                    &format!("charts/{}.json", hash),
                    canonical_json.as_bytes(),
                    &format!("chore(charts): add canonical chart {}", &hash[..12.min(hash.len())]),
                    true,
                    None,
                    6,
                )
                .await
                .map(|(ok, _, _)| ok)
                .unwrap_or(false);
            let mut g = self.inner.lock();
            if ok {
                if let Some(rec) = g.state.charts.get_mut(hash) {
                    if let Some(obj) = rec.as_object_mut() {
                        obj.insert("githubSynced".into(), json!(true));
                    }
                }
                g.pending_gh_charts.retain(|x| x != hash);
            } else {
                add_pending_bounded(&mut g.pending_gh_charts, hash);
            }
        }
    }

    pub async fn get_canonical_chart(&self, chart_hash: &str) -> Option<CanonicalChart> {
        let h = normalize_sha256(chart_hash);
        if h.is_empty() {
            return None;
        }
        if let Some(cached) = {
            let mut g = self.inner.lock();
            Self::get_chart_cache(&mut g, &h)
        } {
            if let Ok(c) = serde_json::from_str::<CanonicalChart>(&cached) {
                return Some(c);
            }
        }
        let local_path = self.charts_dir.join(format!("{}.json", h));
        if let Ok(txt) = fs::read_to_string(&local_path) {
            if let Ok(c) = serde_json::from_str::<CanonicalChart>(&txt) {
                let mut g = self.inner.lock();
                Self::set_chart_cache(&mut g, &h, &txt);
                return Some(c);
            }
        }
        if self.github.is_ready() {
            if let Ok((200, Some((txt, _)))) = self.github.get_file_text(&format!("charts/{}.json", h)).await {
                if let Ok(c) = serde_json::from_str::<CanonicalChart>(&txt) {
                    let mut g = self.inner.lock();
                    Self::set_chart_cache(&mut g, &h, &txt);
                    drop(g);
                    let _ = fs::write(&local_path, &txt);
                    return Some(c);
                }
            }
        }
        None
    }

    async fn save_replay_gz(&self, score_id: &str, replay_obj: &Value) -> bool {
        let _ = fs::create_dir_all(&self.replays_dir);
        let raw = serde_json::to_vec(replay_obj).unwrap_or_default();
        let mut enc = GzEncoder::new(Vec::new(), Compression::default());
        if enc.write_all(&raw).is_err() {
            return false;
        }
        let Ok(gz) = enc.finish() else {
            return false;
        };
        let _ = fs::write(self.replays_dir.join(format!("{}.json.gz", score_id)), &gz);
        if self.github.is_ready() {
            let ok = self
                .github
                .put_file_with_retry(
                    &format!("competitive/replays/{}.json.gz", score_id),
                    &gz,
                    &format!("chore(replays): add {}", &score_id[..8.min(score_id.len())]),
                    true,
                    None,
                    6,
                )
                .await
                .map(|(ok, _, _)| ok)
                .unwrap_or(false);
            let mut g = self.inner.lock();
            if ok {
                g.pending_gh_replays.retain(|x| x != score_id);
                return true;
            } else {
                add_pending_bounded(&mut g.pending_gh_replays, score_id);
                return false;
            }
        }
        false
    }

    pub async fn load_replay_json(&self, score_id: &str) -> Option<Value> {
        let clean_id = clean_score_id(score_id);
        if clean_id.is_empty() {
            return None;
        }
        let local_path = self.replays_dir.join(format!("{}.json.gz", clean_id));
        let gz_bytes = if let Ok(b) = fs::read(&local_path) {
            Some(b)
        } else if self.github.is_ready() {
            match self
                .github
                .get_file_bytes(&format!("competitive/replays/{}.json.gz", clean_id))
                .await
            {
                Ok((200, Some((b, _)))) => {
                    let _ = fs::write(&local_path, &b);
                    Some(b)
                }
                _ => None,
            }
        } else {
            None
        }?;

        let mut dec = GzDecoder::new(&gz_bytes[..]);
        let mut txt = String::new();
        dec.read_to_string(&mut txt).ok()?;
        serde_json::from_str::<Value>(&txt).ok()
    }

    fn compute_ranked_totals(scores: &[Value], since_ms: i64) -> Vec<RankRow> {
        let mut best: HashMap<String, &Value> = HashMap::new();
        for s in scores {
            if s.get("ranked").and_then(Value::as_bool) != Some(true) {
                continue;
            }
            let sub_at = s.get("submittedAt").and_then(Value::as_i64).unwrap_or(0);
            if since_ms > 0 && sub_at < since_ms {
                continue;
            }
            let pl = s.get("playerLower").and_then(Value::as_str).unwrap_or("");
            let ch = s.get("chartHash").and_then(Value::as_str).unwrap_or("");
            let key = format!("{}::{}", pl, ch);
            let pts = s.get("points").and_then(Value::as_f64).unwrap_or(0.0);
            let acc = s.get("accuracy").and_then(Value::as_f64).unwrap_or(0.0);
            let replace = match best.get(&key) {
                None => true,
                Some(prev) => {
                    let p_pts = prev.get("points").and_then(Value::as_f64).unwrap_or(0.0);
                    let p_acc = prev.get("accuracy").and_then(Value::as_f64).unwrap_or(0.0);
                    pts > p_pts || (pts == p_pts && acc > p_acc)
                }
            };
            if replace {
                best.insert(key, s);
            }
        }

        let mut totals: HashMap<String, (String, i64, usize, f64)> = HashMap::new();
        for s in best.values() {
            let pl = s.get("playerLower").and_then(Value::as_str).unwrap_or("").to_string();
            let p_name = s.get("player").and_then(Value::as_str).unwrap_or("").to_string();
            let pts = s.get("points").and_then(Value::as_f64).unwrap_or(0.0).floor() as i64;
            let acc = s.get("accuracy").and_then(Value::as_f64).unwrap_or(0.0);
            let rec = totals.entry(pl).or_insert((p_name, 0, 0, 0.0));
            rec.1 += pts.max(0);
            rec.2 += 1;
            rec.3 += acc;
        }

        let mut rows: Vec<RankRow> = totals
            .into_values()
            .map(|(player, points, plays, acc_sum)| RankRow {
                player,
                points,
                plays,
                avg_accuracy: if plays > 0 {
                    js_round2(acc_sum / plays as f64)
                } else {
                    0.0
                },
            })
            .collect();
        rows.sort_by(|a, b| {
            b.points.cmp(&a.points).then_with(|| {
                b.avg_accuracy
                    .partial_cmp(&a.avg_accuracy)
                    .unwrap_or(std::cmp::Ordering::Equal)
            })
        });
        rows
    }

    fn ensure_rank_cache(g: &mut Inner) -> &RankCache {
        let now = crate::util::now_ms();
        let valid = g
            .rank_cache
            .as_ref()
            .map(|rc| now - rc.at_ms < 5000)
            .unwrap_or(false);
        if !valid {
            let board = Self::compute_ranked_totals(&g.state.scores, 0);
            let mut by_lower = HashMap::with_capacity(board.len());
            for (i, r) in board.iter().enumerate() {
                by_lower.insert(
                    r.player.to_lowercase(),
                    (i + 1, r.points, r.avg_accuracy, r.plays),
                );
            }
            g.rank_cache = Some(RankCache {
                at_ms: now,
                board,
                by_lower,
            });
        }
        g.rank_cache.as_ref().unwrap()
    }

    pub fn get_player_public_rank(&self, player_lower: &str) -> (usize, i64, f64, usize) {
        let mut g = self.inner.lock();
        let rc = Self::ensure_rank_cache(&mut g);
        rc.by_lower
            .get(&player_lower.to_lowercase())
            .copied()
            .unwrap_or((0, 0, 0.0, 0))
    }

    fn get_player_rank_and_total(&self, player_lower: &str) -> (usize, i64) {
        let mut g = self.inner.lock();
        let rc = Self::ensure_rank_cache(&mut g);
        if let Some(&(rank, total, _, _)) = rc.by_lower.get(&player_lower.to_lowercase()) {
            (rank, total)
        } else {
            (rc.board.len() + 1, 0)
        }
    }

    pub async fn submit_score(&self, account: &Account, body: &Value) -> (u16, Value) {
        let user_lower = account.username_lower.clone();
        let now = crate::util::now_ms();
        let last_chart_up = *self.inner.lock().user_chart_cd.get(&user_lower).unwrap_or(&0);

        let mut canonical_obj: Option<CanonicalChart> = None;
        let mut canonical_str = String::new();
        let mut chart_hash = normalize_sha256(
            body.get("chart_hash")
                .or_else(|| body.get("chartHash"))
                .and_then(Value::as_str)
                .unwrap_or(""),
        );

        let raw_chart = body
            .get("canonical_chart")
            .or_else(|| body.get("chart"))
            .filter(|v| v.is_object());
        if let Some(rc) = raw_chart {
            if now - last_chart_up < CHART_UPLOAD_COOLDOWN_MS {
                return (
                    429,
                    json!({ "ok": false, "error": "Submitting too fast, wait a few seconds." }),
                );
            }
            let k_ov = body.get("keys").and_then(Value::as_i64).unwrap_or(0);
            let l_ov = body
                .get("length_ms")
                .or_else(|| body.get("lengthMs"))
                .and_then(Value::as_i64)
                .unwrap_or(0);
            match canonicalize_chart(rc, k_ov, l_ov) {
                Ok((c_str, c_obj)) => {
                    let computed = compute_chart_hash(&c_str);
                    if !chart_hash.is_empty() && chart_hash != computed {
                        return (
                            400,
                            json!({ "ok": false, "error": "chart_hash does not match canonical chart." }),
                        );
                    }
                    chart_hash = computed;
                    canonical_str = c_str;
                    canonical_obj = Some(c_obj);
                }
                Err(e) => {
                    return (400, json!({ "ok": false, "error": e }));
                }
            }
        } else if !chart_hash.is_empty() {
            canonical_obj = self.get_canonical_chart(&chart_hash).await;
        }

        let Some(c_obj) = canonical_obj else {
            return (
                400,
                json!({ "ok": false, "error": "Missing chart JSON or unknown chart_hash." }),
            );
        };

        let sim = resimulate_replay(&c_obj, body);
        if !sim.ok {
            let mut joined = sim.reasons.clone();
            joined.extend(sim.flags.clone());
            return (
                400,
                json!({
                    "ok": false,
                    "verdict": sim.verdict,
                    "error": format!("Replay rejected by anti-cheat: {}", joined.join(", ")),
                    "reasons": sim.reasons,
                    "flags": sim.flags,
                }),
            );
        }
        let mut sim_stats = sim.simulated.unwrap();

        {
            let mut g = self.inner.lock();
            prune_cd_map(&mut g.user_chart_cd, CHART_UPLOAD_COOLDOWN_MS * 4, now);
            g.user_chart_cd.insert(user_lower.clone(), now);
        }

        let clean_mirror = sanitize_mirror_url(
            body.get("mod_url")
                .or_else(|| body.get("modUrl"))
                .or_else(|| body.get("modURL"))
                .and_then(Value::as_str)
                .unwrap_or(""),
        );
        let audio_hash = normalize_sha256(
            body.get("audio_hash")
                .or_else(|| body.get("audioHash"))
                .and_then(Value::as_str)
                .unwrap_or(""),
        );
        let is_base_chart = self.base_hashes.contains(&chart_hash);
        let play_side = if body.get("opponent_mode").and_then(Value::as_bool) == Some(true) {
            0
        } else {
            1
        };
        let play_fairness = evaluate_chart_fairness(&c_obj, is_base_chart, Some(play_side));

        let mut need_save_chart = false;
        {
            let mut g = self.inner.lock();
            let existing = g.state.charts.get(&chart_hash).cloned();
            let has_mirror_or_base = is_base_chart
                || is_valid_mirror_url(&clean_mirror)
                || existing
                    .as_ref()
                    .map(|ec| {
                        ec.get("adminRanked").and_then(Value::as_bool) == Some(true)
                            || is_valid_mirror_url(
                                ec.get("mirrorUrl").and_then(Value::as_str).unwrap_or(""),
                            )
                    })
                    .unwrap_or(false);
            if !has_mirror_or_base {
                return (
                    400,
                    json!({ "ok": false, "error": "Mod link required to submit scores." }),
                );
            }
            if existing.is_none() {
                if g.state.charts.len() >= MAX_STORED_CHARTS {
                    return (
                        429,
                        json!({ "ok": false, "error": "Chart catalog limit reached." }),
                    );
                }
                let cf = evaluate_chart_fairness(&c_obj, is_base_chart, None);
                g.state.charts.insert(
                    chart_hash.clone(),
                    json!({
                        "chartHash": chart_hash,
                        "song": sanitize_plain_text(body.get("song").and_then(Value::as_str).unwrap_or("Unknown"), 96),
                        "difficulty": sanitize_plain_text(body.get("difficulty").and_then(Value::as_str).unwrap_or("Normal"), 32),
                        "keys": c_obj.keys,
                        "lengthMs": c_obj.length_ms,
                        "mirrorUrl": clean_mirror,
                        "audioHash": audio_hash,
                        "uploadedBy": account.username,
                        "createdAt": now,
                        "adminRanked": false,
                        "adminUnranked": false,
                        "githubSynced": false,
                        "fairness": {
                            "verdict": cf.verdict,
                            "reasons": cf.reasons,
                            "fpMultiplier": cf.fp_multiplier,
                            "metrics": cf.metrics,
                        }
                    }),
                );
                need_save_chart = !canonical_str.is_empty();
            } else if let Some(rec) = g.state.charts.get_mut(&chart_hash) {
                if let Some(obj) = rec.as_object_mut() {
                    if obj.get("mirrorUrl").and_then(Value::as_str).unwrap_or("").is_empty()
                        && is_valid_mirror_url(&clean_mirror)
                    {
                        obj.insert("mirrorUrl".into(), json!(clean_mirror));
                    }
                    if obj.get("audioHash").and_then(Value::as_str).unwrap_or("").is_empty()
                        && !audio_hash.is_empty()
                    {
                        obj.insert("audioHash".into(), json!(audio_hash));
                    }
                    if !obj.contains_key("fairness") {
                        let cf = evaluate_chart_fairness(&c_obj, is_base_chart, None);
                        obj.insert(
                            "fairness".into(),
                            json!({
                                "verdict": cf.verdict,
                                "reasons": cf.reasons,
                                "fpMultiplier": cf.fp_multiplier,
                                "metrics": cf.metrics,
                            }),
                        );
                    }
                }
            }
        }
        if need_save_chart {
            self.save_canonical_chart(&chart_hash, &canonical_str).await;
        }

        let chart_rec = self.get_chart(&chart_hash).unwrap();
        let admin_override_ranked = chart_rec.get("adminRanked").and_then(Value::as_bool) == Some(true);
        let fairness_blocked = !play_fairness.ok && !admin_override_ranked;
        let base_chart_keys = if c_obj.keys > 0 { c_obj.keys } else { 4 };
        let is_down_port = sim_stats.effective_keys < base_chart_keys;
        let keys_in_ranked_range = (4..=9).contains(&sim_stats.effective_keys);
        let ranked = if fairness_blocked || !keys_in_ranked_range || is_down_port {
            false
        } else {
            self.is_chart_ranked_val(Some(&chart_rec), &clean_mirror)
        };
        let before = self.get_player_rank_and_total(&user_lower);

        let score_id = Uuid::new_v4().to_string();
        let eff_fp_mul = if admin_override_ranked {
            1.0
        } else if play_fairness.ok {
            play_fairness.fp_multiplier
        } else {
            0.0
        };
        let raw_points = sim_stats.points;
        let adjusted_points = if fairness_blocked || is_down_port {
            0
        } else if eff_fp_mul < 1.0 {
            (raw_points as f64 * eff_fp_mul).floor() as i64
        } else {
            raw_points
        };
        sim_stats.points = adjusted_points;

        let clean_skin = sanitize_plain_text(body.get("skin").and_then(Value::as_str).unwrap_or(""), 64);
        let clean_skin_url = sanitize_mirror_url(
            body.get("skin_mod_url")
                .or_else(|| body.get("skinModUrl"))
                .and_then(Value::as_str)
                .unwrap_or(""),
        );
        let clean_bv = sanitize_plain_text(
            body.get("build_version")
                .or_else(|| body.get("buildVersion"))
                .and_then(Value::as_str)
                .unwrap_or(""),
            24,
        );
        let clean_bc: String = sanitize_plain_text(
            body.get("build_commit")
                .or_else(|| body.get("buildCommit"))
                .and_then(Value::as_str)
                .unwrap_or(""),
            16,
        )
        .chars()
        .filter(|c| c.is_ascii_hexdigit())
        .map(|c| c.to_ascii_lowercase())
        .collect();
        let clean_bh: String = sanitize_plain_text(
            body.get("build_hash")
                .or_else(|| body.get("buildHash"))
                .and_then(Value::as_str)
                .unwrap_or(""),
            64,
        )
        .chars()
        .filter(|c| c.is_ascii_hexdigit())
        .map(|c| c.to_ascii_lowercase())
        .collect();
        let clean_bp = sanitize_plain_text(
            body.get("build_platform")
                .or_else(|| body.get("buildPlatform"))
                .and_then(Value::as_str)
                .unwrap_or(""),
            24,
        );
        let pk_str = sanitize_plain_text(
            body.get("portkeys")
                .or_else(|| body.get("gameplay_modifiers").and_then(|m| m.get("portkeys")))
                .and_then(Value::as_str)
                .unwrap_or("Off"),
            16,
        );
        let final_mod_url = if !clean_mirror.is_empty() {
            clean_mirror
        } else {
            chart_rec
                .get("mirrorUrl")
                .and_then(Value::as_str)
                .unwrap_or("")
                .to_string()
        };

        let entry = json!({
            "id": score_id,
            "chartHash": chart_hash,
            "song": chart_rec.get("song").and_then(Value::as_str).unwrap_or("Unknown"),
            "difficulty": chart_rec.get("difficulty").and_then(Value::as_str).unwrap_or("Normal"),
            "player": account.username,
            "playerLower": user_lower,
            "score": sim_stats.score,
            "accuracy": sim_stats.accuracy,
            "misses": sim_stats.misses,
            "sicks": sim_stats.sicks,
            "goods": sim_stats.goods,
            "bads": sim_stats.bads,
            "shits": sim_stats.shits,
            "maxCombo": sim_stats.max_combo,
            "points": adjusted_points,
            "rawPoints": raw_points,
            "ranked": ranked,
            "playbackRate": sim_stats.playback_rate,
            "keys": sim_stats.effective_keys,
            "portkeys": pk_str,
            "opponentMode": body.get("opponent_mode").and_then(Value::as_bool) == Some(true),
            "skin": clean_skin,
            "skinModUrl": clean_skin_url,
            "buildVersion": clean_bv,
            "buildCommit": clean_bc,
            "buildHash": clean_bh,
            "buildPlatform": clean_bp,
            "modUrl": final_mod_url,
            "audioHash": audio_hash,
            "verdict": sim.verdict,
            "flags": sim.flags,
            "fairnessVerdict": play_fairness.verdict,
            "fairnessReasons": play_fairness.reasons,
            "fpMultiplier": eff_fp_mul,
            "hasReplay": true,
            "submittedAt": now,
        });

        {
            let mut g = self.inner.lock();
            g.state.scores.push(entry);
            g.rank_cache = None;
        }

        let mut replay_payload = body.clone();
        if let Some(obj) = replay_payload.as_object_mut() {
            obj.remove("canonical_chart");
            obj.remove("chart");
            obj.insert("skin".into(), json!(clean_skin));
            obj.insert("skin_mod_url".into(), json!(clean_skin_url));
            obj.insert("build_version".into(), json!(clean_bv));
            obj.insert("build_commit".into(), json!(clean_bc));
            obj.insert("build_hash".into(), json!(clean_bh));
            obj.insert("build_platform".into(), json!(clean_bp));
            obj.insert("chart_hash".into(), json!(chart_hash));
            obj.insert("player".into(), json!(account.username));
            let mut vs = serde_json::to_value(&sim_stats).unwrap_or(json!({}));
            if let Some(vo) = vs.as_object_mut() {
                vo.insert("rawPoints".into(), json!(raw_points));
            }
            obj.insert("verified_stats".into(), vs);
            obj.insert("verdict".into(), json!(sim.verdict));
            obj.insert("ranked".into(), json!(ranked));
        }

        let synced = self.save_replay_gz(&score_id, &replay_payload).await;
        if synced {
            let mut g = self.inner.lock();
            if let Some(last) = g
                .state
                .scores
                .iter_mut()
                .rev()
                .find(|s| s.get("id").and_then(Value::as_str) == Some(score_id.as_str()))
            {
                if let Some(obj) = last.as_object_mut() {
                    obj.insert("githubReplaySynced".into(), json!(true));
                }
            }
        }
        self.schedule_save();

        let after = self.get_player_rank_and_total(&user_lower);
        let gained_points = if ranked {
            (after.1 - before.1).max(0)
        } else {
            0
        };
        let climbed_ranks = if ranked {
            before.0.saturating_sub(after.0)
        } else {
            0
        };

        let mut stats_json = serde_json::to_value(&sim_stats).unwrap_or(json!({}));
        if let Some(so) = stats_json.as_object_mut() {
            so.insert("rawPoints".into(), json!(raw_points));
        }

        (
            200,
            json!({
                "ok": true,
                "scoreId": score_id,
                "chartHash": chart_hash,
                "ranked": ranked,
                "points": adjusted_points,
                "rawPoints": raw_points,
                "fairnessVerdict": play_fairness.verdict,
                "fairnessReasons": play_fairness.reasons,
                "fpMultiplier": eff_fp_mul,
                "gainedPoints": gained_points,
                "totalPoints": after.1,
                "climbedRanks": climbed_ranks,
                "verdict": sim.verdict,
                "flags": sim.flags,
                "stats": stats_json,
            }),
        )
    }

    pub fn get_leaderboard(
        &self,
        chart_hash: &str,
        page: usize,
        keys_filter: i64,
        period: &str,
        side: &str,
        sort: &str,
    ) -> Value {
        let h = normalize_sha256(chart_hash);
        if h.is_empty() {
            return json!({ "ok": false, "error": "Invalid chartHash" });
        }
        let page_size = 20usize;
        let p = page.max(1);
        let p_mode = match period {
            "week" | "month" => period,
            _ => "all",
        };
        let s_mode = match side {
            "bf" | "dad" => side,
            _ => "all",
        };
        let sort_mode = match sort {
            "score" | "acc" | "recent" => sort,
            _ => "fp",
        };
        let now = crate::util::now_ms();
        let since_ms = match p_mode {
            "week" => now - 7 * 24 * 60 * 60 * 1000,
            "month" => now - 30 * 24 * 60 * 60 * 1000,
            _ => 0,
        };

        let g = self.inner.lock();
        let chart = g.state.charts.get(&h).cloned();
        let ranked = match chart.as_ref() {
            Some(c) => self.is_chart_ranked_val(Some(c), c.get("mirrorUrl").and_then(Value::as_str).unwrap_or("")),
            None => self.base_hashes.contains(&h),
        };
        let mut sorted: Vec<Value> = g
            .state
            .scores
            .iter()
            .filter(|s| {
                if s.get("chartHash").and_then(Value::as_str) != Some(h.as_str()) {
                    return false;
                }
                if keys_filter > 0 && s.get("keys").and_then(Value::as_i64).unwrap_or(0) != keys_filter {
                    return false;
                }
                if since_ms > 0 && s.get("submittedAt").and_then(Value::as_i64).unwrap_or(0) < since_ms {
                    return false;
                }
                match s_mode {
                    "dad" => s.get("opponentMode").and_then(Value::as_bool) == Some(true),
                    "bf" => s.get("opponentMode").and_then(Value::as_bool) != Some(true),
                    _ => true,
                }
            })
            .cloned()
            .collect();
        drop(g);

        sorted.sort_by(|a, b| cmp_scores(a, b, sort_mode));

        let mut seen = HashSet::new();
        let mut filtered = Vec::new();
        for s in sorted {
            if sort_mode != "recent" {
                let pk = s
                    .get("playerLower")
                    .or_else(|| s.get("player"))
                    .and_then(Value::as_str)
                    .unwrap_or("")
                    .trim()
                    .to_lowercase();
                if !pk.is_empty() && !seen.insert(pk) {
                    continue;
                }
            }
            filtered.push(s);
        }
        let total = filtered.len();
        let start = (p - 1) * page_size;
        let slice = if start < total {
            filtered[start..(start + page_size).min(total)].to_vec()
        } else {
            Vec::new()
        };

        json!({
            "ok": true,
            "chartHash": h,
            "period": p_mode,
            "side": s_mode,
            "sort": sort_mode,
            "ranked": ranked,
            "chart": chart.as_ref().map(Self::sanitize_public_chart).unwrap_or(Value::Null),
            "total": total,
            "page": p,
            "scores": slice,
        })
    }

    pub fn get_top_players(&self, page: usize, category: &str) -> Value {
        let page_size = 25usize;
        let p = page.max(1);
        let cat = match category {
            "week" | "month" => category,
            _ => "all",
        };
        let now = crate::util::now_ms();
        let since_ms = match cat {
            "week" => now - 7 * 24 * 60 * 60 * 1000,
            "month" => now - 30 * 24 * 60 * 60 * 1000,
            _ => 0,
        };
        let board = Self::compute_ranked_totals(&self.inner.lock().state.scores, since_ms);
        let total = board.len();
        let start = (p - 1) * page_size;
        let players: Vec<Value> = if start < total {
            board[start..(start + page_size).min(total)]
                .iter()
                .map(|r| {
                    json!({
                        "player": r.player,
                        "points": r.points,
                        "plays": r.plays,
                        "avgAccuracy": r.avg_accuracy,
                    })
                })
                .collect()
        } else {
            Vec::new()
        };
        json!({
            "ok": true,
            "category": cat,
            "total": total,
            "page": p,
            "players": players,
        })
    }

    pub fn get_comments(&self, target_type: &str, target_id: &str, page: usize) -> Value {
        let tt = if target_type == "score" { "score" } else { "chart" };
        let tid = sanitize_plain_text(target_id, 80);
        let p = page.max(1);
        let page_size = 30usize;
        let mut list: Vec<Value> = self
            .inner
            .lock()
            .state
            .comments
            .iter()
            .filter(|c| {
                c.get("targetType").and_then(Value::as_str) == Some(tt)
                    && c.get("targetId").and_then(Value::as_str) == Some(tid.as_str())
            })
            .cloned()
            .collect();
        list.sort_by(|a, b| {
            b.get("createdAt")
                .and_then(Value::as_i64)
                .unwrap_or(0)
                .cmp(&a.get("createdAt").and_then(Value::as_i64).unwrap_or(0))
        });
        let total = list.len();
        let start = (p - 1) * page_size;
        let slice = if start < total {
            list[start..(start + page_size).min(total)].to_vec()
        } else {
            Vec::new()
        };
        json!({ "ok": true, "total": total, "page": p, "comments": slice })
    }

    pub fn add_comment(
        &self,
        account: &Account,
        target_type: &str,
        target_id: &str,
        text: &str,
        at_ms: f64,
    ) -> (u16, Value) {
        let tt = match target_type {
            "score" => "score",
            "chart" => "chart",
            _ => return (400, json!({ "ok": false, "error": "Invalid comment target" })),
        };
        let tid = sanitize_plain_text(target_id, 80);
        let clean_text = sanitize_plain_text(text, COMMENT_MAX_LEN);
        if tid.is_empty() {
            return (400, json!({ "ok": false, "error": "Invalid comment target" }));
        }
        if clean_text.is_empty() {
            return (400, json!({ "ok": false, "error": "Comment cannot be empty" }));
        }
        let safe_at = if at_ms.is_finite() && at_ms >= 0.0 {
            (at_ms.round() as i64).min(3_600_000)
        } else {
            0
        };
        let now = crate::util::now_ms();
        let item = {
            let mut g = self.inner.lock();
            let prev = *g.user_comment_cd.get(&account.username_lower).unwrap_or(&0);
            if now - prev < COMMENT_COOLDOWN_MS {
                return (
                    429,
                    json!({ "ok": false, "error": "Please wait a few seconds before commenting again." }),
                );
            }
            prune_cd_map(&mut g.user_comment_cd, COMMENT_COOLDOWN_MS * 4, now);
            g.user_comment_cd.insert(account.username_lower.clone(), now);
            let item = json!({
                "id": Uuid::new_v4().to_string(),
                "targetType": tt,
                "targetId": tid,
                "author": account.username,
                "authorLower": account.username_lower,
                "text": clean_text,
                "at": safe_at,
                "createdAt": now,
            });
            g.state.comments.push(item.clone());
            item
        };
        self.schedule_save();
        (200, json!({ "ok": true, "comment": item }))
    }

    pub fn delete_comment(&self, account: &Account, is_admin: bool, comment_id: &str) -> (u16, Value) {
        let mut g = self.inner.lock();
        let Some(idx) = g
            .state
            .comments
            .iter()
            .position(|c| c.get("id").and_then(Value::as_str) == Some(comment_id))
        else {
            return (404, json!({ "ok": false, "error": "Comment not found" }));
        };
        let owner = g.state.comments[idx]
            .get("authorLower")
            .and_then(Value::as_str)
            .unwrap_or("");
        if !is_admin && owner != account.username_lower {
            return (403, json!({ "ok": false, "error": "Forbidden" }));
        }
        g.state.comments.remove(idx);
        drop(g);
        self.schedule_save();
        (200, json!({ "ok": true }))
    }

    pub fn add_report(
        &self,
        account: &Account,
        target_type: &str,
        target_id: &str,
        reason: &str,
    ) -> (u16, Value) {
        let tt = match target_type {
            "score" | "comment" => target_type,
            _ => return (400, json!({ "ok": false, "error": "Provide targetType, targetId, and a short reason." })),
        };
        let tid = sanitize_plain_text(target_id, 80);
        let clean_reason = sanitize_plain_text(reason, 300);
        if tid.is_empty() || clean_reason.chars().count() < 3 {
            return (400, json!({ "ok": false, "error": "Provide targetType, targetId, and a short reason." }));
        }
        let now = crate::util::now_ms();
        let rep = {
            let mut g = self.inner.lock();
            let prev = *g.user_report_cd.get(&account.username_lower).unwrap_or(&0);
            if now - prev < REPORT_COOLDOWN_MS {
                return (
                    429,
                    json!({ "ok": false, "error": "Please wait before submitting another report." }),
                );
            }
            let open_cnt = g
                .state
                .reports
                .iter()
                .filter(|r| {
                    r.get("status").and_then(Value::as_str) == Some("open")
                        && r.get("reporterLower").and_then(Value::as_str)
                            == Some(account.username_lower.as_str())
                })
                .count();
            if open_cnt >= MAX_OPEN_REPORTS_PER_USER {
                return (
                    429,
                    json!({ "ok": false, "error": "Too many open reports pending review." }),
                );
            }
            prune_cd_map(&mut g.user_report_cd, REPORT_COOLDOWN_MS * 4, now);
            g.user_report_cd.insert(account.username_lower.clone(), now);
            let rep = json!({
                "id": Uuid::new_v4().to_string(),
                "targetType": tt,
                "targetId": tid,
                "reporter": account.username,
                "reporterLower": account.username_lower,
                "reason": clean_reason,
                "status": "open",
                "createdAt": now,
                "resolvedBy": "",
                "resolvedAt": 0,
            });
            g.state.reports.insert(0, rep.clone());
            if g.state.reports.len() > 500 {
                let mut i = g.state.reports.len();
                while i > 0 && g.state.reports.len() > 500 {
                    i -= 1;
                    if g.state.reports[i].get("status").and_then(Value::as_str) != Some("open") {
                        g.state.reports.remove(i);
                    }
                }
                g.state.reports.truncate(500);
            }
            rep
        };
        self.schedule_save();
        (200, json!({ "ok": true, "report": rep }))
    }

    pub fn set_chart_rank_admin(&self, chart_hash: &str, mode: &str) -> (u16, Value) {
        let h = normalize_sha256(chart_hash);
        if h.is_empty() {
            return (404, json!({ "ok": false, "error": "Chart not found" }));
        }
        let now_ranked;
        {
            let mut g = self.inner.lock();
            let Some(c) = g.state.charts.get_mut(&h) else {
                return (404, json!({ "ok": false, "error": "Chart not found" }));
            };
            if let Some(obj) = c.as_object_mut() {
                match mode {
                    "ranked" => {
                        obj.insert("adminRanked".into(), json!(true));
                        obj.insert("adminUnranked".into(), json!(false));
                    }
                    "unranked" => {
                        obj.insert("adminRanked".into(), json!(false));
                        obj.insert("adminUnranked".into(), json!(true));
                    }
                    _ => {
                        obj.insert("adminRanked".into(), json!(false));
                        obj.insert("adminUnranked".into(), json!(false));
                    }
                }
            }
            let c_snap = c.clone();
            now_ranked = self.is_chart_ranked_val(
                Some(&c_snap),
                c_snap.get("mirrorUrl").and_then(Value::as_str).unwrap_or(""),
            );
            for s in &mut g.state.scores {
                if s.get("chartHash").and_then(Value::as_str) == Some(h.as_str()) {
                    if let Some(obj) = s.as_object_mut() {
                        obj.insert("ranked".into(), json!(now_ranked));
                    }
                }
            }
            g.rank_cache = None;
        }
        self.schedule_save();
        (200, json!({ "ok": true, "chartHash": h, "ranked": now_ranked }))
    }

    pub fn update_score_admin(&self, score_id: &str, patch: &Value) -> (u16, Value) {
        let id = score_id.trim();
        let Some(pobj) = patch.as_object() else {
            return (400, json!({ "ok": false, "error": "Invalid patch" }));
        };
        let mut g = self.inner.lock();
        let Some(entry) = g
            .state
            .scores
            .iter_mut()
            .find(|s| s.get("id").and_then(Value::as_str) == Some(id))
        else {
            return (404, json!({ "ok": false, "error": "Score not found" }));
        };
        let Some(obj) = entry.as_object_mut() else {
            return (400, json!({ "ok": false, "error": "Invalid score record" }));
        };
        let mut changed = false;
        let parse_num = |v: &Value| -> Option<f64> {
            match v {
                Value::Number(n) => n.as_f64().filter(|f| f.is_finite()),
                Value::String(s) if !s.trim().is_empty() => s.trim().parse().ok().filter(|f: &f64| f.is_finite()),
                _ => None,
            }
        };
        if let Some(v) = pobj.get("points").filter(|v| !v.is_null() && v.as_str() != Some("")) {
            let Some(n) = parse_num(v) else {
                return (400, json!({ "ok": false, "error": "Invalid points value" }));
            };
            obj.insert("points".into(), json!(js_round2(n.clamp(0.0, 1_000_000.0))));
            changed = true;
        }
        if let Some(v) = pobj.get("score").filter(|v| !v.is_null() && v.as_str() != Some("")) {
            let Some(n) = parse_num(v) else {
                return (400, json!({ "ok": false, "error": "Invalid score value" }));
            };
            obj.insert("score".into(), json!(n.clamp(0.0, 100_000_000.0).round() as i64));
            changed = true;
        }
        if let Some(v) = pobj.get("accuracy").filter(|v| !v.is_null() && v.as_str() != Some("")) {
            let Some(n) = parse_num(v) else {
                return (400, json!({ "ok": false, "error": "Invalid accuracy value" }));
            };
            obj.insert("accuracy".into(), json!(js_round2(n.clamp(0.0, 100.0))));
            changed = true;
        }
        if let Some(v) = pobj.get("misses").filter(|v| !v.is_null() && v.as_str() != Some("")) {
            let Some(n) = parse_num(v) else {
                return (400, json!({ "ok": false, "error": "Invalid misses value" }));
            };
            obj.insert("misses".into(), json!(n.clamp(0.0, 100_000.0).round() as i64));
            changed = true;
        }
        if let Some(rk) = pobj.get("ranked").and_then(Value::as_bool) {
            obj.insert("ranked".into(), json!(rk));
            changed = true;
        }
        if !changed {
            return (400, json!({ "ok": false, "error": "No valid fields to update" }));
        }
        obj.insert("editedAt".into(), json!(crate::util::now_ms()));
        let out = Value::Object(obj.clone());
        g.rank_cache = None;
        drop(g);
        self.schedule_save();
        (200, json!({ "ok": true, "score": out }))
    }

    pub fn delete_score_admin(&self, score_id: &str) -> (u16, Value) {
        let mut g = self.inner.lock();
        let Some(idx) = g
            .state
            .scores
            .iter()
            .position(|s| s.get("id").and_then(Value::as_str) == Some(score_id))
        else {
            return (404, json!({ "ok": false, "error": "Score not found" }));
        };
        g.state.scores.remove(idx);
        g.rank_cache = None;
        drop(g);
        let _ = fs::remove_file(self.replays_dir.join(format!("{}.json.gz", clean_score_id(score_id))));
        self.schedule_save();
        (200, json!({ "ok": true }))
    }

    pub fn resolve_report_admin(&self, actor: &str, report_id: &str, status: &str) -> (u16, Value) {
        let mut g = self.inner.lock();
        let Some(rep) = g
            .state
            .reports
            .iter_mut()
            .find(|r| r.get("id").and_then(Value::as_str) == Some(report_id))
        else {
            return (404, json!({ "ok": false, "error": "Report not found" }));
        };
        let next = if status == "dismissed" {
            "dismissed"
        } else {
            "resolved"
        };
        if let Some(obj) = rep.as_object_mut() {
            obj.insert("status".into(), json!(next));
            obj.insert("resolvedBy".into(), json!(actor));
            obj.insert("resolvedAt".into(), json!(crate::util::now_ms()));
        }
        let out = rep.clone();
        drop(g);
        self.schedule_save();
        (200, json!({ "ok": true, "report": out }))
    }

    pub fn delete_report_admin(&self, report_id: &str) -> (u16, Value) {
        let mut g = self.inner.lock();
        let Some(idx) = g
            .state
            .reports
            .iter()
            .position(|r| r.get("id").and_then(Value::as_str) == Some(report_id))
        else {
            return (404, json!({ "ok": false, "error": "Report not found" }));
        };
        let removed = g.state.reports.remove(idx);
        drop(g);
        self.schedule_save();
        (200, json!({ "ok": true, "report": removed }))
    }

    fn normalize_mod_hash_list(&self, raw: Option<&Value>) -> Vec<String> {
        let Some(arr) = raw.and_then(Value::as_array) else {
            return Vec::new();
        };
        let mut seen = HashSet::new();
        for item in arr {
            if seen.len() >= MAX_HASHES_PER_MOD {
                break;
            }
            if let Some(s) = item.as_str() {
                let h = normalize_sha256(s);
                if !h.is_empty() && !self.base_hashes.contains(&h) {
                    seen.insert(h);
                }
            }
        }
        let mut out: Vec<String> = seen.into_iter().collect();
        out.sort();
        out
    }

    fn normalize_mod_groups(&self, raw: Option<&Value>) -> Vec<Vec<String>> {
        let Some(arr) = raw.and_then(Value::as_array) else {
            return Vec::new();
        };
        let mut out = Vec::new();
        let mut seen_keys = HashSet::new();
        for grp in arr {
            if out.len() >= MAX_GROUPS_PER_MOD {
                break;
            }
            let norm = self.normalize_mod_hash_list(Some(grp));
            if norm.is_empty() {
                continue;
            }
            let key = norm.join(",");
            if seen_keys.insert(key) {
                out.push(norm);
            }
        }
        out
    }

    pub fn index_mod_charts(&self, body: &Value) -> (u16, Value) {
        let clean_url = sanitize_mirror_url(
            body.get("modUrl")
                .or_else(|| body.get("mod_url"))
                .and_then(Value::as_str)
                .unwrap_or(""),
        );
        if !is_valid_mirror_url(&clean_url) {
            return (
                400,
                json!({ "ok": false, "error": "Valid GameBanana or Google Drive URL required." }),
            );
        }
        let hashes = self.normalize_mod_hash_list(body.get("chartHashes").or_else(|| body.get("hashes")));
        let groups = self.normalize_mod_groups(body.get("modGroups"));
        if hashes.is_empty() && groups.is_empty() {
            return (
                400,
                json!({ "ok": false, "error": "No valid chart hashes provided." }),
            );
        }
        let (count, group_count) = {
            let mut g = self.inner.lock();
            if !g.state.mods.contains_key(&clean_url) && g.state.mods.len() >= MAX_INDEXED_MODS {
                return (429, json!({ "ok": false, "error": "Mod index limit reached." }));
            }
            let existing = g.state.mods.get(&clean_url).cloned();
            let mut merged: HashSet<String> = existing
                .as_ref()
                .and_then(|e| e.get("hashes"))
                .and_then(Value::as_array)
                .map(|arr| {
                    arr.iter()
                        .filter_map(Value::as_str)
                        .map(String::from)
                        .collect()
                })
                .unwrap_or_default();
            for h in hashes {
                if merged.len() >= MAX_HASHES_PER_MOD {
                    break;
                }
                merged.insert(h);
            }
            for grp in &groups {
                for h in grp {
                    if merged.len() >= MAX_HASHES_PER_MOD {
                        break;
                    }
                    merged.insert(h.clone());
                }
            }
            let mut merged_list: Vec<String> = merged.into_iter().collect();
            merged_list.sort();

            let mut merged_groups: Vec<Vec<String>> = Vec::new();
            let mut seen_gk = HashSet::new();
            let prev_groups: Vec<Value> = existing
                .as_ref()
                .and_then(|e| e.get("groups"))
                .and_then(Value::as_array)
                .cloned()
                .unwrap_or_default();
            for gv in prev_groups.iter() {
                if merged_groups.len() >= MAX_GROUPS_PER_MOD {
                    break;
                }
                let norm = self.normalize_mod_hash_list(Some(gv));
                if !norm.is_empty() && seen_gk.insert(norm.join(",")) {
                    merged_groups.push(norm);
                }
            }
            for norm in groups {
                if merged_groups.len() >= MAX_GROUPS_PER_MOD {
                    break;
                }
                if seen_gk.insert(norm.join(",")) {
                    merged_groups.push(norm);
                }
            }

            let count = merged_list.len();
            let gcount = merged_groups.len();
            let mut rec = json!({
                "mirrorUrl": clean_url,
                "hashes": merged_list,
                "updatedAt": crate::util::now_ms(),
            });
            if !merged_groups.is_empty() {
                rec["groups"] = json!(merged_groups);
            }
            g.state.mods.insert(clean_url.clone(), rec);
            (count, gcount)
        };
        self.schedule_save();
        (
            200,
            json!({ "ok": true, "mirrorUrl": clean_url, "count": count, "groups": group_count }),
        )
    }

    pub fn match_mod_by_hashes(&self, body: &Value) -> Value {
        let local_hashes = self.normalize_mod_hash_list(body.get("chartHashes").or_else(|| body.get("hashes")));
        if local_hashes.is_empty() {
            return json!({
                "ok": true, "matched": false, "mirrorUrl": "",
                "overlap": 0, "localTotal": 0, "modTotal": 0
            });
        }
        let local_set: HashSet<String> = local_hashes.into_iter().collect();
        let mut candidates: Vec<(String, HashSet<String>)> = Vec::new();
        {
            let g = self.inner.lock();
            for (url, rec) in &g.state.mods {
                if !is_valid_mirror_url(url) {
                    continue;
                }
                if let Some(arr) = rec.get("hashes").and_then(Value::as_array) {
                    let s: HashSet<String> = arr
                        .iter()
                        .filter_map(Value::as_str)
                        .filter(|h| !h.is_empty() && !self.base_hashes.contains(*h))
                        .map(String::from)
                        .collect();
                    if !s.is_empty() {
                        candidates.push((url.clone(), s));
                    }
                }
                if let Some(grps) = rec.get("groups").and_then(Value::as_array) {
                    for grp in grps {
                        if let Some(arr) = grp.as_array() {
                            let s: HashSet<String> = arr
                                .iter()
                                .filter_map(Value::as_str)
                                .filter(|h| !h.is_empty() && !self.base_hashes.contains(*h))
                                .map(String::from)
                                .collect();
                            if !s.is_empty() {
                                candidates.push((url.clone(), s));
                            }
                        }
                    }
                }
            }
            let mut chart_fb: HashMap<String, HashSet<String>> = HashMap::new();
            for c in g.state.charts.values() {
                if c.get("adminUnranked").and_then(Value::as_bool) == Some(true) {
                    continue;
                }
                let url = c.get("mirrorUrl").and_then(Value::as_str).unwrap_or("");
                if !is_valid_mirror_url(url) {
                    continue;
                }
                let h = normalize_sha256(c.get("chartHash").and_then(Value::as_str).unwrap_or(""));
                if !h.is_empty() && !self.base_hashes.contains(&h) {
                    chart_fb.entry(url.to_string()).or_default().insert(h);
                }
            }
            for (url, s) in chart_fb {
                candidates.push((url, s));
            }
        }

        let mut best: Option<(String, usize, usize, f64)> = None;
        for (url, mod_set) in candidates {
            let overlap = local_set.iter().filter(|h| mod_set.contains(*h)).count();
            if overlap == 0 {
                continue;
            }
            let local_ratio = overlap as f64 / local_set.len() as f64;
            let mod_ratio = overlap as f64 / mod_set.len() as f64;
            let exact_single = local_set.len() == 1 && mod_set.len() == 1 && overlap == 1;
            let strong = overlap >= 2 && local_ratio >= 0.80 && mod_ratio >= 0.80;
            if !exact_single && !strong {
                continue;
            }
            let score = overlap as f64 * 10.0 + local_ratio + mod_ratio;
            if best.as_ref().map(|b| score > b.3).unwrap_or(true) {
                best = Some((url, overlap, mod_set.len(), score));
            }
        }
        match best {
            Some((url, overlap, mod_total, _)) => json!({
                "ok": true,
                "matched": true,
                "mirrorUrl": url,
                "overlap": overlap,
                "localTotal": local_set.len(),
                "modTotal": mod_total,
            }),
            None => json!({
                "ok": true,
                "matched": false,
                "mirrorUrl": "",
                "overlap": 0,
                "localTotal": local_set.len(),
                "modTotal": 0,
            }),
        }
    }

    fn sanitize_hub_score(charts: &HashMap<String, Value>, s: &Value) -> Value {
        let hash = s.get("chartHash").and_then(Value::as_str).unwrap_or("");
        let ch = charts.get(hash);
        json!({
            "id": s.get("id").and_then(Value::as_str).unwrap_or(""),
            "chartHash": hash,
            "song": s.get("song").and_then(Value::as_str)
                .or_else(|| ch.and_then(|c| c.get("song").and_then(Value::as_str)))
                .unwrap_or("Unknown"),
            "difficulty": s.get("difficulty").and_then(Value::as_str)
                .or_else(|| ch.and_then(|c| c.get("difficulty").and_then(Value::as_str)))
                .unwrap_or("Normal"),
            "player": s.get("player").and_then(Value::as_str).unwrap_or(""),
            "score": s.get("score").and_then(Value::as_f64).unwrap_or(0.0),
            "accuracy": s.get("accuracy").and_then(Value::as_f64).unwrap_or(0.0),
            "misses": s.get("misses").and_then(Value::as_i64).unwrap_or(0),
            "sicks": s.get("sicks").and_then(Value::as_i64).unwrap_or(0),
            "goods": s.get("goods").and_then(Value::as_i64).unwrap_or(0),
            "bads": s.get("bads").and_then(Value::as_i64).unwrap_or(0),
            "shits": s.get("shits").and_then(Value::as_i64).unwrap_or(0),
            "maxCombo": s.get("maxCombo").and_then(Value::as_i64).unwrap_or(0),
            "points": s.get("points").and_then(Value::as_f64).unwrap_or(0.0),
            "ranked": s.get("ranked").and_then(Value::as_bool) == Some(true),
            "playbackRate": s.get("playbackRate").and_then(Value::as_f64).unwrap_or(1.0),
            "keys": s.get("keys").and_then(Value::as_i64).unwrap_or(4),
            "portkeys": s.get("portkeys").and_then(Value::as_str).unwrap_or("Off"),
            "opponentMode": s.get("opponentMode").and_then(Value::as_bool) == Some(true),
            "modUrl": s.get("modUrl").and_then(Value::as_str).filter(|x| !x.is_empty())
                .or_else(|| ch.and_then(|c| c.get("mirrorUrl").and_then(Value::as_str)))
                .unwrap_or(""),
            "verdict": s.get("verdict").and_then(Value::as_str).unwrap_or(""),
            "hasReplay": s.get("hasReplay").and_then(Value::as_bool) == Some(true),
            "submittedAt": s.get("submittedAt").and_then(Value::as_i64).unwrap_or(0),
        })
    }

    pub fn get_player_scores(
        &self,
        player_lower: &str,
        page: usize,
        sort: &str,
        period: &str,
        keys_filter: i64,
    ) -> Value {
        let p_low = player_lower.trim().to_lowercase();
        let page_size = 15usize;
        let p = page.max(1);
        let p_mode = match period {
            "week" | "month" => period,
            _ => "all",
        };
        let sort_mode = match sort {
            "score" | "acc" | "recent" => sort,
            _ => "fp",
        };
        let now = crate::util::now_ms();
        let since_ms = match p_mode {
            "week" => now - 7 * 24 * 60 * 60 * 1000,
            "month" => now - 30 * 24 * 60 * 60 * 1000,
            _ => 0,
        };
        let g = self.inner.lock();
        let all_player: Vec<&Value> = g
            .state
            .scores
            .iter()
            .filter(|s| {
                s.get("playerLower")
                    .or_else(|| s.get("player"))
                    .and_then(Value::as_str)
                    .unwrap_or("")
                    .trim()
                    .to_lowercase()
                    == p_low
            })
            .collect();
        let total_plays = all_player.len();
        let mut filtered: Vec<Value> = all_player
            .into_iter()
            .filter(|s| {
                (keys_filter <= 0
                    || s.get("keys").and_then(Value::as_i64).unwrap_or(0) == keys_filter)
                    && (since_ms == 0
                        || s.get("submittedAt").and_then(Value::as_i64).unwrap_or(0) >= since_ms)
            })
            .cloned()
            .collect();
        filtered.sort_by(|a, b| cmp_scores(a, b, sort_mode));

        let list: Vec<Value> = if sort_mode == "recent" {
            filtered
        } else {
            let mut seen = HashSet::new();
            filtered
                .into_iter()
                .filter(|s| {
                    let key = format!(
                        "{}|{}",
                        s.get("chartHash").and_then(Value::as_str).unwrap_or(""),
                        if s.get("opponentMode").and_then(Value::as_bool) == Some(true) {
                            1
                        } else {
                            0
                        }
                    );
                    seen.insert(key)
                })
                .collect()
        };
        let total = list.len();
        let start = (p - 1) * page_size;
        let scores: Vec<Value> = if start < total {
            list[start..(start + page_size).min(total)]
                .iter()
                .map(|s| Self::sanitize_hub_score(&g.state.charts, s))
                .collect()
        } else {
            Vec::new()
        };

        json!({
            "ok": true,
            "totalPlays": total_plays,
            "total": total,
            "page": p,
            "pageSize": page_size,
            "sort": sort_mode,
            "period": p_mode,
            "scores": scores,
        })
    }

    pub fn get_recent_scores(&self, limit: usize) -> Vec<Value> {
        let n = limit.clamp(1, 40);
        let g = self.inner.lock();
        let mut all = g.state.scores.clone();
        all.sort_by(|a, b| {
            b.get("submittedAt")
                .and_then(Value::as_i64)
                .unwrap_or(0)
                .cmp(&a.get("submittedAt").and_then(Value::as_i64).unwrap_or(0))
        });
        all.iter()
            .take(n)
            .map(|s| Self::sanitize_hub_score(&g.state.charts, s))
            .collect()
    }

    pub fn list_charts(
        &self,
        query: &str,
        ranked_filter: &str,
        keys_filter: i64,
        sort: &str,
        page: usize,
    ) -> Value {
        let q = query.trim().to_lowercase();
        let r_filter = match ranked_filter {
            "ranked" | "unranked" => ranked_filter,
            _ => "all",
        };
        let sort_mode = match sort {
            "recent" | "name" => sort,
            _ => "plays",
        };
        let page_size = 14usize;
        let p = page.max(1);

        let g = self.inner.lock();
        let mut stats_map: HashMap<String, (usize, i64, Option<&Value>)> = HashMap::new();
        for s in &g.state.scores {
            let Some(h) = s.get("chartHash").and_then(Value::as_str) else {
                continue;
            };
            let st = stats_map.entry(h.to_string()).or_insert((0, 0, None));
            st.0 += 1;
            let ts = s.get("submittedAt").and_then(Value::as_i64).unwrap_or(0);
            if ts > st.1 {
                st.1 = ts;
            }
            let replace = match st.2 {
                None => true,
                Some(prev) => {
                    let pts = s.get("points").and_then(Value::as_f64).unwrap_or(0.0);
                    let p_pts = prev.get("points").and_then(Value::as_f64).unwrap_or(0.0);
                    let sc = s.get("score").and_then(Value::as_f64).unwrap_or(0.0);
                    let p_sc = prev.get("score").and_then(Value::as_f64).unwrap_or(0.0);
                    pts > p_pts || (pts == p_pts && sc > p_sc)
                }
            };
            if replace {
                st.2 = Some(s);
            }
        }

        let mut items = Vec::new();
        for (h, c) in &g.state.charts {
            let ranked = self.is_chart_ranked_val(
                Some(c),
                c.get("mirrorUrl").and_then(Value::as_str).unwrap_or(""),
            );
            if r_filter == "ranked" && !ranked {
                continue;
            }
            if r_filter == "unranked" && ranked {
                continue;
            }
            let c_keys = c.get("keys").and_then(Value::as_i64).unwrap_or(4);
            if keys_filter > 0 && c_keys != keys_filter {
                continue;
            }
            let song = c.get("song").and_then(Value::as_str).unwrap_or("Unknown");
            let diff = c.get("difficulty").and_then(Value::as_str).unwrap_or("Normal");
            let mirror = c.get("mirrorUrl").and_then(Value::as_str).unwrap_or("");
            if !q.is_empty() {
                let hay = format!("{} {} {}", song, diff, mirror).to_lowercase();
                if !hay.contains(&q) {
                    continue;
                }
            }
            let (play_cnt, last_played, top) = stats_map
                .get(h)
                .map(|(pc, lp, t)| (*pc, *lp, *t))
                .unwrap_or((0, 0, None));
            items.push(json!({
                "chartHash": h,
                "song": song,
                "difficulty": diff,
                "keys": c_keys,
                "ranked": ranked,
                "verified": c.get("adminRanked").and_then(Value::as_bool) == Some(true),
                "mirrorUrl": mirror,
                "audioHash": c.get("audioHash").and_then(Value::as_str).unwrap_or(""),
                "createdAt": c.get("createdAt").and_then(Value::as_i64).unwrap_or(0),
                "playCount": play_cnt,
                "lastPlayedAt": last_played,
                "topPlayer": top.and_then(|t| t.get("player").and_then(Value::as_str)).unwrap_or(""),
                "topScore": top.and_then(|t| t.get("score").and_then(Value::as_f64)).unwrap_or(0.0),
                "topAcc": top.and_then(|t| t.get("accuracy").and_then(Value::as_f64)).unwrap_or(0.0),
                "topFP": top.and_then(|t| t.get("points").and_then(Value::as_f64)).unwrap_or(0.0),
                "topScoreId": top.and_then(|t| t.get("id").and_then(Value::as_str)).unwrap_or(""),
                "topHasReplay": top.and_then(|t| t.get("hasReplay").and_then(Value::as_bool)).unwrap_or(false),
            }));
        }

        items.sort_by(|a, b| match sort_mode {
            "recent" => b["lastPlayedAt"]
                .as_i64()
                .unwrap_or(0)
                .cmp(&a["lastPlayedAt"].as_i64().unwrap_or(0))
                .then_with(|| {
                    b["playCount"]
                        .as_u64()
                        .unwrap_or(0)
                        .cmp(&a["playCount"].as_u64().unwrap_or(0))
                }),
            "name" => a["song"]
                .as_str()
                .unwrap_or("")
                .cmp(b["song"].as_str().unwrap_or(""))
                .then_with(|| {
                    a["difficulty"]
                        .as_str()
                        .unwrap_or("")
                        .cmp(b["difficulty"].as_str().unwrap_or(""))
                }),
            _ => b["playCount"]
                .as_u64()
                .unwrap_or(0)
                .cmp(&a["playCount"].as_u64().unwrap_or(0))
                .then_with(|| {
                    b["lastPlayedAt"]
                        .as_i64()
                        .unwrap_or(0)
                        .cmp(&a["lastPlayedAt"].as_i64().unwrap_or(0))
                })
                .then_with(|| {
                    a["song"]
                        .as_str()
                        .unwrap_or("")
                        .cmp(b["song"].as_str().unwrap_or(""))
                }),
        });

        let total = items.len();
        let start = (p - 1) * page_size;
        let charts = if start < total {
            items[start..(start + page_size).min(total)].to_vec()
        } else {
            Vec::new()
        };

        json!({
            "ok": true,
            "total": total,
            "page": p,
            "pageSize": page_size,
            "sort": sort_mode,
            "ranked": r_filter,
            "charts": charts,
        })
    }
}

struct CompStateLite {
    state_file: PathBuf,
    comp_dir: PathBuf,
    payload: String,
}

impl CompStateLite {
    fn save_local_now(&self) {
        let _ = fs::create_dir_all(&self.comp_dir);
        let tmp = self.state_file.with_extension("json.tmp");
        if fs::write(&tmp, &self.payload).is_ok() {
            let _ = fs::rename(&tmp, &self.state_file);
        }
    }
}

fn cmp_scores(a: &Value, b: &Value, sort_mode: &str) -> std::cmp::Ordering {
    let f = |v: &Value, k: &str| v.get(k).and_then(Value::as_f64).unwrap_or(0.0);
    let i = |v: &Value, k: &str| v.get(k).and_then(Value::as_i64).unwrap_or(0);
    match sort_mode {
        "score" => f(b, "score")
            .partial_cmp(&f(a, "score"))
            .unwrap_or(std::cmp::Ordering::Equal)
            .then_with(|| {
                f(b, "accuracy")
                    .partial_cmp(&f(a, "accuracy"))
                    .unwrap_or(std::cmp::Ordering::Equal)
            })
            .then_with(|| i(a, "misses").cmp(&i(b, "misses"))),
        "acc" => f(b, "accuracy")
            .partial_cmp(&f(a, "accuracy"))
            .unwrap_or(std::cmp::Ordering::Equal)
            .then_with(|| {
                f(b, "points")
                    .partial_cmp(&f(a, "points"))
                    .unwrap_or(std::cmp::Ordering::Equal)
            })
            .then_with(|| {
                f(b, "score")
                    .partial_cmp(&f(a, "score"))
                    .unwrap_or(std::cmp::Ordering::Equal)
            }),
        "recent" => i(b, "submittedAt").cmp(&i(a, "submittedAt")),
        _ => f(b, "points")
            .partial_cmp(&f(a, "points"))
            .unwrap_or(std::cmp::Ordering::Equal)
            .then_with(|| {
                f(b, "accuracy")
                    .partial_cmp(&f(a, "accuracy"))
                    .unwrap_or(std::cmp::Ordering::Equal)
            })
            .then_with(|| i(a, "misses").cmp(&i(b, "misses")))
            .then_with(|| {
                f(b, "score")
                    .partial_cmp(&f(a, "score"))
                    .unwrap_or(std::cmp::Ordering::Equal)
            }),
    }
}
