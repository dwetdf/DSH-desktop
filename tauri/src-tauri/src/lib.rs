// DeepSeek Harness 桌面版 — Tauri 主逻辑
//
// 行为（与 Electron 版一致）：
//   1. 优先探测 127.0.0.1:3080，若已有 DSH Web 服务在运行则直接复用（关窗不影响它）；
//   2. 否则用内嵌的 @deepseek-ai/dsh + 内嵌 Node 运行时启动 `dsh web`，
//      解析其打印的 "dsh web: http://..." 得到实际地址后加载；
//   3. 退出时只清理自己启动的服务进程。
// 可选环境变量：
//   DSH_DESKTOP_PORT   期望端口（默认 3080；被占用时自动改用系统分配端口）
//   DSH_DESKTOP_HOME   传给内嵌 dsh 服务的 DSH_HOME（默认继承用户环境）
//   DSH_DESKTOP_NODE   显式指定 Node 运行时路径（调试用）

use std::io::{BufRead, BufReader, Read, Write};
use std::net::TcpStream;
use std::path::PathBuf;
use std::process::{Child, Command, Stdio};
use std::sync::{mpsc, Mutex};
use std::time::Duration;

use tauri::Manager;

const HOST: &str = "127.0.0.1";
const DEFAULT_PORT: u16 = 3080;
const START_TIMEOUT: Duration = Duration::from_secs(90);
const PROBE_TIMEOUT: Duration = Duration::from_millis(1500);

struct ServerState(Mutex<Option<Child>>);

fn env_opt(name: &str) -> Option<String> {
    std::env::var(name).ok().filter(|v| !v.trim().is_empty())
}

fn desktop_port() -> u16 {
    env_opt("DSH_DESKTOP_PORT")
        .and_then(|p| p.parse().ok())
        .unwrap_or(DEFAULT_PORT)
}

fn json_str(s: &str) -> String {
    serde_json::to_string(s).unwrap_or_else(|_| "\"\"".into())
}

fn set_status(window: &tauri::WebviewWindow, text: &str) {
    let _ = window.eval(&format!(
        "window.__setStatus && window.__setStatus({})",
        json_str(text)
    ));
}

fn set_error(window: &tauri::WebviewWindow, text: &str) {
    let _ = window.eval(&format!(
        "window.__setError && window.__setError({})",
        json_str(text)
    ));
}

/// 搜索根目录：打包后 resources/、exe 同级、开发模式祖先目录等。
fn bases() -> Vec<PathBuf> {
    let mut v: Vec<PathBuf> = Vec::new();
    if let Ok(exe) = std::env::current_exe() {
        if let Some(dir) = exe.parent() {
            v.push(dir.join("resources")); // 打包/手工便携目录布局
            v.push(dir.to_path_buf()); // 平铺布局
            let mut p = dir.to_path_buf();
            for _ in 0..4 {
                p.push("..");
                v.push(p.clone());
            }
        }
    }
    v
}

fn locate(rel: &[&str]) -> Option<PathBuf> {
    for base in bases() {
        let mut p = base;
        for seg in rel {
            p.push(seg);
        }
        if p.exists() {
            return Some(p);
        }
    }
    None
}

fn find_node() -> Option<PathBuf> {
    if let Some(p) = env_opt("DSH_DESKTOP_NODE") {
        let p = PathBuf::from(p);
        if p.exists() {
            return Some(p);
        }
    }
    locate(&["runtime", "node", "node.exe"])
}

fn find_dsh_bin() -> Option<PathBuf> {
    locate(&["dsh-runtime", "node_modules", "@deepseek-ai", "dsh", "lib", "bin.js"])
        .or_else(|| locate(&["node_modules", "@deepseek-ai", "dsh", "lib", "bin.js"]))
}

/// 探测端口：None = 无响应；Some(true) = 是 DSH 服务；Some(false) = 其他 HTTP 服务。
fn probe(port: u16) -> Option<bool> {
    let addr = format!("{HOST}:{port}");
    let stream = TcpStream::connect_timeout(&addr.parse().ok()?, PROBE_TIMEOUT).ok()?;
    stream
        .set_read_timeout(Some(Duration::from_secs(2)))
        .ok()?;
    stream
        .set_write_timeout(Some(Duration::from_secs(2)))
        .ok()?;
    let mut stream = stream;
    let req = format!("GET / HTTP/1.1\r\nHost: {addr}\r\nConnection: close\r\n\r\n");
    stream.write_all(req.as_bytes()).ok()?;
    let mut buf = Vec::new();
    let mut tmp = [0u8; 4096];
    loop {
        match stream.read(&mut tmp) {
            Ok(0) | Err(_) => break,
            Ok(n) => {
                buf.extend_from_slice(&tmp[..n]);
                if buf.len() > 120_000 {
                    break;
                }
            }
        }
    }
    let body = String::from_utf8_lossy(&buf);
    Some(body.contains("DeepSeek Harness") || body.contains("__DSH_BOOT__"))
}

fn tail(s: &str, n: usize) -> String {
    s.chars().rev().take(n).collect::<Vec<_>>().into_iter().rev().collect()
}

fn spawn_dsh(port: u16) -> Result<(Child, String), String> {
    let node = find_node()
        .ok_or_else(|| "未找到内嵌的 Node 运行时（runtime/node/node.exe）".to_string())?;
    let bin = find_dsh_bin().ok_or_else(|| {
        "未找到内嵌的 dsh 运行文件（dsh-runtime/node_modules/@deepseek-ai/dsh）".to_string()
    })?;

    let mut cmd = Command::new(&node);
    cmd.arg(&bin)
        .arg("web")
        .arg("--host")
        .arg(HOST)
        .arg("--port")
        .arg(port.to_string());
    cmd.stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        cmd.creation_flags(0x0800_0000); // CREATE_NO_WINDOW：不弹出控制台窗口
    }
    if let Some(home) = env_opt("DSH_DESKTOP_HOME") {
        cmd.env("DSH_HOME", home);
    }

    let mut child = cmd
        .spawn()
        .map_err(|e| format!("无法启动 Node 运行时（{}）：{e}", node.display()))?;
    let stdout = child.stdout.take().expect("stdout piped");
    let stderr = child.stderr.take().expect("stderr piped");

    let (tx, rx) = mpsc::channel::<Result<String, String>>();
    std::thread::spawn(move || {
        let err_handle = std::thread::spawn(move || {
            let mut s = String::new();
            let _ = BufReader::new(stderr).read_to_string(&mut s);
            s
        });
        for line in BufReader::new(stdout).lines().map_while(Result::ok) {
            if let Some(rest) = line.strip_prefix("dsh web:") {
                if let Some(url) = rest.split_whitespace().next() {
                    if url.starts_with("http") {
                        let _ = tx.send(Ok(url.to_string()));
                        return;
                    }
                }
            }
        }
        let _ = tx.send(Err(err_handle.join().unwrap_or_default()));
    });

    match rx.recv_timeout(START_TIMEOUT) {
        Ok(Ok(url)) => Ok((child, url)),
        Ok(Err(stderr_tail)) => {
            let _ = child.kill();
            Err(format!("dsh 服务进程提前退出：{}", tail(&stderr_tail, 1500)))
        }
        Err(_) => {
            let _ = child.kill();
            Err(format!(
                "等待 dsh 服务启动超时（{} 秒）",
                START_TIMEOUT.as_secs()
            ))
        }
    }
}

fn ensure_server(window: &tauri::WebviewWindow, state: &ServerState) -> Result<String, String> {
    let port = desktop_port();
    let reuse_url = format!("http://{HOST}:{port}");
    set_status(window, "正在检查 DeepSeek Harness 服务…");

    let (child, url) = match probe(port) {
        Some(true) => (None, reuse_url),
        Some(false) => {
            set_status(
                window,
                &format!("端口 {port} 被其他程序占用，改用系统分配端口启动服务…"),
            );
            let (c, u) = spawn_dsh(0)?;
            (Some(c), u)
        }
        None => {
            set_status(window, "正在启动内嵌 DeepSeek Harness 服务…");
            match spawn_dsh(port) {
                Ok((c, u)) => (Some(c), u),
                Err(first_err) => {
                    set_status(window, "默认端口启动失败，改用系统分配端口…");
                    match spawn_dsh(0) {
                        Ok((c, u)) => (Some(c), u),
                        Err(_) => return Err(first_err),
                    }
                }
            }
        }
    };

    if let Some(c) = child {
        *state.0.lock().unwrap() = Some(c);
    }
    Ok(url)
}

pub fn run() {
    tauri::Builder::default()
        .plugin(tauri_plugin_single_instance::init(|app, _argv, _cwd| {
            // 二次启动：聚焦已有窗口
            if let Some(w) = app.get_webview_window("main") {
                let _ = w.unminimize();
                let _ = w.set_focus();
            }
        }))
        .manage(ServerState(Mutex::new(None)))
        .setup(move |app| {
            let window = app
                .get_webview_window("main")
                .expect("main window must exist");
            let handle = app.handle().clone();
            std::thread::spawn(move || {
                let state = handle.state::<ServerState>();
                match ensure_server(&window, &state) {
                    Ok(url) => {
                        set_status(&window, "服务已就绪，正在加载界面…");
                        let _ = window.eval(&format!(
                            "window.location.href = {}",
                            json_str(&url)
                        ));
                    }
                    Err(e) => {
                        set_error(&window, &format!("启动失败：{e}"));
                    }
                }
            });
            Ok(())
        })
        .build(tauri::generate_context!())
        .expect("error while building tauri application")
        .run(|app_handle, event| {
            if let tauri::RunEvent::Exit = event {
                // 只清理自己启动的服务进程
                if let Some(state) = app_handle.try_state::<ServerState>() {
                    if let Some(mut child) = state.0.lock().unwrap().take() {
                        let _ = child.kill();
                    }
                }
            }
        });
}
