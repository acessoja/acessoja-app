#!/usr/bin/env python3
"""Benchmark HTTP somente de leitura para o Docker DEV do AcessoJa (Card 127).

Acesso exclusivo a loopback. Nao altera banco, nao gera usuarios e nao usa
credenciais. O teste mede requisicoes concorrentes, NAO usuarios reais.
"""

from __future__ import annotations

import argparse
import concurrent.futures
import csv
from datetime import datetime, timezone
import json
import math
from pathlib import Path
import socket
import subprocess
import threading
import time
import urllib.error
import urllib.parse
import urllib.request

ROOT = Path(__file__).resolve().parents[2]
ROUTES = {
    "mapa": "/api/locais/indice-mapa/",
    "listagem": "/api/locais/?paginated=true&page=1&page_size=5",
}
FIELDS = (
    "endpoint", "repeticao", "concorrencia_solicitada", "amostras",
    "sucessos", "falhas", "timeouts", "p50_ms", "p95_ms",
    "vazao_sucessos_rps", "duracao_s", "bytes_medios", "status_http",
)


def percentil(values: list[float], fraction: float) -> float | None:
    if not values:
        return None
    ordered = sorted(values)
    at = (len(ordered) - 1) * fraction
    lo, hi = math.floor(at), math.ceil(at)
    return round(ordered[lo] + (ordered[hi] - ordered[lo]) * (at - lo), 3)


def origem_local(raw: str) -> str:
    parsed = urllib.parse.urlsplit(raw)
    if (
        parsed.scheme != "http"
        or parsed.hostname not in {"127.0.0.1", "localhost", "::1"}
        or parsed.username or parsed.password or parsed.path not in {"", "/"}
        or parsed.query or parsed.fragment
    ):
        raise ValueError("Apenas origem HTTP loopback, sem usuario, senha, path ou query.")
    try:
        _ = parsed.port
    except ValueError as exc:
        raise ValueError("Porta HTTP invalida.") from exc
    return raw.rstrip("/")


def chamada(url: str, timeout: float, endpoint: str) -> dict:
    start = time.perf_counter()
    status = None
    size = 0
    erro = None
    try:
        request = urllib.request.Request(
            url, headers={
                "Accept": "application/json",
                "Cache-Control": "no-cache",
                "User-Agent": "AcessoJa-Card127-Docker/1.0",
            },
        )
        with urllib.request.urlopen(request, timeout=timeout) as response:
            status = response.status
            body = response.read()
            size = len(body)
        data = json.loads(body)
        if endpoint == "listagem":
            if not isinstance(data, dict) or not isinstance(data.get("results"), list):
                erro = "formato_inesperado"
        elif not isinstance(data, (list, dict)):
            erro = "formato_inesperado"
    except urllib.error.HTTPError as exc:
        status, erro = exc.code, "http"
    except (TimeoutError, socket.timeout):
        erro = "timeout"
    except urllib.error.URLError as exc:
        erro = "timeout" if isinstance(exc.reason, (TimeoutError, socket.timeout)) else "rede"
    except (ValueError, UnicodeDecodeError):
        erro = "json"
    except Exception as exc:
        erro = type(exc).__name__
    return {
        "ms": round((time.perf_counter() - start) * 1000, 3),
        "status": status,
        "bytes": size,
        "erro": erro,
    }


def rodada(url: str, endpoint: str, nivel: int, amostras: int, timeout: float) -> dict:
    barreira = threading.Barrier(nivel) if nivel > 1 else None

    def solicitar(indice: int) -> dict:
        if indice < nivel and barreira is not None:
            try:
                barreira.wait(timeout=timeout)
            except threading.BrokenBarrierError:
                return {"ms": 0.0, "status": None, "bytes": 0, "erro": "barreira"}
        return chamada(url, timeout, endpoint)

    start = time.perf_counter()
    with concurrent.futures.ThreadPoolExecutor(max_workers=nivel) as pool:
        resultados = list(pool.map(solicitar, range(amostras)))
    duracao = time.perf_counter() - start
    bons = [r for r in resultados if r["status"] == 200 and r["erro"] is None]
    erros = [r for r in resultados if r not in bons]
    status = {str(code): sum(r["status"] == code for r in resultados)
              for code in sorted({r["status"] for r in resultados if r["status"] is not None})}
    return {
        "concorrencia_solicitada": nivel,
        "amostras": amostras,
        "sucessos": len(bons),
        "falhas": len(erros),
        "timeouts": sum(r["erro"] == "timeout" for r in erros),
        "p50_ms": percentil([r["ms"] for r in resultados], .50),
        "p95_ms": percentil([r["ms"] for r in resultados], .95),
        "p95_sucessos_ms": percentil([r["ms"] for r in bons], .95),
        "vazao_sucessos_rps": round(len(bons) / duracao, 3) if duracao else 0,
        "duracao_s": round(duracao, 3),
        "bytes_medios": round(sum(r["bytes"] for r in resultados) / amostras),
        "status_http": status,
        "erros_por_tipo": {
            kind: sum(r["erro"] == kind for r in resultados)
            for kind in sorted({r["erro"] for r in erros if r["erro"]})
        },
    }


def git_info() -> dict:
    def git(*args: str) -> str:
        try:
            completed = subprocess.run(
                ["git", *args], cwd=ROOT, capture_output=True, text=True, timeout=5,
                check=True,
            )
            return completed.stdout.strip()
        except (OSError, subprocess.SubprocessError):
            return "indisponivel"
    return {"commit": git("rev-parse", "HEAD"), "arvore_suja": bool(git("status", "--porcelain"))}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--endpoint", choices=ROUTES, default="mapa")
    parser.add_argument("--base-url", default="http://127.0.0.1:8000")
    parser.add_argument("--niveis", nargs="+", type=int, default=[1, 10, 25, 50, 100])
    parser.add_argument("--amostras", type=int, default=100)
    parser.add_argument("--repeticoes", type=int, default=3)
    parser.add_argument("--aquecimento", type=int, default=3)
    parser.add_argument("--timeout", type=float, default=12)
    parser.add_argument("--referencia-ms", type=float, default=2000)
    parser.add_argument("--continuar-acima-referencia", action="store_true")
    parser.add_argument("--saida", type=Path)
    args = parser.parse_args()
    if (
        args.amostras < 1 or args.repeticoes < 1 or args.aquecimento < 0
        or args.timeout <= 0 or args.timeout > 30 or args.referencia_ms <= 0
        or not args.niveis or any(n < 1 or n > 100 or n > args.amostras for n in args.niveis)
        or len(args.niveis) != len(set(args.niveis))
    ):
        parser.error("Parametros invalidos: concorrencia 1..100, <= amostras e timeout <=30s.")
    try:
        base = origem_local(args.base_url)
    except ValueError as exc:
        parser.error(str(exc))
    url = base + ROUTES[args.endpoint]
    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    saida = args.saida or ROOT / "reports" / "performance" / ("docker-dev-" + stamp)
    saida.mkdir(parents=True, exist_ok=False)
    meta = {
        "horario_utc": datetime.now(timezone.utc).isoformat(),
        "ambiente": "Docker DEV local; banco/volume nao modificado pelo benchmark",
        "origem": base,
        "rota": ROUTES[args.endpoint],
        "endpoint": args.endpoint,
        "amostras_por_rodada": args.amostras,
        "repeticoes_previstas": args.repeticoes,
        "niveis_previstos": args.niveis,
        "timeout_s": args.timeout,
        "referencia_ms": args.referencia_ms,
        "nota": (
            "P95 de tentativas concluídas/timeout; erros sao sempre reportados. "
            "Concorrencia solicitada representa requisicoes HTTP, nao usuarios unicos "
            "nem paralelismo confirmado de workers do Django. "
            "Nao comparavel diretamente com SQLite/WSGI do slide anterior."
        ),
        "git": git_info(),
    }
    pre = chamada(url, args.timeout, args.endpoint)
    dados = {"metadados": meta, "preflight": pre, "rodadas": [], "estado": "em_execucao"}
    if pre["status"] != 200 or pre["erro"] is not None:
        dados["estado"] = "bloqueado_preflight"
        (saida / "resultado.json").write_text(
            json.dumps(dados, indent=2, ensure_ascii=False), encoding="utf-8"
        )
        print(f"BLOQUEADO: preflight {pre}. Sem teste de carga. Relatorio: {saida}")
        return 2
    for _ in range(args.aquecimento):
        warm = chamada(url, args.timeout, args.endpoint)
        if warm["status"] != 200 or warm["erro"] is not None:
            dados["estado"] = "bloqueado_aquecimento"
            break
    if dados["estado"] == "em_execucao":
        for nivel in args.niveis:
            parar = False
            for rep in range(1, args.repeticoes + 1):
                info = rodada(url, args.endpoint, nivel, args.amostras, args.timeout)
                info.update({"endpoint": args.endpoint, "repeticao": rep})
                dados["rodadas"].append(info)
                print(
                    f"{args.endpoint} | concorrencia={nivel} | rodada={rep} | "
                    f"p95={info['p95_ms']} ms | falhas={info['falhas']}/{args.amostras} | "
                    f"RPS_sucesso={info['vazao_sucessos_rps']}",
                    flush=True,
                )
                if info["falhas"] / args.amostras > .01:
                    dados["estado"] = "interrompido_por_falhas"
                    parar = True
                if info["p95_ms"] > args.referencia_ms and not args.continuar_acima_referencia:
                    dados["estado"] = "interrompido_por_latencia"
                    parar = True
                if parar:
                    break
            if parar:
                break
    if dados["estado"] == "em_execucao":
        dados["estado"] = "concluido"
    (saida / "resultado.json").write_text(
        json.dumps(dados, indent=2, ensure_ascii=False), encoding="utf-8"
    )
    with (saida / "rodadas.csv").open("w", newline="", encoding="utf-8-sig") as handle:
        writer = csv.DictWriter(handle, fieldnames=FIELDS)
        writer.writeheader()
        for info in dados["rodadas"]:
            writer.writerow({
                key: json.dumps(info[key], ensure_ascii=False) if isinstance(info[key], dict) else info[key]
                for key in FIELDS
            })
    grupos = sorted({r["concorrencia_solicitada"] for r in dados["rodadas"]})
    print("\nResumo para o slide (mediana do p95 entre repeticoes):")
    for nivel in grupos:
        linhas = [r for r in dados["rodadas"] if r["concorrencia_solicitada"] == nivel]
        p95 = percentil([r["p95_ms"] for r in linhas], .5)
        falhas = sum(r["falhas"] for r in linhas)
        print(f"{nivel:>3} requisicoes concorrentes: p95={p95} ms, falhas={falhas}, rodadas={len(linhas)}")
    print(f"Estado: {dados['estado']}. Evidencias: {saida}")
    return 0 if dados["estado"] == "concluido" else 2


if __name__ == "__main__":
    raise SystemExit(main())
