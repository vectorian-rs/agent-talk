//! One child, one port. stdin is the owner's lifetime, never the child's input.
mod tree;

use std::ffi::CString;
use std::io::{self, Read};
use std::os::fd::AsRawFd;
use std::os::unix::ffi::OsStrExt;
use std::os::unix::process::{CommandExt, ExitStatusExt};
use std::process::{Child, Command, Stdio};
use std::time::{Duration, Instant};

fn main() {
    // Never block on the owner, even when sending a terminal frame.
    let flags = unsafe { libc::fcntl(1, libc::F_GETFL) };
    if flags < 0 || unsafe { libc::fcntl(1, libc::F_SETFL, flags | libc::O_NONBLOCK) } < 0 {
        std::process::exit(1);
    }
    let mut pending = Vec::with_capacity(16384 + 5);
    let result = run(&mut pending);
    match result {
        Ok(Some(code)) => frame(&mut pending, 1, &[code]),
        Ok(None) => frame(&mut pending, 2, &[]),
        Err(error) => frame(&mut pending, 3, error.to_string().as_bytes()),
    }
    // Finish any partial packet before the result, or fail the transport.
    if !matches!(
        forward(&mut pending, Instant::now() + Duration::from_millis(200)),
        Ok(true)
    ) {
        std::process::exit(1);
    }
}

// Erlang {packet, 4}: stdout (0), exit (1), timeout (2), error (3), stderr (4).
fn frame(buf: &mut Vec<u8>, tag: u8, data: &[u8]) {
    buf.extend(((data.len() + 1) as u32).to_be_bytes());
    buf.push(tag);
    buf.extend(data);
}

// Wait for one direction at a time: do not read another child chunk until
// the previous one is delivered. Always watch owner EOF and the same deadline.
fn watch(fd: i32, events: i16) -> libc::pollfd {
    libc::pollfd {
        fd,
        events,
        revents: 0,
    }
}

fn ready(fd: i32, events: i16, deadline: Instant) -> io::Result<bool> {
    poll(&mut [watch(0, libc::POLLIN), watch(fd, events)], deadline)
}

fn poll(fds: &mut [libc::pollfd], deadline: Instant) -> io::Result<bool> {
    loop {
        let left = deadline.saturating_duration_since(Instant::now());
        if left.is_zero() {
            return Ok(false);
        }
        let ms = left.as_millis().clamp(1, i32::MAX as u128) as i32;
        if unsafe { libc::poll(fds.as_mut_ptr(), fds.len() as _, ms) } < 0 {
            let error = io::Error::last_os_error();
            if error.kind() == io::ErrorKind::Interrupted {
                continue;
            }
            return Err(error);
        }
        if fds[0].revents != 0 {
            return Err(io::Error::other("port closed"));
        }
        if fds[1..].iter().any(|fd| fd.revents != 0) {
            return Ok(true);
        }
    }
}

fn forward(buf: &mut Vec<u8>, deadline: Instant) -> io::Result<bool> {
    while !buf.is_empty() {
        if !ready(1, libc::POLLOUT, deadline)? {
            return Ok(false);
        }
        // SAFETY: the pending bytes live through this nonblocking write.
        let n = unsafe { libc::write(1, buf.as_ptr().cast(), buf.len()) };
        if n < 0 {
            let e = io::Error::last_os_error();
            if matches!(
                e.kind(),
                io::ErrorKind::WouldBlock | io::ErrorKind::Interrupted
            ) {
                continue;
            }
            return Err(e);
        }
        buf.drain(..n as usize);
    }
    Ok(true)
}

fn run(pending: &mut Vec<u8>) -> io::Result<Option<u8>> {
    let mut args = std::env::args_os().skip(1);
    let invalid = || io::Error::other("expected timeout_ms merge|split executable [args...]");
    let ms = args
        .next()
        .and_then(|v| v.to_str()?.parse().ok())
        .ok_or_else(invalid)?;
    let (reader, writer) = io::pipe()?;
    let mut readers = vec![(0, reader)];
    let stderr = match args.next().as_deref().and_then(|v| v.to_str()) {
        Some("merge") => writer.try_clone()?,
        Some("split") => {
            let (err, sink) = io::pipe()?;
            readers.push((4, err));
            sink
        }
        _ => return Err(invalid()),
    };
    let deadline = Instant::now()
        .checked_add(Duration::from_millis(ms))
        .ok_or_else(invalid)?;
    if ms == 0 {
        return Ok(None);
    }
    let argv = args
        .map(|arg| CString::new(arg.as_bytes()))
        .collect::<Result<Vec<_>, _>>()?;
    let exe = argv.first().ok_or_else(invalid)?;
    let mut pointers: Vec<usize> = argv.iter().map(|s| s.as_ptr() as usize).collect();
    pointers.push(0);
    let mut command = Command::new(std::ffi::OsStr::from_bytes(exe.as_bytes()));
    command
        .stdin(Stdio::null())
        .stdout(writer)
        .stderr(stderr)
        .process_group(0);
    // execvp may retry ENOEXEC via a shell. Use only execv, after std has set
    // up stdio and the process group. SAFETY: argv lives through spawn; the
    // child uses only the prepared null-terminated array and async-safe calls.
    unsafe {
        command.pre_exec(move || {
            libc::execv(pointers[0] as *const _, pointers.as_ptr().cast());
            Err(io::Error::last_os_error())
        });
    }
    let mut child = command.spawn()?;
    drop(command);
    let result = monitor(&mut child, readers, pending, deadline);
    if !matches!(result, Ok(Some(_))) {
        tree::stop(&mut child)?;
    }
    result
}

fn monitor(
    child: &mut Child,
    mut readers: Vec<(u8, io::PipeReader)>,
    pending: &mut Vec<u8>,
    deadline: Instant,
) -> io::Result<Option<u8>> {
    let mut buf = [0; 16384];
    let mut fds = vec![watch(0, libc::POLLIN)];
    fds.extend(
        readers
            .iter()
            .map(|(_, r)| watch(r.as_raw_fd(), libc::POLLIN)),
    );
    // Drain both streams fairly. EOF on one pipe does not end the other.
    while fds[1..].iter().any(|fd| fd.fd >= 0) {
        if !poll(&mut fds, deadline)? {
            return Ok(None);
        }
        for (fd, (tag, reader)) in fds[1..].iter_mut().zip(&mut readers) {
            if fd.revents == 0 {
                continue;
            }
            let n = reader.read(&mut buf)?;
            if n == 0 {
                fd.fd = -1;
                continue;
            }
            frame(pending, *tag, &buf[..n]);
            if !forward(pending, deadline)? {
                return Ok(None);
            }
        }
    }
    // A program may close its output and continue running.
    while Instant::now() < deadline {
        if let Some(status) = child.try_wait()? {
            return Ok(Some(
                status
                    .code()
                    .unwrap_or_else(|| 128 + status.signal().unwrap()) as u8,
            ));
        }
        ready(
            -1,
            0,
            deadline.min(Instant::now() + Duration::from_millis(10)),
        )?;
    }
    Ok(None)
}
