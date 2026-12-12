@echo off
title Zeal Benchmark
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0benchmark.ps1" %*
echo.
pause
