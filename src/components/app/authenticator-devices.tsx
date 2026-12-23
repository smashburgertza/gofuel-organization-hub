import { useState, type FormEvent } from "react";

import { AuthenticatorSetupDetails, useMfaSession } from "@/components/app/authenticator-gate";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { useLanguage } from "@/lib/language-context";
import type { MessageKey } from "@/lib/language";
import {
  beginBackupAuthenticatorSetup, cancelAuthenticatorSetup, removeReplacedAuthenticator, verifyAuthenticator,
  type Authenticator, type AuthenticatorSetup,
} from "@/lib/owner-mfa";

type Step =
  | { kind: "devices" }
  | { kind: "name"; lost: Authenticator | null }
  | { kind: "verify"; lost: Authenticator | null; setup: AuthenticatorSetup }
  | { kind: "check"; lost: Authenticator | null; replacementId: string }
  | { kind: "remove"; lost: Authenticator; replacementId: string };

export function AuthenticatorDevices({ userId, onClose }: { userId: string; onClose: () => void }) {
  const { t } = useLanguage();
  const { status, check } = useMfaSession();
  const [step, setStep] = useState<Step>({ kind: "devices" });
  const [name, setName] = useState("");
  const [code, setCode] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<MessageKey | null>(null);
  const [notice, setNotice] = useState<MessageKey | null>(null);

  function choose(lost: Authenticator | null) {
    setName("");
    setNotice(null);
    setError(null);
    setStep({ kind: "name", lost });
  }

  async function run(failure: MessageKey, action: () => Promise<void>) {
    if (busy) return;
    setBusy(true);
    setError(null);
    try {
      await action();
    } catch {
      setError(failure);
    } finally {
      setBusy(false);
    }
  }

  async function start(event: FormEvent) {
    event.preventDefault();
    if (step.kind !== "name" || !name.trim()) return;
    await run("mfaSetupError", async () => {
      const setup = await beginBackupAuthenticatorSetup(userId, name);
      setCode("");
      setStep({ kind: "verify", lost: step.lost, setup });
    });
  }

  async function confirmReplacement(lost: Authenticator | null, replacementId: string) {
    const fresh = await check();
    if (fresh?.level !== "aal2" || !fresh.authenticators.some((factor) => factor.id === replacementId)) {
      setError("mfaStatusError");
      return;
    }
    setNotice("mfaBackupVerified");
    setStep(lost ? { kind: "remove", lost, replacementId } : { kind: "devices" });
  }

  async function verify(event: FormEvent) {
    event.preventDefault();
    if (step.kind !== "verify" || code.length !== 6) return;
    await run("mfaCodeError", async () => {
      const { lost, setup } = step;
      try {
        await verifyAuthenticator(setup.id, code);
      } finally {
        setCode("");
      }
      // Drop the setup key as soon as the auth service accepts the code.
      setStep({ kind: "check", lost, replacementId: setup.id });
      try {
        await confirmReplacement(lost, setup.id);
      } catch {
        setError("mfaStatusError");
      }
    });
  }

  async function cancelPending(closeDialog = false) {
    if (step.kind !== "verify") return;
    await run("mfaCancelError", async () => {
      await cancelAuthenticatorSetup(userId, step.setup.id);
      setCode("");
      setStep({ kind: "devices" });
      if (closeDialog) onClose();
    });
  }

  async function removeLost() {
    if (step.kind !== "remove") return;
    await run("mfaRemoveError", async () => {
      await removeReplacedAuthenticator(userId, step.lost.id, step.replacementId);
      await check();
      setNotice("mfaLostRemoved");
      setStep({ kind: "devices" });
    });
  }

  function back() {
    setError(null);
    setStep({ kind: "devices" });
  }

  return (
    <Dialog open onOpenChange={(open) => {
      if (open || busy) return;
      if (step.kind === "verify") void cancelPending(true);
      else onClose();
    }}>
      <DialogContent className="max-h-[90dvh] overflow-y-auto sm:max-w-md">
        <DialogHeader>
          <DialogTitle>{t("mfaDevices")}</DialogTitle>
          <DialogDescription>{t("mfaDevicesHelp")}</DialogDescription>
        </DialogHeader>
        {notice && <p role="status" className="text-sm text-muted-foreground">{t(notice)}</p>}
        {error && <p role="alert" className="text-sm text-destructive">{t(error)}</p>}

        {step.kind === "devices" && <>
          <ul className="divide-y rounded-md border">
            {status.authenticators.map((factor, index) => {
              const displayName = factor.name || `${t("mfaFactor")} ${index + 1}`;
              return <li key={factor.id} className="flex flex-wrap items-center justify-between gap-2 px-3 py-2">
                <span className="min-w-0 break-all text-sm font-medium">{displayName}</span>
                <Button type="button" className="min-h-11" variant="outline" onClick={() => choose({ ...factor, name: displayName })}>{t("mfaReplaceDevice")}</Button>
              </li>;
            })}
          </ul>
          <DialogFooter><Button type="button" className="min-h-11" onClick={() => choose(null)}>{t("mfaAddBackup")}</Button></DialogFooter>
        </>}

        {step.kind === "name" && (
          <form className="space-y-3" onSubmit={(event) => void start(event)}>
            {step.lost && <p className="break-all text-sm">{t("mfaReplaceDevice")} <strong>{step.lost.name}</strong></p>}
            <Label htmlFor="authenticator-name">{t("mfaDeviceName")}</Label>
            <Input id="authenticator-name" className="h-11" value={name} maxLength={48} disabled={busy}
              onChange={(event) => setName(event.target.value)} />
            <DialogFooter>
              <Button type="button" className="min-h-11" variant="outline" disabled={busy} onClick={back}>{t("back")}</Button>
              <Button type="submit" className="min-h-11" disabled={busy || !name.trim()}>{t(busy ? "mfaWorking" : "mfaSetup")}</Button>
            </DialogFooter>
          </form>
        )}

        {step.kind === "verify" && (
          <form className="space-y-3" onSubmit={(event) => void verify(event)}>
            <AuthenticatorSetupDetails setup={step.setup} />
            <p className="text-sm text-muted-foreground">{t("mfaOtherSessions")}</p>
            <Label htmlFor="backup-code">{t("mfaCode")}</Label>
            <Input id="backup-code" inputMode="numeric" autoComplete="one-time-code" maxLength={6} value={code} className="h-12"
              disabled={busy} onChange={(event) => setCode(event.target.value.replace(/\D/g, ""))} />
            <DialogFooter>
              <Button type="button" className="min-h-11" variant="outline" disabled={busy} onClick={() => void cancelPending()}>{t("mfaCancel")}</Button>
              <Button type="submit" className="min-h-11" disabled={busy || code.length !== 6}>{t(busy ? "mfaWorking" : "mfaConfirm")}</Button>
            </DialogFooter>
          </form>
        )}

        {step.kind === "check" && (
          <Button type="button" className="min-h-11" disabled={busy}
            onClick={() => void run("mfaStatusError", () => confirmReplacement(step.lost, step.replacementId))}>{t(busy ? "mfaWorking" : "mfaRetry")}</Button>
        )}

        {step.kind === "remove" && <>
          <p className="break-all text-sm">{t("mfaRemoveDevice")} <strong>{step.lost.name}</strong></p>
          <p className="text-sm text-muted-foreground">{t("mfaRemoveHelp")}</p>
          <DialogFooter>
            <Button type="button" className="min-h-11" variant="outline" disabled={busy} onClick={back}>{t("mfaKeepBoth")}</Button>
            <Button type="button" className="min-h-11" variant="destructive" disabled={busy} onClick={() => void removeLost()}>{t(busy ? "mfaWorking" : "mfaRemoveDevice")}</Button>
          </DialogFooter>
        </>}
      </DialogContent>
    </Dialog>
  );
}
