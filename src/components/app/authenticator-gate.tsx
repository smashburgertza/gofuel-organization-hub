import { createContext, useContext, useEffect, useRef, useState, type FormEvent, type ReactNode } from "react";
import { useQuery, useQueryClient } from "@tanstack/react-query";

import { Brand } from "@/components/app/brand";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { supabase } from "@/integrations/supabase/client";
import { useLanguage } from "@/lib/language-context";
import type { MessageKey } from "@/lib/language";
import { beginAuthenticatorSetup, cancelAuthenticatorSetup, readMfaStatus, verifyAuthenticator, type AuthenticatorSetup, type MfaStatus } from "@/lib/owner-mfa";

interface MfaSession {
  status: MfaStatus;
  check: () => Promise<MfaStatus | undefined>;
}

const MfaContext = createContext<MfaSession | null>(null);

export function useMfaSession() {
  const session = useContext(MfaContext);
  if (!session) throw new Error("MFA session requires the authenticated layout");
  return session;
}

export function AuthenticatorGate({ userId, children }: { userId: string; children: ReactNode }) {
  const { t } = useLanguage();
  const queryClient = useQueryClient();
  const query = useQuery({
    queryKey: ["session-assurance", userId],
    queryFn: () => readMfaStatus(userId),
    retry: false,
  });

  useEffect(() => {
    let timer: ReturnType<typeof setTimeout> | undefined;
    const { data } = supabase.auth.onAuthStateChange((event, session) => {
      if (session?.user.id !== userId || (event !== "MFA_CHALLENGE_VERIFIED" && event !== "TOKEN_REFRESHED")) return;
      clearTimeout(timer);
      // Auth checks can call the SDK again after the auth event finishes.
      timer = setTimeout(() => {
        void queryClient.invalidateQueries({ queryKey: ["session-assurance", userId] }, { cancelRefetch: false });
      }, 0);
    });
    return () => { clearTimeout(timer); data.subscription.unsubscribe(); };
  }, [queryClient, userId]);

  if (!query.isSuccess) {
    return <MfaPage title={t("mfaChecking")} busy={query.isFetching}>
      {query.isError && <>
        <p role="alert" className="text-sm text-destructive">{t("mfaStatusError")}</p>
        <Button type="button" className="min-h-11" disabled={query.isFetching} onClick={() => void query.refetch()}>{t("mfaRetry")}</Button>
      </>}
    </MfaPage>;
  }

  const check = async () => (await query.refetch({ throwOnError: true })).data;
  return (
    <MfaContext.Provider value={{ status: query.data, check }}>
      {query.data.level === "aal1" && query.data.hasVerifiedFactor
        ? <AuthenticatorPrompt userId={userId} mode="challenge" />
        : children}
    </MfaContext.Provider>
  );
}

function MfaPage({ title, children, busy }: { title: string; children: ReactNode; busy: boolean }) {
  const { t } = useLanguage();
  const [signingOut, setSigningOut] = useState(false);
  const [signOutFailed, setSignOutFailed] = useState(false);

  async function signOut() {
    setSigningOut(true);
    setSignOutFailed(false);
    try {
      const { error } = await supabase.auth.signOut();
      if (error) throw error;
    } catch {
      setSignOutFailed(true);
    } finally {
      setSigningOut(false);
    }
  }

  return (
    <main className="flex min-h-screen items-center justify-center bg-background p-4 sm:p-6">
      <section aria-labelledby="mfa-title" className="w-full max-w-md space-y-4 rounded-xl border bg-card p-5 sm:p-6">
        <Brand tone="light" />
        <h1 id="mfa-title" className="text-xl font-bold">{title}</h1>
        <div className="space-y-4" aria-busy={busy}>{children}</div>
        {signOutFailed && <p role="alert" className="text-sm text-destructive">{t("mfaSignOutFailed")}</p>}
        <Button type="button" variant="ghost" className="min-h-11" disabled={signingOut} onClick={() => void signOut()}>{t("mfaSignOut")}</Button>
      </section>
    </main>
  );
}

export function AuthenticatorSetupDetails({ setup }: { setup: AuthenticatorSetup }) {
  const { t } = useLanguage();
  return (
    <div className="space-y-3">
      <p className="text-sm">{t("mfaScan")}</p>
      {setup.qrCode.startsWith("data:image/svg+xml;utf-8,") &&
        <img src={setup.qrCode} width={192} height={192} className="mx-auto rounded-md bg-white p-2" alt={t("mfaQrLabel")} />}
      <details className="rounded-md border px-3 py-2 text-sm">
        <summary className="cursor-pointer font-medium">{t("mfaManual")}</summary>
        <code className="mt-2 block break-all select-all">{setup.setupKey}</code>
      </details>
    </div>
  );
}

export function AuthenticatorPrompt({ userId, mode }: { userId: string; mode: "enroll" | "challenge" }) {
  const { t } = useLanguage();
  const { status, check } = useMfaSession();
  const [setup, setSetup] = useState<AuthenticatorSetup | null>(null);
  const [selectedId, setSelectedId] = useState("");
  const [code, setCode] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<MessageKey | null>(null);
  const codeInput = useRef<HTMLInputElement>(null);
  const authenticator = status.authenticators.find((item) => item.id === selectedId) ?? status.authenticators[0];
  const factorId = mode === "enroll" ? setup?.id : authenticator?.id;

  async function start() {
    setBusy(true);
    setError(null);
    try {
      const result = await beginAuthenticatorSetup(userId);
      if (result) setSetup(result);
      else await check();
    } catch {
      setError("mfaSetupError");
    } finally {
      setBusy(false);
    }
  }

  async function cancel() {
    if (!setup) return;
    setBusy(true);
    setError(null);
    try {
      await cancelAuthenticatorSetup(userId, setup.id);
      setSetup(null);
      setCode("");
      await check();
    } catch {
      setError("mfaCancelError");
    } finally {
      setBusy(false);
    }
  }

  async function submit(event: FormEvent) {
    event.preventDefault();
    if (busy || !factorId || !/^\d{6}$/.test(code)) return;
    setBusy(true);
    setError(null);
    try {
      await verifyAuthenticator(factorId, code);
      setSetup(null);
      setCode("");
      const checked = await check();
      if (checked?.level !== "aal2" || !checked.hasVerifiedFactor) setError("mfaStatusError");
    } catch {
      setError("mfaCodeError");
      setCode("");
    } finally {
      setBusy(false);
    }
  }

  useEffect(() => { if (!busy && factorId) codeInput.current?.focus(); }, [busy, factorId]);

  return (
    <MfaPage title={t(mode === "enroll" ? "mfaOwnerTitle" : "mfaChallengeTitle")} busy={busy}>
      <p className="text-sm text-muted-foreground">{t(mode === "enroll" ? "mfaOwnerHelp" : "mfaChallengeHelp")}</p>
      {mode === "enroll" && !setup && <Button type="button" className="min-h-11" disabled={busy} onClick={() => void start()}>{t("mfaSetup")}</Button>}
      {setup && <AuthenticatorSetupDetails setup={setup} />}
      {mode === "challenge" && !factorId && <p role="alert" className="text-sm text-destructive">{t("mfaUnsupported")}</p>}
      {factorId && (
        <form className="space-y-3" onSubmit={(event) => void submit(event)}>
          {mode === "challenge" && status.authenticators.length > 1 && (
            <div className="space-y-1">
              <Label htmlFor="mfa-factor">{t("mfaFactor")}</Label>
              <select id="mfa-factor" value={factorId} disabled={busy}
                className="min-h-11 w-full rounded-md border bg-background px-3 text-sm"
                onChange={(event) => { setSelectedId(event.target.value); setCode(""); setError(null); }}>
                {status.authenticators.map((item, index) => <option key={item.id} value={item.id}>{item.name || `${t("mfaFactor")} ${index + 1}`}</option>)}
              </select>
            </div>
          )}
          <div className="space-y-1">
            <Label htmlFor="mfa-code">{t("mfaCode")}</Label>
            <Input id="mfa-code" ref={codeInput} inputMode="numeric" autoComplete="one-time-code" maxLength={6}
              className="h-12 text-base tabular-nums tracking-widest" value={code} disabled={busy}
              onChange={(event) => { setError(null); setCode(event.target.value.replace(/\D/g, "")); }} />
          </div>
          <div className="flex flex-wrap gap-2">
            <Button type="submit" className="min-h-11" disabled={busy || code.length !== 6}>{t(busy ? "mfaWorking" : "mfaConfirm")}</Button>
            {setup && <Button type="button" className="min-h-11" variant="outline" disabled={busy} onClick={() => void cancel()}>{t("mfaCancel")}</Button>}
          </div>
        </form>
      )}
      {error && <p role="alert" className="text-sm text-destructive">{t(error)}</p>}
      {mode === "challenge" && (
        <details className="rounded-md border p-3 text-sm">
          <summary className="cursor-pointer font-medium">{t("mfaLostDevice")}</summary>
          <p className="mt-2">{t(status.authenticators.length > 1 ? "mfaUseBackup" : "mfaNoBackup")}</p>
          {status.authenticators.length > 1 && <p className="mt-2">{t("mfaNoBackup")}</p>}
        </details>
      )}
    </MfaPage>
  );
}
