'use strict';
const assert = require('node:assert/strict');

// Call after fitting the whole map. Observe a single real draw on the phone canvas so collisions
// that cause the renderer to omit a title are caught along with partially off-screen text.
module.exports = async function checkWorldLabels(page) {
  const result = await page.evaluate(async () => {
    const { world, view } = MA.app;
    const names = world.conts.map(c => c.ko);
    const canvas = document.querySelector('#map');
    const ctx = canvas.getContext('2d'), drawText = ctx.fillText;
    const shown = new Set(), clipped = new Set();
    try {
      ctx.fillText = function(text, x, y, ...args) {
        if (names.includes(text)) {
          shown.add(text);
          const m = this.measureText(text);
          if (x - m.actualBoundingBoxLeft < 0 || x + m.actualBoundingBoxRight > canvas.width ||
              y - m.actualBoundingBoxAscent < 0 || y + m.actualBoundingBoxDescent > canvas.height) clipped.add(text);
        }
        return drawText.call(this, text, x, y, ...args);
      };
      view.redraw();
      await new Promise(done => requestAnimationFrame(() => requestAnimationFrame(done)));
    } finally {
      delete ctx.fillText;
    }
    return { expected: names, drawn: [...shown], clipped: [...clipped] };
  });
  assert.deepEqual(result.drawn.sort(), result.expected.sort(), 'Every continent title is drawn at phone fit');
  assert.deepEqual(result.clipped, [], 'Every continent title fits inside the phone canvas');
};
