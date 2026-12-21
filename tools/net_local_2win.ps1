# Сеть, этап 1 (ТЗ 05.12.2026): хост и клиент в ДВУХ ОКНАХ на одном ПК (127.0.0.1).
# Хост стартует сразу в партию с лобби из командной строки, клиент подключается
# и поднимает мир из слепка хоста (10-25 с). Окна — обычные (не headless).
#
#   powershell -ExecutionPolicy Bypass -File tools/net_local_2win.ps1 [-Lobby P1,A2,P1,E] [-Port 24570]
#
# Лобби: вид слота P (Игрок) / A (Компьютер) / E (пусто) + команда 1–4.
# Первый P — хост, второй P — клиент. По умолчанию кооп: два Игрока в К1 против
# Компьютера К2 и орды. «Каждый сам за себя»: P1,A2,P3,A4. 2×2: P1,A1,P2,A2.
# Клавиши в партии: G — пинг под курсором; Shift+G — 100 золота союзнику;
# Ctrl+G — 100 дерева союзнику.
# Этап 2: найм, кузница, точка сбора и закладка построек в окне клиента исполняет
# хост (ручки net_cmds/net_sites/net_fx в perf_config). Окна берут размер из
# настроек игры — `--resolution` ниже их не переопределяет.
param(
    [string]$Lobby = "P1,A2,P1,E",
    [int]$Port = 24570,
    [string]$Godot = "E:\Downloads\Godot_v4.7.1-stable_mono_win64\Godot_v4.7.1-stable_mono_win64\Godot_v4.7.1-stable_mono_win64.exe"
)
$root = Split-Path -Parent $PSScriptRoot
$common = @("knob=net_play:1", "knob=lobby_slots:1", "knob=lobby_alliances:1", "nowait=1", "net_port=$Port")
$hostArgs = @("--path", "`"$root`"", "--windowed", "--resolution", "1280x720", "--position", "40,40",
    "res://scenes/Main.tscn", "--") + $common + @("net=host", "lobby=$Lobby")
$clientArgs = @("--path", "`"$root`"", "--windowed", "--resolution", "1280x720", "--position", "700,120",
    "--") + $common + @("net=join:127.0.0.1")
Start-Process -FilePath $Godot -ArgumentList $hostArgs
Start-Sleep -Seconds 4
Start-Process -FilePath $Godot -ArgumentList $clientArgs
Write-Host "Хост и клиент запущены (порт $Port, лобби $Lobby)"
