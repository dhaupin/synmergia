import { useEffect, useMemo, useState } from 'react';
import { Link } from 'react-router-dom';
import { Search, BookOpen, ArrowLeft } from 'lucide-react';

import {
  buildCodex,
  relatedForEntry,
  CODEX_TOTAL,
  type CodexEntry,
  type CodexField,
  type RelatedGroup,
  type SeenPlace,
  placeMark,
  placeRows,
  readVisitedPlaces,
  nextUnwalkedPlace,
  nextUnwalkedHint,
} from '../lib/codex';

// The Codex: a browsable read of the world's data files. Everything here
// comes from src/data/godot_data.json, which the build regenerates from
// game/data/**/*.tres (scripts/sync_godot_data.ts) -- so the page can never
// claim a field the game does not ship. It is a generic viewer: one entry
// per source file, every authored field, and the engine's own enum labels
// for enum-typed values. Nothing here is curated, so nothing here drifts.

function FieldValue({ field }: { field: CodexField }) {
  if (field.kind === 'color') {
    return (
      <span className="inline-flex items-center gap-2">
        <span
          className="inline-block w-4 h-4 rounded border border-line align-middle"
          style={{ background: field.color }}
          aria-hidden="true"
        />
        <span className="font-mono text-xs">{field.value}</span>
      </span>
    );
  }
  if (field.kind === 'list') {
    return (
      <details className="group">
        <summary className="cursor-pointer text-sm text-ink marker:text-ink-soft">
          {field.value} item{field.value === '1' ? '' : 's'}
        </summary>
        <ul className="mt-1.5 space-y-0.5 pl-4 list-disc marker:text-ink-soft">
          {(field.items || []).map((it, i) => (
            <li key={i} className="text-xs text-ink-soft font-mono break-all">{it}</li>
          ))}
        </ul>
      </details>
    );
  }
  if (field.kind === 'map') {
    return (
      <details className="group">
        <summary className="cursor-pointer text-sm text-ink marker:text-ink-soft">
          {field.value} key{field.value === '1' ? '' : 's'}
        </summary>
        <dl className="mt-1.5 space-y-0.5 pl-4">
          {(field.pairs || []).map((p) => (
            <div key={p.key} className="flex gap-2 text-xs">
              <dt className="text-ink-soft shrink-0">{p.key}</dt>
              <dd className="text-ink font-mono break-all">{p.value}</dd>
            </div>
          ))}
        </dl>
      </details>
    );
  }
  return <span className="text-sm text-ink break-words">{field.value}</span>;
}

function RelatedLinks({
  groups,
  onOpenEntry,
}: {
  groups: RelatedGroup[];
  onOpenEntry: (categoryKey: string, entryId: string) => void;
}) {
  return (
    <div className="mt-2 space-y-3">
      {groups.map((g) => (
        <div key={g.family}>
          <p className="text-[11px] uppercase tracking-[0.14em] text-ink-soft">
            {g.label} <span className="opacity-70">{g.links.length}</span>
          </p>
          <ul className="mt-1.5 flex flex-wrap gap-2">
            {g.links.map((l) => (
              <li key={l.entryId}>
                <button
                  type="button"
                  onClick={() => onOpenEntry(l.categoryKey, l.entryId)}
                  className="group text-left rounded-lg border border-line bg-surface px-2.5 py-1.5 transition-colors hover:border-accent/60"
                >
                  <span className="block text-sm text-ink group-hover:text-accent">{l.name}</span>
                  <span className="block text-[10px] text-ink-soft font-mono break-all">
                    {l.fields.join(', ')}
                  </span>
                </button>
              </li>
            ))}
          </ul>
        </div>
      ))}
    </div>
  );
}

function RelatedPanel({
  entry,
  onOpenEntry,
}: {
  entry: CodexEntry;
  onOpenEntry: (categoryKey: string, entryId: string) => void;
}) {
  const related = relatedForEntry(entry.id);
  const total =
    related.outgoing.reduce((n, g) => n + g.links.length, 0) +
    related.incoming.reduce((n, g) => n + g.links.length, 0);
  return (
    <section className="mt-8 border-t border-line pt-5" aria-labelledby="codex-related-heading">
      <h3
        id="codex-related-heading"
        className="text-[11px] uppercase tracking-[0.24em] text-accent/80 mb-2"
      >
        Related
      </h3>
      {total === 0 ? (
        <p className="text-sm text-ink-soft">No declared links to or from this record.</p>
      ) : (
        <div className="space-y-4">
          {related.outgoing.length > 0 && (
            <div>
              <p className="text-xs text-ink-soft">Points to</p>
              <RelatedLinks groups={related.outgoing} onOpenEntry={onOpenEntry} />
            </div>
          )}
          {related.incoming.length > 0 && (
            <div>
              <p className="text-xs text-ink-soft">Pointed to by</p>
              <RelatedLinks groups={related.incoming} onOpenEntry={onOpenEntry} />
            </div>
          )}
        </div>
      )}
    </section>
  );
}

function PlacesBlock({ places, allPlaces }: { places: SeenPlace[]; allPlaces: SeenPlace[] }) {
  if (places.length === 0) return null;
  // The hint names the next unwalked place across the whole walked ledger,
  // matching the Chronicle hint word for word; the list stays this world's rows.
  const next = nextUnwalkedPlace(allPlaces);
  return (
    <section className="mt-6" aria-labelledby="codex-places-heading">
      <div className="flex items-baseline justify-between gap-3 mb-2">
        <h3
          id="codex-places-heading"
          className="text-[11px] uppercase tracking-[0.24em] text-accent/80"
        >
          Places
        </h3>
        <p className="text-[11px] text-ink-soft" data-next-unwalked={next?.placeId ?? ''}>
          {nextUnwalkedHint(allPlaces)}
        </p>
      </div>
      <ul className="space-y-2">
        {places.map((place) => (
          <li
            key={place.placeId}
            className="rounded-lg border border-line px-3 py-2"
            data-place-id={place.placeId}
          >
            <div className="flex items-baseline justify-between gap-3">
              <span className="text-sm text-ink">{place.title}</span>
              <span
                className={`text-[10px] uppercase tracking-[0.12em] px-1.5 py-0.5 rounded border shrink-0 ${
                  place.seen
                    ? 'border-accent/60 text-accent'
                    : 'border-line text-ink-soft'
                }`}
              >
                {placeMark(place.seen)}
              </span>
            </div>
            {place.overview && (
              <p className="mt-1 text-xs text-ink-soft leading-relaxed">{place.overview}</p>
            )}
          </li>
        ))}
      </ul>
    </section>
  );
}

function EntryDetail({
  entry,
  categoryLabel,
  onOpenEntry,
  places,
}: {
  entry: CodexEntry;
  categoryLabel: string;
  onOpenEntry: (categoryKey: string, entryId: string) => void;
  places: SeenPlace[];
}) {
  const worldKey = entry.categoryKey === 'world_content'
    ? entry.id.slice(entry.categoryKey.length + 1)
    : '';
  const entryPlaces = places.filter((p) => p.world === worldKey);
  return (
    <article className="rounded-xl border border-line bg-surface p-6">
      <p className="text-[11px] uppercase tracking-[0.24em] text-accent/80 mb-2">{categoryLabel}</p>
      <h2 className="font-display text-2xl text-ink leading-tight">{entry.name}</h2>
      {entry.description && (
        <p className="mt-3 text-sm text-ink-soft leading-relaxed">{entry.description}</p>
      )}

      <PlacesBlock places={entryPlaces} allPlaces={places} />

      {entry.fields.length > 0 && (
        <dl className="mt-6 grid grid-cols-1 sm:grid-cols-2 gap-x-6 gap-y-3">
          {entry.fields.map((f) => (
            <div key={f.key} className="border-t border-line pt-2">
              <dt className="text-[11px] uppercase tracking-[0.14em] text-ink-soft">{f.label}</dt>
              <dd className="mt-0.5"><FieldValue field={f} /></dd>
            </div>
          ))}
        </dl>
      )}

      <RelatedPanel entry={entry} onOpenEntry={onOpenEntry} />

      <p className="mt-6 text-[11px] text-ink-soft font-mono break-all">
        {entry.id}
        {entry.source && <span> · {entry.source}</span>}
      </p>
    </article>
  );
}

export default function CodexPage() {
  const categories = useMemo(() => buildCodex(), []);
  const [catKey, setCatKey] = useState(categories[0]?.key ?? '');
  const [query, setQuery] = useState('');
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [visited, setVisited] = useState<Set<string>>(() => new Set());
  const places = useMemo(() => placeRows(visited), [visited]);

  // Read the walked place ids the game wrote to browser storage after mount,
  // so the static prerender never touches window storage.
  useEffect(() => {
    setVisited(readVisitedPlaces());
  }, []);

  const activeCat = categories.find((c) => c.key === catKey) ?? categories[0];

  const filtered = useMemo(() => {
    if (!activeCat) return [];
    const q = query.trim().toLowerCase();
    if (!q) return activeCat.entries;
    return activeCat.entries.filter((e) => e.search.includes(q));
  }, [activeCat, query]);

  const selected = filtered.find((e) => e.id === selectedId) ?? filtered[0] ?? null;

  const selectCategory = (key: string) => {
    setCatKey(key);
    setQuery('');
    setSelectedId(null);
  };

  const openEntry = (categoryKey: string, entryId: string) => {
    setCatKey(categoryKey);
    setQuery('');
    setSelectedId(entryId);
  };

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
          to="/codex/graph"
          className="inline-flex items-center gap-1.5 text-xs text-ink-soft hover:text-accent transition-colors"
        >
          Data graph
        </Link>
      </div>

      <header className="mb-8">
        <p className="text-[11px] tracking-[0.3em] uppercase text-accent/80 mb-3">The Codex</p>
        <h1 className="font-display text-3xl sm:text-4xl mb-3">Everything the world is made of</h1>
        <p className="text-sm text-ink-soft max-w-2xl leading-relaxed">
          A direct read of the world's data files — every entry with every field it actually
          carries, and the engine's own names for its enums.{' '}
          <span className="text-ink">{CODEX_TOTAL.toLocaleString()} files</span> across{' '}
          {categories.length} categories. Nothing here is summarized; it is what the .tres files say.
        </p>
      </header>

      {/* Category rail */}
      <div className="flex flex-wrap gap-2 mb-6" role="group" aria-label="Codex categories">
        {categories.map((c) => {
          const active = c.key === activeCat?.key;
          return (
            <button
              key={c.key}
              onClick={() => selectCategory(c.key)}
              aria-pressed={active}
              className={`text-xs px-3 py-1.5 rounded-full border transition-colors ${
                active
                  ? 'border-accent text-accent bg-accent/10'
                  : 'border-line text-ink-soft hover:border-accent/60 hover:text-ink'
              }`}
            >
              {c.label}
              <span className="ml-1.5 text-[10px] opacity-80">{c.entries.length}</span>
            </button>
          );
        })}
      </div>

      {activeCat && <p className="text-xs text-ink-soft mb-6 max-w-2xl">{activeCat.blurb}</p>}

      <div className="grid grid-cols-1 lg:grid-cols-[minmax(0,22rem)_minmax(0,1fr)] gap-6">
        {/* List column */}
        <div>
          <div className="relative mb-3">
            <Search className="absolute left-3 top-1/2 -translate-y-1/2 w-4 h-4 text-ink-soft" aria-hidden="true" />
            <input
              type="text"
              value={query}
              onChange={(e) => setQuery(e.target.value)}
              placeholder={`Search ${activeCat?.label.toLowerCase() ?? ''}…`}
              aria-label={`Search ${activeCat?.label ?? 'the Codex'}`}
              className="w-full rounded-lg border border-line bg-surface pl-9 pr-3 py-2 text-sm text-ink placeholder:text-ink-soft/70 focus:border-accent"
            />
          </div>
          <div className="rounded-xl border border-line bg-surface/60 overflow-hidden">
            <ul className="max-h-[32rem] overflow-y-auto divide-y divide-line" aria-label={activeCat ? `${activeCat.label} files` : 'Codex files'}>
              {filtered.length === 0 && (
                <li className="px-4 py-6 text-sm text-ink-soft text-center">
                  Nothing matches “{query}”.
                </li>
              )}
              {filtered.map((e) => {
                const active = selected?.id === e.id;
                return (
                  <li key={e.id}>
                    <button
                      onClick={() => setSelectedId(e.id)}
                      aria-pressed={active}
                      className={`w-full text-left px-4 py-2.5 transition-colors ${
                        active ? 'bg-accent/10' : 'hover:bg-accent/5'
                      }`}
                    >
                      <span className={`text-sm ${active ? 'text-accent' : 'text-ink'}`}>
                        {e.name}
                      </span>
                      {e.scriptClass && (
                        <span className="ml-2 text-[10px] text-ink-soft">{e.scriptClass}</span>
                      )}
                    </button>
                  </li>
                );
              })}
            </ul>
          </div>
          <p className="mt-2 text-[11px] text-ink-soft" aria-live="polite">
            {filtered.length} {filtered.length === 1 ? 'file' : 'files'}
          </p>
        </div>

        {/* Detail column */}
        <div>
          {selected ? (
            <EntryDetail
              entry={selected}
              categoryLabel={activeCat?.label ?? ''}
              onOpenEntry={openEntry}
              places={places}
            />
          ) : (
            <div className="rounded-xl border border-line bg-surface p-8 text-center text-ink-soft">
              <BookOpen className="w-8 h-8 mx-auto mb-3 opacity-50" aria-hidden="true" />
              <p className="text-sm">Pick an entry to read it.</p>
            </div>
          )}
        </div>
      </div>
    </div>
  );
}
