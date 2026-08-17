const assert = require('assert');
const image = require('../js/image-preprocessing');
assert.deepStrictEqual(image.estimateRotation({width:300,height:500,topEdgeDensity:.1,bottomEdgeDensity:.3}),{rotationDegrees:0,confidence:.69});
assert.equal(image.estimateRotation({width:500,height:300,leftEdgeDensity:.8,rightEdgeDensity:.1}).rotationDegrees,90);
assert.equal(image.estimateRotation({width:300,height:500,topEdgeDensity:.7,bottomEdgeDensity:.1}).rotationDegrees,180);
const pixels={width:12,height:12,data:new Uint8ClampedArray(12*12*4)};
for(let i=0;i<pixels.data.length;i+=4){pixels.data[i]=255;pixels.data[i+1]=255;pixels.data[i+2]=255;pixels.data[i+3]=255;}
assert.equal(image.detectBoundary(pixels).confidence,0);
console.log('Image preprocessing tests passed');
