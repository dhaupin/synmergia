#!/usr/bin/env python3
"""check_mesh_prod_profile.py -- production shard boot profile policy and drift check.

T157-SYN-ZPJ83. The production mesh shard profile stages the real game/ tree
and overrides the [autoload] section so only the real transport autoloads load.
This module is the ONE place that owns the real/hook policy:

  * ``stage`` is called by scripts/mesh_prod_shard_project.sh to write the
    staged project.godot's override.cfg from the real project.godot.
  * ``check`` stages a temporary project, verifies the override is in step
    with game/project.godot, scans the kept real script closure for any new
    autoload dependency or missing hook method, and boots the staged project
    headlessly with a probe that verifies every autoload node and script path.

Usage:
  python3 scripts/check_mesh_prod_profile.py
  python3 scripts/check_mesh_prod_profile.py stage PROJECT OVERRIDE KEEP_TICK STUB_DIR GAME_ROOT

Exit 0 when the profile is in step and boots cleanly, 1 on any drift or error.
No repo files are modified by ``check``. Stdlib only.
"""

from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT_DIR = Path(__file__).resolve().parent.parent
GAME_DIR = ROOT_DIR / "game"
PROJECT_FILE = GAME_DIR / "project.godot"
STUB_DIR = ROOT_DIR / "srv" / "scale_shard"

## The production transport path keeps these five autoloads real.
REAL_AUTOLOADS = (
    "GameLog",
    "CoordinatorService",
    "GameConfig",
    "AdapterRegistry",
    "BackendFactory",
    "AppFirewall",
    "NetworkManager",
)

## Client/gameplay hooks the kept real scripts name at runtime, mapped to
## minimal stubs in srv/scale_shard. Every other autoload becomes stub_noop.gd.
HOOK_STUBS = {
    "ChatService": "stub_chat_service.gd",
    "InputManager": "stub_input_manager.gd",
    "InteractionLayer": "stub_interaction_layer.gd",
    "LoginService": "stub_login_service.gd",
    "NotificationService": "stub_notification_service.gd",
    "TickService": "stub_tick_service.gd",
}

REAL_API = {
    "GameLog": ("info", "warn", "debug", "error"),
    "CoordinatorService": (
        "coordinator_tick", "get_coordinator_stats", "bus", "register_shard",
        "announce_self_to_mesh", "announce_unregister_to_mesh",
    ),
    "AppFirewall": ("configure", "can_connect", "register_connection"),
    "NetworkManager": (
        "broadcast_world_state_scoped", "start_server", "stop_server",
    ),
}

HOOK_API = {
    "ChatService": ("channel_by_name", "send_message"),
    "InputManager": ("handle_client_input",),
    "InteractionLayer": ("handle_client_action",),
    "LoginService": ("on_character_selected",),
    "NotificationService": ("notify", "send_event"),
    "TickService": ("register_client", "unregister_client", "send_full_scope_sync"),
}

HOOK_SIGNALS = {
    "LoginService": ("seed_receipt_ready",),
}

NOOP_STUB = "stub_noop.gd"


def unquote(value: str) -> str:
    value = value.strip()
    if len(value) >= 2 and value[0] in "\"'" and value[-1] == value[0]:
        return value[1:-1]
    return value


def parse_autoloads_text(text: str, source: str) -> list[tuple[str, str]]:
    match = re.search(r"(?ms)^\[autoload\]\n(.*?)(?=^\[|\Z)", text)
    if not match:
        raise ValueError("no [autoload] section in %s" % source)
    rows: list[tuple[str, str]] = []
    seen: set[str] = set()
    for raw in match.group(1).splitlines():
        line = raw.strip()
        if not line or line.startswith(";") or "=" not in line:
            continue
        name, value = line.split("=", 1)
        name = name.strip()
        value = value.strip()
        if not name:
            continue
        if name in seen:
            raise ValueError("duplicate autoload %s in %s" % (name, source))
        seen.add(name)
        rows.append((name, value))
    if not rows:
        raise ValueError("empty [autoload] section in %s" % source)
    return rows


def parse_autoloads(path: Path) -> list[tuple[str, str]]:
    return parse_autoloads_text(path.read_text(encoding="utf-8"), str(path))


def res_to_path(value: str, game_root: Path) -> Path | None:
    raw = unquote(value)
    if raw.startswith("*"):
        raw = raw[1:]
    if raw.startswith("res://"):
        return game_root / raw[len("res://"):]
    return None


def validate_policy(rows: list[tuple[str, str]], keep_tick: str, stub_dir: Path,
                    game_root: Path) -> None:
    if keep_tick not in ("0", "1"):
        raise ValueError("MESH_PROD_KEEP_TICK must be 0 or 1 (got %r)" % keep_tick)
    seen = {name for name, _value in rows}
    required = sorted(set(REAL_AUTOLOADS) | set(HOOK_STUBS))
    missing = sorted(set(required) - seen)
    if missing:
        raise ValueError(
            "production project missing required autoloads: %s" % ", ".join(missing)
        )
    for name, value in rows:
        if name not in REAL_AUTOLOADS and not (keep_tick == "1" and name == "TickService"):
            continue
        path = res_to_path(value, game_root)
        if path is None:
            raise ValueError("autoload %s has non-res:// path %r" % (name, value))
        if not path.is_file():
            raise ValueError("real autoload %s path does not exist: %s" % (name, value))
    for name, stub in HOOK_STUBS.items():
        stub_path = stub_dir / stub
        if not stub_path.is_file() or stub_path.stat().st_size == 0:
            raise ValueError("missing or empty hook stub for %s: %s" % (name, stub_path))
    noop = stub_dir / NOOP_STUB
    if not noop.is_file() or noop.stat().st_size == 0:
        raise ValueError("missing or empty generic stub: %s" % noop)


def write_override(project_path: Path, override_path: Path, keep_tick: str,
                   stub_dir: Path, game_root: Path) -> tuple[int, int, int]:
    rows = parse_autoloads(project_path)
    validate_policy(rows, keep_tick, stub_dir, game_root)
    real = set(REAL_AUTOLOADS)
    if keep_tick == "1":
        real.add("TickService")
    out = ["[autoload]"]
    stubbed = 0
    for name, value in rows:
        if name in real:
            out.append("%s=%s" % (name, value))
        elif name in HOOK_STUBS:
            out.append('%s="*res://srv/scale_shard/%s"' % (name, HOOK_STUBS[name]))
            stubbed += 1
        else:
            out.append('%s="*res://srv/scale_shard/%s"' % (name, NOOP_STUB))
            stubbed += 1
    override_path.write_text("\n".join(out) + "\n", encoding="utf-8")
    return len(rows), len(rows) - stubbed, stubbed


def strip_comments_and_strings(source: str) -> str:
    out: list[str] = []
    i = 0
    n = len(source)
    quote: str | None = None
    while i < n:
        c = source[i]
        if quote is not None:
            if c == "\\":
                i += 2
                continue
            if c == quote:
                quote = None
            i += 1
            continue
        if c in "\"'":
            quote = c
            i += 1
            continue
        if c == "#":
            j = source.find("\n", i)
            i = n if j < 0 else j
            continue
        out.append(c)
        i += 1
    return "".join(out)


def real_closure(rows: list[tuple[str, str]], game_root: Path, keep_tick: str) -> list[Path]:
    real = set(REAL_AUTOLOADS)
    if keep_tick == "1":
        real.add("TickService")
    todo = [res_to_path(value, game_root) for name, value in rows if name in real]
    seen: set[Path] = set()
    while todo:
        path = todo.pop()
        if path is None or not path.is_file():
            continue
        path = path.resolve()
        if path in seen:
            continue
        seen.add(path)
        text = path.read_text(encoding="utf-8", errors="replace")
        for pattern in (
            r'preload\(\s*"res://([^"]+)"\s*\)',
            r'load\(\s*"res://([^"]+)"\s*\)',
        ):
            for match in re.finditer(pattern, text):
                target = (game_root / match.group(1)).resolve()
                if target.is_file():
                    todo.append(target)
    return sorted(seen)


def func_defined(stub_text: str, method: str) -> bool:
    return re.search(r"(?m)^\s*func\s+%s\s*\(" % re.escape(method), stub_text) is not None


def signal_defined(stub_text: str, signal: str) -> bool:
    return re.search(r"(?m)^\s*signal\s+%s\b" % re.escape(signal), stub_text) is not None


def check_source_dependencies(rows: list[tuple[str, str]], game_root: Path,
                              stub_dir: Path, keep_tick: str) -> list[str]:
    """Fail when a kept real script references an unclassified autoload or a
    hook method the minimal stub does not define."""
    errors: list[str] = []
    real = set(REAL_AUTOLOADS)
    if keep_tick == "1":
        real.add("TickService")
    all_names = [name for name, _value in rows]
    non_real = [name for name in all_names if name not in real]
    for name in non_real:
        if name not in HOOK_STUBS:
            # only an error if a kept real script actually references it
            pass
    closure = real_closure(rows, game_root, keep_tick)
    for path in closure:
        source = path.read_text(encoding="utf-8", errors="replace")
        code = strip_comments_and_strings(source)
        rel = path.relative_to(game_root.resolve()) if path.is_relative_to(game_root.resolve()) else path
        referenced: set[str] = set()
        for name in non_real:
            if re.search(r"(?<![A-Za-z0-9_])%s(?![A-Za-z0-9_])" % re.escape(name), code):
                referenced.add(name)
        for name in sorted(referenced):
            if name not in HOOK_STUBS:
                errors.append(
                    "%s references autoload %s, which is neither real nor a classified hook stub"
                    % (rel, name)
                )
                continue
            stub_path = stub_dir / HOOK_STUBS[name]
            stub_text = stub_path.read_text(encoding="utf-8", errors="replace")
            methods = set(
                re.findall(
                    r"(?<![A-Za-z0-9_])%s\.([A-Za-z_][A-Za-z0-9_]*)\s*\("
                    % re.escape(name),
                    code,
                )
            )
            for method in sorted(methods):
                if method == "has_method":
                    continue
                if not func_defined(stub_text, method):
                    errors.append(
                        "%s calls %s.%s(), but %s does not define it"
                        % (rel, name, method, HOOK_STUBS[name])
                    )
            for sig in HOOK_SIGNALS.get(name, ()):
                if sig not in code:
                    continue
                if not signal_defined(stub_text, sig):
                    errors.append(
                        "%s uses signal %s.%s, but %s does not define it"
                        % (rel, name, sig, HOOK_STUBS[name])
                    )
        # Literal /root/<Name> lookups skip the bare-identifier scan.
        for match in re.finditer(r"/root/([A-Za-z_][A-Za-z0-9_]*)", source):
            name = match.group(1)
            if name in all_names and name not in real and name not in HOOK_STUBS:
                errors.append(
                    "%s looks up /root/%s, which is neither real nor a classified hook stub"
                    % (rel, name)
                )
    return errors


def verify_structure(project_rows: list[tuple[str, str]],
                     override_rows: list[tuple[str, str]],
                     staged_root: Path, stub_dir: Path,
                     keep_tick: str, game_root: Path) -> tuple[list[str], dict]:
    errors: list[str] = []
    project_names = [name for name, _value in project_rows]
    override_names = [name for name, _value in override_rows]
    if override_names != project_names:
        missing = [n for n in project_names if n not in override_names]
        extra = [n for n in override_names if n not in project_names]
        errors.append(
            "override.cfg autoload order/names differ from project.godot "
            "(missing=%s extra=%s)" % (missing or "-", extra or "-")
        )
    project_map = dict(project_rows)
    override_map = dict(override_rows)
    real = set(REAL_AUTOLOADS)
    if keep_tick == "1":
        real.add("TickService")
    hook_count = 0
    noop_count = 0
    for name in project_names:
        got = override_map.get(name)
        if got is None:
            continue
        if name in real:
            want = project_map[name]
            if got != want:
                errors.append(
                    "real autoload %s override=%r does not keep project value %r"
                    % (name, got, want)
                )
            path = res_to_path(got, staged_root)
            if path is None or not path.is_file():
                errors.append("real autoload %s script missing in staged project: %s" % (name, got))
        elif name in HOOK_STUBS:
            want = '*res://srv/scale_shard/%s' % HOOK_STUBS[name]
            if unquote(got) != want:
                errors.append("hook autoload %s override=%r want=%r" % (name, got, want))
            path = res_to_path(got, staged_root)
            if path is None or not path.is_file():
                errors.append("hook autoload %s stub missing in staged project: %s" % (name, got))
            hook_count += 1
        else:
            want = "*res://srv/scale_shard/%s" % NOOP_STUB
            if unquote(got) != want:
                errors.append("stub autoload %s override=%r want=%r" % (name, got, want))
            path = res_to_path(got, staged_root)
            if path is None or not path.is_file():
                errors.append("stub autoload %s stub missing in staged project: %s" % (name, got))
            noop_count += 1
    if len(set(override_names)) != len(override_names):
        errors.append("override.cfg contains duplicate autoload names")
    if len(project_names) != len(real) + hook_count + noop_count:
        errors.append(
            "autoload accounting mismatch: project=%d real=%d hooks=%d noop=%d"
            % (len(project_names), len(real), hook_count, noop_count)
        )
    if not (staged_root / "project.godot").is_file():
        errors.append("staged project.godot missing")
    if not os.access(str(stub_dir / NOOP_STUB), os.R_OK):
        errors.append("generic stub is not readable: %s" % (stub_dir / NOOP_STUB))
    meta = {
        "total": len(project_names),
        "real": len(real) if not errors else sum(1 for n in project_names if n in real),
        "hooks": hook_count,
        "noop": noop_count,
        "stubbed": hook_count + noop_count,
    }
    return errors, meta


def write_probe(staged_root: Path, project_rows: list[tuple[str, str]],
                keep_tick: str) -> tuple[Path, dict]:
    real = set(REAL_AUTOLOADS)
    if keep_tick == "1":
        real.add("TickService")
    order = [name for name, _value in project_rows]
    paths: dict[str, str] = {}
    for name, value in project_rows:
        if name in real:
            raw = unquote(value)
            paths[name] = raw[1:] if raw.startswith("*") else raw
        elif name in HOOK_STUBS:
            paths[name] = "res://srv/scale_shard/%s" % HOOK_STUBS[name]
        else:
            paths[name] = "res://srv/scale_shard/%s" % NOOP_STUB
    api: dict[str, list[str]] = {}
    for name, methods in REAL_API.items():
        if name in order:
            api[name] = list(methods)
    signals: dict[str, list[str]] = {}
    for name, methods in HOOK_API.items():
        if name in order:
            api[name] = list(methods)
    for name, sigs in HOOK_SIGNALS.items():
        if name in order:
            signals[name] = list(sigs)
    expected = {
        "order": order,
        "paths": paths,
        "api": api,
        "signals": signals,
        "real": len(real),
        "hooks": sum(1 for n in order if n in HOOK_STUBS and n not in real),
        "noop": sum(1 for n in order if n not in real and n not in HOOK_STUBS),
    }
    (staged_root / "__mesh_prod_expected.json").write_text(
        json.dumps(expected), encoding="utf-8"
    )
    probe = '''extends SceneTree

func _initialize() -> void:
\t_run.call_deferred()

func _run() -> void:
\tawait process_frame
\tawait process_frame
\tvar expected_path: String = "res://__mesh_prod_expected.json"
\tvar handle := FileAccess.open(expected_path, FileAccess.READ)
\tif handle == null:
\t\tprint("PROD PROFILE PROBE FAIL: missing expected json")
\t\tquit(1)
\t\treturn
\tvar parsed: Variant = JSON.parse_string(handle.get_as_text())
\tif not (parsed is Dictionary):
\t\tprint("PROD PROFILE PROBE FAIL: bad expected json")
\t\tquit(1)
\t\treturn
\tvar exp: Dictionary = parsed
\tvar order: Array = exp.get("order", [])
\tvar want_paths: Dictionary = exp.get("paths", {})
\tvar failures: int = 0
\tfor raw_name in order:
\t\tvar name: String = str(raw_name)
\t\tvar node: Node = root.get_node_or_null(NodePath(name))
\t\tif node == null:
\t\t\tprint("PROD PROFILE PROBE FAIL: missing autoload " + name)
\t\t\tfailures += 1
\t\t\tcontinue
\t\tvar scrub: Variant = node.get_script()
\t\tvar script_path: String = str(scrub.resource_path) if scrub != null else ""
\t\tvar want: String = str(want_paths.get(name, ""))
\t\tif script_path != want:
\t\t\tprint("PROD PROFILE PROBE FAIL: autoload %s script=%s want=%s" % [name, script_path, want])
\t\t\tfailures += 1
\tvar api_checks: Dictionary = exp.get("api", {})
\tfor raw_name in api_checks.keys():
\t\tvar name2: String = str(raw_name)
\t\tvar node2: Node = root.get_node_or_null(NodePath(name2))
\t\tif node2 == null:
\t\t\tfailures += 1
\t\t\tcontinue
\t\tfor raw_method in api_checks[raw_name]:
\t\t\tvar method: String = str(raw_method)
\t\t\tif not node2.has_method(method):
\t\t\t\tprint("PROD PROFILE PROBE FAIL: %s missing method %s" % [name2, method])
\t\t\t\tfailures += 1
\tvar signal_checks: Dictionary = exp.get("signals", {})
\tfor raw_name in signal_checks.keys():
\t\tvar name3: String = str(raw_name)
\t\tvar node3: Node = root.get_node_or_null(NodePath(name3))
\t\tif node3 == null:
\t\t\tfailures += 1
\t\t\tcontinue
\t\tfor raw_signal in signal_checks[raw_name]:
\t\t\tvar sig: String = str(raw_signal)
\t\t\tif not node3.has_signal(sig):
\t\t\t\tprint("PROD PROFILE PROBE FAIL: %s missing signal %s" % [name3, sig])
\t\t\t\tfailures += 1
\tprint("PROD PROFILE PROBE checked=%d failed=%d real=%d hooks=%d noop=%d" % [
\t\torder.size(), failures, int(exp.get("real", 0)), int(exp.get("hooks", 0)),
\t\tint(exp.get("noop", 0))])
\tif failures == 0:
\t\tprint("PROD PROFILE PROBE PASS")
\tquit(0 if failures == 0 else 1)
'''
    probe_path = staged_root / "__mesh_prod_probe.gd"
    probe_path.write_text(probe, encoding="utf-8")
    return probe_path, expected


def find_godot() -> str:
    for env_key in ("GODOT_BIN",):
        value = os.environ.get(env_key, "").strip()
        if value and (os.path.isfile(value) or shutil.which(value)):
            return value
    found = shutil.which("godot")
    if found:
        return found
    local = Path.home() / ".local" / "bin" / "godot"
    if local.is_file():
        return str(local)
    raise RuntimeError("godot binary not found (set GODOT_BIN or add godot to PATH)")


def check_profile() -> int:
    stage_script = ROOT_DIR / "scripts" / "mesh_prod_shard_project.sh"
    if not stage_script.is_file():
        print("[mesh-prod-check] FAIL: missing %s" % stage_script)
        return 1
    project_rows = parse_autoloads(PROJECT_FILE)
    errors: list[str] = []
    try:
        validate_policy(project_rows, "0", STUB_DIR, GAME_DIR)
        errors.extend(check_source_dependencies(project_rows, GAME_DIR, STUB_DIR, "0"))
    except ValueError as exc:
        print("[mesh-prod-check] FAIL: %s" % exc)
        return 1
    for err in errors:
        print("[mesh-prod-check] FAIL: %s" % err)
    if errors:
        return 1

    keep = tempfile.mkdtemp(prefix="mesh-prod-profile.", dir=os.environ.get("TMPDIR") or None)
    staged_root = Path(keep) / "project"
    try:
        stage = subprocess.run(
            ["sh", str(stage_script), str(staged_root)],
            capture_output=True, text=True,
        )
        if stage.stdout:
            print(stage.stdout.rstrip())
        if stage.stderr:
            print(stage.stderr.rstrip(), file=sys.stderr)
        if stage.returncode != 0:
            print("[mesh-prod-check] FAIL: staging script exited %d" % stage.returncode)
            return 1
        override_rows = parse_autoloads(staged_root / "override.cfg")
        structure_errors, meta = verify_structure(
            project_rows, override_rows, staged_root, STUB_DIR, "0", GAME_DIR
        )
        errors.extend(structure_errors)
        staged_project = parse_autoloads(staged_root / "project.godot")
        if staged_project != project_rows:
            errors.append("staged project.godot differs from game/project.godot")
        for err in errors:
            print("[mesh-prod-check] FAIL: %s" % err)
        if errors:
            return 1

        probe_path, expected = write_probe(staged_root, project_rows, "0")
        godot = find_godot()
        try:
            boot = subprocess.run(
                [godot, "--headless", "--path", str(staged_root), "--script", str(probe_path)],
                capture_output=True, text=True, timeout=90,
            )
        except subprocess.TimeoutExpired:
            print("[mesh-prod-check] FAIL: headless boot timed out after 90 s")
            return 1
        log = (boot.stdout or "") + (boot.stderr or "")
        for line in log.splitlines():
            if line.strip():
                print("[boot] " + line)
        bad_patterns = (
            "SCRIPT ERROR", "Parse Error", "ERROR:", "Failed to load",
            "Nonexistent function", "Invalid call",
        )
        for line in log.splitlines():
            if "libfontconfig" in line:
                continue
            if any(pat in line for pat in bad_patterns):
                errors.append("boot log error: %s" % line.strip())
        if boot.returncode != 0:
            errors.append("headless boot exited %d" % boot.returncode)
        if "PROD PROFILE PROBE PASS" not in log:
            errors.append("headless boot probe did not report PASS")
        if errors:
            for err in errors:
                print("[mesh-prod-check] FAIL: %s" % err)
            return 1
        print(
            "[mesh-prod-check] PASS autoloads=%d real=%d hooks=%d noop=%d stubbed=%d "
            "keep_tick=0 source=%s"
            % (meta["total"], meta["real"], meta["hooks"], meta["noop"],
               meta["stubbed"], PROJECT_FILE)
        )
        return 0
    except (ValueError, OSError, RuntimeError) as exc:
        print("[mesh-prod-check] FAIL: %s" % exc)
        return 1
    finally:
        if os.environ.get("MESH_PROD_CHECK_KEEP") == "1":
            print("[mesh-prod-check] kept temp dir: %s" % keep)
        else:
            shutil.rmtree(keep, ignore_errors=True)


def main(argv: list[str]) -> int:
    if len(argv) >= 2 and argv[1] == "stage":
        if len(argv) != 7:
            print(
                "usage: check_mesh_prod_profile.py stage PROJECT OVERRIDE KEEP_TICK STUB_DIR GAME_ROOT",
                file=sys.stderr,
            )
            return 2
        project_path = Path(argv[2])
        override_path = Path(argv[3])
        keep_tick = argv[4]
        stub_dir = Path(argv[5])
        game_root = Path(argv[6])
        try:
            total, real, stubbed = write_override(
                project_path, override_path, keep_tick, stub_dir, game_root
            )
        except (ValueError, OSError) as exc:
            print("REFUSED: %s" % exc, file=sys.stderr)
            return 1
        print("%d %d %d" % (total, real, stubbed))
        return 0
    return check_profile()


if __name__ == "__main__":
    sys.exit(main(sys.argv))
