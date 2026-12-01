@echo off
cd /d "%~dp0"
where node >nul 2>&1
if errorlevel 1 (
  echo Node.js is needed for the Windows preview. See README.md.
  echo Online preview: https://salmanflash.github.io/CareerOS/
  pause
  exit /b 1
)
for %%F in (index.html flutter_bootstrap.js main.dart.js offline.js) do (
  if not exist "build\web\%%F" (
    echo Build the Windows preview using the instructions in README.md.
    echo Online preview: https://salmanflash.github.io/CareerOS/
    pause
    exit /b 1
  )
)
node tool\serve.mjs --open
if errorlevel 1 (
  pause
  exit /b 1
)
