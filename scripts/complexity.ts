import { $ } from "bun";
import assert from "node:assert/strict";
import { mkdirSync, mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

function change(before: number, after: number, tests = false) {
  const delta = after - before;
  if (!delta) return "Unchanged";
  if (tests || !before) return `${delta > 0 ? "+" : "−"}${Math.abs(delta)}`;
  const percent = Math.abs(delta * 100 / before);
  return `${delta < 0 ? "🟢 −" : "+"}${Number(percent.toFixed(percent < 10 ? 1 : 0))}%`;
}

function passing(output: string) {
  const summary = output.trim().split("\n").at(-1)!;
  const found = summary.match(/^(?:(\d+) doctests?, )?(\d+) tests?, 0 failures?\b/);
  assert(found, `Unexpected ExUnit summary: ${summary}`);
  // ExUnit 1.19 includes skips in the total but reports exclusions separately.
  return Number(found[1] ?? 0) + Number(found[2]) - Number(summary.match(/(\d+) skipped/)?.[1] ?? 0);
}

type Clause = { name: string; path: string; score: number; lines: number };
async function functions(cwd: string) {
  const clauses: Clause[] = await $`elixir ${join(import.meta.dir, "functions.exs")}`.cwd(cwd).json();
  // One function per file, module and arity. Each additional clause adds a decision.
  const groups = Object.groupBy(clauses, c => `${c.path}:${c.name}`);
  return Object.values(groups).map(group => group!.reduce((a, b) => ({
    ...a, score: a.score + b.score + 1, lines: a.lines + b.lines,
  })));
}

async function lines(cwd: string, glob: string) {
  const counts = [];
  for (const path of new Bun.Glob(glob).scanSync({ cwd, absolute: true, onlyFiles: true })) {
    const source = await Bun.file(path).text();
    counts.push(source ? source.split("\n").length - Number(source.endsWith("\n")) : 0);
  }
  return counts;
}

const sum = (ns: number[]) => ns.reduce((a, b) => a + b, 0);
async function measure(dir: string, revision: string) {
  const cwd = join(dir, revision);
  mkdirSync(cwd);
  const archive = join(dir, "source.tar");
  await $`git archive --output=${archive} ${revision}`;
  await $`tar -xf ${archive} -C ${cwd}`;
  const source = await lines(cwd, "lib/**/*.ex");
  const templates = await lines(cwd, "lib/**/*.eex");
  const native = await lines(cwd, "native/*/src/**/*.rs");
  const tests = await lines(cwd, "test/**/*.{ex,exs}");
  const nativeTests = await lines(cwd, "native/*/tests/**/*.rs");
  const tooling = await lines(cwd, "scripts/**/*.{ts,exs}");
  const defs = await functions(cwd);
  assert(!source.length || defs.length, "No Elixir functions found");
  // Only compare trusted revisions: Mix executes the archived application and tests.
  const env = { ...process.env, MIX_ENV: "test", MIX_BUILD_PATH: join(cwd, "_build/test"), MIX_DEPS_PATH: join(cwd, "deps") };
  let passed: number | undefined;
  if (await Bun.file(join(cwd, "mix.exs")).exists()) {
    await $`mix deps.get --only test --check-locked`.cwd(cwd).env(env).quiet();
    passed = passing(await $`mix test --no-color --seed 0`.cwd(cwd).env(env).text());
  }
  return { defs, largest: Math.max(0, ...source, ...templates, ...native), source: sum(source), native: sum(native),
    templates: sum(templates), tests: sum(tests), nativeTests: sum(nativeTests), tooling: sum(tooling), passed };
}

type Metrics = Awaited<ReturnType<typeof measure>>;
function report(before: Metrics, after: Metrics) {
  console.log("| Metric | Before | After | Change |\n|---|---:|---:|---:|");
  function row(label: string, a?: number, b?: number, absolute = false) {
    const delta = a == null || b == null ? "N/A" : change(a, b, absolute);
    console.log(`| ${label} | ${a?.toLocaleString("en-US") ?? "N/A"} | ${b?.toLocaleString("en-US") ?? "N/A"} | ${delta} |`);
  }
  const total = (m: Metrics) => m.source + m.templates + m.native + m.tests + m.nativeTests + m.tooling;
  row("Elixir LOC (lib)", before.source, after.source, true);
  row("Template LOC (lib)", before.templates, after.templates, true);
  row("Rust LOC (native)", before.native, after.native, true);
  row("Elixir test LOC", before.tests, after.tests, true);
  row("Rust test LOC", before.nativeTests, after.nativeTests, true);
  row("Tooling LOC", before.tooling, after.tooling, true);
  row("Total LOC", total(before), total(after), true);
  row("Largest source file", before.largest, after.largest);
  const maximum = (m: Metrics) => Math.max(0, ...m.defs.map(f => f.score));
  row("Maximum Elixir cognitive complexity", maximum(before), maximum(after));
  const left = Object.groupBy(before.defs, f => f.name);
  const right = Object.groupBy(after.defs, f => f.name);
  for (const [key, label, min] of [["score", "cognitive complexity", 10], ["lines", "lines", 80]] as const) {
    const count = (m: Metrics) => m.defs.filter(f => f[key] >= min).length;
    row(`Functions with ${label} ≥ ${min}`, count(before), count(after));
    for (const [name, matches] of Object.entries(left)) {
      if (matches?.length !== 1 || right[name]?.length !== 1) continue;
      const a = matches[0][key], b = right[name]![0][key];
      if (a !== b) row(`\`${name}\` ${label}`, a, b);
    }
  }
  row("Passing ExUnit tests", before.passed, after.passed, true);
}

async function selfCheck(dir: string) {
  assert.equal(change(12, 4), "🟢 −67%");
  assert.equal(change(1891, 1939), "+2.5%");
  assert.equal(change(16, 17, true), "+1");
  assert.equal(passing("32 tests, 0 failures, 1 skipped (2 excluded)"), 31);
  assert.equal(passing("1 doctest, 1 test, 0 failures"), 2);
  assert.throws(() => passing("1 test, 1 failure"));
  await Bun.write(join(dir, "lib/example.ex"), `defmodule Example do
  def check(nil), do: false
  def check(x) when is_list(x) do
    if x != [], do: Enum.any?(x, fn v -> if v, do: true end)
  end
  defp check, do: "if case with"
  def branch(x) do
    case x do
      :ok -> true
      _ -> false
    end
  rescue
    _ -> false
  end
end`);
  assert.deepEqual(await lines(dir, "lib/**/*.ex"), [15]);
  assert.deepEqual(await functions(dir), [
    { path: "lib/example.ex", name: "Example.check/1", lines: 4, score: 6 },
    { path: "lib/example.ex", name: "Example.check/0", lines: 1, score: 0 },
    { path: "lib/example.ex", name: "Example.branch/1", lines: 8, score: 1 },
  ]);
  console.log("Self-check passed");
}

const base = Bun.argv[2] ?? "origin/main";
const dir = mkdtempSync(join(tmpdir(), "agent-talk-metrics-"));
try {
  if (base === "--self-check") {
    await selfCheck(dir);
  } else {
    const end = (await $`git rev-parse HEAD`.text()).trim();
    const ref = (await $`git rev-parse --verify --end-of-options ${base + "^{commit}"}`.text()).trim();
    const start = (await $`git merge-base ${ref} ${end}`.text()).trim();
    const before = await measure(dir, start);
    const after = start === end ? before : await measure(dir, end);
    const version = (await $`elixir -e 'IO.write(System.version())'`.text()).trim();
    const diff = (await $`git diff --shortstat ${start} ${end}`.text()).trim();
    console.log(`### Measured results\n\n\`${start}\` → \`${end}\` · Elixir ${version} · Bun ${Bun.version}\n`);
    console.log(`All tracked files: ${diff || "unchanged"}.\n`);
    report(before, after);
    console.log("\nAdvisory only. Physical LOC: `lib/**/*.{ex,eex}`, `native/*/{src,tests}/**/*.rs`, `test/**/*.{ex,exs}`, `scripts/**/*.{ts,exs}`. Function lines sum `lib` def/defp implementation spans; pair unique module.name/arity. Local cognitive complexity proxy: 1 + nesting per control construct, 1 per guard, boolean operator or extra function clause. No separate cost for case arms or implicit rescue. Not Clippy or user effort.");
  }
} finally {
  rmSync(dir, { recursive: true, force: true });
}
