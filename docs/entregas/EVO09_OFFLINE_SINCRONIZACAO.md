# EVO-09 integrado — consulta offline e contribuições

## Identificação

- Data: 29/12/2026, PC 2, Windows, homologação Web/Chrome.
- Branch: `feat/evo09-offline-sincronizacao`.
- Base: `origin/develop`, `1dbf31a`.
- Worktree efetiva: `C:/Users/User/acessoja-app.worktrees/acessoja-evo-09-integrado-consulta-offline-rascu` (criada pelo host; não é a pasta sugerida inicialmente).
- Flutter: SDK 3.47.4 instalado pelo FVM, correspondente à configuração do projeto.
- Python: ambiente de desenvolvimento existente `C:/Users/User/acessoja-app/.venv/Scripts/python.exe`.
- Banco: cópia SQLite local **dentro desta worktree**, conferida por `settings.DATABASES`. As migrations da base foram aplicadas somente nessa cópia.
- Sem commit, push, merge ou reset. Alterações locais do checkout principal preservadas.

**Estado de validação:** fechamento automatizado aprovado, build Web disponível para homologação humana. Chrome real validado automaticamente; Android físico e acessibilidade/usabilidade humanas permanecem pendentes, conforme evidências abaixo.

## Arquitetura reutilizada

Não foi criado outro índice municipal, endpoint de contribuição, banco Django ou aba principal. O [índice público existente](../../frontend/lib/services/map_index_repository.dart), o [cache de áreas OSM existente](../../frontend/lib/services/discovery_controller.dart), [PlacesService](../../frontend/lib/services/places_service.dart), [favoritos](../../frontend/lib/services/favorites_service.dart) e o [editor existente](../../frontend/lib/models/review_draft_controller.dart) continuam sendo os pontos de integração.

O [repositório do dispositivo](../../frontend/lib/services/offline_repository.dart) guarda projeções mínimas consultadas e documentos privados. O armazenamento público usa a dependência `shared_preferences` já existente; o privado usa `flutter_secure_storage`, também existente. As escritas públicas e privadas têm ordenação separada, sem bloquear a limpeza da conta por uma leitura pública pendente. Tokens continuam exclusivamente no mecanismo de sessão; não entram em fichas, buscas, rascunhos nem no service worker.

A [fila textual](../../frontend/lib/services/offline_contributions.dart) reutiliza `ContributionService.saveReview`, o `operation_id`, a revisão esperada e os [recibos duráveis do Django](../../modal_avaliacao/operations.py). Não foi necessário mudar modelos ou migrations. Repetir a mesma operação mantém o mesmo corpo e identificador; um resultado incerto não pode ser editado silenciosamente.

### Políticas de retenção e identidade

| Conteúdo | Limite | Expiração/descarte |
|---|---|---|
| Fichas/projeções e consultas públicas | 160 entradas, até 2 MiB no documento | TTL lógico de 30 dias; descarte das entradas mais antigas ao exceder o orçamento; registros expirados não são servidos e são eliminados na próxima escrita |
| Índice público existente | 5.000 locais e 4 MiB | 30 dias; incompatibilidade, corrupção e expiração invalidam a cópia; versão/ETag preservados |
| Áreas OSM existentes | 6 áreas | Mantém os prazos do provedor e os limites preexistentes de frescor/validade, normalmente 300/900 segundos; não transforma resultado transitório em cobertura permanente |
| Favoritos privados | Até 30 páginas consultadas | 30 dias; vinculados à conta; logout/troca de conta apagam o documento privado |
| Rascunhos e recibos locais | 100 operações; documento privado total até 2 MiB | Não apaga rascunho por idade; descarte explícito, logout ou troca de conta. Recibos enviados também ocupam esse orçamento |

São limites da aplicação, não reserva garantida de quota do navegador/Android. Falha ao persistir um rascunho impede informar que ele foi salvo. Falha no cache público não elimina uma resposta online válida. A quota efetiva pode ser menor, especialmente em modo privado.

IDs internos, `external_id` OSM e `catalog_id` não são intercambiáveis. Vínculos `linked_local` são preservados. Consultas salvas têm identidade exata de área, texto e filtros; busca adicional nas fichas salvas exige uma área explícita e aplica os filtros existentes somente aos campos persistidos. O índice municipal continua usando seu mecanismo local existente. Resultados locais são incompletos, não uma afirmação de cobertura total.

Consultas personalizadas não são persistidas em armazenamento público. Não são criadas notas, avaliações, recursos de acessibilidade, coordenadas do usuário ou distâncias ausentes. A projeção mínima não copia avaliações privadas nem pontuação pessoal. Respostas iniciadas antes de uma resposta já gravada não substituem essa cópia mais recente. Os controllers mantêm suas proteções de geração para a tela.

## Fluxos de interface e recuperação

- Fichas salvas exibem **“Informações salvas — podem estar desatualizadas”**, fonte, instante da cópia e atualização da fonte quando disponível.
- Um link sem ficha disponível explica que é necessário abrir o local online antes de consultá-lo posteriormente.
- HTTP 429/503/504, timeout, falha de transporte, resultado vazio e informação salva têm tratamentos distintos. Resultado salvo não vira resultado online completo.
- No Web, `navigator.onLine` fornece um indício explícito de offline. Com interface ativa e falha de transporte, a mensagem indica indisponibilidade do serviço. No Android, uma falha HTTP isolada **não comprova** ausência global de internet; a mensagem pede verificar a rede, sem inventar um diagnóstico.
- A consulta útil permanece durante atualização. A recuperação usa os controllers e o debounce existentes, cooldown, `Retry-After`, coalescência de consultas iguais e o botão de nova tentativa. O evento `online` do navegador solicita recuperação sem ignorar cooldown.
- Pendências são acessadas pelo botão com contagem na área **Avaliar e contribuir**. Não foi adicionada aba principal.
- O editor pode salvar texto e respostas V3 elegíveis como rascunho ou como aguardando conexão. Rascunhos ainda incompletos podem ser salvos; envio continua sujeito à validação do servidor.
- Estados: rascunho, aguardando conexão, enviando, enviado, falha recuperável e precisa de revisão. A UI não concede pontos nem declara publicação antes da resposta do servidor.
- Edição de um item ainda não tentado pausa sua participação na fila. Itens incertos precisam ser reconciliados; conflitos mantêm o original e permitem preparar outra revisão explicitamente, com nova operação e revisão remota atual.
- Descartar a cópia local **não desfaz** uma operação já confirmada no servidor.

### Respostas de sincronização

| Resposta | Conduta |
|---|---|
| 401 | Suspende envio e exige sessão válida; preserva o documento protegido para reautenticação na mesma conta |
| 403 | Sem permissão; item precisa de revisão, não entra em repetição automática |
| 409 | Preserva corpo local/original e versão remota quando consultável; revisão explícita, sem sobrescrita silenciosa |
| 400/404/410/413 | Correção, remoção ou elegibilidade requerem revisão |
| 429 | Mantém operação e respeita `Retry-After`, inclusive data HTTP |
| 5xx/timeout/interrupção | Mantém corpo/id; retentativa com backoff; a mesma operação é reconhecida pelos recibos existentes |

Sessão é validada pelo endpoint de perfil antes do lote; o usuário efetivo deve corresponder ao proprietário. Há nova verificação de sessão após persistir e antes de despachar. Logout explícito elimina dados privados. Reautenticação validada preserva somente a mesma conta; a vinculação de outro proprietário apaga a cópia anterior.

Fotos, denúncias, moderação, rotas e alterações sensíveis **não** são automaticamente enfileiradas. Relatos rápidos independentes mantêm o fluxo existente online; a fila desta entrega é de avaliação textual/questionário V3 do editor. O fluxo de fotos já existente não é convertido em upload offline automático.

## Web e Android: diferenças reais

| Aspecto | Chrome/Web | Android |
|---|---|---|
| Dados públicos | Persistência por origem/perfil do navegador; limpeza dos dados do site remove o cache | Preferências da instalação; limpeza de dados/desinstalação remove a cópia |
| Documento privado | WebCrypto do plugin existente, limitado à origem e ao perfil; não equivale ao keystore de um dispositivo, nem protege de código comprometido na própria origem | Armazenamento protegido pelo plugin nativo/keystore, sujeito ao funcionamento da plataforma |
| Reabertura sem rede | Exige build de release preparado e shell instalado previamente; não vale para `flutter run -d web-server` nem para primeira visita offline | O executável está instalado; dados disponíveis dependem de consultas/gravações anteriores |
| Segundo plano | Timers podem ser suspensos/throttled e a aba fechada não sincroniza | Não foi adicionado WorkManager/serviço persistente; processo suspenso/encerrado não garante execução |
| Retomada | Timer de recuperação enquanto a aplicação está aberta, evento `online` e reenvio manual | Retomada com aplicação aberta e reenvio manual; não há promessa de execução garantida em background |

O [shell Web](../../scripts/prepare_offline_web.py) armazena **somente arquivos estáticos do build**, com versão própria. Não intercepta APIs, credenciais, tiles, rotas ou uploads. O renderer CanvasKit é servido junto do build, sem dependência de CDN. Não há download massivo de tiles ou roteamento offline.

## Execução no PC 2

PowerShell, a partir da raiz desta worktree:

```powershell
$evoPython = 'C:/Users/User/acessoja-app/.venv/Scripts/python.exe'
$evoFlutter = 'C:/Users/User/fvm/versions/3.47.4/bin/flutter.bat'
$env:CORS_ALLOWED_ORIGINS = 'http://localhost:8089'
$env:CSRF_TRUSTED_ORIGINS = 'http://localhost:8089'
$env:DEBUG = 'True'
& $evoPython manage.py runserver 127.0.0.1:8019 --noreload
```

Em outro terminal, para compilar/preparar e servir:

```powershell
$evoPython = 'C:/Users/User/acessoja-app/.venv/Scripts/python.exe'
$evoFlutter = 'C:/Users/User/fvm/versions/3.47.4/bin/flutter.bat'
Push-Location frontend
& $evoFlutter build web --no-pub --no-wasm-dry-run --no-web-resources-cdn --dart-define=API_BASE_URL=http://localhost:8019
Pop-Location
& $evoPython scripts/prepare_offline_web.py
& $evoPython scripts/serve_evo09.py
```

Chrome: **http://localhost:8089/**. API: **http://localhost:8019/**. Para reiniciar sem recompilar, interrompa os dois servidores com Ctrl+C e repita apenas os dois comandos de execução. O servidor da porta 8088 de outra worktree não foi substituído.

Não copie a configuração de banco do checkout principal sem conferir o caminho efetivo. A cópia desta entrega usa `db.sqlite3` na raiz da worktree. O catálogo público existente foi conferido: 423 registros OSM. Conta de teste criada somente nesse banco local: `evo09.pc2`.

### Roteiro de homologação Chrome

1. Abra online, aguarde o service worker ficar **activated** em DevTools → Application → Service Workers e consulte uma ficha. Abra os favoritos e salve um rascunho pelo editor de um local interno confirmado.
2. DevTools → Network → **Offline**. Confirme aviso, fonte/data, ficha, favoritos e rascunho não publicado. Compare uma ficha nunca carregada.
3. Recarregue a página e reabra a mesma origem/perfil. A aplicação estática e os dados previamente persistidos devem continuar acessíveis. Não limpe Storage/Service Workers durante esse teste.
4. Aplique área/filtros/texto. Não deve aparecer um local de outra área como resultado atual. A informação salva pode ser incompleta.
5. Volte para Online. Use nova tentativa após o cooldown e confira a fila. Interrompa/reenvie uma operação sem editar seu corpo: não deve duplicar avaliação ou pontos.
6. Teste expiração de sessão, reentrada na mesma conta, logout e outra conta. Dados privados de A não devem aparecer nem ser enviados por B.
7. Em conflito, consulte as duas versões e prepare uma revisão explicitamente; não use retry automático como resolução.

## Rastreabilidade dos cinco cards

| Card | Implementação principal | Evidência automatizada correspondente |
|---|---|---|
| [P1 EVO-09A](https://trello.com/c/QauerDyo) | Projeções consultadas, índice público reutilizado, favoritos protegidos, fonte/data, TTL/orçamentos, identidade e filtros | [EVO-09](../../frontend/test/evo09_offline_test.dart): reinício, TTL/versão/limites, namespaces, área/filtros, logout/conta; [índice](../../frontend/test/map_index_repository_test.dart); regressões de fichas/favoritos/descoberta |
| [P1 EVO-09B](https://trello.com/c/FeiQLLrW) | Rascunho privado do editor, fila e contagem, operação/revisão persistidas antes do envio, sessão e backoff, revisão explícita | EVO-09: máquina de estados, reinício, timeout após commit, 401/403/409/429/503, reautenticação; [contratos Django](../../modal_avaliacao/test_cards_47_51.py), [pontos](../../contribuicoes/test_integrity.py) |
| [P2 consulta offline](https://trello.com/c/FU6xLW9W) | Complementa P1 sem outra tela principal/cache municipal; shell estático, documentação Web/Android e minimização | EVO-09: persistência, limpeza e layout PT/EN 320 px/200%; índice; homologação Chrome abaixo |
| [P2 conectividade](https://trello.com/c/pVDMtKhc) | Falha de transporte/API/timeout/vazio/salvo, preservação durante atualização, cooldown/retry/evento online, gerações e coalescência | EVO-09: timeout/429/503/504; [descoberta](../../frontend/test/discovery_cards28_33_test.dart) e [integração](../../frontend/test/discovery_cards62_67_test.dart): concorrência e respostas atrasadas |
| [P2 rascunhos](https://trello.com/c/HM1Kp5oB) | Mesmo editor/fila do P1, original/versão remota preservados, sem mídia automática, nenhuma publicação/pontuação antecipada | EVO-09: round trip do editor/V3, operação repetida e conta; [avaliações](../../frontend/test/cards_47_51_test.dart), [relatos rápidos](../../modal_avaliacao/test_quick_review_integration.py) e integridade dos pontos |

P1 prevalece em todas as sobreposições. Nenhum card foi marcado como concluído no Trello e nenhuma PR foi criada, respeitando a entrega sem commit/push/merge.

## Evidências e resultados

Resultados efetivos recuperados da execução interrompida e das validações pendentes, sem repetir o Quality Gate completo:

| Validação | Resultado | Evidência |
|---|---|---|
| Flutter completo | **1.313 passaram**; antes do último ajuste de navegação offline | [Log completo](../../evo09_flutter_full.log) |
| Flutter direcionado após o ajuste final | **71 passaram**: EVO-09, acesso de convidado, estado de favoritos, FavoritesController e sessão | [Log direcionado](../../evo09_offline_navigation_fix.log) |
| Flutter analyze após ajuste final | **No issues found** | [Analyze](../../evo09_analyze_navigation_fix.log) |
| Pytest completo | **921 passaram, 34 skips, 39 subtests passaram**; cobertura **81,41%** | [Log completo](../../evo09_pytest_full.log) |
| Pytest de contratos | **52 passaram**; contratos de avaliação/relatos e integridade dos pontos | `modal_avaliacao/test_cards_47_51.py`, `modal_avaliacao/test_quick_review_integration.py`, `contribuicoes/test_integrity.py` |
| Verificações Python/contratos | `pip check`, Django check, `makemigrations --check --dry-run`, OpenAPI `--fail-on-warn` e Flake8 sem erros na rodada de fechamento já confirmada | Sem alteração backend posterior; resultados aproveitados |
| Build Web final | **Aprovado**, CanvasKit local; shell **b64ee52829b9f794cc0c**, 54 arquivos, **49.334.271 bytes**, somente estáticos | [Build e preparação do shell](../../evo09_build_web_navigation_fix.log) |
| Chrome real 159.0.8154.113 | **Aprovado**, automação Playwright headless com perfil isolado e persistente | [Relatório final](../evidencias/evo09/20261229_172517_chrome_results.json) |
| `git diff --check` | **Aprovado** no fechamento; avisos de normalização CRLF não são falhas de whitespace | Executado novamente após atualizar este registro |

Os 34 skips do backend não são contabilizados como aprovação. As suítes completas não foram repetidas por causa do ajuste restrito de navegação; os cinco arquivos de testes afetados e analyze foram executados após esse ajuste. A única alteração posterior aos 71 testes foi renomear um alias de importação do teste para atender ao lint; analyze final aprovou.

### Chrome: evidência integrada

A checagem final retomou os dados já preparados, atualizou o service worker para o build final e confirmou:

- Shell estático ativo, consulta à ficha previamente carregada após **fechar o processo e reabrir offline**, e nova recarga offline.
- Favorito privado disponível depois do reinício offline: [captura](../evidencias/evo09/20261229_172517_favorites_offline.png).
- Rascunho salvo pelo editor, persistente após reinício, explicitamente **não publicado**: [captura](../evidencias/evo09/20261229_172517_pending_offline_reopened.png).
- Reconexão com sessão válida; duplo clique de envio terminou em **Enviado**, com contagem no servidor de **0 para 1**, sem duplicação: [captura](../evidencias/evo09/20261229_172517_pending_sent_confirmed.png).
- A ficha offline mostra aviso, fonte/data e não inventa campos ausentes: [captura](../evidencias/evo09/20261229_172517_detail_offline_reopened.png).

Foi corrigida uma falha real observada na primeira checagem integrada: a navegação para favoritos e contribuições exigia sessão online mesmo com proprietário offline conhecido. A leitura local agora admite somente o proprietário previamente restaurado em `offlineRetry`; isso **não autentica a sessão nem autoriza envio**. Convidado, logout e sessão inválida continuam protegidos por testes. Tentativas intermediárias com seletores de automação incorretos ou anteriores à correção permanecem registradas e não são apresentadas como aprovações.

O fixture é explicitamente fictício: estabelecimento interno 1, **EVO09 - local ficticio de homologacao**, conta `evo09.pc2`, somente na cópia SQLite desta worktree. A avaliação de teste confirmada não pertence a um estabelecimento real. Não foi usado o perfil pessoal do Chrome. A página integrada do editor é Electron e não foi usada como prova de funcionamento de service worker no Chrome real.

### Disponibilidade e pendências manuais

Frontend preparado e servido em **http://localhost:8089/**; ficha de teste em **http://localhost:8089/p/local:1**; backend em **http://localhost:8019/**. Os comandos de reinicialização estão na seção PC 2. Para usar outro perfil do Chrome, abra primeiro online e aguarde o shell ativar; persistência é por origem/perfil, não é compartilhada com o perfil isolado da automação.

Ainda dependem de homologação **manual**, sem alegação de conclusão:

- Android físico: persistência/keystore após encerrar e reabrir, ciclo de vida e retomada real da rede; não foi executado neste PC.
- Leitores de tela nativos (TalkBack e leitor de tela no Chrome), teclado/foco e usabilidade humana em temas claro/escuro, PT/EN, largura 320 px e texto 200%. Os testes automatizados de layout não substituem essa avaliação.
- Percurso humano pelo roteiro DevTools acima, incluindo áreas/filtros, sessão/conta e revisão explícita de conflito. Esses contratos têm cobertura automatizada, mas não foram todos repetidos visualmente nesta rodada restrita.

Não há sincronização garantida com o aplicativo/aba encerrado. Nenhum card foi encerrado automaticamente, nem houve commit, push, merge ou reset. Integração automatizada entregue; aceite humano das pendências acima continua aberto.
