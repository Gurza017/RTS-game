# СБОРКА И ПРОВЕРКА (ТЗ 18.12.2026): C# → импорт → дым Main → матрица 1-к-1.
# Матрица — папки qa_m18_* и qa_m19_* со сценой Test.tscn (одна правка — один стенд).
# Сводка считает «провалов: N», SCRIPT ERROR, Failed to load script, Parse Error
# и стенд без строки итога (упал молча). Код выхода 0 — всё зелёное.
#   powershell -ExecutionPolicy Bypass -File tools\build_check.ps1
#   ... -Godot <путь к console.exe> -Only qa_m18_05_panel_width
param(
    [string]$Godot = "E:\Downloads\Godot_v4.7.1-stable_mono_win64\Godot_v4.7.1-stable_mono_win64\Godot_v4.7.1-stable_mono_win64_console.exe",
    [string]$Only = "",
    [int]$StandTimeoutSec = 600
)
$ErrorActionPreference = "Continue"
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root
$logDir = Join-Path $env:TEMP "tts_build_check"
New-Item -ItemType Directory -Force $logDir | Out-Null
$bad = 0

# Godot пишет UTF-8; перенаправление *> в PowerShell 5.1 дало бы UTF-16 и
# ошибки NativeCommandError — поэтому только Start-Process с файлами
function Invoke-Godot([string[]]$GArgs, [string]$log) {
    $p = Start-Process -FilePath $Godot -ArgumentList $GArgs -RedirectStandardOutput $log `
        -RedirectStandardError ($log + ".err") -NoNewWindow -PassThru
    if (-not $p.WaitForExit($StandTimeoutSec * 1000)) { $p.Kill(); Add-Content $log "СТОРОЖ СКРИПТА: снят по сроку" -Encoding utf8 }
    Get-Content ($log + ".err") -Encoding utf8 | Add-Content $log -Encoding utf8
}

function Test-Log([string]$name, [string]$log, [bool]$needTotal) {
    $t = Get-Content $log -Raw -Encoding utf8
    $se = ([regex]::Matches($t, "SCRIPT ERROR")).Count
    $fl = ([regex]::Matches($t, "Failed to load script|Parse Error")).Count
    $m = [regex]::Match($t, "провалов:\s*(\d+)")
    $fails = if ($m.Success) { [int]$m.Groups[1].Value } else { -1 }
    $ok = ($se -eq 0) -and ($fl -eq 0) -and ((-not $needTotal) -or ($fails -eq 0))
    $tot = if ($needTotal) { if ($fails -lt 0) { "НЕТ ИТОГА" } else { "провалов $fails" } } else { "-" }
    Write-Host ("{0,-28} {1,-14} SCRIPT ERROR {2,-3} загрузка {3,-3} {4}" -f $name, $tot, $se, $fl, $(if ($ok) { "OK" } else { "КРАСНЫЙ  ($log)" }))
    return $ok
}

Write-Host "== dotnet build"
dotnet build "Ten Thousand Spearmen.csproj" -nologo -v q
if ($LASTEXITCODE -ne 0) { Write-Host "СБОРКА C# НЕ ПРОШЛА"; exit 1 }

Write-Host "== импорт"
$imp = Join-Path $logDir "import.log"
Invoke-Godot @("--headless", "--path", ".", "--import") $imp
if (-not (Test-Log "импорт" $imp $false)) { $bad++ }

Write-Host "== дым Main (600 кадров)"
$sm = Join-Path $logDir "smoke.log"
Invoke-Godot @("--headless", "--path", ".", "res://scenes/Main.tscn", "--quit-after", "600") $sm
if (-not (Test-Log "дым Main" $sm $false)) { $bad++ }

Write-Host "== матрица"
$stands = Get-ChildItem -Directory | Where-Object { $_.Name -like "qa_m18_*" -or $_.Name -like "qa_m19_*" -or $_.Name -like "qa_m20_*" -or $_.Name -like "qa_m21_*" -or $_.Name -like "qa_m22_*" -or $_.Name -like "qa_m23_*" } | Where-Object { Test-Path (Join-Path $_.FullName "Test.tscn") } | Sort-Object Name
if ($Only -ne "") { $stands = $stands | Where-Object { $_.Name -eq $Only } }
foreach ($s in $stands) {
    $log = Join-Path $logDir ($s.Name + ".log")
    Invoke-Godot @("--headless", "--path", ".", "res://$($s.Name)/Test.tscn", "--", "nowait=1") $log
    if (-not (Test-Log $s.Name $log $true)) { $bad++ }
}
Write-Host ""
if ($bad -eq 0) { Write-Host "ИТОГ: всё зелёное ($($stands.Count) стендов матрицы)"; exit 0 }
Write-Host "ИТОГ: красных $bad"; exit 1
