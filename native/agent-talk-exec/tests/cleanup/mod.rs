use super::*;
use std::os::unix::process::CommandExt;
use std::process::{Command, Stdio};

// A fresh copy of the test binary waits for EOF. No external test program.
fn waiting_child(group: pid_t) -> Child {
    Command::new(std::env::current_exe().unwrap())
        .args([
            "--exact",
            "tree::tests::exited_identity_cannot_be_signalled",
        ])
        .env("AGENT_TALK_TEST_WAIT", "1")
        .stdin(Stdio::piped())
        .stdout(Stdio::null())
        .process_group(group)
        .spawn()
        .unwrap()
}

#[test]
fn exited_identity_cannot_be_signalled() {
    if std::env::var_os("AGENT_TALK_TEST_WAIT").is_some() {
        let _ = io::stdin().read_line(&mut String::new());
        return;
    }
    let mut child = waiting_child(0);
    let pid = child.id() as pid_t;
    let identity = Identity::open(pid).unwrap();
    identity.verify(pid).unwrap();
    child.wait().unwrap(); // closes its stdin and releases the PID
    let error = identity.verify(pid).unwrap_err();
    assert_eq!(error.raw_os_error(), Some(libc::ESRCH));
    assert_eq!(
        identity.terminate().unwrap_err().raw_os_error(),
        Some(libc::ESRCH)
    );
}

#[test]
fn permission_failure_with_a_surviving_group_member_is_not_success() {
    let mut leader = waiting_child(0);
    let group = leader.id() as pid_t;
    let mut member = waiting_child(group);
    drop(leader.stdin.take());
    // Leave the exited leader unreaped, exactly as during escalation.
    let mut info = std::mem::MaybeUninit::uninit();
    let result = unsafe {
        libc::waitid(
            libc::P_PID,
            group as _,
            info.as_mut_ptr(),
            libc::WEXITED | libc::WNOWAIT,
        )
    };
    assert_eq!(result, 0);
    assert!(member.try_wait().unwrap().is_none());
    let denied = || group_error(group, io::Error::from_raw_os_error(libc::EPERM));
    assert_eq!(denied().unwrap_err().raw_os_error(), Some(libc::EPERM));
    member.wait().unwrap();
    #[cfg(target_os = "macos")]
    denied().unwrap();
    leader.wait().unwrap();
}
