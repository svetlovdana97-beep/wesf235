@echo off
rem FortBattle project check: unit tests + Luau syntax + .rbxlx build
rem Requires luau.exe and rojo.exe in ..\_tools (or set FB_TOOLS)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0check.ps1" %*
if errorlevel 1 pause
