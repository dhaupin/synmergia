import React, { useState } from 'react';
import {
  ShieldCheck,
  KeyRound,
  Crown,
  Lock,
  Unlock,
  RefreshCw,
  Terminal,
  Activity,
  AlertTriangle,
  CheckCircle2,
  Send,
  UserRound,
} from 'lucide-react';
import { AdminCommandReply, AdminModel, rungsFromCatalog } from '../../lib/adminDoor';

// The console renders what the door published and nothing it invented: the
// rung, the keys, the doors and the catalog are the game's own (AdminRank,
// WardGateService.keys_held, AdminCommands.command_catalog). A command typed
// here travels through the door's `admin_command` verb, so the sentence a
// refusal comes back in is the server's, not this component's.

interface Props {
  model: AdminModel | null;
  error: string | null;
  busy: boolean;
  base: string;
  onRefresh: () => void;
  onRun: (line: string) => Promise<AdminCommandReply>;
}

const Chip: React.FC<{ on: boolean; onLabel: string; offLabel: string }> = ({ on, onLabel, offLabel }) => (
  <span
    className={`text-[10px] px-1.5 py-0.5 rounded border font-mono ${
      on
        ? 'bg-emerald-950/70 border-emerald-800/80 text-emerald-400'
        : 'bg-slate-900 border-slate-700 text-slate-500'
    }`}
  >
    {on ? onLabel : offLabel}
  </span>
);

const KeyCard: React.FC<{
  icon: React.ReactNode;
  title: string;
  held: boolean;
  detail: string;
}> = ({ icon, title, held, detail }) => (
  <div className="bg-slate-900 border border-slate-800 rounded-lg p-3 flex flex-col gap-1">
    <div className="flex items-center justify-between">
      <span className="flex items-center gap-1.5 text-xs font-semibold text-slate-200">
        {icon}
        {title}
      </span>
      <Chip on={held} onLabel="HELD" offLabel="NOT HELD" />
    </div>
    <span className="text-[11px] text-slate-500 font-mono">{detail}</span>
  </div>
);

export const AdminDashboardView: React.FC<Props> = ({ model, error, busy, base, onRefresh, onRun }) => {
  const [line, setLine] = useState('');
  const [reply, setReply] = useState<AdminCommandReply | null>(null);
  const [running, setRunning] = useState(false);

  const rungs = model ? rungsFromCatalog(model.commands) : [];
  const player = model?.player;
  const rank = player?.rank ?? 0;
  const ownerLevel = model && model.commands.length ? Math.max(...model.commands.map((c) => c.permission)) : 0;
  const heldRung = rungs.find((r) => r.rank === rank);
  const rankLabel = heldRung?.label ?? player?.rank_label ?? 'none';

  const submit = async (text: string) => {
    const trimmed = text.trim();
    if (!trimmed || running) return;
    setRunning(true);
    try {
      setReply(await onRun(trimmed));
      setLine('');
    } finally {
      setRunning(false);
    }
  };

  const runnable = (usage: string) => !usage.includes('<') && !usage.includes('[');

  return (
    <div className="flex-1 flex flex-col bg-slate-950 text-slate-100 overflow-auto">
      <div className="bg-slate-900 border-b border-slate-800 px-4 py-2 flex flex-wrap items-center justify-between gap-3 text-xs">
        <div className="flex items-center gap-2">
          <ShieldCheck className="w-4 h-4 text-amber-400" />
          <span className="font-bold text-slate-200">Operator console</span>
          <span className="text-slate-500 font-mono">{base}</span>
          <Chip on={Boolean(model?.available)} onLabel="LIVE" offLabel="OFFLINE" />
        </div>
        <button
          type="button"
          onClick={onRefresh}
          disabled={busy}
          className="px-2.5 py-1 rounded bg-slate-800 hover:bg-slate-700 disabled:opacity-50 text-xs flex items-center gap-1.5"
        >
          <RefreshCw className={`w-3.5 h-3.5 ${busy ? 'animate-spin' : ''}`} />
          Refresh
        </button>
      </div>

      {error && (
        <div className="mx-4 mt-3 flex items-start gap-2 rounded-lg border border-amber-800/70 bg-amber-950/40 px-3 py-2 text-xs text-amber-200">
          <AlertTriangle className="w-4 h-4 mt-0.5 shrink-0" />
          <div>
            <div className="font-semibold">The door did not answer.</div>
            <div className="font-mono text-amber-300/80">{error}</div>
            <div className="text-amber-300/60">
              Boot the game with <span className="font-mono">SYN_AGENT=1 SYN_AGENT_DOOR_PORT=3789</span> and
              refresh. Nothing on this page can grant a rung the game did not give.
            </div>
          </div>
        </div>
      )}

      <div className="p-4 flex flex-col gap-4">
        <section className="bg-slate-900 border border-slate-800 rounded-lg p-3">
          <div className="flex flex-wrap items-end justify-between gap-3">
            <div>
              <div className="text-[11px] uppercase tracking-wide text-slate-500">Rung held by this body</div>
              <div className="text-2xl font-bold text-amber-400">{rankLabel}</div>
            </div>
            <div className="text-right text-[11px] text-slate-400 font-mono">
              <div>
                <UserRound className="w-3.5 h-3.5 inline mr-1" />
                {player?.id || '(no body)'}
              </div>
              <div>
                account level {player?.account_level ?? 0}
                {ownerLevel > 0 && <span className="text-slate-600"> (owner {ownerLevel})</span>}
              </div>
            </div>
          </div>
          <div className="mt-3 flex flex-wrap items-center gap-1.5">
            <span className="text-[10px] uppercase tracking-wide text-slate-500 mr-1">Ladder</span>
            {rungs.length === 0 && <span className="text-[11px] text-slate-500">the catalog names no rung</span>}
            {rungs.map((r) => (
              <span
                key={r.rank}
                className={`text-[11px] px-2 py-0.5 rounded border font-mono ${
                  r.rank === rank
                    ? 'bg-amber-500 text-slate-950 border-amber-400 font-semibold'
                    : r.rank < rank
                      ? 'bg-slate-800 text-slate-300 border-slate-700'
                      : 'bg-slate-950 text-slate-600 border-slate-800'
                }`}
              >
                {r.label}
              </span>
            ))}
          </div>
        </section>

        <section className="grid gap-3 sm:grid-cols-3">
          <KeyCard
            icon={<UserRound className="w-3.5 h-3.5 text-amber-400" />}
            title="Body"
            held={Boolean(player?.keys.role)}
            detail="a GM-class character, and no ban on the caller"
          />
          <KeyCard
            icon={<KeyRound className="w-3.5 h-3.5 text-amber-400" />}
            title="Keyring"
            held={Boolean(player?.keys.mounts)}
            detail="the Skywarden mount, from data/gates/gate_warden_keys.tres"
          />
          <KeyCard
            icon={<Crown className="w-3.5 h-3.5 text-amber-400" />}
            title="Owner key"
            held={ownerLevel > 0 && (player?.account_level ?? 0) >= ownerLevel}
            detail={`account level ${player?.account_level ?? 0} of ${ownerLevel || '?'}`}
          />
        </section>

        <section className="bg-slate-900 border border-slate-800 rounded-lg overflow-hidden">
          <div className="px-3 py-2 border-b border-slate-800 flex items-center gap-2 text-xs font-semibold text-slate-200">
            <Activity className="w-3.5 h-3.5 text-amber-400" />
            Doors the ward gate names
          </div>
          <table className="w-full text-xs">
            <thead className="text-slate-500 text-[10px] uppercase tracking-wide">
              <tr>
                <th className="text-left px-3 py-1.5 font-medium">Door</th>
                <th className="text-left px-3 py-1.5 font-medium">Gate</th>
                <th className="text-right px-3 py-1.5 font-medium">This body</th>
              </tr>
            </thead>
            <tbody className="font-mono">
              {(model?.doors ?? []).map((d) => (
                <tr key={`${d.gate}:${d.door}`} className="border-t border-slate-800/60">
                  <td className="px-3 py-1.5 text-slate-200">{d.door}</td>
                  <td className="px-3 py-1.5 text-slate-500">{d.gate}</td>
                  <td className="px-3 py-1.5 text-right">
                    <span className={`inline-flex items-center gap-1 ${d.open ? 'text-emerald-400' : 'text-slate-500'}`}>
                      {d.open ? <Unlock className="w-3 h-3" /> : <Lock className="w-3 h-3" />}
                      {d.open ? 'open' : 'sealed'}
                    </span>
                  </td>
                </tr>
              ))}
              {!model?.doors.length && (
                <tr>
                  <td colSpan={3} className="px-3 py-2 text-slate-500">
                    no door published
                  </td>
                </tr>
              )}
            </tbody>
          </table>
        </section>

        <section className="bg-slate-900 border border-slate-800 rounded-lg overflow-hidden">
          <div className="px-3 py-2 border-b border-slate-800 flex items-center gap-2 text-xs font-semibold text-slate-200">
            <Terminal className="w-3.5 h-3.5 text-amber-400" />
            Commands the server accepts
            <span className="text-slate-500 font-normal">({model?.commands.length ?? 0} in the registry)</span>
          </div>
          <div className="max-h-64 overflow-auto">
            <table className="w-full text-xs">
              <thead className="text-slate-500 text-[10px] uppercase tracking-wide sticky top-0 bg-slate-900">
                <tr>
                  <th className="text-left px-3 py-1.5 font-medium">Usage</th>
                  <th className="text-left px-3 py-1.5 font-medium">Rung</th>
                  <th className="text-left px-3 py-1.5 font-medium">What it does</th>
                  <th className="px-3 py-1.5" />
                </tr>
              </thead>
              <tbody>
                {(model?.commands ?? []).map((c) => (
                  <tr key={c.name} className="border-t border-slate-800/60">
                    <td className="px-3 py-1.5 font-mono text-slate-200 whitespace-nowrap">{c.usage}</td>
                    <td className="px-3 py-1.5">
                      <span
                        className={`text-[10px] px-1.5 py-0.5 rounded border font-mono ${
                          c.needed_rank <= rank
                            ? 'bg-slate-800 border-slate-700 text-slate-300'
                            : 'bg-slate-950 border-slate-800 text-slate-600'
                        }`}
                      >
                        {c.needed_rank_label}
                      </span>
                    </td>
                    <td className="px-3 py-1.5 text-slate-400">{c.description}</td>
                    <td className="px-3 py-1.5 text-right">
                      {runnable(c.usage) && (
                        <button
                          type="button"
                          onClick={() => void submit(`/${c.name}`)}
                          disabled={running || !model?.available}
                          className="text-[10px] px-1.5 py-0.5 rounded bg-slate-800 hover:bg-slate-700 disabled:opacity-40 font-mono"
                        >
                          run
                        </button>
                      )}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          <form
            className="border-t border-slate-800 p-2 flex items-center gap-2"
            onSubmit={(e) => {
              e.preventDefault();
              void submit(line);
            }}
          >
            <span className="text-amber-400 font-mono text-xs">/</span>
            <input
              value={line}
              onChange={(e) => setLine(e.target.value)}
              placeholder="list_players"
              spellCheck={false}
              className="flex-1 bg-slate-950 border border-slate-800 rounded px-2 py-1 text-xs font-mono text-slate-100 outline-none focus:border-amber-600"
            />
            <button
              type="submit"
              disabled={running || !line.trim() || !model?.available}
              className="px-2.5 py-1 rounded bg-amber-500 text-slate-950 text-xs font-semibold disabled:opacity-40 flex items-center gap-1.5"
            >
              <Send className="w-3.5 h-3.5" />
              Run
            </button>
          </form>
          {reply && (
            <div
              className={`px-3 py-2 border-t border-slate-800 text-xs font-mono flex items-start gap-2 ${
                reply.ok ? 'text-emerald-300' : 'text-rose-300'
              }`}
            >
              {reply.ok ? (
                <CheckCircle2 className="w-3.5 h-3.5 mt-0.5 shrink-0" />
              ) : (
                <AlertTriangle className="w-3.5 h-3.5 mt-0.5 shrink-0" />
              )}
              <div>
                <span className="text-slate-500">/{reply.command}</span>{' '}
                {reply.result?.message || reply.reason || (reply.ok ? 'done' : 'refused')}
              </div>
            </div>
          )}
        </section>

        <p className="text-[11px] text-slate-500">
          A rung is never asserted by this page: the door asks{' '}
          <span className="font-mono">AdminRank.of_player</span> and{' '}
          <span className="font-mono">AdminCommands.execute_command</span> answers, so a refusal is the
          server's own sentence and a console cannot buy a rank by claiming one.
        </p>
      </div>
    </div>
  );
};

export default AdminDashboardView;
