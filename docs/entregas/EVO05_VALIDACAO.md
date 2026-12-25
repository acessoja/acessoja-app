# EVO-05 — validação integrada

Execução local em 24/12/2026 (America/Sao_Paulo), branch
`feat/evo05-central-notificacoes`, base `origin/develop` @ `5b6dbda`.
Worktree efetiva: `C:/Users/User/acessoja-app.worktrees/acessoja-evo-05a-evo-05b-central-de-notificac`,
mantida conforme orientação posterior do usuário. Nenhum commit, push ou merge.

## Ambiente confirmado

- Python 3.12.10, ambiente existente `.venv-py312` do checkout principal.
- Django 5.2.18; DRF 3.16.1; SQLite exclusivo da homologação.
- Flutter 3.47.4 stable, Dart 3.13.3, executados via FVM e versão configurada no frontend.
- Frontend `http://localhost:7355`; backend `http://localhost:8055`.
- CORS e CSRF restritos à origem local de homologação; login Web usa a sessão real.

## Resultados

| Verificação | Resultado real |
|---|---|
| Pytest geral, cobertura global e limite de 80% | **905 aprovados, 33 ignorados, 39 subtests aprovados**, 81,38%; exit 0 |
| Regressão final da central e atualização da cobertura do serviço alterado | **19 aprovados, 1 ignorado**; cobertura global consolidada **81,56%**; exit 0 |
| Flutter test completo após integração da navegação | **1.274 aprovados**; exit 0 |
| Flutter específicos da central | **13 aprovados**, incluindo paginação, retorno e ausência de rota automática |
| Regressão direcionada do mapa | **95 aprovados** após corrigir posição do sino |
| Regressão de migrations históricas | **29 aprovados, 1 ignorado** |
| Flutter analyze | Sem problemas encontrados |
| Flutter build web | Aprovado, build JavaScript gerado |
| Django check | Sem problemas encontrados |
| makemigrations --check --dry-run | Nenhuma mudança pendente |
| migrate em banco novo | Todas as migrations aplicadas; quatro migrations da central aplicadas |
| OpenAPI, spectacular --fail-on-warn | Exit 0, sem avisos/erros |
| Flake8 global | Exit 0, zero violações |
| pip check | Nenhuma dependência quebrada |
| Contrato compartilhado de categorias | 11 pais, 24 filhos, PT/EN, versão 2: confere |
| git diff --check | Exit 0 |
| Chrome headless, auth_web_csrf_test.dart | **BLOQUEADO**: host do runner carregou, mas não iniciou testes; interrompido após aguardar e inspecionar o host. Não contado como aprovado |

Os 33 testes ignorados não são evidência de concorrência PostgreSQL nem de coordenação
Redis. A nova concorrência PostgreSQL tem teste próprio, mas não foi executada contra
um banco PostgreSQL de testes configurado. Android físico/APK não foi exigido nesta
etapa Web e não foi utilizado como condição de homologação. TalkBack e aceitação visual
humana continuam pendentes.

### Comandos principais

```powershell
# Raiz, com SECRET_KEY/DEBUG/DATABASE_URL locais configurados conforme guia operacional
& C:/Users/User/acessoja-app/.venv-py312/Scripts/python.exe -m pytest --cov=. --cov-report=term --cov-fail-under=80 -q --tb=short
& C:/Users/User/acessoja-app/.venv-py312/Scripts/python.exe -m pytest notificacoes -q --tb=short
& C:/Users/User/acessoja-app/.venv-py312/Scripts/python.exe manage.py check
& C:/Users/User/acessoja-app/.venv-py312/Scripts/python.exe manage.py makemigrations --check --dry-run
& C:/Users/User/acessoja-app/.venv-py312/Scripts/python.exe manage.py spectacular --fail-on-warn
& C:/Users/User/acessoja-app/.venv-py312/Scripts/python.exe -m flake8 .

cd frontend
& C:/Users/User/AppData/Local/Pub/Cache/bin/fvm.bat flutter analyze --no-pub
& C:/Users/User/AppData/Local/Pub/Cache/bin/fvm.bat flutter test --no-pub
& C:/Users/User/AppData/Local/Pub/Cache/bin/fvm.bat flutter test --no-pub test/notifications_test.dart
& C:/Users/User/AppData/Local/Pub/Cache/bin/fvm.bat flutter build web --no-pub --dart-define=API_BASE_URL=http://localhost:8055
```

Depois da suíte geral, a cobertura do serviço de notificações foi atualizada com a
regressão direcionada da comparação estrita de timestamps e do bloqueio de vínculo,
preservando dados de cobertura dos arquivos inalterados. Não se alterou o limite do Gate.

## Verificação no navegador integrado

Observados, com dados sintéticos identificados como demonstração:

- Login real por cookie/sessão, obtenção de CSRF e preflight CORS bem-sucedidos.
- Sino com duas não lidas, abertura da central e mensagens com data/hora servidor.
- Leitura em lote confirmada por POST e contador posterior real igual a zero.
- Preferências de categorias e catálogo de recursos disponíveis.
- API privada sem autenticação retorna 401; saúde e índice público retornam 200.
- O mapa mantém resultados e controles; o sino compartilha a linha de ações sem sobreposição.

O usuário ainda fará a homologação visual no seu Chrome. Esta observação automatizada
não substitui a aceitação humana, nem comprova TalkBack em aparelho.

## Falhas encontradas e tratadas

- A posição inicial do sino sobrepunha o botão de resultados. Corrigida por composição
  na mesma linha; regressão do mapa e suíte Flutter completa passaram posteriormente.
- As dependências da nova aplicação precisavam ser retiradas ao testar schemas
  históricos de locais; testes de migrations foram atualizados e repetidos.
- Relógio Windows pode produzir timestamps iguais para evento e novo vínculo. A
  comparação é estrita e conservadora; a regressão final passou sem recriar backlog.
- O índice público do mapa utilizava contexto autenticado com chave de estatística
  pública, causando KeyError e risco de misturar projeções. Contexto público separado,
  com teste de avaliação privada e verificação HTTP 200.
- O primeiro ambiente selecionado usava Python 3.15 e falhou na extensão nativa Osmium.
  A validação foi refeita no ambiente existente Python 3.12, sem modificar dependências.

Avisos não bloqueantes do ambiente: bootstrap do FVM informa hash de snapshot antigo,
mas executa o Flutter 3.47.4 confirmado; o dry-run WASM aponta limitações já existentes
do flutter_secure_storage_web. O build Web JavaScript solicitado passou.

## Entrega e operação

Implementação e contratos: [guia EVO-05](./EVO05_NOTIFICACOES.md).
Esse guia contém reinicialização dos três processos, retenção de 90 dias configurável,
agrupamento de até 24 horas, tratamento de reversões, recuperação e política de importação.
O worker precisa ser mantido pelo operador em produção; não foi instalado agendamento
persistente na máquina. A caixa interna não promete push, e-mail ou entrega instantânea
com o aplicativo fechado.

Mudanças incidentais de registrants e de métricas EVO-02 geradas por ferramentas/testes
foram restauradas ao conteúdo original da worktree. Alterações locais da EVO-16 no
checkout original não foram sobrescritas. Código e documentação permanecem sem commit
para revisão humana.

## Adendo — refinamento das categorias de interesse

Após aprovação da homologação visual EVO-05A+B pelo usuário, foi refinada somente a
seleção de recursos nas preferências. Backend, migrations, catálogo e componente de
carrossel compartilhado não foram alterados nesta etapa.

| Verificação desta etapa | Resultado |
|---|---|
| Flutter analyze, FVM 3.47.4 | Sem problemas encontrados |
| Testes direcionados de preferências + central | **22 aprovados** |
| Suíte Flutter completa | **1.283 aprovados** |
| Flutter build web | Aprovado; frontend atualizado em `http://localhost:7355` |
| Regressão backend da central | **19 aprovados, 1 ignorado** por exigir PostgreSQL |
| Django check e migrations pendentes | Sem problemas; nenhuma migration pendente |
| git diff --check | Exit 0 |

Novos testes cobrem seleção em múltiplas categorias, ausência de HTTP na troca de
categoria/seleção, salvamento e reabertura, falha/retry preservando o rascunho, avisos
desativados sem apagar recursos, confirmação ao sair, troca de conta durante um save
atrasado, temas, PT/EN, 320px/desktop e texto 200%. A reutilização do componente mantém
seus controles Material de teclado, semântica de seleção e ícones de 22dp.

Comando direcionado: `fvm flutter test --no-pub test/notification_preferences_categories_test.dart test/notifications_test.dart`.
As escolhas de acessibilidade do perfil não são consultadas nem alteradas; somente o
endpoint existente de preferências de notificações recebe o salvamento explícito.
Branch EVO-05 mantida, sem commit, push ou merge; alterações anteriores preservadas.
