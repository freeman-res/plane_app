@echo off
setlocal
pushd "%~dp0" || exit /b 1
if not exist ".venv\Scripts\python.exe" (
    echo WorkNotes: missing .venv\Scripts\python.exe. See README.md.
    goto failed
)
".venv\Scripts\python.exe" -X utf8 -m scripts.launch
if not "%errorlevel%"=="0" goto failed
popd
exit /b 0

:failed
popd
pause
exit /b 1
