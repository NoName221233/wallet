// Wallet para Windows: uma janela própria que abre sempre a versão mais recente da app.
const { app, BrowserWindow, shell, session, nativeTheme } = require("electron");
const path = require("path");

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
function createWindow() {
  win = new BrowserWindow({
    width: 1120, height: 800, minWidth: 380, minHeight: 600,
    title: "Wallet",
    icon: path.join(__dirname, "build", "icon.png"),
    backgroundColor: nativeTheme.shouldUseDarkColors ? "#000000" : "#f2f2f7",
    autoHideMenuBar: true,
    show: false,
    webPreferences: {
      contextIsolation: true,
      nodeIntegration: false,
      sandbox: true,
      spellcheck: false
    }
  });
  win.setMenuBarVisibility(false);
  win.once("ready-to-show", () => win.show());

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
});

app.on("window-all-closed", () => app.quit());
