export type PackagingType = "card" | "slab" | "box" | "carton";
export type PackagingLevel = "single" | "pack" | "box" | "carton";
export type RecognitionTier = "slab" | "single_card" | "packaging" | "accessory" | "unknown";
export type CardRegion = "JP" | "KR" | "CN" | "US" | "UNKNOWN";

export interface CardRecognitionResult {
  type: "TCG" | "NON_TCG" | "ACCESSORY" | "UNKNOWN" | "ERROR";
  confidence: number;
  card_name: string;
  game: string;
  set_code: string;
  rarity: string;
  grading_company: string;
  grade: string;
  barcode: string;
  packagingType: PackagingType;
  packagingLevel: PackagingLevel;
  multiplier: number;
  region: CardRegion;
  edition: "First Print" | "Reprint" | "Unknown";
  isFirstEdition: boolean;
  category: string;
  isBasicEnergy: boolean;
  lowValueCommon: boolean;
  recognitionTier: RecognitionTier;
  suggested_cards: string[];
  reason: string;
}

export interface PreprocessedRegion {
  name: "slab_label" | "bottom_code" | "barcode";
  image: string;
  mimeType?: "image/jpeg" | "image/png" | "image/webp";
}

export interface ImagePreprocessingMetadata {
  rotationDegrees: 0 | 90 | 180 | 270;
  orientationConfidence: number;
  boundaryConfidence: number;
}
