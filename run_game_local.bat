@echo off
setlocal
set "OLLAMA_HOST=127.0.0.1:11434"
set "AI_WORLD_API_URL=http://127.0.0.1:11434/api/chat"
set "AI_WORLD_API_KEY="
if not defined AI_WORLD_MODEL set "AI_WORLD_MODEL=qwen3.5:9b-q4_K_M"

ollama show "%AI_WORLD_MODEL%" >nul 2>&1
if errorlevel 1 (
    echo Start Ollama and run: ollama pull %AI_WORLD_MODEL%
    pause
    exit /b 1
)

call "%~dp0run_game.bat"
exit /b %errorlevel%
