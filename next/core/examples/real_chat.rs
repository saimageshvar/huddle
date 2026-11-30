//! cargo run --example real_chat — one real `claude` (haiku, low) chat turn through Call, printed.
use huddle_core::{fixtures::demo_requests, AgentEvent, Call};
use std::sync::{mpsc, Arc, Mutex};

fn main() {
    let (tx, rx) = mpsc::channel::<(u64, AgentEvent)>();
    let tx = Mutex::new(tx);
    let mut c = Call::new(1, demo_requests().remove(0), None);
    c.set_agent_sink(Arc::new(move |r, e| { let _ = tx.lock().unwrap().send((r, e)); }));
    c.send_chat(0, "Which would you pick and why? Two sentences.", "haiku", "low");
    while c.agent_busy() {
        let (r, e) = rx.recv_timeout(std::time::Duration::from_secs(120)).expect("agent timed out");
        if let AgentEvent::Tool(t) = &e { eprintln!("[tool] {t}") }
        c.handle(r, e);
    }
    let m = c.threads[0].last().unwrap();
    println!("failed={} pick={:?}\n---\n{}", m.failed, m.pick, m.text);
}
