const REGION_VALUES = new Set(["JP", "KR", "CN", "US", "UNKNOWN"]);
const PACKAGING_TYPES = new Set(["card", "slab", "box", "carton"]);
const KNOWN_BARCODE_REGIONS = new Map([
  ["4573616015042", "JP"],
  ["4573616015127", "KR"],
]);

const SET_CODE_PATTERNS = [
  /\b(?:LPST|LOCR)-JP\d{3}\b/i,
  /#?\bOP\d{2}-\d{3}\b/i,
  /\bSL\s?\d{3}\b/i,
  /\b[A-Z]{2,8}-(?:JP|EN|KR|CN)?\d{2,4}\b/i,
  /\b\d{1,3}\/\d{1,3}\b/,
];

function text(value, max = 160) {
  return String(value || "").trim().slice(0, max);
}

function confidence(value) {
  return Math.max(0, Math.min(1, Number(value) || 0));
}

export function extractSetCode(input) {
  const source = text(input, 2000).toUpperCase();
  for (const pattern of SET_CODE_PATTERNS) {
    const match = source.match(pattern);
    if (match) return match[0].replace(/^#/, "").replace(/\s+/, " ");
  }
  return "";
}

export function extractBarcode(input) {
  const candidates = text(input, 4000).match(/(?:\d[\s-]?){8,14}/g) || [];
  for (const candidate of candidates) {
    const digits = candidate.replace(/\D/g, "");
    if ([8, 12, 13, 14].includes(digits.length)) return digits;
  }
  return "";
}

export function inferRegion(input, barcode = "") {
  if (KNOWN_BARCODE_REGIONS.has(barcode)) return KNOWN_BARCODE_REGIONS.get(barcode);
  const source = text(input, 4000);
  if (/초판|한국|KOREAN|\bKR\b/i.test(source) || /[가-힣]/.test(source)) return "KR";
  if (/初版|日本|JAPAN|JAPANESE|\bJP\b|-(?:JP)\d/i.test(source) || /[ぁ-んァ-ン]/.test(source)) return "JP";
  if (/简体|繁體|中国|CHINESE|\bCN\b/i.test(source)) return "CN";
  if (/\bUSA?\b|ENGLISH|NORTH AMERICA/i.test(source)) return "US";
  return "UNKNOWN";
}

export function inferEdition(input) {
  const source = text(input, 4000);
  if (/初版|초판|FIRST\s*(?:PRINT|EDITION)|1ST\s*EDITION/i.test(source)) {
    return { edition: "First Print", isFirstEdition: true };
  }
  if (/再版|REPRINT|SECOND\s*PRINT/i.test(source)) {
    return { edition: "Reprint", isFirstEdition: false };
  }
  return { edition: "Unknown", isFirstEdition: false };
}

function packagingFromText(source) {
  if (/\bCARTON\b|整箱|ケース/i.test(source)) return { packagingType: "carton", packagingLevel: "carton" };
  if (/\bBOX\b|盒|ボックス/i.test(source)) return { packagingType: "box", packagingLevel: "box" };
  if (/\bPACK\b|补充包|パック/i.test(source)) return { packagingType: "box", packagingLevel: "pack" };
  return { packagingType: "card", packagingLevel: "single" };
}

export function routeOcrText(input, barcodeHints = []) {
  const source = text(input, 5000);
  const upper = source.toUpperCase();
  const hintedBarcode = (Array.isArray(barcodeHints) ? barcodeHints : []).map(v => String(v).replace(/\D/g, "")).find(Boolean) || "";
  const barcode = hintedBarcode || extractBarcode(source);
  const setCode = extractSetCode(source);
  const edition = inferEdition(source);
  const region = inferRegion(source, barcode);
  const multiplierMatch = upper.match(/(?:X|×)\s*(\d{1,3})|\b(\d{1,3})\s*(?:BOXES|BOX|PACKS|PACK)\b/);
  const multiplier = multiplierMatch ? Math.max(1, Number(multiplierMatch[1] || multiplierMatch[2])) : 1;

  const grading = upper.match(/\b(PSA|BGS|BCTC|CGC|SGC)\b/);
  const grade = upper.match(/\b(10(?:\.0)?\s*(?:PRISTINE|GEM\s*MINT)?|9\.5\s*(?:GEM\s*MINT)?|[1-9](?:\.5)?\s*(?:MINT|NM|EX)?)\b/);
  if (grading && setCode && grade) {
    return { recognitionTier: "slab", packagingType: "slab", packagingLevel: "single", grading_company: grading[1], grade: grade[1], set_code: setCode, barcode, region, multiplier: 1, confidence: 0.96, ...edition };
  }

  const accessory = /DECK\s*BOX|PLAY\s*MAT|CARD\s*SLEEVE|STORAGE\s*CASE|收纳盒|卡垫|デッキケース/i.test(source);
  if (accessory && !setCode) {
    return { recognitionTier: "accessory", packagingType: "box", packagingLevel: "box", category: "Accessory / Deck Box", barcode, region, multiplier: 1, confidence: 0.92, ...edition };
  }

  const packageInfo = packagingFromText(source);
  if (barcode || packageInfo.packagingLevel !== "single") {
    return { recognitionTier: "packaging", ...packageInfo, barcode, region, multiplier, confidence: barcode ? 0.93 : 0.82, ...edition };
  }

  const basicEnergy = /BASIC\s+ENERGY|基本エネルギー|基础能量|기본\s*에너지|CS4DAC\s+GRA/i.test(source);
  if (basicEnergy) {
    return { recognitionTier: "single_card", packagingType: "card", packagingLevel: "single", set_code: setCode, barcode: "", region, multiplier: 1, isBasicEnergy: true, lowValueCommon: true, confidence: 0.94, ...edition };
  }

  if (setCode) {
    return { recognitionTier: "single_card", packagingType: "card", packagingLevel: "single", set_code: setCode, barcode: "", region, multiplier: 1, confidence: 0.88, ...edition };
  }
  return { recognitionTier: "unknown", packagingType: "card", packagingLevel: "single", set_code: "", barcode, region, multiplier: 1, confidence: 0.2, ...edition };
}

export function normalizeRecognitionResult(raw = {}) {
  const ocr = routeOcrText([raw.ocr_text, raw.reason, raw.set_code, raw.barcode, raw.edition].filter(Boolean).join(" "), raw.barcodes);
  const category = text(raw.category || (raw.type === "ACCESSORY" ? "Accessory / Deck Box" : ""), 80);
  const type = ["TCG", "NON_TCG", "ACCESSORY", "UNKNOWN", "ERROR"].includes(raw.type) ? raw.type : (category.startsWith("Accessory") ? "ACCESSORY" : "UNKNOWN");
  const packagingType = PACKAGING_TYPES.has(raw.packagingType) ? raw.packagingType : ocr.packagingType;
  const region = REGION_VALUES.has(raw.region) ? raw.region : ocr.region;
  const firstEdition = raw.edition === "First Print" || raw.isFirstEdition === true ? { edition: "First Print", isFirstEdition: true } : raw.edition === "Reprint" ? { edition: "Reprint", isFirstEdition: false } : { edition: ocr.edition, isFirstEdition: ocr.isFirstEdition };
  return {
    type,
    confidence: confidence(raw.confidence ?? ocr.confidence),
    card_name: text(raw.card_name, 100), game: text(raw.game, 80),
    set_code: text(raw.set_code || ocr.set_code, 50), rarity: text(raw.rarity || "N", 30),
    grading_company: text(raw.grading_company || ocr.grading_company, 20), grade: text(raw.grade || ocr.grade, 30),
    barcode: text(raw.barcode || ocr.barcode, 20), packagingType,
    packagingLevel: ["single", "pack", "box", "carton"].includes(raw.packagingLevel) ? raw.packagingLevel : ocr.packagingLevel,
    multiplier: Math.max(1, Math.min(999, Number(raw.multiplier || ocr.multiplier) || 1)),
    region, ...firstEdition, category,
    isBasicEnergy: raw.isBasicEnergy === true || ocr.isBasicEnergy === true,
    lowValueCommon: raw.lowValueCommon === true || ocr.lowValueCommon === true,
    recognitionTier: ["slab", "single_card", "packaging", "accessory", "unknown"].includes(raw.recognitionTier) ? raw.recognitionTier : ocr.recognitionTier,
    suggested_cards: Array.isArray(raw.suggested_cards) ? raw.suggested_cards.map(v => text(v, 100)).slice(0, 3) : [],
    reason: text(raw.reason, 500),
  };
}

export function shouldBypassDeepRecognition(result) {
  if (!result || result.confidence < 0.9) return false;
  if (result.recognitionTier === "slab") return Boolean(result.grading_company && result.grade && result.set_code);
  if (result.recognitionTier === "packaging") return Boolean(result.barcode && result.packagingLevel);
  if (result.recognitionTier === "accessory") return true;
  return result.isBasicEnergy === true || Boolean(result.set_code && result.card_name);
}

export function buildPriceLookupKey(result) {
  const productCode = text(result?.set_code || result?.barcode || result?.card_name, 100).toUpperCase() || "UNKNOWN";
  const region = REGION_VALUES.has(result?.region) ? result.region : "UNKNOWN";
  const edition = result?.isFirstEdition ? "FIRST_PRINT" : result?.edition === "Reprint" ? "REPRINT" : "UNKNOWN";
  return `${productCode}|${region}|${edition}`;
}

export const ACCESSORY_PROMPT = "Item detected as accessory. Scan internal single cards for card-level valuation.";
