import { useMemo } from 'react';
import { Link } from 'react-router-dom';
import { ArrowLeft, BookOpen, CheckCircle2, AlertTriangle } from 'lucide-react';

import { graphReport, type GraphBaseline, type GraphOrphan } from '../lib/codex';

// The public data graph report. Everything on this page is computed from the
// same embedded declaration the Codex Related panel reads (scripts/
// sync_godot_data.ts embeds game/data/relations.json as `graph`) and from the
// records in the payload. No count, family or list is hand-written: adding a
// family or a record changes this page on the next sync.

function Stat({ label, value, hint }: { label: string; value: number | string; hint?: string }) {
  return (
    <div className="rounded-xl border border-line bg-surface p-4">
      <p className="text-[11px] uppercase tracking-[0.16em] text-ink-soft">{label}</p>
      <p className="mt-1 font-display text-2xl text-ink">{typeof value === 'number' ? value.toLocaleString() : value}</p>
      {hint && <p className="mt-1 text-[11px] text-ink-soft leading-snug">{hint}</p>}
    </div>
  );
}

function baselineLabel(b: GraphBaseline): string {
  return b.expires;
}

function OrphanRow({ orphan }: { orphan: GraphOrphan }) {
  return (
    <li className="text-sm">
      <div className="flex flex-wrap items-baseline gap-x-2 gap-y-0.5">
        <span className="text-ink">{orphan.name}</span>
        <span className="font-mono text-[11px] text-ink-soft break-all">{orphan.entryId}</span>
        {orphan.leaf !== null ? (
          <span className="text-[10px] uppercase tracking-[0.12em] px-1.5 py-0.5 rounded border border-line text-ink-soft">
            leaf by design
          </span>
        ) : (
          orphan.checkFirst && (
            <span className="text-[10px] uppercase tracking-[0.12em] px-1.5 py-0.5 rounded border border-accent/60 text-accent">
              check first
            </span>
          )
        )}
      </div>
      {orphan.leaf !== null && (
        <p className="mt-0.5 text-xs text-ink-soft leading-snug">{orphan.leaf}</p>
      )}
    </li>
  );
}

export default function CodexGraphPage() {
  const report = useMemo(() => graphReport(), []);
  const { totals } = report;

  const orphansByFamily = useMemo(() => {
    const groups = new Map<string, GraphOrphan[]>();
    for (const orphan of report.orphans) {
      const list = groups.get(orphan.familyLabel) || [];
      list.push(orphan);
      groups.set(orphan.familyLabel, list);
    }
    return [...groups.entries()];
  }, [report]);

  const danglingGroups = useMemo(() => {
    const groups = new Map<
      string,
      { sourceRel: string; field: string; values: string[]; baseline: GraphBaseline | null }
    >();
    for (const d of report.dangling) {
      const key = `${d.sourceRel}|${d.field}`;
      const group = groups.get(key) || { sourceRel: d.sourceRel, field: d.field, values: [], baseline: d.baseline };
      group.values.push(d.value);
      groups.set(key, group);
    }
    return [...groups.values()];
  }, [report]);

  const baselineMatches = useMemo(() => {
    const counts = new Map<string, number>();
    for (const d of report.dangling) {
      if (!d.baseline) continue;
      const key = `${d.baseline.record}|${d.baseline.field}`;
      counts.set(key, (counts.get(key) || 0) + 1);
    }
    return counts;
  }, [report]);

  const checkFirstOrphans = report.orphans.filter((o) => o.checkFirst).length;

  return (
    <div className="max-w-6xl mx-auto px-4 py-12">
      <div className="flex flex-wrap items-center gap-4 mb-6">
        <Link
          to="/"
          className="inline-flex items-center gap-1.5 text-xs text-ink-soft hover:text-accent transition-colors"
        >
          <ArrowLeft className="w-3.5 h-3.5" aria-hidden="true" /> Home
        </Link>
        <Link
          to="/codex"
          className="inline-flex items-center gap-1.5 text-xs text-ink-soft hover:text-accent transition-colors"
        >
          <BookOpen className="w-3.5 h-3.5" aria-hidden="true" /> Back to the Codex
        </Link>
      </div>

      <header className="mb-8">
        <p className="text-[11px] tracking-[0.3em] uppercase text-accent/80 mb-3">The Codex · Data graph</p>
        <h1 className="font-display text-3xl sm:text-4xl mb-3">How the records connect</h1>
        <p className="text-sm text-ink-soft max-w-3xl leading-relaxed">
          This page reads the same relation declaration that drives the Related panel on every Codex
          entry: <span className="font-mono">game/data/relations.json</span>, embedded at sync time.
          Every number below is counted from that declaration and from the records in the payload. No
          list here is written by hand, so a new family or record changes this page on the next sync.
        </p>
      </header>

      <section aria-labelledby="graph-totals-heading" className="mb-10">
        <h2 id="graph-totals-heading" className="sr-only">
          Graph totals
        </h2>
        <div className="grid grid-cols-2 sm:grid-cols-3 lg:grid-cols-5 gap-3">
          <Stat label="Families" value={totals.families} hint="declared data families" />
          <Stat label="Records" value={totals.records} hint="canonical records in the Codex" />
          <Stat
            label="Edge values"
            value={totals.edges}
            hint="reference and literal values the declaration walks"
          />
          <Stat
            label="Orphans"
            value={totals.orphans}
            hint={`${totals.leaves} leaf by design · ${totals.checkFirst} check first`}
          />
          <Stat
            label="Dangling references"
            value={totals.dangling}
            hint={`${totals.baselined} covered by ${totals.baselines} baselines`}
          />
        </div>
      </section>

      <section aria-labelledby="graph-families-heading" className="mb-12">
        <div className="flex items-baseline justify-between gap-4 mb-3">
          <h2 id="graph-families-heading" className="font-display text-2xl">
            Families
          </h2>
          <p className="text-xs text-ink-soft">
            {totals.families} families · {totals.records.toLocaleString()} records ·{' '}
            {totals.edges.toLocaleString()} edge values
          </p>
        </div>
        <p className="text-xs text-ink-soft mb-4 max-w-3xl">
          Edge values count what the relation declaration walks in each family, including the
          path-valued model edges in `pathEdges`. The Related panel shows the resolved
          record-to-record links.
        </p>
        <div className="rounded-xl border border-line bg-surface overflow-hidden">
          <div className="hidden sm:grid grid-cols-[minmax(0,1fr)_6rem_6rem] gap-2 px-4 py-2 border-b border-line text-[11px] uppercase tracking-[0.14em] text-ink-soft">
            <span>Family</span>
            <span className="text-right">Records</span>
            <span className="text-right">Edges</span>
          </div>
          <div className="divide-y divide-line">
            {report.families.map((f) => (
              <details key={f.key} className="group">
                <summary className="cursor-pointer list-none px-4 py-2.5 grid grid-cols-[minmax(0,1fr)_auto] sm:grid-cols-[minmax(0,1fr)_6rem_6rem] gap-2 items-baseline hover:bg-accent/5">
                  <span className="text-sm text-ink">
                    <span className="font-mono text-xs text-ink-soft mr-2">{f.key}</span>
                    {f.label}
                  </span>
                  <span className="text-xs text-ink-soft sm:text-ink text-right tabular-nums">
                    {f.records.toLocaleString()} <span className="sm:hidden">records</span>
                  </span>
                  <span className="hidden sm:block text-xs text-ink text-right tabular-nums">
                    {f.edges.toLocaleString()}
                  </span>
                </summary>
                <div className="px-4 pb-3 pl-6 text-xs text-ink-soft space-y-1">
                  <p>
                    <span className="text-ink-soft">Schema:</span>{' '}
                    <span className="font-mono">{f.schema || '(not declared)'}</span>
                    <span className="mx-2 opacity-50">·</span>
                    <span className="text-ink-soft">id prefix:</span>{' '}
                    <span className="font-mono">{f.idPrefix || '(none)'}</span>
                    <span className="mx-2 opacity-50">·</span>
                    <span className="text-ink-soft">Codex category:</span>{' '}
                    <span className="font-mono">{f.codexCategory}</span>
                  </p>
                  <p>
                    {f.records.toLocaleString()} record{f.records === 1 ? '' : 's'} ·{' '}
                    {f.edges.toLocaleString()} edge value{f.edges === 1 ? '' : 's'}
                  </p>
                </div>
              </details>
            ))}
          </div>
        </div>
      </section>

      <section aria-labelledby="graph-orphans-heading" className="mb-12">
        <h2 id="graph-orphans-heading" className="font-display text-2xl mb-2">
          Orphan records <span className="text-base text-ink-soft">({totals.orphans})</span>
        </h2>
        <div className="rounded-xl border border-line bg-accent/5 p-4 mb-4 text-sm text-ink-soft leading-relaxed max-w-4xl">
          <p>
            <span className="text-ink">This is a list of isolated records, not a bug list.</span> A record
            here has no link in either direction: nothing it points at resolves, and nothing points at
            it. Many are root or singleton records (balance tables, calibration tiers, security gates,
            targets, roots, quality presets, oceans, roads, containers, physics layers, and models
            placed by code), so they are expected to stand alone.
          </p>
          <p className="mt-2">
            <span className="text-ink">Records marked “leaf by design” are declared leaves:</span>{' '}
            no data record points at them, and the declaration gives the reason. They stay in the
            orphan list but are not counted as likely gaps.
          </p>
          <p className="mt-2">
            <span className="text-ink">Records marked “check first” are in a family that other data does
            point into.</span> Their isolation is more likely to be a missing link or an empty reference
            field worth a person's look. There are {checkFirstOrphans} of them below. This page does not
            fix data; it flags it plainly.
          </p>
        </div>
        {orphansByFamily.length === 0 ? (
          <p className="text-sm text-ink-soft">No orphan records.</p>
        ) : (
          <div className="space-y-4">
            {orphansByFamily.map(([label, list]) => (
              <details key={label} className="rounded-xl border border-line bg-surface">
                <summary className="cursor-pointer px-4 py-2.5 flex flex-wrap items-baseline justify-between gap-2">
                  <span className="text-sm text-ink">{label}</span>
                  <span className="text-xs text-ink-soft">
                    {list.length} orphan{list.length === 1 ? '' : 's'}
                    {list.some((o) => o.leaf !== null) && (
                      <span className="ml-2">
                        · {list.filter((o) => o.leaf !== null).length} leaf by design
                      </span>
                    )}
                    {list.some((o) => o.checkFirst) && (
                      <span className="ml-2 text-accent">
                        · {list.filter((o) => o.checkFirst).length} check first
                      </span>
                    )}
                  </span>
                </summary>
                <ul className="px-4 pb-3 pt-1 space-y-1.5 border-t border-line">
                  {list.map((orphan) => (
                    <OrphanRow key={orphan.entryId} orphan={orphan} />
                  ))}
                </ul>
              </details>
            ))}
          </div>
        )}
      </section>

      <section aria-labelledby="graph-dangling-heading" className="mb-12">
        <h2 id="graph-dangling-heading" className="font-display text-2xl mb-2">
          Dangling references <span className="text-base text-ink-soft">({totals.dangling})</span>
        </h2>
        <p className="text-sm text-ink-soft max-w-3xl mb-4 leading-relaxed">
          A dangling reference is a declared reference value that resolves to no record in any of its
          target families. A baseline records an acknowledged break with a reason and an expiry, so it
          is visible here instead of hidden.
        </p>
        {totals.unbaselined > 0 ? (
          <div className="rounded-xl border border-red-500/50 bg-red-500/5 p-4 mb-4 flex items-start gap-3 text-sm text-ink">
            <AlertTriangle className="w-5 h-5 shrink-0 text-red-500" aria-hidden="true" />
            <p>
              <span className="font-bold">{totals.unbaselined} dangling reference{totals.unbaselined === 1 ? '' : 's'} have no baseline.</span>{' '}
              These are real graph breaks and need a person to fix the record or add a baseline.
            </p>
          </div>
        ) : (
          <div className="rounded-xl border border-line bg-surface p-4 mb-4 flex items-start gap-3 text-sm text-ink-soft">
            <CheckCircle2 className="w-5 h-5 shrink-0 text-accent" aria-hidden="true" />
            <p>
              <span className="text-ink">Every dangling reference is covered by an acknowledged baseline.</span>{' '}
              None is an unacknowledged graph break.
            </p>
          </div>
        )}
        {danglingGroups.length === 0 ? (
          <p className="text-sm text-ink-soft">No dangling references found.</p>
        ) : (
          <div className="space-y-3 mb-6">
            {danglingGroups.map((group) => (
              <div key={`${group.sourceRel}|${group.field}`} className="rounded-xl border border-line bg-surface p-4">
                <div className="flex flex-wrap items-baseline gap-x-3 gap-y-1">
                  <h3 className="text-sm text-ink font-mono break-all">{group.sourceRel}</h3>
                  <span className="text-[11px] uppercase tracking-[0.12em] text-ink-soft">field</span>
                  <span className="font-mono text-xs text-ink">{group.field}</span>
                </div>
                <div className="mt-2 flex flex-wrap gap-1.5">
                  {group.values.map((v) => (
                    <span
                      key={v}
                      className="font-mono text-xs px-2 py-1 rounded border border-line bg-surface/60 text-ink break-all"
                    >
                      {v}
                    </span>
                  ))}
                </div>
                {group.baseline ? (
                  <div className="mt-3 border-t border-line pt-2 text-xs text-ink-soft leading-relaxed">
                    <p className="text-ink">
                      <span className="font-mono">dangling-ref</span> · baseline until{' '}
                      {baselineLabel(group.baseline)}
                    </p>
                    <p className="mt-1">{group.baseline.reason}</p>
                  </div>
                ) : (
                  <p className="mt-3 border-t border-line pt-2 text-xs text-red-500">
                    No baseline. This dangling reference is not acknowledged.
                  </p>
                )}
              </div>
            ))}
          </div>
        )}

        <h3 className="font-display text-xl mb-2">
          Acknowledged breaks <span className="text-base text-ink-soft">({report.baselines.length})</span>
        </h3>
        <div className="space-y-2">
          {report.baselines.map((b) => {
            const key = `${b.record}|${b.field}`;
            const matched = baselineMatches.get(key) || 0;
            return (
              <div key={key} className="rounded-xl border border-line bg-surface p-4 text-xs text-ink-soft leading-relaxed">
                <div className="flex flex-wrap items-baseline gap-x-3 gap-y-1">
                  <span className="font-mono text-ink break-all">{b.record}</span>
                  <span className="font-mono text-ink">{b.field}</span>
                  <span className="uppercase tracking-[0.12em] text-[10px]">{b.code}</span>
                  <span className="text-ink">expires {b.expires}</span>
                  <span>
                    {matched > 0
                      ? `${matched} dangling value${matched === 1 ? '' : 's'} in the current mirror`
                      : 'no dangling values in the current mirror'}
                  </span>
                </div>
                <p className="mt-1">{b.reason}</p>
              </div>
            );
          })}
        </div>
      </section>
    </div>
  );
}
