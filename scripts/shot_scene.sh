#!/bin/sh
# shot_scene.sh -- rendered frames for a visual PR, written OUTSIDE the repo.
#
# A PR that touches terrain, landmarks, props or UI carries two or three real
# pictures. This is the one way to take them: it boots under a throwaway X
# display (scripts/gl_stage.sh stages the software GPU), walks the first-boot
# journey, stands the body on a fixed spot, aims the camera, and copies the
# engine's own frame out. Nothing is committed -- `game/captures/` is
# gitignored and $OUT is outside the tree by default.
#
# Usage:
#   sh scripts/shot_scene.sh                     # every spot in SPOTS
#   sh scripts/shot_scene.sh plaza capitol       # named spots only
#   sh scripts/shot_scene.sh --list              # what the spots are
#   OUT=~/syn_shots/round sh scripts/shot_scene.sh plaza
#   SIZE=1280x720 SETTLE=20 sh scripts/shot_scene.sh plaza
#   sh scripts/shot_scene.sh --probe probe_biome_hub_frames
#
# Env: OUT (default ~/syn_shots/<date>/<SYN_LANE>), SIZE (1280x720), SETTLE
#      (12 s, the clipmap's stream time), DOOR_PORT (3789), GODOT_BIN,
#      RENDERER (vulkan on lavapipe; opengl3 where the X server has GLX).
#
# The frame is the ENGINE's: the door answers `mode:"image", provider:"engine"`,
# the same capture path `play_native.sh` serves. Never add a third one --
# scripts/test_see_parity.mjs fails a rig that screenshots the page itself.
#
# --probe runs a named probe instead of the live client: every
# `SYN_*_FRAMES_DIR` the probe reads is pointed at $OUT, discovered from its own
# source, so a new frames probe needs no change here.
set -eu

REPO_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
GODOT_BIN=${GODOT_BIN:-godot}
DOOR_PORT=${DOOR_PORT:-${SYN_AGENT_DOOR_PORT:-3789}}
SETTLE=${SETTLE:-12}
SIZE=${SIZE:-1280x720}
W=${SIZE%x*}
H=${SIZE#*x}
LANE=$(printf '%s' "${SYN_LANE:-shots}" | tr -c 'A-Za-z0-9._-' '-')
OUT=${OUT:-$HOME/syn_shots/$(date +%Y-%m-%d)/$LANE}
# Where the door writes its frames. The driver reads this dir when a heavy view
# outlives the door's own HTTP budget: the PNG lands either way.
SHOT_CAPTURES="$REPO_ROOT/game/captures/agent"
export SHOT_CAPTURES

# The fixed spots. A spot is a WaypointMarks mark (a zone id, a gateway pin, an
# NPC, a handle) plus a camera aim in the door's MILLIRADIAN units.
SPOTS="plaza village capitol pans causeway arch"

spot_mark() {
	case $1 in
		plaza) echo zone_starter_plains ;;
		village) echo zone_village_center ;;
		capitol) echo zone_nexus_central ;;
		pans) echo zone_sun_pans ;;
		causeway) echo zone_biome_swamp_causeway ;;
		arch) echo zone_biome_badlands_arch ;;
		*) echo "" ;;
	esac
}

spot_look() {
	case $1 in
		plaza) echo "0 -120" ;;
		village) echo "0 -80" ;;
		capitol) echo "900 -60" ;;
		pans) echo "1500 -120" ;;
		causeway) echo "-700 -100" ;;
		arch) echo "400 -100" ;;
		*) echo "0 -100" ;;
	esac
}

usage() {
	sed -n '2,/^set -eu/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'
}

## The door driving lives in one python block: the wire is JSON, and a shell
## reader of it is a second parser (the repo's law: one reader per contract).
drive_game() {
	python3 - "$DOOR_PORT" "$OUT" "$SETTLE" "$@" <<'PY'
import json, os, shutil, sys, time, urllib.request

port, out, settle = int(sys.argv[1]), sys.argv[2], float(sys.argv[3])
# `plaza capitol` and `plaza,capitol` are one list: the shell hands
# each name as its own argv, and a comma is how a caller quotes it.
spots = [s for a in sys.argv[4:] for s in a.replace(",", " ").split()]
base = f"http://127.0.0.1:{port}"

def call(path, body=None, timeout=120):
    data = json.dumps(body).encode() if body is not None else b"{}"
    req = urllib.request.Request(f"{base}/{path}", data=data, method="POST",
                                 headers={"Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return json.load(r)
    except Exception as exc:
        # A world entry answers 504 while the scene builds; the state still
        # changes, so a slow verb is not a failure -- the waits below decide.
        # The text is kept so a refusal can be reported instead of "no image".
        return {"_err": f"{type(exc).__name__}: {exc}"}

def wait(pred, budget=240.0, every=1.0):
    end = time.time() + budget
    while time.time() < end:
        try:
            if pred(call("observe")):
                return True
        except Exception:
            pass
        time.sleep(every)
    return False

def label_rows(obs):
    return obs.get("rows") or obs.get("actions") or []

def spoken(row):
    # A surface row speaks its label as `name`; an older action row used
    # `action`. One reader, both spellings, never a guess about which.
    return str(row.get("name") or row.get("action") or "")

def click(label):
    """Press a UI stop by its spoken label (exact, then substring)."""
    rows = label_rows(call("observe"))
    low = label.lower()
    hit = next((r for r in rows if spoken(r).lower() == low), None)
    if hit is None:
        hit = next((r for r in rows if low in spoken(r).lower()), None)
    if hit is None:
        return False, f"no row speaks {label!r}"
    verb = (hit.get("actions") or hit.get("verbs") or ["activate"])[0]
    ans = call("act", {"id": hit.get("id"), "verb": verb})
    return bool(ans.get("ok")), str(ans.get("reason", ""))

JOURNEY = ["Start playing", "Continue offline", "Create New",
           "Choose Human", "Play Warrior", "Enter World",
           "Play selected character"]

def journey():
    # The same first-boot walk every mode takes. A stop that is already past
    # simply has no row and the next one does, so each label is a bounded retry
    # rather than a required step.
    for label in JOURNEY:
        for _ in range(10):
            ok, why = click(label)
            if ok:
                break
            time.sleep(2.0)
        time.sleep(1.5)

journey()
if not wait(lambda o: bool(o.get("in_world")), budget=240):
    print("[shot] the body never reached the world", file=sys.stderr)
    sys.exit(1)
# `ready` is the world's own verdict on its content waves; on a software
# renderer they land slowly, so this is a preference, not a gate -- the frame
# itself is the receipt of what was drawn.
wait(lambda o: bool(o.get("ready", True)), budget=120)

marks = {"plaza": "zone_starter_plains", "village": "zone_village_center",
         "capitol": "zone_nexus_central", "pans": "zone_sun_pans",
         "causeway": "zone_biome_swamp_causeway", "arch": "zone_biome_badlands_arch"}
looks = {"plaza": (0, -120), "village": (0, -80), "capitol": (900, -60),
         "pans": (1500, -120), "causeway": (-700, -100), "arch": (400, -100)}

failed = 0
for spot in spots:
    if spot not in marks:
        print(f"[shot] unknown spot {spot!r}", file=sys.stderr)
        failed += 1
        continue
    got = call("act", {"id": "go_to", "value": {"mark": marks[spot]}})
    # An empty answer is a slow verb (the door's own timeout), not a refusal:
    # only a reply that SAYS it refused counts as one.
    if got and not got.get("ok"):
        print(f"[shot] {spot}: go_to refused: {got.get('reason')}", file=sys.stderr)
        failed += 1
        continue
    # A loading overlay is a frame of the loader, not of the place: it is the
    # one row a spot must not be photographed through.
    if not wait(lambda o: not any(str(r.get("name", "")).startswith("Loading")
                                  for r in label_rows(o)), budget=180):
        print(f"[shot] {spot}: still loading", file=sys.stderr)
    yaw, pitch = looks[spot]
    call("act", {"id": "look", "value": {"yaw": yaw, "pitch": pitch}})
    # The clipmap streams around the new seat; a frame taken at once shows the
    # old chunk ring, so pin the sample moment (the receipt law).
    time.sleep(settle)
    frame = {}
    started = time.time()
    for _try in range(3):
        frame = call("see", {"label": spot}, timeout=300)
        if frame.get("mode") == "image" and frame.get("path"):
            break
        time.sleep(5)
    if not (frame.get("mode") == "image" and frame.get("path")):
        # A heavy view can outlive the door's own HTTP budget: the PNG is still
        # written, so the capture dir is the second reader of the same fact.
        caps = os.environ.get("SHOT_CAPTURES", "")
        for _poll in range(24):
            seen = []
            if caps and os.path.isdir(caps):
                seen = [os.path.join(caps, n) for n in os.listdir(caps)
                        if n.startswith(f"see_{spot}_") and n.endswith(".png")]
                seen = [p for p in seen if os.path.getmtime(p) >= started - 1]
            if seen:
                frame = {"mode": "image",
                         "path": max(seen, key=os.path.getmtime)}
                break
            time.sleep(5)
    if frame.get("mode") != "image" or not frame.get("path"):
        print(f"[shot] {spot}: no image ({frame.get('reason') or frame.get('mode')}"
              f"{frame.get('_err') or ''})", file=sys.stderr)
        failed += 1
        continue
    dest = os.path.join(out, f"{spot}.png")
    shutil.copyfile(frame["path"], dest)
    print(f"[shot] {spot} -> {dest} ({os.path.getsize(dest)} bytes, "
          f"{frame.get('width')}x{frame.get('height')})", file=sys.stderr)
sys.exit(1 if failed else 0)
PY
}

run_game() {
	mkdir -p "$OUT"
	_log=$(mktemp /tmp/shot_boot.XXXXXX.log)
	echo "[shot] booting the client ($SIZE) -> $OUT" >&2
	SYN_AGENT_DOOR_PORT="$DOOR_PORT" GODOT_BIN="$GODOT_BIN" \
		sh "$REPO_ROOT/scripts/play_native.sh" "$W" "$H" >"$_log" 2>&1 &
	_boot=$!
	trap 'kill "$_boot" 2>/dev/null' EXIT INT TERM
	_i=0
	while [ "$_i" -lt 240 ]; do
		if curl -s -m 2 "http://127.0.0.1:$DOOR_PORT/health" | grep -q '"ok": *true'; then
			break
		fi
		_i=$((_i + 1))
		sleep 1
	done
	if [ "$_i" -ge 240 ]; then
		echo "[shot] the door never answered; tail of $_log:" >&2
		tail -20 "$_log" >&2
		exit 1
	fi
	_rc=0
	drive_game "$@" || _rc=$?
	kill "$_boot" 2>/dev/null || true
	trap - EXIT INT TERM
	if [ "$_rc" -eq 0 ]; then
		echo "[shot] frames in $OUT" >&2
	fi
	exit "$_rc"
}

run_probe() {
	_name=$1
	_script="$REPO_ROOT/game/tests/$_name.gd"
	[ -f "$_script" ] || _script="$REPO_ROOT/game/tests/$_name"
	[ -f "$_script" ] || { echo "[shot] no such probe: $1" >&2; exit 2; }
	mkdir -p "$OUT"
	# Every SYN_*_FRAMES_DIR the probe reads, discovered from its own source, so
	# a new frames probe is captured without touching this script.
	_vars=$(grep -o 'SYN_[A-Z_]*FRAMES_DIR' "$_script" | sort -u)
	[ -z "$_vars" ] && _vars="SYN_FRAMES_DIR"
	_env=""
	for _v in $_vars; do _env="$_env $_v=$OUT"; done
	echo "[shot] probe $_name -> $OUT ($_vars)" >&2
	. "$REPO_ROOT/scripts/gl_stage.sh"
	gl_stage_env "$W" "$H"
	cd "$REPO_ROOT"
	# shellcheck disable=SC2086
	gl_stage_run "$W" "$H" env $_env "$GODOT_BIN" --path game/ \
		--rendering-driver "$RENDERER" --resolution "${W}x${H}" \
		--script "res://tests/$(basename "$_script")"
}

case ${1:-} in
	-h|--help) usage ;;
	--list)
		for _s in $SPOTS; do
			printf '%-10s %-28s look: %s\n' "$_s" "$(spot_mark "$_s")" "$(spot_look "$_s")"
		done
		;;
	--probe) shift; [ $# -ge 1 ] || { usage; exit 2; }; run_probe "$1" ;;
	"") run_game $SPOTS ;;
	*) run_game "$@" ;;
esac
