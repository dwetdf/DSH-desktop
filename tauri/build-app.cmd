@echo off
rem DeepSeek Harness Desktop (Tauri) 构建脚本
rem 用 VS 2026 的 MSVC 环境 + 用户级 cargo 构建
call "C:\Program Files\Microsoft Visual Studio\18\Community\VC\Auxiliary\Build\vcvars64.bat" >nul 2>&1
set "PATH=%USERPROFILE%\.cargo\bin;%PATH%"
cd /d "%~dp0"
call npx tauri build --no-bundle
echo EXIT=%ERRORLEVEL%
