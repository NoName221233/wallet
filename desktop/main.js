// Wallet para Windows: uma janela própria que abre sempre a versão mais recente da app.
const { app, BrowserWindow, shell, session, nativeTheme, ipcMain, Notification } = require("electron");
const path = require("path");
const fs = require("fs");
const { autoUpdater } = require("electron-updater");

// Atualizações: procura uma versão nova ao abrir e de 4 em 4 horas e descarrega-a em silêncio.
// Quando está pronta, aparece uma notificação do Windows e um botão "Atualizar" na app;
// só instala quando a pessoa carrega no botão. Nunca instala sozinha ao fechar.
let pending = null;
function tellPage() { if (pending && win && !win.isDestroyed()) win.webContents.send("wallet-update", pending); }
function startUpdates() {
  autoUpdater.autoDownload = true;
  autoUpdater.autoInstallOnAppQuit = false;
  autoUpdater.on("error", () => {});
  autoUpdater.on("update-downloaded", (info) => {
    pending = { version: info && info.version ? String(info.version) : "" };
    tellPage();
    try {
      if (Notification.isSupported()) {
        const n = new Notification({ title: "Wallet", body: "Há uma versão nova pronta. Abra a Wallet e carregue em Atualizar.", icon: path.join(__dirname, "build", "icon.png") });
        n.on("click", () => { if (win) { if (win.isMinimized()) win.restore(); win.show(); win.focus(); } });
        n.show();
      }
    } catch {}
  });
  const check = () => autoUpdater.checkForUpdates().catch(() => {});
  setTimeout(check, 10 * 1000);
  setInterval(check, 4 * 60 * 60 * 1000);
}
ipcMain.on("wallet-install-update", () => { if (pending) { app.removeAllListeners("window-all-closed"); autoUpdater.quitAndInstall(false, true); } });
ipcMain.on("wallet-ready", () => tellPage());

// Lembra se a janela estava maximizada.
const STATE = () => path.join(app.getPath("userData"), "window.json");
const readState = () => { try { return JSON.parse(fs.readFileSync(STATE(), "utf8")); } catch { return { max: true }; } };
const saveState = (s) => { try { fs.writeFileSync(STATE(), JSON.stringify(s)); } catch {} };

const HOME = "https://noname221233.github.io/wallet/";
const ALLOWED = (u) => {
  try {
    const x = new URL(u);
    return x.protocol === "https:" && (
      (x.hostname === "noname221233.github.io" && x.pathname.startsWith("/wallet")) ||
      x.hostname === "uzfsttyvnrpjpzccssod.supabase.co"
    );
  } catch { return false; }
};

if (!app.requestSingleInstanceLock()) { app.quit(); }

let win = null;
const overlay = (dark) => ({ color: dark ? "#000000" : "#f2f2f7", symbolColor: dark ? "#ffffff" : "#1c1c1e", height: 36 });
ipcMain.on("wallet-theme", (_e, dark) => { try { win && win.setTitleBarOverlay(overlay(dark)); win && win.setBackgroundColor(dark ? "#000000" : "#f2f2f7"); } catch {} });
function createWindow() {
  win = new BrowserWindow({
    width: 1120, height: 800, minWidth: 380, minHeight: 600,
    title: "Wallet",
    icon: path.join(__dirname, "build", "icon.png"),
    backgroundColor: nativeTheme.shouldUseDarkColors ? "#000000" : "#f2f2f7",
    autoHideMenuBar: true,
    show: false,
    // Sem barra de título: só os botões do Windows (minimizar, maximizar, fechar) por cima da app.
    titleBarStyle: "hidden",
    titleBarOverlay: overlay(nativeTheme.shouldUseDarkColors),
    webPreferences: {
      contextIsolation: true,
      nodeIntegration: false,
      sandbox: true,
      spellcheck: false,
      preload: path.join(__dirname, "preload.js")
    }
  });
  win.setMenuBarVisibility(false);
  const st = readState();
  win.once("ready-to-show", () => { if (st.max !== false) win.maximize(); win.show(); });
  win.on("maximize", () => saveState({ max: true }));
  win.on("unmaximize", () => saveState({ max: false }));
  // F11 = ecrã inteiro (sem nada à volta); F5 recarrega.
  win.webContents.on("before-input-event", (e, input) => {
    if (input.type !== "keyDown") return;
    if (input.key === "F11") { e.preventDefault(); win.setFullScreen(!win.isFullScreen()); }
    else if (input.key === "F5") { e.preventDefault(); win.webContents.reload(); }
  });

  // Links para fora da Wallet abrem no navegador, nunca dentro da app.
  win.webContents.setWindowOpenHandler(({ url }) => {
    if (/^https?:/.test(url)) shell.openExternal(url);
    return { action: "deny" };
  });
  win.webContents.on("will-navigate", (e, url) => {
    if (!ALLOWED(url)) { e.preventDefault(); if (/^https?:/.test(url)) shell.openExternal(url); }
  });

  // Sem internet: mostra uma página simples com "Tentar outra vez".
  win.webContents.on("did-fail-load", (_e, code, _d, url, isMain) => {
    if (isMain && code !== -3) win.loadFile(path.join(__dirname, "offline.html"));
  });

  win.loadURL(HOME);
}

app.on("second-instance", () => { if (win) { if (win.isMinimized()) win.restore(); win.focus(); } });

app.whenReady().then(() => {
  // A app não pede câmara, localização nem notificações; só pode copiar texto.
  session.defaultSession.setPermissionRequestHandler((_wc, perm, cb) => cb(perm === "clipboard-sanitized-write"));
  app.setAppUserModelId("io.github.noname221233.wallet");
  createWindow();
  if (app.isPackaged) startUpdates();
});

app.on("window-all-closed", () => app.quit());
