@echo off
rem Tes sisa Bab 4: TM-04, TM-06, TM-07, TS-04, TS-05, TS-06 (lihat integration_test\sisa_test.dart).
rem Log: blackbox_results\tes_sisa_log.txt
setlocal
cd /d "%~dp0.."
if not exist blackbox_results mkdir blackbox_results
set LOG=blackbox_results\tes_sisa_log.txt
set PKG=com.kalimantanbio.mobile
set APK=build\app\outputs\flutter-apk\app-debug.apk
set DRIVE=call flutter drive --driver=test_driver/sisa_driver.dart --target=integration_test/sisa_test.dart --use-application-binary %APK% --keep-app-running
echo === MULAI %DATE% %TIME% === > %LOG%
for /f "tokens=4,*" %%a in ('call flutter doctor -v ^| findstr /C:"Android SDK at"') do set "SDK=%%b"
set "ADB=%SDK%\platform-tools\adb.exe"
rem Pakai HP yang sedang tersambung (harus tepat satu).
set DEV=
for /f "skip=1 tokens=1,2" %%a in ('"%ADB%" devices') do if "%%b"=="device" set DEV=%%a
if "%DEV%"=="" (echo GAGAL: HP tidak terdeteksi >> %LOG% & echo HP tidak terdeteksi. & goto selesai)
echo HP=%DEV% >> %LOG%
"%ADB%" -s %DEV% shell getprop ro.product.model >> %LOG% 2>&1
"%ADB%" -s %DEV% shell getprop ro.build.version.release >> %LOG% 2>&1

echo [1/8] Menghentikan Gradle daemon dan cek memori...
pushd android
call gradlew.bat --stop >> ..\%LOG% 2>&1
popd
for /f %%m in ('powershell -NoProfile -Command "[int]((Get-CimInstance Win32_OperatingSystem).FreeVirtualMemory/1024)"') do set FREEMB=%%m
echo Sisa memori virtual MB: %FREEMB% >> %LOG%
if %FREEMB% LSS 4000 (echo GAGAL: memori kurang dari 4000 MB >> %LOG% & echo MEMORI KURANG, tutup aplikasi lain lalu ulangi. & goto selesai)

echo [2/8] Build APK uji...
echo --- build >> %LOG%
if exist %APK% del %APK%
call flutter build apk --debug -t integration_test/sisa_test.dart >> %LOG% 2>&1
if not exist %APK% (echo GAGAL BUILD >> %LOG% & goto selesai)

echo [3/8] Pasang APK dan salin foto uji...
echo --- install >> %LOG%
"%ADB%" -s %DEV% uninstall %PKG% >> %LOG% 2>&1
"%ADB%" -s %DEV% install %APK% >> %LOG% 2>&1
"%ADB%" -s %DEV% push blackbox_results\fixtures\flora.jpg /data/local/tmp/bbt_flora.jpg >> %LOG% 2>&1
"%ADB%" -s %DEV% push blackbox_results\fixtures\endemik.jpg /data/local/tmp/bbt_endemik.jpg >> %LOG% 2>&1
"%ADB%" -s %DEV% shell chmod 644 /data/local/tmp/bbt_flora.jpg /data/local/tmp/bbt_endemik.jpg >> %LOG% 2>&1
"%ADB%" -s %DEV% shell run-as %PKG% mkdir -p app_flutter/blackbox >> %LOG% 2>&1
"%ADB%" -s %DEV% shell "run-as %PKG% sh -c 'cat > app_flutter/blackbox/flora.jpg' < /data/local/tmp/bbt_flora.jpg" >> %LOG% 2>&1
"%ADB%" -s %DEV% shell "run-as %PKG% sh -c 'cat > app_flutter/blackbox/endemik.jpg' < /data/local/tmp/bbt_endemik.jpg" >> %LOG% 2>&1
"%ADB%" -s %DEV% shell run-as %PKG% ls -ln app_flutter/blackbox >> %LOG% 2>&1

echo [4/8] Fase A: mode pesawat aktif...
echo --- FASE A (mode pesawat) >> %LOG%
"%ADB%" -s %DEV% shell "run-as %PKG% sh -c 'echo A > app_flutter/bbt_phase.txt'" >> %LOG% 2>&1
"%ADB%" -s %DEV% shell cmd connectivity airplane-mode enable >> %LOG% 2>&1
timeout /t 8 /nobreak > nul
%DRIVE% -d %DEV% >> %LOG% 2>&1
echo EXIT fase A=%ERRORLEVEL% >> %LOG%
"%ADB%" -s %DEV% shell cmd connectivity airplane-mode disable >> %LOG% 2>&1

echo [5/8] Menunggu jaringan HP pulih...
timeout /t 25 /nobreak > nul
"%ADB%" -s %DEV% get-state >> %LOG% 2>&1 || (echo GAGAL: HP terputus setelah mode pesawat. Sambungkan lagi lalu jalankan run_tes_sisa_lanjut.bat >> %LOG% & echo HP terputus. Sambungkan lagi lalu jalankan run_tes_sisa_lanjut.bat & goto selesai)

echo [6/8] Fase B: jaringan normal...
echo --- FASE B (jaringan normal) >> %LOG%
"%ADB%" -s %DEV% shell "run-as %PKG% sh -c 'echo B > app_flutter/bbt_phase.txt'" >> %LOG% 2>&1
%DRIVE% -d %DEV% >> %LOG% 2>&1
echo EXIT fase B=%ERRORLEVEL% >> %LOG%

echo [7/8] Fase C: server lambat buatan...
echo --- FASE C (server lambat) >> %LOG%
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
