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
"%GODOT%" --headless --path "%ROOT%" --export-release "Windows Desktop" "%OUT%\StandUpFighter.exe" || goto :fail
"%GODOT%" --headless --path "%ROOT%" -s res://tools/make_release.gd -- "%OUT%" || goto :fail
echo.
echo Done. Upload these 4 files to a new GitHub release:
dir /b "%OUT%"
exit /b 0
:fail
echo Release FAILED - nothing was uploaded, your game is unchanged.
exit /b 1
