@echo off
cd /d "%~dp0"
title Installazione PDF Scalfaro
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0installa-pdf.ps1" -Attesa
