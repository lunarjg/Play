// Which pages changed between two versions of a note: each page is drawn very small and turned
// into a short fingerprint, kept per note on the phone. When a newer version is opened, pages
// whose fingerprint differs from the version read before are the ones that changed.

const WIDTH = 128; // px across the page for the fingerprint: small edits still show
// A different drawing method (or browser engine, which updates by itself) gives different prints:
// prints are compared only with ones made the same way.
export const FP_TAG = 'v1/' + ((typeof navigator !== 'undefined' && (navigator.userAgent.match(/Chrome\/(\d+)/) || [])[1]) || '');

/**
 * Fingerprint of one page (a number), or null when it can't be drawn. `keep`: the page is on
 * screen, so PDF.js keeps its parsed drawing; otherwise it is let go afterwards (memory).
 */
export async function fingerprint(doc, i, keep = false) {
  let page;
  try {
    page = await doc.getPage(i + 1);
  } catch {
    return null;
  }
  const base = page.getViewport({ scale: 1 });
  // 128 px across, or less for a very tall page so all of it fits in 512 px.
  const vp = page.getViewport({ scale: Math.min(WIDTH / base.width, (4 * WIDTH) / base.height) });
  const canvas = document.createElement('canvas');
  canvas.width = Math.max(1, Math.round(vp.width));
  canvas.height = Math.max(1, Math.round(vp.height));
  try {
    const ctx = canvas.getContext('2d', { alpha: false, willReadFrequently: true });
    ctx.fillStyle = '#fff';
    ctx.fillRect(0, 0, canvas.width, canvas.height);
    await page.render({ canvasContext: ctx, viewport: vp }).promise;
    const px = ctx.getImageData(0, 0, canvas.width, canvas.height).data;
    let h = 0x811c9dc5;
    for (let k = 0; k < px.length; k += 4) {
      // Brightness in 8 steps: the same drawing gives the same print; ink makes a difference.
      const v = ((px[k] * 3 + px[k + 1] * 6 + px[k + 2]) / 10) >> 5; // 0..7
      h = Math.imul(h ^ v, 0x01000193);
    }
    return h >>> 0;
  } catch {
    return null;
  } finally {
    canvas.width = canvas.height = 0;
    if (!keep) try { page.cleanup(); } catch { /* still drawing elsewhere: it frees itself later */ }
  }
}

/** Pages (1-based) whose prints differ; pages only in the newer version don't count here. */
export function changedPages(before, after) {
  const out = [];
  for (let i = 0; i < Math.min(before.length, after.length); i++) {
    if (before[i] != null && after[i] != null && before[i] !== after[i]) out.push(i + 1);
  }
  return out;
}
