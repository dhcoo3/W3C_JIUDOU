@echo off
setlocal EnableExtensions DisableDelayedExpansion

set "ROOT=%~dp0"
set "XLIK=%ROOT%Build\tools\xlik.exe"

if /I "%~1"=="run" (
    if /I not "%~2"=="JiuDou" goto :usage
    shift
    shift
)
if not "%~2"=="" goto :usage

set "MODE=%~1"
if "%MODE%"=="" set "MODE=-t!"
set "LOCAL_GM="
if /I "%MODE%"=="gm" (
    set "LOCAL_GM=launch"
    set "MODE=-t!"
)
if /I "%MODE%"=="gm!" (
    set "LOCAL_GM=pack"
    set "MODE=-t!"
)

if not exist "%XLIK%" (
    echo [error] xlik.exe not found: "%XLIK%"
    exit /b 1
)

rem KKWE can silently fail when its launcher path contains non-ANSI characters.
set "KKWE_LINK=%ROOT%Build\vendor\KKWE"
if not exist "%KKWE_LINK%\bin\YDWEConfig.exe" (
    powershell.exe -NoProfile -Command ^
        "$ErrorActionPreference = 'Stop';" ^
        "$config = Get-Content -LiteralPath ($env:ROOT + 'Build\env.yaml') -Encoding UTF8 -Raw;" ^
        "if ($config -notmatch '(?m)^weConfig:\s*\x22?vendor/KKWE/bin/YDWEConfig\.exe\x22?\s*$') { exit 0 };" ^
        "if ($config -notmatch '(?m)^we:\s*(.+)$') { throw 'Missing we path in Build/env.yaml' };" ^
        "$target = $Matches[1].Trim().Trim([char]34);" ^
        "if (-not (Test-Path -LiteralPath (Join-Path $target 'bin\YDWEConfig.exe'))) { throw 'Check the we path in Build/env.yaml' };" ^
        "New-Item -ItemType Junction -Path $env:KKWE_LINK -Target $target | Out-Null"
    if errorlevel 1 exit /b 1
)

echo [1/2] Generating Lua config...
call "%ROOT%generate_lua_config.bat"
if errorlevel 1 (
    echo [error] Lua config generation failed.
    exit /b 1
)

echo [2/2] Running xlik %MODE%...
pushd "%ROOT%Build"
"%XLIK%" run JiuDou "%MODE%"
set "EXIT_CODE=%ERRORLEVEL%"
popd
if not "%EXIT_CODE%"=="0" exit /b %EXIT_CODE%
if not defined LOCAL_GM exit /b 0
pushd "%ROOT%"
if not exist "outputs\JiuDou-GM" mkdir "outputs\JiuDou-GM"
if not exist ".codex_tmp\gm" mkdir ".codex_tmp\gm"
"Build\vendor\w3x2lni\bin\w3x2lni-lua.exe" tools/gm/build.lua
set "EXIT_CODE=%ERRORLEVEL%"
popd
if not "%EXIT_CODE%"=="0" exit /b %EXIT_CODE%
if not "%LOCAL_GM%"=="launch" exit /b 0
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File "%ROOT%tools\gm\launch.ps1"
exit /b %ERRORLEVEL%

:usage
echo Usage: %~nx0 [mode or gm or gm!]
echo        %~nx0 run JiuDou [mode]
exit /b 1
