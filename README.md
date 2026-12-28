<h1 align="center">Eclipse Windows (Portátil)</h1>

<p align="center">
  <strong>Cliente desktop portátil de streaming de jogos da família Eclipse — visual próprio Obsidian/Cyan/Amber, overlay em vidro, PyroWave, HDR10, VRR e Teste de Rede UDP 48100</strong>
</p>

<p align="center">
  <a href="https://github.com/shad0w77-code/eclipse-windows/releases/latest">
    <img src="https://img.shields.io/github/v/release/shad0w77-code/eclipse-windows?color=22D3EE&label=release&style=flat-square" alt="Release" />
  </a>
  <img src="https://img.shields.io/badge/plataforma-Windows%20x64%20Port%C3%A1til-0B1220?style=flat-square" alt="Windows x64 Portátil" />
  <a href="LICENSE.txt">
    <img src="https://img.shields.io/badge/licen%C3%A7a-GPL--3.0-97C459?style=flat-square" alt="Licença GPL-3.0" />
  </a>
</p>

---

## Recursos

- **Interface 100% própria (`EclipseShell.qml`):** paleta **Obsidian + Cyan + Amber** alinhada ao [Eclipse Android](https://github.com/shad0w77-code/eclipse), [Eclipse PS5](https://github.com/shad0w77-code/eclipse-ps5) e [Solaris](https://github.com/shad0w77-code/solaris), com 5 abas (**Início**, **Biblioteca**, **Qualidade**, **Teste de Rede** e **Overlay HUD**).
- **Overlay HUD translúcido em vidro:**
  - **Compacto (`680×40`):** sempre centralizado horizontalmente no topo (D3D11, Vulkan/libplacebo, DXVA2 e SDL).
  - **Detalhado (`540×212`):** 4 cartões de telemetria + curva suave de frametime dos últimos 30 s.
  - **Mínimo (`236×40` / `278×40` HDR):** pílula discreta no canto superior esquerdo.
  - Escala automática **2× em telas 4K**.
- **Teste de Rede UDP `48100` integrado:** compatível direto com o helper do **Solaris** para medir latência, perda e banda real em Mbps.
- **Codecs e recursos modernos:** suporte a **PyroWave**, **H.264**, **HEVC**, **AV1**, **HDR10**, **VRR**, ajuste automático de resolução/Hz do monitor e **DualSense**.
- **Modo portátil (`portable.dat`):** configurações, chaves e logs ficam salvos dentro da própria pasta do app — basta extrair o `.zip` e abrir `Eclipse.exe`, sem instalador.

## Como usar

1. Baixe **`EclipsePortable-x64-1.0.zip`** na [última Release](https://github.com/shad0w77-code/eclipse-windows/releases/latest).
2. Extraia em qualquer pasta e execute **`Eclipse.exe`**.
3. O Eclipse descobre o host **Solaris** / **Apollo** / **Sunshine** na rede local automaticamente (ou clique em **+ Adicionar PC** para informar o IPv4 diretamente, útil se o host estiver com VPN/Tailscale ativo).
4. Clique em **Parear com PIN** e autorize o PIN no painel web do host.

## Atalhos durante o streaming

| Atalho | Ação |
| :---: | :--- |
| `Ctrl + Alt + Shift + S` | Ciclar overlay: Desligado → Compacto → Detalhado → Mínimo |
| `Select/Share + L1 + R1 + X/□` | Ciclar overlay pelo controle |
| `Ctrl + Alt + Shift + F` | Ligar/desligar gráfico clássico de frametime |
| `Ctrl + Alt + Shift + Q` | Encerrar streaming |

## Compilação local (Windows)

Baseado em [alantian/moonlight-qt](https://github.com/alantian/moonlight-qt) (branch `vibe`). Requer Visual Studio 2022 Build Tools, Qt `6.12.x` (`msvc2022_64`) e as dependências `moonlight-qt-deps` em `libs/windows`.

## Créditos e Licença

- Desenvolvido sobre [alantian/moonlight-qt](https://github.com/alantian/moonlight-qt) e [moonlight-stream/moonlight-qt](https://github.com/moonlight-stream/moonlight-qt).
- Licenciado sob **GPL-3.0** — veja [LICENSE.txt](LICENSE.txt).
