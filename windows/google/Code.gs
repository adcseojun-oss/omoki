/**
 * 오목이 데스크탑 비서 - 구글 캘린더 / 지메일 연동용 Apps Script
 *
 * 하는 일
 *  - 오늘부터 7일 동안의 기본 캘린더 일정을 읽어서 오목이에게 전달 (보기 전용)
 *  - 받은편지함의 안 읽은 메일 개수와 최근 제목을 전달 (읽기 전용, 메일을 바꾸지 않음)
 *  - 오목이에서 직접 추가한 일정만 기본 캘린더에 새로 만듦 (기존 일정은 수정/삭제하지 않음)
 *
 * 배포: 웹 앱 / 실행 사용자: 웹 앱에 액세스하는 사용자 / 액세스: 회사 도메인 사용자
 */

const LOOKAHEAD_DAYS = 7;   // 며칠 뒤 일정까지 가져올지
const MAIL_ITEMS = 10;      // 안 읽은 메일 최근 몇 개까지 제목을 가져올지

/** (선택) 권한 승인을 미리 받고 싶을 때 실행 */
function setup() {
  CalendarApp.getDefaultCalendar().getName();
  GmailApp.getInboxUnreadCount();
  Logger.log('권한 확인 완료: ' + Session.getActiveUser().getEmail());
}

/** 연결을 처음부터 다시 할 때 실행. 실행 후 10분 동안 기기(윈도우·맥)를 여러 대 연결할 수 있어요. */
function resetPairing() {
  const props = PropertiesService.getUserProperties();
  props.deleteProperty('TOKEN'); props.deleteProperty('TOKENS');
  props.setProperty('PAIR_UNTIL', String(Date.now() + 10 * 60 * 1000));
  Logger.log('연결을 초기화했어요. 10분 안에 쓰는 기기마다 오목이 설정에서 [연결하기]를 눌러 주세요.');
}

/** 예전 연결은 그대로 두고 기기를 더 연결할 때 실행. 실행 후 10분 안에 새 기기에서 [연결하기]를 눌러 주세요. */
function allowNewDevice() {
  PropertiesService.getUserProperties().setProperty('PAIR_UNTIL', String(Date.now() + 10 * 60 * 1000));
  Logger.log('10분 동안 새 기기를 연결할 수 있어요. 새 기기의 오목이 설정에서 [연결하기]를 눌러 주세요.');
}

/**
 * 웹앱 입구.
 * - "웹 앱에 액세스하는 사용자" 권한으로 실행되므로, 각자 자기 일정·메일만 볼 수 있어요.
 * - 오목이가 만든 토큰이 맞아야만 응답해요. (처음 들어온 토큰을 그 사용자의 토큰으로 기억)
 * - callback 이 있으면 JSONP 로 응답 (오목이의 브라우저 연결 도우미용)
 */
function doGet(e) {
  const p = (e && e.parameter) || {};
  let out;
  try { out = handle_(p); }
  catch (err) { out = { ok: false, code: 'error', error: String((err && err.message) || err) }; }
  const cb = String(p.callback || '');
  if (/^[A-Za-z_$][\w$]{0,40}$/.test(cb)) {
    return ContentService.createTextOutput(cb + '(' + JSON.stringify(out) + ');').setMimeType(ContentService.MimeType.JAVASCRIPT);
  }
  return json_(out);
}

function handle_(p) {
  const props = PropertiesService.getUserProperties();
  const token = String(p.token || '');
  if (!token) {
    return { ok: true, message: '오목이 연결 권한이 허용됐어요. 이 창은 닫아도 돼요. (' + Session.getActiveUser().getEmail() + ')' };
  }
  const lock = LockService.getUserLock();
  let okToken = false;
  lock.waitLock(10000);
  try {
    let list = [];
    try { list = JSON.parse(props.getProperty('TOKENS') || '[]'); } catch (e) { list = []; }
    const legacy = props.getProperty('TOKEN');
    if (legacy && list.indexOf(legacy) < 0) list.push(legacy);
    if (list.indexOf(token) >= 0) okToken = true;
    else {
      const until = Number(props.getProperty('PAIR_UNTIL') || 0);
      if (token.length >= 32 && list.length < 5 && (list.length === 0 || Date.now() < until)) {
        list.push(token); okToken = true;
      }
    }
    props.setProperty('TOKENS', JSON.stringify(list));
    props.deleteProperty('TOKEN');
  } finally { lock.releaseLock(); }
  if (!okToken) {
    return { ok: false, code: 'token', error: '이미 다른 오목이와 연결돼 있어요. 기기를 더 연결하려면 Apps Script 편집기에서 allowNewDevice 를 실행하고 10분 안에 다시 [연결하기]를 눌러 주세요.' };
  }
  if (p.action === 'add') return addEvent_(p);
  if (p.action === 'ping') return { ok: true, user: Session.getActiveUser().getEmail() };
  return sync_();
}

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
        id: ev.getId(),
        title: ev.getTitle() || '(제목 없음)',
        start: ev.getStartTime().toISOString(),
        end: ev.getEndTime().toISOString(),
        allDay: allDay,
        date: allDay ? Utilities.formatDate(ev.getAllDayStartDate(), tz, 'yyyy-MM-dd') : '',
        endDate: allDay ? Utilities.formatDate(ev.getAllDayEndDate(), tz, 'yyyy-MM-dd') : '',
        location: ev.getLocation() || ''
      };
    });

  const threads = GmailApp.search('is:unread in:inbox', 0, MAIL_ITEMS);
  const items = threads.map(function (t) {
    const msgs = t.getMessages();
    const last = msgs[msgs.length - 1];
    return {
      id: t.getId(),
      subject: t.getFirstMessageSubject() || '(제목 없음)',
      from: last.getFrom(),
      date: t.getLastMessageDate().toISOString()
    };
  });

  return {
    ok: true,
    now: now.toISOString(),
    events: events,
    mail: { unread: GmailApp.getInboxUnreadCount(), items: items }
  };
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
    const start = new Date(p.start);
    const end = new Date(p.end);
    if (isNaN(start.getTime()) || isNaN(end.getTime())) return { ok: false, error: '시간 형식이 잘못됐어요.' };
    ev = cal.createEvent(title, start, end, opts);
  }
  return { ok: true, id: ev.getId(), title: title };
}

function json_(obj) {
  return ContentService.createTextOutput(JSON.stringify(obj)).setMimeType(ContentService.MimeType.JSON);
}

/** 연결된 기기 수 확인 */
function pairInfo() {
  const p = PropertiesService.getUserProperties();
  const list = JSON.parse(p.getProperty('TOKENS') || '[]');
  Logger.log('연결된 기기: ' + list.length + '대, 연결 가능 시간: ' + new Date(Number(p.getProperty('PAIR_UNTIL') || 0)));
}
