// Codex data layer: a generic viewer over the build-time godot_data.json
// (produced by scripts/sync_godot_data.ts from game/data/**/*.tres).
//
// This is deliberately NOT a curated read of the game. We are mid-refactor
// on the data/engine boundary, so any hand-picked field list here would
// drift the moment a schema moves. Instead this renders whatever the .tres
// files actually carry -- one entry per source file, every field, and the
// engine's own enum labels for enum-typed values (read from the schemas at
// sync time, so the web can never disagree with the engine about a rung).
//
// No network, no runtime fetch: the JSON is bundled.

import godotData from '../data/godot_data.json';

type Raw = Record<string, any>;
const DATA = godotData as unknown as Record<string, any>;

interface GodotVocab {
  enums: Record<string, string[]>;
  byClass: Record<string, Record<string, string>>;
  fieldEnums: Record<string, string>;
}
const EMPTY_VOCAB: GodotVocab = { enums: {}, byClass: {}, fieldEnums: {} };
const VOCAB: GodotVocab = (DATA.vocab as GodotVocab) || EMPTY_VOCAB;

// Keys the viewer supplies itself (title, prose, source footer) or that are
// parser scaffolding rather than authored data.
const META_KEYS = new Set([
  'id', 'display_name', 'name', 'description', 'script', '_sourceFile', '_scriptClass',
]);

// ---- value shaping ----------------------------------------------------

const titleCase = (s: unknown): string =>
  String(s ?? '')
    .replace(/[_-]+/g, ' ')
    .replace(/\b\w/g, (c) => c.toUpperCase())
    .trim();

// Category keys whose display label is a fixed acronym (universal terms, not
// game curation -- NPC stays NPC in any viewer).
const LABEL_OVERRIDES: Record<string, string> = { npcs: 'NPCs' };
const labelFor = (key: string): string => LABEL_OVERRIDES[key] ?? titleCase(key);

// SCREAMING_SNAKE enum labels read as prose, but short acronyms (GM, DD,
// DPS, PVP) stay uppercase so the canonical term is preserved.
const humanizeEnumLabel = (label: string): string =>
  label
    .split('_')
    .map((w) => (w.length <= 3 ? w : w.charAt(0) + w.slice(1).toLowerCase()))
    .join(' ');

const asText = (v: unknown): string => {
  if (v === null || v === undefined) return '';
  if (typeof v === 'string') return v.trim();
  return String(v);
};

// A multi-line `[...]`/`{...}` reaches us as a string (often Godot-typed,
// e.g. "Array[int]([0, 1])") because the .tres parser only yields a real
// structure when the value fits on one line. Recover the shape when we can.
function coerceStructure(v: unknown): any[] | Record<string, any> | null {
  if (Array.isArray(v)) return v;
  if (v && typeof v === 'object') return v as Record<string, any>;
  if (typeof v !== 'string') return null;
  const s = v.trim();
  const typed = s.match(/^Array\[[^\]]*\]\((\[[\s\S]*\])\)$/);
  const body = typed ? typed[1] : s;
  if (!body.startsWith('[') && !body.startsWith('{')) return null;
  try {
    return JSON.parse(
      body
        .replace(/Vector3\(([^)]+)\)/g, '{"v3":[$1]}')
        .replace(/Color\(([^)]+)\)/g, '{"color":[$1]}')
        .replace(/ExtResource\([^)]+\)/g, 'null')
        .replace(/([{,]\s*)([A-Za-z_]\w*|\d+)\s*:/g, '$1"$2":')
        .replace(/,\s*([}\]])/g, '$1'),
    );
  } catch {
    return null;
  }
}

const isVector3 = (o: Raw) => 'x' in o && 'y' in o && 'z' in o && !('r' in o);
const isColor = (o: Raw) => 'r' in o && 'g' in o && 'b' in o;

const toHex = (o: Raw): string => {
  const c = (n: unknown) => {
    const v = Math.round(Number(n) * 255);
    return Math.max(0, Math.min(255, Number.isFinite(v) ? v : 0))
      .toString(16)
      .padStart(2, '0');
  };
  return `#${c(o.r)}${c(o.g)}${c(o.b)}`;
};

export type FieldKind = 'scalar' | 'list' | 'map' | 'color';

export interface CodexField {
  key: string;
  label: string;
  value: string;
  kind: FieldKind;
  /** For kind==='list': one row per element. */
  items?: string[];
  /** For kind==='map': key/value pairs. */
  pairs?: Array<{ key: string; value: string }>;
  /** For kind==='color': the resolved hex. */
  color?: string;
}

// Resolve an integer against the engine's enum for this (scriptClass, field).
// Falls back to the class-agnostic map only for unambiguous field names.
function enumFor(scriptClass: string, field: string): string[] | null {
  const cls = VOCAB.byClass?.[scriptClass];
  const name = (cls && cls[field]) || VOCAB.fieldEnums?.[field];
  if (!name) return null;
  return VOCAB.enums?.[name] || null;
}

function formatValue(scriptClass: string, field: string, v: unknown): CodexField | null {
  const label = titleCase(field);

  if (v === null || v === undefined || v === '') return null;

  if (typeof v === 'boolean') {
    return { key: field, label, value: v ? 'Yes' : 'No', kind: 'scalar' };
  }

  if (typeof v === 'number') {
    const en = enumFor(scriptClass, field);
    if (en && Number.isInteger(v) && v >= 0 && v < en.length) {
      return { key: field, label, value: humanizeEnumLabel(en[v]), kind: 'scalar' };
    }
    return { key: field, label, value: String(v), kind: 'scalar' };
  }

  if (typeof v === 'string') {
    // A multi-line array/dict arrives as a string; try to recover it before
    // falling back to a plain scalar.
    const struct = coerceStructure(v);
    if (struct === null) {
      return { key: field, label, value: v, kind: 'scalar' };
    }
    return structuredField(field, label, struct);
  }

  const struct = coerceStructure(v);
  if (struct === null) {
    return { key: field, label, value: asText(v), kind: 'scalar' };
  }
  return structuredField(field, label, struct);
}

function structuredField(
  field: string,
  label: string,
  struct: any[] | Record<string, any>,
): CodexField | null {
  if (Array.isArray(struct)) {
    if (struct.length === 0) return null;
    const items = struct.map((el) =>
      el && typeof el === 'object' ? JSON.stringify(el) : asText(el),
    );
    return { key: field, label, value: `${items.length}`, kind: 'list', items };
  }

  const obj = struct as Raw;
  if (isColor(obj)) {
    const hex = toHex(obj);
    return { key: field, label, value: hex, kind: 'color', color: hex };
  }
  if (isVector3(obj)) {
    return { key: field, label, value: `(${obj.x}, ${obj.y}, ${obj.z})`, kind: 'scalar' };
  }

  const pairs = Object.entries(obj).map(([k, val]) => ({
    key: k,
    value: val && typeof val === 'object' ? JSON.stringify(val) : asText(val),
  }));
  if (pairs.length === 0) return null;
  return { key: field, label, value: `${pairs.length}`, kind: 'map', pairs };
}

// ---- entries ----------------------------------------------------------

export interface CodexEntry {
  id: string;
  /** Payload category key (e.g. `npcs`, `weapons`). */
  categoryKey: string;
  name: string;
  description: string;
  /** The .tres this entry was read from (the viewer's anchor). */
  source: string;
  scriptClass: string;
  fields: CodexField[];
  /** Lower-cased search haystack. */
  search: string;
}

export interface CodexCategory {
  key: string;
  label: string;
  blurb: string;
  entries: CodexEntry[];
}

function buildEntry(id: string, categoryKey: string, v: Raw): CodexEntry {
  const scriptClass = asText(v._scriptClass);
  const source = asText(v._sourceFile);

  const fields: CodexField[] = [];
  for (const key of Object.keys(v)) {
    if (META_KEYS.has(key)) continue;
    const f = formatValue(scriptClass, key, v[key]);
    if (f) fields.push(f);
  }
  // Scalars read first; collections collapse below them. Authored order is
  // preserved within each band.
  const ordered = [
    ...fields.filter((f) => f.kind !== 'list' && f.kind !== 'map'),
    ...fields.filter((f) => f.kind === 'list' || f.kind === 'map'),
  ];

  const name = asText(v.display_name) || asText(v.name) || titleCase(id);
  const description = asText(v.description);

  return {
    id,
    categoryKey,
    name,
    description,
    source,
    scriptClass,
    fields: ordered,
    search: [id, name, description, scriptClass, ...ordered.map((f) => f.value)]
      .join(' ')
      .toLowerCase(),
  };
}

function buildCategory(key: string, raw: Record<string, any>): CodexCategory {
  // One entry per source file: the sync injects bare base-archetype aliases
  // (warrior -> human_warrior) that are the same .tres, not a second one.
  const bySource = new Map<string, CodexEntry>();
  for (const [id, v] of Object.entries(raw)) {
    if (!v || typeof v !== 'object') continue;
    // Namespace the id by category: ids are unique within a directory but not
    // across the tree (a weapon and an achievement can share a slug), and the
    // Codex renders every category in one list.
    const entry = buildEntry(`${key}:${id}`, key, v as Raw);
    const anchor = entry.source || id;
    if (!bySource.has(anchor)) bySource.set(anchor, entry);
  }
  const entries = [...bySource.values()].sort((a, b) => a.name.localeCompare(b.name));

  const scriptClasses = [...new Set(entries.map((e) => e.scriptClass).filter(Boolean))];
  const blurb = entries.length
    ? `${entries.length} file${entries.length === 1 ? '' : 's'}${
        scriptClasses.length ? ` · ${scriptClasses.join(', ')}` : ''
      }`
    : 'No entries.';

  return { key, label: labelFor(key), blurb, entries };
}

// Categories come straight off the payload -- add a .tres directory and it
// appears here with no code change. Meta keys are the only exclusion.
const META_CATEGORIES = new Set(['lastSyncedAt', 'counts', 'vocab', 'graph']);

// The payload is bundled and immutable, so the codex is built once and shared.
// CODEX_TOTAL (module scope here), the lander (module scope) and every mount of
// the Codex page each called buildCodex() -- a full walk that formats every
// field of ~1100 files and builds their search strings -- so a lander load
// paid for it twice and each visit to /codex once more. Callers read it; none
// may mutate it.
let codexCache: CodexCategory[] | null = null;

export function buildCodex(data: Record<string, any> = DATA): CodexCategory[] {
  if (data === DATA && codexCache) return codexCache;
  const categories: CodexCategory[] = [];
  for (const [key, value] of Object.entries(data)) {
    if (META_CATEGORIES.has(key)) continue;
    if (!value || typeof value !== 'object' || Array.isArray(value)) continue;
    const cat = buildCategory(key, value as Record<string, any>);
    if (cat.entries.length > 0) categories.push(cat);
  }
  categories.sort((a, b) => a.label.localeCompare(b.label));
  if (data === DATA) codexCache = categories;
  return categories;
}

export const CODEX_TOTAL = (() => {
  const cats = buildCodex();
  return cats.reduce((n, c) => n + c.entries.length, 0);
})();

// ---- related panel (data graph) ---------------------------------------
//
// The graph is the declaration embedded in godot_data.json from
// game/data/relations.json (scripts/sync_godot_data.ts). Every edge is applied
// to the records' own authored fields, so the Related panel stays correct when
// a family or edge is added: no hand list lives here.

export interface GraphFamily {
  key: string;
  schema?: string;
  idPrefix?: string;
  category?: string;
  codexCategory?: string;
}

export interface GraphEdge {
  family: string;
  field: string;
  target?: string | string[];
  kind: string;
  pattern?: string;
  required?: boolean;
}

export interface GraphBaseline {
  code: string;
  record: string;
  field: string;
  reason: string;
  expires: string;
}

export interface GraphLeaf {
  record: string;
  reason: string;
}

export interface GraphDeclaration {
  families?: GraphFamily[];
  edges?: GraphEdge[];
  pathEdges?: GraphEdge[];
  deepEdges?: GraphEdge[];
  baselines?: GraphBaseline[];
  leaves?: GraphLeaf[];
  virtualFamilies?: Record<string, string>;
}

function allEdges(decl: GraphDeclaration): GraphEdge[] {
  return [...(decl.edges || []), ...(decl.pathEdges || []), ...(decl.deepEdges || [])];
}

export interface RelatedLink {
  /** Target Codex entry id (`<categoryKey>:<recordId>`). */
  entryId: string;
  categoryKey: string;
  recordId: string;
  name: string;
  /** Edge fields that created this link (sorted, de-duplicated). */
  fields: string[];
}

export interface RelatedGroup {
  /** Relation family of the target (outgoing) or source (incoming). */
  family: string;
  label: string;
  links: RelatedLink[];
}

export interface CodexRelated {
  outgoing: RelatedGroup[];
  incoming: RelatedGroup[];
}

interface IndexedRecord {
  entryId: string;
  categoryKey: string;
  family: string;
  recordId: string;
  name: string;
  raw: Raw;
}

interface FamilyIndex {
  family: string;
  categoryKey: string;
  label: string;
  /** Authored id, payload key and aliases -> the canonical Codex entry. */
  byId: Map<string, IndexedRecord>;
}

const isRecordMap = (v: unknown): v is Record<string, Raw> =>
  !!v && typeof v === 'object' && !Array.isArray(v);

function collectStrings(v: unknown, out: string[]): void {
  if (typeof v === 'string') {
    const s = v.trim();
    if (s) out.push(s);
    return;
  }
  if (Array.isArray(v)) {
    for (const x of v) collectStrings(x, out);
    return;
  }
  if (v && typeof v === 'object') {
    for (const x of Object.values(v as Raw)) collectStrings(x, out);
  }
}

// Tresridge counts the quoted runs of a literal field too, which includes a
// dictionary's quoted keys. Reference fields resolve on string values only.
function collectLiteralStrings(v: unknown, out: string[]): void {
  if (typeof v === 'string') {
    const s = v.trim();
    if (s) out.push(s);
    return;
  }
  if (Array.isArray(v)) {
    for (const x of v) collectLiteralStrings(x, out);
    return;
  }
  if (v && typeof v === 'object') {
    for (const [k, x] of Object.entries(v as Raw)) {
      if (k.trim()) out.push(k);
      collectLiteralStrings(x, out);
    }
  }
}

// Walk `parts[index..]` through `parent`. Arrays at any level fan out; a dict
// that lacks the next key falls back to searching its values (the legacy
// nested-leaf shape), so two-part paths behave exactly as before. The final
// part collects the value with `collect`.
function extractPath(
  parent: unknown,
  parts: string[],
  index: number,
  out: string[],
  collect: (v: unknown, out: string[]) => void,
): void {
  if (index >= parts.length) return;
  const part = parts[index];
  if (Array.isArray(parent)) {
    for (const x of parent) extractPath(x, parts, index, out, collect);
    return;
  }
  if (!parent || typeof parent !== 'object') return;
  const obj = parent as Raw;
  if (Object.prototype.hasOwnProperty.call(obj, part)) {
    if (index === parts.length - 1) {
      collect(obj[part], out);
      return;
    }
    extractPath(obj[part], parts, index + 1, out, collect);
    return;
  }
  for (const x of Object.values(obj)) extractPath(x, parts, index, out, collect);
}

function edgeValuesWith(
  record: Raw,
  field: string,
  collect: (v: unknown, out: string[]) => void,
): string[] {
  const parts = field.replace(/\[\]/g, '').split('.');
  const out: string[] = [];
  if (!Object.prototype.hasOwnProperty.call(record, parts[0])) return out;
  const raw = record[parts[0]];
  const value = coerceStructure(raw) ?? raw;
  if (parts.length === 1) {
    collect(value, out);
    return out;
  }
  extractPath(value, parts, 1, out, collect);
  return out;
}

// Extract an edge's id values from one authored record. Mirrors the Godot
// walker (game/tests/support/data_graph_walker.gd): one-part paths collect
// every non-empty string in the value, longer paths walk the nested path
// through lists and dictionaries.
function edgeValues(record: Raw, field: string): string[] {
  return edgeValuesWith(record, field, collectStrings);
}

function buildFamilyIndexes(decl: GraphDeclaration, data: Record<string, any> = DATA): Map<string, FamilyIndex> {
  const out = new Map<string, FamilyIndex>();
  for (const fam of decl.families || []) {
    const family = String(fam?.key || '');
    if (!family) continue;
    const categoryKey = String(fam.codexCategory || fam.key || family);
    const rawCat = data[categoryKey];
    const byId = new Map<string, IndexedRecord>();
    if (isRecordMap(rawCat)) {
      const bySource = new Map<string, IndexedRecord>();
      for (const [key, v] of Object.entries(rawCat)) {
        if (!isRecordMap(v)) continue;
        const anchor = asText(v._sourceFile) || key;
        const existing = bySource.get(anchor);
        if (existing) {
          for (const alias of [key, asText(v.id)]) {
            if (alias && !byId.has(alias)) byId.set(alias, existing);
          }
          continue;
        }
        const record: IndexedRecord = {
          entryId: `${categoryKey}:${key}`,
          categoryKey,
          family,
          recordId: key,
          name: asText(v.display_name) || asText(v.name) || titleCase(key),
          raw: v,
        };
        bySource.set(anchor, record);
        for (const alias of [key, asText(v.id)]) {
          if (alias && !byId.has(alias)) byId.set(alias, record);
        }
      }
    }
    out.set(family, { family, categoryKey, label: labelFor(family), byId });
  }
  return out;
}

type LinkBucket = Map<string, Map<string, Map<string, { link: RelatedLink; fields: Set<string> }>>>;

function addLink(
  bucket: LinkBucket,
  ownerEntryId: string,
  groupFamily: string,
  target: IndexedRecord,
  field: string,
): void {
  let groups = bucket.get(ownerEntryId);
  if (!groups) {
    groups = new Map();
    bucket.set(ownerEntryId, groups);
  }
  let links = groups.get(groupFamily);
  if (!links) {
    links = new Map();
    groups.set(groupFamily, links);
  }
  let slot = links.get(target.entryId);
  if (!slot) {
    slot = {
      link: {
        entryId: target.entryId,
        categoryKey: target.categoryKey,
        recordId: target.recordId,
        name: target.name,
        fields: [],
      },
      fields: new Set(),
    };
    links.set(target.entryId, slot);
  }
  slot.fields.add(field);
}

function collapseBucket(bucket: LinkBucket, indexes: Map<string, FamilyIndex>): Map<string, RelatedGroup[]> {
  const out = new Map<string, RelatedGroup[]>();
  for (const [owner, groups] of bucket) {
    const list: RelatedGroup[] = [];
    for (const [family, links] of groups) {
      const label = indexes.get(family)?.label ?? labelFor(family);
      const rows = [...links.values()]
        .map(({ link, fields }) => ({ ...link, fields: [...fields].sort() }))
        .sort((a, b) => a.name.localeCompare(b.name) || a.entryId.localeCompare(b.entryId));
      list.push({ family, label, links: rows });
    }
    list.sort((a, b) => a.label.localeCompare(b.label) || a.family.localeCompare(b.family));
    out.set(owner, list);
  }
  return out;
}

let relatedIndexCache: Record<string, CodexRelated> | null = null;

const VIRTUAL_PATTERNS = new Map<string, { rx: RegExp; stems: string[] } | null>();

function virtualPattern(pattern: string): { rx: RegExp; stems: string[] } | null {
  if (VIRTUAL_PATTERNS.has(pattern)) return VIRTUAL_PATTERNS.get(pattern) || null;
  const stems: string[] = [];
  let source = '^';
  for (const token of String(pattern).split(/(<[^>]+>)/g)) {
    const m = token.match(/^<([^>]+)>$/);
    if (m) {
      stems.push(m[1]);
      source += '([a-z0-9][a-z0-9_.:-]*)';
    } else {
      source += token.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
    }
  }
  source += '$';
  let out: { rx: RegExp; stems: string[] } | null = null;
  try {
    out = { rx: new RegExp(source), stems };
  } catch {
    out = null;
  }
  VIRTUAL_PATTERNS.set(pattern, out);
  return out;
}

/** Records an edge value resolves to, for exact ids and virtual patterns. */
function resolveEdgeHits(
  edge: GraphEdge,
  value: string,
  indexes: Map<string, FamilyIndex>,
  virtualFamilies: Record<string, string>,
): { record: IndexedRecord; family: FamilyIndex }[] {
  const hits: { record: IndexedRecord; family: FamilyIndex }[] = [];
  const targets = Array.isArray(edge.target)
    ? edge.target.map(String)
    : edge.target
      ? [String(edge.target)]
      : [];
  if (edge.kind === 'virtual') {
    const compiled = edge.pattern ? virtualPattern(edge.pattern) : null;
    if (!compiled) return hits;
    const match = compiled.rx.exec(value);
    if (!match) return hits;
    for (let i = 0; i < compiled.stems.length; i += 1) {
      const stem = compiled.stems[i];
      const familyKey = virtualFamilies[stem] || targets[0];
      const family = familyKey ? indexes.get(familyKey) : undefined;
      const record = family?.byId.get(match[i + 1] || '');
      if (!family || !record) return [];
      hits.push({ record, family });
    }
    return hits;
  }
  for (const targetFamily of targets) {
    const familyIndex = indexes.get(targetFamily);
    const record = familyIndex?.byId.get(value);
    if (record && familyIndex) {
      hits.push({ record, family: familyIndex });
      break;
    }
  }
  return hits;
}

function buildRelatedIndex(declOverride?: GraphDeclaration, data: Record<string, any> = DATA): Record<string, CodexRelated> {
  const decl: GraphDeclaration =
    declOverride ?? (isRecordMap(data.graph) ? (data.graph as GraphDeclaration) : {});
  const indexes = buildFamilyIndexes(decl, data);
  const virtualFamilies = decl.virtualFamilies || {};
  const outgoing: LinkBucket = new Map();
  const incoming: LinkBucket = new Map();

  for (const edge of allEdges(decl)) {
    if (!edge || edge.kind === 'literal') continue;
    const sourceFamily = indexes.get(String(edge.family || ''));
    if (!sourceFamily) continue;
    const targets = Array.isArray(edge.target)
      ? edge.target.map(String)
      : edge.target
        ? [String(edge.target)]
        : [];
    if (targets.length === 0) continue;

    const seen = new Set<string>();
    for (const source of sourceFamily.byId.values()) {
      if (seen.has(source.entryId)) continue;
      seen.add(source.entryId);
      const field = String(edge.field || '');
      const values = edgeValues(source.raw, field);
      if (values.length === 0) continue;
      for (const value of values) {
        for (const hit of resolveEdgeHits(edge, value, indexes, virtualFamilies)) {
          addLink(outgoing, source.entryId, hit.family.family, hit.record, field);
          addLink(incoming, hit.record.entryId, source.family, source, field);
        }
      }
    }
  }

  const outMap = collapseBucket(outgoing, indexes);
  const inMap = collapseBucket(incoming, indexes);
  const result: Record<string, CodexRelated> = {};
  for (const entryId of new Set([...outMap.keys(), ...inMap.keys()])) {
    result[entryId] = {
      outgoing: outMap.get(entryId) || [],
      incoming: inMap.get(entryId) || [],
    };
  }
  return result;
}

/** Related panel contents for one Codex entry (outgoing + reverse links). */
export function relatedForEntry(entryId: string): CodexRelated {
  if (!relatedIndexCache) relatedIndexCache = buildRelatedIndex();
  return relatedIndexCache[entryId] ?? { outgoing: [], incoming: [] };
}

/** Whole related index, for receipts that prove every link resolves. */
export function relatedIndex(): Record<string, CodexRelated> {
  if (!relatedIndexCache) relatedIndexCache = buildRelatedIndex();
  return relatedIndexCache;
}

// ---- public graph report (/codex/graph) -------------------------------
//
// Everything on the graph page comes from the same embedded declaration the
// Related panel reads, walked over the same records. No count or list is
// hand-written: adding a family or a record changes the report on the next
// sync, and the receipt pins the numbers against the declaration.

export interface GraphFamilyReport {
  key: string;
  label: string;
  schema: string;
  idPrefix: string;
  codexCategory: string;
  records: number;
  edges: number;
}

export interface GraphDangling {
  family: string;
  familyLabel: string;
  entryId: string;
  recordId: string;
  name: string;
  source: string;
  sourceRel: string;
  field: string;
  value: string;
  targets: string[];
  baseline: GraphBaseline | null;
}

export interface GraphOrphan {
  entryId: string;
  categoryKey: string;
  categoryLabel: string;
  family: string;
  familyLabel: string;
  recordId: string;
  name: string;
  source: string;
  /** True when some declared edge targets this family. */
  targeted: boolean;
  /** True when targeted and not declared as a leaf by design. */
  checkFirst: boolean;
  /** Reason from the declaration when this record is a leaf by design. */
  leaf: string | null;
}

export interface GraphReport {
  totals: {
    families: number;
    records: number;
    edges: number;
    orphans: number;
    checkFirst: number;
    leaves: number;
    dangling: number;
    baselined: number;
    unbaselined: number;
    baselines: number;
  };
  families: GraphFamilyReport[];
  orphans: GraphOrphan[];
  dangling: GraphDangling[];
  baselines: GraphBaseline[];
}

const relSource = (source: string): string => source.replace(/^game\/data\//, '').replace(/\\/g, '/');

function baselineFor(decl: GraphDeclaration, source: string, field: string): GraphBaseline | null {
  const rel = relSource(source);
  for (const b of decl.baselines || []) {
    if (String(b.code || '') !== 'dangling-ref') continue;
    if (String(b.field || '') !== field) continue;
    const record = String(b.record || '').replace(/\\/g, '/');
    if (record === rel || rel.endsWith(`/${record}`)) return b;
  }
  return null;
}

let graphReportCache: GraphReport | null = null;

function leafFor(decl: GraphDeclaration, source: string): string | null {
  const rel = relSource(source);
  for (const leaf of decl.leaves || []) {
    const record = String(leaf.record || '').replace(/\\/g, '/');
    if (!record) continue;
    if (record === rel || rel.endsWith(`/${record}`)) {
      const reason = String(leaf.reason || '').trim();
      return reason || null;
    }
  }
  return null;
}

function buildGraphReport(declOverride?: GraphDeclaration, data: Record<string, any> = DATA): GraphReport {
  const decl: GraphDeclaration =
    declOverride ?? (isRecordMap(data.graph) ? (data.graph as GraphDeclaration) : {});
  const indexes = buildFamilyIndexes(decl, data);
  const virtualFamilies = decl.virtualFamilies || {};
  const families: GraphFamilyReport[] = [];
  const dangling: GraphDangling[] = [];
  const targetFamilies = new Set<string>();
  for (const edge of allEdges(decl)) {
    if (!edge || edge.kind === 'literal') continue;
    const targets = Array.isArray(edge.target) ? edge.target.map(String) : edge.target ? [String(edge.target)] : [];
    for (const t of targets) targetFamilies.add(t);
  }

  for (const fam of decl.families || []) {
    const key = String(fam?.key || '');
    if (!key) continue;
    const index = indexes.get(key);
    const records = new Map<string, IndexedRecord>();
    for (const rec of index?.byId.values() || []) records.set(rec.entryId, rec);

    let edges = 0;
    for (const edge of allEdges(decl)) {
      if (!edge || String(edge.family || '') !== key) continue;
      const collect = edge.kind === 'literal' ? collectLiteralStrings : collectStrings;
      const field = String(edge.field || '');
      for (const rec of records.values()) edges += edgeValuesWith(rec.raw, field, collect).length;
    }

    families.push({
      key,
      label: labelFor(index?.categoryKey || key),
      schema: String(fam.schema || ''),
      idPrefix: String(fam.idPrefix || ''),
      codexCategory: String(fam.codexCategory || key),
      records: records.size,
      edges,
    });
  }

  for (const edge of allEdges(decl)) {
    if (!edge || edge.kind === 'literal') continue;
    const sourceFamily = String(edge.family || '');
    const index = indexes.get(sourceFamily);
    if (!index) continue;
    const field = String(edge.field || '');
    const targets = Array.isArray(edge.target) ? edge.target.map(String) : edge.target ? [String(edge.target)] : [];
    const records = new Map<string, IndexedRecord>();
    for (const rec of index.byId.values()) records.set(rec.entryId, rec);
    for (const rec of records.values()) {
      for (const value of edgeValues(rec.raw, field)) {
        if (resolveEdgeHits(edge, value, indexes, virtualFamilies).length > 0) continue;
        const source = asText(rec.raw._sourceFile);
        dangling.push({
          family: sourceFamily,
          familyLabel: index.label,
          entryId: rec.entryId,
          recordId: rec.recordId,
          name: rec.name,
          source,
          sourceRel: relSource(source),
          field,
          value,
          targets,
          baseline: baselineFor(decl, source, field),
        });
      }
    }
  }

  dangling.sort((a, b) =>
    `${a.sourceRel}.${a.field}.${a.value}`.localeCompare(`${b.sourceRel}.${b.field}.${b.value}`),
  );

  const related = buildRelatedIndex(decl, data);
  const linked = new Set<string>();
  for (const [entryId, rel] of Object.entries(related)) {
    linked.add(entryId);
    for (const groups of [rel.outgoing, rel.incoming]) {
      for (const group of groups) for (const link of group.links) linked.add(link.entryId);
    }
  }
  const categoryToFamily = new Map<string, string>();
  for (const index of indexes.values()) categoryToFamily.set(index.categoryKey, index.family);
  const orphans: GraphOrphan[] = [];
  for (const cat of buildCodex(data)) {
    const family = categoryToFamily.get(cat.key) || cat.key;
    const targeted = targetFamilies.has(family);
    for (const entry of cat.entries) {
      if (linked.has(entry.id)) continue;
      const leaf = leafFor(decl, entry.source);
      orphans.push({
        entryId: entry.id,
        categoryKey: cat.key,
        categoryLabel: cat.label,
        family,
        familyLabel: indexes.get(family)?.label ?? cat.label,
        recordId: entry.source ? entry.id.slice(cat.key.length + 1) : entry.id.slice(cat.key.length + 1),
        name: entry.name,
        source: entry.source,
        targeted,
        checkFirst: targeted && leaf === null,
        leaf,
      });
    }
  }
  orphans.sort((a, b) =>
    a.categoryLabel.localeCompare(b.categoryLabel) || a.name.localeCompare(b.name) || a.entryId.localeCompare(b.entryId),
  );

  const baselines = (decl.baselines || []).slice().sort((a, b) =>
    `${a.record}.${a.field}`.localeCompare(`${b.record}.${b.field}`),
  );
  const baselined = dangling.filter((d) => d.baseline !== null).length;
  return {
    totals: {
      families: families.length,
      records: families.reduce((n, f) => n + f.records, 0),
      edges: families.reduce((n, f) => n + f.edges, 0),
      orphans: orphans.length,
      checkFirst: orphans.filter((o) => o.checkFirst).length,
      leaves: orphans.filter((o) => o.leaf !== null).length,
      dangling: dangling.length,
      baselined,
      unbaselined: dangling.length - baselined,
      baselines: baselines.length,
    },
    families,
    orphans,
    dangling,
    baselines,
  };
}

/** Whole public graph report, computed once from the embedded declaration. */
export function graphReport(): GraphReport {
  if (!graphReportCache) graphReportCache = buildGraphReport();
  return graphReportCache;
}

/** Report for an explicit declaration, used by receipt negative controls. */
export function graphReportFor(decl: GraphDeclaration): GraphReport {
  return buildGraphReport(decl);
}

/** Report built from a fresh tree payload (the manifest guard reads the tree, not the stale mirror). */
export function graphReportForData(decl: GraphDeclaration, data: Record<string, any>): GraphReport {
  return buildGraphReport(decl, data);
}

// ---- place lore and the walk ledger (T131) ----------------------------
//
// Place lore lives on the world_content records: one row per standable place,
// scoped by zone_id or band_id. The in-game visit ledger (ZoneManager) writes
// the walked place ids to browser storage under VISITED_PLACES_KEY, and the
// Codex reads that same list to mark a place "seen" or "not seen". There is
// no second count and no per-place field in the data.

/** Must match ZoneManager.VISITED_STORAGE_KEY in the game. */
export const VISITED_PLACES_KEY = 'synmergia.visitedPlaces';

export interface LorePlace {
  /** zone_id or band_id: the id the in-game visit ledger records. */
  placeId: string;
  /** The world_content payload key the place row lives on. */
  world: string;
  title: string;
  overview: string;
}

export interface SeenPlace extends LorePlace {
  seen: boolean;
}

/** The one mark a place row shows: seen or not seen. */
export const placeMark = (seen: boolean): string => (seen ? 'seen' : 'not seen');

/** Read the walked place ids the game wrote to browser storage. */
export function readVisitedPlaces(
  storage?: { getItem(key: string): string | null } | null,
): Set<string> {
  try {
    const store = storage ?? (typeof window !== 'undefined' ? window.localStorage : null);
    if (!store) return new Set();
    const raw = store.getItem(VISITED_PLACES_KEY);
    if (!raw) return new Set();
    const parsed = JSON.parse(raw);
    if (!Array.isArray(parsed)) return new Set();
    return new Set(
      parsed.filter((id): id is string => typeof id === 'string' && id.trim() !== ''),
    );
  } catch {
    return new Set();
  }
}

let lorePlacesCache: LorePlace[] | null = null;

/** Every place lore row, in authored record order, read from world_content. */
export function lorePlaces(): LorePlace[] {
  if (lorePlacesCache) return lorePlacesCache;
  const out: LorePlace[] = [];
  const worlds = DATA.world_content;
  if (isRecordMap(worlds)) {
    for (const [world, rec] of Object.entries(worlds)) {
      if (!isRecordMap(rec)) continue;
      const rows = coerceStructure(rec.lore) ?? rec.lore;
      if (!Array.isArray(rows)) continue;
      for (const row of rows) {
        if (!isRecordMap(row)) continue;
        const placeId = asText(row.zone_id) || asText(row.band_id);
        if (!placeId) continue;
        out.push({
          placeId,
          world,
          title: asText(row.title) || titleCase(placeId),
          overview: asText(row.overview),
        });
      }
    }
  }
  lorePlacesCache = out;
  return out;
}

/** Place rows with the one seen mark, driven by the walked place ids. */
export function placeRows(visited: Set<string>): SeenPlace[] {
  return lorePlaces().map((place) => ({ ...place, seen: visited.has(place.placeId) }));
}

/** The first place in the list not yet in the walked set, or null when all are walked. */
export function nextUnwalkedPlace(places: readonly SeenPlace[]): SeenPlace | null {
  return places.find((place) => !place.seen) ?? null;
}

/** The small next-place hint shown in the Codex Places block. */
export function nextUnwalkedHint(places: readonly SeenPlace[]): string {
  const next = nextUnwalkedPlace(places);
  return next ? `Next unwalked: ${next.title}` : 'Every place here is walked.';
}
