// The checked leaf rule: every codex-graph orphan must be listed in the
// leaf manifest. A new orphan that is not listed is a gate failure.
//
// Kept as a small pure module so check_leaf_manifest.mjs and the codex graph
// test share ONE rule, and the test can prove the rule fails on a new orphan.

const normalize = (p) => String(p || '').replace(/\\/g, '/');

export function unlistedOrphanFailures(manifestLeaves, orphans) {
  const listed = new Set(
    (Array.isArray(manifestLeaves) ? manifestLeaves : [])
      .map((leaf) => normalize(leaf && leaf.path))
      .filter(Boolean),
  );
  const failures = [];
  for (const orphan of Array.isArray(orphans) ? orphans : []) {
    const path = normalize(orphan && orphan.source);
    if (!listed.has(path)) {
      failures.push(`new leaf with no manifest entry: ${path}${orphan && orphan.checkFirst ? ' (check-first orphan)' : ''}`);
    }
  }
  return failures;
}
