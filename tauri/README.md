# DeepSeek Harness Desktop（Tauri 版）

> 本目录属于整合仓库 `DSH-desktop` 的 Tauri 版源码；共享运行时（`dsh-runtime/` 与 `runtime/`）位于仓库根目录，资源暂存由根目录 `scripts/setup-runtime.ps1` 完成，整体说明与下载链接见仓库根 `README.md`。

把 DeepSeek Harness 的 Web 界面封装成 Windows 桌面应用：**Tauri 外壳**（WebView2，外壳仅 8MB）+ 内嵌 `dsh web` 服务（Node 运行时 + 完整依赖），双击即可使用。

## 使用方法

打包产物位于 `dist-tauri/`：

| 产物 | 大小 | 用途 |
| --- | --- | --- |
| `DeepSeek-Harness-Desktop-0.1.0-x64-Setup.exe` | ~52MB | **推荐**：一键安装（用户目录，无需管理员），装完自动启动，桌面快捷方式秒开 |
| `DeepSeek-Harness-Desktop-0.1.0-x64-tauri-portable.zip` | ~106MB | 免安装：解压一次，双击其中的 `DeepSeek Harness Desktop.exe`，启动约 1 秒 |

### 运行逻辑（与 Electron 版一致）

1. 启动时先探测 `127.0.0.1:3080`：
   - 已有 DeepSeek Harness 服务 → 直接复用（关窗不影响原服务）；
   - 否则 → 用内嵌的 `@deepseek-ai/dsh` + `runtime/node/node.exe` 启动 `dsh web`，就绪后加载界面；
2. 关闭应用时只清理自己启动的服务进程；单实例：重复启动聚焦已有窗口。

### 数据位置

沿用 `~/.dsh`（`C:\Users\<你>\.dsh`）：会话、预设、凭据、设置与命令行版完全共享。

### 高级环境变量

| 变量 | 作用 |
| --- | --- |
| `DSH_DESKTOP_PORT` | 期望端口（默认 3080；被非 DSH 程序占用时自动改用系统分配端口） |
| `DSH_DESKTOP_HOME` | 传给内嵌服务的 `DSH_HOME`（默认继承用户环境） |
| `DSH_DESKTOP_NODE` | 显式指定 Node 运行时路径（调试用） |

## 开发

前置：Rust（rustup）、MSVC C++ 工作负载（VS 2026）、Node/npm。

```powershell
npm install                    # 安装 @tauri-apps/cli（国内镜像）
.\build-app.cmd                # 编译裸 exe（vcvars64 + cargo，产物在 src-tauri/target/release/）
.\build-nsis.cmd               # 编译并打包 NSIS 安装包
```

- 打包时 `src-tauri/resources/`（`dsh-runtime` 依赖树 + `runtime/node.exe`）会被打进安装包/ZIP；
- 资源暂存目录由 `src-tauri/resources/` 手动维护：从 `../dsh-desktop/` 拷贝并剔除 `.bin`/`.map`/锁文件后重新打包；
- 主逻辑在 `src-tauri/src/lib.rs`：端口探测（原生 TCP + HTTP）、spawn 内嵌服务并解析 `dsh web:` 输出行、状态回显到启动画面、退出清理。

## 与 Electron 版的对比

| | Electron 版（`../dsh-desktop`） | Tauri 版（本目录） |
| --- | --- | --- |
| 外壳体积 | ~300MB（自带 Chromium） | **8MB**（系统 WebView2） |
| 安装包 | 150MB | **52MB** |
| 免安装 ZIP | 208MB | **106MB** |
| 启动（复用路径） | ~1.1s | **~0.9s** |
| 自启内嵌服务 | ~5s | **~3.9s** |
| 内存占用 | 高 | 低 |

Electron 版保留在 `../dsh-desktop/` 作为回退方案（未再安装）。
