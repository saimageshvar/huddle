//! huddle-send [--socket PATH] [N | file.json] — sends demo request N (default 0) or a Request JSON
//! file to a Huddle app and prints the reply line, the way the real hook would receive it.
use huddle_core::{fixtures::demo_requests, server, Request};

fn main() {
    let mut args = std::env::args().skip(1).collect::<Vec<_>>();
    let mut sock = server::socket_path(false, "rune");
    if let Some(i) = args.iter().position(|a| a == "--socket") {
        sock = args.get(i + 1).expect("--socket PATH").into();
        args.drain(i..=i + 1);
    }
    let what = args.first().cloned().unwrap_or("0".into());
    let req: Request = match what.parse::<usize>() {
        Ok(n) => demo_requests().into_iter().nth(n).expect("no such demo request"),
        Err(_) => serde_json::from_slice(&std::fs::read(&what).expect("read request file")).expect("parse request"),
    };
    match server::ask(&sock, &req) {
        Ok(Some(r)) => println!("{}", serde_json::to_string_pretty(&r).unwrap()),
        Ok(None) => { eprintln!("connection closed without a reply (cancelled)"); std::process::exit(2) }
        Err(e) => { eprintln!("{}: {e}", sock.display()); std::process::exit(1) }
    }
}
