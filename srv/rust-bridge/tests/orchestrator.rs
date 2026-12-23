use std::io::{Read, Write};
use std::net::TcpStream;
use std::sync::{Arc, Mutex};

use serde_json::{json, Value as Json};
use synmergia_rust_bridge::{bind, handle, serve, Orchestrator};

fn state() -> (Arc<Mutex<Orchestrator>>, Arc<Mutex<u64>>) {
    (
        Arc::new(Mutex::new(Orchestrator::new())),
        Arc::new(Mutex::new(0)),
    )
}

fn post(
    orch: &Arc<Mutex<Orchestrator>>,
    seq: &Arc<Mutex<u64>>,
    path: &str,
    body: &Json,
) -> (u16, Json) {
    handle(orch, seq, "POST", path, body.to_string().as_bytes())
}

fn get(orch: &Arc<Mutex<Orchestrator>>, seq: &Arc<Mutex<u64>>, path: &str) -> (u16, Json) {
    handle(orch, seq, "GET", path, b"")
}

fn ids(value: &Json) -> Vec<String> {
    value["entity_ids"]
        .as_array()
        .unwrap()
        .iter()
        .map(|v| v.as_str().unwrap().to_string())
        .collect()
}

#[test]
fn register_then_spatial_query() {
    let (o, s) = state();
    let (status, out) = post(
        &o,
        &s,
        "/register",
        &json!({"id":"e1","spatial_vertex":3,"faction_id":7,"chunk_key":11}),
    );
    assert_eq!(status, 200);
    assert_eq!(out["id"].as_str(), Some("e1"));
    assert!(out["nsc9"].as_str().unwrap().starts_with("9-001-004-"));
    let (status, out) = get(&o, &s, "/spatial/3");
    assert_eq!(status, 200);
    assert_eq!(ids(&out), vec!["e1"]);
    assert_eq!(out["vertex"].as_i64(), Some(3));
}

#[test]
fn intersect_is_min_bucket_first() {
    let (o, s) = state();
    post(
        &o,
        &s,
        "/register",
        &json!({"id":"a","spatial_vertex":1,"faction_id":2}),
    );
    post(
        &o,
        &s,
        "/register",
        &json!({"id":"b","spatial_vertex":1,"faction_id":3}),
    );
    post(
        &o,
        &s,
        "/register",
        &json!({"id":"c","spatial_vertex":2,"faction_id":2}),
    );
    let (status, out) = post(
        &o,
        &s,
        "/intersect",
        &json!({"spatial_vertex":1,"faction_id":2}),
    );
    assert_eq!(status, 200);
    assert_eq!(out["count"].as_u64(), Some(1));
    assert_eq!(ids(&out), vec!["a"]);
    assert_eq!(out["entities"].as_array().unwrap().len(), 1);
    assert_eq!(out["entities"][0]["id"].as_str(), Some("a"));
}

#[test]
fn chunk_axis_skips_positionless() {
    let (o, s) = state();
    post(
        &o,
        &s,
        "/register",
        &json!({"id":"mover","spatial_vertex":0,"chunk_key":-1}),
    );
    post(
        &o,
        &s,
        "/register",
        &json!({"id":"seated","spatial_vertex":0,"chunk_key":42}),
    );
    let (_, out) = get(&o, &s, "/chunk/42");
    assert_eq!(ids(&out), vec!["seated"]);
    let (_, out) = get(&o, &s, "/chunk/0");
    assert!(ids(&out).is_empty());
}

#[test]
fn batch_register_and_batch_query() {
    let (o, s) = state();
    let body = json!([
        {"id":"p1","spatial_vertex":0,"faction_id":1,"chunk_key":5},
        {"id":"p2","spatial_vertex":0,"faction_id":1,"chunk_key":6},
        {"id":"p3","spatial_vertex":4,"faction_id":2,"chunk_key":5}
    ]);
    let (status, out) = post(&o, &s, "/batch_register", &body);
    assert_eq!(status, 200);
    assert_eq!(out["registered"].as_u64(), Some(3));
    assert_eq!(out["entities"].as_u64(), Some(3));
    let (status, out) = post(
        &o,
        &s,
        "/batch_query",
        &json!({"queries":[
            {"kind":"chunk","key":5},
            {"kind":"faction","f":1},
            {"kind":"intersect","spatial":0,"chunk":5}
        ]}),
    );
    assert_eq!(status, 200);
    let results = out["results"].as_array().unwrap();
    assert_eq!(results.len(), 3);
    let first: Vec<&str> = results[0]
        .as_array()
        .unwrap()
        .iter()
        .map(|v| v.as_str().unwrap())
        .collect();
    assert_eq!(first, vec!["p1", "p3"]);
    let third: Vec<&str> = results[2]
        .as_array()
        .unwrap()
        .iter()
        .map(|v| v.as_str().unwrap())
        .collect();
    assert_eq!(third, vec!["p1"]);
}

#[test]
fn unregister_removes_every_bucket() {
    let (o, s) = state();
    post(
        &o,
        &s,
        "/register",
        &json!({"id":"x","spatial_vertex":2,"faction_id":2,"chunk_key":9}),
    );
    let (status, out) = post(&o, &s, "/unregister", &json!({"id":"x"}));
    assert_eq!(status, 200);
    assert_eq!(out["removed"].as_bool(), Some(true));
    assert!(ids(&get(&o, &s, "/spatial/2").1).is_empty());
    assert!(ids(&get(&o, &s, "/faction/2").1).is_empty());
    assert!(ids(&get(&o, &s, "/chunk/9").1).is_empty());
    let (_, out) = post(&o, &s, "/unregister", &json!({"id":"x"}));
    assert_eq!(out["removed"].as_bool(), Some(false));
}

#[test]
fn health_and_stats() {
    let (o, s) = state();
    post(&o, &s, "/register", &json!({"id":"h","spatial_vertex":0}));
    let (status, out) = get(&o, &s, "/health");
    assert_eq!(status, 200);
    assert_eq!(out["status"].as_str(), Some("ok"));
    assert_eq!(out["entities"].as_u64(), Some(1));
    let (_, out) = get(&o, &s, "/stats");
    assert_eq!(out["total_entities"].as_u64(), Some(1));
    assert!(out["axes"]["1"].as_u64().unwrap() >= 1);
}

#[test]
fn defaults_and_generated_id() {
    let (o, s) = state();
    let (status, out) = post(&o, &s, "/register", &json!({}));
    assert_eq!(status, 200);
    assert!(out["id"].as_str().unwrap().starts_with("auto-"));
    assert!(out["nsc9"].as_str().unwrap().starts_with("9-001-001-"));
}

#[test]
fn http_end_to_end() {
    let (o, s) = state();
    let (listener, addr) = bind("127.0.0.1:0").expect("bind");
    let server_orch = Arc::clone(&o);
    std::thread::spawn(move || serve(listener, server_orch));

    let body = json!({"id":"wire","spatial_vertex":5,"chunk_key":77}).to_string();
    let request = format!(
        "POST /register HTTP/1.1\r\nHost: {addr}\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
        body.len()
    );
    let mut stream = TcpStream::connect(addr).expect("connect");
    stream.write_all(request.as_bytes()).unwrap();
    let mut response = String::new();
    stream.read_to_string(&mut response).unwrap();
    assert!(response.starts_with("HTTP/1.1 200"), "{response}");

    let request = format!("GET /chunk/77 HTTP/1.1\r\nHost: {addr}\r\nConnection: close\r\n\r\n");
    let mut stream = TcpStream::connect(addr).expect("connect");
    stream.write_all(request.as_bytes()).unwrap();
    let mut response = String::new();
    stream.read_to_string(&mut response).unwrap();
    assert!(response.starts_with("HTTP/1.1 200"), "{response}");
    let json_body = response.split("\r\n\r\n").nth(1).unwrap();
    let parsed: Json = serde_json::from_str(json_body).unwrap();
    let got: Vec<&str> = parsed["entity_ids"]
        .as_array()
        .unwrap()
        .iter()
        .map(|v| v.as_str().unwrap())
        .collect();
    assert_eq!(got, vec!["wire"]);
    assert_eq!(o.lock().unwrap().len(), 1);
    let _ = s;
}
