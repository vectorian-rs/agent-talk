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
chmod 700 "$root"
mkdir -p "$HOME/at-demo/p1" "$HOME/at-demo/p2"
unset token
token=$(openssl rand -hex 32)
cat > "$root/config.json" <<EOF
{
  "token": "$token",
  "projects": {
    "p1": {
      "directory": "$HOME/at-demo/p1",
      "targets": {"api": ["rust"], "web": ["astro"], "infra": ["terraform"]}, "tools": ["rg"],
      "profiles": {"a1": {"executable": "/bin/cat", "args": [], "timeout_ms": 5000}}
    },
    "p2": {
      "directory": "$HOME/at-demo/p2",
      "targets": {"web": ["astro"]}, "tools": [],
      "profiles": {"a2": {"executable": "/bin/sh", "args": ["-c", "exit 1"], "env": [], "timeout_ms": 5000}}
    }
  }
}
EOF
