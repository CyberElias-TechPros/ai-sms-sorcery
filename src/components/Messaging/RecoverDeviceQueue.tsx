import { useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import { toast } from 'sonner';
import { Button } from '@/components/ui-custom/Button';
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { api } from '@/lib/api';
import { useSendQueue } from '@/hooks/useSendQueue';

interface Props { onRecovered: () => void }

/** Explicitly rebuild a local queue; a queued server row is not proof of non-delivery. */
export default function RecoverDeviceQueue({ onRecovered }: Props) {
  const [open, setOpen] = useState(false);
  const [page, setPage] = useState(1);
  const [selected, setSelected] = useState<string[]>([]);
  const [confirmed, setConfirmed] = useState(false);
  const { start, isActive } = useSendQueue();
  const query = useQuery({
    queryKey: ['device-pending', page],
    queryFn: () => api.listPendingDeviceMessages(page),
    enabled: open,
    staleTime: 0,
    refetchOnMount: 'always',
  });

  const changeOpen = (value: boolean) => {
    setOpen(value);
    if (value) { setPage(1); setSelected([]); setConfirmed(false); }
  };
  const changePage = (next: number) => { setPage(next); setSelected([]); setConfirmed(false); };
  const recover = () => {
    if (!query.data || query.isFetching || !confirmed || !selected.length) return;
    const items = query.data.items.filter((item) => selected.includes(item.id));
    if (!items.length || items.length !== selected.length) {
      toast.error('The selection changed. Refresh the list and review it again.');
      return;
    }
    try {
      start({
        body: items[0].body,
        recipients: items.map((m) => ({ messageId: m.id, name: m.toName || m.recipient, phone: m.recipient, channel: m.channel, body: m.body })),
      });
      setOpen(false);
      onRecovered();
      toast.success(`Recovered ${items.length} message record(s). Review each before sending.`);
    } catch (error) {
      toast.error(error instanceof Error ? error.message : 'Could not recover the queue');
    }
  };

  return <>
    <Button variant="outline" size="sm" className="w-full" onClick={() => changeOpen(true)} disabled={isActive}>
      Recover pending device messages
    </Button>
    <Dialog open={open} onOpenChange={changeOpen}>
      <DialogContent className="sm:max-w-xl max-h-[90vh] overflow-y-auto">
        <DialogHeader>
          <DialogTitle>Recover device messages</DialogTitle>
          <DialogDescription>
            These records have no saved outcome. They may already have been sent from a phone. Check your phone history before selecting anything to avoid duplicates. Recovery does not send messages.
          </DialogDescription>
        </DialogHeader>
        <p className="text-xs text-muted-foreground">Use only one device and tab for a queue. Opt-outs are checked again before each handoff, but you must also review recent replies and permission yourself.</p>
        {query.isLoading && <p role="status" className="text-sm">Loading pending records…</p>}
        {query.isError && <div className="text-sm text-destructive">Could not load pending messages. <Button variant="outline" size="sm" onClick={() => void query.refetch()}>Retry</Button></div>}
        {query.data && <>
          <p className="text-sm">{query.data.total} pending record(s) · select on this page only</p>
          <div className="max-h-64 overflow-y-auto space-y-2">
            {query.data.items.length === 0 && <p className="text-sm text-muted-foreground">No records on this page.</p>}
            {query.data.items.map((m) => <label key={m.id} className="flex items-start gap-2 rounded-md border p-3 text-sm">
              <input type="checkbox" checked={selected.includes(m.id)} onChange={(event) => { setConfirmed(false); setSelected((old) => event.target.checked ? [...old, m.id] : old.filter((id) => id !== m.id)); }} />
              <span className="min-w-0"><span className="font-medium">{m.toName || m.recipient}</span> · {m.recipient} · {m.channel.toUpperCase()}<br />
                <span className="text-muted-foreground">Staged {new Date(m.createdAt).toLocaleString()} · outcome unknown</span>
                {m.suppressed && <span className="block text-destructive">Currently opted out — do not send; you can skip it in the queue.</span>}
                <span className="block whitespace-pre-wrap break-words mt-1">{m.body}</span>
              </span>
            </label>)}
          </div>
          <div className="flex justify-between items-center text-sm">
            <Button variant="ghost" size="sm" onClick={() => changePage(page - 1)} disabled={page <= 1 || query.isFetching}>Previous</Button>
            <span>Page {page}</span>
            <Button variant="ghost" size="sm" onClick={() => changePage(page + 1)} disabled={page * query.data.pageSize >= query.data.total || query.isFetching}>Next</Button>
          </div>
          <label className="flex gap-2 text-sm"><input type="checkbox" checked={confirmed} onChange={(e) => setConfirmed(e.target.checked)} /> I checked phone history and understand that the app cannot determine whether these were sent.</label>
          <Button onClick={recover} disabled={!confirmed || !selected.length || query.isFetching || isActive}>Recover {selected.length} selected</Button>
        </>}
      </DialogContent>
    </Dialog>
  </>;
}
