import assert from 'node:assert/strict';
import { ACCESSORY_PROMPT, buildPriceLookupKey, normalizeRecognitionResult, routeOcrText, shouldBypassDeepRecognition } from '../supabase/functions/ai-scan/recognition-router.mjs';

const slab=normalizeRecognitionResult({type:'TCG',card_name:'Monkey D. Dragon',ocr_text:'BCTC #OP08-069 10 PRISTINE JP'});
assert.equal(slab.packagingType,'slab'); assert.equal(slab.set_code,'OP08-069'); assert.equal(slab.grading_company,'BCTC'); assert(shouldBypassDeepRecognition(slab));
const yugioh=routeOcrText('Yu-Gi-Oh LPST-JP011'); assert.equal(yugioh.set_code,'LPST-JP011'); assert.equal(yugioh.region,'JP');
const solo=routeOcrText('Solo Leveling SL 008 R'); assert.equal(solo.set_code,'SL 008');
const energy=normalizeRecognitionResult({type:'TCG',ocr_text:'CS4DaC GRA Basic Energy'}); assert.equal(energy.isBasicEnergy,true); assert.equal(energy.lowValueCommon,true);
const carton=normalizeRecognitionResult({type:'NON_TCG',ocr_text:'CARTON x12 BOXES 4573616015042 初版'}); assert.equal(carton.packagingType,'carton'); assert.equal(carton.multiplier,12); assert.equal(carton.region,'JP'); assert.equal(carton.isFirstEdition,true);
const korean=normalizeRecognitionResult({type:'NON_TCG',barcode:'4573616015127',edition:'Reprint'}); assert.equal(buildPriceLookupKey(korean),'4573616015127|KR|REPRINT');
const accessory=normalizeRecognitionResult({type:'ACCESSORY',ocr_text:'Official Deck Box'}); assert.equal(accessory.category,'Accessory / Deck Box'); assert.equal(ACCESSORY_PROMPT,'Item detected as accessory. Scan internal single cards for card-level valuation.');
console.log('AI recognition router tests passed');
