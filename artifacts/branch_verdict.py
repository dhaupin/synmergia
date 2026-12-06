import subprocess, re, collections
def sh(a): return subprocess.run(a, capture_output=True, text=True)
staging_lines = set()
missing_by_branch = collections.defaultdict(set)
clean = []
for b in sh(['git','for-each-ref','--format=%(refname:short)','refs/remotes/origin']).stdout.split():
    if b == 'origin/staging': continue
    plus = [l.split()[1] for l in sh(['git','cherry','origin/staging',b]).stdout.splitlines() if l.startswith('+')]
    if not plus:
        clean.append((b, 'contained'))
        continue
    absent = 0
    for sha in plus:
        diff = sh(['git','show','--format=','--unified=0',sha]).stdout
        cand = []
        for line in diff.splitlines():
            if line.startswith('+') and not line.startswith('+++'):
                body = line[1:].strip()
                if len(body) >= 30 and re.search(r'[A-Za-z]{4}', body):
                    cand.append(body)
                    if len(cand) == 3: break
        if not cand: continue
        bad = [c for c in cand if sh(['git','grep','-F','-q','-e',c,'origin/staging']).returncode != 0]
        if bad:
            absent += 1
            for c in bad: missing_by_branch[b].add(c)
    if absent == 0:
        clean.append((b, 'all %d patch(es) present by content' % len(plus)))
    else:
        missing_by_branch[b]
print('branches with NOTHING absent: %d' % len(clean))
for b, why in clean: print('  CLEAN %-56s %s' % (b.replace('origin/',''), why))
print()
print('branches with at least one absent line: %d' % len(missing_by_branch))
for b in sorted(missing_by_branch): print('  REVIEW %-55s %d line(s)' % (b.replace('origin/',''), len(missing_by_branch[b])))
