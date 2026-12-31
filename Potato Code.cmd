@echo off
setlocal DisableDelayedExpansion
if not exist "%~dp0potato-code.exe" (
    echo Missing potato-code.exe. Extract both launcher and executable from the release ZIP.
    echo https://github.com/arinborgamer/potato-code/releases/latest
    echo Building from source? See Build from source in README.md.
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
