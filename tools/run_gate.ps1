# Шлюз стендов: гоняет список папок qa_* headless по очереди и пишет сводку.
# Файл обязан быть в UTF-8 С BOM (Windows PowerShell 5.1 без BOM читает ANSI и
# ломает строки с кириллицей), логи стендов читать -Encoding UTF8.
# Запускать ОТСОЕДИНЁННО (Start-Process powershell -ArgumentList '-File tools/run_gate.ps1 ...'),
# а не фоновым Bash: десятиминутный лимит режет прогон.
#
#   tools/run_gate.ps1 -Out <папка логов> [-List <файл со списком папок>] [-Stands qa_a,qa_b]
#                      [-TimeoutSec 600] [-Extra knob=a:false,knob=b:false] [-Until "20:30"]
#
# Правила сводки (CLAUDE.md, «Сборка и проверка»):
#  • провалы ищутся по строкам «НЕ ПРОШЛО» и «провалов: N», а не по FAIL;
#  • считаются SCRIPT ERROR и «Failed to load script» — ошибка внутри блока
#    роняет стенд молча, и «провалов: 0» остаётся;
#  • «файла сцены нет» печатается отдельно: у qa_army сцены Matrix/MatrixLive/
#    SelfTest, у оконных — Shot.tscn (их шлюз НЕ гоняет — headless слеп).
param(
    [Parameter(Mandatory = $true)][string]$Out,
    [string]$List = "",
    [string[]]$Stands = @(),
    [int]$TimeoutSec = 600,
    [string[]]$Extra = @(),
    [string]$Until = "",
    [string]$Godot = "E:\Downloads\Godot_v4.7.1-stable_mono_win64\Godot_v4.7.1-stable_mono_win64\Godot_v4.7.1-stable_mono_win64_console.exe"
)
$ErrorActionPreference = "Continue"
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root
New-Item -ItemType Directory -Force $Out | Out-Null
if ($List -ne "") {
    $Stands += (Get-Content $List | ForEach-Object { $_ -split '\s+' } | Where-Object { $_ -ne "" })
}
# Особые сцены
$scenes = @{
    "qa_army" = @("Matrix.tscn", "MatrixLive.tscn", "SelfTest.tscn")
}
$rows = @()
$started = Get-Date
foreach ($st in $Stands) {
    $list = @("Test.tscn")
    # Разворачиваем явно: вложенный массив давал один проход с тегом
    # «qa_army/Matrix MatrixLive SelfTest» и «НЕТ СЦЕНЫ» (10.11.2026)
    if ($scenes.ContainsKey($st)) { $list = @($scenes[$st] | ForEach-Object { "$_" }) }
    foreach ($sc in $list) {
        $path = Join-Path $root (Join-Path $st $sc)
        $tag = "$st/$sc".Replace(".tscn", "")
        $log = Join-Path $Out ("$st" + "_" + $sc.Replace(".tscn", "") + ".log")
        # Бюджет времени: после срока (-Until "HH:mm") оставшиеся стенды не
        # запускаются и идут в сводку как ПРОПУЩЕН
        if ($Until -ne "" -and (Get-Date) -gt [datetime]$Until) {
            $rows += [pscustomobject]@{ stand = $tag; status = "ПРОПУЩЕН"; fails = -1; errors = 0; secs = 0 }
            continue
        }
        if (-not (Test-Path $path)) {
            $rows += [pscustomobject]@{ stand = $tag; status = "НЕТ СЦЕНЫ"; fails = -1; errors = 0; secs = 0 }
            continue
        }
        $t0 = Get-Date
        $p = Start-Process -FilePath $Godot -ArgumentList (@("--headless", "--path", ".", "res://$st/$sc") + $(if ($Extra.Count -gt 0) { @("--") + $Extra } else { @() })) `
            -RedirectStandardOutput $log -RedirectStandardError ($log + ".err") -PassThru -NoNewWindow
        $done = $p.WaitForExit($TimeoutSec * 1000)
        if (-not $done) {
            try { $p.Kill() } catch {}
            $status = "ТАЙМАУТ"
        } else { $status = "ok" }
        $secs = [int]((Get-Date) - $t0).TotalSeconds
        $txt = ""
        if (Test-Path $log) { $txt = Get-Content $log -Raw -Encoding UTF8 -ErrorAction SilentlyContinue }
        $err = ""
        if (Test-Path ($log + ".err")) { $err = Get-Content ($log + ".err") -Raw -Encoding UTF8 -ErrorAction SilentlyContinue }
        $all = "$txt`n$err"
        $ne = ([regex]::Matches($all, "НЕ ПРОШЛО")).Count
        # Только строки, НАЧИНАЮЩИЕСЯ с метки: текст вердикта «ни одной SCRIPT ERROR»
        # иначе считался ошибкой (qa_log_1025, 10.11.2026)
        $se = ([regex]::Matches($all, "(?m)^SCRIPT ERROR")).Count + ([regex]::Matches($all, "(?m)^ERROR: Failed to load script")).Count
        $fails = -1
        $m = [regex]::Matches($txt, "провалов:\s*(\d+)")
        if ($m.Count -gt 0) { $fails = 0; foreach ($mm in $m) { $fails += [int]$mm.Groups[1].Value } }
        if ($fails -lt 0 -and $ne -gt 0) { $fails = $ne }
        if ($fails -lt 0 -and $status -eq "ok") { $status = "НЕТ ВЕРДИКТА" }
        if ($fails -gt 0 -and $status -eq "ok") { $status = "КРАСНЫЙ" }
        if ($se -gt 0 -and $status -eq "ok") { $status = "SCRIPT ERROR" }
        $rows += [pscustomobject]@{ stand = $tag; status = $status; fails = $fails; errors = $se; secs = $secs }
        "{0,-44} {1,-14} провалов {2,4}  ошибок {3,3}  {4,5} с" -f $tag, $status, $fails, $se, $secs | Tee-Object -FilePath (Join-Path $Out "progress.txt") -Append
    }
}
$total = [int]((Get-Date) - $started).TotalMinutes
$sum = Join-Path $Out "SUMMARY.txt"
"ШЛЮЗ: стендов $($rows.Count), минут $total" | Out-File $sum -Encoding utf8
$rows | Sort-Object { $_.status -eq "ok" }, stand | ForEach-Object {
    "{0,-44} {1,-14} провалов {2,4}  ошибок {3,3}  {4,5} с" -f $_.stand, $_.status, $_.fails, $_.errors, $_.secs
} | Out-File $sum -Append -Encoding utf8
$red = @($rows | Where-Object { $_.status -ne "ok" })
"НЕ ЗЕЛЁНЫХ: $($red.Count)" | Out-File $sum -Append -Encoding utf8
Get-Content $sum
