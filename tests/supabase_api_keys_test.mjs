import assert from "node:assert/strict";
import {
  adminApiHeaders,
  resolvePublishableApiKey,
  resolveSecretApiKey,
} from "../supabase/functions/_shared/supabase-api-keys.mjs";

function env(values) {
  return (name) => values[name] || "";
}

const newSecret = "sb_secret_test_value";
const newPublishable = "sb_publishable_test_value";
assert.equal(resolveSecretApiKey(env({ SUPABASE_SECRET_KEYS: JSON.stringify({ default: newSecret }) })), newSecret);
assert.equal(resolvePublishableApiKey(env({ SUPABASE_PUBLISHABLE_KEYS: JSON.stringify({ default: newPublishable }) })), newPublishable);
assert.deepEqual(adminApiHeaders(newSecret), { apikey: newSecret });

const legacy = "eyJlegacy.header.signature";
assert.equal(resolveSecretApiKey(env({ SB_SERVICE_ROLE_KEY: legacy })), legacy);
assert.deepEqual(adminApiHeaders(legacy), { apikey: legacy, Authorization: `Bearer ${legacy}` });

assert.equal(
  resolveSecretApiKey(env({ SB_SECRET_KEY_NAME: "payments", SUPABASE_SECRET_KEYS: JSON.stringify({ payments: newSecret }) })),
  newSecret,
);
assert.throws(() => resolveSecretApiKey(env({ SUPABASE_SECRET_KEYS: "not-json" })), /SUPABASE_SECRET_KEYS_INVALID/);
assert.throws(() => adminApiHeaders(""), /SUPABASE_SECRET_KEY_MISSING/);

// --- CR-0106-B-4: resolver priority fix -------------------------------------
// The reserved, immutable SUPABASE_SECRET_KEYS has historically held an invalid
// value that previously shadowed the valid platform key. The platform key
// (and any custom SB_SERVICE_ROLE_KEY) must now win over it.
const platformKey = "eyJplatform.service.role.signature";
const reservedInvalid = "leaked_or_invalid_reserved_value";

// Core regression: built-in SUPABASE_SERVICE_ROLE_KEY wins over invalid reserved secret.
assert.equal(
  resolveSecretApiKey(
    env({
      SUPABASE_SERVICE_ROLE_KEY: platformKey,
      SUPABASE_SECRET_KEYS: JSON.stringify({ default: reservedInvalid }),
    }),
  ),
  platformKey,
);

// Custom SB_SERVICE_ROLE_KEY also wins over the invalid reserved secret.
assert.equal(
  resolveSecretApiKey(
    env({
      SB_SERVICE_ROLE_KEY: legacy,
      SUPABASE_SECRET_KEYS: JSON.stringify({ default: reservedInvalid }),
    }),
  ),
  legacy,
);

// Explicit SB_SECRET_KEY still ranks highest, above both platform and reserved.
assert.equal(
  resolveSecretApiKey(
    env({
      SB_SECRET_KEY: newSecret,
      SUPABASE_SERVICE_ROLE_KEY: platformKey,
      SUPABASE_SECRET_KEYS: JSON.stringify({ default: reservedInvalid }),
    }),
  ),
  newSecret,
);

// Backward compatibility: when only the reserved secret is present, it is still used.
assert.equal(
  resolveSecretApiKey(env({ SUPABASE_SECRET_KEYS: JSON.stringify({ default: reservedInvalid }) })),
  reservedInvalid,
);

// Named resolution (SB_SECRET_KEY_NAME) still works as a last resort.
assert.equal(
  resolveSecretApiKey(
    env({ SB_SECRET_KEY_NAME: "payments", SUPABASE_SECRET_KEYS: JSON.stringify({ payments: newSecret }) }),
  ),
  newSecret,
);

console.log("Supabase API key compatibility tests passed");