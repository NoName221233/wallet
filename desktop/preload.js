// Ponte mínima entre a página e a janela: só diz se o tema está claro ou escuro,
// para os botões de minimizar/fechar terem a cor certa.
const { contextBridge, ipcRenderer } = require("electron");
contextBridge.exposeInMainWorld("walletDesktop", {
  theme: (dark) => ipcRenderer.send("wallet-theme", !!dark)
});
