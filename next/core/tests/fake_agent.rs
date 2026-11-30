use huddle_core::{fixtures::demo_requests, AgentEvent, Call};
use std::sync::{mpsc, Arc, Mutex};

#[test]
fn fake_agent_streams_and_suggests() {
    std::env::set_var("HUDDLE_FAKE_AGENT", "1");
    let (tx, rx) = mpsc::channel::<(u64, AgentEvent)>();
    let tx = Mutex::new(tx);
    let mut c = Call::new(1, demo_requests().remove(0), None);
    c.set_agent_sink(Arc::new(move |r, e| { let _ = tx.lock().unwrap().send((r, e)); }));
    c.send_chat(0, "what would you pick?", "sonnet", "low");
    while c.agent_busy() {
        let (r, e) = rx.recv_timeout(std::time::Duration::from_secs(5)).unwrap();
        c.handle(r, e);
    }
    let reply = c.threads[0].last().unwrap();
    assert!(!reply.live && reply.text.contains("question 1") && !reply.text.contains("PICK"));
    let pick = reply.pick.clone().expect("suggestion");
    c.apply_pick(&pick);
    assert!(c.answered(0));
    c.draft_note(0, "sonnet", "low");
    while c.agent_busy() { let (r, e) = rx.recv().unwrap(); c.handle(r, e); }
    assert!(c.q[0].drafted && !c.q[0].note.is_empty());
}

#[test]
fn two_asks_in_flight_route_to_their_own_bubbles() {
    std::env::set_var("HUDDLE_FAKE_AGENT", "1");
    let (tx, rx) = mpsc::channel::<(u64, AgentEvent)>();
    let tx = Mutex::new(tx);
    let mut c = Call::new(1, demo_requests().remove(0), None);
    c.set_agent_sink(Arc::new(move |r, e| { let _ = tx.lock().unwrap().send((r, e)); }));
    c.send_chat(0, "first", "sonnet", "low");
    c.send_chat(0, "second", "sonnet", "low");
    while c.agent_busy() {
        let (r, e) = rx.recv_timeout(std::time::Duration::from_secs(5)).unwrap();
        c.handle(r, e);
    }
    let t = &c.threads[0];
    assert_eq!(t.len(), 4);
    assert!(t[0].mine && !t[1].mine && t[2].mine && !t[3].mine);
    assert!(t[1].text.contains("question 1") && t[3].text.contains("question 1"));
    assert!(t[1].text.len() == t[3].text.len(), "each bubble got exactly one reply");
}
