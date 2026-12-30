use super::{Identity, pid_t};
use std::{fs, io, path::Path};

// ENOENT alone does not prove that the process exited. Only ESRCH from
// the identity check can turn a missing interface into a benign race.
pub fn checked<T>(pid: pid_t, result: io::Result<T>) -> io::Result<T> {
    match result {
        Err(e) if e.kind() == io::ErrorKind::NotFound => {
            Identity::open(pid)?;
            Err(io::Error::new(
                e.kind(),
                format!("procfs descendant discovery unavailable for PID {pid}"),
            ))
        }
        other => other,
    }
}

pub fn children(pid: pid_t, dir: &Path) -> io::Result<Vec<pid_t>> {
    checked(pid, scan(dir))
}

fn scan(dir: &Path) -> io::Result<Vec<pid_t>> {
    let mut pids = Vec::new();
    let mut scanned = false;
    for task in fs::read_dir(dir)? {
        let thread = task?.path();
        let list = match fs::read_to_string(thread.join("children")) {
            // A single thread can exit during enumeration.
            Err(e) if e.kind() == io::ErrorKind::NotFound && !thread.try_exists()? => continue,
            result => result?,
        };
        scanned = true;
        for id in list.split_whitespace() {
            pids.push(id.parse().map_err(io::Error::other)?);
        }
    }
    if !scanned {
        return Err(io::ErrorKind::NotFound.into());
    }
    Ok(pids)
}
