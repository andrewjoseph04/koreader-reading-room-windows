@echo off
cd /d "%~dp0"
if exist ".venv\Scripts\python.exe" (
  ".venv\Scripts\python.exe" app.py
) else (
  py -3 app.py
)
if errorlevel 1 (
  echo.
  echo Could not start. Create the project's .venv or install Python 3 and enable py.exe.
  pause
)
