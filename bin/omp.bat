@echo off
setlocal

if not defined OMP_BASE_DIR set "OMP_BASE_DIR=%~dp0"
for %%P in ("%OMP_BASE_DIR%") do set "OMP_BASE_DIR=%%~fP"
if not defined DATA_DIR set "DATA_DIR=%OMP_BASE_DIR%/data"

call %OMP_BASE_DIR%/env.bat

if "%1"=="chat" goto chat

:omp
set "WORKSPACE_DIR=%CD%"
for %%I in ("%WORKSPACE_DIR%") do set "BASENAME=%%~nxI"
set "PROJECT_DIR=%WORKSPACE_DIR%/%BASENAME%"
set "ARGS=%*"
if "%ARGS%"=="" set "ARGS=launch"
cd /d "%WORKSPACE_DIR%"
docker run %DOCKER_ARGS% ^
  -v "%DATA_DIR%:/root" ^
  -v "%PROJECT_DIR%:/workspace/%BASENAME%" ^
  -w "/projects/%BASENAME%" ^
  --rm -it omp %ARGS%
goto done

:chat
set "WORKSPACE_DIR=%CD%"
echo [tg-bot] starting %IMAGE%
echo [tg-bot]   project   : %WORKSPACE_DIR%
echo [tg-bot]   agent home: %DATA_DIR%
docker run %DOCKER_ARGS% ^
  -v "%WORKSPACE_DIR%:/workspace" ^
  -v omp-chat:/workspace/.openacp ^
  -v "%DATA_DIR%:/root" ^
  -w /workspace ^
  --rm ^
  omp-chat

:done
endlocal
