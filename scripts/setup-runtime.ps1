# 一键准备共享运行时（各版本打包/开发前执行一次）
# 1) 安装 DSH 依赖到共享 dsh-runtime/node_modules
# 2) 复制本机 node.exe 到共享 runtime/node/
# 3) 为 Tauri 暂存资源（剔除 .map/.bin/锁文件，规避 NSIS 260 字符路径上限）
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$root = Split-Path -Parent $root

Write-Output '== 1/3 安装共享 DSH 依赖 =='
Push-Location (Join-Path $root 'dsh-runtime')
$env:npm_config_cache = Join-Path $root '.npm-cache'
npm install --no-audit --no-fund
if ($LASTEXITCODE -ne 0) { throw 'npm install 失败' }
Pop-Location

Write-Output '== 2/3 放置 Node 运行时 =='
$nodeSrc = (Get-Command node).Source
New-Item -ItemType Directory -Force -Path (Join-Path $root 'runtime\node') | Out-Null
Copy-Item $nodeSrc (Join-Path $root 'runtime\node\node.exe') -Force
& (Join-Path $root 'runtime\node\node.exe') -v

Write-Output '== 3/3 Tauri 资源暂存（剔除 .map 等）=='
Get-ChildItem (Join-Path $root 'dsh-runtime\node_modules') -Recurse -Filter '*.map' -File | Remove-Item -Force -ErrorAction SilentlyContinue
$stage = Join-Path $root 'tauri\src-tauri\resources'
if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
New-Item -ItemType Directory -Force -Path (Join-Path $stage 'dsh-runtime') | Out-Null
robocopy (Join-Path $root 'dsh-runtime\node_modules') (Join-Path $stage 'dsh-runtime\node_modules') /E /XD .bin /XF .package-lock.json /NFL /NDL /NJH /NJS /NP | Out-Null
robocopy (Join-Path $root 'runtime') (Join-Path $stage 'runtime') /E /NFL /NDL /NJH /NJS /NP | Out-Null

Write-Output '运行时准备完成。'
