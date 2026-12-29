@echo off
setlocal DisableDelayedExpansion
if not exist "%~dp0potato-code.exe" (
    echo Keep Potato Code.cmd and potato-code.exe in the same folder.
    pause
    exit /b 1
)
if exist "%LOCALAPPDATA%\Microsoft\WindowsApps\wt.exe" (
    "%LOCALAPPDATA%\Microsoft\WindowsApps\wt.exe" -w new new-tab --title "Potato Code" --suppressApplicationTitle -d "%~dp0." "%~dp0potato-code.exe" --provider ollama
    if not errorlevel 1 exit /b 0
)
pushd "%~dp0." || exit /b 1
"%~dp0potato-code.exe" --provider ollama
if errorlevel 1 pause
popd
