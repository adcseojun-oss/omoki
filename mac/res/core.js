// 오목이 맥용 공통 로직 (JavaScriptCore 에서 실행)
// native 객체는 Swift 가 넣어 줌
'use strict';
var N = native;
var WK = ['일', '월', '화', '수', '목', '금', '토'];
var WI = { '일': 0, '월': 1, '화': 2, '수': 3, '목': 4, '금': 5, '토': 6 };

// ---------------- 공통 도우미 ----------------
function now() { return new Date(); }
function dOnly(d) { return new Date(d.getFullYear(), d.getMonth(), d.getDate()); }
function addDays(d, n) { var x = new Date(d.getTime()); x.setDate(x.getDate() + n); return x; }
function addMin(d, n) { return new Date(d.getTime() + n * 60000); }
function atTime(d, h, m) { return new Date(d.getFullYear(), d.getMonth(), d.getDate(), h, m, 0); }
function pad(n) { return (n < 10 ? '0' : '') + n; }
function hm(d) { return pad(d.getHours()) + ':' + pad(d.getMinutes()); }
function ymd(d) { return d.getFullYear() + '-' + pad(d.getMonth() + 1) + '-' + pad(d.getDate()); }
function dim(y, m0) { return new Date(y, m0 + 1, 0).getDate(); }
function dayDiff(a, b) { return Math.round((dOnly(a).getTime() - dOnly(b).getTime()) / 86400000); }
function sameDay(a, b) { return a && b && dayDiff(a, b) === 0; }
function toDate(s) { if (!s) return null; var d = new Date(s); return isNaN(d.getTime()) ? null : d; }
function isoLocal(d) {
  var o = -d.getTimezoneOffset(), sg = o >= 0 ? '+' : '-'; o = Math.abs(o);
  return ymd(d) + 'T' + hm(d) + ':' + pad(d.getSeconds()) + sg + pad(Math.floor(o / 60)) + ':' + pad(o % 60);
}
function uid() { var s = ''; for (var i = 0; i < 32; i++) s += Math.floor(Math.random() * 16).toString(16); return s; }
function norm(s) { return String(s || '').toLowerCase().replace(/\s/g, ''); }
function rnd(a) { return a[Math.floor(Math.random() * a.length)]; }
function minsOfDay(d) { return d.getHours() * 60 + d.getMinutes(); }
function parseHm(s, defH) {
  var m = /^(\d{1,2}):(\d{2})$/.exec(String(s || ''));
  if (m && +m[1] < 24 && +m[2] < 60) return +m[1] * 60 + +m[2];
  return Math.round(defH * 60);
}
function log(s) { try { N.log(String(s)); } catch (e) { } }
function loadJson(name, def) {
  var s = N.readFile(name);
  if (!s) return def;
  try { return JSON.parse(s.replace(/^﻿/, '')); } catch (e) { log(name + ' 읽기 실패: ' + e); return def; }
}
function saveJson(name, v) { N.writeFile(name, JSON.stringify(v, null, 1)); }
function fmtNum(d, maxDec) {
  if (maxDec === undefined) maxDec = 2;
  if (Math.abs(d - Math.round(d)) < 1e-9 && Math.abs(d) < 1e15) return Math.round(d).toLocaleString('en-US');
  return d.toLocaleString('en-US', { maximumFractionDigits: maxDec });
}

// ---------------- 설정 ----------------
var Cfg = {
  wander: true, chatter: true, scale: 1.0, sound: true, widgetOn: false, widgetPin: false, widgetMode: 'desk', widgetFold: false, gasUrl: '', account: '', accountName: '', accountEmail: '', linkMode: '', leadMin: 10, mailAlert: true, syncMin: 3,
  briefDate: '', nudgeDate: '', hotkey: { code: 49, mods: 2048, label: '⌥ Space' },
  opacity: 1.0, seasonal: true, affection: 0, petDate: '',
  dndMeeting: true, dndFrom: '', dndTo: '', dndUntil: '',
  briefTime: '08:30', wrapTime: '17:30', wrapOn: true, lunchTime: '11:50', lunchOn: true, lunchDate: '', nightDate: '',
  stretchMin: 60, waterMin: 90, eyeMin: 0, focusMin: 25, breakMin: 5,
  city: '서울', geoCity: '', lat: null, lon: null, weatherOn: true,
  pcAlert: true, diskWarnDate: '', clipHistory: true, snipPaste: true, backupAt: '', autoUpdate: true, onboarded: false, lastVersion: '', updateNotes: ''
};
(function () { var j = loadJson('settings.json', null); if (j) for (var k in j) Cfg[k] = j[k]; })();
{ try { var wu = String(N.resText('webapp_url.txt') || '').trim(); if (/^https:\/\/script\.google\.com\/.+\/exec$/.test(wu)) Cfg.gasUrl = wu; } catch (e) { } }
if (!Cfg.hotkey || typeof Cfg.hotkey !== 'object') Cfg.hotkey = { code: 49, mods: 2048, label: '⌥ Space' };
function saveSettings() { saveJson('settings.json', Cfg); }

// ---------------- 할 일 / 메모 / 일지 / 바로가기 / 상용구 ----------------
var Todos = [], Memos = [], Journal = [], Links = [], Snips = [];
function newTodo(title, due, hasTime) {
  return { id: uid(), title: title, due: due, hasTime: !!hasTime, done: false, doneAt: null, notified: false, created: now(), pri: false, rep: '', remind: false };
}
(loadJson('todos.json', []) || []).forEach(function (r) {
  if (!r || !r.title) return;
  Todos.push({ id: r.id || uid(), title: r.title, due: toDate(r.due), hasTime: !!r.hasTime, done: !!r.done, doneAt: toDate(r.doneAt), notified: !!r.notified,
    created: toDate(r.created) || now(), pri: !!r.pri, rep: r.rep || '', remind: !!r.remind });
});
(loadJson('memos.json', []) || []).forEach(function (r) { if (r && (r.text || r.img || r.rimg)) Memos.push({ id: r.id || uid(), text: r.text || '', created: toDate(r.created) || now(), img: r.img || '', rimg: r.rimg || '' }); });
(loadJson('journal.json', []) || []).forEach(function (r) { var at = toDate(r && r.at); if (at) Journal.push({ at: at, type: r.type, text: r.text, ref: r.ref || '', n: r.n || 0 }); });
var LoggedEv = {};
Journal.forEach(function (e) { if (e.type === 'event' && e.ref) LoggedEv[e.ref] = 1; });
var lj = loadJson('links.json', null), sj = loadJson('snippets.json', null);
if (lj) Links = lj.filter(function (x) { return x && x.name && x.target; });
else { Links = [{ id: uid(), name: '지메일', target: 'https://mail.google.com/' }, { id: uid(), name: '캘린더', target: 'https://calendar.google.com/' }, { id: uid(), name: '다운로드', target: '~/Downloads' }]; }
if (sj) Snips = sj.filter(function (x) { return x && x.name && x.text; });
else { Snips = [{ id: uid(), name: '오늘', text: '{오늘} ({요일})' }]; }

function saveTodos() {
  saveJson('todos.json', Todos.map(function (t) {
    return { id: t.id, title: t.title, due: t.due ? t.due.toISOString() : null, hasTime: t.hasTime, done: t.done, doneAt: t.doneAt ? t.doneAt.toISOString() : null,
      notified: t.notified, created: t.created.toISOString(), pri: t.pri, rep: t.rep, remind: t.remind };
  }));
  dsStamp();
}
function saveMemos() { saveJson('memos.json', Memos.map(function (m) { return { id: m.id, text: m.text, created: m.created.toISOString(), img: m.img || '', rimg: m.rimg || '' }; })); dsStamp(); }
function saveJournal() { saveJson('journal.json', Journal.map(function (e) { return { at: e.at.toISOString(), type: e.type, text: e.text, ref: e.ref, n: e.n }; })); }
function saveLinks() { saveJson('links.json', Links); }
function saveSnips() { saveJson('snippets.json', Snips); }
saveLinks(); saveSnips();
function addJournal(type, text, ref, n) {
  Journal.unshift({ at: now(), type: type, text: text, ref: ref || '', n: n || 0 });
  if (Journal.length > 5000) Journal.length = 5000;
  saveJournal();
}
function removeJournal(type, ref) {
  var before = Journal.length;
  Journal = Journal.filter(function (e) { return !(e.type === type && e.ref === ref); });
  if (Journal.length !== before) saveJournal();
}
function cleanupDone() {
  var lim = addDays(now(), -7), n = Todos.length;
  Todos = Todos.filter(function (t) { return !(t.done && t.doneAt && t.doneAt < lim); });
  if (Todos.length !== n) saveTodos();
}
cleanupDone();

// ---------------- 날짜 알아듣기 ----------------
function cut(t, idx, len) { return t.slice(0, idx) + ' ' + t.slice(idx + len); }
function cleanTitle(t, orig) {
  var c = t.replace(/(^|\s)(에|에는|까지|부터|쯤|경|중에|안에)(?=\s|$)/g, ' ').replace(/\s+/g, ' ').trim();
  return c || orig.trim();
}
function parseWhen(text) {
  var nw = now(), today = dOnly(nw), t = ' ' + text + ' ', date = null, hour = null, min = 0, m, mer = '';
  m = /(\d+)\s*(분|시간)\s*(후|뒤|있다가)/.exec(t);
  if (m) {
    var n = +m[1]; var due0 = m[2] === '분' ? addMin(nw, n) : addMin(nw, n * 60);
    t = cut(t, m.index, m[0].length);
    return { due: due0, hasTime: true, title: cleanTitle(t, text) };
  }
  m = /(\d+)\s*일\s*(후|뒤)/.exec(t);
  if (m) { date = addDays(today, +m[1]); t = cut(t, m.index, m[0].length); }
  if (!date) {
    var mo = 0, dd = 0, idx = -1, len = 0;
    m = /(\d{1,2})\s*월\s*(\d{1,2})\s*일/.exec(t);
    if (m) { mo = +m[1]; dd = +m[2]; idx = m.index; len = m[0].length; }
    else {
      m = /(^|[^\d\/])(\d{1,2})\/(\d{1,2})(?![\d\/])/.exec(t);
      if (m) { mo = +m[2]; dd = +m[3]; idx = m.index + m[1].length; len = m[0].length - m[1].length; }
    }
    if (idx >= 0 && mo >= 1 && mo <= 12 && dd >= 1 && dd <= dim(today.getFullYear(), mo - 1)) {
      date = new Date(today.getFullYear(), mo - 1, dd);
      if (date < today) date = new Date(today.getFullYear() + 1, mo - 1, dd);
      t = cut(t, idx, len);
    }
  }
  if (!date) {
    m = /(다음\s*주|담주)\s*([월화수목금토일])(요일)?/.exec(t);
    if (m) {
      var dow = today.getDay(), monOff = dow === 0 ? -6 : 1 - dow;
      var nextMon = addDays(today, monOff + 7), wi = WI[m[2]], off = wi === 0 ? 6 : wi - 1;
      date = addDays(nextMon, off); t = cut(t, m.index, m[0].length);
    }
  }
  if (!date) {
    m = /(이번\s*주\s*)?([월화수목금토일])요일/.exec(t);
    if (m) { var diff = (WI[m[2]] - today.getDay() + 7) % 7; date = addDays(today, diff); t = cut(t, m.index, m[0].length); }
  }
  if (!date) {
    var words = [[/내일\s*모레/, 2], [/오늘/, 0], [/내일/, 1], [/모레/, 2], [/글피/, 3], [/주말/, -1]];
    for (var i = 0; i < words.length; i++) {
      m = words[i][0].exec(t);
      if (m) {
        date = words[i][1] < 0 ? addDays(today, (6 - today.getDay() + 7) % 7) : addDays(today, words[i][1]);
        t = cut(t, m.index, m[0].length); break;
      }
    }
  }
  if (!date) {
    m = /(^|[^\d월\/])(\d{1,2})\s*일(?!\s*(후|뒤|간|동안|째))/.exec(t);
    if (m) {
      var d2 = +m[2];
      if (d2 >= 1 && d2 <= 31) {
        var y = today.getFullYear(), mo2 = today.getMonth();
        if (d2 < today.getDate()) { mo2++; if (mo2 > 11) { mo2 = 0; y++; } }
        if (d2 <= dim(y, mo2)) { date = new Date(y, mo2, d2); t = cut(t, m.index + m[1].length, m[0].length - m[1].length); }
      }
    }
  }
  m = /(오전|오후|아침|낮|저녁|밤|새벽)?\s*(\d{1,2})\s*:\s*(\d{2})/.exec(t);
  if (m) { mer = m[1] || ''; hour = +m[2]; min = +m[3]; t = cut(t, m.index, m[0].length); }
  else {
    m = /(오전|오후|아침|낮|저녁|밤|새벽)?\s*(\d{1,2})\s*시(?!간)\s*(반|(\d{1,2})\s*분)?/.exec(t);
    if (m) {
      mer = m[1] || ''; hour = +m[2];
      if (m[3] === '반') min = 30; else if (m[4]) min = +m[4];
      t = cut(t, m.index, m[0].length);
    } else {
      m = /정오/.exec(t);
      if (m) { hour = 12; min = 0; mer = '낮'; t = cut(t, m.index, m[0].length); }
    }
  }
  if (hour !== null) {
    if (['오후', '저녁', '밤'].indexOf(mer) >= 0) { if (hour < 12) hour += 12; }
    else if (mer === '낮') { if (hour <= 6) hour += 12; }
    else if (['오전', '아침', '새벽'].indexOf(mer) >= 0) { if (hour === 12) hour = 0; }
    else if (hour >= 1 && hour <= 7) hour += 12;
    if (hour > 23 || min > 59) hour = null;
  }
  var due = null, hasTime = false;
  if (hour !== null) {
    if (!date) { due = atTime(today, hour, min); if (due < nw) due = addDays(due, 1); }
    else due = atTime(date, hour, min);
    hasTime = true;
  } else if (date) due = date;
  return { due: due, hasTime: hasTime, title: cleanTitle(t, text) };
}
function formatWhen(due, hasTime) {
  if (!due) return '';
  var dd = dayDiff(due, now());
  var day = dd === 0 ? '오늘' : dd === 1 ? '내일' : dd === 2 ? '모레' : (due.getMonth() + 1) + '/' + due.getDate() + '(' + WK[due.getDay()] + ')';
  return hasTime ? day + ' ' + hm(due) : day;
}
var EventWords = /회의|미팅|약속|면담|점심|식사|회식|방문|교육|세미나|인터뷰|면접|통화|콜|진료|병원|행사|워크숍|출장|발표|모임|예약/;
function guessKind(text, p) {
  if (/^\s*(메모|memo)(\s*[:：]|\s)/.test(text)) return 'memo';
  if (/(매\s*일|날마다|매\s*주|매\s*(달|월)|평일\s*마다|매\s*평일|요일\s*마다|알려\s*줘|알려\s*주세요|리마인드)/.test(text)) return 'todo';
  if (p.hasTime && EventWords.test(text)) return 'event';
  if (!p.due && text.length >= 40) return 'memo';
  return 'todo';
}

// ---------------- 반복 / 중요 / 알림 ----------------
function parseExtra(text) {
  var t = ' ' + text + ' ', r = { pri: false, rep: '', remind: false, rest: text }, m;
  m = /(\s)(!{1,3}|중요|긴급|급함)(?=[\s:：])/.exec(t);
  if (m) { r.pri = true; t = cut(t, m.index + 1, m[0].length - 1); }
  else if (/!+\s*$/.test(t)) { r.pri = true; t = t.replace(/!+\s*$/, ' '); }
  m = /\s*(이?라고|하라고|하고|좀)?\s*(알려\s*줘요?|알려\s*주세요|알려\s*줄래|알림\s*줘|리마인드(\s*해?\s*줘)?|깨워\s*줘)[\s\.!~]*$/.exec(t);
  if (m) { r.remind = true; t = t.slice(0, m.index) + (m[1] === '라고' ? '기' : '') + ' '; }
  m = /(매\s*평일|평일\s*마다|평일\s*매일|주중\s*매일)/.exec(t);
  if (m) { r.rep = 'weekdays'; t = cut(t, m.index, m[0].length); }
  if (!r.rep) { m = /(매\s*일|날마다)/.exec(t); if (m) { r.rep = 'daily'; t = cut(t, m.index, m[0].length); } }
  if (!r.rep) {
    m = /매\s*주\s*([월화수목금토일])\s*(요일)?/.exec(t) || /([월화수목금토일])\s*요일\s*마다/.exec(t);
    if (m) { r.rep = 'weekly:' + WI[m[1]]; t = cut(t, m.index, m[0].length); }
  }
  if (!r.rep) { m = /매\s*주/.exec(t); if (m) { r.rep = 'weekly:' + now().getDay(); t = cut(t, m.index, m[0].length); } }
  if (!r.rep) {
    m = /매\s*(달|월)\s*(말일?|마지막\s*날)/.exec(t);
    if (m) { r.rep = 'monthly:L'; t = cut(t, m.index, m[0].length); }
    else {
      m = /매\s*(달|월)\s*(\d{1,2})\s*일/.exec(t);
      if (m && +m[2] >= 1 && +m[2] <= 31) { r.rep = 'monthly:' + (+m[2]); t = cut(t, m.index, m[0].length); }
      else { m = /매\s*(달|월)/.exec(t); if (m) { r.rep = 'monthly:' + now().getDate(); t = cut(t, m.index, m[0].length); } }
    }
  }
  r.rest = t.replace(/\s+/g, ' ').trim();
  return r;
}
function testRepDay(rep, d) {
  var m;
  if (rep === 'daily') return true;
  if (rep === 'weekdays') return d.getDay() >= 1 && d.getDay() <= 5;
  if ((m = /^weekly:(\d)$/.exec(rep))) return d.getDay() === +m[1];
  if (rep === 'monthly:L') return d.getDate() === dim(d.getFullYear(), d.getMonth());
  if ((m = /^monthly:(\d+)$/.exec(rep))) return d.getDate() === Math.min(+m[1], dim(d.getFullYear(), d.getMonth()));
  return false;
}
function nextRepDate(rep, from) {
  var d = dOnly(from);
  for (var i = 0; i < 400; i++) { if (testRepDay(rep, d)) return d; d = addDays(d, 1); }
  return dOnly(from);
}
function formatRep(rep) {
  var m;
  if (!rep) return '';
  if (rep === 'daily') return '매일';
  if (rep === 'weekdays') return '평일마다';
  if ((m = /^weekly:(\d)$/.exec(rep))) return '매주 ' + WK[+m[1]] + '요일';
  if (rep === 'monthly:L') return '매월 말일';
  if ((m = /^monthly:(\d+)$/.exec(rep))) return '매월 ' + m[1] + '일';
  return '';
}
function parseTodo(text) {
  var x = parseExtra(text), p = parseWhen(x.rest), due = p.due, hasTime = p.hasTime, title = p.title;
  if (p.due && title === x.rest.trim()) title = '';
  if (x.rep) {
    var nw = now(), d0 = nextRepDate(x.rep, nw);
    if (hasTime) {
      due = atTime(d0, p.due.getHours(), p.due.getMinutes());
      if (due <= nw) due = atTime(nextRepDate(x.rep, addDays(dOnly(nw), 1)), p.due.getHours(), p.due.getMinutes());
    } else due = d0;
  }
  if (!title) title = x.remind ? '알림' : x.rest;
  if (!title) title = '할 일';
  return { title: title, due: due, hasTime: hasTime, pri: x.pri, rep: x.rep, remind: x.remind && hasTime };
}
function todoPreview(text) {
  var p = parseTodo(text), parts = [], when = formatWhen(p.due, p.hasTime);
  if (p.remind) parts.push('알림 ' + when); else if (when) parts.push(when);
  if (p.rep) parts.push(formatRep(p.rep));
  if (p.pri) parts.push('중요');
  parts.push(p.title);
  return parts.join(' · ');
}
function todoGroup(t) {
  if (t.done) return '완료';
  if (!t.due) return '날짜 없음';
  var today = dOnly(now()), d = dOnly(t.due);
  if (d < today) return '밀린 일';
  if (dayDiff(d, today) === 0) return '오늘';
  if (dayDiff(d, today) === 1) return '내일';
  var dow = today.getDay(), toSun = dow === 0 ? 0 : 7 - dow;
  if (d <= addDays(today, toSun)) return '이번 주';
  return '나중에';
}
var GroupOrder = ['밀린 일', '오늘', '내일', '이번 주', '나중에', '날짜 없음', '완료'];

// ---------------- 빠른 실행: 계산 ----------------
function evalExpr(s) {
  var i = 0;
  function peek() { return s[i]; }
  function num() {
    var st = i; while (i < s.length && /[\d.]/.test(s[i])) i++;
    if (st === i) throw 'num';
    var v = parseFloat(s.slice(st, i));
    if (s[i] === '%') { i++; v = v / 100; }
    return v;
  }
  function factor() {
    if (peek() === '-') { i++; return -factor(); }
    if (peek() === '+') { i++; return factor(); }
    if (peek() === '(') { i++; var v = expr(); if (s[i] !== ')') throw 'paren'; i++; return v; }
    return num();
  }
  function term() {
    var v = factor();
    while (peek() === '*' || peek() === '/') { var o = s[i++]; var r = factor(); v = o === '*' ? v * r : v / r; }
    return v;
  }
  function expr() {
    var v = term();
    while (peek() === '+' || peek() === '-') { var o = s[i++]; var r = term(); v = o === '+' ? v + r : v - r; }
    return v;
  }
  var v = expr(); if (i !== s.length) throw 'tail'; return v;
}
function tryCalc(text) {
  var e = text.trim(), forced = e.charAt(0) === '=';
  if (forced) e = e.slice(1);
  e = e.replace(/[×xX]/g, '*').replace(/÷/g, '/').replace(/,/g, '').replace(/\s/g, '');
  if (!e || !/^[\d.+\-*\/()%]+$/.test(e)) return null;
  if (!/\d[+\-*\/%]|\)/.test(e)) return null;
  if (!forced && !/[*+%(]/.test(e)) {
    var big = false; (e.match(/\d+(\.\d+)?/g) || []).forEach(function (x) { if (x.indexOf('.') >= 0 || parseFloat(x) >= 100) big = true; });
    if (!big) return null;
  }
  var v; try { v = evalExpr(e); } catch (er) { return null; }
  if (!isFinite(v)) return null;
  var s = fmtNum(v, 6);
  return { type: 'calc', label: '= ' + s, value: s.replace(/,/g, '') };
}

// ---------------- 단위 · 환율 ----------------
var UnitAlias = { 'km': 'km', '킬로미터': 'km', 'm': 'm', '미터': 'm', 'cm': 'cm', '센치': 'cm', '센티': 'cm', '센티미터': 'cm', 'mm': 'mm', '밀리미터': 'mm',
  'mi': 'mi', 'mile': 'mi', 'miles': 'mi', '마일': 'mi', 'in': 'in', 'inch': 'in', 'inches': 'in', '인치': 'in', 'ft': 'ft', 'feet': 'ft', 'foot': 'ft', '피트': 'ft', 'yd': 'yd', '야드': 'yd',
  'kg': 'kg', '킬로그램': 'kg', '키로': 'kg', 'g': 'g', '그램': 'g', 'lb': 'lb', 'lbs': 'lb', '파운드': 'lb', 'oz': 'oz', '온스': 'oz', '근': 'geun',
  '평': 'pyeong', '㎡': 'm2', 'm2': 'm2', 'm²': 'm2', '제곱미터': 'm2', '헤베': 'm2', 'l': 'l', '리터': 'l', 'ml': 'ml', '밀리리터': 'ml', 'gal': 'gal', '갤런': 'gal',
  '℃': 'c', '°c': 'c', 'c': 'c', '섭씨': 'c', '도': 'c', '℉': 'f', '°f': 'f', 'f': 'f', '화씨': 'f', 'kb': 'kb', 'mb': 'mb', 'gb': 'gb', 'tb': 'tb', '기가': 'gb', '메가': 'mb', '테라': 'tb' };
var UnitDef = { km: ['len', 1000], m: ['len', 1], cm: ['len', 0.01], mm: ['len', 0.001], mi: ['len', 1609.344], 'in': ['len', 0.0254], ft: ['len', 0.3048], yd: ['len', 0.9144],
  kg: ['w', 1], g: ['w', 0.001], lb: ['w', 0.45359237], oz: ['w', 0.028349523125], geun: ['w', 0.6], pyeong: ['a', 3.305785], m2: ['a', 1],
  l: ['v', 1], ml: ['v', 0.001], gal: ['v', 3.785411784], c: ['t', 0], f: ['t', 0], kb: ['d', 1024], mb: ['d', 1048576], gb: ['d', 1073741824], tb: ['d', 1099511627776] };
var UnitTo = { km: 'mi', mi: 'km', m: 'ft', ft: 'm', cm: 'in', 'in': 'cm', mm: 'in', yd: 'm', kg: 'lb', lb: 'kg', g: 'oz', oz: 'g', geun: 'kg', pyeong: 'm2', m2: 'pyeong',
  l: 'gal', gal: 'l', ml: 'l', c: 'f', f: 'c', kb: 'mb', mb: 'gb', gb: 'mb', tb: 'gb' };
var UnitName = { km: 'km', m: 'm', cm: 'cm', mm: 'mm', mi: '마일', 'in': '인치', ft: '피트', yd: '야드', kg: 'kg', g: 'g', lb: '파운드', oz: '온스', geun: '근', pyeong: '평', m2: '㎡',
  l: 'L', ml: 'mL', gal: '갤런', c: '°C', f: '°F', kb: 'KB', mb: 'MB', gb: 'GB', tb: 'TB' };
var CurAlias = { '달러': 'USD', '달라': 'USD', '불': 'USD', 'usd': 'USD', '$': 'USD', '엔': 'JPY', '엔화': 'JPY', 'jpy': 'JPY', '유로': 'EUR', 'eur': 'EUR', '€': 'EUR',
  '위안': 'CNY', '위안화': 'CNY', 'cny': 'CNY', '파운드화': 'GBP', 'gbp': 'GBP', '원': 'KRW', '원화': 'KRW', 'krw': 'KRW' };
var CurName = { USD: '달러', JPY: '엔', EUR: '유로', CNY: '위안', GBP: '파운드', KRW: '원' };
var Rates = { at: null, r: null, nextTry: 0 };
(function () { var j = loadJson('rates.json', null); if (j && j.rates && j.rates.KRW) { Rates.r = j.rates; Rates.at = toDate(j.at); } })();
function requestRates() {
  if ((Rates.at && now() - Rates.at < 12 * 3600000) || Date.now() < Rates.nextTry) return;
  Rates.nextTry = Date.now() + 5 * 60000;
  startFetch('rates', 'https://open.er-api.com/v6/latest/USD');
}
function resolveTok(tk) {
  var cands = [tk, tk.replace(/(으로|로|은|는|을|를|에서|이면|면|이야|야|이|가|에)$/, '')];
  for (var i = 0; i < cands.length; i++) {
    var c = cands[i]; if (!c) continue;
    if (Object.prototype.hasOwnProperty.call(CurAlias, c)) return ['cur', CurAlias[c]];
    if (Object.prototype.hasOwnProperty.call(UnitAlias, c)) return ['unit', UnitAlias[c]];
  }
  return null;
}
function tryConvert(text) {
  var t = text.trim().toLowerCase(), pre = null;
  if (t.charAt(0) === '$') { pre = ['cur', 'USD']; t = t.slice(1).trim(); }
  else if (t.charAt(0) === '€') { pre = ['cur', 'EUR']; t = t.slice(1).trim(); }
  var m = /^(-?\d[\d,]*(?:\.\d+)?)\s*(억|만|천)?\s*(.*)$/.exec(t);
  if (!m) return null;
  var num = parseFloat(m[1].replace(/,/g, ''));
  if (isNaN(num)) return null;
  if (m[2] === '억') num *= 1e8; else if (m[2] === '만') num *= 1e4; else if (m[2] === '천') num *= 1e3;
  var rest = m[3].replace(/(몇|얼마|변환|환산|계산|\?|→|->|=|\bto\b|\bin\b|정도|쯤)/g, ' ');
  var units = pre ? [pre] : [];
  var toks = rest.split(/[\s,]+/);
  for (var i = 0; i < toks.length; i++) {
    if (!toks[i]) continue;
    var u = resolveTok(toks[i]); if (!u) return null; units.push(u);
  }
  if (units.length < 1 || units.length > 2) return null;
  var from = units[0];
  if (from[0] === 'cur') {
    var fc = from[1], tc;
    if (units.length === 2) { if (units[1][0] !== 'cur') return null; tc = units[1][1]; } else tc = fc === 'KRW' ? 'USD' : 'KRW';
    if (fc === tc) return null;
    if (!Rates.r) { requestRates(); return { type: 'none', label: '환율 정보를 받아오는 중이에요. 잠시 뒤 다시 해 보세요.' }; }
    requestRates();
    var res = num / Rates.r[fc] * Rates.r[tc];
    var s = res.toLocaleString('en-US', (tc === 'KRW' || tc === 'JPY') ? { maximumFractionDigits: 0 } : { minimumFractionDigits: 2, maximumFractionDigits: 2 });
    return { type: 'conv', label: fmtNum(num) + CurName[fc] + ' = ' + s + CurName[tc], value: s.replace(/,/g, '') };
  }
  var fu = from[1], tu;
  if (units.length === 2) { if (units[1][0] !== 'unit') return null; tu = units[1][1]; } else tu = UnitTo[fu];
  if (!tu || fu === tu) return null;
  var fd = UnitDef[fu], td = UnitDef[tu];
  if (fd[0] !== td[0]) return null;
  var r2 = fd[0] === 't' ? (fu === 'c' ? num * 9 / 5 + 32 : (num - 32) * 5 / 9) : num * fd[1] / td[1];
  var s2 = fmtNum(r2, 3);
  return { type: 'conv', label: fmtNum(num, 3) + ' ' + UnitName[fu] + ' = ' + s2 + ' ' + UnitName[tu], value: s2.replace(/,/g, '') };
}

// ---------------- 날짜 계산 ----------------
function dateKo(d) { return d.getFullYear() + '년 ' + (d.getMonth() + 1) + '월 ' + d.getDate() + '일 (' + WK[d.getDay()] + ')'; }
function tryDateCalc(text) {
  var t = text.trim(), today = dOnly(now()), m, d;
  m = /^(오늘\s*(부터|로부터|기준)?\s*)?(\d{1,5})\s*일\s*(뒤|후|째)\s*(는|은|가|이)?\s*(언제|며칠|무슨\s*요일|몇\s*일)?\s*(이야|야|이지|지|일까)?\s*\??$/.exec(t);
  if (m) {
    var n = +m[3]; d = m[4] === '째' ? addDays(today, n - 1) : addDays(today, n);
    return { type: 'date', label: n + '일 ' + m[4] + ' → ' + dateKo(d), value: dateKo(d) };
  }
  m = /^(\d{1,5})\s*일\s*전\s*(은|는)?\s*(언제|며칠)?\s*\??$/.exec(t);
  if (m) { d = addDays(today, -m[1]); return { type: 'date', label: m[1] + '일 전 → ' + dateKo(d), value: dateKo(d) }; }
  m = /^(d-?day|디데이)?\s*((\d{4})\s*[년.\-\/]\s*)?(\d{1,2})\s*(월|[.\/\-])\s*(\d{1,2})\s*일?\s*(까지|은|는|이|가)?\s*(며칠|몇\s*일|디데이|d-?day|무슨\s*요일|요일|남았\S*)?\s*\??$/i.exec(t);
  if (m && (m[1] || m[8])) {
    var y = m[3] ? +m[3] : today.getFullYear(), mo = +m[4], dd = +m[6];
    if (mo < 1 || mo > 12 || dd < 1 || dd > dim(y, mo - 1)) return null;
    d = new Date(y, mo - 1, dd);
    if (!m[3] && d < today && !/요일/.test(m[8] || '')) d = new Date(y + 1, mo - 1, dd);
    var diff = dayDiff(d, today), dl = diff === 0 ? 'D-Day' : diff > 0 ? 'D-' + diff : 'D+' + (-diff);
    return { type: 'date', label: dl + ' · ' + dateKo(d), value: dateKo(d) + ' (' + dl + ')' };
  }
  return null;
}

// ---------------- 명령 · 바로가기 ----------------
var Commands = [
  { id: 'focus', keys: ['집중', '포모도로', '뽀모도로', '타이머'] }, { id: 'focusoff', keys: ['집중그만', '그만', '타이머끄기', '집중끝'] },
  { id: 'capture', keys: ['캡처', '캡쳐', '스크린샷', '화면캡처'] }, { id: 'dnd', keys: ['조용히', '방해금지'] },
  { id: 'dndoff', keys: ['조용히끄기', '방해금지끄기', '알림켜기'] }, { id: 'clip', keys: ['클립보드', '클립'] },
  { id: 'log', keys: ['업무일지', '일지', '기록', '통계'] }, { id: 'tool', keys: ['도구', '상용구', '바로가기'] },
  { id: 'weather', keys: ['날씨', '미세먼지'] }, { id: 'nb', keys: ['수첩'] }, { id: 'set', keys: ['설정'] }, { id: 'home', keys: ['쉬기', '집', '자러가'] }];
var AppAlias = { '엑셀': 'excel', '워드': 'word', '파워포인트': 'powerpoint', '피피티': 'powerpoint', 'ppt': 'powerpoint', '크롬': 'chrome', '엣지': 'edge',
  '슬랙': 'slack', '팀즈': 'teams', '아웃룩': 'outlook', '원노트': 'onenote', '노션': 'notion', '줌': 'zoom', '카톡': '카카오톡', 'vscode': 'visual studio code',
  '사파리': 'safari', '파인더': 'finder', '메모': 'notes', '메모장': 'textedit', '텍스트편집기': 'textedit', '계산기': 'calculator', '터미널': 'terminal',
  '시스템설정': 'system settings', '환경설정': 'system settings', '캘린더앱': 'calendar', '활성상태보기': 'activity monitor', '키노트': 'keynote', '넘버스': 'numbers', '페이지스': 'pages' };
var AppIndex = null;
function getApps() {
  if (AppIndex) return AppIndex;
  try { AppIndex = JSON.parse(N.appList()).map(function (a) { return { name: a.name, target: a.path, key: norm(a.name) }; }); } catch (e) { AppIndex = []; }
  return AppIndex;
}
function findItem(items, q) {
  var nq = norm(q); if (!nq) return null;
  var best = null, bs = 0;
  items.forEach(function (it) {
    var k = it.key || norm(it.name), sc = 0;
    if (k === nq) sc = 3000; else if (k.indexOf(nq) === 0) sc = 2000 - k.length; else if (k.indexOf(nq) >= 0) sc = 1000 - k.length;
    if (sc > bs) { bs = sc; best = it; }
  });
  return best;
}
function cmdAction(id, arg) {
  var labels = {
    focus: '집중 타이머 ' + (arg > 0 ? arg : Cfg.focusMin) + '분 시작', focusoff: '집중 타이머 끄기', capture: '화면 캡처해서 메모에 붙이기',
    dnd: (arg > 0 ? arg : 60) + '분 동안 조용히 (방해 금지)', dndoff: '방해 금지 끄기', clip: '클립보드 기록 보기', log: '업무일지·통계 보기',
    tool: '도구 탭 열기 (바로가기·상용구)', weather: '날씨 보기', nb: '수첩 열기', set: '설정 열기', home: '오목이 집에 보내기' };
  return { type: 'cmd', id: id, arg: arg, label: labels[id] };
}
// ---------------- 말로 시키기 (assistant.json 사전) ----------------
var AST = null;
function ast() {
  if (AST) return AST;
  try { AST = JSON.parse(N.resText('ui/assistant.json')); } catch (e) { log('assistant.json 읽기 실패: ' + e); AST = { apps: [], sites: [], folders: [], settings: [], intents: [], chat: {}, help: [] }; }
  AST.intents.forEach(function (it) { try { it.rx = new RegExp(it.re, 'i'); } catch (e) { it.rx = null; log('명령 패턴 오류 ' + it.id); } });
  function rx(r, f) { try { return new RegExp(r, f); } catch (e) { log('말투 규칙 오류 ' + r); return null; } }
  AST.normRx = (AST.norm || []).map(function (n) { return [rx(n[0], 'gi'), n[1]]; }).filter(function (n) { return n[0]; });
  AST.fixRx = (AST.splitfix || []).map(function (n) { return [rx(n[0], 'gi'), n[1]]; }).filter(function (n) { return n[0]; });
  AST.ctxRx = AST.ctx ? rx(AST.ctx, 'i') : null; AST.splitRx = AST.split ? rx(AST.split, '') : null; AST.askRx = AST.ask ? rx(AST.ask, 'i') : null;
  return AST;
}
// ---------- 대화를 더 잘 알아듣기: 말투 다듬기 · 앞 대화 이어받기 · 여러 요청 · '혹시 이거요?' ----------
var AstCtx = { lastTodo: '', lastAt: 0, last: null, undo: null };
function astNormText(t) { var A = ast(); for (var i = 0; i < A.normRx.length; i++) t = t.replace(A.normRx[i][0], A.normRx[i][1]); return t.replace(/\s+/g, ' ').trim(); }
function astCtxText(t) { var A = ast(); if (!A.ctxRx || !AstCtx.lastTodo || Date.now() - AstCtx.lastAt > 3600000) return t; return t.replace(A.ctxRx, function () { return AstCtx.lastTodo; }); }
function astGuess(t) {
  var A = ast(), k = String(t).toLowerCase(), k2 = k.replace(/\s/g, ''), best = null, bs = 0;
  (A.guess || []).forEach(function (g) { var sc = 0; g[0].forEach(function (w) { if (k.indexOf(w) >= 0 || k2.indexOf(w.replace(/\s/g, '')) >= 0) sc += w.length; }); if (sc > bs) { bs = sc; best = g[1]; } });
  return best;
}
function astUnderstand(text) {
  var it, A = ast(), t0 = astClean(text); if (!t0) return null;
  var t = astCtxText(astNormText(t0));
  if (A.splitRx) {
    var s = t; A.fixRx.forEach(function (f) { s = s.replace(f[0], f[1]); });
    var parts = s.split(A.splitRx).map(function (x) { return x.trim(); }).filter(Boolean);
    if (parts.length >= 2 && parts.length <= 4) {
      var list = [];
      for (var i = 0; i < parts.length; i++) { var pa = matchIntent(parts[i]) || matchIntent(astCtxText(astNormText(parts[i]))); if (!pa || pa.op === 'undo' || pa.op === 'again') { list = null; break; } list.push(pa); }
      if (list) return { type: 'intent', id: 'multi', op: 'multi', list: list, a: '', n: 0, x: '', label: list.map(function (x) { return x.label; }).join(' + ') };
    }
  }
  it = matchIntent(text); if (it) return it;
  if (t !== t0) { it = matchIntent(t); if (it) return it; }
  if (A.askRx && A.askRx.test(String(text))) {
    var g = astGuess(t0), inner = g && matchIntent(g);
    if (inner) return { type: 'intent', id: 'suggest', op: 'suggest', inner: inner, a: '', n: 0, x: '', label: '혹시 이거요? · ' + inner.label };
  }
  return null;
}
var AST_MUT = ['todo', 'memo', 'remind', 'tododone', 'tododel', 'todopri', 'todosnooze', 'todoclean', 'memodel', 'noteadd', 'clipmemo', 'multi'];
function astSnap(label) {
  function cl(o) { var r = {}; for (var k in o) r[k] = o[k]; return r; }
  AstCtx.undo = { at: Date.now(), label: label, todos: Todos.map(cl), memos: Memos.map(cl), pad: PadText };
}
function astUndo() {
  var u = AstCtx.undo;
  if (!u || Date.now() - u.at > 1800000) return astSay('되돌릴 게 없어요. (말로 한 일만, 30분 안에 되돌릴 수 있어요)', 5);
  AstCtx.undo = null; Todos = u.todos; Memos = u.memos; saveTodos(); saveMemos(); if (u.pad !== PadText) savePad(u.pad);
  chirp('happy'); return astSay('되돌렸어요 ↩ · ' + u.label, 5);
}
function astClean(t) {
  t = String(t || '').trim().replace(/[?!.~ㅎㅋㅠㅜ]+$/g, '').replace(/^(오목아|오목이야|오목이|목아)\s*[,!]?\s*/, '').replace(/\s+/g, ' ').trim();
  return t;
}
var AST_SUFFIX = /(앱|어플|어플리케이션|프로그램|사이트|홈페이지|홈피|웹사이트|창|화면|좀|을|를|은|는|이|가|에|로|으로|에서)$/;
function astLookup(name) {
  var A = ast(), k = norm(name).replace(/[!?.~,]/g, ''), tries = 0;
  while (k && tries < 4) {
    var groups = [['app', A.apps], ['site', A.sites], ['folder', A.folders], ['setting', A.settings]];
    for (var g = 0; g < groups.length; g++) {
      var list = groups[g][1];
      for (var i = 0; i < list.length; i++) {
        var it = list[i];
        if (norm(it.n) === k || it.a.some(function (x) { return norm(x) === k; })) return { kind: groups[g][0], item: it };
      }
    }
    var k2 = k.replace(AST_SUFFIX, ''); if (k2 === k || k2.length < 1) break; k = k2; tries++;
  }
  return null;
}
function astStrictFind(items, q) {
  var nq = norm(q); if (!nq) return null;
  var best = null, bs = 0;
  items.forEach(function (it) {
    var k = it.key || norm(it.name), sc = 0;
    if (k === nq) sc = 3000; else if (k.indexOf(nq) === 0) sc = 2000 - k.length; else if (nq.length >= 3 && k.indexOf(nq) >= 0) sc = 1000 - k.length;
    if (sc > bs) { bs = sc; best = it; }
  });
  return best;
}
// 이름 → 열 대상 { name, target|url|folder|uri, missing }
function astResolve(name) {
  name = String(name || '').trim(); if (!name) return null;
  var hit = astLookup(name);
  if (hit) {
    var it = hit.item;
    if (hit.kind === 'app') {
      var apps = getApps();
      for (var i = 0; i < (it.mac || []).length; i++) { var ap = astStrictFind(apps, it.mac[i]); if (ap) return { name: it.n, target: ap.target }; }
      if (it.url) return { name: it.n, url: it.url };
      return { name: it.n, missing: true };
    }
    if (hit.kind === 'site') return { name: it.n, url: it.url };
    if (hit.kind === 'folder') return { name: it.n, folder: it.id };
    if (hit.kind === 'setting') return it.mac ? { name: it.n, uri: it.mac } : { name: it.n, missing: true };
  }
  var ln = astStrictFind(Links, name); if (ln) return { name: ln.name, target: ln.target };
  var ap2 = astStrictFind(getApps(), name); if (ap2) return { name: ap2.name, target: ap2.target };
  if (/^(https?:\/\/)?[\w-]+(\.[\w-]+)+(\/\S*)?$/i.test(name.replace(/\s/g, ''))) { var u = name.replace(/\s/g, ''); return { name: u, url: /^https?:/i.test(u) ? u : 'https://' + u }; }
  return null;
}
function astFolderPath(id) {
  var h = '~/';
  return { downloads: h + 'Downloads', desktop: h + 'Desktop', documents: h + 'Documents', pictures: h + 'Pictures', videos: h + 'Movies', music: h + 'Music', shots: '~/Library/Application Support/Omoki/shots' }[id] || h;
}
function matchIntent(text) {
  var t = astClean(text); if (!t) return null;
  var A = ast();
  for (var i = 0; i < A.intents.length; i++) {
    var it = A.intents[i]; if (!it.rx) continue;
    var m = it.rx.exec(t); if (!m) continue;
    var a = it.a ? String(m[it.a] || '').trim() : '', n = it.n ? +(m[it.n] || 0) : 0, x = it.x ? String(m[it.x] || '').trim() : '', u = it.u ? String(m[it.u] || '') : '';
    var act = { type: 'intent', id: it.id, op: it.op, a: a, n: n, x: x, u: u, label: it.label };
    if (it.op === 'open') {
      var r = astResolve(a); if (!r) continue;
      act.res = r; act.label = r.missing ? (r.name + ' (이 컴퓨터에 없어요)') : ('열기 · ' + r.name);
      if (r.missing) act.type = 'intent';
    } else if (it.op === 'close') {
      var rc = astLookup(a); if (!rc || rc.kind !== 'app') continue;
      act.label = rc.item.n + ' 끄기'; act.res = { name: rc.item.n };
    } else if (it.op === 'search' && it.id === 'search') {
      var r2 = astResolve(a); if (r2 && !r2.missing) { act.op = 'open'; act.res = r2; act.label = '열기 · ' + r2.name; }
    } else if (['memo', 'todo', 'event', 'search', 'map', 'translate', 'noteadd', 'copy', 'share', 'chars', 'sendto'].indexOf(it.op) >= 0 && !a) continue;
    else if (['tododone', 'tododel', 'todosnooze', 'todopri'].indexOf(it.op) >= 0 && !astFindTodo(a)) continue;
    else if (it.op === 'calc' && !koCalc(a)) continue;
    if (it.op === 'widget' && /꺼|숨겨|닫아|치워/.test(x)) act.label = '바탕화면 메모 숨기기';
    if (it.op === 'focus' && !n) act.n = n = Cfg.focusMin || 25;
    if (it.op === 'timer') { if (u === '초') act.n = n = Math.max(1, Math.ceil(n / 60)); if (!n) act.n = n = 5; }
    if (it.op === 'dnd') { if (!n) n = 60; if (u === '시간') n = n * 60; act.n = n; }
    if (it.id === 'schedule' || it.id === 'schedule2') act.x = x = x || '오늘';
    act.label = act.label.replace('{a}', a.length > 24 ? a.slice(0, 23) + '…' : a).replace('{n}', act.n).replace('{x}', x);
    if (it.op === 'dnd' && act.n >= 60 && act.n % 60 === 0) act.label = act.label.replace(act.n + '분', (act.n / 60) + '시간');
    return act;
  }
  return null;
}
function pickOne(list) { return list && list.length ? list[Math.floor(Math.random() * list.length)] : ''; }
function astSay(text, secs) { N.wake(); bubble(text, secs || 6); N.alert(25); return { message: text, hide: true, said: true }; }
function astInfo(a) {
  var nw = now(), today = dOnly(nw), i;
  switch (a.id) {
    case 'time': { var h = nw.getHours(); return (h < 12 ? '오전 ' : '오후 ') + (h % 12 || 12) + '시 ' + nw.getMinutes() + '분이에요.'; }
    case 'date': return (nw.getMonth() + 1) + '월 ' + nw.getDate() + '일 ' + WK[nw.getDay()] + '요일이에요.';
    case 'schedule': case 'schedule2': {
      if (!gasReady()) return '로그인하면 구글 캘린더 일정을 알려 드릴게요. (수첩 > 설정)';
      var day = a.x === '내일' ? addDays(today, 1) : today, end = addDays(day, 1);
      var evs = S.events.filter(function (e) { return e.start < end && e.end > day && (a.x === '내일' || e.allDay || e.end > nw); });
      if (!evs.length) return a.x + (a.x === '내일' ? '은' : '은 남은') + ' 일정이 없어요.';
      var ls = evs.slice(0, 5).map(function (e) { return '· ' + (e.allDay ? '종일' : hm(e.start)) + ' ' + e.title; });
      return a.x + ' 일정 ' + evs.length + '개\n' + ls.join('\n') + (evs.length > 5 ? '\n외 ' + (evs.length - 5) + '개' : '');
    }
    case 'todos': {
      var open = Todos.filter(function (t) { var g = todoGroup(t); return !t.done && (g === '오늘' || g === '밀린 일'); });
      var all = Todos.filter(function (t) { return !t.done; }).length;
      if (!open.length) return all ? '오늘 할 일은 다 했어요! (나중 할 일 ' + all + '개)' : '남은 할 일이 없어요. 최고예요!';
      return '오늘 할 일 ' + open.length + '개\n' + open.slice(0, 5).map(function (t) { return '· ' + t.title; }).join('\n') + (open.length > 5 ? '\n외 ' + (open.length - 5) + '개' : '');
    }
    case 'mail': {
      if (!gasReady()) return '로그인하면 새 메일을 알려 드릴게요. (수첩 > 설정)';
      if (!S.unread) return '안 읽은 메일이 없어요.';
      return '안 읽은 메일 ' + S.unread + '통\n' + S.mails.slice(0, 3).map(function (m) { return '· ' + m.subject + ' (' + m.from + ')'; }).join('\n');
    }
    case 'weather': case 'rain': {
      var w = wxState();
      if (!w.on) return '날씨 보기가 꺼져 있어요. (수첩 > 설정)';
      if (!w.ready) return '날씨를 아직 못 받아왔어요. 잠시 뒤에 물어봐 주세요.';
      if (/내일/.test(a.x || '') || /^내일/.test(String(a.raw || ''))) return w.tomorrow || '내일 날씨를 아직 몰라요.';
      var s = w.city + ' ' + w.text + ' ' + w.temp + '° (최저 ' + w.min + '° / 최고 ' + w.max + '°)';
      if (w.rain !== undefined && w.rain !== null) s += '\n비 올 확률 ' + w.rain + '%' + (w.rain >= 50 ? ' · 우산 챙기세요!' : '');
      if (w.pm10) s += '\n미세먼지 ' + w.pm10 + (w.pm25 ? ' · 초미세 ' + w.pm25 : '');
      return s;
    }
    case 'battery': return PC.bat === null || PC.bat === undefined ? '배터리 정보를 아직 몰라요.' : '배터리 ' + PC.bat + '% 남았어요' + (PC.plugged ? ' (충전 중)' : '') + '.';
  }
  return astMore(a) || a.label;
}
// ---- 말로 시키기 (늘어난 명령) 도우미 ----
function astFindTodo(q) {
  var nq = norm(q).replace(/(을|를|은|는|이|가|도|좀|그거|거|것|일|할일|하기|했어|다)$/, ''); if (!nq) return null;
  var best = null, bs = 0;
  Todos.forEach(function (t) {
    var k = norm(t.title), sc = 0;
    if (k === nq) sc = 5000; else if (k.indexOf(nq) === 0) sc = 3000 - k.length; else if (k.indexOf(nq) >= 0) sc = 2000 - k.length; else if (k.length >= 2 && nq.indexOf(k) >= 0) sc = 1500 - (nq.length - k.length);
    if (sc > 0 && !t.done) sc += 500;
    if (sc > bs) { bs = sc; best = t; }
  });
  return best;
}
function koNumbers(s0) {
  return s0.replace(/((\d[\d,]*(\.\d+)?)?\s*(억|만|천|백)|(\d[\d,]*(\.\d+)?))(\s*((\d[\d,]*(\.\d+)?)?\s*(억|만|천|백)|(\d[\d,]*(\.\d+)?)))*/g, function (seg) {
    if (!/[억만천백]/.test(seg)) return seg;
    var total = 0, small = 0, rx = /(\d[\d,]*(?:\.\d+)?)?\s*(억|만|천|백)|(\d[\d,]*(?:\.\d+)?)/g, t;
    while ((t = rx.exec(seg))) {
      var raw = t[1] || t[3], num = raw ? parseFloat(raw.replace(/,/g, '')) : null;
      if (t[2] === '억') { total += (small + (num === null ? (small ? 0 : 1) : num)) * 1e8; small = 0; }
      else if (t[2] === '만') { total += (small + (num === null ? (small ? 0 : 1) : num)) * 1e4; small = 0; }
      else if (t[2] === '천') small += (num === null ? 1 : num) * 1000;
      else if (t[2] === '백') small += (num === null ? 1 : num) * 100;
      else small += num || 0;
    }
    return String(total + small);
  });
}
function koCalc(text) {
  var s = ' ' + koNumbers(String(text || '')) + ' ', per = false, unit = /원/.test(text) ? '원' : '';
  s = s.replace(/(\d+(?:\.\d+)?)\s*(명이서|명이|명으로|명|사람)\s*(이\s*)?(나누면|나눠|나누기|엔빵|n빵|빵|씩)?/g, function (m0, n) { per = true; return ' / ' + n + ' '; });
  s = s.replace(/(엔빵|n빵|1\s*\/\s*n)/g, ' ');
  s = s.replace(/(\d+(?:\.\d+)?)\s*(%|퍼센트|프로)\s*(할인|빼면|깎으면|싸게)/g, ' *(1-$1/100) ');
  s = s.replace(/(\d+(?:\.\d+)?)\s*(%|퍼센트|프로)\s*(인상|올리면|더하면|오르면|추가)/g, ' *(1+$1/100) ');
  s = s.replace(/의\s*(\d+(?:\.\d+)?)\s*(%|퍼센트|프로)/g, ' *$1/100 ');
  s = s.replace(/부가세\s*(포함|붙이면|더하면|별도|까지)/g, ' *1.1 ').replace(/부가세\s*(는|가|만)?\s*(얼마|몇)/g, ' *0.1 ');
  s = s.replace(/(\d+(?:\.\d+)?)\s*제곱/g, ' ($1*$1) ').replace(/루트\s*(\d+(?:\.\d+)?)/g, function (m0, n) { return ' ' + Math.sqrt(+n) + ' '; });
  s = s.replace(/(더하기|플러스|더해서|더하면)/g, ' + ').replace(/(빼기|마이너스|빼면|에서\s*빼)/g, ' - ').replace(/(곱하기|곱해서|곱하면|x|×)/g, ' * ').replace(/(나누기|나누면|나눠|나눈|÷)/g, ' / ');
  s = s.replace(/[^\d.+\-*\/()%]/g, '').replace(/^[+*\/]+|[+\-*\/]+$/g, '');
  if (!s || !/[+\-*\/%]/.test(s)) return null;
  var r = tryCalc('=' + s); if (!r) return null;
  return { label: '= ' + (per ? '1인당 ' : '') + r.label.replace(/^=\s*/, '') + unit, value: r.value };
}
function astPick(key) { return pickOne(ast().chat[key]) || '삐요!'; }
function astBrief(greet) {
  var nw = now(), today = dOnly(nw), tomorrow = addDays(today, 1), lines = [];
  if (greet) lines.push(astPick('arrive'));
  lines.push('📅 ' + (nw.getMonth() + 1) + '월 ' + nw.getDate() + '일 ' + WK[nw.getDay()] + '요일');
  var wl = weatherLine(false); if (wl) lines.push('· ' + wl);
  if (gasReady()) {
    var evs = S.events.filter(function (e) { return e.start < tomorrow && e.end > nw; }), first = evs.filter(function (e) { return !e.allDay && e.start > nw; })[0];
    lines.push('· 남은 일정 ' + evs.length + '개' + (first ? ' (다음: ' + hm(first.start) + ' ' + first.title + ')' : ''));
    if (S.unread > 0) lines.push('· 안 읽은 메일 ' + S.unread + '통');
  }
  var tds = Todos.filter(function (t) { var g = todoGroup(t); return !t.done && (g === '오늘' || g === '밀린 일'); });
  var late = Todos.filter(function (t) { return !t.done && todoGroup(t) === '밀린 일'; }).length;
  lines.push('· 오늘 할 일 ' + tds.length + '개' + (late ? ' (밀린 일 ' + late + '개)' : ''));
  var p1 = tds.filter(function (t) { return t.pri; })[0]; if (p1) lines.push('· 먼저: ' + p1.title);
  return lines.join('\n');
}
function astWrap() {
  var nw = now(), today = dOnly(nw), lines = [astPick('bye')];
  var doneT = Todos.filter(function (t) { return t.done && t.doneAt && sameDay(t.doneAt, nw); }).length;
  var left = Todos.filter(function (t) { return !t.done && t.due && dOnly(t.due) <= today; }).length;
  lines.push('· 오늘 끝낸 일 ' + doneT + '개' + (doneT ? ' 👏' : ''));
  if (left) lines.push('· 남은 할 일 ' + left + '개는 내일 다시 알려 드릴게요');
  var tm = addDays(today, 1), f1 = S.events.filter(function (e) { return !e.allDay && e.start >= tm && e.start < addDays(tm, 1); })[0];
  if (f1) lines.push('· 내일 첫 일정 ' + hm(f1.start) + ' ' + f1.title);
  return lines.join('\n');
}
function astSnoozeTo(t, to) {
  var today = dOnly(now()), d = null, WD = { '월': 1, '화': 2, '수': 3, '목': 4, '금': 5, '토': 6, '일': 0 };
  if (/^내일/.test(to)) d = addDays(today, 1); else if (/^모레/.test(to)) d = addDays(today, 2);
  else if (/다음|담주/.test(to)) d = addDays(today, 7 - ((today.getDay() + 6) % 7));
  else if (/^주말/.test(to)) d = addDays(today, (6 - today.getDay() + 7) % 7 || 7);
  else if (/^이따/.test(to)) { t.due = addMin(now(), 120); t.hasTime = true; }
  else if (/^저녁/.test(to)) { t.due = atTime(today, 18, 0); t.hasTime = true; }
  else if (/^오후/.test(to)) { t.due = atTime(today, 14, 0); t.hasTime = true; }
  else if (WD[to.charAt(0)] !== undefined) d = addDays(today, ((WD[to.charAt(0)] - today.getDay() + 7) % 7) || 7);
  else d = addDays(today, 1);
  if (d) t.due = (t.hasTime && t.due) ? atTime(d, t.due.getHours(), t.due.getMinutes()) : d;
  t.notified = false; saveTodos();
  return formatWhen(t.due, t.hasTime);
}
var LUNAR = { '설': { 2026: '2026-02-17', 2027: '2027-02-07', 2028: '2028-01-27', 2029: '2029-02-13' }, '추석': { 2026: '2026-09-25', 2027: '2027-09-15', 2028: '2028-10-03', 2029: '2029-09-22' } };
function astMore(a) {
  var nw = now(), today = dOnly(nw), list, i;
  function tl(arr) { return arr.slice(0, 6).map(function (t) { return '· ' + t.title + (t.due ? ' (' + formatWhen(t.due, t.hasTime) + ')' : ''); }).join('\n') + (arr.length > 6 ? '\n외 ' + (arr.length - 6) + '개' : ''); }
  function monday(d) { return addDays(dOnly(d), -((d.getDay() + 6) % 7)); }
  switch (a.id) {
    case 'weekno': { var d0 = new Date(Date.UTC(nw.getFullYear(), nw.getMonth(), nw.getDate())), dn = d0.getUTCDay() || 7; d0.setUTCDate(d0.getUTCDate() + 4 - dn); var ys = new Date(Date.UTC(d0.getUTCFullYear(), 0, 1)); return '오늘은 올해 ' + Math.ceil(((d0 - ys) / 86400000 + 1) / 7) + '주차예요.'; }
    case 'until_weekend': { var dw = nw.getDay(); if (dw === 0 || dw === 6) return '지금 주말이에요! 푹 쉬어요 🌿'; var dd = 6 - dw; return dd === 1 ? '내일이 토요일이에요! 오늘 하루만 힘내요 🎉' : '주말까지 ' + dd + '일 남았어요.'; }
    case 'until_off': case 'until_lunch': {
      var hmS = a.id === 'until_off' ? Cfg.wrapTime || '18:00' : Cfg.lunchTime || '12:00', mins = parseHm(hmS, 18), left = mins - minsOfDay(nw), what = a.id === 'until_off' ? '퇴근' : '점심';
      return left <= 0 ? '벌써 ' + what + ' 시간이 지났어요! 삐요~' : left < 60 ? what + ' ' + left + '분 남았어요! 조금만 힘내요' : what + ' ' + Math.floor(left / 60) + '시간 ' + (left % 60) + '분 남았어요 (' + hmS + ')';
    }
    case 'until_holiday': {
      var y = nw.getFullYear(), x = a.x, nm = x, d = null;
      if (/^(크리스마스|성탄)/.test(x)) { d = new Date(y, 11, 25); if (d < today) d = new Date(y + 1, 11, 25); }
      else if (x === '새해' || x === '신정') d = new Date(y + 1, 0, 1);
      else if (x === '연말' || x === '올해') { d = new Date(y, 11, 31); nm = '올해 마지막 날'; }
      else { var key = /^설/.test(x) ? '설' : x === '추석' ? '추석' : ''; if (key) { nm = key === '설' ? '설날' : '추석'; var s1 = LUNAR[key][y] && ymdToDate(LUNAR[key][y]); d = s1 && s1 >= today ? s1 : (LUNAR[key][y + 1] && ymdToDate(LUNAR[key][y + 1])); } }
      if (!d) return '그 날짜는 아직 몰라요. 예) 12월 25일까지 며칠';
      var n = dayDiff(d, today); return n === 0 ? '오늘이 바로 ' + nm + '이에요! 🎉' : nm + '까지 ' + n + '일 남았어요 (' + dateKo(d) + ')';
    }
    case 'next_event': {
      if (!gasReady()) return '로그인하면 다음 일정을 알려 드릴게요.';
      var ne = S.events.filter(function (e) { return !e.allDay && e.start > nw; })[0]; if (!ne) return '앞으로 7일 동안 잡힌 일정이 없어요.';
      var mm = Math.round((ne.start - nw) / 60000);
      return '다음 일정은 ' + (mm < 60 ? mm + '분 뒤' : formatWhen(ne.start, true)) + " '" + ne.title + "'이에요." + (ne.location ? ' (📍' + ne.location + ')' : '');
    }
    case 'week_sched': {
      if (!gasReady()) return '로그인하면 일정을 알려 드릴게요.';
      var mon = monday(nw); if (/다음|담주/.test(a.x)) mon = addDays(mon, 7);
      var st = mon < today ? today : mon, en = addDays(mon, 7);
      list = S.events.filter(function (e) { return e.start >= st && e.start < en; });
      if (!list.length) return a.x + '엔 잡힌 일정이 없어요.';
      return a.x + ' 일정 ' + list.length + '개\n' + list.slice(0, 8).map(function (e) { return '· ' + formatWhen(e.start, !e.allDay) + ' ' + e.title; }).join('\n');
    }
    case 'free': {
      if (!gasReady()) return '로그인하면 빈 시간을 찾아 드릴게요.';
      var day = a.x === '내일' ? addDays(today, 1) : today, cur = atTime(day, 9, 0), endD = atTime(day, 18, 0), gaps = [];
      if (day.getTime() === today.getTime() && nw > cur) cur = new Date(Math.ceil(nw.getTime() / 1800000) * 1800000);
      S.events.filter(function (e) { return !e.allDay && sameDay(e.start, day); }).forEach(function (e) { if (e.start - cur >= 1800000) gaps.push(hm(cur) + '~' + hm(e.start)); if (e.end > cur) cur = e.end; });
      if (endD - cur >= 1800000) gaps.push(hm(cur) + '~' + hm(endD));
      return gaps.length ? (a.x || '오늘') + ' 빈 시간이에요 (30분 이상)\n' + gaps.map(function (g) { return '· ' + g; }).join('\n') : (a.x || '오늘') + '은 9~18시 사이에 빈 시간이 없어요 😵';
    }
    case 'todos_tom': list = Todos.filter(function (t) { return !t.done && t.due && dayDiff(t.due, today) === 1; }); return list.length ? '내일 할 일 ' + list.length + '개\n' + tl(list) : '내일 할 일은 아직 없어요.';
    case 'todos_week': { var m2 = monday(nw); if (/다음|담주/.test(a.x)) m2 = addDays(m2, 7); list = Todos.filter(function (t) { return !t.done && t.due && t.due >= m2 && t.due < addDays(m2, 7); }); return list.length ? a.x + ' 할 일 ' + list.length + '개\n' + tl(list) : a.x + ' 할 일은 없어요.'; }
    case 'todos_late': list = Todos.filter(function (t) { return !t.done && todoGroup(t) === '밀린 일'; }); return list.length ? '밀린 일 ' + list.length + '개예요. 하나씩 해치워요!\n' + tl(list) : '밀린 일이 없어요! 완벽해요 👍';
    case 'todos_pri': list = Todos.filter(function (t) { return !t.done && t.pri; }); return list.length ? '중요한 일 ' + list.length + '개 ⭐\n' + tl(list) : '중요 표시한 할 일이 없어요.';
    case 'done_today': list = Todos.filter(function (t) { return t.done && t.doneAt && sameDay(t.doneAt, nw); }); return list.length ? '오늘 ' + list.length + '개 끝냈어요! 👏\n' + tl(list) : '오늘 끝낸 일은 아직 없어요. 하나 끝내 볼까요?';
    case 'stats': { var from = /주/.test(a.x) ? monday(nw) : /달/.test(a.x) ? new Date(nw.getFullYear(), nw.getMonth(), 1) : today; var n2 = Journal.filter(function (e) { return e.type === 'done' && e.at >= from; }).length; return a.x + ' 끝낸 할 일은 ' + n2 + '개예요.' + (n2 >= 5 ? ' 대단해요! 🏆' : ''); }
    case 'memo_recent': return Memos.length ? '최근 메모예요.\n' + Memos.slice(0, 5).map(function (m) { return '· ' + (m.img && !m.text ? '📷 캡처' : String(m.text).split('\n')[0].slice(0, 40)); }).join('\n') : '메모가 없어요.';
    case 'memo_find': {
      var q = norm(a.a), hits = Memos.filter(function (m) { return norm(m.text).indexOf(q) >= 0; }).map(function (m) { return String(m.text).split('\n')[0].slice(0, 40); });
      Notes.forEach(function (n) { if (norm(n.text).indexOf(q) >= 0) hits.push('[메모장] ' + noteTitle(n)); }); if (norm(PadText).indexOf(q) >= 0) hits.push('[바탕화면 메모장]');
      return hits.length ? "'" + a.a + "' 메모 " + hits.length + '개\n' + hits.slice(0, 6).map(function (h) { return '· ' + h; }).join('\n') : "'" + a.a + "' 들어간 메모가 없어요.";
    }
    case 'outfit': {
      var w = wxState(); if (!w.on || !w.ready) return '날씨를 아직 몰라요. 잠시 뒤에 물어봐 주세요.';
      var tp = +w.temp, tip = tp <= -5 ? '롱패딩에 목도리·장갑까지! 정말 추워요 🧣' : tp <= 4 ? '패딩이나 두꺼운 코트가 좋아요 🧥' : tp <= 9 ? '코트나 가죽 재킷에 니트 어때요?' : tp <= 16 ? '가벼운 재킷이나 가디건이면 딱이에요.' : tp <= 22 ? '긴팔 셔츠나 얇은 니트 정도면 좋아요.' : tp <= 27 ? '반팔에 얇은 겉옷 하나 챙겨요.' : '반팔·반바지! 더위 조심하세요 ☀️';
      return '지금 ' + tp + '°예요. ' + tip + (w.rain >= 50 ? '\n비 올 확률 ' + w.rain + '% · 우산 챙기세요! ☂️' : '');
    }
  }
  return null;
}
function runIntent(a, fromNotebook, inner) {
  var A = ast(), enc = encodeURIComponent, msg;
  if (!inner && AST_MUT.indexOf(a.op) >= 0) astSnap(a.label);
  if (['chat', 'lotto', 'rand', 'genpw', 'info'].indexOf(a.op) >= 0 && a.id !== 'pick') AstCtx.last = a;
  if (['tododone', 'tododel', 'todopri', 'todosnooze'].indexOf(a.op) >= 0) { var ft = astFindTodo(a.a); if (ft) { AstCtx.lastTodo = ft.title; AstCtx.lastAt = Date.now(); } }
  if (a.op === 'todo' || a.op === 'remind') { AstCtx.lastTodo = parseTodo(a.a).title; AstCtx.lastAt = Date.now(); }
  switch (a.op) {
    case 'undo': return astUndo();
    case 'again': if (!AstCtx.last) return astSay('무엇을 한 번 더 할까요? 예) 아재개그 해줘', 5); return runIntent(AstCtx.last, fromNotebook, true);
    case 'suggest': return runIntent(a.inner, fromNotebook);
    case 'remind': return { message: addTodo(a.a + ' 알려줘'), hide: !fromNotebook };
    case 'punch': {
      if (!gasReady()) return astSay('로그인하면 직원 출근부에 출퇴근을 기록할 수 있어요. (수첩 > 설정)', 5);
      var su = String(ast().staffUrl || ''); if (!su) return astSay('직원 출근부 주소가 없어요.', 4);
      var pq = a.id === 'shift_today' ? 'omoki=today' : 'omoki=punch&state=' + enc(a.id === 'punch_in' ? '출근' : '퇴근') + (a.id === 'punch_force' ? '&force=1' : '') + '&dev=' + enc('오목이 맥');
      sendGasUrl('punch', su + (su.indexOf('?') >= 0 ? '&' : '?') + pq, { id: a.id });
      return astSay(a.id === 'shift_today' ? '출근부를 보고 올게요…' : '출근부에 적는 중…', 4);
    }
    case 'multi': {
      var outs = [], failN = 0;
      a.list.forEach(function (x) { var r; try { r = runIntent(x, fromNotebook, true); } catch (e) { r = { message: '실행하지 못했어요', fail: true }; } if (r && r.fail) failN++; if (r && r.message) outs.push('· ' + r.message); });
      return astSay((failN ? '일부는 못 했어요.\n' : a.list.length + '가지 처리했어요!\n') + outs.join('\n'), 8);
    }
    case 'chat': {
      var c = A.chat;
      if (a.id === 'hello') msg = /아침|굿모닝/.test(a.x) ? pickOne(c.morning) : pickOne(c.hello);
      else if (a.id === 'lunch') msg = '오늘은 ' + pickOne(c.lunch) + ' 어때요? 삐요!';
      else if (a.id === 'coin') msg = Math.random() < 0.5 ? '앞면이에요! 🪙' : '뒷면이에요! 🪙';
      else if (a.id === 'dice') msg = '데구르르… ' + (1 + Math.floor(Math.random() * 6)) + '! 🎲';
      else if (a.id === 'drink') msg = pickOne(c.drink) + ' 어때요? ☕';
      else if (a.id === 'snack') msg = pickOne(c.snack) + ' 하나 어때요? 🍪';
      else if (a.id === 'rps') msg = '저는 ' + pickOne(['가위 ✌️', '바위 ✊', '보 🖐️']) + ' 냈어요! 이겼어요?';
      else if (a.id === 'pick') { var opts = a.a.split(/\s*(?:,|，|\/|이랑|랑|하고|아니면|또는|or|vs)\s*/).filter(Boolean); msg = opts.length > 1 ? '음… "' + pickOne(opts) + '"(으)로 해요!' : '골라 줄 것들을 쉼표로 적어 주세요. 예) 짜장, 짬뽕 중에 골라줘'; }
      else msg = pickOne(c[a.id]) || '삐요!';
      if (a.id === 'love' || a.id === 'praise') { N.hearts(); chirp('happy'); } else chirp('happy');
      return astSay(msg, 6);
    }
    case 'help': {
      var hl = (A.help || []).slice(0, 6).map(function (h) { return '· ' + h[0]; }).join('\n');
      return astSay('이렇게 말해 보세요!\n' + hl, 12);
    }
    case 'info': { msg = astInfo(a); return astSay(msg, 10); }
    case 'focus': startFocus(a.n); return { message: '', hide: true };
    case 'focusoff': stopFocus(); return { message: '집중 타이머를 껐어요', hide: true };
    case 'timer': return { message: addTodo(a.n + '분 뒤 타이머 끝 알려줘'), hide: true };
    case 'dnd': return { message: setDnd('min', a.n), hide: true };
    case 'dndoff': return { message: setDnd('off', 0), hide: true };
    case 'capture': startCapture(); return { message: '', hide: true };
    case 'lock': N.open('/System/Library/CoreServices/ScreenSaverEngine.app'); return { message: '화면 보호기를 켰어요', hide: true };
    case 'vol': N.open('x-apple.systempreferences:com.apple.Sound-Settings.extension'); return astSay('맥에서는 소리 설정을 열어 드릴게요. (키보드 소리 키도 돼요)', 5);
    case 'home': N.goHome(); return { message: '', hide: true };
    case 'widget': widgetCmd(/꺼|숨겨|닫아|치워/.test(a.x) ? 'hide' : 'show'); return { message: '', hide: true };
    case 'wake': N.wake(); return astSay('부르셨어요? 삐요!', 3);
    case 'tab': openNotebook({ tab_todo: 'todo', tab_memo: 'memo', tab_event: 'event', tab_log: 'log', tab_clip: 'tool', tab_set: 'set', tab_nb: 'today' }[a.id] || 'today'); return { message: '', hide: true };
    case 'clipmemo': {
      var cl = Clip[0]; if (!cl) return { message: '복사한 글이 없어요', fail: true };
      return { message: addMemo(cl.text), hide: true };
    }
    case 'memo': return { message: addMemo(a.a), hide: !fromNotebook };
    case 'todo': return { message: addTodo(a.a), hide: !fromNotebook };
    case 'event': {
      var p = parseWhen(a.a);
      if (p.due && p.hasTime) return { message: addCalendarEvent(p.title, p.due, 60, false, ''), hide: !fromNotebook };
      UI.prefill = { title: p.title || a.a }; if (p.due) UI.prefill.date = ymd(p.due); openNotebook('event');
      return { message: '시작 시각을 골라 주세요', hide: true };
    }
    case 'compose': N.open('https://mail.google.com/mail/?view=cm&fs=1'); return { message: '새 메일 창을 열어요', hide: true };
    case 'translate': {
      var tk = { '영어': 'en', '일본어': 'ja', '일어': 'ja', '중국어': 'zh-CN', '중국말': 'zh-CN', '한국어': 'ko', '한글': 'ko' }[a.x] || (/[가-힣]/.test(a.a) ? 'en' : 'ko');
      N.open('https://papago.naver.com/?sk=auto&tk=' + tk + '&st=' + enc(a.a)); return { message: '파파고에서 번역해요', hide: true };
    }
    case 'map': N.open('https://map.naver.com/p/search/' + enc(a.a)); return { message: '지도에서 찾는 중...', hide: true };
    case 'search': {
      var q = a.a, url;
      if (a.id === 'dict') url = 'https://search.naver.com/search.naver?query=' + enc(q + ' 뜻');
      else if (/유튜브|유튭|유투브/.test(a.x)) url = 'https://www.youtube.com/results?search_query=' + enc(q);
      else if (a.x === '구글') url = 'https://www.google.com/search?q=' + enc(q);
      else if (a.x === '다음') url = 'https://search.daum.net/search?q=' + enc(q);
      else url = 'https://search.naver.com/search.naver?query=' + enc(q);
      N.open(url); return { message: '찾아볼게요!', hide: true };
    }
    case 'close': return astSay('맥에서는 ' + a.res.name + ' 창에서 ⌘Q 로 꺼 주세요. (프로그램 끄기는 아직 못 해요)', 5);
    case 'brief': return astSay(astBrief(a.id !== 'brief'), 20);
    case 'wrapup': chirp('happy'); return astSay(astWrap(), 15);
    case 'lotto': { var pool = []; for (var li = 1; li <= 45; li++) pool.push(li); var pk = []; while (pk.length < 6) pk.push(pool.splice(Math.floor(Math.random() * pool.length), 1)[0]); pk.sort(function (x, y) { return x - y; }); return astSay('이번 주 오목이 추천 번호! 🍀\n' + pk.join('  ') + '\n(재미로만 봐 주세요)', 10); }
    case 'rand': { var lo = Math.min(a.n, +a.x || a.n), hi = Math.max(a.n, +a.x || a.n); return astSay(lo + '~' + hi + ' 중에… ' + (lo + Math.floor(Math.random() * (hi - lo + 1))) + '! 🎲', 6); }
    case 'genpw': { var cs = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789!@#$%^&*', pw = ''; for (var pi = 0; pi < 16; pi++) pw += cs.charAt(Math.floor(Math.random() * cs.length)); N.clipSet(pw); return astSay('비밀번호를 만들어서 복사해 뒀어요. (저장은 안 해요)\n' + pw, 10); }
    case 'flash': return astSay('손전등은 휴대폰 오목이에서 켤 수 있어요!', 4);
    case 'alarm': { if (!/(오전|오후|아침|저녁|밤|낮|새벽)/.test(a.a)) a.a = a.a.replace(/(\d{1,2})\s*시/, function (m0, h) { return (+h >= 4 && +h <= 9 ? '오전 ' : '') + m0; }); var ap = parseWhen(a.a); if (!ap.hasTime) return astSay('몇 시에 알려 드릴까요? 예) 내일 7시 알람', 5); return { message: addTodo(a.a.replace(/(알람|모닝콜)\s*(좀\s*)?(맞춰|설정|해|켜|걸어|등록|맞춰\s*놔)?\s*(줘|주세요)?\s*$/, '') + ' 알려줘'), hide: true }; }
    case 'memodel': { var lm = Memos[0]; if (!lm) return astSay('지울 메모가 없어요.', 4); removeFrom(Memos, lm); saveMemos(); if (lm.img) N.deleteShot(lm.img); return astSay('마지막 메모를 지웠어요.\n· ' + String(lm.text).slice(0, 30), 5); }
    case 'noteadd': { var ln = /^[-·•]/.test(a.a.trim()) ? a.a.trim() : '- ' + a.a.trim(); savePad(PadText && PadText.trim() ? PadText.replace(/\s+$/, '') + '\n' + ln : ln); widgetCmd('show'); return astSay('바탕화면 메모장에 적었어요! 휴대폰에서도 보여요.', 5); }
    case 'notenew': { var nr = noteCmd('new', '', ''); if (nr && nr.id && a.a) noteCmd('save', nr.id, a.a); return { message: '새 메모장을 열었어요', hide: true }; }
    case 'noteshow': { widgetCmd('show'); Notes.forEach(function (n) { if (!n.open) noteCmd('open', n.id); }); return { message: Notes.length ? '메모장 ' + Notes.length + '개를 띄웠어요' : '바탕화면 메모를 띄웠어요', hide: true }; }
    case 'todoclean': { var n0 = Todos.length; Todos = Todos.filter(function (x) { return !x.done; }); saveTodos(); return astSay(n0 - Todos.length ? '완료한 할 일 ' + (n0 - Todos.length) + '개를 정리했어요 ✨' : '정리할 완료 항목이 없어요.', 5); }
    case 'tododone': { var td = astFindTodo(a.a); if (!td) return astSay("'" + a.a + "' 할 일을 못 찾았어요.", 4); if (td.done) return astSay("'" + td.title + "'은(는) 이미 끝낸 일이에요!", 4); var nx = completeTodo(td); saveTodos(); N.hearts(); chirp('done');
      var lf = Todos.filter(function (x) { return !x.done && x.due && dOnly(x.due) <= dOnly(now()); }).length;
      return astSay("'" + td.title + "' 완료! 👏" + (nx ? ' 다음은 ' + nx : '') + (lf ? ' 오늘 ' + lf + '개 남았어요.' : ' 오늘 할 일 다 끝냈어요!'), 6); }
    case 'tododel': { var tx = astFindTodo(a.a); if (!tx) return astSay("'" + a.a + "' 할 일을 못 찾았어요.", 4); removeFrom(Todos, tx); saveTodos(); return astSay("'" + tx.title + "'을(를) 지웠어요.", 4); }
    case 'todopri': { var tp2 = astFindTodo(a.a); if (!tp2) return astSay("'" + a.a + "' 할 일을 못 찾았어요.", 4); tp2.pri = true; saveTodos(); return astSay("'" + tp2.title + "'에 중요 표시했어요 ⭐", 4); }
    case 'todosnooze': { var ts2 = astFindTodo(a.a); if (!ts2) return astSay("'" + a.a + "' 할 일을 못 찾았어요.", 4); return astSay("'" + ts2.title + "' → " + astSnoozeTo(ts2, a.x) + '(으)로 미뤘어요.', 5); }
    case 'calc': { var kc = koCalc(a.a); if (!kc) return astSay('계산을 못 했어요. 예) 48000원 3명이서 나누면', 5); N.clipSet(kc.value); return astSay(kc.label + '\n(결과를 복사해 뒀어요)', 8); }
    case 'share': { N.clipSet(a.a); var sr = astResolve(a.x === '메일' ? '지메일' : a.x === '문자' || a.x === '메시지' ? '메시지' : a.x); if (sr && !sr.missing) { if (sr.url) N.open(sr.url); else if (sr.target) N.open(sr.target); } return astSay('글을 복사해 뒀어요. ' + a.x + '에 붙여넣기(⌘V) 해 주세요!', 5); }
    case 'copy': N.clipSet(a.a); return { message: '복사했어요 📋', hide: true };
    case 'sendto': {
      var stx = /^(방금|지금|아까)?\s*(복사한|복사해\s*둔)\s*(거|것|글|내용|주소|링크)?$/.test(a.a.trim()) ? (Clip[0] && Clip[0].text) : a.a;
      if (!stx) return astSay('복사한 글이 없어요.', 4);
      if (!gasReady()) return astSay('로그인해야 다른 기기로 보낼 수 있어요. (수첩 > 설정)', 5);
      dsSendClip(stx); chirp('done');
      return astSay('보냈어요! 휴대폰·다른 PC 오목이가 받으면 바로 복사돼요.', 5);
    }
    case 'chars': { var cc = a.a.trim(); return astSay(cc.length + '자예요 (공백 빼면 ' + cc.replace(/\s/g, '').length + '자).', 5); }
    case 'open': {
      var r = a.res || astResolve(a.a);
      if (!r) return { message: "'" + a.a + "' 을(를) 못 찾았어요", fail: true };
      if (r.missing) return { message: r.name + ' 이(가) 이 맥에 없어요. 설치돼 있는지 확인해 주세요.', fail: true };
      var ok = r.url ? N.open(r.url) : r.folder ? N.open(astFolderPath(r.folder)) : r.uri ? N.open(r.uri) : N.open(r.target);
      return ok ? { message: r.name + ' 여는 중...', hide: true } : { message: r.name + ' 을(를) 열지 못했어요', fail: true };
    }
  }
  return { message: '할 수 없는 동작이에요', fail: true };
}
function quickAction(text) {
  var t = text.trim(); if (!t) return null;
  var c = tryCalc(t) || tryDateCalc(t) || tryConvert(t); if (c) return c;
  if (t.charAt(0) !== '/') { var it = astUnderstand(t); if (it) return it; }
  else { var si = matchIntent(t); if (si && si.op === 'punch') return si; }
  var name = null, slash = false, m;
  if (t.charAt(0) === '/') { name = t.slice(1).trim(); slash = true; }
  else if ((m = /^(열기|실행)\s+(.+)$/.exec(t))) name = m[2].trim();
  else if ((m = /^(.+?)\s*(열어\s*줘?|열어\s*주세요|열기|실행해?\s*줘?|켜\s*줘)$/.exec(t))) name = m[1].trim();
  if (name === null) return null;
  if (!name) return { type: 'none', label: '바로가기·상용구 이름이나 명령을 적어 주세요' };
  var arg = 0, nm = name, am = /^(.+?)\s*(\d+)\s*(분)?$/.exec(name);
  if (am) { nm = am[1]; arg = +am[2]; }
  var i, j;
  if (slash) for (i = 0; i < Commands.length; i++) for (j = 0; j < Commands[i].keys.length; j++) if (norm(Commands[i].keys[j]) === norm(nm)) return cmdAction(Commands[i].id, arg);
  if (slash) { var sn = findItem(Snips, name); if (sn) return { type: 'snip', label: '상용구 · ' + sn.name, item: sn }; }
  var ln = findItem(Links, name); if (ln) return { type: 'open', label: '열기 · ' + ln.name, target: ln.target, name: ln.name };
  var al = AppAlias[norm(name)];
  var ap = findItem(getApps(), al || name); if (ap) return { type: 'open', label: '열기 · ' + ap.name, target: ap.target, name: ap.name };
  if (slash) {
    for (i = 0; i < Commands.length; i++) for (j = 0; j < Commands[i].keys.length; j++) if (norm(Commands[i].keys[j]).indexOf(norm(nm)) === 0) return cmdAction(Commands[i].id, arg);
    return { type: 'none', label: "'" + name + "' 을(를) 못 찾았어요" };
  }
  return null;
}
function actionHint(a) {
  switch (a.type) {
    case 'calc': case 'conv': return 'Enter: 결과 복사 · Esc 닫기';
    case 'date': return 'Enter: 날짜 복사 · Esc 닫기';
    case 'open': return 'Enter: 열기 · Esc 닫기';
    case 'snip': return Cfg.snipPaste ? 'Enter: 하던 창에 바로 붙여넣기' : 'Enter: 복사';
    case 'cmd': return 'Enter: 실행 · Esc 닫기';
    case 'intent': return ['chat', 'info', 'help'].indexOf(a.op) >= 0 ? 'Enter: 물어보기 · Esc 닫기' : 'Enter: 실행 · Esc 닫기';
  }
  return 'Esc 닫기';
}
function expandSnip(s) {
  var d = now();
  return s.split('{오늘}').join(ymd(d)).split('{내일}').join(ymd(addDays(d, 1))).split('{날짜}').join((d.getMonth() + 1) + '월 ' + d.getDate() + '일')
    .split('{요일}').join(WK[d.getDay()]).split('{시간}').join(hm(d));
}
function runAction(a, fromNotebook) {
  if (a.type === 'intent') { try { return runIntent(a, fromNotebook); } catch (e) { log('말로 시키기 오류: ' + e + ' ' + (e.stack || '')); return { message: '실행하지 못했어요', fail: true }; } }
  switch (a.type) {
    case 'none': return { message: a.label, fail: true };
    case 'calc': case 'conv': case 'date':
      return N.clipSet(a.value) ? { message: a.label + ' · 복사했어요' } : { message: a.label };
    case 'open':
      if (N.open(a.target)) return { message: a.name + ' 여는 중...', hide: true };
      return { message: a.name + ' 을(를) 열지 못했어요', fail: true };
    case 'snip':
      if (!N.clipSet(expandSnip(a.item.text))) return { message: '클립보드를 쓸 수 없어요', fail: true };
      if (!fromNotebook && Cfg.snipPaste) return { message: '', hide: true, paste: true };
      return { message: "상용구 '" + a.item.name + "' 복사했어요 (⌘V)", hide: !fromNotebook };
    case 'cmd':
      switch (a.id) {
        case 'focus': startFocus(a.arg); return { message: '', hide: true };
        case 'focusoff': stopFocus(); return { message: '집중 타이머를 껐어요', hide: true };
        case 'capture': startCapture(); return { message: '', hide: true };
        case 'dnd': return { message: setDnd('min', a.arg > 0 ? a.arg : 60), hide: true };
        case 'dndoff': return { message: setDnd('off', 0), hide: true };
        case 'clip': case 'tool': openNotebook('tool'); return { message: '', hide: true };
        case 'log': openNotebook('log'); return { message: '', hide: true };
        case 'weather': case 'nb': openNotebook('today'); return { message: '', hide: true };
        case 'set': openNotebook('set'); return { message: '', hide: true };
        case 'home': N.goHome(); return { message: '', hide: true };
      }
  }
  return { message: '할 수 없는 동작이에요', fail: true };
}

// ---------------- 상태 ----------------
var S = { events: [], unread: 0, mails: [], lastSync: null, syncError: null, nextSync: Date.now() + 3000, syncing: false,
  mailPrimed: false, seenMail: {}, alerted: {}, startedAt: Date.now(), chatterAt: Date.now() + (25 + Math.random() * 20) * 60000, tick: 0, syncLogged: false };
var UI = { toastId: 0, toast: null, nav: null, prefill: null, adding: false };
var Chatter = ['삐요~ 오늘도 잘하고 있어요.', '할 일 생기면 단축키로 불러서 적어 주세요.', '삐요삐요. 그냥 불러봤어요.',
  '저 쓰다듬어 주면 좋아해요. 마우스로 살살~', '빠른 입력에서 =1200*3 처럼 계산도 돼요.', '/집중 이라고 치면 집중 타이머가 시작돼요.'];
function bubble(text, secs, url) { N.bubble(String(text), secs === undefined ? 6 : secs, url || ''); }
function sendToast(t) { UI.toastId++; UI.toast = { id: UI.toastId, text: t }; }
function notify(t, secs) { sendToast(t); bubble(t, secs || 4); N.alert(25); }
function openNotebook(tab) { if (tab) UI.nav = tab; N.showNotebook(); }
function gasReady() { return String(Cfg.gasUrl || '').trim() !== '' && String(Cfg.account || '').trim() !== ''; }

// ---------------- 할 일 동작 ----------------
function addTodo(text) {
  var p = parseTodo(text), t = newTodo(p.title, p.due, p.hasTime), msg, when = formatWhen(p.due, p.hasTime);
  t.pri = p.pri; t.rep = p.rep; t.remind = p.remind;
  Todos.push(t); saveTodos();
  if (t.remind) msg = when + '에 알려드릴게요 · ' + p.title;
  else {
    var ex = []; if (when) ex.push(when); if (p.rep) ex.push(formatRep(p.rep)); if (p.pri) ex.push('중요');
    msg = '할 일에 적었어요 · ' + p.title + (ex.length ? ' (' + ex.join(' · ') + ')' : '');
  }
  bubble(msg, 3); N.alert(25);
  return msg;
}
function addMemo(text, silent) {
  var clean = text.replace(/^\s*(메모|memo)(\s*[:：]\s*|\s+)/, '').trim();
  if (!clean) return '메모 내용이 비어 있어요.';
  Memos.unshift({ id: uid(), text: clean, created: now(), img: '' }); saveMemos();
  addJournal('memo', clean.length > 60 ? clean.slice(0, 57) + '...' : clean);
  if (!silent) { bubble('메모해 뒀어요!', 3); N.alert(20); }
  return '메모해 뒀어요';
}
function completeTodo(t) {
  t.done = true; t.doneAt = now();
  addJournal('done', t.title, t.id);
  if (t.rep) {
    var today = dOnly(now()), base = t.due ? addDays(dOnly(t.due), 1) : addDays(today, 1);
    if (base <= today) base = addDays(today, 1);
    var nd = nextRepDate(t.rep, base), due = (t.hasTime && t.due) ? atTime(nd, t.due.getHours(), t.due.getMinutes()) : nd;
    var n = newTodo(t.title, due, t.hasTime); n.pri = t.pri; n.rep = t.rep; Todos.push(n);
    return formatWhen(due, t.hasTime);
  }
  return null;
}
function snoozeTodo(t, to) {
  var nw = now(), today = dOnly(nw), d;
  if (to === '1h') { t.due = addMin(nw, 60); t.hasTime = true; }
  else {
    d = to === 'nextweek' ? addDays(today, 7 - ((today.getDay() + 6) % 7)) : addDays(today, 1);
    t.due = (t.hasTime && t.due) ? atTime(d, t.due.getHours(), t.due.getMinutes()) : d;
  }
  t.notified = false;
  return formatWhen(t.due, t.hasTime);
}
function pushOverdue() {
  var today = dOnly(now()), nw = now(), late = Todos.filter(function (t) { return !t.done && t.due && dOnly(t.due) <= today && (dOnly(t.due) < today || !t.hasTime || t.due < nw); });
  late.forEach(function (t) { var d = addDays(today, 1); t.due = t.hasTime ? atTime(d, t.due.getHours(), t.due.getMinutes()) : d; t.notified = false; });
  saveTodos();
  return late.length ? '할 일 ' + late.length + '개를 내일로 옮겼어요' : '옮길 할 일이 없어요';
}
function byId(list, id) { for (var i = 0; i < list.length; i++) if (list[i].id === id) return list[i]; return null; }
function removeFrom(list, x) { var i = list.indexOf(x); if (i >= 0) list.splice(i, 1); }

// ---------------- 방해 금지 ----------------
var F = { on: false, mode: 'focus', endAt: 0, startAt: 0, min: 25 };
// 효과음 (짹짹): res/sounds/chirp_<이름>.wav, 방해 금지·회의 중엔 쉼
var SndAt = {};
function chirp(n) {
  if (!Cfg.sound || quietReason()) return;
  var t = Date.now(); if (SndAt[n] && t - SndAt[n] < 2000) return; SndAt[n] = t;
  N.sound(n);
}
function quietReason() {
  var nw = now();
  if (F.on && F.mode === 'focus') return '집중 중';
  var u = toDate(Cfg.dndUntil); if (u && u > nw) return formatWhen(u, true) + '까지 조용히';
  if (Cfg.dndFrom && Cfg.dndTo) {
    var a = parseHm(Cfg.dndFrom, 22), b = parseHm(Cfg.dndTo, 8), tod = minsOfDay(nw);
    var inn = a <= b ? (tod >= a && tod < b) : (tod >= a || tod < b);
    if (inn) return Cfg.dndFrom + '~' + Cfg.dndTo + ' 방해 금지 시간';
  }
  if (Cfg.dndMeeting) {
    for (var i = 0; i < S.events.length; i++) { var e = S.events[i]; if (!e.allDay && e.start <= nw && e.end > nw) return '회의 중 · ' + e.title; }
  }
  return null;
}
function isQuiet() { return !!quietReason(); }
function setDnd(op, min) {
  if (op === 'off') { Cfg.dndUntil = ''; saveSettings(); return '방해 금지를 껐어요'; }
  if (op === 'morning') { Cfg.dndUntil = atTime(addDays(now(), 1), 8, 30).toISOString(); saveSettings(); return '내일 아침 8시 30분까지 조용히 있을게요'; }
  var mn = Math.max(5, Math.min(600, min || 60)); Cfg.dndUntil = addMin(now(), mn).toISOString(); saveSettings();
  return mn + '분 동안 조용히 있을게요';
}

// ---------------- 집중 타이머 ----------------
function startFocus(min) {
  if (!(min > 0)) min = Cfg.focusMin;
  min = Math.max(1, Math.min(180, min));
  N.wake();
  F.on = true; F.mode = 'focus'; F.min = min; F.startAt = Date.now(); F.endAt = Date.now() + min * 60000;
  bubble(min + '분 집중 시작! 끝나면 알려드릴게요.', 3); N.alert(25);
  tickFocus();
}
function stopFocus() {
  if (F.on && F.mode === 'focus') { var mins = Math.floor((Date.now() - F.startAt) / 60000); if (mins >= 5) addJournal('focus', '집중 ' + mins + '분 (중간에 멈춤)', '', mins); }
  F.on = false; N.pill('', '');
}
function focusToday() { var t = now(); return Journal.filter(function (e) { return e.type === 'focus' && sameDay(e.at, t); }).length; }
function tickFocus() {
  if (!F.on) return;
  var left = Math.max(0, Math.round((F.endAt - Date.now()) / 1000));
  N.pill((F.mode === 'focus' ? '집중 ' : '휴식 ') + Math.floor(left / 60) + ':' + pad(left % 60), F.mode);
  if (left > 0) return;
  if (F.mode === 'focus') {
    addJournal('focus', '집중 ' + F.min + '분', '', F.min);
    F.mode = 'break'; F.startAt = Date.now(); F.endAt = Date.now() + Cfg.breakMin * 60000;
    N.wake(); bubble('집중 ' + F.min + '분 끝! 수고했어요. (오늘 ' + focusToday() + '번째)\n' + Cfg.breakMin + '분 쉬었다가 해요.', 12);
    N.alert(60); chirp('happy');
  } else {
    F.on = false; N.pill('', '');
    N.wake(); bubble('쉬는 시간 끝!\n다시 집중하려면 이 말풍선을 눌러요.', 0, 'omoki:focus');
    N.alert(40); chirp('alert');
  }
}

// ---------------- 클립보드 · 캡처 ----------------
var Clip = [];
function onClip(text) {
  if (!Cfg.clipHistory || !text || !text.trim() || text.length > 10000) return;
  Clip = Clip.filter(function (c) { return c.text !== text; });
  Clip.unshift({ id: uid(), text: text, at: now() });
  if (Clip.length > 30) Clip.length = 30;
}
function startCapture() {
  N.hideQuick(); N.hideNotebook();
  if (!N.capture()) bubble('캡처 도구를 열지 못했어요. ⌘⇧4 로 캡처해 주세요.', 5);
}
function onCapture(name) {
  Memos.unshift({ id: uid(), text: '화면 캡처', created: now(), img: name }); saveMemos();
  addJournal('memo', '화면 캡처', name);
  N.wake(); bubble('캡처했어요! 클립보드에 복사했고 메모에도 붙였어요.\n(⌘V 로 붙여넣기 · 말풍선 누르면 보기)', 5, 'omoki:tab:memo'); N.alert(25);
}

// ---------------- 쓰다듬기 ----------------
var PetLines = ['삐요~♥', '기분 좋아요!', '헤헤, 간지러워요', '더 쓰다듬어 주세요~', '삐요삐요♥', '포근해요...'];
function bond(n) { return n >= 150 ? '베프' : n >= 50 ? '단짝' : n >= 10 ? '친해지는 중' : '알아가는 중'; }
function pet() {
  var before = bond(Cfg.affection); Cfg.affection = (Cfg.affection || 0) + 1;
  var tk = ymd(now()), first = Cfg.petDate !== tk; Cfg.petDate = tk; saveSettings();
  N.hearts();
  var after = bond(Cfg.affection);
  bubble(after !== before ? "우리 이제 '" + after + "' 사이예요! 삐요♥" : first ? '오늘 처음 쓰다듬어 줬어요! 고마워요♥' : rnd(PetLines), 3);
  N.alert(20); chirp('happy');
}

// ---------------- 받아오기 (날씨·환율) ----------------
var FetchPending = {}, FetchDone = {};
function startFetch(key, url) { if (FetchPending[key]) return; FetchPending[key] = true; N.fetch(url, key); }
function onFetch(key, ok, text) { FetchPending[key] = false; FetchDone[key] = { ok: !!ok, text: String(text || '') }; }
function pollFetch(key) { var r = FetchDone[key]; if (r) delete FetchDone[key]; return r || null; }

var CityTable = { '서울': [37.5665, 126.978], '잠실': [37.5133, 127.1001], '송파': [37.5145, 127.1059], '강남': [37.4979, 127.0276], '판교': [37.3947, 127.1112], '성수': [37.5446, 127.0557],
  '여의도': [37.5219, 126.9245], '부산': [35.1796, 129.0756], '인천': [37.4563, 126.7052], '대구': [35.8714, 128.6014], '대전': [36.3504, 127.3845], '광주': [35.1595, 126.8526],
  '울산': [35.5384, 129.3114], '세종': [36.48, 127.289], '수원': [37.2636, 127.0286], '성남': [37.42, 127.1267], '고양': [37.6584, 126.832], '용인': [37.2411, 127.1776],
  '창원': [35.228, 128.6811], '청주': [36.6424, 127.489], '전주': [35.8242, 127.148], '천안': [36.8151, 127.1139], '포항': [36.019, 129.3435], '제주': [33.4996, 126.5312],
  '춘천': [37.8813, 127.7298], '강릉': [37.7519, 128.8761], '원주': [37.3422, 127.9202], '김포': [37.6153, 126.7156], '하남': [37.5393, 127.2147], '구리': [37.5943, 127.1296], '남양주': [37.636, 127.2165] };
var Wx = { cur: null, pm10: null, pm25: null, at: null, err: null, nextTry: Date.now() + 15000 };
function wxText(c) {
  if (c === 0) return '맑음'; if (c <= 2) return '구름 조금'; if (c === 3) return '흐림'; if (c === 45 || c === 48) return '안개';
  if (c >= 51 && c <= 57) return '이슬비'; if (c >= 61 && c <= 67) return '비'; if (c >= 71 && c <= 77) return '눈';
  if (c >= 80 && c <= 82) return '소나기'; if (c === 85 || c === 86) return '눈 소나기'; if (c >= 95) return '뇌우'; return '흐림';
}
function pmGrade(v, fine) {
  if (v === null || v === undefined) return '';
  var lim = fine ? [15, 35, 75] : [30, 80, 150];
  return v <= lim[0] ? '좋음' : v <= lim[1] ? '보통' : v <= lim[2] ? '나쁨' : '매우 나쁨';
}
function weatherLine(tomorrow) {
  var c = Wx.cur; if (!c) return null;
  if (tomorrow) { var l = '내일 ' + wxText(c.tCode) + ' ' + Math.round(c.tMax) + '°/' + Math.round(c.tMin) + '°'; if (c.tRain >= 50) l += ' · 비 올 확률 ' + c.tRain + '%'; return l; }
  var s = Cfg.city + ' ' + wxText(c.code) + ' ' + Math.round(c.temp) + '° (최고 ' + Math.round(c.max) + '° / 최저 ' + Math.round(c.min) + '°)';
  var g = pmGrade(Wx.pm10, false); if (g) s += ' · 미세먼지 ' + g;
  return s;
}
function tickNet() {
  var r = pollFetch('rates');
  if (r) {
    if (r.ok) { try { var d = JSON.parse(r.text), h = {}; ['USD', 'KRW', 'JPY', 'EUR', 'CNY', 'GBP'].forEach(function (k) { h[k] = +d.rates[k]; }); if (h.KRW > 0) { Rates.r = h; Rates.at = now(); saveJson('rates.json', { at: Rates.at.toISOString(), rates: h }); } } catch (e) { log('환율 읽기 실패: ' + e); } }
    else log('환율 받기 실패: ' + r.text);
  }
  if (!Cfg.weatherOn) return;
  var nw = Date.now(), g = pollFetch('geo');
  if (g) {
    var ok = false;
    if (g.ok) { try { var x = (JSON.parse(g.text).results || [])[0]; if (x && x.latitude) { Cfg.lat = x.latitude; Cfg.lon = x.longitude; Cfg.geoCity = Cfg.city; saveSettings(); ok = true; Wx.nextTry = nw; } } catch (e) { } }
    if (!ok) { Wx.err = "'" + Cfg.city + "' 위치를 찾지 못했어요"; Wx.nextTry = nw + 30 * 60000; }
  }
  var w = pollFetch('wx');
  if (w) {
    if (w.ok) {
      try {
        var dw = JSON.parse(w.text), cu = dw.current, dy = dw.daily;
        Wx.cur = { temp: cu.temperature_2m, feel: cu.apparent_temperature, code: cu.weather_code, max: dy.temperature_2m_max[0], min: dy.temperature_2m_min[0], rain: dy.precipitation_probability_max[0] || 0,
          tCode: dy.weather_code[1], tMax: dy.temperature_2m_max[1], tMin: dy.temperature_2m_min[1], tRain: dy.precipitation_probability_max[1] || 0 };
        Wx.at = now(); Wx.err = null;
      } catch (e) { Wx.err = '날씨 정보를 읽지 못했어요'; log('날씨 읽기 실패: ' + e); }
    } else { Wx.err = '날씨를 받아오지 못했어요 (인터넷 확인)'; Wx.nextTry = nw + 10 * 60000; log('날씨 받기 실패: ' + w.text); }
  }
  var a = pollFetch('air');
  if (a && a.ok) { try { var da = JSON.parse(a.text); Wx.pm10 = da.current.pm10; Wx.pm25 = da.current.pm2_5; } catch (e) { } }
  if (nw >= Wx.nextTry) {
    var city = String(Cfg.city || '').trim() || '서울';
    if (Cfg.geoCity !== city || !Cfg.lat) {
      var key = city.replace(/(특별시|광역시|특별자치시|특별자치도|시|구)$/, '');
      var hit = CityTable[city] || CityTable[key];
      if (hit) { Cfg.lat = hit[0]; Cfg.lon = hit[1]; Cfg.geoCity = city; saveSettings(); }
      else { startFetch('geo', 'https://geocoding-api.open-meteo.com/v1/search?count=1&language=ko&name=' + encodeURIComponent(city)); Wx.nextTry = nw + 30000; return; }
    }
    var lat = (+Cfg.lat).toFixed(4), lon = (+Cfg.lon).toFixed(4);
    startFetch('wx', 'https://api.open-meteo.com/v1/forecast?latitude=' + lat + '&longitude=' + lon + '&current=temperature_2m,apparent_temperature,weather_code&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max&timezone=Asia%2FSeoul&forecast_days=2');
    startFetch('air', 'https://air-quality-api.open-meteo.com/v1/air-quality?latitude=' + lat + '&longitude=' + lon + '&current=pm10,pm2_5&timezone=Asia%2FSeoul');
    Wx.nextTry = nw + 30 * 60000;
  }
}

// ---------------- PC 상태 ----------------
var PC = { bat: null, plugged: true, batWarn: 100, diskFree: null, diskTotal: null, net: true, netDown: 0 };
function checkPC() {
  var s; try { s = JSON.parse(N.sys()); } catch (e) { return; }
  PC.bat = s.bat; PC.plugged = !!s.plugged; PC.diskFree = s.diskFree; PC.diskTotal = s.diskTotal;
  if (s.bat !== null && s.bat !== undefined) {
    if (PC.plugged) PC.batWarn = 100;
    else if (Cfg.pcAlert) {
      var lvls = [20, 10];
      for (var i = 0; i < lvls.length; i++) {
        if (s.bat <= lvls[i] && PC.batWarn > lvls[i]) { PC.batWarn = lvls[i]; N.wake(); bubble('배터리가 ' + s.bat + '% 남았어요. 충전기를 꽂아 주세요!', 10); N.alert(40); chirp('oops'); break; }
      }
    }
  }
  if (PC.diskFree !== null && PC.diskTotal) {
    var gb = PC.diskFree / 1073741824, tk = ymd(now());
    if (Cfg.pcAlert && (gb < 10 || PC.diskFree / PC.diskTotal < 0.07) && Cfg.diskWarnDate !== tk) {
      Cfg.diskWarnDate = tk; saveSettings();
      bubble('디스크 남은 공간이 ' + gb.toFixed(1) + 'GB 밖에 없어요.\n다운로드 폴더나 휴지통을 비워 보세요.', 12); N.alert(40);
    }
  }
  if (s.net) { if (!PC.net && Cfg.pcAlert) bubble('인터넷이 다시 연결됐어요!', 4); PC.net = true; PC.netDown = 0; }
  else { PC.netDown++; if (PC.netDown === 2) { PC.net = false; if (Cfg.pcAlert) { N.wake(); bubble('인터넷 연결이 끊겼어요. 와이파이를 확인해 주세요.', 10); N.alert(40); } } }
}

// ---------------- 하루 루틴 · 건강 · 백업 ----------------
var Hl = { stretch: Date.now() + Math.max(1, Cfg.stretchMin) * 60000, water: Date.now() + Math.max(1, Cfg.waterMin) * 60000, eye: Date.now() + Math.max(1, Cfg.eyeMin) * 60000, away: false };
var HlMsg = { stretch: '앉은 지 꽤 됐어요! 어깨랑 목 한 번 쭉 펴요.', water: '물 한 잔 마실 시간이에요! 삐요~', eye: '잠깐 눈 쉬어요. 20초만 먼 곳을 바라봐요.' };
function checkLife() {
  var nw = now(), ms = Date.now(), idle = N.idleMs(), quiet = isQuiet(), busyBird = N.isHome() || N.bubbleVisible() || N.isHidden();
  if (idle > 5 * 60000) Hl.away = true;
  else if (Hl.away) { Hl.away = false; ['stretch', 'water', 'eye'].forEach(function (k) { Hl[k] = ms + Math.max(1, Cfg[k + 'Min']) * 60000; }); }
  if (!Hl.away) {
    var ks = ['stretch', 'water', 'eye'];
    for (var i = 0; i < ks.length; i++) {
      var k = ks[i], iv = Cfg[k + 'Min'];
      if (!(iv > 0) || ms < Hl[k]) continue;
      if (quiet || busyBird) { Hl[k] = ms + 5 * 60000; continue; }
      bubble(HlMsg[k], 8); N.alert(30); Hl[k] = ms + iv * 60000; break;
    }
  }
  var tk = ymd(nw), lt = parseHm(Cfg.lunchTime, 11.83), tod = minsOfDay(nw), wd = nw.getDay();
  if (Cfg.lunchOn && wd >= 1 && wd <= 5 && tod >= lt && tod < lt + 40 && Cfg.lunchDate !== tk && !quiet && !N.bubbleVisible() && idle < 120000) {
    Cfg.lunchDate = tk; saveSettings();
    N.wake(); bubble(rnd(['점심시간이에요! 맛있게 드세요 삐요~', '배고프죠? 점심 먹고 와요!', '점심 먹을 시간! 오늘 메뉴는 뭐예요?']), 8); N.alert(40);
  }
  if ((nw.getHours() >= 22 || nw.getHours() < 4) && idle < 60000 && !N.bubbleVisible() && !quiet) {
    var nk = nw.getHours() < 4 ? ymd(addDays(nw, -1)) : tk;
    if (Cfg.nightDate !== nk) { Cfg.nightDate = nk; saveSettings(); N.wake(); bubble('하암... 벌써 밤 늦었어요. 오늘은 여기까지 하고 쉬어요!', 8); }
  }
  N.seasonCheck();
  var last = toDate(Cfg.backupAt);
  if (!last || nw - last >= 7 * 86400000) { Cfg.backupAt = nw.toISOString(); saveSettings(); try { newBackup('backup', false); } catch (e) { log('자동 백업 실패: ' + e); } }
}

// ---------------- 기록 · 통계 · 내보내기 ----------------
var JType = { done: '완료', memo: '메모', focus: '집중', event: '일정', remind: '알림' };
function dayLabel(d) {
  var dd = dayDiff(d, now()), base = (d.getMonth() + 1) + '월 ' + d.getDate() + '일 ' + WK[d.getDay()] + '요일';
  return dd === 0 ? '오늘 · ' + base : dd === 1 ? '내일 · ' + base : base;
}
function sumN(arr) { var s = 0; arr.forEach(function (e) { s += e.n || 0; }); return s; }
function logData() {
  var today = dOnly(now()), lim = addDays(today, -30), byDay = {}, order = [];
  for (var i = 0; i < Journal.length; i++) {
    var e = Journal[i]; if (e.at < lim) break;
    var k = ymd(e.at); if (!byDay[k]) { byDay[k] = []; order.push(k); }
    byDay[k].push({ time: hm(e.at), type: e.type, typeName: JType[e.type], text: e.text });
  }
  var days = order.map(function (k) { var p = k.split('-'); return { date: k, label: dayLabel(new Date(+p[0], +p[1] - 1, +p[2])), items: byDay[k] }; });
  var mon = addDays(today, -((today.getDay() + 6) % 7)), m1 = new Date(today.getFullYear(), today.getMonth(), 1), st = {};
  [['week', mon], ['month', m1]].forEach(function (p) {
    var es = Journal.filter(function (e) { return e.at >= p[1]; }), f = function (t) { return es.filter(function (e) { return e.type === t; }); };
    st[p[0]] = { done: f('done').length, memo: f('memo').length, event: f('event').length, focus: f('focus').length, focusMin: sumN(f('focus')) };
  });
  var last7 = [];
  for (var j = 6; j >= 0; j--) {
    var d = addDays(today, -j), es2 = Journal.filter(function (e) { return sameDay(e.at, d); });
    last7.push({ label: WK[d.getDay()], date: (d.getMonth() + 1) + '/' + d.getDate(), done: es2.filter(function (e) { return e.type === 'done'; }).length, focus: es2.filter(function (e) { return e.type === 'focus'; }).length });
  }
  return { ok: true, days: days, stats: st, last7: last7, affection: Cfg.affection, bond: bond(Cfg.affection) };
}
function monthText() {
  var nw = now(), m1 = new Date(nw.getFullYear(), nw.getMonth(), 1);
  var es = Journal.filter(function (e) { return e.at >= m1; }).slice().reverse();
  var out = [nw.getFullYear() + '년 ' + (nw.getMonth() + 1) + '월 업무일지'], cur = '';
  es.forEach(function (e) {
    var k = (e.at.getMonth() + 1) + '/' + e.at.getDate() + '(' + WK[e.at.getDay()] + ')';
    if (k !== cur) { out.push(''); out.push('[' + k + ']'); cur = k; }
    out.push('- [' + JType[e.type] + '] ' + e.text);
  });
  var f = function (t) { return es.filter(function (e) { return e.type === t; }); };
  out.push(''); out.push('합계: 끝낸 일 ' + f('done').length + '개 · 일정 ' + f('event').length + '개 · 메모 ' + f('memo').length + '개 · 집중 ' + sumN(f('focus')) + '분');
  return out.join('\n');
}
function csv(rows) {
  return '﻿' + rows.map(function (r) { return r.map(function (v) { v = String(v === null || v === undefined ? '' : v); return '"' + v.replace(/"/g, '""') + '"'; }).join(','); }).join('\r\n');
}
function newBackup(dir, withCsv) {
  var files = {};
  ['todos.json', 'memos.json', 'journal.json', 'links.json', 'snippets.json', 'settings.json'].forEach(function (f) { var s = N.readFile(f); if (s) files[f] = s; });
  if (withCsv) {
    files['todos.csv'] = csv([['제목', '날짜', '반복', '중요', '완료']].concat(Todos.map(function (t) { return [t.title, formatWhen(t.due, t.hasTime), formatRep(t.rep), t.pri ? 'O' : '', t.done ? 'O' : '']; })));
    files['memos.csv'] = csv([['작성', '내용']].concat(Memos.map(function (m) { return [ymd(m.created) + ' ' + hm(m.created), m.text]; })));
    files['journal.csv'] = csv([['시각', '종류', '내용']].concat(Journal.map(function (e) { return [ymd(e.at) + ' ' + hm(e.at), JType[e.type], e.text]; })));
  }
  var d = now(), stamp = '' + d.getFullYear() + pad(d.getMonth() + 1) + pad(d.getDate()) + '_' + pad(d.getHours()) + pad(d.getMinutes());
  return N.makeZip(dir, 'Omoki_backup_' + stamp + '.zip', JSON.stringify(files), withCsv ? 0 : 8);
}

// ---------------- 구글 연결 (오목이 안의 숨은 브라우저. 예전 앱이면 크롬 연결 도우미) ----------------
var Bridge = { queue: [], inflight: {}, nextId: 0, session: uid(), lastSeen: 0, launchedAt: 0, authOpened: false, loginWarned: false };
var Login = { open: false, id: '', err: '', chrome: false };
function hasLink() { return typeof N.linkRun === 'function' && Cfg.linkMode !== 'chrome'; }
function gasToken() { var t = N.secretGet('gastoken'); if (!t || t.length < 32) { t = uid() + uid(); N.secretSet('gastoken', t); } return t; }
function sendGas(kind, params, ctx) {
  var base = String(Cfg.gasUrl || '').trim(); if (!base) return false;
  var q = 'action=' + (['add', 'ping', 'data', 'up', 'imgget'].indexOf(kind) >= 0 ? kind : 'sync') + '&token=' + encodeURIComponent(gasToken());
  if (params) for (var k in params) q += '&' + k + '=' + encodeURIComponent(String(params[k]));
  var id = ++Bridge.nextId;
  var url = base + (base.indexOf('?') >= 0 ? '&' : '?') + q;
  Bridge.inflight[id] = { kind: kind, ctx: ctx, at: Date.now() };
  if (kind === 'sync') S.syncing = true;
  if (hasLink()) { N.linkRun(String(id), url); return true; }
  Bridge.queue.push({ cmd: 'gas', id: id, url: url });
  ensureBridge();
  return true;
}
function sendGasUrl(kind, url, ctx) {
  var id = ++Bridge.nextId;
  Bridge.inflight[id] = { kind: kind, ctx: ctx, at: Date.now() };
  if (hasLink()) { N.linkRun(String(id), url); return true; }
  Bridge.queue.push({ cmd: 'gas', id: id, url: url }); ensureBridge(); return true;
}
function hmMin(n) { return Math.floor(n / 60) + ':' + ('0' + (n % 60)).slice(-2); }
// 직원 출근부 응답 → 오목이 말
function punchMsg(id, d) {
  var sn = /^조/.test(d.shift) ? '조출' : /^후/.test(d.shift) ? '후출' : /^출/.test(d.shift) ? '일반 근무' : d.shift;
  var shift = d.shift ? '오늘 ' + sn + (d.start != null ? ' (' + hmMin(d.start) + '~' + hmMin(d.end) + (d.duty ? ', 당직' : '') + ')' : '') : '오늘은 근무표에 근무가 없어요';
  if (id === 'shift_today') {
    var b = d.before;
    return shift + '\n' + (b ? (b.state === 'on' ? '· ' + b.at + ' 출근 기록돼 있어요' : '· ' + b.at + ' 퇴근 기록돼 있어요') : '· 아직 출근 기록 전이에요 (/출근)');
  }
  if (d.already) return d.state === '출근' ? '이미 ' + (d.before && d.before.at) + '에 출근 기록돼 있어요 👍' : '이미 ' + (d.before && d.before.at) + '에 퇴근 기록돼 있어요.';
  if (d.early) return '퇴근 시각(' + hmMin(d.end) + ')까지 ' + (d.early >= 60 ? Math.floor(d.early / 60) + '시간 ' : '') + (d.early % 60) + '분 남았어요.\n그래도 기록하려면 "그래도 퇴근"이라고 말해 주세요.';
  if (!d.done) return '출근부에 적지 못했어요.';
  var at = (d.att && d.att.at) || hmMin(d.now);
  if (d.state === '출근') {
    var tail = '';
    if (d.start != null) { var df = d.start - d.now; tail = df >= 0 ? ' · 시작까지 ' + df + '분 여유 있어요' : ' · 시작 시각보다 ' + (-df) + '분 늦었어요'; }
    return '출근 기록했어요 ✅ ' + at + tail + '\n' + shift;
  }
  return '퇴근 기록했어요 👋 ' + at + '\n오늘도 수고 많았어요!';
}
function startSync() { if (S.syncing || !gasReady()) return; sendGas('sync', null, null); }
function ensureBridge() {
  var n = Date.now();
  if (n - Bridge.lastSeen < 45000 || n - Bridge.launchedAt < 40000) return;
  Bridge.launchedAt = n;
  var err = N.ensureBridge('http://127.0.0.1:' + N.port() + '/bridge?k=' + N.key() + '&mode=bridge&s=' + Bridge.session);
  if (err) S.syncError = err;
}
function bridgePop() { Bridge.lastSeen = Date.now(); var c = Bridge.queue.shift(); return c ? JSON.stringify(c) : ''; }
function openGasAuth() { var u = String(Cfg.gasUrl || '').trim(); if (u) N.openBrowser(u + (u.indexOf('?') >= 0 ? '&' : '?') + 'action=ping'); }
// 숨은 브라우저 결과: 마지막 주소의 host, 화면 글자(JSON), 오류
function onLinkResult(id, host, body, err) {
  var f = Bridge.inflight[id]; if (!f) return;
  delete Bridge.inflight[id];
  var r;
  if (err) r = { ok: false, code: 'gas', error: '연결 실패: ' + err };
  else {
    var d = null, i1 = body.indexOf('{'), i2 = body.lastIndexOf('}');
    if (i1 >= 0 && i2 > i1 && !/^accounts\./.test(host)) { try { d = JSON.parse(body.substring(i1, i2 + 1)); } catch (e) { } }
    if (d && d.ok !== undefined) r = d.ok ? { ok: true, data: d } : { ok: false, code: String(d.code || ''), error: String(d.error || '') };
    else if (/^accounts\.google\.com/.test(host)) r = { ok: false, code: 'login', error: '구글 로그인이 풀렸어요. 수첩 > 설정에서 다시 로그인해 주세요.' };
    else { r = { ok: false, code: 'login', error: '구글 연결 권한을 다시 확인해야 해요. 수첩 > 설정에서 다시 로그인해 주세요.' }; log('연결 응답 이상: ' + host + ' ' + String(body).slice(0, 120).replace(/\s+/g, ' ')); }
  }
  handleGas(f.kind, f.ctx, r);
}
// ---- 로그인: 관리자가 준 아이디 → 회사 구글 계정 로그인 창 → 연결 완료 ----
function loginUrl(id, token) { var b = String(Cfg.gasUrl || '').trim(); return b + (b.indexOf('?') >= 0 ? '&' : '?') + 'page=login&os=mac&id=' + encodeURIComponent(id) + '&token=' + encodeURIComponent(token); }
function startLogin(id, browser) {
  id = String(id || '').trim().toLowerCase();
  if (!/^[a-z0-9][a-z0-9_.-]{1,31}$/.test(id)) return { ok: false, message: '아이디를 확인해 주세요. (영문·숫자)' };
  if (!String(Cfg.gasUrl || '').trim()) return { ok: false, message: '연결 주소가 없어요. 관리자에게 문의해 주세요.' };
  var token = uid() + uid(); N.secretSet('gastoken', token);
  Login.id = id; Login.err = ''; Login.chrome = false;
  if (!browser && typeof N.openLogin === 'function') { Cfg.linkMode = ''; Login.open = true; N.openLogin(loginUrl(id, token)); return { ok: true, message: '열린 창에서 회사 구글 계정으로 로그인해 주세요' }; }
  // 예전 앱: 브라우저에서 로그인
  Login.chrome = true; Cfg.account = id; Cfg.accountName = ''; Cfg.accountEmail = ''; Cfg.linkMode = 'chrome'; saveSettings(); N.configChanged();
  N.openBrowser(loginUrl(id, token)); S.syncing = false; S.syncError = null; S.nextSync = Date.now() + 20000;
  return { ok: true, message: '브라우저에서 회사 구글 계정으로 로그인해 주세요' };
}
function onLoginTitle(t) {
  t = String(t || '');
  if (t.indexOf('OMOKI_OK|') === 0) {
    var p = t.split('|');
    Login.open = false; Login.err = '';
    Cfg.account = Login.id; Cfg.accountEmail = p[1] || ''; Cfg.accountName = p[2] || ''; saveSettings(); N.configChanged();
    S.syncing = false; S.syncError = null; S.nextSync = Date.now(); Bridge.loginWarned = false;
    S.events = []; S.mails = []; S.unread = 0; S.mailPrimed = false;
    log('로그인 완료: ' + Cfg.account + ' (' + Cfg.accountEmail + ')');
    notify('로그인했어요! ' + (Cfg.accountName ? Cfg.accountName + '님' : Cfg.account) + '\n캘린더·메일을 가져올게요.', 6); chirp('hello');
    return true;
  }
  if (t.indexOf('OMOKI_ERR|') === 0 && Login.err !== t) { Login.err = t; sendToast(t.substring(10)); }
  return false;
}
function signOut() {
  if (typeof N.closeLogin === 'function') N.closeLogin();
  Login.open = false; Cfg.account = ''; Cfg.accountName = ''; Cfg.accountEmail = ''; Cfg.linkMode = ''; saveSettings(); N.configChanged();
  N.secretSet('gastoken', '');
  S.events = []; S.mails = []; S.unread = 0; S.syncError = null; S.lastSync = null; S.syncing = false;
  DS.rev = 0; DS.busy = false; DS.seen = null; DS.dirty = {}; dsSave();
  Bridge.queue = []; Bridge.inflight = {};
}
function checkBridge() {
  for (var id in Bridge.inflight) {
    var f = Bridge.inflight[id];
    if (Date.now() - f.at > 120000) { delete Bridge.inflight[id]; handleGas(f.kind, f.ctx, { ok: false, code: 'timeout', error: '구글 연결 도우미가 응답하지 않아요. (크롬 실행 확인)' }); }
  }
}
function handleGas(kind, ctx, r) {
  var err = null;
  if (kind === 'punch') {
    if (!r.ok) { chirp('oops'); bubble('출근부에 연결하지 못했어요.\n' + String(r.error || ''), 8); N.alert(30); return; }
    var pm = punchMsg(ctx.id, r.data); chirp(r.data.done ? 'done' : 'happy'); N.wake(); bubble(pm, 10); N.alert(30); return;
  }
  if (!r.ok) {
    err = String(r.error || '연결 오류');
    if (r.code === 'login' || r.code === 'relogin' || r.code === 'stopped') {
      if (Login.chrome && r.code === 'login' && !hasLink()) err = '브라우저에서 회사 구글 계정 로그인을 마쳐 주세요.';
      if (!Bridge.loginWarned) { Bridge.loginWarned = true; bubble('구글 연결이 끊겼어요.\n' + err + '\n(눌러서 설정 열기)', 0, 'omoki:tab:set'); N.alert(40); chirp('oops'); }
    }
  }
  if (kind === 'sync') {
    S.syncing = false;
    if (!err) {
      if (S.syncError && Bridge.loginWarned) notify('구글 캘린더랑 지메일에 다시 연결됐어요!', 5);
      Bridge.loginWarned = false;
      if (r.data && r.data.user && !Cfg.accountEmail) { Cfg.accountEmail = String(r.data.user); Cfg.accountName = String(r.data.name || ''); saveSettings(); }
      applySync(r.data);
      if (!S.syncLogged) { S.syncLogged = true; log('구글 연결 성공: 일정 ' + S.events.length + '개, 안 읽은 메일 ' + S.unread + '통'); }
    } else {
      var lg = r.code === 'login' || r.code === 'relogin' || r.code === 'stopped';
      if (!S.syncError && !lg) bubble('구글 연결이 잘 안 돼요.\n' + err, 8);
      S.syncError = err; S.nextSync = Date.now() + (lg ? 600000 : 60000); log('동기화 실패: ' + err);
    }
  } else if (kind === 'data' || kind === 'up') {
    dsResult(kind, ctx, r);
  } else if (kind === 'imgget') {
    if (!err && r.data && r.data.b64) {
      var mm = byId(Memos, ctx.mid), nm = 'p_' + ctx.id;
      if (mm && N.saveShot(nm, r.data.b64)) { mm.img = nm; saveMemos(); }
    }
  } else if (kind === 'add') {
    UI.adding = false;
    if (!err) { notify('캘린더에 넣었어요!\n· ' + ctx.title + ' (' + ctx.label + ')', 6); chirp('done'); addJournal('event', '일정 추가: ' + ctx.title); S.nextSync = Date.now(); }
    else { notify('일정을 못 넣었어요.\n' + err, 8); chirp('oops'); }
  }
}
// ---------------- 휴대폰 오목이와 할 일·메모·메모장 맞추기 ----------------
// 바뀐 항목만 골라(seen 해시 비교) 서버로 보내고, 다른 기기에서 바뀐 것을 받아 와요. 늦게 바뀐 쪽이 이겨요.
var DS = (function () { var j = loadJson('datasync.json', null) || {}; return { rev: +j.rev || 0, seen: j.seen || null, dirty: j.dirty || {}, padAt: j.padAt || '', clipOut: j.clipOut || [], clipSeen: j.clipSeen || [], busy: false, applying: false, next: Date.now() + 15000, at: 0, err: '', sent: {}, up: null, clipSent: [] }; })();
function dsSave() { saveJson('datasync.json', { rev: DS.rev, seen: DS.seen, dirty: DS.dirty, padAt: DS.padAt, clipOut: DS.clipOut, clipSeen: DS.clipSeen.slice(-100) }); }
function dsDevice() { return 'pc-' + String(gasToken()).slice(0, 8); }
function dsSendClip(text) { text = String(text || '').trim(); if (!text) return false; DS.clipOut.push({ id: uid().slice(0, 16), text: text.slice(0, 5000), at: Date.now() }); dsSave(); DS.next = Date.now(); return true; }
function dsHash(s) { var h = 0; for (var i = 0; i < s.length; i++) h = ((h << 5) - h + s.charCodeAt(i)) | 0; return h + ':' + s.length; }
function isoN(d) { return d ? d.toISOString() : null; }
function dsItems() {
  var o = {};
  Todos.forEach(function (t) { o['t:' + t.id] = { title: t.title, due: isoN(t.due), hasTime: !!t.hasTime, done: !!t.done, doneAt: isoN(t.doneAt), pri: !!t.pri, rep: t.rep || '', remind: !!t.remind, created: isoN(t.created) }; });
  Memos.forEach(function (m) { o['m:' + m.id] = { text: m.text || '', created: isoN(m.created), img: m.rimg || !!m.img }; });
  Notes.forEach(function (n) { o['n:' + n.id] = { text: n.text || '', updated: n.updated || '' }; });
  if (PadText || (DS.seen && DS.seen['n:pad'])) o['n:pad'] = { text: PadText || '', updated: DS.padAt || '' };
  return o;
}
function dsStamp() {
  if (typeof DS === 'undefined' || DS.applying) return;
  var cur = dsItems(), t = Date.now(), ch = false, k;
  if (!DS.seen) DS.seen = {};
  for (k in cur) { var h = dsHash(JSON.stringify(cur[k])); if (DS.seen[k] !== h) { DS.seen[k] = h; DS.dirty[k] = t; delete DS.dirty['-' + k]; ch = true; } }
  for (k in DS.seen) if (!cur[k]) { delete DS.seen[k]; DS.dirty['-' + k] = t; delete DS.dirty[k]; ch = true; }
  if (ch) { dsSave(); DS.next = Math.min(DS.next, Date.now() + 1500); }
}
function b64url(str) {
  var bin = unescape(encodeURIComponent(str)), A = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_', out = '', i;
  for (i = 0; i < bin.length; i += 3) {
    var a = bin.charCodeAt(i), b = i + 1 < bin.length ? bin.charCodeAt(i + 1) : -1, c = i + 2 < bin.length ? bin.charCodeAt(i + 2) : -1;
    out += A.charAt(a >> 2) + A.charAt(((a & 3) << 4) | (b < 0 ? 0 : b >> 4));
    if (b >= 0) out += A.charAt(((b & 15) << 2) | (c < 0 ? 0 : c >> 6));
    if (c >= 0) out += A.charAt(c & 63);
  }
  return out;
}
var DS_PART = 1500, DS_POLL = 20000;   // 다른 기기 변경 확인 20초마다 (바뀐 게 없으면 서버가 바로 답해요)
function dsSync() {
  if (DS.busy || !gasReady()) return;
  if (DS.seen === null) dsStamp();
  var cur = dsItems(), ch = [], sent = {};
  for (var k in DS.dirty) {
    var del = k.charAt(0) === '-', key = del ? k.slice(1) : k, i = key.indexOf(':'); if (i < 0) continue;
    var c = key.slice(0, i), id = key.slice(i + 1);
    if (del) ch.push({ c: c, id: id, u: DS.dirty[k], del: 1 });
    else if (cur[key]) ch.push({ c: c, id: id, u: DS.dirty[k], v: cur[key] });
    sent[k] = DS.dirty[k];
    if (ch.length >= 120) break;
  }
  DS.clipSent = DS.clipOut.slice(0, 20).map(function (c) { ch.push({ c: 'c', id: c.id, u: c.at, v: { text: c.text, from: dsDevice(), at: new Date(c.at).toISOString() } }); return c.id; });
  var body = b64url(JSON.stringify({ since: DS.rev, ch: ch }));
  DS.busy = true; DS.sent = sent; DS.next = Date.now() + DS_POLL;
  if (body.length <= DS_PART) { sendGas('data', { d: body }, null); return; }
  DS.up = { k: uid().slice(0, 12), n: Math.ceil(body.length / DS_PART), body: body };
  sendGas('up', { k: DS.up.k, i: 0, n: DS.up.n, d: body.slice(0, DS_PART) }, { i: 0 });
}
function dsResult(kind, ctx, r) {
  if (!r.ok) { DS.busy = false; DS.err = String(r.error || '연결 오류'); DS.next = Date.now() + (r.code === 'retry' ? 5000 : 90000); log('메모 동기화 실패: ' + DS.err); return; }
  if (kind === 'up' && ctx && ctx.i + 1 < DS.up.n) {
    var i = ctx.i + 1;
    sendGas('up', { k: DS.up.k, i: i, n: DS.up.n, d: DS.up.body.slice(i * DS_PART, (i + 1) * DS_PART) }, { i: i });
    return;
  }
  dsApply(r.data || {});
}
function dsApply(d) {
  DS.busy = false; DS.err = ''; DS.at = Date.now(); DS.up = null;
  var k;
  for (k in DS.sent) if (DS.dirty[k] === DS.sent[k]) delete DS.dirty[k];
  DS.sent = {};
  if (DS.clipSent.length) { DS.clipOut = DS.clipOut.filter(function (c) { return DS.clipSent.indexOf(c.id) < 0; }); DS.clipSent = []; }
  var items = d.items || [], chT = false, chM = false, chN = false, got = 0;
  DS.applying = true;
  try {
    if (d.full) {
      var on = {}; items.forEach(function (x) { on[x.c + ':' + x.id] = 1; });
      var keep = function (c) { return function (x) { var kk = c + ':' + x.id; return on[kk] || DS.dirty[kk]; }; };
      var n0 = Todos.length + Memos.length + Notes.length;
      Todos = Todos.filter(keep('t')); Memos = Memos.filter(keep('m')); Notes = Notes.filter(keep('n'));
      if (Todos.length + Memos.length + Notes.length !== n0) { chT = chM = chN = true; }
    }
    var imgQ = [];
    items.forEach(function (x) {
      if (x.c === 'c') {   // 다른 기기에서 보낸 글 → 바로 복사
        if (x.del || DS.clipSeen.indexOf(x.id) >= 0) return;
        DS.clipSeen.push(x.id);
        var cv = x.v || {}, at = toDate(cv.at);
        if (cv.from !== dsDevice() && at && Date.now() - at.getTime() < 3600000 && DS.rev > 0) {
          N.clipSet(String(cv.text || '')); N.wake();
          bubble((/^android/.test(cv.from) ? '📱 휴대폰' : '💻 다른 PC') + '에서 보낸 글을 복사해 뒀어요! (⌘V)\n· ' + String(cv.text || '').slice(0, 60), 8); N.alert(30); chirp('mail');
        }
        return;
      }
      var key = x.c + ':' + x.id; if (DS.dirty[key] || DS.dirty['-' + key]) return;
      var v = x.v || {}; got++;
      if (x.c === 't') {
        var t = byId(Todos, x.id);
        if (x.del) { if (t) { removeFrom(Todos, t); chT = true; } return; }
        var due = toDate(v.due);
        var nt = { id: x.id, title: String(v.title || '할 일'), due: due, hasTime: !!v.hasTime, done: !!v.done, doneAt: toDate(v.doneAt), created: toDate(v.created) || now(), pri: !!v.pri, rep: v.rep || '', remind: !!v.remind,
          notified: !!(t && t.notified && t.due && due && t.due.getTime() === due.getTime()) };
        if (t) { for (var f in nt) t[f] = nt[f]; } else Todos.push(nt);
        chT = true;
      } else if (x.c === 'm') {
        var m = byId(Memos, x.id);
        if (x.del) { if (m) { removeFrom(Memos, m); if (m.img) N.deleteShot(m.img); chM = true; } return; }
        var rimg = typeof v.img === 'string' && /^c:/.test(v.img) ? v.img : '';
        if (m) { m.text = String(v.text || ''); if (rimg) m.rimg = rimg; }
        else { m = { id: x.id, text: String(v.text || (v.img && !rimg ? '📷 다른 기기에서 찍은 캡처' : '')), created: toDate(v.created) || now(), img: '', rimg: rimg }; Memos.push(m); }
        if (rimg && !m.img) imgQ.push({ id: rimg.slice(2), mid: m.id });
        chM = true;
      } else if (x.c === 'n') {
        if (x.id === 'pad') { if (!x.del) { PadText = String(v.text || ''); N.writeFile('pad.txt', PadText); DS.padAt = v.updated || ''; } return; }
        var n = findNote(x.id);
        if (x.del) { if (n) { Notes = Notes.filter(function (y) { return y.id !== x.id; }); if (hasNoteWin()) N.noteDrop(x.id); chN = true; } return; }
        if (n) { n.text = String(v.text || ''); n.updated = v.updated || ''; if (hasNoteWin()) N.noteTitle(n.id, noteTitle(n)); }
        else Notes.push({ id: x.id, text: String(v.text || ''), open: false, mode: 'desk', updated: v.updated || '' });
        chN = true;
      }
    });
    if (chM) Memos.sort(function (a, b) { return b.created - a.created; });
    if (chT) saveTodos(); if (chM) saveMemos(); if (chN) saveNotes();
    imgQ.forEach(function (q) { if (typeof N.saveShot === 'function') sendGas('imgget', { id: q.id }, q); });
  } finally { DS.applying = false; }
  // 받은 내용은 '바뀐 것'으로 다시 보내지 않게 기준을 맞춤
  var cur = dsItems(); DS.seen = {}; for (k in cur) DS.seen[k] = dsHash(JSON.stringify(cur[k]));
  if (typeof d.rev === 'number') DS.rev = d.rev;
  dsSave();
  if (got && DS.rev > 0) log('휴대폰과 맞춤: ' + got + '개 받음');
  DS.next = Date.now() + DS_POLL;
  for (k in DS.dirty) { DS.next = Date.now() + 1500; break; }
}
function mailName(from) { var m = /^\s*"?([^"<]+?)"?\s*</.exec(from || ''); return m ? m[1].trim() : String(from || '').trim(); }
function ymdToDate(s) { var p = String(s).split('-'); return new Date(+p[0], +p[1] - 1, +p[2]); }
function applySync(d) {
  S.events = (d.events || []).filter(Boolean).map(function (e) {
    var st, en;
    if (e.allDay) { st = ymdToDate(e.date); en = e.endDate ? ymdToDate(e.endDate) : addDays(st, 1); } else { st = toDate(e.start); en = toDate(e.end); }
    return { id: String(e.id), title: String(e.title), start: st, end: en, allDay: !!e.allDay, location: String(e.location || '') };
  }).sort(function (a, b) { return a.start - b.start; });
  S.unread = (d.mail && d.mail.unread) || 0;
  S.mails = ((d.mail && d.mail.items) || []).filter(Boolean).map(function (m) { return { id: String(m.id), subject: String(m.subject), from: mailName(m.from), date: toDate(m.date) || now() }; });
  S.lastSync = now(); S.syncError = null;
  var fresh = [];
  S.mails.forEach(function (m) { var k = m.id + '|' + m.date.toISOString(); if (!S.seenMail[k]) { S.seenMail[k] = 1; fresh.push(m); } });
  if (S.mailPrimed && fresh.length && Cfg.mailAlert && !isQuiet()) {
    var lines = fresh.slice(0, 3).map(function (m) { return '· ' + m.subject + ' (' + m.from + ')'; }).join('\n');
    var more = fresh.length > 3 ? '\n외 ' + (fresh.length - 3) + '통' : '';
    var url = fresh.length === 1 ? 'https://mail.google.com/mail/#inbox/' + fresh[0].id : 'https://mail.google.com/mail/#inbox';
    N.wake(); bubble('새 메일 ' + fresh.length + '통이 왔어요!\n' + lines + more + '\n(눌러서 지메일 열기)', 15, url); N.alert(50); chirp('mail');
  }
  S.mailPrimed = true;
}
function addCalendarEvent(title, start, minutes, allDay, location) {
  if (!gasReady()) { UI.nav = 'set'; return '구글 연결부터 해 주세요. 설정 탭에서 할 수 있어요.'; }
  if (UI.adding) return '앞 일정을 넣는 중이에요. 잠시만요!';
  var p, label;
  if (allDay) { p = { allDay: '1', title: title, date: ymd(start) }; label = formatWhen(start, false) + ' 종일'; }
  else { p = { title: title, start: isoLocal(start), end: isoLocal(addMin(start, minutes)) }; label = formatWhen(start, true); }
  if (location) p.location = location;
  if (sendGas('add', p, { title: title, label: label })) { UI.adding = true; return '캘린더에 넣는 중이에요...'; }
  return '요청을 보내지 못했어요.';
}

// ---------------- 알림 · 브리핑 ----------------
function checkAlerts() {
  var nw = now(), ms = Date.now(), lead = Cfg.leadMin, quiet = isQuiet();
  S.events.forEach(function (e) {
    if (e.allDay) return;
    var mins = (e.start - nw) / 60000, base = e.id + '|' + e.start.toISOString(), where = e.location ? ' · ' + e.location : '';
    if (mins <= lead && mins > 1 && !S.alerted[base + '|lead']) {
      S.alerted[base + '|lead'] = 1; N.wake();
      bubble(Math.ceil(mins) + '분 뒤 일정이에요!\n· ' + e.title + ' (' + hm(e.start) + where + ')', 0, 'https://calendar.google.com/');
      N.alert(75); chirp('alert');
    } else if (mins <= 1 && mins > -3 && !S.alerted[base + '|start']) {
      S.alerted[base + '|start'] = 1; S.alerted[base + '|lead'] = 1; N.wake();
      bubble('지금 시작이에요!\n· ' + e.title + where, 0, 'https://calendar.google.com/'); N.alert(75); chirp('alert');
    }
  });
  var dueNow = Todos.filter(function (t) { return !t.done && !t.notified && t.hasTime && t.due && t.due <= nw; });
  if (dueNow.length) {
    dueNow.forEach(function (t) { t.notified = true; if (t.remind) { t.done = true; t.doneAt = nw; } });
    saveTodos();
    var rem = dueNow.filter(function (t) { return t.remind; }), nor = dueNow.filter(function (t) { return !t.remind; }), parts = [];
    if (rem.length) parts.push('알림이에요!\n' + rem.map(function (t) { return '· ' + t.title; }).join('\n'));
    if (nor.length) parts.push('할 일 시간이에요!\n' + nor.map(function (t) { return '· ' + t.title; }).join('\n'));
    if (N.isHidden()) N.setHidden(false);
    N.wake(); bubble(parts.join('\n'), 0, 'omoki:tab:todo'); N.alert(75); chirp('alert');
  }
  Todos.forEach(function (t) {
    if (t.done || !t.pri || !t.hasTime || !t.due || t.remind) return;
    var mm = (t.due - nw) / 60000, k = 'soon|' + t.id + '|' + t.due.toISOString();
    if (mm <= 30 && mm > 1 && !S.alerted[k]) { S.alerted[k] = 1; N.wake(); bubble('중요한 일이 ' + Math.ceil(mm) + '분 남았어요!\n· ' + t.title, 15, 'omoki:tab:todo'); N.alert(50); chirp('alert'); }
  });
  var rolled = false, today = dOnly(nw);
  Todos.forEach(function (t) {
    if (t.done || !t.rep || !t.due || dOnly(t.due) >= today) return;
    var nd = nextRepDate(t.rep, today); t.due = t.hasTime ? atTime(nd, t.due.getHours(), t.due.getMinutes()) : nd; t.notified = false; rolled = true;
  });
  if (rolled) saveTodos();
  S.events.forEach(function (e) {
    if (e.allDay || e.end > nw || nw - e.end > 12 * 3600000) return;
    var k = 'ev|' + e.id + '|' + ymd(e.start) + hm(e.start);
    if (!LoggedEv[k]) { LoggedEv[k] = 1; addJournal('event', e.title, k); }
  });
  var tk = ymd(nw), bt = parseHm(Cfg.briefTime, 8.5), wt = parseHm(Cfg.wrapTime, 17.5), tod = minsOfDay(nw), up = (ms - S.startedAt) / 1000;
  var ready = tod >= bt && tod < wt && Cfg.briefDate !== tk && (!gasReady() || S.lastSync || up > 60) && (!Cfg.weatherOn || Wx.cur || Wx.err || up > 40) && up > 8 && !N.bubbleVisible() && !quiet;
  if (ready) {
    Cfg.briefDate = tk; saveSettings();
    var tomorrow = addDays(today, 1);
    var evs = S.events.filter(function (e) { return e.start < tomorrow && e.end > nw; });
    var tds = Todos.filter(function (t) { return !t.done && t.due && sameDay(t.due, nw); });
    var late = Todos.filter(function (t) { return !t.done && t.due && dOnly(t.due) < today; });
    var pri = Todos.filter(function (t) { return !t.done && t.pri && (!t.due || dOnly(t.due) <= today); });
    var lines = [nw.getHours() < 12 ? '좋은 아침이에요!' : '오늘 브리핑이에요!'];
    var wl = weatherLine(false); if (wl) lines.push('· ' + wl);
    if (Wx.cur && Wx.cur.rain >= 50) lines.push('· 비 올 확률 ' + Wx.cur.rain + '%, 우산 챙겨요!');
    if (/나쁨/.test(pmGrade(Wx.pm10, false))) lines.push('· 미세먼지가 나빠요. 마스크 챙겨요!');
    if (gasReady()) {
      var first = evs.filter(function (e) { return !e.allDay; })[0];
      if (evs.length) lines.push('· 남은 일정 ' + evs.length + '개' + (first ? ' (다음: ' + hm(first.start) + ' ' + first.title + ')' : ''));
      else lines.push('· 오늘 남은 일정 없음');
      if (S.unread > 0) lines.push('· 안 읽은 메일 ' + S.unread + '통');
    }
    lines.push('· 오늘 할 일 ' + tds.length + '개');
    if (pri.length) lines.push('· 중요: ' + pri.slice(0, 2).map(function (t) { return t.title; }).join(', '));
    if (late.length) lines.push('· 밀린 할 일 ' + late.length + '개');
    N.wake(); bubble(lines.join('\n'), 20, 'omoki:tab:today'); N.alert(50);
  }
  if (Cfg.wrapOn && tod >= wt && nw.getHours() < 23 && Cfg.nudgeDate !== tk && !N.bubbleVisible() && !quiet) {
    Cfg.nudgeDate = tk; saveSettings();
    var doneT = Journal.filter(function (e) { return e.type === 'done' && sameDay(e.at, nw); }).length;
    var left = Todos.filter(function (t) { return !t.done && t.due && dOnly(t.due) <= today; });
    var fc = Journal.filter(function (e) { return e.type === 'focus' && sameDay(e.at, nw); });
    var l2 = ['오늘 하루 수고했어요!', '· 끝낸 할 일 ' + doneT + '개'];
    if (left.length) l2.push('· 남은 할 일 ' + left.length + '개 (수첩에서 내일로 옮길 수 있어요)');
    if (fc.length) l2.push('· 집중 ' + fc.length + '번 (' + sumN(fc) + '분)');
    var tm = addDays(today, 1), f1 = S.events.filter(function (e) { return !e.allDay && e.start >= tm && e.start < addDays(tm, 1); })[0];
    if (f1) l2.push('· 내일 첫 일정 ' + hm(f1.start) + ' ' + f1.title);
    var w2 = weatherLine(true); if (w2) l2.push('· ' + w2);
    N.wake(); bubble(l2.join('\n'), 20, 'omoki:tab:log'); N.alert(40);
  }
  if (S.tick % 3600 === 0) cleanupDone();
  if (Cfg.chatter && ms >= S.chatterAt && !N.bubbleVisible() && N.birdState() === 'idle' && !quiet) {
    bubble(rnd(Chatter), 8); N.alert(30); S.chatterAt = ms + (25 + Math.random() * 20) * 60000;
  }
}

// ---------------- 업데이트 (실제 작업은 Swift Updater) ----------------
function noteUpdate(notes) { Cfg.updateNotes = String(notes || ''); saveSettings(); }
function showUpdatedNote() {
  var v = N.appVersion();
  if (Cfg.lastVersion === v) return;
  var first = !Cfg.lastVersion; Cfg.lastVersion = v; saveSettings();
  if (first) return;
  bubble('오목이가 v' + v + ' 으로 업데이트됐어요!' + (Cfg.updateNotes ? '\n' + Cfg.updateNotes : ''), 12, 'omoki:tab:set'); N.alert(40);
}

// ---------------- 수첩 화면 상태 ----------------
function settingsState() {
  return { leadMin: Cfg.leadMin, syncMin: Cfg.syncMin, mailAlert: !!Cfg.mailAlert, wander: !!Cfg.wander, chatter: !!Cfg.chatter, sound: !!Cfg.sound, widgetOn: !!Cfg.widgetOn, startup: !!N.isStartup(),
    hotkey: Cfg.hotkey.label, dndMeeting: !!Cfg.dndMeeting, dndFrom: Cfg.dndFrom, dndTo: Cfg.dndTo, briefTime: Cfg.briefTime, wrapTime: Cfg.wrapTime, wrapOn: !!Cfg.wrapOn,
    lunchTime: Cfg.lunchTime, lunchOn: !!Cfg.lunchOn, stretchMin: Cfg.stretchMin, waterMin: Cfg.waterMin, eyeMin: Cfg.eyeMin, focusMin: Cfg.focusMin, breakMin: Cfg.breakMin,
    city: Cfg.city, weatherOn: !!Cfg.weatherOn, pcAlert: !!Cfg.pcAlert, clipHistory: !!Cfg.clipHistory, snipPaste: !!Cfg.snipPaste, seasonal: !!Cfg.seasonal,
    scale: Cfg.scale, opacity: Cfg.opacity, axTrusted: !!N.axTrusted(), screenTrusted: typeof N.screenTrusted === 'function' ? !!N.screenTrusted() : false, autoUpdate: !!Cfg.autoUpdate, onboarded: !!Cfg.onboarded };
}
function wxState() {
  if (!Cfg.weatherOn) return { on: false };
  var c = Wx.cur;
  if (!c) return { on: true, ready: false, err: Wx.err, city: Cfg.city };
  return { on: true, ready: true, city: Cfg.city, text: wxText(c.code), temp: Math.round(c.temp), feel: Math.round(c.feel), max: Math.round(c.max), min: Math.round(c.min),
    rain: c.rain, pm10: pmGrade(Wx.pm10, false), pm25: pmGrade(Wx.pm25, true), tomorrow: weatherLine(true), at: Wx.at ? hm(Wx.at) : '', err: Wx.err };
}
// ---------------- 바탕화면 메모 위젯 ----------------
var PadText = ''; try { PadText = N.readFile('pad.txt') || ''; } catch (e) { }
function savePad(t) { t = String(t || ''); if (t.length > 50000) t = t.slice(0, 50000); PadText = t; N.writeFile('pad.txt', t); if (!DS.applying) DS.padAt = now().toISOString(); dsStamp(); }
// 메모장 창 여러 개
var Notes = loadJson('notes.json', []).filter(function (n) { return n && n.id; });
function saveNotes() { saveJson('notes.json', Notes); dsStamp(); }
function findNote(id) { for (var i = 0; i < Notes.length; i++) if (Notes[i].id === id) return Notes[i]; return null; }
function noteTitle(n) { var ls = String(n.text || '').split('\n'); for (var i = 0; i < ls.length; i++) { var t = ls[i].trim(); if (t) return t.length > 18 ? t.slice(0, 17) + '…' : t; } return '새 메모장'; }
function hasNoteWin() { return typeof N.noteShow === 'function'; }
function noteCmd(op, id, arg) {
  var n = findNote(id);
  if (op === 'new') { n = { id: uid().slice(0, 12), text: '', open: true, mode: 'desk', updated: now().toISOString() }; Notes.push(n); saveNotes(); if (hasNoteWin()) N.noteShow(n.id, noteTitle(n), n.mode); return { ok: true, id: n.id }; }
  if (!n) return { ok: false };
  if (op === 'fold') { if (typeof N.panelToggleFold === 'function') N.panelToggleFold(id); return { ok: true }; }
  if (op === 'open' || (op === 'toggle' && !(hasNoteWin() && N.noteVisible(id)))) { n.open = true; saveNotes(); if (hasNoteWin()) { N.noteShow(id, noteTitle(n), n.mode || 'desk'); if (typeof N.panelFold === 'function') N.panelFold(id, !!n.fold); } }
  else if (op === 'close' || op === 'toggle') { n.open = false; saveNotes(); if (hasNoteWin()) N.noteHide(id); }
  else if (op === 'delete') { Notes = Notes.filter(function (x) { return x.id !== id; }); saveNotes(); if (hasNoteWin()) N.noteDrop(id); }
  else if (op === 'save') { var t = String(arg || ''); if (t.length > 50000) t = t.slice(0, 50000); n.text = t; n.updated = now().toISOString(); saveNotes(); if (hasNoteWin()) N.noteTitle(id, noteTitle(n)); }
  else if (op === 'mode') { n.mode = ['desk', 'normal', 'top'].indexOf(arg) >= 0 ? arg : 'desk'; saveNotes(); if (hasNoteWin()) N.noteMode(id, n.mode); return { ok: true, mode: n.mode }; }
  return { ok: true };
}
function noteState(id) {
  var n = findNote(id); if (!n) return { ok: false, gone: true };
  return { ok: true, platform: 'mac', note: { id: n.id, text: n.text || '', mode: n.mode || 'desk', title: noteTitle(n) }, uiVer: N.uiVer() };
}
function widgetState() {
  var nw = now(), today = dOnly(nw);
  var list = Todos.filter(function (t) { return !t.done || (t.doneAt && dOnly(t.doneAt).getTime() === today.getTime()); }).sort(function (a, b) {
    var ga = GroupOrder.indexOf(todoGroup(a)), gb = GroupOrder.indexOf(todoGroup(b)); if (ga !== gb) return ga - gb;
    if (a.pri !== b.pri) return a.pri ? -1 : 1;
    var da = a.due ? a.due.getTime() : 8.64e15, db = b.due ? b.due.getTime() : 8.64e15; if (da !== db) return da - db;
    return a.created - b.created;
  });
  return { ok: true, widget: true, platform: 'mac', dateLabel: (nw.getMonth() + 1) + '월 ' + nw.getDate() + '일 ' + WK[nw.getDay()] + '요일',
    todos: list.map(function (t) { var ml = t.due ? (t.due - nw) / 60000 : 99999;
      return { id: t.id, title: t.title, when: formatWhen(t.due, t.hasTime), group: todoGroup(t), done: t.done, pri: t.pri, rep: formatRep(t.rep), remind: t.remind, soon: !t.done && t.hasTime && ml >= 0 && ml <= 60 }; }),
    memos: Memos.slice(0, 40).map(function (m) { return { id: m.id, text: m.text, created: (m.created.getMonth() + 1) + '월 ' + m.created.getDate() + '일 ' + hm(m.created), img: m.img || '' }; }),
    pad: PadText, mode: Cfg.widgetMode || 'desk', key: N.key(), uiVer: N.uiVer(),
    notes: Notes.map(function (n) { return { id: n.id, title: noteTitle(n), open: hasNoteWin() ? !!N.noteVisible(n.id) : false }; }) };
}
function widgetCmd(op, on) {
  if (typeof N.widgetShow !== 'function') return false;
  if (op === 'show' || (op === 'toggle' && !Cfg.widgetOn)) { Cfg.widgetOn = true; saveSettings(); N.widgetShow(Cfg.widgetMode || 'desk'); if (typeof N.panelFold === 'function') N.panelFold('', !!Cfg.widgetFold); }
  else if (op === 'fold') { if (typeof N.panelToggleFold === 'function') N.panelToggleFold(''); }
  else if (op === 'hide' || op === 'toggle') { Cfg.widgetOn = false; saveSettings(); N.widgetHide(); }
  else if (op === 'mode') { var md = ['desk', 'normal', 'top'].indexOf(on) >= 0 ? on : 'desk'; Cfg.widgetMode = md; Cfg.widgetPin = md === 'top'; saveSettings(); N.widgetMode(md); }
  return true;
}
function uiState() {
  var nw = now(), today = dOnly(nw);
  var evs = S.events.filter(function (e) { return e.end > today; }).map(function (e) {
    var day = dOnly(e.start); if (day < today) day = today;
    return { id: e.id, title: e.title, location: e.location, allDay: e.allDay, day: ymd(day), dayLabel: dayLabel(day), time: hm(e.start), endTime: hm(e.end),
      past: !e.allDay && e.end < nw, startsIn: Math.ceil((e.start - nw) / 60000) };
  });
  var sorted = Todos.slice().sort(function (a, b) {
    var ga = GroupOrder.indexOf(todoGroup(a)), gb = GroupOrder.indexOf(todoGroup(b)); if (ga !== gb) return ga - gb;
    if (a.pri !== b.pri) return a.pri ? -1 : 1;
    var da = a.due ? a.due.getTime() : 8.64e15, db = b.due ? b.due.getTime() : 8.64e15; if (da !== db) return da - db;
    return a.created - b.created;
  });
  var tds = sorted.map(function (t) {
    var ml = t.due ? (t.due - nw) / 60000 : 99999;
    return { id: t.id, title: t.title, when: formatWhen(t.due, t.hasTime), group: todoGroup(t), done: t.done, pri: t.pri, rep: formatRep(t.rep), remind: t.remind,
      soon: !t.done && t.hasTime && ml >= 0 && ml <= 60 };
  });
  var st = {
    ok: true, platform: 'mac', hotkeyLabel: Cfg.hotkey.label,
    dateLabel: (nw.getMonth() + 1) + '월 ' + nw.getDate() + '일 ' + WK[nw.getDay()] + '요일', today: ymd(today),
    gas: { ready: gasReady(), url: Cfg.gasUrl, syncing: S.syncing, needAuth: Bridge.loginWarned, error: S.syncError,
      account: Cfg.account || '', accountName: Cfg.accountName || '', accountEmail: Cfg.accountEmail || '', loginOpen: !!Login.open, loginErr: Login.err ? Login.err.substring(10) : '', lastSync: S.lastSync ? hm(S.lastSync) : null },
    settings: settingsState(), events: evs, todos: tds,
    memos: Memos.map(function (m) { return { id: m.id, text: m.text, created: (m.created.getMonth() + 1) + '월 ' + m.created.getDate() + '일 ' + hm(m.created), img: m.img || '' }; }),
    mail: { unread: S.unread, items: S.mails.map(function (m) { return { id: m.id, subject: m.subject, from: m.from, time: sameDay(m.date, nw) ? hm(m.date) : (m.date.getMonth() + 1) + '/' + m.date.getDate() }; }) },
    adding: UI.adding, uiVer: N.uiVer(), toast: UI.toast, nav: UI.nav, prefill: UI.prefill,
    wx: wxState(), quiet: quietReason(),
    focus: { on: F.on, mode: F.mode, left: F.on ? Math.max(0, Math.round((F.endAt - Date.now()) / 1000)) : 0, min: F.min, today: focusToday() },
    pc: { bat: PC.bat, plugged: PC.plugged, net: PC.net, diskFree: PC.diskFree ? Math.round(PC.diskFree / 107374182.4) / 10 : null, diskPct: PC.diskTotal ? Math.round(100 * PC.diskFree / PC.diskTotal) : null },
    links: Links, snips: Snips,
    clips: Clip.map(function (c) { return { id: c.id, text: c.text.length > 400 ? c.text.slice(0, 400) + '…' : c.text, at: hm(c.at) }; }),
    bond: bond(Cfg.affection), affection: Cfg.affection,
    version: N.appVersion(), update: (function () { try { return JSON.parse(N.updateState()); } catch (e) { return {}; } })()
  };
  UI.nav = null; UI.prefill = null;
  return st;
}

// ---------------- 수첩 API ----------------
var NoTouch = { '/api/state': 1, '/api/bridge/wait': 1, '/api/bridge/result': 1, '/api/quickmetrics': 1, '/api/parse': 1 };
function apiCall(path, j) {
  j = j || {};
  if (!NoTouch[path]) N.touch();
  var t, m, r, i;
  switch (path) {
    case '/api/state': return j.mode === 'quick' ? { ok: true } : j.mode === 'widget' ? widgetState() : j.mode === 'note' ? noteState(String(j.id || '')) : uiState();
    case '/api/note': return noteCmd(String(j.op || ''), String(j.id || ''), j.op === 'save' ? j.text : j.mode);
    case '/api/pad': savePad(j.text); return { ok: true };
    case '/api/widget':
      if (!widgetCmd(String(j.op || ''), j.op === 'mode' ? String(j.mode || '') : j.on)) return { ok: false, message: '앱을 업데이트하면 쓸 수 있어요' };
      return { ok: true, mode: Cfg.widgetMode, on: !!Cfg.widgetOn };
    case '/api/show': openNotebook(''); return { ok: true };
    case '/api/quickhide': N.hideQuick(); return { ok: true };
    case '/api/nbclose': N.hideNotebook(); return { ok: true };
    case '/api/voicetype': N.dictate(); return { ok: true };
    case '/api/voice': case '/api/quickmetrics': return { ok: true };
    case '/api/slash': return { ok: true, items: (ast().slash || []).filter(function (x) { return x.p !== 'and'; }), snips: Snips.map(function (x) { return x.name; }) };
    case '/api/bridge/wait':
      if (String(j.s) !== Bridge.session) return { cmd: 'close' };
      Bridge.lastSeen = Date.now();
      var c = Bridge.queue.shift(); if (c) return c;
      return { __hold: true };
    case '/api/bridge/result':
      if (String(j.s) !== Bridge.session) return { ok: false };
      Bridge.lastSeen = Date.now();
      var f = Bridge.inflight[j.id];
      if (f) { delete Bridge.inflight[j.id]; handleGas(f.kind, f.ctx, { ok: !!j.ok, data: j.data, code: String(j.code || ''), error: String(j.error || '') }); }
      return { ok: true };
    case '/api/parse': {
      var text = String(j.text || ''), a = quickAction(text);
      if (a) return { ok: true, kind: 'action', action: a.label, atype: a.type };
      var kind = guessKind(text, parseWhen(text));
      if (kind === 'event') { var pw = parseWhen(text); return { ok: true, kind: kind, when: formatWhen(pw.due, pw.hasTime), title: pw.title }; }
      var p = parseTodo(text);
      return { ok: true, kind: kind, when: formatWhen(p.due, p.hasTime), title: p.title, rep: formatRep(p.rep), pri: p.pri, remind: p.remind };
    }
    case '/api/quick': return quickSubmitObj(String(j.text || '').trim(), String(j.kind || ''), true);
    case '/api/todo':
      t = byId(Todos, j.id);
      switch (j.op) {
        case 'toggle': {
          if (!t) return { ok: false };
          var nextWhen = null;
          if (!t.done) { nextWhen = completeTodo(t); chirp('done'); } else { t.done = false; t.doneAt = null; removeJournal('done', t.id); }
          saveTodos();
          if (t.done) {
            var left = Todos.filter(function (x) { return !x.done && x.due && dOnly(x.due) <= dOnly(now()); }).length;
            var msg = left === 0 ? '오늘 할 일 끝! 삐요삐요~' : '잘했어요! 오늘 남은 할 일 ' + left + '개';
            if (nextWhen) msg += ' · 다음 반복: ' + nextWhen;
            bubble(msg, 3); N.alert(30);
            return { ok: true, message: msg };
          }
          return { ok: true };
        }
        case 'delete': if (t) { removeFrom(Todos, t); saveTodos(); } return { ok: true, message: '삭제했어요' };
        case 'push': return { ok: true, message: pushOverdue() };
        case 'clean': { var n0 = Todos.length; Todos = Todos.filter(function (x) { return !x.done; }); saveTodos(); return { ok: true, message: '완료한 할 일 ' + (n0 - Todos.length) + '개를 정리했어요' }; }
        case 'snooze': if (!t) return { ok: false }; r = snoozeTodo(t, j.to); saveTodos(); return { ok: true, message: r + ' 로 미뤘어요' };
        case 'pri': if (!t) return { ok: false }; t.pri = !t.pri; saveTodos(); return { ok: true, message: t.pri ? '중요 표시했어요' : '중요 표시를 뺐어요' };
      }
      return { ok: false };
    case '/api/memo':
      m = byId(Memos, j.id);
      switch (j.op) {
        case 'add': return { ok: true, message: addMemo('메모: ' + String(j.text || '')) };
        case 'delete': if (m) { removeFrom(Memos, m); saveMemos(); if (m.img) N.deleteShot(m.img); } return { ok: true, message: '삭제했어요' };
        case 'totodo': if (m) { removeFrom(Memos, m); saveMemos(); return { ok: true, message: addTodo(m.text) }; } return { ok: false };
        case 'copy': if (m) N.clipSet(m.text); return { ok: true, message: '복사했어요' };
        case 'capture': startCapture(); return { ok: true };
        case 'openimg': if (m && m.img) N.openShot(m.img); return { ok: true };
        case 'copyimg': if (m && m.img && N.copyShot(m.img)) return { ok: true, message: '이미지를 복사했어요' }; return { ok: false, message: '이미지를 찾지 못했어요' };
      }
      return { ok: false };
    case '/api/event': {
      var title = String(j.title || '').trim();
      if (!title) return { ok: false, message: '제목을 적어 주세요' };
      var dm = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(j.date || '')); if (!dm) return { ok: false, message: '날짜를 골라 주세요' };
      var d = new Date(+dm[1], +dm[2] - 1, +dm[3]), mins = +j.minutes || 0;
      if (mins === 0) return { ok: true, message: addCalendarEvent(title, d, 0, true, String(j.location || '')) };
      var tm = /^(\d{1,2}):(\d{2})$/.exec(String(j.time || '')); if (!tm) return { ok: false, message: '시작 시각을 골라 주세요' };
      return { ok: true, message: addCalendarEvent(title, atTime(d, +tm[1], +tm[2]), mins, false, String(j.location || '')) };
    }
    case '/api/settings': return apiSettings(j);
    case '/api/account':
      if (j.op === 'login') return startLogin(j.id, false);
      if (j.op === 'loginBrowser') return startLogin(j.id, true);
      if (j.op === 'logout') { signOut(); return { ok: true, message: '로그아웃했어요' }; }
      return { ok: false };
    case '/api/sync':
      if (!gasReady()) { UI.nav = 'set'; return { ok: true, message: '설정 탭에서 로그인해 주세요' }; }
      S.syncing = false; startSync(); return { ok: true, message: '일정이랑 메일 확인해 볼게요' };
    case '/api/open':
      switch (j.what) {
        case 'gmail': N.open('https://mail.google.com/mail/#inbox'); break;
        case 'mail': if (/^[0-9a-zA-Z]+$/.test(String(j.id))) N.open('https://mail.google.com/mail/#inbox/' + j.id); break;
        case 'calendar': N.open('https://calendar.google.com/'); break;
        case 'gasauth': openGasAuth(); return { ok: true, message: '열린 창에서 회사 계정으로 로그인하고 [허용]을 눌러 주세요' };
        case 'notebook-event': UI.prefill = { title: String((j.form && j.form.title) || '') }; if (j.form && j.form.date) UI.prefill.date = String(j.form.date); openNotebook('event'); break;
        case 'ax': N.askAx(); return { ok: true, message: '시스템 설정에서 오목이를 켜 주세요' };
        case 'screen': if (typeof N.askScreen === 'function') N.askScreen(); return { ok: true, message: '시스템 설정에서 오목이를 켜 주세요' };
        case 'perms': if (typeof N.askAll === 'function') N.askAll(); else N.askAx(); return { ok: true, message: '뜨는 창에서 오목이를 켜 주세요' };
        case 'relaunch': if (typeof N.relaunch === 'function') N.relaunch(); return { ok: true };
      }
      return { ok: true };
    case '/api/focus':
      if (j.op === 'stop') { stopFocus(); return { ok: true, message: '집중 타이머를 껐어요' }; }
      startFocus(+j.min || 0); return { ok: true, message: F.min + '분 집중 시작!' };
    case '/api/dnd': return { ok: true, message: setDnd(String(j.op || ''), +j.min || 0) };
    case '/api/link':
      switch (j.op) {
        case 'add': {
          var nn = String(j.name || '').trim(), tg = String(j.target || '').trim().replace(/^"|"$/g, '');
          if (!nn || !tg) return { ok: false, message: '이름과 주소(경로)를 적어 주세요' };
          Links = Links.filter(function (x) { return norm(x.name) !== norm(nn); }); Links.push({ id: uid(), name: nn, target: tg }); saveLinks();
          return { ok: true, message: "바로가기 '" + nn + "' 추가했어요 · 빠른 입력에서 /" + nn };
        }
        case 'delete': t = byId(Links, j.id); if (t) { removeFrom(Links, t); saveLinks(); } return { ok: true, message: '삭제했어요' };
        case 'open': t = byId(Links, j.id); if (t) return N.open(t.target) ? { ok: true } : { ok: false, message: '열지 못했어요. 주소나 경로를 확인해 주세요.' }; return { ok: false };
      }
      return { ok: false };
    case '/api/snip':
      switch (j.op) {
        case 'add': {
          var sn = String(j.name || '').trim(), sx = String(j.text || '');
          if (!sn || !sx.trim()) return { ok: false, message: '이름과 내용을 적어 주세요' };
          Snips = Snips.filter(function (x) { return norm(x.name) !== norm(sn); }); Snips.push({ id: uid(), name: sn, text: sx }); saveSnips();
          return { ok: true, message: "상용구 '" + sn + "' 저장했어요 · 빠른 입력에서 /" + sn };
        }
        case 'delete': t = byId(Snips, j.id); if (t) { removeFrom(Snips, t); saveSnips(); } return { ok: true, message: '삭제했어요' };
        case 'copy': t = byId(Snips, j.id); if (t && N.clipSet(expandSnip(t.text))) return { ok: true, message: '복사했어요 (⌘V)' }; return { ok: false };
      }
      return { ok: false };
    case '/api/clip':
      t = byId(Clip, j.id);
      switch (j.op) {
        case 'copy': if (t && N.clipSet(t.text)) return { ok: true, message: '복사했어요' }; return { ok: false };
        case 'delete': if (t) removeFrom(Clip, t); return { ok: true };
        case 'memo': if (t) return { ok: true, message: addMemo('메모: ' + t.text) }; return { ok: false };
        case 'clear': Clip = []; return { ok: true, message: '클립보드 기록을 지웠어요' };
      }
      return { ok: false };
    case '/api/log':
      switch (j.op) {
        case 'copyMonth': return N.clipSet(monthText()) ? { ok: true, message: '이번 달 업무일지를 복사했어요' } : { ok: false };
        case 'export': {
          var zp = newBackup('~/Downloads', true);
          if (zp) { N.reveal(zp); return { ok: true, message: '다운로드 폴더에 저장했어요 · ' + zp.split('/').pop() }; }
          return { ok: false, message: '내보내기에 실패했어요' };
        }
        case 'folder': N.openDataDir(); return { ok: true };
      }
      return logData();
    case '/api/update': N.updateCheck(true); return { ok: true, message: '새 버전이 있는지 확인할게요' };
    case '/api/weather': Wx.nextTry = 0; Wx.err = null; return { ok: true, message: '날씨를 새로 받아올게요' };
  }
  return { ok: false, message: '알 수 없는 요청' };
}
function apiSettings(j) {
  var msg = null, k, i;
  ['leadMin', 'syncMin'].forEach(function (k) { if (j[k] !== undefined && j[k] !== null) { var v = +j[k] || 1; Cfg[k] = k === 'leadMin' ? Math.max(1, Math.min(120, v)) : Math.max(1, Math.min(60, v)); msg = '저장했어요'; } });
  if (j.hotkey && typeof j.hotkey === 'object') {
    var hk = { code: +j.hotkey.code, mods: +j.hotkey.mods, label: String(j.hotkey.label || '') };
    if (!(hk.mods > 0)) return { ok: false, message: '⌘, ⌥, ⌃, ⇧ 중 하나 이상을 같이 눌러 주세요' };
    if (!N.setHotkey(hk.code, hk.mods)) { N.setHotkey(Cfg.hotkey.code, Cfg.hotkey.mods); return { ok: false, message: '그 단축키는 다른 앱이 쓰고 있어요. 다른 조합을 골라 주세요.' }; }
    Cfg.hotkey = hk; msg = '단축키를 ' + hk.label + ' 로 바꿨어요';
  }
  var bools = ['mailAlert', 'wander', 'chatter', 'sound', 'dndMeeting', 'wrapOn', 'lunchOn', 'weatherOn', 'pcAlert', 'clipHistory', 'snipPaste', 'seasonal', 'autoUpdate', 'onboarded'];
  for (i = 0; i < bools.length; i++) { k = bools[i]; if (j[k] !== undefined && j[k] !== null) { Cfg[k] = !!j[k]; msg = '저장했어요'; } }
  if (j.clipHistory === false) Clip = [];
  var lims = { stretchMin: [0, 240], waterMin: [0, 240], eyeMin: [0, 120], focusMin: [5, 120], breakMin: [1, 60] };
  for (k in lims) if (j[k] !== undefined && j[k] !== null) {
    Cfg[k] = Math.max(lims[k][0], Math.min(lims[k][1], Math.round(+j[k] || 0))); msg = '저장했어요';
    var hk2 = k.replace(/Min$/, ''); if (Hl[hk2] !== undefined) Hl[hk2] = Date.now() + Math.max(1, Cfg[k]) * 60000;
  }
  var times = ['briefTime', 'wrapTime', 'lunchTime', 'dndFrom', 'dndTo'];
  for (i = 0; i < times.length; i++) {
    k = times[i];
    if (j[k] !== undefined && j[k] !== null) { var v = String(j[k]).trim(); if (v && !/^\d{1,2}:\d{2}$/.test(v)) return { ok: false, message: '시간은 09:00 처럼 적어 주세요' }; Cfg[k] = v; msg = '저장했어요'; }
  }
  if (j.city !== undefined && j.city !== null) {
    var c = String(j.city).trim();
    if (c && c.length <= 30) { Cfg.city = c; Cfg.geoCity = ''; Cfg.lat = null; Wx.cur = null; Wx.err = null; Wx.nextTry = 0; msg = "날씨 지역을 '" + c + "'(으)로 바꿨어요"; }
  }
  if (j.scale !== undefined && j.scale !== null) { Cfg.scale = Math.max(0.5, Math.min(1.6, +j.scale)); msg = '오목이 모습을 바꿨어요'; }
  if (j.opacity !== undefined && j.opacity !== null) { Cfg.opacity = Math.max(0.3, Math.min(1, +j.opacity)); msg = '오목이 모습을 바꿨어요'; }
  if (j.widgetOn !== undefined && j.widgetOn !== null) { widgetCmd(j.widgetOn ? 'show' : 'hide'); msg = j.widgetOn ? '바탕화면 메모를 띄웠어요' : '바탕화면 메모를 숨겼어요'; }
  if (j.startup !== undefined && j.startup !== null) { N.setStartup(!!j.startup); msg = j.startup ? '자동 실행을 켰어요' : '자동 실행을 껐어요'; }
  if (j.gasUrl !== undefined && j.gasUrl !== null) {
    var url = String(j.gasUrl).trim();
    if (url && !/^https:\/\/script\.google\.com\/.+\/exec$/.test(url)) { saveSettings(); return { ok: false, message: '웹앱 주소는 https://script.google.com/ 으로 시작하고 /exec 로 끝나야 해요.' }; }
    Cfg.gasUrl = url; saveSettings(); N.configChanged();
    if (!url) { S.syncError = null; return { ok: true, message: '구글 연동을 껐어요' }; }
    S.syncing = false; S.syncError = null; Bridge.loginWarned = false; startSync();
    return { ok: true, message: '연결 주소를 바꿨어요' };
  }
  saveSettings(); N.configChanged();
  return { ok: true, message: msg };
}

// ---------------- 빠른 입력 말풍선 (Swift 가 부름) ----------------
function quickPreviewObj(text, kind) {
  text = String(text || '').trim();
  if (!text) return { label: '', color: 'muted', hint: '', kind: kind || 'todo', action: false };
  if (!kind) { var a = quickAction(text); if (a) return { label: a.label, color: a.type === 'none' ? 'muted' : 'accent', hint: actionHint(a), kind: '', action: true }; }
  var k = kind || guessKind(text, parseWhen(text));
  if (k === 'memo') return { label: '메모로 저장해요', color: 'muted', hint: '', kind: k, action: false };
  if (k === 'event') { var p = parseWhen(text), w = formatWhen(p.due, p.hasTime); return { label: w ? w + ' · ' + p.title : p.title, color: 'accent', hint: '', kind: k, action: false }; }
  return { label: todoPreview(text), color: 'accent', hint: '', kind: k, action: false };
}
function quickSubmitObj(text, kind, fromNotebook) {
  if (!text) return { ok: false };
  if (['todo', 'event', 'memo'].indexOf(kind) < 0) {
    var a = quickAction(text);
    if (a) { var r = runAction(a, fromNotebook); return { ok: !r.fail, message: (r.said && !fromNotebook) ? '' : r.message, hide: !!r.hide, fail: !!r.fail, paste: !!r.paste }; }
    kind = guessKind(text, parseWhen(text));
  }
  if (kind === 'memo') { chirp('done'); return { ok: true, message: addMemo(text) }; }
  if (kind === 'event') {
    var p = parseWhen(text);
    if (p.due && p.hasTime) return { ok: true, message: addCalendarEvent(p.title, p.due, 60, false, '') };
    var form = { title: p.title }; if (p.due) form.date = ymd(p.due);
    return { ok: true, message: '시작 시각을 골라 주세요', form: form };
  }
  chirp('done'); return { ok: true, message: addTodo(text) };
}

// ---------------- Swift 가 부르는 입구 ----------------
var core = {
  api: function (path, body) {
    var j = null;
    try { j = body ? JSON.parse(body) : {}; } catch (e) { return JSON.stringify({ ok: false, message: 'bad json' }); }
    try { return JSON.stringify(apiCall(path, j)); }
    catch (e) { log('API 오류 ' + path + ': ' + e + ' ' + (e.stack || '')); return JSON.stringify({ ok: false, message: '처리 중 오류가 났어요.' }); }
  },
  tick: function () {
    S.tick++;
    var steps = [
      function () { checkBridge(); },
      function () { if (gasReady() && Date.now() >= S.nextSync && !S.syncing) { S.nextSync = Date.now() + Math.max(1, Cfg.syncMin) * 60000; startSync(); } },
      function () { if (gasReady() && !S.syncing && !DS.busy && Date.now() >= DS.next) dsSync(); },
      function () { checkAlerts(); },
      function () { tickFocus(); },
      function () { tickNet(); },
      function () { if (S.tick % 5 === 0) checkLife(); },
      function () { if (S.tick % 30 === 3) checkPC(); },
      function () { if (S.tick === 6) { requestRates(); getApps(); } },
      function () { if (S.tick === 4) showUpdatedNote(); },
      function () { if (S.tick === 5 && !Cfg.onboarded) openNotebook(''); }
    ];
    for (var i = 0; i < steps.length; i++) { try { steps[i](); } catch (e) { if (S.tick < 3600 || S.tick % 600 === 0) log('tick 오류(' + i + '): ' + e + ' ' + (e.stack || '')); } }
  },
  quickPreview: function (text, kind) { try { return JSON.stringify(quickPreviewObj(text, kind)); } catch (e) { log('미리보기 오류: ' + e); return '{}'; } },
  quickSubmit: function (text, kind) { try { return JSON.stringify(quickSubmitObj(String(text || '').trim(), kind, false)); } catch (e) { log('입력 오류: ' + e); return JSON.stringify({ fail: true, message: '처리하지 못했어요' }); } },
  bridgePop: bridgePop,
  chirp: chirp,
  onLinkResult: onLinkResult,
  onLoginTitle: onLoginTitle,
  onLoginClosed: function () { Login.open = false; },
  onWidgetClosed: function () { Cfg.widgetOn = false; saveSettings(); },
  onNoteClosed: function (id) { var n = findNote(id); if (n) { n.open = false; saveNotes(); } },
  reopenNotes: function () { if (!hasNoteWin()) return; Notes.forEach(function (n) { if (n.open) { N.noteShow(n.id, noteTitle(n), n.mode || 'desk'); if (typeof N.panelFold === 'function') N.panelFold(n.id, !!n.fold); } }); if (Cfg.widgetOn && typeof N.panelFold === 'function') N.panelFold('', !!Cfg.widgetFold); },
  onNoteFold: function (id, f) { var n = findNote(id); if (n) { n.fold = !!f; saveNotes(); } },
  onWidgetFold: function (f) { Cfg.widgetFold = !!f; saveSettings(); },
  toggleWidget: function () { widgetCmd('toggle'); },
  widgetVisible: function () { return !!Cfg.widgetOn; },
  bubbleClick: function (url) { var m = /^omoki:tab:(\w+)$/.exec(url); if (m) openNotebook(m[1]); else if (url === 'omoki:focus') startFocus(0); else if (url && url.indexOf('omoki:') !== 0) N.open(url); },
  noteUpdate: noteUpdate,
  onClip: onClip, onCapture: onCapture, onFetch: onFetch, pet: pet,
  focusOn: function () { return F.on && F.mode === 'focus'; },
  focusRunning: function () { return F.on; },
  toggleFocus: function () { if (F.on) { stopFocus(); bubble('집중 타이머를 껐어요.', 3); } else startFocus(0); },
  dndMenu: function () { var u = toDate(Cfg.dndUntil); bubble(u && u > now() ? setDnd('off', 0) : setDnd('min', 60), 3); },
  dndActive: function () { var u = toDate(Cfg.dndUntil); return !!(u && u > now()); },
  capture: startCapture,
  sync: function () { if (gasReady()) { S.syncing = false; startSync(); bubble('일정이랑 메일 확인해 볼게요!', 3); } else openNotebook('set'); },
  openNotebook: openNotebook,
  config: function () { return JSON.stringify({ widgetOn: !!Cfg.widgetOn, widgetMode: Cfg.widgetMode || 'desk', autoUpdate: !!Cfg.autoUpdate, wander: !!Cfg.wander, chatter: !!Cfg.chatter, scale: Cfg.scale, opacity: Cfg.opacity, seasonal: !!Cfg.seasonal, hotkey: Cfg.hotkey, focusMin: Cfg.focusMin, gas: gasReady() }); },
  setBool: function (k, v) { Cfg[k] = !!v; saveSettings(); }
};
