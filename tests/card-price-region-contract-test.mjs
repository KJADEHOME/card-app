import assert from "node:assert/strict";
import { normalizePriceQuery, externalLookupBlockReason, candidateMatchesProductCode } from "../supabase/functions/card-price/price-query.mjs";
import fs from "node:fs";

const jp = normalizePriceQuery({ name: "Brown Dust 2", productCode: "4573616015042", region: "JP", edition: "First Print", packagingType: "box" });
const kr = normalizePriceQuery({ name: "Brown Dust 2", productCode: "4573616015127", region: "KR", edition: "First Print", packagingType: "box" });
assert.notEqual(jp.priceLookupKey, kr.priceLookupKey);
assert.equal(jp.priceLookupKey, "4573616015042|JP|First Print");
assert.match(externalLookupBlockReason(jp), /barcode catalog/i);

const pokemon = normalizePriceQuery({ name: "Pikachu", productCode: "base1-58", region: "US", edition: "Unknown" });
assert.equal(externalLookupBlockReason(pokemon), null);
assert.equal(candidateMatchesProductCode({ id: "base1-58" }, pokemon.productCode), true);
assert.equal(candidateMatchesProductCode({ id: "base1-59" }, pokemon.productCode), false);

const edgeSource = fs.readFileSync("supabase/functions/card-price/index.ts", "utf8");
const pageSource = fs.readFileSync("index.html", "utf8");
assert.match(edgeSource, /auth\/v1\/user/);
assert.match(edgeSource, /Authentication required/);
assert.match(edgeSource, /match\[1\] === SUPABASE_PUBLISHABLE_KEY/);
assert.match(pageSource, /'Bearer ' \+ session\.access_token/);
assert.doesNotMatch(pageSource, /Authorization': 'Bearer sb_publishable_/);
console.log("Card price region contract tests passed");
