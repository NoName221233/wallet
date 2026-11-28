// Ponte mínima entre a página e a janela (nada mais é exposto à página):
// - tema claro/escuro para a cor dos botões da janela
// - aviso de versão nova e o botão "Atualizar"
const { contextBridge, ipcRenderer } = require("electron");
contextBridge.exposeInMainWorld("walletDesktop", {
  theme: (dark) => ipcRenderer.send("wallet-theme", !!dark),
  onUpdate: (cb) => ipcRenderer.on("wallet-update", (_e, info) => cb(info)),
  installUpdate: () => ipcRenderer.send("wallet-install-update"),
  ready: () => ipcRenderer.send("wallet-ready")
});
