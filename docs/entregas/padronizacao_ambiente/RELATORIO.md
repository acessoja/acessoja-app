# AcessoJá — Padronização local de ambiente Android (pacote incremental)

## Base inspecionada

Arquivo recebido: `AcessoJa_Atualizado_V2.zip` (1.022 entradas). O ZIP foi enviado **sem `.git/`**, portanto não permite reconstruir o branch real, o último commit, o estado de staging nem calcular com segurança um diff contra o GitHub. Não foi realizado acesso ao Git local do usuário.

Observações diretas da base:

- `frontend/lib/config.dart` expõe `API_BASE_URL`, `STADIA_MAPS_ENABLED` e `STADIA_API_KEY` como variáveis de compilação.
- `frontend/lib/map_tile_configuration.dart` mantém `alidade_smooth`/`alidade_smooth_dark` e cabeçalho `Authorization` para tiles.
- `acessoja/settings.py` requer `SECRET_KEY`, `DEBUG` e `DATABASE_URL`. Suporta SQLite e PostgreSQL via URL.
- `frontend/.fvmrc` fixa Flutter 3.47.4; documentação do repositório recomenda Python 3.12 e Java 17.
- Já existem `scripts/dev.ps1`, `scripts/setup-dev.ps1` e `scripts/preparar_pc_novo.ps1`, mas a inicialização anterior não automatizava por completo o fluxo Stadia + ADB reverse + verificação de API para Android físico.
- Há `dados_iniciais/catalogo_anapolis.json`; carregá-lo é opcional e altera somente o banco explicitamente selecionado.
- O ZIP anterior continha backups SQLite (`db.sqlite3.backup_*`); esses **não foram incluídos** neste pacote incremental.
- `docs/entregas/correcoes_integradas/RELATORIO.md` registra testes anteriores e limitações de homologação no Android. São **evidências relatadas pelo desenvolvimento anterior**, não testes reexecutados nesta entrega.

## Arquivos adicionados (sem sobrescrever código atual)

| Arquivo | Finalidade |
| --- | --- |
| `scripts/preparar_ambiente_local.ps1` | Ambiente Python, dependências e arquivos locais sem apagar configurações existentes; migrations e carga somente com flags explícitas |
| `scripts/iniciar_backend.ps1` | `manage.py check` e servidor Django em localhost; opção Wi-Fi com aviso |
| `scripts/iniciar_android.ps1` | Descoberta ADB, seleção Android, `adb reverse`, checagem `/api/locais/`, Flutter via JSON local e suporte USB/emulador/Wi-Fi |
| `frontend/config/dev.example.json` | Exemplo sem chave de API |
| `frontend/config/.gitignore` | Regra de versionamento local: somente arquivos de exemplo podem entrar no Git neste diretório |
| `docs/desenvolvimento/ANDROID_AMBIENTE_PADRONIZADO.md` | Instalação, execução, diagnóstico e Git |
| `docs/entregas/padronizacao_ambiente/RELATORIO.md` | Auditoria, resultados e pendências |
| `LEIA_PRIMEIRO.txt` | Orientações do ZIP incremental |

Não alteramos telas, modelos, migrations, API, persistência de dados ou scripts antigos. Este ZIP **não inclui** chave Stadia, banco ou mudanças do aplicativo já presentes na cópia local.

## Validação realizada nesta entrega

- Inspeção de origem dos arquivos citados no ZIP fornecido.
- Geração de JSON de exemplo válido, sem segredos.
- Verificação de estrutura de pastas, nomes e conteúdo do ZIP incremental.
- **Não executados aqui:** PowerShell 5.1, `pip install`, `flutter pub get`, `flutter analyze`, `flutter test`, Pytest, compilação APK, servidor Django e homologação no Android físico. Não há como declarar aprovação dessas etapas nesta execução.

## Pendências

1. Aplicar os novos arquivos em uma cópia do repositório e testar sintaxe no PowerShell 5.1.
2. Configurar `frontend/config/dev.local.json` em cada máquina com a chave **de cliente** Stadia. Não enviar a chave ao Git.
3. Validar `adb devices`, `adb reverse`, Django e `/api/locais/` no Android físico.
4. Confirmar tiles Stadia nos dois temas, carga de estabelecimentos paginados, filtros, login e favoritos. A execução anterior não comprovou todos esses fluxos com API acessível.
5. Avaliar qual banco será usado em outro computador; SQLite novo começa vazio. PostgreSQL exige configuração e serviço locais independentes.
6. Auditar `git status`/diff no **repositório real**, escolher uma branch, revisar segredos e executar os testes antes de abrir PR para `develop`.
7. O update do Graphify indicado na entrega anterior falhou por incompatibilidade NumPy/Python; a padronização de ambiente não corrige esse problema.

## Comandos sugeridos para revisão do Git

```powershell
git status --short
git branch --show-current
git diff --stat
git check-ignore -v .env frontend/config/dev.local.json
git diff --check
```

Não houve criação de branch, commit, push, merge, remoção de dados, alteração de migrations ou execução de tarefas Git de escrita por este pacote.
