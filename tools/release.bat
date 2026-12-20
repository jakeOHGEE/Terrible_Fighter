@echo off
rem Double-click to make a new release: raises the version, builds and seals the update in
rem build\release\. Then upload the files to a new GitHub release.
rem   tools\release.bat            - uses the Godot path below
rem   tools\release.bat "C:\...\Godot_console.exe"   - uses that Godot instead
rem   tools\release.bat "" same    - rebuild without raising the version
setlocal
set GODOT=%~1
if "%GODOT%"=="" set GODOT=C:\Users\xxsna\Downloads\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64_console.exe
if not exist "%GODOT%" (
  echo Can't find Godot at: %GODOT%
  echo Edit the GODOT line in tools\release.bat, or pass the path: tools\release.bat "C:\path\to\Godot_console.exe"
  goto :fail
)
set ROOT=%~dp0..
set OUT=%ROOT%\build\release
if /i not "%~2"=="same" (
  "%GODOT%" --headless --path "%ROOT%" -s res://tools/bump_version.gd || goto :fail
)
if exist "%OUT%" rmdir /s /q "%OUT%"
mkdir "%OUT%"
"%GODOT%" --headless --path "%ROOT%" --export-pack "Windows Desktop" "%OUT%\game.pck" || goto :fail
rem The full exe is only for new players (updates only need game.pck). It needs Godot's export
rem templates; without them, skip it instead of failing the release.
"%GODOT%" --headless --path "%ROOT%" --export-release "Windows Desktop" "%OUT%\StandUpFighter.exe"
if errorlevel 1 (
  echo.
  echo NOTE: skipped StandUpFighter.exe - Godot's export templates aren't installed.
  echo       That's fine: updates only need game.pck, latest.json and latest.sig.
  echo       To build the exe too: Godot editor - Editor - Manage Export Templates - Download and Install.
  echo.
  if exist "%OUT%\StandUpFighter.exe" del "%OUT%\StandUpFighter.exe"
)
"%GODOT%" --headless --path "%ROOT%" -s res://tools/make_release.gd -- "%OUT%" || goto :fail
echo.
echo ============================================================
echo  Done. Next:
echo   1. GitHub Desktop: commit "updater/BuildInfo.gd" and push.
echo   2. GitHub: new release, tag = the version above, upload
echo      every file in build\release\ :
dir /b "%OUT%"
echo ============================================================
explorer "%OUT%"
pause
exit /b 0
:fail
echo.
echo Release FAILED - nothing was uploaded, players' games are unchanged.
pause
exit /b 1
