@echo off
rem Double-click to release an update. Checks everything first, then asks before it publishes.
rem   tools\publish_update.bat -Check    only checks and test-builds; changes and publishes nothing
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0publish_update.ps1" %*
set RC=%ERRORLEVEL%
if not "%TF_NO_PAUSE%"=="1" pause
exit /b %RC%
