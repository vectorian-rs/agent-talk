use libc::pid_t;
use std::{io, process::Child, thread, time::Duration};

// The group leader stays unreaped until escalation so its ID cannot be reused.
pub fn stop(child: &mut Child) -> io::Result<()> {
    let pid = child.id() as pid_t;
    let nested = stop_nested(pid, pid);
    let term = signal_pid(-pid, libc::SIGTERM);
    thread::sleep(Duration::from_millis(100));
    let nested = nested.and(stop_nested(pid, pid));
    let force = signal_pid(-pid, libc::SIGKILL);
    // Darwin can return EPERM for a group containing only the exited leader.
    #[cfg(target_os = "macos")]
    if force
        .as_ref()
        .is_err_and(|e| e.kind() == io::ErrorKind::PermissionDenied)
        && child.try_wait()?.is_some()
    {
        return nested.and(term);
    }
    if force.is_err() {
        child.kill()?;
    }
    child.wait()?;
    nested.and(term).and(force)
}

fn signal_pid(pid: pid_t, signal: i32) -> io::Result<()> {
    // SAFETY: positive descendant PID or the negative of our own child's PGID.
    if unsafe { libc::kill(pid, signal) } == -1 {
        let error = io::Error::last_os_error();
        if error.raw_os_error() != Some(libc::ESRCH) {
            return Err(error);
        }
    }
    Ok(())
}

// Nested Erlang ports start their own sessions. Stop these leaves before
// terminating their parents, while the parent/child relationship is observable.
fn stop_nested(pid: pid_t, group: pid_t) -> io::Result<()> {
    let mut result = Ok(());
    for child in children(pid)? {
        result = result.and(stop_nested(child, group));
        // SAFETY: getpgid only queries the process returned by children().
        let pgid = unsafe { libc::getpgid(child) };
        if pgid == -1 {
            let error = io::Error::last_os_error();
            if error.raw_os_error() != Some(libc::ESRCH) {
                result = Err(error);
            }
        } else if pgid != group {
            result = result.and(signal_pid(child, libc::SIGKILL));
        }
    }
    result
}

#[cfg(target_os = "macos")]
fn children(pid: pid_t) -> io::Result<Vec<pid_t>> {
    let mut pids = vec![0; 32];
    loop {
        let size = size_of_val(pids.as_slice())
            .try_into()
            .map_err(io::Error::other)?;
        // SAFETY: libproc takes a byte capacity and returns a count of PIDs.
        let count = unsafe { libc::proc_listchildpids(pid, pids.as_mut_ptr().cast(), size) };
        if count < 0 {
            return Err(io::Error::other(format!(
                "children of {pid}: {}",
                io::Error::last_os_error()
            )));
        }
        if (count as usize) < pids.len() {
            pids.truncate(count as usize);
            pids.retain(|p| *p > 1);
            return Ok(pids);
        }
        pids.resize(pids.len() * 2, 0);
    }
}

#[cfg(target_os = "linux")]
fn children(pid: pid_t) -> io::Result<Vec<pid_t>> {
    use std::fs;
    let mut pids = Vec::new();
    let tasks = match fs::read_dir(format!("/proc/{pid}/task")) {
        Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(pids),
        result => result?,
    };
    for task in tasks {
        match fs::read_to_string(task?.path().join("children")) {
            Ok(list) => {
                for id in list.split_whitespace() {
                    pids.push(id.parse().map_err(io::Error::other)?);
                }
            }
            Err(e) if e.kind() == io::ErrorKind::NotFound => continue,
            Err(e) => return Err(e),
        }
    }
    Ok(pids)
}
