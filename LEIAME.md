# Cinema Camera (app para iPhone)

Câmera de cinema para iPhone, feita em Swift com AVFoundation. Os controles manuais são reais: o app usa as mesmas funções que os apps profissionais da App Store.

## O que o app faz

**Formato**
- 4K, 1080p e 720p, a 24, 25, 30, 60 ou 120 qps. Só aparecem as combinações que a lente grava de verdade.
- Codec HEVC ou H.264, taxa de bits automática ou escolhida.
- Estabilização desligada, padrão, cinema ou cinema estendida.

**Exposição**
- ISO e obturador manuais, com o obturador em 1/x ou em graus (botão 180°).
- Compensação, travar exposição e tocar na imagem para expor.

**Foco**
- AF-C, AF-S (toque para focar) e foco manual por régua.
- Focus peaking em quatro cores, com cinco níveis de sensibilidade.

**Balanço de branco**
- Automático, Kelvin manual (2000–10000), tint e presets: tungstênio, fluorescente, luz do dia, nublado e sombra.

**Lentes e zoom**
- Troca entre 0,5×, 1× e a frontal.
- Zoom por régua ou com dois dedos.

**Monitor**
- Zebra com limite ajustável e histograma.
- 18 guias de enquadramento, de 2.76:1 a 9:16, mais uma proporção personalizada.
- Segunda guia tracejada, grade (terços, áurea, quartos, diagonais, cruz) e áreas seguras.

**Looks**
- 8 looks de cinema e importação de LUT `.cube`.
- Ficam só no monitor ou vão para o arquivo, como você escolher.

**Áudio**
- Escolha do microfone, incluindo externos.
- Ganho, quando o microfone permite, e estéreo no microfone do iPhone.
- Medidor em dB com aviso de CLIP e qualidade AAC de 128 a 320 kbps.

**Gravação**
- Pausa, contagem regressiva e gravação programada.
- Nome de rolo e clipe (A001_C001).
- O arquivo é salvo em pedaços de 1 s: se o app fechar no meio, o clipe é recuperado ao abrir de novo.
- Avisos de quadros perdidos, de calor e de espaço.

**Biblioteca**
- Assistir, ver a ficha técnica, renomear e excluir.
- Compartilhar e salvar na Fotos.
- Exportar uma cópia com recorte de proporção e/ou look.
- Os clipes também aparecem no app Arquivos.

## O que o iPhone 16 não tem (e por isso não aparece)

- **Apple Log, ProRes e RAW**: o iPhone 16 não tem. Esses formatos existem só nos modelos Pro.
- **Teleobjetiva**: não existe no iPhone 16. O zoom acima de 2× é digital.

## Como instalar no iPhone (com o PC Windows)

Você não precisa de Mac nem de conta paga da Apple.

1. **GitHub compila o app.** A cada envio de código, o GitHub roda o arquivo `.github/workflows/compilar.yml` num Mac na nuvem. O resultado, `CinemaCamera.ipa`, fica na aba **Actions** do repositório, em *Artifacts*.
2. **Sideloadly instala o app.** Baixe em https://sideloadly.io e instale também o **iTunes** da Apple (versão do site da Apple, não a da Microsoft Store). Com o iPhone ligado no PC pelo cabo:
   - abra o Sideloadly;
   - arraste o `CinemaCamera.ipa`;
   - entre com o seu Apple ID;
   - clique em **Start**.
3. **Liberar no iPhone.** Na primeira vez:
   - em Ajustes > Privacidade e Segurança, ligue o **Modo de Desenvolvedor**;
   - depois, em Ajustes > Geral > VPN e Gerenciamento de Dispositivo, toque em **Confiar** no seu Apple ID.
4. **A cada 7 dias.** Com Apple ID gratuito, o app para de abrir depois de 7 dias. Abra o Sideloadly e instale de novo. Os clipes não se perdem.

## Estrutura

```
project.yml              projeto (o XcodeGen gera o .xcodeproj no Mac do GitHub)
Sources/App              entrada do app, tema, preferências, lógica principal
Sources/Camera           CameraEngine: lentes, formatos, controles manuais, rotação
Sources/Recording        Recorder: gravação com AVAssetWriter em fragmentos
Sources/Monitor          monitor em Metal (look, zebra, peaking) e guias
Sources/Color            looks e leitor de .cube
Sources/Audio            microfone, ganho, estéreo, medidor
Sources/Library          biblioteca, Fotos, exportação
Sources/UI               telas
Resources                ícone
```
