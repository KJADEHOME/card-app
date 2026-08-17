"use strict";

const fs = require("fs");
const path = require("path");
const assert = require("assert");
const source = fs.readFileSync(path.join(__dirname, "..", "supabase", "functions", "ai-scan", "index.ts"), "utf8");

function extractFunction(name) {
  const start = source.indexOf("async function " + name + "(");
  assert.notStrictEqual(start, -1, name + " must exist");
  const brace = source.indexOf("{", start);
  let depth = 0;
  for (let i = brace; i < source.length; i += 1) {
    if (source[i] === "{") depth += 1;
    if (source[i] === "}") depth -= 1;
    if (depth === 0) return source.slice(start, i + 1);
  }
  throw new Error("Unable to extract " + name);
}

function buildAuthenticator(fetchImpl, anonKey = "public-anon-key") {
  return new Function("SUPABASE_URL", "SUPABASE_ANON_KEY", "fetch",
    extractFunction("authenticateRequest") + "; return authenticateRequest;"
  )("https://project.supabase.co", anonKey, fetchImpl);
}

function requestWith(header) {
  return { headers: { get: (name) => name.toLowerCase() === "authorization" ? header : null } };
}

async function run() {
  let fetchCalls = 0;
  const noTokenAuth = buildAuthenticator(async () => { fetchCalls += 1; throw new Error("fetch must not run"); });
  assert.deepStrictEqual(await noTokenAuth(requestWith(null)), { ok: false, error: "Authentication required" });
  assert.strictEqual(fetchCalls, 0);
  console.log("PASS no token -> rejected before Auth API call (handler returns 401)");

  let invalidHeaders;
  const invalidAuth = buildAuthenticator(async (_url, options) => {
    invalidHeaders = options.headers;
    return { ok: false, json: async () => ({}) };
  });
  assert.deepStrictEqual(await invalidAuth(requestWith("Bearer invalid-token")), { ok: false, error: "Invalid or expired session" });
  assert.strictEqual(invalidHeaders.Authorization, "Bearer invalid-token");
  assert.strictEqual(invalidHeaders.apikey, "public-anon-key");
  console.log("PASS invalid token -> rejected (handler returns 401)");

  const validAuth = buildAuthenticator(async () => ({
    ok: true,
    json: async () => ({ id: "11111111-1111-4111-8111-111111111111" }),
  }));
  assert.deepStrictEqual(await validAuth(requestWith("Bearer valid-user-token")), {
    ok: true, userId: "11111111-1111-4111-8111-111111111111",
  });
  console.log("PASS valid user token -> request may continue");

  assert.match(source, /const auth = await authenticateRequest\(req\);[\s\S]*?if \(!auth\.ok\) return jsonResponse\([^;]+,\s*401\);[\s\S]*?let body;/);
  assert.doesNotMatch(source, /Deno\.env\.get\("SB_SERVICE_ROLE_KEY"\)[\s\S]{0,200}(?:jsonResponse|return new Response)/);
  console.log("PASS auth precedes JSON parsing; service-role key is not returned");
}
run().catch((error) => { console.error("FAIL", error); process.exit(1); });