import type { ReactNode } from "react";
import { useMutation, useQueryClient } from "@tanstack/react-query";
import { toast } from "sonner";

import { errorMessage } from "@/components/app/page";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";

/** Runs one checked Super Admin action, shows the server's answer and refreshes the Platform area. */
export function usePlatformAct<A, R = unknown>(fn: (args: A) => Promise<R>, success: string, after?: (result: R) => void) {
  const queryClient = useQueryClient();
  return useMutation({
    mutationFn: fn,
    onSuccess: async (result) => {
      await queryClient.invalidateQueries({ queryKey: ["platform"] });
      toast.success(success);
      after?.(result);
    },
    onError: (e) => toast.error(errorMessage(e)),
  });
}

export function Figure({ label, value, note }: { label: string; value: ReactNode; note?: string }) {
  return (
    <div className="rounded-xl border bg-card p-4 shadow-card">
      <div className="text-xs font-medium text-muted-foreground">{label}</div>
      <div className="mt-1 text-xl font-bold tabular-nums">{value}</div>
      {note && <div className="mt-0.5 text-xs text-muted-foreground">{note}</div>}
    </div>
  );
}

/** Shows the one-time invitation link. Nothing is emailed: the link is handed to the person. */
export function InviteLinkDialog({ invite, onClose }: { invite: { email: string; token: string } | null; onClose: () => void }) {
  const link = invite ? `${window.location.origin}/invite/${invite.token}` : "";
  return (
    <Dialog open={!!invite} onOpenChange={(open) => { if (!open) onClose(); }}>
      <DialogContent>
        <DialogHeader>
          <DialogTitle>Invitation link</DialogTitle>
          <DialogDescription>
            Send this link to {invite?.email}. No email is sent automatically. The link works once, for 7 days, and only for that address. It is shown only now.
          </DialogDescription>
        </DialogHeader>
        <Input readOnly value={link} aria-label="Invitation link" onFocus={(e) => e.currentTarget.select()} />
        <DialogFooter>
          <Button variant="outline" onClick={onClose}>Close</Button>
          <Button onClick={() => { void navigator.clipboard.writeText(link).then(() => toast.success("Link copied"), () => toast.error("Could not copy. Select the link and copy it.")); }}>Copy link</Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}
