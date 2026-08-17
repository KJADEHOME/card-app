(function (root, factory) {
  const api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  root.AIRecognition = api;
})(typeof globalThis !== 'undefined' ? globalThis : this, function () {
  'use strict';

  const ALLOWED_MIME_TYPES = ['image/jpeg', 'image/png', 'image/webp'];
  const MAX_IMAGE_BYTES = 5 * 1024 * 1024;

  function matchesMagicBytes(type, bytes) {
    if (!bytes || bytes.length < 12) return false;
    if (type === 'image/jpeg') return bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff;
    if (type === 'image/png') return bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4e && bytes[3] === 0x47;
    if (type === 'image/webp') {
      return bytes[0] === 0x52 && bytes[1] === 0x49 && bytes[2] === 0x46 && bytes[3] === 0x46 &&
        bytes[8] === 0x57 && bytes[9] === 0x45 && bytes[10] === 0x42 && bytes[11] === 0x50;
    }
    return false;
  }

  function validateImageMetadata(input) {
    const value = input || {};
    if (!value.size) return { valid: false, code: 'EMPTY_FILE' };
    if (value.size > MAX_IMAGE_BYTES) return { valid: false, code: 'SIZE_EXCEEDED' };
    if (!ALLOWED_MIME_TYPES.includes(value.type)) return { valid: false, code: 'MIME_BLOCKED' };
    if (value.bytes && !matchesMagicBytes(value.type, value.bytes)) return { valid: false, code: 'MAGIC_MISMATCH' };
    return { valid: true, code: 'OK' };
  }

  function normalizeResult(raw) {
    const value = raw || {};
    const type = ['TCG', 'NON_TCG', 'ACCESSORY', 'UNKNOWN', 'ERROR'].includes(value.card_type || value.type)
      ? (value.card_type || value.type) : 'UNKNOWN';
    const confidence = Math.max(0, Math.min(1, Number(value.confidence) || 0));
    const status = ['success', 'partial', 'failed'].includes(value.status)
      ? value.status
      : (type === 'TCG' && confidence >= 0.5 ? 'success' : type === 'NON_TCG' ? 'partial' : 'failed');
    return {
      card_type: type,
      status,
      confidence,
      card_name: String(value.card_name || value.name || '').trim().slice(0, 100),
      set_name: String(value.set_name || value.game || value.series || '').trim().slice(0, 100),
      card_number: String(value.card_number || '').trim().slice(0, 50),
      set_code: String(value.set_code || value.card_number || '').trim().slice(0, 50),
      rarity: String(value.rarity || 'N').trim().slice(0, 30),
      language: String(value.language || 'Unknown').trim().slice(0, 30),
      suggested_cards: Array.isArray(value.suggested_cards) ? value.suggested_cards.slice(0, 3) : [],
      packagingType: ['card', 'slab', 'box', 'carton'].includes(value.packagingType) ? value.packagingType : 'card',
      packagingLevel: ['single', 'pack', 'box', 'carton'].includes(value.packagingLevel) ? value.packagingLevel : 'single',
      region: ['JP', 'KR', 'CN', 'US', 'UNKNOWN'].includes(value.region) ? value.region : 'UNKNOWN',
      edition: ['First Print', 'Reprint', 'Unknown'].includes(value.edition) ? value.edition : 'Unknown',
      isFirstEdition: value.isFirstEdition === true,
      category: String(value.category || '').trim().slice(0, 80),
      barcode: String(value.barcode || '').replace(/\D/g, '').slice(0, 20),
      multiplier: Math.max(1, Math.min(999, Number(value.multiplier) || 1)),
      grading_company: String(value.grading_company || '').trim().slice(0, 20),
      grade: String(value.grade || '').trim().slice(0, 30),
      isBasicEnergy: value.isBasicEnergy === true,
      lowValueCommon: value.lowValueCommon === true,
      price_lookup_key: String(value.price_lookup_key || '').trim().slice(0, 180),
      accessory_prompt: String(value.accessory_prompt || '').trim().slice(0, 200),
      recognitionTier: String(value.recognitionTier || 'unknown').trim().slice(0, 30),
      preprocessing: value.preprocessing && typeof value.preprocessing === 'object' ? value.preprocessing : null,
      reason: String(value.reason || '').trim().slice(0, 500)
    };
  }

  return { ALLOWED_MIME_TYPES, MAX_IMAGE_BYTES, matchesMagicBytes, validateImageMetadata, normalizeResult };
});
