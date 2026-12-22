use std::fs::File;
use std::io::{self, Read, Write};
use std::os::fd::AsFd;
use std::process::ExitCode;

fn main() -> ExitCode {
    match serve() {
        Ok(()) => ExitCode::SUCCESS,
        Err(_) => ExitCode::FAILURE,
    }
}

fn serve() -> io::Result<()> {
    let path = std::env::args_os()
        .nth(1)
        .ok_or(io::ErrorKind::InvalidInput)?;
    let mut fifo = File::open(path)?;
    let mut requests = io::stdin().lock();
    // A File avoids stdout line buffering, including for short JSON fragments.
    let mut replies = File::from(io::stdout().as_fd().try_clone_to_owned()?);
    let mut buf = [0u8; 2 + 16 * 1024];

    // Erlang {packet, 2}: empty ready packet, then one byte per credit grant.
    replies.write_all(&[0, 0])?;
    let mut eof = false;
    loop {
        let mut request = [0; 3];
        requests.read_exact(&mut request)?;
        let credits = match request {
            [0, 1, 0] if eof => return Ok(()),
            [0, 1, _] if eof => continue, // A refill crossed the EOF packet.
            [0, 1, n] if n > 0 => n,
            _ => return Err(io::ErrorKind::InvalidData.into()),
        };
        for _ in 0..credits {
            let n = fifo.read(&mut buf[2..])?;
            buf[..2].copy_from_slice(&(n as u16).to_be_bytes());
            replies.write_all(&buf[..2 + n])?;
            if n == 0 {
                eof = true;
                break;
            }
        }
    }
}
