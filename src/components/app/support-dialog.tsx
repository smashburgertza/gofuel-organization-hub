import { useState, type FormEvent } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { toast } from "sonner";

import { rpc } from "@/lib/ops";
import { formatDateTime } from "@/lib/format";
import { label, type MyTicket } from "@/lib/platform";
import { errorMessage, StatusPill } from "@/components/app/page";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Skeleton } from "@/components/ui/skeleton";
import { Textarea } from "@/components/ui/textarea";

/** Lets a member send a request to the GoFuel team and read the replies. Nothing is emailed. */
export function SupportDialog({ orgId, open, onOpenChange }: { orgId: string; open: boolean; onOpenChange: (open: boolean) => void }) {
  const queryClient = useQueryClient();
  const [subject, setSubject] = useState("");
  const [description, setDescription] = useState("");
  const key = ["support", "mine", orgId] as const;
  const mine = useQuery({ queryKey: key, enabled: open, queryFn: () => rpc<MyTicket[]>("my_support_tickets", { _org: orgId }) });
  const send = useMutation({
    mutationFn: () => rpc<string>("raise_support_ticket", { _org: orgId, _subject: subject, _description: description }),
    onSuccess: async (no) => {
      setSubject(""); setDescription("");
      await queryClient.invalidateQueries({ queryKey: key });
      toast.success(`Request ${no} sent`);
    },
    onError: (e) => toast.error(errorMessage(e)),
  });
  const submit = (e: FormEvent) => { e.preventDefault(); send.mutate(); };

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className="max-h-[92vh] overflow-y-auto">
        <DialogHeader>
          <DialogTitle>Contact support</DialogTitle>
          <DialogDescription>Send a request to the GoFuel team. Replies appear here; no email is sent, so check back.</DialogDescription>
        </DialogHeader>
        <form onSubmit={submit} className="space-y-3">
          <div className="space-y-1">
            <Label htmlFor="support-subject">Subject</Label>
            <Input id="support-subject" value={subject} onChange={(e) => setSubject(e.target.value)} maxLength={160} autoComplete="off" />
          </div>
          <div className="space-y-1">
            <Label htmlFor="support-description">What do you need help with?</Label>
            <Textarea id="support-description" rows={4} value={description} onChange={(e) => setDescription(e.target.value)} maxLength={4000} />
          </div>
          <Button type="submit" disabled={send.isPending || subject.trim().length < 3 || description.trim() === ""}>{send.isPending ? "Sending…" : "Send request"}</Button>
        </form>
        <div>
          <h3 className="text-sm font-semibold">Your requests</h3>
          {mine.isPending ? <Skeleton className="mt-2 h-16 rounded-md" />
            : mine.isError ? <p className="mt-1 text-sm text-destructive">{errorMessage(mine.error)}</p>
            : mine.data.length === 0 ? <p className="mt-1 text-sm text-muted-foreground">You have not sent a request yet.</p> : (
              <ul className="mt-2 space-y-2">
                {mine.data.map((t) => (
                  <li key={t.ticket_no} className="rounded-md border p-2 text-sm">
                    <div className="flex items-start justify-between gap-2">
                      <span><b className="font-semibold">{t.ticket_no}</b> {t.subject}</span>
                      <StatusPill tone={t.status === "resolved" || t.status === "closed" ? "success" : "gold"}>{label(t.status)}</StatusPill>
                    </div>
                    <p className="text-xs text-muted-foreground">Sent {formatDateTime(t.created_at)}</p>
                    {t.replies.map((r) => (
                      <div key={r.created_at + r.body} className="mt-2 rounded bg-secondary p-2">
                        <p className="whitespace-pre-wrap">{r.body}</p>
                        <p className="mt-1 text-xs text-muted-foreground">GoFuel team · {formatDateTime(r.created_at)}</p>
                      </div>
                    ))}
                  </li>
                ))}
              </ul>
            )}
        </div>
      </DialogContent>
    </Dialog>
  );
}
