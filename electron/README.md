# DeepSeek Harness Desktop（Electron 版）

> 本目录属于整合仓库 `DSH-desktop` 的 Electron 版源码；共享运行时（`dsh-runtime/` 与 `runtime/`）位于仓库根目录，整体说明与下载链接见仓库根 `README.md`。

把 DeepSeek Harness 的 Web 界面封装成 Windows 桌面应用：Electron 外壳内嵌 `dsh web` 服务，双击即可使用，无需命令行、无需单独安装 Node.js。

## 使用方法

打包产物位于 `dist/`，两种分发形式：

| 产物 | 用途 |
| --- | --- |
| `DeepSeek-Harness-Desktop-<版本>-x64-Setup.exe` | **推荐**：一键安装（装到用户目录，无需管理员），装完自动启动，以后双击桌面图标即可，启动约 1 秒 |
| `DeepSeek-Harness-Desktop-<版本>-x64-portable.zip` | 免安装：解压一次，双击其中的 `DeepSeek Harness Desktop.exe`，启动约 1 秒 |

> ⚠️ 不再提供"单文件便携 exe"形式：它会每次启动都自解压 600MB+ 到临时目录，叠加 Windows Defender 实时扫描，首次启动要等 2~3 分钟（表现为"只有后台进程、窗口迟迟不弹出"）。安装包 / ZIP 都是一次性解包，之后每次启动都很快。

### 运行逻辑

1. 启动时先探测 `127.0.0.1:3080`：
   - 如果已有 DeepSeek Harness 服务在运行 → 直接复用它（桌面窗口只是它的一个客户端，关窗不影响原服务）；
   - 否则 → 用应用内嵌的 `@deepseek-ai/dsh` 启动 `dsh web` 服务，就绪后加载界面；
2. 关闭应用时，只清理它自己启动的服务进程；
3. 应用为单实例：重复双击只会聚焦已有窗口。

### 数据位置

与命令行版完全一致，沿用 `~/.dsh`（即 `C:\Users\<你>\.dsh`）：会话、预设、凭据、设置全部共享。

### 高级环境变量

| 变量 | 作用 |
| --- | --- |
| `DSH_DESKTOP_PORT` | 期望端口（默认 3080；被非 DSH 程序占用时自动改用系统分配端口） |
| `DSH_DESKTOP_HOME` | 传给内嵌服务的 `DSH_HOME`（默认继承用户环境） |

## 开发

```powershell
npm install          # 安装依赖（已配置国内镜像）
npm start            # 开发模式运行（Electron + 内嵌 dsh）
npm run dist         # 打包 Windows 安装包 + 免安装 zip 到 dist/
```

- 打包时 `node_modules`（含完整 dsh 依赖）会被复制到应用的 `resources/dsh/node_modules`，`runtime/node/node.exe`（与应用依赖同 ABI 的真实 Node 运行时）复制到 `resources/runtime/node/`，主进程用它启动 `dsh web`；
- 冒烟测试：`node_modules\.bin\electron.cmd . --smoke`，配合 `DSH_DESKTOP_SMOKE_FILE=<文件路径>` 把结果写入文件（窗口隐藏，加载成功即退出）。

## 目录结构

```
dsh-desktop/
├── main.js            # Electron 主进程：服务探测/启动/复用、窗口、退出清理
├── splash.html        # 启动画面
├── build/
│   ├── icon.png       # 应用图标（make-icon.ps1 生成）
│   └── make-icon.ps1  # 图标生成脚本
├── dsh-runtime/       # 内嵌 DSH 的独立依赖目录（打包时整体复制进应用）
│   └── package.json   # 只依赖 @deepseek-ai/dsh，不含开发工具链
├── runtime/node/      # 与应用依赖同 ABI 的 Node 运行时（node.exe）
├── package.json       # 依赖与 electron-builder 打包配置
└── dist/              # 打包产物（Setup.exe 安装包 + portable.zip 免安装包）
```
