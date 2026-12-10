// Check every tutorial chapter against its shipped offline bank.
'use strict';
const assert = require('node:assert/strict');
global.MA = {};
require('../js/challenge.js');
const cat = require('../../catalog.json');
const catalogStages = new Map(cat.books.map(b => [b.id, new Set(b.stages.map(s => s.n))]));
const assign = MA.challenge.assign;
MA.challenge.assign = (book, first, topics) => {
  for (const [i, topic] of topics.trim().split(/\s+/).entries()) {
    if (topic !== '-') assert.ok(catalogStages.get(book)?.has(first + i), 'Unknown chapter ' + book + '/' + (first + i));
  }
  assign(book, first, topics);
};
for (const name of ['calculus', 'discrete', 'vanlint', 'equations', 'probability', 'proofs']) require('../questions/' + name + '.js');
const tutorial = new Set(cat.categories.filter(field => field.tutorial).map(field => field.key));
let covered = 0, tutorialStages = 0, tutorialBooks = 0, playableBooks = 0;
const prompts = new Set();
for (const b of cat.books) {
  const required = b.categories.some(key => tutorial.has(key));
  if (required) tutorialBooks++;
  if (b.stages.some(s => MA.challenge.bank(b.id, s.n))) playableBooks++;
  for (const s of b.stages) {
    const bank = MA.challenge.bank(b.id, s.n);
    if (required) {
      tutorialStages++;
      assert.ok(bank, 'Missing tutorial chapter ' + b.id + '/' + s.n);
    }
    if (b.categories[0] === 'combinatorics') assert.ok(bank, 'Missing island chapter ' + b.id + '/' + s.n);
    if (!bank) continue;
    covered++;
    assert.equal(bank.length, 5);
    bank.forEach(q => prompts.add(q.prompt));
    const round = MA.challenge.draw(b.id, s.n);
    assert.ok([2, 3].includes(round.length));
    assert.equal(new Set(round.map(q => q.prompt)).size, round.length);
    for (const q of round) {
      assert.ok(bank.some(source => source.prompt === q.prompt));
      assert.equal(q.choices.filter(option => option === q.answer).length, 1);
    }
  }
}
assert.equal(MA.challenge.draw('unknown', -1).length, 0);
console.log({ tutorialBooks, tutorialStages, playableBooks, covered, distinctPrompts: prompts.size });
