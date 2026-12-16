import { afterAll, afterEach, expect, test } from "bun:test";
import { mkdtempSync, rmSync, writeFileSync, realpathSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const cli = join(import.meta.dir, "../bin/agent-talk");
const id = "1".repeat(32);
const prompt = "# Plan\n";
const requests: unknown[] = [];
let failFinish = false;
const hub = Bun.serve({
  hostname: "127.0.0.1", port: 0,
  async fetch(req) {
    requests.push(await req.json());
    if (new URL(req.url).pathname === "/start") return Response.json({ id, prompt });
    return new Response("{}", { status: failFinish ? 500 : 200 });
  },
});
const dir = realpathSync(mkdtempSync(join(tmpdir(), "agent-talk-")));

afterAll(() => {
  hub.stop(true);
  rmSync(dir, { recursive: true, force: true });
});

afterEach(() => {
  requests.length = 0;
  failFinish = false;
});

async function invoke(args: string[], input: string, env: Record<string, string> = {}) {
  const child = Bun.spawn([cli, ...args], {
    cwd: dir,
    env: { ...process.env, AGENT_TALK_PORT: String(hub.port), AGENT_TALK_PIN: "", ...env },
    stdin: new Blob([input]), stdout: "pipe", stderr: "pipe",
  });
  const [code, out, err] = await Promise.all([
    child.exited, new Response(child.stdout).text(), new Response(child.stderr).text(),
  ]);
  return { code, out, err };
}

const track = ["track", "p", "a", "t", "--"];
const run = ["run", "p", "a", "t", "plan", "--"];

test("track preserves stdin, arguments, directory, output and exit status", async () => {
  const script = `console.log(JSON.stringify([process.cwd(), process.argv[1], await Bun.stdin.text()]));
    console.error("fixture"); process.exitCode = 7;`;
  const arg = "$(echo private) * ;";
  const result = await invoke([...track, process.execPath, "-e", script, "--", arg], "input\n", {
    HTTP_PROXY: "http://127.0.0.1:1", http_proxy: "http://127.0.0.1:1", NO_PROXY: "", no_proxy: "",
  });
  expect(result.code).toBe(7);
  expect(JSON.parse(result.out)).toEqual([dir, arg, "input\n"]);
  expect(result.err).toBe(`attempt ${id}\nfixture\n`);
  expect(requests).toEqual([{ labels: ["p", "a", "t"], parts: [], pin: "" }, { id, code: 7 }]);
});

test("run rejects blank input and a changed prompt before launch", async () => {
  const args = [...run, process.execPath, "-e", "console.log('started')"];
  expect((await invoke(args, " \t\n")).code).toBe(64);
  expect(requests).toHaveLength(0);
  const result = await invoke(args, "task", { AGENT_TALK_PIN: "0".repeat(64) });
  expect(result.code).toBe(65);
  expect(result.out).toBe("");
  expect(requests).toHaveLength(1);
});

test("run keeps task text on stdin and preserves trailing lines", async () => {
  const task = "$(echo private) ✓\n\n";
  const result = await invoke([...run, process.execPath, "-e", "await Bun.write(Bun.stdout, await Bun.stdin.text())"], task);
  expect(result.out).toBe(prompt + "\n# Task\n\n" + task);
  expect(JSON.stringify(requests)).not.toContain("private");
});

test("a missing command records exit 127", async () => {
  const result = await invoke([...track, "./missing-command"], "");
  expect(result.code).toBe(127);
  expect(requests[1]).toEqual({ id, code: 127 });
});

test("a failed finish preserves the command result", async () => {
  failFinish = true;
  const result = await invoke([...track, process.execPath, "-e", "process.exit(9)"], "");
  expect(result.code).toBe(9);
  expect(result.err).toContain("Missing completion");
  expect(requests).toHaveLength(2);
});

test("an early reader exit drains the command and preserves its status", async () => {
  writeFileSync(join(dir, "elixir"), `#!/usr/bin/env bun\nprocess.exit(2);\n`, { mode: 0o700 });
  const script = "await Bun.write(Bun.stdout, 'x'.repeat(2 ** 22)); process.exit(8)";
  const result = await invoke(["--pi-json", ...track, process.execPath, "-e", script], "", {
    PATH: `${dir}:${process.env.PATH}`,
  });
  expect(result.code).toBe(8);
  expect(result.out).toBe("");
  expect(result.err).toContain("Pi reader failed");
  expect(requests[1]).toEqual({ id, code: 8 });
});
