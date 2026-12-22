@echo off
rem Jalankan semua unit test dan widget test Flutter (folder test\).
rem Hasil: blackbox_results\unit_test_hasil.txt
cd /d "%~dp0.."
set OUT=blackbox_results\unit_test_hasil.txt
echo === %DATE% %TIME% === > %OUT%
call flutter test --reporter expanded >> %OUT% 2>&1
echo EXIT=%ERRORLEVEL% >> %OUT%
type %OUT%
echo.
echo Hasil tersimpan di %OUT%
timeout /t 60
