@echo off
REM Start TillSync host with no visible console window.
cd /d "%~dp0"
if not exist "dist\index.js" (
  echo Build the host first: npm run build
  pause
  exit /b 1
)
powershell -NoProfile -WindowStyle Hidden -Command "Start-Process -FilePath 'node' -ArgumentList 'dist\index.js' -WorkingDirectory '%cd%' -WindowStyle Hidden"
