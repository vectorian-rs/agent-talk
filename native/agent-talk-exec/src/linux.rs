use super::procfs;
use libc::pid_t;
use std::{
    fs, io,
    os::fd::{AsRawFd, FromRawFd, OwnedFd},
};

pub struct Identity(OwnedFd);

impl Identity {
    pub fn open(pid: pid_t) -> io::Result<Self> {
        // SAFETY: successful pidfd_open returns a new owned descriptor.
        let fd = unsafe { libc::syscall(libc::SYS_pidfd_open, pid, 0) };
        if fd < 0 {
            return Err(io::Error::last_os_error());
        }
        Ok(Self(unsafe { OwnedFd::from_raw_fd(fd as i32) }))
    }

    pub fn verify(&self, _: pid_t) -> io::Result<()> {
        self.signal(0)
    }
    pub fn terminate(&self) -> io::Result<()> {
        self.signal(libc::SIGKILL)
    }

    fn signal(&self, signal: i32) -> io::Result<()> {
        let info = std::ptr::null::<libc::siginfo_t>();
        if unsafe {
            libc::syscall(
                libc::SYS_pidfd_send_signal,
                self.0.as_raw_fd(),
                signal,
                info,
                0,
            )
        } < 0
        {
            return Err(io::Error::last_os_error());
        }
        Ok(())
    }
}

pub fn family(pid: pid_t) -> io::Result<(pid_t, pid_t)> {
    let bytes = procfs::checked(pid, fs::read(format!("/proc/{pid}/stat")))?;
    // The parenthesized comm can contain spaces, ')' and non-UTF8 bytes.
    let stat = String::from_utf8_lossy(&bytes);
    let mut fields = stat.rsplit(')').next().unwrap().split_whitespace().skip(1);
    let mut number = || {
        fields
            .next()
            .and_then(|s| s.parse().ok())
            .ok_or_else(|| io::Error::other("invalid process stat"))
    };
    Ok((number()?, number()?))
}

pub fn children(pid: pid_t) -> io::Result<Vec<pid_t>> {
    procfs::children(pid, format!("/proc/{pid}/task").as_ref())
}
