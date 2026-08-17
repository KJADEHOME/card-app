(function (root, factory) {
  const api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  root.AIImagePreprocessing = api;
})(typeof globalThis !== 'undefined' ? globalThis : this, function () {
  'use strict';

  function clamp01(value) { return Math.max(0, Math.min(1, Number(value) || 0)); }

  function estimateRotation(metrics) {
    const m = metrics || {};
    const width = Math.max(1, Number(m.width) || 1);
    const height = Math.max(1, Number(m.height) || 1);
    const top = clamp01(m.topEdgeDensity);
    const bottom = clamp01(m.bottomEdgeDensity);
    const left = clamp01(m.leftEdgeDensity);
    const right = clamp01(m.rightEdgeDensity);
    if (width > height * 1.12) {
      const delta = Math.abs(left - right);
      return { rotationDegrees: left > right ? 90 : 270, confidence: clamp01(0.58 + delta) };
    }
    const delta = top - bottom;
    if (delta > 0.22 && m.slabHint !== true) return { rotationDegrees: 180, confidence: clamp01(0.55 + delta) };
    return { rotationDegrees: 0, confidence: clamp01(0.62 + Math.abs(delta) * 0.35) };
  }

  function edgeDensity(imageData, x0, y0, width, height) {
    const data = imageData.data;
    const imageWidth = imageData.width;
    let edges = 0, samples = 0;
    const xEnd = Math.min(imageData.width - 1, x0 + width);
    const yEnd = Math.min(imageData.height - 1, y0 + height);
    for (let y = Math.max(1, y0); y < yEnd; y += 2) {
      for (let x = Math.max(1, x0); x < xEnd; x += 2) {
        const i = (y * imageWidth + x) * 4;
        const left = i - 4;
        const up = i - imageWidth * 4;
        const lum = data[i] * .299 + data[i + 1] * .587 + data[i + 2] * .114;
        const lumLeft = data[left] * .299 + data[left + 1] * .587 + data[left + 2] * .114;
        const lumUp = data[up] * .299 + data[up + 1] * .587 + data[up + 2] * .114;
        if (Math.abs(lum - lumLeft) + Math.abs(lum - lumUp) > 72) edges++;
        samples++;
      }
    }
    return samples ? edges / samples : 0;
  }

  function detectBoundary(imageData) {
    const { width, height, data } = imageData;
    const corners = [[0,0],[width-1,0],[0,height-1],[width-1,height-1]];
    const bg = corners.reduce((sum, point) => {
      const i = (point[1] * width + point[0]) * 4;
      return [sum[0] + data[i], sum[1] + data[i+1], sum[2] + data[i+2]];
    }, [0,0,0]).map(v => v / 4);
    let minX = width, minY = height, maxX = 0, maxY = 0, hits = 0;
    for (let y = 0; y < height; y += 3) for (let x = 0; x < width; x += 3) {
      const i = (y * width + x) * 4;
      const distance = Math.abs(data[i]-bg[0]) + Math.abs(data[i+1]-bg[1]) + Math.abs(data[i+2]-bg[2]);
      if (distance > 72) { minX=Math.min(minX,x); minY=Math.min(minY,y); maxX=Math.max(maxX,x); maxY=Math.max(maxY,y); hits++; }
    }
    if (!hits || maxX <= minX || maxY <= minY) return { x:0,y:0,width,height,confidence:0 };
    const areaRatio = ((maxX-minX)*(maxY-minY))/(width*height);
    return { x:minX,y:minY,width:maxX-minX,height:maxY-minY,confidence:clamp01(areaRatio*1.4) };
  }

  function loadImage(dataUrl) {
    return new Promise((resolve, reject) => { const image = new Image(); image.onload=()=>resolve(image); image.onerror=()=>reject(new Error('IMAGE_DECODE_FAILED')); image.src=dataUrl; });
  }

  function crop(canvas, name, x, y, width, height) {
    const output = document.createElement('canvas');
    output.width = Math.max(1, Math.round(width)); output.height = Math.max(1, Math.round(height));
    output.getContext('2d').drawImage(canvas, x, y, width, height, 0, 0, output.width, output.height);
    return { name, image: output.toDataURL('image/jpeg', .78), mimeType: 'image/jpeg' };
  }

  async function detectNativeTextAndBarcodes(canvas) {
    const result = { ocrText: '', barcodes: [] };
    try {
      if (typeof TextDetector === 'function') {
        const blocks = await new TextDetector().detect(canvas);
        result.ocrText = blocks.map(block => block.rawValue || '').filter(Boolean).join('\n').slice(0, 5000);
      }
    } catch (_) {}
    try {
      if (typeof BarcodeDetector === 'function') {
        const codes = await new BarcodeDetector({ formats: ['ean_13','ean_8','upc_a','upc_e'] }).detect(canvas);
        result.barcodes = codes.map(code => code.rawValue || '').filter(Boolean).slice(0, 5);
      }
    } catch (_) {}
    return result;
  }

  async function preprocessImageDataUrl(dataUrl) {
    const image = await loadImage(dataUrl);
    const analysis = document.createElement('canvas');
    const scale = Math.min(1, 640 / Math.max(image.naturalWidth, image.naturalHeight));
    analysis.width = Math.max(1, Math.round(image.naturalWidth * scale));
    analysis.height = Math.max(1, Math.round(image.naturalHeight * scale));
    const actx = analysis.getContext('2d', { willReadFrequently: true });
    actx.drawImage(image, 0, 0, analysis.width, analysis.height);
    const pixels = actx.getImageData(0, 0, analysis.width, analysis.height);
    const bandH = Math.max(8, Math.round(analysis.height * .22));
    const bandW = Math.max(8, Math.round(analysis.width * .22));
    const orientation = estimateRotation({ width:analysis.width,height:analysis.height,
      topEdgeDensity:edgeDensity(pixels,0,0,analysis.width,bandH), bottomEdgeDensity:edgeDensity(pixels,0,analysis.height-bandH,analysis.width,bandH),
      leftEdgeDensity:edgeDensity(pixels,0,0,bandW,analysis.height), rightEdgeDensity:edgeDensity(pixels,analysis.width-bandW,0,bandW,analysis.height) });
    const applyRotation = orientation.confidence >= .72 ? orientation.rotationDegrees : 0;
    const rotated = document.createElement('canvas');
    const swap = applyRotation === 90 || applyRotation === 270;
    rotated.width = swap ? analysis.height : analysis.width; rotated.height = swap ? analysis.width : analysis.height;
    const rctx = rotated.getContext('2d');
    rctx.translate(rotated.width/2,rotated.height/2); rctx.rotate(applyRotation*Math.PI/180);
    rctx.drawImage(analysis,-analysis.width/2,-analysis.height/2);
    const rotatedPixels = rctx.getImageData(0,0,rotated.width,rotated.height);
    const boundary = detectBoundary(rotatedPixels);
    const x=boundary.x,y=boundary.y,w=boundary.width,h=boundary.height;
    const regions = [crop(rotated,'slab_label',x,y,w,h*.28),crop(rotated,'bottom_code',x,y+h*.67,w,h*.33),crop(rotated,'barcode',x+w*.32,y+h*.45,w*.68,h*.55)];
    const native = await detectNativeTextAndBarcodes(rotated);
    return { image:rotated.toDataURL('image/jpeg',.86),regions,ocrText:native.ocrText,barcodes:native.barcodes,
      preprocessing:{rotationDegrees:applyRotation,orientationConfidence:orientation.confidence,boundaryConfidence:boundary.confidence} };
  }

  return { estimateRotation, detectBoundary, preprocessImageDataUrl };
});
