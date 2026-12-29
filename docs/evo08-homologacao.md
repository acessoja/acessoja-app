# EVO-08A+B — homologação local

Branch: `feat/evo08-links-estabelecimentos`, base `93c7f2f`.

## Links

`PUBLIC_PLACE_ORIGIN` configura a origem operacional. Nenhum domínio de produção é presumido.
Formato: `<origem>/p/local:<id>` ou `<origem>/p/osm:<node|way|relation>:<id>`.
O servidor Web deve devolver `index.html` para `/p/*`. Links fragmentados anteriormente gerados também são reconhecidos pelo bootstrap.
Sem origem configurada ou identidade válida, permanece o compartilhamento externo do Card 112.
O resolver é somente leitura, sem autenticação pessoal: usa as projeções públicas existentes e o catálogo ativo.
IDs OSM são resolvidos novamente em cada abertura, respeitando mudanças de associação.
OSM fora do catálogo e sem associação retorna indisponível; nunca é importado automaticamente.

## Reiniciar homologação (PowerShell)

Na raiz desta worktree, com o ambiente Python do projeto:

```powershell
$env:SECRET_KEY='evo08-local-only-not-production'
$env:DATABASE_URL='sqlite:///evo08.sqlite3'
$env:DEBUG='True'
C:/Users/User/acessoja-app/.venv/Scripts/python.exe manage.py runserver 127.0.0.1:8018 --noreload
```

Em outro terminal:

```powershell
C:/Users/User/acessoja-app/.venv/Scripts/python.exe scripts/serve_evo08.py
```

Frontend: http://localhost:8088
Exemplo do catálogo: http://localhost:8088/p/osm:node:2512858600
API: http://localhost:8018/api/locais/catalogo/
Banco isolado migrado e snapshot público carregado pelo comando `carregar_catalogo_demo` (423 registros).

Build, a partir de `frontend/`, exclusivamente com FVM:

```powershell
C:/Users/User/fvm/versions/3.47.4/bin/flutter.bat build web --no-pub --no-wasm-dry-run --dart-define=API_BASE_URL=http://localhost:8018 --dart-define=PUBLIC_PLACE_ORIGIN=http://localhost:8088
```

## Android App Links — configuração externa necessária

O manifesto usa HTTPS `/p/`, `autoVerify`, deep linking Flutter e activity `singleTop`.
O host é fornecido via propriedade Gradle `-PpublicPlaceHost=<domínio-real>` (fallback local `localhost`, não verificável publicamente).
O mesmo host deve ser usado em `PUBLIC_PLACE_ORIGIN`.
Publicar `https://<domínio-real>/.well-known/assetlinks.json` com relação
`delegate_permission/common.handle_all_urls`, namespace `android_app`, package final e SHA-256 do certificado de assinatura instalado.
O applicationId atual é `com.example.flutter_application_1`; confirmar o identificador final antes da publicação.
Não foram inventados domínio ou certificado. A verificação no Android depende desses valores e de aparelho/emulador.
Após publicar: `adb shell pm verify-app-links --re-verify <package>` e `adb shell pm get-app-links <package>`.
Testar intent com app fechado, em background e aberto; repetir o mesmo link e verificar preservação da pilha.

## Evidências executadas

- Flutter 3.47.4 FVM, `analyze --no-pub`: nenhum achado.
- Links, compartilhamento/Card 112 e deduplicação: 10 testes aprovados.
- Pilha ficha/rota: 17 testes de regressão aprovados (execução com deduplicação: 18).
- `pytest locais/test_public_links.py -q`: 8 aprovados, incluindo catálogo sem vínculo e associação alterada.
- `git diff --check`: aprovado.
- Build Web release com API 8018: aprovado; diagnóstico opcional Wasm desabilitado (plugins legados não suportam Wasm).
- Navegador: abertura pública como visitante e cópia do link testadas; clipboard comparado ao URL esperado, sem leitura de conteúdo pessoal.
- API catálogo: HTTP 200, 423 registros; endpoint público: HTTP 200; CORS da origem 8088 confirmado.

As alterações locais e os arquivos gerados pelo `pub get` já presentes no início desta retomada foram preservados.
Nenhum commit, push ou merge realizado. App Links não foi verificado em dispositivo nem em domínio público.
