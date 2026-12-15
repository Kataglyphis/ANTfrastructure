@echo off
setlocal EnableExtensions EnableDelayedExpansion

set "MAX_RETRIES=4"
set "RETRY_DELAY_SECONDS=2"
set "ATTEMPT=1"
set "LOG_FILE=%TEMP%\cargo-retry-%RANDOM%%RANDOM%.log"
set "ERR_FILE=%LOG_FILE%.err"

:retry
cargo.exe %* >"%LOG_FILE%" 2>"%ERR_FILE%"
set "EXIT_CODE=%ERRORLEVEL%"
type "%LOG_FILE%"
rem stderr stays stderr: Corrosion reads rustc's native-static-libs note from it.
type "%ERR_FILE%" 1>&2

if "%EXIT_CODE%"=="0" goto done

findstr /C:"failed to remove temporary directory" /C:"(os error 32)" "%LOG_FILE%" "%ERR_FILE%" >nul
if errorlevel 1 goto done

if !ATTEMPT! GEQ %MAX_RETRIES% goto done

echo cargo-retry.cmd: detected transient Windows file lock during cargo build, retrying attempt !ATTEMPT! of %MAX_RETRIES% after %RETRY_DELAY_SECONDS%s.
rem ping instead of `timeout /t`: timeout errors out ("Input redirection is
rem not supported") when stdin is redirected, which is exactly how ninja
rem invokes this wrapper. ping -n N sleeps N-1 seconds without a console.
set /A PING_COUNT=RETRY_DELAY_SECONDS+1
ping -n %PING_COUNT% 127.0.0.1 >nul
set /A ATTEMPT+=1
goto retry

:done
del "%LOG_FILE%" "%ERR_FILE%" >nul 2>&1
exit /b %EXIT_CODE%
