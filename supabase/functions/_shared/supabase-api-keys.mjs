function defaultEnv(name) {
  return globalThis.Deno?.env?.get(name) || "";
}

function clean(value) {
  return typeof value === "string" ? value.trim() : "";
}

function readNamedKey(raw, name, variable) {
  if (!clean(raw)) return "";
  let values;
  try {
    values = JSON.parse(raw);
  } catch {
    throw new Error(`${variable}_INVALID`);
  }
  if (!values || typeof values !== "object" || Array.isArray(values)) {
    throw new Error(`${variable}_INVALID`);
  }
  return clean(values[name]);
}

export function resolveSecretApiKey(getEnv = defaultEnv) {
  // 1. Explicit direct override (highest priority — intentional admin action).
  const direct = clean(getEnv("SB_SECRET_KEY"));
  if (direct) return direct;

  // 2. Service-role key group. The auto-injected platform key
  //    (SUPABASE_SERVICE_ROLE_KEY) and any custom SB_SERVICE_ROLE_KEY take
  //    precedence over the immutable RESERVED secret SUPABASE_SECRET_KEYS.
  //    That reserved secret cannot be deleted or modified via Dashboard, CLI
  //    or the Management API, and has historically held an invalid value, so
  //    it must never shadow the valid platform key (CR-0106-B-4).
  const serviceRole =
    clean(getEnv("SB_SERVICE_ROLE_KEY")) || clean(getEnv("SUPABASE_SERVICE_ROLE_KEY"));
  if (serviceRole) return serviceRole;

  // 3. Last-resort fallback: the RESERVED multi-key secret. It is consulted
  //    only after the valid platform key above has already been returned.
  const name = clean(getEnv("SB_SECRET_KEY_NAME")) || "default";
  const named = readNamedKey(getEnv("SUPABASE_SECRET_KEYS"), name, "SUPABASE_SECRET_KEYS");
  if (named) return named;
  return "";
}

export function resolvePublishableApiKey(getEnv = defaultEnv) {
  const direct = clean(getEnv("SB_PUBLISHABLE_KEY"));
  if (direct) return direct;
  const name = clean(getEnv("SB_PUBLISHABLE_KEY_NAME")) || "default";
  const current = readNamedKey(getEnv("SUPABASE_PUBLISHABLE_KEYS"), name, "SUPABASE_PUBLISHABLE_KEYS");
  if (current) return current;
  return clean(getEnv("SUPABASE_ANON_KEY")) || clean(getEnv("SUPABASE_KEY"));
}

export function adminApiHeaders(apiKey) {
  const key = clean(apiKey);
  if (!key) throw new Error("SUPABASE_SECRET_KEY_MISSING");
  if (key.startsWith("sb_secret_")) return { apikey: key };
  return { apikey: key, Authorization: `Bearer ${key}` };
}