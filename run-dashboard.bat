@echo off
cd /d "%~dp0"
py -3 app.py
if errorlevel 1 (
  echo.
  echo Could not start. Install Python 3 from python.org and enable the Python launcher.
  pause
)
