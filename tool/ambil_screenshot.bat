@echo off
rem Ambil screenshot dokumentasi aplikasi di HP. Hasil: screenshots_aplikasi\
cd /d "%~dp0.."
powershell -NoProfile -ExecutionPolicy Bypass -File tool\ambil_screenshot.ps1
echo Selesai. Hasil ada di folder screenshots_aplikasi
timeout /t 30
