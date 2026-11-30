# Ambiente local Docker e Android

## Requisitos

Windows 10/11 com WSL2, Docker Desktop em Linux containers e integração WSL ativa; PowerShell 5.1 ou 7; Flutter 3.47.x (FVM respeita `frontend/.fvmrc`), Java 17, Android SDK e Platform-Tools (`adb`). Python 3.12 é necessário somente para o modo Django local sem Docker. Compose 2.30 ou posterior é necessário para ler os arquivos `env_file` em formato raw.

## Primeiro uso

Na raiz do clone, execute:

```powershell
.\scripts\setup-docker.ps1
```

O script valida Docker/Compose e ADB, cria `frontend/config/dev.local.json` sem substituir um existente e gera `.env.docker.local` e `.env.docker.pg` com gerador criptográfico .NET quando ambos estiverem ausentes. Não exige Python local e não exibe credenciais. Se ambos já existirem, confere campos obrigatórios e correspondência entre `DATABASE_URL` e PostgreSQL sem revelar valores. Se apenas um existir, interrompe sem alterar arquivos. Adicione sua chave Stadia somente em `frontend/config/dev.local.json`.

## Uso diário

```powershell
.\scripts\dev-docker.ps1
```

O iniciador cria somente quando ausentes a rede `acessoja-dev` e os volumes `acessoja-postgres-dev` e `acessoja-media-dev`; recursos existentes são reutilizados. O Compose constrói `acessoja-backend-dev:latest` apenas se a imagem ainda não existir. Use `-Build` para reconstrução explícita; sem a opção, a imagem existente é reutilizada. O Compose aguarda PostgreSQL e Redis, aplica migrations e inicia Django em `http://127.0.0.1:8000`. PostgreSQL persiste no volume `acessoja-postgres-dev`; mídia usa `acessoja-media-dev`. Não use `down -v`.

Conecte o Android por USB, habilite depuração USB e autorize o computador. Em seguida:

```powershell
.\scripts\iniciar_android.ps1 -Docker
```

O iniciador reutiliza `dev-docker.ps1`, configura `adb reverse`, verifica `/api/locais/`, lê a chave Stadia sem imprimi-la e inicia `flutter run --profile`. O app usa a API local por USB. Os tiles Stadia usam automaticamente o estilo claro ou escuro selecionado no aplicativo. Para emulador, omita `-Docker` se o backend já estiver ativo e use `-Modo emulador`; para Wi-Fi veja `Get-Help .\scripts\iniciar_android.ps1 -Detailed`.

Se o PostgreSQL já foi inicializado com outras credenciais, a preparação para sem alterar arquivos ou volume. Restaure o par de configurações correspondente ao banco ou planeje a alteração de senha dentro do PostgreSQL; mudar somente `.env` não troca a senha gravada no banco.

Para ver os logs: `docker compose -f compose.dev.yaml logs -f app db cache`. Para parar sem excluir dados: `docker compose -f compose.dev.yaml stop`. Para subir novamente: `docker compose -f compose.dev.yaml start`.

## Dados demonstrativos

Migrations rodam automaticamente, são idempotentes e preservam os dados. A carga do catálogo permanece opcional e só deve ser feita após conferir que o arquivo `dados_iniciais/catalogo_anapolis.json` existe e que o banco ativo é o desejado. Para Compose, execute:

```powershell
docker compose -f compose.dev.yaml exec app python manage.py carregar_catalogo_demo --arquivo dados_iniciais/catalogo_anapolis.json
```

O comando de carga é idempotente conforme a implementação atual. Não existe rotina automática de criação de usuário moderador.

## Configurações privadas

`.env.docker.local`, `.env.docker.pg`, `.compose-dev-vars`, `frontend/config/dev.local.json`, backups e ambientes virtuais estão ignorados pelo Git e pelo contexto Docker. O arquivo Stadia é uma chave de cliente: não use chave administrativa. Nunca cole valores de credenciais em issues, logs ou commits.

## Diagnóstico

- `docker compose ... ps`: serviços e healthchecks.
- `docker compose ... logs app`: erro de migration ou inicialização.
- `docker compose ... exec app python manage.py check`: validação Django.
- `adb devices`: aparelho autorizado.
- Se API responder por USB, mas mapas não carregarem, confira a chave Stadia local e conectividade do telefone. A API e os tiles são serviços independentes.
- Se houver arquivo Docker parcial ou credenciais divergentes, restaure o par correspondente ao banco ou planeje a troca de senha no próprio PostgreSQL; não remova o volume.
- Reconstrua a imagem explicitamente com `.\scripts\dev-docker.ps1 -Build`.
