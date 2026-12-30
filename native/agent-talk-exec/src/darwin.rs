use libc::{mach_port_t, pid_t};
use std::io;

// Public Mach and libproc interfaces missing from the libc crate.
unsafe extern "C" {
    static mach_task_self_: mach_port_t;
    fn task_name_for_pid(owner: mach_port_t, pid: pid_t, name: *mut mach_port_t) -> i32;
    fn mach_port_deallocate(owner: mach_port_t, name: mach_port_t) -> i32;
    fn proc_signal_with_audittoken(token: *const [u32; 8], signal: i32) -> i32;
}

pub struct Identity([u32; 8]);

impl Identity {
    pub fn open(pid: pid_t) -> io::Result<Self> {
        const TASK_AUDIT_TOKEN: u32 = 15;
        let mut token = [0; 8];
        let mut count = 8;
        let mut port = 0;
        // SAFETY: task_info writes at most count 32-bit words. Release the
        // task name immediately; the audit token includes the PID version.
        unsafe {
            let owner = mach_task_self_;
            if task_name_for_pid(owner, pid, &mut port) == 0 {
                let code = libc::task_info(
                    port,
                    TASK_AUDIT_TOKEN,
                    token.as_mut_ptr().cast(),
                    &mut count,
                );
                if mach_port_deallocate(owner, port) != 0 {
                    return Err(io::Error::other("cannot release task name"));
                }
                if code == 0 && count == 8 {
                    return Ok(Self(token));
                }
            }
        }
        family(pid)?; // Distinguish an exited process from a denied live one.
        Err(io::Error::other(format!(
            "cannot identify descendant {pid}"
        )))
    }

    pub fn verify(&self, pid: pid_t) -> io::Result<()> {
        if Self::open(pid)?.0 == self.0 {
            Ok(())
        } else {
            Err(io::Error::from_raw_os_error(libc::ESRCH))
        }
    }

    pub fn terminate(&self) -> io::Result<()> {
        // libproc returns an errno, including ESRCH on PID version mismatch.
        match unsafe { proc_signal_with_audittoken(&self.0, libc::SIGKILL) } {
            0 => Ok(()),
            e => Err(io::Error::from_raw_os_error(e)),
        }
    }
}

pub fn family(pid: pid_t) -> io::Result<(pid_t, pid_t)> {
    let mut info = std::mem::MaybeUninit::<libc::proc_bsdshortinfo>::uninit();
    let size = size_of_val(&info) as i32;
    // SAFETY: read the requested struct only on a full result.
    unsafe {
        if libc::proc_pidinfo(
            pid,
            libc::PROC_PIDT_SHORTBSDINFO,
            0,
            info.as_mut_ptr().cast(),
            size,
        ) != size
        {
            return Err(io::Error::last_os_error());
        }
        let info = info.assume_init();
        if info.pbsi_status == libc::SZOMB {
            return Err(io::Error::from_raw_os_error(libc::ESRCH));
        }
        Ok((info.pbsi_ppid as pid_t, info.pbsi_pgid as pid_t))
    }
}

pub(super) const PROC_PPID_ONLY: u32 = 6;

pub fn children(pid: pid_t) -> io::Result<Vec<pid_t>> {
    list(PROC_PPID_ONLY, pid)
}

// Darwin may return EPERM even for an unreaped, exited group leader. Check
// every group member rather than inferring group death from the leader.
pub fn empty(group: pid_t) -> io::Result<bool> {
    const PROC_PGRP_ONLY: u32 = 2;
    let members = list(PROC_PGRP_ONLY, group)?;
    // Even the zombie leader must be listed; never trust an empty query.
    if !members.contains(&group) {
        return Ok(false);
    }
    for pid in members {
        match family(pid) {
            Ok((_, current)) if current == group => return Ok(false),
            Ok(_) => (),
            Err(e) => super::ignore_gone(Err(e))?,
        }
    }
    Ok(true)
}

fn list(kind: u32, id: pid_t) -> io::Result<Vec<pid_t>> {
    let mut pids = vec![0; 32];
    loop {
        let count = list_into(kind, id, &mut pids)?;
        if count < pids.len() {
            pids.truncate(count);
            pids.retain(|p| *p > 1);
            return Ok(pids);
        }
        pids.resize(pids.len() * 2, 0);
    }
}

pub(super) fn list_into(kind: u32, id: pid_t, pids: &mut [pid_t]) -> io::Result<usize> {
    let size = size_of_val(pids).try_into().map_err(io::Error::other)?;
    // Darwin also returns zero on failure. Clear thread-local errno before
    // the call so an empty result cannot inherit an earlier error.
    // SAFETY: the slice covers size bytes and __error points to this thread's errno.
    let (bytes, error) = unsafe {
        let errno = libc::__error();
        *errno = 0;
        let bytes = libc::proc_listpids(kind, id as u32, pids.as_mut_ptr().cast(), size);
        (bytes, *errno)
    };
    if bytes < 0 || (bytes == 0 && error != 0) {
        return Err(io::Error::from_raw_os_error(error));
    }
    Ok(bytes as usize / size_of::<pid_t>())
}
