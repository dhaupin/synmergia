use std::sync::{Arc, Mutex};

use synmergia_rust_bridge::{bind, serve, Orchestrator, DEFAULT_PORT};

fn main() {
    let mut port = DEFAULT_PORT;
    let mut args = std::env::args().skip(1);
    while let Some(arg) = args.next() {
        match arg.as_str() {
            "--port" => port = args.next().and_then(|v| v.parse().ok()).unwrap_or(port),
            "--help" | "-h" => {
                println!("synmergia-rust-bridge [--port {DEFAULT_PORT}]");
                return;
            }
            other => {
                eprintln!("unknown argument '{other}'");
                std::process::exit(2);
            }
        }
    }
    let orch = Arc::new(Mutex::new(Orchestrator::new()));
    let (listener, addr) = bind(&format!("127.0.0.1:{port}")).expect("bind");
    println!("synmergia-rust-bridge listening on http://{addr}");
    serve(listener, orch);
}
