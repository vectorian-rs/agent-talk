use libc::pid_t;
use std::{io, process::Child, thread, time::Duration};

#[cfg_attr(target_os = "macos", path = "darwin.rs")]
#[cfg_attr(target_os = "linux", path = "linux.rs")]
mod platform;
use platform::Identity;

#[cfg(any(target_os = "linux", test))]
#[path = "procfs.rs"]
mod procfs;

#[cfg(test)]
#[path = "../tests/cleanup/mod.rs"]
mod tests;

// The group leader stays unreaped until escalation so its ID cannot be reused.
pub fn stop(child: &mut Child) -> io::Result<()> {
    let pid = child.id() as pid_t;
    let nested = stop_nested(pid, pid, None);
    let term = signal_group(pid, libc::SIGTERM);
    thread::sleep(Duration::from_millis(100));
    let nested = nested.and(stop_nested(pid, pid, None));
    let force = signal_group(pid, libc::SIGKILL);
    if force.is_err() {
        child.kill()?;
    }
    child.wait()?;
    nested.and(term).and(force)
}

fn signal_group(group: pid_t, signal: i32) -> io::Result<()> {
    // Only the unreaped child's group is ever signalled by number.
    if unsafe { libc::kill(-group, signal) } == 0 {
        return Ok(());
    }
    group_error(group, io::Error::last_os_error())
}

fn group_error(_group: pid_t, error: io::Error) -> io::Result<()> {
    #[cfg(target_os = "macos")]
    if error.raw_os_error() == Some(libc::EPERM) && platform::empty(_group)? {
        return Ok(());
    }
    ignore_gone(Err(error))
}

fn ignore_gone(result: io::Result<()>) -> io::Result<()> {
    match result {
        Err(e) if e.raw_os_error() == Some(libc::ESRCH) => Ok(()),
        other => other,
    }
}

// Nested Erlang ports start their own sessions. Pin each candidate first,
// then check parentage and the parent's identity before following that edge.
fn stop_nested(pid: pid_t, group: pid_t, parent: Option<&Identity>) -> io::Result<()> {
    let mut result = Ok(());
    for child in platform::children(pid)? {
        let stop = || {
            let handle = Identity::open(child)?;
            let (ppid, pgid) = platform::family(child)?;
            if ppid != pid {
                return Ok(());
            }
            handle.verify(child)?; // the family query used a numeric PID
            if let Some(parent) = parent {
                parent.verify(pid)?;
            }
            let nested = stop_nested(child, group, Some(&handle));
            if pgid == group {
                nested
            } else {
                nested.and(handle.terminate())
            }
        };
        result = result.and(ignore_gone(stop()));
    }
    result
}
