# 오목이 윈도우 엔진 일부를 리눅스 pwsh 에서 시험 (말로 시키기 · 말로 계산 · 휴대폰 동기화)
$ErrorActionPreference = 'Stop'
$src = Join-Path $PSScriptRoot '../windows/Omoki.ps1'
$tokens = $null; $errs = $null
$psAst = [System.Management.Automation.Language.Parser]::ParseFile((Resolve-Path $src), [ref]$tokens, [ref]$errs)
# 맨 위 함수 정의만 불러오기
foreach ($f in $psAst.EndBlock.Statements | Where-Object { $_ -is [System.Management.Automation.Language.FunctionDefinitionAst] }) { . ([scriptblock]::Create($f.Extent.Text)) }
# 필요한 맨 위 변수
$want = @('AstCtx', 'Inv', 'WeekKo', 'WeekIdx', 'AstSuffix', 'GroupOrder', 'Lunar', 'DsPart', 'EventWords')
foreach ($st in $psAst.EndBlock.Statements | Where-Object { $_ -is [System.Management.Automation.Language.AssignmentStatementAst] }) {
    $nm = $st.Left.Extent.Text -replace '^\$(script:)?', ''
    if ($nm -in $want) { . ([scriptblock]::Create($st.Extent.Text)) }
}
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('omk' + [guid]::NewGuid().ToString('N').Substring(0, 6)); New-Item -ItemType Directory $tmp | Out-Null
$DataDir = $tmp; $TodoFile = "$tmp/todos.json"; $MemoFile = "$tmp/memos.json"; $JournalFile = "$tmp/journal.json"; $NoteFile = "$tmp/notes.json"; $PadFile = "$tmp/pad.txt"; $DsFile = "$tmp/ds.json"
$UiDir = (Resolve-Path (Join-Path $PSScriptRoot "../windows/ui")).Path; $null = Join-Path $PSScriptRoot '../windows/ui'
$Cfg = @{ gasUrl = 'https://script.google.com/x/exec'; account = 'seojun'; focusMin = 25; syncMin = 3; wrapTime = '18:00'; lunchTime = '12:00' }
$Todos = New-Object System.Collections.ArrayList; $Memos = New-Object System.Collections.ArrayList; $Notes = New-Object System.Collections.ArrayList
$Journal = New-Object System.Collections.ArrayList
$S = @{ events = @(); mails = @(); unread = 0; syncing = $false }
$script:PadText = ''; $script:NoteForms = @{}
$script:DsMd5 = [System.Security.Cryptography.MD5]::Create()
$DS = @{ rev = [long]0; seen = $null; dirty = @{}; padAt = ''; busy = $false; applying = $false; next = (Get-Date); sent = @{}; up = $null; err = ''; clipOut = (New-Object System.Collections.ArrayList); clipSeen = (New-Object System.Collections.ArrayList); clipSent = @() }
$script:DsPart = 1500
$script:Sent = New-Object System.Collections.ArrayList
function Write-Log($m) { "    log: $m" | Out-Host }
function Show-Bubble($t, $s, $u) { }
function Start-Alert($n) { }
function Wake-Up { }
function Play-Chirp($n) { }
function Spawn-Hearts { }
function Set-Clip($x) { return $true }
function Show-Widget { }
function Show-Note($id) { return $true }
function Get-WeatherLine($t) { return '' }
function Get-WxState { return @{ on = $false } }
function Send-Gas([string]$kind, [hashtable]$params, $ctx) { [void]$script:Sent.Add(@{ kind = $kind; p = $params; ctx = $ctx }); return $true }
function Test-GasReady { return $true }
function Get-GasToken { return ('y' * 40) }
$ShotDir = Join-Path $tmp 'shots'
$Clip = @{ items = @(@{ text = '복사한 글' }) }

$fail = 0
function Check($name, $cond, $info = '') { if ($cond) { "  ok  $name" } else { "  XX  $name  $info"; $script:fail++ } }

"[더 자연스러운 대화]"
[void](Add-Todo '보고서 제출 금요일'); [void](Add-Todo '주차 내역 정리 오늘')
$nat = [ordered]@{ '혹시 오늘 일정 있나요?' = 'schedule'; '오목아 혹시 할 일 뭐 남았나요' = 'todos'; '저기 25분 집중하고 싶어' = 'focus1'; '크리스마스까지 며칠 남았지?' = 'until_holiday'
    '날씨 어떤가요' = 'weather'; '점심 메뉴 추천해 줄래요?' = 'lunch'; '다음 주 월요일 10시 면담 잡아 줄래요?' = 'event_add'; '메모: 토너 3층' = 'p_memo'; '할 일: 금요일까지 보고서' = 'p_todo'
    '알림: 3시에 회의 준비' = 'p_remind'; '골라줘: 짜장, 짬뽕' = 'pick'; '방금 거 취소해줘' = 'undo'; '하나 더' = 'again'; '보고서 끝났고 내일 3시 팀 회의 잡아줘' = 'multi'
    '오늘 회의 잡혀 있는 거 있어?' = 'suggest'; '다음에서 오목눈이 검색' = 'engine' }
foreach ($k in $nat.Keys) { $ia = Ast-Understand $k; Check $k ($ia -and $ia.id -eq $nat[$k]) $(if ($ia) { $ia.id } else { '(없음)' }) }
$r = Run-Intent (Ast-Understand '주차 내역 정리 다 했어요'); Check '완료' ($r.message -match '완료') $r.message
$r = Run-Intent (Ast-Understand '방금 거 되돌려'); Check '되돌리기' ($r.message -match '되돌렸어요' -and -not (@($Todos | Where-Object { $_.title -eq '주차 내역 정리' })[0].done)) $r.message
$r = Run-Intent (Ast-Understand '보고서 제출 중요 표시해줘'); $ia = Ast-Understand '그거 금요일로 미뤄줘'; Check '그거 → 앞 할 일' ($ia -and $ia.id -eq 'todo_snooze' -and $ia.a -match '보고서') "$($ia.id) $($ia.a)"
$ia = Ast-Understand '보고서 끝났고 메모장에 견적 적어줘'; $r = Run-Intent $ia; Check '여러 개 실행' ($r.message -match '2가지') ("$($r.message)".Replace("`n", ' / '))
$Todos.Clear(); $script:PadText = ''

"[말로 계산]"
Check '48000원 3명' ((Ko-Calc '48000원 3명이서 나누면').label -eq '= 1인당 16,000원') (Ko-Calc '48000원 3명이서 나누면').label
Check '12만원의 15%' ((Ko-Calc '12만원의 15%').label -eq '= 18,000원') (Ko-Calc '12만원의 15%').label
Check '3만원 20% 할인' ((Ko-Calc '3만원 20% 할인').label -eq '= 24,000원') (Ko-Calc '3만원 20% 할인').label
Check '4만 8천원 2명' ((Ko-Calc '4만 8천원 2명이서 나누면').label -eq '= 1인당 24,000원') (Ko-Calc '4만 8천원 2명이서 나누면').label

"[말로 시키기]"
[void](Add-Todo '보고서 제출 금요일'); [void](Add-Todo '주차 내역 정리 오늘')
$cases = [ordered]@{ '브리핑해줘' = 'brief'; '퇴근할게' = 'bye'; '보고서 끝났어' = 'todo_done'; '주차 내역 내일로 미뤄줘' = 'todo_snooze'; '보고서 중요 표시해줘' = 'todo_pri'
    '48000원 3명이서 나누면' = 'calc_ko'; '메모장에 프린터 견적 적어줘' = 'note_add'; '로또 번호 뽑아줘' = 'lotto'; '크리스마스까지 며칠' = 'until_holiday'; '몇 주차야' = 'weekno'
    '점심 메뉴 알려줘' = 'lunch'; '3시에 회의 준비 알려줘' = 'remind'; '내일 7시 알람' = 'alarm'; '완료한 거 정리해줘' = 'todo_clean'; '다음 회의 언제야' = 'next_event' }
foreach ($k in $cases.Keys) { $ia = Get-Intent $k; Check $k ($ia -and $ia.id -eq $cases[$k]) $(if ($ia) { $ia.id } else { '(없음)' }) }
foreach ($k in @('보고서 끝났어', '주차 내역 내일로 미뤄줘', '크리스마스까지 며칠', '몇 주차야', '48000원 3명이서 나누면', '내일 7시 알람', '메모장에 프린터 견적 적어줘', '퇴근까지 얼마나 남았어', '오늘 한 일')) {
    $ia = Get-Intent $k; $r = Run-Intent $ia; Check ("실행 " + $k) ($r -and $r.message -and -not $r.fail) ("$($r.message)".Replace("`n", ' / '))
    "        → " + ("$($r.message)".Replace("`n", ' / '))
}


"[여러 말 실행]"
$S.events = @([pscustomobject]@{ id = 'e1'; title = '주간 회의'; start = (Get-Date).AddMinutes(40); end = (Get-Date).AddMinutes(100); allDay = $false; location = '3층' })
foreach ($k in @('안녕', '출근했어', '브리핑해줘', '퇴근할게', '응원해줘', '아재개그 해줘', '오늘의 운세', '짜증나', '커피 뭐 마시지', '가위바위보', '로또 번호 뽑아줘', '1부터 100 중에 하나 뽑아줘', '비밀번호 만들어줘', '주말까지 며칠', '점심까지 몇 분', '다음 회의 언제야', '이번 주 일정 알려줘', '오늘 빈 시간', '내일 할 일', '이번 주 할 일', '밀린 일 뭐 있어', '중요한 일 뭐야', '이번 주 몇 개 했어', '뭐 입지', '손전등 켜줘', '마지막 메모 지워줘', '최근 메모 보여줘', '프린터 메모 찾아줘', '프린터 견적 메모장에 적어줘', '완료한 거 정리해줘', '12만원의 15%', '안녕하세요 복사해줘', '안녕하세요 반갑습니다 글자 수', '보고서 제출해야 돼', '10분 뒤에 물 마시라고 알려줘', '오늘 일정 뭐야', '할 일 뭐 남았어')) {
    try { $ia = Get-Intent $k; if (-not $ia) { Check $k $false '(없음)'; continue }; $r = Run-Intent $ia; Check ("$k [" + $ia.id + "]") ($r -and -not $r.fail) ("$($r.message)".Replace("`n", ' / ')); "        → " + ("$($r.message)".Replace("`n", ' / ')) }
    catch { Check $k $false "오류: $_" }
}

"[휴대폰 동기화]"
$Todos.Clear(); $Memos.Clear(); $Notes.Clear(); $script:PadText = ''; $DS.seen = $null; $DS.dirty = @{}
[void](Add-Todo '보고서 제출 금요일'); [void](Add-Todo '주차 내역 정리 오늘')
$script:DsReady = $true
[void](Add-Memo '프린터 견적 3곳')
Stamp-DS
Check '바뀐 항목 표시' ($DS.dirty.Count -ge 3) $DS.dirty.Count
$script:Sent.Clear(); Sync-DS
Check '보내기 요청' ($script:Sent.Count -eq 1 -and $script:Sent[0].kind -eq 'data') ($script:Sent | ForEach-Object { $_.kind })
$d = $script:Sent[0].p.d; $pad = '=' * ((4 - $d.Length % 4) % 4)
$body = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String(($d.Replace('-', '+').Replace('_', '/')) + $pad)) | ConvertFrom-Json
Check '보낸 내용' (@($body.ch).Count -eq $DS.sent.Count) (@($body.ch).Count)
"        → " + ((@($body.ch) | ForEach-Object { $_.c + ':' + $(if ($_.v.title) { $_.v.title } else { $_.v.text }) }) -join ', ')
$reply = '{"ok":true,"rev":7,"full":false,"items":[{"c":"t","id":"rmt1","u":1,"r":6,"v":{"title":"폰에서 적은 일","due":null,"hasTime":false,"done":false,"created":"2026-12-07T10:00:00.000Z"}},{"c":"n","id":"pad","u":1,"r":7,"v":{"text":"폰 패드","updated":"x"}}]}' | ConvertFrom-Json
DS-Result 'data' $null @{ ok = $true; data = $reply }
Check '받은 할 일' (@($Todos | Where-Object { $_.title -eq '폰에서 적은 일' }).Count -eq 1)
Check '받은 메모장' ($script:PadText -eq '폰 패드') $script:PadText
Check '보낸 것 정리' ($DS.dirty.Count -eq 0) ($DS.dirty.Keys -join ',')
Check '번호' ($DS.rev -eq 7) $DS.rev
Stamp-DS
Check '받은 건 다시 안 보냄' ($DS.dirty.Count -eq 0) ($DS.dirty.Keys -join ',')
# 큰 내용은 조각으로
for ($i = 0; $i -lt 40; $i++) { [void](Add-Todo ("긴 할 일 $i " + ('가나다라' * 10))) }
$script:Sent.Clear(); $DS.busy = $false; Sync-DS
Check '조각 보내기' ($script:Sent[0].kind -eq 'up' -and [int]$script:Sent[0].p.n -gt 1) ("$($script:Sent[0].kind) n=$($script:Sent[0].p.n)")

"[PC↔휴대폰 보내기 · 사진]"
$Todos.Clear(); $Memos.Clear(); $Notes.Clear(); Stamp-DS; $DS.dirty = @{}; $DS.busy = $false
$r = Run-Intent (Get-Intent '방금 복사한 거 폰으로 보내줘'); Check '보내기 명령' ($DS.clipOut.Count -eq 1 -and $DS.clipOut[0].text -eq '복사한 글') $r.message
$script:Sent.Clear(); Sync-DS
$d = $script:Sent[0].p.d; $pad = '=' * ((4 - $d.Length % 4) % 4)
$body = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String(($d.Replace('-', '+').Replace('_', '/')) + $pad)) | ConvertFrom-Json
Check '보낸 글' (@($body.ch | Where-Object { $_.c -eq 'c' -and $_.v.text -eq '복사한 글' }).Count -eq 1)
$script:copied = ''
function Set-Clip($x) { $script:copied = $x; return $true }
$now = (Get-Date).ToUniversalTime().ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'")
$reply = ('{"ok":true,"rev":12,"items":[{"c":"c","id":"cc9","u":1,"r":11,"v":{"text":"폰에서 온 글","from":"android-ab","at":"' + $now + '"}},{"c":"m","id":"pm1","u":1,"r":12,"v":{"text":"","created":"' + $now + '","img":"c:photo123"}}]}') | ConvertFrom-Json
$script:Sent.Clear(); DS-Result 'data' $null @{ ok = $true; data = $reply }
Check '받은 글 복사' ($script:copied -eq '폰에서 온 글') $script:copied
Check '보낸 글 정리' ($DS.clipOut.Count -eq 0)
Check '사진 받기 요청' ($script:Sent.Count -eq 1 -and $script:Sent[0].kind -eq 'imgget') ($script:Sent | % { $_.kind })
Handle-GasResult 'imgget' $script:Sent[0].ctx @{ ok = $true; data = [pscustomobject]@{ b64 = 'AAAA' } }
$pm = $Memos | Where-Object { $_.id -eq 'pm1' }
Check '사진 저장' ($pm.img -eq 'p_photo123' -and (Test-Path (Join-Path $ShotDir 'p_photo123.png'))) $pm.img
# 속도: 할 일 300개에서 바뀜 확인
for ($i = 0; $i -lt 260; $i++) { [void]$Todos.Add((New-Todo "속도 시험 $i" (Get-Date) $false)) }
$ms = (Measure-Command { Stamp-DS }).TotalMilliseconds; $ms2 = (Measure-Command { Stamp-DS }).TotalMilliseconds
Check "바뀜 확인 속도 (처음 $([int]$ms)ms, 다음 $([int]$ms2)ms)" ($ms2 -lt 400)
Remove-Item $tmp -Recurse -Force
if ($fail) { "실패 $fail 개"; exit 1 } else { "모두 통과" }
