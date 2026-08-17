const REGIONS = new Set(["JP", "KR", "CN", "US", "UNKNOWN"]);
const PACKAGING = new Set(["card", "slab", "box", "carton"]);

const clean = (value, max = 120) => String(value || "").trim().slice(0, max);

export function normalizePriceQuery(input = {}) {
  const region = clean(input.region || input.market, 12).toUpperCase();
  const edition = clean(input.edition, 40) || (input.isFirstEdition ? "First Print" : "Unknown");
  const packagingType = PACKAGING.has(input.packagingType) ? input.packagingType : "card";
  const productCode = clean(input.productCode || input.setCode || input.barcode, 64).toUpperCase();
  const normalizedRegion = REGIONS.has(region) ? region : "UNKNOWN";
  return {
    name: clean(input.name),
    series: clean(input.series),
    market: clean(input.market || "US", 12).toUpperCase(),
    productCode,
    region: normalizedRegion,
    edition,
    isFirstEdition: input.isFirstEdition === true || /first|初版|초판/i.test(edition),
    packagingType,
    packagingLevel: clean(input.packagingLevel || "single", 12).toLowerCase(),
    multiplier: Math.max(1, Math.min(1000, Number(input.multiplier) || 1)),
    priceLookupKey: [productCode || "UNKNOWN", normalizedRegion, edition].join("|")
  };
}

export function externalLookupBlockReason(query) {
  if (["box", "carton"].includes(query.packagingType) || query.packagingLevel === "pack") {
    return "Sealed-product pricing requires an exact barcode catalog match";
  }
  if (!["US", "UNKNOWN"].includes(query.region)) {
    return `The current free provider cannot verify ${query.region} edition pricing`;
  }
  if (query.edition !== "Unknown" && query.edition !== "Reprint") {
    return "The current free provider cannot verify the requested print edition";
  }
  return null;
}

export function candidateMatchesProductCode(candidate, productCode) {
  if (!productCode) return true;
  const target = productCode.replace(/[^A-Z0-9]/g, "");
  return [candidate?.id, candidate?.localId, candidate?.name]
    .some(value => String(value || "").toUpperCase().replace(/[^A-Z0-9]/g, "").includes(target));
}
