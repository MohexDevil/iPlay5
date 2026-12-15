# Investigação do Remote Play pela PSN

## Evidência da Build 25

O relato informa `increment=0`, `random=no`, `probe sockets=0` e `datagrams received=0` nas duas negociações de CTRL, inclusive com `Forced port guessing: on` na segunda. O log integral do aparelho não acompanhou o relato. O resumo da Build 26 confirma a combinação dos indicadores. [Notas da Build 26](https://github.com/MohexDevil/iPlay5/blob/9a49e349fc12941c3209a390c838f2e4e758b804/docs/connection.md#build-26-actual-forced-probe-fallback)

- **Amostragem STUN.** `increment=0, random=no` pode significar que os destinos STUN observados receberam o mesmo mapeamento. Uma amostra insuficiente também pode produzir esse resultado. A observação diz respeito à alocação vista pelos servidores STUN e deixa em aberto o comportamento do filtro UDP na rota até o PS5.
- **Construção do OFFER.** A Build 25 ligava a opção de recuperação ao criar a segunda sessão PSN. Com incremento zero e porta STUN igual à porta local, o Chiaki-ng eliminava o candidato STUN duplicado e pulava o ramo `else if (force_port_guessing)`. Também havia caminhos de alocação previsível que mantinham `random=no` com a opção ligada.
- **Verificação de candidatos.** O pool de sockets adicionais era aberto somente com `stun_random_allocation=true`. `probe sockets=0` neste caminho é consequência direta do estado da negociação. O socket primário ainda era usado. `datagrams received=0` indica que nenhum datagrama foi lido durante a verificação dos candidatos. A origem da falta de tráfego na rota do PS5 precisa de evidência do aparelho ou de um teste com o console.
- **CTRL e RUDP.** A falha descrita ocorre na abertura do caminho UDP de controle. O componente de registro e a troca inicial de mensagens da sessão sobre RUDP entram após a conclusão dessa fase. A abertura de DATA e a negociação Takion ocorrem mais adiante. [Seleção de candidatos no Chiaki-ng](https://github.com/streetpea/chiaki-ng/blob/43728af2e639fecb8a7af1cd68c29820a40de973/lib/src/remote/holepunch.c)
- **Recuperação no app.** A tentativa adicional de 0,8 segundo no Swift dependia de um evento de encerramento da sessão nativa. Se as duas estratégias falhassem na abertura UDP de CTRL, `ck_session_create_psn` retornava antes de registrar o callback de eventos e a interface encerrava a conexão naquele ponto. [StreamSession da Build 25](https://github.com/MohexDevil/iPlay5/blob/0baee3e8341918605cfc5a78c3e351ce44163f58/App/Streaming/StreamSession.swift) · [Bridge da Build 25](https://github.com/MohexDevil/iPlay5/blob/0baee3e8341918605cfc5a78c3e351ce44163f58/ChiakiKit/src/ck_bridge.c)

## Revisão da Build 26

A Build 26 passou a verificar o resultado de `send_offer`, eliminou uma consulta HTTP diagnóstica do intervalo entre o ACK e a primeira verificação UDP e registrou a preservação da porta. O ajuste de sondagem é chamado dentro do ramo de um mapeamento STUN IPv4 válido. Ele altera `stun_random_allocation` e grava `increment=1` quando o valor medido é zero. Isso aciona o ramo existente de estimativa e o pool quando existe um mapeamento. O caso de STUN indisponível continua fora do alcance dessa alteração. O teste adicionado verifica a mutação dessas duas variáveis e usa loopback para a análise das respostas STUN. A abertura dos sockets de sondagem, o OFFER serializado e o tráfego até um PS5 ficam fora desse teste. [Diff da Build 26](https://github.com/MohexDevil/iPlay5/commit/9a49e349fc12941c3209a390c838f2e4e758b804)

O código-base ainda podia perder sockets válidos quando falhas deixavam posições vazias no pool. O laço usava o número de sockets válidos como limite para percorrer um vetor que mantinha suas posições originais. As sondagens também saíam inicialmente com TTL 2, o que pode esgotar o pacote antes de ele alcançar a segunda camada de NAT ou a rota internacional. Uma resposta recebida no socket extra fazia o código aumentar o TTL, mas o início do tráfego continuava dependendo da topologia. [Pool de sondagem no Chiaki-ng](https://github.com/streetpea/chiaki-ng/blob/43728af2e639fecb8a7af1cd68c29820a40de973/lib/src/remote/holepunch.c#L4118)

## iOS e implementações de referência

- **IPv4 e interfaces.** Os sockets de oferta usam endereços curinga e a interface é escolhida pelo kernel no envio. A construção do candidato LOCAL no Chiaki-ng anterior escolhia o primeiro IPv4 não loopback com interface ativa em `getifaddrs`. Em um iPhone com interfaces simultâneas, essa ordem pode indicar um endereço diferente da rota efetivamente usada. A varredura `en`/`bridge` do iPlay5 se aplica à descoberta LAN.
- **UPnP e multicast.** O SSDP usa multicast para procurar o gateway. No iOS, a permissão de rede local e o entitlement de multicast são controles distintos. O projeto declara `NSLocalNetworkUsageDescription`, enquanto a instalação por SideStore pode não ter o entitlement especial. A disponibilidade de UPnP fica sujeita a essas condições e ao roteador. [Apple TN3179](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy)
- **IPv6.** O Chiaki-ng fixava `ENABLE_IPV6=false` para ofertas PSN, embora o código ainda abrisse inicialmente um socket IPv6 e pudesse encerrar uma oferta IPv4 por falha nessa abertura ou no `bind`. O caminho STUN IPv4 original usa `AF_INET` na resolução e precisa de um caminho IPv4 utilizável. Em uma rede somente IPv6, a presença de DNS64 por si só não torna um endereço literal IPv4 alcançável num socket `AF_INET`. A Apple orienta usar resolução independente de família e tratar endereços obtidos dinamicamente no caminho DNS64/NAT64. [Apple, Supporting IPv6 DNS64/NAT64 Networks](https://developer.apple.com/library/archive/documentation/NetworkingInternetWeb/Conceptual/NetworkingOverview/UnderstandingandPreparingfortheIPv6Transition/UnderstandingandPreparingfortheIPv6Transition.html)
- **Chiaki-ng.** O submódulo aponta para `43728af2e639fecb8a7af1cd68c29820a40de973`, HEAD de `main` na consulta de 15 de dezembro de 2026, cinco commits após `v1.10.1`. O transporte do iPlay5 aplica patches locais sobre esse código. A documentação upstream descreve a troca de candidatos via PSN e o caminho de mídia direto por UDP, com limitações dependendo do NAT. [Chiaki-ng main](https://github.com/streetpea/chiaki-ng/commit/43728af2e639fecb8a7af1cd68c29820a40de973) · [Guia upstream de conexão](https://streetpea.github.io/chiaki-ng/setup/remoteconnection/)
- **P5M-mac.** O fork aberto `699b5798dff5c623d4b750f05648a7a5ac57f595` aproveita a criação da sessão PSN para sobrepor a descoberta UPnP, prioriza servidores STUN conhecidos e trata falhas transitórias de leitura no UDP conectado dentro do orçamento de RUDP existente. O algoritmo de candidatos e a restrição de IPv6 permanecem os mesmos do Chiaki-ng examinado. [Holepunch do P5M](https://github.com/beecrepaldi-afk/P5M-mac/blob/699b5798dff5c623d4b750f05648a7a5ac57f595/lib/src/remote/holepunch.c) · [RUDP do P5M](https://github.com/beecrepaldi-afk/P5M-mac/blob/699b5798dff5c623d4b750f05648a7a5ac57f595/lib/src/remote/rudp.c)
- **Pylux/Ludelo e Chiaki 4 iOS.** Pylux tem uma versão do holepunch baseada em Chiaki-ng, com `select`, estimativa adaptativa e ofertas IPv6 desativadas. A versão de Chiaki 4 iOS analisada usa adição manual de hosts e registra problemas de entitlement na descoberta, sem implementação comparável de negociação PSN. [Holepunch do Pylux](https://github.com/bornicho1982/Ludelo/blob/d624a79e957238c2ef8e6d180a5013fff5e62130/lib/src/remote/holepunch.c) · [Chiaki 4 iOS](https://github.com/Teuns/Chiaki-4-iOS/tree/19620cbafa1fe2e0ec75dd6c1684abe2388c4fb4)
- **PyRemotePlay.** O cliente aberto `a127422c2599034ec4428919bbaf8b4db278cd75` usa OAuth para obter o ID PSN e aceita o endereço do console diretamente. Essa implementação oferece uma referência independente para registro e conexão direta. O código analisado não implementa a troca de candidatos pela PSN. O sucesso de PS Remote Play oficial, PxPlay e Asobi informado pelo usuário demonstra que esses clientes encontraram uma rota no cenário relatado. A API, a lista de candidatos e o transporte escolhido por esses clientes naquele cenário não estão disponíveis no relato. [PyRemotePlay](https://github.com/ktnrg45/pyremoteplay/tree/a127422c2599034ec4428919bbaf8b4db278cd75)

## Histórico das Builds 1 a 26

O histórico Git continha 199 commits alcançáveis até `9a49e34`. A tabela usa a numeração das execuções de **Build PSN IPA** na branch `psn-remote-play`, inclusive nos commits cujo título omite o número. A tag da Build 6 aponta para `86e2fc7`. A IPA de prévia foi publicada na Release associada à tag. [Execuções do workflow](https://github.com/MohexDevil/iPlay5/actions/workflows/build-psn-ipa.yml?query=branch%3Apsn-remote-play) · [Prévia Build 6](https://github.com/MohexDevil/iPlay5/releases/tag/psn-0.14.6-build6)

| Build | Commit | Mudanças até a execução |
| --- | --- | --- |
| 1 | `9ca0217` | Empacotamento PSN e verificação no Actions. A sequência anterior integrou OAuth e Keychain, descoberta, holepunch/RUDP, cancelamento, HMAC de registro e chave binária. |
| 2 | `f86ee50` | Log disponível após desconexão e verificação do núcleo empacotado. Inclui a codificação hexadecimal da chave e a rejeição de mapeamentos WAN impróprios em commits intermediários. |
| 3 | `7c9e3e5` | Diagnósticos do handshake de mídia. O commit anterior deferiu a troca de stream até DATA estar pronto. |
| 4 | `aaaf546` | Recuperação quando a resposta HTTP do comando de início do PS5 se perde. O teste nativo falhou antes da compilação da IPA. |
| 5 | `520d51e` | Teste de timeout de início tornou-se determinístico no macOS. |
| 6 | `86e2fc7` | Rotação automática para paisagem durante a transmissão e testes de orientação. |
| 7 | `fc2e5c3` | Ajuste de paisagem no iPad em `1c63d62`, com simuladores separados de iPhone e iPad. |
| 8 | `4933194` | Telemetria de passes MetalFX concluídos e preferência por estéreo no AirPods. |
| 9 | `ff89091` | Mudanças em renderização, áudio, opções e métricas em seis commits da Build 9, seguidas pelos guias de áudio e imagem. |
| 10 | `0195c6a` | Perfis de latência, fila de renderização limitada e métricas de apresentação. |
| 11 | `4387345` | STUN adaptativo com uma sessão nova para recuperação após `HOST_UNREACH` ou `TIMEOUT` no CTRL. |
| 12 | `2608f4d` | Recuperação de CTRL sem descoberta UPnP e diagnóstico de alocação STUN. |
| 13 | `e0f3bfe` | Perfil 4K de baixa latência com FG opcional e fila limitada. |
| 14 | `7cf68e8` | Escala em pixels nativos, recorte antes de ampliar e política de baixa latência comum. |
| 15 | `77e4f03` | Despertar PSN independente, atualização de estado e ganho de áudio com música simultânea. |
| 16 | `8f0fefc` | Prioridade de rede reversível, teto de bitrate no perfil e renderização com fila curta. |
| 17 | `06584f3` | Preservação da qualidade escolhida no perfil de latência, com orçamento de interpolação. |
| 18 | `8c7c282` | Cadência adaptativa de FG, ajuste automático da taxa de atualização e tempos de GPU opcionais. |
| 19 | `6a2a6f2` | Smooth Network separado dos perfis de latência. |
| 20 | `c456279` | Preservação de FG e qualidade com smoothing adaptativo limitado. |
| 21 | `37b2c95` | Correção do inicializador Swift de `FramePacer`, cache do núcleo PSN e CI direcionada. O workflow falhou sem iniciar jobs. |
| 22 | `a86fd84` | Corrigiu o YAML do workflow após a alteração de cache. |
| 23 | `4ac8a5f` | Caminho rápido STUN-only antes de dois fallbacks, permitindo três sessões completas. |
| 24 | `e9209ed` | Latência automática com feedback de rede e renderização, preservando as opções de qualidade. |
| 25 | `0baee3e` | Voltou a duas estratégias nativas, expôs a fase atual, reteve logs entre tentativas e mediu FPS de apresentação. |
| 26 | `9a49e34` | Ativou a sondagem forçada quando existe mapeamento STUN, verificou o envio da oferta e retirou um GET diagnóstico. |

## Correções após a Build 26

- A oferta mantém o mapeamento STUN observado. A sondagem adicional usa uma política independente do incremento medido. O teste usa o construtor de OFFER e a seleção de candidatos do app para verificar porta preservada, quatro sockets auxiliares reais, descarte de um datagrama estranho e escolha do socket auxiliar pelo par.
- A amostragem STUN de CTRL usa lotes e compara transações e origens. O incremento tem sinal, e um padrão irregular fica registrado como aleatório. As rotas auxiliares usam o limite de saltos padrão do sistema e enviam um pacote inicial por socket. Com muitos candidatos remotos, as sondas são distribuídas entre as rotas anunciadas.
- A negociação evita consultas HTTP diagnósticas ao estado da sessão. A transferência do socket para CTRL e DATA preserva o primeiro pacote do protocolo seguinte. O RUDP tolera datagramas fora da troca em curso dentro do prazo existente e sincroniza a confirmação e o encerramento da fila de envio.
- A apresentação de vídeo reconhece a repetição de quadros mesmo quando o renderer está ocupado, recupera quadros quando possível e deixa o Frame Generation interpolar enquanto um quadro já concluído aguarda a apresentação. A seleção de MetalFX vale para quadros reais e gerados.

## Resultados de regressão

- As seis suítes nativas de `scripts/test-psn-native.sh` passaram em Linux. Cobrem início de sessão, registro, STUN, candidatos UDP, handoff e CTRL/RUDP até a negociação de mídia. Os testes Swift de apresentação e de perfis de internet passaram no macOS na [execução 28](https://github.com/MohexDevil/iPlay5/actions/runs/49438670275). O Xcode gerou o IPA nessa execução, mas a ordem dos argumentos de `lipo` impediu a verificação antes da publicação. O workflow corrigido verifica a arquitetura arm64 do executável.
- Reproduzimos uma perda de confirmação quando o PS5 simulado envia uma solicitação no socket auxiliar, envia outra no principal e confirma apenas o auxiliar. A versão anterior lembrava somente a última solicitação respondida e esperava outra no auxiliar. O novo teste falhou antes do ajuste e passou 100 vezes seguidas em loopback após o ajuste. Cada par de socket local e endereço remoto guarda a própria confirmação. Uma falha de envio de sonda recíproca deixa os demais caminhos disponíveis.
- O botão [Test speed and optimise](connection.md#test-speed-and-optimise) reserva pelo menos 25% da taxa medida para variação e tráfego adicional. Os testes de perfil incluem 5 Mbps (540p30 a 3 Mbps) e 900 Mbps (1080p60 a 200 Mbps). A medição usa a rota até a Cloudflare e não mede o upload do console.
- Para validar o caso de 60 FPS de vídeo com 30 quadros distintos por segundo, registre em aparelho os FPS do stream, os quadros reais e interpolados apresentados, o tempo de GPU e o intervalo de apresentação na mesma cena. Compare com Frame Generation ligado e desligado, mantendo resolução, bitrate, MetalFX e taxa da tela iguais.

## Alcance da validação

Testes de loopback exercitam os pacotes e a lógica de transporte de forma reproduzível. A compilação e o empacotamento verificam o código para o destino iOS. O sucesso em um PS5 por Wi-Fi externo, 4G, 5G, CGNAT, rede corporativa, hotel ou rota internacional exige um teste real naquela rede. A mesma distinção vale para a cadência de frames em iPhone e iPad, onde a fila de apresentação, o compositor e o orçamento de GPU variam conforme o aparelho.

O transporte analisado depende de um caminho UDP entre as pontas. Políticas de rede que bloqueiam UDP e combinações de NAT sem candidato alcançável podem impedir esse caminho. A latência de rotas internacionais continua incluindo o tempo físico de propagação e as filas dos provedores. [Limitações documentadas pelo Chiaki-ng](https://streetpea.github.io/chiaki-ng/setup/remoteconnection/#remote-connection-via-psn)
