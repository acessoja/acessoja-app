# EVO-04A + EVO-04B — Comparador de estabelecimentos

## Ambiente e base

- Data: 24/12/2026.
- Worktree: `C:\Users\User\acessoja-evo04`.
- Branch: `feat/evo04-comparador-estabelecimentos`.
- Base confirmada após `git fetch origin develop`: `76a26c2` (`origin/develop`), com EVO-03 integrado.
- Flutter 3.47.4 / Dart 3.13.3 via FVM, conforme `frontend/.fvmrc`.
- Sem alterações Django, migrações, nova API, persistência de comparação, commit, push ou merge.
- Alterações preexistentes do checkout `acessoja-app` preservadas.

## Componentes e integração

- [ComparisonController](../../frontend/lib/services/comparison_controller.dart): seleção temporária compartilhada, limite de três, ordem, substituição explícita, identidade e sessão.
- [Seleção e barra](../../frontend/lib/widgets/comparison_selection.dart): ação secundária, estado textual/semântico e acesso à comparação a partir de dois locais.
- [Tela dedicada](../../frontend/lib/screens/place_comparison_screen.dart): matriz responsiva, diferenças, essenciais, fontes/datas, informações práticas e fluxos existentes.
- Entradas: [LocalCard](../../frontend/lib/widgets/local_card.dart) de Explorar/Meus lugares, [Sugestões](../../frontend/lib/screens/sugestoes_screen.dart), [ficha interna](../../frontend/lib/screens/place_detail_screen.dart) e [painel/ficha OSM](../../frontend/lib/widgets/map_place_preview.dart).
- [Seletor EVO-01](../../frontend/lib/widgets/visit_criteria_dialog.dart) reutilizado em modo comparação: critérios temporários, cópia dos recursos da busca/mapa ou preferências por ação explícita, sem salvar perfil ou alterar busca.
- [PlacePreviewController](../../frontend/lib/services/place_preview_controller.dart) reutilizado por estabelecimento: cache de um minuto, gerações, falha independente e retry seletivo. O modo opcional de comparação revalida a associação do catálogo e descarta projeções otimistas ao receber dados autoritativos. O comportamento padrão do mapa permanece inalterado.
- [Contratos](../../frontend/lib/models/accessibility_compatibility.dart), [catálogo V3](../../frontend/lib/models/accessibility_catalog.dart), [MapPlace](../../frontend/lib/models/map_place.dart), [fontes](../../frontend/lib/widgets/feature_provenance.dart), favoritos e navegação oficiais reutilizados.

## Contrato da comparação

1. Seleção não exige login nem coordenadas; exige ID interno, OSM ou catálogo válido. Não cria favorito, avaliação, cadastro ou visita.
2. Equivalência somente por identificador comprovado compartilhado: interno, externo ou catálogo. Nome/endereço/proximidade não unem candidatos. Associações atualizadas são reconciliadas com aviso e preservação da primeira posição.
3. Linhas têm o ID estável do catálogo. Todos os locais usam o mesmo conjunto de critérios. Essenciais aparecem primeiro; critérios selecionados e demais dimensões vêm em seguida.
4. Presença, ausência, limitado, divergente, a confirmar, não aplicável, fora do contexto e ID indisponível são distintos. Erro de carregamento não é tratado como desconhecimento. Falha transitória mantém os dados anteriores identificados como potencialmente desatualizados; remoção/indisponibilidade bloqueia ações dependentes desses dados.
5. O filtro de diferenças mantém todos os essenciais. Não há vencedor, nota global, porcentagem nem certificação. Contagens são apenas dos recursos escolhidos com presença relatada.
6. Informações práticas são separadas; não se fabricam horários, contatos, avaliações ou coordenadas. Distâncias usam a mesma origem válida do PositionScope, nunca a distância legada de cada cartão.
7. No celular/texto ampliado, leitura por recurso, identificando cada local. Desktop com escala normal usa matriz alinhada. Sem rolagem horizontal obrigatória; cores acompanham ícones e texto.
8. Navegação mantém o controller e o estado da tela montados. Ficha e rota usam as telas/coordenação existentes; avaliação/cadastro externo somente mediante ação explícita correspondente. Mudança de sessão ou encerramento limpa seleção e critérios.
9. Dados carregados somente para os selecionados; nenhuma consulta por célula ou rebuild. Atualizações confirmadas usam o sinal existente `reviewChanges`, restritas aos selecionados. Preferências não são enviadas a serviços externos.

## Execução local para Chrome

Backend: reutiliza ambiente Python e configuração reais do checkout principal, que está na mesma base e não recebeu alteração de backend:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File C:\Users\User\acessoja-app\scripts\iniciar_backend.ps1
```

Frontend de desenvolvimento, em outro terminal:

```powershell
cd C:\Users\User\acessoja-evo04\frontend
& "$env:LOCALAPPDATA\Pub\Cache\bin\fvm.bat" flutter run -d web-server --no-pub --web-hostname localhost --web-port 7357 --dart-define=API_BASE_URL=http://localhost:8000
```

Abrir `http://localhost:7357` no Chrome. O `.env` real autoriza essa origem em CORS/CSRF; não utilizar outra porta sem configurar a origem correspondente. Não é necessário Android.

Alternativa para servir o build já compilado:

```powershell
C:\Users\User\acessoja-app\.venv\Scripts\python.exe -m http.server 7357 --bind 127.0.0.1 --directory C:\Users\User\acessoja-evo04\frontend\build\web
```

Não iniciar dois servidores na mesma porta. O `ExecutionPolicy Bypass` vale apenas para o processo do script, sem alterar a política global do Windows.

## Homologação visual (usuário, Chrome)

1. Como visitante, selecionar locais em Explorar, Sugestões e mapa; abrir com dois e três, tentar um quarto, cancelar e substituir explicitamente.
2. Confirmar que remover, desmarcar e limpar preservam a ordem dos demais e não criam favoritos.
3. Comparar interno, externo e associado, incluindo local sem coordenadas; repetir um associado e verificar ocupação de uma vaga.
4. Escolher critérios temporários, marcar essenciais, alternar diferenças e voltar da ficha/rota. Conferir seleção, critérios, foco e leitura.
5. Conferir fontes/datas, estados conflitantes, recurso sem dados e categorias distintas. Simular indisponibilidade da API e repetir somente no local afetado.
6. Em conta autenticada, usar preferências explicitamente, salvar pelo fluxo existente e voltar após contribuição. Trocar conta: seleção anterior deve desaparecer.
7. Testar 320 px, três locais e texto 200%; desktop/tablet em escala normal; temas claro/escuro e PT/EN; Tab/Shift+Tab/Enter e leitor de tela.

## Validação

Comandos executados a partir de `frontend/`, usando `C:\Users\User\AppData\Local\Pub\Cache\bin\fvm.bat` como prefixo:

| Verificação | Resultado real |
| --- | --- |
| `flutter analyze --no-pub` (rodada final) | PASSOU — nenhum diagnóstico, exit 0 |
| `flutter test --no-pub` | PASSOU — 1.245 testes, exit 0 |
| `flutter test --no-pub test/evo04_comparison_test.dart test/evo16_explorar_test.dart test/visit_compatibility_panel_test.dart test/favorites_layout_test.dart` | PASSOU — 62 testes de regressão após ajustes de integração |
| `flutter test --no-pub test/evo04_comparison_test.dart` (rodada final, incluindo teste adicional de Meus lugares) | PASSOU — 28 testes, exit 0 |
| `flutter build web --no-pub` (rodada final) | PASSOU — build Web JavaScript em `frontend/build/web`, exit 0 |
| `flutter test --no-pub --platform chrome test/auth_web_csrf_test.dart` | PASSOU COM CONTORNO DE AMBIENTE — 2 testes, exit 0; detalhes abaixo |
| `git diff --check` | PASSOU — exit 0 |
| Script existente `scripts/iniciar_backend.ps1`, no checkout principal | PASSOU — `manage.py check` sem problemas; API HTTP 200 |
| Página Web e `main.dart.js`, em `http://localhost:7357` | PASSOU — ambos HTTP 200 |
| Descoberta unificada do backend real | PASSOU — HTTP 200; 423 locais disponíveis; leitura somente |

A suíte completa terminou antes da adição do último teste de Meus lugares. As rodadas específicas/regressivas foram repetidas para os arquivos afetados, e o arquivo final do comparador contém 28 testes aprovados. Não somar as contagens: há sobreposição entre as rodadas.

### Chrome/CSRF: contorno do servidor de testes Flutter no Windows

A execução padrão ficou aguardando o carregamento do engine. O log de rede do próprio Chrome headless revelou HTTP 404 para `/canvaskit/chromium/canvaskit.js` e `/canvaskit/chromium/canvaskit.wasm`, embora ambos existam em `C:\Users\User\fvm\versions\3.47.4\bin\cache\flutter_web_sdk\canvaskit\chromium`.

O handler de assets do runner Flutter usa `path.fromUri` e depois verifica o prefixo literal `canvaskit/`, incompatível com o separador de caminhos do Windows nesse fluxo. Para concluir a execução, a página de teste foi recarregada e somente essas duas respostas foram fornecidas via Chrome DevTools Protocol, com os bytes dos arquivos originais do mesmo SDK (86.226 e 5.428.806 bytes, respectivamente). Nenhuma asserção, código de aplicação, arquivo do SDK ou configuração persistente foi alterada. Os dois testes reais terminaram aprovados. A execução simples do comando nesse SDK/Windows pode voltar a exigir esse contorno; não é uma aprovação irrestrita do runner padrão. O runner precisou encerrar seu próprio Chromium com fallback SIGKILL ao finalizar.

### Limitações e pendências

- Homologação visual no Chrome pelo usuário e TalkBack físico: PENDENTES; testes de widgets/semântica/teclado não substituem essas validações.
- Build Android: NÃO EXECUTADO — sem SDK configurado (`ANDROID_HOME` e `ANDROID_SDK_ROOT` vazios, `adb` indisponível e SDK ausente no caminho padrão). Não é necessário para homologação Web.
- Build Web JavaScript aprovado. O dry-run WebAssembly emite aviso da dependência preexistente `flutter_secure_storage_web` (`dart:html`/`dart:js_util`); não se declara suporte a Wasm.
- `flutter pub get` resolveu as dependências, mas encerrou com aviso/exit 1 na preparação de symlinks nativos do Windows. Não foi alterado o Developer Mode; os comandos `--no-pub`, testes e build Web acima funcionaram.
- Não houve mudanças Django; testes backend específicos e gate completo PostgreSQL/Redis/cobertura não foram executados. O check do backend real foi executado.
- A suíte existente gerou `docs/entregas/EVO02_METRICAS.json`; o arquivo foi preservado, sem limpeza de arquivos, conforme solicitado.
- Trello não foi modificado e não foram criados commit, push, merge ou PR.

## Ajuste visual integrado — carrossel de acessibilidade

Implementação posterior à entrega inicial, na mesma branch e preservando suas alterações:

- [AccessibilityCategoryCarousel](../../frontend/lib/widgets/accessibility_category_carousel.dart): componente compartilhado que recebe IDs do catálogo, seleção e callback. Cartões de 88 dp e altura mínima de 72 dp, ícones de 22 dp, crescimento com texto ampliado, cores de AppColors, rótulo semântico completo e seleção anunciada. Setas e foco por Tab permitem navegação sem arraste obrigatório. Arrastar não seleciona categorias. Seleção/foco são mantidos visíveis por rolagem exclusivamente horizontal.
- Comparador: apenas a dimensão selecionada é exibida; essenciais vêm primeiro dentro da dimensão. Alertas essenciais de qualquer dimensão continuam visíveis e permitem abrir a categoria correspondente. IDs indisponíveis no catálogo continuam explícitos. Categoria sem diferenças recebe mensagem; informações práticas, estabelecimentos e ações permanecem disponíveis.
- Recursos comparados: espaçamento reduzido, nomes sem truncamento e ação contextual “Ver fontes” em botão com área de toque de 48 dp. Desktop mantém a matriz alinhada; celular mantém cada estabelecimento identificado junto ao estado.
- Ficha e painel: o componente é reutilizado em [ResourceInformationList](../../frontend/lib/widgets/resource_information_list.dart) e [MapPlacePreview](../../frontend/lib/widgets/map_place_preview.dart). A primeira dimensão considera critérios relevantes/informações relatadas; a escolha explícita persiste durante atualizações e retorno do relato rápido. Informar, atualizar relato e proveniência mantêm seus fluxos anteriores.
- A dimensão do comparador fica no controller temporário e é limpa junto à seleção. Trocar categoria não altera critérios, contratos, dados, perfil ou filtros e não faz novas consultas HTTP.
- [Testes específicos](../../frontend/test/accessibility_category_carousel_test.dart): categorias reais, toque, teclado, semântica, rolagem, dois/três locais, essenciais fora da categoria, diferenças, retorno de relato rápido, ausência de HTTP adicional, 320 px/texto 200%, PT/EN e temas claro/escuro. Testes antigos de listagem integral foram adaptados para percorrer as categorias e continuar verificando todos os recursos reais.

Homologação visual: selecionar dois/três locais, alternar todas as categorias, arrastar sem selecionar, usar Tab/Enter e as setas, abrir fonte/relato e voltar; verificar essenciais de outra categoria e diferenças iguais. Repetir na ficha/painel, em 320 px com texto 200%, PT/EN e tema escuro.
