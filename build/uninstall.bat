@echo off
cd /d "%~dp0"
if not exist patch3_original.dat ( echo No backup found - nothing to undo. & pause & exit /b 1 )
del /q patch3.dat 2>nul
ren patch3_original.dat patch3.dat
if exist patch3_original.fat ( del /q patch3.fat 2>nul & ren patch3_original.fat patch3.fat )
echo Restored the original WD2 Extended files.
pause
