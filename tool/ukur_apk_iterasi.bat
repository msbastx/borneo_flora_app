@echo off
rem Builds iteration 1 and iteration 2 release APKs (universal and per ABI) and records their sizes.
rem Run this AFTER creating the iteration 1 worktree yourself (see the git command in the chat).
cd /d "%~dp0.."
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0ukur_apk_iterasi.ps1" %*
echo.
type blackbox_results\ukuran_apk.txt
pause
