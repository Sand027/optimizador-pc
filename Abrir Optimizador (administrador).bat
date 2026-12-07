@echo off
powershell.exe -NoProfile -Command "Start-Process '%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe' -Verb RunAs -ArgumentList '-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File \"%~dp0OptimizadorPC.ps1\"'"
