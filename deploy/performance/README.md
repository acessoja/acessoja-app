# Bancada de performance AcessoJá

Projeto Docker Compose isolado da stack de staging e da stack de desenvolvimento. Usa PostgreSQL 16, Redis 7 e a imagem Django/Gunicorn construída pelo Dockerfile existente. A configuração local de Gunicorn usa os handlers de log seguros de `acessoja.settings`; o arquivo de Gunicorn de staging pressupõe os handlers específicos do `settings_staging`. PostgreSQL e Redis ficam sem portas publicadas; somente a API é exposta em `127.0.0.1:18081`. A rede Compose padrão permite chegar à API publicada pelo host; os serviços geográficos usados no teste estão substituídos por um stub da bancada.

O backend usa `acessoja.settings` com `APP_ENV=local` e recebe explicitamente PostgreSQL e Redis. O settings local deixa de ler credenciais de `.env` para qualquer chave já definida no ambiente. Nenhuma chave Stadia é necessária para ensaios de API. Overpass e Nominatim são apontados para o stub determinístico privado da bancada; tráfego geográfico não alcança serviços públicos. O stub retorna coleções vazias e não substitui a implementação original do aplicativo.

## Credenciais privadas

Crie `deploy/performance/.env.performance` localmente, fora do Git (o padrão `.env.*` já é ignorado). Gere valores alfanuméricos aleatórios e não os cole em comandos, tickets ou relatórios. O arquivo precisa conter apenas:

```dotenv
PERF_DB_PASSWORD=<valor aleatório privado>
PERF_SECRET_KEY=<chave aleatória com pelo menos 50 caracteres>
```

## Iniciar ou reiniciar

Na raiz do repositório, em PowerShell:

```powershell
docker compose --env-file deploy/performance/.env.performance -f deploy/performance/compose.yaml up -d --build
```

Ver estado e saúde:

```powershell
docker compose --env-file deploy/performance/.env.performance -f deploy/performance/compose.yaml ps
python scripts/probe_readiness.py --url http://127.0.0.1:18081/health/ready/
```

Os serviços usam o driver de logging Docker `none` da bancada, portanto `docker compose logs` não fornece saída. Para diagnóstico de startup, use um comando pontual `docker compose ... run --rm --no-deps app python manage.py check` sem imprimir variáveis de ambiente.

Parar mantendo os volumes e dados:

```powershell
docker compose --env-file deploy/performance/.env.performance -f deploy/performance/compose.yaml stop
```

Não use `down -v`, não remova os volumes nomeados e não execute comandos Compose sem o arquivo e projeto desta bancada. Não use estes comandos sobre outros projetos.

## Comprovações da bancada

Antes de qualquer carga: aguarde `db` e `cache` saudáveis; confirme `DATABASE_URL` sem imprimir sua senha, `connection.vendor == "postgresql"`, o nome `acessoja_performance`, consulta SQL `SELECT 1`, leitura/escrita no cache Django, migrations no banco isolado e `/health/ready/` em `http://127.0.0.1:18081/health/ready/`. Registre somente resultado e configuração sem segredos. A subida da stack, por si só, não comprova essas verificações.

Após essas verificações, carregar os 10 mil locais sintéticos determinísticos, idempotentes e compatíveis com os choices e constraints atuais:

```powershell
docker compose --env-file deploy/performance/.env.performance -f deploy/performance/compose.yaml exec -T app python deploy/performance/seed_places.py
```

`api_baseline.js` preserva o perfil misto original de pior caso: quatro endpoints reais internos, em sequência por VU, sem reuso de ETag e sem invocar provedores externos. `map_index_profiles.js` fornece primeira utilização e uso continuado com ETag; `endpoint_profiles.js` mede endpoints individualmente com checks semânticos. Use k6 em container na rede da bancada; a execução deve registrar duração, VUs, imagem/digest do k6, dados carregados e saída integral.

CPU e RAM do host, versões das ferramentas, carga e limitações devem acompanhar cada execução. As verificações iniciais estão em [RELATORIO.md](./RELATORIO.md); o diagnóstico aprofundado está em [RELATORIO_DIAGNOSTICO.md](./RELATORIO_DIAGNOSTICO.md); o diagnóstico de causa raiz está em [RELATORIO_CAUSA_RAIZ.md](./RELATORIO_CAUSA_RAIZ.md); os resultados e otimizações do Ciclo 03 estão em [RELATORIO_CICLO03.md](./RELATORIO_CICLO03.md). Os arquivos brutos anteriores permanecem em [results/](./results/). A massa passou a 10.001 locais após o cenário sintético de atualização de versão; não misture esse estado com as medições de 10.000 locais.

`api_baseline.js` permanece o cenário desfavorável original. `map_index_profiles.js` mede primeira utilização e revalidação com ETag. `endpoint_profiles.js` mede lista, descoberta e filtro vazio com checks de contagem e IDs. `instrument_backend.py` e `profile_backend.py` são sondas de processo para o container isolado; seus tempos não devem ser confundidos com HTTP via Gunicorn. `simulate_index_update.py` escreve um único local sintético e recusa repetição, por isso não faz parte de uma rodada normal de carga.
