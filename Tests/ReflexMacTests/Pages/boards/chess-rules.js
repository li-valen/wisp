// The rules of chess for the page itself. Nothing of it goes into Wisp.
const at = (r, c) => r >= 0 && c >= 0 && r < 8 && c < 8, white = p => p != "." && p == p.toUpperCase();
const jumps = { N: [[1, 2], [2, 1], [-1, 2], [-2, 1], [1, -2], [2, -1], [-1, -2], [-2, -1]], K: [[0, 1], [1, 0], [0, -1], [-1, 0], [1, 1], [1, -1], [-1, 1], [-1, -1]] };
const rays = { B: jumps.K.slice(4), R: jumps.K.slice(0, 4), Q: jumps.K };
const start = () => ({ b: ["rnbqkbnr", "pppppppp", "........", "........", "........", "........", "PPPPPPPP", "RNBQKBNR"].map(r => [...r]), w: true, castle: "KQkq", ep: null });
const attacked = (b, r, c, byWhite) => { const own = p => p != "." && white(p) == byWhite, up = byWhite ? 1 : -1;
  for (const x of [c - 1, c + 1]) if (at(r + up, x) && own(b[r + up][x]) && b[r + up][x].toUpperCase() == "P") return true;
  for (const k of ["N", "K"]) for (const [y, x] of jumps[k]) if (at(r + y, c + x) && own(b[r + y][c + x]) && b[r + y][c + x].toUpperCase() == k) return true;
  for (const [y, x] of jumps.K) for (let i = 1; at(r + y * i, c + x * i); i++) { const p = b[r + y * i][c + x * i]; if (p == ".") continue; if (own(p) && (p.toUpperCase() == "Q" || p.toUpperCase() == (x && y ? "B" : "R"))) return true; break }
  return false };
const play = (s, m) => { const b = s.b.map(r => [...r]), [r, c, y, x, to] = m, p = b[r][c]; if (p.toUpperCase() == "P" && x != c && b[y][x] == ".") b[r][x] = "."; b[y][x] = to || p; b[r][c] = ".";
  if (p.toUpperCase() == "K" && Math.abs(x - c) == 2) { const from = x > c ? 7 : 0; b[r][(x + c) / 2] = b[r][from]; b[r][from] = "." }
  let castle = s.castle; for (const [k, y0, x0] of [["K", 7, 7], ["Q", 7, 0], ["k", 0, 7], ["q", 0, 0]]) if (r == y0 && c == x0 || y == y0 && x == x0 || p == (k == k.toUpperCase() ? "K" : "k")) castle = castle.replace(k, "");
  return { b, w: !s.w, castle, ep: p.toUpperCase() == "P" && Math.abs(y - r) == 2 ? [(y + r) / 2, c] : null } };
const inCheck = (b, w) => { for (let r = 0; r < 8; r++) for (let c = 0; c < 8; c++) if (b[r][c] == (w ? "K" : "k")) return attacked(b, r, c, !w); return true };
const legal = s => { const all = [], { b, w } = s, mine = p => p != "." && white(p) == w;
  for (let r = 0; r < 8; r++) for (let c = 0; c < 8; c++) { const p = b[r][c], k = p.toUpperCase(); if (!mine(p)) continue; const to = (y, x) => at(y, x) && !mine(b[y][x]) && all.push([r, c, y, x]);
    if (k == "P") { const d = w ? -1 : 1, last = w ? 0 : 7, go = (y, x) => { if (y == last) for (const q of "QRBN") all.push([r, c, y, x, w ? q : q.toLowerCase()]); else all.push([r, c, y, x]) };
      if (b[r + d][c] == ".") { go(r + d, c); if (r == (w ? 6 : 1) && b[r + 2 * d][c] == ".") all.push([r, c, r + 2 * d, c]) }
      for (const x of [c - 1, c + 1]) if (at(r + d, x) && (b[r + d][x] != "." && !mine(b[r + d][x]) || s.ep && s.ep[0] == r + d && s.ep[1] == x)) go(r + d, x) }
    else if (jumps[k] && !rays[k]) { jumps[k].forEach(([y, x]) => to(r + y, c + x));
      if (k == "K" && !attacked(b, r, c, !w)) for (const [side, d, free] of [["K", 1, [5, 6]], ["Q", -1, [3, 2, 1]]]) if (s.castle.includes(w ? side : side.toLowerCase()) && free.every(x => b[r][x] == ".") && !attacked(b, r, c + d, !w)) all.push([r, c, r, c + 2 * d]) }
    else for (const [y, x] of rays[k]) for (let i = 1; at(r + y * i, c + x * i); i++) { to(r + y * i, c + x * i); if (b[r + y * i][c + x * i] != ".") break } }
  return all.filter(m => !inCheck(play(s, m).b, w)) };
const worth = { p: 1, n: 3, b: 3, r: 5, q: 9, k: 0, ".": 0 };
