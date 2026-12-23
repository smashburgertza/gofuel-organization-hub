import { supabase } from "@/integrations/supabase/client";
import type { Grant } from "@/lib/access";

export interface Authenticator {
  id: string;
  name: string;
}

export interface MfaStatus {
  level: "aal1" | "aal2";
  hasVerifiedFactor: boolean;
  authenticators: Authenticator[];
}

export function isOrganizationOwner(grants: Grant[]): boolean {
  return grants.some((grant) => grant.roleKey === "organization_owner");
}

export function ownerNeedsMfa(grants: Grant[], status: MfaStatus): boolean {
  return isOrganizationOwner(grants) && (status.level !== "aal2" || !status.hasVerifiedFactor);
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
  return enrollAuthenticator();
}

async function enrollAuthenticator(friendlyName?: string) {
  const { data, error } = await supabase.auth.mfa.enroll({
    factorType: "totp", issuer: "GoFuel", ...(friendlyName ? { friendlyName } : {}),
  });
  if (error) throw error;
  return { id: data.id, qrCode: data.totp.qr_code, setupKey: data.totp.secret };
}

export type AuthenticatorSetup = Awaited<ReturnType<typeof enrollAuthenticator>>;

export async function beginBackupAuthenticatorSetup(userId: string, name: string) {
  const friendlyName = name.trim();
  if (!friendlyName || friendlyName.length > 48) throw new Error("Invalid authenticator name");
  const status = await readMfaStatus(userId);
  if (status.level !== "aal2" || !status.hasVerifiedFactor) throw new Error("Verify your session first");
  return enrollAuthenticator(friendlyName);
}

export async function removeReplacedAuthenticator(userId: string, lostId: string, replacementId: string) {
  const status = await readMfaStatus(userId);
  // The replacement flow always creates a new factor. Only that verified factor can authorize completing this replacement.
  if (status.level !== "aal2" || lostId === replacementId || !status.authenticators.some((factor) => factor.id === replacementId)) {
    throw new Error("A verified replacement is required");
  }
  if (!status.authenticators.some((factor) => factor.id === lostId)) return;
  const { error } = await supabase.auth.mfa.unenroll({ factorId: lostId });
  if (error) throw error;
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
