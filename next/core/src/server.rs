use crate::wire::{huddle_home, Request, Response};
use std::io::{self, BufRead, BufReader, Read, Write};
use std::net::Shutdown;
use std::os::unix::fs::PermissionsExt;
use std::os::unix::net::{UnixListener, UnixStream};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex};

/// `live` is the socket the existing huddle-hook dials; otherwise a private one per app.
pub fn socket_path(live: bool, app: &str) -> PathBuf {
    huddle_home().join(if live { "gui.sock".to_string() } else { format!("next-{app}.sock") })
}

pub enum ServerEvent {
    Arrived { id: u64, request: Request, reply: Replier },
    /// The hook went away (agent gave up, Esc, timeout). Not sent after a reply.
    Dropped { id: u64 },
}

/// Clone freely. When the last clone is dropped unsent the connection closes, so the hook falls back
/// to Claude Code's own dialog instead of hanging until its deadline.
#[derive(Clone)]
pub struct Replier {
    stream: Arc<Conn>,
    sent: Arc<AtomicBool>,
}

struct Conn(Mutex<UnixStream>);
impl Drop for Conn {
    fn drop(&mut self) { let _ = self.0.lock().unwrap().shutdown(Shutdown::Both); }
}

impl Replier {
    /// Writes one JSON line and closes the connection. False if already sent or the hook is gone.
    pub fn send(&self, r: &Response) -> bool {
        if self.sent.swap(true, Ordering::SeqCst) {
            return false;
        }
        let mut line = serde_json::to_vec(r).unwrap_or_default();
        line.push(b'\n');
        let s = self.stream.0.lock().unwrap();
        let ok = (&*s).write_all(&line).is_ok();
        let _ = s.shutdown(Shutdown::Both);
        ok
    }
}

pub fn listen(path: &Path, on: impl Fn(ServerEvent) + Send + Sync + 'static) -> io::Result<()> {
    if UnixStream::connect(path).is_ok() {
        return Err(io::Error::new(io::ErrorKind::AddrInUse, format!("another app is answering on {}", path.display())));
    }
    if let Some(dir) = path.parent() {
        std::fs::create_dir_all(dir)?;
    }
    let _ = std::fs::remove_file(path);
    let listener = UnixListener::bind(path)?;
    std::fs::set_permissions(path, std::fs::Permissions::from_mode(0o600))?;
    let on = Arc::new(on);
    let next = Arc::new(AtomicU64::new(1));
    std::thread::spawn(move || {
        for conn in listener.incoming().flatten() {
            let on = on.clone();
            let id = next.fetch_add(1, Ordering::SeqCst);
            std::thread::spawn(move || serve(conn, id, &*on));
        }
    });
    Ok(())
}

fn serve(conn: UnixStream, id: u64, on: &(dyn Fn(ServerEvent) + Send + Sync)) {
    let Ok(read_half) = conn.try_clone() else { return };
    let mut reader = BufReader::new(read_half);
    let mut line = String::new();
    if reader.read_line(&mut line).unwrap_or(0) == 0 {
        return;
    }
    // No questions or an option-less question: close, so the hook falls back to Claude Code's own dialog.
    let Ok(request) = serde_json::from_str::<Request>(line.trim_end()) else { return };
    if request.questions.is_empty() || request.questions.iter().any(|q| q.options.is_empty()) {
        return;
    }
    let reply = Replier { stream: Arc::new(Conn(Mutex::new(conn))), sent: Arc::new(AtomicBool::new(false)) };
    let sent = reply.sent.clone();
    on(ServerEvent::Arrived { id, request, reply });
    let mut sink = [0u8; 256];
    while matches!(reader.get_mut().read(&mut sink), Ok(n) if n > 0) {}
    if !sent.load(Ordering::SeqCst) {
        on(ServerEvent::Dropped { id });
    }
}

/// Client side, used by huddle-send and tests: sends a request, blocks for the reply line.
pub fn ask(path: &Path, req: &Request) -> io::Result<Option<Response>> {
    let mut s = UnixStream::connect(path)?;
    let mut line = serde_json::to_vec(req)?;
    line.push(b'\n');
    s.write_all(&line)?;
    let mut reply = String::new();
    BufReader::new(s).read_line(&mut reply)?;
    Ok(serde_json::from_str(reply.trim_end()).ok())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::mpsc;

    #[test]
    fn round_trip_and_drop() {
        let path = std::env::temp_dir().join(format!("huddle-test-{}.sock", std::process::id()));
        let (tx, rx) = mpsc::channel();
        let tx = Mutex::new(tx);
        listen(&path, move |e| { tx.lock().unwrap().send(e).unwrap(); }).unwrap();
        assert!(listen(&path, |_| {}).is_err(), "second listener must refuse");
        let req = crate::fixtures::demo_requests().remove(2);
        let p2 = path.clone();
        let client = std::thread::spawn(move || ask(&p2, &req).unwrap());
        let ServerEvent::Arrived { reply, .. } = rx.recv().unwrap() else { panic!("expected arrival") };
        assert!(reply.send(&Response { kind: "answer".into(), ..Default::default() }));
        assert!(!reply.send(&Response::default()), "second send is refused");
        assert_eq!(client.join().unwrap().unwrap().kind, "answer");
        assert!(rx.recv_timeout(std::time::Duration::from_millis(300)).is_err(), "no Dropped after a reply");

        let mut s = UnixStream::connect(&path).unwrap();
        let mut line = serde_json::to_vec(&crate::fixtures::demo_requests()[0]).unwrap();
        line.push(b'\n');
        s.write_all(&line).unwrap();
        let ServerEvent::Arrived { id, .. } = rx.recv().unwrap() else { panic!() };
        drop(s);
        let ServerEvent::Dropped { id: d } = rx.recv().unwrap() else { panic!("expected drop") };
        assert_eq!(id, d);
        let _ = std::fs::remove_file(&path);
    }
}
