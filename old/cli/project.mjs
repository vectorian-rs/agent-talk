import { access, readFile, writeFile, mkdir, chmod, open, rename, rm } from "node:fs/promises";
import { basename, join } from "node:path";
import { randomBytes } from "node:crypto";
import { parse, stringify } from "smol-toml";
import { ClientError, McpClient, readMembership, validateInboxMetadata, validateServerUrl } from "../integrations/polling/mcp.mjs";

const keys = ["server", "client", "project", "team", "workers"];
export const clients = ["pi", "claude"];
export const defaultServer = "http://127.0.0.1:4000/mcp";
export const safeName = (value) => typeof value === "string" && /^[a-zA-Z0-9][a-zA-Z0-9_-]{0,63}$/.test(value);
// 122 = the server's 128-character label limit minus the " / w-N" display-name suffix.
export const validProject = (value) => typeof value === "string" && value.trim() !== "" && value.length <= 122 && !/[\u0000-\u001f\u007f-\u009f]/u.test(value);
export const shellQuote = (value) => "'" + value.replaceAll("'", "'\\''") + "'";
const error = (message) => new ClientError("configuration", message);

export function validate(config) {
  const unknown = Object.keys(config).filter((key) => !keys.includes(key));
  if (unknown.length) throw error("Unknown settings in agent-talk.toml: " + unknown.join(", "));
  validateServerUrl(config.server);
  if (!clients.includes(config.client)) throw error("client must be pi or claude.");
  if (!validProject(config.project)) {
    throw error("project must be a nonempty label of at most 122 characters without control characters.");
  }
  if (!safeName(config.team)) {
    throw error("team must contain 1..64 letters, digits, underscores or hyphens.");
  }
  if (!Number.isInteger(config.workers) || config.workers < 1 || config.workers > 4) {
    throw error("workers must be 1..4.");
  }
  return { ...config };
}

export async function loadProject(root) {
  let config;
  try { config = parse(await readFile(join(root, "agent-talk.toml"), "utf8")); }
  catch { throw error("Cannot read agent-talk.toml. Run init from the project root first."); }
  return validate(config);
}

export async function savePrivate(file, value) {
  const temporary = file + "." + randomBytes(12).toString("hex") + ".tmp";
  let handle;
  try {
    handle = await open(temporary, "wx", 0o600);
    await handle.writeFile(JSON.stringify(value, null, 2) + "\n");
    await handle.sync();
    await handle.close();
    handle = undefined;
    await rename(temporary, file);
  } catch { throw error("Cannot save private AgentTalk state; no session was launched."); }
  finally { await handle?.close(); await rm(temporary, { force: true }); }
}

async function prepare(root, config) {
  for (const path of [join(root, ".agent-talk"), stateDir(root, config)]) {
    await mkdir(path, { recursive: true, mode: 0o700 });
    await chmod(path, 0o700);
  }
  const ignore = join(root, ".gitignore");
  const prior = await readFile(ignore, "utf8").catch((e) => { if (e.code === "ENOENT") return ""; throw e; });
  if (!prior.split(/\r?\n/).some((line) => ["/.agent-talk/", "**/.agent-talk/", ".agent-talk/"].includes(line.trim()))) {
    await writeFile(ignore, prior + (prior && !prior.endsWith("\n") ? "\n" : "") + "/.agent-talk/\n");
  }
  if (config.client !== "pi") return;
  const file = join(root, ".pi/mcp.json");
  let mcp;
  try { mcp = JSON.parse(await readFile(file, "utf8")); }
  catch (e) { if (e.code !== "ENOENT") throw error("Cannot read .pi/mcp.json; existing configuration was preserved."); mcp = {}; }
  if (!mcp || typeof mcp !== "object" || Array.isArray(mcp) ||
      (mcp.mcpServers !== undefined && (!mcp.mcpServers || typeof mcp.mcpServers !== "object" || Array.isArray(mcp.mcpServers)))) {
    throw error("Invalid .pi/mcp.json; existing configuration was preserved.");
  }
  const desired = { ...mcp, mcpServers: { ...mcp.mcpServers, "agent-talk": { url: config.server, exposure: "direct" } } };
  if (JSON.stringify(mcp) !== JSON.stringify(desired)) {
    await mkdir(join(root, ".pi"), { recursive: true });
    await savePrivate(file, desired);
  }
}

export async function initProject(root, options = {}) {
  const file = join(root, "agent-talk.toml");
  let config;
  try { await access(file); }
  catch (e) {
    if (e.code !== "ENOENT") throw e;
    config = validate({ server: options.server ?? defaultServer, client: options.client ?? "pi",
      project: basename(root), team: options.team ?? "delivery", workers: Number(options.workers ?? 2) });
    await writeFile(file, stringify(config), { flag: "wx" });
  }
  if (!config) {
    config = await loadProject(root);
    if ((options.team !== undefined && options.team !== config.team) ||
        (options.client !== undefined && options.client !== config.client) ||
        (options.server !== undefined && options.server !== config.server) ||
        (options.workers !== undefined && Number(options.workers) !== config.workers)) {
      throw error("Existing agent-talk.toml differs from init options; edit it explicitly instead of replacing the team.");
    }
  }
  await prepare(root, config);
  return config;
}


export const stateDir = (root, config) => join(root, ".agent-talk", config.team);
export const memberFile = (root, config, label) => join(stateDir(root, config), label + ".json");
export const invitationFile = (root, config) => join(stateDir(root, config), "invitation.json");
export const labels = (config) => ["pm", ...Array.from({ length: config.workers }, (_, n) => "w-" + (n + 1))];

// The invitation carries the shared ring token and public IDs, never a node token.
async function saveInvitation(root, config, pm) {
  const invitation = { ring_id: pm.ring_id, ring_token: pm.ring_token, pm_id: pm.node_id };
  await savePrivate(invitationFile(root, config), invitation);
  return invitation;
}

// Import only the invitation from a manually launched PM. Authenticate it first;
// never create a replacement ring when adopting an existing team.
export async function teamInvitation(root, config, client) {
  const file = invitationFile(root, config);
  let invitation;
  try { invitation = JSON.parse(await readFile(file, "utf8")); }
  catch (e) {
    if (e.code !== "ENOENT") throw error("Cannot read the team invitation; existing state was preserved.");
    const pm = await readMembership(memberFile(root, config, "pm"));
    if (!pm) throw error("Start this team's PM before starting workers.");
    if (pm.role !== "pm" || typeof pm.ring_token !== "string" || !pm.ring_token) throw error("Saved PM lacks a valid invitation; resume the PM first.");
    const result = await client.call("list_nodes", { node_id: pm.node_id, token: pm.token });
    if (result?.ring_id !== pm.ring_id || !Array.isArray(result.nodes) || !result.nodes.some((node) => node.node_id === pm.node_id && node.role === "pm" && node.ring_id === pm.ring_id)) {
      throw error("Saved PM could not be verified in this ring; resume the PM first.");
    }
    invitation = await saveInvitation(root, config, pm);
  }
  if (!["ring_id", "ring_token", "pm_id"].every((key) => typeof invitation?.[key] === "string" && invitation[key].length > 0)) {
    throw error("Invalid team invitation; resume the PM first.");
  }
  return invitation;
}

export async function connect(server) {
  const client = new McpClient(server);
  const tools = await client.listTools();
  const registration = tools.find((tool) => tool.name === "register_node")?.inputSchema;
  if (!registration?.properties?.ring_token || !registration.required?.includes("role") ||
      registration.required.includes("node_id") || !["list_nodes", "communicate"].every((name) => tools.some((tool) => tool.name === name))) {
    throw error("The MCP server does not expose the AgentTalk ring API.");
  }
  return client;
}

// Non-draining inbox check for a saved registration: reports the pending count
// and next id without receiving, so a session-start hook can surface mail while
// the MCP communicate tool stays the only consumer.
export async function inbox(file, client) {
  const member = await readMembership(file);
  if (!member) throw error("No saved AgentTalk registration at " + file + ".");
  const result = await client.call("list_nodes", { node_id: member.node_id, token: member.token });
  const inbox = validateInboxMetadata(result, member.ring_id,
    "AgentTalk returned unexpected inbox metadata.");
  return { node_id: member.node_id, pending: inbox.pending_messages, next: inbox.next_message_id };
}

// The server URL a hook should use: an explicit --server, else the project's
// agent-talk.toml. With --server we never read the config, so a broken toml is
// irrelevant; without it, loadProject surfaces its own missing/invalid error.
export async function inboxServer(root, options) {
  if (options.server) return options.server;
  return (await loadProject(root)).server;
}

export async function provision(root, config, label, client) {
  if (!labels(config).includes(label)) throw error("Choose pm or a configured worker label.");
  return enroll(root, config, label, label === "pm" ? "pm" : "worker", client);
}

// Shared by legacy start and add. The caller states the role, so add can only
// join as a worker and never reaches the role-only PM path that creates a ring.
export async function enroll(root, config, label, role, client) {
  await prepare(root, config);
  const file = memberFile(root, config, label);
  const invitation = role === "worker" ? await teamInvitation(root, config, client) : undefined;
  const saved = await readMembership(file);
  if (saved && (saved.role !== role || (invitation && saved.ring_id !== invitation.ring_id))) {
    throw error("Saved membership does not match this role/team. Use a different team directory.");
  }
  const displayName = config.project + " / " + label;
  const labelsArg = { project: config.project, name: displayName.length <= 128 ? displayName : label };
  let member;
  if (saved) {
    try { member = await client.call("register_node", { role, node_id: saved.node_id, token: saved.token, ...labelsArg }); }
    catch (e) {
      if (e.code !== "expired") throw e;
      const ringToken = invitation?.ring_token ?? saved.ring_token;
      if (typeof ringToken !== "string" || !ringToken) throw error("Saved membership lacks its invitation. Ask the operator to restore the team invitation.");
      member = await client.call("register_node", { role, ring_token: ringToken, ...labelsArg });
    }
  } else {
    member = await client.call("register_node", { role, ...labelsArg, ...(invitation ? { ring_token: invitation.ring_token } : {}) });
  }
  if (!["node_id", "token", "ring_id", "ring_token"].every((key) => typeof member?.[key] === "string" && member[key].length > 0) || member.role !== role ||
      (invitation && invitation.ring_id !== member.ring_id) || (saved && saved.ring_id !== member.ring_id)) throw error("Invalid registration response; no session was launched.");
  await savePrivate(file, member);
  if (role === "pm") await saveInvitation(root, config, member);
  return { member, file, pmId: invitation?.pm_id };
}
