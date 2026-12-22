@echo off
cd /d "%~dp0.."
powershell -NoProfile -ExecutionPolicy Bypass -File tool\ambil_katalog_portal.ps1
timeout /t 10
