@echo off
setlocal
set "AI_WORLD_API_URL=http://127.0.0.1:11434/api/chat"
set "AI_WORLD_API_KEY="
call "%~dp0run_game.bat"
exit /b %errorlevel%
