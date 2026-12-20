@echo off
rem Builds and seals a release in build\release\. Usage:
rem   tools\release.bat "C:\path\to\Godot_v4.8-stable_win64.exe"
rem Then upload everything in build\release\ to a new GitHub release (see AGENT_NOTES / README).
setlocal
set GODOT=%~1
if "%GODOT%"=="" (
  echo Give the path to your Godot editor exe, e.g. tools\release.bat "C:\Godot\Godot_v4.8-stable_win64.exe"
  exit /b 1
)
set ROOT=%~dp0..
set OUT=%ROOT%\build\release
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
echo Done. Upload these files to a new GitHub release:
dir /b "%OUT%"
exit /b 0
:fail
echo Release FAILED - nothing was uploaded, your game is unchanged.
exit /b 1
