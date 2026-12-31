# EVO-10 ? valida??o real

Data: 30/12/2026, Windows, Python 3.12.10, Django 5.2.18, DRF 3.16.1.
Flutter 3.47.4 / Dart 3.13.3, framework 9584c6713b324636289d067944a46fd6b49df14b.
Base: a8c25f8cd70a47b86961b5b7f98b19ec03a206b0; branch feat/evo10-release-ambientes.
?rvore modificada, sem commit. Os testes n?o certificam implanta??o externa.

## Resultados

| Verifica??o | Resultado real |
| --- | --- |
| pip check | PASSOU |
| Flake8 final completo | PASSOU, exit 0 (falhas iniciais de estilo corrigidas) |
| Pytest completo com cobertura | 925 PASSARAM, 34 skipped, 39 subtests; 80,03%, gate 80% atendido |
| Testes finais build/offline, cobertura acumulada | 7 PASSARAM; 80,44% com --cov-append, sem repetir su?te completa |
| Django check | PASSOU, nenhum problema |
| makemigrations --check --dry-run | PASSOU, nenhuma mudan?a |
| migrate em SQLite isolado | PASSOU |
| migrate --check | PASSOU |
| spectacular --fail-on-warn | PASSOU |
| Release check --deploy | PASSOU (exit 0), com W005/W021 vis?veis, n?o silenciados |
| Seguran?a staging/release direcionada | 34 PASSARAM |
| Guardas de build | 6 PASSARAM (config privada/HTTP/placeholder/credenciais/SDK errado/?rvore suja); mais 1 de identidade offline no teste final |
| Flutter pub get --enforce-lockfile | PASSOU, lockfile preservado |
| Flutter analyze completo | PASSOU |
| Flutter analyze final dos 2 arquivos Dart alterados | PASSOU |
| Flutter test completo | 1.317 PASSARAM |
| Staging HTTP recusado, staging HTTPS aceito, release sem URL recusada | 3 testes direcionados PASSARAM |
| HTTP smoke local antes/depois do restart | PASSOU, sess?o/CSRF/health e consultas de todos os m?dulos |
| Persist?ncia SQLite ap?s restart de processo | PASSOU, 1 favorito e 1 avalia??o sint?ticos preservados |
| Build Web final | PASSOU, release JS, local, CanvasKit local + shell EVO09; vers?o/SHA/dirty e hashes no manifesto |
| Hashes do artefato final | PASSOU, todos os arquivos conferidos com SHA-256 do manifesto |
| Service worker Web final | PASSOU, activated; 54 arquivos est?ticos; API e manifesto n?o entram no cache |
| Web compilado no navegador | PASSOU apenas startup/onboarding/login; n?o ? E2E autenticado |
| Build APK debug | BLOQUEADO: Android SDK ausente; tentativa exit 1, nenhum APK gerado |
| Teste exclusivo Chrome | BLOQUEADO: harness Flutter 3.47.4 Windows retorna 404 de CanvasKit; teste n?o iniciou |
| PostgreSQL/Redis reais, restore/SMTP/TLS p?blico/Android f?sico | N?O EXECUTADOS/BLOQUEADOS, sem infraestrutura alvo |

A execu??o inicial do wrapper backend terminou com exit 1 por erros de estilo rec?m-introduzidos;
Django/migrations/OpenAPI/pytest passaram nessa mesma execu??o. Os erros foram corrigidos e o
Flake8 completo final passou. N?o foi repetida a su?te backend de 27m20s apenas para atualizar
esse exit code hist?rico. A cobertura acumulada adiciona somente os 7 testes de guardas/offline.
Os 34 skips s?o 29 casos PostgreSQL e 5 Redis; n?o constituem aprova??o dessas integra??es.
A valida??o do wrapper frontend terminou exit 1 pelos bloqueios Chrome/Android, mantidos expl?citos.
O Web foi reconstru?do uma ?nica vez ap?s integrar o preparo offline j? existente, n?o por falha do build.

Comando da verifica??o final direcionada:
`python -m pytest scripts/test_release_build.py --cov=. --cov-append --cov-report=term --cov-fail-under=80 -q`.


## Evid?ncia do bloqueio Chrome

O SDK possui os arquivos CanvasKit. O handler do Flutter em
`packages/flutter_tools/lib/src/test/flutter_web_platform.dart` converte a URI para caminho nativo
antes de testar o prefixo literal `canvaskit/`; no Windows isso usa separadores incompat?veis.
No servidor do teste, `/canvaskit/chromium/canvaskit.js` retornou 404 e a mesma requisi??o com
separadores URL-encoded retornou 200. O Chrome reportou falha de importa??o din?mica e WebAssembly.
O harness ficou parado antes de carregar a su?te; a aba dedicada foi encerrada, gerando exit 1.
N?o foi alterado SDK, desabilitado teste ou modificado assertion para obter aprova??o.
O app Web compilado abriu normalmente: o bloqueio ? do harness de teste, n?o prova de falha de startup.
Executar o check Chrome do CI Ubuntu configurado; n?o h? evid?ncia de sua execu??o remota nesta entrega.

## Avisos reais

- `check --deploy`: W005/W021, HSTS sem subdom?nios/preload por pol?tica conservadora do piloto.
  N?o habilitar sem dom?nio real confirmado; n?o reportar como zero avisos.
- Web: avisos de dry-run Wasm por depend?ncias web legadas. O build entregue ? JS e foi conclu?do;
  nenhum build Wasm foi declarado aprovado. N?o foram trocadas depend?ncias para esconder avisos.
- O PATH aponta para outro Flutter; todos os comandos da entrega usaram o caminho absoluto do SDK fixado.
- APK: n?o instalar/contratar infraestrutura automaticamente. Preparar Android SDK/JDK/NDK conforme projeto
  e repetir somente o build Android e a valida??o f?sica pendentes.

## Evid?ncias locais e reprodu??o

Logs/resultados ficam em `reports/evo10/` (ignorados no Git para evitar versionar banco/artefatos de execu??o).
Os resumos finais s?o preservados em [evo10/evidencias/](evo10/evidencias/).
Comandos exatos constam nos JSON do gate, com exit code; h? logs por etapa, JUnit e invent?rio de vers?es Python.
Banco de valida??o: `reports/evo10/validation.sqlite3`, separado do banco do usu?rio.
A worktree original manteve as mesmas altera??es locais anteriores ? tarefa.

Executar da raiz com venv preparada:

```powershell
python scripts/release_gate.py --area backend
python scripts/release_gate.py --area deployment
python scripts/release_gate.py --area frontend --flutter C:/Users/User/fvm/versions/3.47.4/bin/flutter.bat
python scripts/release_smoke.py --flutter C:/Users/User/fvm/versions/3.47.4/bin/flutter.bat --report reports/evo10/smoke.json
```

O wrapper de regress?o seleciona casos j? executados pelo gate, n?o houve repeti??o desnecess?ria de
su?tes completas s? para produzir outro relat?rio. O smoke HTTP foi executado efetivamente, antes/depois do restart.
Sua conta/local s?o sint?ticos; relat?rios n?o guardam corpos de respostas, cookies, senhas ou tokens.
Credenciais dessa fixture n?o s?o configura??o de release e n?o devem ser reutilizadas fora do banco isolado.

## Pr?-requisitos atuais conferidos

Consulta Trello somente leitura em 30/12/2026: [Card 126](https://trello.com/c/Yyu8sqBV)
(A fazer 2027, incompleto) e [Card 38](https://trello.com/c/pnwy4wUZ) (Finalizado, completo).
S?o ambiente HTTPS e fechamento t?cnico, respectivamente, n?o a numera??o hist?rica de proveni?ncia.
N?o h? coment?rios/checklists nesses cards comprovando o aceite do novo SHA. Nenhum card foi alterado.
Ver [evid?ncia resumida](evo10/evidencias/prerequisitos.json) e matriz no procedimento de release.

## Decis?o

**BLOQUEAR publica??o externa**. Gate local n?o integralmente verde (Chrome/Android), al?m de
pr?-requisitos externos n?o comprovados. Checklist, comandos PC 2, publica??o acad?mica e rollback em
[EVO10_RELEASE.md](EVO10_RELEASE.md). Nenhuma publica??o, commit, push ou merge executado.

## Arquivos alterados

[Invent?rio completo](evo10/ARQUIVOS.md), incluindo configura??es, scripts, testes, CI e evid?ncias.
