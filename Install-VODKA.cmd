@echo off
title VODKA Easy Installer
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1" %*
pause
