#!/usr/bin/env -S bun --no-env-file --config=/dev/null
import { join } from "node:path";

function usage(): never {
  console.error(`agent-talk [--pi-json] track PROJECT AGENT TASK -- COMMAND [ARG...]
agent-talk show ATTEMPT
agent-talk assess ATTEMPT verified|failed
agent-talk compose STAGE [PART...]
agent-talk [--pi-json] run PROJECT AGENT TASK STAGE [PART...] -- COMMAND [ARG...] < task.md`);
  process.exit(64);
}

const port = process.env.AGENT_TALK_PORT || "4737";
if (!/^\d{1,5}$/.test(port) || Number(port) < 1 || Number(port) > 65535) usage();

async function post(path: string, data: unknown) {
  const response = await fetch(`http://127.0.0.1:${port}/${path}`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(data),
    signal: AbortSignal.timeout(5000),
    redirect: "error",
    proxy: false,
  });
  if (!response.ok) throw new Error(`${path}: HTTP ${response.status}`);
  return response.json();
}

async function readPi(stream: ReadableStream<Uint8Array>) {
  const path = join(import.meta.dir, "../lib/agent_talk/pi.ex");
  const reader = Bun.spawn(["elixir", "--erl", "+S 2:2", "-r", path, "-e", "AgentTalk.Pi.run()"], {
    stdin: "pipe", stdout: "pipe", stderr: "inherit",
  });
  const result = new Response(reader.stdout).text();
  // Continue draining the command if the reader stops early.
  let writing = true;
  for await (const chunk of stream) {
    if (!writing) continue;
    try {
      reader.stdin.write(chunk);
      await reader.stdin.flush();
    } catch {
      writing = false;
    }
  }
  if (writing) await reader.stdin.end();
  if ((await reader.exited) !== 0 || !writing) throw new Error("Pi reader failed");
  const { metrics, answer } = JSON.parse(await result);
  await Bun.write(Bun.stdout, answer);
  return metrics;
}

async function main(args: string[]) {
  const pi = args[0] === "--pi-json";
  if (pi) args.shift();
  const [mode, ...rest] = args;
  if (mode !== "track" && mode !== "run") {
    if (pi) usage();
    if (mode === "show" && rest.length === 1) console.log(JSON.stringify(await post(mode, { id: rest[0] })));
    else if (mode === "compose" && rest.length) console.log(JSON.stringify(await post(mode, rest)));
    else if (mode === "assess" && rest.length === 2) await post(mode, { id: rest[0], outcome: rest[1] });
    else usage();
    return 0;
  }

  const sep = rest.indexOf("--", 3);
  const run = mode === "run";
  if ((run ? sep < 4 : sep !== 3) || sep === rest.length - 1) usage();
  if (pi && !Bun.which("elixir")) throw new Error("Pi metrics require Elixir");
  if (run && process.stdin.isTTY) usage();
  const task = run ? await Bun.stdin.text() : "";
  if (run && !task.trim()) usage();
  const pin = run ? process.env.AGENT_TALK_PIN || "" : "";
  const { id, prompt } = await post("start", { labels: rest.slice(0, 3), parts: rest.slice(3, sep), pin });
  if (!/^[a-f0-9]{32}$/.test(id) || typeof prompt !== "string") throw new Error("Invalid start response");
  console.error(`attempt ${id}`);
  if (pin && new Bun.CryptoHasher("sha256").update(prompt).digest("hex") !== pin) {
    console.error("Prompt digest mismatch");
    return 65;
  }

  const stdin = run ? new Blob([prompt, "\n# Task\n\n", task, task.endsWith("\n") ? "" : "\n"]) : "inherit";
  let child;
  try {
    child = Bun.spawn(rest.slice(sep + 1), { stdin, stdout: pi ? "pipe" : "inherit", stderr: "inherit" });
  } catch (error) {
    const code = error instanceof Error && "code" in error && error.code === "ENOENT" ? 127 : 126;
    console.error("Cannot start command");
    return finish(id, code);
  }
  let metrics;
  if (child.stdout) {
    try {
      metrics = await readPi(child.stdout);
    } catch {
      console.error("Pi reader failed. Metrics unavailable.");
      if (!child.stdout.locked) await child.stdout.pipeTo(new WritableStream());
    }
  }
  return finish(id, await child.exited, metrics);
}

async function finish(id: string, code: number, metrics?: unknown) {
  try {
    await post("finish", { id, code, pi: metrics });
  } catch {
    console.error(`Missing completion for ${id} (exit ${code}). Check the result before retrying.`);
  }
  return code;
}

try {
  process.exitCode = await main(Bun.argv.slice(2));
} catch (error) {
  console.error(error instanceof Error ? error.message : "Agent Talk failed");
  process.exitCode = 1;
}
