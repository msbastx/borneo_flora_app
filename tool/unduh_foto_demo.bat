@echo off
cd /d "%~dp0.."
powershell -NoProfile -ExecutionPolicy Bypass -File tool\unduh_foto_demo.ps1
timeout /t 5
