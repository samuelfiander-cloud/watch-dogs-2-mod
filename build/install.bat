@echo off
cd /d "%~dp0"
echo WD2 Extended add-ons installer
echo.
if not exist addon.bin goto missing
if not exist addon.fat goto missing
if exist patch3_original.dat goto havebackup
if not exist patch3.dat (
  echo patch3.dat not found. Put these files in the folder where WD2 Extended's patch3.dat is.
  pause & exit /b 1
)
echo First install: backing up the original WD2 Extended files...
ren patch3.dat patch3_original.dat
if exist patch3.fat ren patch3.fat patch3_original.fat
:havebackup
for %%F in (patch3_original.dat) do set SIZE=%%~zF
if not "%SIZE%"=="1155370287" (
  echo patch3_original.dat is %SIZE% bytes, expected 1155370287.
  echo It is not the original WD2 Extended patch3.dat - reinstall WD2 Extended first.
  pause & exit /b 1
)
echo Installing (this takes a few seconds)...
copy /y addon.fat patch3.fat >nul
copy /b /y patch3_original.dat + addon.bin patch3.dat >nul
if errorlevel 1 ( echo Copy failed - is the game running? & pause & exit /b 1 )
echo.
echo Done! Start the game.
pause
exit /b 0
:missing
echo addon.bin or addon.fat is missing. Unzip everything into the folder
echo where WD2 Extended's patch3.dat is, then run install.bat again.
pause
exit /b 1
