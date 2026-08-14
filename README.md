# DSH Desktop

把 DeepSeek Harness 的 Web 界面封装成 Windows 桌面应用——**Electron 与 Tauri 双版本**，共享同一套内嵌运行时（`@deepseek-ai/dsh` 依赖树 + Node 运行时），行为完全一致：

- 启动时探测 `127.0.0.1:3080`：已有 DSH 服务 → 复用；否则内嵌启动 `dsh web` 并加载界面
- 数据沿用 `~/.dsh`，与命令行版共享会话、预设、凭据
- 单实例、退出时清理自启的服务进程

## 下载（4 个产物）

二进制安装包体积超过 GitHub 仓库限制，全部发布在 **Releases** 页面：

https://github.com/dwetdf/DSH-desktop/releases

| 文件 | 大小 | 说明 |
| --- | --- | --- |
| `...-Setup-electron.exe` | ~150MB | Electron 版一键安装包 |
| `...-portable-electron.zip` | ~208MB | Electron 版免安装（解压双击） |
| `...-Setup-tauri.exe` | **~52MB** | **推荐**：Tauri 版一键安装包 |
| `...-portable-tauri.zip` | **~106MB** | **推荐**：Tauri 版免安装（解压双击） |

## 版本对比

| | Electron（`electron/`） | Tauri（`tauri/`） |
| --- | --- | --- |
| 外壳 | 自带 Chromium（~300MB） | 系统 WebView2（**8MB**） |
| 内存占用 | 高 | 低 |
| 启动（复用服务） | ~1.1s | ~0.9s |
| 内嵌自启服务 | ~5s | ~3.9s |

两者功能与数据完全互通，Tauri 版为推荐分发形态。

## 目录结构

```
dsh-desktop-repo/
├── dsh-runtime/          # 共享：内嵌 DSH 依赖声明（npm install 生成 node_modules）
├── runtime/              # 共享：Node 运行时（node.exe，由 setup-runtime.ps1 放置）
├── electron/             # Electron 版源码（main.js / splash.html / electron-builder 配置）
├── tauri/                # Tauri 版源码（src-tauri：Rust 主逻辑 / 打包配置）
├── scripts/
│   └── setup-runtime.ps1 # 一键准备共享运行时 + Tauri 资源暂存
└── releases/             # 4 个二进制产物（本地副本；对外分发走 GitHub Release）
```

## 构建

前置：Node/npm（Electron 版）；另需 Rust + MSVC C++ 工作负载（Tauri 版）。

```powershell
.\scripts\setup-runtime.ps1      # 1) 安装共享 DSH 依赖  2) 放置 node.exe  3) Tauri 资源暂存

# Electron 版
cd electron
npm install                      # 安装 electron / electron-builder
npm run dist                     # 产出 Setup.exe + portable.zip 到 electron/dist/

# Tauri 版
cd tauri
npm install                      # 安装 @tauri-apps/cli
.\build-app.cmd                  # 编译裸 exe（产物 src-tauri/target/release/）
.\build-nsis.cmd                 # 打包 NSIS 安装包（产物 src-tauri/target/release/bundle/nsis/）
```

> 打包注意事项（本仓库已验证的坑）：
> - Tauri 的 NSIS 打包会撞 Windows 260 字符路径上限：`setup-runtime.ps1` 暂存资源时已剔除全部 `.map` 文件并排除 `.bin`；
> - 不要分发"单文件便携 exe"（自解压）形态：每次启动解压 600MB+，叠加 Defender 扫描首启需 2~3 分钟；
> - `npmRebuild: false`（Electron）：内嵌 Node 与依赖同 ABI，无需按 Electron ABI 重编译原生模块。

## 环境变量

| 变量 | 作用 |
| --- | --- |
| `DSH_DESKTOP_PORT` | 期望端口（默认 3080；被占用时自动改用系统分配端口） |
| `DSH_DESKTOP_HOME` | 传给内嵌服务的 `DSH_HOME`（默认继承用户环境） |
| `DSH_DESKTOP_NODE` | 显式指定 Node 运行时路径（Tauri 版，调试用） |
