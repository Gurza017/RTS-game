@echo off
rem Ten Thousand Spearmen: launch with the lobby page (network buttons Create / Connect).
rem Put this file next to the game .exe (and its data_* folder) and run it on BOTH PCs.
rem Network knobs net_fx/net_cmds/net_sites/net_garrison/net_tower_fx/net_end/net_live are ON by default.
cd /d "%~dp0"
for %%F in (*.exe) do (
  start "" "%%F" -- knob=lobby_slots:1 %*
  goto :eof
)
echo No .exe found next to this file.
pause
