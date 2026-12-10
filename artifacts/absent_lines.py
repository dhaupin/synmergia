import subprocess, re
def sh(a): return subprocess.run(a, capture_output=True, text=True)
for b in ['origin/feat/wild-1204','origin/world/layers-1205','origin/feat/icon-door',
          'origin/freebuff/c7378c158f5585a2e5d359fb-issues-1',
          'origin/freebuff/c7378c158f5585a2e5d359fb-sky-1',
          'origin/freebuff/c7378c158f5585a2e5d359fb-respawn-1',
          'origin/deps/gamestruct-1.6.0-npm']:
    print('=== ' + b.replace('origin/',''))
    seen = set()
    plus = [l.split()[1] for l in sh(['git','cherry','origin/staging',b]).stdout.splitlines() if l.startswith('+')]
    for sha in plus:
        diff = sh(['git','show','--format=','--unified=0',sha]).stdout
        cand = []
        for line in diff.splitlines():
            if line.startswith('+') and not line.startswith('+++'):
                body = line[1:].strip()
                if len(body) >= 30 and re.search(r'[A-Za-z]{4}', body):
                    cand.append(body)
                    if len(cand) == 3: break
        for c in cand:
            if sh(['git','grep','-F','-q','-e',c,'origin/staging']).returncode != 0 and c not in seen:
                seen.add(c)
                print('   ABSENT: %s' % c[:110])
