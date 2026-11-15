@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\Restart-ReadingRoomDashboard.ps1"
if errorlevel 1 (
  echo.
  echo Could not restart the Reading Room dashboard.
  pause
)
