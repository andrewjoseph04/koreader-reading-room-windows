@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Sync-KOReaderStats.ps1"
set "RESULT=%ERRORLEVEL%"
if not "%RESULT%"=="0" (
  echo KOReader sync failed. See the project's logs\koreader-sync.log
  pause
)
exit /b %RESULT%
