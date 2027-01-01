@echo off
title Spendly Historical Expense Portal (Windows)
cd /d "%~dp0"
echo Starting Spendly Historical Expense Portal...
python "%~dp0server.py"
if errorlevel 1 (
    echo.
    echo Portal exited with an error. Make sure Python 3 is installed.
    pause
)
