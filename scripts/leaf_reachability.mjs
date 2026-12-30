// Boot-reachability analysis for the checked-in leaf manifest.
//
// A leaf's reader is only a reader if runtime boot can reach it. This module
// builds a static boot graph from the engine's real entry points:
//   - every autoload script in game/project.godot;
//   - the main scene (run/main_scene) and every scene/script it references;
//   - script edges from literal res:// paths (preload/load), class_name
//     references, autoload references, and scene ext_resources.
//
// It then requires the manifest reader's file to be in that reachable set and
// the named symbol to have a callsite in boot-reachable code (an identifier
// reference other than its own definition, or a quoted dynamic call name).
//
// Limits are documented in labs/reports/T157-SYN-757ME_DATA_LEAF_REACHABILITY.md.

import fs from 'node:fs';
import path from 'node:path';

const SCRIPT_EXT = '.gd';
const SCENE_EXT = '.tscn';

function walkFiles(dir, out = []) {
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      if (entry.name === '.godot' || entry.name === 'node_modules') continue;
      walkFiles(full, out);
    } else {
      out.push(full);
    }
  }
  return out;
}

function toRes(gameDir, file) {
  return 'res://' + path.relative(gameDir, file).replace(/\\/g, '/');
}

// Replace comments and string literals with spaces, preserving newlines, so
// identifier searches never match prose or a quoted path.
function stripCode(source) {
  let out = '';
  let i = 0;
  let mode = 'code';
  while (i < source.length) {
    const ch = source[i];
    const next = source[i + 1];
    if (mode === 'code') {
      if (ch === '#') {
        mode = 'comment';
        out += ' ';
        i += 1;
        continue;
      }
      if (ch === '"' || ch === "'") {
        mode = ch;
        out += ' ';
        i += 1;
        continue;
      }
      out += ch;
      i += 1;
    } else if (mode === 'comment') {
      if (ch === '\n') {
        mode = 'code';
        out += '\n';
      } else {
        out += ' ';
      }
      i += 1;
    } else {
      // Inside a single- or double-quoted string.
      if (ch === '\\') {
        out += '  ';
        i += 2;
        continue;
      }
      if (ch === mode) {
        mode = 'code';
        out += ' ';
      } else if (ch === '\n') {
        out += '\n';
      } else {
        out += ' ';
      }
      i += 1;
    }
  }
  return out;
}

function escapeRegex(value) {
  return value.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

export function symbolDefinitionPattern(symbol) {
  const s = escapeRegex(symbol);
  return new RegExp(
    `^\\s*(?:(?:static\\s+)?func\\s+${s}\\s*\\(|(?:const|static\\s+var|var)\\s+${s}\\b|signal\\s+${s}\\b)`,
    'm',
  );
}

export function hasSymbolDefinition(source, symbol) {
  return symbolDefinitionPattern(symbol).test(source);
}

function readAutoloads(gameDir) {
  const projectPath = path.join(gameDir, 'project.godot');
  const project = fs.readFileSync(projectPath, 'utf-8');
  const section = project.match(/\[autoload\]([\s\S]*?)(?:\n\[|$)/)?.[1] || '';
  const autoloads = [];
  for (const line of section.split(/\r?\n/)) {
    const m = line.match(/^([A-Za-z_]\w*)="\*?(res:\/\/[^"]+)"/);
    if (m) autoloads.push({ name: m[1], res: m[2] });
  }
  const mainScene = project.match(/run\/main_scene="([^"]+)"/)?.[1] || '';
  return { autoloads, mainScene };
}

export function buildBootReachability(root) {
  const gameDir = path.join(root, 'game');
  const files = walkFiles(gameDir);
  const scripts = new Map();
  const scenes = new Map();
  const classNameToRes = new Map();

  for (const file of files) {
    const res = toRes(gameDir, file);
    if (file.endsWith(SCRIPT_EXT)) {
      const src = fs.readFileSync(file, 'utf-8');
      scripts.set(res, { file, res, src, code: stripCode(src) });
      const m = src.match(/^\s*class_name\s+([A-Za-z_]\w*)/m);
      if (m) classNameToRes.set(m[1], res);
    } else if (file.endsWith(SCENE_EXT)) {
      const src = fs.readFileSync(file, 'utf-8');
      const refs = new Set();
      for (const m of src.matchAll(/path="(res:\/\/[^"]+)"/g)) refs.add(m[1]);
      scenes.set(res, { file, res, refs });
    }
  }

  const { autoloads, mainScene } = readAutoloads(gameDir);
  const autoloadNames = autoloads.map((a) => a.name).sort((a, b) => b.length - a.length);

  function scriptEdges(script) {
    const out = new Set();
    for (const m of script.src.matchAll(/res:\/\/[A-Za-z0-9_./-]+/g)) {
      if (scripts.has(m[0]) || scenes.has(m[0])) out.add(m[0]);
    }
    for (const [className, res] of classNameToRes) {
      if (new RegExp(`(?:^|[^A-Za-z0-9_])${escapeRegex(className)}\\b`).test(script.code)) {
        out.add(res);
      }
    }
    for (const name of autoloadNames) {
      if (new RegExp(`(?:^|[^A-Za-z0-9_])${escapeRegex(name)}\\b`).test(script.code)) {
        // Autoload scripts are already roots, but record the reference so the
        // graph stays explicit if an autoload is reached only through a call.
        const hit = autoloads.find((a) => a.name === name);
        if (hit) out.add(hit.res);
      }
    }
    return out;
  }

  const reachable = new Set();
  const parent = new Map();
  const queue = [];
  const push = (res, from = null) => {
    if (!res || reachable.has(res)) return;
    if (!scripts.has(res) && !scenes.has(res)) return;
    reachable.add(res);
    parent.set(res, from);
    queue.push(res);
  };
  for (const autoload of autoloads) push(autoload.res);
  if (mainScene) push(mainScene);

  while (queue.length > 0) {
    const res = queue.shift();
    if (scripts.has(res)) {
      for (const edge of scriptEdges(scripts.get(res))) push(edge, res);
    } else if (scenes.has(res)) {
      for (const edge of scenes.get(res).refs) push(edge, res);
    }
  }

  const reachableScripts = [...reachable].filter((res) => scripts.has(res));
  return {
    root,
    gameDir,
    autoloads,
    mainScene,
    scripts,
    scenes,
    reachable,
    reachableScripts,
    parent,
    bootPath(res) {
      if (!reachable.has(res)) return [];
      const chain = [];
      let cur = res;
      while (cur) {
        chain.push(cur);
        cur = parent.get(cur);
      }
      return chain.reverse();
    },
  };
}

export function checkReaderReachability(graph, reader) {
  const readerRes = 'res://' + String(reader.file || '').replace(/^game\//, '').replace(/\\/g, '/');
  const symbol = String(reader.symbol || '');
  const script = graph.scripts.get(readerRes);
  if (!script) {
    return {
      ok: false,
      fileReachable: false,
      symbolDefined: false,
      callsites: [],
      reason: `reader file is not a GDScript under game/: ${reader.file}`,
    };
  }
  if (!graph.reachable.has(readerRes)) {
    return {
      ok: false,
      fileReachable: false,
      symbolDefined: hasSymbolDefinition(script.src, symbol),
      callsites: [],
      reason: `reader file is not reachable from runtime boot: ${reader.file}`,
    };
  }
  if (!hasSymbolDefinition(script.src, symbol)) {
    return {
      ok: false,
      fileReachable: true,
      symbolDefined: false,
      callsites: [],
      reason: `reader symbol is missing: ${reader.file}#${symbol}`,
    };
  }

  const defRe = symbolDefinitionPattern(symbol);
  const identRe = new RegExp(`(?:^|[^A-Za-z0-9_])${escapeRegex(symbol)}\\b`);
  // Dynamic dispatch is a callsite only through an explicit call/call_deferred/
  // callv with the symbol as a string literal (e.g. inst.call("_rate_limit_impl")).
  // A bare quoted word in a table or message is not evidence.
  const literalRe = new RegExp(
    `\\b(?:call|call_deferred|callv)\\s*\\(\\s*["']${escapeRegex(symbol)}["']`,
  );
  const callsites = [];
  for (const res of graph.reachableScripts) {
    const candidate = graph.scripts.get(res);
    let code = candidate.code;
    if (res === readerRes) {
      // The declaration itself is not a callsite. Blank it out once so a
      // reader whose only occurrence is its own definition fails.
      code = code.replace(defRe, (m) => m.replace(/[^\n]/g, ' '));
    }
    const identifierHit = identRe.test(code);
    const literalHit = literalRe.test(candidate.src);
    if (identifierHit || literalHit) {
      callsites.push({
        file: path.relative(graph.root, candidate.file).replace(/\\/g, '/'),
        kind: identifierHit ? 'identifier' : 'dynamic-string',
      });
    }
  }
  if (callsites.length === 0) {
    return {
      ok: false,
      fileReachable: true,
      symbolDefined: true,
      callsites,
      reason: `reader symbol has no callsite in boot-reachable code: ${reader.file}#${symbol}`,
    };
  }
  return {
    ok: true,
    fileReachable: true,
    symbolDefined: true,
    callsites,
    reason: '',
  };
}
