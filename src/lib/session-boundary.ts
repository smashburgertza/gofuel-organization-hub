import type { AuthChangeEvent } from "@supabase/supabase-js";

/** Keep the auth callback synchronous. Revalidating routes can call auth again. */
export function observeSessionChange({ closeWorkspace, refreshAccess }: {
  closeWorkspace: () => void;
  refreshAccess: () => void;
}) {
  let previousUser: string | null = null;
  let closing = false;

  return (event: AuthChangeEvent, userId: string | null) => {
    if (closing) return;
    if (event === "SIGNED_OUT" || (previousUser !== null && userId !== previousUser)) {
      closing = true;
      closeWorkspace();
      return;
    }

    previousUser = userId;
    if (event === "SIGNED_IN" || event === "USER_UPDATED") refreshAccess();
  };
}
