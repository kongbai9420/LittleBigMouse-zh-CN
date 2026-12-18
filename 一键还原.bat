@echo off
chcp 65001 >nul
title LittleBigMouse 5.6.0 一键还原英文版

net session >nul 2>&1
if %errorlevel% neq 0 (
    echo 正在请求管理员权限以还原 Program Files\LittleBigMouse ...
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)

echo ==================================================
echo       LittleBigMouse 5.6.0 一键还原英文版
echo ==================================================
echo.

where pwsh >nul 2>&1
if %errorlevel% equ 0 (
    pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\patch.ps1" -Mode Restore
) else (
    powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\patch.ps1" -Mode Restore
)

echo.
pause
