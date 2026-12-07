# 오목이 윈도우 엔진 일부를 리눅스 pwsh 에서 시험 (말로 시키기 · 말로 계산 · 휴대폰 동기화)
$ErrorActionPreference = 'Stop'
$src = Join-Path $PSScriptRoot '../windows/Omoki.ps1'
$tokens = $null; $errs = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile((Resolve-Path $src), [ref]$tokens, [ref]$errs)
# 맨 위 함수 정의만 불러오기
foreach ($f in $ast.EndBlock.Statements | Where-Object { $_ -is [System.Management.Automation.Language.FunctionDefinitionAst] }) { . ([scriptblock]::Create($f.Extent.Text)) }
# 필요한 맨 위 변수
$want = @('Inv', 'WeekKo', 'WeekIdx', 'AstSuffix', 'GroupOrder', 'Lunar', 'DsPart', 'EventWords')
foreach ($st in $ast.EndBlock.Statements | Where-Object { $_ -is [System.Management.Automation.Language.AssignmentStatementAst] }) {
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
$DS = @{ rev = [long]0; seen = $null; dirty = @{}; padAt = ''; busy = $false; applying = $false; next = (Get-Date); sent = @{}; up = $null; err = '' }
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

$fail = 0
function Check($name, $cond, $info = '') { if ($cond) { "  ok  $name" } else { "  XX  $name  $info"; $script:fail++ } }

"[말로 계산]"
Check '48000원 3명' ((Ko-Calc '48000원 3명이서 나누면').label -eq '= 1인당 16,000원') (Ko-Calc '48000원 3명이서 나누면').label
Check '12만원의 15%' ((Ko-Calc '12만원의 15%').label -eq '= 18,000원') (Ko-Calc '12만원의 15%').label
Check '3만원 20% 할인' ((Ko-Calc '3만원 20% 할인').label -eq '= 24,000원') (Ko-Calc '3만원 20% 할인').label
Check '4만 8천원 2명' ((Ko-Calc '4만 8천원 2명이서 나누면').label -eq '= 1인당 24,000원') (Ko-Calc '4만 8천원 2명이서 나누면').label

"[말로 시키기]"
$ax = Get-Ast; "    intents: $(@($ax.intents).Count), rx: $(@($ax.intents | Where-Object { $_.rx }).Count)"
$tx0 = Ast-Clean "브리핑해줘"; "    clean: [$tx0] match: $($ax.intents[0].rx.Match($tx0).Success) $(@($ax.intents | Where-Object { $_.id -eq "brief" })[0].re)"
[void](Add-Todo '보고서 제출 금요일'); [void](Add-Todo '주차 내역 정리 오늘')
$cases = [ordered]@{ '브리핑해줘' = 'brief'; '퇴근할게' = 'bye'; '보고서 끝났어' = 'todo_done'; '주차 내역 내일로 미뤄줘' = 'todo_snooze'; '보고서 중요 표시해줘' = 'todo_pri'
    '48000원 3명이서 나누면' = 'calc_ko'; '메모장에 프린터 견적 적어줘' = 'note_add'; '로또 번호 뽑아줘' = 'lotto'; '크리스마스까지 며칠' = 'until_holiday'; '몇 주차야' = 'weekno'
    '점심 메뉴 알려줘' = 'lunch'; '3시에 회의 준비 알려줘' = 'remind'; '내일 7시 알람' = 'alarm'; '완료한 거 정리해줘' = 'todo_clean'; '다음 회의 언제야' = 'next_event' }
foreach ($k in $cases.Keys) { $ia = Get-Intent $k; Check $k ($ia -and $ia.id -eq $cases[$k]) $(if ($ia) { $ia.id } else { '(없음)' }) }
foreach ($k in @('보고서 끝났어', '주차 내역 내일로 미뤄줘', '크리스마스까지 며칠', '몇 주차야', '48000원 3명이서 나누면', '내일 7시 알람', '메모장에 프린터 견적 적어줘', '퇴근까지 얼마나 남았어', '오늘 한 일')) {
    $ia = Get-Intent $k; $r = Run-Intent $ia; Check ("실행 " + $k) ($r -and $r.message -and -not $r.fail) ("$($r.message)".Replace("`n", ' / '))
    "        → " + ("$($r.message)".Replace("`n", ' / '))
}

"[휴대폰 동기화]"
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

Remove-Item $tmp -Recurse -Force
if ($fail) { "실패 $fail 개"; exit 1 } else { "모두 통과" }
