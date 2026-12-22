@echo off
rem Build APK rilis lalu pasang ke HP Android 14. Log: blackbox_results\pasang_rilis_log.txt
cd /d "%~dp0.."
powershell -NoProfile -ExecutionPolicy Bypass -File tool\pasang_rilis_hp.ps1
timeout /t 30
