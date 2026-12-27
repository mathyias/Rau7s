// The tags in a text. The same rule as in Tags.swift: see the note at the counters in index.js.
const MARK = /[\u2063\u2077]/;
function tagsIn(text) {
  const found = [];
  for (const part of String(text ?? '').split(MARK).slice(1)) {
    const word = (part.match(/^[\p{L}\p{N}_]+/u) ?? [''])[0].toLowerCase();
    if (word && [...word].length <= 30 && !found.includes(word)) found.push(word);
  }
  return found;
}

module.exports = { tagsIn };
