@echo off
setlocal
rem build.bat — build both Docker images for omp-docker.
rem   1) omp          — the Pi runtime (from oh-my-pi/Dockerfile). Expensive
rem                      first build: it compiles pi-natives (Rust).
rem   2) omp-chat  — Pi + OpenACP Telegram bridge (from src/Dockerfile).
rem                      Cheap: it only inherits omp and adds Node + OpenACP.

set "ROOT=%~dp0"
set "PI_BASE=omp"
set "OPENACP_IMAGE=omp-chat"

cd /d "%ROOT%"

echo [build] 1/2 Pi base image: %PI_BASE%  (from oh-my-pi\)
cd /d "%ROOT%oh-my-pi"
docker build -t %PI_BASE% .
if errorlevel 1 goto :err
cd /d "%ROOT%"

echo [build] 2/2 OpenACP Telegram image: %OPENACP_IMAGE%  (from src\)
docker build --build-arg PI_BASE=%PI_BASE% -t %OPENACP_IMAGE% -f src/Dockerfile src
if errorlevel 1 goto :err

echo.
echo [build] Done.
echo [build]   Interactive Pi:  bin\omp.bat   (run from a project dir)
echo [build]   Telegram bridge: bin\omp-chat.bat (OPENACP_TELEGRAM_* go in bin\env.bat)
exit /b 0

:err
echo.
echo [build] FAILED.
exit /b 1
