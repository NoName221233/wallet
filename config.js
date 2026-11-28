// Projeto Supabase da Wallet. A chave "anon" é pública de propósito:
// os dados estão protegidos pelas regras RLS (cada pessoa só vê os seus).
// NUNCA ponha aqui a chave "service_role".
window.CARTEIRA_CONFIG = {
  url: "https://uzfsttyvnrpjpzccssod.supabase.co",
  anonKey: "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InV6ZnN0dHl2bnJwanB6Y2Nzc29kIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTU4NzQyMTAsImV4cCI6MjExMTQ1MDIxMH0.2sYMEGzPlbm-EV31MQ1Teuql23ypZnEnASfnfg9aAEY",
  // Link iCloud do atalho "Wallet" partilhado (Atalhos → Partilhar → Copiar link do iCloud).
  // Vazio = o botão "Ligar Apple Pay" não aparece e ficam só os passos manuais.
  shortcutLink: ""
};
