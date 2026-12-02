// gamestruct embedded binding (SPEC N27) - GENERATED, DO NOT EDIT.
//
// Source: gamestruct@1.6.0 lib/bindings/embedded.mjs
// Regenerate: node scripts/build_embedded_bundle.mjs
//
// The client half of the boundary law: createFacade({ callbacks, read })
// wraps a host's JSON-string callbacks plus a side-channel reader into the
// four primitives returning parsed objects. The host half (the GDScript
// WebInputBridge hooks) is the other end of the same contract.

var GamestructEmbedded = (() => {
  var __defProp = Object.defineProperty;
  var __getOwnPropDesc = Object.getOwnPropertyDescriptor;
  var __getOwnPropNames = Object.getOwnPropertyNames;
  var __hasOwnProp = Object.prototype.hasOwnProperty;
  var __export = (target, all) => {
    for (var name in all)
      __defProp(target, name, { get: all[name], enumerable: true });
  };
  var __copyProps = (to, from, except, desc) => {
    if (from && typeof from === "object" || typeof from === "function") {
      for (let key of __getOwnPropNames(from))
        if (!__hasOwnProp.call(to, key) && key !== except)
          __defProp(to, key, { get: () => from[key], enumerable: !(desc = __getOwnPropDesc(from, key)) || desc.enumerable });
    }
    return to;
  };
  var __toCommonJS = (mod) => __copyProps(__defProp({}, "__esModule", { value: true }), mod);

  // node_modules/gamestruct/lib/bindings/embedded.mjs
  var embedded_exports = {};
  __export(embedded_exports, {
    PRIMITIVES: () => PRIMITIVES,
    createDoor: () => createDoor,
    createFacade: () => createFacade
  });

  // node_modules/gamestruct/lib/predicates.mjs
  var CORE_PREDICATES = Object.freeze([
    "handle_present",
    "handle_absent",
    "text_contains",
    "value_equals",
    "role_present",
    "event",
    "summary"
  ]);
  function evaluatePredicate(snapshot, predicate, ctx = {}) {
    if (!snapshot || snapshot.ok === false) return false;
    if (!predicate || typeof predicate !== "object" || Array.isArray(predicate)) return false;
    for (const key of Object.keys(predicate)) {
      if (!_matchesOne(snapshot, key, predicate[key], ctx)) return false;
    }
    return true;
  }
  function _matchesOne(snap, key, want, ctx) {
    switch (key) {
      case "handle_present":
        return _hasHandle(snap, want);
      case "handle_absent":
        return !_hasHandle(snap, want);
      case "text_contains":
        return _nodes(snap).some((n) => _contains(n.name, want) || _contains(n.value, want));
      case "value_equals":
        return _valueEquals(snap, want);
      case "role_present":
        return _nodes(snap).some((n) => n.role === want);
      case "event":
        return _eventSince(ctx, want);
      case "summary": {
        if (!want || typeof want !== "object" || Array.isArray(want)) return false;
        const have = snap.summary || {};
        return Object.keys(want).every((k) => have[k] === want[k]);
      }
      default:
        return snap[key] === want;
    }
  }
  function _nodes(snap) {
    return Array.isArray(snap.nodes) ? snap.nodes : [];
  }
  function _hasHandle(snap, want) {
    const id = String(want);
    return _nodes(snap).some((n) => String(n.id) === id);
  }
  function _valueEquals(snap, want) {
    if (!want || typeof want !== "object" || Array.isArray(want)) return false;
    const node = _nodes(snap).find((n) => String(n.id) === String(want.handle));
    return !!node && node.value === want.value;
  }
  function _eventSince(ctx, want) {
    if (typeof ctx.events !== "function") return false;
    const name = String(want);
    const since = ctx.since === void 0 ? -1 : ctx.since;
    let events;
    try {
      events = ctx.events(since);
    } catch (e) {
      return false;
    }
    if (!Array.isArray(events)) return false;
    return events.some((e) => {
      if (!e || typeof e !== "object") return false;
      if (String(e.kind) === name) return true;
      return !!e.detail && (e.detail.event === name || e.detail.kind === name);
    });
  }
  function _contains(hay, needle) {
    if (hay === null || hay === void 0) return false;
    return String(hay).toLowerCase().includes(String(needle).toLowerCase());
  }

  // node_modules/gamestruct/lib/bindings/embedded.mjs
  var PRIMITIVES = Object.freeze(["observe", "act", "wait_for", "events"]);
  function _message(e) {
    return e && e.message ? e.message : String(e);
  }
  function _decode(raw) {
    if (raw === void 0 || raw === null) return null;
    if (typeof raw !== "string") return raw;
    const text = raw.trim();
    if (!text) return null;
    try {
      return JSON.parse(text);
    } catch {
      return null;
    }
  }
  function createDoor(bridge, opts = {}) {
    if (!bridge || typeof bridge.observe !== "function") {
      throw new Error("createDoor: a Bridge is required");
    }
    const stringify = typeof opts.stringify === "function" ? opts.stringify : JSON.stringify;
    const door = {
      observe() {
        return stringify(bridge.observe());
      },
      act(payload) {
        const p = _decode(payload);
        if (p == null) return stringify({ ok: false, reason: "act requires a payload" });
        let out;
        if (typeof p === "string") out = bridge.act(p);
        else if (typeof p === "object" && p.id) out = bridge.act(String(p.id), p.verb, p.value);
        else return stringify({ ok: false, reason: "act requires an id" });
        if (out && typeof out.then === "function") {
          return stringify({
            ok: false,
            reason: "the act handler is async; the embedded boundary is synchronous (bind a sync handler, or publish the result yourself)"
          });
        }
        return stringify(out);
      },
      events(since) {
        const n = Number(_decode(since));
        return stringify(bridge.events(Number.isFinite(n) ? n : -1));
      }
    };
    if (bridge.canSee) {
      door.see = (payload) => {
        const p = _decode(payload) || {};
        return bridge.see(p).then((res) => stringify(res));
      };
    }
    return door;
  }
  function createFacade(opts = {}) {
    const callbacks = opts.callbacks || {};
    const read = typeof opts.read === "function" ? opts.read : null;
    const clear = typeof opts.clear === "function" ? opts.clear : null;
    const parse = typeof opts.parse === "function" ? opts.parse : JSON.parse;
    function invalidate() {
      if (!clear) return;
      try {
        clear();
      } catch (e) {
      }
    }
    function readResult(what) {
      if (!read) return { ok: false, reason: "the embedded door has no side channel" };
      let raw;
      try {
        raw = read();
      } catch (e) {
        return { ok: false, reason: "the side channel threw: " + _message(e) };
      }
      if (raw === void 0 || raw === null || raw === "") {
        return { ok: false, reason: "the host published no " + what + " result" };
      }
      let parsed;
      try {
        parsed = parse(String(raw));
      } catch (e) {
        return { ok: false, reason: "the host published malformed JSON: " + _message(e) };
      }
      if (!parsed || typeof parsed !== "object") {
        return { ok: false, reason: "the host published a non-object " + what + " result" };
      }
      return parsed;
    }
    function invoke(name, arg) {
      const fn = callbacks[name];
      if (typeof fn !== "function") {
        return { ok: false, reason: 'the embedded door has no "' + name + '" callback' };
      }
      invalidate();
      try {
        fn(arg === void 0 ? "" : arg);
      } catch (e) {
        return { ok: false, reason: 'the "' + name + '" callback threw: ' + _message(e) };
      }
      return null;
    }
    return {
      /** True when the host bound a `see` callback (the surface has eyes). */
      get canSee() {
        return typeof callbacks.see === "function";
      },
      observe() {
        const err = invoke("observe");
        return err || readResult("observe");
      },
      act(id, verb, value) {
        const payload = id && typeof id === "object" ? id : { id, verb, value };
        let text;
        try {
          text = JSON.stringify(payload);
        } catch (e) {
          return { ok: false, reason: "the act payload is not JSON-serializable: " + _message(e) };
        }
        const err = invoke("act", text);
        return err || readResult("act");
      },
      events(since) {
        const cursor = since === void 0 || since === null ? -1 : since;
        const err = invoke("events", JSON.stringify(cursor));
        return err || readResult("events");
      },
      // wait_for is JS-side polling of observe(): a boundary callback cannot
      // park a host thread, so the honest implementation is the same one a
      // browser door uses — poll, and time out honestly (N3).
      async waitFor(predicate, timeoutMs = 5e3, o = {}) {
        const step = o.step || 25;
        const deadline = Date.now() + Math.max(0, Number(timeoutMs) || 0);
        let since = -1;
        const ctx = {
          get since() {
            return since;
          },
          events: (from) => {
            const res = this.events(from);
            return res && Array.isArray(res.events) ? res.events : [];
          }
        };
        const test = typeof predicate === "function" ? predicate : (snap) => evaluatePredicate(snap, predicate || {}, ctx);
        for (; ; ) {
          const snap = this.observe();
          if (since < 0 && snap && typeof snap === "object") since = Number(snap.frame) || 0;
          let verdict;
          try {
            verdict = test(snap);
          } catch (e) {
            return { ok: false, reason: "the predicate threw: " + _message(e), snapshot: snap };
          }
          if (await verdict) return { ok: true, frame: snap.frame, snapshot: snap };
          if (Date.now() >= deadline) {
            return { ok: false, reason: "timeout", snapshot: snap };
          }
          await new Promise((r) => setTimeout(r, step));
        }
      },
      async see(o = {}) {
        const fn = callbacks.see;
        if (typeof fn !== "function") return { ok: false, reason: "this surface has no eyes" };
        invalidate();
        let out;
        try {
          out = fn(JSON.stringify(o || {}));
        } catch (e) {
          return { ok: false, reason: 'the "see" callback threw: ' + _message(e) };
        }
        if (out && typeof out.then === "function") {
          try {
            out = await out;
          } catch (e) {
            return { ok: false, reason: "the capture failed: " + _message(e) };
          }
        }
        if (typeof out === "string" && out.trim()) {
          try {
            return parse(out);
          } catch (e) {
            return { ok: false, reason: "the host published malformed JSON: " + _message(e) };
          }
        }
        return readResult("see");
      }
    };
  }
  return __toCommonJS(embedded_exports);
})();
