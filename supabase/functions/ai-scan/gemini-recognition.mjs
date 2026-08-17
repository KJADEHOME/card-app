import {
  ACCESSORY_PROMPT,
  buildPriceLookupKey,
  normalizeRecognitionResult,
  shouldBypassDeepRecognition,
} from "./recognition-router.mjs";

const RESPONSE_SCHEMA = {
  type: "object",
  properties: {
    type: { type: "string", enum: ["TCG", "NON_TCG", "ACCESSORY", "UNKNOWN"] },
    confidence: { type: "number" }, card_name: { type: "string" }, game: { type: "string" },
    set_code: { type: "string" }, rarity: { type: "string" },
    grading_company: { type: "string" }, grade: { type: "string" }, barcode: { type: "string" },
    packagingType: { type: "string", enum: ["card", "slab", "box", "carton"] },
    packagingLevel: { type: "string", enum: ["single", "pack", "box", "carton"] },
    multiplier: { type: "integer" }, region: { type: "string", enum: ["JP", "KR", "CN", "US", "UNKNOWN"] },
    edition: { type: "string", enum: ["First Print", "Reprint", "Unknown"] }, isFirstEdition: { type: "boolean" },
    category: { type: "string" }, isBasicEnergy: { type: "boolean" }, lowValueCommon: { type: "boolean" },
    recognitionTier: { type: "string", enum: ["slab", "single_card", "packaging", "accessory", "unknown"] },
    suggested_cards: { type: "array", items: { type: "string" } }, reason: { type: "string" }, ocr_text: { type: "string" },
  },
  required: ["type", "confidence", "card_name", "game", "packagingType", "region", "isFirstEdition"],
};

const FAST_PROMPT = `Perform a low-cost OCR-first trading-card scan using only the supplied ROI images and untrusted OCR hints. Verify hints visually.
Priority 1 slab label: extract PSA/BGS/BCTC/CGC, set code and grade.
Priority 2 card code: Yu-Gi-Oh/One Piece bottom code, Solo Leveling SL code/rarity, Pokemon Basic Energy.
Priority 3 packaging: barcode, Carton/Box/Pack, multiplier, region and First Print markers (初版/초판).
Accessory without a standard set code: type ACCESSORY, category "Accessory / Deck Box".
Return UNKNOWN below 0.88 visual confidence. Return JSON only.`;

const DEEP_PROMPT = `Analyze the normalized full image as a trading-card commerce item. The image may be a single card, graded slab, pack, box, carton or accessory.
First determine upright visual orientation, then apply this order:
1) graded slab top label; 2) card set-code zones; 3) packaging barcode/markers; 4) full-image identity.
Distinguish region JP/KR/CN/US and edition First Print/Reprint. Known separate products include barcode 4573616015042 JP and 4573616015127 KR.
For Pokemon Basic Energy set isBasicEnergy=true and lowValueCommon=true.
For accessories set type ACCESSORY, category "Accessory / Deck Box" and do not invent a set code.
Never infer price. Output structured JSON only.`;

function endpoint(apiKey, model) {
  return `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent?key=${apiKey}`;
}

function imagePart(image, defaultMime) {
  const value = String(image || "");
  const match = value.match(/^data:(image\/(?:jpeg|png|webp));base64,(.+)$/s);
  return match ? { inline_data: { mime_type: match[1], data: match[2] } } : { inline_data: { mime_type: defaultMime, data: value } };
}

function extractRaw(data) {
  const rawText = data?.candidates?.[0]?.content?.parts?.[0]?.text || "";
  if (!rawText) return null;
  try { return JSON.parse(rawText); } catch (_) {
    const match = rawText.match(/\{[\s\S]*\}/);
    if (!match) return null;
    try { return JSON.parse(match[0]); } catch (_) { return null; }
  }
}

async function callModel({ apiKey, model, parts }) {
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 25_000);
  try {
    const response = await fetch(endpoint(apiKey, model), {
      method: "POST", headers: { "Content-Type": "application/json" }, signal: controller.signal,
      body: JSON.stringify({ contents: [{ parts }], generationConfig: { temperature: 0.05, maxOutputTokens: 1400, response_mime_type: "application/json", response_schema: RESPONSE_SCHEMA } }),
    });
    if (!response.ok) return { ok: false, status: response.status, error: (await response.text()).slice(0, 300) };
    const data = await response.json();
    return { ok: true, data, raw: extractRaw(data), usage: data.usageMetadata || {} };
  } finally { clearTimeout(timeout); }
}

function hintsText(ocrText, barcodes, preprocessing) {
  return JSON.stringify({ ocrText: String(ocrText || "").slice(0, 5000), barcodes: Array.isArray(barcodes) ? barcodes.slice(0, 5) : [], preprocessing: preprocessing || {} });
}

export async function recognizeWithGemini(options) {
  const usage = { promptTokenCount: 0, candidatesTokenCount: 0 };
  const regions = Array.isArray(options.regions) ? options.regions.slice(0, 3) : [];
  const hint = hintsText(options.ocrText, options.barcodes, options.preprocessing);
  let fast = null;
  // Client OCR/barcodes are hints only; a visual ROI is required to verify them.
  if (regions.length) {
    const parts = [{ text: FAST_PROMPT + "\nHints=" + hint }, ...regions.map(region => imagePart(region.image, region.mimeType || "image/jpeg"))];
    fast = await callModel({ apiKey: options.apiKey, model: options.fallbackModelName || options.modelName, parts });
    if (fast.ok) {
      usage.promptTokenCount += fast.usage.promptTokenCount || 0;
      usage.candidatesTokenCount += fast.usage.candidatesTokenCount || 0;
      const normalized = normalizeRecognitionResult({ ...(fast.raw || {}), ocr_text: [fast.raw?.ocr_text, options.ocrText].filter(Boolean).join(" "), barcodes: options.barcodes });
      if (shouldBypassDeepRecognition(normalized)) {
        return { ok: true, result: normalized, usage, modelUsed: options.fallbackModelName || options.modelName, usedFastPath: true };
      }
    }
  }

  const deepParts = [{ text: DEEP_PROMPT + "\nUntrusted hints=" + hint }, imagePart(options.imageBase64, options.mimeType)];
  let deep = await callModel({ apiKey: options.apiKey, model: options.modelName, parts: deepParts });
  if (!deep.ok && deep.status === 429 && options.fallbackModelName) deep = await callModel({ apiKey: options.apiKey, model: options.fallbackModelName, parts: deepParts });
  if (!deep.ok) return { ok: false, error: `Gemini API error ${deep.status}: ${deep.error}`, usage, usedFastPath: false };
  usage.promptTokenCount += deep.usage.promptTokenCount || 0;
  usage.candidatesTokenCount += deep.usage.candidatesTokenCount || 0;
  const result = normalizeRecognitionResult({ ...(deep.raw || {}), ocr_text: [deep.raw?.ocr_text, options.ocrText].filter(Boolean).join(" "), barcodes: options.barcodes });
  return { ok: true, result, usage, modelUsed: deep === fast ? (options.fallbackModelName || options.modelName) : options.modelName, usedFastPath: false };
}

export function toClientRecognition(result, preprocessing) {
  const accessory = result.type === "ACCESSORY" || result.recognitionTier === "accessory";
  return { ...result, price_lookup_key: buildPriceLookupKey(result), accessory_prompt: accessory ? ACCESSORY_PROMPT : "", preprocessing: preprocessing || null };
}
