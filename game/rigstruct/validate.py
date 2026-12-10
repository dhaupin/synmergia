#!/usr/bin/env python3
"""rigstruct conformance validator -- stdlib only, no Blender, no Godot.

WHAT IT IS FOR: a rig is only useful if every body that mounts it agrees on
the bone names, the hierarchy and the clip names. This tool is the one that
checks a shipped .glb against `skeleton.json` + `clips.json`, so "conforms to
rigstruct" is a measurement rather than a comment in a README.

WHY IT DOES NOT IMPORT bpy: the check runs in CI and on a laptop that has no
Blender. The same module is used by the Blender builder after it exports, so
both sides grade with one law instead of two.

USAGE
    python3 game/rigstruct/validate.py PATH...            # files or dirs
    python3 game/rigstruct/validate.py --json PATH        # machine-readable
    python3 game/rigstruct/validate.py --allow-missing-clips PATH
    python3 game/rigstruct/validate.py --no-stray-bones PATH   # any rig family
    python3 game/rigstruct/validate.py --spec GAME_DIR PATH

EXIT: 0 when every model conforms, 1 when any violation is found, 2 on a
bad invocation or an unreadable spec. A violation always names the model,
the bone or clip and what was expected -- "invalid model" is not a diagnosis.
"""

import json
import os
import struct
import sys

SPEC_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)))


def load_spec(spec_dir=SPEC_DIR):
	"""The three neutral documents, loaded once. Raises ValueError if a
	document is missing or the skeleton is internally inconsistent."""
	out = {}
	for name in ("skeleton", "clips", "emotes"):
		path = os.path.join(spec_dir, name + ".json")
		with open(path, "r", encoding="utf-8") as f:
			out[name] = json.load(f)
	skel = out["skeleton"]
	bones = skel.get("bones") or []
	if not bones:
		raise ValueError("skeleton.json has no bones")
	names = [b["name"] for b in bones]
	if len(names) != len(set(names)):
		raise ValueError("skeleton.json repeats a bone name")
	known = set(names)
	roots = 0
	for b in bones:
		par = b.get("parent")
		if par is None:
			roots += 1
		elif par not in known:
			raise ValueError("bone %s names parent %s which is not a bone" % (b["name"], par))
	if roots != 1:
		raise ValueError("skeleton.json must have exactly one root bone (got %d)" % roots)
	skel["_names"] = names
	skel["_parents"] = {b["name"]: b.get("parent") for b in bones}
	_validate_clip_contract(out["clips"])
	out["clips"]["_ids"] = [c["id"] for c in out["clips"].get("clips", [])]
	out["emotes"]["_ids"] = [e["id"] for e in out["emotes"].get("emotes", [])]
	return out



def _validate_clip_contract(clips):
	"""The selection contract: every clip says WHAT KIND it is, a loop clip
	owns the locomotion band it covers, and the bands tile 0..infinity with
	no gap. A gap is a speed at which the body would animate nothing, so it
	is refused at load rather than discovered by a player mid-run."""
	bands = []
	for c in clips.get("clips", []):
		cid = c.get("id")
		if not cid:
			raise ValueError("a clip has no id")
		kind = c.get("kind")
		if kind not in ("loop", "hold", "one_shot"):
			raise ValueError("clip %s kind must be loop, hold or one_shot (got %r)" % (cid, kind))
		if kind == "one_shot":
			if not isinstance(c.get("priority"), int) or c.get("priority") <= 0:
				raise ValueError("one_shot clip %s needs a positive integer priority" % cid)
			if not isinstance(c.get("interrupts"), bool):
				raise ValueError("one_shot clip %s must declare interrupts true/false" % cid)
			continue
		if kind == "hold":
			# A looping pose that is not a locomotion state. It must say how it
			# ends, or a body stays in a dance until something hits it.
			if not isinstance(c.get("priority"), int) or c.get("priority") <= 0:
				raise ValueError("hold clip %s needs a positive integer priority" % cid)
			if not isinstance(c.get("ends_on_move"), bool):
				raise ValueError("hold clip %s must declare ends_on_move true/false" % cid)
			continue
		band = c.get("locomotion") or {}
		if "speed_min" not in band or "speed_max" not in band:
			raise ValueError("loop clip %s needs locomotion.speed_min and speed_max" % cid)
		if band["speed_min"] is None or float(band["speed_min"]) < 0:
			raise ValueError("loop clip %s has an invalid speed_min" % cid)
		if band["speed_max"] is not None and float(band["speed_max"]) <= float(band["speed_min"]):
			raise ValueError("loop clip %s ends at or below where it starts" % cid)
		bands.append((cid, float(band["speed_min"]), band["speed_max"]))
	if not bands:
		raise ValueError("no loop clip carries a locomotion band")
	bands.sort(key=lambda b: b[1])
	if abs(bands[0][1]) > 0.0001:
		raise ValueError("locomotion bands start at %s m/s, not 0" % bands[0][1])
	for i, (cid, lo, hi) in enumerate(bands):
		if hi is None:
			if i != len(bands) - 1:
				raise ValueError("locomotion band %s has no upper bound but is not the last" % cid)
			continue
		if i + 1 == len(bands):
			raise ValueError("the last locomotion band (%s) must be open-ended" % cid)
		if abs(bands[i + 1][1] - float(hi)) > 0.0001:
			raise ValueError("locomotion bands %s and %s do not meet (%s vs %s)"
			                 % (cid, bands[i + 1][0], hi, bands[i + 1][1]))


def read_glb(path):
	"""(gltf_json, bin_length) for a .glb. Raises ValueError on a non-GLB."""
	with open(path, "rb") as f:
		data = f.read()
	if len(data) < 20:
		raise ValueError("file is shorter than a GLB header")
	magic, _ver, _length = struct.unpack("<III", data[:12])
	if magic != 0x46546C67:
		raise ValueError("not a GLB (bad magic): " + path)
	chunk_len = struct.unpack("<I", data[12:16])[0]
	js = json.loads(data[20:20 + chunk_len])
	bin_len = 0
	pos = 20 + chunk_len
	while pos + 8 <= len(data):
		blen, btype = struct.unpack("<II", data[pos:pos + 8])
		if btype == 0x004E4942:
			bin_len = blen
			break
		pos += 8 + blen
	return js, bin_len



def _clip_durations(anim, js):
	"""Each sampler's input accessor max-min, in seconds. The exporter writes
	min/max on the input accessors; a sampler without them is measured as 0."""
	accs = js.get("accessors", [])
	out = []
	for smp in anim.get("samplers", []):
		idx = smp.get("input")
		if idx is None or not (0 <= idx < len(accs)):
			out.append(0.0)
			continue
		rng = accs[idx].get("max") or []
		lo = (accs[idx].get("min") or [0.0])[0]
		out.append(float(rng[0]) - float(lo) if rng else 0.0)
	return out


def _node_names(js):
	return [n.get("name", "") for n in js.get("nodes", [])]


def _parents_of(js):
	"""child name -> parent name, from every node's children list."""
	names = _node_names(js)
	out = {}
	for i, n in enumerate(js.get("nodes", [])):
		me = names[i]
		for c in n.get("children", []):
			if 0 <= c < len(names):
				out[names[c]] = me
	return out


def _triangles(js):
	total = 0
	for m in js.get("meshes", []):
		for prim in m.get("primitives", []):
			idx = prim.get("indices")
			if idx is None:
				continue
			accs = js.get("accessors", [])
			if 0 <= idx < len(accs):
				total += accs[idx].get("count", 0) // 3
	return total


def validate_glb(path, spec, allow_missing_clips=False):
	"""Check one model. Returns (violations, notes, stats)."""
	viol, notes = [], []
	skel = spec["skeleton"]
	clip_ids = spec["clips"]["_ids"]
	try:
		js, bin_len = read_glb(path)
	except (ValueError, OSError) as e:
		return ["%s: %s" % (os.path.basename(path), e)], notes, {}

	names = _node_names(js)
	by_name = {n: i for i, n in enumerate(names)}
	skins = js.get("skins", [])
	if not skins:
		viol.append("no skin: a rigstruct body is SKINNED (a rigid mesh parented to a "
			"bone cannot deform, and its clip would slide the whole body)")
		joints = set()
	else:
		joints = set()
		for s in skins:
			for j in s.get("joints", []):
				if 0 <= j < len(names):
					joints.add(names[j])
		if not joints:
			viol.append("skin names no joints")

	expected = set(skel["_names"])
	missing = sorted(expected - joints)
	extra = sorted(joints - expected)
	if missing:
		viol.append("missing %d canonical bone(s): %s" % (len(missing), ", ".join(missing)))
	if extra:
		viol.append("%d bone(s) outside the canon: %s (the bone list is closed; "
			"add it to skeleton.json deliberately or drop it)" % (len(extra), ", ".join(extra)))

	# hierarchy: the parent of a canonical bone must be the canonical parent
	parents = _parents_of(js)
	armature_mispar = []
	for b in skel["_names"]:
		if b not in joints:
			continue
		want = skel["_parents"].get(b)
		got = parents.get(b, "")
		if want is None:
			if got in expected:
				armature_mispar.append("%s is the root but sits under %s" % (b, got))
		elif got != want:
			armature_mispar.append("%s should hang from %s, found %s" % (b, want, got or "<none>"))
	for m in armature_mispar:
		viol.append("hierarchy: " + m)

	anims = js.get("animations", [])
	found = [a.get("name", "") for a in anims]
	missing_clips = [c for c in clip_ids if c not in found]
	extra_clips = [c for c in found if c not in clip_ids]
	if missing_clips:
		msg = "missing canonical clip(s): %s" % ", ".join(missing_clips)
		if allow_missing_clips:
			notes.append(msg)
		else:
			viol.append(msg)
	if extra_clips:
		notes.append("extra clip(s) beyond the canon: %s" % ", ".join(extra_clips))
	for a in anims:
		# A clip at t=0 has no keys or a zero-length range: it "exists" by
		# name and animates nothing, which is how the old slot table shipped
		# dead clips. Refuse it here.
		durations = _clip_durations(a, js)
		if not durations:
			viol.append("clip %s has no samplers (a name with no animation)"
				% a.get("name", "?"))
		elif max(durations) <= 0.0:
			viol.append("clip %s has zero duration (every sampler is t=0)"
				% a.get("name", "?"))
		if not a.get("channels"):
			viol.append("clip %s has no channels" % a.get("name", "?"))
		for ch in a.get("channels", []):
			node = (ch.get("target") or {}).get("node")
			if node is None:
				continue
			tname = names[node] if 0 <= node < len(names) else ""
			if tname not in joints:
				viol.append("clip %s animates %s, which is not a skin joint"
					% (a.get("name", "?"), tname or "node %s" % node))
				break

	stats = {
		"model": os.path.basename(path),
		"bones": len(joints),
		"missing_bones": len(missing),
		"clips": found,
		"triangles": _triangles(js),
		"bytes": os.path.getsize(path),
		"bin_bytes": bin_len,
	}
	return viol, notes, stats


## Joint names a rig must never carry. "Bone" is the literal leftover that
## `bpy.ops.object.armature_add()` seeds before a generator deletes or renames
## it; if it reaches the GLB it is a generator residue, not a rig.
STRAY_JOINT_NAMES = ("Bone",)


def scan_stray_bones(paths):
	"""Rig-FAMILY-agnostic hygiene: every joint must be named, and none may be
	one of STRAY_JOINT_NAMES. This is the sweep that canon validation cannot do
	-- enemy, mount and NPC rigs are not the canon skeleton, but none of them
	has any business shipping the generator's default bone."""
	rows, bad = [], 0
	for p in paths:
		try:
			js, _bin = read_glb(p)
		except (ValueError, OSError) as e:
			rows.append({"file": p, "joints": 0, "violations": [str(e)]})
			bad += 1
			continue
		names = _node_names(js)
		skins = js.get("skins") or []
		joints = names
		if skins:
			joints = [names[i] for i in skins[0].get("joints", []) if i < len(names)]
		viol = []
		for i, n in enumerate(joints):
			if n in STRAY_JOINT_NAMES:
				viol.append("joint %d is the generator leftover '%s'" % (i, n))
			elif str(n).strip() == "":
				viol.append("joint %d has no name" % i)
		bad += 1 if viol else 0
		rows.append({"file": p, "joints": len(joints), "violations": viol})
	return rows, bad


def _paths(argv):
	"""Files as given; a directory is walked RECURSIVELY (a models directory
	holds its families in subfolders, and a non-recursive walk silently
	validates nothing there)."""
	out = []
	for a in argv:
		if os.path.isdir(a):
			for root_dir, _dirs, files in os.walk(a):
				for name in sorted(files):
					if name.endswith(".glb") or name.endswith(".gltf"):
						out.append(os.path.join(root_dir, name))
		else:
			out.append(a)
	return out


def main(argv):
	allow_missing = "--allow-missing-clips" in argv
	as_json = "--json" in argv
	stray_mode = "--no-stray-bones" in argv
	if stray_mode:
		argv = [a for a in argv if a != "--no-stray-bones"]
		paths = _paths([a for a in argv if not a.startswith("--") and a not in (SPEC_DIR,)])

		if not paths:
			print("rigstruct: no model paths given")
			return 2
		rows, bad = scan_stray_bones(paths)
		if as_json:
			print(json.dumps({"mode": "stray-bones", "results": rows}, indent=2))
			return 1 if bad else 0
		print("rigstruct hygiene: %d model(s), any rig family" % len(paths))
		for r in rows:
			mark = "STRAY" if r["violations"] else "ok   "
			print("  %s %-42s joints=%-3d" % (mark, os.path.basename(r["file"]), r["joints"]))
			for v in r["violations"]:
				print("       - " + v)
		print("rigstruct hygiene: %d/%d clean" % (len(paths) - bad, len(paths)))
		return 1 if bad else 0
	spec_dir = SPEC_DIR
	if "--spec" in argv:
		spec_dir = argv[argv.index("--spec") + 1]
	argv = [a for a in argv if a not in ("--allow-missing-clips", "--json")]
	if "--spec" in argv:
		i = argv.index("--spec")
		del argv[i:i + 2]
	try:
		spec = load_spec(spec_dir)
	except (ValueError, OSError) as e:
		print("rigstruct: cannot load spec from %s: %s" % (spec_dir, e))
		return 2
	paths = _paths(argv)
	if not paths:
		print(__doc__.strip().splitlines()[-8])
		return 2
	rows, bad = [], 0
	for p in paths:
		viol, notes, st = validate_glb(p, spec, allow_missing)
		bad += 1 if viol else 0
		rows.append({"file": p, "violations": viol, "notes": notes, "stats": st})
	if as_json:
		print(json.dumps({"spec": spec_dir, "results": rows}, indent=2))
		return 1 if bad else 0
	print("rigstruct: %d model(s) against %s" % (len(paths), os.path.join(spec_dir, "skeleton.json")))
	for r in rows:
		st = r["stats"] or {}
		mark = "FAIL" if r["violations"] else "ok  "
		print("  %s %-42s bones=%-3s clips=%-2s tris=%-6s" % (
			mark, os.path.basename(r["file"]),
			st.get("bones", "?"), len(st.get("clips", [])), st.get("triangles", "?")))
		for v in r["violations"]:
			print("       - " + v)
		for n in r["notes"]:
			print("       . " + n)
	print("rigstruct: %d/%d conform" % (len(paths) - bad, len(paths)))
	return 1 if bad else 0


if __name__ == "__main__":
	sys.exit(main(sys.argv[1:]))
