import { access, open, rm } from "node:fs/promises";
import { basename, join } from "node:path";
import { ClientError, validateServerUrl } from "../integrations/polling/mcp.mjs";
import { clients, connect, defaultServer, enroll, invitationFile, memberFile, safeName, shellQuote, stateDir, validProject } from "./project.mjs";
import { claudeArguments } from "./claude.mjs";
import { piArguments } from "./pi.mjs";

const error = (message) => new ClientError("configuration", message);
const exists = async (file) => access(file).then(() => true, (e) => { if (e.code === "ENOENT") return false; throw e; });
export const launchCommand = (root, launch) => `cd ${shellQuote(root)} && ${launch.client} ${launch.args.map(shellQuote).join(" ")}`;
export const clientArguments = (client, { file, pmId }, server, label) =>
  client === "claude" ? claudeArguments({ file, pmId, server, label }) : piArguments(file, server);

// Explicit team, label and client. No roster, discovery, numbering or new ring.
export async function allocateAgent(root, label, options = {}, connection = connect) {
  if (!safeName(label) || ["pm", "invitation"].includes(label)) throw error("Choose an unused worker label; pm and invitation are reserved.");
  if (!safeName(options.team)) throw error("Specify the existing team with --team NAME.");
  if (!clients.includes(options.client)) throw error("Specify --client pi or --client claude.");
  const config = { server: options.server ?? defaultServer, project: basename(root), team: options.team, client: options.client };
  validateServerUrl(config.server);
  if (!await exists(memberFile(root, config, "pm")) && !await exists(invitationFile(root, config))) {
    throw error("The team needs a saved pm.json or invitation.json. Add never creates a ring.");
  }
  if (!validProject(config.project)) throw error("Project directory name is not a valid display label.");
  const lockFile = join(stateDir(root, config), "allocation.lock");
  let lock;
  try { lock = await open(lockFile, "wx", 0o600); }
  catch { throw error("Another allocation is in progress. If it exited, remove the team's allocation.lock and retry."); }
  try {
    if (await exists(memberFile(root, config, label))) throw error("That label already has a membership. Choose an unused label; add will not take over an existing agent.");
    const client = await connection(config.server);
    const result = await enroll(root, config, label, "worker", client);
    return { client: config.client, args: await clientArguments(config.client, result, config.server, label) };
  } finally { await lock.close(); await rm(lockFile, { force: true }); }
}
