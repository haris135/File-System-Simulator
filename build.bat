@echo off
echo ================================================
echo Building %1.asm ...
echo ================================================

"C:\masm32\bin\ml.exe" /c /coff /Cp /I"C:\masm32\include" %1.asm
if errorlevel 1 goto error

"C:\masm32\bin\link.exe" /SUBSYSTEM:CONSOLE /LIBPATH:"C:\masm32\lib" %1.obj
if errorlevel 1 goto error

echo.
echo Build successful!
echo ================================================
%1.exe
pause
goto end

:error
echo.
echo *** BUILD ERROR ***
pause

:end