# 오목이 설치 (압축을 푼 폴더에서 OmokiSetup.bat 이 실행해요)
$ErrorActionPreference = 'Stop'
$src = Join-Path $PSScriptRoot 'windows'
$dir = Join-Path $env:LOCALAPPDATA 'Programs\Omoki'
Write-Host ''
Write-Host '  오목이 설치를 시작해요...'
if (-not (Test-Path (Join-Path $src 'Omoki.ps1'))) {
    Write-Host '  windows 폴더를 찾지 못했어요. 압축을 모두 푼 뒤 다시 실행해 주세요.'
    exit 1
}
# 켜져 있는 오목이는 잠깐 끄기
try {
    Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like '*Omoki.ps1*' } |
        ForEach-Object { try { Stop-Process -Id $_.ProcessId -Force } catch { } }
} catch { }
Start-Sleep -Milliseconds 800
New-Item -ItemType Directory -Force -Path $dir | Out-Null
Copy-Item -Path (Join-Path $src '*') -Destination $dir -Recurse -Force
Get-ChildItem $dir -Recurse -File | ForEach-Object { try { Unblock-File -LiteralPath $_.FullName } catch { } }
Write-Host ('  설치 위치: ' + $dir)
Start-Process -FilePath (Join-Path $env:WINDIR 'System32\wscript.exe') -ArgumentList ('"' + (Join-Path $dir 'start.vbs') + '"')
Write-Host ''
Write-Host '  설치 끝! 화면 아래에 오목이가 나타나요.'
Write-Host '  - 바탕화면에 Omoki 바로가기가 생겨요 (처음 켤 때 10초쯤 걸려요)'
Write-Host '  - 빠른 입력: Win + Space   /   오목이를 누르면 수첩이 열려요'
Write-Host '  - 새 버전은 오목이가 알아서 업데이트해요'
Write-Host ''
