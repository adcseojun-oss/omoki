# 오목이 지우기
$dir = Join-Path $env:LOCALAPPDATA 'Programs\Omoki'
Write-Host ''
Write-Host '  오목이를 지울게요...'
try {
    Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like '*Omoki.ps1*' } |
        ForEach-Object { try { Stop-Process -Id $_.ProcessId -Force } catch { } }
} catch { }
Start-Sleep -Milliseconds 800
foreach ($p in @((Join-Path ([Environment]::GetFolderPath('Desktop')) 'Omoki.lnk'),
                 (Join-Path ([Environment]::GetFolderPath('Programs')) 'Omoki.lnk'),
                 (Join-Path ([Environment]::GetFolderPath('Startup')) 'Omoki.lnk'))) {
    if (Test-Path $p) { Remove-Item $p -Force }
}
if (Test-Path $dir) { Remove-Item $dir -Recurse -Force }
$data = Join-Path $env:APPDATA 'Omoki'
Write-Host '  프로그램을 지웠어요.'
$a = Read-Host '  할 일·메모·설정 기록도 지울까요? (y 입력 후 Enter, 남기려면 그냥 Enter)'
if ($a -eq 'y' -and (Test-Path $data)) { Remove-Item $data -Recurse -Force; Write-Host '  기록도 지웠어요.' }
else { Write-Host ('  기록은 남겨 뒀어요: ' + $data) }
Write-Host ''
