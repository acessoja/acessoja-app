# Changelog ? EVO-10A/EVO-10B

## 1.0.0+1 ? candidato local, 30/12/2026

Base: a8c25f8cd70a47b86961b5b7f98b19ec03a206b0; altera??es ainda sem commit.

- Perfil Django release separado, com pol?tica segura compartilhada com staging e isolamento do .env local.
- Di?rio de exclus?es/prontid?o/manuten??o seguros tamb?m em release.
- URLs Flutter p?blicas por ambiente; desenvolvimento local preservado.
- Build Flutter fixado, lockfile estrito, vers?o/SHA/dirty e hashes de artefatos.
- Depend?ncias de cat?logo inclu?das na imagem de implanta??o.
- Smoke HTTP com sess?o/CSRF e verifica??o local de persist?ncia ap?s restart.
- Smoke de regress?o e executor de Quality Gate reutiliz?veis, com logs/resultados reais.
- Procedimento acad?mico Web HTTPS/APK debug, checklist, rollback e bloqueios externos expl?citos.

Sem migrations novas. Nenhuma publica??o, commit, push ou merge realizado.
