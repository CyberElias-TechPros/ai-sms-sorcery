/**
 * DeviceSendQueue — the bulk local-send stepper.
 *
 * Walks the queue recipient by recipient: opens the phone's own SMS composer
 * (sms: URI) or WhatsApp, waits for the user's on-device confirmation, records
 * the outcome, advances. Resume-safe; anti-spam pacing built in.
 */

import { useEffect, useState } from "react";
import {
  Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle,
} from "@/components/ui/dialog";
import { Button } from "@/components/ui-custom/Button";
import { Badge } from "@/components/ui-custom/Badge";
import { Switch } from "@/components/ui/switch";
import { Label } from "@/components/ui/label";
import { Separator } from "@/components/ui/separator";
import { Progress } from "@/components/ui/progress";
import { toast } from "sonner";
import {
  Check, ChevronRight, Copy, MessageSquare, Phone, SkipForward, Smartphone, X,
} from "lucide-react";
import { useSendQueue } from "@/hooks/useSendQueue";
import { isMobileDevice } from "@/lib/smsUri";
import { smsSegments } from "../../../worker/src/lib/smsSegments";
import { api, ApiError } from "@/lib/api";

interface DeviceSendQueueProps {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  onComplete?: () => void;
}

const statusLabel: Record<string, string> = {
  sent: "Sent",
  skipped: "Skipped",
  failed: "Failed",
  opened: "Opened",
  pending: "Pending",
};

const DeviceSendQueue = ({ open, onOpenChange, onComplete }: DeviceSendQueueProps) => {
  const {
    queue, current, done, remaining,
    openCurrent, confirmSent, skip, markFailed, reset, pace, setPace,
    isActive,
  } = useSendQueue();
  const [busy, setBusy] = useState(false);
  const [checked, setChecked] = useState<{ id: string; runId: string; phone: string; body: string; channel: string; at: number } | null>(null);

  const total = queue?.items.length ?? 0;
  const completed = done.length;
  const progress = total ? Math.round((completed / total) * 100) : 0;

  // Persist the user's report before advancing, so a network failure can be retried.
  const recordOutcome = async (status: "sent" | "failed" | "cancelled") => {
    if (!current || busy) return;
    setBusy(true);
    try {
      await api.markMessage(current.messageId, status);
      if (status === "sent") confirmSent();
      else if (status === "failed") markFailed();
      else skip();
    } catch (err) {
      toast.error(err instanceof ApiError ? err.message : "Could not save the outcome. Please retry.");
    } finally {
      setBusy(false);
    }
  };

  const handleConfirm = () => recordOutcome("sent");
  const handleSkip = () => recordOutcome("cancelled");
  const handleFailed = () => recordOutcome("failed");

  const checkRecipient = async () => {
    if (!current || !queue || busy) return;
    const id = current.messageId;
    const runId = queue.runId;
    setBusy(true);
    setChecked(null);
    try {
      const fresh = await api.checkDeviceHandoff(id);
      if (fresh.recipient !== current.phone || fresh.body !== (current.body ?? queue?.body) || fresh.channel !== current.channel) {
        throw new Error("The stored message differs from the server. Do not send it; contact support.");
      }
      setChecked({ id, runId, phone: fresh.recipient, body: fresh.body, channel: fresh.channel, at: Date.now() });
    } catch (err) {
      toast.error(err instanceof Error ? err.message : "Could not check recipient");
    } finally { setBusy(false); }
  };

  const openChecked = () => {
    if (!current || !queue || checked?.id !== current.messageId || checked.runId !== queue.runId ||
      checked.phone !== current.phone || checked.body !== (current.body ?? queue.body) ||
      checked.channel !== current.channel || Date.now() - checked.at > 60_000) {
      setChecked(null);
      toast.error("Please check the recipient again before opening the app.");
      return;
    }
    setChecked(null);
    void openCurrent().catch(() => toast.error("Could not open the messaging app. Check the message and try again."));
  };

  // When the run completes, surface the summary once.
  useEffect(() => {
    if (queue && total > 0 && remaining === 0 && open) {
      onComplete?.();
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [remaining, total]);

  const finished = !!queue && total > 0 && remaining === 0;

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className="sm:max-w-lg">
        <DialogHeader>
          <DialogTitle className="font-display text-2xl flex items-center gap-2">
            <Smartphone size={20} className="text-primary" /> Send with my phone
          </DialogTitle>
          <DialogDescription>
            Each message opens in your phone's own {current?.channel === "whatsapp" ? "WhatsApp" : "SMS"} app —
            <strong> your SIM, your number, your network</strong>. Tap send on your phone, then report the outcome here. Delivery cannot be verified; carrier charges may apply.
          </DialogDescription>
        </DialogHeader>

        {!queue ? (
          <div className="py-8 text-center text-sm text-muted-foreground">
            No active queue — pick recipients and choose “Send with my phone”.
          </div>
        ) : finished ? (
          <div className="space-y-4 py-4 text-center">
            <div className="mx-auto h-14 w-14 rounded-full bg-success/10 flex items-center justify-center">
              <Check size={26} className="text-success" />
            </div>
            <h3 className="font-display text-xl">Queue complete</h3>
            <p className="text-sm text-muted-foreground tabular">
              {done.filter((d) => d.status === "sent").length} reported sent ·{" "}
              {done.filter((d) => d.status === "skipped").length} skipped ·{" "}
              {done.filter((d) => d.status === "failed").length} failed
            </p>
            <Button onClick={() => { reset(); onOpenChange(false); onComplete?.(); }}>Done</Button>
          </div>
        ) : (
          <div className="space-y-5">
            <div className="space-y-2">
              <div className="flex justify-between text-xs text-muted-foreground tabular">
                <span>{completed} of {total} complete</span>
                <span>{remaining} remaining</span>
              </div>
              <Progress value={progress} className="h-1.5" />
            </div>

            {/* current recipient */}
            {current && (
              <div className="rounded-xl border bg-card p-5 spotlight">
                <div className="flex items-start justify-between gap-3">
                  <div className="min-w-0">
                    <p className="font-medium text-lg truncate">{current.name}</p>
                    <p className="text-sm text-muted-foreground tabular flex items-center gap-1.5">
                      <Phone size={13} /> {current.phone}
                      <Badge variant="outline" size="sm" className="ml-1">
                        {current.channel === "whatsapp" ? <MessageSquare size={10} className="mr-1" /> : <Smartphone size={10} className="mr-1" />}
                        {current.channel === "whatsapp" ? "WhatsApp" : "SMS"}
                      </Badge>
                    </p>
                  </div>
                  <Badge variant="outline" size="sm" className="shrink-0 tabular">{currentIndexLabel(queue, current.messageId)}</Badge>
                </div>

                <div className="mt-4 rounded-lg bg-muted/60 p-3 text-sm whitespace-pre-wrap max-h-32 overflow-y-auto">
                  {current.body ?? queue.body}
                </div>

                {current.channel === "sms" && <p className="mt-2 text-xs text-muted-foreground">Final text estimate: {smsSegments(current.body ?? queue.body).segments} SMS part(s) · {smsSegments(current.body ?? queue.body).encoding}. Your phone and carrier may calculate or charge differently.</p>}

                <div className="mt-4 grid grid-cols-2 gap-2">
                  {checked?.id === current.messageId ? (
                    <Button size="lg" className="shadow-glow col-span-2" onClick={openChecked} disabled={busy}>
                      <Smartphone size={16} className="mr-2" />
                      Open {current.channel === "whatsapp" ? "WhatsApp" : "SMS app"}
                    </Button>
                  ) : (
                    <Button size="lg" className="shadow-glow col-span-2" onClick={checkRecipient} disabled={busy}>
                      {busy ? "Checking…" : "Check recipient before opening"}
                    </Button>
                  )}
                  <Button variant="outline" onClick={handleConfirm} disabled={busy}>
                    <Check size={15} className="mr-1.5 text-success" /> I sent it — next
                  </Button>
                  <Button variant="ghost" onClick={() => navigator.clipboard.writeText(current.body ?? queue.body).then(() => toast.success("Message copied"))}>
                    <Copy size={15} className="mr-1.5" /> Copy text
                  </Button>
                </div>

                <p className="mt-2 text-xs text-muted-foreground">The check is point-in-time only. Verify consent and any recent STOP replies yourself before sending. Use only one tab for this queue.</p>
                <Separator className="my-4" />
                <div className="flex items-center justify-between">
                  <div className="flex items-center gap-3">
                    <Button variant="ghost" size="sm" className="h-8 text-muted-foreground" onClick={handleSkip} disabled={busy}>
                      <SkipForward size={14} className="mr-1" /> Skip
                    </Button>
                    <Button variant="ghost" size="sm" className="h-8 text-destructive" onClick={handleFailed} disabled={busy}>
                      <X size={14} className="mr-1" /> Failed
                    </Button>
                  </div>
                  <div className="flex items-center gap-2">
                    <Switch id="pace" checked={pace} onCheckedChange={setPace} />
                    <Label htmlFor="pace" className="text-xs text-muted-foreground">Pause after opening</Label>
                  </div>
                </div>

                {!isMobileDevice() && (
                  <p className="mt-3 text-[11px] text-muted-foreground leading-relaxed">
                    Desktop note: the sms:/WhatsApp link may open a linked phone app (Phone Link, macOS Messages,
                    WhatsApp Desktop). If nothing opens, use <strong>Copy text</strong> and send from your phone manually.
                  </p>
                )}
              </div>
            )}

            {/* progress list */}
            <div className="space-y-1.5 max-h-40 overflow-y-auto pr-1">
              {queue.items.map((item, i) => (
                <div
                  key={item.messageId}
                  className={`flex items-center justify-between rounded-lg px-3 py-2 text-sm border ${
                    item.messageId === current?.messageId ? "border-primary/40 bg-primary/5" : "border-transparent bg-muted/40"
                  }`}
                >
                  <span className="truncate">
                    <span className="tabular text-muted-foreground mr-2">{i + 1}.</span>
                    {item.name}
                  </span>
                  <Badge
                    variant="outline"
                    size="sm"
                    className={
                      item.status === "sent" ? "text-success bg-success/10"
                        : item.status === "failed" ? "text-destructive bg-destructive/10"
                        : item.status === "skipped" ? "text-muted-foreground"
                        : item.status === "opened" ? "text-warning bg-warning/10"
                        : "text-muted-foreground"
                    }
                  >
                    {statusLabel[item.status]}
                  </Badge>
                </div>
              ))}
            </div>
          </div>
        )}
      </DialogContent>
    </Dialog>
  );
};

function currentIndexLabel(queue: { items: Array<{ messageId: string; status: string }> }, messageId: string): string {
  const idx = queue.items.findIndex((i) => i.messageId === messageId);
  return `${idx + 1} / ${queue.items.length}`;
}

export default DeviceSendQueue;
