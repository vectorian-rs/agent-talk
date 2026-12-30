use super::*;
use std::os::unix::process::CommandExt;
use std::process::{Command, Stdio};

#[cfg(target_os = "macos")]
#[test]
fn darwin_distinguishes_failed_enumeration_from_no_children() {
    let mut child = waiting_child(0);
    let pid = child.id() as pid_t;
    let parent = std::process::id() as pid_t;
    let live = platform::children(parent);
    let short = platform::list_into(platform::PROC_PPID_ONLY, parent, &mut []);
    // A previous failure must not turn a genuine empty list into an error.
    unsafe { *libc::__error() = libc::ENOMEM };
    let empty = platform::children(pid);
    child.wait().unwrap();
    assert!(live.unwrap().contains(&pid));
    assert_eq!(short.unwrap_err().raw_os_error(), Some(libc::ENOMEM));
    assert!(empty.unwrap().is_empty());
}

#[test]
fn missing_procfs_is_not_an_empty_descendant_list() {
    use std::fs;
    let mut child = waiting_child(0);
    let pid = child.id() as pid_t;
    let dir = std::env::temp_dir().join(format!("agent-talk-procfs-{pid}"));
    fs::create_dir(&dir).unwrap();
    let tasks = dir.join("task");
    let scan = || procfs::children(pid, &tasks);
    let missing_tasks = scan();
    fs::create_dir(&tasks).unwrap();
    let empty_tasks = scan();
    fs::create_dir(tasks.join("1")).unwrap();
    let missing_children = scan();
    fs::write(tasks.join("1/children"), "").unwrap();
    assert!(scan().unwrap().is_empty());
    fs::create_dir(tasks.join("2")).unwrap();
    let partial = scan();
    fs::write(tasks.join("2/children"), "42 43 ").unwrap();
    assert_eq!(scan().unwrap(), [42, 43]);
    fs::remove_dir_all(&dir).unwrap();
    child.wait().unwrap();
    for result in [missing_tasks, empty_tasks, missing_children, partial] {
        let error = ignore_gone(result.map(drop)).unwrap_err();
        assert_eq!(error.kind(), io::ErrorKind::NotFound);
    }
    assert_eq!(scan().unwrap_err().raw_os_error(), Some(libc::ESRCH));
}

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
