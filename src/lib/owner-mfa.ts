import { supabase } from "@/integrations/supabase/client";
import type { Grant } from "@/lib/access";

interface Authenticator {
  id: string;
  name: string;
}

export interface MfaStatus {
  level: "aal1" | "aal2";
  hasVerifiedFactor: boolean;
  authenticators: Authenticator[];
}

export function ownerNeedsMfa(grants: Grant[], status: MfaStatus): boolean {
  return grants.some((grant) => grant.roleKey === "organization_owner") &&
    (status.level !== "aal2" || !status.hasVerifiedFactor);
}

export async function readMfaStatus(userId: string): Promise<MfaStatus> {
  const { data: sessionData, error: sessionError } = await supabase.auth.getSession();
  if (sessionError || sessionData.session?.user.id !== userId) throw new Error("Session unavailable");
  const token = sessionData.session.access_token;

  const [{ data: { user }, error: userError }, { data: claimsData, error: claimsError }] = await Promise.all([
    supabase.auth.getUser(token),
    supabase.auth.getClaims(token),
  ]);
  const level = claimsData?.claims.aal;
  if (userError || claimsError || user?.id !== userId || claimsData?.claims.sub !== userId || (level !== "aal1" && level !== "aal2")) {
    throw new Error("MFA status unavailable");
  }

  const verified = (user.factors ?? []).filter((factor) => factor.status === "verified");
  return {
    level: level === "aal2" ? "aal2" : "aal1",
    hasVerifiedFactor: verified.length > 0,
    authenticators: verified.filter((factor) => factor.factor_type === "totp")
      .map((factor) => ({ id: factor.id, name: factor.friendly_name || "" })),
  };
}

export async function beginAuthenticatorSetup(userId: string) {
  const status = await readMfaStatus(userId);
  if (status.hasVerifiedFactor) return null;
  const { data, error } = await supabase.auth.mfa.enroll({ factorType: "totp", issuer: "GoFuel" });
  if (error) throw error;
  return { id: data.id, qrCode: data.totp.qr_code, setupKey: data.totp.secret };
}

export async function verifyAuthenticator(factorId: string, code: string) {
  if (!/^\d{6}$/.test(code)) throw new Error("Invalid code format");
  const { error } = await supabase.auth.mfa.challengeAndVerify({ factorId, code });
  if (error) throw error;
}

export async function cancelAuthenticatorSetup(userId: string, factorId: string) {
  const { data: { user }, error } = await supabase.auth.getUser();
  if (error || user?.id !== userId) throw new Error("Session unavailable");
  const factor = user.factors?.find((item) => item.id === factorId);
  if (factor?.status !== "unverified" || factor.factor_type !== "totp") return;
  const { error: cancelError } = await supabase.auth.mfa.unenroll({ factorId });
  if (cancelError) throw cancelError;
}
