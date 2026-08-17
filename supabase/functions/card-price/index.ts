"use strict";

import {
  normalizePriceQuery,
  externalLookupBlockReason,
  candidateMatchesProductCode,
} from "./price-query.mjs";
import { resolvePublishableApiKey } from "../_shared/supabase-api-keys.mjs";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") || "";
const SUPABASE_PUBLISHABLE_KEY = resolvePublishableApiKey();

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type, Authorization, apikey",
};
const json = (body, status = 200) => new Response(JSON.stringify(body), {
  status, headers: { ...corsHeaders, "Content-Type": "application/json", "Cache-Control": "no-store" },
});

async function authenticateRequest(request) {
  const match = (request.headers.get("Authorization") || "").trim().match(/^Bearer +([^ ]+)$/i);
  if (!match) return false;
  if (!SUPABASE_URL || !SUPABASE_PUBLISHABLE_KEY || match[1] === SUPABASE_PUBLISHABLE_KEY) return false;
  try {
    const response = await fetch(`${SUPABASE_URL}/auth/v1/user`, {
      headers: { Authorization: `Bearer ${match[1]}`, apikey: SUPABASE_PUBLISHABLE_KEY },
    });
    if (!response.ok) return false;
    const user = await response.json();
    return typeof user?.id === "string" && user.id.length > 0;
  } catch (error) {
    console.error("[card-price] authentication failed", error?.message || "request failed");
    return false;
  }
}

async function searchTcgdex(name) {
  const response = await fetch(`https://api.tcgdex.net/v2/en/cards?name=${encodeURIComponent(name)}`);
  return response.ok ? await response.json() : [];
}

async function getCard(cardId) {
  const response = await fetch(`https://api.tcgdex.net/v2/en/cards/${encodeURIComponent(cardId)}`);
  return response.ok ? await response.json() : null;
}

function tcgPlayerVariant(pricing) {
  if (!pricing) return null;
  for (const key of ["normal", "holofoil", "reverse", "reverse-holofoil", "1stEdition", "unlimited"]) {
    if (pricing[key]?.marketPrice != null) return { key, data: pricing[key] };
  }
  return null;
}

function identity(query) {
  return {
    name: query.name, series: query.series, productCode: query.productCode,
    region: query.region, edition: query.edition, isFirstEdition: query.isFirstEdition,
    packagingType: query.packagingType, packagingLevel: query.packagingLevel,
    multiplier: query.multiplier, priceLookupKey: query.priceLookupKey,
  };
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response(null, { status: 204, headers: corsHeaders });
  if (request.method !== "POST") return json({ success: false, error: "Method not allowed" }, 405);
  if (!await authenticateRequest(request)) {
    return json({ success: false, error: "Authentication required" }, 401);
  }

  try {
    const query = normalizePriceQuery(await request.json());
    if (!query.name) return json({ success: false, error: "Card name is required" }, 400);

    const blocked = externalLookupBlockReason(query);
    if (blocked) return json({ success: true, data: { ...identity(query), pricing: null, message: blocked, message_en: blocked } });

    const series = query.series.toLowerCase();
    const isPokemon = series.includes("pokemon") || series.includes("pokémon") || series.includes("宝可梦");
    if (!isPokemon) {
      return json({ success: true, data: { ...identity(query), pricing: null, message: "Exact provider pricing is not available for this game", message_en: "Exact provider pricing is not available for this game" } });
    }

    const candidates = (await searchTcgdex(query.name))
      .filter(card => candidateMatchesProductCode(card, query.productCode))
      .slice(0, 8);
    for (const candidate of candidates) {
      if (!candidate?.id) continue;
      const detail = await getCard(candidate.id);
      const variant = tcgPlayerVariant(detail?.pricing?.tcgplayer);
      if (!variant) continue;
      const value = variant.data;
      return json({ success: true, data: {
        ...identity(query), pricing: true, cardId: candidate.id,
        matchedName: detail?.name || candidate.name, source: "TCGdex / TCGPlayer",
        market: "US", currency: "USD", variant: variant.key,
        low: value.lowPrice ?? null, mid: value.midPrice ?? null,
        high: value.highPrice ?? null, market_price: value.marketPrice ?? null,
      } });
    }

    return json({ success: true, data: { ...identity(query), pricing: null, message: "No exact region/edition/product-code price match", message_en: "No exact region/edition/product-code price match" } });
  } catch (error) {
    console.error("[card-price]", error?.message || error);
    return json({ success: false, error: "Price lookup failed" }, 500);
  }
});
