import assert from 'node:assert/strict';
import { toClientRecognition } from '../supabase/functions/ai-scan/gemini-recognition.mjs';
const value=toClientRecognition({type:'ACCESSORY',recognitionTier:'accessory',set_code:'',barcode:'',card_name:'Deck Box',region:'JP',edition:'Unknown',isFirstEdition:false}, {rotationDegrees:180});
assert.equal(value.accessory_prompt,'Item detected as accessory. Scan internal single cards for card-level valuation.');
assert.equal(value.price_lookup_key,'DECK BOX|JP|UNKNOWN');
assert.equal(value.preprocessing.rotationDegrees,180);
console.log('Gemini recognition contract tests passed');
