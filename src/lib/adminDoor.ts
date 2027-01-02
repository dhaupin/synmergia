// The admin console's ONE wire: the game's own agent door.
//
// Every value this module returns is what the server said. The page renders it
// and nothing more: the ladder, the keys, the doors and the command registry
// are computed inside the game (AdminRank, WardGateService.keys_held,
// AdminCommands.command_catalog) and published by observe() as an `admin`
// block, and a command runs through the `admin_command` verb, which calls
// AdminCommands.execute_command -- so the game's `admit` decides, not the page.
//
// There is no second model here on purpose: a copy of the ladder in TypeScript
// would be a second source that could disagree with the refusal the server
// sends back.

export interface AdminKeys {
  role: boolean;
  mounts: boolean;
  items: boolean;
}

export interface AdminPlayerRow {
  id: string;
  rank: number;
  rank_label: string;
  account_level: number;
  keys: AdminKeys;
  door: { id: string; open: boolean };
}

export interface AdminDoorRow {
  gate: string;
  door: string;
  open: boolean;
}

export interface AdminCommandRow {
  name: string;
  permission: number;
  needed_rank: number;
  needed_rank_label: string;
  description: string;
  usage: string;
}

export interface AdminModel {
  available: boolean;
  player: AdminPlayerRow;
  doors: AdminDoorRow[];
  commands: AdminCommandRow[];
}

export interface AdminCommandReply {
  ok: boolean;
  command: string;
  reason?: string;
  result?: { success: boolean; message: string };
}

// The door listens on loopback by default (SYN_AGENT=1 SYN_AGENT_DOOR_PORT=3789).
// A build that talks to another host sets VITE_AGENT_DOOR_URL; the field on the
// page overrides it at runtime for one session.
export const DEFAULT_DOOR_URL = 'http://127.0.0.1:3789';

export const doorUrl = (override?: string): string =>
  (override || (import.meta.env.VITE_AGENT_DOOR_URL as string | undefined) || DEFAULT_DOOR_URL).replace(
    /\/+$/,
    '',
  );

const headers = (token?: string): Record<string, string> => {
  const h: Record<string, string> = { 'Content-Type': 'application/json' };
  if (token) h.Authorization = `Bearer ${token}`;
  return h;
};

const asModel = (raw: unknown): AdminModel | null => {
  const admin = (raw as { admin?: unknown } | null)?.admin;
  if (!admin || typeof admin !== 'object') return null;
  const block = admin as Partial<AdminModel>;
  if (!block.player || typeof block.player !== 'object') return null;
  return {
    available: Boolean(block.available),
    player: block.player as AdminPlayerRow,
    doors: Array.isArray(block.doors) ? (block.doors as AdminDoorRow[]) : [],
    commands: Array.isArray(block.commands) ? (block.commands as AdminCommandRow[]) : [],
  };
};

/** The admin block observe() publishes. Throws with the transport's own words. */
export async function fetchAdminModel(base: string, token?: string): Promise<AdminModel> {
  const res = await fetch(`${doorUrl(base)}/observe`, { headers: headers(token) });
  if (!res.ok) throw new Error(`door answered ${res.status} on /observe`);
  const model = asModel(await res.json());
  if (!model) throw new Error('the door answered, but published no admin block');
  return model;
}

/** Run one command through the game's own door. */
export async function runAdminCommand(
  base: string,
  command: string,
  argv: string[],
  token?: string,
): Promise<AdminCommandReply> {
  const res = await fetch(`${doorUrl(base)}/act`, {
    method: 'POST',
    headers: headers(token),
    body: JSON.stringify({ id: 'admin_command', verb: 'admin_command', value: { command, argv } }),
  });
  const body = (await res.json().catch(() => ({}))) as Partial<AdminCommandReply>;
  if (typeof body.ok !== 'boolean') throw new Error(`door answered ${res.status} with no verdict`);
  return body as AdminCommandReply;
}

/** Split a typed command line into a name and its argv (no shell, no quoting). */
export const parseCommandLine = (line: string): { command: string; argv: string[] } => {
  const parts = line.trim().split(/\s+/).filter(Boolean);
  const [command = '', ...argv] = parts;
  return { command: command.replace(/^\//, ''), argv };
};

/**
 * The rungs a catalog names, highest last. Derived from the registry the door
 * published, so the page never spells the ladder itself; a registry with no
 * gated command yields an empty list and the page says so.
 */
export const rungsFromCatalog = (commands: AdminCommandRow[]): Array<{ rank: number; label: string }> => {
  const byRank = new Map<number, string>();
  for (const c of commands) {
    if (c.needed_rank > 0 && !byRank.has(c.needed_rank)) byRank.set(c.needed_rank, c.needed_rank_label);
  }
  return [...byRank.entries()].sort((a, b) => a[0] - b[0]).map(([rank, label]) => ({ rank, label }));
};
