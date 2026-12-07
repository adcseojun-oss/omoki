/**
 * 오목이 데스크탑 비서 - 팀 계정 · 구글 캘린더 / 지메일 연동 Apps Script
 *
 * 하는 일
 *  - 관리자가 나눠 준 아이디로 오목이에 로그인 → 본인 구글 계정과 연결 (아이디 1개 = 구글 계정 1개, 기기 5대까지)
 *  - 오늘부터 7일 동안의 기본 캘린더 일정, 안 읽은 메일 제목을 오목이에게 전달 (보기 전용)
 *  - 오목이에서 직접 추가한 일정만 기본 캘린더에 새로 만듦 (기존 일정은 수정/삭제하지 않음)
 *  - ?page=admin : 관리자 페이지 (아이디 만들기 · 중지 · 기기 정리)
 *
 * 배포: 웹 앱 / 실행 사용자: 웹 앱에 액세스하는 사용자 / 액세스: 회사(조직) 모든 사용자
 * 처음 한 번: 관리자가 편집기에서 setAdmin 실행
 */

const LOOKAHEAD_DAYS = 7;   // 며칠 뒤 일정까지 가져올지
const MAIL_ITEMS = 10;      // 안 읽은 메일 최근 몇 개까지 제목을 가져올지
const MAX_DEVICES = 5;

function SP_() { return PropertiesService.getScriptProperties(); }
function me_() { return String(Session.getActiveUser().getEmail() || '').toLowerCase(); }
function isAdmin_() { const a = String(SP_().getProperty('ADMIN') || '').toLowerCase(); return !!a && a === me_(); }
function normId_(id) { return String(id || '').trim().toLowerCase(); }
function validId_(id) { return /^[a-z0-9][a-z0-9_.-]{1,31}$/.test(id); }
function getUser_(id) { const s = SP_().getProperty('U_' + id); return s ? JSON.parse(s) : null; }
function putUser_(u) { SP_().setProperty('U_' + u.id, JSON.stringify(u)); }
function withLock_(fn) { const l = LockService.getScriptLock(); l.waitLock(15000); try { return fn(); } finally { l.releaseLock(); } }
function maskMail_(m) { m = String(m || ''); const i = m.indexOf('@'); return i > 2 ? m.slice(0, 2) + '***' + m.slice(i) : m; }

/** (처음 한 번) 이 함수를 실행한 계정을 관리자로 지정 */
function setAdmin() {
  SP_().setProperty('ADMIN', me_());
  Logger.log('관리자로 지정했어요: ' + me_() + ' / 관리 페이지: 웹앱 주소 뒤에 ?page=admin');
}

/** (선택) 권한 승인을 미리 받고 싶을 때 실행 */
function setup() {
  CalendarApp.getDefaultCalendar().getName();
  GmailApp.getInboxUnreadCount();
  Logger.log('권한 확인 완료: ' + me_());
}

// ---------------- 웹앱 입구 ----------------
function doGet(e) {
  const p = (e && e.parameter) || {};
  if (p.page === 'admin') return adminPage_();
  if (p.page === 'login') return loginPage_(p);
  let out;
  try { out = handle_(p); }
  catch (err) { out = { ok: false, code: 'error', error: String((err && err.message) || err) }; }
  const cb = String(p.callback || '');
  if (/^[A-Za-z_$][\w$]{0,40}$/.test(cb)) {
    return ContentService.createTextOutput(cb + '(' + JSON.stringify(out) + ');').setMimeType(ContentService.MimeType.JAVASCRIPT);
  }
  return ContentService.createTextOutput(JSON.stringify(out)).setMimeType(ContentService.MimeType.JSON);
}

// 오목이 요청: 기기 토큰 → 아이디 → 상태 확인
function handle_(p) {
  const token = String(p.token || '');
  if (!token) return { ok: true, message: '오목이 연결 권한이 허용됐어요. (' + me_() + ')' };
  const id = SP_().getProperty('T_' + token);
  if (!id) return { ok: false, code: 'relogin', error: '오목이에 다시 로그인해 주세요.' };
  const u = getUser_(id);
  if (!u) return { ok: false, code: 'relogin', error: '아이디가 지워졌어요. 관리자에게 문의해 주세요.' };
  if (u.status !== 'active') return { ok: false, code: 'stopped', error: '관리자가 이 아이디 사용을 멈췄어요.' };
  if (!u.email || u.email !== me_()) return { ok: false, code: 'relogin', error: '로그인한 구글 계정이 달라요. 오목이에 다시 로그인해 주세요.' };
  // 마지막 사용 시각 (30분에 한 번만 기록)
  const now = Date.now();
  if (!u.lastSeen || now - new Date(u.lastSeen).getTime() > 30 * 60 * 1000) {
    withLock_(function () { const x = getUser_(id); if (x) { x.lastSeen = new Date(now).toISOString(); (x.devices || []).forEach(function (d) { if (d.token === token) d.lastSeen = x.lastSeen; }); putUser_(x); } });
  }
  if (p.action === 'add') return addEvent_(p);
  if (p.action === 'ping') return { ok: true, user: me_(), id: id, name: u.name || '' };
  const r = sync_(); r.user = me_(); r.id = id; r.name = u.name || ''; return r;
}

// ---------------- 로그인 (오목이 로그인 창에서 열림) ----------------
function loginPage_(p) {
  let ok = false, msg = '', u = null;
  const id = normId_(p.id), token = String(p.token || ''), os = String(p.os || '').slice(0, 10);
  try {
    if (!validId_(id)) msg = '아이디 형식이 맞지 않아요.';
    else if (token.length < 32) msg = '오목이를 최신 버전으로 업데이트해 주세요.';
    else {
      const r = withLock_(function () {
        const x = getUser_(id);
        if (!x) return { msg: '등록되지 않은 아이디예요. 관리자에게 아이디를 확인해 주세요.' };
        if (x.status !== 'active') return { msg: '관리자가 이 아이디 사용을 멈췄어요.' };
        if (x.email && x.email !== me_()) return { msg: '이 아이디는 다른 구글 계정(' + maskMail_(x.email) + ')에 연결돼 있어요. 관리자에게 문의해 주세요.' };
        x.email = me_();
        x.devices = (x.devices || []).filter(function (d) { return d.token !== token; });
        x.devices.push({ token: token, os: os, at: new Date().toISOString(), lastSeen: new Date().toISOString() });
        while (x.devices.length > MAX_DEVICES) { const old = x.devices.shift(); SP_().deleteProperty('T_' + old.token); }
        x.lastSeen = new Date().toISOString();
        putUser_(x);
        SP_().setProperty('T_' + token, id);
        return { user: x };
      });
      if (r.msg) msg = r.msg; else { ok = true; u = r.user; }
    }
    if (ok) { CalendarApp.getDefaultCalendar().getName(); GmailApp.getInboxUnreadCount(); }
  } catch (err) { ok = false; msg = '연결 중 오류가 났어요: ' + String((err && err.message) || err); }
  const esc = function (s) { return String(s).replace(/[&<>"]/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]; }); };
  const body = ok
    ? '<div class="ico">✓</div><h1>연결됐어요!</h1><p><b>' + esc(u.name || u.id) + '</b> · ' + esc(me_()) + '</p><p class="s">이 창은 곧 닫혀요.</p>'
    : '<div class="ico err">!</div><h1>연결하지 못했어요</h1><p>' + esc(msg) + '</p><p class="s">창을 닫고 다시 해 주세요.</p>';
  const title = ok ? 'OMOKI_OK|' + me_() + '|' + (u.name || u.id) : 'OMOKI_ERR|' + msg;
  return HtmlService.createHtmlOutput('<style>body{font-family:-apple-system,"Malgun Gothic",sans-serif;background:#15171C;color:#ECEEF2;display:flex;align-items:center;justify-content:center;height:90vh;margin:0;text-align:center}'
      + '.ico{width:64px;height:64px;border-radius:50%;background:#1C3530;color:#3FD1AE;font-size:34px;line-height:64px;margin:0 auto 14px}.ico.err{background:#3A2224;color:#FF6B6E}'
      + 'h1{font-size:20px;margin:0 0 8px}p{color:#A3A9B6;margin:4px 0;font-size:14px}.s{font-size:12px;color:#7A808C;margin-top:14px}</style><div>' + body + '</div>')
    .setTitle(title);
}

// ---------------- 관리자 페이지 ----------------
function adminPage_() {
  if (!isAdmin_()) {
    return HtmlService.createHtmlOutput('<p style="font-family:sans-serif;padding:30px">관리자만 볼 수 있어요. (' + me_() + ')</p>').setTitle('오목이 관리').setXFrameOptionsMode(HtmlService.XFrameOptionsMode.ALLOWALL);
  }
  return HtmlService.createHtmlOutput(ADMIN_HTML).setTitle('오목이 관리').addMetaTag('viewport', 'width=device-width, initial-scale=1').setXFrameOptionsMode(HtmlService.XFrameOptionsMode.ALLOWALL);  // 아데코 오피스 허브 안에 표시
}
function adminCheck_() { if (!isAdmin_()) throw new Error('관리자만 할 수 있어요.'); }
function adminList() {
  adminCheck_();
  const all = SP_().getProperties(), list = [];
  Object.keys(all).forEach(function (k) {
    if (k.indexOf('U_') !== 0) return;
    const u = JSON.parse(all[k]);
    list.push({ id: u.id, name: u.name || '', status: u.status, email: u.email || '', created: u.created || '', lastSeen: u.lastSeen || '',
      devices: (u.devices || []).map(function (d) { return { key: d.token.slice(0, 8), os: d.os, at: d.at, lastSeen: d.lastSeen || '' }; }) });
  });
  list.sort(function (a, b) { return a.id < b.id ? -1 : 1; });
  return { admin: me_(), users: list };
}
function adminAdd(id, name) {
  adminCheck_();
  id = normId_(id);
  if (!id) id = 'omk' + Math.floor(1000 + Math.random() * 9000);
  if (!validId_(id)) throw new Error('아이디는 영문 소문자·숫자로 2~32자예요.');
  return withLock_(function () {
    if (getUser_(id)) throw new Error('이미 있는 아이디예요.');
    putUser_({ id: id, name: String(name || '').trim().slice(0, 30), status: 'active', email: '', devices: [], created: new Date().toISOString() });
    return id;
  });
}
function adminSetStatus(id, status) {
  adminCheck_();
  return withLock_(function () { const u = getUser_(normId_(id)); if (!u) throw new Error('없는 아이디예요.'); u.status = status === 'active' ? 'active' : 'stopped'; putUser_(u); return true; });
}
function adminRename(id, name) {
  adminCheck_();
  return withLock_(function () { const u = getUser_(normId_(id)); if (!u) throw new Error('없는 아이디예요.'); u.name = String(name || '').trim().slice(0, 30); putUser_(u); return true; });
}
// 구글 계정 연결 풀기 (다른 계정으로 다시 로그인할 수 있게) + 기기 모두 정리
function adminUnbind(id) {
  adminCheck_();
  return withLock_(function () {
    const u = getUser_(normId_(id)); if (!u) throw new Error('없는 아이디예요.');
    (u.devices || []).forEach(function (d) { SP_().deleteProperty('T_' + d.token); });
    u.devices = []; u.email = ''; putUser_(u); return true;
  });
}
function adminRemoveDevice(id, key) {
  adminCheck_();
  return withLock_(function () {
    const u = getUser_(normId_(id)); if (!u) throw new Error('없는 아이디예요.');
    u.devices = (u.devices || []).filter(function (d) { if (d.token.slice(0, 8) === key) { SP_().deleteProperty('T_' + d.token); return false; } return true; });
    putUser_(u); return true;
  });
}
function adminDelete(id) {
  adminCheck_();
  return withLock_(function () {
    const u = getUser_(normId_(id)); if (!u) return true;
    (u.devices || []).forEach(function (d) { SP_().deleteProperty('T_' + d.token); });
    SP_().deleteProperty('U_' + u.id); return true;
  });
}

const ADMIN_HTML = `<!doctype html><html><head><meta charset="utf-8">
<style>
:root{--bg:#F3F5F9;--card:#fff;--text:#1C2130;--muted:#646B7A;--line:#E5E8EF;--accent:#4263EB;--ok:#0F9F7F;--danger:#D93D42}
@media (prefers-color-scheme:dark){:root{--bg:#15171C;--card:#1F2229;--text:#ECEEF2;--muted:#A3A9B6;--line:#2E323B;--accent:#7B93FF;--ok:#3FD1AE;--danger:#FF6B6E}}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--text);font-family:-apple-system,"Pretendard","Malgun Gothic",sans-serif;font-size:14px}
.wrap{max-width:860px;margin:0 auto;padding:24px 16px}h1{font-size:20px;margin:0 0 4px}.sub{color:var(--muted);font-size:13px;margin-bottom:18px}
.card{background:var(--card);border-radius:14px;box-shadow:0 1px 3px rgba(0,0,0,.08);padding:16px;margin-bottom:14px}
.row{display:flex;gap:8px;flex-wrap:wrap;align-items:center}input{border:1px solid var(--line);border-radius:9px;padding:9px 11px;background:var(--card);color:var(--text);font:inherit}
button{border:0;border-radius:9px;padding:8px 12px;font:inherit;font-weight:600;cursor:pointer;background:var(--line);color:var(--text)}button.p{background:var(--accent);color:#fff}button.d{color:var(--danger);background:transparent}
table{width:100%;border-collapse:collapse}th,td{text-align:left;padding:9px 6px;border-top:1px solid var(--line);vertical-align:top;font-size:13px}th{color:var(--muted);font-weight:600;border-top:0}
.tag{display:inline-block;padding:2px 8px;border-radius:99px;font-size:12px;font-weight:600}.on{background:rgba(15,159,127,.15);color:var(--ok)}.off{background:rgba(217,61,66,.15);color:var(--danger)}
.dev{font-size:12px;color:var(--muted)}.msg{min-height:20px;color:var(--muted);font-size:13px;margin-top:8px}code{background:var(--line);padding:1px 6px;border-radius:5px}
</style></head><body><div class="wrap">
<h1>🐦 오목이 관리</h1><div class="sub" id="who"></div>
<div class="card"><b>아이디 만들기</b><div class="row" style="margin-top:10px">
<input id="nid" placeholder="아이디 (비우면 자동)" style="width:180px"><input id="nname" placeholder="이름 (예: 김오목)" style="width:180px"><button class="p" onclick="add()">만들기</button></div>
<div class="msg" id="m1">만든 아이디를 팀원에게 알려 주세요. 팀원은 오목이 수첩 &gt; 설정에서 아이디를 넣고 회사 구글 계정으로 로그인하면 돼요.</div></div>
<div class="card"><table><thead><tr><th>아이디</th><th>이름</th><th>상태</th><th>구글 계정 · 기기</th><th></th></tr></thead><tbody id="tb"><tr><td colspan="5">불러오는 중...</td></tr></tbody></table></div>
</div><script>
function esc(s){return String(s==null?'':s).replace(/[&<>"]/g,function(c){return{'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]})}
function t(s){if(!s)return'-';var d=new Date(s);return (d.getMonth()+1)+'/'+d.getDate()+' '+('0'+d.getHours()).slice(-2)+':'+('0'+d.getMinutes()).slice(-2)}
function run(fn,args,ok){var r=google.script.run.withSuccessHandler(function(x){if(ok)ok(x);load()}).withFailureHandler(function(e){alert(e.message||e)});r[fn].apply(r,args)}
function load(){google.script.run.withSuccessHandler(draw).withFailureHandler(function(e){document.getElementById('tb').innerHTML='<tr><td colspan=5>'+esc(e.message)+'</td></tr>'}).adminList()}
function draw(d){document.getElementById('who').textContent='관리자: '+d.admin+' · 아이디 '+d.users.length+'개';
 document.getElementById('tb').innerHTML=d.users.length?d.users.map(function(u){
  var dev=u.devices.map(function(x){return '<div class="dev">'+esc(x.os||'?')+' · 연결 '+t(x.at)+' · 최근 '+t(x.lastSeen)+' <button class="d" onclick="rmDev(\\''+u.id+'\\',\\''+x.key+'\\')">빼기</button></div>'}).join('');
  return '<tr><td><code>'+esc(u.id)+'</code></td><td><span onclick="ren(\\''+u.id+'\\')" style="cursor:pointer">'+esc(u.name||'(이름 없음)')+' ✎</span></td>'
   +'<td><span class="tag '+(u.status==='active'?'on">사용':'off">중지')+'</span></td>'
   +'<td>'+(u.email?esc(u.email):'<span class="dev">아직 로그인 안 함</span>')+dev+'</td>'
   +'<td style="white-space:nowrap"><button onclick="tog(\\''+u.id+'\\',\\''+u.status+'\\')">'+(u.status==='active'?'중지':'다시 사용')+'</button> '
   +(u.email?'<button onclick="unb(\\''+u.id+'\\')">계정 풀기</button> ':'')+'<button class="d" onclick="del(\\''+u.id+'\\')">삭제</button></td></tr>'}).join(''):'<tr><td colspan=5>아직 아이디가 없어요</td></tr>'}
function add(){run('adminAdd',[document.getElementById('nid').value,document.getElementById('nname').value],function(id){document.getElementById('m1').innerHTML='만들었어요: <code>'+esc(id)+'</code> — 이 아이디를 팀원에게 알려 주세요.';document.getElementById('nid').value='';document.getElementById('nname').value=''})}
function tog(id,s){run('adminSetStatus',[id,s==='active'?'stopped':'active'])}
function ren(id){var n=prompt('이름');if(n!==null)run('adminRename',[id,n])}
function unb(id){if(confirm(id+' 의 구글 계정 연결을 풀까요? 그 사람은 다시 로그인해야 해요.'))run('adminUnbind',[id])}
function rmDev(id,k){if(confirm('이 기기를 뺄까요?'))run('adminRemoveDevice',[id,k])}
function del(id){if(confirm(id+' 아이디를 지울까요?'))run('adminDelete',[id])}
load();
</script></body></html>`;

// ---------------- 일정 · 메일 ----------------
function sync_() {
  const now = new Date();
  const cal = CalendarApp.getDefaultCalendar();
  const tz = cal.getTimeZone();
  const from = new Date(now.getTime() - 24 * 3600 * 1000);
  const to = new Date(now.getTime() + LOOKAHEAD_DAYS * 24 * 3600 * 1000);
  const events = cal.getEvents(from, to)
    .filter(function (ev) { return ev.getMyStatus() !== CalendarApp.GuestStatus.NO; })
    .map(function (ev) {
      const allDay = ev.isAllDayEvent();
      return {
        id: ev.getId(), title: ev.getTitle() || '(제목 없음)',
        start: ev.getStartTime().toISOString(), end: ev.getEndTime().toISOString(), allDay: allDay,
        date: allDay ? Utilities.formatDate(ev.getAllDayStartDate(), tz, 'yyyy-MM-dd') : '',
        endDate: allDay ? Utilities.formatDate(ev.getAllDayEndDate(), tz, 'yyyy-MM-dd') : '',
        location: ev.getLocation() || ''
      };
    });
  const threads = GmailApp.search('is:unread in:inbox', 0, MAIL_ITEMS);
  const items = threads.map(function (t) {
    const msgs = t.getMessages(); const last = msgs[msgs.length - 1];
    return { id: t.getId(), subject: t.getFirstMessageSubject() || '(제목 없음)', from: last.getFrom(), date: t.getLastMessageDate().toISOString() };
  });
  return { ok: true, now: now.toISOString(), events: events, mail: { unread: GmailApp.getInboxUnreadCount(), items: items } };
}

function addEvent_(p) {
  const title = String(p.title || '').trim();
  if (!title) return { ok: false, error: '일정 제목이 비어 있어요.' };
  const cal = CalendarApp.getDefaultCalendar();
  const opts = {};
  if (p.location) opts.location = String(p.location);
  let ev;
  if (p.allDay === '1') {
    const parts = String(p.date || '').split('-').map(Number);
    if (parts.length !== 3 || parts.some(isNaN)) return { ok: false, error: '날짜 형식이 잘못됐어요.' };
    ev = cal.createAllDayEvent(title, new Date(parts[0], parts[1] - 1, parts[2]), opts);
  } else {
    const start = new Date(p.start), end = new Date(p.end);
    if (isNaN(start.getTime()) || isNaN(end.getTime())) return { ok: false, error: '시간 형식이 잘못됐어요.' };
    ev = cal.createEvent(title, start, end, opts);
  }
  return { ok: true, id: ev.getId(), title: title };
}
