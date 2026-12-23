export interface ShiftDraftScope {
  userId: string;
  organizationId: string;
  stationId: string;
  businessDate: string;
}

export interface ShiftDraftFields {
  key: string;
  templateId: string;
  excluded: string[];
  tanks: Record<string, string>;
}

interface EncryptedDraft {
  version: string;
  expiresAt: number;
  key: CryptoKey;
  iv: Uint8Array<ArrayBuffer>;
  ciphertext: ArrayBuffer;
}

export interface SavedShiftDraft {
  version: string;
  fields: ShiftDraftFields;
}

const DRAFT_LIFETIME = 8 * 60 * 60 * 1000;
const STORE = "open-shift";
const uuid = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
export const validDraftReading = (reading: string) => /^\d{0,24}(?:\.\d{0,8})?$/.test(reading.trim());

function scopeId({ userId, organizationId, stationId, businessDate }: ShiftDraftScope): string {
  return JSON.stringify([1, userId, organizationId, stationId, businessDate]);
}

function draftFields({ key, templateId, excluded, tanks }: ShiftDraftFields): ShiftDraftFields {
  return { key, templateId, excluded, tanks };
}

function isDraftFields(value: unknown): value is ShiftDraftFields {
  if (!value || typeof value !== "object") return false;
  const { key, templateId, excluded, tanks } = value as Partial<ShiftDraftFields>;
  return typeof key === "string" && uuid.test(key) &&
    typeof templateId === "string" && (templateId === "" || uuid.test(templateId)) &&
    Array.isArray(excluded) && excluded.every((id) => typeof id === "string" && uuid.test(id)) &&
    !!tanks && typeof tanks === "object" && !Array.isArray(tanks) &&
    Object.entries(tanks).every(([id, reading]) =>
      uuid.test(id) && typeof reading === "string" && validDraftReading(reading));
}

function authenticatedScope(scope: ShiftDraftScope, version: string, expiresAt: number) {
  return new TextEncoder().encode(JSON.stringify([scopeId(scope), version, expiresAt]));
}

export async function sealShiftDraft(scope: ShiftDraftScope, fields: ShiftDraftFields, now = Date.now()): Promise<EncryptedDraft> {
  const payload = draftFields(fields);
  if (!isDraftFields(payload)) throw new Error("Invalid shift draft");
  const expiresAt = now + DRAFT_LIFETIME;
  const version = crypto.randomUUID();
  const key = await crypto.subtle.generateKey({ name: "AES-GCM", length: 256 }, false, ["encrypt", "decrypt"]);
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const ciphertext = await crypto.subtle.encrypt(
    { name: "AES-GCM", iv, additionalData: authenticatedScope(scope, version, expiresAt) },
    key,
    new TextEncoder().encode(JSON.stringify(payload)),
  );
  return { version, expiresAt, key, iv, ciphertext };
}

export async function unsealShiftDraft(scope: ShiftDraftScope, record: EncryptedDraft, now = Date.now()): Promise<ShiftDraftFields | null> {
  if (!Number.isSafeInteger(record.expiresAt) || record.expiresAt <= now) return null;
  try {
    const decrypted = await crypto.subtle.decrypt(
      { name: "AES-GCM", iv: record.iv, additionalData: authenticatedScope(scope, record.version, record.expiresAt) },
      record.key,
      record.ciphertext,
    );
    const payload: unknown = JSON.parse(new TextDecoder().decode(decrypted));
    return isDraftFields(payload) ? draftFields(payload) : null;
  } catch {
    return null;
  }
}

/** Every operation has a short transaction. The browser keeps the non-exportable key with its draft. */
async function accessStore<T>(operation: (store: IDBObjectStore) => IDBRequest<T>): Promise<T> {
  const db = await new Promise<IDBDatabase>((resolve, reject) => {
    const open = indexedDB.open("gofuel-local-drafts", 1);
    open.onupgradeneeded = () => open.result.createObjectStore(STORE).createIndex("expiresAt", "expiresAt");
    open.onsuccess = () => resolve(open.result);
    open.onerror = () => reject(open.error);
  });
  try {
    return await new Promise<T>((resolve, reject) => {
      const transaction = db.transaction(STORE, "readwrite");
      const store = transaction.objectStore(STORE);
      const expired = store.index("expiresAt").openKeyCursor(IDBKeyRange.upperBound(Date.now()));
      expired.onsuccess = () => {
        const cursor = expired.result;
        if (cursor) {
          store.delete(cursor.primaryKey);
          cursor.continue();
        }
      };
      const request = operation(store);
      transaction.oncomplete = () => resolve(request.result);
      transaction.onabort = () => reject(transaction.error);
    });
  } finally {
    db.close();
  }
}

export async function readShiftDraft(scope: ShiftDraftScope): Promise<SavedShiftDraft | null> {
  const record: EncryptedDraft | undefined = await accessStore((store) => store.get(scopeId(scope)));
  if (!record) return null;
  const fields = await unsealShiftDraft(scope, record);
  return fields ? { version: record.version, fields } : null;
}

export async function saveShiftDraft(scope: ShiftDraftScope, fields: ShiftDraftFields): Promise<SavedShiftDraft> {
  const record = await sealShiftDraft(scope, fields);
  await accessStore((store) => store.put(record, scopeId(scope)));
  return { version: record.version, fields: draftFields(fields) };
}

export async function discardShiftDraft(scope: ShiftDraftScope, version: string) {
  // An older tab must not remove a draft that another tab saved in the meantime.
  await accessStore((store) => {
    const request = store.openCursor(scopeId(scope));
    request.onsuccess = () => {
      const cursor = request.result;
      if (cursor?.value.version === version) cursor.delete();
    };
    return request;
  });
}

/** Retire the previous unencrypted format without reading or migrating its contents. */
export function clearLegacyShiftDrafts(storage: Storage) {
  for (let index = storage.length - 1; index >= 0; index--) {
    const key = storage.key(index);
    if (key?.startsWith("gofuel.open-shift.")) storage.removeItem(key);
  }
}
