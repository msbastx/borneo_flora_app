@echo off
rem Build APK rilis lalu pasang ke HP utama Android 15 (API 35).
cd /d "%~dp0.."
powershell -NoProfile -ExecutionPolicy Bypass -File tool\pasang_rilis_hp.ps1 -Sdk 35
timeout /t 30
