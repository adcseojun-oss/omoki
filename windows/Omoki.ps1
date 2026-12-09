# 오목이 - 데스크탑 비서 (Windows PowerShell 5.1 + WinForms + WebView2)
# 실행: start.vbs 더블클릭 (문제가 있으면 start_debug.bat 로 오류 확인)

$ErrorActionPreference = 'Stop'
$AppVersion = '3.14.0'
$WarningPreference = 'SilentlyContinue'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Net.Http

$DataDir = Join-Path $env:APPDATA 'Omoki'
if (-not (Test-Path $DataDir)) { New-Item -ItemType Directory -Path $DataDir | Out-Null }
$LogFile = Join-Path $DataDir 'error.log'
function Write-Log($msg) {
    try { Add-Content -Path $LogFile -Value ("[{0}] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $msg) -Encoding UTF8 } catch {}
}
trap { Write-Log ("시작 오류: {0} {1}" -f $_, $_.InvocationInfo.PositionMessage); break }

# ---- 중복 실행 방지 ----
$created = $false
$script:Mutex = New-Object System.Threading.Mutex($true, 'Local\OmokiDesktopAssistant', [ref]$created)
if (-not $created) {
    # 이미 켜져 있으면 켜져 있는 오목이에게 수첩을 열어 달라고 하고 끝
    $shown = $false
    try {
        $k = (Get-Content (Join-Path $DataDir 'ui.key') -Raw).Trim()
        foreach ($port in 47821..47824) {
            try {
                $wc = New-Object System.Net.WebClient
                $wc.Headers.Add('X-Omoki-Key', $k)
                $wc.Headers.Add('Content-Type', 'application/json')
                [void]$wc.UploadString("http://127.0.0.1:$port/api/show", '{}')
                $shown = $true; break
            } catch { }
        }
    } catch { }
    if (-not $shown) { [System.Windows.Forms.MessageBox]::Show('오목이가 이미 실행 중이에요. 작업표시줄 오른쪽 아이콘을 확인해 주세요.', '오목이') | Out-Null }
    exit
}

# ---- 포커스를 뺏지 않는 투명 창 ----
if (-not ('OmokiForm' -as [type])) {
    Add-Type -ReferencedAssemblies System.Windows.Forms, System.Drawing -IgnoreWarnings -WarningAction SilentlyContinue -TypeDefinition @'
using System;
using System.Windows.Forms;
public class OmokiForm : Form {
    public OmokiForm() {
        this.DoubleBuffered = true;
        this.SetStyle(ControlStyles.OptimizedDoubleBuffer | ControlStyles.AllPaintingInWmPaint, true);
    }
    protected override bool ShowWithoutActivation { get { return true; } }
    protected override CreateParams CreateParams {
        get {
            CreateParams cp = base.CreateParams;
            cp.ExStyle |= 0x80;        // WS_EX_TOOLWINDOW
            cp.ExStyle |= 0x08000000;  // WS_EX_NOACTIVATE
            return cp;
        }
    }
}
'@
}

[System.Windows.Forms.Application]::EnableVisualStyles()
[System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12
$Inv = [Globalization.CultureInfo]::InvariantCulture

# ================= 설정 / 저장 =================
$SettingsFile = Join-Path $DataDir 'settings.json'
$TokenFile    = Join-Path $DataDir 'gastoken.dat'
$TodoFile     = Join-Path $DataDir 'todos.json'
$MemoFile     = Join-Path $DataDir 'memos.json'
$OldRemFile   = Join-Path $DataDir 'reminders.json'
$StartupLink  = Join-Path ([Environment]::GetFolderPath('Startup')) 'Omoki.lnk'

$Cfg = @{
    wander = $true; chatter = $true; scale = 1.0; sound = $true
    gasUrl = ''; account = ''; accountName = ''; accountEmail = ''; linkMode = ''; widgetOn = $false; widgetPin = $false; widgetMode = 'desk'; widgetFold = $false; widgetX = $null; widgetY = $null; widgetW = 0; widgetH = 0; leadMin = 10; mailAlert = $true; syncMin = 3
    briefDate = ''; nudgeDate = ''; hotkey = 'win'
    opacity = 1.0; seasonal = $true; affection = 0; petDate = ''
    dndMeeting = $true; dndFrom = ''; dndTo = ''; dndUntil = ''
    briefTime = '08:30'; wrapTime = '17:30'; wrapOn = $true; lunchTime = '11:50'; lunchOn = $true; lunchDate = ''; nightDate = ''
    stretchMin = 60; waterMin = 90; eyeMin = 0; focusMin = 25; breakMin = 5
    city = '서울'; geoCity = ''; lat = $null; lon = $null; weatherOn = $true
    pcAlert = $true; diskWarnDate = ''; clipHistory = $true; snipPaste = $true; backupAt = ''
    autoUpdate = $true; lastVersion = ''; updateNotes = ''; updateFrom = ''; onboarded = $false
}
if (Test-Path $SettingsFile) {
    try {
        $j = Get-Content $SettingsFile -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($p in $j.PSObject.Properties) { $Cfg[$p.Name] = $p.Value }
    } catch { Write-Log "settings 읽기 실패: $_" }
}
$UrlFile = Join-Path $PSScriptRoot 'google\webapp_url.txt'
# 팀 연결 주소는 google\webapp_url.txt 가 기준 (업데이트로 바뀌면 따라감)
if (Test-Path $UrlFile) {
    try { $u = (Get-Content $UrlFile -Raw).Trim(); if ($u -match '^https://script\.google\.com/.+/exec$') { $Cfg.gasUrl = $u } } catch { }
}
function Save-Settings { try { ($Cfg | ConvertTo-Json) | Set-Content -Path $SettingsFile -Encoding UTF8 } catch { Write-Log "settings 저장 실패: $_" } }

function Get-Secret([string]$file) {
    if (-not (Test-Path $file)) { return $null }
    try {
        $sec = (Get-Content $file -Raw).Trim() | ConvertTo-SecureString
        $ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
        try { return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr) } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr) }
    } catch { Write-Log "보안 값 읽기 실패: $_"; return $null }
}
function Set-Secret([string]$file, [string]$plain) {
    $sec = ConvertTo-SecureString $plain.Trim() -AsPlainText -Force
    ConvertFrom-SecureString $sec | Set-Content -Path $file -Encoding ASCII   # 현재 윈도우 계정으로만 풀리게 암호화(DPAPI)
}

function Parse-Iso($sx) {
    if ($null -eq $sx -or "$sx" -eq '') { return $null }
    if ($sx -is [datetime]) { return $sx.ToLocalTime() }
    return [datetime]::Parse([string]$sx, $Inv, [Globalization.DateTimeStyles]::RoundtripKind).ToLocalTime()
}

# ---- 할 일 / 메모 ----
$Todos = New-Object System.Collections.ArrayList
$Memos = New-Object System.Collections.ArrayList

function Save-Todos {
    try {
        $arr = @($Todos | ForEach-Object {
            @{ id = $_.id; title = $_.title; due = $(if ($_.due) { $_.due.ToString('o') } else { $null }); hasTime = $_.hasTime
               done = $_.done; doneAt = $(if ($_.doneAt) { $_.doneAt.ToString('o') } else { $null }); notified = $_.notified; created = $_.created.ToString('o')
               pri = [bool]$_.pri; rep = [string]$_.rep; remind = [bool]$_.remind }
        })
        if ($arr.Count -eq 0) { '[]' | Set-Content $TodoFile -Encoding UTF8 } else { (ConvertTo-Json -InputObject $arr -Depth 4) | Set-Content $TodoFile -Encoding UTF8 }
    } catch { Write-Log "할 일 저장 실패: $_" }
    if ($script:DsReady) { Stamp-DS }
}
function Save-Memos {
    try {
        $arr = @($Memos | ForEach-Object { @{ id = $_.id; text = $_.text; created = $_.created.ToString('o'); img = [string]$_.img; rimg = [string]$_.rimg } })
        if ($arr.Count -eq 0) { '[]' | Set-Content $MemoFile -Encoding UTF8 } else { (ConvertTo-Json -InputObject $arr -Depth 4) | Set-Content $MemoFile -Encoding UTF8 }
    } catch { Write-Log "메모 저장 실패: $_" }
    if ($script:DsReady) { Stamp-DS }
}
function New-Todo([string]$title, $due, [bool]$hasTime) {
    return [pscustomobject]@{ id = [guid]::NewGuid().ToString('N'); title = $title; due = $due; hasTime = $hasTime
                              done = $false; doneAt = $null; notified = $false; created = (Get-Date); pri = $false; rep = ''; remind = $false }
}
if (Test-Path $TodoFile) {
    try {
        $arr = Get-Content $TodoFile -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($r in $arr) {
            if (-not $r -or -not $r.title) { continue }
            [void]$Todos.Add([pscustomobject]@{
                id = [string]$r.id; title = [string]$r.title; due = (Parse-Iso $r.due); hasTime = [bool]$r.hasTime
                done = [bool]$r.done; doneAt = (Parse-Iso $r.doneAt); notified = [bool]$r.notified
                created = $(if ($r.created) { Parse-Iso $r.created } else { Get-Date }); pri = [bool]$r.pri; rep = [string]$r.rep; remind = [bool]$r.remind })
        }
    } catch { Write-Log "할 일 읽기 실패: $_" }
}
if (Test-Path $MemoFile) {
    try {
        $arr = Get-Content $MemoFile -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($r in $arr) {
            if (-not $r -or (-not $r.text -and -not $r.img -and -not $r.rimg)) { continue }
            [void]$Memos.Add([pscustomobject]@{ id = [string]$r.id; text = [string]$r.text; created = (Parse-Iso $r.created); img = [string]$r.img; rimg = [string]$r.rimg })
        }
    } catch { Write-Log "메모 읽기 실패: $_" }
}
# 예전 버전의 알림을 할 일로 옮기기
if (Test-Path $OldRemFile) {
    try {
        $arr = Get-Content $OldRemFile -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($r in $arr) { if ($r -and $r.time) { [void]$Todos.Add((New-Todo ([string]$r.text) (Parse-Iso $r.time) $true)) } }
        Save-Todos
        Remove-Item $OldRemFile -Force
    } catch { Write-Log "예전 알림 옮기기 실패: $_" }
}

function Cleanup-Done {
    $limit = (Get-Date).AddDays(-7)
    $old = @($Todos | Where-Object { $_.done -and $_.doneAt -and $_.doneAt -lt $limit })
    foreach ($o in $old) { [void]$Todos.Remove($o) }
    if ($old.Count -gt 0) { Save-Todos }
    return $old.Count
}
[void](Cleanup-Done)

# ================= 날짜 알아듣기 =================
$WeekKo = @('일','월','화','수','목','금','토')
$WeekIdx = @{ '일' = 0; '월' = 1; '화' = 2; '수' = 3; '목' = 4; '금' = 5; '토' = 6 }

function Cut-Match([string]$t, $m) { return $t.Substring(0, $m.Index) + ' ' + $t.Substring($m.Index + $m.Length) }

function Parse-When([string]$text) {
    $now = Get-Date; $today = $now.Date
    $t = ' ' + $text + ' '
    $date = $null; $hour = $null; $min = 0

    $m = [regex]::Match($t, '(\d+)\s*(분|시간)\s*(후|뒤|있다가)')
    if ($m.Success) {
        $n = [int]$m.Groups[1].Value
        $due = if ($m.Groups[2].Value -eq '분') { $now.AddMinutes($n) } else { $now.AddHours($n) }
        $t = Cut-Match $t $m
        return @{ due = $due; hasTime = $true; title = (Clean-Title $t $text) }
    }

    $m = [regex]::Match($t, '(\d+)\s*일\s*(후|뒤)')
    if ($m.Success) { $date = $today.AddDays([int]$m.Groups[1].Value); $t = Cut-Match $t $m }

    if (-not $date) {
        $m = [regex]::Match($t, '(\d{1,2})\s*월\s*(\d{1,2})\s*일')
        if (-not $m.Success) { $m = [regex]::Match($t, '(?<![\d/])(\d{1,2})/(\d{1,2})(?![\d/])') }
        if ($m.Success) {
            $mo = [int]$m.Groups[1].Value; $d = [int]$m.Groups[2].Value
            if ($mo -ge 1 -and $mo -le 12 -and $d -ge 1 -and $d -le [DateTime]::DaysInMonth($today.Year, $mo)) {
                $date = New-Object DateTime($today.Year, $mo, $d)
                if ($date -lt $today) { $date = $date.AddYears(1) }
                $t = Cut-Match $t $m
            }
        }
    }
    if (-not $date) {
        $m = [regex]::Match($t, '(다음\s*주|담주)\s*([월화수목금토일])(요일)?')
        if ($m.Success) {
            $dow = [int]$today.DayOfWeek; $mondayOff = if ($dow -eq 0) { -6 } else { 1 - $dow }
            $nextMon = $today.AddDays($mondayOff + 7)
            $wi = $WeekIdx[$m.Groups[2].Value]; $off = if ($wi -eq 0) { 6 } else { $wi - 1 }
            $date = $nextMon.AddDays($off); $t = Cut-Match $t $m
        }
    }
    if (-not $date) {
        $m = [regex]::Match($t, '(이번\s*주\s*)?([월화수목금토일])요일')
        if ($m.Success) {
            $wi = $WeekIdx[$m.Groups[2].Value]
            $diff = ($wi - [int]$today.DayOfWeek + 7) % 7
            $date = $today.AddDays($diff); $t = Cut-Match $t $m
        }
    }
    if (-not $date) {
        foreach ($pair in @(@('내일\s*모레', 2), @('오늘', 0), @('내일', 1), @('모레', 2), @('글피', 3), @('주말', -1))) {
            $m = [regex]::Match($t, $pair[0])
            if ($m.Success) {
                if ($pair[1] -lt 0) { $date = $today.AddDays((6 - [int]$today.DayOfWeek + 7) % 7) }
                else { $date = $today.AddDays($pair[1]) }
                $t = Cut-Match $t $m; break
            }
        }
    }
    if (-not $date) {
        $m = [regex]::Match($t, '(?<![\d월/])(\d{1,2})\s*일(?!\s*(후|뒤|간|동안|째))')
        if ($m.Success) {
            $d = [int]$m.Groups[1].Value
            if ($d -ge 1 -and $d -le 31) {
                $y = $today.Year; $mo = $today.Month
                if ($d -lt $today.Day) { $mo++; if ($mo -gt 12) { $mo = 1; $y++ } }
                if ($d -le [DateTime]::DaysInMonth($y, $mo)) { $date = New-Object DateTime($y, $mo, $d); $t = Cut-Match $t $m }
            }
        }
    }

    # 시각
    $mer = ''
    $m = [regex]::Match($t, '(오전|오후|아침|낮|저녁|밤|새벽)?\s*(\d{1,2})\s*:\s*(\d{2})')
    if ($m.Success) { $mer = $m.Groups[1].Value; $hour = [int]$m.Groups[2].Value; $min = [int]$m.Groups[3].Value; $t = Cut-Match $t $m }
    else {
        $m = [regex]::Match($t, '(오전|오후|아침|낮|저녁|밤|새벽)?\s*(\d{1,2})\s*시(?!간)\s*(반|(\d{1,2})\s*분)?')
        if ($m.Success) {
            $mer = $m.Groups[1].Value; $hour = [int]$m.Groups[2].Value
            if ($m.Groups[3].Value -eq '반') { $min = 30 } elseif ($m.Groups[4].Success) { $min = [int]$m.Groups[4].Value }
            $t = Cut-Match $t $m
        } else {
            $m = [regex]::Match($t, '정오')
            if ($m.Success) { $hour = 12; $min = 0; $mer = '낮'; $t = Cut-Match $t $m }
        }
    }
    if ($null -ne $hour) {
        if ($mer -in @('오후','저녁','밤')) { if ($hour -lt 12) { $hour += 12 } }
        elseif ($mer -eq '낮') { if ($hour -le 6) { $hour += 12 } }
        elseif ($mer -in @('오전','아침','새벽')) { if ($hour -eq 12) { $hour = 0 } }
        elseif ($hour -ge 1 -and $hour -le 7) { $hour += 12 }
        if ($hour -gt 23 -or $min -gt 59) { $hour = $null }
    }

    $due = $null; $hasTime = $false
    if ($null -ne $hour) {
        if (-not $date) { $date = $today; $due = $date.AddHours($hour).AddMinutes($min); if ($due -lt $now) { $due = $due.AddDays(1) } }
        else { $due = $date.AddHours($hour).AddMinutes($min) }
        $hasTime = $true
    } elseif ($date) { $due = $date }
    return @{ due = $due; hasTime = $hasTime; title = (Clean-Title $t $text) }
}

function Clean-Title([string]$t, [string]$orig) {
    $c = [regex]::Replace($t, '(^|\s)(에|에는|까지|부터|쯤|경|중에|안에)(?=\s|$)', ' ')
    $c = [regex]::Replace($c, '\s+', ' ').Trim()
    if (-not $c) { return $orig.Trim() }
    return $c
}

function Format-When($due, [bool]$hasTime) {
    if (-not $due) { return '' }
    $today = (Get-Date).Date
    $dd = ($due.Date - $today).Days
    $day = switch ($dd) { 0 { '오늘' } 1 { '내일' } 2 { '모레' } default { '{0}/{1}({2})' -f $due.Month, $due.Day, $WeekKo[[int]$due.DayOfWeek] } }
    if ($hasTime) { return "$day " + $due.ToString('HH:mm') }
    return $day
}

$EventWords = '회의|미팅|약속|면담|점심|식사|회식|방문|교육|세미나|인터뷰|면접|통화|콜|진료|병원|행사|워크숍|출장|발표|모임|예약'
function Guess-Kind([string]$text, $p) {
    if ($text -match '^\s*(메모|memo)(\s*[:：]|\s)') { return 'memo' }
    if ($text -match '(매\s*일|날마다|매\s*주|매\s*(달|월)|평일\s*마다|매\s*평일|요일\s*마다|알려\s*줘|알려\s*주세요|리마인드)') { return 'todo' }
    if ($p.hasTime -and $text -match $EventWords) { return 'event' }
    if (-not $p.due -and $text.Length -ge 40) { return 'memo' }
    return 'todo'
}

# ================= 확장 기능: 공통 =================
if (-not ('OmokiSys' -as [type])) {
    Add-Type -IgnoreWarnings -WarningAction SilentlyContinue -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class OmokiSys {
    [StructLayout(LayoutKind.Sequential)] struct LASTINPUTINFO { public uint cbSize; public uint dwTime; }
    [DllImport("user32.dll")] static extern bool GetLastInputInfo(ref LASTINPUTINFO p);
    [DllImport("user32.dll")] public static extern uint GetClipboardSequenceNumber();
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr h);
    public static uint IdleMs() {
        LASTINPUTINFO li = new LASTINPUTINFO();
        li.cbSize = (uint)Marshal.SizeOf(li);
        if (!GetLastInputInfo(ref li)) return 0;
        return unchecked((uint)Environment.TickCount - li.dwTime);
    }
}
'@
}
try { Add-Type -AssemblyName System.IO.Compression.FileSystem } catch { }
Add-Type -AssemblyName System.Data

function Read-JsonFile([string]$path) {
    $list = New-Object System.Collections.ArrayList
    if (-not (Test-Path $path)) { return ,$list }
    try {
        $raw = Get-Content $path -Raw -Encoding UTF8
        if ($raw -and $raw.Trim()) { $x = $raw | ConvertFrom-Json; foreach ($r in $x) { if ($null -ne $r) { [void]$list.Add($r) } } }
    } catch { Write-Log "읽기 실패 ${path}: $_" }
    return ,$list
}
function Write-JsonFile([string]$path, $arr) {
    try {
        $a = @($arr)
        if ($a.Count -eq 0) { '[]' | Set-Content $path -Encoding UTF8 } else { (ConvertTo-Json -InputObject $a -Depth 6) | Set-Content $path -Encoding UTF8 }
    } catch { Write-Log "저장 실패 ${path}: $_" }
}
function Norm([string]$sx) { if (-not $sx) { return '' }; return ($sx.ToLower() -replace '\s', '') }
function Parse-Hm([string]$sx, [double]$defH) {
    $m = [regex]::Match([string]$sx, '^(\d{1,2}):(\d{2})$')
    if ($m.Success -and [int]$m.Groups[1].Value -lt 24 -and [int]$m.Groups[2].Value -lt 60) { return New-Object TimeSpan([int]$m.Groups[1].Value, [int]$m.Groups[2].Value, 0) }
    return [TimeSpan]::FromHours($defH)
}
function Set-Clip([string]$sx) {
    for ($i = 0; $i -lt 3; $i++) {
        try { [System.Windows.Forms.Clipboard]::SetText($sx); $Clip.seq = [OmokiSys]::GetClipboardSequenceNumber(); return $true } catch { Start-Sleep -Milliseconds 60 }
    }
    return $false
}
function Format-Num([double]$d, [string]$fmt = '#,0.##') {
    if ([Math]::Abs($d - [Math]::Round($d)) -lt 1e-9 -and [Math]::Abs($d) -lt 1e15) { return ([Math]::Round($d)).ToString('#,0', $Inv) }
    return $d.ToString($fmt, $Inv)
}

# ---- 반복 / 중요 / 알림 알아듣기 ----
function Parse-Extra([string]$text) {
    $t = ' ' + $text + ' '
    $r = @{ pri = $false; rep = ''; remind = $false; rest = $text }
    $m = [regex]::Match($t, '(?<=\s)(!{1,3}|중요|긴급|급함)(?=[\s:：])')
    if ($m.Success) { $r.pri = $true; $t = Cut-Match $t $m }
    elseif ($t -match '!+\s*$') { $r.pri = $true; $t = [regex]::Replace($t, '!+\s*$', ' ') }
    $m = [regex]::Match($t, '\s*(이?라고|하라고|하고|좀)?\s*(알려\s*줘요?|알려\s*주세요|알려\s*줄래|알림\s*줘|리마인드(\s*해?\s*줘)?|깨워\s*줘)[\s\.!~]*$')
    if ($m.Success) { $r.remind = $true; $t = $t.Substring(0, $m.Index) + $(if ($m.Groups[1].Value -eq '라고') { '기' } else { '' }) + ' ' }
    $m = [regex]::Match($t, '(매\s*평일|평일\s*마다|평일\s*매일|주중\s*매일)')
    if ($m.Success) { $r.rep = 'weekdays'; $t = Cut-Match $t $m }
    if (-not $r.rep) { $m = [regex]::Match($t, '(매\s*일|날마다)'); if ($m.Success) { $r.rep = 'daily'; $t = Cut-Match $t $m } }
    if (-not $r.rep) {
        $m = [regex]::Match($t, '매\s*주\s*([월화수목금토일])\s*(요일)?')
        if (-not $m.Success) { $m = [regex]::Match($t, '([월화수목금토일])\s*요일\s*마다') }
        if ($m.Success) { $r.rep = 'weekly:' + $WeekIdx[$m.Groups[1].Value]; $t = Cut-Match $t $m }
    }
    if (-not $r.rep) { $m = [regex]::Match($t, '매\s*주'); if ($m.Success) { $r.rep = 'weekly:' + [int](Get-Date).DayOfWeek; $t = Cut-Match $t $m } }
    if (-not $r.rep) {
        $m = [regex]::Match($t, '매\s*(달|월)\s*(말일?|마지막\s*날)')
        if ($m.Success) { $r.rep = 'monthly:L'; $t = Cut-Match $t $m }
        else {
            $m = [regex]::Match($t, '매\s*(달|월)\s*(\d{1,2})\s*일')
            if ($m.Success -and [int]$m.Groups[2].Value -ge 1 -and [int]$m.Groups[2].Value -le 31) { $r.rep = 'monthly:' + [int]$m.Groups[2].Value; $t = Cut-Match $t $m }
            else { $m = [regex]::Match($t, '매\s*(달|월)'); if ($m.Success) { $r.rep = 'monthly:' + (Get-Date).Day; $t = Cut-Match $t $m } }
        }
    }
    $r.rest = ([regex]::Replace($t, '\s+', ' ')).Trim()
    return $r
}
function Test-RepDay([string]$rep, [datetime]$d) {
    if ($rep -eq 'daily') { return $true }
    if ($rep -eq 'weekdays') { $w = [int]$d.DayOfWeek; return ($w -ge 1 -and $w -le 5) }
    if ($rep -match '^weekly:(\d)$') { return ([int]$d.DayOfWeek -eq [int]$Matches[1]) }
    if ($rep -eq 'monthly:L') { return ($d.Day -eq [DateTime]::DaysInMonth($d.Year, $d.Month)) }
    if ($rep -match '^monthly:(\d+)$') { $md = [Math]::Min([int]$Matches[1], [DateTime]::DaysInMonth($d.Year, $d.Month)); return ($d.Day -eq $md) }
    return $false
}
function Next-RepDate([string]$rep, [datetime]$from) {
    $d = $from.Date
    for ($i = 0; $i -lt 400; $i++) { if (Test-RepDay $rep $d) { return $d }; $d = $d.AddDays(1) }
    return $from.Date
}
function Format-Rep([string]$rep) {
    if (-not $rep) { return '' }
    if ($rep -eq 'daily') { return '매일' }
    if ($rep -eq 'weekdays') { return '평일마다' }
    if ($rep -match '^weekly:(\d)$') { return '매주 ' + $WeekKo[[int]$Matches[1]] + '요일' }
    if ($rep -eq 'monthly:L') { return '매월 말일' }
    if ($rep -match '^monthly:(\d+)$') { return '매월 ' + $Matches[1] + '일' }
    return ''
}
function Parse-Todo([string]$text) {
    $x = Parse-Extra $text
    $p = Parse-When $x.rest
    $due = $p.due; $hasTime = [bool]$p.hasTime; $title = $p.title
    if ($p.due -and $title -eq $x.rest.Trim()) { $title = '' }
    if ($x.rep) {
        $now = Get-Date
        $d0 = Next-RepDate $x.rep $now.Date
        if ($hasTime) {
            $due = $d0.AddHours($p.due.Hour).AddMinutes($p.due.Minute)
            if ($due -le $now) { $due = (Next-RepDate $x.rep $now.Date.AddDays(1)).AddHours($p.due.Hour).AddMinutes($p.due.Minute) }
        } else { $due = $d0 }
    }
    if (-not $title) { $title = if ($x.remind) { '알림' } else { $x.rest } }
    if (-not $title) { $title = '할 일' }
    return @{ title = $title; due = $due; hasTime = $hasTime; pri = [bool]$x.pri; rep = [string]$x.rep; remind = ([bool]$x.remind -and $hasTime) }
}
function Get-TodoPreview([string]$text) {
    $p = Parse-Todo $text
    $parts = @()
    $when = Format-When $p.due $p.hasTime
    if ($p.remind) { $parts += "알림 $when" } elseif ($when) { $parts += $when }
    if ($p.rep) { $parts += (Format-Rep $p.rep) }
    if ($p.pri) { $parts += '중요' }
    $parts += $p.title
    return ($parts -join ' · ')
}

# ---- 업무일지 ----
$JournalFile = Join-Path $DataDir 'journal.json'
$Journal = New-Object System.Collections.ArrayList
$LoggedEv = New-Object System.Collections.Generic.HashSet[string]
foreach ($r in (Read-JsonFile $JournalFile)) {
    try {
        $e = [pscustomobject]@{ at = (Parse-Iso $r.at); type = [string]$r.type; text = [string]$r.text; ref = [string]$r.ref; n = [int]$r.n }
        if (-not $e.at) { continue }
        [void]$Journal.Add($e)
        if ($e.type -eq 'event' -and $e.ref) { [void]$LoggedEv.Add($e.ref) }
    } catch { }
}
function Save-Journal { Write-JsonFile $JournalFile @($Journal | ForEach-Object { @{ at = $_.at.ToString('o'); type = $_.type; text = $_.text; ref = $_.ref; n = $_.n } }) }
function Add-Journal([string]$type, [string]$text, [string]$ref = '', [int]$n = 0) {
    [void]$Journal.Insert(0, [pscustomobject]@{ at = (Get-Date); type = $type; text = $text; ref = $ref; n = $n })
    while ($Journal.Count -gt 5000) { $Journal.RemoveAt($Journal.Count - 1) }
    Save-Journal
}
function Remove-Journal([string]$type, [string]$ref) {
    $x = @($Journal | Where-Object { $_.type -eq $type -and $_.ref -eq $ref })
    foreach ($e in $x) { [void]$Journal.Remove($e) }
    if ($x.Count -gt 0) { Save-Journal }
}

# ---- 바로가기 / 상용구 ----
$LinkFile = Join-Path $DataDir 'links.json'
$SnipFile = Join-Path $DataDir 'snippets.json'
$Links = New-Object System.Collections.ArrayList
$Snips = New-Object System.Collections.ArrayList
function Save-Links { Write-JsonFile $LinkFile @($Links | ForEach-Object { @{ id = $_.id; name = $_.name; target = $_.target } }) }
function Save-Snips { Write-JsonFile $SnipFile @($Snips | ForEach-Object { @{ id = $_.id; name = $_.name; text = $_.text } }) }
foreach ($r in (Read-JsonFile $LinkFile)) { if ($r.name -and $r.target) { [void]$Links.Add([pscustomobject]@{ id = [string]$r.id; name = [string]$r.name; target = [string]$r.target }) } }
foreach ($r in (Read-JsonFile $SnipFile)) { if ($r.name -and $r.text) { [void]$Snips.Add([pscustomobject]@{ id = [string]$r.id; name = [string]$r.name; text = [string]$r.text }) } }
if (-not (Test-Path $LinkFile)) {
    foreach ($d in @(@('지메일', 'https://mail.google.com/'), @('캘린더', 'https://calendar.google.com/'), @('다운로드', (Join-Path $env:USERPROFILE 'Downloads')))) {
        [void]$Links.Add([pscustomobject]@{ id = [guid]::NewGuid().ToString('N'); name = $d[0]; target = $d[1] })
    }
    Save-Links
}
if (-not (Test-Path $SnipFile)) {
    [void]$Snips.Add([pscustomobject]@{ id = [guid]::NewGuid().ToString('N'); name = '오늘'; text = '{오늘} ({요일})' })
    Save-Snips
}
function Expand-Snip([string]$sx) {
    $now = Get-Date
    $sx = $sx.Replace('{오늘}', $now.ToString('yyyy-MM-dd', $Inv)).Replace('{내일}', $now.AddDays(1).ToString('yyyy-MM-dd', $Inv))
    $sx = $sx.Replace('{날짜}', ('{0}월 {1}일' -f $now.Month, $now.Day)).Replace('{요일}', $WeekKo[[int]$now.DayOfWeek]).Replace('{시간}', $now.ToString('HH:mm'))
    return $sx
}
function Open-Target([string]$target) {
    $t = $target.Trim().Trim('"')
    if ($t -match '^(https?|ms-[a-z\-]+|mailto):') { Start-Process $t; return }
    if (Test-Path -LiteralPath $t) { Start-Process -FilePath $t; return }
    Start-Process $t
}

# ---- 시작 메뉴 프로그램 목록 ----
$script:AppIndex = $null
function Get-AppIndex {
    if ($script:AppIndex) { return ,$script:AppIndex }
    $list = New-Object System.Collections.ArrayList
    $sp = [Environment]::GetFolderPath('UserProfile')
    $builtin = @(@('메모장', 'notepad.exe'), @('계산기', 'calc.exe'), @('그림판', 'mspaint.exe'), @('명령 프롬프트', 'cmd.exe'), @('파워셸', 'powershell.exe'),
                 @('작업 관리자', 'taskmgr.exe'), @('제어판', 'control.exe'), @('윈도우 설정', 'ms-settings:'), @('탐색기', 'explorer.exe'), @('캡처 도구', 'ms-screenclip:'),
                 @('다운로드 폴더', (Join-Path $sp 'Downloads')), @('바탕화면', [Environment]::GetFolderPath('Desktop')), @('문서 폴더', [Environment]::GetFolderPath('MyDocuments')))
    foreach ($b in $builtin) { [void]$list.Add([pscustomobject]@{ name = $b[0]; target = $b[1]; key = (Norm $b[0]) }) }
    foreach ($root in @([Environment]::GetFolderPath('CommonStartMenu'), [Environment]::GetFolderPath('StartMenu'))) {
        try {
            Get-ChildItem -Path $root -Recurse -Filter '*.lnk' -ErrorAction SilentlyContinue | ForEach-Object {
                $n = $_.BaseName
                if ($n -notmatch '(?i)uninstall|제거|readme|도움말|help|website|웹 사이트|release notes|manual') { [void]$list.Add([pscustomobject]@{ name = $n; target = $_.FullName; key = (Norm $n) }) }
            }
        } catch { }
    }
    $script:AppIndex = $list
    return ,$list
}
function Find-Item($items, [string]$qx) {
    $nq = Norm $qx
    if (-not $nq) { return $null }
    $best = $null; $bestScore = 0
    foreach ($it in $items) {
        $k = if ($it.key) { $it.key } else { Norm $it.name }
        $sc = 0
        if ($k -eq $nq) { $sc = 3000 } elseif ($k.StartsWith($nq)) { $sc = 2000 - $k.Length } elseif ($k.Contains($nq)) { $sc = 1000 - $k.Length }
        if ($sc -gt $bestScore) { $bestScore = $sc; $best = $it }
    }
    return $best
}

# ---- 계산기 ----
function Try-Calc([string]$text) {
    $e = $text.Trim()
    $forced = $e.StartsWith('=')
    if ($forced) { $e = $e.Substring(1) }
    $e = $e -replace '[×xX]', '*' -replace '÷', '/' -replace ',', '' -replace '\s', ''
    if (-not $e -or $e -notmatch '^[\d\.\+\-\*/\(\)%]+$') { return $null }
    if ($e -notmatch '\d[\+\-\*/%]|\)') { return $null }
    if (-not $forced -and $e -notmatch '[\*\+%\(]') {
        $big = $false
        foreach ($mm in [regex]::Matches($e, '\d+(\.\d+)?')) { if ($mm.Value.Contains('.') -or [double]::Parse($mm.Value, $Inv) -ge 100) { $big = $true } }
        if (-not $big) { return $null }
    }
    $e = [regex]::Replace($e, '(\d+(\.\d+)?)%', '($1/100)')
    try { $v = (New-Object System.Data.DataTable).Compute($e, '') } catch { return $null }
    if ($null -eq $v -or $v -is [System.DBNull]) { return $null }
    try { $d = [double]$v } catch { return $null }
    if ([double]::IsInfinity($d) -or [double]::IsNaN($d)) { return $null }
    $sx = Format-Num $d '#,0.######'
    return @{ type = 'calc'; label = "= $sx"; value = $sx.Replace(',', '') }
}

# ---- 단위·환율 변환 ----
function New-Map($pairs) {
    $d = New-Object 'System.Collections.Generic.Dictionary[string,string]' ([System.StringComparer]::Ordinal)
    for ($i = 0; $i -lt $pairs.Count - 1; $i += 2) { $d[[string]$pairs[$i]] = [string]$pairs[$i + 1] }
    return ,$d
}
$UnitAlias = New-Map @('km', 'km', '킬로미터', 'km', 'm', 'm', '미터', 'm', 'cm', 'cm', '센치', 'cm', '센티', 'cm', '센티미터', 'cm', 'mm', 'mm', '밀리미터', 'mm', 'mi', 'mi', 'mile', 'mi', 'miles', 'mi', '마일', 'mi', 'in', 'in', 'inch', 'in', 'inches', 'in', '인치', 'in', 'ft', 'ft', 'feet', 'ft', 'foot', 'ft', '피트', 'ft', 'yd', 'yd', '야드', 'yd', 'kg', 'kg', '킬로그램', 'kg', '키로', 'kg', 'g', 'g', '그램', 'g', 'lb', 'lb', 'lbs', 'lb', '파운드', 'lb', 'oz', 'oz', '온스', 'oz', '근', 'geun', '평', 'pyeong', '㎡', 'm2', 'm2', 'm2', 'm²', 'm2', '제곱미터', 'm2', '헤베', 'm2', 'l', 'l', '리터', 'l', 'ml', 'ml', '밀리리터', 'ml', 'gal', 'gal', '갤런', 'gal', '℃', 'c', '°c', 'c', 'c', 'c', '섭씨', 'c', '도', 'c', '℉', 'f', '°f', 'f', 'f', 'f', '화씨', 'f', 'kb', 'kb', 'mb', 'mb', 'gb', 'gb', 'tb', 'tb', '기가', 'gb', '메가', 'mb', '테라', 'tb')
$UnitDef = @{
    'km' = @('len', 1000.0); 'm' = @('len', 1.0); 'cm' = @('len', 0.01); 'mm' = @('len', 0.001); 'mi' = @('len', 1609.344); 'in' = @('len', 0.0254); 'ft' = @('len', 0.3048); 'yd' = @('len', 0.9144)
    'kg' = @('w', 1.0); 'g' = @('w', 0.001); 'lb' = @('w', 0.45359237); 'oz' = @('w', 0.028349523125); 'geun' = @('w', 0.6)
    'pyeong' = @('a', 3.305785); 'm2' = @('a', 1.0)
    'l' = @('v', 1.0); 'ml' = @('v', 0.001); 'gal' = @('v', 3.785411784)
    'c' = @('t', 0.0); 'f' = @('t', 0.0)
    'kb' = @('d', 1024.0); 'mb' = @('d', 1048576.0); 'gb' = @('d', 1073741824.0); 'tb' = @('d', 1099511627776.0)
}
$UnitTo = @{ 'km' = 'mi'; 'mi' = 'km'; 'm' = 'ft'; 'ft' = 'm'; 'cm' = 'in'; 'in' = 'cm'; 'mm' = 'in'; 'yd' = 'm'; 'kg' = 'lb'; 'lb' = 'kg'; 'g' = 'oz'; 'oz' = 'g'; 'geun' = 'kg'
             'pyeong' = 'm2'; 'm2' = 'pyeong'; 'l' = 'gal'; 'gal' = 'l'; 'ml' = 'l'; 'c' = 'f'; 'f' = 'c'; 'kb' = 'mb'; 'mb' = 'gb'; 'gb' = 'mb'; 'tb' = 'gb' }
$UnitName = @{ 'km' = 'km'; 'm' = 'm'; 'cm' = 'cm'; 'mm' = 'mm'; 'mi' = '마일'; 'in' = '인치'; 'ft' = '피트'; 'yd' = '야드'; 'kg' = 'kg'; 'g' = 'g'; 'lb' = '파운드'; 'oz' = '온스'; 'geun' = '근'
               'pyeong' = '평'; 'm2' = '㎡'; 'l' = 'L'; 'ml' = 'mL'; 'gal' = '갤런'; 'c' = '°C'; 'f' = '°F'; 'kb' = 'KB'; 'mb' = 'MB'; 'gb' = 'GB'; 'tb' = 'TB' }
$CurAlias = New-Map @('달러', 'USD', '달라', 'USD', '불', 'USD', 'usd', 'USD', '$', 'USD', '엔', 'JPY', '엔화', 'JPY', 'jpy', 'JPY', '유로', 'EUR', 'eur', 'EUR', '€', 'EUR', '위안', 'CNY', '위안화', 'CNY', 'cny', 'CNY', '파운드화', 'GBP', 'gbp', 'GBP', '원', 'KRW', '원화', 'KRW', 'krw', 'KRW')
$CurName = @{ 'USD' = '달러'; 'JPY' = '엔'; 'EUR' = '유로'; 'CNY' = '위안'; 'GBP' = '파운드'; 'KRW' = '원' }

$RatesFile = Join-Path $DataDir 'rates.json'
$Rates = @{ at = [datetime]::MinValue; r = $null; nextTry = [datetime]::MinValue }
try {
    if (Test-Path $RatesFile) {
        $rj = Get-Content $RatesFile -Raw -Encoding UTF8 | ConvertFrom-Json
        $h = @{}; foreach ($p in $rj.rates.PSObject.Properties) { $h[$p.Name] = [double]$p.Value }
        if ($h['KRW']) { $Rates.r = $h; $Rates.at = Parse-Iso $rj.at }
    }
} catch { }
function Request-Rates {
    if (((Get-Date) - $Rates.at).TotalHours -lt 12 -or (Get-Date) -lt $Rates.nextTry) { return }
    $Rates.nextTry = (Get-Date).AddMinutes(5)
    Start-Fetch 'rates' 'https://open.er-api.com/v6/latest/USD'
}

function Resolve-UnitTok([string]$tk) {
    foreach ($cand in @($tk, [regex]::Replace($tk, '(으로|로|은|는|을|를|에서|이면|면|이야|야|이|가|에)$', ''))) {
        if (-not $cand) { continue }
        if ($CurAlias.ContainsKey($cand)) { return @('cur', $CurAlias[$cand]) }
        if ($UnitAlias.ContainsKey($cand)) { return @('unit', $UnitAlias[$cand]) }
    }
    return $null
}
function Try-Convert([string]$text) {
    $t = $text.Trim().ToLower()
    $pre = $null
    if ($t.StartsWith('$')) { $pre = @('cur', 'USD'); $t = $t.Substring(1).Trim() }
    elseif ($t.StartsWith('€')) { $pre = @('cur', 'EUR'); $t = $t.Substring(1).Trim() }
    $m = [regex]::Match($t, '^(-?\d[\d,]*(?:\.\d+)?)\s*(억|만|천)?\s*(.*)$')
    if (-not $m.Success) { return $null }
    try { $num = [double]::Parse($m.Groups[1].Value.Replace(',', ''), $Inv) } catch { return $null }
    switch ($m.Groups[2].Value) { '억' { $num *= 1e8 } '만' { $num *= 1e4 } '천' { $num *= 1e3 } }
    $rest = [regex]::Replace($m.Groups[3].Value, '(몇|얼마|변환|환산|계산|\?|→|->|=|\bto\b|\bin\b|정도|쯤)', ' ')
    $units = New-Object System.Collections.ArrayList
    if ($pre) { [void]$units.Add($pre) }
    foreach ($tk in ($rest -split '[\s,]+')) {
        if (-not $tk) { continue }
        $u = Resolve-UnitTok $tk
        if (-not $u) { return $null }
        [void]$units.Add($u)
    }
    if ($units.Count -lt 1 -or $units.Count -gt 2) { return $null }
    $from = $units[0]
    if ($from[0] -eq 'cur') {
        $fc = $from[1]
        $tc = if ($units.Count -eq 2) { if ($units[1][0] -ne 'cur') { return $null }; $units[1][1] } elseif ($fc -eq 'KRW') { 'USD' } else { 'KRW' }
        if ($fc -eq $tc) { return $null }
        if (-not $Rates.r) { Request-Rates; return @{ type = 'none'; label = '환율 정보를 받아오는 중이에요. 잠시 뒤 다시 해 보세요.' } }
        Request-Rates
        $res = $num / $Rates.r[$fc] * $Rates.r[$tc]
        $fmt = if ($tc -in @('KRW', 'JPY')) { '#,0' } else { '#,0.00' }
        $sx = $res.ToString($fmt, $Inv)
        return @{ type = 'conv'; label = ("{0}{1} = {2}{3}" -f (Format-Num $num), $CurName[$fc], $sx, $CurName[$tc]); value = $sx.Replace(',', '') }
    }
    $fu = $from[1]
    $tu = if ($units.Count -eq 2) { if ($units[1][0] -ne 'unit') { return $null }; $units[1][1] } else { $UnitTo[$fu] }
    if (-not $tu -or $fu -eq $tu) { return $null }
    $fd = $UnitDef[$fu]; $td = $UnitDef[$tu]
    if ($fd[0] -ne $td[0]) { return $null }
    if ($fd[0] -eq 't') { $res = if ($fu -eq 'c') { $num * 9 / 5 + 32 } else { ($num - 32) * 5 / 9 } }
    else { $res = $num * $fd[1] / $td[1] }
    $sx = Format-Num $res '#,0.###'
    return @{ type = 'conv'; label = ("{0} {1} = {2} {3}" -f (Format-Num $num '#,0.###'), $UnitName[$fu], $sx, $UnitName[$tu]); value = $sx.Replace(',', '') }
}

# ---- 날짜 계산 ----
function Format-DateKo([datetime]$d) { return ('{0}년 {1}월 {2}일 ({3})' -f $d.Year, $d.Month, $d.Day, $WeekKo[[int]$d.DayOfWeek]) }
function Try-DateCalc([string]$text) {
    $t = $text.Trim()
    $today = (Get-Date).Date
    $m = [regex]::Match($t, '^(오늘\s*(부터|로부터|기준)?\s*)?(\d{1,5})\s*일\s*(뒤|후|째)\s*(는|은|가|이)?\s*(언제|며칠|무슨\s*요일|몇\s*일)?\s*(이야|야|이지|지|일까)?\s*\??$')
    if ($m.Success) {
        $n = [int]$m.Groups[3].Value
        $d = if ($m.Groups[4].Value -eq '째') { $today.AddDays($n - 1) } else { $today.AddDays($n) }
        return @{ type = 'date'; label = ("{0}일 {1} → {2}" -f $n, $m.Groups[4].Value, (Format-DateKo $d)); value = (Format-DateKo $d) }
    }
    $m = [regex]::Match($t, '^(\d{1,5})\s*일\s*전\s*(은|는)?\s*(언제|며칠)?\s*\??$')
    if ($m.Success) {
        $d = $today.AddDays(-[int]$m.Groups[1].Value)
        return @{ type = 'date'; label = ("{0}일 전 → {1}" -f $m.Groups[1].Value, (Format-DateKo $d)); value = (Format-DateKo $d) }
    }
    $m = [regex]::Match($t, '^(d-?day|디데이)?\s*((\d{4})\s*[년\.\-/]\s*)?(\d{1,2})\s*(월|[\./\-])\s*(\d{1,2})\s*일?\s*(까지|은|는|이|가)?\s*(며칠|몇\s*일|디데이|d-?day|무슨\s*요일|요일|남았\S*)?\s*\??$', 'IgnoreCase')
    if ($m.Success -and ($m.Groups[1].Success -or $m.Groups[8].Success)) {
        $y = if ($m.Groups[3].Success) { [int]$m.Groups[3].Value } else { $today.Year }
        $mo = [int]$m.Groups[4].Value; $dd = [int]$m.Groups[6].Value
        if ($mo -lt 1 -or $mo -gt 12 -or $dd -lt 1 -or $dd -gt [DateTime]::DaysInMonth($y, $mo)) { return $null }
        $d = New-Object DateTime($y, $mo, $dd)
        if (-not $m.Groups[3].Success -and $d -lt $today -and $m.Groups[8].Value -notmatch '요일') { $d = $d.AddYears(1) }
        $diff = ($d - $today).Days
        $dl = if ($diff -eq 0) { 'D-Day' } elseif ($diff -gt 0) { "D-$diff" } else { 'D+' + (-$diff) }
        return @{ type = 'date'; label = ("{0} · {1}" -f $dl, (Format-DateKo $d)); value = ("{0} ({1})" -f (Format-DateKo $d), $dl) }
    }
    return $null
}

# ---- 명령 ----
$Commands = @(
    @{ id = 'focus'; keys = @('집중', '포모도로', '뽀모도로', '타이머') }
    @{ id = 'focusoff'; keys = @('집중그만', '그만', '타이머끄기', '집중끝') }
    @{ id = 'capture'; keys = @('캡처', '캡쳐', '스크린샷', '화면캡처') }
    @{ id = 'dnd'; keys = @('조용히', '방해금지') }
    @{ id = 'dndoff'; keys = @('조용히끄기', '방해금지끄기', '알림켜기') }
    @{ id = 'clip'; keys = @('클립보드', '클립') }
    @{ id = 'log'; keys = @('업무일지', '일지', '기록', '통계') }
    @{ id = 'tool'; keys = @('도구', '상용구', '바로가기') }
    @{ id = 'weather'; keys = @('날씨', '미세먼지') }
    @{ id = 'nb'; keys = @('수첩') }
    @{ id = 'set'; keys = @('설정') }
    @{ id = 'home'; keys = @('쉬기', '집', '자러가') }
)
function New-CmdAction([string]$id, [int]$arg) {
    $label = switch ($id) {
        'focus' { $mn = if ($arg -gt 0) { $arg } else { [int]$Cfg.focusMin }; "집중 타이머 {0}분 시작" -f $mn }
        'focusoff' { '집중 타이머 끄기' }
        'capture' { '화면 캡처해서 메모에 붙이기' }
        'dnd' { $mn = if ($arg -gt 0) { $arg } else { 60 }; "{0}분 동안 조용히 (방해 금지)" -f $mn }
        'dndoff' { '방해 금지 끄기' }
        'clip' { '클립보드 기록 보기' }
        'log' { '업무일지·통계 보기' }
        'tool' { '도구 탭 열기 (바로가기·상용구)' }
        'weather' { '날씨 보기' }
        'nb' { '수첩 열기' }
        'set' { '설정 열기' }
        'home' { '오목이 집에 보내기' }
    }
    return @{ type = 'cmd'; id = $id; arg = $arg; label = $label }
}
$AppAlias = New-Map @('엑셀', 'excel', '워드', 'word', '파워포인트', 'powerpoint', '피피티', 'powerpoint', 'ppt', 'powerpoint', '크롬', 'chrome', '엣지', 'edge', '슬랙', 'slack', '팀즈', 'teams', '아웃룩', 'outlook', '원노트', 'onenote', '노션', 'notion', '줌', 'zoom', '카톡', '카카오톡', '브이에스코드', 'visual studio code', '비주얼스튜디오코드', 'visual studio code', 'vscode', 'visual studio code', '한글', '한글', '구글크롬', 'chrome', '파이어폭스', 'firefox', '스포티파이', 'spotify')
# ================= 말로 시키기 (ui\assistant.json 사전) =================
if (-not ('OmokiVol' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class OmokiVol {
    [DllImport("user32.dll")] static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
    public static void Press(byte vk, int times) { for (int i = 0; i < times; i++) { keybd_event(vk, 0, 0, UIntPtr.Zero); keybd_event(vk, 0, 2, UIntPtr.Zero); } }
}
'@
}
$script:Ast = $null
$AstSuffix = '(앱|어플|어플리케이션|프로그램|사이트|홈페이지|홈피|웹사이트|창|화면|좀|을|를|은|는|이|가|에|로|으로|에서)$'
function Get-Ast {
    if ($script:Ast) { return $script:Ast }
    $ax = $null
    try { $ax = [System.IO.File]::ReadAllText((Join-Path $UiDir 'assistant.json'), [System.Text.Encoding]::UTF8) | ConvertFrom-Json } catch { Write-Log "assistant.json 읽기 실패: $_" }
    if (-not $ax) { $ax = [pscustomobject]@{ apps = @(); sites = @(); folders = @(); settings = @(); intents = @(); chat = [pscustomobject]@{}; help = @() } }
    foreach ($it in $ax.intents) {
        try { $it | Add-Member -NotePropertyName rx -NotePropertyValue ([regex]::new([string]$it.re, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)) -Force }
        catch { Write-Log "명령 패턴 오류 $($it.id): $_" }
    }
    foreach ($grp in @($ax.apps, $ax.sites, $ax.folders, $ax.settings)) {
        foreach ($it in $grp) { $ks = @((Norm $it.n)) + @($it.a | ForEach-Object { Norm $_ }); $it | Add-Member -NotePropertyName ks -NotePropertyValue $ks -Force }
    }
    $ro = [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
    $nr = @(); foreach ($n in @($ax.norm)) { if ($n) { try { $nr += ,@([regex]::new([string]$n[0], $ro), [string]$n[1]) } catch { Write-Log "말투 규칙 오류: $($n[0])" } } }
    $fr = @(); foreach ($n in @($ax.splitfix)) { if ($n) { try { $fr += ,@([regex]::new([string]$n[0], $ro), [string]$n[1]) } catch { } } }
    $ax | Add-Member -NotePropertyName normRx -NotePropertyValue $nr -Force
    $ax | Add-Member -NotePropertyName fixRx -NotePropertyValue $fr -Force
    foreach ($k in @('ctx', 'split', 'ask')) { $rv = $null; if ($ax.$k) { try { $rv = [regex]::new([string]$ax.$k, $(if ($k -eq 'split') { [System.Text.RegularExpressions.RegexOptions]::None } else { $ro })) } catch { } }; $ax | Add-Member -NotePropertyName ($k + 'Rx') -NotePropertyValue $rv -Force }
    $script:Ast = $ax
    return $ax
}
# ---------- 대화를 더 잘 알아듣기: 말투 다듬기 · 앞 대화 이어받기 · 여러 요청 · '혹시 이거요?' ----------
$AstCtx = @{ lastTodo = ''; lastAt = [datetime]::MinValue; last = $null; undo = $null }
function Ast-NormText([string]$tx) { $ax = Get-Ast; foreach ($n in $ax.normRx) { $tx = $n[0].Replace($tx, $n[1]) }; return ($tx -replace '\s+', ' ').Trim() }
function Ast-CtxText([string]$tx) {
    $ax = Get-Ast
    if (-not $ax.ctxRx -or -not $AstCtx.lastTodo -or ((Get-Date) - $AstCtx.lastAt).TotalMinutes -gt 60) { return $tx }
    return $ax.ctxRx.Replace($tx, $AstCtx.lastTodo.Replace('$', '$$'), 1)
}
function Ast-Guess([string]$tx) {
    $ax = Get-Ast; $k = $tx.ToLower(); $k2 = $k -replace '\s', ''; $best = $null; $bs = 0
    foreach ($g in @($ax.guess)) { $sc = 0; foreach ($w in @($g[0])) { if ($k.Contains($w) -or $k2.Contains(($w -replace '\s', ''))) { $sc += $w.Length } }; if ($sc -gt $bs) { $bs = $sc; $best = [string]$g[1] } }
    return $best
}
function Ast-Understand([string]$text) {
    $ax = Get-Ast; $t0 = Ast-Clean $text; if (-not $t0) { return $null }
    $tt = Ast-CtxText (Ast-NormText $t0)
    if ($ax.splitRx) {
        $sx = $tt; foreach ($f in $ax.fixRx) { $sx = $f[0].Replace($sx, $f[1]) }
        $parts = @($ax.splitRx.Split($sx) | ForEach-Object { $_.Trim() } | Where-Object { $_ })
        if ($parts.Count -ge 2 -and $parts.Count -le 4) {
            $list = @()
            foreach ($pt in $parts) { $pa = Get-Intent $pt; if (-not $pa) { $pa = Get-Intent (Ast-CtxText (Ast-NormText $pt)) }; if (-not $pa -or $pa.op -in @('undo', 'again')) { $list = $null; break }; $list += $pa }
            if ($list) { return @{ type = 'intent'; id = 'multi'; op = 'multi'; list = $list; a = ''; n = 0; x = ''; label = (($list | ForEach-Object { $_.label }) -join ' + ') } }
        }
    }
    $it = Get-Intent $text; if ($it) { return $it }
    if ($tt -ne $t0) { $it = Get-Intent $tt; if ($it) { return $it } }
    if ($ax.askRx -and $ax.askRx.IsMatch($text)) {
        $g = Ast-Guess $t0
        if ($g) { $inner = Get-Intent $g; if ($inner) { return @{ type = 'intent'; id = 'suggest'; op = 'suggest'; inner = $inner; a = ''; n = 0; x = ''; label = ('혹시 이거요? · ' + $inner.label) } } }
    }
    return $null
}
function Copy-Obj($o) { if ($o -is [hashtable]) { return $o.Clone() }; return $o.psobject.Copy() }
function Ast-Snap([string]$label) { $AstCtx.undo = @{ at = Get-Date; label = $label; todos = @($Todos | ForEach-Object { Copy-Obj $_ }); memos = @($Memos | ForEach-Object { Copy-Obj $_ }); pad = $script:PadText } }
function Ast-Undo {
    $u = $AstCtx.undo
    if (-not $u -or ((Get-Date) - $u.at).TotalMinutes -gt 30) { return (Ast-Say '되돌릴 게 없어요. (말로 한 일만, 30분 안에 되돌릴 수 있어요)' 5) }
    $AstCtx.undo = $null
    $Todos.Clear(); foreach ($x in $u.todos) { [void]$Todos.Add($x) }; Save-Todos
    $Memos.Clear(); foreach ($x in $u.memos) { [void]$Memos.Add($x) }; Save-Memos
    if ([string]$u.pad -ne [string]$script:PadText) { Save-Pad ([string]$u.pad) }
    Play-Chirp 'happy'
    return (Ast-Say ('되돌렸어요 ↩ · ' + $u.label) 5)
}
function Ast-Clean([string]$tx) {
    $tx = $tx.Trim() -replace '[?!.~ㅎㅋㅠㅜ]+$', ''
    $tx = $tx -replace '^(오목아|오목이야|오목이|목아)\s*[,!]?\s*', ''
    return ($tx -replace '\s+', ' ').Trim()
}
function Ast-Lookup([string]$nm) {
    $ax = Get-Ast
    $kq = (Norm $nm) -replace '[!?.~,]', ''
    for ($tr = 0; $tr -lt 4 -and $kq; $tr++) {
        foreach ($it in $ax.apps) { if ($it.ks -contains $kq) { return @{ kind = 'app'; item = $it } } }
        foreach ($it in $ax.sites) { if ($it.ks -contains $kq) { return @{ kind = 'site'; item = $it } } }
        foreach ($it in $ax.folders) { if ($it.ks -contains $kq) { return @{ kind = 'folder'; item = $it } } }
        foreach ($it in $ax.settings) { if ($it.ks -contains $kq) { return @{ kind = 'setting'; item = $it } } }
        $k2 = $kq -replace $AstSuffix, ''
        if ($k2 -eq $kq -or -not $k2) { break }
        $kq = $k2
    }
    return $null
}
function Ast-StrictFind($items, [string]$qx) {
    $nq = Norm $qx
    if (-not $nq) { return $null }
    $best = $null; $bs = 0
    foreach ($it in $items) {
        $kk = if ($it.key) { [string]$it.key } else { Norm $it.name }
        $sc = 0
        if ($kk -eq $nq) { $sc = 3000 } elseif ($kk.StartsWith($nq)) { $sc = 2000 - $kk.Length } elseif ($nq.Length -ge 3 -and $kk.Contains($nq)) { $sc = 1000 - $kk.Length }
        if ($sc -gt $bs) { $bs = $sc; $best = $it }
    }
    return $best
}
function Ast-Resolve([string]$nm) {
    $nm = $nm.Trim()
    if (-not $nm) { return $null }
    $hit = Ast-Lookup $nm
    if ($hit) {
        $it = $hit.item
        if ($hit.kind -eq 'app') {
            $apps = Get-AppIndex
            foreach ($wn in @($it.win)) { if (-not $wn) { continue }; $ap = Ast-StrictFind $apps $wn; if ($ap) { return @{ name = [string]$it.n; target = $ap.target } } }
            if ($it.url) { return @{ name = [string]$it.n; url = [string]$it.url } }
            return @{ name = [string]$it.n; missing = $true }
        }
        if ($hit.kind -eq 'site') { return @{ name = [string]$it.n; url = [string]$it.url } }
        if ($hit.kind -eq 'folder') { return @{ name = [string]$it.n; folder = [string]$it.id } }
        if ($hit.kind -eq 'setting') { if ($it.win) { return @{ name = [string]$it.n; uri = [string]$it.win } }; return @{ name = [string]$it.n; missing = $true } }
    }
    $ln = Ast-StrictFind $Links $nm
    if ($ln) { return @{ name = [string]$ln.name; target = $ln.target } }
    $ap2 = Ast-StrictFind (Get-AppIndex) $nm
    if ($ap2) { return @{ name = [string]$ap2.name; target = $ap2.target } }
    $u = $nm -replace '\s', ''
    if ($u -match '^(https?://)?[\w-]+(\.[\w-]+)+(/\S*)?$') { return @{ name = $u; url = $(if ($u -match '^https?:') { $u } else { 'https://' + $u }) } }
    return $null
}
function Ast-FolderPath([string]$id) {
    switch ($id) {
        'downloads' { return (Join-Path $env:USERPROFILE 'Downloads') }
        'desktop' { return [Environment]::GetFolderPath('Desktop') }
        'documents' { return [Environment]::GetFolderPath('MyDocuments') }
        'pictures' { return [Environment]::GetFolderPath('MyPictures') }
        'videos' { return [Environment]::GetFolderPath('MyVideos') }
        'music' { return [Environment]::GetFolderPath('MyMusic') }
        'shots' { return $ShotDir }
    }
    return $env:USERPROFILE
}
function Get-Intent([string]$text) {
    $tx = Ast-Clean $text
    if (-not $tx) { return $null }
    $ax = Get-Ast
    foreach ($it in $ax.intents) {
        if (-not $it.rx) { continue }
        $mx = $it.rx.Match($tx)
        if (-not $mx.Success) { continue }
        $aa = if ($it.a) { $mx.Groups[[int]$it.a].Value.Trim() } else { '' }
        $nn = 0; if ($it.n) { [void][int]::TryParse($mx.Groups[[int]$it.n].Value, [ref]$nn) }
        $xx = if ($it.x) { $mx.Groups[[int]$it.x].Value.Trim() } else { '' }
        $uu = if ($it.u) { $mx.Groups[[int]$it.u].Value } else { '' }
        $act = @{ type = 'intent'; id = [string]$it.id; op = [string]$it.op; a = $aa; n = $nn; x = $xx; u = $uu; label = [string]$it.label; res = $null }
        $skip = $false
        if ($act.op -eq 'open') {
            $rr = Ast-Resolve $aa
            if (-not $rr) { $skip = $true }
            else { $act.res = $rr; $act.label = $(if ($rr.missing) { "$($rr.name) (이 PC에 없어요)" } else { "열기 · $($rr.name)" }) }
        } elseif ($act.op -eq 'close') {
            $hc = Ast-Lookup $aa
            if (-not $hc -or $hc.kind -ne 'app' -or @($hc.item.proc).Count -eq 0) { $skip = $true }
            else { $act.res = @{ name = [string]$hc.item.n; proc = @($hc.item.proc) }; $act.label = "$($hc.item.n) 끄기" }
        } elseif ($act.op -eq 'search' -and $act.id -eq 'search') {
            $r2 = Ast-Resolve $aa
            if ($r2 -and -not $r2.missing) { $act.op = 'open'; $act.res = $r2; $act.label = "열기 · $($r2.name)" }
        } elseif ($act.op -in @('memo', 'todo', 'event', 'search', 'map', 'translate', 'noteadd', 'copy', 'share', 'chars', 'sendto') -and -not $aa) { $skip = $true }
        elseif ($act.op -in @('tododone', 'tododel', 'todosnooze', 'todopri') -and -not (Ast-FindTodo $aa)) { $skip = $true }
        elseif ($act.op -eq 'calc' -and -not (Ko-Calc $aa)) { $skip = $true }
        if ($skip) { continue }
        if ($act.op -eq 'widget' -and $xx -match '꺼|숨겨|닫아|치워') { $act.label = '바탕화면 메모 숨기기' }
        if ($act.op -eq 'focus' -and -not $act.n) { $act.n = [int]$Cfg.focusMin; if (-not $act.n) { $act.n = 25 } }
        if ($act.op -eq 'timer') { if ($uu -eq '초') { $act.n = [Math]::Max(1, [int][Math]::Ceiling($act.n / 60)) }; if (-not $act.n) { $act.n = 5 } }
        if ($act.op -eq 'dnd') { if (-not $act.n) { $act.n = 60 }; if ($uu -eq '시간') { $act.n = $act.n * 60 } }
        if ($act.id -in @('schedule', 'schedule2') -and -not $act.x) { $act.x = '오늘' }
        $ash = if ($aa.Length -gt 24) { $aa.Substring(0, 23) + '…' } else { $aa }
        $act.label = $act.label.Replace('{a}', $ash).Replace('{n}', [string]$act.n).Replace('{x}', [string]$act.x)
        if ($act.op -eq 'dnd' -and $act.n -ge 60 -and $act.n % 60 -eq 0) { $act.label = $act.label.Replace("$($act.n)분", "$($act.n / 60)시간") }
        return $act
    }
    return $null
}
function Ast-Pick($list) { $l = @($list); if ($l.Count -eq 0) { return '' }; return [string]($l | Get-Random) }
function Ast-Say([string]$tx, [int]$sec = 6) { Wake-Up; Show-Bubble $tx $sec; Start-Alert 25; return @{ message = $tx; hide = $true; said = $true } }
function Ast-Info($ac) {
    $now = Get-Date; $today = $now.Date
    switch ($ac.id) {
        'time' { $h = $now.Hour; return ('{0} {1}시 {2}분이에요.' -f $(if ($h -lt 12) { '오전' } else { '오후' }), $(if ($h % 12) { $h % 12 } else { 12 }), $now.Minute) }
        'date' { return ('{0}월 {1}일 {2}요일이에요.' -f $now.Month, $now.Day, $WeekKo[[int]$now.DayOfWeek]) }
        { $_ -in @('schedule', 'schedule2') } {
            if (-not (Test-GasReady)) { return '로그인하면 구글 캘린더 일정을 알려 드릴게요. (수첩 > 설정)' }
            $tmr = ($ac.x -eq '내일')
            $day = if ($tmr) { $today.AddDays(1) } else { $today }; $end = $day.AddDays(1)
            $evs = @($S.events | Where-Object { $_ -and $_.start -lt $end -and $_.end -gt $day -and ($tmr -or $_.allDay -or $_.end -gt $now) })
            if ($evs.Count -eq 0) { if ($tmr) { return '내일은 일정이 없어요.' } else { return '오늘은 남은 일정이 없어요.' } }
            $ls = @($evs | Select-Object -First 5 | ForEach-Object { '· ' + $(if ($_.allDay) { '종일' } else { $_.start.ToString('HH:mm') }) + ' ' + $_.title })
            $more = if ($evs.Count -gt 5) { "`n외 $($evs.Count - 5)개" } else { '' }
            return ("{0} 일정 {1}개`n{2}{3}" -f $ac.x, $evs.Count, ($ls -join "`n"), $more)
        }
        'todos' {
            $open = @($Todos | Where-Object { -not $_.done -and (Get-TodoGroup $_) -in @('오늘', '밀린 일') })
            $all = @($Todos | Where-Object { -not $_.done }).Count
            if ($open.Count -eq 0) { if ($all) { return "오늘 할 일은 다 했어요! (나중 할 일 $($all)개)" } else { return '남은 할 일이 없어요. 최고예요!' } }
            $ls = @($open | Select-Object -First 5 | ForEach-Object { '· ' + $_.title })
            $more = if ($open.Count -gt 5) { "`n외 $($open.Count - 5)개" } else { '' }
            return ("오늘 할 일 {0}개`n{1}{2}" -f $open.Count, ($ls -join "`n"), $more)
        }
        'mail' {
            if (-not (Test-GasReady)) { return '로그인하면 새 메일을 알려 드릴게요. (수첩 > 설정)' }
            if (-not $S.unread) { return '안 읽은 메일이 없어요.' }
            $ls = @($S.mails | Select-Object -First 3 | ForEach-Object { '· ' + $_.subject + ' (' + $_.from + ')' })
            return ("안 읽은 메일 {0}통`n{1}" -f $S.unread, ($ls -join "`n"))
        }
        { $_ -in @('weather', 'rain') } {
            $w = Get-WxState
            if (-not $w.on) { return '날씨 보기가 꺼져 있어요. (수첩 > 설정)' }
            if (-not $w.ready) { return '날씨를 아직 못 받아왔어요. 잠시 뒤에 물어봐 주세요.' }
            if ($ac.x -match '내일') { if ($w.tomorrow) { return [string]$w.tomorrow } else { return '내일 날씨를 아직 몰라요.' } }
            $sx = '{0} {1} {2}° (최저 {3}° / 최고 {4}°)' -f $w.city, $w.text, $w.temp, $w.min, $w.max
            if ($null -ne $w.rain) { $sx += "`n비 올 확률 $($w.rain)%"; if ([int]$w.rain -ge 50) { $sx += ' · 우산 챙기세요!' } }
            if ($w.pm10) { $sx += "`n미세먼지 $($w.pm10)"; if ($w.pm25) { $sx += " · 초미세 $($w.pm25)" } }
            return $sx
        }
        'battery' { if ($null -eq $PC.bat) { return '배터리 정보를 아직 몰라요. (데스크톱이면 배터리가 없어요)' }; return ('배터리 {0}% 남았어요{1}.' -f $PC.bat, $(if ($PC.plugged) { ' (충전 중)' } else { '' })) }
    }
    $mx = Ast-More $ac
    if ($mx) { return $mx }
    return [string]$ac.label
}
function Ast-FindTodo([string]$q) {
    $nq = ([regex]::Replace($q.ToLower(), '\s', '')) -replace '(을|를|은|는|이|가|도|좀|그거|거|것|일|할일|하기|했어|다)$', ''
    if (-not $nq) { return $null }
    $best = $null; $bs = 0
    foreach ($t in $Todos) {
        $k = [regex]::Replace(([string]$t.title).ToLower(), '\s', ''); $sc = 0
        if ($k -eq $nq) { $sc = 5000 } elseif ($k.StartsWith($nq)) { $sc = 3000 - $k.Length } elseif ($k.Contains($nq)) { $sc = 2000 - $k.Length } elseif ($k.Length -ge 2 -and $nq.Contains($k)) { $sc = 1500 - ($nq.Length - $k.Length) }
        if ($sc -gt 0 -and -not $t.done) { $sc += 500 }
        if ($sc -gt $bs) { $bs = $sc; $best = $t }
    }
    return $best
}
function Ko-Numbers([string]$s0) {
    $rx = '((\d[\d,]*(\.\d+)?)?\s*(억|만|천|백)|(\d[\d,]*(\.\d+)?))(\s*((\d[\d,]*(\.\d+)?)?\s*(억|만|천|백)|(\d[\d,]*(\.\d+)?)))*'
    return [regex]::Replace($s0, $rx, {
        param($m)
        $seg = $m.Value
        if ($seg -notmatch '[억만천백]') { return $seg }
        $total = 0.0; $small = 0.0
        foreach ($t in [regex]::Matches($seg, '(\d[\d,]*(?:\.\d+)?)?\s*(억|만|천|백)|(\d[\d,]*(?:\.\d+)?)')) {
            $raw = if ($t.Groups[1].Success) { $t.Groups[1].Value } else { $t.Groups[3].Value }
            $hasN = [bool]$raw; $num = if ($hasN) { [double]::Parse($raw.Replace(',', ''), $Inv) } else { 0.0 }
            switch ($t.Groups[2].Value) {
                '억' { $total += ($small + $(if ($hasN) { $num } elseif ($small) { 0 } else { 1 })) * 1e8; $small = 0 }
                '만' { $total += ($small + $(if ($hasN) { $num } elseif ($small) { 0 } else { 1 })) * 1e4; $small = 0 }
                '천' { $small += $(if ($hasN) { $num } else { 1 }) * 1000 }
                '백' { $small += $(if ($hasN) { $num } else { 1 }) * 100 }
                default { $small += $num }
            }
        }
        return ($total + $small).ToString($Inv)
    })
}
function Ko-Calc([string]$text) {
    $s = ' ' + (Ko-Numbers $text) + ' '; $script:KoPer = $false; $unit = $(if ($text -match '원') { '원' } else { '' })
    $s = [regex]::Replace($s, '(\d+(?:\.\d+)?)\s*(명이서|명이|명으로|명|사람)\s*(이\s*)?(나누면|나눠|나누기|엔빵|n빵|빵|씩)?', { param($m) $script:KoPer = $true; ' / ' + $m.Groups[1].Value + ' ' })
    $s = $s -replace '(엔빵|n빵|1\s*/\s*n)', ' '
    $s = $s -replace '(\d+(?:\.\d+)?)\s*(%|퍼센트|프로)\s*(할인|빼면|깎으면|싸게)', ' *(1-$1/100) '
    $s = $s -replace '(\d+(?:\.\d+)?)\s*(%|퍼센트|프로)\s*(인상|올리면|더하면|오르면|추가)', ' *(1+$1/100) '
    $s = $s -replace '의\s*(\d+(?:\.\d+)?)\s*(%|퍼센트|프로)', ' *$1/100 '
    $s = $s -replace '부가세\s*(포함|붙이면|더하면|별도|까지)', ' *1.1 ' -replace '부가세\s*(는|가|만)?\s*(얼마|몇)', ' *0.1 '
    $s = $s -replace '(\d+(?:\.\d+)?)\s*제곱', ' ($1*$1) '
    $s = [regex]::Replace($s, '루트\s*(\d+(?:\.\d+)?)', { param($m) ' ' + [Math]::Sqrt([double]::Parse($m.Groups[1].Value, $Inv)).ToString($Inv) + ' ' })
    $s = $s -replace '(더하기|플러스|더해서|더하면)', ' + ' -replace '(빼기|마이너스|빼면|에서\s*빼)', ' - ' -replace '(곱하기|곱해서|곱하면|x|×)', ' * ' -replace '(나누기|나누면|나눠|나눈|÷)', ' / '
    $s = $s -replace '[^\d\.\+\-\*/\(\)%]', '' -replace '^[\+\*/]+|[\+\-\*/]+$', ''
    if (-not $s -or $s -notmatch '[\+\-\*/%]') { return $null }
    $r = Try-Calc ('=' + $s); if (-not $r) { return $null }
    return @{ label = '= ' + $(if ($script:KoPer) { '1인당 ' } else { '' }) + ($r.label -replace '^=\s*', '') + $unit; value = $r.value }
}
function Ast-Brief([bool]$greet) {
    $now = Get-Date; $today = $now.Date; $tmr = $today.AddDays(1); $ls = @()
    if ($greet) { $ls += (Ast-Pick (Get-Ast).chat.arrive) }
    $ls += ('📅 {0}월 {1}일 {2}요일' -f $now.Month, $now.Day, $WeekKo[[int]$now.DayOfWeek])
    $wl = ''; try { $wl = Get-WeatherLine $false } catch { }; if ($wl) { $ls += ('· ' + $wl) }
    if (Test-GasReady) {
        $evs = @($S.events | Where-Object { $_ -and $_.start -lt $tmr -and $_.end -gt $now })
        $first = @($evs | Where-Object { -not $_.allDay -and $_.start -gt $now }) | Select-Object -First 1
        $ls += ('· 남은 일정 {0}개{1}' -f $evs.Count, $(if ($first) { ' (다음: ' + $first.start.ToString('HH:mm') + ' ' + $first.title + ')' } else { '' }))
        if ($S.unread -gt 0) { $ls += ('· 안 읽은 메일 {0}통' -f $S.unread) }
    }
    $tds = @($Todos | Where-Object { -not $_.done -and (Get-TodoGroup $_) -in @('오늘', '밀린 일') })
    $late = @($Todos | Where-Object { -not $_.done -and (Get-TodoGroup $_) -eq '밀린 일' }).Count
    $ls += ('· 오늘 할 일 {0}개{1}' -f $tds.Count, $(if ($late) { " (밀린 일 $($late)개)" } else { '' }))
    $p1 = $tds | Where-Object { $_.pri } | Select-Object -First 1; if ($p1) { $ls += ('· 먼저: ' + $p1.title) }
    return ($ls -join "`n")
}
function Ast-Wrap {
    $now = Get-Date; $today = $now.Date; $ls = @((Ast-Pick (Get-Ast).chat.bye))
    $doneT = @($Todos | Where-Object { $_.done -and $_.doneAt -and $_.doneAt.Date -eq $today }).Count
    $left = @($Todos | Where-Object { -not $_.done -and $_.due -and $_.due.Date -le $today }).Count
    $ls += ('· 오늘 끝낸 일 {0}개{1}' -f $doneT, $(if ($doneT) { ' 👏' } else { '' }))
    if ($left) { $ls += "· 남은 할 일 $($left)개는 내일 다시 알려 드릴게요" }
    $tm = $today.AddDays(1); $f1 = @($S.events | Where-Object { $_ -and -not $_.allDay -and $_.start -ge $tm -and $_.start -lt $tm.AddDays(1) }) | Select-Object -First 1
    if ($f1) { $ls += ('· 내일 첫 일정 ' + $f1.start.ToString('HH:mm') + ' ' + $f1.title) }
    return ($ls -join "`n")
}
function Ast-SnoozeTo($t, [string]$to) {
    $today = (Get-Date).Date; $d = $null
    $wd = @{ '월' = 1; '화' = 2; '수' = 3; '목' = 4; '금' = 5; '토' = 6; '일' = 0 }
    if ($to -match '^내일') { $d = $today.AddDays(1) } elseif ($to -match '^모레') { $d = $today.AddDays(2) }
    elseif ($to -match '다음|담주') { $d = $today.AddDays(7 - ((([int]$today.DayOfWeek) + 6) % 7)) }
    elseif ($to -match '^주말') { $dd = (6 - [int]$today.DayOfWeek + 7) % 7; if (-not $dd) { $dd = 7 }; $d = $today.AddDays($dd) }
    elseif ($to -match '^이따') { $t.due = (Get-Date).AddHours(2); $t.hasTime = $true }
    elseif ($to -match '^저녁') { $t.due = $today.AddHours(18); $t.hasTime = $true }
    elseif ($to -match '^오후') { $t.due = $today.AddHours(14); $t.hasTime = $true }
    elseif ($to.Length -gt 0 -and $wd.ContainsKey($to.Substring(0, 1))) { $dd = ($wd[$to.Substring(0, 1)] - [int]$today.DayOfWeek + 7) % 7; if (-not $dd) { $dd = 7 }; $d = $today.AddDays($dd) }
    else { $d = $today.AddDays(1) }
    if ($d) { $t.due = $(if ($t.hasTime -and $t.due) { $d.AddHours($t.due.Hour).AddMinutes($t.due.Minute) } else { $d }) }
    $t.notified = $false; Save-Todos
    return (Format-When $t.due $t.hasTime)
}
$Lunar = @{ '설' = @{ 2026 = '2026-02-17'; 2027 = '2027-02-07'; 2028 = '2028-01-27'; 2029 = '2029-02-13' }; '추석' = @{ 2026 = '2026-09-25'; 2027 = '2027-09-15'; 2028 = '2028-10-03'; 2029 = '2029-09-22' } }
function Ast-More($ac) {
    $now = Get-Date; $today = $now.Date
    $mon = $today.AddDays(-((([int]$today.DayOfWeek) + 6) % 7))
    $tl = { param($arr) (@($arr | Select-Object -First 6 | ForEach-Object { '· ' + $_.title + $(if ($_.due) { ' (' + (Format-When $_.due $_.hasTime) + ')' } else { '' }) }) -join "`n") + $(if (@($arr).Count -gt 6) { "`n외 $(@($arr).Count - 6)개" } else { '' }) }
    switch ($ac.id) {
        'weekno' { return ('오늘은 올해 {0}주차예요.' -f [Globalization.CultureInfo]::InvariantCulture.Calendar.GetWeekOfYear($now, [Globalization.CalendarWeekRule]::FirstFourDayWeek, [DayOfWeek]::Monday)) }
        'until_weekend' { $dw = [int]$now.DayOfWeek; if ($dw -eq 0 -or $dw -eq 6) { return '지금 주말이에요! 푹 쉬어요 🌿' }; $dd = 6 - $dw; if ($dd -eq 1) { return '내일이 토요일이에요! 오늘 하루만 힘내요 🎉' }; return "주말까지 $($dd)일 남았어요." }
        { $_ -in @('until_off', 'until_lunch') } {
            $hmS = if ($ac.id -eq 'until_off') { $(if ($Cfg.wrapTime) { [string]$Cfg.wrapTime } else { '18:00' }) } else { $(if ($Cfg.lunchTime) { [string]$Cfg.lunchTime } else { '12:00' }) }
            $what = if ($ac.id -eq 'until_off') { '퇴근' } else { '점심' }
            $pp = $hmS.Split(':'); $tgt = $today.AddHours([int]$pp[0]).AddMinutes([int]$pp[1]); $left = [int][Math]::Floor(($tgt - $now).TotalMinutes)
            if ($left -le 0) { return "벌써 $what 시간이 지났어요! 삐요~" }
            if ($left -lt 60) { return "$what $($left)분 남았어요! 조금만 힘내요" }
            return ('{0} {1}시간 {2}분 남았어요 ({3})' -f $what, [Math]::Floor($left / 60), ($left % 60), $hmS)
        }
        'until_holiday' {
            $y = $now.Year; $x = [string]$ac.x; $nm = $x; $d = $null
            if ($x -match '^(크리스마스|성탄)') { $d = Get-Date -Year $y -Month 12 -Day 25 -Hour 0 -Minute 0 -Second 0; if ($d.Date -lt $today) { $d = $d.AddYears(1) } }
            elseif ($x -in @('새해', '신정')) { $d = Get-Date -Year ($y + 1) -Month 1 -Day 1 }
            elseif ($x -in @('연말', '올해')) { $d = Get-Date -Year $y -Month 12 -Day 31; $nm = '올해 마지막 날' }
            else {
                $key = if ($x -match '^설') { '설' } elseif ($x -eq '추석') { '추석' } else { '' }
                if ($key) { $nm = $(if ($key -eq '설') { '설날' } else { '추석' }); if ($Lunar[$key][$y] -and [datetime]$Lunar[$key][$y] -ge $today) { $d = [datetime]$Lunar[$key][$y] } elseif ($Lunar[$key][$y + 1]) { $d = [datetime]$Lunar[$key][$y + 1] } }
            }
            if (-not $d) { return '그 날짜는 아직 몰라요. 예) 12월 25일까지 며칠' }
            $n = [int]($d.Date - $today).TotalDays
            if ($n -eq 0) { return "오늘이 바로 $($nm)이에요! 🎉" }
            return ('{0}까지 {1}일 남았어요 ({2}년 {3}월 {4}일)' -f $nm, $n, $d.Year, $d.Month, $d.Day)
        }
        'next_event' {
            if (-not (Test-GasReady)) { return '로그인하면 다음 일정을 알려 드릴게요.' }
            $ne = @($S.events | Where-Object { $_ -and -not $_.allDay -and $_.start -gt $now }) | Select-Object -First 1
            if (-not $ne) { return '앞으로 7일 동안 잡힌 일정이 없어요.' }
            $mm = [int][Math]::Round(($ne.start - $now).TotalMinutes)
            return ("다음 일정은 {0} '{1}'이에요.{2}" -f $(if ($mm -lt 60) { "$($mm)분 뒤" } else { Format-When $ne.start $true }), $ne.title, $(if ($ne.location) { " (📍$($ne.location))" } else { '' }))
        }
        'week_sched' {
            if (-not (Test-GasReady)) { return '로그인하면 일정을 알려 드릴게요.' }
            $m0 = $mon; if ($ac.x -match '다음|담주') { $m0 = $mon.AddDays(7) }
            $st = if ($m0 -lt $today) { $today } else { $m0 }
            $l = @($S.events | Where-Object { $_ -and $_.start -ge $st -and $_.start -lt $m0.AddDays(7) })
            if ($l.Count -eq 0) { return "$($ac.x)엔 잡힌 일정이 없어요." }
            return ("{0} 일정 {1}개`n" -f $ac.x, $l.Count) + (@($l | Select-Object -First 8 | ForEach-Object { '· ' + (Format-When $_.start (-not $_.allDay)) + ' ' + $_.title }) -join "`n")
        }
        'free' {
            if (-not (Test-GasReady)) { return '로그인하면 빈 시간을 찾아 드릴게요.' }
            $day = if ($ac.x -eq '내일') { $today.AddDays(1) } else { $today }
            $cur = $day.AddHours(9); $endD = $day.AddHours(18); $gaps = @()
            if ($day -eq $today -and $now -gt $cur) { $cur = $today.AddMinutes([Math]::Ceiling(($now - $today).TotalMinutes / 30) * 30) }
            foreach ($e in @($S.events | Where-Object { $_ -and -not $_.allDay -and $_.start.Date -eq $day } | Sort-Object start)) {
                if (($e.start - $cur).TotalMinutes -ge 30) { $gaps += ($cur.ToString('HH:mm') + '~' + $e.start.ToString('HH:mm')) }
                if ($e.end -gt $cur) { $cur = $e.end }
            }
            if (($endD - $cur).TotalMinutes -ge 30) { $gaps += ($cur.ToString('HH:mm') + '~' + $endD.ToString('HH:mm')) }
            $dn = if ($ac.x) { $ac.x } else { '오늘' }
            if ($gaps.Count -eq 0) { return "$($dn)은 9~18시 사이에 빈 시간이 없어요 😵" }
            return ("$dn 빈 시간이에요 (30분 이상)`n" + (@($gaps | ForEach-Object { '· ' + $_ }) -join "`n"))
        }
        'todos_tom' { $l = @($Todos | Where-Object { -not $_.done -and $_.due -and $_.due.Date -eq $today.AddDays(1) }); if ($l.Count) { return ("내일 할 일 $($l.Count)개`n" + (& $tl $l)) }; return '내일 할 일은 아직 없어요.' }
        'todos_week' { $m0 = $mon; if ($ac.x -match '다음|담주') { $m0 = $mon.AddDays(7) }; $l = @($Todos | Where-Object { -not $_.done -and $_.due -and $_.due -ge $m0 -and $_.due -lt $m0.AddDays(7) }); if ($l.Count) { return ("$($ac.x) 할 일 $($l.Count)개`n" + (& $tl $l)) }; return "$($ac.x) 할 일은 없어요." }
        'todos_late' { $l = @($Todos | Where-Object { -not $_.done -and (Get-TodoGroup $_) -eq '밀린 일' }); if ($l.Count) { return ("밀린 일 $($l.Count)개예요. 하나씩 해치워요!`n" + (& $tl $l)) }; return '밀린 일이 없어요! 완벽해요 👍' }
        'todos_pri' { $l = @($Todos | Where-Object { -not $_.done -and $_.pri }); if ($l.Count) { return ("중요한 일 $($l.Count)개 ⭐`n" + (& $tl $l)) }; return '중요 표시한 할 일이 없어요.' }
        'done_today' { $l = @($Todos | Where-Object { $_.done -and $_.doneAt -and $_.doneAt.Date -eq $today }); if ($l.Count) { return ("오늘 $($l.Count)개 끝냈어요! 👏`n" + (& $tl $l)) }; return '오늘 끝낸 일은 아직 없어요. 하나 끝내 볼까요?' }
        'stats' {
            $from = if ($ac.x -match '주') { $mon } elseif ($ac.x -match '달') { $today.AddDays(1 - $today.Day) } else { $today }
            $n2 = @($Journal | Where-Object { $_.type -eq 'done' -and $_.at -ge $from }).Count
            return ("{0} 끝낸 할 일은 {1}개예요.{2}" -f $ac.x, $n2, $(if ($n2 -ge 5) { ' 대단해요! 🏆' } else { '' }))
        }
        'memo_recent' { if ($Memos.Count -eq 0) { return '메모가 없어요.' }; return ("최근 메모예요.`n" + (@($Memos | Select-Object -First 5 | ForEach-Object { $t0 = ([string]$_.text).Split("`n")[0]; '· ' + $t0.Substring(0, [Math]::Min(40, $t0.Length)) }) -join "`n")) }
        'memo_find' {
            $q = [regex]::Replace(([string]$ac.a).ToLower(), '\s', ''); $hits = @()
            foreach ($m in $Memos) { if ([regex]::Replace(([string]$m.text).ToLower(), '\s', '').Contains($q)) { $t0 = ([string]$m.text).Split("`n")[0]; $hits += $t0.Substring(0, [Math]::Min(40, $t0.Length)) } }
            foreach ($n in $Notes) { if ([regex]::Replace(([string]$n.text).ToLower(), '\s', '').Contains($q)) { $hits += ('[메모장] ' + (Get-NoteTitle $n)) } }
            if ([regex]::Replace(([string]$script:PadText).ToLower(), '\s', '').Contains($q)) { $hits += '[바탕화면 메모장]' }
            if ($hits.Count -eq 0) { return "'$($ac.a)' 들어간 메모가 없어요." }
            return ("'$($ac.a)' 메모 $($hits.Count)개`n" + (@($hits | Select-Object -First 6 | ForEach-Object { '· ' + $_ }) -join "`n"))
        }
        'outfit' {
            $w = Get-WxState
            if (-not $w.on -or -not $w.ready) { return '날씨를 아직 몰라요. 잠시 뒤에 물어봐 주세요.' }
            $tp = [int]$w.temp
            $tip = if ($tp -le -5) { '롱패딩에 목도리·장갑까지! 정말 추워요 🧣' } elseif ($tp -le 4) { '패딩이나 두꺼운 코트가 좋아요 🧥' } elseif ($tp -le 9) { '코트나 가죽 재킷에 니트 어때요?' } elseif ($tp -le 16) { '가벼운 재킷이나 가디건이면 딱이에요.' } elseif ($tp -le 22) { '긴팔 셔츠나 얇은 니트 정도면 좋아요.' } elseif ($tp -le 27) { '반팔에 얇은 겉옷 하나 챙겨요.' } else { '반팔·반바지! 더위 조심하세요 ☀️' }
            return ("지금 $tp°예요. $tip" + $(if ($null -ne $w.rain -and [int]$w.rain -ge 50) { "`n비 올 확률 $($w.rain)% · 우산 챙기세요! ☂️" } else { '' }))
        }
    }
    return $null
}
function Run-Intent($ac, [bool]$fromNotebook = $false, [bool]$inner = $false) {
    $ax = Get-Ast
    $enc = { param($v) [Uri]::EscapeDataString([string]$v) }
    if (-not $inner -and $ac.op -in @('todo', 'memo', 'remind', 'tododone', 'tododel', 'todopri', 'todosnooze', 'todoclean', 'memodel', 'noteadd', 'clipmemo', 'multi')) { Ast-Snap ([string]$ac.label) }
    if ($ac.op -in @('chat', 'lotto', 'rand', 'genpw', 'info') -and $ac.id -ne 'pick') { $AstCtx.last = $ac }
    if ($ac.op -in @('tododone', 'tododel', 'todopri', 'todosnooze')) { $ft = Ast-FindTodo $ac.a; if ($ft) { $AstCtx.lastTodo = [string]$ft.title; $AstCtx.lastAt = Get-Date } }
    if ($ac.op -in @('todo', 'remind')) { $AstCtx.lastTodo = [string](Parse-Todo $ac.a).title; $AstCtx.lastAt = Get-Date }
    switch ($ac.op) {
        'undo' { return (Ast-Undo) }
        'again' { if (-not $AstCtx.last) { return (Ast-Say '무엇을 한 번 더 할까요? 예) 아재개그 해줘' 5) }; return (Run-Intent $AstCtx.last $fromNotebook $true) }
        'suggest' { return (Run-Intent $ac.inner $fromNotebook) }
        'remind' { return @{ message = (Add-Todo ($ac.a + ' 알려줘')); hide = (-not $fromNotebook) } }
        'punch' {
            if (-not (Test-GasReady)) { return (Ast-Say '로그인하면 직원 출근부에 출퇴근을 기록할 수 있어요. (수첩 > 설정)' 5) }
            $su = [string]$ax.staffUrl; if (-not $su) { return (Ast-Say '직원 출근부 주소가 없어요.' 4) }
            $pq = if ($ac.id -eq 'shift_today') { 'omoki=today' } else { 'omoki=punch&state=' + [Uri]::EscapeDataString($(if ($ac.id -eq 'punch_in') { '출근' } else { '퇴근' })) + $(if ($ac.id -eq 'punch_force') { '&force=1' } else { '' }) + '&dev=' + [Uri]::EscapeDataString('오목이 PC') }
            [void](Send-GasUrl 'punch' ($su + $(if ($su.Contains('?')) { '&' } else { '?' }) + $pq) @{ id = [string]$ac.id })
            return (Ast-Say $(if ($ac.id -eq 'shift_today') { '출근부를 보고 올게요…' } else { '출근부에 적는 중…' }) 4)
        }
        'multi' {
            $outs = @(); $failN = 0
            foreach ($x in $ac.list) { $r = $null; try { $r = Run-Intent $x $fromNotebook $true } catch { $r = @{ message = '실행하지 못했어요'; fail = $true } }; if ($r.fail) { $failN++ }; if ($r.message) { $outs += ('· ' + [string]$r.message) } }
            return (Ast-Say ($(if ($failN) { "일부는 못 했어요.`n" } else { "$($ac.list.Count)가지 처리했어요!`n" }) + ($outs -join "`n")) 8)
        }
        'chat' {
            $ch = $ax.chat
            $id = $ac.id
            $msg = ''
            if ($id -eq 'hello') { $msg = $(if ($ac.x -match '아침|굿모닝') { Ast-Pick $ch.morning } else { Ast-Pick $ch.hello }) }
            elseif ($id -eq 'lunch') { $msg = "오늘은 $(Ast-Pick $ch.lunch) 어때요? 삐요!" }
            elseif ($id -eq 'coin') { $msg = $(if ((Get-Random -Maximum 2) -eq 0) { '앞면이에요! 🪙' } else { '뒷면이에요! 🪙' }) }
            elseif ($id -eq 'dice') { $msg = "데구르르… $(Get-Random -Minimum 1 -Maximum 7)! 🎲" }
            elseif ($id -eq 'drink') { $msg = "$(Ast-Pick $ch.drink) 어때요? ☕" }
            elseif ($id -eq 'snack') { $msg = "$(Ast-Pick $ch.snack) 하나 어때요? 🍪" }
            elseif ($id -eq 'rps') { $msg = "저는 $(Ast-Pick @('가위 ✌️', '바위 ✊', '보 🖐️')) 냈어요! 이겼어요?" }
            elseif ($id -eq 'pick') {
                $opts = @([regex]::Split($ac.a, '\s*(?:,|，|/|이랑|랑|하고|아니면|또는|or|vs)\s*') | Where-Object { $_ })
                $msg = $(if ($opts.Count -gt 1) { "음… `"$(Ast-Pick $opts)`"(으)로 해요!" } else { '골라 줄 것들을 쉼표로 적어 주세요. 예) 짜장, 짬뽕 중에 골라줘' })
            }
            else { $pp = $ch.PSObject.Properties[$id]; $msg = $(if ($pp) { Ast-Pick $pp.Value } else { '삐요!' }) }
            if ($id -in @('love', 'praise')) { try { Spawn-Hearts } catch { } }
            Play-Chirp 'happy'
            return (Ast-Say $msg 6)
        }
        'help' { $hlist = @($ax.help | Select-Object -First 6 | ForEach-Object { '· ' + $_[0] }); return (Ast-Say ("이렇게 말해 보세요!`n" + ($hlist -join "`n")) 12) }
        'info' { return (Ast-Say (Ast-Info $ac) 10) }
        'focus' { Start-Focus $ac.n; return @{ message = ''; hide = $true } }
        'focusoff' { Stop-Focus; return @{ message = '집중 타이머를 껐어요'; hide = $true } }
        'timer' { return @{ message = (Add-Todo ("{0}분 뒤 타이머 끝 알려줘" -f $ac.n)); hide = $true } }
        'dnd' { return @{ message = (Set-Dnd 'min' $ac.n); hide = $true } }
        'dndoff' { return @{ message = (Set-Dnd 'off' 0); hide = $true } }
        'capture' { Start-Capture; return @{ message = ''; hide = $true } }
        'lock' { Start-Process -FilePath 'rundll32.exe' -ArgumentList 'user32.dll,LockWorkStation'; return @{ message = ''; hide = $true } }
        'vol' {
            switch ($ac.id) {
                'volup' { [OmokiVol]::Press(0xAF, 5); return @{ message = '소리를 키웠어요'; hide = $true } }
                'voldown' { [OmokiVol]::Press(0xAE, 5); return @{ message = '소리를 줄였어요'; hide = $true } }
                default { [OmokiVol]::Press(0xAD, 1); return @{ message = '음소거를 바꿨어요'; hide = $true } }
            }
        }
        'home' { Go-Home; return @{ message = ''; hide = $true } }
        'widget' { if ($ac.x -match '꺼|숨겨|닫아|치워') { Hide-Widget } else { Show-Widget }; return @{ message = ''; hide = $true } }
        'wake' { return (Ast-Say '부르셨어요? 삐요!' 3) }
        'tab' {
            $tb = switch ($ac.id) { 'tab_todo' { 'todo' } 'tab_memo' { 'memo' } 'tab_event' { 'event' } 'tab_log' { 'log' } 'tab_clip' { 'tool' } 'tab_set' { 'set' } default { 'today' } }
            Open-Notebook $tb; return @{ message = ''; hide = $true }
        }
        'clipmemo' {
            if ($Clip.items.Count -eq 0) { return @{ message = '복사한 글이 없어요'; fail = $true } }
            return @{ message = (Add-Memo ([string]$Clip.items[0].text)); hide = $true }
        }
        'memo' { return @{ message = (Add-Memo $ac.a); hide = (-not $fromNotebook) } }
        'todo' { return @{ message = (Add-Todo $ac.a); hide = (-not $fromNotebook) } }
        'event' {
            $pw = Parse-When $ac.a
            if ($pw.due -and $pw.hasTime) { return @{ message = (Add-CalendarEvent $pw.title $pw.due 60 $false ''); hide = (-not $fromNotebook) } }
            $fx = @{ title = $(if ($pw.title) { $pw.title } else { $ac.a }) }
            if ($pw.due) { $fx.date = $pw.due.ToString('yyyy-MM-dd', $Inv) }
            $UI.prefill = $fx; Open-Notebook 'event'
            return @{ message = '시작 시각을 골라 주세요'; hide = $true }
        }
        'compose' { Start-Process 'https://mail.google.com/mail/?view=cm&fs=1'; return @{ message = '새 메일 창을 열어요'; hide = $true } }
        'translate' {
            $tk = switch ($ac.x) { '영어' { 'en' } '일본어' { 'ja' } '일어' { 'ja' } '중국어' { 'zh-CN' } '중국말' { 'zh-CN' } '한국어' { 'ko' } '한글' { 'ko' } default { $(if ($ac.a -match '[가-힣]') { 'en' } else { 'ko' }) } }
            Start-Process ('https://papago.naver.com/?sk=auto&tk=' + $tk + '&st=' + (& $enc $ac.a)); return @{ message = '파파고에서 번역해요'; hide = $true }
        }
        'map' { Start-Process ('https://map.naver.com/p/search/' + (& $enc $ac.a)); return @{ message = '지도에서 찾는 중...'; hide = $true } }
        'search' {
            $qq = & $enc $ac.a
            $url = if ($ac.id -eq 'dict') { 'https://search.naver.com/search.naver?query=' + (& $enc ($ac.a + ' 뜻')) }
                   elseif ($ac.x -match '유튜브|유튭|유투브') { 'https://www.youtube.com/results?search_query=' + $qq }
                   elseif ($ac.x -eq '구글') { 'https://www.google.com/search?q=' + $qq }
                   elseif ($ac.x -eq '다음') { 'https://search.daum.net/search?q=' + $qq }
                   else { 'https://search.naver.com/search.naver?query=' + $qq }
            Start-Process $url; return @{ message = '찾아볼게요!'; hide = $true }
        }
        'close' {
            $cnt = 0
            foreach ($pn in @($ac.res.proc)) { foreach ($pr in @(Get-Process -Name $pn -ErrorAction SilentlyContinue)) { try { if ($pr.CloseMainWindow()) { $cnt++ } } catch { } } }
            if ($cnt -gt 0) { return @{ message = "$($ac.res.name) 을(를) 닫았어요"; hide = $true } }
            return @{ message = "$($ac.res.name) 이(가) 켜져 있지 않아요"; fail = $true }
        }
        'brief' { return (Ast-Say (Ast-Brief ($ac.id -ne 'brief')) 20) }
        'wrapup' { Play-Chirp 'happy'; return (Ast-Say (Ast-Wrap) 15) }
        'lotto' { $pk = @(1..45 | Get-Random -Count 6 | Sort-Object); return (Ast-Say ("이번 주 오목이 추천 번호! 🍀`n" + ($pk -join '  ') + "`n(재미로만 봐 주세요)") 10) }
        'rand' { $x2 = 0; [void][int]::TryParse($ac.x, [ref]$x2); if (-not $x2) { $x2 = $ac.n }; $lo = [Math]::Min($ac.n, $x2); $hi = [Math]::Max($ac.n, $x2); return (Ast-Say ("{0}~{1} 중에… {2}! 🎲" -f $lo, $hi, (Get-Random -Minimum $lo -Maximum ($hi + 1))) 6) }
        'genpw' {
            $cs = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789!@#$%^&*'; $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create(); $bb = New-Object byte[] 16; $rng.GetBytes($bb)
            $pw = -join ($bb | ForEach-Object { $cs[$_ % $cs.Length] }); [void](Set-Clip $pw)
            return (Ast-Say ("비밀번호를 만들어서 복사해 뒀어요. (저장은 안 해요)`n" + $pw) 10)
        }
        'flash' { return (Ast-Say '손전등은 휴대폰 오목이에서 켤 수 있어요!' 4) }
        'alarm' {
            $src = $ac.a
            if ($src -notmatch '(오전|오후|아침|저녁|밤|낮|새벽)') { $src = [regex]::Replace($src, '(\d{1,2})\s*시', { param($m) $h = [int]$m.Groups[1].Value; $(if ($h -ge 4 -and $h -le 9) { '오전 ' } else { '' }) + $m.Value }, 'None') }
            $pw2 = Parse-When $src
            if (-not $pw2.hasTime) { return (Ast-Say '몇 시에 알려 드릴까요? 예) 내일 7시 알람' 5) }
            $src = [regex]::Replace($src, '(알람|모닝콜)\s*(좀\s*)?(맞춰|설정|해|켜|걸어|등록|맞춰\s*놔)?\s*(줘|주세요)?\s*$', '')
            return @{ message = (Add-Todo ($src + ' 알려줘')); hide = $true }
        }
        'memodel' {
            if ($Memos.Count -eq 0) { return (Ast-Say '지울 메모가 없어요.' 4) }
            $lm = $Memos[0]; [void]$Memos.Remove($lm); Save-Memos
            return (Ast-Say ("마지막 메모를 지웠어요.`n· " + ([string]$lm.text).Substring(0, [Math]::Min(30, ([string]$lm.text).Length))) 5)
        }
        'noteadd' {
            $ln = $ac.a.Trim(); if ($ln -notmatch '^[-·•]') { $ln = '- ' + $ln }
            $old = [string]$script:PadText
            Save-Pad $(if ($old.Trim()) { $old.TrimEnd() + "`n" + $ln } else { $ln })
            Show-Widget
            return (Ast-Say '바탕화면 메모장에 적었어요! 휴대폰에서도 보여요.' 5)
        }
        'notenew' { $nid = New-Note; if ($ac.a) { Save-NoteText $nid $ac.a }; return @{ message = '새 메모장을 열었어요'; hide = $true } }
        'noteshow' { Show-Widget; foreach ($n in @($Notes)) { [void](Show-Note $n.id) }; return @{ message = $(if ($Notes.Count) { "메모장 $($Notes.Count)개를 띄웠어요" } else { '바탕화면 메모를 띄웠어요' }); hide = $true } }
        'todoclean' {
            $dn = @($Todos | Where-Object { $_.done }); foreach ($t in $dn) { [void]$Todos.Remove($t) }; Save-Todos
            return (Ast-Say $(if ($dn.Count) { "완료한 할 일 $($dn.Count)개를 정리했어요 ✨" } else { '정리할 완료 항목이 없어요.' }) 5)
        }
        'tododone' {
            $td = Ast-FindTodo $ac.a
            if (-not $td) { return (Ast-Say "'$($ac.a)' 할 일을 못 찾았어요." 4) }
            if ($td.done) { return (Ast-Say "'$($td.title)'은(는) 이미 끝낸 일이에요!" 4) }
            $nx = Complete-Todo $td; Save-Todos; try { Spawn-Hearts } catch { }; Play-Chirp 'done'
            $lf = @($Todos | Where-Object { -not $_.done -and $_.due -and $_.due.Date -le (Get-Date).Date }).Count
            return (Ast-Say ("'$($td.title)' 완료! 👏" + $(if ($nx) { " 다음은 $nx" } else { '' }) + $(if ($lf) { " 오늘 $($lf)개 남았어요." } else { ' 오늘 할 일 다 끝냈어요!' })) 6)
        }
        'tododel' { $tx = Ast-FindTodo $ac.a; if (-not $tx) { return (Ast-Say "'$($ac.a)' 할 일을 못 찾았어요." 4) }; [void]$Todos.Remove($tx); Save-Todos; return (Ast-Say "'$($tx.title)'을(를) 지웠어요." 4) }
        'todopri' { $tp = Ast-FindTodo $ac.a; if (-not $tp) { return (Ast-Say "'$($ac.a)' 할 일을 못 찾았어요." 4) }; $tp.pri = $true; Save-Todos; return (Ast-Say "'$($tp.title)'에 중요 표시했어요 ⭐" 4) }
        'todosnooze' { $ts = Ast-FindTodo $ac.a; if (-not $ts) { return (Ast-Say "'$($ac.a)' 할 일을 못 찾았어요." 4) }; $wn = Ast-SnoozeTo $ts $ac.x; return (Ast-Say "'$($ts.title)' → $wn(으)로 미뤘어요." 5) }
        'calc' { $kc = Ko-Calc $ac.a; if (-not $kc) { return (Ast-Say '계산을 못 했어요. 예) 48000원 3명이서 나누면' 5) }; [void](Set-Clip $kc.value); return (Ast-Say ($kc.label + "`n(결과를 복사해 뒀어요)") 8) }
        'share' {
            [void](Set-Clip $ac.a)
            $tn = switch ($ac.x) { '메일' { '지메일' } '문자' { '메시지' } '메시지' { '메시지' } default { $ac.x } }
            $sr = Ast-Resolve $tn
            if ($sr -and -not $sr.missing) { try { if ($sr.url) { Start-Process $sr.url } elseif ($sr.target) { Open-Target $sr.target } } catch { } }
            return (Ast-Say "글을 복사해 뒀어요. $($ac.x)에 붙여넣기(Ctrl+V) 해 주세요!" 5)
        }
        'copy' { [void](Set-Clip $ac.a); return @{ message = '복사했어요 📋'; hide = $true } }
        'sendto' {
            $stx = if ($ac.a.Trim() -match '^(방금|지금|아까)?\s*(복사한|복사해\s*둔)\s*(거|것|글|내용|주소|링크)?$') { $(if ($Clip.items.Count) { [string]$Clip.items[0].text } else { '' }) } else { $ac.a }
            if (-not $stx) { return (Ast-Say '복사한 글이 없어요.' 4) }
            if (-not (Test-GasReady)) { return (Ast-Say '로그인해야 다른 기기로 보낼 수 있어요. (수첩 > 설정)' 5) }
            [void](Send-DsClip $stx); Play-Chirp 'done'
            return (Ast-Say '보냈어요! 휴대폰·다른 PC 오목이가 받으면 바로 복사돼요.' 5)
        }
        'chars' { $cc = $ac.a.Trim(); return (Ast-Say ("{0}자예요 (공백 빼면 {1}자)." -f $cc.Length, ($cc -replace '\s', '').Length) 5) }
        'open' {
            $rr = if ($ac.res) { $ac.res } else { Ast-Resolve $ac.a }
            if (-not $rr) { return @{ message = "'$($ac.a)' 을(를) 못 찾았어요"; fail = $true } }
            if ($rr.missing) { return @{ message = "$($rr.name) 이(가) 이 PC에 없어요. 설치돼 있는지 확인해 주세요."; fail = $true } }
            try {
                if ($rr.url) { Start-Process $rr.url }
                elseif ($rr.folder) { Start-Process 'explorer.exe' ('"' + (Ast-FolderPath $rr.folder) + '"') }
                elseif ($rr.uri) { Start-Process $rr.uri }
                else { Open-Target $rr.target }
                return @{ message = "$($rr.name) 여는 중..."; hide = $true }
            } catch { Write-Log "열기 실패 $($rr.name): $_"; return @{ message = "$($rr.name) 을(를) 열지 못했어요"; fail = $true } }
        }
    }
    return @{ message = '할 수 없는 동작이에요'; fail = $true }
}

function Get-QuickAction([string]$text) {
    $t = $text.Trim()
    if (-not $t) { return $null }
    $c = Try-Calc $t; if ($c) { return $c }
    $c = Try-DateCalc $t; if ($c) { return $c }
    $c = Try-Convert $t; if ($c) { return $c }
    if (-not $t.StartsWith('/')) { $ia = $null; try { $ia = Ast-Understand $t } catch { Write-Log "말로 시키기 해석 오류: $_" }; if ($ia) { return $ia } }
    else { $si = $null; try { $si = Get-Intent $t } catch { }; if ($si -and $si.op -eq 'punch') { return $si } }
    $name = $null; $slash = $false
    if ($t.StartsWith('/')) { $name = $t.Substring(1).Trim(); $slash = $true }
    else {
        $m = [regex]::Match($t, '^(열기|실행)\s+(.+)$')
        if ($m.Success) { $name = $m.Groups[2].Value.Trim() }
        else { $m = [regex]::Match($t, '^(.+?)\s*(열어\s*줘?|열어\s*주세요|열기|실행해?\s*줘?|켜\s*줘)$'); if ($m.Success) { $name = $m.Groups[1].Value.Trim() } }
    }
    if ($null -eq $name) { return $null }
    if (-not $name) { return @{ type = 'none'; label = '바로가기·상용구 이름이나 명령을 적어 주세요' } }
    $arg = 0; $nm = $name
    $am = [regex]::Match($name, '^(.+?)\s*(\d+)\s*(분)?$')
    if ($am.Success) { $nm = $am.Groups[1].Value; $arg = [int]$am.Groups[2].Value }
    if ($slash) { foreach ($cmd in $Commands) { foreach ($k in $cmd.keys) { if ((Norm $k) -eq (Norm $nm)) { return (New-CmdAction $cmd.id $arg) } } } }
    if ($slash) { $sn = Find-Item $Snips $name; if ($sn) { return @{ type = 'snip'; label = "상용구 · $($sn.name)"; item = $sn } } }
    $ln = Find-Item $Links $name
    if ($ln) { return @{ type = 'open'; label = "열기 · $($ln.name)"; target = $ln.target; name = $ln.name } }
    $an = $null; $nk = Norm $name; if ($AppAlias.ContainsKey($nk)) { $an = $AppAlias[$nk] }
    $ap = Find-Item (Get-AppIndex) $(if ($an) { $an } else { $name })
    if ($ap) { return @{ type = 'open'; label = "열기 · $($ap.name)"; target = $ap.target; name = $ap.name } }
    if ($slash) {
        foreach ($cmd in $Commands) { foreach ($k in $cmd.keys) { if ((Norm $k).StartsWith((Norm $nm))) { return (New-CmdAction $cmd.id $arg) } } }
        return @{ type = 'none'; label = "'$name' 을(를) 못 찾았어요" }
    }
    return $null
}
function Get-ActionHint($a) {
    switch ($a.type) {
        'calc' { return 'Enter: 결과 복사 · Esc 닫기' }
        'conv' { return 'Enter: 결과 복사 · Esc 닫기' }
        'date' { return 'Enter: 날짜 복사 · Esc 닫기' }
        'open' { return 'Enter: 열기 · Esc 닫기' }
        'snip' { if ($Cfg.snipPaste) { return 'Enter: 하던 창에 바로 붙여넣기' } else { return 'Enter: 복사' } }
        'cmd' { return 'Enter: 실행 · Esc 닫기' }
        'intent' { if ($a.op -in @('chat', 'info', 'help')) { return 'Enter: 물어보기 · Esc 닫기' } else { return 'Enter: 실행 · Esc 닫기' } }
    }
    return 'Esc 닫기'
}
function Run-QuickAction($a, [bool]$fromNotebook = $false) {
    if ($a.type -eq 'intent') {
        try { return (Run-Intent $a $fromNotebook) } catch { Write-Log "말로 시키기 오류: $_ $($_.InvocationInfo.PositionMessage)"; return @{ message = '실행하지 못했어요'; fail = $true } }
    }
    switch ($a.type) {
        'none' { return @{ message = $a.label; fail = $true } }
        { $_ -in @('calc', 'conv', 'date') } {
            if (Set-Clip $a.value) { return @{ message = "$($a.label) · 복사했어요" } }
            return @{ message = $a.label }
        }
        'open' {
            try { Open-Target $a.target; return @{ message = "$($a.name) 여는 중..."; hide = $true } }
            catch { Write-Log "열기 실패 $($a.target): $_"; return @{ message = "$($a.name) 을(를) 열지 못했어요"; fail = $true } }
        }
        'snip' {
            $txt = Expand-Snip $a.item.text
            if (-not (Set-Clip $txt)) { return @{ message = '클립보드를 쓸 수 없어요'; fail = $true } }
            if (-not $fromNotebook -and $Cfg.snipPaste -and $Q.prevFg -ne [IntPtr]::Zero) {
                $Q.pasteHwnd = $Q.prevFg; $Q.pasteAt = (Get-Date).AddMilliseconds(150); $Q.pasteStage = 1
                return @{ message = ''; hide = $true }
            }
            return @{ message = "상용구 '$($a.item.name)' 복사했어요 (Ctrl+V)"; hide = (-not $fromNotebook) }
        }
        'cmd' {
            switch ($a.id) {
                'focus' { Start-Focus $a.arg; return @{ message = ''; hide = $true } }
                'focusoff' { Stop-Focus; return @{ message = '집중 타이머를 껐어요'; hide = $true } }
                'capture' { Start-Capture; return @{ message = ''; hide = $true } }
                'dnd' { $mn = if ($a.arg -gt 0) { $a.arg } else { 60 }; return @{ message = (Set-Dnd 'min' $mn); hide = $true } }
                'dndoff' { return @{ message = (Set-Dnd 'off' 0); hide = $true } }
                'clip' { Open-Notebook 'tool'; return @{ message = ''; hide = $true } }
                'tool' { Open-Notebook 'tool'; return @{ message = ''; hide = $true } }
                'log' { Open-Notebook 'log'; return @{ message = ''; hide = $true } }
                'weather' { Open-Notebook 'today'; return @{ message = ''; hide = $true } }
                'nb' { Open-Notebook 'today'; return @{ message = ''; hide = $true } }
                'set' { Open-Notebook 'set'; return @{ message = ''; hide = $true } }
                'home' { Go-Home; return @{ message = ''; hide = $true } }
            }
        }
    }
    return @{ message = '할 수 없는 동작이에요'; fail = $true }
}

# ---- 백그라운드 받아오기 (날씨·환율) ----
$BG = @{}
function Start-Fetch([string]$keyx, [string]$url) {
    $b = $BG[$keyx]
    if ($b -and -not $b.done) { if (-not $b.h.IsCompleted) { return } }
    $ps = [PowerShell]::Create()
    [void]$ps.AddScript({
        param($u)
        [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12
        $wc = New-Object System.Net.WebClient
        $wc.Encoding = [System.Text.Encoding]::UTF8
        $wc.Headers.Add('User-Agent', 'Omoki/3')
        $wc.DownloadString($u)
    }).AddArgument($url)
    $BG[$keyx] = @{ ps = $ps; h = $ps.BeginInvoke(); done = $false }
}
function Poll-Fetch([string]$keyx) {
    $b = $BG[$keyx]
    if (-not $b -or $b.done -or -not $b.h.IsCompleted) { return $null }
    $b.done = $true
    try {
        $out = $b.ps.EndInvoke($b.h)
        if ($out.Count -eq 0 -or -not [string]$out[0]) {
            $err = if ($b.ps.Streams.Error.Count -gt 0) { [string]$b.ps.Streams.Error[0] } else { '응답이 없어요' }
            return @{ ok = $false; error = $err }
        }
        return @{ ok = $true; text = [string]$out[0] }
    } catch { return @{ ok = $false; error = "$_" } }
    finally { try { $b.ps.Dispose() } catch { } }
}

# ---- 방해 금지 ----
function Test-Quiet { return [bool](Get-QuietReason) }

# --- 효과음 (짹짹). sounds\chirp_<이름>.wav, 방해 금지·회의 중엔 쉼 ---
$SoundDir = Join-Path $PSScriptRoot 'sounds'
$Snd = @{ players = @{}; at = @{} }
function Play-Chirp([string]$name) {
    if (-not $Cfg.sound) { return }
    if (Test-Quiet) { return }
    $now = Get-Date
    if ($Snd.at.ContainsKey($name) -and ($now - $Snd.at[$name]).TotalSeconds -lt 2) { return }
    $Snd.at[$name] = $now
    try {
        $pl = $Snd.players[$name]
        if (-not $pl) {
            $wav = Join-Path $SoundDir ('chirp_' + $name + '.wav')
            if (-not (Test-Path $wav)) { [System.Media.SystemSounds]::Asterisk.Play(); return }
            $pl = New-Object System.Media.SoundPlayer $wav
            $pl.Load(); $Snd.players[$name] = $pl
        }
        $pl.Play()
    } catch { }
}
function Get-QuietReason {
    $now = Get-Date
    if ($F.on -and $F.mode -eq 'focus') { return '집중 중' }
    if ($Cfg.dndUntil) { try { $u = Parse-Iso $Cfg.dndUntil; if ($u -gt $now) { return ('{0}까지 조용히' -f (Format-When $u $true)) } } catch { } }
    if ($Cfg.dndFrom -and $Cfg.dndTo) {
        $a = Parse-Hm $Cfg.dndFrom 22; $b = Parse-Hm $Cfg.dndTo 8; $tod = $now.TimeOfDay
        $in = if ($a -le $b) { $tod -ge $a -and $tod -lt $b } else { $tod -ge $a -or $tod -lt $b }
        if ($in) { return ('{0}~{1} 방해 금지 시간' -f $Cfg.dndFrom, $Cfg.dndTo) }
    }
    if ($Cfg.dndMeeting) {
        $ev = @($S.events | Where-Object { -not $_.allDay -and $_.start -le $now -and $_.end -gt $now }) | Select-Object -First 1
        if ($ev) { return ('회의 중 · ' + $ev.title) }
    }
    return $null
}
function Set-Dnd([string]$op, [int]$min) {
    $now = Get-Date
    switch ($op) {
        'off' { $Cfg.dndUntil = ''; Save-Settings; return '방해 금지를 껐어요' }
        'morning' { $u = $now.Date.AddDays(1).AddHours(8.5); $Cfg.dndUntil = $u.ToString('o'); Save-Settings; return '내일 아침 8시 30분까지 조용히 있을게요' }
        default { $mn = [Math]::Max(5, [Math]::Min(600, $min)); $Cfg.dndUntil = $now.AddMinutes($mn).ToString('o'); Save-Settings; return ('{0}분 동안 조용히 있을게요' -f $mn) }
    }
}

# ================= 스프라이트 =================
$SpriteDir = Join-Path $PSScriptRoot 'sprites'
$FrameNames = @('blink1','blink2','blink3','blink4','flap1','flap2','flap3','flap4','flap5','flap6','flap7','flap8')
$FR = @{}; $FL = @{}
$script:FrameDir = $null
function Get-SeasonDir {
    if ($Cfg.seasonal -and (Get-Date).Month -eq 12) { $d = Join-Path $SpriteDir 'xmas'; if (Test-Path (Join-Path $d 'blink1.png')) { return $d } }
    return $SpriteDir
}
function Load-Frames {
    $dir = Get-SeasonDir
    $sc = [Math]::Max(0.5, [Math]::Min(1.6, [double]$Cfg.scale))
    foreach ($n in $FrameNames) {
        $file = Join-Path $dir "$n.png"
        if (-not (Test-Path $file)) { $file = Join-Path $SpriteDir "$n.png" }
        $ms0 = New-Object System.IO.MemoryStream(,[System.IO.File]::ReadAllBytes($file))
        $src = [System.Drawing.Bitmap]::FromStream($ms0)
        $w = [int]($src.Width * $sc); $h = [int]($src.Height * $sc)
        $bmp = New-Object System.Drawing.Bitmap($w, $h)
        $g = [System.Drawing.Graphics]::FromImage($bmp)
        $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
        $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::Half
        $g.DrawImage($src, 0, 0, $w, $h); $g.Dispose(); $src.Dispose(); $ms0.Dispose()
        $flip = $bmp.Clone(); $flip.RotateFlip([System.Drawing.RotateFlipType]::RotateNoneFlipX)
        $FR[$n] = $bmp; $FL[$n] = $flip
    }
    $script:FrameDir = $dir
}
Load-Frames
$FlapSeq  = @('flap1','flap2','flap3','flap4','flap5','flap6','flap7','flap8')
$BlinkSeq = @('blink2','blink3','blink3','blink2')

# ================= 상태 =================
$S = @{
    state = 'idle'; dir = 1; x = 0.0; y = 0.0; vy = 0.0
    wait = 60; tick = 0; anim = 0; hop = 0.0
    blinkCd = 80; blinkIdx = -1
    flyT = 0; flyLen = 40
    down = $false; moved = $false; downX = 0; downY = 0; offX = 0; offY = 0
    bubbleT = 0; bubbleUrl = $null
    chatterAt = (Get-Date).AddMinutes((Get-Random -Minimum 25 -Maximum 45))
    hidden = $false
    pending = New-Object System.Collections.ArrayList
    events = @(); unread = 0; mails = @()
    lastSync = $null; syncError = $null; nextSync = (Get-Date).AddSeconds(3); syncing = $false
    mailPrimed = $false; seenMail = New-Object System.Collections.Generic.HashSet[string]
    alerted = New-Object System.Collections.Generic.HashSet[string]
    startedAt = (Get-Date); populating = $false; needRefresh = $true; perch = $null; perchLeft = $null; home = $false; lastUse = (Get-Date); homeAnim = 0; goFrom = $null; goT = 0
}

$Chatter = @('삐요~ 오늘도 잘하고 있어요.', '할 일 생기면 Win+Space 로 적어 주세요.', '삐요삐요. 그냥 불러봤어요.',
             '저 쓰다듬어 주면 좋아해요. 마우스로 살살~', 'Win+Space 에서 =1200*3 처럼 계산도 돼요.', '/집중 이라고 치면 집중 타이머가 시작돼요.')
$ClickLines = @('삐요?', '불렀어요?', '오늘도 힘내요!', '삐요삐요!')

# ================= 오목이 창 =================
$Key = [System.Drawing.Color]::FromArgb(255, 255, 0, 255)
$form = New-Object OmokiForm
$form.FormBorderStyle = 'None'
$form.ShowInTaskbar = $false
$form.TopMost = $true
$form.StartPosition = 'Manual'
$form.BackColor = $Key
$form.TransparencyKey = $Key
$form.ClientSize = New-Object System.Drawing.Size($FR['blink1'].Width, $FR['blink1'].Height)
$form.Text = '오목이'

$pic = New-Object System.Windows.Forms.PictureBox
$pic.Dock = 'Fill'
$pic.BackColor = $Key
$pic.SizeMode = 'Normal'
$pic.Image = $FR['blink1']
$pic.Cursor = [System.Windows.Forms.Cursors]::Hand
$form.Controls.Add($pic)

# ================= 말풍선 =================
$bubble = New-Object OmokiForm
$bubble.FormBorderStyle = 'None'
$bubble.ShowInTaskbar = $false
$bubble.TopMost = $true
$bubble.StartPosition = 'Manual'
$bubble.BackColor = [System.Drawing.Color]::White
$blabel = New-Object System.Windows.Forms.Label
$blabel.AutoSize = $false
$blabel.Font = New-Object System.Drawing.Font('Malgun Gothic', 10)
$blabel.ForeColor = [System.Drawing.Color]::FromArgb(43, 37, 34)
$blabel.BackColor = [System.Drawing.Color]::White
$blabel.Location = New-Object System.Drawing.Point(14, 10)
$bubble.Controls.Add($blabel)
$bubble.add_Paint({
    param($sender, $e)
    $r = 14; $w = $bubble.ClientSize.Width - 2; $h = $bubble.ClientSize.Height - 2
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $path.AddArc(0, 0, $r*2, $r*2, 180, 90); $path.AddArc($w - $r*2, 0, $r*2, $r*2, 270, 90)
    $path.AddArc($w - $r*2, $h - $r*2, $r*2, $r*2, 0, 90); $path.AddArc(0, $h - $r*2, $r*2, $r*2, 90, 90)
    $path.CloseFigure()
    $pen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(58, 53, 50), 2)
    $e.Graphics.DrawPath($pen, $path); $pen.Dispose(); $path.Dispose()
})
function Set-RoundRegion($fx, [int]$r) {
    $w = $fx.ClientSize.Width; $h = $fx.ClientSize.Height
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $path.AddArc(0, 0, $r*2, $r*2, 180, 90); $path.AddArc($w - $r*2 - 1, 0, $r*2, $r*2, 270, 90)
    $path.AddArc($w - $r*2 - 1, $h - $r*2 - 1, $r*2, $r*2, 0, 90); $path.AddArc(0, $h - $r*2 - 1, $r*2, $r*2, 90, 90)
    $path.CloseFigure()
    $fx.Region = New-Object System.Drawing.Region($path)
}
$onBubbleClick = {
    $u = $S.bubbleUrl
    $bubble.Hide(); $S.bubbleT = 0; $S.bubbleUrl = $null
    if ($u) {
        if ($u -match '^omoki:tab:(\w+)$') { Open-Notebook $Matches[1] }
        elseif ($u -eq 'omoki:focus') { Start-Focus 0 }
        elseif ($u -notmatch '^omoki:') { try { Start-Process $u } catch { Write-Log "주소 열기 실패: $_" } }
    }
}
$bubble.add_Click($onBubbleClick); $blabel.add_Click($onBubbleClick)

function Show-Bubble([string]$text, [int]$seconds = 6, [string]$url = $null) {
    if ($S.hidden) { return }
    if ($text.Length -gt 240) { $text = $text.Substring(0, 237) + '...' }
    $blabel.Text = $text
    $flags = [System.Windows.Forms.TextFormatFlags]::WordBreak
    $ts = [System.Windows.Forms.TextRenderer]::MeasureText($text, $blabel.Font, (New-Object System.Drawing.Size(260, 2000)), $flags)
    $lw = [Math]::Min(262, $ts.Width + 2); $lh = $ts.Height + 2
    $blabel.Size = New-Object System.Drawing.Size($lw, $lh)
    $bubble.ClientSize = New-Object System.Drawing.Size(($lw + 28), ($lh + 22))
    Set-RoundRegion $bubble 14
    Update-BubblePos
    if (-not $bubble.Visible) { $bubble.Show() }
    $bubble.Invalidate()
    $S.bubbleUrl = $url
    $bubble.Cursor = if ($url) { [System.Windows.Forms.Cursors]::Hand } else { [System.Windows.Forms.Cursors]::Default }
    if ($seconds -le 0) { $S.bubbleT = -1 } else { $S.bubbleT = $seconds * 25 }
}
function Update-BubblePos {
    $wa = [System.Windows.Forms.Screen]::FromControl($form).WorkingArea
    $bx = [int]($form.Left + $form.Width / 2 - $bubble.Width / 2)
    $bx = [Math]::Max($wa.Left + 4, [Math]::Min($bx, $wa.Right - $bubble.Width - 4))
    $by = [int]($form.Top - $bubble.Height + 6)
    if ($by -lt $wa.Top) { $by = $form.Bottom }
    $bubble.Location = New-Object System.Drawing.Point($bx, $by)
}

# ================= 움직임 =================
function Get-WorkArea {
    $c = New-Object System.Drawing.Point([int]($S.x + $form.Width / 2), [int]($S.y + $form.Height / 2))
    return [System.Windows.Forms.Screen]::FromPoint($c).WorkingArea
}
function Get-Ground { $wa = Get-WorkArea; return [double]($wa.Bottom - $form.Height + 2) }
function Set-Frame([string]$n) {
    $img = if ($S.dir -lt 0) { $FL[$n] } else { $FR[$n] }
    if (-not [object]::ReferenceEquals($pic.Image, $img)) { $pic.Image = $img }
}
function Start-Alert([int]$ticks = 50) {
    if ($S.home -or $S.state -in @('drag','fall','gohome')) { return }
    $S.state = 'alert'; $S.wait = $ticks; $S.anim = 0
}
function Pick-Next {
    $S.anim = 0
    if ($qf -and $qf.Visible) { $S.state = 'idle'; $S.wait = 60; return }
    if ($F -and $F.on -and $F.mode -eq 'focus') { $S.state = 'idle'; $S.wait = 200; return }
    if (-not $Cfg.wander) { $S.state = 'idle'; $S.wait = 200; return }
    $r = Get-Random -Maximum 100
    if ($r -lt 55) {
        $S.state = 'walk'; $S.wait = Get-Random -Minimum 50 -Maximum 160
        $S.dir = if ((Get-Random -Maximum 2) -eq 0) { -1 } else { 1 }
    } elseif ($r -lt 70) {
        $S.state = 'fly'; $S.flyT = 0; $S.flyLen = Get-Random -Minimum 30 -Maximum 55
        $S.dir = if ((Get-Random -Maximum 2) -eq 0) { -1 } else { 1 }
    } else {
        $S.state = 'idle'; $S.wait = Get-Random -Minimum 60 -Maximum 220
    }
}

function Move-Bird {
    $wa = Get-WorkArea
    $ground = [double]($wa.Bottom - $form.Height + 2)
    $minX = [double]$wa.Left; $maxX = [double]($wa.Right - $form.Width)
    # 다른 창 위에 앉아 있으면 그 창 윗변이 땅
    if ($S.perch -and $S.state -ne 'drag') {
        $pr = $null
        try { $pr = [OmokiWin]::PerchRect($S.perch) } catch { }
        if ($S.tick % 12 -eq 0 -and $pr -and $S.state -ne 'fall') {
            try { if ([OmokiWin]::CoveredAt($S.perch, [int]($S.x + $form.Width / 2), $pr[1] + 2)) { $pr = $null } } catch { }
        }
        if (-not $pr) {
            $S.perch = $null; $S.perchLeft = $null
            if ($S.state -ne 'fall') { $S.state = 'fall'; $S.vy = 0; $S.anim = 0 }
        } else {
            if ($null -ne $S.perchLeft) { $dx = $pr[0] - $S.perchLeft; if ($dx -ne 0) { $S.x += $dx } }
            $S.perchLeft = $pr[0]
            $ground = [double]($pr[1] - $form.Height + 3)
            $minX = [double]($pr[0] - $form.Width * 0.3); $maxX = [double]($pr[2] - $form.Width * 0.7)
            if ($maxX -lt $minX) { $maxX = $minX }
        }
    }
    switch ($S.state) {
        'idle' {
            $S.y = $ground
            if ($S.blinkIdx -ge 0) {
                $S.anim++
                if ($S.anim % 3 -eq 0) { $S.blinkIdx++ }
                if ($S.blinkIdx -ge $BlinkSeq.Count) { $S.blinkIdx = -1; Set-Frame 'blink1' } else { Set-Frame $BlinkSeq[$S.blinkIdx] }
            } else {
                Set-Frame 'blink1'
                $S.blinkCd--
                if ($S.blinkCd -le 0) { $S.blinkIdx = 0; $S.anim = 0; $S.blinkCd = Get-Random -Minimum 50 -Maximum 150 }
            }
            $S.wait--
            if ($S.wait -le 0 -and $S.blinkIdx -lt 0) { Pick-Next }
        }
        'walk' {
            $S.x += $S.dir * 1.8
            $S.hop += 0.32
            $S.y = $ground - [Math]::Abs([Math]::Sin($S.hop)) * 8
            if ($S.x -le $minX) { $S.x = $minX; $S.dir = 1 }
            if ($S.x -ge $maxX) { $S.x = $maxX; $S.dir = -1 }
            if ([Math]::Abs([Math]::Sin($S.hop)) -gt 0.5) { Set-Frame 'blink4' } else { Set-Frame 'blink1' }
            $S.wait--
            if ($S.wait -le 0) { $S.state = 'idle'; $S.wait = Get-Random -Minimum 40 -Maximum 160; $S.y = $ground }
        }
        'fly' {
            $S.flyT++
            $p = $S.flyT / $S.flyLen
            $S.x += $S.dir * 4
            if ($S.x -le $minX) { $S.x = $minX; $S.dir = 1 }
            if ($S.x -ge $maxX) { $S.x = $maxX; $S.dir = -1 }
            $S.y = $ground - [Math]::Sin([Math]::PI * [Math]::Min(1, $p)) * 70
            Set-Frame $FlapSeq[[int]([Math]::Floor($S.flyT / 2)) % $FlapSeq.Count]
            if ($S.flyT -ge $S.flyLen) { $S.state = 'idle'; $S.wait = Get-Random -Minimum 40 -Maximum 120; $S.y = $ground }
        }
        'alert' {
            $S.anim++
            $S.y = $ground - [Math]::Abs([Math]::Sin($S.anim * 0.3)) * 10
            Set-Frame $FlapSeq[[int]([Math]::Floor($S.anim / 2)) % $FlapSeq.Count]
            $S.wait--
            if ($S.wait -le 0) { $S.state = 'idle'; $S.wait = 120; $S.y = $ground }
        }
        'drag' {
            $S.anim++
            Set-Frame $FlapSeq[[int]([Math]::Floor($S.anim / 2)) % $FlapSeq.Count]
        }
        'fall' {
            $prevFeet = $S.y + $form.Height
            $S.vy += 1.4
            $S.y += $S.vy
            $S.anim++
            Set-Frame $FlapSeq[[int]([Math]::Floor($S.anim / 2)) % $FlapSeq.Count]
            # 떨어지다가 창 윗변을 지나가면 그 위에 앉기
            if (-not $S.perch) {
                $hit = 0
                try { $hit = [OmokiWin]::FindLanding([int]($S.x + $form.Width / 2), [int]($prevFeet - 6), [int]($S.y + $form.Height + 2)) } catch { }
                if ($hit -ne 0) {
                    $S.perch = [IntPtr]$hit
                    $pr = [OmokiWin]::PerchRect($S.perch)
                    if ($pr) {
                        $S.perchLeft = $pr[0]
                        $S.y = [double]($pr[1] - $form.Height + 3); $S.vy = 0; $S.state = 'idle'; $S.wait = 80
                        break
                    } else { $S.perch = $null }
                }
            }
            if ($S.y -ge $ground) { $S.y = $ground; $S.vy = 0; $S.state = 'idle'; $S.wait = 80 }
        }
    }
    if ($S.x -lt $minX) { $S.x = $minX }
    if ($S.x -gt $maxX) { $S.x = $maxX }
    if ($S.state -ne 'drag') { $form.Location = New-Object System.Drawing.Point([int]$S.x, [int]$S.y) }
}

# ================= 구글 연동 (Apps Script 웹앱) =================
$script:Http = $null
function Test-GasReady { return (([string]$Cfg.gasUrl).Trim() -ne '') -and (([string]$Cfg.account).Trim() -ne '') }

# 수첩 화면에 보낼 알림(토스트)
$UI = @{ vtAt = [datetime]::MinValue; nbHwnd = [IntPtr]::Zero; nbHideUntil = [datetime]::MinValue; nbPreparedAt = [datetime]::MinValue; nbOpenWhenReady = $false; qm = $null; qtail = 190; quickHwnd = [IntPtr]::Zero; quickHideUntil = [datetime]::MinValue; quickPreparedAt = [datetime]::MinValue; quickOpenWhenReady = $false; toastId = 0; toast = $null; nav = $null; prefill = $null; adding = $false; lastPing = [datetime]::MinValue; lastQuickPing = [datetime]::MinValue; qcmd = $null; listening = $false }
function Send-Toast([string]$text) { $UI.toastId++; $UI.toast = @{ id = $UI.toastId; text = $text } }
function Notify([string]$text, [int]$seconds = 4) { Send-Toast $text; Show-Bubble $text $seconds; Start-Alert 25 }

# --- 구글 연결: 오목이 안의 숨은 브라우저(WebView2)가 로그인된 구글 계정으로 Apps Script 를 불러 줌 ---
#     (WebView2 를 못 쓰는 PC 만 예전처럼 숨긴 크롬 창 '오목이 연결 도우미' 사용)
$Bridge = @{ queue = New-Object System.Collections.ArrayList; inflight = @{}; nextId = 0
             session = [guid]::NewGuid().ToString('N'); lastSeen = [datetime]::MinValue
             launchedAt = [datetime]::MinValue; launches = 0; hideUntil = [datetime]::MinValue; authOpened = $false
             wv = $null; wvForm = $null; cur = $null; navDone = $false; loginWarned = $false }
$Login = @{ form = $null; wv = $null; ready = $false; navs = 0; hintShown = $false; id = ''; at = [datetime]::MinValue; done = $false; closeAt = [datetime]::MinValue; err = ''; chrome = $false }

function Get-GasToken {
    $t = Get-Secret $TokenFile
    if (-not $t -or $t.Length -lt 32) {
        $t = [guid]::NewGuid().ToString('N') + [guid]::NewGuid().ToString('N')
        Set-Secret $TokenFile $t
    }
    return $t
}
function New-GasToken {
    $t = [guid]::NewGuid().ToString('N') + [guid]::NewGuid().ToString('N')
    Set-Secret $TokenFile $t
    return $t
}

# 숨은 연결 브라우저 (화면 밖, 보이지 않음)
function Ensure-WvBridge {
    if ($Bridge.wv) { return $true }
    if (-not (Load-WebView2)) { return $false }
    $old = [OmokiWin]::EnterPerMonitor()
    try {
        $fx = New-Object System.Windows.Forms.Form
        $fx.FormBorderStyle = 'None'; $fx.ShowInTaskbar = $false; $fx.StartPosition = 'Manual'
        $fx.Size = New-Object System.Drawing.Size(480, 360); $fx.Location = New-Object System.Drawing.Point(-5000, -5000)
        $fx.Text = 'Omoki Link'
        $wv = New-OmokiWebView
        $fx.Controls.Add($wv)
        [void]$fx.Handle
        $wv.CreateControl()
        $wv.add_NavigationCompleted({ $Bridge.navDone = $true })
        $wv.Source = New-Object System.Uri('about:blank')
        $Bridge.wv = $wv; $Bridge.wvForm = $fx
        return $true
    } catch { Write-Log "숨은 연결 브라우저 만들기 실패: $_"; return $false }
    finally { [OmokiWin]::LeaveDpi($old) }
}

function Finish-WvCmd($r) {
    $c = $Bridge.cur; $Bridge.cur = $null
    if (-not $c) { return }
    $fx = $Bridge.inflight[[string]$c.id]
    if ($fx) { $Bridge.inflight.Remove([string]$c.id); Handle-GasResult $fx.kind $fx.ctx $r }
    try { $Bridge.wv.CoreWebView2.Navigate('about:blank') } catch { }
}

function Pump-WvBridge {
    if (-not $Bridge.wv -or [string]$Cfg.linkMode -eq 'chrome') { return }
    $core = $null; try { $core = $Bridge.wv.CoreWebView2 } catch { }
    if (-not $core) { return }   # 아직 준비 중
    $c = $Bridge.cur
    if (-not $c) {
        $c = Pop-BridgeCmd
        if (-not $c) { return }
        $c.stage = 'nav'; $c.at = Get-Date; $Bridge.cur = $c; $Bridge.navDone = $false
        try { $core.Navigate([string]$c.url) } catch { Finish-WvCmd @{ ok = $false; code = 'gas'; error = "연결 실패: $_" } }
        return
    }
    $Bridge.lastSeen = Get-Date
    if ($c.stage -eq 'nav') {
        if ($Bridge.navDone -and ((Get-Date) - $c.at).TotalMilliseconds -gt 300) {
            $c.stage = 'read'
            $c.task = $core.ExecuteScriptAsync('JSON.stringify([location.host, (document.querySelector("pre") || document.body || {innerText: ""}).innerText])')
        } elseif (((Get-Date) - $c.at).TotalSeconds -gt 60) {
            Finish-WvCmd @{ ok = $false; code = 'timeout'; error = '구글 응답이 너무 늦어요' }
        }
        return
    }
    if ($c.stage -eq 'read') {
        if (-not $c.task.IsCompleted) { if (((Get-Date) - $c.at).TotalSeconds -gt 70) { Finish-WvCmd @{ ok = $false; code = 'timeout'; error = '구글 응답이 너무 늦어요' } }; return }
        $r = $null
        try {
            $pair = ($c.task.Result | ConvertFrom-Json) | ConvertFrom-Json
            $hostx = [string]$pair[0]; $body = ([string]$pair[1]).Trim()
            $d = $null
            $i1 = $body.IndexOf('{'); $i2 = $body.LastIndexOf('}')
            if ($i1 -ge 0 -and $i2 -gt $i1 -and $hostx -notmatch '^accounts\.') { try { $d = $body.Substring($i1, $i2 - $i1 + 1) | ConvertFrom-Json } catch { } }
            if ($d -and $null -eq $d.ok) { $d = $null }
            if ($d) {
                if ($d.ok) { $r = @{ ok = $true; data = $d } } else { $r = @{ ok = $false; code = [string]$d.code; error = [string]$d.error } }
            } elseif ($hostx -match '^accounts\.google\.com') {
                $r = @{ ok = $false; code = 'login'; error = '구글 로그인이 풀렸어요. 수첩 > 설정에서 다시 로그인해 주세요.' }
            } else {
                $r = @{ ok = $false; code = 'login'; error = '구글 연결 권한을 다시 확인해야 해요. 수첩 > 설정에서 다시 로그인해 주세요.' }
                Write-Log ("연결 응답 이상: {0} {1}" -f $hostx, ($body.Substring(0, [Math]::Min(120, $body.Length)) -replace '\s+', ' '))
            }
        } catch { $r = @{ ok = $false; code = 'gas'; error = "응답을 읽지 못했어요: $_" } }
        Finish-WvCmd $r
    }
}

# --- 로그인 창: 관리자가 준 아이디 → 회사 구글 계정 로그인 → 연결 완료 ---
function Get-LoginUrl([string]$id, [string]$token) {
    $base = ([string]$Cfg.gasUrl).Trim()
    $sep = if ($base.Contains('?')) { '&' } else { '?' }
    return $base + $sep + 'page=login&os=win&id=' + [Uri]::EscapeDataString($id) + '&token=' + [Uri]::EscapeDataString($token)
}
function Close-LoginWindow {
    $fx = $Login.form; $Login.form = $null; $Login.wv = $null
    if ($fx) { try { $fx.Close(); $fx.Dispose() } catch { } }
}
function Open-LoginWindow([string]$id, [bool]$browser = $false) {
    $id = $id.Trim().ToLower()
    if ($id -notmatch '^[a-z0-9][a-z0-9_.-]{1,31}$') { return @{ ok = $false; message = '아이디를 확인해 주세요. (영문·숫자)' } }
    if (-not ([string]$Cfg.gasUrl).Trim()) { return @{ ok = $false; message = '연결 주소가 없어요. 관리자에게 문의해 주세요.' } }
    Close-LoginWindow
    $token = New-GasToken
    $url = Get-LoginUrl $id $token
    $Login.id = $id; $Login.at = Get-Date; $Login.done = $false; $Login.err = ''; $Login.closeAt = [datetime]::MinValue; $Login.chrome = $false
    if ($browser -or -not (Load-WebView2)) {
        # 브라우저(크롬)로 로그인: 연결도 예전처럼 숨긴 크롬 창이 맡아요
        $Login.chrome = $true
        $Cfg.account = $id; $Cfg.accountName = ''; $Cfg.accountEmail = ''; $Cfg.linkMode = 'chrome'; Save-Settings
        $Bridge.cur = $null
        $edge = Find-Edge
        try { if ($edge) { Start-Process -FilePath $edge -ArgumentList @($url) } else { Start-Process $url } } catch { }
        $S.syncing = $false; $S.syncError = $null; $S.nextSync = (Get-Date).AddSeconds(20)
        return @{ ok = $true; message = '브라우저에서 회사 구글 계정으로 로그인해 주세요' }
    }
    $Cfg.linkMode = ''
    $old = [OmokiWin]::EnterPerMonitor()   # 수첩과 같은 DPI 문맥에서 만들어야 화면이 그려져요
    try {
        $fx = New-Object System.Windows.Forms.Form
        $fx.Text = '오목이 로그인 · 회사 구글 계정'
        $fx.StartPosition = 'CenterScreen'; $fx.TopMost = $true; $fx.ShowInTaskbar = $true
        $fx.Size = New-Object System.Drawing.Size(500, 680); $fx.MinimumSize = New-Object System.Drawing.Size(420, 520)
        try { $fx.Icon = $TrayIcon } catch { }
        $wv = New-OmokiWebView
        $fx.Controls.Add($wv)
        $wv.add_CoreWebView2InitializationCompleted({
            param($sx, $e)
            if (-not $e.IsSuccess) { Write-Log ("로그인 창 브라우저 준비 실패: " + $e.InitializationException); return }
            $Login.ready = $true
            try { $sx.CoreWebView2.add_NewWindowRequested({ param($s2, $e2) $e2.Handled = $true; try { $s2.Navigate($e2.Uri) } catch { } }) } catch { }
        })
        $wv.add_NavigationCompleted({
            param($sx, $e)
            $Login.navs++
            if (-not $e.IsSuccess) { Write-Log ("로그인 창 열기 실패: {0} {1}" -f $e.WebErrorStatus, $sx.Source) }
        })
        $fx.add_FormClosed({ $Login.form = $null; $Login.wv = $null })
        $Login.ready = $false; $Login.navs = 0; $Login.hintShown = $false
        $Login.form = $fx; $Login.wv = $wv
        [void]$fx.Handle
        $wv.CreateControl()
        $wv.Source = New-Object System.Uri($url)
        $fx.Show(); $fx.Activate()
    } catch { Write-Log "로그인 창 실패: $_"; return @{ ok = $false; message = '로그인 창을 열지 못했어요' } }
    finally { [OmokiWin]::LeaveDpi($old) }
    return @{ ok = $true; message = '열린 창에서 회사 구글 계정으로 로그인해 주세요' }
}
function Check-Login {
    if (-not $Login.form) { return }
    if ($Login.closeAt -ne [datetime]::MinValue -and (Get-Date) -ge $Login.closeAt) { Close-LoginWindow; return }
    if ($Login.done) { return }
    if (-not $Login.hintShown -and $Login.navs -eq 0 -and ((Get-Date) - $Login.at).TotalSeconds -gt 15) {
        $Login.hintShown = $true
        Write-Log ("로그인 창이 15초 동안 열리지 않음 (준비={0})" -f $Login.ready)
        Send-Toast '로그인 창이 안 열리면 창을 닫고 [크롬으로 로그인]을 눌러 주세요'
    }
    $t = ''
    try { if ($Login.wv.CoreWebView2) { $t = [string]$Login.wv.CoreWebView2.DocumentTitle } } catch { return }
    if ($t.StartsWith('OMOKI_OK|')) {
        $p = $t.Split('|')
        $Login.done = $true; $Login.closeAt = (Get-Date).AddSeconds(2.5)
        $Cfg.account = $Login.id; $Cfg.accountEmail = [string]$p[1]; $Cfg.accountName = $(if ($p.Count -gt 2) { [string]$p[2] } else { '' })
        Save-Settings
        $S.syncing = $false; $S.syncError = $null; $S.nextSync = Get-Date; $Bridge.loginWarned = $false
        $S.events = @(); $S.mails = @(); $S.unread = 0; $S.mailPrimed = $false
        Write-Log ("로그인 완료: {0} ({1})" -f $Cfg.account, $Cfg.accountEmail)
        Notify ("로그인했어요! {0}`n캘린더·메일을 가져올게요." -f $(if ($Cfg.accountName) { $Cfg.accountName + '님' } else { $Cfg.account })) 6
        Play-Chirp 'hello'
    } elseif ($t.StartsWith('OMOKI_ERR|') -and $Login.err -ne $t) {
        $Login.err = $t
        Send-Toast ($t.Substring(10))
    }
}
function Sign-Out {
    Close-LoginWindow
    $Cfg.account = ''; $Cfg.accountName = ''; $Cfg.accountEmail = ''; $Cfg.linkMode = ''; Save-Settings
    try { if (Test-Path $TokenFile) { Remove-Item $TokenFile -Force } } catch { }
    $S.events = @(); $S.mails = @(); $S.unread = 0; $S.syncError = $null; $S.lastSync = $null; $S.syncing = $false
    $Bridge.queue.Clear(); $Bridge.inflight.Clear(); $Bridge.cur = $null
    $DS.rev = 0; $DS.busy = $false; $DS.seen = $null; $DS.dirty = @{}; Save-DS
}

function Send-Gas([string]$kind, [hashtable]$params, $ctx) {
    $base = ([string]$Cfg.gasUrl).Trim()
    if (-not $base) { return $false }
    $qx = 'action=' + $(if ($kind -in @('add', 'ping', 'data', 'up', 'imgget')) { $kind } else { 'sync' }) + '&token=' + [Uri]::EscapeDataString((Get-GasToken))
    if ($params) { foreach ($k in $params.Keys) { $qx += '&' + $k + '=' + [Uri]::EscapeDataString([string]$params[$k]) } }
    $sep = if ($base.Contains('?')) { '&' } else { '?' }
    $Bridge.nextId++
    $id = $Bridge.nextId
    [void]$Bridge.queue.Add(@{ cmd = 'gas'; id = $id; url = ($base + $sep + $qx) })
    $Bridge.inflight[[string]$id] = @{ kind = $kind; ctx = $ctx; at = (Get-Date) }
    if ($kind -eq 'sync') { $S.syncing = $true }
    Ensure-Bridge
    return $true
}

function Send-GasUrl([string]$kind, [string]$url, $ctx) {
    $Bridge.nextId++
    $id = $Bridge.nextId
    [void]$Bridge.queue.Add(@{ cmd = 'gas'; id = $id; url = $url })
    $Bridge.inflight[[string]$id] = @{ kind = $kind; ctx = $ctx; at = (Get-Date) }
    Ensure-Bridge
    return $true
}
function Hm-Min([int]$n) { return ('{0}:{1:00}' -f [Math]::Floor($n / 60), ($n % 60)) }
# 직원 출근부 응답 → 오목이 말
function Punch-Msg([string]$id, $d) {
    $sh = [string]$d.shift
    $sn = if ($sh -match '^조') { '조출' } elseif ($sh -match '^후') { '후출' } elseif ($sh -match '^출') { '일반 근무' } else { $sh }
    $shift = if ($sh) { "오늘 $sn" + $(if ($null -ne $d.start) { " ($(Hm-Min ([int]$d.start))~$(Hm-Min ([int]$d.end))" + $(if ($d.duty) { ', 당직' } else { '' }) + ')' } else { '' }) } else { '오늘은 근무표에 근무가 없어요' }
    if ($id -eq 'shift_today') {
        $b = $d.before
        return $shift + "`n" + $(if ($b) { if ([string]$b.state -eq 'on') { "· $($b.at) 출근 기록돼 있어요" } else { "· $($b.at) 퇴근 기록돼 있어요" } } else { '· 아직 출근 기록 전이에요 (/출근)' })
    }
    $bat = if ($d.before) { [string]$d.before.at } else { '' }
    if ($d.already) { if ([string]$d.state -eq '출근') { return "이미 $($bat)에 출근 기록돼 있어요 👍" } else { return "이미 $($bat)에 퇴근 기록돼 있어요." } }
    if ($d.early) { $e = [int]$d.early; return ("퇴근 시각($(Hm-Min ([int]$d.end)))까지 " + $(if ($e -ge 60) { "$([Math]::Floor($e / 60))시간 " } else { '' }) + "$($e % 60)분 남았어요.`n그래도 기록하려면 `"그래도 퇴근`"이라고 말해 주세요.") }
    if (-not $d.done) { return '출근부에 적지 못했어요.' }
    $at = if ($d.att -and $d.att.at) { [string]$d.att.at } else { Hm-Min ([int]$d.now) }
    if ([string]$d.state -eq '출근') {
        $tail = ''
        if ($null -ne $d.start) { $df = [int]$d.start - [int]$d.now; $tail = $(if ($df -ge 0) { " · 시작까지 $($df)분 여유 있어요" } else { " · 시작 시각보다 $(-$df)분 늦었어요" }) }
        return "출근 기록했어요 ✅ $at$tail`n$shift"
    }
    return "퇴근 기록했어요 👋 $at`n오늘도 수고 많았어요!"
}

function Start-Sync {
    if ($S.syncing) { return }
    if (-not (Test-GasReady)) { return }
    [void](Send-Gas 'sync' $null $null)
}

function Ensure-Bridge {
    if ([string]$Cfg.linkMode -ne 'chrome' -and (Ensure-WvBridge)) { return }
    $now = Get-Date
    if (($now - $Bridge.lastSeen).TotalSeconds -lt 45) { return }
    if (($now - $Bridge.launchedAt).TotalSeconds -lt 40) { return }
    $edge = Find-Edge
    if (-not $edge) { $S.syncError = '구글 연동에는 크롬이나 엣지가 필요해요.'; return }
    $Bridge.launches++
    $Bridge.launchedAt = $now
    $Bridge.hideUntil = $now.AddSeconds(25)
    $url = "http://127.0.0.1:$($Srv.port)/bridge?k=$($Srv.key)&mode=bridge&s=$($Bridge.session)"
    $wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    try {
        Start-Process -FilePath $edge -ArgumentList @("--app=$url", '--window-size=320,200', "--window-position=$($wa.Right - 330),$($wa.Bottom - 210)", '--no-first-run', '--disable-features=Translate')
    } catch { Write-Log "연결 도우미 실행 실패: $_" }
}

function Pop-BridgeCmd {
    if ($Bridge.queue.Count -eq 0) { return $null }
    $c = $Bridge.queue[0]; $Bridge.queue.RemoveAt(0)
    return $c
}

function Open-GasAuth {
    $url = ([string]$Cfg.gasUrl).Trim()
    if (-not $url) { return }
    $edge = Find-Edge
    $sep = if ($url.Contains('?')) { '&' } else { '?' }
    $u = $url + $sep + 'action=ping'
    try { if ($edge) { Start-Process -FilePath $edge -ArgumentList @($u) } else { Start-Process $u } } catch { Write-Log "권한 창 열기 실패: $_" }
}

function Check-Bridge {
    # 숨김 처리
    if ((Get-Date) -lt $Bridge.hideUntil) {
        try { if ([OmokiWin]::HideByTitle('오목이 연결 도우미') -gt 0) { $Bridge.hideUntil = (Get-Date).AddSeconds(2) } } catch { }
    }
    # 너무 오래 걸린 요청 정리
    foreach ($id in @($Bridge.inflight.Keys)) {
        $fx = $Bridge.inflight[$id]
        if (((Get-Date) - $fx.at).TotalSeconds -gt 120) {
            $Bridge.inflight.Remove($id)
            Handle-GasResult $fx.kind $fx.ctx @{ ok = $false; code = 'timeout'; error = '구글 연결 도우미가 응답하지 않아요. (크롬 실행 확인)' }
        }
    }
}

function Handle-GasResult([string]$kind, $ctx, $r) {
    $err = $null
    if ($kind -eq 'punch') {
        if (-not $r.ok) { Play-Chirp 'oops'; Show-Bubble ("출근부에 연결하지 못했어요.`n" + [string]$r.error) 8; Start-Alert 30; return }
        $pm = Punch-Msg ([string]$ctx.id) $r.data
        Play-Chirp $(if ($r.data.done) { 'done' } else { 'happy' }); Wake-Up; Show-Bubble $pm 10; Start-Alert 30
        return
    }
    if (-not $r.ok) {
        $err = [string]$r.error
        if ($r.code -in @('login', 'relogin', 'stopped')) {
            if ($Login.chrome -and $r.code -eq 'login' -and -not $Bridge.wv) { $err = '브라우저에서 회사 구글 계정 로그인을 마쳐 주세요.' }
            if (-not $Bridge.loginWarned) {
                $Bridge.loginWarned = $true
                Show-Bubble ("구글 연결이 끊겼어요.`n" + $err + "`n(눌러서 설정 열기)") 0 'omoki:tab:set'
                Start-Alert 40; Play-Chirp 'oops'
            }
        }
    }
    switch ($kind) {
        'sync' {
            $S.syncing = $false
            if (-not $err) {
                if ($S.syncError -and $Bridge.loginWarned) { Notify '구글 캘린더랑 지메일에 다시 연결됐어요!' 5 }
                $Bridge.loginWarned = $false
                if ($r.data.user -and -not $Cfg.accountEmail) { $Cfg.accountEmail = [string]$r.data.user; $Cfg.accountName = [string]$r.data.name; Save-Settings }
                Apply-Sync $r.data
                if (-not $script:SyncLogged) { $script:SyncLogged = $true; Write-Log ("구글 연결 성공: 일정 {0}개, 안 읽은 메일 {1}통" -f @($S.events).Count, $S.unread) }
            } else {
                if (-not $S.syncError -and $r.code -notin @('login', 'relogin', 'stopped')) { Show-Bubble ("구글 연결이 잘 안 돼요.`n" + $err) 8 }
                $S.syncError = $err
                $S.nextSync = (Get-Date).AddSeconds($(if ($r.code -in @('login', 'relogin', 'stopped')) { 600 } else { 60 }))
                Write-Log "동기화 실패: $err"
            }
        }
        { $_ -in @('data', 'up') } { DS-Result $kind $ctx $r }
        'imgget' {
            if (-not $err -and $r.data.b64) {
                try {
                    $mm = $null; foreach ($y in $Memos) { if ($y.id -eq $ctx.mid) { $mm = $y; break } }
                    if ($mm) {
                        if (-not (Test-Path $ShotDir)) { New-Item -ItemType Directory -Path $ShotDir | Out-Null }
                        $nm = 'p_' + $ctx.id
                        [System.IO.File]::WriteAllBytes((Join-Path $ShotDir ($nm + '.png')), [Convert]::FromBase64String([string]$r.data.b64))
                        $mm.img = $nm; Save-Memos
                    }
                } catch { Write-Log "휴대폰 사진 저장 실패: $_" }
            }
        }
        'add' {
            $UI.adding = $false
            if (-not $err) {
                Notify ("캘린더에 넣었어요!`n· {0} ({1})" -f $ctx.title, $ctx.label) 6; Play-Chirp 'done'
                $S.nextSync = Get-Date
            } else { Notify ("일정을 못 넣었어요.`n" + $err) 8; Play-Chirp 'oops' }
        }
    }
}

function Get-MailName([string]$from) {
    $m = [regex]::Match($from, '^\s*"?([^"<]+?)"?\s*<')
    if ($m.Success) { return $m.Groups[1].Value.Trim() }
    return $from.Trim()
}

function Apply-Sync($d) {
    $list = New-Object System.Collections.ArrayList
    foreach ($e in $d.events) {
        if (-not $e) { continue }
        $allDay = [bool]$e.allDay
        if ($allDay) {
            $st = [datetime]::ParseExact([string]$e.date, 'yyyy-MM-dd', $Inv)
            $en = if ($e.endDate) { [datetime]::ParseExact([string]$e.endDate, 'yyyy-MM-dd', $Inv) } else { $st.AddDays(1) }
        } else { $st = Parse-Iso $e.start; $en = Parse-Iso $e.end }
        [void]$list.Add([pscustomobject]@{ id = [string]$e.id; title = [string]$e.title; start = $st; end = $en; allDay = $allDay; location = [string]$e.location })
    }
    $S.events = @($list | Sort-Object start)
    $S.unread = [int]$d.mail.unread
    $mails = New-Object System.Collections.ArrayList
    foreach ($m in $d.mail.items) {
        if (-not $m) { continue }
        [void]$mails.Add([pscustomobject]@{ id = [string]$m.id; subject = [string]$m.subject; from = (Get-MailName ([string]$m.from)); date = (Parse-Iso $m.date) })
    }
    $S.mails = @($mails)
    $S.lastSync = Get-Date; $S.syncError = $null

    $new = @()
    foreach ($m in $S.mails) {
        $k = $m.id + '|' + $m.date.ToString('o')
        if (-not $S.seenMail.Contains($k)) { [void]$S.seenMail.Add($k); $new += $m }
    }
    if ($S.mailPrimed -and $new.Count -gt 0 -and $Cfg.mailAlert -and -not (Test-Quiet)) {
        $lines = @($new | Select-Object -First 3 | ForEach-Object { '· ' + $_.subject + ' (' + $_.from + ')' })
        $more = if ($new.Count -gt 3) { "`n외 $($new.Count - 3)통" } else { '' }
        $url = if ($new.Count -eq 1) { 'https://mail.google.com/mail/#inbox/' + $new[0].id } else { 'https://mail.google.com/mail/#inbox' }
        Wake-Up
        Show-Bubble ("새 메일 {0}통이 왔어요!`n{1}{2}`n(눌러서 지메일 열기)" -f $new.Count, ($lines -join "`n"), $more) 15 $url
        Start-Alert 50
        Play-Chirp 'mail'
    }
    $S.mailPrimed = $true
}

function Add-CalendarEvent([string]$title, [datetime]$start, [int]$minutes, [bool]$allDay, [string]$location) {
    if (-not (Test-GasReady)) { $UI.nav = 'set'; return '구글 연결부터 해 주세요. 설정 탭에서 할 수 있어요.' }
    if ($UI.adding) { return '앞 일정을 넣는 중이에요. 잠시만요!' }
    if ($allDay) {
        $p = @{ allDay = '1'; title = $title; date = $start.ToString('yyyy-MM-dd', $Inv) }
        $label = (Format-When $start $false) + ' 종일'
    } else {
        $end = $start.AddMinutes($minutes)
        $p = @{ title = $title; start = $start.ToString('yyyy-MM-ddTHH:mm:sszzz', $Inv); end = $end.ToString('yyyy-MM-ddTHH:mm:sszzz', $Inv) }
        $label = Format-When $start $true
    }
    if ($location) { $p.location = $location }
    if (Send-Gas 'add' $p @{ title = $title; label = $label }) { $UI.adding = $true; return '캘린더에 넣는 중이에요...' }
    return '요청을 보내지 못했어요.'
}

# ================= 할 일 / 메모 =================
function Add-Todo([string]$text) {
    $p = Parse-Todo $text
    $t = New-Todo $p.title $p.due $p.hasTime
    $t.pri = [bool]$p.pri; $t.rep = [string]$p.rep; $t.remind = [bool]$p.remind
    [void]$Todos.Add($t); Save-Todos
    $when = Format-When $p.due $p.hasTime
    if ($t.remind) { $msg = "{0}에 알려드릴게요 · {1}" -f $when, $p.title }
    else {
        $extra = @()
        if ($when) { $extra += $when }
        if ($p.rep) { $extra += (Format-Rep $p.rep) }
        if ($p.pri) { $extra += '중요' }
        $msg = if ($extra.Count) { "할 일에 적었어요 · {0} ({1})" -f $p.title, ($extra -join ' · ') } else { "할 일에 적었어요 · {0}" -f $p.title }
    }
    Show-Bubble $msg 3; Start-Alert 25
    return $msg
}
function Complete-Todo($t) {
    $t.done = $true; $t.doneAt = Get-Date
    Add-Journal 'done' $t.title $t.id
    if ($t.rep) {
        $base = if ($t.due) { $t.due.Date.AddDays(1) } else { (Get-Date).Date.AddDays(1) }
        if ($base -le (Get-Date).Date) { $base = (Get-Date).Date.AddDays(1) }
        $nd = Next-RepDate $t.rep $base
        $due = if ($t.hasTime -and $t.due) { $nd.AddHours($t.due.Hour).AddMinutes($t.due.Minute) } else { $nd }
        $n = New-Todo $t.title $due $t.hasTime
        $n.pri = $t.pri; $n.rep = $t.rep
        [void]$Todos.Add($n)
        return (Format-When $due $t.hasTime)
    }
    return $null
}
function Snooze-Todo($t, [string]$to) {
    $now = Get-Date; $today = $now.Date
    switch ($to) {
        '1h' { $t.due = $now.AddHours(1); $t.hasTime = $true }
        'tomorrow' { $d = $today.AddDays(1); $t.due = if ($t.hasTime -and $t.due) { $d.AddHours($t.due.Hour).AddMinutes($t.due.Minute) } else { $d } }
        'nextweek' { $dow = [int]$today.DayOfWeek; $d = $today.AddDays(7 - (($dow + 6) % 7)); $t.due = if ($t.hasTime -and $t.due) { $d.AddHours($t.due.Hour).AddMinutes($t.due.Minute) } else { $d } }
    }
    $t.notified = $false
    return (Format-When $t.due $t.hasTime)
}
function Add-Memo([string]$text) {
    $clean = [regex]::Replace($text, '^\s*(메모|memo)(\s*[:：]\s*|\s+)', '').Trim()
    if (-not $clean) { return '메모 내용이 비어 있어요.' }
    [void]$Memos.Insert(0, [pscustomobject]@{ id = [guid]::NewGuid().ToString('N'); text = $clean; created = (Get-Date); img = ''; rimg = '' })
    Save-Memos
    Add-Journal 'memo' $(if ($clean.Length -gt 60) { $clean.Substring(0, 57) + '...' } else { $clean })
    Show-Bubble '메모해 뒀어요!' 3; Start-Alert 20
    return '메모해 뒀어요'
}
function Push-Overdue {
    $today = (Get-Date).Date; $now = Get-Date
    $late = @($Todos | Where-Object { -not $_.done -and $_.due -and $_.due.Date -le $today -and ($_.due.Date -lt $today -or -not $_.hasTime -or $_.due -lt $now) })
    foreach ($t in $late) {
        $t.due = if ($t.hasTime) { $today.AddDays(1).AddHours($t.due.Hour).AddMinutes($t.due.Minute) } else { $today.AddDays(1) }
        $t.notified = $false
    }
    Save-Todos
    if ($late.Count -gt 0) { return ("할 일 {0}개를 내일로 옮겼어요" -f $late.Count) }
    return '옮길 할 일이 없어요'
}

function Get-TodoGroup($t) {
    if ($t.done) { return '완료' }
    if (-not $t.due) { return '날짜 없음' }
    $today = (Get-Date).Date; $d = $t.due.Date
    if ($d -lt $today) { return '밀린 일' }
    if ($d -eq $today) { return '오늘' }
    if ($d -eq $today.AddDays(1)) { return '내일' }
    $dow = [int]$today.DayOfWeek; $toSun = if ($dow -eq 0) { 0 } else { 7 - $dow }
    if ($d -le $today.AddDays($toSun)) { return '이번 주' }
    return '나중에'
}
$GroupOrder = @('밀린 일', '오늘', '내일', '이번 주', '나중에', '날짜 없음', '완료')

# ================= 수첩 화면 (로컬 웹서버 + Edge 앱 창) =================
$UiDir = Join-Path $PSScriptRoot 'ui'
$UiKeyFile = Join-Path $DataDir 'ui.key'
$uiKey = $null
if (Test-Path $UiKeyFile) { $uiKey = (Get-Content $UiKeyFile -Raw).Trim() }
if (-not $uiKey -or $uiKey.Length -lt 32) { $uiKey = [guid]::NewGuid().ToString('N') + [guid]::NewGuid().ToString('N'); Set-Content -Path $UiKeyFile -Value $uiKey -Encoding ASCII }
$Srv = @{ key = $uiKey; port = 0; conns = New-Object System.Collections.ArrayList; listener = $null; html = $null }

function Start-Server {
    foreach ($p in @(47821, 47822, 47823, 47824, 0)) {
        try {
            $l = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, $p)
            $l.Start()
            $Srv.listener = $l; $Srv.port = ([System.Net.IPEndPoint]$l.LocalEndpoint).Port
            return
        } catch { }
    }
    throw '수첩 화면용 포트를 열지 못했어요.'
}

function Find-HeaderEnd([byte[]]$b) {
    for ($i = 0; $i -le $b.Length - 4; $i++) {
        if ($b[$i] -eq 13 -and $b[$i+1] -eq 10 -and $b[$i+2] -eq 13 -and $b[$i+3] -eq 10) { return $i }
    }
    return -1
}

function Try-ParseRequest($ms) {
    $b = $ms.ToArray()
    $he = Find-HeaderEnd $b
    if ($he -lt 0) { return $null }
    $head = [System.Text.Encoding]::ASCII.GetString($b, 0, $he)
    $lines = $head -split "`r`n"
    $first = $lines[0] -split ' '
    if ($first.Count -lt 2) { return @{ bad = $true } }
    $h = @{}
    foreach ($ln in $lines[1..($lines.Count - 1)]) {
        $ix = $ln.IndexOf(':'); if ($ix -gt 0) { $h[$ln.Substring(0, $ix).Trim().ToLower()] = $ln.Substring($ix + 1).Trim() }
    }
    $len = 0; if ($h['content-length']) { $len = [int]$h['content-length'] }
    if ($len -gt 1048576) { return @{ bad = $true } }
    if ($b.Length -lt $he + 4 + $len) { return $null }
    $body = if ($len -gt 0) { [System.Text.Encoding]::UTF8.GetString($b, $he + 4, $len) } else { '' }
    $target = $first[1]; $qx = ''
    $qi = $target.IndexOf('?'); if ($qi -ge 0) { $qx = $target.Substring($qi + 1); $target = $target.Substring(0, $qi) }
    return @{ method = $first[0]; path = $target; query = $qx; headers = $h; body = $body }
}

function New-Resp([int]$code, [string]$type, [byte[]]$bytes) { return @{ code = $code; type = $type; bytes = $bytes } }
function Json-Resp($obj) { return New-Resp 200 'application/json; charset=utf-8' ([System.Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $obj -Depth 8 -Compress))) }
function Text-Resp([int]$code, [string]$t) { return New-Resp $code 'text/plain; charset=utf-8' ([System.Text.Encoding]::UTF8.GetBytes($t)) }

function Send-Resp($ns, $r) {
    $reason = switch ($r.code) { 200 { 'OK' } 403 { 'Forbidden' } 404 { 'Not Found' } default { 'Error' } }
    $hdr = "HTTP/1.1 $($r.code) $reason`r`nContent-Type: $($r.type)`r`nContent-Length: $($r.bytes.Length)`r`nCache-Control: no-store`r`nX-Content-Type-Options: nosniff`r`nConnection: close`r`n`r`n"
    $hb = [System.Text.Encoding]::ASCII.GetBytes($hdr)
    $ns.Write($hb, 0, $hb.Length)
    if ($r.bytes.Length -gt 0) { $ns.Write($r.bytes, 0, $r.bytes.Length) }
    $ns.Flush()
}

function Pump-Server {
    $l = $Srv.listener
    if (-not $l) { return }
    while ($l.Pending()) {
        $c = $l.AcceptTcpClient()
        [void]$Srv.conns.Add([pscustomobject]@{ c = $c; buf = (New-Object System.IO.MemoryStream); t = (Get-Date); hold = $false; holdAt = $null })
    }
    foreach ($k in @($Srv.conns)) {
        $done = $false
        try {
            $ns = $k.c.GetStream()
            if ($k.hold) {
                $Bridge.lastSeen = Get-Date
                $cmd = Pop-BridgeCmd
                if ($cmd) { Send-Resp $ns (Json-Resp $cmd); $done = $true }
                elseif (((Get-Date) - $k.holdAt).TotalSeconds -gt 20) { Send-Resp $ns (Json-Resp @{ cmd = $null }); $done = $true }
                if ($done) { try { $k.c.Close() } catch {}; [void]$Srv.conns.Remove($k) }
                continue
            }
            while ($k.c.Available -gt 0) {
                $b = New-Object byte[] ([Math]::Min(65536, $k.c.Available))
                $n = $ns.Read($b, 0, $b.Length)
                if ($n -le 0) { break }
                $k.buf.Write($b, 0, $n)
            }
            if ($k.buf.Length -gt 0) {
                $req = Try-ParseRequest $k.buf
                if ($req) {
                    $resp = if ($req.bad) { Text-Resp 400 'bad request' } else { Route-Request $req }
                    if ($resp.hold) { $k.hold = $true; $k.holdAt = Get-Date }
                    else { Send-Resp $ns $resp; $done = $true }
                }
            }
            if (-not $done -and ((Get-Date) - $k.t).TotalSeconds -gt 15) { $done = $true }
        } catch {
            # 브라우저가 먼저 연결을 끊은 경우는 정상 상황이라 기록하지 않음
            $m = "$_"
            if ($m -notmatch 'NetworkStream|IOException|연결|connection') { Write-Log "수첩 서버 오류: $m $($_.InvocationInfo.PositionMessage)" }
            $done = $true
        }
        if ($done) { try { $k.c.Close() } catch {}; [void]$Srv.conns.Remove($k) }
    }
}

$Mime = @{ '.html' = 'text/html; charset=utf-8'; '.png' = 'image/png'; '.css' = 'text/css; charset=utf-8'; '.js' = 'text/javascript; charset=utf-8' }
function Route-Request($req) {
    $hostOk = $req.headers['host'] -in @("127.0.0.1:$($Srv.port)", "localhost:$($Srv.port)")
    if (-not $hostOk) { return Text-Resp 403 'forbidden' }
    $path = $req.path
    if ($req.method -eq 'GET' -and ($path -in @('/', '/index.html', '/quick', '/bridge'))) {
        return New-Resp 200 $Mime['.html'] ([System.IO.File]::ReadAllBytes((Join-Path $UiDir 'index.html')))
    }
    if ($req.method -eq 'GET' -and $path -match '^/img/([a-z0-9]+)\.png$') {
        $fx = Join-Path $SpriteDir ($Matches[1] + '.png')
        if (Test-Path $fx) { return New-Resp 200 $Mime['.png'] ([System.IO.File]::ReadAllBytes($fx)) }
        return Text-Resp 404 'not found'
    }
    if ($req.method -eq 'GET' -and $path -match '^/shot/(\d{8}_\d{6})\.png$') {
        if ($req.query -ne ('k=' + $Srv.key)) { return Text-Resp 403 'forbidden' }
        $fx = Join-Path $ShotDir ($Matches[1] + '.png')
        if (Test-Path $fx) { return New-Resp 200 $Mime['.png'] ([System.IO.File]::ReadAllBytes($fx)) }
        return Text-Resp 404 'not found'
    }
    if ($path -like '/api/*') {
        if ($req.headers['x-omoki-key'] -ne $Srv.key) { return Text-Resp 403 'forbidden' }
        $j = $null
        if ($req.body) { try { $j = $req.body | ConvertFrom-Json } catch { return Text-Resp 400 'bad json' } }
        try {
            $out = Invoke-Api $path $j
            if ($out -is [hashtable] -and $out.__hold) { return @{ hold = $true } }
            return (Json-Resp $out)
        }
        catch { Write-Log "API 오류 ${path}: $_ $($_.InvocationInfo.PositionMessage)"; return Json-Resp @{ ok = $false; message = '처리 중 오류가 났어요.' } }
    }
    return Text-Resp 404 'not found'
}

function Get-DayLabel([datetime]$d) {
    $dd = ($d.Date - (Get-Date).Date).Days
    $base = '{0}월 {1}일 {2}요일' -f $d.Month, $d.Day, $WeekKo[[int]$d.DayOfWeek]
    switch ($dd) { 0 { return "오늘 · $base" } 1 { return "내일 · $base" } default { return $base } }
}

function Get-UiState([string]$mode) {
    $now = Get-Date; $today = $now.Date
    if ($mode -eq 'quick') {
        $UI.lastQuickPing = $now
        $qx = @{ ok = $true; toast = $UI.toast; qcmd = $UI.qcmd; qtail = $UI.qtail; uiVer = [string](Get-Item (Join-Path $UiDir 'index.html')).LastWriteTimeUtc.Ticks; settings = @{ hotkey = [string]$Cfg.hotkey } }
        $UI.qcmd = $null
        return $qx
    }
    if ($mode -eq 'widget') { return Get-WidgetState }
    if ($mode -eq 'note') { return Get-NoteState ([string]$j.id) }
    $UI.lastPing = $now
    $evs = @($S.events | Where-Object { $_.end -gt $today } | ForEach-Object {
        $day = if ($_.allDay) { $_.start.Date } else { $_.start.Date }
        if ($day -lt $today) { $day = $today }
        @{ id = $_.id; title = $_.title; location = $_.location; allDay = [bool]$_.allDay
           day = $day.ToString('yyyy-MM-dd', $Inv); dayLabel = (Get-DayLabel $day)
           time = $_.start.ToString('HH:mm'); endTime = $_.end.ToString('HH:mm')
           past = [bool]((-not $_.allDay) -and $_.end -lt $now)
           startsIn = [int][Math]::Ceiling(($_.start - $now).TotalMinutes) }
    })
    $sorted = @($Todos | Sort-Object @{ Expression = { [array]::IndexOf($GroupOrder, (Get-TodoGroup $_)) } }, @{ Expression = { -not $_.pri } }, @{ Expression = { if ($_.due) { $_.due } else { [datetime]::MaxValue } } }, @{ Expression = { $_.created } })
    $tds = @($sorted | ForEach-Object {
        $mleft = if ($_.due) { ($_.due - $now).TotalMinutes } else { 99999 }
        @{ id = $_.id; title = $_.title; when = (Format-When $_.due $_.hasTime); group = (Get-TodoGroup $_); done = [bool]$_.done
           pri = [bool]$_.pri; rep = (Format-Rep $_.rep); remind = [bool]$_.remind; soon = [bool]((-not $_.done) -and $_.hasTime -and $mleft -ge 0 -and $mleft -le 60) } })
    $mms = @($Memos | ForEach-Object { @{ id = $_.id; text = $_.text; created = $_.created.ToString('M월 d일 HH:mm'); img = [string]$_.img } })
    $mails = @($S.mails | ForEach-Object {
        $tm = if ($_.date.Date -eq $today) { $_.date.ToString('HH:mm') } else { $_.date.ToString('M/d') }
        @{ id = $_.id; subject = $_.subject; from = $_.from; time = $tm } })
    $st = @{
        ok = $true
        dateLabel = ('{0}월 {1}일 {2}요일' -f $now.Month, $now.Day, $WeekKo[[int]$now.DayOfWeek])
        today = $today.ToString('yyyy-MM-dd', $Inv)
        gas = @{ ready = [bool](Test-GasReady); url = [string]$Cfg.gasUrl; syncing = [bool]$S.syncing; needAuth = [bool]$Bridge.loginWarned
                 account = [string]$Cfg.account; accountName = [string]$Cfg.accountName; accountEmail = [string]$Cfg.accountEmail; loginOpen = [bool]($null -ne $Login.form -and -not $Login.done); loginErr = $(if ($Login.err) { $Login.err.Substring(10) } else { '' })
                 error = $(if ($S.syncError) { [string]$S.syncError } else { $null })
                 lastSync = $(if ($S.lastSync) { $S.lastSync.ToString('HH:mm') } else { $null }) }
        settings = (Get-SettingsState)
        events = $evs; todos = $tds; memos = $mms
        mail = @{ unread = [int]$S.unread; items = $mails }
        adding = [bool]$UI.adding
        uiVer = [string](Get-Item (Join-Path $UiDir 'index.html')).LastWriteTimeUtc.Ticks
        toast = $UI.toast; nav = $UI.nav; prefill = $UI.prefill
        wx = (Get-WxState); quiet = (Get-QuietReason)
        focus = @{ on = [bool]$F.on; mode = [string]$F.mode; left = $(if ($F.on) { [int][Math]::Max(0, ($F.endAt - $now).TotalSeconds) } else { 0 }); min = [int]$F.min
                   today = @($Journal | Where-Object { $_.type -eq 'focus' -and $_.at.Date -eq $today }).Count }
        pc = @{ bat = $PC.bat; plugged = [bool]$PC.plugged; net = [bool]$PC.net
                diskFree = $(if ($PC.diskFree) { [Math]::Round($PC.diskFree / 1GB, 1) } else { $null })
                diskPct = $(if ($PC.diskTotal) { [int](100 * $PC.diskFree / $PC.diskTotal) } else { $null }) }
        links = @($Links | ForEach-Object { @{ id = $_.id; name = $_.name; target = $_.target } })
        snips = @($Snips | ForEach-Object { @{ id = $_.id; name = $_.name; text = $_.text } })
        clips = @($Clip.items | ForEach-Object { @{ id = $_.id; text = $(if ($_.text.Length -gt 400) { $_.text.Substring(0, 400) + '…' } else { $_.text }); at = $_.at.ToString('HH:mm') } })
        bond = (Get-Bond ([int]$Cfg.affection)); affection = [int]$Cfg.affection
        version = $AppVersion
        update = @{ status = [string]$Upd.status; latest = [string]$Upd.latest; busy = [bool]($Upd.checking -or $Upd.job)
                    lastCheck = $(if ($Upd.lastCheck) { $Upd.lastCheck.ToString('M/d HH:mm') } else { '' }) }
    }
    $UI.nav = $null; $UI.prefill = $null
    return $st
}

function Get-SettingsState {
    return @{ leadMin = [int]$Cfg.leadMin; syncMin = [int]$Cfg.syncMin; mailAlert = [bool]$Cfg.mailAlert
              wander = [bool]$Cfg.wander; chatter = [bool]$Cfg.chatter; sound = [bool]$Cfg.sound; widgetOn = [bool]$Cfg.widgetOn; startup = [bool](Test-Path $StartupLink); hotkey = [string]$Cfg.hotkey
              dndMeeting = [bool]$Cfg.dndMeeting; dndFrom = [string]$Cfg.dndFrom; dndTo = [string]$Cfg.dndTo
              briefTime = [string]$Cfg.briefTime; wrapTime = [string]$Cfg.wrapTime; wrapOn = [bool]$Cfg.wrapOn; lunchTime = [string]$Cfg.lunchTime; lunchOn = [bool]$Cfg.lunchOn
              stretchMin = [int]$Cfg.stretchMin; waterMin = [int]$Cfg.waterMin; eyeMin = [int]$Cfg.eyeMin; focusMin = [int]$Cfg.focusMin; breakMin = [int]$Cfg.breakMin
              city = [string]$Cfg.city; weatherOn = [bool]$Cfg.weatherOn; pcAlert = [bool]$Cfg.pcAlert; clipHistory = [bool]$Cfg.clipHistory; snipPaste = [bool]$Cfg.snipPaste
              seasonal = [bool]$Cfg.seasonal; scale = [double]$Cfg.scale; opacity = [double]$Cfg.opacity
              autoUpdate = [bool]$Cfg.autoUpdate; onboarded = [bool]$Cfg.onboarded }
}
function Get-WxState {
    if (-not $Cfg.weatherOn) { return @{ on = $false } }
    $c = $Wx.cur
    if (-not $c) { return @{ on = $true; ready = $false; err = $Wx.err; city = [string]$Cfg.city } }
    return @{ on = $true; ready = $true; city = [string]$Cfg.city; text = (Wx-Text $c.code); temp = [int][Math]::Round($c.temp); feel = [int][Math]::Round($c.feel)
              max = [int][Math]::Round($c.max); min = [int][Math]::Round($c.min); rain = [int]$c.rain
              pm10 = (Pm-Grade $Wx.pm10 $false); pm25 = (Pm-Grade $Wx.pm25 $true); tomorrow = (Get-WeatherLine $true)
              at = $(if ($Wx.at) { $Wx.at.ToString('HH:mm') } else { '' }); err = $Wx.err }
}
function Find-ById($list, [string]$id) { foreach ($x in $list) { if ($x.id -eq $id) { return $x } }; return $null }
function Invoke-Api([string]$path, $j) {
    if ($path -notin @('/api/state', '/api/bridge/wait', '/api/bridge/result', '/api/quickmetrics', '/api/parse')) { Touch-Use }
    switch ($path) {
        '/api/state' { return Get-UiState ([string]$j.mode) }
        '/api/voice' {
            if ($j.on) {
                $UI.listening = $true
                if (-not $qf.Visible) { Show-Bubble '듣고 있어요...' 0 }
                if ($S.state -notin @('drag','fall')) { $S.state = 'alert'; $S.wait = 25 * 30; $S.anim = 0 }
            } else {
                if ($UI.listening -and $blabel.Text -eq '듣고 있어요...') { $bubble.Hide(); $S.bubbleT = 0 }
                $UI.listening = $false
                if ($S.state -eq 'alert') { $S.wait = 1 }
            }
            return @{ ok = $true }
        }
        '/api/show' { Open-Notebook ''; return @{ ok = $true } }
        '/api/quickhide' { Hide-Quick; return @{ ok = $true } }
        '/api/slash' { $ax = Get-Ast; return @{ ok = $true; items = @($ax.slash | Where-Object { [string]$_.p -ne 'and' }); snips = @($Snips | ForEach-Object { [string]$_.name }) } }
        '/api/nbclose' { Hide-Notebook; return @{ ok = $true } }
        '/api/voicetype' { $UI.vtAt = (Get-Date).AddMilliseconds(200); return @{ ok = $true } }
        '/api/quickmetrics' {
            if ([int]$j.cap -gt 0 -and [int]$j.cap -lt 80) { $UI.qm = @{ cap = [int]$j.cap; side = [int]$j.side } }
            return @{ ok = $true }
        }
        '/api/bridge/wait' {
            if ([string]$j.s -ne $Bridge.session) { return @{ cmd = 'close' } }
            $Bridge.lastSeen = Get-Date
            $cmd = Pop-BridgeCmd
            if ($cmd) { return $cmd }
            return @{ __hold = $true }
        }
        '/api/bridge/result' {
            if ([string]$j.s -ne $Bridge.session) { return @{ ok = $false } }
            $Bridge.lastSeen = Get-Date
            $id = [string]$j.id
            $fx = $Bridge.inflight[$id]
            if ($fx) {
                $Bridge.inflight.Remove($id)
                Handle-GasResult $fx.kind $fx.ctx @{ ok = [bool]$j.ok; data = $j.data; code = [string]$j.code; error = [string]$j.error }
            }
            return @{ ok = $true }
        }
        '/api/parse' {
            $text = [string]$j.text
            $a = Get-QuickAction $text
            if ($a) { return @{ ok = $true; kind = 'action'; action = [string]$a.label; atype = [string]$a.type } }
            $kind = Guess-Kind $text (Parse-When $text)
            $p = Parse-Todo $text
            if ($kind -eq 'event') { $pw = Parse-When $text; return @{ ok = $true; kind = $kind; when = (Format-When $pw.due $pw.hasTime); title = $pw.title } }
            return @{ ok = $true; kind = $kind; when = (Format-When $p.due $p.hasTime); title = $p.title; rep = (Format-Rep $p.rep); pri = [bool]$p.pri; remind = [bool]$p.remind }
        }
        '/api/quick' {
            $text = ([string]$j.text).Trim()
            if (-not $text) { return @{ ok = $false } }
            $kind = [string]$j.kind
            if ($kind -notin @('todo','event','memo')) {
                $a = Get-QuickAction $text
                if ($a) { $r = Run-QuickAction $a $true; return @{ ok = (-not $r.fail); message = [string]$r.message } }
                $kind = Guess-Kind $text (Parse-When $text)
            }
            switch ($kind) {
                'memo' { Play-Chirp 'done'; return @{ ok = $true; message = (Add-Memo $text) } }
                'event' {
                    $p = Parse-When $text
                    if ($p.due -and $p.hasTime) { return @{ ok = $true; message = (Add-CalendarEvent $p.title $p.due 60 $false '') } }
                    $form = @{ title = $p.title }
                    if ($p.due) { $form.date = $p.due.ToString('yyyy-MM-dd', $Inv) }
                    return @{ ok = $true; message = '시작 시각을 골라 주세요'; form = $form }
                }
                default { Play-Chirp 'done'; return @{ ok = $true; message = (Add-Todo $text) } }
            }
        }
        '/api/todo' {
            $op = [string]$j.op; $id = [string]$j.id
            switch ($op) {
                'toggle' {
                    $t = $Todos | Where-Object { $_.id -eq $id } | Select-Object -First 1
                    if (-not $t) { return @{ ok = $false } }
                    $nextWhen = $null
                    if (-not $t.done) { $nextWhen = Complete-Todo $t; Play-Chirp 'done' }
                    else { $t.done = $false; $t.doneAt = $null; Remove-Journal 'done' $t.id }
                    Save-Todos
                    if ($t.done) {
                        $left = @($Todos | Where-Object { -not $_.done -and $_.due -and $_.due.Date -le (Get-Date).Date }).Count
                        $msg = if ($left -eq 0) { '오늘 할 일 끝! 삐요삐요~' } else { "잘했어요! 오늘 남은 할 일 ${left}개" }
                        if ($nextWhen) { $msg += " · 다음 반복: $nextWhen" }
                        Show-Bubble $msg 3; Start-Alert 30
                        return @{ ok = $true; message = $msg }
                    }
                    return @{ ok = $true }
                }
                'delete' {
                    $t = $Todos | Where-Object { $_.id -eq $id } | Select-Object -First 1
                    if ($t) { [void]$Todos.Remove($t); Save-Todos }
                    return @{ ok = $true; message = '삭제했어요' }
                }
                'push' { return @{ ok = $true; message = (Push-Overdue) } }
                'snooze' {
                    $t = Find-ById $Todos $id
                    if (-not $t) { return @{ ok = $false } }
                    $w = Snooze-Todo $t ([string]$j.to)
                    Save-Todos
                    return @{ ok = $true; message = "$w 로 미뤘어요" }
                }
                'pri' {
                    $t = Find-ById $Todos $id
                    if (-not $t) { return @{ ok = $false } }
                    $t.pri = -not $t.pri; Save-Todos
                    return @{ ok = $true; message = $(if ($t.pri) { '중요 표시했어요' } else { '중요 표시를 뺐어요' }) }
                }
                'clean' {
                    $done = @($Todos | Where-Object { $_.done })
                    foreach ($t in $done) { [void]$Todos.Remove($t) }
                    Save-Todos
                    return @{ ok = $true; message = ("완료한 할 일 {0}개를 정리했어요" -f $done.Count) }
                }
            }
            return @{ ok = $false }
        }
        '/api/memo' {
            $op = [string]$j.op; $id = [string]$j.id
            $m = $Memos | Where-Object { $_.id -eq $id } | Select-Object -First 1
            switch ($op) {
                'add' { return @{ ok = $true; message = (Add-Memo ('메모: ' + [string]$j.text)) } }
                'delete' {
                    if ($m) {
                        [void]$Memos.Remove($m); Save-Memos
                        if ($m.img) { $fx = Join-Path $ShotDir ($m.img + '.png'); if (Test-Path $fx) { Remove-Item $fx -Force -ErrorAction SilentlyContinue } }
                    }
                    return @{ ok = $true; message = '삭제했어요' }
                }
                'capture' { Start-Capture; return @{ ok = $true } }
                'openimg' { if ($m -and $m.img) { $fx = Join-Path $ShotDir ($m.img + '.png'); if (Test-Path $fx) { Start-Process $fx } }; return @{ ok = $true } }
                'copyimg' {
                    if ($m -and $m.img) {
                        $fx = Join-Path $ShotDir ($m.img + '.png')
                        if (Test-Path $fx) { $im = [System.Drawing.Image]::FromFile($fx); try { [System.Windows.Forms.Clipboard]::SetImage($im); $Clip.seq = [OmokiSys]::GetClipboardSequenceNumber() } finally { $im.Dispose() }; return @{ ok = $true; message = '이미지를 복사했어요' } }
                    }
                    return @{ ok = $false; message = '이미지를 찾지 못했어요' }
                }
                'totodo' { if ($m) { [void]$Memos.Remove($m); Save-Memos; return @{ ok = $true; message = (Add-Todo $m.text) } }; return @{ ok = $false } }
                'copy' { if ($m) { [System.Windows.Forms.Clipboard]::SetText($m.text) }; return @{ ok = $true; message = '복사했어요' } }
            }
            return @{ ok = $false }
        }
        '/api/event' {
            $title = ([string]$j.title).Trim()
            if (-not $title) { return @{ ok = $false; message = '제목을 적어 주세요' } }
            try { $d = [datetime]::ParseExact([string]$j.date, 'yyyy-MM-dd', $Inv) } catch { return @{ ok = $false; message = '날짜를 골라 주세요' } }
            $mins = [int]$j.minutes
            if ($mins -eq 0) { return @{ ok = $true; message = (Add-CalendarEvent $title $d 0 $true ([string]$j.location)) } }
            try { $tm = [datetime]::ParseExact([string]$j.time, 'HH:mm', $Inv) } catch { return @{ ok = $false; message = '시작 시각을 골라 주세요' } }
            $start = $d.AddHours($tm.Hour).AddMinutes($tm.Minute)
            return @{ ok = $true; message = (Add-CalendarEvent $title $start $mins $false ([string]$j.location)) }
        }
        '/api/settings' {
            $msg = $null
            foreach ($k in @('leadMin','syncMin')) {
                if ($null -ne $j.$k) { $v = [int]$j.$k; if ($k -eq 'leadMin') { $v = [Math]::Max(1, [Math]::Min(120, $v)) } else { $v = [Math]::Max(1, [Math]::Min(60, $v)) }; $Cfg[$k] = $v; $msg = '저장했어요' }
            }
            if ($j.hotkey -in @('win','ctrlalt')) {
                $Cfg.hotkey = [string]$j.hotkey
                Set-HotkeyMode
                $msg = $(if ($Cfg.hotkey -eq 'win') { '단축키를 Win + Space 로 바꿨어요' } else { '단축키를 Ctrl + Alt + Space 로 바꿨어요' })
            }
            foreach ($k in @('mailAlert','wander','chatter','sound')) {
                if ($null -ne $j.$k) { $Cfg[$k] = [bool]$j.$k; $msg = '저장했어요' }
            }
            if (-not $Cfg.wander -and $S.state -in @('walk','fly')) { $S.state = 'idle'; $S.wait = 200 }
            $miWander.Checked = [bool]$Cfg.wander; $miChatter.Checked = [bool]$Cfg.chatter
            foreach ($k in @('dndMeeting','wrapOn','lunchOn','weatherOn','pcAlert','clipHistory','snipPaste','seasonal','autoUpdate','onboarded')) {
                if ($null -ne $j.$k) { $Cfg[$k] = [bool]$j.$k; $msg = '저장했어요' }
            }
            if ($null -ne $j.clipHistory -and -not $Cfg.clipHistory) { $Clip.items.Clear() }
            if ($null -ne $j.seasonal) { Apply-Look }
            $lims = @{ stretchMin = @(0, 240); waterMin = @(0, 240); eyeMin = @(0, 120); focusMin = @(5, 120); breakMin = @(1, 60) }
            foreach ($k in $lims.Keys) {
                if ($null -ne $j.$k) { $Cfg[$k] = [Math]::Max($lims[$k][0], [Math]::Min($lims[$k][1], [int]$j.$k)); $msg = '저장했어요'; if ($k -match '^(stretch|water|eye)Min$') { $Hl[$k -replace 'Min$', ''] = (Get-Date).AddMinutes([Math]::Max(1, [int]$Cfg[$k])) } }
            }
            foreach ($k in @('briefTime','wrapTime','lunchTime','dndFrom','dndTo')) {
                if ($null -ne $j.$k) {
                    $v = ([string]$j.$k).Trim()
                    if ($v -and $v -notmatch '^\d{1,2}:\d{2}$') { return @{ ok = $false; message = '시간은 09:00 처럼 적어 주세요' } }
                    $Cfg[$k] = $v; $msg = '저장했어요'
                }
            }
            if ($null -ne $j.city) {
                $c = ([string]$j.city).Trim()
                if ($c -and $c.Length -le 30) { $Cfg.city = $c; $Cfg.geoCity = ''; $Cfg.lat = $null; $Wx.cur = $null; $Wx.err = $null; $Wx.nextTry = Get-Date; $msg = "날씨 지역을 '$c'(으)로 바꿨어요" }
            }
            if ($null -ne $j.scale -or $null -ne $j.opacity) {
                if ($null -ne $j.scale) { $Cfg.scale = [Math]::Max(0.5, [Math]::Min(1.6, [double]$j.scale)) }
                if ($null -ne $j.opacity) { $Cfg.opacity = [Math]::Max(0.3, [Math]::Min(1.0, [double]$j.opacity)) }
                Apply-Look; $msg = '오목이 모습을 바꿨어요'
            }
            if ($null -ne $j.widgetOn) { if ($j.widgetOn) { Show-Widget; $msg = '바탕화면 메모를 띄웠어요' } else { Hide-Widget; $msg = '바탕화면 메모를 숨겼어요' } }
            if ($null -ne $j.startup) { Set-Startup ([bool]$j.startup); $miStartup.Checked = (Test-Path $StartupLink); $msg = $(if ($j.startup) { '자동 실행을 켰어요' } else { '자동 실행을 껐어요' }) }
            if ($null -ne $j.gasUrl) {
                $url = ([string]$j.gasUrl).Trim()
                if ($url -and $url -notmatch '^https://script\.google\.com/.+/exec$') {
                    Save-Settings
                    return @{ ok = $false; message = "웹앱 주소는 https://script.google.com/ 으로 시작하고 /exec 로 끝나야 해요." }
                }
                $Cfg.gasUrl = $url
                Save-Settings
                if (-not $url) { $S.syncError = $null; return @{ ok = $true; message = '구글 연동을 껐어요' } }
                $S.syncing = $false; $S.syncError = $null; $Bridge.loginWarned = $false
                Start-Sync
                return @{ ok = $true; message = '연결 주소를 바꿨어요' }
            }
            Save-Settings
            return @{ ok = $true; message = $msg }
        }
        '/api/focus' {
            if ([string]$j.op -eq 'stop') { Stop-Focus; return @{ ok = $true; message = '집중 타이머를 껐어요' } }
            Start-Focus ([int]$j.min); return @{ ok = $true; message = ('{0}분 집중 시작!' -f $F.min) }
        }
        '/api/dnd' { return @{ ok = $true; message = (Set-Dnd ([string]$j.op) ([int]$j.min)) } }
        '/api/link' {
            switch ([string]$j.op) {
                'add' {
                    $n = ([string]$j.name).Trim(); $tg = ([string]$j.target).Trim().Trim('"')
                    if (-not $n -or -not $tg) { return @{ ok = $false; message = '이름과 주소(경로)를 적어 주세요' } }
                    $old = @($Links | Where-Object { (Norm $_.name) -eq (Norm $n) }); foreach ($o in $old) { [void]$Links.Remove($o) }
                    [void]$Links.Add([pscustomobject]@{ id = [guid]::NewGuid().ToString('N'); name = $n; target = $tg }); Save-Links
                    return @{ ok = $true; message = "바로가기 '$n' 추가했어요 · Win+Space 에서 /$n" }
                }
                'delete' { $x = Find-ById $Links ([string]$j.id); if ($x) { [void]$Links.Remove($x); Save-Links }; return @{ ok = $true; message = '삭제했어요' } }
                'open' { $x = Find-ById $Links ([string]$j.id); if ($x) { try { Open-Target $x.target; return @{ ok = $true } } catch { return @{ ok = $false; message = '열지 못했어요. 주소나 경로를 확인해 주세요.' } } }; return @{ ok = $false } }
            }
            return @{ ok = $false }
        }
        '/api/snip' {
            switch ([string]$j.op) {
                'add' {
                    $n = ([string]$j.name).Trim(); $tx = [string]$j.text
                    if (-not $n -or -not $tx.Trim()) { return @{ ok = $false; message = '이름과 내용을 적어 주세요' } }
                    $old = @($Snips | Where-Object { (Norm $_.name) -eq (Norm $n) }); foreach ($o in $old) { [void]$Snips.Remove($o) }
                    [void]$Snips.Add([pscustomobject]@{ id = [guid]::NewGuid().ToString('N'); name = $n; text = $tx }); Save-Snips
                    return @{ ok = $true; message = "상용구 '$n' 저장했어요 · Win+Space 에서 /$n" }
                }
                'delete' { $x = Find-ById $Snips ([string]$j.id); if ($x) { [void]$Snips.Remove($x); Save-Snips }; return @{ ok = $true; message = '삭제했어요' } }
                'copy' { $x = Find-ById $Snips ([string]$j.id); if ($x -and (Set-Clip (Expand-Snip $x.text))) { return @{ ok = $true; message = '복사했어요 (Ctrl+V)' } }; return @{ ok = $false } }
            }
            return @{ ok = $false }
        }
        '/api/clip' {
            $x = Find-ById $Clip.items ([string]$j.id)
            switch ([string]$j.op) {
                'copy' { if ($x -and (Set-Clip $x.text)) { return @{ ok = $true; message = '복사했어요' } }; return @{ ok = $false } }
                'delete' { if ($x) { [void]$Clip.items.Remove($x) }; return @{ ok = $true } }
                'memo' { if ($x) { return @{ ok = $true; message = (Add-Memo ('메모: ' + $x.text)) } }; return @{ ok = $false } }
                'clear' { $Clip.items.Clear(); return @{ ok = $true; message = '클립보드 기록을 지웠어요' } }
            }
            return @{ ok = $false }
        }
        '/api/log' {
            switch ([string]$j.op) {
                'copyMonth' { if (Set-Clip (Get-MonthText)) { return @{ ok = $true; message = '이번 달 업무일지를 복사했어요' } }; return @{ ok = $false } }
                'export' {
                    try {
                        $dl = Join-Path $env:USERPROFILE 'Downloads'
                        $zip = New-Backup $dl $true
                        Start-Process 'explorer.exe' ('/select,"' + $zip + '"')
                        return @{ ok = $true; message = ('다운로드 폴더에 저장했어요 · ' + (Split-Path $zip -Leaf)) }
                    } catch { Write-Log "내보내기 실패: $_"; return @{ ok = $false; message = '내보내기에 실패했어요' } }
                }
                'folder' { Start-Process 'explorer.exe' $DataDir; return @{ ok = $true } }
            }
            return Get-LogData
        }
        '/api/update' { Start-UpdateCheck $true; return @{ ok = $true; message = '새 버전이 있는지 확인할게요' } }
        '/api/weather' { $Wx.nextTry = Get-Date; $Wx.err = $null; return @{ ok = $true; message = '날씨를 새로 받아올게요' } }
        '/api/pad' { Save-Pad ([string]$j.text); return @{ ok = $true } }
        '/api/note' {
            $nid = [string]$j.id
            switch ([string]$j.op) {
                'new' { return @{ ok = $true; id = (New-Note) } }
                'open' { [void](Show-Note $nid) }
                'close' { Close-Note $nid }
                'toggle' { $nf = $script:NoteForms[$nid]; if ($nf -and $nf.Visible) { Close-Note $nid } else { [void](Show-Note $nid) } }
                'delete' { Remove-Note $nid }
                'save' { Save-NoteText $nid ([string]$j.text) }
                'fold' { $nf = $script:NoteForms[$nid]; if ($nf) { $nf.ToggleFold() } }
                'mode' { Set-NoteMode $nid ([string]$j.mode); $nn = Find-Note $nid; return @{ ok = $true; mode = $(if ($nn) { [string]$nn.mode } else { 'desk' }) } }
            }
            return @{ ok = $true }
        }
        '/api/widget' {
            switch ([string]$j.op) {
                'show' { Show-Widget } 'hide' { Hide-Widget } 'toggle' { Toggle-Widget }
                'mode' { Set-WidgetMode ([string]$j.mode) }
                'fold' { if ($script:WgForm) { $script:WgForm.ToggleFold() } }
            }
            return @{ ok = $true; mode = [string]$Cfg.widgetMode; on = [bool]$Cfg.widgetOn }
        }
        '/api/account' {
            switch ([string]$j.op) {
                'login' { return (Open-LoginWindow ([string]$j.id) $false) }
                'loginBrowser' { return (Open-LoginWindow ([string]$j.id) $true) }
                'logout' { Sign-Out; return @{ ok = $true; message = '로그아웃했어요' } }
            }
            return @{ ok = $false }
        }
        '/api/sync' {
            if (-not (Test-GasReady)) { $UI.nav = 'set'; return @{ ok = $true; message = '설정 탭에서 로그인해 주세요' } }
            $S.syncing = $false; Start-Sync
            return @{ ok = $true; message = '일정이랑 메일 확인해 볼게요' }
        }
        '/api/open' {
            switch ([string]$j.what) {
                'gmail' { Start-Process 'https://mail.google.com/mail/#inbox' }
                'mail' { $id = [string]$j.id; if ($id -match '^[0-9a-zA-Z]+$') { Start-Process ('https://mail.google.com/mail/#inbox/' + $id) } }
                'calendar' { Start-Process 'https://calendar.google.com/' }
                'gasauth' { Open-GasAuth; return @{ ok = $true; message = '열린 창에서 회사 계정으로 로그인하고 [허용]을 눌러 주세요' } }
                'notebook-event' {
                    $fx = @{ title = [string]$j.form.title }
                    if ($j.form.date) { $fx.date = [string]$j.form.date }
                    $UI.prefill = $fx
                    Open-Notebook 'event'
                }
            }
            return @{ ok = $true }
        }
    }
    return @{ ok = $false; message = '알 수 없는 요청' }
}

# --- 수첩 창 열기 ---
Add-Type -AssemblyName Microsoft.VisualBasic
function Find-Edge {
    # 크롬(평소 로그인된 브라우저) 우선, 없으면 엣지
    foreach ($p in @("$env:ProgramFiles\Google\Chrome\Application\chrome.exe", "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe", "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe",
                     "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe", "$env:LOCALAPPDATA\Microsoft\Edge\Application\msedge.exe")) {
        if ($p -and (Test-Path $p)) { return $p }
    }
    return $null
}
function Get-NbHwndChrome {
    if ([OmokiWin]::Alive($UI.nbHwnd)) { return $UI.nbHwnd }
    $h = [OmokiWin]::FindByTitle('오목이 수첩')
    if ($h -ne [IntPtr]::Zero) { $UI.nbHwnd = $h }
    return $h
}
# 오목이가 켜질 때 수첩을 미리 만들어 숨겨 둠
function Prepare-NotebookChrome {
    if ([OmokiWin]::Alive((Get-NbHwndChrome))) { return }
    $edge = Find-Edge
    if (-not $edge) { return }
    $url = "http://127.0.0.1:$($Srv.port)/?k=$($Srv.key)"
    $wa = Get-WorkArea
    $UI.nbHideUntil = (Get-Date).AddSeconds(25)
    $UI.nbPreparedAt = Get-Date
    try { Start-Process -FilePath $edge -ArgumentList @("--app=$url", '--window-size=440,720', "--window-position=$($wa.Right - 452),$([Math]::Max($wa.Top, $wa.Bottom - 732))", '--no-first-run', '--disable-features=Translate') }
    catch { Write-Log "수첩 준비 실패: $_" }
}
function Open-NotebookChrome([string]$tab = '') {
    if ($tab) { $UI.nav = $tab }
    $h = Get-NbHwndChrome
    if ([OmokiWin]::Alive($h)) {
        $UI.nbHideUntil = [datetime]::MinValue
        try { [void][OmokiWin]::PlaceBottomRightHwnd($h, $form.Handle, 440, 720, 12) } catch { }
        [OmokiWin]::ShowFront($h)
        return
    }
    # 아직 준비 전이면 만들고, 뜨는 대로 보여주기
    $UI.nbOpenWhenReady = $true
    if (((Get-Date) - $UI.nbPreparedAt).TotalSeconds -gt 8) { Prepare-NotebookChrome }
    $UI.nbHideUntil = [datetime]::MinValue
}
function Hide-NotebookChrome { $h = Get-NbHwnd; if ([OmokiWin]::Alive($h)) { [OmokiWin]::Hide($h) } }
function Toggle-NotebookChrome {
    $h = Get-NbHwndChrome
    if ([OmokiWin]::Visible($h) -and [OmokiWin]::IsFront($h)) { Hide-NotebookChrome } else { Open-NotebookChrome '' }
}
function Check-NotebookChrome {
    $h = Get-NbHwndChrome
    if (-not [OmokiWin]::Alive($h)) {
        if (((Get-Date) - $UI.nbPreparedAt).TotalSeconds -gt 60) { Prepare-NotebookChrome }
        return
    }
    if ($UI.nbOpenWhenReady) { $UI.nbOpenWhenReady = $false; Open-NotebookChrome ''; return }
    if ((Get-Date) -lt $UI.nbHideUntil -and [OmokiWin]::Visible($h)) {
        try { [void][OmokiWin]::PlaceBottomRightHwnd($h, $form.Handle, 440, 720, 12) } catch { }
        [OmokiWin]::Hide($h); $UI.nbHideUntil = [datetime]::MinValue
    }
}


# --- 수첩 창: 오목이 안에 띄우는 WebView2 창 (제목줄 없음). 안 되면 크롬 앱 창으로 대체 ---
$WvDir = Join-Path $PSScriptRoot 'lib'
$script:NbForm = $null; $script:NbWv = $null; $script:UseWv = $false
if (-not ('OmokiNotebookForm' -as [type])) {
    Add-Type -ReferencedAssemblies System.Windows.Forms, System.Drawing -IgnoreWarnings -WarningAction SilentlyContinue -TypeDefinition @'
using System.Windows.Forms;
public class OmokiNotebookForm : Form {
    protected override CreateParams CreateParams {
        get { CreateParams cp = base.CreateParams; cp.ClassStyle |= 0x20000; cp.ExStyle |= 0x80; return cp; }   // 그림자, Alt+Tab 숨김
    }
}
'@
}
$script:WvLoaded = $null
function Load-WebView2 {
    if ($null -ne $script:WvLoaded) { return $script:WvLoaded }
    try {
        Add-Type -Path (Join-Path $WvDir 'Microsoft.Web.WebView2.Core.dll')
        Add-Type -Path (Join-Path $WvDir 'Microsoft.Web.WebView2.WinForms.dll')
        $arch = if ([Environment]::Is64BitProcess) { 'win-x64' } else { 'win-x86' }
        [Microsoft.Web.WebView2.Core.CoreWebView2Environment]::SetLoaderDllFolderPath((Join-Path $WvDir "runtimes\$arch\native"))
        $ver = [Microsoft.Web.WebView2.Core.CoreWebView2Environment]::GetAvailableBrowserVersionString()
        if (-not $ver) { throw 'WebView2 런타임이 없어요' }
        $script:WvLoaded = $true
    } catch { Write-Log "WebView2 를 쓸 수 없어 크롬 창으로 대체: $_"; $script:WvLoaded = $false }
    return $script:WvLoaded
}
# 오목이 안 브라우저(WebView2) 하나 만들기 - 수첩·로그인·연결이 같은 저장소(구글 로그인)를 함께 씀
function New-OmokiWebView {
    $wv = New-Object Microsoft.Web.WebView2.WinForms.WebView2
    $cp = New-Object Microsoft.Web.WebView2.WinForms.CoreWebView2CreationProperties
    $cp.UserDataFolder = Join-Path $DataDir 'webview'
    $wv.CreationProperties = $cp
    $wv.Dock = 'Fill'
    return $wv
}
function Init-WebViewNotebook {
    if (-not (Load-WebView2)) { return $false }
    $old = [OmokiWin]::EnterPerMonitor()
    try {
        $fx = New-Object OmokiNotebookForm
        $fx.FormBorderStyle = 'None'; $fx.ShowInTaskbar = $false; $fx.TopMost = $true; $fx.StartPosition = 'Manual'
        $fx.AutoScaleMode = 'None'; $fx.Text = 'Omoki Notebook'
        $fx.BackColor = [System.Drawing.Color]::FromArgb(21, 23, 28)
        $fx.Size = New-Object System.Drawing.Size(440, 720)
        $fx.Location = New-Object System.Drawing.Point(-3000, -3000)
        try { $fx.Icon = $TrayIcon } catch { }
        $wv = New-OmokiWebView
        $wv.DefaultBackgroundColor = [System.Drawing.Color]::FromArgb(21, 23, 28)
        $fx.Controls.Add($wv)
        [void]$fx.Handle
        $wv.CreateControl()
        $fx.add_FormClosing({ param($sx, $e) if ($e.CloseReason -eq 'UserClosing') { $e.Cancel = $true; $sx.Hide() } })
        $wv.Source = New-Object System.Uri("http://127.0.0.1:$($Srv.port)/?k=$($Srv.key)&host=wv")
        $script:NbForm = $fx; $script:NbWv = $wv
    } catch { Write-Log "수첩 창 만들기 실패: $_"; return $false }
    finally { [OmokiWin]::LeaveDpi($old) }
    [OmokiWin]::RoundCorners($script:NbForm.Handle)
    return $true
}
function Prepare-Notebook {
    if ($script:UseWv) { return }
    # 예전(크롬 창) 수첩이 남아 있으면 닫기
    for ($i = 0; $i -lt 3; $i++) {
        $old = [OmokiWin]::FindByTitle('오목이 수첩')
        if ($old -eq [IntPtr]::Zero) { break }
        [OmokiWin]::Close($old); Start-Sleep -Milliseconds 200
    }
    $script:UseWv = Init-WebViewNotebook
    if (-not $script:UseWv) { Prepare-NotebookChrome }
}
function Open-Notebook([string]$tab = '') {
    if (-not $script:UseWv) { Open-NotebookChrome $tab; return }
    if ($tab) { $UI.nav = $tab }
    $fx = $script:NbForm
    try { [void][OmokiWin]::PlaceBottomRightHwnd($fx.Handle, $form.Handle, 440, 720, 12) } catch { }
    if (-not $fx.Visible) { $fx.Show() }
    [OmokiWin]::ShowFront($fx.Handle)
    $fx.Activate()
    try { $script:NbWv.Focus() | Out-Null } catch { }
    $UI.lastPing = Get-Date
}
function Hide-Notebook {
    if (-not $script:UseWv) { Hide-NotebookChrome; return }
    $script:NbForm.Hide()
}
function Toggle-Notebook {
    if (-not $script:UseWv) { Toggle-NotebookChrome; return }
    if ($script:NbForm.Visible -and [OmokiWin]::IsFront($script:NbForm.Handle)) { Hide-Notebook } else { Open-Notebook '' }
}
function Check-Notebook {
    if ($UI.widgetAt -and (Get-Date) -ge $UI.widgetAt) { $UI.widgetAt = $null; try { Show-Widget } catch { Write-Log "메모 위젯 오류: $_" } }
    if ($UI.notesAt -and (Get-Date) -ge $UI.notesAt) { $UI.notesAt = $null; foreach ($n in @($Notes | Where-Object { $_.open })) { try { [void](Show-Note $n.id) } catch { Write-Log "메모장 창 오류: $_" } } }
    if ($UI.firstOpenAt -and (Get-Date) -ge $UI.firstOpenAt) { $UI.firstOpenAt = $null; try { Open-Notebook '' } catch { } }
    if (-not $script:UseWv) { Check-NotebookChrome; return }
    if ($UI.vtAt -ne [datetime]::MinValue -and (Get-Date) -ge $UI.vtAt) {
        $UI.vtAt = [datetime]::MinValue
        if ($script:NbForm.Visible) { try { [OmokiWin]::VoiceTyping() } catch { } }
    }
}
function Get-NbHwnd { if ($script:UseWv) { return $script:NbForm.Handle } else { return Get-NbHwndChrome } }

# ================= 바탕화면 메모 위젯 (할 일 · 메모 · 메모장, 오목이와 실시간 연동) =================
$PadFile = Join-Path $DataDir 'pad.txt'
$script:PadText = ''
try { if (Test-Path $PadFile) { $script:PadText = [System.IO.File]::ReadAllText($PadFile, [System.Text.Encoding]::UTF8) } } catch { }
function Save-Pad([string]$tx) {
    if ($tx.Length -gt 50000) { $tx = $tx.Substring(0, 50000) }
    $script:PadText = $tx
    try { [System.IO.File]::WriteAllText($PadFile, $tx, (New-Object System.Text.UTF8Encoding($false))) } catch { Write-Log "메모장 저장 실패: $_" }
    if ($script:DsReady) { if (-not $DS.applying) { $DS.padAt = (Get-Date).ToString('o') }; Stamp-DS }
}
if (-not ('OmokiWidgetForm' -as [type])) {
    Add-Type -ReferencedAssemblies System.Windows.Forms, System.Drawing -IgnoreWarnings -WarningAction SilentlyContinue -TypeDefinition @'
using System;
using System.Drawing;
using System.Runtime.InteropServices;
using System.Windows.Forms;
public class OmokiWidgetForm : Form {
    public int Edge = 7, Cap = 30;
    [StructLayout(LayoutKind.Sequential)] struct RC { public int L, T, R, B; }
    [StructLayout(LayoutKind.Sequential)] struct MI { public int cb; public RC mon; public RC work; public int flags; }
    [StructLayout(LayoutKind.Sequential)] struct PT { public int x, y; }
    [DllImport("user32.dll")] static extern IntPtr MonitorFromPoint(PT p, uint f);
    [DllImport("user32.dll")] static extern IntPtr MonitorFromWindow(IntPtr h, uint f);
    [DllImport("user32.dll")] static extern bool GetMonitorInfo(IntPtr m, ref MI i);
    [DllImport("shcore.dll")] static extern int GetDpiForMonitor(IntPtr m, int t, out uint x, out uint y);
    // 지금 스레드의 DPI 기준(오목이는 PerMonitor 로 불러요) 작업 영역 [왼, 위, 오른, 아래, dpi]
    public static int[] Work(IntPtr near) {
        IntPtr m = near != IntPtr.Zero ? MonitorFromWindow(near, 2) : MonitorFromPoint(new PT(), 1);
        MI i = new MI(); i.cb = Marshal.SizeOf(typeof(MI)); GetMonitorInfo(m, ref i);
        uint dx = 96, dy = 96; try { GetDpiForMonitor(m, 0, out dx, out dy); } catch { }
        return new int[] { i.work.L, i.work.T, i.work.R, i.work.B, (int)dx };
    }
    [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int w, int hh, uint f);
    public bool DeskMode = false;
    // 접기: 제목줄만 남기기 (제목줄 두 번 클릭 또는 ▴ 버튼)
    public bool Folded = false; public int SavedH = 0; Size savedMin;
    System.Collections.Generic.Dictionary<Control, Rectangle> savedB = new System.Collections.Generic.Dictionary<Control, Rectangle>();
    System.Collections.Generic.Dictionary<Control, AnchorStyles> savedA = new System.Collections.Generic.Dictionary<Control, AnchorStyles>();
    public event EventHandler FoldChanged;
    [DllImport("user32.dll")] static extern IntPtr SetThreadDpiAwarenessContext(IntPtr ctx);
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RC r);
    // 접기/펴기: 화면 배율 기준을 창과 같게(PerMonitor) 맞추고, 왼쪽 위 모서리는 그 자리 그대로 높이만 바꿔요
    public void ToggleFold() {
        IntPtr old = IntPtr.Zero;
        try { old = SetThreadDpiAwarenessContext(new IntPtr(-4)); } catch { }
        try {
            RC wr; GetWindowRect(Handle, out wr);
            int x = wr.L, y = wr.T, w = wr.R - wr.L, h = wr.B - wr.T;
            SuspendLayout();
            if (!Folded) {
                SavedH = h; savedMin = MinimumSize; savedB.Clear(); savedA.Clear();
                foreach (Control c in Controls) { if (c is Label) continue; savedB[c] = c.Bounds; savedA[c] = c.Anchor; c.Anchor = AnchorStyles.Top | AnchorStyles.Left; c.Visible = false; }
                Folded = true;
                MinimumSize = new Size(savedMin.Width, Cap + 2);
                SetWindowPos(Handle, IntPtr.Zero, x, y, w, Cap + 2, 0x0014);
            } else {
                Folded = false;
                int nh = SavedH > Cap + 40 ? SavedH : Math.Max(320, savedMin.Height);
                SetWindowPos(Handle, IntPtr.Zero, x, y, w, nh, 0x0014);
                MinimumSize = savedMin;
                foreach (Control c in Controls) {
                    if (savedB.ContainsKey(c)) { Rectangle r = savedB[c]; c.Bounds = new Rectangle(r.X, r.Y, ClientSize.Width - r.X * 2, ClientSize.Height - r.Y - r.X); c.Anchor = savedA[c]; }
                    c.Visible = true;
                }
            }
            ResumeLayout(true);
        } finally { if (old != IntPtr.Zero) { try { SetThreadDpiAwarenessContext(old); } catch { } } }
        Invalidate();
        if (FoldChanged != null) FoldChanged(this, EventArgs.Empty);
    }
    // 바탕화면에 붙이기: 다른 창들 뒤로
    public void SendBack() { SetWindowPos(Handle, (IntPtr)1, 0, 0, 0, 0, 0x0013); }
    protected override void OnDeactivate(EventArgs e) { base.OnDeactivate(e); if (DeskMode) SendBack(); }
    public static bool OnAnyScreen(int x, int y) {
        PT p = new PT(); p.x = x; p.y = y;
        return MonitorFromPoint(p, 0) != IntPtr.Zero;
    }
    public OmokiWidgetForm() { SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true); }
    protected override CreateParams CreateParams {
        get { CreateParams cp = base.CreateParams; cp.ClassStyle |= 0x20000; cp.ExStyle |= 0x80; return cp; }   // 그림자, Alt+Tab 숨김
    }
    protected override void OnPaint(PaintEventArgs e) {
        base.OnPaint(e);
        e.Graphics.TextRenderingHint = System.Drawing.Text.TextRenderingHint.ClearTypeGridFit;
        using (var b = new SolidBrush(Color.FromArgb(163, 169, 182))) e.Graphics.DrawString(Text, Font, b, 12, (Cap - Font.Height) / 2 + 1);
    }
    protected override void WndProc(ref Message m) {
        if (m.Msg == 0xA3 && m.WParam.ToInt64() == 2) { ToggleFold(); return; }   // 제목줄 두 번 클릭 = 접기/펴기 (최대화 대신)
        base.WndProc(ref m);
        if (m.Msg != 0x84) return;   // WM_NCHITTEST: 가장자리는 크기 조절, 위쪽 띠는 끌어서 옮기기
        long lp = m.LParam.ToInt64();
        Point p = PointToClient(new Point((short)(lp & 0xFFFF), (short)((lp >> 16) & 0xFFFF)));
        bool l = p.X < Edge, r = p.X >= ClientSize.Width - Edge, t = p.Y < Edge, b = p.Y >= ClientSize.Height - Edge;
        if (Folded) { t = false; b = false; }
        if (t && l) m.Result = (IntPtr)13; else if (t && r) m.Result = (IntPtr)14; else if (b && l) m.Result = (IntPtr)16; else if (b && r) m.Result = (IntPtr)17;
        else if (l) m.Result = (IntPtr)10; else if (r) m.Result = (IntPtr)11; else if (t) m.Result = (IntPtr)12; else if (b) m.Result = (IntPtr)15;
        else if (p.Y < Cap) m.Result = (IntPtr)2;
    }
}
'@
}
$script:WgForm = $null; $script:WgWv = $null
function Save-WidgetBounds {
    $fx = $script:WgForm
    if (-not $fx -or $fx.WindowState -ne 'Normal') { return }
    $old = [OmokiWin]::EnterPerMonitor()   # 위치는 늘 화면 실제 픽셀 기준으로 저장
    try { $Cfg.widgetX = $fx.Left; $Cfg.widgetY = $fx.Top; $Cfg.widgetW = $fx.Width; $Cfg.widgetH = $(if ($fx.Folded) { $fx.SavedH } else { $fx.Height }) } finally { [OmokiWin]::LeaveDpi($old) }
    Save-Settings
}
# 위젯·메모장 창 공통: 제목줄(끌기)·닫기·가장자리 크기 조절이 있는 WebView2 창. Tag 가 비면 위젯, 있으면 메모장 id
function New-PanelForm([string]$tag, [string]$title, [string]$query, $bx, $by, [int]$bw, [int]$bh, [int]$cascade = 0) {
    $old = [OmokiWin]::EnterPerMonitor()
    try {
        $fx = New-Object OmokiWidgetForm
        $fx.FormBorderStyle = 'None'; $fx.ShowInTaskbar = $false; $fx.StartPosition = 'Manual'; $fx.AutoScaleMode = 'None'
        $fx.Text = $title; $fx.Tag = $tag; $fx.Font = New-Object System.Drawing.Font('Malgun Gothic', 9)
        $fx.BackColor = [System.Drawing.Color]::FromArgb(24, 26, 32)
        $wk = [OmokiWidgetForm]::Work($form.Handle)
        $sc = $wk[4] / 96.0
        $fx.MinimumSize = New-Object System.Drawing.Size([int](220 * $sc), [int](200 * $sc))
        $w = [int]$(if ($bw -ge 200) { $bw } else { $(if ($tag) { 300 } else { 340 }) * $sc }); $h = [int]$(if ($bh -ge 200) { $bh } else { $(if ($tag) { 320 } else { 520 }) * $sc })
        $off = $cascade * 28 * $sc
        $x = [int]$(if ($null -ne $bx -and [string]$bx -ne '') { $bx } else { $wk[2] - $w - (24 + $(if ($tag) { 360 } else { 0 })) * $sc - $off })
        $y = [int]$(if ($null -ne $by -and [string]$by -ne '') { $by } else { $wk[1] + 24 * $sc + $off })
        if (-not [OmokiWidgetForm]::OnAnyScreen($x + 40, $y + 10)) { $x = [int]($wk[2] - $w - 24 * $sc - $off); $y = [int]($wk[1] + 24 * $sc + $off) }
        $fx.Bounds = New-Object System.Drawing.Rectangle($x, $y, $w, $h)
        try { $fx.Icon = $TrayIcon } catch { }
        $cl = New-Object System.Windows.Forms.Label
        $fx.Cap = [int](30 * $sc); $fx.Edge = [int](7 * $sc)
        $cl.Text = '✕'; $cl.AutoSize = $false; $cl.Size = New-Object System.Drawing.Size([int](30 * $sc), [int](28 * $sc)); $cl.TextAlign = 'MiddleCenter'
        $cl.ForeColor = [System.Drawing.Color]::FromArgb(163, 169, 182); $cl.Cursor = [System.Windows.Forms.Cursors]::Hand
        $cl.Location = New-Object System.Drawing.Point([int]($w - 34 * $sc), 1); $cl.Anchor = 'Top, Right'
        $cl.add_Click({ param($sx, $e) $pf = $sx.FindForm(); if ($pf.Tag) { Close-Note ([string]$pf.Tag) } else { Hide-Widget } })
        $cl.add_MouseEnter({ param($sx, $e) $sx.ForeColor = [System.Drawing.Color]::FromArgb(255, 107, 110) })
        $cl.add_MouseLeave({ param($sx, $e) $sx.ForeColor = [System.Drawing.Color]::FromArgb(163, 169, 182) })
        $fx.Controls.Add($cl)
        $fl = New-Object System.Windows.Forms.Label
        $fl.Name = 'fold'; $fl.Text = '▴'; $fl.AutoSize = $false; $fl.Size = New-Object System.Drawing.Size([int](26 * $sc), [int](28 * $sc)); $fl.TextAlign = 'MiddleCenter'
        $fl.ForeColor = [System.Drawing.Color]::FromArgb(163, 169, 182); $fl.Cursor = [System.Windows.Forms.Cursors]::Hand
        $fl.Location = New-Object System.Drawing.Point([int]($w - 60 * $sc), 1); $fl.Anchor = 'Top, Right'
        $tt = New-Object System.Windows.Forms.ToolTip; $tt.SetToolTip($fl, '접기 / 펴기 (제목줄 두 번 클릭)')
        $fl.add_Click({ param($sx, $e) $sx.FindForm().ToggleFold() })
        $fl.add_MouseEnter({ param($sx, $e) $sx.ForeColor = [System.Drawing.Color]::FromArgb(123, 147, 255) })
        $fl.add_MouseLeave({ param($sx, $e) $sx.ForeColor = [System.Drawing.Color]::FromArgb(163, 169, 182) })
        $fx.Controls.Add($fl)
        $fx.add_FoldChanged({
            param($sx, $e)
            $lb = $sx.Controls['fold']; if ($lb) { $lb.Text = $(if ($sx.Folded) { '▾' } else { '▴' }) }
            if ($sx.Tag) { $nn = Find-Note ([string]$sx.Tag); if ($nn) { $nn.fold = [bool]$sx.Folded; Save-Notes } }
            else { $Cfg.widgetFold = [bool]$sx.Folded; Save-Settings }
            if ($sx.DeskMode) { try { $sx.SendBack() } catch { } }
        })
        $wv = New-OmokiWebView
        $wv.DefaultBackgroundColor = [System.Drawing.Color]::FromArgb(24, 26, 32)
        $wv.Dock = 'None'
        $pd = [int](5 * $sc); $tp = [int](30 * $sc)
        $wv.Location = New-Object System.Drawing.Point($pd, $tp); $wv.Size = New-Object System.Drawing.Size(($w - $pd * 2), ($h - $tp - $pd)); $wv.Anchor = 'Top, Bottom, Left, Right'
        $fx.Controls.Add($wv)
        $fx.add_ResizeEnd({ param($sx, $e) if ($sx.Tag) { Save-NoteBounds $sx } else { Save-WidgetBounds } })
        $fx.add_FormClosing({ param($sx, $e) if ($e.CloseReason -eq 'UserClosing') { $e.Cancel = $true; if ($sx.Tag) { Close-Note ([string]$sx.Tag) } else { Hide-Widget } } })
        [void]$fx.Handle
        $wv.CreateControl()
        $wv.Source = New-Object System.Uri("http://127.0.0.1:$($Srv.port)/?k=$($Srv.key)&host=wv&" + $query)
    } catch { Write-Log "창 만들기 실패($title): $_"; return $null }
    finally { [OmokiWin]::LeaveDpi($old) }
    try { [OmokiWin]::RoundCorners($fx.Handle) } catch { }
    return $fx
}
function Apply-PanelMode($fx, [string]$md) {
    if (-not $fx) { return }
    $fx.TopMost = ($md -eq 'top')
    $fx.DeskMode = ($md -eq 'desk')
    if ($md -eq 'desk') { try { $fx.SendBack() } catch { } }
}
function Init-Widget {
    if ($script:WgForm) { return $true }
    if (-not (Load-WebView2)) { return $false }
    $fx = New-PanelForm '' '오목이 메모' 'mode=widget' $Cfg.widgetX $Cfg.widgetY ([int]$Cfg.widgetW) ([int]$Cfg.widgetH)
    if (-not $fx) { return $false }
    $script:WgForm = $fx
    return $true
}
function Show-Widget {
    if (-not (Init-Widget)) { Show-Bubble '메모 위젯을 띄우지 못했어요. (WebView2 필요)' 5; return }
    if (-not $script:WgForm.Visible) { $script:WgForm.Show(); if ([bool]$Cfg.widgetFold -ne $script:WgForm.Folded) { $script:WgForm.ToggleFold() } }
    Apply-WidgetMode
    if ($Cfg.widgetMode -ne 'desk') { $script:WgForm.Activate() }
    if (-not $Cfg.widgetOn) { $Cfg.widgetOn = $true; Save-Settings }
}
function Hide-Widget {
    if ($script:WgForm) { Save-WidgetBounds; $script:WgForm.Hide() }
    if ($Cfg.widgetOn) { $Cfg.widgetOn = $false; Save-Settings }
}
function Toggle-Widget { if ($script:WgForm -and $script:WgForm.Visible) { Hide-Widget } else { Show-Widget } }
function Apply-WidgetMode { Apply-PanelMode $script:WgForm ([string]$Cfg.widgetMode) }
function Set-WidgetMode([string]$md) {
    if ($md -notin @('desk', 'normal', 'top')) { $md = 'desk' }
    $Cfg.widgetMode = $md; $Cfg.widgetPin = ($md -eq 'top'); Save-Settings
    Apply-WidgetMode
}

# --- 메모장 창 여러 개 (포스트잇) ---
$NoteFile = Join-Path $DataDir 'notes.json'
$Notes = New-Object System.Collections.ArrayList
try {
    if (Test-Path $NoteFile) {
        foreach ($n in @([System.IO.File]::ReadAllText($NoteFile, [System.Text.Encoding]::UTF8) | ConvertFrom-Json)) {
            if ($n -and $n.id) { [void]$Notes.Add([pscustomobject]@{ id = [string]$n.id; text = [string]$n.text; open = [bool]$n.open; mode = $(if ($n.mode) { [string]$n.mode } else { 'desk' }); fold = [bool]$n.fold; x = $n.x; y = $n.y; w = [int]$n.w; h = [int]$n.h; updated = [string]$n.updated }) }
        }
    }
} catch { Write-Log "메모장 목록 읽기 실패: $_" }
$script:NoteForms = @{}
function Save-Notes {
    try { [System.IO.File]::WriteAllText($NoteFile, (ConvertTo-Json -InputObject @($Notes) -Depth 3), (New-Object System.Text.UTF8Encoding($false))) } catch { Write-Log "메모장 목록 저장 실패: $_" }
    if ($script:DsReady) { Stamp-DS }
}
function Find-Note([string]$id) { foreach ($n in $Notes) { if ($n.id -eq $id) { return $n } }; return $null }
function Get-NoteTitle($n) {
    foreach ($ln in ([string]$n.text -split "`n")) { $t = $ln.Trim(); if ($t) { if ($t.Length -gt 18) { return $t.Substring(0, 17) + '…' }; return $t } }
    return '새 메모장'
}
function Save-NoteBounds($fx) {
    $n = Find-Note ([string]$fx.Tag); if (-not $n -or $fx.WindowState -ne 'Normal') { return }
    $old = [OmokiWin]::EnterPerMonitor()
    try { $n.x = $fx.Left; $n.y = $fx.Top; $n.w = $fx.Width; $n.h = $(if ($fx.Folded) { $fx.SavedH } else { $fx.Height }) } finally { [OmokiWin]::LeaveDpi($old) }
    Save-Notes
}
function Show-Note([string]$id) {
    $n = Find-Note $id; if (-not $n) { return $false }
    if (-not (Load-WebView2)) { Show-Bubble '메모장 창을 띄우지 못했어요. (WebView2 필요)' 5; return $false }
    $fx = $script:NoteForms[$id]
    if (-not $fx) {
        $fx = New-PanelForm $id ('메모장 · ' + (Get-NoteTitle $n)) ('mode=note&id=' + $id) $n.x $n.y ([int]$n.w) ([int]$n.h) ($script:NoteForms.Count + 1)
        if (-not $fx) { return $false }
        $script:NoteForms[$id] = $fx
    }
    $fresh = -not $fx.Visible
    if (-not $fx.Visible) { $fx.Show() }
    if ($fresh -and [bool]$n.fold -ne $fx.Folded) { $fx.ToggleFold() }
    Apply-PanelMode $fx ([string]$n.mode)
    if ($n.mode -ne 'desk') { $fx.Activate() }
    if (-not $n.open) { $n.open = $true; Save-Notes }
    return $true
}
function Close-Note([string]$id) {
    $fx = $script:NoteForms[$id]
    if ($fx) { Save-NoteBounds $fx; $fx.Hide() }
    $n = Find-Note $id; if ($n -and $n.open) { $n.open = $false; Save-Notes }
}
function New-Note {
    $n = [pscustomobject]@{ id = [guid]::NewGuid().ToString('N').Substring(0, 12); text = ''; open = $true; mode = 'desk'; fold = $false; x = $null; y = $null; w = 0; h = 0; updated = (Get-Date).ToString('o') }
    [void]$Notes.Add($n); Save-Notes
    [void](Show-Note $n.id)
    return $n.id
}
function Remove-Note([string]$id) {
    $fx = $script:NoteForms[$id]
    if ($fx) { try { $fx.Hide(); $fx.Dispose() } catch { }; $script:NoteForms.Remove($id) }
    $n = Find-Note $id; if ($n) { [void]$Notes.Remove($n); Save-Notes }
}
# ================= 휴대폰 오목이와 할 일·메모·메모장 맞추기 =================
# 바뀐 항목만 골라(내용 해시 비교) 서버로 보내고, 다른 기기에서 바뀐 것을 받아 와요. 늦게 바뀐 쪽이 이겨요.
$DsFile = Join-Path $DataDir 'datasync.json'
$DS = @{ rev = [long]0; seen = $null; dirty = @{}; padAt = ''; busy = $false; applying = $false; next = (Get-Date).AddSeconds(20); sent = @{}; up = $null; err = ''; clipOut = (New-Object System.Collections.ArrayList); clipSeen = (New-Object System.Collections.ArrayList); clipSent = @() }
try {
    if (Test-Path $DsFile) {
        $j = [System.IO.File]::ReadAllText($DsFile, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
        $DS.rev = [long]$j.rev; $DS.padAt = [string]$j.padAt
        if ($j.seen) { $DS.seen = @{}; foreach ($p in $j.seen.PSObject.Properties) { $DS.seen[$p.Name] = [string]$p.Value } }
        if ($j.dirty) { foreach ($p in $j.dirty.PSObject.Properties) { $DS.dirty[$p.Name] = [long]$p.Value } }
        foreach ($c in @($j.clipOut)) { if ($c -and $c.id) { [void]$DS.clipOut.Add(@{ id = [string]$c.id; text = [string]$c.text; at = [long]$c.at }) } }
        foreach ($c in @($j.clipSeen)) { if ($c) { [void]$DS.clipSeen.Add([string]$c) } }
    }
} catch { Write-Log "동기화 기록 읽기 실패: $_" }
$script:DsMd5 = [System.Security.Cryptography.MD5]::Create()
function Save-DS {
    while ($DS.clipSeen.Count -gt 100) { $DS.clipSeen.RemoveAt(0) }
    try { [System.IO.File]::WriteAllText($DsFile, (ConvertTo-Json -InputObject @{ rev = $DS.rev; seen = $DS.seen; dirty = $DS.dirty; padAt = $DS.padAt; clipOut = @($DS.clipOut); clipSeen = @($DS.clipSeen) } -Depth 4 -Compress), (New-Object System.Text.UTF8Encoding($false))) } catch { Write-Log "동기화 기록 저장 실패: $_" }
}
function Get-DsDevice { return 'pc-' + ([string](Get-GasToken)).Substring(0, 8) }
function Send-DsClip([string]$tx) { $tx = $tx.Trim(); if (-not $tx) { return $false }; if ($tx.Length -gt 5000) { $tx = $tx.Substring(0, 5000) }; [void]$DS.clipOut.Add(@{ id = [guid]::NewGuid().ToString('N').Substring(0, 16); text = $tx; at = [long]([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()) }); Save-DS; $DS.next = Get-Date; return $true }
function Get-DsHash([string]$sx) { return [BitConverter]::ToString($script:DsMd5.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($sx))).Replace('-', '') }
function Iso-OrNull($d) { if ($d) { return ([datetime]$d).ToUniversalTime().ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'") } else { return $null } }
function Get-DsItems {
    $o = @{}
    foreach ($t in $Todos) { $o['t:' + $t.id] = [ordered]@{ title = [string]$t.title; due = (Iso-OrNull $t.due); hasTime = [bool]$t.hasTime; done = [bool]$t.done; doneAt = (Iso-OrNull $t.doneAt); pri = [bool]$t.pri; rep = [string]$t.rep; remind = [bool]$t.remind; created = (Iso-OrNull $t.created) } }
    foreach ($m in $Memos) { $o['m:' + $m.id] = [ordered]@{ text = [string]$m.text; created = (Iso-OrNull $m.created); img = $(if ([string]$m.rimg) { [string]$m.rimg } else { [bool]([string]$m.img) }) } }
    foreach ($n in $Notes) { $o['n:' + $n.id] = [ordered]@{ text = [string]$n.text; updated = [string]$n.updated } }
    if ($script:PadText -or ($DS.seen -and $DS.seen.ContainsKey('n:pad'))) { $o['n:pad'] = [ordered]@{ text = [string]$script:PadText; updated = [string]$DS.padAt } }
    return $o
}
# 바뀜 확인용 가벼운 글 (JSON 변환 없이 이어 붙여서 빠르게)
function Get-DsSig {
    $o = @{}; $sep = [char]31
    foreach ($t in $Todos) { $o['t:' + $t.id] = [string]::Join($sep, @([string]$t.title, (Iso-OrNull $t.due), [string][bool]$t.hasTime, [string][bool]$t.done, (Iso-OrNull $t.doneAt), [string][bool]$t.pri, [string]$t.rep, [string][bool]$t.remind)) }
    foreach ($m in $Memos) { $o['m:' + $m.id] = [string]::Join($sep, @([string]$m.text, $(if ([string]$m.rimg) { [string]$m.rimg } else { [string][bool]([string]$m.img) }))) }
    foreach ($n in $Notes) { $o['n:' + $n.id] = [string]$n.text }
    if ($script:PadText -or ($DS.seen -and $DS.seen.ContainsKey('n:pad'))) { $o['n:pad'] = [string]$script:PadText }
    return $o
}
function Stamp-DS {
    if ($DS.applying) { return }
    $cur = Get-DsSig; $t = [long]([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()); $ch = $false
    if ($null -eq $DS.seen) { $DS.seen = @{} }
    foreach ($k in @($cur.Keys)) {
        $h = Get-DsHash $cur[$k]
        if ($DS.seen[$k] -ne $h) { $DS.seen[$k] = $h; $DS.dirty[$k] = $t; $DS.dirty.Remove('-' + $k); $ch = $true }
    }
    foreach ($k in @($DS.seen.Keys)) { if (-not $cur.ContainsKey($k)) { $DS.seen.Remove($k); $DS.dirty['-' + $k] = $t; $DS.dirty.Remove($k); $ch = $true } }
    if ($ch) { Save-DS; $soon = (Get-Date).AddSeconds(1.5); if ($DS.next -gt $soon) { $DS.next = $soon } }
}
function To-B64Url([string]$sx) { return [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($sx)).TrimEnd('=').Replace('+', '-').Replace('/', '_') }
$script:DsPart = 1500
function Sync-DS {
    if ($DS.busy -or -not (Test-GasReady)) { return }
    if ($null -eq $DS.seen) { Stamp-DS }
    $cur = Get-DsItems; $ch = New-Object System.Collections.ArrayList; $sent = @{}
    foreach ($k in @($DS.dirty.Keys)) {
        $del = $k.StartsWith('-'); $key = $(if ($del) { $k.Substring(1) } else { $k }); $i = $key.IndexOf(':'); if ($i -lt 0) { continue }
        $c = $key.Substring(0, $i); $id = $key.Substring($i + 1)
        if ($del) { [void]$ch.Add([ordered]@{ c = $c; id = $id; u = $DS.dirty[$k]; del = 1 }) }
        elseif ($cur.ContainsKey($key)) { [void]$ch.Add([ordered]@{ c = $c; id = $id; u = $DS.dirty[$k]; v = $cur[$key] }) }
        $sent[$k] = $DS.dirty[$k]
        if ($ch.Count -ge 120) { break }
    }
    $DS.clipSent = @()
    foreach ($c in @($DS.clipOut | Select-Object -First 20)) { [void]$ch.Add([ordered]@{ c = 'c'; id = $c.id; u = $c.at; v = [ordered]@{ text = $c.text; from = (Get-DsDevice); at = [DateTimeOffset]::FromUnixTimeMilliseconds($c.at).UtcDateTime.ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'") } }); $DS.clipSent += $c.id }
    $json = ConvertTo-Json -InputObject ([ordered]@{ since = $DS.rev; ch = @($ch) }) -Compress -Depth 5
    $body = To-B64Url $json
    $DS.busy = $true; $DS.sent = $sent; $DS.next = (Get-Date).AddSeconds(20)
    if ($body.Length -le $script:DsPart) { [void](Send-Gas 'data' @{ d = $body } $null); return }
    $n = [int][Math]::Ceiling($body.Length / $script:DsPart)
    $DS.up = @{ k = [guid]::NewGuid().ToString('N').Substring(0, 12); n = $n; body = $body }
    [void](Send-Gas 'up' @{ k = $DS.up.k; i = 0; n = $n; d = $body.Substring(0, $script:DsPart) } @{ i = 0 })
}
function DS-Result([string]$kind, $ctx, $r) {
    if (-not $r.ok) {
        $DS.busy = $false; $DS.err = [string]$r.error
        $DS.next = (Get-Date).AddSeconds($(if ($r.code -eq 'retry') { 5 } else { 90 }))
        Write-Log "메모 동기화 실패: $($DS.err)"; return
    }
    if ($kind -eq 'up' -and $ctx -and ($ctx.i + 1) -lt $DS.up.n) {
        $i = $ctx.i + 1; $st = $i * $script:DsPart
        [void](Send-Gas 'up' @{ k = $DS.up.k; i = $i; n = $DS.up.n; d = $DS.up.body.Substring($st, [Math]::Min($script:DsPart, $DS.up.body.Length - $st)) } @{ i = $i })
        return
    }
    Apply-DS $r.data
}
function Apply-DS($d) {
    $DS.busy = $false; $DS.err = ''; $DS.up = $null
    foreach ($k in @($DS.sent.Keys)) { if ($DS.dirty.ContainsKey($k) -and $DS.dirty[$k] -eq $DS.sent[$k]) { $DS.dirty.Remove($k) } }
    $DS.sent = @{}
    if ($DS.clipSent.Count) { foreach ($c in @($DS.clipOut)) { if ($DS.clipSent -contains $c.id) { [void]$DS.clipOut.Remove($c) } }; $DS.clipSent = @() }
    $items = @($d.items | Where-Object { $_ }); $chT = $false; $chM = $false; $chN = $false; $got = 0; $imgQ = @()
    $DS.applying = $true
    try {
        if ($d.full) {
            $on = @{}; foreach ($x in $items) { $on[[string]$x.c + ':' + [string]$x.id] = 1 }
            foreach ($t in @($Todos)) { $kk = 't:' + $t.id; if (-not $on.ContainsKey($kk) -and -not $DS.dirty.ContainsKey($kk)) { [void]$Todos.Remove($t); $chT = $true } }
            foreach ($m in @($Memos)) { $kk = 'm:' + $m.id; if (-not $on.ContainsKey($kk) -and -not $DS.dirty.ContainsKey($kk)) { [void]$Memos.Remove($m); $chM = $true } }
            foreach ($n in @($Notes)) { $kk = 'n:' + $n.id; if (-not $on.ContainsKey($kk) -and -not $DS.dirty.ContainsKey($kk)) { Remove-NoteSilent $n.id; $chN = $true } }
        }
        foreach ($x in $items) {
            $c = [string]$x.c; $id = [string]$x.id; $key = $c + ':' + $id
            if ($c -eq 'c') {
                # 다른 기기에서 보낸 글 → 바로 복사
                if ([int]$x.del -eq 1 -or $DS.clipSeen.Contains($id)) { continue }
                [void]$DS.clipSeen.Add($id)
                $cv = $x.v; $cat = Parse-Iso $cv.at
                if ([string]$cv.from -ne (Get-DsDevice) -and $cat -and ((Get-Date) - $cat).TotalMinutes -lt 60 -and $DS.rev -gt 0) {
                    [void](Set-Clip ([string]$cv.text)); Wake-Up
                    $tx0 = [string]$cv.text; if ($tx0.Length -gt 60) { $tx0 = $tx0.Substring(0, 60) }
                    Show-Bubble ($(if ([string]$cv.from -like 'android*') { '📱 휴대폰' } else { '💻 다른 PC' }) + "에서 보낸 글을 복사해 뒀어요! (Ctrl+V)`n· " + $tx0) 8
                    Start-Alert 30; Play-Chirp 'mail'
                }
                continue
            }
            if ($DS.dirty.ContainsKey($key) -or $DS.dirty.ContainsKey('-' + $key)) { continue }
            $v = $x.v; $del = ([int]$x.del -eq 1); $got++
            if ($c -eq 't') {
                $t = $null; foreach ($y in $Todos) { if ($y.id -eq $id) { $t = $y; break } }
                if ($del) { if ($t) { [void]$Todos.Remove($t); $chT = $true }; continue }
                $due = Parse-Iso $v.due
                $nf = [bool]($t -and $t.notified -and $t.due -and $due -and $t.due -eq $due)
                $nt = [pscustomobject]@{ id = $id; title = [string]$v.title; due = $due; hasTime = [bool]$v.hasTime; done = [bool]$v.done; doneAt = (Parse-Iso $v.doneAt); notified = $nf
                    created = $(if ($v.created) { Parse-Iso $v.created } else { Get-Date }); pri = [bool]$v.pri; rep = [string]$v.rep; remind = [bool]$v.remind }
                if ($t) { $ix = $Todos.IndexOf($t); $Todos[$ix] = $nt } else { [void]$Todos.Add($nt) }
                $chT = $true
            } elseif ($c -eq 'm') {
                $m = $null; foreach ($y in $Memos) { if ($y.id -eq $id) { $m = $y; break } }
                if ($del) { if ($m) { [void]$Memos.Remove($m); $chM = $true }; continue }
                $rimg = if ($v.img -is [string] -and ([string]$v.img).StartsWith('c:')) { [string]$v.img } else { '' }
                if ($m) { $m.text = [string]$v.text; if ($rimg) { $m | Add-Member -NotePropertyName rimg -NotePropertyValue $rimg -Force } }
                else {
                    $tx = [string]$v.text; if (-not $tx -and $v.img -and -not $rimg) { $tx = '📷 다른 기기에서 찍은 캡처' }
                    $m = [pscustomobject]@{ id = $id; text = $tx; created = $(if ($v.created) { Parse-Iso $v.created } else { Get-Date }); img = ''; rimg = $rimg }
                    [void]$Memos.Add($m)
                }
                if ($rimg -and -not $m.img) { $imgQ += @{ id = $rimg.Substring(2); mid = $id } }
                $chM = $true
            } elseif ($c -eq 'n') {
                if ($id -eq 'pad') { if (-not $del) { $script:PadText = [string]$v.text; try { [System.IO.File]::WriteAllText($PadFile, $script:PadText, (New-Object System.Text.UTF8Encoding($false))) } catch { }; $DS.padAt = [string]$v.updated }; continue }
                $n = Find-Note $id
                if ($del) { if ($n) { Remove-NoteSilent $id; $chN = $true }; continue }
                if ($n) {
                    $n.text = [string]$v.text; $n.updated = [string]$v.updated
                    $fx = $script:NoteForms[$id]; if ($fx) { $fx.Text = '메모장 · ' + (Get-NoteTitle $n); $fx.Invalidate() }
                } else { [void]$Notes.Add([pscustomobject]@{ id = $id; text = [string]$v.text; open = $false; mode = 'desk'; fold = $false; x = $null; y = $null; w = 0; h = 0; updated = [string]$v.updated }) }
                $chN = $true
            }
        }
        if ($chM) { $sorted = @($Memos | Sort-Object created -Descending); $Memos.Clear(); foreach ($m in $sorted) { [void]$Memos.Add($m) } }
        if ($chT) { Save-Todos }; if ($chM) { Save-Memos }; if ($chN) { Save-Notes }
        foreach ($q in $imgQ) { [void](Send-Gas 'imgget' @{ id = $q.id } $q) }
    } finally { $DS.applying = $false }
    # 받은 내용은 '바뀐 것'으로 다시 보내지 않게 기준을 맞춤
    $cur = Get-DsSig; $DS.seen = @{}
    foreach ($k in @($cur.Keys)) { $DS.seen[$k] = Get-DsHash $cur[$k] }
    if ($null -ne $d.rev) { $DS.rev = [long]$d.rev }
    Save-DS
    if ($got -gt 0) { Write-Log "휴대폰과 맞춤: $got 개 받음" }
    $DS.next = (Get-Date).AddSeconds(20)
    if ($DS.dirty.Count -gt 0) { $DS.next = (Get-Date).AddSeconds(1.5) }
}
function Remove-NoteSilent([string]$id) {
    $fx = $script:NoteForms[$id]
    if ($fx) { try { $fx.Hide(); $fx.Dispose() } catch { }; $script:NoteForms.Remove($id) }
    $n = Find-Note $id; if ($n) { [void]$Notes.Remove($n) }
}
$script:DsReady = $true
function Save-NoteText([string]$id, [string]$tx) {
    $n = Find-Note $id; if (-not $n) { return }
    if ($tx.Length -gt 50000) { $tx = $tx.Substring(0, 50000) }
    $n.text = $tx; $n.updated = (Get-Date).ToString('o'); Save-Notes
    $fx = $script:NoteForms[$id]; if ($fx) { $fx.Text = '메모장 · ' + (Get-NoteTitle $n); $fx.Invalidate() }
}
function Set-NoteMode([string]$id, [string]$md) {
    if ($md -notin @('desk', 'normal', 'top')) { $md = 'desk' }
    $n = Find-Note $id; if (-not $n) { return }
    $n.mode = $md; Save-Notes
    Apply-PanelMode $script:NoteForms[$id] $md
}
function Get-NoteState([string]$id) {
    $n = Find-Note $id
    if (-not $n) { return @{ ok = $false; gone = $true } }
    return @{ ok = $true; platform = 'win'; note = @{ id = $n.id; text = $n.text; mode = [string]$n.mode; title = (Get-NoteTitle $n) }
              uiVer = [string](Get-Item (Join-Path $UiDir 'index.html')).LastWriteTimeUtc.Ticks }
}
function Get-WidgetState {
    $now = Get-Date; $today = $now.Date
    $wt = @($Todos | Where-Object { (-not $_.done) -or ($_.doneAt -and ([datetime]$_.doneAt).Date -eq $today) } | Sort-Object @{ Expression = { [array]::IndexOf($GroupOrder, (Get-TodoGroup $_)) } }, @{ Expression = { -not $_.pri } }, @{ Expression = { if ($_.due) { $_.due } else { [datetime]::MaxValue } } }, @{ Expression = { $_.created } })
    $tdw = @($wt | ForEach-Object {
        $mleft = if ($_.due) { ($_.due - $now).TotalMinutes } else { 99999 }
        @{ id = $_.id; title = $_.title; when = (Format-When $_.due $_.hasTime); group = (Get-TodoGroup $_); done = [bool]$_.done
           pri = [bool]$_.pri; rep = (Format-Rep $_.rep); remind = [bool]$_.remind; soon = [bool]((-not $_.done) -and $_.hasTime -and $mleft -ge 0 -and $mleft -le 60) } })
    $mmw = @($Memos | Select-Object -First 40 | ForEach-Object { @{ id = $_.id; text = $_.text; created = $_.created.ToString('M월 d일 HH:mm'); img = [string]$_.img } })
    return @{ ok = $true; widget = $true; platform = 'win'
              dateLabel = ('{0}월 {1}일 {2}요일' -f $now.Month, $now.Day, $WeekKo[[int]$now.DayOfWeek])
              todos = $tdw; memos = $mmw; pad = $script:PadText; mode = [string]$Cfg.widgetMode; key = $Srv.key
              notes = @($Notes | ForEach-Object { @{ id = $_.id; title = (Get-NoteTitle $_); open = [bool]($script:NoteForms[$_.id] -and $script:NoteForms[$_.id].Visible) } })
              uiVer = [string](Get-Item (Join-Path $UiDir 'index.html')).LastWriteTimeUtc.Ticks }
}

# ================= 알림 / 브리핑 =================
function Check-Alerts {
    $now = Get-Date
    $lead = [int]$Cfg.leadMin

    foreach ($e in @($S.events)) {
        if ($e.allDay) { continue }
        $mins = ($e.start - $now).TotalMinutes
        $base = $e.id + '|' + $e.start.ToString('o')
        $where = if ($e.location) { " · $($e.location)" } else { '' }
        if ($mins -le $lead -and $mins -gt 1 -and -not $S.alerted.Contains($base + '|lead')) {
            [void]$S.alerted.Add($base + '|lead')
            Wake-Up
            Show-Bubble ("{0}분 뒤 일정이에요!`n· {1} ({2}{3})" -f [int][Math]::Ceiling($mins), $e.title, $e.start.ToString('HH:mm'), $where) 0 'https://calendar.google.com/'
            Start-Alert 75; Play-Chirp 'alert'
        } elseif ($mins -le 1 -and $mins -gt -3 -and -not $S.alerted.Contains($base + '|start')) {
            [void]$S.alerted.Add($base + '|start'); [void]$S.alerted.Add($base + '|lead')
            Wake-Up
            Show-Bubble ("지금 시작이에요!`n· {0}{1}" -f $e.title, $where) 0 'https://calendar.google.com/'
            Start-Alert 75; Play-Chirp 'alert'
        }
    }

    $dueNow = @($Todos | Where-Object { -not $_.done -and -not $_.notified -and $_.hasTime -and $_.due -and $_.due -le $now })
    if ($dueNow.Count -gt 0) {
        foreach ($t in $dueNow) { $t.notified = $true; if ($t.remind) { $t.done = $true; $t.doneAt = $now } }
        Save-Todos
        $rem = @($dueNow | Where-Object { $_.remind }); $nor = @($dueNow | Where-Object { -not $_.remind })
        $parts = @()
        if ($rem.Count -gt 0) { $parts += ("알림이에요!`n" + (@($rem | ForEach-Object { '· ' + $_.title }) -join "`n")) }
        if ($nor.Count -gt 0) { $parts += ("할 일 시간이에요!`n" + (@($nor | ForEach-Object { '· ' + $_.title }) -join "`n")) }
        if ($S.hidden) { Set-Hidden $false }
        Wake-Up
        Show-Bubble ($parts -join "`n") 0 'omoki:tab:todo'
        Start-Alert 75; Play-Chirp 'alert'
        $S.needRefresh = $true
    }
    # 중요한 할 일: 30분 전에 한 번 더
    foreach ($t in @($Todos | Where-Object { -not $_.done -and $_.pri -and $_.hasTime -and $_.due -and -not $_.remind })) {
        $mm = ($t.due - $now).TotalMinutes
        $k = 'soon|' + $t.id + '|' + $t.due.ToString('o')
        if ($mm -le 30 -and $mm -gt 1 -and -not $S.alerted.Contains($k)) {
            [void]$S.alerted.Add($k)
            Wake-Up; Show-Bubble ("중요한 일이 {0}분 남았어요!`n· {1}" -f [int][Math]::Ceiling($mm), $t.title) 15 'omoki:tab:todo'
            Start-Alert 50; Play-Chirp 'alert'
        }
    }
    # 반복 할 일: 지난 회차는 다음 회차로
    $rolled = $false
    foreach ($t in @($Todos | Where-Object { -not $_.done -and $_.rep -and $_.due -and $_.due.Date -lt $now.Date })) {
        $nd = Next-RepDate $t.rep $now.Date
        $t.due = if ($t.hasTime) { $nd.AddHours($t.due.Hour).AddMinutes($t.due.Minute) } else { $nd }
        $t.notified = $false; $rolled = $true
    }
    if ($rolled) { Save-Todos }
    # 끝난 캘린더 일정은 업무일지에
    foreach ($e in @($S.events)) {
        if ($e.allDay -or $e.end -gt $now -or $e.end -lt $now.AddHours(-12)) { continue }
        $k = 'ev|' + $e.id + '|' + $e.start.ToString('yyyyMMddHHmm')
        if ($LoggedEv.Add($k)) { Add-Journal 'event' $e.title $k }
    }

    $todayKey = $now.ToString('yyyy-MM-dd')
    $quiet = Test-Quiet
    $bt = Parse-Hm $Cfg.briefTime 8.5
    $wt = Parse-Hm $Cfg.wrapTime 17.5
    # 아침 브리핑: 하루 한 번
    $readyForBrief = ($now.TimeOfDay -ge $bt) -and ($now.TimeOfDay -lt $wt) -and ([string]$Cfg.briefDate -ne $todayKey) -and
                     ((-not (Test-GasReady)) -or $S.lastSync -or ($now - $S.startedAt).TotalSeconds -gt 60) -and
                     ((-not $Cfg.weatherOn) -or $Wx.cur -or $Wx.err -or ($now - $S.startedAt).TotalSeconds -gt 40) -and
                     ($now - $S.startedAt).TotalSeconds -gt 8 -and -not $bubble.Visible -and -not $quiet
    if ($readyForBrief) {
        $Cfg.briefDate = $todayKey; Save-Settings
        $today = $now.Date
        $evs = @($S.events | Where-Object { $_.start -lt $today.AddDays(1) -and $_.end -gt $now })
        $tds = @($Todos | Where-Object { -not $_.done -and $_.due -and $_.due.Date -eq $today })
        $late = @($Todos | Where-Object { -not $_.done -and $_.due -and $_.due.Date -lt $today })
        $pri = @($Todos | Where-Object { -not $_.done -and $_.pri -and (-not $_.due -or $_.due.Date -le $today) })
        $greet = if ($now.Hour -lt 12) { '좋은 아침이에요!' } else { '오늘 브리핑이에요!' }
        $lines = @($greet)
        $wl = Get-WeatherLine; if ($wl) { $lines += "· $wl" }
        if ($Wx.cur -and $Wx.cur.rain -ge 50) { $lines += "· 비 올 확률 $($Wx.cur.rain)%, 우산 챙겨요!" }
        if ((Pm-Grade $Wx.pm10 $false) -in @('나쁨', '매우 나쁨')) { $lines += '· 미세먼지가 나빠요. 마스크 챙겨요!' }
        if (Test-GasReady) {
            $first = $evs | Where-Object { -not $_.allDay } | Select-Object -First 1
            if ($evs.Count -gt 0) {
                $l1 = "· 남은 일정 $($evs.Count)개"
                if ($first) { $l1 += " (다음: $($first.start.ToString('HH:mm')) $($first.title))" }
                $lines += $l1
            } else { $lines += '· 오늘 남은 일정 없음' }
            if ($S.unread -gt 0) { $lines += "· 안 읽은 메일 $($S.unread)통" }
        }
        $lines += "· 오늘 할 일 $($tds.Count)개"
        if ($pri.Count -gt 0) { $lines += "· 중요: " + (@($pri | Select-Object -First 2 | ForEach-Object { $_.title }) -join ', ') }
        if ($late.Count -gt 0) { $lines += "· 밀린 할 일 $($late.Count)개" }
        Wake-Up
        Show-Bubble ($lines -join "`n") 20 'omoki:tab:today'
        Start-Alert 50
    }

    # 하루 마무리 요약
    if ($Cfg.wrapOn -and $now.TimeOfDay -ge $wt -and $now.Hour -lt 23 -and [string]$Cfg.nudgeDate -ne $todayKey -and -not $bubble.Visible -and -not $quiet) {
        $Cfg.nudgeDate = $todayKey; Save-Settings
        $doneT = @($Journal | Where-Object { $_.type -eq 'done' -and $_.at.Date -eq $now.Date }).Count
        $left = @($Todos | Where-Object { -not $_.done -and $_.due -and $_.due.Date -le $now.Date })
        $fc = @($Journal | Where-Object { $_.type -eq 'focus' -and $_.at.Date -eq $now.Date })
        $lines = @('오늘 하루 수고했어요!', "· 끝낸 할 일 ${doneT}개")
        if ($left.Count -gt 0) { $lines += "· 남은 할 일 $($left.Count)개 (수첩에서 내일로 옮길 수 있어요)" }
        if ($fc.Count -gt 0) { $lines += ('· 집중 {0}번 ({1}분)' -f $fc.Count, [int](($fc | Measure-Object -Property n -Sum).Sum)) }
        $tm = $now.Date.AddDays(1)
        $first = $S.events | Where-Object { -not $_.allDay -and $_.start -ge $tm -and $_.start -lt $tm.AddDays(1) } | Select-Object -First 1
        if ($first) { $lines += ('· 내일 첫 일정 {0} {1}' -f $first.start.ToString('HH:mm'), $first.title) }
        $wl = Get-WeatherLine $true; if ($wl) { $lines += "· $wl" }
        Wake-Up
        Show-Bubble ($lines -join "`n") 20 'omoki:tab:log'
        Start-Alert 40
    }

    # 하루 한 번 완료 항목 자동 정리
    if ($S.tick % (25 * 3600) -eq 0) { [void](Cleanup-Done); $S.needRefresh = $true }

    if ($Cfg.chatter -and $now -ge $S.chatterAt -and -not $bubble.Visible -and $S.state -eq 'idle' -and -not $quiet) {
        Show-Bubble ($Chatter | Get-Random) 8
        Start-Alert 30
        $S.chatterAt = $now.AddMinutes((Get-Random -Minimum 25 -Maximum 45))
    }
}

# ================= 단축키 (Win + Space) / 빠른 입력창 =================
if (-not ('OmokiHotkey' -as [type])) {
    Add-Type -IgnoreWarnings -WarningAction SilentlyContinue -TypeDefinition @'
using System;
using System.Diagnostics;
using System.Runtime.InteropServices;
public static class OmokiHotkey {
    private delegate IntPtr HookProc(int nCode, IntPtr wParam, IntPtr lParam);
    private static HookProc _proc = Callback;
    private static IntPtr _hook = IntPtr.Zero;
    private static bool _swallowUp = false;
    public static volatile int Pressed = 0;
    public static volatile int Mode = 1;   // 1 = Win+Space, 2 = Ctrl+Alt+Space

    [DllImport("user32.dll", SetLastError = true)] private static extern IntPtr SetWindowsHookEx(int idHook, HookProc fn, IntPtr hMod, uint threadId);
    [DllImport("user32.dll", SetLastError = true)] private static extern bool UnhookWindowsHookEx(IntPtr hhk);
    [DllImport("user32.dll")] private static extern IntPtr CallNextHookEx(IntPtr hhk, int nCode, IntPtr wParam, IntPtr lParam);
    [DllImport("user32.dll")] private static extern short GetAsyncKeyState(int vKey);
    [DllImport("user32.dll")] private static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] private static extern IntPtr GetModuleHandle(string name);

    public static bool Start() {
        if (_hook != IntPtr.Zero) return true;
        using (Process p = Process.GetCurrentProcess())
        using (ProcessModule m = p.MainModule) {
            _hook = SetWindowsHookEx(13, _proc, GetModuleHandle(m.ModuleName), 0);   // WH_KEYBOARD_LL
        }
        return _hook != IntPtr.Zero;
    }
    public static void Stop() { if (_hook != IntPtr.Zero) { UnhookWindowsHookEx(_hook); _hook = IntPtr.Zero; } }
    private static bool Down(int vk) { return (GetAsyncKeyState(vk) & 0x8000) != 0; }

    private static IntPtr Callback(int nCode, IntPtr wParam, IntPtr lParam) {
        if (nCode >= 0) {
            int vk = Marshal.ReadInt32(lParam);
            int msg = wParam.ToInt32();
            bool isDown = (msg == 0x100 || msg == 0x104);
            bool isUp = (msg == 0x101 || msg == 0x105);
            if (vk == 0x20) {
                if (isDown) {
                    bool win = Down(0x5B) || Down(0x5C);
                    bool ctrl = Down(0x11), alt = Down(0x12), shift = Down(0x10);
                    bool hit = (Mode == 1) ? (win && !ctrl && !alt && !shift) : (ctrl && alt && !win && !shift);
                    if (hit) {
                        if (!_swallowUp) Pressed++;
                        _swallowUp = true;
                        keybd_event(0xE8, 0, 0, UIntPtr.Zero); keybd_event(0xE8, 0, 2, UIntPtr.Zero); // 시작 메뉴가 열리지 않게 + 포커스 권한
                        return (IntPtr)1;
                    }
                } else if (isUp && _swallowUp) {
                    _swallowUp = false;
                    return (IntPtr)1;
                }
            }
        }
        return CallNextHookEx(_hook, nCode, wParam, lParam);
    }
}
'@
}
if (-not ('OmokiWin' -as [type])) {
    Add-Type -IgnoreWarnings -WarningAction SilentlyContinue -TypeDefinition @'
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class OmokiWin {
    private delegate bool EnumProc(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] private static extern bool EnumWindows(EnumProc f, IntPtr l);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] private static extern bool ShowWindow(IntPtr h, int cmd);
    [DllImport("user32.dll")] private static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int w, int hgt, uint flags);
    [DllImport("user32.dll")] private static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] private static extern bool SetForegroundWindow(IntPtr h);
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    // 제목으로 창을 찾아 위치·크기 맞추기. 이미 맞으면 0, 옮겼으면 1, 못 찾으면 -1
    public static int PlaceByTitle(string title, int x, int y, int w, int hgt) {
        int res = -1;
        EnumWindows(delegate (IntPtr h, IntPtr l) {
            if (IsWindowVisible(h)) {
                StringBuilder sb = new StringBuilder(512);
                GetWindowText(h, sb, 512);
                if (sb.ToString().StartsWith(title)) {
                    RECT r; GetWindowRect(h, out r);
                    if (Math.Abs(r.Left - x) <= 2 && Math.Abs(r.Top - y) <= 2 && Math.Abs((r.Right - r.Left) - w) <= 2 && Math.Abs((r.Bottom - r.Top) - hgt) <= 2) { if (res < 0) res = 0; }
                    else { SetWindowPos(h, IntPtr.Zero, x, y, w, hgt, 0x0004); res = 1; }
                    SetForegroundWindow(h);
                    return false;
                }
            }
            return true;
        }, IntPtr.Zero);
        return res;
    }
    [DllImport("user32.dll")] private static extern bool IsWindow(IntPtr h);
    [DllImport("user32.dll")] private static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
    public static IntPtr FindByTitle(string title) {
        IntPtr found = IntPtr.Zero;
        EnumWindows(delegate (IntPtr h, IntPtr l) {
            StringBuilder sb = new StringBuilder(512);
            GetWindowText(h, sb, 512);
            if (sb.ToString().StartsWith(title)) { found = h; return false; }
            return true;
        }, IntPtr.Zero);
        return found;
    }
    public static bool Alive(IntPtr h) { return h != IntPtr.Zero && IsWindow(h); }
    public static bool Visible(IntPtr h) { return h != IntPtr.Zero && IsWindowVisible(h); }
    public static void Hide(IntPtr h) { if (h != IntPtr.Zero) ShowWindow(h, 0); }
    public static void VoiceTyping() {
        keybd_event(0x5B, 0, 0, UIntPtr.Zero); keybd_event(0x48, 0, 0, UIntPtr.Zero);
        keybd_event(0x48, 0, 2, UIntPtr.Zero); keybd_event(0x5B, 0, 2, UIntPtr.Zero);
    }
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern IntPtr SendMessage(IntPtr h, int msg, IntPtr w, string l);
    public static void SetCue(IntPtr h, string text) { SendMessage(h, 0x1501, new IntPtr(1), text); }
    [DllImport("user32.dll")] private static extern bool PostMessage(IntPtr h, uint msg, IntPtr w, IntPtr l);
    public static void Close(IntPtr h) { if (h != IntPtr.Zero) PostMessage(h, 0x0010, IntPtr.Zero, IntPtr.Zero); }
    // 숨겨 둔 창을 원하는 자리·크기로 옮긴 뒤 보여주고 앞으로 가져오기
    public static void ShowAt(IntPtr h, int x, int y, int w, int hgt) {
        if (h == IntPtr.Zero) return;
        SetWindowPos(h, new IntPtr(-1), x, y, w, hgt, 0x0010);        // 맨 위, 자리·크기 (아직 숨김 상태)
        ShowWindow(h, 5);                                              // SW_SHOW
        keybd_event(0xE8, 0, 0, UIntPtr.Zero); keybd_event(0xE8, 0, 2, UIntPtr.Zero);  // 포커스 가져오기 허용
        SetForegroundWindow(h);
    }
    [DllImport("user32.dll")] private static extern IntPtr SetThreadDpiAwarenessContext(IntPtr ctx);
    [DllImport("gdi32.dll")] private static extern IntPtr CreateRoundRectRgn(int x1, int y1, int x2, int y2, int w, int h);
    [DllImport("gdi32.dll")] private static extern IntPtr CreatePolygonRgn(PT[] pts, int n, int mode);
    [DllImport("gdi32.dll")] private static extern int CombineRgn(IntPtr dst, IntPtr a, IntPtr b, int mode);
    [DllImport("gdi32.dll")] private static extern bool DeleteObject(IntPtr o);
    [DllImport("user32.dll")] private static extern int SetWindowRgn(IntPtr h, IntPtr rgn, bool redraw);
    [StructLayout(LayoutKind.Sequential)] public struct PT { public int X, Y; public PT(int x, int y) { X = x; Y = y; } }
    [DllImport("user32.dll")] private static extern IntPtr MonitorFromWindow(IntPtr h, uint flags);
    [DllImport("user32.dll")] private static extern bool GetMonitorInfo(IntPtr m, ref MONINFO mi);
    [DllImport("shcore.dll")] private static extern int GetDpiForMonitor(IntPtr m, int type, out uint dx, out uint dy);
    [StructLayout(LayoutKind.Sequential)] public struct MONINFO { public int cbSize; public RECT rcMonitor; public RECT rcWork; public uint dwFlags; }
    // 오목이가 있는 모니터의 작업 영역 오른쪽 아래에 창 놓기 (실제 화면 픽셀 기준). 이미 그 자리면 0, 옮겼으면 1, 못 찾으면 -1
    [DllImport("user32.dll", EntryPoint = "GetWindowLongPtrW")] private static extern IntPtr GetWindowLongPtr64(IntPtr h, int i);
    [DllImport("user32.dll", EntryPoint = "SetWindowLongPtrW")] private static extern IntPtr SetWindowLongPtr64(IntPtr h, int i, IntPtr v);
    [DllImport("user32.dll", EntryPoint = "GetWindowLongW")] private static extern int GetWindowLong32(IntPtr h, int i);
    [DllImport("user32.dll", EntryPoint = "SetWindowLongW")] private static extern int SetWindowLong32(IntPtr h, int i, int v);
    // 창의 제목줄·크기조절 테두리 속성 끄기. 바꿨으면 true
    public static bool StripCaption(IntPtr h) {
        if (h == IntPtr.Zero) return false;
        long st = IntPtr.Size == 8 ? GetWindowLongPtr64(h, -16).ToInt64() : GetWindowLong32(h, -16);
        long mask = 0x00C00000L | 0x00040000L | 0x00080000L | 0x00020000L | 0x00010000L;
        if ((st & mask) == 0) return false;
        long ns = st & ~mask;
        if (IntPtr.Size == 8) SetWindowLongPtr64(h, -16, new IntPtr(ns)); else SetWindowLong32(h, -16, (int)ns);
        SetWindowPos(h, IntPtr.Zero, 0, 0, 0, 0, 0x0020 | 0x0002 | 0x0001 | 0x0004 | 0x0010);
        return true;
    }
    // ---- 다른 창 위에 앉기 ----
    [DllImport("user32.dll")] private static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll")] private static extern bool IsZoomed(IntPtr h);
    [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern int GetClassName(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] private static extern int GetWindowTextLength(IntPtr h);
    [DllImport("dwmapi.dll")] private static extern int DwmGetWindowAttribute(IntPtr h, int attr, out int val, int size);
    private static uint _myPid = (uint)System.Diagnostics.Process.GetCurrentProcess().Id;
    private static bool Cloaked(IntPtr h) { int c = 0; try { DwmGetWindowAttribute(h, 14, out c, 4); } catch { } return c != 0; }
    private static long ExStyle(IntPtr h) { return IntPtr.Size == 8 ? GetWindowLongPtr64(h, -20).ToInt64() : GetWindowLong32(h, -20); }
    // 앉을 수 있는 보통 창인지 (내 창·최소화·최대화·숨김·도구창·바탕화면·작업표시줄 제외)
    private static bool Perchable(IntPtr h) {
        if (!IsWindowVisible(h) || IsIconic(h) || IsZoomed(h) || Cloaked(h)) return false;
        uint pid; GetWindowThreadProcessId(h, out pid); if (pid == _myPid) return false;
        if ((ExStyle(h) & 0x80) != 0) return false;
        if (GetWindowTextLength(h) == 0) return false;
        StringBuilder c = new StringBuilder(64); GetClassName(h, c, 64);
        string cn = c.ToString();
        if (cn == "Progman" || cn == "WorkerW" || cn == "Shell_TrayWnd" || cn == "Shell_SecondaryTrayWnd") return false;
        return true;
    }
    // 화면에 보이는 남의 창(가리는 창 판단용)
    private static bool Blocking(IntPtr h) {
        if (!IsWindowVisible(h) || IsIconic(h) || Cloaked(h)) return false;
        uint pid; GetWindowThreadProcessId(h, out pid); if (pid == _myPid) return false;
        StringBuilder c = new StringBuilder(64); GetClassName(h, c, 64);
        string cn = c.ToString();
        if (cn == "Progman" || cn == "WorkerW") return false;
        return true;
    }
    // 앉을 창의 위치: [왼쪽, 위, 오른쪽]. 더 이상 앉을 수 없으면 null
    public static int[] PerchRect(IntPtr h) {
        if (h == IntPtr.Zero || !IsWindow(h) || !Perchable(h)) return null;
        RECT r; GetWindowRect(h, out r);
        return new int[] { r.Left, r.Top, r.Right };
    }
    // 떨어지는 중: x 위치에서 발이 y0~y1 사이로 지나가는 창 윗변을 찾기 (가려진 곳은 제외). 없으면 0
    public static long FindLanding(int x, int y0, int y1) {
        IntPtr found = IntPtr.Zero;
        System.Collections.Generic.List<IntPtr> above = new System.Collections.Generic.List<IntPtr>();
        EnumWindows(delegate (IntPtr h, IntPtr l) {
            if (Perchable(h)) {
                RECT r; GetWindowRect(h, out r);
                if (x >= r.Left + 10 && x <= r.Right - 10 && r.Top >= y0 && r.Top <= y1) {
                    // 위에 있는 창들이 이 창 윗변을 가리고 있는지
                    foreach (IntPtr a in above) { RECT ar; GetWindowRect(a, out ar); if (x >= ar.Left && x <= ar.Right && r.Top + 2 >= ar.Top && r.Top + 2 <= ar.Bottom) return true; }
                    found = h; return false;
                }
            }
            if (Blocking(h)) above.Add(h);
            return true;
        }, IntPtr.Zero);
        return found.ToInt64();
    }
    // 앉아 있는 창 윗변(x, y)이 다른 창에 가려졌는지
    public static bool CoveredAt(IntPtr target, int x, int y) {
        bool covered = false;
        EnumWindows(delegate (IntPtr h, IntPtr l) {
            if (h == target) return false;
            if (Blocking(h)) { RECT r; GetWindowRect(h, out r); if (x >= r.Left && x <= r.Right && y >= r.Top && y <= r.Bottom) { covered = true; return false; } }
            return true;
        }, IntPtr.Zero);
        return covered;
    }
    public static IntPtr EnterPerMonitor() { try { return SetThreadDpiAwarenessContext(new IntPtr(-4)); } catch { return IntPtr.Zero; } }
    public static void LeaveDpi(IntPtr old) { if (old != IntPtr.Zero) { try { SetThreadDpiAwarenessContext(old); } catch { } } }
    [DllImport("dwmapi.dll")] private static extern int DwmSetWindowAttribute(IntPtr h, int attr, ref int val, int size);
    public static void RoundCorners(IntPtr h) { int v = 2; try { DwmSetWindowAttribute(h, 33, ref v, 4); } catch { } }
    public static void ShowFront(IntPtr h) {
        if (h == IntPtr.Zero) return;
        ShowWindow(h, 5);
        keybd_event(0xE8, 0, 0, UIntPtr.Zero); keybd_event(0xE8, 0, 2, UIntPtr.Zero);
        SetForegroundWindow(h);
    }
    public static bool IsFront(IntPtr h) { return h != IntPtr.Zero && GetForegroundWindow() == h; }
    [DllImport("user32.dll")] private static extern IntPtr GetForegroundWindow();
    public static int PlaceBottomRightHwnd(IntPtr h, IntPtr bird, int cssW, int cssH, int marginCss) {
        if (h == IntPtr.Zero) return -1;
        return PlaceCore(h, bird, cssW, cssH, marginCss);
    }
    public static int PlaceBottomRight(string title, IntPtr bird, int cssW, int cssH, int marginCss) {
        IntPtr h = FindByTitle(title);
        if (h == IntPtr.Zero || !IsWindowVisible(h)) return -1;
        return PlaceCore(h, bird, cssW, cssH, marginCss);
    }
    private static int PlaceCore(IntPtr h, IntPtr bird, int cssW, int cssH, int marginCss) {
        IntPtr old = IntPtr.Zero;
        try { old = SetThreadDpiAwarenessContext(new IntPtr(-4)); } catch { }
        try {
            IntPtr mon = MonitorFromWindow(bird, 2);
            MONINFO mi = new MONINFO(); mi.cbSize = Marshal.SizeOf(typeof(MONINFO));
            GetMonitorInfo(mon, ref mi);
            uint dx = 96, dy = 96;
            try { GetDpiForMonitor(mon, 0, out dx, out dy); } catch { }
            double s = dx / 96.0;
            int w = (int)Math.Round(cssW * s), hh = (int)Math.Round(cssH * s), m = (int)Math.Round(marginCss * s);
            hh = Math.Min(hh, (mi.rcWork.Bottom - mi.rcWork.Top) - m * 2);
            int x = mi.rcWork.Right - w - m, y = mi.rcWork.Bottom - hh - m;
            RECT r; GetWindowRect(h, out r);
            if (Math.Abs(r.Left - x) <= 2 && Math.Abs(r.Top - y) <= 2 && Math.Abs((r.Right - r.Left) - w) <= 2 && Math.Abs((r.Bottom - r.Top) - hh) <= 2) return 0;
            SetWindowPos(h, IntPtr.Zero, x, y, w, hh, 0x0014);
            return 1;
        } finally {
            if (old != IntPtr.Zero) { try { SetThreadDpiAwarenessContext(old); } catch { } }
        }
    }
    private static int[] _rg = null;
    [DllImport("gdi32.dll")] private static extern IntPtr CreateRectRgn(int a, int b, int c, int d);
    [DllImport("user32.dll")] private static extern int GetWindowRgn(IntPtr h, IntPtr rgn);
    [DllImport("gdi32.dll")] private static extern int GetRgnBox(IntPtr rgn, out RECT r);
    private static void ApplyRegion(IntPtr h) {
        if (_rg == null || h == IntPtr.Zero) return;
        int side = _rg[0], cap = _rg[1], cw = _rg[2], ch = _rg[3], tail = _rg[4], tailH = _rg[5], round = _rg[6];
        int cardB = cap + ch - tailH;
        IntPtr r1 = CreateRoundRectRgn(side, cap, side + cw + 1, cardB + 1, round, round);
        PT[] t = new PT[] { new PT(side + tail - tailH, cardB - 3), new PT(side + tail + tailH, cardB - 3), new PT(side + tail, cap + ch) };
        IntPtr r2 = CreatePolygonRgn(t, 3, 1);
        CombineRgn(r1, r1, r2, 2);
        DeleteObject(r2);
        SetWindowRgn(h, r1, true);
    }
    // 보이는 동안 크롬이 모양을 풀어버렸으면 다시 잘라내기. 다시 잘랐으면 true
    public static bool KeepRegion(IntPtr h) {
        if (_rg == null || h == IntPtr.Zero || !IsWindowVisible(h)) return false;
        IntPtr tmp = CreateRectRgn(0, 0, 0, 0);
        int kind = GetWindowRgn(h, tmp);
        RECT box; GetRgnBox(tmp, out box);
        DeleteObject(tmp);
        // 모양이 없거나, 우리가 정한 모양(제목줄 아래부터 시작)이 아니면 다시 잘라내기
        if (kind == 0 || box.Top != _rg[1] || box.Left != _rg[0]) { ApplyRegion(h); return true; }
        return false;
    }
    // 오목이 창(bird)의 실제 위치를 기준으로, 그 모니터 배율에 맞춰 말풍선 모양 창을 바로 위에 보여줌.
    // cssW/cssH: 내용 크기, capCss/sideCss: 크롬 제목줄·테두리 두께(CSS px). 반환값: 꼬리 위치(CSS px)
    public static int ShowBubbleNear(IntPtr h, IntPtr bird, int cssW, int cssH, int capCss, int sideCss) {
        if (h == IntPtr.Zero || bird == IntPtr.Zero) return cssW / 2;
        IntPtr old = IntPtr.Zero;
        try { old = SetThreadDpiAwarenessContext(new IntPtr(-4)); } catch { }
        try {
            RECT b; GetWindowRect(bird, out b);
            IntPtr mon = MonitorFromWindow(bird, 2);
            MONINFO mi = new MONINFO(); mi.cbSize = Marshal.SizeOf(typeof(MONINFO));
            GetMonitorInfo(mon, ref mi);
            uint dx = 96, dy = 96;
            try { GetDpiForMonitor(mon, 0, out dx, out dy); } catch { }
            double s = dx / 96.0;
            int cw = (int)Math.Round(cssW * s), ch = (int)Math.Round(cssH * s);
            int cap = (int)Math.Round(capCss * s), side = (int)Math.Round(sideCss * s);
            int tailH = (int)Math.Round(12 * s), round = (int)Math.Round(28 * s);
            int cx = (b.Left + b.Right) / 2;
            int px = cx - cw / 2;
            px = Math.Max(mi.rcWork.Left + 4, Math.Min(px, mi.rcWork.Right - cw - 4));
            int py = Math.Max(mi.rcWork.Top + 4, b.Top - ch + (int)Math.Round(8 * s));
            int tail = Math.Max((int)(28 * s), Math.Min(cw - (int)(28 * s), cx - px));
            // 숨긴 채로 옮기고 (모니터가 바뀌면 크롬이 크기를 다시 잡으므로 두 번)
            for (int i = 0; i < 2; i++) SetWindowPos(h, new IntPtr(-1), px - side, py - cap, cw + side * 2, ch + cap + side, 0x0010);
            _rg = new int[] { side, cap, cw, ch, tail, tailH, round };
            ApplyRegion(h);
            ShowWindow(h, 5);
            keybd_event(0xE8, 0, 0, UIntPtr.Zero); keybd_event(0xE8, 0, 2, UIntPtr.Zero);
            SetForegroundWindow(h);
            ApplyRegion(h);   // 앞으로 가져올 때 크롬이 모양을 풀기 때문에 그 다음에 다시
            return (int)Math.Round(tail / s);
        } finally {
            if (old != IntPtr.Zero) { try { SetThreadDpiAwarenessContext(old); } catch { } }
        }
    }
    public static int HideByTitle(string title) {
        int n = 0;
        EnumWindows(delegate (IntPtr h, IntPtr l) {
            if (IsWindowVisible(h)) {
                StringBuilder sb = new StringBuilder(512);
                GetWindowText(h, sb, 512);
                if (sb.ToString().StartsWith(title)) { ShowWindow(h, 0); n++; }
            }
            return true;
        }, IntPtr.Zero);
        return n;
    }
}
'@
}
$script:HotkeySeen = 0
function Set-HotkeyMode { [OmokiHotkey]::Mode = $(if ($Cfg.hotkey -eq 'ctrlalt') { 2 } else { 1 }) }

# --- 빠른 입력 말풍선 (오목이가 직접 그리는 창) ---
$QW = 380; $QCardH = 108; $QTailH = 12
$Q = @{ kind = $null; tail = 190; voiceAt = [datetime]::MinValue; closeAt = [datetime]::MinValue; idleAt = [datetime]::MinValue
       action = $null; prevFg = [IntPtr]::Zero; pasteHwnd = [IntPtr]::Zero; pasteAt = [datetime]::MinValue; pasteStage = 0; foot = 'Enter 등록 · Esc 닫기 · / 바로가기·명령 · = 계산' }
$qInk   = [System.Drawing.Color]::FromArgb(58, 53, 50)
$qMuted = [System.Drawing.Color]::FromArgb(100, 107, 122)
$qTrack = [System.Drawing.Color]::FromArgb(233, 236, 243)
$qAccent = [System.Drawing.Color]::FromArgb(66, 99, 235)
$qFont  = New-Object System.Drawing.Font('Malgun Gothic', 12)
$qSmall = New-Object System.Drawing.Font('Malgun Gothic', 9)
$qBold  = New-Object System.Drawing.Font('Malgun Gothic', 9, [System.Drawing.FontStyle]::Bold)

$qf = New-Object System.Windows.Forms.Form
$qf.FormBorderStyle = 'None'; $qf.ShowInTaskbar = $false; $qf.TopMost = $true; $qf.StartPosition = 'Manual'
$qf.BackColor = [System.Drawing.Color]::White; $qf.KeyPreview = $true
$qf.ClientSize = New-Object System.Drawing.Size($QW, ($QCardH + $QTailH))
try { $qf.GetType().GetProperty('DoubleBuffered', [System.Reflection.BindingFlags]'Instance,NonPublic').SetValue($qf, $true, $null) } catch { }

function New-QPath([int]$tail) {
    # 둥근 카드 + 아래 꼬리 (윤곽선 한 개로)
    $r = 14; $w = $QW - 2; $h = $QCardH - 2; $x = 1; $y = 1
    $p = New-Object System.Drawing.Drawing2D.GraphicsPath
    $p.AddArc($x, $y, $r*2, $r*2, 180, 90)
    $p.AddArc($x + $w - $r*2, $y, $r*2, $r*2, 270, 90)
    $p.AddArc($x + $w - $r*2, $y + $h - $r*2, $r*2, $r*2, 0, 90)
    $p.AddLine(($tail + 11), ($y + $h), $tail, ($y + $h + $QTailH - 1))
    $p.AddLine($tail, ($y + $h + $QTailH - 1), ($tail - 11), ($y + $h))
    $p.AddArc($x, $y + $h - $r*2, $r*2, $r*2, 90, 90)
    $p.CloseFigure()
    return $p
}
function Set-QShape {
    $p = New-QPath $Q.tail
    # 테두리까지 다 보이도록 1px 넓힌 모양으로 자르기
    $big = $p.Clone(); $pen = New-Object System.Drawing.Pen([System.Drawing.Color]::Black, 3)
    $big.Widen($pen); $pen.Dispose()
    $rg = New-Object System.Drawing.Region($p); $rg.Union($big)
    $qf.Region = $rg
    $p.Dispose(); $big.Dispose()
    $qf.Invalidate()
}
$qf.add_Paint({
    param($sx, $e)
    $g = $e.Graphics
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $p = New-QPath $Q.tail
    $g.FillPath([System.Drawing.Brushes]::White, $p)
    $pen = New-Object System.Drawing.Pen($qInk, 2)
    $g.DrawPath($pen, $p); $pen.Dispose(); $p.Dispose()
    # 종류 선택 칸 배경
    $tb = New-Object System.Drawing.Drawing2D.GraphicsPath
    $tr = New-Object System.Drawing.Rectangle(14, 52, 150, 26); $rr = 8
    $tb.AddArc($tr.X, $tr.Y, $rr*2, $rr*2, 180, 90); $tb.AddArc($tr.Right - $rr*2, $tr.Y, $rr*2, $rr*2, 270, 90)
    $tb.AddArc($tr.Right - $rr*2, $tr.Bottom - $rr*2, $rr*2, $rr*2, 0, 90); $tb.AddArc($tr.X, $tr.Bottom - $rr*2, $rr*2, $rr*2, 90, 90); $tb.CloseFigure()
    $br = New-Object System.Drawing.SolidBrush($qTrack); $g.FillPath($br, $tb); $br.Dispose(); $tb.Dispose()
})

function New-QLabel([string]$text, [int]$x, [int]$y, [int]$w, [int]$h, $font, $color) {
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $text; $l.Location = New-Object System.Drawing.Point($x, $y); $l.Size = New-Object System.Drawing.Size($w, $h)
    $l.Font = $font; $l.ForeColor = $color; $l.BackColor = [System.Drawing.Color]::Transparent
    $qf.Controls.Add($l); return $l
}

$qText = New-Object System.Windows.Forms.TextBox
$qText.BorderStyle = 'None'; $qText.Font = $qFont
$qText.Location = New-Object System.Drawing.Point(18, 17); $qText.Size = New-Object System.Drawing.Size(262, 26)
$qf.Controls.Add($qText)

# 둥근 아이콘 버튼 (직접 그림)
function New-QButton([int]$x, [string]$kind) {
    $b = New-Object System.Windows.Forms.Label
    $b.Location = New-Object System.Drawing.Point($x, 12); $b.Size = New-Object System.Drawing.Size(34, 34)
    $b.Cursor = [System.Windows.Forms.Cursors]::Hand; $b.Tag = $kind
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath; $path.AddEllipse(0, 0, 34, 34)
    $b.Region = New-Object System.Drawing.Region((New-Object System.Drawing.RectangleF(0, 0, 34, 34)))
    $b.add_Paint({
        param($sx, $e)
        $g = $e.Graphics; $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $g.Clear([System.Drawing.Color]::White)
        $bgx = if ($sx.Tag -eq 'add') { $qAccent } else { $qTrack }
        $fg = if ($sx.Tag -eq 'add') { [System.Drawing.Color]::White } else { $qInk }
        $br = New-Object System.Drawing.SolidBrush($bgx); $g.FillEllipse($br, 0, 0, 33, 33); $br.Dispose()
        $pen = New-Object System.Drawing.Pen($fg, 2.2); $pen.StartCap = 'Round'; $pen.EndCap = 'Round'
        if ($sx.Tag -eq 'add') { $g.DrawLine($pen, 17, 10, 17, 24); $g.DrawLine($pen, 10, 17, 24, 17) }
        else {
            $g.DrawArc($pen, 13, 8, 8, 8, 180, 180); $g.DrawLine($pen, 13, 12, 13, 17); $g.DrawLine($pen, 21, 12, 21, 17)
            $g.DrawArc($pen, 13, 13, 8, 8, 0, 180)
            $g.DrawArc($pen, 10, 12, 14, 11, 0, 180); $g.DrawLine($pen, 17, 23, 17, 26)
        }
        $pen.Dispose()
    })
    $qf.Controls.Add($b); return $b
}
$qMic = New-QButton 288 'mic'
$qAdd = New-QButton 330 'add'

$qKindLabels = @{}
$kx = 17
foreach ($k in @(@('todo','할 일'), @('event','일정'), @('memo','메모'))) {
    $l = New-QLabel $k[1] $kx 55 46 20 $qSmall $qMuted
    $l.TextAlign = 'MiddleCenter'; $l.Cursor = [System.Windows.Forms.Cursors]::Hand; $l.Tag = $k[0]
    $l.add_Click({ param($sx, $e) $Q.kind = [string]$sx.Tag; Update-QPreview; $qText.Focus() })
    $qKindLabels[$k[0]] = $l
    $kx += 48
}
$qPreview = New-QLabel '' 172 56 196 20 $qBold $qAccent
$qPreview.AutoEllipsis = $true
$qFoot = New-QLabel 'Enter 등록 · Esc 닫기 · 마이크: 음성 입력' 14 84 352 18 $qSmall $qMuted
$qFoot.TextAlign = 'MiddleCenter'

function Update-QPreview {
    $text = $qText.Text.Trim()
    $kind = $Q.kind
    $p = $null
    $Q.action = $null
    if ($text -and -not $kind) {
        $a = $null
        try { $a = Get-QuickAction $text } catch { Write-Log "빠른 실행 해석 오류: $_" }
        if ($a) {
            $Q.action = $a
            foreach ($l in $qKindLabels.Values) { $l.BackColor = $qTrack; $l.ForeColor = $qMuted; $l.Font = $qSmall }
            $qPreview.Text = [string]$a.label
            $qPreview.ForeColor = if ($a.type -eq 'none') { $qMuted } else { $qAccent }
            if ($Q.closeAt -eq [datetime]::MinValue) { $qFoot.ForeColor = $qMuted; $qFoot.Text = (Get-ActionHint $a) }
            return
        }
    }
    if ($Q.closeAt -eq [datetime]::MinValue) { $qFoot.ForeColor = $qMuted; $qFoot.Text = $Q.foot }
    if ($text) { $p = Parse-When $text; if (-not $kind) { $kind = Guess-Kind $text $p } }
    if (-not $kind) { $kind = 'todo' }
    foreach ($k in $qKindLabels.Keys) {
        $l = $qKindLabels[$k]
        if ($k -eq $kind) { $l.BackColor = [System.Drawing.Color]::White; $l.ForeColor = $qInk; $l.Font = $qBold }
        else { $l.BackColor = $qTrack; $l.ForeColor = $qMuted; $l.Font = $qSmall }
    }
    if (-not $text) { $qPreview.Text = ''; $qPreview.ForeColor = $qMuted; return }
    if ($kind -eq 'memo') { $qPreview.Text = '메모로 저장해요'; $qPreview.ForeColor = $qMuted; return }
    $qPreview.ForeColor = $qAccent
    if ($kind -eq 'event') { $when = Format-When $p.due $p.hasTime; $qPreview.Text = if ($when) { "$when · $($p.title)" } else { $p.title } }
    else { $qPreview.Text = Get-TodoPreview $text }
}
$qText.add_TextChanged({ Update-QPreview; $Q.idleAt = (Get-Date).AddSeconds(90); try { Update-Slash } catch { Write-Log "명령 목록 오류: $_" } })

function Submit-Quick {
    $text = $qText.Text.Trim()
    if (-not $text) { return }
    if ($Q.action -and -not $Q.kind) {
        $r = $null
        try { $r = Run-QuickAction $Q.action $false } catch { Write-Log "빠른 실행 오류: $_"; $r = @{ message = '실행하지 못했어요'; fail = $true } }
        if ($r.fail) { $qFoot.ForeColor = [System.Drawing.Color]::FromArgb(217, 61, 66); $qFoot.Text = [string]$r.message; return }
        $qText.Clear(); $Q.action = $null
        if ($r.hide) { Hide-Quick; if ($r.message -and -not $r.said) { Show-Bubble ([string]$r.message) 3 }; return }
        $qFoot.ForeColor = [System.Drawing.Color]::FromArgb(15, 159, 127)
        $qFoot.Text = [string]$r.message
        $Q.closeAt = (Get-Date).AddMilliseconds(1600)
        return
    }
    $kind = $Q.kind
    if (-not $kind) { $kind = Guess-Kind $text (Parse-When $text) }
    $r = Invoke-Api '/api/quick' ([pscustomobject]@{ text = $text; kind = $kind })
    $qText.Clear(); $Q.kind = $null; Update-QPreview
    if ($r.form) {
        $UI.prefill = $r.form; Open-Notebook 'event'
        Hide-Quick; return
    }
    $qFoot.ForeColor = [System.Drawing.Color]::FromArgb(15, 159, 127)
    $qFoot.Text = [string]$r.message
    $Q.closeAt = (Get-Date).AddMilliseconds(1100)
}
function Start-QVoice {
    $qf.Activate(); $qText.Focus()
    $Q.voiceAt = (Get-Date).AddMilliseconds(250)   # 창이 앞에 온 뒤 Win+H
}
$qText.add_KeyDown({
    param($sx, $e)
    if ($SM.open) {
        if ($e.KeyCode -eq 'Down') { $e.SuppressKeyPress = $true; Move-Slash 1; return }
        if ($e.KeyCode -eq 'Up') { $e.SuppressKeyPress = $true; Move-Slash -1; return }
        if ($e.KeyCode -eq 'PageDown') { $e.SuppressKeyPress = $true; Move-Slash 6; return }
        if ($e.KeyCode -eq 'PageUp') { $e.SuppressKeyPress = $true; Move-Slash -6; return }
        if ($e.KeyCode -eq 'Enter' -or $e.KeyCode -eq 'Tab') { $e.SuppressKeyPress = $true; Pick-Slash $SM.sel; return }
        if ($e.KeyCode -eq 'Escape') { $e.SuppressKeyPress = $true; Hide-Slash; $SM.dismissed = $qText.Text; return }
    }
    if ($e.KeyCode -eq 'Enter') { $e.SuppressKeyPress = $true; Submit-Quick }
    elseif ($e.KeyCode -eq 'Escape') { $e.SuppressKeyPress = $true; Hide-Quick }
})
$qText.add_PreviewKeyDown({ param($sx, $e) if ($SM.open -and $e.KeyCode -eq 'Tab') { $e.IsInputKey = $true } })

# ---------- / 를 치면 뜨는 명령 목록 ----------
$SM = @{ open = $false; items = @(); rows = @(); sel = 0; top = 0; dismissed = $null; rowH = 32; headH = 22; maxH = 330; hover = -1 }
$smForm = New-Object OmokiForm
$smForm.FormBorderStyle = 'None'; $smForm.ShowInTaskbar = $false; $smForm.TopMost = $true; $smForm.StartPosition = 'Manual'
$smForm.BackColor = [System.Drawing.Color]::White
$smForm.ClientSize = New-Object System.Drawing.Size($QW, 200)
$smTitle = New-Object System.Drawing.Font('Malgun Gothic', 10)
$smTitleB = New-Object System.Drawing.Font('Malgun Gothic', 10, [System.Drawing.FontStyle]::Bold)
$smSub = New-Object System.Drawing.Font('Malgun Gothic', 8.5)
$smHead = New-Object System.Drawing.Font('Malgun Gothic', 8, [System.Drawing.FontStyle]::Bold)
$smFaint = [System.Drawing.Color]::FromArgb(150, 156, 170)
$smSelBg = [System.Drawing.Color]::FromArgb(236, 241, 255)
$smFmt = New-Object System.Drawing.StringFormat([System.Drawing.StringFormatFlags]::NoWrap); $smFmt.Trimming = [System.Drawing.StringTrimming]::EllipsisCharacter
function Get-Cho([string]$sx) {
    $cho = 'ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ'
    $sb = New-Object System.Text.StringBuilder
    foreach ($ch in $sx.ToCharArray()) { $c = [int]$ch; if ($c -ge 0xAC00 -and $c -le 0xD7A3) { [void]$sb.Append($cho[[int][Math]::Floor(($c - 0xAC00) / 588)]) } elseif ($ch -ne ' ') { [void]$sb.Append($ch) } }
    return $sb.ToString()
}
function Get-SlashItems([string]$qx) {
    $ax = Get-Ast
    $all = New-Object System.Collections.ArrayList
    foreach ($it in @($ax.slash)) { if ($it -and [string]$it.p -ne 'and') { [void]$all.Add($it) } }
    foreach ($sn in @($Snips)) { if ($sn -and $sn.name) { [void]$all.Add([pscustomobject]@{ g = '상용구'; t = [string]$sn.name; s = '/' + [string]$sn.name; d = '복사해서 붙여 넣어요'; p = '' }) } }
    $nq = ($qx.ToLower() -replace '\s', '')
    if (-not $nq) { return @($all) }
    $jamo = $nq -match '^[ㄱ-ㅎ]+$'
    $out = @()
    foreach ($it in $all) {
        $hay = (([string]$it.t + ' ' + [string]$it.s + ' ' + [string]$it.d + ' ' + [string]$it.g).ToLower() -replace '\s', '')
        if ($hay.Contains($nq) -or ($jamo -and (Get-Cho ([string]$it.t)).Contains($nq))) { $out += $it }
    }
    return $out
}
function Build-SlashRows {
    $rows = @(); $last = $null; $i = 0
    foreach ($it in $SM.items) {
        if ([string]$it.g -ne $last) { $rows += @{ head = $true; text = [string]$it.g }; $last = [string]$it.g }
        $rows += @{ head = $false; it = $it; idx = $i }; $i++
    }
    $SM.rows = $rows
}
function Get-SlashRowY([int]$ri) { $y = 0; for ($k = 0; $k -lt $ri; $k++) { $y += $(if ($SM.rows[$k].head) { $SM.headH } else { $SM.rowH }) }; return $y }
function Get-SlashTotalH { return (Get-SlashRowY $SM.rows.Count) }
function Show-Slash {
    Build-SlashRows
    $total = Get-SlashTotalH
    $h = [Math]::Min($SM.maxH, $total + 36)
    $smForm.ClientSize = New-Object System.Drawing.Size($QW, $h)
    $wa = Get-WorkArea
    $y = $qf.Top - $h - 6
    if ($y -lt $wa.Top + 2) { $y = $qf.Bottom + 4 }
    $smForm.Location = New-Object System.Drawing.Point($qf.Left, $y)
    try { $pth = New-Object System.Drawing.Drawing2D.GraphicsPath; $r = 12
        $pth.AddArc(0, 0, $r*2, $r*2, 180, 90); $pth.AddArc($QW - $r*2 - 1, 0, $r*2, $r*2, 270, 90); $pth.AddArc($QW - $r*2 - 1, $h - $r*2 - 1, $r*2, $r*2, 0, 90); $pth.AddArc(0, $h - $r*2 - 1, $r*2, $r*2, 90, 90); $pth.CloseFigure()
        $smForm.Region = New-Object System.Drawing.Region($pth); $pth.Dispose() } catch { }
    if (-not $smForm.Visible) { $smForm.Show() }
    $SM.open = $true
    Ensure-SlashVisible
    $smForm.Invalidate()
}
function Hide-Slash { $SM.open = $false; if ($smForm.Visible) { $smForm.Hide() } }
function Ensure-SlashVisible {
    $ri = 0; for ($k = 0; $k -lt $SM.rows.Count; $k++) { if (-not $SM.rows[$k].head -and $SM.rows[$k].idx -eq $SM.sel) { $ri = $k; break } }
    $y = Get-SlashRowY $ri; $ylo = $y; if ($ri -gt 0 -and $SM.rows[$ri - 1].head) { $ylo = $y - $SM.headH }
    $view = $smForm.ClientSize.Height - 36
    if ($ylo -lt $SM.top) { $SM.top = $ylo }
    if ($y + $SM.rowH -gt $SM.top + $view) { $SM.top = $y + $SM.rowH - $view }
    $SM.top = [Math]::Max(0, [Math]::Min($SM.top, [Math]::Max(0, (Get-SlashTotalH) - $view)))
}
function Update-Slash {
    $tx = $qText.Text
    if (-not $tx.StartsWith('/') -or $tx.Contains(' ')) { Hide-Slash; $SM.dismissed = $null; return }
    if ($SM.dismissed -ne $null -and $SM.dismissed -eq $tx) { return }
    $SM.dismissed = $null
    $SM.items = @(Get-SlashItems $tx.Substring(1))
    if ($SM.items.Count -eq 0) { Hide-Slash; return }
    $SM.sel = 0; $SM.top = 0; $SM.hover = -1
    Show-Slash
}
function Move-Slash([int]$d) {
    if ($SM.items.Count -eq 0) { return }
    $SM.sel = [Math]::Max(0, [Math]::Min($SM.items.Count - 1, $SM.sel + $d))
    Ensure-SlashVisible; $smForm.Invalidate()
}
function Pick-Slash([int]$i) {
    if ($i -lt 0 -or $i -ge $SM.items.Count) { return }
    $it = $SM.items[$i]; $sv = [string]$it.s
    Hide-Slash
    $qText.Text = $sv; $qText.SelectionStart = $qText.Text.Length; $qText.Focus()
    if ($sv.EndsWith(' ')) { return }
    Submit-Quick
}
$smForm.add_Paint({
    param($sx, $e)
    $g = $e.Graphics
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::ClearTypeGridFit
    $W = $smForm.ClientSize.Width; $H = $smForm.ClientSize.Height
    $pen = New-Object System.Drawing.Pen($qInk, 2)
    $pp = New-Object System.Drawing.Drawing2D.GraphicsPath; $r = 12
    $pp.AddArc(1, 1, $r*2, $r*2, 180, 90); $pp.AddArc($W - $r*2 - 2, 1, $r*2, $r*2, 270, 90); $pp.AddArc($W - $r*2 - 2, $H - $r*2 - 2, $r*2, $r*2, 0, 90); $pp.AddArc(1, $H - $r*2 - 2, $r*2, $r*2, 90, 90); $pp.CloseFigure()
    $g.DrawPath($pen, $pp); $pp.Dispose(); $pen.Dispose()
    $view = $H - 36
    $g.SetClip((New-Object System.Drawing.Rectangle(2, 6, ($W - 4), $view)))
    $y = 6 - $SM.top
    $mb = New-Object System.Drawing.SolidBrush($qMuted); $ib = New-Object System.Drawing.SolidBrush($qInk); $fb = New-Object System.Drawing.SolidBrush($smFaint)
    $ab = New-Object System.Drawing.SolidBrush($qAccent); $sb = New-Object System.Drawing.SolidBrush($smSelBg)
    foreach ($row in $SM.rows) {
        $rh = $(if ($row.head) { $SM.headH } else { $SM.rowH })
        if ($y + $rh -ge 0 -and $y -le $view + 6) {
            if ($row.head) { $g.DrawString([string]$row.text, $smHead, $fb, 16, ($y + 6)) }
            else {
                $it = $row.it
                if ($row.idx -eq $SM.sel -or $row.idx -eq $SM.hover) {
                    $bp = New-Object System.Drawing.Drawing2D.GraphicsPath; $rx = New-Object System.Drawing.Rectangle(8, ($y + 2), ($W - 16), ($rh - 4)); $rr = 8
                    $bp.AddArc($rx.X, $rx.Y, $rr*2, $rr*2, 180, 90); $bp.AddArc($rx.Right - $rr*2, $rx.Y, $rr*2, $rr*2, 270, 90); $bp.AddArc($rx.Right - $rr*2, $rx.Bottom - $rr*2, $rr*2, $rr*2, 0, 90); $bp.AddArc($rx.X, $rx.Bottom - $rr*2, $rr*2, $rr*2, 90, 90); $bp.CloseFigure()
                    $g.FillPath($sb, $bp); $bp.Dispose()
                }
                $sel = ($row.idx -eq $SM.sel)
                $tf = $(if ($sel) { $smTitleB } else { $smTitle })
                $g.DrawString([string]$it.t, $tf, $(if ($sel) { $ab } else { $ib }), 18, ($y + 7))
                $tw = [int]$g.MeasureString([string]$it.t, $tf).Width
                $sub = $(if ($it.d) { [string]$it.d } else { [string]$it.s })
                $g.DrawString($sub, $smSub, $mb, (New-Object System.Drawing.RectangleF((22 + $tw), ($y + 9), ($W - 40 - $tw), 18)), $smFmt)
            }
        }
        $y += $rh
    }
    $g.ResetClip()
    $g.DrawString('↑↓ 고르기 · Enter 선택 · Esc 닫기', $smSub, $fb, 16, ($H - 26))
    $mb.Dispose(); $ib.Dispose(); $fb.Dispose(); $ab.Dispose(); $sb.Dispose()
})
function Get-SlashHit([int]$py) {
    $y = 6 - $SM.top
    foreach ($row in $SM.rows) { $rh = $(if ($row.head) { $SM.headH } else { $SM.rowH }); if ($py -ge $y -and $py -lt $y + $rh) { if ($row.head) { return -1 }; return [int]$row.idx }; $y += $rh }
    return -1
}
$smForm.add_MouseMove({ param($sx, $e) $h = Get-SlashHit $e.Y; if ($h -ne $SM.hover) { $SM.hover = $h; $smForm.Invalidate() } })
$smForm.add_MouseLeave({ $SM.hover = -1; $smForm.Invalidate() })
$smForm.add_MouseClick({ param($sx, $e) $h = Get-SlashHit $e.Y; if ($h -ge 0) { Pick-Slash $h } })
$smForm.add_MouseWheel({ param($sx, $e) $view = $smForm.ClientSize.Height - 36; $SM.top = [Math]::Max(0, [Math]::Min($SM.top - [int]($e.Delta / 2), [Math]::Max(0, (Get-SlashTotalH) - $view))); $smForm.Invalidate() })
$qf.add_KeyDown({ param($sx, $e) if ($e.KeyCode -eq 'Escape') { Hide-Quick } })
$qAdd.add_Click({ Submit-Quick })
$qMic.add_Click({ Start-QVoice })

function Prepare-Quick([bool]$fresh = $false) {
    # 예전 버전(크롬 창) 빠른 입력창이 남아 있으면 닫기
    for ($i = 0; $i -lt 3; $i++) {
        $old = [OmokiWin]::FindByTitle('오목이 빠른 입력')
        if ($old -eq [IntPtr]::Zero) { break }
        [OmokiWin]::Close($old); Start-Sleep -Milliseconds 200
    }
    try { [OmokiWin]::SetCue($qText.Handle, '무엇이든 말해 보세요 · 카톡 켜줘 · 오늘 일정 뭐야') } catch { }
}
function Open-Quick {
    $wa = Get-WorkArea
    $cx = [int]($form.Left + $form.Width / 2)
    $px = [Math]::Max($wa.Left + 4, [Math]::Min([int]($cx - $QW / 2), $wa.Right - $QW - 4))
    $py = [Math]::Max($wa.Top + 4, [int]($form.Top - ($QCardH + $QTailH) + 8))
    $Q.tail = [Math]::Max(28, [Math]::Min($QW - 28, $cx - $px))
    if (-not $qf.Visible) {
        $fg = [OmokiSys]::GetForegroundWindow()
        $own = @($qf.Handle, $form.Handle)
        try { $own += (Get-NbHwnd) } catch { }
        $Q.prevFg = if ($own -contains $fg) { [IntPtr]::Zero } else { $fg }
        $qText.Clear(); $Q.kind = $null; $Q.action = $null
        $qFoot.ForeColor = $qMuted
        $qFoot.Text = $Q.foot
        Update-QPreview
    }
    Set-QShape
    $qf.Location = New-Object System.Drawing.Point($px, $py)
    if (-not $qf.Visible) { $qf.Show() }
    $qf.Activate(); $qf.BringToFront(); $qText.Focus()
    $Q.closeAt = [datetime]::MinValue
    $Q.idleAt = (Get-Date).AddSeconds(90)
}
function Hide-Quick { $Q.closeAt = [datetime]::MinValue; try { Hide-Slash } catch { }; $qf.Hide() }
function Check-Quick {
    $now = Get-Date
    # 상용구: 하던 창으로 돌아가서 붙여넣기
    if ($Q.pasteStage -gt 0 -and $now -ge $Q.pasteAt) {
        if ($Q.pasteStage -eq 1) {
            try { [void][OmokiSys]::SetForegroundWindow($Q.pasteHwnd) } catch { }
            $Q.pasteStage = 2; $Q.pasteAt = $now.AddMilliseconds(180)
        } else {
            $Q.pasteStage = 0
            if ([OmokiSys]::GetForegroundWindow() -eq $Q.pasteHwnd) { try { [System.Windows.Forms.SendKeys]::SendWait('^v') } catch { } }
            else { Show-Bubble '상용구를 복사해 뒀어요. Ctrl+V 로 붙여 넣으세요.' 3 }
        }
    }
    if ($Q.voiceAt -ne [datetime]::MinValue -and $now -ge $Q.voiceAt) {
        $Q.voiceAt = [datetime]::MinValue
        if ($qf.Visible) { try { [OmokiWin]::VoiceTyping() } catch { } }
    }
    if ($qf.Visible -and $Q.closeAt -ne [datetime]::MinValue -and $now -ge $Q.closeAt) { Hide-Quick }
    if ($qf.Visible -and -not $qText.Text.Trim() -and $now -ge $Q.idleAt) { Hide-Quick }
    if ($qf.Visible) {
        # 오목이가 움직이면 말풍선도 따라가기
        $cx = [int]($form.Left + $form.Width / 2)
        $wa = Get-WorkArea
        $px = [Math]::Max($wa.Left + 4, [Math]::Min([int]($cx - $QW / 2), $wa.Right - $QW - 4))
        $py = [Math]::Max($wa.Top + 4, [int]($form.Top - ($QCardH + $QTailH) + 8))
        $tail = [Math]::Max(28, [Math]::Min($QW - 28, $cx - $px))
        if ($tail -ne $Q.tail) { $Q.tail = $tail; Set-QShape }
        if ($qf.Left -ne $px -or $qf.Top -ne $py) { $qf.Location = New-Object System.Drawing.Point($px, $py) }
    }
}
$script:LastHotkeyAt = [datetime]::MinValue
function Check-Hotkey {
    $n = [OmokiHotkey]::Pressed
    if ($n -eq $script:HotkeySeen) { return }
    $script:HotkeySeen = $n
    Wake-Up
    $now = Get-Date
    if (($now - $script:LastHotkeyAt).TotalMilliseconds -lt 450) {
        # 두 번 연달아 누르면 수첩
        $script:LastHotkeyAt = [datetime]::MinValue
        Hide-Quick
        Open-Notebook ''
        return
    }
    $script:LastHotkeyAt = $now
    Open-Quick
}

# ================= exe 실행 파일 / 바로가기 =================
$ExePath = Join-Path $PSScriptRoot 'Omoki.exe'
$IcoPath = Join-Path $PSScriptRoot 'omoki.ico'
$LauncherSrc = Join-Path $PSScriptRoot 'launcher\OmokiLauncher.cs'
$script:BuildProc = $null

function Set-LinkTarget($lnk) {
    if (Test-Path $ExePath) {
        $lnk.TargetPath = $ExePath; $lnk.Arguments = ''
    } else {
        $lnk.TargetPath = Join-Path $env:WINDIR 'System32\wscript.exe'
        $lnk.Arguments = '"' + (Join-Path $PSScriptRoot 'start.vbs') + '"'
    }
    $lnk.WorkingDirectory = $PSScriptRoot
    if (Test-Path $IcoPath) { $lnk.IconLocation = "$IcoPath,0" }
    $lnk.Description = '오목이 데스크탑 비서'
}

function Start-LauncherBuild {
    if (-not (Test-Path $LauncherSrc)) { return }
    $need = (-not (Test-Path $ExePath)) -or ((Get-Item $LauncherSrc).LastWriteTimeUtc -gt (Get-Item $ExePath).LastWriteTimeUtc) -or
            ((Test-Path $IcoPath) -and (Get-Item $IcoPath).LastWriteTimeUtc -gt (Get-Item $ExePath).LastWriteTimeUtc)
    if (-not $need) { Ensure-Shortcuts; return }
    $csc = @("$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe", "$env:WINDIR\Microsoft.NET\Framework\v4.0.30319\csc.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
    if (-not $csc) { Write-Log 'csc.exe 를 찾지 못해 exe 를 만들지 못했어요.'; Ensure-Shortcuts; return }
    $tmp = Join-Path $DataDir 'Omoki.build.exe'
    if (Test-Path $tmp) { Remove-Item $tmp -Force }
    $argList = '/nologo /target:winexe /optimize+ /r:System.Windows.Forms.dll /out:"' + $tmp + '"'
    if (Test-Path $IcoPath) { $argList += ' /win32icon:"' + $IcoPath + '"' }
    $argList += ' "' + $LauncherSrc + '"'
    $psi = New-Object System.Diagnostics.ProcessStartInfo($csc, $argList)
    $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    try { $script:BuildProc = [System.Diagnostics.Process]::Start($psi) } catch { Write-Log "exe 빌드 시작 실패: $_" }
}

function Check-LauncherBuild {
    $p = $script:BuildProc
    if (-not $p -or -not $p.HasExited) { return }
    $script:BuildProc = $null
    $tmp = Join-Path $DataDir 'Omoki.build.exe'
    if ($p.ExitCode -eq 0 -and (Test-Path $tmp)) {
        try { Copy-Item $tmp $ExePath -Force; Remove-Item $tmp -Force } catch { Write-Log "exe 복사 실패: $_" }
    } else {
        Write-Log ("exe 빌드 실패: " + $p.StandardOutput.ReadToEnd() + $p.StandardError.ReadToEnd())
    }
    Ensure-Shortcuts
}

function Ensure-Shortcuts {
    if (-not (Test-Path $ExePath)) { return }
    try {
        $ws = New-Object -ComObject WScript.Shell
        $made = @()
        $targets = @(
            @{ path = (Join-Path ([Environment]::GetFolderPath('Desktop')) 'Omoki.lnk'); flag = 'desktopLink' },
            @{ path = (Join-Path ([Environment]::GetFolderPath('Programs')) 'Omoki.lnk'); flag = 'startMenuLink' }
        )
        foreach ($t in $targets) {
            # 처음 한 번만 만들고, 지운 경우에는 다시 만들지 않음 (이미 있으면 대상만 최신으로)
            if ((Test-Path $t.path) -or -not $Cfg[$t.flag]) {
                $lnk = $ws.CreateShortcut($t.path); Set-LinkTarget $lnk; $lnk.Save()
                if (-not $Cfg[$t.flag]) { $Cfg[$t.flag] = $true; $made += $t.flag }
            }
        }
        if (Test-Path $StartupLink) { $lnk = $ws.CreateShortcut($StartupLink); Set-LinkTarget $lnk; $lnk.Save() }
        if ($made.Count -gt 0) { Save-Settings; Notify '바탕화면에 오목이 바로가기를 만들었어요!' 5 }
    } catch { Write-Log "바로가기 만들기 실패: $_" }
}

# ================= 업데이트 감지 → 자동 재시작 =================
$SelfFile = Join-Path $PSScriptRoot 'Omoki.ps1'
$SelfStamp = (Get-Item $SelfFile).LastWriteTimeUtc
$script:PendingStamp = $null
$script:Restarting = $false
function Watch-Self {
    try { $t = (Get-Item $SelfFile).LastWriteTimeUtc } catch { return }
    if ($t -eq $SelfStamp) { $script:PendingStamp = $null; return }
    # 파일 쓰기가 끝났는지 한 번 더 확인 (2초 동안 그대로면 재시작)
    if ($script:PendingStamp -and $t -eq $script:PendingStamp) { Restart-Omoki } else { $script:PendingStamp = $t }
}
function Restart-Omoki {
    if ($script:Restarting) { return }
    # 새 버전에 문법 오류가 있으면 다시 시작하지 않고 지금 버전으로 계속
    try {
        $tk = $null; $pe = $null
        [void][System.Management.Automation.Language.Parser]::ParseFile($SelfFile, [ref]$tk, [ref]$pe)
        if ($pe -and $pe.Count -gt 0) {
            $script:SelfStamp = (Get-Item $SelfFile).LastWriteTimeUtc; Set-Variable -Name SelfStamp -Value $script:SelfStamp -Scope Script
            foreach ($x in ($pe | Select-Object -First 8)) { Write-Log ("새 버전 문법 오류 {0}줄: {1}" -f $x.Extent.StartLineNumber, $x.Message) }
            return
        }
    } catch { Write-Log "새 버전 검사 실패: $_" }
    $script:Restarting = $true
    Write-Log '업데이트 감지 - 다시 시작'
    try { $timer.Stop() } catch {}
    try { [OmokiHotkey]::Stop() } catch {}
    try { $tray.Visible = $false; $tray.Dispose() } catch {}
    try { $Srv.listener.Stop() } catch {}
    try { $script:Mutex.ReleaseMutex(); $script:Mutex.Dispose() } catch {}
    try {
        if (Test-Path $ExePath) { Start-Process -FilePath $ExePath -WorkingDirectory $PSScriptRoot }
        else { Start-Process -FilePath (Join-Path $env:WINDIR 'System32\wscript.exe') -ArgumentList ('"' + (Join-Path $PSScriptRoot 'start.vbs') + '"') }
    } catch { Write-Log "재시작 실패: $_" }
    try { $bubble.Close() } catch {}
    $form.Close()
}

# ================= 오목이 집 (둥지) =================
function Load-Sprite([string]$name) {
    $ms = New-Object System.IO.MemoryStream(,[System.IO.File]::ReadAllBytes((Join-Path $SpriteDir $name)))
    $src = [System.Drawing.Bitmap]::FromStream($ms)
    $sc = [Math]::Max(0.5, [Math]::Min(1.6, [double]$Cfg.scale))
    $w = [int]($src.Width * $sc); $h = [int]($src.Height * $sc)
    $bmp = New-Object System.Drawing.Bitmap($w, $h)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
    $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::Half
    $g.DrawImage($src, 0, 0, $w, $h); $g.Dispose(); $src.Dispose(); $ms.Dispose()
    return $bmp
}
$NestImg = @{}
foreach ($n in @('nest_empty','nest_sleep1','nest_sleep2')) { try { $NestImg[$n] = Load-Sprite "$n.png" } catch { Write-Log "둥지 그림 읽기 실패: $_" } }
$nest = New-Object OmokiForm
$nest.FormBorderStyle = 'None'; $nest.ShowInTaskbar = $false; $nest.TopMost = $false; $nest.StartPosition = 'Manual'
$nest.BackColor = $Key; $nest.TransparencyKey = $Key
$nestPic = New-Object System.Windows.Forms.PictureBox
$nestPic.Dock = 'Fill'; $nestPic.BackColor = $Key; $nestPic.Cursor = [System.Windows.Forms.Cursors]::Hand
$nest.Controls.Add($nestPic)
if ($NestImg['nest_empty']) {
    $nestPic.Image = $NestImg['nest_empty']
    $nest.ClientSize = New-Object System.Drawing.Size($NestImg['nest_empty'].Width, $NestImg['nest_empty'].Height)
}
function Place-Nest {
    $wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $nest.Location = New-Object System.Drawing.Point(($wa.Right - $nest.Width - 16), ($wa.Bottom - $nest.Height + 8))
}
# 둥지 안 자리 (오목이 창 기준)
function Get-NestSeat {
    $x = [double]($nest.Left + $nest.Width / 2 - $form.Width / 2)
    $y = [double]($nest.Top + $nest.Height * 0.62 - $form.Height + 10)
    return @($x, $y)
}
function Touch-Use { $S.lastUse = Get-Date }
function Go-Home {
    if ($S.home -or $S.state -eq 'gohome' -or -not $NestImg['nest_sleep1']) { return }
    $S.perch = $null; $S.perchLeft = $null
    $S.goFrom = @($S.x, $S.y); $S.goT = 0
    $seat = Get-NestSeat
    $S.dir = if ($seat[0] -ge $S.x) { 1 } else { -1 }
    $S.state = 'gohome'; $S.anim = 0
    if (-not $bubble.Visible) { Show-Bubble '조금 쉬러 갈게요. 삐요...' 3 }
}
function Arrive-Home {
    $S.home = $true; $S.state = 'home'; $S.homeAnim = 0
    $seat = Get-NestSeat
    $S.x = $seat[0]; $S.y = $seat[1]
    $form.Location = New-Object System.Drawing.Point([int]$S.x, [int]$S.y)
    $form.Hide()
    $nestPic.Image = $NestImg['nest_sleep1']
}
function Wake-Up {
    Touch-Use
    if (-not $S.home) { return }
    $S.home = $false
    $nestPic.Image = $NestImg['nest_empty']
    $seat = Get-NestSeat
    $S.x = $seat[0]; $S.y = $seat[1]
    $S.dir = -1
    $form.Location = New-Object System.Drawing.Point([int]$S.x, [int]$S.y)
    if (-not $S.hidden) { $form.Show() }
    # 둥지에서 폴짝 뛰어나오기
    $S.state = 'fall'; $S.vy = -14; $S.anim = 0
    $S.x -= 40
}
function Tick-Home {
    if ($S.home) {
        $S.homeAnim++
        if ($S.homeAnim % 20 -eq 0) {
            $nestPic.Image = if ([int]($S.homeAnim / 20) % 2 -eq 0) { $NestImg['nest_sleep1'] } else { $NestImg['nest_sleep2'] }
        }
        return
    }
    if ($S.state -eq 'gohome') {
        $S.goT++
        $seat = Get-NestSeat
        $p = [Math]::Min(1.0, $S.goT / 45.0)
        $e = $p * $p * (3 - 2 * $p)
        $S.x = $S.goFrom[0] + ($seat[0] - $S.goFrom[0]) * $e
        $S.y = $S.goFrom[1] + ($seat[1] - $S.goFrom[1]) * $e - [Math]::Sin([Math]::PI * $p) * 90
        Set-Frame $FlapSeq[[int]([Math]::Floor($S.goT / 2)) % $FlapSeq.Count]
        $form.Location = New-Object System.Drawing.Point([int]$S.x, [int]$S.y)
        if ($p -ge 1) { Arrive-Home }
        return
    }
    # 10분 동안 안 쓰면 집으로
    if ($S.tick % 25 -eq 0 -and $S.state -in @('idle','walk') -and -not $S.hidden -and -not $qf.Visible -and -not ($bubble.Visible -and $S.bubbleT -lt 0)) {
        $nbVisible = $false
        try { $nbVisible = [OmokiWin]::Visible((Get-NbHwnd)) } catch { }
        $limit = if ((Get-Date).Hour -ge 22 -or (Get-Date).Hour -lt 6) { 3 } else { 10 }
        if (-not $nbVisible -and -not $F.on -and ((Get-Date) - $S.lastUse).TotalMinutes -ge $limit) { Go-Home }
    }
}
$nestPic.add_Click({ if ($S.home) { Wake-Up } else { Touch-Use; Go-Home } })

# ================= 확장 기능: 클립보드 · 캡처 =================
$Clip = @{ seq = [OmokiSys]::GetClipboardSequenceNumber(); items = (New-Object System.Collections.ArrayList) }
$ShotDir = Join-Path $DataDir 'shots'
$Cap = @{ armed = $false; until = [datetime]::MinValue }
function Check-Clipboard {
    $seq = [OmokiSys]::GetClipboardSequenceNumber()
    if ($seq -eq $Clip.seq) {
        if ($Cap.armed -and (Get-Date) -gt $Cap.until) { $Cap.armed = $false }
        return
    }
    $Clip.seq = $seq
    try {
        $do = [System.Windows.Forms.Clipboard]::GetDataObject()
        if (-not $do) { return }
        if ($Cap.armed -and $do.GetDataPresent([System.Windows.Forms.DataFormats]::Bitmap)) {
            $img = [System.Windows.Forms.Clipboard]::GetImage()
            if ($img) { Save-Capture $img }
            return
        }
        if (-not $Cfg.clipHistory) { return }
        if ($do.GetDataPresent('ExcludeClipboardContentFromMonitorProcessing') -or $do.GetDataPresent('Clipboard Viewer Ignore')) { return }
        if ($do.GetDataPresent('CanIncludeInClipboardHistory')) {
            $v = $do.GetData('CanIncludeInClipboardHistory')
            if ($v -is [System.IO.MemoryStream]) { $v.Position = 0; if ($v.ReadByte() -eq 0) { return } }
        }
        if (-not $do.GetDataPresent([System.Windows.Forms.DataFormats]::UnicodeText)) { return }
        $txt = [string]$do.GetData([System.Windows.Forms.DataFormats]::UnicodeText)
        if (-not $txt -or -not $txt.Trim() -or $txt.Length -gt 10000) { return }
        $same = @($Clip.items | Where-Object { $_.text -eq $txt })
        foreach ($x in $same) { [void]$Clip.items.Remove($x) }
        [void]$Clip.items.Insert(0, [pscustomobject]@{ id = [guid]::NewGuid().ToString('N'); text = $txt; at = (Get-Date) })
        while ($Clip.items.Count -gt 30) { $Clip.items.RemoveAt($Clip.items.Count - 1) }
    } catch { }
}
function Start-Capture {
    if (-not (Test-Path $ShotDir)) { New-Item -ItemType Directory -Path $ShotDir | Out-Null }
    Hide-Quick
    try { Hide-Notebook } catch { }
    $bubble.Hide(); $S.bubbleT = 0
    $Cap.armed = $false
    $form.Hide(); $fp.Hide()
    $script:CapOpenAt = (Get-Date).AddMilliseconds(300)   # 창들이 사라진 뒤에 화면을 찍기
}
$script:CapOpenAt = [datetime]::MinValue
$script:CapForm = $null
function Check-CaptureOpen {
    if ($script:CapOpenAt -eq [datetime]::MinValue -or (Get-Date) -lt $script:CapOpenAt) { return }
    $script:CapOpenAt = [datetime]::MinValue
    try { Open-CaptureOverlay } catch { Write-Log "캡처 화면 열기 실패: $_"; if (-not $S.home -and -not $S.hidden) { $form.Show() }; Show-Bubble '화면 캡처를 시작하지 못했어요.' 4 }
}
# 오목이가 직접 하는 화면 캡처: 화면이 어두워지면 원하는 곳을 드래그
function Open-CaptureOverlay {
    if ($script:CapForm) { try { $script:CapForm.Close() } catch { } }
    $old = [OmokiWin]::EnterPerMonitor()
    try {
        $vs = [System.Windows.Forms.SystemInformation]::VirtualScreen
        $shot = New-Object System.Drawing.Bitmap($vs.Width, $vs.Height)
        $g = [System.Drawing.Graphics]::FromImage($shot)
        $g.CopyFromScreen($vs.Left, $vs.Top, 0, 0, $shot.Size)
        $g.Dispose()
        $fx = New-Object System.Windows.Forms.Form
        $fx.FormBorderStyle = 'None'; $fx.StartPosition = 'Manual'; $fx.ShowInTaskbar = $false; $fx.TopMost = $true
        $fx.AutoScaleMode = 'None'; $fx.KeyPreview = $true; $fx.Cursor = [System.Windows.Forms.Cursors]::Cross
        $fx.Bounds = $vs
        try { $fx.GetType().GetProperty('DoubleBuffered', [System.Reflection.BindingFlags]'Instance,NonPublic').SetValue($fx, $true, $null) } catch { }
        $st = @{ shot = $shot; down = $false; a = [System.Drawing.Point]::Empty; b = [System.Drawing.Point]::Empty; vs = $vs }
        $fx.Tag = $st
        $fx.add_Paint({
            param($sx, $e)
            $t = $sx.Tag; $gr = $e.Graphics
            $gr.DrawImageUnscaled($t.shot, 0, 0)
            $dim = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(110, 0, 0, 0))
            $r = Get-CapRect $t
            if ($t.down -and $r.Width -gt 0 -and $r.Height -gt 0) {
                $rg = New-Object System.Drawing.Region((New-Object System.Drawing.Rectangle(0, 0, $sx.Width, $sx.Height)))
                $rg.Exclude($r); $gr.FillRegion($dim, $rg); $rg.Dispose()
                $pen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(123, 147, 255), 2)
                $gr.DrawRectangle($pen, $r); $pen.Dispose()
            } else {
                $gr.FillRectangle($dim, 0, 0, $sx.Width, $sx.Height)
                $font = New-Object System.Drawing.Font('Malgun Gothic', 14, [System.Drawing.FontStyle]::Bold)
                $msg = '캡처할 곳을 드래그하세요 · Esc 취소'
                $sz = $gr.MeasureString($msg, $font)
                $pr = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
                $x = ($pr.Left - $t.vs.Left) + ($pr.Width - $sz.Width) / 2; $y = ($pr.Top - $t.vs.Top) + 40
                $bgx = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(220, 31, 34, 41))
                $gr.FillRectangle($bgx, [float]($x - 18), [float]($y - 10), [float]($sz.Width + 36), [float]($sz.Height + 20))
                $gr.DrawString($msg, $font, [System.Drawing.Brushes]::White, [float]$x, [float]$y)
                $bgx.Dispose(); $font.Dispose()
            }
            $dim.Dispose()
        })
        $fx.add_MouseDown({ param($sx, $e) if ($e.Button -eq 'Left') { $t = $sx.Tag; $t.down = $true; $t.a = $e.Location; $t.b = $e.Location; $sx.Invalidate() } elseif ($e.Button -eq 'Right') { Close-Capture $sx $false } })
        $fx.add_MouseMove({ param($sx, $e) $t = $sx.Tag; if ($t.down) { $t.b = $e.Location; $sx.Invalidate() } })
        $fx.add_MouseUp({ param($sx, $e) $t = $sx.Tag; if ($t.down) { $t.b = $e.Location; Close-Capture $sx $true } })
        $fx.add_KeyDown({ param($sx, $e) if ($e.KeyCode -eq 'Escape') { Close-Capture $sx $false } })
        $script:CapForm = $fx
        $fx.Show(); $fx.Activate()
    } finally { [OmokiWin]::LeaveDpi($old) }
}
function Get-CapRect($t) {
    $x = [Math]::Min($t.a.X, $t.b.X); $y = [Math]::Min($t.a.Y, $t.b.Y)
    return New-Object System.Drawing.Rectangle($x, $y, [Math]::Abs($t.a.X - $t.b.X), [Math]::Abs($t.a.Y - $t.b.Y))
}
function Close-Capture($fx, [bool]$take) {
    $t = $fx.Tag
    $r = Get-CapRect $t
    $img = $null
    if ($take -and $r.Width -ge 6 -and $r.Height -ge 6) {
        $img = New-Object System.Drawing.Bitmap($r.Width, $r.Height)
        $g = [System.Drawing.Graphics]::FromImage($img)
        $g.DrawImage($t.shot, (New-Object System.Drawing.Rectangle(0, 0, $r.Width, $r.Height)), $r, [System.Drawing.GraphicsUnit]::Pixel)
        $g.Dispose()
    }
    $script:CapForm = $null
    $fx.Close()
    if (-not $S.home -and -not $S.hidden) { $form.Show() }
    try { $t.shot.Dispose() } catch { }
    if ($img) { Save-Capture $img; $img.Dispose() }
    elseif ($take) { Show-Bubble '조금 더 크게 드래그해 주세요.' 3 }
}
function Save-Capture($img) {
    $Cap.armed = $false
    try {
        if (-not (Test-Path $ShotDir)) { New-Item -ItemType Directory -Path $ShotDir | Out-Null }
        $name = (Get-Date).ToString('yyyyMMdd_HHmmss')
        $path = Join-Path $ShotDir "$name.png"
        $img.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
        try { [System.Windows.Forms.Clipboard]::SetImage($img); $Clip.seq = [OmokiSys]::GetClipboardSequenceNumber() } catch { Write-Log "캡처 클립보드 복사 실패: $_" }
        [void]$Memos.Insert(0, [pscustomobject]@{ id = [guid]::NewGuid().ToString('N'); text = '화면 캡처'; created = (Get-Date); img = $name })
        Save-Memos
        Add-Journal 'memo' '화면 캡처' $name
        Wake-Up
        Show-Bubble "캡처했어요! 클립보드에 복사했고 메모에도 붙였어요.`n(Ctrl+V 로 붙여넣기 · 말풍선 누르면 보기)" 5 'omoki:tab:memo'
        Start-Alert 25
    } catch { Write-Log "캡처 저장 실패: $_"; Show-Bubble '캡처를 저장하지 못했어요.' 4 }
}

# ================= 집중 타이머 =================
$F = @{ on = $false; mode = 'focus'; endAt = [datetime]::MinValue; startAt = [datetime]::MinValue; min = 25 }
$fp = New-Object OmokiForm
$fp.FormBorderStyle = 'None'; $fp.ShowInTaskbar = $false; $fp.TopMost = $true; $fp.StartPosition = 'Manual'
$fp.BackColor = [System.Drawing.Color]::FromArgb(34, 38, 48)
$fpLabel = New-Object System.Windows.Forms.Label
$fpLabel.Dock = 'Fill'; $fpLabel.TextAlign = 'MiddleCenter'; $fpLabel.ForeColor = [System.Drawing.Color]::White
$fpLabel.Font = New-Object System.Drawing.Font('Malgun Gothic', 9, [System.Drawing.FontStyle]::Bold)
$fpLabel.Cursor = [System.Windows.Forms.Cursors]::Hand
$fp.Controls.Add($fpLabel)
$fp.ClientSize = New-Object System.Drawing.Size(86, 24)
Set-RoundRegion $fp 11
$fpLabel.add_DoubleClick({ Stop-Focus; Show-Bubble '집중 타이머를 껐어요.' 3 })
$fpLabel.add_Click({ if (-not $bubble.Visible) { Show-Bubble ("{0} 중이에요. 두 번 누르면 꺼져요." -f $(if ($F.mode -eq 'focus') { '집중' } else { '쉬는 시간' })) 3 } })

function Start-Focus([int]$min) {
    if ($min -le 0) { $min = [int]$Cfg.focusMin }
    $min = [Math]::Max(1, [Math]::Min(180, $min))
    Wake-Up
    $F.on = $true; $F.mode = 'focus'; $F.min = $min; $F.startAt = Get-Date; $F.endAt = (Get-Date).AddMinutes($min)
    if ($S.state -in @('walk', 'fly')) { $S.state = 'idle'; $S.wait = 200 }
    Show-Bubble ("{0}분 집중 시작! 끝나면 알려드릴게요." -f $min) 3
    Start-Alert 25
    Update-FocusPill
}
function Stop-Focus {
    if ($F.on -and $F.mode -eq 'focus') {
        $mins = [int]((Get-Date) - $F.startAt).TotalMinutes
        if ($mins -ge 5) { Add-Journal 'focus' ("집중 {0}분 (중간에 멈춤)" -f $mins) '' $mins }
    }
    $F.on = $false; $fp.Hide()
}
function Update-FocusPill {
    if (-not $F.on -or $S.hidden -or $S.home) { if ($fp.Visible) { $fp.Hide() }; return }
    $left = $F.endAt - (Get-Date)
    if ($left.TotalSeconds -lt 0) { $left = [TimeSpan]::Zero }
    $tag = if ($F.mode -eq 'focus') { '집중' } else { '휴식' }
    $fpLabel.Text = ('{0} {1:00}:{2:00}' -f $tag, [int][Math]::Floor($left.TotalMinutes), $left.Seconds)
    $fp.BackColor = if ($F.mode -eq 'focus') { [System.Drawing.Color]::FromArgb(59, 82, 196) } else { [System.Drawing.Color]::FromArgb(15, 140, 112) }
    $fpLabel.BackColor = $fp.BackColor
    $x = [int]($form.Left + $form.Width / 2 - $fp.Width / 2)
    $y = [int]($form.Top + 4)
    if ($bubble.Visible) { $y = [int]($form.Top + $form.Height * 0.15) ; $x = [int]($form.Right - 20) }
    if ($fp.Left -ne $x -or $fp.Top -ne $y) { $fp.Location = New-Object System.Drawing.Point($x, $y) }
    if (-not $fp.Visible) { $fp.Show() }
}
function Tick-Focus {
    if (-not $F.on) { if ($fp.Visible) { $fp.Hide() }; return }
    Update-FocusPill
    if ((Get-Date) -lt $F.endAt) { return }
    if ($F.mode -eq 'focus') {
        Add-Journal 'focus' ("집중 {0}분" -f $F.min) '' $F.min
        $F.mode = 'break'; $F.startAt = Get-Date; $F.endAt = (Get-Date).AddMinutes([int]$Cfg.breakMin)
        $cnt = @($Journal | Where-Object { $_.type -eq 'focus' -and $_.at.Date -eq (Get-Date).Date }).Count
        Wake-Up
        Show-Bubble ("집중 {0}분 끝! 수고했어요. (오늘 {1}번째)`n{2}분 쉬었다가 해요." -f $F.min, $cnt, [int]$Cfg.breakMin) 12
        Start-Alert 60; Play-Chirp 'happy'
    } else {
        $F.on = $false; $fp.Hide()
        Wake-Up
        Show-Bubble "쉬는 시간 끝!`n다시 집중하려면 저를 눌러요. (말풍선 누르기)" 0 'omoki:focus'
        Start-Alert 40; Play-Chirp 'alert'
    }
}

# ================= 하트 (쓰다듬기) =================
$HeartBmp = New-Object System.Drawing.Bitmap(27, 24)
$hg = [System.Drawing.Graphics]::FromImage($HeartBmp)
$hg.Clear($Key)
$hpat = @('.XX...XX.', 'XXXX.XXXX', 'XWXXXXXXX', 'XXXXXXXXX', '.XXXXXXX.', '..XXXXX..', '...XXX...', '....X....')
$hb1 = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 99, 125))
$hb2 = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 235, 240))
for ($yy = 0; $yy -lt $hpat.Count; $yy++) {
    for ($xx = 0; $xx -lt 9; $xx++) {
        $ch = $hpat[$yy][$xx]
        if ($ch -eq 'X') { $hg.FillRectangle($hb1, $xx * 3, $yy * 3, 3, 3) } elseif ($ch -eq 'W') { $hg.FillRectangle($hb2, $xx * 3, $yy * 3, 3, 3) }
    }
}
$hg.Dispose(); $hb1.Dispose(); $hb2.Dispose()
$Hearts = New-Object System.Collections.ArrayList
for ($i = 0; $i -lt 3; $i++) {
    $hf = New-Object OmokiForm
    $hf.FormBorderStyle = 'None'; $hf.ShowInTaskbar = $false; $hf.TopMost = $true; $hf.StartPosition = 'Manual'
    $hf.BackColor = $Key; $hf.TransparencyKey = $Key
    $hpb = New-Object System.Windows.Forms.PictureBox; $hpb.Dock = 'Fill'; $hpb.BackColor = $Key; $hpb.Image = $HeartBmp
    $hf.Controls.Add($hpb); $hf.ClientSize = New-Object System.Drawing.Size(27, 24)
    [void]$Hearts.Add([pscustomobject]@{ f = $hf; life = 0; x = 0.0; y = 0.0; vx = 0.0 })
}
function Spawn-Hearts {
    $k = 0
    foreach ($h in $Hearts) {
        $h.life = 28 + $k * 5
        $h.x = [double]($form.Left + $form.Width * (0.35 + 0.15 * $k) + (Get-Random -Minimum -6 -Maximum 6))
        $h.y = [double]($form.Top + $form.Height * 0.2 + $k * 6)
        $h.vx = (Get-Random -Minimum -10 -Maximum 10) / 20.0
        $h.f.Location = New-Object System.Drawing.Point([int]$h.x, [int]$h.y)
        $h.f.Show(); $k++
    }
}
function Tick-Hearts {
    foreach ($h in $Hearts) {
        if ($h.life -le 0) { continue }
        $h.life--
        $h.y -= 1.6; $h.x += $h.vx
        $h.f.Location = New-Object System.Drawing.Point([int]$h.x, [int]$h.y)
        if ($h.life -le 0) { $h.f.Hide() }
    }
}
$Pet = @{ lastX = 0; dir = 0; flips = 0; t0 = [datetime]::MinValue; cd = [datetime]::MinValue }
$PetLines = @('삐요~♥', '기분 좋아요!', '헤헤, 간지러워요', '더 쓰다듬어 주세요~', '삐요삐요♥', '포근해요...')
function Get-Bond([int]$n) {
    if ($n -ge 150) { return '베프' }
    if ($n -ge 50) { return '단짝' }
    if ($n -ge 10) { return '친해지는 중' }
    return '알아가는 중'
}
function Pet-Omoki {
    Touch-Use
    $before = Get-Bond ([int]$Cfg.affection)
    $Cfg.affection = [int]$Cfg.affection + 1
    $todayKey = (Get-Date).ToString('yyyy-MM-dd')
    $first = [string]$Cfg.petDate -ne $todayKey
    $Cfg.petDate = $todayKey
    Save-Settings
    Spawn-Hearts
    $after = Get-Bond ([int]$Cfg.affection)
    $msg = if ($after -ne $before) { "우리 이제 '$after' 사이예요! 삐요♥" } elseif ($first) { '오늘 처음 쓰다듬어 줬어요! 고마워요♥' } else { $PetLines | Get-Random }
    Show-Bubble $msg 3
    Start-Alert 20
    Play-Chirp 'happy'
}
function On-PetMove {
    if ($S.down -or $S.home -or $S.state -in @('drag', 'fall', 'gohome')) { return }
    $c = [System.Windows.Forms.Cursor]::Position
    $now = Get-Date
    $dx = $c.X - $Pet.lastX
    if ([Math]::Abs($dx) -lt 4) { return }
    $d = [Math]::Sign($dx)
    if (($now - $Pet.t0).TotalSeconds -gt 1.6) { $Pet.flips = 0; $Pet.t0 = $now }
    if ($Pet.dir -ne 0 -and $d -ne $Pet.dir) { $Pet.flips++ }
    $Pet.dir = $d; $Pet.lastX = $c.X
    if ($Pet.flips -ge 5 -and $now -gt $Pet.cd) { $Pet.flips = 0; $Pet.cd = $now.AddSeconds(4); Pet-Omoki }
}

# ================= 모습 (크기 · 투명도 · 계절) =================
function Apply-Look {
    Load-Frames
    $form.ClientSize = New-Object System.Drawing.Size($FR['blink1'].Width, $FR['blink1'].Height)
    $pic.Image = $FR['blink1']
    foreach ($n in @('nest_empty', 'nest_sleep1', 'nest_sleep2')) { try { $NestImg[$n] = Load-Sprite "$n.png" } catch { } }
    if ($NestImg['nest_empty']) {
        $nestPic.Image = if ($S.home) { $NestImg['nest_sleep1'] } else { $NestImg['nest_empty'] }
        $nest.ClientSize = New-Object System.Drawing.Size($NestImg['nest_empty'].Width, $NestImg['nest_empty'].Height)
        Place-Nest
    }
    $op = [Math]::Max(0.3, [Math]::Min(1.0, [double]$Cfg.opacity))
    try { $form.Opacity = $op } catch { }
    if ($S.home) { $seat = Get-NestSeat; $S.x = $seat[0]; $S.y = $seat[1]; $form.Location = New-Object System.Drawing.Point([int]$S.x, [int]$S.y) }
}

# ================= 날씨 =================
$CityTable = @{
    '서울' = @(37.5665, 126.9780); '잠실' = @(37.5133, 127.1001); '송파' = @(37.5145, 127.1059); '강남' = @(37.4979, 127.0276); '판교' = @(37.3947, 127.1112); '성수' = @(37.5446, 127.0557)
    '여의도' = @(37.5219, 126.9245); '부산' = @(35.1796, 129.0756); '인천' = @(37.4563, 126.7052); '대구' = @(35.8714, 128.6014); '대전' = @(36.3504, 127.3845)
    '광주' = @(35.1595, 126.8526); '울산' = @(35.5384, 129.3114); '세종' = @(36.4800, 127.2890); '수원' = @(37.2636, 127.0286); '성남' = @(37.4200, 127.1267)
    '고양' = @(37.6584, 126.8320); '용인' = @(37.2411, 127.1776); '창원' = @(35.2280, 128.6811); '청주' = @(36.6424, 127.4890); '전주' = @(35.8242, 127.1480)
    '천안' = @(36.8151, 127.1139); '포항' = @(36.0190, 129.3435); '제주' = @(33.4996, 126.5312); '춘천' = @(37.8813, 127.7298); '강릉' = @(37.7519, 128.8761)
    '원주' = @(37.3422, 127.9202); '김포' = @(37.6153, 126.7156); '하남' = @(37.5393, 127.2147); '구리' = @(37.5943, 127.1296); '남양주' = @(37.6360, 127.2165)
}
$Wx = @{ cur = $null; pm10 = $null; pm25 = $null; at = $null; err = $null; nextTry = (Get-Date).AddSeconds(15) }
function Wx-Text([int]$c) {
    if ($c -eq 0) { return '맑음' }
    if ($c -le 2) { return '구름 조금' }
    if ($c -eq 3) { return '흐림' }
    if ($c -in @(45, 48)) { return '안개' }
    if ($c -ge 51 -and $c -le 57) { return '이슬비' }
    if ($c -ge 61 -and $c -le 67) { return '비' }
    if ($c -ge 71 -and $c -le 77) { return '눈' }
    if ($c -ge 80 -and $c -le 82) { return '소나기' }
    if ($c -in @(85, 86)) { return '눈 소나기' }
    if ($c -ge 95) { return '뇌우' }
    return '흐림'
}
function Pm-Grade($v, [bool]$fine) {
    if ($null -eq $v) { return '' }
    $v = [double]$v
    $lim = if ($fine) { @(15, 35, 75) } else { @(30, 80, 150) }
    if ($v -le $lim[0]) { return '좋음' }
    if ($v -le $lim[1]) { return '보통' }
    if ($v -le $lim[2]) { return '나쁨' }
    return '매우 나쁨'
}
function Get-WeatherLine([bool]$tomorrow = $false) {
    $c = $Wx.cur
    if (-not $c) { return $null }
    if ($tomorrow) {
        $l = '내일 {0} {1}°/{2}°' -f (Wx-Text $c.tCode), [int][Math]::Round($c.tMax), [int][Math]::Round($c.tMin)
        if ($c.tRain -ge 50) { $l += " · 비 올 확률 $($c.tRain)%" }
        return $l
    }
    $l = '{0} {1} {2}° (최고 {3}° / 최저 {4}°)' -f $Cfg.city, (Wx-Text $c.code), [int][Math]::Round($c.temp), [int][Math]::Round($c.max), [int][Math]::Round($c.min)
    $g = Pm-Grade $Wx.pm10 $false
    if ($g) { $l += " · 미세먼지 $g" }
    return $l
}
function Tick-Net {
    $now = Get-Date
    $r = Poll-Fetch 'rates'
    if ($r) {
        if ($r.ok) {
            try {
                $d = $r.text | ConvertFrom-Json
                $h = @{}
                foreach ($k in @('USD', 'KRW', 'JPY', 'EUR', 'CNY', 'GBP')) { $h[$k] = [double]$d.rates.$k }
                if ($h['KRW'] -gt 0) {
                    $Rates.r = $h; $Rates.at = $now
                    (ConvertTo-Json -InputObject @{ at = $now.ToString('o'); rates = $h } -Depth 3) | Set-Content $RatesFile -Encoding UTF8
                }
            } catch { Write-Log "환율 읽기 실패: $_" }
        } else { Write-Log "환율 받기 실패: $($r.error)" }
    }
    if (-not $Cfg.weatherOn) { return }
    $g = Poll-Fetch 'geo'
    if ($g) {
        $ok = $false
        if ($g.ok) {
            try {
                $d = $g.text | ConvertFrom-Json
                $x = @($d.results)[0]
                if ($x -and $x.latitude) { $Cfg.lat = [double]$x.latitude; $Cfg.lon = [double]$x.longitude; $Cfg.geoCity = $Cfg.city; Save-Settings; $ok = $true; $Wx.nextTry = $now }
            } catch { }
        }
        if (-not $ok) { $Wx.err = "'$($Cfg.city)' 위치를 찾지 못했어요"; $Wx.nextTry = $now.AddMinutes(30) }
    }
    $w = Poll-Fetch 'wx'
    if ($w) {
        if ($w.ok) {
            try {
                $d = $w.text | ConvertFrom-Json
                $Wx.cur = @{ temp = [double]$d.current.temperature_2m; feel = [double]$d.current.apparent_temperature; code = [int]$d.current.weather_code
                             max = [double]$d.daily.temperature_2m_max[0]; min = [double]$d.daily.temperature_2m_min[0]; rain = [int]$d.daily.precipitation_probability_max[0]
                             tCode = [int]$d.daily.weather_code[1]; tMax = [double]$d.daily.temperature_2m_max[1]; tMin = [double]$d.daily.temperature_2m_min[1]; tRain = [int]$d.daily.precipitation_probability_max[1] }
                $Wx.at = $now; $Wx.err = $null
            } catch { $Wx.err = '날씨 정보를 읽지 못했어요'; Write-Log "날씨 읽기 실패: $_" }
        } else { $Wx.err = '날씨를 받아오지 못했어요 (인터넷 확인)'; $Wx.nextTry = $now.AddMinutes(10); Write-Log "날씨 받기 실패: $($w.error)" }
    }
    $a = Poll-Fetch 'air'
    if ($a -and $a.ok) { try { $d = $a.text | ConvertFrom-Json; $Wx.pm10 = $d.current.pm10; $Wx.pm25 = $d.current.pm2_5 } catch { } }
    if ($now -ge $Wx.nextTry) {
        $city = ([string]$Cfg.city).Trim(); if (-not $city) { $city = '서울' }
        if ([string]$Cfg.geoCity -ne $city -or -not $Cfg.lat) {
            $keyx = ($city -replace '(특별시|광역시|특별자치시|특별자치도|시|구)$', '')
            if ($CityTable.ContainsKey($city)) { $Cfg.lat = $CityTable[$city][0]; $Cfg.lon = $CityTable[$city][1]; $Cfg.geoCity = $city; Save-Settings }
            elseif ($keyx -and $CityTable.ContainsKey($keyx)) { $Cfg.lat = $CityTable[$keyx][0]; $Cfg.lon = $CityTable[$keyx][1]; $Cfg.geoCity = $city; Save-Settings }
            else { Start-Fetch 'geo' ('https://geocoding-api.open-meteo.com/v1/search?count=1&language=ko&name=' + [uri]::EscapeDataString($city)); $Wx.nextTry = $now.AddSeconds(30); return }
        }
        $lat = ([double]$Cfg.lat).ToString('0.####', $Inv); $lon = ([double]$Cfg.lon).ToString('0.####', $Inv)
        Start-Fetch 'wx' "https://api.open-meteo.com/v1/forecast?latitude=$lat&longitude=$lon&current=temperature_2m,apparent_temperature,weather_code&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max&timezone=Asia%2FSeoul&forecast_days=2"
        Start-Fetch 'air' "https://air-quality-api.open-meteo.com/v1/air-quality?latitude=$lat&longitude=$lon&current=pm10,pm2_5&timezone=Asia%2FSeoul"
        $Wx.nextTry = $now.AddMinutes(30)
    }
}

# ================= PC 상태 =================
$PC = @{ bat = $null; plugged = $true; batWarn = 100; diskFree = $null; diskTotal = $null; net = $true; netDown = 0; lastDisk = [datetime]::MinValue }
function Test-Net {
    try {
        foreach ($ni in [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
            if ($ni.OperationalStatus -ne 'Up') { continue }
            if ($ni.NetworkInterfaceType -in @('Loopback', 'Tunnel')) { continue }
            foreach ($gw in $ni.GetIPProperties().GatewayAddresses) {
                $ip = $gw.Address
                if ($ip -and $ip.AddressFamily -eq 'InterNetwork' -and $ip.ToString() -ne '0.0.0.0') { return $true }
            }
        }
    } catch { return $true }
    return $false
}
function Check-PC {
    $now = Get-Date
    try {
        $ps = [System.Windows.Forms.SystemInformation]::PowerStatus
        if (([int]$ps.BatteryChargeStatus -band 128) -eq 0 -and $ps.BatteryLifePercent -le 1) {
            $pct = [int][Math]::Round($ps.BatteryLifePercent * 100)
            $PC.bat = $pct; $PC.plugged = ($ps.PowerLineStatus -eq 'Online')
            if ($PC.plugged) { $PC.batWarn = 100 }
            elseif ($Cfg.pcAlert) {
                foreach ($lv in @(20, 10)) {
                    if ($pct -le $lv -and $PC.batWarn -gt $lv) {
                        $PC.batWarn = $lv
                        Wake-Up; Show-Bubble ("배터리가 {0}% 남았어요. 충전기를 꽂아 주세요!" -f $pct) 10; Start-Alert 40
                        Play-Chirp 'oops'
                        break
                    }
                }
            }
        } else { $PC.bat = $null }
    } catch { }
    if (($now - $PC.lastDisk).TotalMinutes -ge 30) {
        $PC.lastDisk = $now
        try {
            $dv = New-Object System.IO.DriveInfo($env:SystemDrive)
            $PC.diskFree = [double]$dv.AvailableFreeSpace; $PC.diskTotal = [double]$dv.TotalSize
            $gb = $PC.diskFree / 1GB
            $todayKey = $now.ToString('yyyy-MM-dd')
            if ($Cfg.pcAlert -and ($gb -lt 10 -or $PC.diskFree / $PC.diskTotal -lt 0.07) -and [string]$Cfg.diskWarnDate -ne $todayKey) {
                $Cfg.diskWarnDate = $todayKey; Save-Settings
                Show-Bubble ("{0} 드라이브 남은 공간이 {1:0.#}GB 밖에 없어요.`n다운로드 폴더나 휴지통을 비워 보세요." -f $env:SystemDrive, $gb) 12
                Start-Alert 40
            }
        } catch { }
    }
    $up = Test-Net
    if ($up) {
        if (-not $PC.net -and $Cfg.pcAlert) { Show-Bubble '인터넷이 다시 연결됐어요!' 4 }
        $PC.net = $true; $PC.netDown = 0
    } else {
        $PC.netDown++
        if ($PC.netDown -eq 2) {
            $PC.net = $false
            if ($Cfg.pcAlert) { Wake-Up; Show-Bubble '인터넷 연결이 끊겼어요. 와이파이나 랜선을 확인해 주세요.' 10; Start-Alert 40 }
        }
    }
}

# ================= 하루 루틴 · 건강 · 자동 백업 =================
$Hl = @{ stretch = (Get-Date).AddMinutes([Math]::Max(1, [int]$Cfg.stretchMin)); water = (Get-Date).AddMinutes([Math]::Max(1, [int]$Cfg.waterMin)); eye = (Get-Date).AddMinutes([Math]::Max(1, [int]$Cfg.eyeMin)); away = $false }
$HlMsg = @{ stretch = '앉은 지 꽤 됐어요! 어깨랑 목 한 번 쭉 펴요.'; water = '물 한 잔 마실 시간이에요! 삐요~'; eye = '잠깐 눈 쉬어요. 20초만 먼 곳을 바라봐요.' }
function Check-Life {
    $now = Get-Date
    $idle = [OmokiSys]::IdleMs()
    $quiet = Test-Quiet
    # 자리 비움이면 건강 알림 시계를 처음부터
    if ($idle -gt 5 * 60 * 1000) { $Hl.away = $true }
    elseif ($Hl.away) {
        $Hl.away = $false
        foreach ($k in @('stretch', 'water', 'eye')) { $Hl[$k] = $now.AddMinutes([Math]::Max(1, [int]$Cfg[$k + 'Min'])) }
    }
    if (-not $Hl.away) {
        foreach ($k in @('stretch', 'water', 'eye')) {
            $iv = [int]$Cfg[$k + 'Min']
            if ($iv -le 0) { continue }
            if ($now -ge $Hl[$k]) {
                if ($quiet -or $S.home -or $bubble.Visible -or $S.hidden) { $Hl[$k] = $now.AddMinutes(5); continue }
                Show-Bubble $HlMsg[$k] 8; Start-Alert 30
                $Hl[$k] = $now.AddMinutes($iv)
                break
            }
        }
    }
    $todayKey = $now.ToString('yyyy-MM-dd')
    # 점심 알림 (평일)
    $lt = Parse-Hm $Cfg.lunchTime 11.83
    $wd = [int]$now.DayOfWeek
    if ($Cfg.lunchOn -and $wd -ge 1 -and $wd -le 5 -and $now.TimeOfDay -ge $lt -and $now.TimeOfDay -lt $lt.Add([TimeSpan]::FromMinutes(40)) -and [string]$Cfg.lunchDate -ne $todayKey -and -not $quiet -and -not $bubble.Visible -and $idle -lt 120000) {
        $Cfg.lunchDate = $todayKey; Save-Settings
        Wake-Up; Show-Bubble (@('점심시간이에요! 맛있게 드세요 삐요~', '배고프죠? 점심 먹고 와요!', '점심 먹을 시간! 오늘 메뉴는 뭐예요?') | Get-Random) 8
        Start-Alert 40
    }
    # 밤 인사
    if (($now.Hour -ge 22 -or $now.Hour -lt 4) -and $idle -lt 60000 -and -not $bubble.Visible -and -not $quiet) {
        $nk = if ($now.Hour -lt 4) { $now.AddDays(-1).ToString('yyyy-MM-dd') } else { $todayKey }
        if ([string]$Cfg.nightDate -ne $nk) {
            $Cfg.nightDate = $nk; Save-Settings
            Wake-Up; Show-Bubble '하암... 벌써 밤 늦었어요. 오늘은 여기까지 하고 쉬어요!' 8
        }
    }
    # 계절 모습이 바뀌었으면 다시 그리기
    if ((Get-SeasonDir) -ne $script:FrameDir) { Apply-Look }
    # 매주 자동 백업
    $last = $null; try { $last = Parse-Iso $Cfg.backupAt } catch { }
    if (-not $last -or ($now - $last).TotalDays -ge 7) {
        $Cfg.backupAt = $now.ToString('o'); Save-Settings
        try { [void](New-Backup (Join-Path $DataDir 'backup') $false) } catch { Write-Log "자동 백업 실패: $_" }
    }
}

# ================= 기록 · 통계 · 내보내기 =================
$JTypeName = @{ done = '완료'; memo = '메모'; focus = '집중'; event = '일정'; remind = '알림' }
function Get-LogData {
    $now = Get-Date; $today = $now.Date
    $days = New-Object System.Collections.ArrayList
    $byDay = [ordered]@{}
    foreach ($e in $Journal) {
        if ($e.at -lt $today.AddDays(-30)) { break }
        $k = $e.at.ToString('yyyy-MM-dd')
        if (-not $byDay.Contains($k)) { $byDay[$k] = New-Object System.Collections.ArrayList }
        [void]$byDay[$k].Add(@{ time = $e.at.ToString('HH:mm'); type = $e.type; typeName = $JTypeName[$e.type]; text = $e.text })
    }
    foreach ($k in $byDay.Keys) {
        $d = [datetime]::ParseExact($k, 'yyyy-MM-dd', $Inv)
        [void]$days.Add(@{ date = $k; label = (Get-DayLabel $d); items = @($byDay[$k]) })
    }
    $dow = [int]$today.DayOfWeek; $mon = $today.AddDays(-(($dow + 6) % 7)); $m1 = New-Object DateTime($today.Year, $today.Month, 1)
    $st = @{}
    foreach ($p in @(@('week', $mon), @('month', $m1))) {
        $es = @($Journal | Where-Object { $_.at -ge $p[1] })
        $st[$p[0]] = @{ done = @($es | Where-Object { $_.type -eq 'done' }).Count; memo = @($es | Where-Object { $_.type -eq 'memo' }).Count
                        event = @($es | Where-Object { $_.type -eq 'event' }).Count; focus = @($es | Where-Object { $_.type -eq 'focus' }).Count
                        focusMin = [int](@($es | Where-Object { $_.type -eq 'focus' } | Measure-Object -Property n -Sum).Sum) }
    }
    $last7 = @()
    for ($i = 6; $i -ge 0; $i--) {
        $d = $today.AddDays(-$i)
        $es = @($Journal | Where-Object { $_.at.Date -eq $d })
        $last7 += @{ label = $WeekKo[[int]$d.DayOfWeek]; date = ('{0}/{1}' -f $d.Month, $d.Day); done = @($es | Where-Object { $_.type -eq 'done' }).Count; focus = @($es | Where-Object { $_.type -eq 'focus' }).Count }
    }
    return @{ ok = $true; days = @($days); stats = $st; last7 = $last7; affection = [int]$Cfg.affection; bond = (Get-Bond ([int]$Cfg.affection)) }
}
function Get-MonthText {
    $now = Get-Date; $m1 = New-Object DateTime($now.Year, $now.Month, 1)
    $es = @($Journal | Where-Object { $_.at -ge $m1 } | Sort-Object at)
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine(('{0}년 {1}월 업무일지' -f $now.Year, $now.Month))
    $cur = ''
    foreach ($e in $es) {
        $k = '{0}/{1}({2})' -f $e.at.Month, $e.at.Day, $WeekKo[[int]$e.at.DayOfWeek]
        if ($k -ne $cur) { [void]$sb.AppendLine(''); [void]$sb.AppendLine("[$k]"); $cur = $k }
        [void]$sb.AppendLine(('- [{0}] {1}' -f $JTypeName[$e.type], $e.text))
    }
    $done = @($es | Where-Object { $_.type -eq 'done' }).Count
    $fm = [int](@($es | Where-Object { $_.type -eq 'focus' } | Measure-Object -Property n -Sum).Sum)
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine(('합계: 끝낸 일 {0}개 · 일정 {1}개 · 메모 {2}개 · 집중 {3}분' -f $done, @($es | Where-Object { $_.type -eq 'event' }).Count, @($es | Where-Object { $_.type -eq 'memo' }).Count, $fm))
    return $sb.ToString()
}
function New-Backup([string]$destDir, [bool]$withCsv) {
    if (-not (Test-Path $destDir)) { New-Item -ItemType Directory -Path $destDir | Out-Null }
    $stamp = (Get-Date).ToString('yyyyMMdd_HHmm')
    $tmp = Join-Path $env:TEMP ("omoki_backup_" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $tmp | Out-Null
    try {
        foreach ($fx in @('todos.json', 'memos.json', 'journal.json', 'links.json', 'snippets.json', 'settings.json')) {
            $p = Join-Path $DataDir $fx; if (Test-Path $p) { Copy-Item $p (Join-Path $tmp $fx) }
        }
        if ($withCsv) {
            $Todos | ForEach-Object { [pscustomobject]@{ 제목 = $_.title; 날짜 = (Format-When $_.due $_.hasTime); 반복 = (Format-Rep $_.rep); 중요 = $(if ($_.pri) { 'O' } else { '' }); 완료 = $(if ($_.done) { 'O' } else { '' }) } } |
                ConvertTo-Csv -NoTypeInformation | Set-Content (Join-Path $tmp 'todos.csv') -Encoding UTF8
            $Memos | ForEach-Object { [pscustomobject]@{ 작성 = $_.created.ToString('yyyy-MM-dd HH:mm'); 내용 = $_.text } } |
                ConvertTo-Csv -NoTypeInformation | Set-Content (Join-Path $tmp 'memos.csv') -Encoding UTF8
            $Journal | ForEach-Object { [pscustomobject]@{ 시각 = $_.at.ToString('yyyy-MM-dd HH:mm'); 종류 = $JTypeName[$_.type]; 내용 = $_.text } } |
                ConvertTo-Csv -NoTypeInformation | Set-Content (Join-Path $tmp 'journal.csv') -Encoding UTF8
        }
        $zip = Join-Path $destDir ("Omoki_backup_$stamp.zip")
        if (Test-Path $zip) { Remove-Item $zip -Force }
        [System.IO.Compression.ZipFile]::CreateFromDirectory($tmp, $zip)
    } finally { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }
    # 자동 백업은 최근 8개만 남기기
    if (-not $withCsv) { Get-ChildItem $destDir -Filter 'Omoki_backup_*.zip' | Sort-Object Name -Descending | Select-Object -Skip 8 | Remove-Item -Force -ErrorAction SilentlyContinue }
    return $zip
}

# ================= 자동 업데이트 (GitHub) =================
$UpdateBase = 'https://raw.githubusercontent.com/adcseojun-oss/omoki/main/'
$Upd = @{ status = ''; latest = ''; notes = ''; checking = $false; job = $null; files = @(); stage = $null; nextCheck = (Get-Date).AddSeconds(90); lastCheck = $null }
function Get-LocalHash([string]$rel) {
    $p = Join-Path $PSScriptRoot ($rel -replace '/', '\')
    if (-not (Test-Path -LiteralPath $p)) { return '' }
    try { return (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLower() } catch { return '' }
}
function Start-UpdateCheck([bool]$manual = $false) {
    if ($Upd.checking -or $Upd.job) { return }
    $Upd.checking = $true; $Upd.manual = $manual
    $Upd.status = '확인하는 중...'
    Start-Fetch 'ver' ($UpdateBase + 'version.json?t=' + (Get-Date).Ticks)
}
function Tick-Update {
    $now = Get-Date
    if ($Cfg.autoUpdate -and -not $Upd.checking -and -not $Upd.job -and $now -ge $Upd.nextCheck) {
        $Upd.nextCheck = $now.AddHours(6)
        Start-UpdateCheck $false
    }
    $r = Poll-Fetch 'ver'
    if ($r) {
        $Upd.checking = $false; $Upd.lastCheck = $now
        if (-not $r.ok) { $Upd.status = '업데이트 서버에 연결하지 못했어요'; if ($Upd.manual) { Notify '업데이트를 확인하지 못했어요. (인터넷 확인)' 4 }; Write-Log "업데이트 확인 실패: $($r.error)"; return }
        try {
            $v = $r.text | ConvertFrom-Json
            $Upd.latest = [string]$v.version; $Upd.notes = [string]$v.notes
            $need = @()
            foreach ($uf in $v.windows.files) {
                $rel = [string]$uf.path
                if ($rel -match '\.\.' -or $rel -match '^[\\/]' -or $rel -match ':') { continue }
                if ((Get-LocalHash $rel) -ne ([string]$uf.sha256).ToLower()) { $need += @{ path = $rel; sha256 = ([string]$uf.sha256).ToLower() } }
            }
            if ($need.Count -eq 0) {
                $Upd.status = '최신 버전이에요'
                if ($Upd.manual) { Notify ("최신 버전이에요! (v{0})" -f $AppVersion) 4 }
                return
            }
            $Upd.status = ('새 버전 v{0} 받는 중... ({1}개 파일)' -f $Upd.latest, $need.Count)
            $stage = Join-Path $env:TEMP ('omoki_update_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $stage | Out-Null
            $ps = [PowerShell]::Create()
            [void]$ps.AddScript({
                param($base, $files, $stage)
                [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12
                $wc = New-Object System.Net.WebClient
                $wc.Headers.Add('User-Agent', 'Omoki-Updater')
                $sha = [System.Security.Cryptography.SHA256]::Create()
                foreach ($uf in $files) {
                    $bytes = $wc.DownloadData($base + 'windows/' + $uf.path + '?v=' + $uf.sha256.Substring(0, 12))
                    $h = ([BitConverter]::ToString($sha.ComputeHash($bytes)) -replace '-', '').ToLower()
                    if ($h -ne $uf.sha256) { return ('파일이 손상됐어요: ' + $uf.path) }
                    $dst = Join-Path $stage ($uf.path -replace '/', '\')
                    $dd = Split-Path $dst -Parent
                    if (-not (Test-Path $dd)) { New-Item -ItemType Directory -Path $dd -Force | Out-Null }
                    [System.IO.File]::WriteAllBytes($dst, $bytes)
                }
                return 'ok'
            }).AddArgument($UpdateBase).AddArgument($need).AddArgument($stage)
            $Upd.job = @{ ps = $ps; h = $ps.BeginInvoke() }; $Upd.files = $need; $Upd.stage = $stage
        } catch { $Upd.status = '업데이트 정보를 읽지 못했어요'; Write-Log "업데이트 정보 오류: $_" }
    }
    if ($Upd.job -and $Upd.job.h.IsCompleted) {
        $res = ''
        try { $o = $Upd.job.ps.EndInvoke($Upd.job.h); $res = if ($o.Count -gt 0) { [string]$o[0] } else { [string]$Upd.job.ps.Streams.Error[0] } } catch { $res = "$_" }
        try { $Upd.job.ps.Dispose() } catch { }
        $Upd.job = $null
        if ($res -ne 'ok') {
            $Upd.status = '업데이트를 받지 못했어요'; Write-Log "업데이트 받기 실패: $res"
            Remove-Item $Upd.stage -Recurse -Force -ErrorAction SilentlyContinue
            $Upd.nextCheck = $now.AddHours(1)
            return
        }
        Apply-Update
    }
}
function Apply-Update {
    $files = @($Upd.files)
    $restart = $false
    try {
        # Omoki.ps1 은 맨 마지막에 바꿔야 새 버전 검사 뒤 다시 켜져요
        $ordered = @($files | Where-Object { $_.path -ne 'Omoki.ps1' }) + @($files | Where-Object { $_.path -eq 'Omoki.ps1' })
        foreach ($uf in $ordered) {
            $src = Join-Path $Upd.stage ($uf.path -replace '/', '\')
            $dst = Join-Path $PSScriptRoot ($uf.path -replace '/', '\')
            $dd = Split-Path $dst -Parent
            if (-not (Test-Path $dd)) { New-Item -ItemType Directory -Path $dd -Force | Out-Null }
            Copy-Item -LiteralPath $src -Destination $dst -Force
            try { Unblock-File -LiteralPath $dst -ErrorAction SilentlyContinue } catch { }
            if ($uf.path -notmatch '^(ui/|google/|README)') { $restart = $true }
        }
        $Cfg.updateNotes = $Upd.notes; $Cfg.updateFrom = $AppVersion; Save-Settings
        Write-Log ("업데이트 적용: v{0} → v{1} ({2}개 파일)" -f $AppVersion, $Upd.latest, $files.Count)
        $Upd.status = ('v{0} 로 업데이트했어요' -f $Upd.latest)
        if (-not ($files | Where-Object { $_.path -eq 'Omoki.ps1' }) -and $restart) { Restart-Omoki }
        elseif (-not $restart) { Notify ("새 버전으로 바꿨어요! v{0}" -f $Upd.latest) 5 }
    } catch { $Upd.status = '업데이트 적용 실패'; Write-Log "업데이트 적용 실패: $_" }
    finally { Remove-Item $Upd.stage -Recurse -Force -ErrorAction SilentlyContinue }
}
# 업데이트 뒤 처음 켜졌을 때 알려주기
function Show-UpdatedNote {
    if ([string]$Cfg.lastVersion -eq $AppVersion) { return }
    $first = -not [string]$Cfg.lastVersion
    $Cfg.lastVersion = $AppVersion; Save-Settings
    if ($first) { return }
    $n = [string]$Cfg.updateNotes
    $msg = "오목이가 v$AppVersion 으로 업데이트됐어요!"
    if ($n) { $msg += "`n" + $n }
    Show-Bubble $msg 12 'omoki:tab:set'
    Start-Alert 40
}

# ================= 매 프레임 =================
function On-Tick {
    $S.tick++
    if ($S.home -or $S.state -eq 'gohome') { Tick-Home } else { Move-Bird; Tick-Home }

    if ($bubble.Visible) {
        Update-BubblePos
        if ($S.bubbleT -gt 0) { $S.bubbleT--; if ($S.bubbleT -eq 0) { $bubble.Hide(); $S.bubbleUrl = $null } }
    }

    if ($S.tick % 10 -eq 0) { Check-Bridge }
    try { Tick-Hearts } catch { }
    if ($F.on) { if ($S.tick % 5 -eq 0) { try { Tick-Focus } catch { Write-Log "집중 타이머 오류: $_" } } else { Update-FocusPill } }
    elseif ($fp.Visible) { $fp.Hide() }
    if ($S.tick % 12 -eq 0) { try { Check-Clipboard } catch { } }
    if ($S.tick % 3 -eq 1) { Check-CaptureOpen }
    if ($S.tick % 125 -eq 0) { try { Check-Life } catch { Write-Log "루틴 오류: $_ $($_.InvocationInfo.PositionMessage)" } }
    if ($S.tick % 25 -eq 13) { try { Tick-Net } catch { Write-Log "날씨/환율 오류: $_" } }
    if ($S.tick % 25 -eq 7) { try { Tick-Update } catch { Write-Log "업데이트 오류: $_" } }
    if ($S.tick % 750 -eq 60) { try { Check-PC } catch { Write-Log "PC 상태 오류: $_" } }
    if ($S.tick -eq 150) { try { [void](Get-AppIndex) } catch { } ; Request-Rates }
    if ($S.tick % 3 -eq 0) { Check-Quick; Check-Notebook; try { Pump-WvBridge } catch { Write-Log "연결 오류: $_"; $Bridge.cur = $null }; try { Check-Login } catch { } }

    Pump-Server
    Check-Hotkey

    if ($S.tick % 50 -eq 0) { Watch-Self; Check-LauncherBuild }

    if ($S.tick % 25 -eq 0) {
        if ((Test-GasReady) -and (Get-Date) -ge $S.nextSync -and -not $S.syncing) {
            $S.nextSync = (Get-Date).AddMinutes([Math]::Max(1, [int]$Cfg.syncMin))
            Start-Sync
        }
        if ((Test-GasReady) -and -not $S.syncing -and -not $DS.busy -and (Get-Date) -ge $DS.next) { try { Sync-DS } catch { $DS.busy = $false; Write-Log "메모 동기화 오류: $_" } }
        Check-Alerts
    }
}

# ================= 마우스 =================
$pic.add_MouseDown({
    param($sender, $e)
    Touch-Use
    if ($e.Button -ne [System.Windows.Forms.MouseButtons]::Left) { return }
    $c = [System.Windows.Forms.Cursor]::Position
    $S.down = $true; $S.moved = $false
    $S.downX = $c.X; $S.downY = $c.Y
    $S.offX = $c.X - $form.Left; $S.offY = $c.Y - $form.Top
})
$pic.add_MouseMove({
    param($sender, $e)
    if (-not $S.down) { try { On-PetMove } catch { }; return }
    $c = [System.Windows.Forms.Cursor]::Position
    if (-not $S.moved -and ([Math]::Abs($c.X - $S.downX) + [Math]::Abs($c.Y - $S.downY)) -gt 5) {
        $S.moved = $true; $S.state = 'drag'; $S.anim = 0; $S.perch = $null; $S.perchLeft = $null
    }
    if ($S.moved) {
        $S.x = [double]($c.X - $S.offX); $S.y = [double]($c.Y - $S.offY)
        $form.Location = New-Object System.Drawing.Point([int]$S.x, [int]$S.y)
    }
})
$pic.add_MouseUp({
    param($sender, $e)
    if ($e.Button -ne [System.Windows.Forms.MouseButtons]::Left) { return }
    $S.down = $false
    if ($S.moved) { $S.state = 'fall'; $S.vy = 0; $S.moved = $false; return }
    if ($bubble.Visible -and $S.bubbleT -lt 0) { $bubble.Hide(); $S.bubbleT = 0; $S.bubbleUrl = $null; return }
    Toggle-Notebook
    Start-Alert 20
})

# ================= 메뉴 / 트레이 =================
function Set-Hidden([bool]$h) {
    $S.hidden = $h
    if ($h) { $form.Hide(); $bubble.Hide(); $nest.Hide() } else { $nest.Show(); if (-not $S.home) { $form.Show() } }
    $miHide.Text = if ($h) { '오목이 보이기' } else { '오목이 숨기기' }
}
function Set-Startup([bool]$on) {
    try {
        if ($on) {
            $ws = New-Object -ComObject WScript.Shell
            $lnk = $ws.CreateShortcut($StartupLink)
            Set-LinkTarget $lnk
            $lnk.Save()
            Show-Bubble '이제 컴퓨터 켜면 제가 먼저 출근할게요!' 4
        } else {
            if (Test-Path $StartupLink) { Remove-Item $StartupLink -Force }
            Show-Bubble '자동 실행을 껐어요.' 3
        }
    } catch { Write-Log "시작프로그램 설정 실패: $_"; Show-Bubble '자동 실행 설정에 실패했어요.' 4 }
}

$menu = New-Object System.Windows.Forms.ContextMenuStrip
$menu.Font = $font
$miOpen  = $menu.Items.Add('수첩 열기')
$miTodo  = $menu.Items.Add('할 일 보기')
$miSyncM = $menu.Items.Add('일정·메일 지금 확인')
$miFocus = $menu.Items.Add('집중 타이머 시작')
$miDnd   = $menu.Items.Add('1시간 동안 조용히')
$miCap   = $menu.Items.Add('화면 캡처해서 메모')
$miWidget = $menu.Items.Add('바탕화면 메모 띄우기')
$miUpd   = $menu.Items.Add('업데이트 확인')
[void]$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
$miWander  = New-Object System.Windows.Forms.ToolStripMenuItem('돌아다니기');  $miWander.CheckOnClick = $true;  $miWander.Checked = [bool]$Cfg.wander
$miChatter = New-Object System.Windows.Forms.ToolStripMenuItem('가끔 말 걸기'); $miChatter.CheckOnClick = $true; $miChatter.Checked = [bool]$Cfg.chatter
$miStartup = New-Object System.Windows.Forms.ToolStripMenuItem('윈도우 시작 시 자동 실행'); $miStartup.CheckOnClick = $true; $miStartup.Checked = (Test-Path $StartupLink)
[void]$menu.Items.Add($miWander); [void]$menu.Items.Add($miChatter); [void]$menu.Items.Add($miStartup)
$miHome = $menu.Items.Add('집에 가서 쉬기')
$miHide = $menu.Items.Add('오목이 숨기기')
$miSet  = $menu.Items.Add('설정...')
[void]$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
$miExit = $menu.Items.Add('종료')

$miOpen.add_Click({ Open-Notebook 'today' })
$miTodo.add_Click({ Open-Notebook 'todo' })
$miSyncM.add_Click({ if (Test-GasReady) { $S.syncing = $false; Start-Sync; Show-Bubble '일정이랑 메일 확인해 볼게요!' 3 } else { Open-Notebook 'set' } })
$miWander.add_Click({ $Cfg.wander = $miWander.Checked; Save-Settings; if (-not $Cfg.wander -and $S.state -in @('walk','fly')) { $S.state = 'idle'; $S.wait = 200 } })
$miChatter.add_Click({ $Cfg.chatter = $miChatter.Checked; Save-Settings })
$miStartup.add_Click({ Set-Startup $miStartup.Checked })
$miHide.add_Click({ Set-Hidden (-not $S.hidden) })
$miHome.add_Click({ if ($S.home) { Wake-Up } else { Go-Home } })
$miSet.add_Click({ Open-Notebook 'set' })
$miFocus.add_Click({ if ($F.on) { Stop-Focus; Show-Bubble '집중 타이머를 껐어요.' 3 } else { Start-Focus 0 } })
$miDnd.add_Click({ if ($Cfg.dndUntil -and (Parse-Iso $Cfg.dndUntil) -gt (Get-Date)) { Show-Bubble (Set-Dnd 'off' 0) 3 } else { Show-Bubble (Set-Dnd 'min' 60) 3 } })
$miCap.add_Click({ Start-Capture })
$miWidget.add_Click({ Toggle-Widget })
$miUpd.add_Click({ Start-UpdateCheck $true; Show-Bubble '새 버전이 있는지 확인할게요!' 3 })
$menu.add_Opening({
    $miFocus.Text = if ($F.on) { '집중 타이머 끄기' } else { ('집중 타이머 시작 ({0}분)' -f [int]$Cfg.focusMin) }
    $miWidget.Text = if ($script:WgForm -and $script:WgForm.Visible) { '바탕화면 메모 숨기기' } else { '바탕화면 메모 띄우기' }
    $miDnd.Text = if ($Cfg.dndUntil -and (Parse-Iso $Cfg.dndUntil) -gt (Get-Date)) { '방해 금지 끄기' } else { '1시간 동안 조용히' }
})
$miExit.add_Click({
    $timer.Stop(); try { [OmokiHotkey]::Stop() } catch {}; $tray.Visible = $false; $tray.Dispose()
    try { $fp.Close(); foreach ($h in $Hearts) { $h.f.Close() } } catch {}
    try { $qf.Close() } catch {}
    try { if ($script:UseWv) { $script:NbForm.Dispose() } else { [OmokiWin]::Close((Get-NbHwndChrome)) } } catch {}
    try { $Srv.listener.Stop() } catch {}
    $bubble.Close(); $form.Close()
})
$pic.ContextMenuStrip = $menu

$iconBmp = New-Object System.Drawing.Bitmap(32, 32)
$ig = [System.Drawing.Graphics]::FromImage($iconBmp)
$ig.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
$src = $FR['blink1']; $side = [Math]::Max($src.Width, $src.Height)
$ig.DrawImage($src, [int]((32 - 32 * $src.Width / $side) / 2), [int]((32 - 32 * $src.Height / $side) / 2), [int](32 * $src.Width / $side), [int](32 * $src.Height / $side))
$ig.Dispose()
$TrayIcon = if (Test-Path $IcoPath) { New-Object System.Drawing.Icon($IcoPath, 32, 32) } else { [System.Drawing.Icon]::FromHandle($iconBmp.GetHicon()) }
$tray = New-Object System.Windows.Forms.NotifyIcon
$tray.Icon = $TrayIcon
$tray.Text = '오목이'
$tray.ContextMenuStrip = $menu
$tray.Visible = $true
$tray.add_MouseClick({ param($sx, $e) if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) { if ($S.hidden) { Set-Hidden $false } else { Open-Notebook '' } } })

# ================= 시작 =================
$wa0 = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
$S.x = [double]($wa0.Right - $form.Width - 120)
$S.y = [double]($wa0.Bottom - $form.Height + 2)
$form.Location = New-Object System.Drawing.Point([int]$S.x, [int]$S.y)

Start-Server
Set-HotkeyMode
try { if (-not [OmokiHotkey]::Start()) { Write-Log '단축키 등록 실패' } } catch { Write-Log "단축키 등록 오류: $_" }
$script:TickErrors = 0
$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 40
$script:InTick = $false
$timer.add_Tick({
    # 클립보드 등 처리 중에 타이머가 또 불려 겹쳐 실행되는 것을 막기
    if ($script:InTick) { return }
    $script:InTick = $true
    try { On-Tick } catch {
        $script:TickErrors++
        if ($script:TickErrors -le 20) { Write-Log "tick 오류: $_ $($_.InvocationInfo.PositionMessage)" }
    } finally { $script:InTick = $false }
})
$form.add_Shown({
    try { Place-Nest; $nest.Show() } catch { Write-Log "둥지 표시 실패: $_" }
    try { if ([double]$Cfg.opacity -lt 1) { $form.Opacity = [Math]::Max(0.3, [double]$Cfg.opacity) } } catch { }
    $timer.Start()
    try { Start-LauncherBuild } catch { Write-Log "exe 준비 실패: $_" }
    try { Prepare-Quick $true } catch { Write-Log "빠른 입력창 준비 실패: $_" }
    try { Prepare-Notebook } catch { Write-Log "수첩 준비 실패: $_" }
    $msg = if (Test-GasReady) { '삐요! 오목이 출근했어요.' } else { "삐요! 오목이 출근했어요.`n저를 누르면 수첩이 열려요." }
    Show-Bubble $msg 5
    Start-Alert 40
    try { Play-Chirp 'hello' } catch { }
    if (-not $Cfg.onboarded) { $UI.firstOpenAt = (Get-Date).AddSeconds(4) }
    if ($Cfg.widgetOn) { $UI.widgetAt = (Get-Date).AddSeconds(3) }
    if (@($Notes | Where-Object { $_.open }).Count -gt 0) { $UI.notesAt = (Get-Date).AddSeconds(4) }   # 지난번에 띄워 둔 메모 위젯 다시 띄우기   # 처음이면 수첩을 열어 사용 방법 안내
    try { Show-UpdatedNote } catch { }
})

try {
    [System.Windows.Forms.Application]::Run($form)
} catch {
    Write-Log "실행 오류: $_"
    [System.Windows.Forms.MessageBox]::Show("오목이 실행 중 오류가 났어요.`n$($_.Exception.Message)`n로그: $LogFile", '오목이') | Out-Null
} finally {
    try { [OmokiHotkey]::Stop() } catch {}
    try { $tray.Visible = $false; $tray.Dispose() } catch {}
    try { $script:Mutex.ReleaseMutex() } catch {}
}
