import React, { useCallback, useEffect, useState } from 'react';
import { AdminDashboardView } from './AdminDashboardView';
import {
  AdminCommandReply,
  AdminModel,
  DEFAULT_DOOR_URL,
  fetchAdminModel,
  parseCommandLine,
  runAdminCommand,
} from '../../lib/adminDoor';

// The container: one place that talks to the door, one place that holds the
// model. The view is presentational so a receipt can render it from a fixture
// (three rungs) without a running game.

export const AdminConsole: React.FC = () => {
  const [base, setBase] = useState<string>(
    (import.meta.env.VITE_AGENT_DOOR_URL as string | undefined) || DEFAULT_DOOR_URL,
  );
  const [token, setToken] = useState<string>('');
  const [model, setModel] = useState<AdminModel | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState<boolean>(false);

  const refresh = useCallback(async () => {
    setBusy(true);
    try {
      setModel(await fetchAdminModel(base, token));
      setError(null);
    } catch (e) {
      setModel(null);
      setError(e instanceof Error ? e.message : String(e));
    } finally {
      setBusy(false);
    }
  }, [base, token]);

  useEffect(() => {
    void refresh();
  }, [refresh]);

  const run = async (line: string): Promise<AdminCommandReply> => {
    const { command, argv } = parseCommandLine(line);
    try {
      const reply = await runAdminCommand(base, command, argv, token);
      // A command can change what this body may do, so re-read the model after.
      void refresh();
      return reply;
    } catch (e) {
      return {
        ok: false,
        command,
        reason: e instanceof Error ? e.message : String(e),
      };
    }
  };

  return (
    <div className="flex-1 flex flex-col">
      <div className="bg-slate-950 border-b border-slate-800 px-4 py-2 flex flex-wrap items-center gap-2 text-xs">
        <label className="text-slate-500">door</label>
        <input
          value={base}
          onChange={(e) => setBase(e.target.value)}
          spellCheck={false}
          className="w-64 bg-slate-900 border border-slate-800 rounded px-2 py-1 font-mono text-slate-200 outline-none focus:border-amber-600"
        />
        <label className="text-slate-500">token</label>
        <input
          value={token}
          onChange={(e) => setToken(e.target.value)}
          type="password"
          placeholder="only if the door was booted with one"
          spellCheck={false}
          className="w-64 bg-slate-900 border border-slate-800 rounded px-2 py-1 font-mono text-slate-200 outline-none focus:border-amber-600"
        />
      </div>
      <AdminDashboardView
        model={model}
        error={error}
        busy={busy}
        base={base}
        onRefresh={() => void refresh()}
        onRun={run}
      />
    </div>
  );
};

export default AdminConsole;
