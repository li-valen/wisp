// What the pages with boards share: chance that is the same each time, and how it went, for whoever looks from outside.
const ask = new URLSearchParams(location.search), num = (name, usual) => Number(ask.get(name) ?? usual);
let seed = num("seed", 1);
const chance = n => { seed = (seed * 48271 + 11) % 2147483647; return seed % n; };
window.R = { won: false, over: false, wrong: 0, moves: 0, first: null, last: null };
const moved = () => { const at = Math.round(performance.now()); R.moves++; R.first ??= at; R.last = at; };
const el = (tag, className, parent, text) => { const e = document.createElement(tag); e.className = className; if (text !== undefined) e.textContent = text; parent?.append(e); return e; };
document.head.insertAdjacentHTML("beforeend", `<style>
  body { margin: 0; font: 16px -apple-system, sans-serif; background: ${ask.get("dark") ? "#2b2d33" : "#f4f2ec"}; color: ${ask.get("dark") ? "#eee" : "#222"} }
  header { height: 78px } main { padding: 20px 60px; position: relative } h1 { font-size: 24px; margin: 0 0 14px } .note { margin-top: 14px }
</style>`);
