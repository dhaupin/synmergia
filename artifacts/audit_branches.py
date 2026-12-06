import subprocess, re, collections

def sh(args):
    return subprocess.run(args, capture_output=True, text=True)

shas = [l.strip() for l in open('/tmp/plus.txt') if l.strip()]

bysha = collections.defaultdict(list)
branches = sh(['git', 'for-each-ref', '--format=%(refname:short)', 'refs/remotes/origin']).stdout.split()
for b in branches:
    if b == 'origin/staging':
        continue
    out = sh(['git', 'cherry', 'origin/staging', b]).stdout
    for line in out.splitlines():
        if line.startswith('+'):
            bysha[line.split()[1]].append(b.replace('origin/', ''))

missing = []
present = 0
for sha in shas:
    diff = sh(['git', 'show', '--format=', '--unified=0', sha]).stdout
    cand = []
    for line in diff.splitlines():
        if line.startswith('+') and not line.startswith('+++'):
            body = line[1:].strip()
            if len(body) >= 30 and re.search(r'[A-Za-z]{4}', body):
                cand.append(body)
                if len(cand) == 3:
                    break
    if not cand:
        present += 1
        continue
    hits = [sh(['git', 'grep', '-F', '-q', '-e', body, 'origin/staging']).returncode == 0 for body in cand]
    if all(hits):
        present += 1
    else:
        missing.append((sha, cand, hits))

print('checked %d, present %d, MISSING %d' % (len(shas), present, len(missing)))
print()
for sha, cand, hits in missing:
    subj = sh(['git', 'log', '-1', '--format=%cs %s', sha]).stdout.strip()
    br = ', '.join(sorted(bysha.get(sha, ['?'])))
    print('MISSING [%s] %s' % (sha[:8], subj[:100]))
    print('        branch(es): %s' % br)
    for body, hit in zip(cand, hits):
        print('        %s %s' % ('OK    ' if hit else 'ABSENT', body[:95]))
