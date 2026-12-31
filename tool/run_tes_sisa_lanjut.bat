@echo off
rem Lanjutan tes sisa (fase B dan C saja, hasil fase A sudah tersimpan di aplikasi).
rem Tes sisa Bab 4: TM-04, TM-06, TM-07, TS-04, TS-05, TS-06 (lihat integration_test\sisa_test.dart).
rem Log: blackbox_results\tes_sisa_lanjut_log.txt
setlocal
cd /d "%~dp0.."
if not exist blackbox_results mkdir blackbox_results
set LOG=blackbox_results\tes_sisa_lanjut_log.txt
set PKG=com.kalimantanbio.mobile
set APK=build\app\outputs\flutter-apk\app-debug.apk
set DRIVE=call flutter drive --driver=test_driver/sisa_driver.dart --target=integration_test/sisa_test.dart --use-application-binary %APK% --keep-app-running
echo === MULAI %DATE% %TIME% === > %LOG%
for /f "tokens=4,*" %%a in ('call flutter doctor -v ^| findstr /C:"Android SDK at"') do set "SDK=%%b"
set "ADB=%SDK%\platform-tools\adb.exe"
rem Pakai HP yang sedang tersambung (harus tepat satu).
set DEV=
set N=0
:cari_hp
for /f "skip=1 tokens=1,2" %%a in ('"%ADB%" devices') do if "%%b"=="device" set DEV=%%a
if not "%DEV%"=="" goto hp_ada
set /a N+=1
if %N% GEQ 36 (echo GAGAL: HP tidak terdeteksi selama 3 menit >> %LOG% & echo HP tidak terdeteksi. & goto selesai)
timeout /t 5 /nobreak > nul
goto cari_hp
:hp_ada
echo HP=%DEV% >> %LOG%
"%ADB%" -s %DEV% shell getprop ro.product.model >> %LOG% 2>&1
"%ADB%" -s %DEV% shell getprop ro.build.version.release >> %LOG% 2>&1

echo [0] Memastikan mode pesawat mati dan aplikasi uji masih terpasang...
"%ADB%" -s %DEV% shell cmd connectivity airplane-mode disable >> %LOG% 2>&1
"%ADB%" -s %DEV% shell pm list packages %PKG% >> %LOG% 2>&1
"%ADB%" -s %DEV% shell run-as %PKG% cat app_flutter/bbt_sisa_state.json >> %LOG% 2>&1
echo. >> %LOG%
if not exist %APK% (echo GAGAL: APK uji tidak ada >> %LOG% & goto selesai)
timeout /t 15 /nobreak > nul
echo [6/8] Fase B: jaringan normal...
echo --- FASE B (jaringan normal) >> %LOG%
call :tunggu_hp || goto selesai
"%ADB%" -s %DEV% shell "run-as %PKG% sh -c 'echo B > app_flutter/bbt_phase.txt'" >> %LOG% 2>&1
%DRIVE% -d %DEV% >> %LOG% 2>&1
echo EXIT fase B=%ERRORLEVEL% >> %LOG%

echo [7/8] Fase C: server lambat buatan...
echo --- FASE C (server lambat) >> %LOG%
call :tunggu_hp || goto selesai
start "server_lambat" /min python tool\server_lambat.py 600
timeout /t 3 /nobreak > nul
"%ADB%" -s %DEV% reverse tcp:8765 tcp:8765 >> %LOG% 2>&1
"%ADB%" -s %DEV% shell "run-as %PKG% sh -c 'echo C > app_flutter/bbt_phase.txt'" >> %LOG% 2>&1
%DRIVE% -d %DEV% >> %LOG% 2>&1
echo EXIT fase C=%ERRORLEVEL% >> %LOG%
"%ADB%" -s %DEV% reverse --remove tcp:8765 >> %LOG% 2>&1

echo [8/8] Selesai, membersihkan...
"%ADB%" -s %DEV% shell cmd connectivity airplane-mode disable >> %LOG% 2>&1
:selesai
echo === SELESAI %DATE% %TIME% === >> %LOG%
echo Selesai. Log ada di %LOG%
timeout /t 30
exit /b 0

:tunggu_hp
rem Menunggu HP tersambung lagi (koneksi USB bisa putus sesaat), paling lama 3 menit.
set W=0
:tunggu_loop
"%ADB%" -s %DEV% get-state > nul 2>&1 && exit /b 0
set /a W+=1
echo Menunggu HP tersambung lagi (%W%) >> %LOG%
if %W% GEQ 36 (echo GAGAL: HP tidak kembali selama 3 menit >> %LOG% & exit /b 1)
timeout /t 5 /nobreak > nul
goto tunggu_loop
