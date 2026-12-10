// Run with node site/tests/world.test.cjs. Uses a synthetic weighting fixture and the shipped book catalog.
'use strict';
const assert = require('node:assert/strict');
global.window = global;
for (const script of ['util', 'game', 'world']) require('../js/' + script + '.js');

function fixture(era, chapterCount) {
  const ids = ['gateway', 'companion', 'deep-course', 'first', 'second', 'third'];
  const books = ids.map(id => ({
    id, categories: ['logic'],
    stages: Array.from({ length: id === 'deep-course' ? chapterCount : 3 }, (_, i) => ({ n: i + 1, xp: 25 }))
  }));
  return MA.game.prepare({
    books,
    categories: [{ key: 'logic', era }],
    eras: ['ancient', 'early-modern', 'c19', 'belle-epoque', 'mid-c20'].map(key => ({ key })),
    roads: ['first', 'second', 'third'].map(to => ({ from: 'gateway', to, kind: 'prereq' }))
  });
}

// Measure the rendered land mask, including any coastline beyond the layout's nominal bounds.
function land(world) {
  let area = 0, left = world.W, right = -1, top = world.H, bottom = -1;
  for (let y = 0; y < world.H; y++) {
    for (let x = 0; x < world.W; x++) {
      if (!world.prov[y * world.W + x]) continue;
      area++;
      left = Math.min(left, x); right = Math.max(right, x);
      top = Math.min(top, y); bottom = Math.max(bottom, y);
    }
  }
  return { area, fill: area / ((right - left + 1) * (bottom - top + 1)) };
}

const young = MA.world.generate(fixture('mid-c20', 3));
const old = MA.world.generate(fixture('ancient', 3));
const large = MA.world.generate(fixture('mid-c20', 30));
const baseline = land(young);
assert(land(old).area > baseline.area, 'An older continent has more land with the same books and roads');
assert(land(large).area > baseline.area, 'Adding chapters expands the actual land in the same field');
assert(baseline.fill < 0.8, 'The synthetic single-field continent leaves substantial sea in its bounding box');
assert(large.books.get('deep-course').radius > large.books.get('companion').radius, 'A longer course occupies more ground');
assert(large.books.get('gateway').radius > large.books.get('companion').radius, 'A prerequisite for three books gets more ground at equal workload');

for (const site of large.books.values()) {
  const { book, province } = MA.world.hit(large, site.x, site.y);
  assert.equal(book, site.id, 'The settlement remains selectable');
  assert.equal(province, site.province, 'Settlement belongs to its own land');
  assert(!large.isWater(large.cls[site.y * large.W + site.x]), 'Settlement is on dry land');
}
const sites = [...large.books.values()];
for (const [i, a] of sites.entries()) {
  for (const b of sites.slice(i + 1)) {
    // Site centres use whole pixels; rounding may shift each centre by half a pixel on each axis.
    assert(Math.hypot(a.x - b.x, a.y - b.y) + Math.SQRT2 >= a.radius + b.radius,
      'Book footprints reserve disjoint ground for their settlements');
  }
}
assert.equal(large.roads.length, 3);
for (const road of large.roads) {
  const start = large.books.get(road.from), end = large.books.get(road.to);
  assert.deepEqual(road.pts[0], [start.x, start.y]);
  assert.deepEqual(road.pts.at(-1), [end.x, end.y]);
}
const repeat = MA.world.generate(fixture('mid-c20', 3));
assert.deepEqual(repeat.prov, young.prov, 'Regenerating the map preserves coastlines and field ownership');
console.log('PASS continent outlines, era and workload, book importance, map hits, roads and repeatability');

// The catalog can gain settlements. Every primary combinatorics book, including the original
// eight, belongs on the independent island while introductory discrete math stays on Tutorial.
const catalog = MA.game.prepare(require('../../catalog.json'));
const world = MA.world.generate(catalog);
const island = world.conts.find(c => c.key === 'combinatorics');
assert(island);
assert.deepEqual(island.provinces.map(p => p.key), ['combinatorics']);
assert(world.conts.find(c => c.key === 'tutorial').provinces.some(p => p.key === 'discrete'));
const province = island.provinces[0];
const books = catalog.books.filter(b => b.primary === 'combinatorics').map(b => b.id);
assert.deepEqual([...province.books].sort(), [...books].sort());
for (const id of ['alon-spencer', 'bollobas-mgt', 'bondy-murty', 'diestel-graph', 'flajolet-sedgewick',
  'stanley-ec1', 'vanlint-wilson', 'west-graph']) assert(books.includes(id), id + ' is on the island');
for (const id of books) {
  const settlement = world.books.get(id);
  assert.deepEqual(MA.world.hit(world, settlement.x, settlement.y), { book: id, province: province.key });
}

// Flood through the whole landmass from a settlement: every other island settlement must be
// reachable, and no land belonging to Foundations or another continent may touch it.
const owner = world.provinces.indexOf(province) + 1;
const visited = new Uint8Array(world.prov.length);
const first = world.books.get(books[0]);
const start = first.y * world.W + first.x, stack = [start];
visited[start] = 1;
while (stack.length) {
  const pixel = stack.pop();
  assert.equal(world.prov[pixel], owner, 'A sea separates the island from all other provinces');
  for (const next of [pixel - 1, pixel + 1, pixel - world.W, pixel + world.W]) {
    if (world.prov[next] && !visited[next]) {
      visited[next] = 1;
      stack.push(next);
    }
  }
}
for (const id of books) {
  const { x, y } = world.books.get(id);
  assert(visited[y * world.W + x], id + ' is on the connected mainland of Combinatorics Island');
}
console.log('PASS Combinatorics Island settlements, separation, connectivity and Tutorial Island membership');
