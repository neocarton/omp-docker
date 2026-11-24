@echo off
setlocal

if not defined OMP_BASE_DIR set "OMP_BASE_DIR=%~dp0"
for %%P in ("%OMP_BASE_DIR%") do set "OMP_BASE_DIR=%%~fP"
if not defined DATA_DIR set "DATA_DIR=%OMP_BASE_DIR%/data"
set "WORKSPACE_DIR=%CD%"

call %OMP_BASE_DIR%/env.bat

if "%1"=="chat" goto chat

:omp
for %%I in ("%WORKSPACE_DIR%") do set "BASENAME=%%~nxI"
set "ARGS=%*"
if "%ARGS%"=="" set "ARGS=launch"
docker run %DOCKER_ARGS% ^
  -v "%DATA_DIR%:/root" ^
  -v "%WORKSPACE_DIR%:/workspace/%BASENAME%" ^
  -w "/workspace/%BASENAME%" ^
  --rm -it omp %ARGS%
goto done

:chat
echo [tg-bot] starting omp-chat
echo [tg-bot]   project   : %WORKSPACE_DIR%
echo [tg-bot]   agent home: %DATA_DIR%
docker run %DOCKER_ARGS% ^
  -v "%DATA_DIR%:/root" ^
  -v "%WORKSPACE_DIR%:/workspace" ^
  -v omp-chat:/workspace/.openacp ^
  -w /workspace ^
  --rm ^
  omp-chat

:done
endlocal
