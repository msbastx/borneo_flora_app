@echo off
rem Measures TM-03 scores of the demo photos on the Android 15 phone for both iterations.
rem Needs the iteration 1 worktree at ..\borneo_flora_iter1 (do not remove it yet).
cd /d "%~dp0.."
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0uji_foto_demo.ps1" %*
echo.
type blackbox_results\tm03_foto_demo.txt
pause
