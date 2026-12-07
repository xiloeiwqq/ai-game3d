@echo off
setlocal
set "ROOT=%~dp0"
set "GAME=%ROOT%build\windows\AIWorldGenerator-v13.exe"
if not exist "%GAME%" set "GAME=%ROOT%build\windows\AIWorldGenerator-v12.exe"
if not exist "%GAME%" set "GAME=%ROOT%build\windows\AIWorldGenerator-v11.exe"
if not exist "%GAME%" set "GAME=%ROOT%build\windows\AIWorldGenerator-v10.exe"
if not exist "%GAME%" set "GAME=%ROOT%build\windows\AIWorldGenerator-v9.exe"
if not exist "%GAME%" set "GAME=%ROOT%build\windows\AIWorldGenerator-v8.exe"
if not exist "%GAME%" set "GAME=%ROOT%build\windows\AIWorldGenerator-v7.exe"
if exist "%GAME%" (
  start "AI World Generator" "%GAME%"
  exit /b 0
)
where godot4 >nul 2>nul && (godot4 --path "%ROOT%" & exit /b %errorlevel%)
where godot >nul 2>nul && (godot --path "%ROOT%" & exit /b %errorlevel%)
if defined GODOT_PATH if exist "%GODOT_PATH%" (
  start "AI World Generator" "%GODOT_PATH%" --path "%ROOT%."
  exit /b 0
)
if exist "%LOCALAPPDATA%\Programs\Godot\Godot_v4.7.2-stable_win64.exe" (
  start "AI World Generator" "%LOCALAPPDATA%\Programs\Godot\Godot_v4.7.2-stable_win64.exe" --path "%ROOT%."
  exit /b 0
)
echo AIWorldGenerator or Godot 4 was not found.
echo Run tools\build_windows.ps1 first, or install Godot 4.7.2.
pause
exit /b 1
