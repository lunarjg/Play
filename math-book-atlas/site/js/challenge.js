// Each named bank contains five original questions. The first choice is the key in the source only.
'use strict';
MA.challenge = (() => {
  const banks = new Map();
  const chapters = new Map();

  function register(topic, rows) {
    const questions = rows.trim().split('\n').map(line => {
      const parts = line.split('|').map(s => s.trim());
      if (parts.length !== 5 || parts.some(s => !s)) throw Error('Incomplete question: ' + topic);
      const [prompt, answer, second, third, why] = parts;
      const choices = [answer, second, third];
      if (new Set(choices).size !== choices.length) throw Error('Duplicate choice: ' + prompt);
      return { prompt, choices, answer, why };
    });
    if (banks.has(topic) || questions.length !== 5 || new Set(questions.map(q => q.prompt)).size !== 5) {
      throw Error('Invalid question bank: ' + topic);
    }
    banks.set(topic, questions);
  }

  function assign(book, first, topics) {
    for (const [i, topic] of topics.trim().split(/\s+/).entries()) {
      if (topic === '-') continue;
      const key = book + '/' + (first + i);
      if (chapters.has(key) || !banks.has(topic)) throw Error('Invalid chapter bank: ' + key + ' ' + topic);
      chapters.set(key, banks.get(topic));
    }
  }
  const bank = (id, n) => chapters.get(id + '/' + n);
  function shuffled(list) {
    const result = list.slice();
    for (let i = result.length - 1; i > 0; i--) {
      const j = Math.floor(Math.random() * (i + 1));
      [result[i], result[j]] = [result[j], result[i]];
    }
    return result;
  }
  function draw(id, n) {
    const pool = bank(id, n);
    if (!pool) return [];
    return shuffled(pool).slice(0, Math.random() < 0.5 ? 2 : 3)
      .map(q => ({ ...q, choices: shuffled(q.choices) }));
  }
  return { register, assign, bank, draw };
})();
