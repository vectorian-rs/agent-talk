#!/bin/sh
# Patches deps/anubis_mcp. `mix deps.get` runs this through the alias in mix.exs.
set -eu
cd "$(dirname "$0")/.."
patch=patches/anubis_mcp-sse-read-timeout.patch
if ! grep -qF '{<<"version">>,<<"2.2.0">>}' deps/anubis_mcp/hex_metadata.config; then
  echo 'Anubis MCP is not 2.2.0; update the SSE timeout patch before upgrading.' >&2
  exit 1
fi
if git apply --reverse --check --directory=deps/anubis_mcp "$patch" 2>/dev/null; then
  echo 'Anubis SSE timeout patch already applied.'
else
  git apply --directory=deps/anubis_mcp "$patch"
  # Mix does not notice changed dependency sources. Drop stale builds so each
  # environment recompiles Anubis from the patched source on its next run.
  rm -rf _build/*/lib/anubis_mcp
  echo 'Applied Anubis SSE timeout patch.'
fi
