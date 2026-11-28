#!/usr/bin/env node
import { parseArgs } from "node:util";
import { spawn } from "node:child_process";
import { fileURLToPath } from "node:url";
import { initProject, loadProject, connect, provision, inbox, inboxServer, labels, shellQuote } from "./project.mjs";
import { allocateAgent, clientArguments, launchCommand } from "./dynamic.mjs";
import { ClientError, McpClient } from "../integrations/polling/mcp.mjs";

const help = "Draft: agent-talk init [--client pi|claude] [--workers 4] [--team NAME]\n       agent-talk add <label> --team NAME --client pi|claude [--server URL]\n       agent-talk start <label>\n       agent-talk inbox <membership.json> [--server URL]\nRun from your project root. Add uses .agent-talk/NAME/, saves one worker and prints its native launch command. No TOML, worker count or client launch. Init/start remain available for legacy projects.";
try {
  const { values, positionals } = parseArgs({ allowPositionals: true, strict: true, options: {
    client: { type: "string" }, workers: { type: "string" }, server: { type: "string" }, team: { type: "string" },
    help: { type: "boolean", short: "h" },
  } });
  const [command, label] = positionals, root = process.cwd();
  if (values.help || !command) console.log(help);
  else if (command === "init" && positionals.length === 1) {
    const config = await initProject(root, values);
    console.log(`Configured ${config.project}. Run each command in its own terminal, PM first:`);
    for (const label of labels(config)) {
      console.log(`cd ${shellQuote(root)} && ${shellQuote(process.execPath)} ${shellQuote(fileURLToPath(import.meta.url))} start ${label}`);
    }
  } else if (command === "add" && positionals.length === 2 && Object.keys(values).every((key) => ["client", "team", "server"].includes(key))) {
    const launch = await allocateAgent(root, label, values);
    console.log(`Saved ${label} in .agent-talk/${values.team}/. Run once in its own terminal:`);
    console.log(launchCommand(root, launch));
  } else if (command === "start" && positionals.length === 2 && Object.keys(values).length === 0) {
    const config = await loadProject(root), client = await connect(config.server);
    const result = await provision(root, config, label, client);
    const args = await clientArguments(config.client, result, config.server, label);
    const child = spawn(config.client, args, { cwd: root, stdio: "inherit" });
    const forward = () => child.kill("SIGTERM");
    process.once("SIGTERM", forward);
    try {
      process.exitCode = await new Promise((resolve, reject) => { child.once("error", reject); child.once("exit", (code) => resolve(code ?? 1)); });
    } finally { process.removeListener("SIGTERM", forward); }
  } else if (command === "inbox" && positionals.length === 2 &&
             Object.keys(values).every((key) => key === "server")) {
    const client = new McpClient(await inboxServer(root, values));
    const { node_id, pending, next } = await inbox(label, client);
    console.log(pending > 0 ?
      `AgentTalk: ${pending} pending message(s) for ${node_id} (next ${next}). Call communicate(action="receive") to read them.` :
      `AgentTalk: inbox empty for ${node_id}.`);
  } else throw new Error("usage");
} catch (e) {
  // ClientError messages are credential-free by design (see mcp.mjs); print them as-is.
  console.error(e.code === "transport" ? "AgentTalk is unavailable; check the configured server and rerun." :
    e instanceof ClientError ? e.message :
    "AgentTalk command failed. Check the configuration and selected client installation.\n" + help);
  process.exitCode = 1;
}
