// DeepSeek Harness 桌面版 — Electron 主进程
// 行为：
//   1. 优先探测 127.0.0.1:3080，若已有 DSH Web 服务在运行则直接复用（关窗不影响它）；
//   2. 否则以内嵌的 @deepseek-ai/dsh 启动 `dsh web`（ELECTRON_RUN_AS_NODE 模式），
//      解析其打印的 "dsh web: http://..." 得到实际地址后加载；
//   3. 退出时仅清理自己启动的服务进程（连同子进程树）。
// 可选环境变量：
//   DSH_DESKTOP_PORT   期望端口（默认 3080；被占用时自动改用系统分配端口）
//   DSH_DESKTOP_HOME   传给内嵌 dsh 服务的 DSH_HOME（默认继承用户环境）
//   DSH_DESKTOP_SMOKE_FILE  冒烟测试：把结果写入该文件（配合 --smoke 使用）
'use strict'
const { app, BrowserWindow, shell, dialog } = require('electron')
const { spawn } = require('child_process')
const http = require('http')
const path = require('path')
const fs = require('fs')

const HOST = '127.0.0.1'
const DEFAULT_PORT = 3080
const START_TIMEOUT_MS = 90000
const SMOKE = process.argv.includes('--smoke')
const SMOKE_FILE = process.env.DSH_DESKTOP_SMOKE_FILE || ''
const DESKTOP_PORT = Number(process.env.DSH_DESKTOP_PORT || DEFAULT_PORT)

let win = null
let serverChild = null
let serverURL = null
let ownServer = false
let quitting = false

const DEBUG_FILE = process.env.DSH_DESKTOP_DEBUG_FILE || ''

function log(...args) {
  const line = '[dsh-desktop] ' + args.map(String).join(' ')
  console.log(line)
  if (DEBUG_FILE) {
    try {
      fs.appendFileSync(DEBUG_FILE, line + '\n', 'utf8')
    } catch (_) { /* 调试日志写入失败不影响运行 */ }
  }
}

function smoke(line) {
  log('SMOKE:', line)
  if (SMOKE_FILE) {
    try {
      fs.writeFileSync(SMOKE_FILE, line, 'utf8')
    } catch (err) {
      log('smoke 结果写入失败:', err.message)
    }
  }
}

function killChildTree() {
  if (!ownServer || !serverChild || serverChild.killed) return
  try {
    serverChild.kill()
  } catch (_) { /* 已退出 */ }
  try {
    // Windows 下连同子进程树一起结束
    spawn('taskkill', ['/pid', String(serverChild.pid), '/T', '/F'], {
      windowsHide: true,
      stdio: 'ignore',
    })
  } catch (_) { /* 忽略清理失败 */ }
  serverChild.killed = true
}

function fail(err) {
  const msg = (err && (err.message || String(err))) || '未知错误'
  quitting = true
  killChildTree()
  log('FAIL:', msg)
  if (SMOKE) {
    smoke('FAIL: ' + msg)
    setTimeout(() => app.exit(1), 80)
    return
  }
  try {
    dialog.showErrorBox('DeepSeek Harness Desktop 启动失败', msg)
  } catch (_) { /* 窗口可能已销毁 */ }
  app.exit(1)
}

function findDshBin() {
  const candidates = [
    // 打包后：node_modules 位于 resources/dsh/node_modules
    path.join(process.resourcesPath, 'dsh', 'node_modules', '@deepseek-ai', 'dsh', 'lib', 'bin.js'),
    // 开发模式：整合仓库的共享 dsh-runtime 依赖目录（electron/ 的上一级）
    path.join(__dirname, '..', 'dsh-runtime', 'node_modules', '@deepseek-ai', 'dsh', 'lib', 'bin.js'),
    // 开发模式：项目内 dsh-runtime 依赖目录（独立克隆 electron/ 时）
    path.join(__dirname, 'dsh-runtime', 'node_modules', '@deepseek-ai', 'dsh', 'lib', 'bin.js'),
    // 开发模式兜底：项目根目录
    path.join(__dirname, 'node_modules', '@deepseek-ai', 'dsh', 'lib', 'bin.js'),
  ]
  for (const candidate of candidates) {
    if (fs.existsSync(candidate)) return candidate
  }
  return null
}

function findNodeExe() {
  const candidates = [
    // 打包后：resources/runtime/node/node.exe（与应用依赖同 ABI 的真实 Node 运行时）
    path.join(process.resourcesPath, 'runtime', 'node', 'node.exe'),
    // 开发模式：整合仓库的共享 runtime（electron/ 的上一级）
    path.join(__dirname, '..', 'runtime', 'node', 'node.exe'),
    // 开发模式：项目内 runtime
    path.join(__dirname, 'runtime', 'node', 'node.exe'),
  ]
  for (const candidate of candidates) {
    if (fs.existsSync(candidate)) return candidate
  }
  if (process.env.DSH_DESKTOP_NODE && fs.existsSync(process.env.DSH_DESKTOP_NODE)) {
    return process.env.DSH_DESKTOP_NODE
  }
  return 'node' // 最后回退：系统 PATH 中的 node
}

function httpProbe(url, timeoutMs = 1500) {
  return new Promise((resolve) => {
    let settled = false
    const done = (value) => {
      if (!settled) {
        settled = true
        resolve(value)
      }
    }
    const req = http.get(url, (res) => {
      let body = ''
      res.setEncoding('utf8')
      res.on('data', (chunk) => {
        body += chunk
        if (body.length > 100000) req.destroy()
      })
      res.on('end', () => done({ ok: true, status: res.statusCode || 0, body }))
      res.on('error', () => done({ ok: false }))
    })
    req.setTimeout(timeoutMs, () => {
      req.destroy()
      done({ ok: false })
    })
    req.on('error', () => done({ ok: false }))
  })
}

function looksLikeDsh(probe) {
  return /DeepSeek Harness|__DSH_BOOT__/i.test(probe.body || '')
}

function spawnDsh(port) {
  const bin = findDshBin()
  if (!bin) {
    return Promise.reject(new Error('未找到内嵌的 dsh 运行文件（node_modules/@deepseek-ai/dsh）'))
  }
  const nodeExe = findNodeExe()
  const env = { ...process.env }
  if (process.env.DSH_DESKTOP_HOME) env.DSH_HOME = process.env.DSH_DESKTOP_HOME
  log('启动内嵌服务:', nodeExe, bin, 'web --host', HOST, '--port', port)
  const child = spawn(nodeExe, [bin, 'web', '--host', HOST, '--port', String(port)], {
    env,
    stdio: ['ignore', 'pipe', 'pipe'],
    windowsHide: true,
  })
  serverChild = child
  ownServer = true
  return new Promise((resolve, reject) => {
    let started = false
    let out = ''
    let err = ''
    const timer = setTimeout(() => {
      reject(new Error(`等待 dsh 服务启动超时（${START_TIMEOUT_MS / 1000} 秒）`))
    }, START_TIMEOUT_MS)
    child.on('error', (spawnErr) => {
      clearTimeout(timer)
      reject(new Error(`无法启动 Node 运行时（${nodeExe}）：${spawnErr.message}`))
    })
    child.stdout.on('data', (chunk) => {
      out += String(chunk)
      const match = out.match(/dsh web:\s+(https?:\/\/\S+)/)
      if (match) {
        started = true
        clearTimeout(timer)
        resolve(match[1])
      }
    })
    child.stderr.on('data', (chunk) => {
      err += String(chunk)
    })
    child.on('exit', (code) => {
      clearTimeout(timer)
      if (!started) {
        reject(new Error(`dsh 服务进程退出（code ${code}）：${(err || out).slice(-1500)}`))
      } else if (!quitting) {
        fail(new Error(`dsh 服务进程意外退出（code ${code}）`))
      }
    })
  })
}

async function ensureServer() {
  const reuseUrl = `http://${HOST}:${DESKTOP_PORT}`
  const probe = await httpProbe(reuseUrl + '/')
  if (probe.ok && looksLikeDsh(probe)) {
    log('复用已运行的 DSH 服务:', reuseUrl)
    return reuseUrl
  }
  if (probe.ok) {
    log('端口', DESKTOP_PORT, '被非 DSH 程序占用，改为自启新实例（系统分配端口）')
    return spawnDsh(0)
  }
  log('端口', DESKTOP_PORT, '空闲，启动内嵌 dsh 服务')
  try {
    return await spawnDsh(DESKTOP_PORT)
  } catch (err) {
    log('默认端口启动失败，改用系统分配端口:', err.message)
    serverChild = null
    return spawnDsh(0)
  }
}

function setSplashText(text) {
  if (!win || win.isDestroyed()) return
  try {
    win.webContents.executeJavaScript(`window.__setStatus && window.__setStatus(${JSON.stringify(text)})`)
  } catch (_) { /* 启动页尚未加载完成时忽略 */ }
}

function createWindow() {
  win = new BrowserWindow({
    width: 1320,
    height: 860,
    minWidth: 980,
    minHeight: 620,
    show: !SMOKE,
    backgroundColor: '#0b0f1a',
    autoHideMenuBar: true,
    title: 'DeepSeek Harness Desktop',
    webPreferences: {
      contextIsolation: true,
      nodeIntegration: false,
      sandbox: true,
      spellcheck: false,
    },
  })
  win.webContents.setWindowOpenHandler(({ url }) => {
    if (/^https?:/i.test(url)) shell.openExternal(url)
    return { action: 'deny' }
  })
  win.webContents.on('will-navigate', (event, url) => {
    const allowed = url.startsWith('file://') || (serverURL !== null && url.startsWith(serverURL))
    if (!allowed) {
      event.preventDefault()
      if (/^https?:/i.test(url)) shell.openExternal(url)
    }
  })
  win.webContents.on('did-fail-load', (_event, code, desc, url, isMainFrame) => {
    if (!isMainFrame || /^file:/i.test(url) || code === -3) return // 忽略加载中断与本地页
    fail(new Error(`页面加载失败（${code} ${desc}）：${url}`))
  })
  win.webContents.on('did-finish-load', () => {
    if (SMOKE && serverURL !== null && win.webContents.getURL().startsWith(serverURL)) {
      smoke('OK ' + serverURL)
      quitting = true
      killChildTree()
      setTimeout(() => app.exit(0), 150)
    }
  })
  win.on('closed', () => {
    win = null
  })
  win.loadFile('splash.html')
  if (!SMOKE) win.once('ready-to-show', () => win.show())
}

async function run() {
  setSplashText('正在检查 DeepSeek Harness 服务…')
  const url = await ensureServer()
  serverURL = url
  log('加载界面:', url)
  setSplashText('服务已就绪，正在加载界面…')
  await win.loadURL(url)
}

app.setAppUserModelId('com.deepseek.dsh.desktop')

log('main 启动 argv:', JSON.stringify(process.argv), 'resourcesPath:', process.resourcesPath, 'desktopPort:', DESKTOP_PORT)

if (!app.requestSingleInstanceLock()) {
  app.quit()
} else {
  app.on('second-instance', () => {
    if (win) {
      if (win.isMinimized()) win.restore()
      win.focus()
    }
  })
  app.whenReady().then(() => {
    createWindow()
    run().catch(fail)
  })
}

app.on('window-all-closed', () => app.quit())
app.on('before-quit', () => {
  quitting = true
})
app.on('will-quit', () => {
  killChildTree()
})
