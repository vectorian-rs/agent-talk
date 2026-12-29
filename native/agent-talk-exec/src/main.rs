//! One child, one port. stdin is the owner's lifetime, never the child's input.
mod tree;

use std::io::{self, Read, Write};
use std::os::fd::AsRawFd;
use std::os::unix::process::{CommandExt, ExitStatusExt};
use std::process::{Child, Command, Stdio};
use std::time::{Duration, Instant};

// Erlang {packet, 4}: opaque bytes, child exit, timeout, or supervisor error.
fn send(tag: u8, data: &[u8]) -> io::Result<()> {
    let mut out = io::stdout().lock();
    out.write_all(&((data.len() + 1) as u32).to_be_bytes())?;
    out.write_all(&[tag])?;
    out.write_all(data)?;
    out.flush()
}

fn main() {
    let result = match run() {
        Ok(Some(code)) => send(1, &[code]),
        Ok(None) => send(2, &[]),
        Err(error) => send(3, error.to_string().as_bytes()),
    };
    if result.is_err() {
        std::process::exit(1);
    }
}

fn run() -> io::Result<Option<u8>> {
    let mut args = std::env::args_os().skip(1);
    let invalid = || io::Error::other("expected timeout_ms merge|inherit executable [args...]");
    let ms = args
        .next()
        .and_then(|v| v.to_str()?.parse().ok())
        .ok_or_else(invalid)?;
    let (mut reader, writer) = io::pipe()?;
    let stderr = match args.next().as_deref().and_then(|v| v.to_str()) {
        Some("merge") => Stdio::from(writer.try_clone()?),
        Some("inherit") => Stdio::inherit(),
        _ => return Err(invalid()),
    };
    let start = Instant::now();
    let limit = Duration::from_millis(ms);
    if limit.is_zero() {
        return Ok(None);
    }
    let mut child = Command::new(args.next().ok_or_else(invalid)?)
        .args(args)
        .stdin(Stdio::null())
        .stdout(writer)
        .stderr(stderr)
        .process_group(0)
        .spawn()?;

    let result = monitor(&mut child, &mut reader, start, limit);
    if !matches!(result, Ok(Some(_))) {
        tree::stop(&mut child)?;
    }
    result
}

fn monitor(
    child: &mut Child,
    reader: &mut io::PipeReader,
    start: Instant,
    limit: Duration,
) -> io::Result<Option<u8>> {
    let watch = |fd| libc::pollfd {
        fd,
        events: libc::POLLIN,
        revents: 0,
    };
    let mut fds = [watch(0), watch(reader.as_raw_fd())];
    let mut buf = [0; 16384];
    loop {
        let left = limit.saturating_sub(start.elapsed());
        if left.is_zero() {
            return Ok(None);
        }
        let mut ms = left.as_millis().min(i32::MAX as u128) as i32;
        if fds[1].fd < 0 {
            // A program may close its output and continue running.
            if let Some(status) = child.try_wait()? {
                return Ok(Some(
                    status
                        .code()
                        .unwrap_or_else(|| 128 + status.signal().unwrap())
                        as u8,
                ));
            }
            ms = ms.min(10);
        }
        // SAFETY: both entries remain live and writable for the duration of poll.
        if unsafe { libc::poll(fds.as_mut_ptr(), 2, ms) } < 0 {
            let error = io::Error::last_os_error();
            if error.kind() == io::ErrorKind::Interrupted {
                continue;
            }
            return Err(error);
        }
        if fds[0].revents != 0 {
            return Err(io::Error::other("port closed"));
        }
        if fds[1].revents != 0 {
            let n = reader.read(&mut buf)?;
            if n == 0 {
                fds[1].fd = -1;
            } else {
                send(0, &buf[..n])?;
            }
        }
    }
}
