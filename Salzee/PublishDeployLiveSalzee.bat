@echo off
setlocal EnableExtensions
REM ============================================================
REM Publish Salzee -> live_salzee_yyyyMMdd_HHmmss
REM Zip, copy to \\46.224.116.233\C$\Live, set IIS site Salzee path
REM ============================================================

cd /d "%~dp0"

echo.
echo ========================================
echo  Salzee Live Publish + Deploy
echo ========================================
echo.

powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0PublishDeployLiveSalzee.ps1"
set ERR=%ERRORLEVEL%

echo.
if %ERR% NEQ 0 (
  echo Deploy FAILED with exit code %ERR%.
  pause
  exit /b %ERR%
)

echo Deploy finished successfully.
pause
endlocal
