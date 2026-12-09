// Small deterministic helpers shared by every module. Everything random in the map comes from
// these hashes, so the same catalog always draws the same world.
'use strict';
const MA = window.MA = window.MA || {};
MA.util = (() => {
  function hash(x, y, seed = 0) {
    let v = (Math.imul(x | 0, 374761393) ^ Math.imul(y | 0, 668265263) ^ Math.imul(seed | 0, 2246822519)) >>> 0;
    v = Math.imul(v ^ (v >>> 13), 1274126177) >>> 0;
    return (v ^ (v >>> 16)) >>> 0;
  }
  const unit = (x, y, seed) => hash(x, y, seed) / 4294967296;
  function strHash(s) {
    let v = 2166136261;
    for (let i = 0; i < s.length; i++) v = Math.imul(v ^ s.charCodeAt(i), 16777619) >>> 0;
    return v;
  }
  function rng(seed) {
    let a = seed >>> 0;
    return () => {
      a = (a + 0x6D2B79F5) >>> 0;
      let t = a;
      t = Math.imul(t ^ (t >>> 15), t | 1);
      t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
      return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
    };
  }
  const smooth = t => t * t * (3 - 2 * t);
  // Value noise on a lattice of `size` pixels, 0..1.
  function noise(x, y, size, seed) {
    const gx = x / size, gy = y / size, x0 = Math.floor(gx), y0 = Math.floor(gy);
    const fx = smooth(gx - x0), fy = smooth(gy - y0);
    const a = unit(x0, y0, seed), b = unit(x0 + 1, y0, seed), c = unit(x0, y0 + 1, seed), d = unit(x0 + 1, y0 + 1, seed);
    return a + (b - a) * fx + (c - a) * fy + (a - b - c + d) * fx * fy;
  }
  function fbm(x, y, size, seed, octaves = 3) {
    let sum = 0, amp = 1, norm = 0;
    for (let i = 0; i < octaves; i++) {
      sum += noise(x, y, size, seed + i * 101) * amp;
      norm += amp;
      amp *= 0.5;
      size /= 2;
    }
    return sum / norm;
  }
  // Precomputed lattice noise for a fixed extent: much faster than hashing every sample.
  function field(W, H, size, seed, octaves = 1) {
    const layers = [];
    let s = size, amp = 1, norm = 0;
    for (let o = 0; o < octaves; o++) {
      const cols = Math.ceil(W / s) + 2, rows = Math.ceil(H / s) + 2, v = new Float32Array(cols * rows);
      for (let y = 0; y < rows; y++) for (let x = 0; x < cols; x++) v[y * cols + x] = unit(x, y, seed + o * 101);
      layers.push({ s, cols, v, amp }); norm += amp; amp *= 0.5; s /= 2;
    }
    return (x, y) => {
      let sum = 0;
      for (const l of layers) {
        const gx = x / l.s, gy = y / l.s, x0 = gx | 0, y0 = gy | 0, fx = smooth(gx - x0), fy = smooth(gy - y0), i = y0 * l.cols + x0, v = l.v;
        const a = v[i], b = v[i + 1], c = v[i + l.cols], d = v[i + l.cols + 1];
        sum += (a + (b - a) * fx + (c - a) * fy + (a - b - c + d) * fx * fy) * l.amp;
      }
      return sum / norm;
    };
  }
  const clamp = (v, lo, hi) => Math.max(lo, Math.min(hi, v));
  const sum = xs => xs.reduce((s, x) => s + x, 0);
  const cmp = (a, b) => { for (let i = 0; i < a.length; i++) { if (a[i] < b[i]) return -1; if (a[i] > b[i]) return 1 } return 0 };
  function mix(a, b, t = 0.5) {
    const r = Math.round(((a >>> 16) & 255) * (1 - t) + ((b >>> 16) & 255) * t);
    const g = Math.round(((a >>> 8) & 255) * (1 - t) + ((b >>> 8) & 255) * t);
    const bl = Math.round((a & 255) * (1 - t) + (b & 255) * t);
    return ((r << 16) | (g << 8) | bl) >>> 0;
  }
  const css = c => '#' + (c >>> 0).toString(16).padStart(6, '0');
  // Binary heap keyed by [priority, tiebreak] so searches are deterministic.
  class Heap {
    constructor() { this.a = [] }
    get size() { return this.a.length }
    less(i, j) { const x = this.a[i], y = this.a[j]; return x[0] < y[0] || (x[0] === y[0] && x[1] < y[1]) }
    push(e) {
      const a = this.a; a.push(e); let k = a.length - 1;
      while (k > 0) { const up = (k - 1) >> 1; if (!this.less(k, up)) break;[a[k], a[up]] = [a[up], a[k]]; k = up }
    }
    pop() {
      const a = this.a, top = a[0], last = a.pop();
      if (a.length) {
        a[0] = last; let k = 0;
        for (;;) {
          const l = 2 * k + 1, r = l + 1; let m = k;
          if (l < a.length && this.less(l, m)) m = l;
          if (r < a.length && this.less(r, m)) m = r;
          if (m === k) break;[a[k], a[m]] = [a[m], a[k]]; k = m;
        }
      }
      return top;
    }
  }
  return { hash, unit, strHash, rng, noise, fbm, field, clamp, sum, cmp, mix, css, Heap };
})();
