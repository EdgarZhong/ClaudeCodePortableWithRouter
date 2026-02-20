@echo off
rem Start CCR in background (hidden) if not running
powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath 'ccr' -ArgumentList 'start' -WindowStyle Hidden"
rem Run Claude Code
call claude %*
