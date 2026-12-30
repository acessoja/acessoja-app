# EVO-10A + EVO-10B ? release e disponibiliza??o controlada

## Decis?o atual: BLOQUEAR publica??o externa

Base atualizada em 30/12/2026: `origin/develop` @ `a8c25f8cd70a47b86961b5b7f98b19ec03a206b0`.
Branch `feat/evo10-release-ambientes`, worktree `C:/Users/User/acessoja-evo10`.
Vers?o do projeto: **1.0.0+1**, Flutter **3.47.4**, Dart **3.13.3**.
Esta entrega ? uma ?rvore modificada, sem commit: o SHA identifica a base, n?o cont?m as altera??es.
Manifestos dos builds registram `dirty=true`. N?o houve commit, push, merge ou publica??o.

Pend?ncias externas: dom?nio/DNS, servidor autorizado, certificado p?blico HTTPS, SMTP entregue,
PostgreSQL/Redis persistentes reais, pol?tica/contato de privacidade ratificados, CIDRs do piloto,
backup externo com restaura??o ensaiada e teste em Android f?sico. Aus?ncia de evid?ncia n?o ? aceite.
N?o contratar servi?os nem publicar para concluir esta implementa??o.

## Pr?-requisitos Card 126 e Card 38

Consulta somente leitura em 30/12/2026 ao quadro [acessoja2](https://trello.com/b/lY9UJJPe/acessoja2).
As refer?ncias hist?ricas de numera??o no reposit?rio n?o s?o a fonte de verdade do planejamento atual.
Evid?ncia resumida: [prerequisitos.json](evo10/evidencias/prerequisitos.json).

| Pr?-requisito atual | Estado observado | Consequ?ncia para esta candidata |
| --- | --- | --- |
| [Card 126 ? ambiente t?cnico HTTPS](https://trello.com/c/Yyu8sqBV) | A fazer 2027; complete=false | BLOQUEADO: falta ambiente HTTPS independente do PC, persist?ncia real, restore, SMTP e monitoramento comprovados |
| [Card 38 ? fechamento t?cnico](https://trello.com/c/pnwy4wUZ) | Finalizado; complete=true | Fechamento anterior registrado, n?o comprova gate/E2E/builds/aprova??o do SHA atual modificado |
| [EVO-10A](https://trello.com/c/QrEA5Gkz) e [EVO-10B](https://trello.com/c/7ULnfkRS) | A fazer 2027 | Implementa??o local desta entrega; nenhum estado remoto alterado |

Card 126 exige CA126-01 HTTPS real, CA126-02/03 seguran?a/segredos, CA126-04 persist?ncia entre
rein?cios, CA126-05 backup COM restore, CA126-06 observabilidade, CA126-07 fluxos reais e
CA126-08 documenta??o reproduz?vel. Esta entrega prepara/configura e verifica contratos locais;
CA126-01/04/05/06/07 no alvo real continuam bloqueados. Card 38 exige gate do SHA candidato,
jornadas, privacidade, builds, m?tricas, matriz de evid?ncias e aprova??o t?cnica; o estado Finalizado
n?o substitui essas evid?ncias para a nova ?rvore. N?o confundir com os Cards 38?39 hist?ricos de
proveni?ncia, que tamb?m permanecem cobertos pelos testes existentes.

A base reaproveitada tem proxy, SMTP ass?ncrono, di?rio de exclus?es, health, logs seguros e backup:
[homologa??o segura](HOMOLOGACAO_SEGURA.md), [evid?ncias de seguran?a](EVIDENCIAS_SEGURANCA.md).
A release n?o recria provisionamento do Card 126. Card 123 (homologa??o com usu?rios) n?o foi
executado nem ? declarado conclu?do; m?dulo Sa?de permanece fora deste ciclo.

## Configura??o por ambiente

| Ambiente | Django | Flutter p?blico |
| --- | --- | --- |
| Desenvolvimento | `acessoja.settings`, APP_ENV=local, .env local | [local.json](../frontend/config/local.json), localhost ou IP da rede expl?cito |
| Homologa??o | `acessoja.settings_staging`, APP_ENV=staging | [staging.json](../frontend/config/staging.json), substituir dom?nio de exemplo |
| Release | `acessoja.settings_release`, APP_ENV=release | [release.json](../frontend/config/release.json), substituir dom?nio de exemplo |

Release reutiliza integralmente a pol?tica fail-closed da homologa??o. N?o l? .env local.
Exige DEBUG=False, chave forte privada, hosts expl?citos, CORS/CSRF HTTPS expl?citos,
PostgreSQL, Redis compartilhado, SMTP TLS, proxy restrito, cookies seguros/HttpOnly/SameSite,
logs e di?rio de exclus?es privados. `APP_VERSION` e `COMMIT_SHA` completo s?o obrigat?rios.
`/health/live/` retorna vers?o/SHA nos headers `X-App-Version`/`X-Commit-SHA`.
O estado de `/health/ready/` inclui banco, cache, fila de e-mail e identidade do di?rio.
Nenhum corpo/URL com dados pessoais ? adicionado aos logs.

`check --deploy` mant?m W005/W021 vis?veis: HSTS 3600s sem includeSubDomains/preload ? decis?o
conservadora herdada do piloto; n?o autoriza submiss?o ? lista preload nem dom?nio amplo.
N?o silenciar avisos para apresentar um gate artificialmente limpo.

Copiar [.env.release.example](../.env.release.example) para arquivo privado FORA do checkout,
substituir placeholders, configurar `STAGING_ENV_FILE` apontando para esse arquivo (nome herdado),
`APP_ENV=release`, `DJANGO_SETTINGS_MODULE=acessoja.settings_release`, vers?o e SHA.
O compose existente agora propaga esse perfil para API, mail, manuten??o e backup.
N?o conectar staging e release aos mesmos volumes/banco: usar hosts distintos ou nomes de projeto
Compose distintos, escolhidos explicitamente pela opera??o. Manter volumes e sub-redes sem colis?o.
O JSON local Web aponta para localhost. O exemplo [local.android.json](../frontend/config/local.android.json)
aponta para `10.0.2.2` no emulador Android, preservando o padr?o original; dispositivo f?sico exige IP LAN
expl?cito ou API HTTPS. Sem dart-define, os fallbacks locais existentes permanecem inalterados.
Segredos s? em ambiente/arquivo privado servidor (0600 ou ACL restrita), nunca nos JSON Flutter.
Chave cliente de mapas ? extra?vel do APK; somente chave p?blica restrita ao aplicativo/dom?nio.

## Builds rastre?veis e depend?ncias

```powershell
$flutter = 'C:/Users/User/fvm/versions/3.47.4/bin/flutter.bat'
python scripts/release_build.py --flutter $flutter --config frontend/config/local.json --target web
python scripts/release_build.py --flutter $flutter --config frontend/config/local.android.json --target apk
# Depois de revisar dom?nios e usar um commit limpo aprovado:
python scripts/release_build.py --flutter $flutter --config frontend/config/release.json --target web
python scripts/release_build.py --flutter $flutter --config frontend/config/release.json --target apk
```

O build Web preserva o processo EVO-09: CanvasKit local (`--no-web-resources-cdn`) e
[shell est?tico versionado](../scripts/prepare_offline_web.py), sem cache de API/tiles/credenciais.
O manifesto fica fora do cache do shell para evitar vers?o circular ou identidade antiga em rollback.
Ao atualizar/reverter, conferir a vers?o do service worker, ativa??o e reload em uma aba nova;
n?o apagar indiscriminadamente rascunhos ou armazenamento privado de usu?rios.
O script n?o faz commit. Bloqueia release de ?rvore suja, Flutter divergente, dom?nios `.example`,
origens HTTP ou chaves JSON n?o permitidas. Usa lockfile estrito e vers?o/build do pubspec.
APK ? **debug assinado com chave de teste**, n?o ? pacote de loja; n?o usar dados reais.
Resultados: `frontend/build/web/` e `frontend/build/app/outputs/flutter-apk/`, com
`release-manifest.json` contendo vers?o, SHA, dirty, Flutter/revis?o e SHA-256 dos arquivos.
Guardar pacote+manifesto juntos; comparar hashes antes da instala??o. Builds reproduz?veis
operacionalmente usam mesmo SDK/lock/config; n?o se promete identidade bin?ria de toolchains externos.
APK assinado para loja fica fora de escopo, sem inventar keystore privado.
O host Android `publicPlaceHost` ? derivado de `PUBLIC_PLACE_ORIGIN` pelo build, preservando EVO-08.
App Links verificados exigem tamb?m assetlinks.json HTTPS com a impress?o do certificado correto;
seguir [EVO-08](evo08-homologacao.md), sem declarar associa??o de dom?nio ou publica??o realizada.

Backend: Python 3.12 e requirements existentes, inclusive geographic e catalog; `pip check` obrigat?rio.
A imagem agora inclui tamb?m depend?ncias de cat?logo. Existem intervalos transitivos/Redis/requests:
para reconstru??o exata, guardar `pip freeze`, wheels aprovadas, digest da imagem, JDK/SDK/Gradle e
manifesto da instala??o homologada; tags base atuais n?o s?o garantia de identidade byte a byte.
N?o atualizar depend?ncias silenciosamente durante a release. A venv usada nos testes est? registrada nas evid?ncias.

## Homologa??o Web no Chrome do PC 2

No PC 2 com backend local, a partir da worktree, preparar venv/depend?ncias e .env local
conforme [homologa??o segura](HOMOLOGACAO_SEGURA.md), usando banco local separado:

```powershell
cd C:/Users/User/acessoja-evo10
python manage.py migrate
python manage.py runserver 127.0.0.1:8000
# Outro terminal:
cd C:/Users/User/acessoja-evo10/frontend
$flutter = 'C:/Users/User/fvm/versions/3.47.4/bin/flutter.bat'
& $flutter pub get --enforce-lockfile
& $flutter run -d chrome --web-hostname 127.0.0.1 --web-port 7357 --dart-define-from-file=config/local.json
```

Se o backend estiver no PC 1: substituir API_BASE_URL explicitamente pelo IP LAN do PC 1;
permitir apenas esse host/origem local no Django e firewall. O padr?o localhost aponta para o PC 2.
HTTP LAN n?o comprova geolocaliza??o em contexto seguro: usar localhost ou HTTPS real para isso.
Homologa??o HTTPS: editar uma c?pia p?blica do JSON staging com dom?nio real e executar:

```powershell
& $flutter run -d chrome --web-port 7357 --dart-define-from-file=config/staging.json
```

Autorizar explicitamente `http://localhost:7357` no servidor N?O ? compat?vel com a pol?tica estrita
HTTPS: para testar autentica??o Web completa do perfil staging, servir o build no mesmo dom?nio HTTPS
pelo proxy existente e abrir esse endere?o no Chrome. O comando acima serve para desenvolvimento
contra a API; n?o substitui a valida??o de cookies/CORS no dom?nio real.

## Smoke reutiliz?vel e aceite

```powershell
python scripts/release_smoke.py --flutter $flutter --report reports/evo10/smoke.json
python scripts/probe_readiness.py --url https://DOMINIO_REAL/health/live/
python scripts/probe_readiness.py --url https://DOMINIO_REAL/health/ready/
python scripts/release_gate.py --area backend
python scripts/release_gate.py --area deployment
python scripts/release_gate.py --area frontend --flutter $flutter
```

Tamb?m h? [smoke HTTP reutiliz?vel](../scripts/release_http_smoke.py), sem mocks de transporte,
com conta/local sint?ticos j? criados no ambiente alvo. Credenciais somente em
`SMOKE_USERNAME`/`SMOKE_PASSWORD` do processo privado, nunca no argumento/relat?rio:

```powershell
python scripts/release_http_smoke.py --base-url https://DOMINIO_REAL --local-id ID_SINTETICO --report reports/evo10/http.json
# Somente para API loopback de desenvolvimento:
python scripts/release_http_smoke.py --base-url http://127.0.0.1:8096 --allow-local-http --local-id 1 --report reports/evo10/http-local.json
```

Esse smoke faz login/logout, verifica CSRF, sess?o, health, consultas de mapa/pesquisa/cat?logo de
filtros/ficha/favoritos/avalia??es/hist?rico. N?o escreve conte?do nem chama provedores externos.
N?o confirma sozinho geometria OSRM, sem?ntica visual dos filtros, escrita/reload de avalia??es
ou persist?ncia de volumes: completar a matriz manual e os testes de regress?o abaixo.
Em 30/12 foi executado antes/depois de reiniciar a API local, com favoritos/avalia??es
sint?ticos conferidos em segundo processo SQLite. Isso n?o certifica PostgreSQL real.

O smoke ? regress?o local API/widget com mocks de rede, n?o E2E publicado.
Casos reaproveitam os servi?os existentes, sem segunda implementa??o de autentica??o/rotas.
O gate deployment usa fixture de configura??o sem conectar a PostgreSQL/Redis/SMTP reais.
Resultados reais est?o em [EVO10_VALIDACAO.md](EVO10_VALIDACAO.md).

No Chrome HTTPS e APK f?sico usar contas sint?ticas e preencher esta matriz com data/vers?o/SHA,
dispositivo, resultado e evid?ncia privada redigida. Itens pendentes bloqueiam publica??o:

| Fluxo | Passos e aceite observ?vel |
| --- | --- |
| Autentica??o | Login, logout, sess?o ap?s reload, CSRF e troca de conta; sem dados privados de outra conta |
| Mapa | Tiles/atribui??o, localiza??o permitida/negada, pan/zoom, marcadores; erro de tiles recuper?vel |
| Pesquisa/filtros | Buscar local conhecido, vazio, combinar/cancelar filtros; lista e mapa coerentes |
| Fichas | Abrir local/OSM, fonte/datas/revis?o, voltar preservando contexto |
| Favoritos | Adicionar/remover, reload/relogin, reiniciar API, confirmar persist?ncia e isolamento |
| Avalia??es | Criar/editar conta sint?tica, conferir fonte/data/contagem; outra conta n?o edita |
| Rotas | Origem/destino, c?lculo, hist?rico/retorno; timeout/429/503 n?o viram rota fict?cia |
| Recupera??o | Parar depend?ncia em ambiente isolado: ready=503; restaurar e ready=200; sem perder dados |
| Logs | Correlation ID e status; n?o conter senha/token/corpo/URL sens?vel; rota??o e ACL confirmadas |

A persist?ncia local automatizada cobre contratos ORM; rein?cio de volume e restaura??o do servi?o
real s?o etapas diferentes, n?o declaradas conclu?das por testes SQLite.

## Provedores OSM / Overpass / OSRM

- OSM ? fonte de cat?logo/evid?ncias; manter atribui??o e proveni?ncia, n?o interpretar aus?ncia de
  informa??o como acessibilidade confirmada. N?o importar cat?logo inteiro durante cada release.
- Tiles atuais s?o Stadia/OSM pelo sistema j? existente. Habilita??o `STADIA_MAPS_ENABLED` e chave
  p?blica cliente `STADIA_API_KEY` por ambiente; autorizar dom?nio real. Sem chave Android ou autoriza??o
  Web, registrar bloqueio de tiles, n?o contornar a pol?tica do provedor. Erros t?m UI recuper?vel existente.
- `OVERPASS_URL` ? servidor, somente HTTPS aprovado. Timeouts existentes: conex?o 3s, leitura 12s,
  total 18s, cache fresco 300s/idade m?xima 900s, cooldown e coordena??o Redis. Erro/429 n?o ? vazio de sucesso;
  manter cat?logo local vis?vel e bot?o de tentar novamente. N?o fazer failover autom?tico para servi?os arbitr?rios.
- `ROUTE_BASE_URL`/`ROUTE_PROFILE` s?o p?blicos Flutter. Padr?o OSRM demo n?o tem SLA;
  aprova??o do piloto precisa aceitar limita??o ou configurar inst?ncia autorizada. Timeout 15s e
  estados de erro distintos j? implementados; n?o afirmar rota acess?vel a partir de perfil `driving`.
- Nominatim continua desativado salvo opt-in conforme pol?tica existente. Verificar quotas/atribui??o,
  sa?da HTTPS e indisponibilidade dos tr?s provedores no ambiente real, sem testes de carga p?blicos.

## Procedimento de release acad?mica (operador; n?o executado externamente)

1. Confirmar matriz, pr?-requisitos, Quality Gate, dom?nio/TLS, SMTP e privacidade; registrar respons?vel.
2. Usar commit limpo revisado, vers?o/SHA id?nticos no backend e frontend. Guardar artefato anterior e manifestos.
3. Configurar arquivo privado e restri??o de acesso piloto no [deploy existente](../deploy/staging/compose.yaml).
   Seguir os comandos Compose em [homologa??o segura](HOMOLOGACAO_SEGURA.md) com arquivo privado correto;
   n?o usar perfil local, nem expor PostgreSQL/Redis/admin ? internet.
4. Suspender escritas e workers antes do snapshot consistente. Fazer backup PostgreSQL+media pelo
   [script existente](../scripts/staging_backup.py), replicar di?rio atual independentemente e testar restore isolado.
5. Rodar no perfil alvo `check --deploy`, `migrate --plan`, revisar reversibilidade/compatibilidade e
   `migrate --noinput`; executar `collectstatic --noinput` em volume est?tico novo/versionado.
   Esta entrega n?o altera models/migrations. N?o fazer fake ou apagar hist?rico de migrations.
6. Servir build Web homologado via Caddy; m?dia continua privada/autorizada, nunca file_server p?blico.
   Reiniciar API e workers com a mesma vers?o. Verificar live/ready, logs, origem/cookies, cache e smoke real.
7. Disponibilizar APK debug apenas para equipe autorizada, informar vers?o/hash/instala??o de teste;
   n?o publicar em loja. A configura??o HTTPS precisa apontar para o mesmo backend homologado.
8. Observar erros/lat?ncia/prontid?o e preencher decis?o assinada de LIBERAR/BLOQUEAR com evid?ncias.

Comandos Django do operador reutilizando o carregador privado (ap?s definir o arquivo real):

```powershell
python scripts/staging_command.py --environment release --env-file C:/SEGREDOS/release.env python manage.py check --deploy
python scripts/staging_command.py --environment release --env-file C:/SEGREDOS/release.env python manage.py migrate --plan
python scripts/staging_command.py --environment release --env-file C:/SEGREDOS/release.env python manage.py migrate --noinput
python scripts/staging_command.py --environment release --env-file C:/SEGREDOS/release.env python manage.py collectstatic --noinput
```

No servidor Linux usar caminho privado absoluto Linux e usu?rio sem privil?gios, conforme implanta??o
existente. N?o copiar arquivo privado para esta worktree. O carregador n?o publica servi?os.

## Rollback e recupera??o

- Acionar se smoke cr?tico falhar, ready persistir 503, autentica??o quebrar ou houver risco de dados.
  Fechar acesso piloto/suspender escritas, preservar logs seguros e snapshot anterior ? recupera??o.
- Sem mudan?a de esquema (este card): restaurar imagens/build Web anteriores com o mesmo ambiente/segredos,
  conferir hashes, restaurar static correspondente, reiniciar todos os workers e repetir health/smoke.
- Se outras releases tiverem migrations: testar compatibilidade do c?digo antigo com o esquema novo antes.
  Preferir expand/contract; n?o executar migration reversa destrutiva automaticamente.
- Se incompat?vel: restaurar backup ?ntegro em **banco e diret?rio de m?dia isolados**, usando o procedimento
  existente; validar contagens/hashes, migrations, permiss?es e supress?es do di?rio de exclus?es ATUAL.
  N?o restaurar dados pessoais j? exclu?dos. Somente ap?s ensaio validado trocar o destino da aplica??o.
- Registrar janela e poss?vel perda das escritas ap?s backup, obter decis?o operacional e reconciliar
  dados antes de reabrir. RPO/RTO n?o est?o comprovados at? medir restaura??o real.
- Backup sem restore comprovado N?O libera release. Manter vers?o, SHA, hor?rios e resultado da recupera??o.

## Checklist final

- [ ] Pr?-requisitos externos do Card 126 e fechamento t?cnico do Card 38 para o SHA candidato comprovados.
- [ ] DNS/TLS/SMTP/privacidade/volumes/ACL/quota de provedores aprovados.
- [ ] Quality Gate aplic?vel aprovado, avisos HSTS aceitos conscientemente, sem skips apresentados como aprova??o.
- [ ] Commit limpo, vers?o/SHA e hashes iguais entre todos os artefatos/servidor.
- [ ] Backup restaurado em isolamento com di?rio de exclus?es atual; RPO/RTO registrados.
- [ ] Smoke real Chrome HTTPS e Android f?sico, inclusive restart/recupera??o.
- [ ] Respons?vel registra LIBERAR. At? l?, decis?o permanece **BLOQUEAR publica??o externa**.
