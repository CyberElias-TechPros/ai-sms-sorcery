import { useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { toast } from 'sonner';
import { Button } from '@/components/ui-custom/Button';
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { api } from '@/lib/api';

export default function SuppressionManager() {
  const [open, setOpen] = useState(false);
  const [phone, setPhone] = useState('');
  const [page, setPage] = useState(1);
  const [restoring, setRestoring] = useState<string | null>(null);
  const [note, setNote] = useState('');
  const [confirmed, setConfirmed] = useState(false);
  const qc = useQueryClient();
  const list = useQuery({ queryKey: ['suppressions', page], queryFn: () => api.listSuppressions(page), enabled: open });
  const mutation = useMutation({
    mutationFn: api.changeSuppression,
    onSuccess: (_, variables) => {
      qc.invalidateQueries({ queryKey: ['suppressions'] });
      qc.invalidateQueries({ queryKey: ['contacts'] });
      toast.success(variables.action === 'suppress' ? 'Opt-out recorded' : 'Suppression removed');
      setPhone(''); setRestoring(null); setNote(''); setConfirmed(false);
    },
    onError: (error) => toast.error(error instanceof Error ? error.message : 'Could not update suppression'),
  });
  return <>
    <Button variant="outline" onClick={() => setOpen(true)}>Manage opt-outs</Button>
    <Dialog open={open} onOpenChange={setOpen}>
      <DialogContent className="sm:max-w-lg max-h-[90vh] overflow-y-auto">
        <DialogHeader>
          <DialogTitle>Manage opt-outs</DialogTitle>
          <DialogDescription>Record STOP requests received on your phone. Suppressed numbers remain blocked even if a contact is deleted or re-imported. This app cannot read replies automatically.</DialogDescription>
        </DialogHeader>
        <form className="space-y-2" onSubmit={(e) => { e.preventDefault(); mutation.mutate({ phoneNumber: phone, action: 'suppress' }); }}>
          <Label htmlFor="suppress-phone">Phone number, international format</Label>
          <div className="flex gap-2">
            <Input id="suppress-phone" value={phone} onChange={(e) => setPhone(e.target.value)} placeholder="+12025550142" required />
            <Button type="submit" disabled={mutation.isPending}>Record opt-out</Button>
          </div>
        </form>
        <div className="space-y-2" aria-live="polite">
          <h3 className="font-medium">Suppressed numbers ({list.data?.total ?? '…'})</h3>
          {list.isLoading && <p className="text-sm">Loading…</p>}
          {list.isError && <p className="text-sm text-destructive">Could not load opt-outs. Close and reopen to retry.</p>}
          {list.data?.items.length === 0 && <p className="text-sm text-muted-foreground">No suppressed numbers on this page.</p>}
          {list.data?.items.map((item) => <div key={item.phoneNumber} className="flex items-center justify-between gap-2 border rounded-md p-2 text-sm">
            <span>{item.phoneNumber}</span>
            <Button type="button" variant="outline" size="sm" onClick={() => { setRestoring(item.phoneNumber); setNote(''); setConfirmed(false); }}>Review removal</Button>
          </div>)}
          <div className="flex justify-between items-center text-sm">
            <Button variant="ghost" size="sm" disabled={page <= 1} onClick={() => setPage(page - 1)}>Previous</Button>
            <span>Page {page}</span>
            <Button variant="ghost" size="sm" disabled={!list.data || page * list.data.pageSize >= list.data.total} onClick={() => setPage(page + 1)}>Next</Button>
          </div>
        </div>
        {restoring && <form className="border rounded-md p-3 space-y-3" onSubmit={(e) => { e.preventDefault(); mutation.mutate({ phoneNumber: restoring, action: 'restore', note, confirmed }); }}>
          <p className="text-sm font-medium">Review removal for {restoring}</p>
          <p className="text-xs text-muted-foreground">Removing a suppression does not establish consent. Only proceed when you have verified an appropriate basis to contact this number.</p>
          <Label htmlFor="restore-note">Reason / reference to permission evidence</Label>
          <Input id="restore-note" value={note} onChange={(e) => setNote(e.target.value)} minLength={5} maxLength={500} required />
          <label className="flex items-start gap-2 text-sm"><input type="checkbox" checked={confirmed} onChange={(e) => setConfirmed(e.target.checked)} required /> I have reviewed the recipient's permission.</label>
          <div className="flex gap-2"><Button type="submit" disabled={!confirmed || mutation.isPending}>Remove suppression</Button><Button type="button" variant="ghost" onClick={() => setRestoring(null)}>Cancel</Button></div>
        </form>}
      </DialogContent>
    </Dialog>
  </>;
}
