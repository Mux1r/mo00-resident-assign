@echo off
pushd "%~dp0"
start "" /b powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "%~dp0Mo00WebServer.ps1" -Port 8787
ping -n 2 127.0.0.1 >nul
start "" "http://127.0.0.1:8787"
popd
