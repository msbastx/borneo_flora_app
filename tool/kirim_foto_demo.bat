@echo off
rem Salin foto demo ke semua HP yang tersambung (Pictures\KalimantanBio Demo).
cd /d "%~dp0.."
powershell -NoProfile -ExecutionPolicy Bypass -File tool\kirim_foto_demo.ps1
timeout /t 15
