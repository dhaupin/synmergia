//! Native Rust peer of `srv/julia-bridge`: the multi-iso orchestrator.
//!
//! The wire contract is `server_lite.jl`'s, endpoint for endpoint, so
//! `MultiIsoService` reaches either sidecar by changing `MULTI_ISO_URL`:
//! `/health`, `/stats`, `/register`, `/unregister`, `/batch_register`,
//! `/batch_unregister`, `/spatial/:v`, `/faction/:f`, `/social/:s`,
//! `/chunk/:c`, `/intersect`, `/batch_query`.
//!
//! The index is the Julia design ported 1:1: one inverted index
//! (`axis -> {entity id}`), a single-axis query is a map lookup, and a
//! multi-axis query intersects the smallest bucket first (O(min)).

use std::collections::{BTreeMap, HashMap, HashSet};
use std::io::{Read, Write};
use std::net::{SocketAddr, TcpListener, TcpStream};
use std::sync::{Arc, Mutex};

use serde::Serialize;
use serde_json::{json, Value as Json};

pub const DEFAULT_PORT: u16 = 8091;
const NSC9_PREFIX: i64 = 9;
const MAX_REQUEST_BYTES: usize = 1 << 20;

pub const SPATIAL_AXIS_BASE: i64 = 1;
pub const FACTION_AXIS_BASE: i64 = 100;
pub const TEMPORAL_YEAR: i64 = 200;
pub const TEMPORAL_SEASON: i64 = 201;
pub const SOCIAL_AXIS_BASE: i64 = 300;
pub const GAME_AXIS_BASE: i64 = 400;
pub const CHUNK_AXIS_BASE: i64 = 500;

#[must_use]
pub fn spatial_axis(vertex: i64) -> i64 {
    SPATIAL_AXIS_BASE + vertex
}

#[must_use]
pub fn faction_axis(faction: i64) -> i64 {
    FACTION_AXIS_BASE + faction
}

#[must_use]
pub fn social_axis(group: i64) -> i64 {
    SOCIAL_AXIS_BASE + group
}

#[must_use]
pub fn game_axis(class: i64) -> i64 {
    GAME_AXIS_BASE + class
}

#[must_use]
pub fn chunk_axis(chunk: i64) -> i64 {
    CHUNK_AXIS_BASE + chunk
}

/// `9-AAA-BBB-CCCCCC`, the code shape the Julia bridge emits.
#[must_use]
pub fn nsc9_encode(facility: i64, axis: i64, sequence: i64) -> String {
    format!("{NSC9_PREFIX}-{facility:03}-{axis:03}-{sequence:06}")
}

/// A stable 0..1_000_000 sequence (FNV-1a). The Julia side uses
/// `hash(id * suffix)`, which is not stable across runtimes; the index is
/// the contract, not this digit.
fn nsc9_seq(id: &str, suffix: &str) -> i64 {
    let mut hash: u64 = 0xcbf2_9ce4_8422_2325;
    for byte in id.bytes().chain(suffix.bytes()) {
        hash ^= u64::from(byte);
        hash = hash.wrapping_mul(0x0000_0100_0000_01b3);
    }
    (hash % 1_000_000) as i64
}

/// A game entity registered on every axis, exactly as `orchestrator.jl`
/// builds it. `chunk_key < 0` means "no position": every axis except chunk.
#[derive(Clone, Debug, Serialize)]
pub struct Entity {
    pub id: String,
    pub facility: i64,
    pub spatial_vertex: i64,
    pub faction_id: i64,
    pub birth_year: i64,
    pub social_group: i64,
    pub game_class: i64,
    pub chunk_key: i64,
    #[serde(skip)]
    pub nsc9: HashMap<&'static str, String>,
}

impl Entity {
    #[must_use]
    #[allow(clippy::too_many_arguments)]
    pub fn new(
        id: String,
        facility: i64,
        spatial_vertex: i64,
        faction_id: i64,
        birth_year: i64,
        social_group: i64,
        game_class: i64,
        chunk_key: i64,
    ) -> Self {
        let seq = |suffix: &str| nsc9_seq(&id, suffix);
        let mut nsc9 = HashMap::new();
        nsc9.insert(
            "spatial",
            nsc9_encode(facility, spatial_axis(spatial_vertex), seq("s")),
        );
        nsc9.insert(
            "faction",
            nsc9_encode(facility, faction_axis(faction_id), seq("f")),
        );
        nsc9.insert(
            "temporal_year",
            nsc9_encode(facility, TEMPORAL_YEAR, birth_year - 1900),
        );
        nsc9.insert(
            "temporal_season",
            nsc9_encode(facility, TEMPORAL_SEASON, birth_year % 4),
        );
        nsc9.insert(
            "social",
            nsc9_encode(facility, social_axis(social_group), seq("o")),
        );
        nsc9.insert(
            "game",
            nsc9_encode(facility, game_axis(game_class), seq("g")),
        );
        Self {
            id,
            facility,
            spatial_vertex,
            faction_id,
            birth_year,
            social_group,
            game_class,
            chunk_key,
            nsc9,
        }
    }
}

/// One multi-axis query. Absent axes do not constrain.
#[derive(Clone, Debug, Default)]
pub struct Query {
    pub spatial: Option<i64>,
    pub faction: Option<i64>,
    pub social: Option<i64>,
    pub chunk: Option<i64>,
}

impl Query {
    #[must_use]
    pub fn from_json(value: &Json) -> Self {
        let pick = |a: &str, b: &str| {
            value
                .get(a)
                .and_then(Json::as_i64)
                .or_else(|| value.get(b).and_then(Json::as_i64))
        };
        Self {
            spatial: pick("spatial_vertex", "spatial"),
            faction: pick("faction_id", "faction"),
            social: pick("social_group", "social"),
            chunk: pick("chunk_key", "chunk"),
        }
    }
}

/// The inverted index: axis number -> entity ids, plus the entity table.
#[derive(Default)]
pub struct Orchestrator {
    by_axis: HashMap<i64, HashSet<String>>,
    entities: HashMap<String, Entity>,
}

impl Orchestrator {
    #[must_use]
    pub fn new() -> Self {
        Self::default()
    }

    pub fn register(&mut self, entity: Entity) {
        for axis in [
            spatial_axis(entity.spatial_vertex),
            faction_axis(entity.faction_id),
            social_axis(entity.social_group),
            game_axis(entity.game_class),
            TEMPORAL_YEAR,
            TEMPORAL_SEASON,
        ] {
            self.by_axis
                .entry(axis)
                .or_default()
                .insert(entity.id.clone());
        }
        if entity.chunk_key >= 0 {
            self.by_axis
                .entry(chunk_axis(entity.chunk_key))
                .or_default()
                .insert(entity.id.clone());
        }
        self.entities.insert(entity.id.clone(), entity);
    }

    pub fn unregister(&mut self, id: &str) -> bool {
        if self.entities.remove(id).is_none() {
            return false;
        }
        for bucket in self.by_axis.values_mut() {
            bucket.remove(id);
        }
        true
    }

    #[must_use]
    pub fn bucket(&self, axis: i64) -> HashSet<String> {
        self.by_axis.get(&axis).cloned().unwrap_or_default()
    }

    #[must_use]
    pub fn intersect(&self, query: &Query) -> HashSet<String> {
        let mut sets: Vec<HashSet<String>> = Vec::new();
        if let Some(vertex) = query.spatial {
            sets.push(self.bucket(spatial_axis(vertex)));
        }
        if let Some(faction) = query.faction {
            sets.push(self.bucket(faction_axis(faction)));
        }
        if let Some(social) = query.social {
            sets.push(self.bucket(social_axis(social)));
        }
        if let Some(chunk) = query.chunk {
            sets.push(self.bucket(chunk_axis(chunk)));
        }
        if sets.is_empty() {
            return self.entities.keys().cloned().collect();
        }
        sets.sort_by_key(HashSet::len);
        let mut result = sets[0].clone();
        for set in &sets[1..] {
            result.retain(|id| set.contains(id));
            if result.is_empty() {
                break;
            }
        }
        result
    }

    #[must_use]
    pub fn entity(&self, id: &str) -> Option<&Entity> {
        self.entities.get(id)
    }

    #[must_use]
    pub fn len(&self) -> usize {
        self.entities.len()
    }

    #[must_use]
    pub fn is_empty(&self) -> bool {
        self.entities.is_empty()
    }

    #[must_use]
    pub fn axis_sizes(&self) -> BTreeMap<i64, usize> {
        self.by_axis
            .iter()
            .map(|(axis, bucket)| (*axis, bucket.len()))
            .collect()
    }
}

#[derive(Debug, Default, serde::Deserialize)]
struct RegisterBody {
    #[serde(default)]
    id: Option<String>,
    #[serde(default)]
    facility: Option<i64>,
    #[serde(default)]
    spatial_vertex: Option<i64>,
    #[serde(default)]
    faction_id: Option<i64>,
    #[serde(default)]
    birth_year: Option<i64>,
    #[serde(default)]
    social_group: Option<i64>,
    #[serde(default)]
    game_class: Option<i64>,
    #[serde(default)]
    chunk_key: Option<i64>,
}

impl RegisterBody {
    fn into_entity(self, fallback_id: String) -> Entity {
        Entity::new(
            self.id.filter(|s| !s.is_empty()).unwrap_or(fallback_id),
            self.facility.unwrap_or(1),
            self.spatial_vertex.unwrap_or(0),
            self.faction_id.unwrap_or(0),
            self.birth_year.unwrap_or(2026),
            self.social_group.unwrap_or(0),
            self.game_class.unwrap_or(0),
            self.chunk_key.unwrap_or(-1),
        )
    }
}

fn sorted(set: HashSet<String>) -> Vec<String> {
    let mut ids: Vec<String> = set.into_iter().collect();
    ids.sort();
    ids
}

fn generated_id(seq: &mut u64) -> String {
    *seq += 1;
    let nanos = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map_or(0, |d| d.as_nanos());
    format!("auto-{nanos}-{seq}")
}

fn bad_body(message: &str) -> (u16, Json) {
    (400, json!({"error": message}))
}

/// One request in, one `(status, body)` out.
pub fn handle(
    orch: &Arc<Mutex<Orchestrator>>,
    seq: &Arc<Mutex<u64>>,
    method: &str,
    target: &str,
    raw_body: &[u8],
) -> (u16, Json) {
    let target = target.split('?').next().unwrap_or(target);
    let body = String::from_utf8_lossy(raw_body);
    let parsed: Json = serde_json::from_str(body.trim()).unwrap_or(Json::Null);

    if target == "/health" {
        let orch = orch.lock().unwrap();
        return (200, json!({"status": "ok", "entities": orch.len()}));
    }
    if target == "/stats" {
        let orch = orch.lock().unwrap();
        let axes: BTreeMap<String, usize> = orch
            .axis_sizes()
            .into_iter()
            .map(|(axis, count)| (axis.to_string(), count))
            .collect();
        return (200, json!({"total_entities": orch.len(), "axes": axes}));
    }
    if target == "/register" && method == "POST" {
        let Ok(register) = serde_json::from_value::<RegisterBody>(parsed) else {
            return bad_body("bad body");
        };
        let mut orch = orch.lock().unwrap();
        let mut seq = seq.lock().unwrap();
        let entity = register.into_entity(generated_id(&mut seq));
        let id = entity.id.clone();
        let nsc9 = entity.nsc9.get("spatial").cloned().unwrap_or_default();
        orch.register(entity);
        return (200, json!({"id": id, "nsc9": nsc9}));
    }
    if target == "/unregister" && method == "POST" {
        let id = parsed
            .get("id")
            .and_then(Json::as_str)
            .unwrap_or("")
            .to_string();
        let removed = orch.lock().unwrap().unregister(&id);
        return (200, json!({"id": id, "removed": removed}));
    }
    if target == "/batch_register" && method == "POST" {
        let Json::Array(items) = parsed else {
            return bad_body("body must be a JSON array");
        };
        let mut registered = 0;
        let mut orch = orch.lock().unwrap();
        let mut seq = seq.lock().unwrap();
        for item in items {
            let Ok(register) = serde_json::from_value::<RegisterBody>(item) else {
                continue;
            };
            orch.register(register.into_entity(generated_id(&mut seq)));
            registered += 1;
        }
        return (
            200,
            json!({"registered": registered, "entities": orch.len()}),
        );
    }
    if target == "/batch_unregister" && method == "POST" {
        let Json::Array(items) = parsed else {
            return bad_body("body must be a JSON array");
        };
        let mut removed = 0;
        let mut orch = orch.lock().unwrap();
        for item in items {
            let id = match item {
                Json::String(id) => id,
                Json::Object(_) => item
                    .get("id")
                    .and_then(Json::as_str)
                    .unwrap_or("")
                    .to_string(),
                _ => String::new(),
            };
            if !id.is_empty() && orch.unregister(&id) {
                removed += 1;
            }
        }
        return (200, json!({"removed": removed, "entities": orch.len()}));
    }
    if let Some((kind, value)) = target
        .strip_prefix('/')
        .and_then(|rest| rest.split_once('/'))
    {
        let Ok(number) = value.parse::<i64>() else {
            return bad_body("bad axis value");
        };
        let orch = orch.lock().unwrap();
        let (key, ids) = match kind {
            "spatial" => ("vertex", orch.bucket(spatial_axis(number))),
            "faction" => ("faction_id", orch.bucket(faction_axis(number))),
            "social" => ("social_group", orch.bucket(social_axis(number))),
            "chunk" => ("chunk_key", orch.bucket(chunk_axis(number))),
            _ => return (404, json!({"error": format!("Not found: {target}")})),
        };
        let mut out = serde_json::Map::new();
        out.insert(key.to_string(), json!(number));
        out.insert("entity_ids".to_string(), json!(sorted(ids)));
        return (200, Json::Object(out));
    }
    if target == "/intersect" && method == "POST" {
        let query = Query::from_json(&parsed);
        let orch = orch.lock().unwrap();
        let ids = sorted(orch.intersect(&query));
        let count = ids.len();
        let entities: Vec<&Entity> = ids.iter().filter_map(|id| orch.entity(id)).collect();
        return (
            200,
            json!({"count": count, "entity_ids": ids, "entities": entities}),
        );
    }
    if target == "/batch_query" && method == "POST" {
        let specs = parsed.get("queries").cloned().unwrap_or(Json::Null);
        let Json::Array(specs) = specs else {
            return bad_body("queries must be an array");
        };
        let orch = orch.lock().unwrap();
        let results: Vec<Json> = specs
            .iter()
            .map(|spec| {
                let kind = spec.get("kind").and_then(Json::as_str).unwrap_or("chunk");
                let ids = match kind {
                    "chunk" => orch.bucket(chunk_axis(
                        spec.get("key").and_then(Json::as_i64).unwrap_or(-1),
                    )),
                    "spatial" => orch.bucket(spatial_axis(
                        spec.get("v").and_then(Json::as_i64).unwrap_or(0),
                    )),
                    "faction" => orch.bucket(faction_axis(
                        spec.get("f").and_then(Json::as_i64).unwrap_or(0),
                    )),
                    "social" => orch.bucket(social_axis(
                        spec.get("s").and_then(Json::as_i64).unwrap_or(0),
                    )),
                    "intersect" => orch.intersect(&Query::from_json(spec)),
                    _ => HashSet::new(),
                };
                json!(sorted(ids))
            })
            .collect();
        return (200, json!({"results": results}));
    }
    (404, json!({"error": format!("Not found: {target}")}))
}

pub fn bind(addr: &str) -> std::io::Result<(TcpListener, SocketAddr)> {
    let listener = TcpListener::bind(addr)?;
    let local = listener.local_addr()?;
    Ok((listener, local))
}

pub fn serve(listener: TcpListener, orch: Arc<Mutex<Orchestrator>>) {
    let seq = Arc::new(Mutex::new(0u64));
    for stream in listener.incoming().flatten() {
        let orch = Arc::clone(&orch);
        let seq = Arc::clone(&seq);
        std::thread::spawn(move || {
            let _ = handle_connection(stream, &orch, &seq);
        });
    }
}

fn handle_connection(
    mut stream: TcpStream,
    orch: &Arc<Mutex<Orchestrator>>,
    seq: &Arc<Mutex<u64>>,
) -> std::io::Result<()> {
    let mut buf = Vec::with_capacity(4096);
    let mut chunk = [0u8; 4096];
    loop {
        let n = stream.read(&mut chunk)?;
        if n == 0 {
            break;
        }
        buf.extend_from_slice(&chunk[..n]);
        if buf.windows(4).any(|w| w == b"\r\n\r\n") || buf.len() > MAX_REQUEST_BYTES {
            break;
        }
    }
    let header_end = buf
        .windows(4)
        .position(|w| w == b"\r\n\r\n")
        .map(|i| i + 4)
        .unwrap_or(buf.len());
    let head = String::from_utf8_lossy(&buf[..header_end]);
    let mut lines = head.lines();
    let request_line = lines.next().unwrap_or("");
    let mut parts = request_line.split_whitespace();
    let method = parts.next().unwrap_or("GET");
    let target = parts.next().unwrap_or("/");
    let content_length = lines
        .filter_map(|line| line.split_once(':'))
        .find(|(key, _)| key.eq_ignore_ascii_case("content-length"))
        .and_then(|(_, value)| value.trim().parse::<usize>().ok())
        .unwrap_or(0);
    let mut body = buf[header_end..].to_vec();
    while body.len() < content_length {
        let n = stream.read(&mut chunk)?;
        if n == 0 {
            break;
        }
        body.extend_from_slice(&chunk[..n]);
    }
    let body = &body[..body.len().min(content_length)];
    let (status, payload) = handle(orch, seq, method, target, body);
    let text = payload.to_string();
    let reason = match status {
        200 => "OK",
        400 => "Bad Request",
        404 => "Not Found",
        _ => "Internal Server Error",
    };
    let response = format!(
        "HTTP/1.1 {status} {reason}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{}",
        text.len(),
        text
    );
    stream.write_all(response.as_bytes())?;
    stream.flush()
}
