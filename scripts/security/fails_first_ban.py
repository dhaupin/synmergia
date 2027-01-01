#!/usr/bin/env python3
"""Fails-first receipts: remove one guard, run the suite, expect RED, restore.

Each entry names the file, the exact text to break, the replacement, and the
leg the red must name. A guard whose removal leaves the suite green is not a
guard.
"""
import subprocess, sys, os

FW = 'game/core/utils/app_firewall.gd'
NM = 'game/core/autoload/network_manager.gd'
LS = 'game/core/services/login_service.gd'
BA = 'game/core/admin/ban_authority.gd'

GUARDS = [
    ("G1 the ledger is the NAMED durable store",
     FW,
     '\treturn DictStore.new(BAN_STORE_NAME)',
     '\treturn DictStore.new()',
     'leg 1'),

    ("G2 the ban keys off the ACCOUNT",
     FW,
     '\tvar acct := _account_for(id)\n\treturn acct if acct != "" else id',
     '\treturn id',
     'leg 2'),

    ("G3 the door reads the ledger",
     NM,
     '\tif not _firewall.is_banned(id):\n\t\treturn ""',
     '\tif true:\n\t\treturn ""',
     'leg 3'),

    ("G4 the identity door refuses too",
     LS,
     '\tif nm.has_method("ban_refusal_for"):',
     '\tif false and nm.has_method("ban_refusal_for"):',
     'leg 4'),

    ("G5 a ban drops the live sessions it binds",
     NM,
     '\tvar dropped := enforce_ban(player_id)',
     '\tvar dropped := 0',
     'leg 5b'),

    ("G6 an unreadable row refuses entry",
     FW,
     '\t\t\t_unreadable_bans[id] = "unreadable permanent ban row"\n\t\t\tcontinue',
     '\t\t\tcontinue',
     'leg 8'),

    ("G7 the GM-class key",
     BA,
     '\tif not is_gm_class:\n\t\treturn "only a GM-class character may %s" % action',
     '\tif false:\n\t\treturn ""',
     'leg 9'),

    ("G9 every shard re-reads the ledger for live sessions",
     NM,
     'func sweep_bans() -> int:\n\tif _firewall == null:\n\t\treturn 0',
     'func sweep_bans() -> int:\n\tif true:\n\t\treturn 0',
     'leg 5c'),

    ("G8 a banned caller may not act",
     BA,
     '\tif caller_banned:\n\t\treturn "a banned character may not %s (ask another administrator)" % action',
     '\tif false:\n\t\treturn ""',
     'leg 10'),
]

GODOT = os.path.expanduser('~/.local/bin/godot')
env = dict(os.environ)
env['PATH'] = os.path.expanduser('~/.local/bin') + ':' + env.get('PATH', '')

def run_suite():
    p = subprocess.run([GODOT, '--headless', '--path', 'game', '--script',
                        'res://tests/test_ban_source.gd'],
                       capture_output=True, text=True, timeout=300, env=env)
    out = p.stdout + p.stderr
    red_legs = [ln.strip() for ln in out.splitlines() if 'FAIL: leg' in ln]
    return p.returncode, out, red_legs

print("baseline...", flush=True)
rc, out, _ = run_suite()
print("baseline rc=%d %s" % (rc, 'GREEN' if rc == 0 else 'RED'), flush=True)
if rc != 0:
    sys.exit("baseline is not green; refusing to grade guards")

results = []
for name, path, old, new, want_leg in GUARDS:
    src = open(path, encoding='utf-8').read()
    if old not in src:
        results.append((name, 'PATCH-MISSED', ''))
        print("%s: PATCH MISSED" % name, flush=True)
        continue
    open(path, 'w', encoding='utf-8').write(src.replace(old, new, 1))
    try:
        rc, out, red = run_suite()
    finally:
        subprocess.run(['git', 'checkout', '--', path], check=True)
    named = any(want_leg in r for r in red)
    verdict = 'RED(%s)' % ('names ' + want_leg if named else 'other leg!') if rc != 0 else 'STILL GREEN'
    results.append((name, verdict, '; '.join(r.replace('ERROR: FAIL: ', '') for r in red[:3])))
    print("%s: %s | %s" % (name, verdict, results[-1][2][:160]), flush=True)

print("\n=== SUMMARY ===")
for name, verdict, detail in results:
    print("%-46s %s" % (name, verdict))
bad = [r for r in results if not r[1].startswith('RED(names')]
print("\n%s" % ("ALL GUARDS PROVEN" if not bad else "UNPROVEN: %s" % [b[0] for b in bad]))
