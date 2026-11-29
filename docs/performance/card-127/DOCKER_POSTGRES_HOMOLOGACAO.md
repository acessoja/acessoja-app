# Card 127 — homologação HTTP do Docker DEV com PostgreSQL

Este roteiro é **posterior** ao ensaio de SQLite + WSGI/200 locais do slide 13. Não substitua os números anteriores pelos daqui sem executar a medição. O novo ambiente é local, com Django em Docker, PostgreSQL \`acessoja_dev\`, e 423 locais / 10.623 avaliações / 846 fotos **segundo o relatório de carga demonstrativa de 29/11/2026**. Esses dados são simulados, não são resultados observados por este script.

## Importante: preservar a máquina de demonstração

- O benchmark faz apenas GET, sem migrações, seeds, escrita ou uso de credenciais.
- A origem deve ser HTTP loopback, por padrão \`http://127.0.0.1:8000\`. **Não rodar na produção.**
- Executar fora do horário dos prints/apresentação; requisições concorrentes podem temporariamente tornar a API lenta.
- **Não** iniciar pelo benchmark de 100 concorrentes. O preflight verifica um acesso antes de começar e os níveis crescem até 100 somente se o nível anterior passar.
- Salvar a configuração atual e garantir que a carga tenha backup. A árvore local tem arquivos não rastreados importantes: não usar \`git clean\`, \`git reset --hard\` ou \`git add .\`.

## Executar sem alterar a árvore de trabalho atual

A partir de \`C:\Users\User\acessoja-app\`, com Python e Git disponíveis:

\`\`\`powershell
git fetch origin
git worktree add ..\acessoja-benchmark origin/test/card127-docker-postgres-20261129
cd ..\acessoja-benchmark
\`\`\`

Esse worktree contém **código independente** do Docker em execução; faz GET no serviço da máquina original. Não há necessidade de criar/rodar outro Django.

### 1. Pré-teste; se falhar, não gerar carga

\`\`\`powershell
curl.exe -o NUL -sS -w "HTTP=%{http_code} tempo=%{time_total}s\n" --max-time 15 "http://127.0.0.1:8000/api/locais/indice-mapa/"
curl.exe -o NUL -sS -w "HTTP=%{http_code} tempo=%{time_total}s\n" --max-time 15 "http://127.0.0.1:8000/api/locais/?paginated=true&page=1&page_size=5"
\`\`\`

Se \`/api/locais/\` ainda der timeout, **não usar esse endpoint para a carga**. Primeiro documentar a falha e otimizar a listagem com perfil de SQL e testes de regressão em outro PR.

### 2. Smoke mínimo do índice do mapa

\`\`\`powershell
python scripts/performance/card127_docker_dev.py --endpoint mapa --niveis 1 5 --amostras 10 --repeticoes 1 --aquecimento 1
\`\`\`

Esse smoke não é resultado para slide; verifica o comportamento do runner. Os relatórios ficam em \`reports/performance/docker-dev-...\`.

### 3. Medição oficial — índice do mapa

Após o smoke e a confirmação de que o dispositivo não está sendo usado para demonstração:

\`\`\`powershell
python scripts/performance/card127_docker_dev.py --endpoint mapa --niveis 1 10 25 50 100 --amostras 100 --repeticoes 3 --aquecimento 5 --timeout 12
\`\`\`

O runner **para** se ocorrer taxa de falhas superior a 1% ou p95 superior a 2 segundos em uma rodada. Para investigar cenários acima da referência, só permitir aumento posterior em bancada isolada, nunca no ambiente de apresentação.

### 4. Medição da listagem (somente quando passar no pré-teste)

\`\`\`powershell
python scripts/performance/card127_docker_dev.py --endpoint listagem --niveis 1 10 25 50 100 --amostras 100 --repeticoes 3 --aquecimento 5 --timeout 12
\`\`\`

Ao terminar, consultar o JSON e CSV. Guardar os brutos, ambiente, versão do código e execução sem misturar níveis não executados. **Não** copiar tempos do índice do mapa para a listagem: são endpoints diferentes.

## Metodologia e interpretação

- A unidade de concorrência é a quantidade solicitada de **requisições HTTP simultâneas**, e não usuários únicos/sessões reais.
- O cliente é Python \`urllib\` com threads; uma mesma origem em loopback; \`Cache-Control: no-cache\`.
- p50/p95 são calculados sobre **todas** as tentativas, inclusive falhas/timeout; p95 das respostas 200 está no JSON como \`p95_sucessos_ms\`; sempre apresentar também falhas.
- Cada rodada usa 100 amostras nos ensaios oficiais; três repetições por nível; apresentar mediana dos p95 das repetições concluídas.
- O arquivo \`resultado.json\` registra o protocolo e o \`rodadas.csv\` registra as medidas. Se interromper, o resultado **não equivale** a 100 concorrentes homologados.
- Para alegar ganho percentual, medir novamente o **mesmo endpoint com mesmos dados, versão de software, hardware, workers e protocolo** antes e depois de uma melhoria implementada e revisada.
- Django runserver/WSGI de desenvolvimento, mesmo em Docker, **não permite afirmar capacidade de produção**.

## Outros testes e publicação no GitHub

Após registrar a baseline, diagnosticar \`/api/locais/\` com perfil de consultas e EXPLAIN/ANALYZE em uma base segura, implementar melhoria isolada e fazer regressão de filtros, ordenação, paginação, permissões, acessibilidade e respostas. Só depois medir o mesmo cenário outra vez.

Executar no branch com as alterações, não na máquina de apresentação, o Quality Gate existente: \`python manage.py check\`, \`pytest\`, \`flutter analyze\`, \`flutter test\`, e os testes focados de desempenho (conforme \`QUALITY.md\`). Qualquer modificação de backend exige nova homologação do Android.

Para o slide, sugerir título: **“Homologação local — Docker/PostgreSQL (423 locais)”**. Campos a preencher **após a execução real**: cenário/endpoint, 1/10/25/50/100 concorrentes solicitados, p95, erros, requisições/s, máquina, workers e observações. Manter a legenda “ambiente local; não representa produção; dados simulados”. O slide anterior de SQLite/200 locais permanece como evidência de bancada distinta, não como baseline estatisticamente comparável.
