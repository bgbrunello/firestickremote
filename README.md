# Fire Remote — App Nativo iOS (SwiftUI)

Versão **100% nativa para iPhone** do Fire Remote, sem anúncios e **sem precisar deixar o PC ligado**!

## Diferenciais da versão nativa
- **Conexão direta iPhone → Fire Stick** via Wi-Fi (`NWConnection` + protocolo ADB sobre TCP + chave RSA-2048 salva no Keychain do iPhone).
- **Vibração tátil real (Taptic Engine)** em todos os botões (`UIImpactFeedbackGenerator`) em qualquer iPhone!
- **⚡ Modo Turbo (`monkey --port 1080`)** para resposta instantânea nos direcionais e na digitação ao vivo.
- **Teclado ao vivo** (digite ou use o 🎙️ ditado do teclado do iOS direto no YouTube, Netflix, Prime, Paramount+).
- **Atalhos diretos**: Prime, Netflix, YouTube, Paramount+ e lista completa de apps.
- **Busca automática na rede Wi-Fi** para encontrar o IP do Fire Stick.

---

## Como gerar o `.ipa` grátis SEM Mac (GitHub Actions)

1. Crie um repositório no [GitHub](https://github.com/new) (pode ser privado ou público).
2. Envie o conteúdo desta pasta `ios-native/` para a raiz do repositório:
   ```powershell
   cd c:\Users\Bruno\Desktop\firestick\ios-native
   git init
   git add .
   git commit -m "Fire Remote iOS nativo"
   git branch -M main
   git remote add origin https://github.com/SEU_USUARIO/fire-remote-ios.git
   git push -u origin main
   ```
3. No GitHub, abra a aba **Actions** → clique no workflow **Build iOS IPA (Sem Mac)** (ele inicia automaticamente).
4. Quando ficar verde (~2 min), desça até **Artifacts** e baixe **`FireRemote-IPA`** (dentro do zip está o **`FireRemote.ipa`**).

---

## Como instalar `FireRemote.ipa` no iPhone (pelo Windows)

### Opção A — Sideloadly (mais rápido)
1. Baixe o **Sideloadly** para Windows em https://sideloadly.io/
2. Conecte o iPhone no PC via cabo USB (e clique em *Confiar* no iPhone).
3. Arraste o arquivo **`FireRemote.ipa`** para dentro do Sideloadly, coloque seu Apple ID e clique em **Start**.
4. No iPhone, vá em **Ajustes → Geral → Gestão de VPN e Dispositivo**, toque no seu Apple ID e clique em **Confiar**.
5. Abra o **Fire Remote** no iPhone, permita o acesso à **Rede Local** quando o iOS perguntar, e conecte no Fire Stick!

### Opção B — AltStore (renova automaticamente pelo Wi-Fi)
1. Instale o **AltServer** no Windows (https://altstore.io/) e o **AltStore** no iPhone.
2. Envie o `FireRemote.ipa` para o iPhone (via iCloud Drive / WhatsApp / AirDrop) e abra com o **AltStore**.

*(Com conta Apple gratuita, o iOS exige revalidar o app a cada 7 dias — o AltStore faz isso automaticamente quando o PC e o iPhone estão no mesmo Wi-Fi.)*
