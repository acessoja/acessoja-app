# Card 127 — primeira coleta Docker DEV/PostgreSQL (29/11/2026)

## Proveniência e escopo

Resultados transcritos **dos logs PowerShell enviados pelo integrante**, provenientes de
`scripts/performance/card127_docker_dev.py` no worktree de
`origin/test/card127-docker-postgres-20261129`.
Não houve execução no ambiente do assistente. Os artefatos CSV/JSON originais
ainda permanecem na máquina local e **não foram anexados ao GitHub**.
A versão do código de benchmark usada nos logs era `e8e11d3`.

Ambiente informado previamente pela equipe: API Django/DRF no Docker DEV,
PostgreSQL local (`acessoja_dev`), com 423 locais, 10.623 avaliações e
846 imagens ilustrativas. O dataset é **demonstrativo**. As contagens
originam-se do relatório da carga, não de uma medição independente desta coleta.
Endpoint medido: **GET `/api/locais/indice-mapa/`**.
A unidade de concorrência é o número de **requisições simultâneas solicitadas**;
não foram instrumentados usuários reais nem workers efetivamente ocupados.
Máquina, rede, workers, versão do container, controle de cache e métricas de CPU
durante o teste não foram inventariados nesta coleta.

## Smoke inicial (10 amostras / nível; 1 repetição)

| Concorrência | p95 | Falhas | Vazão sucessos |
| ---: | ---: | ---: | ---: |
| 1 | 118,946 ms | 0/10 | 9,473 req/s |
| 5 | 325,358 ms | 0/10 | 17,191 req/s |

Artefatos informados: `reports/performance/docker-dev-20261129T215945Z/`
(somente na máquina do integrante).

## Teste principal (100 amostras / repetição)

| Concorrência | Repetição | p95 | Falhas | Vazão sucessos |
| ---: | ---: | ---: | ---: | ---: |
| 1 | 1 | 108,213 ms | 0/100 | 11,278 req/s |
| 1 | 2 | 114,207 ms | 0/100 | 11,248 req/s |
| 1 | 3 | 113,485 ms | 0/100 | 11,410 req/s |
| 10 | 1 | 566,813 ms | 0/100 | 21,996 req/s |
| 10 | 2 | 573,924 ms | 0/100 | 21,381 req/s |
| 10 | 3 | 569,162 ms | 0/100 | 21,434 req/s |
| 25 | 1 | 2181,662 ms | 0/100 | 17,966 req/s |

A rotina encerrou o teste **intencionalmente** ao ultrapassar a referência
de p95 <= 2000 ms em 25 requisições solicitadas.
`estado=interrompido_por_latencia`.
Os níveis de 50 e 100 **não foram executados**; 25 possui apenas 1 repetição,
não a mesma robustez amostral de 1 e 10. Total: **700 requisições medidas,
0 falhas**, mais aquecimento fora da amostra. O p95 de 25 não atende a referência
operacional, mesmo sem erros HTTP.

Artefatos informados: `reports/performance/docker-dev-20261129T220002Z/`
(somente na máquina do integrante).

## Resumo válido para slide (parcial, não homologação de 100)

| Concorrência solicitada | p95 em ms | Amostras | Repetições | Status |
| ---: | ---: | ---: | ---: | --- |
| 1 | 113,485 | 300 | 3 | abaixo de 2000 ms |
| 10 | 569,162 | 300 | 3 | abaixo de 2000 ms |
| 25 | 2181,662 | 100 | 1 | acima de 2000 ms; parada de segurança |
| 50 | não medido | — | 0 | não executado |
| 100 | não medido | — | 0 | não executado |

Os números antigos de SQLite/WSGI/200 locais foram coletados em **outro endpoint
(`/api/locais/`), banco e configuração**. Não representam um antes/depois
comparável do índice do mapa. Não afirmar ganho percentual ou capacidade para
100 usuários.

## Próxima etapa

1. Guardar os CSV/JSON originais da máquina local e registrar hash SHA256 dos
   arquivos, commit do backend, configuração do processo e hardware.
2. Registrar status de `/api/locais/`, ainda com timeout acima de 30 s,
   como **problema separado** de listagem/serialização.
3. Coletar dados de CPU, memória, conexões e tempo de SQL **sem alterações em
   dados** para atribuir a causa do crescimento de p95; no ambiente de
   demonstração evitar novos testes agressivos.
4. Só após melhoria focalizada, testes e comparação no **mesmo** ambiente
   repetir a carga gradual. Atingir 50/100 requisições não deve ser
   anunciado antes de medir com segurança.

## Slide — texto curto

**Título:** API do mapa em Docker/PostgreSQL — p95 sob concorrência

**Nota:** 423 locais demonstrativos; 100 amostras por rodada; 3 repetições
para 1 e 10, uma para 25. 0 falhas nas 700 requisições medidas. A referência
de 2 segundos foi excedida em 25 requisições concorrentes (2,182 s).
Por segurança, não se testaram 50/100. Não representa produção nem
quantidade comprovada de usuários simultâneos.
