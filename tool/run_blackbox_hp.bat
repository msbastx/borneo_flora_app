@echo off
rem Tes blackbox aplikasi di HP (APP-01 s.d. APP-21), lalu rekap.
rem Foto uji disalin lewat run-as agar folder dan berkasnya milik aplikasi.
rem Log: blackbox_results\run_hp_minimum_log.txt
setlocal
cd /d "%~dp0.."
set LOG=blackbox_results\run_hp_minimum_log.txt
set PKG=com.kalimantanbio.mobile
set DATA=/sdcard/Android/data/%PKG%/files/blackbox
set APK=build\app\outputs\flutter-apk\app-debug.apk
echo === MULAI %DATE% %TIME% === > %LOG%
for /f "tokens=4,*" %%a in ('call flutter doctor -v ^| findstr /C:"Android SDK at"') do set "SDK=%%b"
set "ADB=%SDK%\platform-tools\adb.exe"
echo --- cek HP >> %LOG%
rem Pakai HP yang sedang tersambung (harus tepat satu), tunggu paling lama 3 menit.
set DEV=
set N=0
:cari_hp
for /f "skip=1 tokens=1,2" %%a in ('"%ADB%" devices') do if "%%b"=="device" set DEV=%%a
if not "%DEV%"=="" goto hp_ada
set /a N+=1
if %N% GEQ 36 (echo GAGAL: HP tidak terdeteksi >> %LOG% & echo HP tidak terdeteksi. & goto selesai)
timeout /t 5 /nobreak > nul
goto cari_hp
:hp_ada
echo HP=%DEV% >> %LOG%
"%ADB%" -s %DEV% shell getprop ro.product.model >> %LOG% 2>&1
"%ADB%" -s %DEV% shell getprop ro.build.version.release >> %LOG% 2>&1
"%ADB%" -s %DEV% shell getprop ro.build.version.sdk >> %LOG% 2>&1
echo [0/5] Menghentikan Gradle daemon dan cek memori...
pushd android
call gradlew.bat --stop >> ..\%LOG% 2>&1
popd
for /f %%m in ('powershell -NoProfile -Command "[int]((Get-CimInstance Win32_OperatingSystem).FreeVirtualMemory/1024)"') do set FREEMB=%%m
echo Sisa memori virtual MB: %FREEMB% >> %LOG%
if %FREEMB% LSS 4000 (echo GAGAL: memori kurang dari 4000 MB. Tutup aplikasi lain lalu ulangi. >> %LOG% & echo MEMORI KURANG, tutup aplikasi lain lalu jalankan ulang. & goto selesai)
echo [1/5] Build APK uji (integration test)...
echo --- build >> %LOG%
if exist %APK% del %APK%
call flutter build apk --debug -t integration_test/blackbox_test.dart >> %LOG% 2>&1
if not exist %APK% (echo GAGAL BUILD >> %LOG% & goto selesai)
echo [2/5] Pasang APK dan izin kamera...
echo --- install >> %LOG%
"%ADB%" -s %DEV% uninstall %PKG% >> %LOG% 2>&1
"%ADB%" -s %DEV% install %APK% >> %LOG% 2>&1
"%ADB%" -s %DEV% shell pm grant %PKG% android.permission.CAMERA >> %LOG% 2>&1
echo [3/5] Salin foto uji...
echo --- foto >> %LOG%
"%ADB%" -s %DEV% push blackbox_results\fixtures\flora.jpg /data/local/tmp/bbt_flora.jpg >> %LOG% 2>&1
"%ADB%" -s %DEV% push blackbox_results\fixtures\endemik.jpg /data/local/tmp/bbt_endemik.jpg >> %LOG% 2>&1
"%ADB%" -s %DEV% shell chmod 644 /data/local/tmp/bbt_flora.jpg /data/local/tmp/bbt_endemik.jpg >> %LOG% 2>&1
"%ADB%" -s %DEV% shell run-as %PKG% mkdir -p app_flutter/blackbox >> %LOG% 2>&1
"%ADB%" -s %DEV% shell "run-as %PKG% sh -c 'cat > app_flutter/blackbox/flora.jpg' < /data/local/tmp/bbt_flora.jpg" >> %LOG% 2>&1
"%ADB%" -s %DEV% shell "run-as %PKG% sh -c 'cat > app_flutter/blackbox/endemik.jpg' < /data/local/tmp/bbt_endemik.jpg" >> %LOG% 2>&1
"%ADB%" -s %DEV% shell run-as %PKG% ls -ln app_flutter/blackbox >> %LOG% 2>&1
echo [4/5] Menjalankan tes di HP (10-20 menit, jangan sentuh HP)...
echo --- flutter drive >> %LOG%
call flutter drive --driver=test_driver/integration_test.dart --target=integration_test/blackbox_test.dart --use-application-binary %APK% -d %DEV% >> %LOG% 2>&1
echo EXIT flutter drive=%ERRORLEVEL% >> %LOG%
echo [5/5] Membuat rekap...
python tool\blackbox_rekap.py >> %LOG% 2>&1
:selesai
echo === SELESAI %DATE% %TIME% === >> %LOG%
echo Selesai. Log ada di %LOG%
timeout /t 30
