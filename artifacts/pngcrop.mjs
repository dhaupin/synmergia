// Minimal PNG crop + nearest-neighbour upscale (no deps beyond node:zlib).
// usage: node artifacts/pngcrop.mjs in.png out.png x y w h scale
import fs from 'node:fs';
import zlib from 'node:zlib';

const [inp, outp, X, Y, W, H, S] = process.argv.slice(2);
const x0 = +X, y0 = +Y, w = +W, h = +H, s = +(S || 1);

const buf = fs.readFileSync(inp);
let p = 8, width = 0, height = 0, bitDepth = 0, colorType = 0;
const idat = [];
while (p < buf.length) {
  const len = buf.readUInt32BE(p);
  const type = buf.toString('ascii', p + 4, p + 8);
  const data = buf.subarray(p + 8, p + 8 + len);
  if (type === 'IHDR') {
    width = data.readUInt32BE(0);
    height = data.readUInt32BE(4);
    bitDepth = data[8];
    colorType = data[9];
  } else if (type === 'IDAT') idat.push(data);
  else if (type === 'IEND') break;
  p += 12 + len;
}
if (bitDepth !== 8) throw new Error('only 8-bit PNGs');
const channels = { 0: 1, 2: 3, 4: 2, 6: 4 }[colorType];
if (!channels) throw new Error('unsupported color type ' + colorType);
const raw = zlib.inflateSync(Buffer.concat(idat));
const stride = width * channels;
const out = Buffer.alloc(stride * height);
const paeth = (a, b, c) => {
  const pp = a + b - c, pa = Math.abs(pp - a), pb = Math.abs(pp - b), pc = Math.abs(pp - c);
  return pa <= pb && pa <= pc ? a : pb <= pc ? b : c;
};
for (let y = 0; y < height; y++) {
  const filter = raw[y * (stride + 1)];
  const line = raw.subarray(y * (stride + 1) + 1, (y + 1) * (stride + 1));
  for (let i = 0; i < stride; i++) {
    const a = i >= channels ? out[y * stride + i - channels] : 0;
    const b = y > 0 ? out[(y - 1) * stride + i] : 0;
    const c = i >= channels && y > 0 ? out[(y - 1) * stride + i - channels] : 0;
    let v = line[i];
    if (filter === 1) v += a;
    else if (filter === 2) v += b;
    else if (filter === 3) v += (a + b) >> 1;
    else if (filter === 4) v += paeth(a, b, c);
    out[y * stride + i] = v & 0xff;
  }
}

const cw = Math.min(w, width - x0), ch = Math.min(h, height - y0);
const ow = cw * s, oh = ch * s;
const px = Buffer.alloc(ow * oh * channels);
for (let y = 0; y < oh; y++) {
  const sy = y0 + Math.floor(y / s);
  for (let x = 0; x < ow; x++) {
    const sx = x0 + Math.floor(x / s);
    for (let c = 0; c < channels; c++) {
      px[(y * ow + x) * channels + c] = out[(sy * stride) + sx * channels + c];
    }
  }
}

const rawOut = Buffer.alloc((ow * channels + 1) * oh);
for (let y = 0; y < oh; y++) {
  rawOut[y * (ow * channels + 1)] = 0;
  px.copy(rawOut, y * (ow * channels + 1) + 1, y * ow * channels, (y + 1) * ow * channels);
}
const table = (() => {
  const t = new Int32Array(256);
  for (let n = 0; n < 256; n++) {
    let c = n;
    for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
    t[n] = c;
  }
  return t;
})();
const crc32 = (b) => {
  let c = -1;
  for (let i = 0; i < b.length; i++) c = table[(c ^ b[i]) & 0xff] ^ (c >>> 8);
  return (c ^ -1) >>> 0;
};
const chunk = (type, data) => {
  const len = Buffer.alloc(4); len.writeUInt32BE(data.length);
  const body = Buffer.concat([Buffer.from(type, 'ascii'), data]);
  const crc = Buffer.alloc(4); crc.writeUInt32BE(crc32(body));
  return Buffer.concat([len, body, crc]);
};
const ihdr = Buffer.alloc(13);
ihdr.writeUInt32BE(ow, 0); ihdr.writeUInt32BE(oh, 4);
ihdr[8] = 8; ihdr[9] = colorType;
fs.writeFileSync(outp, Buffer.concat([
  Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
  chunk('IHDR', ihdr),
  chunk('IDAT', zlib.deflateSync(rawOut)),
  chunk('IEND', Buffer.alloc(0)),
]));
console.log(outp, ow + 'x' + oh, 'from', inp, width + 'x' + height);
