use nix::{sys::stat::Mode, unistd};
use rustler::{types::atom, Atom};

#[rustler::nif]
fn effective_uid() -> u32 {
    unistd::geteuid().as_raw()
}

#[rustler::nif(schedule = "DirtyIo")]
fn realpath(path: &str) -> Option<String> {
    std::fs::canonicalize(path)
        .ok()?
        .into_os_string()
        .into_string()
        .ok()
}

#[rustler::nif(schedule = "DirtyIo")]
fn mkfifo(path: &str) -> Atom {
    match unistd::mkfifo(path, Mode::S_IRUSR | Mode::S_IWUSR) {
        Ok(()) => atom::ok(),
        Err(_) => atom::error(),
    }
}

rustler::init!("Elixir.AgentTalk.OS");
