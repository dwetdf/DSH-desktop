@echo off
rem DeepSeek Harness Desktop (Tauri) — NSIS 安装包构建
call "C:\Program Files\Microsoft Visual Studio\18\Community\VC\Auxiliary\Build\vcvars64.bat" >nul 2>&1
set "PATH=%USERPROFILE%\.cargo\bin;%PATH%"
cd /d "%~dp0"
call npx tauri build --bundles nsis
echo EXIT=%ERRORLEVEL%
