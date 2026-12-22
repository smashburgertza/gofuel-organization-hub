import { useEffect, useState, type FormEvent } from "react";
import { createFileRoute, Link, useNavigate } from "@tanstack/react-router";
import { MailCheck } from "lucide-react";
import { z } from "zod";

import { supabase } from "@/integrations/supabase/client";
import { pageHead } from "@/lib/head";
import { signInReturnPath } from "@/lib/sign-in-redirect";
import { Brand } from "@/components/app/brand";
import { errorMessage } from "@/components/app/page";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";

type Mode = "signin" | "signup" | "forgot";

export const Route = createFileRoute("/auth")({
  validateSearch: (s: Record<string, unknown>): { redirect?: string; mode?: Mode } => {
    const r = signInReturnPath(s["redirect"]);
    const m = s["mode"];
    return {
      ...(r ? { redirect: r } : {}),
      ...(m === "signup" || m === "forgot" || m === "signin" ? { mode: m } : {}),
    };
  },
  head: () => pageHead("Sign in", "Sign in to GoFuel AI or create an account for your petrol station business."),
  component: AuthPage,
});

const emailSchema = z.string().trim().email("Enter a valid email address").max(255);
const passwordSchema = z.string().min(8, "Use at least 8 characters").max(72);
const nameSchema = z.string().trim().min(2, "Enter your full name").max(100);

function AuthPage() {
  const search = Route.useSearch();
  const navigate = useNavigate();
  const mode: Mode = search.mode ?? "signin";
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [fullName, setFullName] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [sent, setSent] = useState<null | "confirm" | "reset">(null);
  const target = search.redirect ?? "/dashboard";

  useEffect(() => {
    let active = true;
    void supabase.auth.getUser().then(({ data }) => {
      if (active && data.user) window.location.replace(new URL(target, window.location.origin));
    });
    return () => { active = false; };
  }, [target]);

  const setMode = (m: Mode) => {
    setError(null);
    setSent(null);
    void navigate({ to: "/auth", search: { mode: m, ...(search.redirect ? { redirect: search.redirect } : {}) }, replace: true });
  };

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    setError(null);
    const parsedEmail = emailSchema.safeParse(email);
    if (!parsedEmail.success) return setError(parsedEmail.error.issues[0]?.message ?? "Invalid email");
    if (mode !== "forgot") {
      const parsedPassword = passwordSchema.safeParse(password);
      if (!parsedPassword.success) return setError(parsedPassword.error.issues[0]?.message ?? "Invalid password");
    }
    setBusy(true);
    try {
      if (mode === "signin") {
        const { error: err } = await supabase.auth.signInWithPassword({ email: parsedEmail.data, password });
        if (err) throw err;
        window.location.replace(new URL(target, window.location.origin));
      } else if (mode === "signup") {
        const parsedName = nameSchema.safeParse(fullName);
        if (!parsedName.success) throw new Error(parsedName.error.issues[0]?.message ?? "Enter your name");
        const { data, error: err } = await supabase.auth.signUp({
          email: parsedEmail.data,
          password,
          options: { emailRedirectTo: `${window.location.origin}${target}`, data: { full_name: parsedName.data } },
        });
        if (err) throw err;
        if (data.session) window.location.replace(new URL(target, window.location.origin));
        else setSent("confirm");
      } else {
        const { error: err } = await supabase.auth.resetPasswordForEmail(parsedEmail.data, { redirectTo: `${window.location.origin}/reset-password` });
        if (err) throw err;
        setSent("reset");
      }
    } catch (err) {
      setError(errorMessage(err));
    } finally {
      setBusy(false);
    }
  };

  const titles: Record<Mode, [string, string]> = {
    signin: ["Sign in", "Welcome back. Enter your details to continue."],
    signup: ["Create your account", "Set up your account, then add your organization and stations."],
    forgot: ["Reset your password", "We will email you a link to choose a new password."],
  };

  return (
    <div className="grid min-h-screen lg:grid-cols-2">
      <aside className="hidden flex-col justify-between bg-ink p-10 text-white lg:flex">
        <Link to="/"><Brand /></Link>
        <div>
          <p className="text-4xl font-bold leading-tight tracking-tight">Every litre.<br />Every shilling.<br /><span className="text-primary">Every station.</span></p>
          <p className="mt-4 max-w-sm text-sm text-white/60">Africa's intelligent fuel retail operating system.</p>
        </div>
        <p className="text-xs text-white/40">GoFuel AI</p>
      </aside>

      <main className="flex items-center justify-center bg-background p-6">
        <div className="w-full max-w-sm">
          <div className="mb-8 lg:hidden"><Link to="/"><Brand tone="light" /></Link></div>
          {sent ? (
            <div className="rounded-xl border bg-card p-6 text-center">
              <MailCheck className="mx-auto size-8 text-gold-deep" />
              <h1 className="mt-3 text-lg font-semibold">Check your email</h1>
              <p className="mt-2 text-sm text-muted-foreground">
                {sent === "confirm"
                  ? `We sent a confirmation link to ${email.trim()}. Open it to activate your account, then sign in.`
                  : `If an account exists for ${email.trim()}, a password reset link is on its way.`}
              </p>
              <Button variant="outline" className="mt-5 w-full" onClick={() => setMode("signin")}>Back to sign in</Button>
            </div>
          ) : (
            <>
              <h1 className="text-2xl font-bold tracking-tight">{titles[mode][0]}</h1>
              <p className="mt-1 text-sm text-muted-foreground">{titles[mode][1]}</p>
              <form onSubmit={submit} className="mt-6 space-y-4" noValidate>
                {mode === "signup" && (
                  <div className="space-y-1.5">
                    <Label htmlFor="fullName">Full name</Label>
                    <Input id="fullName" autoComplete="name" value={fullName} onChange={(e) => setFullName(e.target.value)} maxLength={100} />
                  </div>
                )}
                <div className="space-y-1.5">
                  <Label htmlFor="email">Email</Label>
                  <Input id="email" type="email" autoComplete="email" value={email} onChange={(e) => setEmail(e.target.value)} maxLength={255} />
                </div>
                {mode !== "forgot" && (
                  <div className="space-y-1.5">
                    <div className="flex items-center justify-between">
                      <Label htmlFor="password">Password</Label>
                      {mode === "signin" && (
                        <button type="button" className="text-xs font-medium text-gold-deep hover:underline" onClick={() => setMode("forgot")}>Forgot password?</button>
                      )}
                    </div>
                    <Input id="password" type="password" autoComplete={mode === "signup" ? "new-password" : "current-password"} value={password} onChange={(e) => setPassword(e.target.value)} maxLength={72} />
                  </div>
                )}
                {error && <p role="alert" className="rounded-md bg-destructive/10 px-3 py-2 text-sm text-destructive">{error}</p>}
                <Button type="submit" className="w-full" disabled={busy}>
                  {busy ? "Please wait…" : mode === "signin" ? "Sign in" : mode === "signup" ? "Create account" : "Send reset link"}
                </Button>
              </form>
              <p className="mt-5 text-center text-sm text-muted-foreground">
                {mode === "signin" ? (
                  <>New to GoFuel AI? <button type="button" className="font-semibold text-foreground hover:underline" onClick={() => setMode("signup")}>Create an account</button></>
                ) : (
                  <>Already have an account? <button type="button" className="font-semibold text-foreground hover:underline" onClick={() => setMode("signin")}>Sign in</button></>
                )}
              </p>
            </>
          )}
        </div>
      </main>
    </div>
  );
}
