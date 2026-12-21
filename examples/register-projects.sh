#!/bin/sh
# Create the two README projects without replacing an existing configuration.
set -euC
umask 077
root="${HOME:?}/.config/agent-talk"
mkdir -p "$root"
dir=$(cd "$root" && pwd -P)
[ "$dir" = "$root" ] || { echo 'Use a home and configuration path without symlinks.' >&2; exit 1; }
while [ -n "$dir" ]; do
  if [ -e "$dir/.git" ] || [ -L "$dir/.git" ]; then
    echo 'Keep the private configuration outside Git worktrees.' >&2
    exit 1
  fi
  dir=${dir%/*}
done
if [ -e "$root/config.json" ]; then
  echo 'Existing JSON configuration: use mix config.migrate instead.' >&2
  exit 1
fi
chmod 700 "$root"
mkdir -p "$HOME/at-demo/p1" "$HOME/at-demo/p2"
cat > "$root/config.toml" <<EOF
[projects.p1]
directory = "$HOME/at-demo/p1"
targets = { api = ["rust"], web = ["astro"], infra = ["terraform"] }
tools = ["rg"]

[projects.p1.profiles.a1]
executable = "/bin/cat"
args = []
timeout_ms = 5000

[projects.p2]
directory = "$HOME/at-demo/p2"
targets = { web = ["astro"] }
tools = []

[projects.p2.profiles.a2]
executable = "/bin/sh"
args = ["-c", "exit 1"]
timeout_ms = 5000
EOF
