# Cargo

Inspect workspace members, feature flags and the lockfile. Prefer the owning project task over direct Cargo commands.
When permitted, use cargo test -p for the affected package and cargo clippy for the selected targets.
Check the project toolchain first. Do not fetch dependencies or update the lockfile without permission.
