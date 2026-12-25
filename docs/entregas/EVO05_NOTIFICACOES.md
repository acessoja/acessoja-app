# EVO-05A + EVO-05B — central privada de notificações

Base: `origin/develop` em `5b6dbda`. Branch `feat/evo05-central-notificacoes`.
Implementação conjunta Django/DRF + Flutter 3.47.4 via FVM. Sem push, e-mail,
serviços externos novos ou alteração do ledger de pontos.

## Contratos e fontes

- Favoritos e itens de listas pessoais são vínculos, não consentimento.
- Projeção: `public_evidence`, `effective` e `combine_states`, as mesmas regras
  públicas de validade, autoria ativa, privacidade e precedência de relatos.
- Eventos v1: mudança semântica pública de recurso; decisão sobre denúncia própria;
  solicitação de revisão autorizada ao autor; decisão sobre fotografia própria.
- A moderação continua sendo a fonte do resultado. Avisos não contêm motivo interno,
  texto privado, identificação do moderador, dados do denunciante nem mídia.
- Meu impacto continua sendo a única fonte do histórico de pontos.

## Consentimento e elegibilidade

`followed_places=false` por padrão. A pessoa precisa ativar explicitamente os avisos
nas preferências. `contributions=true` permite resultados de processos próprios.
Seleção opcional de recursos usa IDs do catálogo compartilhado; vazia significa todos,
sem copiar automaticamente preferências de acessibilidade ou inferir diagnóstico.

A entrega deduplica usuário/local entre favoritos e várias listas; exige um vínculo
salvo anterior ao evento ainda existente no processamento. Remover o último vínculo
interrompe novas entregas; remover e salvar novamente não recupera o backlog.
Timestamps iguais são tratados como ambíguos e não elegíveis: em relógios de baixa
resolução, a política conservadora evita atribuir um novo salvamento a um evento antigo.
Silenciar não remove favoritos/listas. Reativar não recupera eventos anteriores à
reativação. Alterações de preferências valem para novos eventos, não geram histórico
retroativo nem apagam avisos já recebidos. A central mantém os avisos antigos até a
retenção, para permitir sua leitura explícita.

## Transações, recuperação e concorrência

Eventos são uma outbox durável, persistida na mesma transação da mudança de domínio.
Não há entrega externa nem callback volátil como única fonte. Rollback remove os
eventos. O worker enxerga somente commits confirmados. Fontes bloqueiam autores e
locais; o worker bloqueia evento e destinatários em ordem de chave. Preferências e
silêncio usam o bloqueio de conta já adotado pelo projeto.

O comando `process_notifications` processa até 100 lotes por execução, até 200 contas
por lote. Destinatários são selecionados com subconsultas, sem carregar todas as listas
na memória. Cursor, entrega e confirmação do lote são atômicos; falha deixa o lote
recuperável. Unicidade de chave de decisão/evento, usuário/evento e usuário/grupo
protege replay. Workers concorrentes serializam o evento, sem duplicar entregas.

Alterar data, texto ou contagem, confirmar o mesmo estado, abrir ficha, iniciar rota e
salvar um local não produzem aviso. A comparação usa estados efetivos públicos, nunca
uma nova evidência privada como se fosse publicação. Mudança de relato não é prova de
reforma nem certificação de acessibilidade.

### Agrupamento e retenção

Mudanças consecutivas do mesmo local/recurso são agrupadas em até 24 horas. O aviso
aponta para a alteração mais recente e volta a não lido. Retornar a um estado anterior
inicia outro grupo, preservando reversões. Decisões individuais não se agrupam. Os
eventos originais permanecem na outbox até a retenção.

`NOTIFICATION_RETENTION_DAYS` configura a retenção, padrão 90 dias. Leituras e contagem
excluem imediatamente registros expirados, mesmo antes do próximo worker. A limpeza
remove eventos e entregas, nunca históricos oficiais. Exclusão de conta apaga suas
entregas, preferências e silêncios; exclusão de local remove eventos relacionados.

Importações OSM de catálogo/remotas e `capture_batch(create_only=True)` não geram
eventos. Outras rotinas de importação/backfill devem envolver suas escritas em
`notificacoes.services.suppress_notifications()`. Não reproduzir históricos de
decisões para popular a caixa; migrations não fazem backfill de avisos.

## API autenticada

Todas as respostas privadas usam `PrivateResponseMixin`. A identidade vem da sessão,
nunca de um `user_id` recebido. Paginação: 30 registros, ordenados por data e UUID.

| Método | Caminho relativo a `/api/notificacoes/` | Contrato |
|---|---|---|
| GET | raiz | `count`, `next`, `previous`, `results` |
| GET | `?category=all\|place\|contributions&unread=true&page=1` | filtros combináveis |
| GET | `nao-lidas/` | `{count}` real, sem derivar da primeira página |
| POST | `<uuid>/ler/` | idempotente, `{count}` reconciliado |
| POST | `ler-todas/` | todas as categorias existentes até o instante servidor |
| GET/PATCH | `preferencias/` | `followed_places`, `contributions`, `resources`; GET inclui locais silenciados |
| PUT | `locais/<id>/` | `{muted: true\|false}`; sem alterar salvos |
| GET | `<uuid>/destino/` | destino interno tipado, com autorização revalidada |

Itens expõem somente ID opaco, categoria, recurso/estados públicos, nome/ID público do
local quando aplicável, data servidor e `read_at`. Destinos: ficha de local, histórico
de denúncias, revisões solicitadas e galeria própria da avaliação. Destino removido
ou sem autorização retorna 404; não aceita URL externa. Leitura é uma ação explícita,
sem diminuir contador antes da confirmação do servidor.

## Flutter

Sino na linha compartilhada de ações do mapa quando há largura suficiente (>=600dp),
sem sobrepor resultados, busca, geolocalização ou rota. Em telas estreitas, a entrada
permanece em Configurações, com sino e item de menu. A central contém filtros,
paginação, leitura, preferências, silêncio e navegação interna.

Dados ficam apenas na memória do widget, sem payload privado em armazenamento comum.
O callback de rota existente é encaminhado à ficha; somente uma ação explícita da
pessoa pode solicitar rota, mantendo a pilha anterior montada quando há handler.
Revisão de sessão invalida respostas atrasadas e limpa itens/contador imediatamente.
Atualização ao abrir, retornar ao primeiro plano e após mutações confirmadas; sino
também escuta mudanças de contribuições. Não há polling. Falha na contagem mostra
indisponibilidade, não zero. A navegação mantém o widget anterior e seu scroll/filtro.

Estados: visitante, carregamento, vazio, sem não lidas, falha/retry, dados anteriores
desatualizados, preferências indisponíveis e destino indisponível. PT/EN, tema do
aplicativo, ícones lineares 22dp, alvos Material acessíveis e texto ampliado.

## Operação

Não há necessidade de Celery/serviço externo. O **operador deve manter um worker**
com a mesma configuração e banco da API. Sem worker, a outbox aguarda processamento
e a central não promete entrega instantânea. Em produção, executar pelo supervisor
da implantação ou timer/cron a cada minuto; alertar sobre falha/ausência do processo.

```powershell
# Na raiz da worktree, com ambiente Django configurado:
& C:/Users/User/acessoja-app/.venv-py312/Scripts/python.exe manage.py migrate
& ./scripts/notification-worker.ps1 -PythonExe C:/Users/User/acessoja-app/.venv-py312/Scripts/python.exe
# Execução única / recuperação de backlog:
& C:/Users/User/acessoja-app/.venv-py312/Scripts/python.exe manage.py process_notifications --batches 100
```

O script tenta novamente a cada 30 segundos, inclusive após erro do lote. Encerrar
com Ctrl+C. Não há agendamento persistente instalado na máquina pelo agente.

### Homologação Web isolada

Frontend `http://localhost:7355`; API `http://localhost:8055`.
Banco local exclusivo `db_evo05.sqlite3`; não usa nem migra o banco de outra worktree.

```powershell
# Terminal 1 — raiz da worktree
$env:SECRET_KEY='evo05-local-development-only-not-production'
$env:DEBUG='True'
$env:DATABASE_URL='sqlite:///./db_evo05.sqlite3'
$env:CORS_ALLOWED_ORIGINS='http://localhost:7355'
$env:CSRF_TRUSTED_ORIGINS='http://localhost:7355'
& C:/Users/User/acessoja-app/.venv-py312/Scripts/python.exe manage.py runserver localhost:8055 --noreload

# Terminal 2 — frontend (FVM no PATH; instalação local disponível no Pub Cache)
cd frontend
& C:/Users/User/AppData/Local/Pub/Cache/bin/fvm.bat flutter build web --dart-define=API_BASE_URL=http://localhost:8055
cd ..
& C:/Users/User/acessoja-app/.venv-py312/Scripts/python.exe -m http.server 7355 --bind localhost --directory frontend/build/web

# Terminal 3 — repetir as variáveis Django do terminal 1 e iniciar o worker
& ./scripts/notification-worker.ps1 -PythonExe C:/Users/User/acessoja-app/.venv-py312/Scripts/python.exe
```

`prepare_notification_demo` cria uma conta sintética apenas com DEBUG=True, imprime
senha temporária uma vez e não redefine credenciais existentes. Não usar em produção.
O aviso fictício de foto demonstra o tratamento de destino indisponível, não uma
fotografia real moderada. Testes de fotos usam o fluxo real com arquivos sintéticos.

## Validação

Resultados finais e limitações de ambiente ficam no relatório de validação desta
entrega. Homologação visual humana no Chrome e TalkBack em aparelho são etapas
distintas dos testes automatizados; não são declaradas aprovadas por inferência.

A exportação pessoal existente inclui notificações próprias, preferências e silêncios,
sem copiar motivos de moderação ou metadados de terceiros. A integração também corrige
o contexto do índice público do mapa quando há sessão autenticada: a projeção pública
não pode usar a chave/contexto privado da conta. Há teste de regressão com avaliação
privada que não aparece no índice.

Resultados reais: [validação EVO-05](./EVO05_VALIDACAO.md).

### Refinamento visual aprovado para implementação

A seleção de recursos nas preferências reutiliza `AccessibilityCategoryCarousel`,
o mesmo componente dos detalhes e do comparador, com dimensões do catálogo oficial.
A troca de categoria e a marcação dos recursos não fazem chamadas HTTP. Escolhas de
outras categorias continuam no rascunho, e uma contagem discreta anuncia o total.
O botão fixo **Salvar preferências** envia somente os recursos ao contrato existente.
Os controles de adesão/categorias mantêm seu comportamento anterior e não alteram o
perfil pessoal. Desligar avisos preserva tanto os recursos salvos quanto o rascunho.
Falhas permitem tentar novamente sem perder escolhas; sair com alterações pendentes
exige confirmação de descarte. Logout/troca de conta limpa o rascunho e invalida respostas
atrasadas, incluindo confirmações de salvamento da conta anterior.
