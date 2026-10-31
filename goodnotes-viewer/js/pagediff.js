// Which pages changed between two versions of a note: each page is drawn very small and turned
// into a short fingerprint, kept per note on the phone. When a newer version is opened, pages
// whose fingerprint differs from the version read before are the ones that changed.

const WIDTH = 128; // px across the page for the fingerprint: small edits still show
export const FP_TAG = 'v1'; // a different drawing method gives different prints: don't compare

/** Fingerprint of one page (a number), or null when it can't be drawn. */
export async function fingerprint(doc, i) {
  let page;
  try {
    page = await doc.getPage(i + 1);
  } catch {
    return null;
  }
  const base = page.getViewport({ scale: 1 });
  const vp = page.getViewport({ scale: WIDTH / base.width });
  const canvas = document.createElement('canvas');
  canvas.width = Math.max(1, Math.round(vp.width));
  canvas.height = Math.max(1, Math.min(4 * WIDTH, Math.round(vp.height)));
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
