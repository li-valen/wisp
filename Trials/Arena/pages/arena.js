// What all pages share: the line at the top, the clock, chance that can be repeated (?seed=7), and a log that a runner reads.
const query = new URLSearchParams(location.search), $ = (s, from = document) => from.querySelector(s);
const wall = () => performance.timeOrigin + performance.now();
const R = window.R = { game: document.title, done: false, log: [] };
const note = (what, more = {}) => { R.log.push({ at: wall(), what, ...more }); };
const rest = ms => new Promise(go => setTimeout(go, ms));

let seed = +(query.get('seed') || 0) || (Math.random() * 2 ** 31) | 0;
R.seed = seed;
function chance() { seed = (seed + 0x6D2B79F5) | 0; let t = Math.imul(seed ^ (seed >>> 15), 1 | seed); t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t; return ((t ^ (t >>> 14)) >>> 0) / 2 ** 32; }
const pick = n => Math.floor(chance() * n);
function shuffled(list) { const a = [...list]; for (let i = a.length - 1; i > 0; i--) { const j = pick(i + 1); [a[i], a[j]] = [a[j], a[i]]; } return a; }
const middle = list => [...list].sort((a, b) => a - b)[list.length >> 1] ?? 0;

const EMBER = '<svg viewBox="-1.5 -1.5 27 34"><path d="M10.1 2.2Q12-1.2 14.2 1.9C16.8 7.4 24 12.4 24 19.5C24 26 18.7 31 12 31C5.300 31 0 26 0 19.500C0 11.800 9.600 10.500 10.100 2.200Z" fill="#FF6B4A" stroke="#2A1A2E" stroke-width="1.9" stroke-linejoin="round"/><path d="M11 16.200Q12 14.600 13 16.200C14 18.600 17 20 17 23.200C17 26 14.800 27.800 12 27.800C9.200 27.800 7 26 7 23.200C7 19.900 10.800 19.800 11 16.200Z" fill="#FFF4E8"/></svg>';

function frame() {
  const top = document.createElement('header'); top.id = 'top';
  top.innerHTML = `<a href="index.html${query.has('framed') ? '?framed' : ''}">${EMBER}<span>${document.title}</span></a><div class="now"></div>`;
  document.body.prepend(top);
  if (!query.has('framed')) return;
  document.body.classList.add('framed');
  const bar = document.createElement('div'); bar.id = 'browser';
  bar.innerHTML = `<div class="menu"><b>Browser</b><span>File</span><span>Edit</span><span>View</span><span>History</span><span>Window</span><span>Help</span><span>Mon 28 Dec 14:20</span></div>
    <div class="tools"><div class="tab"><i></i><i></i><i></i><span>${document.title}</span></div><div class="way">&#8592;&ensp;&#8594;&ensp;&#8635;<span>quickfire.example/${location.pathname.split('/').pop().replace('.html', '')}</span></div></div>`;
  document.body.prepend(bar);
}
/** The small numbers at the upper right: readout({Level: 3}). */
function readout(values) { $('#top .now').innerHTML = Object.entries(values).map(([k, v]) => `<span>${k}<b>${v}</b></span>`).join(''); }
function bars(times) {
  const most = Math.max(...times), best = Math.min(...times);
  return `<div class="times">${times.map(t => `<i${t === best ? ' class="best"' : ''} style="height:${Math.max(4, 84 * t / most)}px"></i>`).join('')}</div>`;
}
function finish(score, html) { Object.assign(R, { done: true, score, ended: wall() }); note('end'); $('#field').innerHTML = `<div class="middle">${html}</div>`; }
const again = '<button class="press quiet" onclick="location.reload()">Once more</button>';
document.addEventListener('DOMContentLoaded', frame);
