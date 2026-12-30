import fs from 'fs';
import path from 'path';

/**
 * The canonical enum vocabulary, read off `game/core/schemas/*.gd`.
 *
 * The web codex used to hand-copy each GDScript enum into a TypeScript
 * array, which drifted the moment a schema changed (e.g. ResourceType's
 * ENERGY landed on the wrong rung). Deriving the labels here means the
 * web reads the same rung the engine does, and cannot disagree with it.
 *
 *   enums      EnumName -> [LABEL, ...] (index = authored int)
 *   byClass    ScriptClass -> { field: EnumName }  (authoritative)
 *   fieldEnums field -> EnumName, only for fields whose name maps to one
 *              enum across every schema (ambiguous names are omitted)
 */
export interface GodotVocab {
  enums: Record<string, string[]>;
  byClass: Record<string, Record<string, string>>;
  fieldEnums: Record<string, string>;
}

export interface GodotGraphFamily {
  key: string;
  schema?: string;
  idPrefix?: string;
  category?: string;
  /** Payload key the web Codex reads for this family (`npc` -> `npcs`). */
  codexCategory: string;
}

export interface GodotGraphEdge {
  family: string;
  field: string;
  target?: string | string[];
  kind: string;
  pattern?: string;
  required?: boolean;
}

export interface GodotGraphBaseline {
  code: string;
  record: string;
  field: string;
  reason: string;
  expires: string;
}

export interface GodotGraphLeaf {
  record: string;
  reason: string;
}

export interface GodotGraph {
  families: GodotGraphFamily[];
  edges: GodotGraphEdge[];
  pathEdges: GodotGraphEdge[];
  deepEdges: GodotGraphEdge[];
  baselines: GodotGraphBaseline[];
  leaves: GodotGraphLeaf[];
  virtualFamilies: Record<string, string>;
}

export interface GodotDataPayload {
  lastSyncedAt: string;
  counts: Record<string, number>;
  vocab: GodotVocab;
  /** The relation declaration (game/data/relations.json), embedded for the Codex. */
  graph: GodotGraph;
  // Every directory under game/data/ becomes a key here, discovered at sync
  // time. The interface is deliberately open: a new .tres directory must show
  // up in the payload (and so in the Codex) with no code change anywhere.
  [category: string]: Record<string, any> | string | Record<string, number> | GodotVocab | GodotGraph;
}

// Helper to convert Godot values into JS primitives/objects
function parseGodotValue(rawVal: string): any {
  const trimmed = rawVal.trim();
  if (trimmed === 'true') return true;
  if (trimmed === 'false') return false;
  if (trimmed === 'null') return null;

  // Numbers (int / float)
  if (/^-?\d+(\.\d+)?$/.test(trimmed)) {
    return Number(trimmed);
  }

  // Quoted string
  if (
    (trimmed.startsWith('"') && trimmed.endsWith('"')) ||
    (trimmed.startsWith("'") && trimmed.endsWith("'"))
  ) {
    try {
      return JSON.parse(trimmed);
    } catch {
      return trimmed.slice(1, -1);
    }
  }

  // Vector3(x, y, z)
  const v3Match = trimmed.match(/^Vector3\s*\(\s*(-?[\d.]+)\s*,\s*(-?[\d.]+)\s*,\s*(-?[\d.]+)\s*\)$/);
  if (v3Match) {
    return { x: parseFloat(v3Match[1]), y: parseFloat(v3Match[2]), z: parseFloat(v3Match[3]) };
  }

  // Color(r, g, b, a)
  const colorMatch = trimmed.match(/^Color\s*\(\s*(-?[\d.]+)\s*,\s*(-?[\d.]+)\s*,\s*(-?[\d.]+)\s*,\s*(-?[\d.]+)\s*\)$/);
  if (colorMatch) {
    return { r: parseFloat(colorMatch[1]), g: parseFloat(colorMatch[2]), b: parseFloat(colorMatch[3]), a: parseFloat(colorMatch[4]) };
  }

  // ExtResource("id")
  const extMatch = trimmed.match(/^ExtResource\s*\(\s*["']?([^"')]+)["']?\s*\)$/);
  if (extMatch) {
    return { _extResource: extMatch[1] };
  }

  // Try JSON parsing for simple arrays or objects if valid
  if ((trimmed.startsWith('[') && trimmed.endsWith(']')) || (trimmed.startsWith('{') && trimmed.endsWith('}'))) {
    try {
      // Replace Vector3 inside array/obj before JSON.parse
      const sanitized = trimmed
        .replace(/Vector3\(([^)]+)\)/g, '{"v3":[$1]}')
        .replace(/Color\(([^)]+)\)/g, '{"color":[$1]}')
        .replace(/ExtResource\([^)]+\)/g, 'null');
      return JSON.parse(sanitized);
    } catch {
      // Fallback manual extract
    }
  }

  return trimmed;
}

// Net `{`/`[` depth of one line, ignoring brackets inside quoted strings.
function bracketDelta(text: string): number {
  let depth = 0;
  let quote: string | null = null;
  for (let i = 0; i < text.length; i++) {
    const ch = text[i];
    if (quote) {
      if (ch === '\\') {
        i += 1;
      } else if (ch === quote) {
        quote = null;
      }
      continue;
    }
    if (ch === '"' || ch === "'") {
      quote = ch;
    } else if (ch === '{' || ch === '[') {
      depth += 1;
    } else if (ch === '}' || ch === ']') {
      depth -= 1;
    }
  }
  return depth;
}

export function parseTresFile(content: string, filePath: string): { scriptClass?: string; data: Record<string, any> } {
  const lines = content.split(/\r?\n/);
  let scriptClass: string | undefined;

  // Extract script_class from header if present
  const headerMatch = lines[0]?.match(/script_class="([^"]+)"/);
  if (headerMatch) {
    scriptClass = headerMatch[1];
  }

  // Look for [resource] section
  const resourceIdx = lines.findIndex((l) => l.trim() === '[resource]');
  if (resourceIdx === -1) {
    return { scriptClass, data: {} };
  }

  const resourceLines = lines.slice(resourceIdx + 1);
  const data: Record<string, any> = {};
  let currentKey = '';
  let multilineBuffer = '';
  let insideMultiline = false;
  let multilineCloser = '';

  let depth = 0;
  for (let i = 0; i < resourceLines.length; i++) {
    const rawLine = resourceLines[i];
    const trimmed = rawLine.trim();

    if (!insideMultiline) {
      if (!trimmed || trimmed.startsWith(';') || trimmed.startsWith('#')) {
        continue;
      }
      if (trimmed.startsWith('[')) {
        // Next section begins
        break;
      }

      const eqIdx = trimmed.indexOf('=');
      if (eqIdx !== -1) {
        const key = trimmed.slice(0, eqIdx).trim();
        const valuePart = trimmed.slice(eqIdx + 1).trim();

        // A value is multiline when its opening bracket is not closed on the
        // same line. Count bracket DEPTH rather than looking at the line end:
        // a nested array (`"conditions": []`) ends a line with `]` while the
        // outer array is still open, and stopping there truncated loot rows,
        // dialogue nodes and balance tables.
        const delta = bracketDelta(valuePart);
        if (delta > 0) {
          insideMultiline = true;
          depth = delta;
          multilineCloser = valuePart.startsWith('{') ? '}' : ']';
          currentKey = key;
          multilineBuffer = valuePart;
        } else {
          data[key] = parseGodotValue(valuePart);
        }
      }
    } else {
      multilineBuffer += '\n' + rawLine;
      depth += bracketDelta(rawLine);
      if (depth <= 0) {
        insideMultiline = false;
        data[currentKey] = parseGodotValue(multilineBuffer);
        currentKey = '';
        multilineBuffer = '';
      }
    }
  }

  // If id is missing, infer from the file's path relative to its category
  // directory. A bare stem collides for id-less files that share a name --
  // four roots/*/environment.tres -- which would silently drop three of them
  // from the payload. The path keeps every file distinct.
  if (!data.id) {
    const parts = filePath.split(path.sep);
    const stem = parts[parts.length - 1].replace(/\.tres$/, '');
    const category = parts[parts.length - 2] || '';
    data.id = category && category !== stem ? `${category}/${stem}` : stem;
  }

  return { scriptClass, data };
}

// Strip a trailing `#` comment, ignoring any `#` inside a quoted string.
function stripLineComment(line: string): string {
  let out = '';
  let quote: string | null = null;
  for (const ch of line) {
    if (quote) {
      out += ch;
      if (ch === quote) quote = null;
    } else if (ch === '"' || ch === "'") {
      quote = ch;
      out += ch;
    } else if (ch === '#') {
      break;
    } else {
      out += ch;
    }
  }
  return out;
}

// Read the `enum Name { ... }` blocks and `@export var field: EnumType`
// declarations out of one schema file. Comments are stripped first so a
// label list like `TANK = 1,  # Bulwark, Guardian` never leaks its prose
// into the labels (the bug that made the old hand-copy tempting).
function parseSchemaEnums(source: string): {
  enums: Record<string, string[]>;
  fieldEnums: Record<string, string>;
} {
  const lines = source.split('\n').map(stripLineComment);
  const enums: Record<string, string[]> = {};
  const fieldEnums: Record<string, string> = {};

  let i = 0;
  while (i < lines.length) {
    const m = lines[i].match(/\benum\s+([A-Za-z_]\w*)\s*\{/);
    if (m) {
      const name = m[1];
      let buf = lines[i].split('{').slice(1).join('{');
      let depth = (lines[i].match(/{/g) || []).length - (lines[i].match(/}/g) || []).length;
      i += 1;
      while (i < lines.length && depth > 0) {
        depth += (lines[i].match(/{/g) || []).length - (lines[i].match(/}/g) || []).length;
        buf += depth > 0 ? lines[i] : lines[i].split('}')[0];
        i += 1;
      }
      const labels: string[] = [];
      for (const part of buf.split(',')) {
        const label = part.split('=')[0].trim();
        if (/^[A-Za-z_]\w*$/.test(label)) labels.push(label);
      }
      enums[name] = labels;
      continue;
    }
    i += 1;
  }

  const joined = lines.join('\n');
  const varRe = /@export\s+var\s+([a-z_]\w*)\s*:\s*([A-Za-z_]\w*)/g;
  let vm: RegExpExecArray | null;
  while ((vm = varRe.exec(joined)) !== null) {
    if (enums[vm[2]]) fieldEnums[vm[1]] = vm[2];
  }
  return { enums, fieldEnums };
}

// Walk game/core/schemas/*.gd and assemble the one vocabulary.
export function buildVocab(): GodotVocab {
  const schemaDir = path.resolve(process.cwd(), 'game/core/schemas');
  const enums: Record<string, string[]> = {};
  const byClass: Record<string, Record<string, string>> = {};
  const owners: Record<string, Set<string>> = {};

  let files: string[] = [];
  try {
    // Directory entry order is filesystem-dependent. Sort so the vocab order
    // (and therefore the mirror) is identical on every machine.
    files = fs.readdirSync(schemaDir).filter((f) => f.endsWith('.gd')).sort();
  } catch {
    files = [];
  }

  for (const file of files) {
    const src = fs.readFileSync(path.join(schemaDir, file), 'utf-8');
    const parsed = parseSchemaEnums(src);
    const classMatch = src.match(/class_name\s+([A-Za-z_]\w*)/);
    if (classMatch && Object.keys(parsed.fieldEnums).length > 0) {
      byClass[classMatch[1]] = parsed.fieldEnums;
    }
    for (const [name, labels] of Object.entries(parsed.enums)) {
      if (!enums[name]) enums[name] = labels;
    }
    for (const [field, enumName] of Object.entries(parsed.fieldEnums)) {
      (owners[field] ||= new Set()).add(enumName);
    }
  }

  // A field name is safe to resolve globally only when every schema that
  // declares it agrees on the enum. `kind`/`category`/`source` do not, so
  // they resolve per-class instead (see byClass).
  const fieldEnums: Record<string, string> = {};
  for (const [field, names] of Object.entries(owners)) {
    if (names.size === 1) fieldEnums[field] = [...names][0];
  }

  return { enums, byClass, fieldEnums };
}

function scanDir(dir: string): string[] {
  let results: string[] = [];
  if (!fs.existsSync(dir)) return results;
  // Sort the entries: fs.readdirSync order differs between filesystems, and
  // the mirror stores records in insertion order. Without this, --check
  // reported ordering-only drift on a clean tree.
  const list = fs.readdirSync(dir).sort();
  for (const file of list) {
    const fullPath = path.join(dir, file);
    const stat = fs.statSync(fullPath);
    if (stat && stat.isDirectory()) {
      results = results.concat(scanDir(fullPath));
    } else if (file.endsWith('.tres')) {
      results.push(fullPath);
    }
  }
  return results;
}

/**
 * What drifted between the mirror on disk and a fresh read of game/data.
 *
 * `lastSyncedAt` is deliberately ignored: it changes on every run, so counting
 * it as drift would make the check fail on a clean tree and train everyone to
 * ignore it. Everything else -- counts, vocabulary, every record -- counts.
 *
 * Returns [] when the mirror is current. One line per drifting category so the
 * failure names the records instead of saying "the files differ".
 */
export function diffMirror(onDisk: any, fresh: GodotDataPayload): string[] {
  const lines: string[] = [];
  const isMap = (v: any) => v !== null && typeof v === 'object' && !Array.isArray(v);
  const cats = new Set([...Object.keys(onDisk || {}), ...Object.keys(fresh)]);
  cats.delete('lastSyncedAt');

  for (const cat of [...cats].sort()) {
    const a = (onDisk || {})[cat];
    const b = (fresh as any)[cat];
    if (JSON.stringify(a) === JSON.stringify(b)) continue;

    if (a === undefined) {
      lines.push(`${cat}: +new category (${Object.keys(b as any).length} records) -- a new dir under game/data`);
      continue;
    }
    if (b === undefined) {
      lines.push(`${cat}: -category gone from game/data (${Object.keys(a).length} records in the mirror)`);
      continue;
    }

    if (isMap(a) && isMap(b)) {
      const added: string[] = [];
      const removed: string[] = [];
      const changed: string[] = [];
      for (const key of [...new Set([...Object.keys(a), ...Object.keys(b)])].sort()) {
        if (!(key in a)) added.push(key);
        else if (!(key in b)) removed.push(key);
        else if (JSON.stringify(a[key]) !== JSON.stringify(b[key])) changed.push(key);
      }
      const bits: string[] = [];
      if (added.length) bits.push(`+${added.join(', ')}`);
      if (removed.length) bits.push(`-${removed.join(', ')}`);
      if (changed.length) bits.push(`~${changed.join(', ')}`);
      lines.push(`${cat}: ${bits.join(' ')}`);
    } else {
      lines.push(`${cat}: differs (one side is not a record map)`);
    }
  }
  return lines;
}

export interface SyncOptions {
  /** Compare the on-disk mirror with a fresh read; write nothing. */
  check?: boolean;
}

export function buildGodotDataPayload(): GodotDataPayload {
  const dataDir = path.resolve(process.cwd(), 'game/data');

  const payload: GodotDataPayload = {
    lastSyncedAt: new Date().toISOString(),
    counts: {},
    vocab: { enums: {}, byClass: {}, fieldEnums: {} },
    graph: { families: [], edges: [], pathEdges: [], deepEdges: [], baselines: [], leaves: [], virtualFamilies: {} },
  };

  // The generated category table is game/data/relations.json. Each family row
  // names its directory and the payload key the Codex reads (`codexCategory`,
  // normally the family key, with npc -> npcs). Reading the declaration means a
  // new family reaches the Codex with no directory list in this script, and the
  // graph the Codex renders is the same declaration the runtime and lint read.
  const declarationPath = path.join(dataDir, 'relations.json');
  let declaration: any;
  try {
    declaration = JSON.parse(fs.readFileSync(declarationPath, 'utf-8'));
  } catch (err) {
    console.error(
      `[sync:data] FAIL cannot read the relation declaration ${declarationPath}: ${
        err instanceof Error ? err.message : err
      }`,
    );
    process.exitCode = 1;
    return payload;
  }
  const families: GodotGraphFamily[] = Array.isArray(declaration.families) ? declaration.families : [];
  const edges: GodotGraphEdge[] = Array.isArray(declaration.edges) ? declaration.edges : [];
  const baselines: GodotGraphBaseline[] = Array.isArray(declaration.baselines) ? declaration.baselines : [];
  const pathEdges: GodotGraphEdge[] = Array.isArray(declaration.pathEdges) ? declaration.pathEdges : [];
  const deepEdges: GodotGraphEdge[] = Array.isArray(declaration.deepEdges) ? declaration.deepEdges : [];
  const leaves: GodotGraphLeaf[] = Array.isArray(declaration.leaves) ? declaration.leaves : [];
  const virtualFamilies: Record<string, string> =
    declaration.virtualFamilies && typeof declaration.virtualFamilies === 'object'
      ? declaration.virtualFamilies
      : {};
  payload.graph = { families, edges, pathEdges, deepEdges, baselines, leaves, virtualFamilies };
  const categories = families
    .map((f) => ({ dir: String(f.key || ''), key: String(f.codexCategory || f.key || '') }))
    .filter((c) => c.dir && c.key && !['vocab', 'counts', 'lastSyncedAt', 'graph'].includes(c.key))
    .sort((a, b) => a.key.localeCompare(b.key));

  for (const { dir: dirName, key: cat } of categories) {
    const catDir = path.join(dataDir, dirName);
    const files = scanDir(catDir);
    if (files.length === 0) continue;
    payload[cat] = {};
    for (const file of files) {
      try {
        const content = fs.readFileSync(file, 'utf-8');
        const parsed = parseTresFile(content, file);
        const item = parsed.data;
        // Key by id when the file carries one. Id-less resources (roots,
        // calibration curves, physics layers) key by their path within the
        // category, so two files that share a stem -- four different
        // roots/*/environment.tres -- stay distinct instead of colliding.
        const relPath = path.relative(catDir, file).replace(/\\/g, '/').replace(/\.tres$/, '');
        const key = item.id || relPath;
        if (!item.id) item.id = key;
        // Last-resort guard: a duplicate key must never overwrite a sibling,
        // because the Codex promises to show every .tres file.
        let uniqueKey = key;
        for (let n = 2; payload[cat][uniqueKey]; n += 1) uniqueKey = `${key}_${n}`;
        payload[cat][uniqueKey] = {
          ...item,
          id: uniqueKey,
          _sourceFile: path.relative(process.cwd(), file),
          _scriptClass: parsed.scriptClass,
        };
      } catch (err) {
        console.warn(`[sync:data] Failed to parse ${file}:`, err);
      }
    }
    if (cat === 'classes') {
      // Map base archetypes (e.g. human_warrior -> warrior) for UI compatibility
      for (const [classId, classData] of Object.entries(payload.classes)) {
        const baseArchetype = classId.replace(/^(human|synthetic|akkan)_/, '');
        if (baseArchetype && !payload.classes[baseArchetype]) {
          payload.classes[baseArchetype] = {
            ...classData,
            id: baseArchetype,
            name: baseArchetype.charAt(0).toUpperCase() + baseArchetype.slice(1),
          };
        }
      }
    }
    payload.counts[cat] = Object.keys(payload[cat]).length;
  }

  // The canonical enum vocabulary, read from the schemas the .tres name.
  payload.vocab = buildVocab();
  return payload;
}

export function syncGodotData(options: SyncOptions = {}): GodotDataPayload {
  const targetJsonPath = path.resolve(process.cwd(), 'src/data/godot_data.json');
  const payload = buildGodotDataPayload();

  // --check: prove the checked-in mirror is current without rewriting it. This
  // is the guard, not the build step -- the build runs the real sync first, so
  // only a PR can ship a stale src/data/godot_data.json.
  if (options.check) {
    if (!fs.existsSync(targetJsonPath)) {
      console.error(`[sync:check] FAIL the mirror is missing: ${targetJsonPath}`);
      process.exitCode = 1;
      return payload;
    }
    const onDisk = JSON.parse(fs.readFileSync(targetJsonPath, 'utf-8'));
    const drift = diffMirror(onDisk, payload);
    if (drift.length === 0) {
      console.log(`[sync:check] the web mirror is current (${Object.keys(payload.counts).length} categories read from game/data/**/*.tres)`);
    } else {
      console.error(`[sync:check] FAIL ${drift.length} drifting categor${drift.length === 1 ? 'y' : 'ies'} in ${path.relative(process.cwd(), targetJsonPath)}:`);
      for (const line of drift) console.error(`  ${line}`);
      console.error('[sync:check] run `npm run sync:data` and commit src/data/godot_data.json');
      process.exitCode = 1;
    }
    return payload;
  }

  // Ensure target directory exists
  const targetDir = path.dirname(targetJsonPath);
  if (!fs.existsSync(targetDir)) {
    fs.mkdirSync(targetDir, { recursive: true });
  }

  fs.writeFileSync(targetJsonPath, JSON.stringify(payload, null, 2), 'utf-8');
  console.log(`[sync:data] Synced Godot data to ${targetJsonPath}`);
  console.log(
    `[sync:data] Extracted categories:`,
    Object.entries(payload.counts)
      .map(([k, v]) => `${k}: ${v}`)
      .join(', ')
  );

  return payload;
}

// Run directly when invoked as a script. `--check` only compares.
if (process.argv[1]?.includes('sync_godot_data')) {
  syncGodotData({ check: process.argv.includes('--check') });
  if (process.exitCode) process.exit(process.exitCode);
}
