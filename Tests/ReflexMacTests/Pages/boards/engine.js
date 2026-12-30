// A made-up engine for the trials: it speaks UCI as Stockfish does and plays a little chess. node engine.js
const fs = require("fs"), rules = new Function(fs.readFileSync(__dirname + "/chess-rules.js", "utf8") + ";return { legal, play, inCheck, worth, white, jumps }")();
const { legal, play, inCheck, worth, white } = rules, say = t => process.stdout.write(t + "\n");
const board = fen => { const [rows, turn, castle, ep] = fen.split(" "); return { b: rows.split("/").map(r => [...r.replace(/\d/g, d => ".".repeat(d))]), w: turn == "w", castle: castle || "-", ep: ep && ep != "-" ? [8 - ep[1], "abcdefgh".indexOf(ep[0])] : null } };
const name = m => "abcdefgh"[m[1]] + (8 - m[0]) + "abcdefgh"[m[3]] + (8 - m[2]) + (m[4] || "").toLowerCase();
const value = s => { let sum = 0; s.b.forEach((r, y) => r.forEach((p, x) => { if (p == ".") return; const w = white(p), near = 3.5 - Math.max(Math.abs(y - 3.5), Math.abs(x - 3.5)), k = p.toLowerCase();
  sum += (w == s.w ? 1 : -1) * (worth[k] * 100 + (k == "k" ? -near * 6 : near * 6) + (k == "p" ? (w ? 6 - y : y - 1) * 7 : 0)) })); return sum };
let end = 0;
const search = (s, depth, low, high) => { const all = legal(s); if (!all.length) return { v: inCheck(s.b, s.w) ? -30000 - depth : 0, line: [] }; if (depth <= 0) return { v: value(s), line: [] };
  let best = null; for (const m of all.sort((x, y) => worth[s.b[y[2]][y[3]].toLowerCase()] - worth[s.b[x[2]][x[3]].toLowerCase()])) { if (Date.now() > end && best) break; const r = search(play(s, m), depth - 1, -high, -low), v = -r.v; if (!best || v > best.v) best = { v, line: [name(m), ...r.line] }; if (v > low) low = v; if (low >= high) break } return best };
let state = null, lines = 1, level = 20;
const go = words => { const time = Number(words[words.indexOf("movetime") + 1] || 300), only = words.includes("searchmoves") ? words.at(-1) : null; end = Date.now() + time * .8; let roots = legal(state).filter(m => !only || name(m) == only).map(m => ({ m, v: 0, line: [name(m)] }));
  for (let depth = 1; depth < 5 && Date.now() < end - time * .5; depth++) { const next = []; for (const r of roots) { if (Date.now() > end && depth > 1) break; const f = search(play(state, r.m), depth - 1, -1e6, 1e6); next.push({ m: r.m, v: -f.v, line: [name(r.m), ...f.line] }) } if (next.length == roots.length) roots = next; roots.sort((x, y) => y.v - x.v) }
  roots.slice(0, lines).forEach((r, i) => say(`info depth 3 multipv ${i + 1} score ${Math.abs(r.v) > 29000 ? "mate " + Math.sign(r.v) * Math.ceil(r.line.length / 2) : "cp " + Math.round(r.v)} pv ${r.line.join(" ")}`)); say("bestmove " + (roots.length ? name(roots[0].m) : "(none)")) };
let rest = ""; process.stdin.on("data", d => { rest += d; const all = rest.split("\n"); rest = all.pop(); for (const l of all) { const w = l.trim().split(/\s+/);
  if (w[0] == "uci") { say("id name Made up"); say("option name Skill Level type spin default 20 min 0 max 20"); say("option name MultiPV type spin default 1 min 1 max 5"); say("uciok") } else if (w[0] == "isready") say("readyok");
  else if (w[0] == "setoption" && w[2] == "MultiPV") lines = Number(w[4]); else if (w[0] == "position") state = board(w.slice(2).join(" ")); else if (w[0] == "go") go(w); else if (w[0] == "quit") process.exit() } }); process.stdin.on("end", () => process.exit());
