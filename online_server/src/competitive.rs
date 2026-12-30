use regex::Regex;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::collections::{HashMap, HashSet};
use std::sync::LazyLock;

pub const MAX_CANONICAL_BYTES: usize = 2 * 1024 * 1024;
const MAX_NOTES: usize = 40000;
const MAX_INPUTS: usize = 120000;

static GB_MOD_RE: LazyLock<Regex> =
    LazyLock::new(|| Regex::new(r"^https://gamebanana\.com/mods/\d+$").unwrap());
static DRIVE_FILE_RE: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"^https?://drive\.google\.com/file/d/([A-Za-z0-9_-]{10,128})(?:[/?#].*)?$")
        .unwrap()
});
static DRIVE_QUERY_RE: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(
        r"^https?://(?:drive\.google\.com/(?:open|uc)|drive\.usercontent\.google\.com/download)\?([^#]+)$",
    )
    .unwrap()
});
static DRIVE_FOLDER_RE: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(
        r"^https?://drive\.google\.com/drive/(?:u/\d+/)?(?:mobile/)?folders/([A-Za-z0-9_-]{10,128})(?:[/?#].*)?$",
    )
    .unwrap()
});
static DRIVE_ID_RE: LazyLock<Regex> =
    LazyLock::new(|| Regex::new(r"^[A-Za-z0-9_-]{10,128}$").unwrap());
static SHA256_RE: LazyLock<Regex> = LazyLock::new(|| Regex::new(r"^[a-f0-9]{64}$").unwrap());
static BIND_NUM_RE: LazyLock<Regex> =
    LazyLock::new(|| Regex::new(r"^(?:\d+k_)?note_(\d+)$").unwrap());
static PORT_KEYS_RE: LazyLock<Regex> = LazyLock::new(|| Regex::new(r"^(\d+)k?$").unwrap());

/// Matches JS `Math.round(x)` (half toward +Infinity).
#[inline]
pub fn js_round(x: f64) -> i64 {
    if !x.is_finite() {
        return 0;
    }
    (x + 0.5).floor() as i64
}

#[inline]
fn js_round_f64_digits(x: f64, scale: f64) -> f64 {
    if !x.is_finite() {
        return 0.0;
    }
    ((x * scale) + 0.5).floor() / scale
}

pub fn extract_google_drive_file_id(raw: &str) -> String {
    let s = raw.trim();
    if let Some(caps) = DRIVE_FILE_RE.captures(s) {
        return caps[1].to_string();
    }
    if let Some(caps) = DRIVE_QUERY_RE.captures(s) {
        for p in caps[1].split('&') {
            if let Some((k, v)) = p.split_once('=') {
                if k.eq_ignore_ascii_case("id") && DRIVE_ID_RE.is_match(v) {
                    return v.to_string();
                }
            }
        }
    }
    String::new()
}

pub fn sanitize_mirror_url(raw: &str) -> String {
    let s = raw.trim();
    if s.is_empty() || s.len() > 512 {
        return String::new();
    }
    if GB_MOD_RE.is_match(s) {
        return s.to_string();
    }
    let drive_id = extract_google_drive_file_id(s);
    if !drive_id.is_empty() {
        return format!("https://drive.google.com/file/d/{}/view", drive_id);
    }
    if let Some(caps) = DRIVE_FOLDER_RE.captures(s) {
        let fid = &caps[1];
        if DRIVE_ID_RE.is_match(fid) {
            return format!("https://drive.google.com/drive/folders/{}", fid);
        }
    }
    if let Ok(mut u) = url::Url::parse(s) {
        if u.scheme() != "https" && u.scheme() != "http" {
            return String::new();
        }
        let host = u.host_str().unwrap_or("").to_lowercase();
        if host == "mediafire.com" || host.ends_with(".mediafire.com") {
            let _ = u.set_scheme("https");
            return u.to_string();
        }
    }
    String::new()
}

#[allow(dead_code)]
pub fn is_valid_gamebanana_url(raw: &str) -> bool {
    GB_MOD_RE.is_match(raw.trim())
}

pub fn is_valid_mirror_url(raw: &str) -> bool {
    !sanitize_mirror_url(raw).is_empty()
}

pub fn normalize_sha256(raw: &str) -> String {
    let s = raw.trim().to_lowercase();
    if SHA256_RE.is_match(&s) {
        s
    } else {
        String::new()
    }
}

fn value_to_f64_js(v: Option<&Value>) -> Option<f64> {
    match v? {
        Value::Number(n) => n.as_f64().filter(|f| f.is_finite()),
        Value::String(s) => {
            let t = s.trim();
            if t.is_empty() {
                None
            } else {
                t.parse::<f64>().ok().filter(|f| f.is_finite())
            }
        }
        Value::Bool(b) => Some(if *b { 1.0 } else { 0.0 }),
        _ => None,
    }
}

fn to_milli(v: Option<&Value>, fallback: i64) -> i64 {
    match value_to_f64_js(v) {
        Some(f) => js_round(f * 1000.0),
        None => fallback,
    }
}

fn to_int_safe(v: Option<&Value>, fallback: i64) -> i64 {
    match value_to_f64_js(v) {
        Some(f) => js_round(f),
        None => fallback,
    }
}

/// Field declaration order MUST stay alphabetical to match Node `JSON.stringify` byte-for-byte.
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CanonicalChart {
    pub bpm_milli: i64,
    pub keys: i64,
    pub length_ms: i64,
    pub notes: Vec<(i64, i64, i64, String, i64)>,
    pub sections: Vec<(i64, i64, i64, i64)>,
    pub speed_milli: i64,
}

pub fn canonicalize_chart(
    song_obj: &Value,
    key_count_override: i64,
    _length_ms_override: i64,
) -> Result<(String, CanonicalChart), String> {
    let Some(obj) = song_obj.as_object() else {
        return Err("Invalid chart object".into());
    };

    let is_already_canonical = obj.get("bpmMilli").map(Value::is_number).unwrap_or(false)
        && obj.get("notes").map(Value::is_array).unwrap_or(false)
        && obj.get("sections").map(Value::is_array).unwrap_or(false)
        && obj
            .get("notes")
            .and_then(Value::as_array)
            .map(|arr| {
                arr.is_empty()
                    || arr[0]
                        .as_array()
                        .map(|n| n.len() == 5)
                        .unwrap_or(false)
            })
            .unwrap_or(false);

    let (bpm_milli, speed_milli, keys, mut notes_out, sections_out, max_end_ms) =
        if is_already_canonical {
            let bpm_milli = to_int_safe(obj.get("bpmMilli"), 100000);
            let speed_milli = to_int_safe(obj.get("speedMilli"), 1000);
            let raw_keys = if key_count_override > 0 {
                key_count_override
            } else {
                to_int_safe(obj.get("keys"), 4)
            };
            let keys = raw_keys.clamp(1, 64);
            let raw_notes = obj.get("notes").and_then(Value::as_array).unwrap();
            if raw_notes.len() > MAX_NOTES {
                return Err("Too many notes in chart".into());
            }
            let mut notes_out = Vec::with_capacity(raw_notes.len());
            let mut max_end_ms = 0i64;
            for n in raw_notes {
                let Some(na) = n.as_array() else { continue };
                if na.len() < 5 {
                    continue;
                }
                let t = to_int_safe(na.first(), 0);
                let lane = to_int_safe(na.get(1), 0).max(0);
                let sus = to_int_safe(na.get(2), 0).max(0);
                let nt = match na.get(3).and_then(Value::as_str) {
                    Some(s) => s.trim().chars().take(48).collect::<String>(),
                    None => String::new(),
                };
                let side = if value_truthy(na.get(4)) { 1 } else { 0 };
                if t + sus > max_end_ms {
                    max_end_ms = t + sus;
                }
                notes_out.push((t, lane, sus, nt, side));
            }
            let raw_secs = obj.get("sections").and_then(Value::as_array).unwrap();
            let sections_out: Vec<(i64, i64, i64, i64)> = raw_secs
                .iter()
                .filter_map(|s| s.as_array())
                .filter(|sa| sa.len() >= 4)
                .take(2000)
                .map(|sa| {
                    (
                        if value_truthy(sa.first()) { 1 } else { 0 },
                        if value_truthy(sa.get(1)) { 1 } else { 0 },
                        to_int_safe(sa.get(2), bpm_milli),
                        to_int_safe(sa.get(3), 4000).max(1),
                    )
                })
                .collect();
            (bpm_milli, speed_milli, keys, notes_out, sections_out, max_end_ms)
        } else {
            let inner = match obj.get("song").and_then(Value::as_object) {
                Some(s) => s,
                None => obj,
            };
            let fmt_str = inner
                .get("format")
                .and_then(Value::as_str)
                .unwrap_or("")
                .to_lowercase();
            let is_psych_v1 = fmt_str.starts_with("psych_v1");
            let bpm_milli = to_milli(inner.get("bpm"), 100000);
            let speed_milli = to_milli(inner.get("speed"), 1000);
            let mut keys = if key_count_override > 0 {
                key_count_override
            } else {
                to_int_safe(inner.get("maniaKeys"), 0)
            };
            if keys <= 0 {
                keys = to_int_safe(inner.get("keyCount"), 4);
            }
            if keys <= 0 {
                keys = 4;
            }
            keys = keys.clamp(1, 64);

            let mut sections_out = Vec::new();
            let mut notes_out = Vec::new();
            let mut cur_bpm_milli = bpm_milli;
            let mut max_end_ms = 0i64;

            if let Some(secs) = inner.get("notes").and_then(Value::as_array) {
                for sec in secs {
                    let Some(sec_obj) = sec.as_object() else {
                        continue;
                    };
                    let must_hit = if sec_obj.get("mustHitSection").and_then(Value::as_bool)
                        == Some(true)
                    {
                        1
                    } else {
                        0
                    };
                    let chg_bpm =
                        if sec_obj.get("changeBPM").and_then(Value::as_bool) == Some(true) {
                            1
                        } else {
                            0
                        };
                    let sec_bpm_milli = if chg_bpm == 1 {
                        to_milli(sec_obj.get("bpm"), cur_bpm_milli)
                    } else {
                        cur_bpm_milli
                    };
                    if chg_bpm == 1 && sec_bpm_milli > 0 {
                        cur_bpm_milli = sec_bpm_milli;
                    }
                    let mut beats_milli = to_milli(sec_obj.get("sectionBeats"), 4000);
                    if beats_milli <= 0 {
                        beats_milli = 4000;
                    }
                    sections_out.push((must_hit, chg_bpm, sec_bpm_milli, beats_milli));

                    if let Some(snotes) = sec_obj.get("sectionNotes").and_then(Value::as_array) {
                        for n in snotes {
                            let Some(na) = n.as_array() else { continue };
                            if na.len() < 2 {
                                continue;
                            }
                            let t_ms = to_int_safe(na.first(), 0);
                            let raw_lane = to_int_safe(na.get(1), 0);
                            if raw_lane < 0 {
                                continue;
                            }
                            let sus_ms = if na.len() > 2 {
                                to_int_safe(na.get(2), 0).max(0)
                            } else {
                                0
                            };
                            let nt = match na.get(3).and_then(Value::as_str) {
                                Some(s) => s.trim().chars().take(48).collect::<String>(),
                                None => String::new(),
                            };
                            let gotta_hit = if is_psych_v1 {
                                raw_lane < keys
                            } else if must_hit == 1 {
                                raw_lane < keys
                            } else {
                                raw_lane >= keys
                            };
                            let lane = raw_lane % keys;
                            let side = if gotta_hit { 1 } else { 0 };
                            if t_ms + sus_ms > max_end_ms {
                                max_end_ms = t_ms + sus_ms;
                            }
                            notes_out.push((t_ms, lane, sus_ms, nt, side));
                            if notes_out.len() > MAX_NOTES {
                                return Err("Too many notes in chart".into());
                            }
                        }
                    }
                }
            }
            (bpm_milli, speed_milli, keys, notes_out, sections_out, max_end_ms)
        };

    notes_out.sort_by(|a, b| {
        a.0.cmp(&b.0)
            .then_with(|| a.4.cmp(&b.4))
            .then_with(|| a.1.cmp(&b.1))
            .then_with(|| a.2.cmp(&b.2))
            .then_with(|| a.3.cmp(&b.3))
    });

    let chart = CanonicalChart {
        bpm_milli,
        keys,
        length_ms: max_end_ms,
        notes: notes_out,
        sections: sections_out,
        speed_milli,
    };
    let canonical = serde_json::to_string(&chart).map_err(|e| e.to_string())?;
    if canonical.len() > MAX_CANONICAL_BYTES {
        return Err("Canonical chart exceeds 2MB limit".into());
    }
    Ok((canonical, chart))
}

fn value_truthy(v: Option<&Value>) -> bool {
    match v {
        Some(Value::Bool(b)) => *b,
        Some(Value::Number(n)) => n.as_f64().map(|f| f != 0.0 && f.is_finite()).unwrap_or(false),
        Some(Value::String(s)) => !s.is_empty(),
        Some(Value::Array(_)) | Some(Value::Object(_)) => true,
        _ => false,
    }
}

pub fn compute_chart_hash(canonical_str: &str) -> String {
    let digest = Sha256::digest(canonical_str.as_bytes());
    hex::encode(digest)
}

pub fn is_hazard_note_type(nt: &str) -> bool {
    if nt.is_empty() {
        return false;
    }
    let s = nt.to_lowercase();
    const WORDS: &[&str] = &[
        "hurt", "mine", "kill", "death", "bomb", "chocolate", "poison", "spike", "trap", "danger",
        "no_hit", "nohit", "dont_hit", "donthit", "unpressable",
    ];
    WORDS.iter().any(|w| s.contains(w))
}

#[derive(Debug, Clone)]
pub struct FairnessResult {
    pub ok: bool,
    pub verdict: String,
    pub reasons: Vec<String>,
    pub fp_multiplier: f64,
    pub metrics: Value,
}

pub fn evaluate_chart_fairness(
    chart: &CanonicalChart,
    is_base: bool,
    opt_side: Option<i64>,
) -> FairnessResult {
    let keys = chart.keys.clamp(1, 64) as usize;
    let keys_eff = keys.max(4) as f64;
    let key_scale = (keys_eff / 4.0).powf(0.75);
    let speed = if chart.speed_milli != 0 {
        chart.speed_milli as f64 / 1000.0
    } else {
        1.0
    };

    let target_side = match opt_side {
        Some(0) => 0,
        Some(1) => 1,
        _ => {
            let has_p1 = chart
                .notes
                .iter()
                .any(|n| n.4 == 1 && !is_hazard_note_type(&n.3));
            if has_p1 { 1 } else { 0 }
        }
    };

    let mut raw_notes: Vec<(f64, usize, f64)> = Vec::new();
    let mut max_end_ms = chart.length_ms.max(0) as f64;
    for n in &chart.notes {
        let t = n.0 as f64;
        let lane = n.1;
        let sus = (n.2.max(0)) as f64;
        if t < 0.0 || t > 36_000_000.0 {
            continue;
        }
        if n.4 != target_side || is_hazard_note_type(&n.3) {
            continue;
        }
        if t + sus > max_end_ms {
            max_end_ms = t + sus;
        }
        let clamped_lane = (lane.max(0) as usize) % keys;
        raw_notes.push((t, clamped_lane, sus));
    }
    raw_notes.sort_by(|a, b| {
        a.0.partial_cmp(&b.0)
            .unwrap_or(std::cmp::Ordering::Equal)
            .then_with(|| a.1.cmp(&b.1))
    });

    let mut unique_notes: Vec<(f64, usize, f64)> = Vec::with_capacity(raw_notes.len());
    let mut last_lane_bucket: HashMap<usize, i64> = HashMap::new();
    for n in &raw_notes {
        let bucket = js_round(n.0 / 5.0);
        if let Some(&prev_b) = last_lane_bucket.get(&n.1) {
            if (bucket - prev_b).abs() <= 1 {
                continue;
            }
        }
        last_lane_bucket.insert(n.1, bucket);
        unique_notes.push(*n);
    }

    let raw_note_count = raw_notes.len();
    let note_count = unique_notes.len();
    let dup5_count = raw_note_count.saturating_sub(note_count);
    let dup5_ratio = if raw_note_count > 0 {
        dup5_count as f64 / raw_note_count as f64
    } else {
        0.0
    };

    let length_ms = max_end_ms.max(0.0);
    let total_len_sec = (length_ms / 1000.0).max(1.0);
    let first_t = unique_notes.first().map(|n| n.0).unwrap_or(0.0);
    let last_t = unique_notes.last().map(|n| n.0).unwrap_or(0.0);
    let play_span_sec = ((last_t - first_t) / 1000.0).max(1.0);
    let avg_nps = note_count as f64 / total_len_sec;
    let active_nps = note_count as f64 / play_span_sec;

    let mut peak2s_count = 0usize;
    let mut peak1s_count = 0usize;
    let mut j2 = 0usize;
    let mut j1 = 0usize;
    let mut sec_buckets: HashMap<i64, usize> = HashMap::new();
    for i in 0..note_count {
        let ti = unique_notes[i].0;
        while j2 < i && ti - unique_notes[j2].0 > 2000.0 {
            j2 += 1;
        }
        while j1 < i && ti - unique_notes[j1].0 > 1000.0 {
            j1 += 1;
        }
        peak2s_count = peak2s_count.max(i - j2 + 1);
        peak1s_count = peak1s_count.max(i - j1 + 1);
        let sb = (ti / 1000.0).floor() as i64;
        *sec_buckets.entry(sb).or_insert(0) += 1;
    }
    let peak2s_nps = peak2s_count as f64 / 2.0;
    let peak1s_nps = peak1s_count;
    let high_sec_threshold = 20.0 * key_scale;
    let sustained_high_sec = sec_buckets
        .values()
        .filter(|&&c| (c as f64) > high_sec_threshold)
        .count();

    let mut lane_counts = vec![0usize; keys];
    for n in &unique_notes {
        lane_counts[n.1] += 1;
    }
    let mut max_lane = 0usize;
    let mut lane_ent = 0.0f64;
    for &c in &lane_counts {
        if c > max_lane {
            max_lane = c;
        }
        if c > 0 && note_count > 0 {
            let p = c as f64 / note_count as f64;
            lane_ent -= p * p.log2();
        }
    }
    let max_lane_share = if note_count > 0 {
        max_lane as f64 / note_count as f64
    } else {
        0.0
    };
    let lane_ent_norm = if keys > 1 {
        lane_ent / (keys as f64).log2()
    } else {
        1.0
    };

    let mut max_chord = 0usize;
    let mut chord_clusters = 0usize;
    let mut heavy_clusters = 0usize;
    let mut onset_times: Vec<f64> = Vec::new();
    let mut cluster_start = -99999.0f64;
    let mut cluster_lanes: HashSet<usize> = HashSet::new();
    let flush = |lanes: &mut HashSet<usize>,
                 cc: &mut usize,
                 mc: &mut usize,
                 hc: &mut usize| {
        if lanes.is_empty() {
            return;
        }
        *cc += 1;
        *mc = (*mc).max(lanes.len());
        if lanes.len() >= 3 {
            *hc += 1;
        }
        lanes.clear();
    };
    for n in &unique_notes {
        if n.0 - cluster_start > 5.0 {
            flush(
                &mut cluster_lanes,
                &mut chord_clusters,
                &mut max_chord,
                &mut heavy_clusters,
            );
            cluster_start = n.0;
            onset_times.push(n.0);
        }
        cluster_lanes.insert(n.1);
    }
    flush(
        &mut cluster_lanes,
        &mut chord_clusters,
        &mut max_chord,
        &mut heavy_clusters,
    );
    let chord_spam_ratio = if chord_clusters > 0 {
        heavy_clusters as f64 / chord_clusters as f64
    } else {
        0.0
    };

    let mut gap_bins: HashMap<i64, usize> = HashMap::new();
    let mut gap_total = 0usize;
    for i in 1..onset_times.len() {
        let dt = onset_times[i] - onset_times[i - 1];
        if dt <= 5.0 {
            continue;
        }
        let bin = js_round(dt / 10.0) * 10;
        *gap_bins.entry(bin).or_insert(0) += 1;
        gap_total += 1;
    }
    let mut gap_ent = 0.0f64;
    if gap_total > 0 {
        for &c in gap_bins.values() {
            let p = c as f64 / gap_total as f64;
            gap_ent -= p * p.log2();
        }
    }

    let metrics = json!({
        "side": target_side,
        "keys": keys,
        "noteCount": note_count,
        "rawNoteCount": raw_note_count,
        "dup5Count": dup5_count,
        "dup5Ratio": js_round_f64_digits(dup5_ratio, 1000.0),
        "lengthMs": length_ms as i64,
        "avgNps": js_round_f64_digits(avg_nps, 100.0),
        "activeNps": js_round_f64_digits(active_nps, 100.0),
        "peak2sNps": js_round_f64_digits(peak2s_nps, 100.0),
        "peak1sNps": peak1s_nps,
        "sustainedHighSec": sustained_high_sec,
        "maxChord": max_chord,
        "chordSpamRatio": js_round_f64_digits(chord_spam_ratio, 1000.0),
        "maxLaneShare": js_round_f64_digits(max_lane_share, 1000.0),
        "laneEntNorm": js_round_f64_digits(lane_ent_norm, 1000.0),
        "gapEnt": js_round_f64_digits(gap_ent, 100.0),
        "speed": js_round_f64_digits(speed, 100.0),
    });

    if is_base {
        return FairnessResult {
            ok: true,
            verdict: "fair".into(),
            reasons: vec![],
            fp_multiplier: 1.0,
            metrics,
        };
    }

    let mut trivial_reasons: Vec<String> = Vec::new();
    let mut spam_reasons: Vec<String> = Vec::new();
    if note_count < 25 {
        trivial_reasons.push("too_few_notes".into());
    }
    if total_len_sec < 15.0 {
        trivial_reasons.push("chart_too_short".into());
    }
    if max_lane_share >= 0.80 && note_count >= 30 {
        trivial_reasons.push("single_lane_spam".into());
    }
    if lane_ent_norm < 0.45 && note_count >= 40 {
        trivial_reasons.push("low_lane_entropy".into());
    }

    if gap_ent < 0.35 && avg_nps >= 8.0 && note_count >= 100 {
        spam_reasons.push("robotic_constant_gap_spam".into());
    }
    if avg_nps > 28.0 * key_scale {
        spam_reasons.push("excessive_avg_nps".into());
    }
    if active_nps > 32.0 * key_scale && note_count >= 60 {
        spam_reasons.push("compressed_burst_farm".into());
    }
    if peak2s_nps > 75.0 * key_scale {
        spam_reasons.push("extreme_peak_nps".into());
    }
    if sustained_high_sec >= 10 && avg_nps > 20.0 * key_scale {
        spam_reasons.push("sustained_spam_wall".into());
    }
    if dup5_ratio > 0.65 && dup5_count >= 100 {
        spam_reasons.push("excessive_note_stacking".into());
    }
    if chord_spam_ratio > 0.70 && avg_nps > 12.0 * key_scale && note_count >= 150 {
        spam_reasons.push("excessive_chord_spam".into());
    }
    if speed < 0.25 || speed > 8.0 {
        spam_reasons.push("extreme_scroll_speed".into());
    }

    if !spam_reasons.is_empty() || !trivial_reasons.is_empty() {
        let verdict = if !spam_reasons.is_empty() {
            "unfair_spam"
        } else {
            "farm_trivial"
        };
        let mut reasons = trivial_reasons;
        reasons.extend(spam_reasons);
        return FairnessResult {
            ok: false,
            verdict: verdict.into(),
            reasons,
            fp_multiplier: 0.0,
            metrics,
        };
    }

    let mut fp_multiplier = 1.0f64;
    let mut soft_reasons: Vec<String> = Vec::new();
    if lane_ent_norm < 0.70 && note_count >= 40 {
        fp_multiplier *= 0.50;
        soft_reasons.push("low_lane_variety".into());
    }
    if gap_ent < 0.70 && avg_nps >= 7.5 && note_count >= 100 {
        fp_multiplier *= 0.65;
        soft_reasons.push("repetitive_rhythm".into());
    }
    if dup5_ratio > 0.45 && dup5_count >= 60 {
        fp_multiplier *= 0.75;
        soft_reasons.push("high_note_stacking".into());
    }
    if peak2s_nps > 55.0 * key_scale {
        fp_multiplier *= 0.80;
        soft_reasons.push("extreme_burst_density".into());
    }
    fp_multiplier = js_round_f64_digits(fp_multiplier.clamp(0.25, 1.0), 1000.0);

    FairnessResult {
        ok: true,
        verdict: if fp_multiplier < 1.0 { "review" } else { "fair" }.into(),
        reasons: soft_reasons,
        fp_multiplier,
        metrics,
    }
}

pub fn calc_song_density(times_ms: &[f64], length_ms: f64, playback_rate: f64) -> f64 {
    if times_ms.is_empty() || length_ms <= 0.0 {
        return 0.0;
    }
    let eff_rate = if playback_rate > 0.0 {
        playback_rate
    } else {
        1.0
    };
    let mut last = -1000.0f64;
    let mut count = 0usize;
    for &t in times_ms {
        if t <= length_ms && (t - last) > 10.0 {
            count += 1;
            last = t;
        }
    }
    if count == 0 {
        return 0.0;
    }
    count as f64 / ((length_ms / eff_rate) / 1000.0) / 2.0
}

pub fn calc_fp_v4(
    accuracy: f64,
    misses: i64,
    song_density: f64,
    notes_hit: f64,
    max_combo: i64,
) -> i64 {
    if accuracy <= 0.0 || notes_hit <= 0.0 {
        return 0;
    }
    let mut fp = (1.0 + song_density) * (notes_hit / 200.0);
    fp *= 1.0 + max_combo as f64 / 2000.0;
    fp *= accuracy.powi(3) / (1.0 + misses as f64 * 0.25);
    fp.floor() as i64
}

fn normalize_modifiers_map(mods: Option<&Value>) -> serde_json::Map<String, Value> {
    let mut out = serde_json::Map::new();
    match mods {
        Some(Value::Object(m)) => return m.clone(),
        Some(Value::Array(arr)) => {
            for item in arr {
                if let Some(obj) = item.as_object() {
                    if let Some(k) = obj.get("key") {
                        let key_s = match k {
                            Value::String(s) => s.clone(),
                            other => other.to_string(),
                        };
                        let val = obj.get("value").cloned().unwrap_or(Value::Null);
                        out.insert(key_s, val);
                    }
                }
            }
        }
        _ => {}
    }
    out
}

pub fn validate_modifiers(mods: Option<&Value>, claimed_accuracy: f64) -> (bool, Vec<String>, f64) {
    let mut reasons = Vec::new();
    let m = normalize_modifiers_map(mods);
    let oc = m
        .get("overchart")
        .map(|v| match v {
            Value::String(s) => s.clone(),
            Value::Null => "Off".into(),
            other => other.to_string(),
        })
        .unwrap_or_else(|| "Off".into())
        .trim()
        .to_lowercase();
    if !oc.is_empty() && oc != "off" && oc != "0" {
        reasons.push("overchart_modifier".into());
    }
    if m.get("botplay").and_then(Value::as_bool) == Some(true) {
        reasons.push("botplay".into());
    }
    if m.get("practice").and_then(Value::as_bool) == Some(true) {
        reasons.push("practice".into());
    }
    if m.get("instakill").and_then(Value::as_bool) == Some(true) {
        reasons.push("instakill".into());
    }
    let hg = value_to_f64_js(m.get("healthgain")).unwrap_or(1.0);
    let hl = value_to_f64_js(m.get("healthloss")).unwrap_or(1.0);
    if !hg.is_finite() || hg > 1.0001 {
        reasons.push("healthgain_gt_1".into());
    }
    if !hl.is_finite() || hl < 0.9999 {
        reasons.push("healthloss_lt_1".into());
    }
    let speed = value_to_f64_js(m.get("songspeed")).unwrap_or(1.0);
    if !speed.is_finite() || speed < 0.25 || speed > 4.0 {
        reasons.push("invalid_songspeed".into());
    }
    if !claimed_accuracy.is_finite() || claimed_accuracy < 5.0 || claimed_accuracy > 100.01 {
        reasons.push("accuracy_below_min".into());
    }
    (
        reasons.is_empty(),
        reasons,
        if speed.is_finite() { speed } else { 1.0 },
    )
}

pub fn parse_bind_to_lane(bind_id: &str, keys: i64) -> i64 {
    let s = bind_id.to_lowercase();
    if s == "note_left" {
        return 0;
    }
    if s == "note_down" {
        return 1;
    }
    if s == "note_up" {
        return 2;
    }
    if s == "note_right" {
        return 3;
    }
    if let Some(caps) = BIND_NUM_RE.captures(&s) {
        if let Ok(idx1) = caps[1].parse::<i64>() {
            let idx = idx1 - 1;
            if idx >= 0 && idx < keys {
                return idx;
            }
        }
    }
    if let Ok(num) = s.parse::<i64>() {
        if num >= 0 && num < keys {
            return num;
        }
    }
    -1
}

#[derive(Debug, Clone)]
pub struct RawSideNote {
    pub t: f64,
    pub orig_lane: i32,
    pub sus: f64,
    pub nt: String,
}

#[derive(Debug, Clone)]
pub struct MappedNote {
    pub t: f64,
    pub lane: i32,
    pub nt: String,
}

#[derive(Debug, Clone)]
struct PortEntry {
    time: f64,
    src_lane: i32,
    sus: f64,
    nt: String,
    dst_lane: i32,
    drop: bool,
}

/// Deterministic Rust port of `portSideStreamToKeysJS` matching Haxe `ManiaUtil.hx` and Node `competitive.js`.
pub fn port_side_stream_to_keys(
    raw_notes: &[RawSideNote],
    old_keys_in: i32,
    target_keys_in: i32,
) -> Vec<MappedNote> {
    if raw_notes.is_empty() {
        return Vec::new();
    }
    let old_keys = old_keys_in.max(1);
    let target_keys = target_keys_in.clamp(1, 9);
    let tk_u = target_keys as usize;

    let mut entries: Vec<PortEntry> = raw_notes
        .iter()
        .map(|n| PortEntry {
            time: if n.t.is_finite() { n.t } else { 0.0 },
            src_lane: (n.orig_lane % old_keys).max(0),
            sus: if n.sus.is_finite() { n.sus.max(0.0) } else { 0.0 },
            nt: n.nt.clone(),
            dst_lane: 0,
            drop: false,
        })
        .collect();

    entries.sort_by(|a, b| {
        if (a.time - b.time).abs() > 0.5 {
            if a.time < b.time {
                std::cmp::Ordering::Less
            } else {
                std::cmp::Ordering::Greater
            }
        } else {
            a.src_lane.cmp(&b.src_lane)
        }
    });

    // Store chord groups as index lists into `entries`
    let mut chords: Vec<Vec<usize>> = Vec::new();
    for i in 0..entries.len() {
        if let Some(last) = chords.last_mut() {
            let first_t = entries[last[0]].time;
            if (entries[i].time - first_t).abs() <= 12.0 {
                last.push(i);
                continue;
            }
        }
        chords.push(vec![i]);
    }

    let mut voicings: Vec<Vec<i32>> = Vec::new();
    if target_keys > old_keys {
        if old_keys == 4 {
            match target_keys {
                5 => {
                    voicings.extend([
                        vec![0, 1, 3, 4],
                        vec![0, 2, 3, 4],
                        vec![0, 1, 2, 4],
                        vec![0, 2, 1, 3],
                        vec![1, 2, 3, 4],
                        vec![0, 1, 2, 3],
                    ]);
                }
                6 => {
                    voicings.extend([
                        vec![0, 2, 3, 5],
                        vec![1, 2, 4, 5],
                        vec![0, 1, 3, 4],
                        vec![0, 2, 4, 5],
                        vec![0, 1, 4, 5],
                        vec![1, 3, 4, 5],
                        vec![0, 1, 2, 4],
                        vec![1, 2, 3, 5],
                    ]);
                }
                7 => {
                    voicings.extend([
                        vec![0, 2, 4, 6],
                        vec![1, 3, 5, 6],
                        vec![0, 1, 3, 5],
                        vec![1, 2, 4, 5],
                        vec![0, 3, 4, 6],
                        vec![0, 2, 3, 5],
                        vec![1, 3, 4, 6],
                        vec![2, 3, 4, 6],
                    ]);
                }
                8 => {
                    voicings.extend([
                        vec![0, 2, 5, 7],
                        vec![1, 3, 4, 6],
                        vec![0, 3, 4, 7],
                        vec![1, 2, 5, 6],
                        vec![0, 1, 4, 6],
                        vec![1, 3, 5, 7],
                        vec![0, 2, 4, 6],
                        vec![2, 3, 6, 7],
                    ]);
                }
                9 => {
                    voicings.extend([
                        vec![0, 2, 6, 8],
                        vec![1, 3, 5, 7],
                        vec![0, 4, 5, 8],
                        vec![1, 2, 4, 7],
                        vec![0, 3, 4, 7],
                        vec![1, 4, 6, 8],
                        vec![0, 2, 5, 7],
                        vec![2, 3, 5, 8],
                    ]);
                }
                _ => {}
            }
        }
        if voicings.is_empty() {
            let mut v_base = Vec::with_capacity(old_keys as usize);
            let mut v_shift = Vec::with_capacity(old_keys as usize);
            for i in 0..old_keys {
                let exact = if old_keys <= 1 {
                    0.0
                } else {
                    (i as f64 * (target_keys - 1) as f64) / (old_keys - 1) as f64
                };
                let mut b = (js_round(exact) as i32).clamp(0, target_keys - 1);
                if i > 0 && b <= v_base[(i - 1) as usize] {
                    b = (v_base[(i - 1) as usize] + 1).min(target_keys - 1);
                }
                v_base.push(b);
                let nudge = if i * 2 < old_keys { 1 } else { -1 };
                v_shift.push((b + nudge).clamp(0, target_keys - 1));
            }
            for i in 1..v_shift.len() {
                if v_shift[i] <= v_shift[i - 1] {
                    v_shift[i] = (v_shift[i - 1] + 1).min(target_keys - 1);
                }
            }
            voicings.push(v_base);
            voicings.push(v_shift);
        }
    }

    let left_max = (target_keys as f64 * 0.5).floor() as i32 - 1;
    let right_min = (target_keys as f64 * 0.5).ceil() as i32;
    let hand_of = |lane: i32| -> i32 {
        if target_keys <= 1 {
            0
        } else if lane <= left_max {
            -1
        } else if lane >= right_min {
            1
        } else {
            0
        }
    };

    let mut lane_busy_until = vec![-999999.0f64; tk_u];
    let mut lane_last_entry: Vec<Option<usize>> = vec![None; tk_u];
    let mut lane_use_count = vec![0i32; tk_u];

    let mut last_time = -999999.0f64;
    let mut last_src = -1i32;
    let mut last_dst = -1i32;
    let mut prev_src = -1i32;
    let mut prev_dst = -1i32;
    let mut same_hand_streak = 0i32;
    let mut last_hand = 0i32;
    let mut notes_in_phrase = 0i32;

    let mut rng_state: i32 = old_keys.wrapping_mul(73856093)
        ^ target_keys.wrapping_mul(19349663)
        ^ (entries.len() as i32).wrapping_mul(83492791)
        ^ 0x51F2A3;
    let sample_count = entries.len().min(24);
    for (si, se) in entries.iter().take(sample_count).enumerate() {
        let term = (js_round(se.time * 0.5) as i32).wrapping_mul(si as i32 + 17)
            ^ se.src_lane.wrapping_mul(26544357);
        rng_state ^= term;
        rng_state = rng_state.wrapping_shl(13) ^ ((rng_state as u32) >> 19) as i32;
    }
    if rng_state == 0 {
        rng_state = 0x13579BDF;
    }
    let next_rand = |rng: &mut i32, bound: i32| -> i32 {
        if bound <= 1 {
            return 0;
        }
        let mut x = *rng;
        x ^= x.wrapping_shl(13);
        x ^= ((x as u32) >> 17) as i32;
        x ^= x.wrapping_shl(5);
        *rng = if x != 0 { x } else { 0x2468ACE1 };
        (*rng & 0x7FFFFFFF) % bound
    };

    let mut same_src_run_len = 0i32;
    let mut trill_lock_count = 0i32;
    let mut run_pattern_type = next_rand(&mut rng_state, 7);
    let mut run_pattern_step = 0i32;
    let mut run_zig_dir = if next_rand(&mut rng_state, 2) == 0 {
        1
    } else {
        -1
    };
    let mut run_step_offset = next_rand(&mut rng_state, target_keys);
    let mut flow_dir = 1i32;
    let mut active_voicing_idx = if !voicings.is_empty() {
        next_rand(&mut rng_state, voicings.len() as i32) as usize
    } else {
        0
    };

    let mut inward_seq: Vec<i32> = Vec::new();
    let mut lo = 0i32;
    let mut hi = target_keys - 1;
    while lo <= hi {
        inward_seq.push(lo);
        if hi != lo {
            inward_seq.push(hi);
        }
        lo += 1;
        hi -= 1;
    }
    let mut outward_seq = inward_seq.clone();
    outward_seq.reverse();

    let build_split_roll = |right_first: bool| -> Vec<i32> {
        let mut seq = Vec::new();
        let half = (target_keys as f64 * 0.5).ceil() as i32;
        for i in 0..half {
            let l = i;
            let r = half + i;
            if right_first {
                if r < target_keys {
                    seq.push(r);
                }
                seq.push(l);
            } else {
                seq.push(l);
                if r < target_keys {
                    seq.push(r);
                }
            }
        }
        seq
    };
    let split_l_seq = build_split_roll(false);
    let split_r_seq = build_split_roll(true);

    let is_lane_free = |lane: i32, t: f64, used: &[bool], busy: &[f64]| -> bool {
        lane >= 0 && lane < target_keys && !used[lane as usize] && busy[lane as usize] <= t
    };

    let map_voicing = |src_lane: i32, p_idx: usize| -> i32 {
        if target_keys <= 1 {
            return 0;
        }
        if target_keys == old_keys {
            return src_lane.clamp(0, target_keys - 1);
        }
        if target_keys > old_keys && !voicings.is_empty() {
            let v = &voicings[p_idx % voicings.len()];
            let vi = src_lane.clamp(0, (v.len() as i32) - 1) as usize;
            return v[vi];
        }
        ((src_lane * target_keys) / old_keys).clamp(0, target_keys - 1)
    };

    let pick_nearest_free_lane = |preferred: i32,
                                  t: f64,
                                  used: &[bool],
                                  dir_bias: i32,
                                  avoid_lane: i32,
                                  busy: &mut [f64],
                                  last_e: &[Option<usize>],
                                  use_cnt: &[i32],
                                  entries: &mut [PortEntry],
                                  prev_dst: i32,
                                  trill_lock_count: i32|
     -> i32 {
        let pref = preferred.clamp(0, target_keys - 1);
        if pref != avoid_lane && is_lane_free(pref, t, used, busy) {
            return pref;
        }
        let mut best = -1i32;
        let mut best_score = 1e9f64;
        for l in 0..target_keys {
            if !is_lane_free(l, t, used, busy) {
                continue;
            }
            let dist = (l - pref).abs() as f64;
            let avoid_pen = if l == avoid_lane { 2.6 } else { 0.0 };
            let bias_pen = if dir_bias != 0 && (l - pref) * dir_bias < 0 {
                0.35
            } else {
                0.0
            };
            let bal_pen = use_cnt[l as usize] as f64 * 0.06;
            let recent_pen = if l == prev_dst && trill_lock_count >= 3 {
                1.15
            } else {
                0.0
            };
            let score = dist + avoid_pen + bias_pen + bal_pen + recent_pen;
            if score < best_score {
                best_score = score;
                best = l;
            }
        }
        if best != -1 {
            return best;
        }
        let mut soonest = -1i32;
        let mut soonest_end = 1e12f64;
        for l in 0..target_keys {
            if used[l as usize] {
                continue;
            }
            if busy[l as usize] < soonest_end {
                soonest_end = busy[l as usize];
                soonest = l;
            }
        }
        if soonest != -1 {
            if let Some(prev_idx) = last_e[soonest as usize] {
                let max_allowed_sus = ((t - entries[prev_idx].time) - 35.0).max(0.0);
                if entries[prev_idx].sus > max_allowed_sus {
                    entries[prev_idx].sus = max_allowed_sus;
                }
                busy[soonest as usize] = t - 1.0;
            }
        }
        soonest
    };

    for chord in chords {
        let t = entries[chord[0]].time;
        let dt = t - last_time;
        let mut unique_chord: Vec<usize> = Vec::new();
        let mut seen_src: HashSet<i32> = HashSet::new();
        for idx in chord {
            let sl = entries[idx].src_lane;
            if seen_src.contains(&sl) {
                entries[idx].drop = true;
                continue;
            }
            seen_src.insert(sl);
            unique_chord.push(idx);
        }
        if unique_chord.is_empty() {
            continue;
        }

        if last_time > -900000.0
            && (dt >= 380.0 || (dt >= 210.0 && notes_in_phrase >= 12) || notes_in_phrase >= 20)
        {
            notes_in_phrase = 0;
            same_hand_streak = 0;
            trill_lock_count = 0;
            if voicings.len() > 1 {
                let vlen = voicings.len() as i32;
                let mut next_v = next_rand(&mut rng_state, vlen);
                if next_v == active_voicing_idx as i32 {
                    next_v = (active_voicing_idx as i32 + 1 + next_rand(&mut rng_state, vlen - 1))
                        % vlen;
                }
                active_voicing_idx = next_v as usize;
            }
            run_pattern_type = next_rand(&mut rng_state, 7);
            run_pattern_step = 0;
            run_step_offset = next_rand(&mut rng_state, target_keys);
            run_zig_dir = if next_rand(&mut rng_state, 2) == 0 {
                1
            } else {
                -1
            };
        }

        let mut used_in_chord = vec![false; tk_u];
        if unique_chord.len() == 1 {
            let e_idx = unique_chord[0];
            let src = entries[e_idx].src_lane;
            let dir_bias = if last_src >= 0 {
                if src > last_src {
                    1
                } else if src < last_src {
                    -1
                } else {
                    0
                }
            } else {
                0
            };
            let mut avoid_lane = -1i32;
            let mut cand: i32;

            if target_keys == old_keys {
                cand = src;
                same_src_run_len = 0;
                trill_lock_count = 0;
            } else if last_src >= 0 && src == last_src && dt < 310.0 && target_keys > old_keys {
                same_src_run_len += 1;
                trill_lock_count = 0;
                if same_src_run_len == 1 || same_src_run_len % 8 == 0 {
                    let mut next_p = next_rand(&mut rng_state, 7);
                    if next_p == run_pattern_type {
                        next_p = (run_pattern_type + 1 + next_rand(&mut rng_state, 6)) % 7;
                    }
                    run_pattern_type = next_p;
                    run_pattern_step = 1;
                    run_step_offset = next_rand(&mut rng_state, target_keys);
                    run_zig_dir = if last_dst >= right_min { -1 } else { 1 };
                } else {
                    run_pattern_step += 1;
                }
                if dt >= 250.0 && same_src_run_len == 1 && next_rand(&mut rng_state, 3) == 0 {
                    cand = last_dst;
                } else {
                    let pat_anchor = if last_dst >= 0 {
                        last_dst
                    } else {
                        map_voicing(src, active_voicing_idx)
                    };
                    let step = if matches!(run_pattern_type, 0 | 1 | 5) {
                        1
                    } else {
                        run_pattern_step
                    };
                    cand = if target_keys <= 1 {
                        0
                    } else {
                        match run_pattern_type {
                            0 => (pat_anchor + step) % target_keys,
                            1 => ((pat_anchor - step) % target_keys + target_keys) % target_keys,
                            2 => {
                                let seq = if (run_step_offset & 1) == 0 {
                                    &split_l_seq
                                } else {
                                    &split_r_seq
                                };
                                seq[((step + run_step_offset) as usize) % seq.len()]
                            }
                            3 => inward_seq[((step + run_step_offset) as usize) % inward_seq.len()],
                            4 => {
                                outward_seq[((step + run_step_offset) as usize) % outward_seq.len()]
                            }
                            5 => {
                                let span = (target_keys - 1) * 2;
                                let pos = if span > 0 {
                                    (((pat_anchor + step * run_zig_dir) % span + span) % span)
                                } else {
                                    0
                                };
                                if pos < target_keys { pos } else { span - pos }
                            }
                            _ => {
                                let want_right = last_hand <= 0;
                                let mut lo_b = if want_right { right_min } else { 0 };
                                let mut hi_b = if want_right {
                                    target_keys - 1
                                } else {
                                    left_max
                                };
                                if hi_b < lo_b {
                                    lo_b = 0;
                                    hi_b = target_keys - 1;
                                }
                                let width = hi_b - lo_b + 1;
                                let mut pick = lo_b
                                    + ((step + run_step_offset + next_rand(&mut rng_state, width))
                                        % width);
                                if pick == prev_dst && width > 1 {
                                    pick = lo_b + ((pick - lo_b + 1) % width);
                                }
                                pick
                            }
                        }
                    };
                    if run_pattern_type == 5 && (cand <= 0 || cand >= target_keys - 1) {
                        run_zig_dir = if cand <= 0 { 1 } else { -1 };
                    }
                    avoid_lane = last_dst;
                }
            } else if prev_src >= 0
                && src == prev_src
                && src != last_src
                && dt < 280.0
                && trill_lock_count < 4
                && is_lane_free(prev_dst, t, &used_in_chord, &lane_busy_until)
            {
                same_src_run_len = 0;
                trill_lock_count += 1;
                cand = prev_dst;
                avoid_lane = last_dst;
            } else if last_src >= 0
                && (src - last_src).abs() == 1
                && dt < 250.0
                && target_keys > old_keys
            {
                same_src_run_len = 0;
                trill_lock_count = 0;
                let step_dir = if src > last_src { 1 } else { -1 };
                flow_dir = step_dir;
                let stride = if target_keys >= 7 && dt < 165.0 && next_rand(&mut rng_state, 5) == 0
                {
                    2
                } else {
                    1
                };
                let mut stepped = last_dst + step_dir * stride;
                if stepped < 0 {
                    stepped = if next_rand(&mut rng_state, 2) == 0 {
                        target_keys - 1
                    } else {
                        1
                    };
                } else if stepped >= target_keys {
                    stepped = if next_rand(&mut rng_state, 2) == 0 {
                        0
                    } else {
                        target_keys - 2
                    };
                }
                cand = stepped;
                avoid_lane = last_dst;
            } else {
                same_src_run_len = 0;
                if prev_src >= 0 && src == prev_src && trill_lock_count >= 4 && voicings.len() > 1 {
                    let vlen = voicings.len() as i32;
                    active_voicing_idx = ((active_voicing_idx as i32
                        + 1
                        + next_rand(&mut rng_state, vlen - 1))
                        % vlen) as usize;
                    trill_lock_count = 0;
                }
                cand = map_voicing(src, active_voicing_idx);
                if target_keys > old_keys {
                    if cand == prev_dst && dt < 260.0 && next_rand(&mut rng_state, 2) == 0 {
                        let nudge = if flow_dir >= 0 { 1 } else { -1 };
                        if cand + nudge >= 0 && cand + nudge < target_keys && cand + nudge != last_dst
                        {
                            cand += nudge;
                        } else if cand - nudge >= 0
                            && cand - nudge < target_keys
                            && cand - nudge != last_dst
                        {
                            cand -= nudge;
                        }
                    }
                    if dt < 240.0 && last_hand != 0 && same_hand_streak >= 2 && hand_of(cand) == last_hand
                    {
                        let want_r = last_hand < 0;
                        let lo_h = if want_r { right_min } else { 0 };
                        let hi_h = if want_r { target_keys - 1 } else { left_max };
                        if hi_h >= lo_h {
                            let w = hi_h - lo_h + 1;
                            cand = lo_h
                                + ((src + active_voicing_idx as i32 + next_rand(&mut rng_state, w))
                                    % w);
                        }
                    }
                }
                if last_src >= 0 && src != last_src && target_keys > 1 {
                    avoid_lane = last_dst;
                }
            }

            let chosen = pick_nearest_free_lane(
                cand,
                t,
                &used_in_chord,
                dir_bias,
                avoid_lane,
                &mut lane_busy_until,
                &lane_last_entry,
                &lane_use_count,
                &mut entries,
                prev_dst,
                trill_lock_count,
            );
            if chosen < 0 {
                entries[e_idx].drop = true;
            } else {
                used_in_chord[chosen as usize] = true;
                entries[e_idx].dst_lane = chosen;
                lane_busy_until[chosen as usize] = t + entries[e_idx].sus + 25.0;
                lane_last_entry[chosen as usize] = Some(e_idx);
                lane_use_count[chosen as usize] += 1;
                let cur_h = hand_of(chosen);
                if cur_h != 0 && cur_h == last_hand {
                    same_hand_streak += 1;
                } else {
                    last_hand = cur_h;
                    same_hand_streak = if cur_h != 0 { 1 } else { 0 };
                }
                prev_src = last_src;
                prev_dst = last_dst;
                last_src = src;
                last_dst = chosen;
                last_time = t;
                notes_in_phrase += 1;
            }
        } else {
            let count = unique_chord.len().min(tk_u);
            let mut desired = Vec::with_capacity(count);
            for &e_idx in unique_chord.iter().take(count) {
                desired.push(map_voicing(entries[e_idx].src_lane, active_voicing_idx));
            }
            for ci in 1..desired.len() {
                if desired[ci] <= desired[ci - 1] {
                    desired[ci] = desired[ci - 1] + 1;
                }
            }
            if let Some(&last_d) = desired.last() {
                if last_d >= target_keys {
                    let over = last_d - (target_keys - 1);
                    for (ci, d) in desired.iter_mut().enumerate() {
                        *d = (*d - over).max(ci as i32);
                    }
                }
            }
            let mut chosen_lanes = Vec::new();
            for (ci, &e_idx) in unique_chord.iter().enumerate() {
                if ci >= tk_u {
                    entries[e_idx].drop = true;
                    continue;
                }
                let chosen = pick_nearest_free_lane(
                    desired[ci],
                    t,
                    &used_in_chord,
                    1,
                    -1,
                    &mut lane_busy_until,
                    &lane_last_entry,
                    &lane_use_count,
                    &mut entries,
                    prev_dst,
                    trill_lock_count,
                );
                if chosen < 0 {
                    entries[e_idx].drop = true;
                    continue;
                }
                used_in_chord[chosen as usize] = true;
                chosen_lanes.push(chosen);
                entries[e_idx].dst_lane = chosen;
                lane_busy_until[chosen as usize] = t + entries[e_idx].sus + 25.0;
                lane_last_entry[chosen as usize] = Some(e_idx);
                lane_use_count[chosen as usize] += 1;
            }
            if !chosen_lanes.is_empty() {
                same_hand_streak = 0;
                last_hand = 0;
                prev_src = last_src;
                prev_dst = last_dst;
                last_src = entries[*unique_chord.last().unwrap()].src_lane;
                last_dst = *chosen_lanes.last().unwrap();
                last_time = t;
                notes_in_phrase += chosen_lanes.len() as i32;
            }
        }
    }

    entries
        .into_iter()
        .filter(|e| !e.drop)
        .map(|e| MappedNote {
            t: e.time,
            lane: e.dst_lane,
            nt: e.nt,
        })
        .collect()
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SimulatedStats {
    pub sicks: i64,
    pub goods: i64,
    pub bads: i64,
    pub shits: i64,
    pub misses: i64,
    pub max_combo: i64,
    pub score: i64,
    pub accuracy: f64,
    pub points: i64,
    pub song_density: f64,
    pub effective_keys: i64,
    pub note_count: usize,
    pub playback_rate: f64,
}

#[derive(Debug, Clone)]
pub struct SimResult {
    pub ok: bool,
    pub verdict: String,
    pub reasons: Vec<String>,
    pub flags: Vec<String>,
    pub simulated: Option<SimulatedStats>,
}

#[derive(Clone)]
struct SimNote {
    t: f64,
    lane: i64,
    hit: bool,
    missed: bool,
}

pub fn resimulate_replay(chart: &CanonicalChart, replay: &Value) -> SimResult {
    let mut flags: Vec<String> = Vec::new();
    let mut reasons: Vec<String> = Vec::new();
    let Some(rep) = replay.as_object() else {
        return SimResult {
            ok: false,
            verdict: "invalid_replay".into(),
            reasons: vec!["missing_replay".into()],
            flags,
            simulated: None,
        };
    };

    let mods = rep.get("gameplay_modifiers");
    let claimed_acc_init = value_to_f64_js(rep.get("accuracy")).unwrap_or(f64::NAN);
    let (mods_ok, mod_reasons, playback_rate) = validate_modifiers(mods, claimed_acc_init);
    if !mods_ok {
        return SimResult {
            ok: false,
            verdict: "rejected_modifiers".into(),
            reasons: mod_reasons,
            flags,
            simulated: None,
        };
    }

    let raw_pk_str = rep
        .get("portkeys")
        .or_else(|| mods.and_then(|m| m.get("portkeys")))
        .and_then(|v| match v {
            Value::String(s) => Some(s.as_str()),
            Value::Number(_) => None,
            _ => None,
        })
        .unwrap_or("Off")
        .trim()
        .to_lowercase();
    let pk_from_num = rep
        .get("portkeys")
        .or_else(|| mods.and_then(|m| m.get("portkeys")))
        .and_then(Value::as_i64);

    let base_keys = if chart.keys > 0 { chart.keys } else { 4 };
    let mut effective_keys = base_keys;
    if let Some(pk) = pk_from_num {
        if (1..=9).contains(&pk) {
            effective_keys = pk;
        }
    } else if !raw_pk_str.is_empty() && raw_pk_str != "off" && raw_pk_str != "0" {
        if let Some(caps) = PORT_KEYS_RE.captures(&raw_pk_str) {
            if let Ok(pk) = caps[1].parse::<i64>() {
                if (1..=9).contains(&pk) {
                    effective_keys = pk;
                }
            }
        }
    }
    if effective_keys < base_keys {
        flags.push("portkeys_downport".into());
    }

    let target_side = if rep.get("opponent_mode").and_then(Value::as_bool) == Some(true) {
        0
    } else {
        1
    };
    let rating_offset = value_to_f64_js(rep.get("rating_offset"))
        .map(|f| f.clamp(-200.0, 200.0))
        .unwrap_or(0.0);
    let raw_safe_frames = value_to_f64_js(rep.get("safe_frames"));
    if let Some(sf) = raw_safe_frames {
        if sf > 10.1 {
            flags.push("safe_frames_clamped".into());
        }
    }
    let safe_frames = raw_safe_frames
        .map(|f| f.clamp(2.0, 10.0))
        .unwrap_or(10.0);
    let ghost_tapping = rep.get("ghost_tapping").and_then(Value::as_bool) != Some(false);
    let safe_zone_ms = (safe_frames / 60.0) * 1000.0 * playback_rate;

    let inputs = rep
        .get("inputs")
        .and_then(Value::as_array)
        .map(|a| a.as_slice())
        .unwrap_or(&[]);
    if inputs.len() > MAX_INPUTS {
        return SimResult {
            ok: false,
            verdict: "rejected_inputs".into(),
            reasons: vec!["too_many_inputs".into()],
            flags,
            simulated: None,
        };
    }

    let rep_len_ms = value_to_f64_js(rep.get("length_ms").or_else(|| rep.get("lengthMs")))
        .unwrap_or(0.0);
    let song_len_ms = 1000.0f64.max(rep_len_ms).max(chart.length_ms as f64);

    let mut raw_side_notes: Vec<RawSideNote> = Vec::new();
    for n in &chart.notes {
        if n.4 != target_side {
            continue;
        }
        raw_side_notes.push(RawSideNote {
            t: n.0 as f64,
            orig_lane: n.1 as i32,
            sus: n.2 as f64,
            nt: n.3.clone(),
        });
    }
    let mapped_side: Vec<MappedNote> = if effective_keys != chart.keys && (1..=9).contains(&effective_keys)
    {
        let old_k = if chart.keys > 0 { chart.keys as i32 } else { 4 };
        port_side_stream_to_keys(&raw_side_notes, old_k, effective_keys as i32)
    } else {
        raw_side_notes
            .into_iter()
            .map(|r| MappedNote {
                t: r.t,
                lane: r.orig_lane % (effective_keys as i32),
                nt: r.nt,
            })
            .collect()
    };

    let mut notes: Vec<SimNote> = Vec::with_capacity(mapped_side.len());
    let mut density_times: Vec<f64> = Vec::with_capacity(mapped_side.len());
    for mn in mapped_side {
        if is_hazard_note_type(&mn.nt) {
            continue;
        }
        notes.push(SimNote {
            t: mn.t,
            lane: mn.lane as i64,
            hit: false,
            missed: false,
        });
        density_times.push(mn.t);
    }
    notes.sort_by(|a, b| {
        a.t.partial_cmp(&b.t)
            .unwrap_or(std::cmp::Ordering::Equal)
            .then_with(|| a.lane.cmp(&b.lane))
    });

    let mut presses: Vec<(f64, i64)> = Vec::new();
    let mut prev_input_time = -10000.0f64;
    let mut monotonic_violations = 0usize;
    let mut press_deltas: Vec<f64> = Vec::new();
    let mut prev_press_time: Option<f64> = None;

    for ev in inputs {
        let Some(ea) = ev.as_array() else { continue };
        if ea.len() < 3 {
            continue;
        }
        let t = value_to_f64_js(ea.first()).unwrap_or(f64::NAN);
        let bind = match ea.get(1) {
            Some(Value::String(s)) => s.clone(),
            Some(Value::Number(n)) => n.to_string(),
            _ => String::new(),
        };
        let move_type = value_to_f64_js(ea.get(2)).unwrap_or(-1.0);
        if !t.is_finite() || t < -10000.0 || t > song_len_ms + 15000.0 {
            reasons.push("input_out_of_bounds".into());
            break;
        }
        if t < prev_input_time - 15.0 {
            monotonic_violations += 1;
        }
        prev_input_time = prev_input_time.max(t);
        if move_type != 0.0 {
            continue;
        }
        let lane = parse_bind_to_lane(&bind, effective_keys);
        if lane < 0 {
            continue;
        }
        presses.push((t, lane));
        if let Some(pt) = prev_press_time {
            if t - pt > 0.0 && t - pt < 500.0 {
                press_deltas.push(js_round_f64_digits(t - pt, 100.0));
            }
        }
        prev_press_time = Some(t);
    }

    if monotonic_violations > 20 {
        flags.push("non_monotonic_inputs".into());
    }
    presses.sort_by(|a, b| {
        a.0.partial_cmp(&b.0)
            .unwrap_or(std::cmp::Ordering::Equal)
            .then_with(|| a.1.cmp(&b.1))
    });

    if press_deltas.len() >= 25 {
        let mean = press_deltas.iter().sum::<f64>() / press_deltas.len() as f64;
        let var = press_deltas
            .iter()
            .map(|d| (d - mean) * (d - mean))
            .sum::<f64>()
            / press_deltas.len() as f64;
        if var < 1.0 && mean < 200.0 {
            flags.push("suspicious_uniform_timing".into());
        }
    }

    let mut sicks = 0i64;
    let mut goods = 0i64;
    let mut bads = 0i64;
    let mut shits = 0i64;
    let mut misses = 0i64;
    let mut combo = 0i64;
    let mut max_combo = 0i64;
    let mut score = 0i64;
    let mut total_notes_hit = 0.0f64;
    let mut total_played = 0i64;
    let mut note_cursor = 0usize;
    let mut hit_diffs: Vec<f64> = Vec::new();
    let mut signed_diffs: Vec<f64> = Vec::new();
    let win_eps = 0.01;

    for (p_t, p_lane) in &presses {
        while note_cursor < notes.len() && notes[note_cursor].t <= *p_t - safe_zone_ms - win_eps {
            if !notes[note_cursor].hit && !notes[note_cursor].missed {
                notes[note_cursor].missed = true;
                misses += 1;
                total_played += 1;
                combo = 0;
            }
            note_cursor += 1;
        }

        let mut best_idx: Option<usize> = None;
        for (i, nt) in notes.iter().enumerate().skip(note_cursor) {
            if nt.t >= *p_t + safe_zone_ms + win_eps {
                break;
            }
            if nt.hit || nt.missed || nt.lane != *p_lane {
                continue;
            }
            let raw_diff = nt.t - *p_t;
            if raw_diff > -safe_zone_ms - win_eps && raw_diff < safe_zone_ms + win_eps {
                best_idx = Some(i);
                break;
            }
        }

        if let Some(bi) = best_idx {
            let hit_t = notes[bi].t;
            notes[bi].hit = true;
            for dup in notes.iter_mut().skip(bi + 1) {
                if dup.t - hit_t >= 1.0 {
                    break;
                }
                if !dup.hit && !dup.missed && dup.lane == *p_lane {
                    dup.hit = true;
                    break;
                }
            }
            let abs_diff = (hit_t - *p_t + rating_offset).abs();
            let scaled_diff = abs_diff / playback_rate;
            let signed_err = (hit_t - *p_t + rating_offset) / playback_rate;
            hit_diffs.push(scaled_diff);
            signed_diffs.push(signed_err);
            let (m_val, pts) = if scaled_diff <= 45.0 {
                sicks += 1;
                (1.0, 350)
            } else if scaled_diff <= 90.0 {
                goods += 1;
                (0.67, 200)
            } else if scaled_diff <= 135.0 {
                bads += 1;
                (0.34, 100)
            } else {
                shits += 1;
                combo = 0;
                (0.0, 50)
            };
            total_notes_hit += m_val;
            total_played += 1;
            if scaled_diff <= 135.0 {
                combo = (combo + 1).min(9999);
                max_combo = max_combo.max(combo);
            }
            score += pts;
        } else if !ghost_tapping {
            misses += 1;
            total_played += 1;
            combo = 0;
        }
    }

    for nt in notes.iter_mut().skip(note_cursor) {
        if !nt.hit && !nt.missed {
            nt.missed = true;
            misses += 1;
            total_played += 1;
            combo = 0;
        }
    }

    if hit_diffs.len() >= 30 {
        let mean_err = hit_diffs.iter().sum::<f64>() / hit_diffs.len() as f64;
        if mean_err < 1.5 {
            flags.push("inhuman_hit_precision".into());
        } else if signed_diffs.len() >= 40 {
            let s_mean = signed_diffs.iter().sum::<f64>() / signed_diffs.len() as f64;
            let s_var = signed_diffs
                .iter()
                .map(|d| (d - s_mean) * (d - s_mean))
                .sum::<f64>()
                / signed_diffs.len() as f64;
            let s_std = s_var.sqrt();
            let within3 = hit_diffs.iter().filter(|&&d| d <= 3.0).count();
            if (s_std < 2.2 && mean_err < 4.5)
                || (within3 as f64 / hit_diffs.len() as f64) >= 0.85
            {
                flags.push("inhuman_hit_precision".into());
            }
        }
    }

    let acc_ratio = if total_played > 0 {
        (total_notes_hit / total_played as f64).clamp(0.0, 1.0)
    } else {
        0.0
    };
    let accuracy_pct = (acc_ratio * 10000.0).floor() / 100.0;
    let song_density = calc_song_density(&density_times, song_len_ms, playback_rate);
    let fp = calc_fp_v4(acc_ratio, misses, song_density, total_notes_hit, max_combo);

    let claimed_acc = value_to_f64_js(rep.get("accuracy")).unwrap_or(0.0);
    let claimed_misses = value_to_f64_js(rep.get("misses")).unwrap_or(0.0);
    let claimed_fp = value_to_f64_js(rep.get("points")).unwrap_or(0.0);

    let has_inputs = !presses.is_empty();
    if !notes.is_empty() && !has_inputs {
        reasons.push("missing_replay_inputs".into());
    }
    if has_inputs && notes.len() >= 10 {
        if (claimed_acc - accuracy_pct).abs() > 8.0 {
            flags.push(format!("acc_mismatch:{:.1}vs{:.1}", claimed_acc, accuracy_pct));
        }
        if claimed_misses + 6.0 < misses as f64 {
            flags.push(format!("miss_mismatch:{}vs{}", claimed_misses, misses));
        }
        if claimed_fp > fp as f64 + 25.0f64.max(fp as f64 * 0.25) {
            flags.push(format!("fp_inflated:{}vs{}", claimed_fp, fp));
        }
    }

    let hard_reject = !reasons.is_empty()
        || flags.iter().any(|f| f == "inhuman_hit_precision")
        || (flags.iter().any(|f| f.starts_with("miss_mismatch:"))
            && flags.iter().any(|f| f.starts_with("acc_mismatch:")));

    let verdict = if hard_reject {
        "flagged_reject"
    } else if !flags.is_empty() {
        "flagged_review"
    } else {
        "verified"
    };

    SimResult {
        ok: !hard_reject,
        verdict: verdict.into(),
        reasons,
        flags,
        simulated: Some(SimulatedStats {
            sicks,
            goods,
            bads,
            shits,
            misses,
            max_combo,
            score,
            accuracy: accuracy_pct,
            points: fp,
            song_density: js_round_f64_digits(song_density, 1000.0),
            effective_keys,
            note_count: notes.len(),
            playback_rate,
        }),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parity_against_node_fixture() {
        let Ok(path) = std::env::var("PARITY_FIXTURE") else {
            return;
        };
        let raw = std::fs::read_to_string(&path).expect("read PARITY_FIXTURE");
        let fx: Value = serde_json::from_str(&raw).expect("parse fixture JSON");
        let charts = fx["charts"].as_array().expect("charts array");
        assert!(!charts.is_empty(), "fixture has no charts");
        for (i, item) in charts.iter().enumerate() {
            let name = item["name"].as_str().unwrap_or("?");
            let (canon, obj) = canonicalize_chart(&item["rawChart"], 0, 0)
                .unwrap_or_else(|e| panic!("chart #{i} ({name}) canonicalize failed: {e}"));
            let hash = compute_chart_hash(&canon);
            assert_eq!(
                canon,
                item["canonical"].as_str().unwrap(),
                "canonical JSON mismatch on {name}"
            );
            assert_eq!(
                hash,
                item["hash"].as_str().unwrap(),
                "sha256 hash mismatch on {name}"
            );
            let fair = evaluate_chart_fairness(&obj, item["isBase"].as_bool().unwrap_or(false), None);
            let ef = &item["fairness"];
            assert_eq!(fair.ok, ef["ok"].as_bool().unwrap(), "fairness.ok mismatch on {name}");
            assert_eq!(
                fair.verdict,
                ef["verdict"].as_str().unwrap(),
                "fairness.verdict mismatch on {name}"
            );
            assert_eq!(
                fair.fp_multiplier,
                ef["fpMultiplier"].as_f64().unwrap(),
                "fairness.fpMultiplier mismatch on {name}"
            );
        }

        let replays = fx["replays"].as_array().expect("replays array");
        for item in replays {
            let name = item["name"].as_str().unwrap_or("?");
            let (_, obj) = canonicalize_chart(&item["rawChart"], 0, 0).expect("replay chart");
            let sim = resimulate_replay(&obj, &item["replay"]);
            let exp = &item["expected"];
            assert_eq!(sim.ok, exp["ok"].as_bool().unwrap(), "replay ok mismatch on {name}: got {:?} / {:?}", sim.reasons, sim.flags);
            assert_eq!(sim.verdict, exp["verdict"].as_str().unwrap(), "replay verdict mismatch on {name}");
            assert_eq!(sim.flags, exp["flags"].as_array().unwrap().iter().map(|v| v.as_str().unwrap().to_string()).collect::<Vec<_>>(), "replay flags mismatch on {name}");
            if let Some(st) = sim.simulated {
                let es = &exp["simulated"];
                assert_eq!(st.sicks, es["sicks"].as_i64().unwrap(), "sicks mismatch on {name}");
                assert_eq!(st.goods, es["goods"].as_i64().unwrap(), "goods mismatch on {name}");
                assert_eq!(st.bads, es["bads"].as_i64().unwrap(), "bads mismatch on {name}");
                assert_eq!(st.shits, es["shits"].as_i64().unwrap(), "shits mismatch on {name}");
                assert_eq!(st.misses, es["misses"].as_i64().unwrap(), "misses mismatch on {name}");
                assert_eq!(st.max_combo, es["maxCombo"].as_i64().unwrap(), "maxCombo mismatch on {name}");
                assert_eq!(st.score, es["score"].as_i64().unwrap(), "score mismatch on {name}");
                assert_eq!(st.accuracy, es["accuracy"].as_f64().unwrap(), "accuracy mismatch on {name}");
                assert_eq!(st.points, es["points"].as_i64().unwrap(), "points mismatch on {name}");
                assert_eq!(st.effective_keys, es["effectiveKeys"].as_i64().unwrap(), "effectiveKeys mismatch on {name}");
            }
        }
        println!(
            "PARITY OK: {} charts + {} replays matched Node.js bit-for-bit!",
            charts.len(),
            replays.len()
        );
    }
}
