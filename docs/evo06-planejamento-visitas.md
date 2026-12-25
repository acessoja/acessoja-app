# EVO-06A + EVO-06B — planejamento privado

Base confirmada por `git ls-remote`: `a4311d964bcab4e72df27d3bc3bb722e3bbc4419` em `origin/develop`.
Branch: `feat/evo06-planejamento-visitas`.

## Contrato

`/api/favoritos/planos-visita/`: GET paginado (20), POST; `/{id}/`: GET, PATCH, DELETE.
Conta exclusivamente da sessão; respostas sem cache. Filtro `local` retorna o plano ativo daquele local.
PATCH exige `revisao`; DELETE recebe JSON `{"revisao": n}`. Conflitos e criação duplicada retornam 409.
Não repetir automaticamente uma escrita cuja resposta se perdeu: reconsultar o plano antes de decidir.

Campos: local interno, data e horário opcionais, recursos e essenciais por ID V3, origem dos critérios,
checklist (até 40 itens de 240 caracteres), estado active/completed/cancelled, revisão, data da edição.
Data e horário representam o relógio local do estabelecimento, sem conversão UTC ou agendamento.
Não são promessa de funcionamento. Um plano ativo por usuário/local é garantido no banco.
IDs retirados anteriormente selecionados podem permanecer para não perder o rascunho; novos IDs inválidos são rejeitados.

O plano não cria favorito, lista, relato, avaliação, visita, pontos ou histórico de rota.
A nota pertence ao EstadoPessoalLocal e continua sendo editada pelo diálogo pessoal existente.
A exportação inclui visit_plans; exclusão de conta/local remove os planos por CASCADE.
Não há GPS, nota duplicada ou evidência privada no modelo, nem envio do checklist a serviços externos.

## Interface

Atalhos na ficha, painel e cartões de Meus lugares; acesso a Visitas planejadas sem aba principal nova.
Critérios temporários usam o seletor existente com carrossel opcional de categorias; essenciais vêm primeiro.
Checklist é independente dos alertas. A rota usa PlaceRouteRequest e o callback oficial, mantendo a tela montada.
Visitantes trabalham em memória. Login é solicitado para salvar, com revalidação e confirmação explícita.
OSM sem vínculo usa ExternalPlaceRegistration; não é cadastrado ao abrir o plano.
Troca de sessão invalida a tela, exceto a autenticação explicitamente iniciada pelo visitante para salvar.

## Homologação local

Frontend: http://localhost:7357 — backend: http://localhost:8066.
SQLite exclusivo desta worktree: evo06-local.sqlite3 (não versionar, não contém cópia de produção).
O banco começa vazio; cadastrar conta de teste pela interface e usar os fluxos de local existentes.

PowerShell, na raiz da worktree:

```powershell
$env:SECRET_KEY='evo06-local-test-only'
$env:DATABASE_URL='sqlite:///C:/Users/User/acessoja-evo06/evo06-local.sqlite3'
$env:DEBUG='True'
$env:ALLOWED_HOSTS='localhost,127.0.0.1'
& C:/Users/User/acessoja-app/.venv-py312/Scripts/python.exe manage.py migrate
& C:/Users/User/acessoja-app/.venv-py312/Scripts/python.exe manage.py runserver 127.0.0.1:8066 --noreload
```

Em outro terminal, na pasta frontend:

```powershell
& C:/Users/User/AppData/Local/Pub/Cache/bin/fvm.bat flutter build web --no-pub --dart-define=API_BASE_URL=http://localhost:8066
& C:/Users/User/acessoja-app/.venv-py312/Scripts/python.exe -m http.server 7357 --bind 127.0.0.1 --directory build/web
```

## Validação

Pytest direcionado: 32 passaram, 1 ignorado, incluindo listas e privacidade.
Após endurecimento do contrato: os 7 testes específicos do plano passaram novamente; Django check sem problemas.
Migration aplicada em SQLite vazio e makemigrations --check --dry-run sem alterações.
Flutter: 8 testes direcionados passaram (visitante 320px/200%, sessão, critérios, compatibilidade e listas).
Flutter analyze sem apontamentos. Build Web JavaScript aprovado; dependência legada de armazenamento não suporta Wasm.

Homologação visual manual Chrome, TalkBack e integração real GPS/OSRM permanecem manuais.
O ambiente local não possui os dados reais de estabelecimentos ou de catálogo municipal importado.
