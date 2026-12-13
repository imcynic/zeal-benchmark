@echo off
title Zeal Benchmark (quick)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0benchmark.ps1" -Quick %*
echo.
pause
