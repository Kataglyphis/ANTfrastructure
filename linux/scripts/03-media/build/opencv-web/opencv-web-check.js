#!/usr/bin/env node
// opencv-web-check.js DIR: loads DIR/opencv.js and proves that image work and the dnn module compute. See docs/web-ai-runtimes.md § OpenCV.js
'use strict';
const path = require('path');

// A 1x1 convolution whose output is r + 2g + 3b, as ONNX.
const MODEL = 'CAgSADqCAQomCgF4CgF3EgF5IgRDb252KhUKDGtlcm5lbF9zaGFwZUABQAGgAQcSAWcqGwgBCAMIAQgBEAFCAXdKDAAAgD8AAABAAABAQFobCgF4EhYKFAgBEhAK'
  + 'AggBCgIIAwoCCAQKAggEYhsKAXkSFgoUCAESEAoCCAEKAggBCgIIBAoCCARCBAoAEA0=';
const SIDE = 4;

function checkImage(cv) {
  const rgba = new cv.Mat(SIDE, SIDE, cv.CV_8UC4, new cv.Scalar(255, 0, 0, 255));
  const gray = new cv.Mat();
  cv.cvtColor(rgba, gray, cv.COLOR_RGBA2GRAY);
  // Red alone weighs 0.299 of 255.
  if (gray.data[0] !== 76) throw new Error(`cvtColor made ${gray.data[0]} of pure red, not 76`);
}

function checkDnn(cv) {
  cv.FS_createDataFile('/', 'check.onnx', new Uint8Array(Buffer.from(MODEL, 'base64')), true, false, false);
  const net = cv.readNetFromONNX('/check.onnx');
  const image = new cv.Mat(SIDE, SIDE, cv.CV_8UC3);
  for (let i = 0; i < image.data.length; i++) image.data[i] = i;
  net.setInput(cv.blobFromImage(image, 1, new cv.Size(SIDE, SIDE), new cv.Scalar(0, 0, 0), false, false));
  const got = Array.from(net.forward().data32F);
  const want = Array.from({ length: SIDE * SIDE }, (_, i) => 3 * i + 2 * (3 * i + 1) + 3 * (3 * i + 2));
  if (got.length !== want.length || got.some((v, i) => Math.abs(v - want[i]) > 1e-3)) throw new Error(`dnn answered ${got}, not ${want}`);
}

async function main(dir) {
  const loaded = require(path.resolve(dir, 'opencv.js'));
  const cv = await (typeof loaded === 'function' ? loaded() : loaded);
  checkImage(cv);
  checkDnn(cv);
  process.stdout.write(`opencv-web-check: ${dir}: image work and dnn compute\n`);
}

main(process.argv[2]).then(() => process.exit(0), (error) => {
  process.stderr.write(`opencv-web-check: ${process.argv[2]}: ${typeof error === 'number' ? `C++ exception ${error}` : error.message}\n`);
  process.exit(1);
});
