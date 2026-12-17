"""Load 10,000 deterministic, model-valid place rows into the isolated lab DB."""
import os
import sys
from pathlib import Path

os.environ.setdefault("DJANGO_SETTINGS_MODULE", "acessoja.settings")
sys.path.insert(0, str(Path(__file__).resolve().parents[2]))

import django  # noqa: E402

django.setup()

from locais.models import Local  # noqa: E402


PREFIX = "Performance Fixture "
TOTAL = 10_000
CATEGORIES = (
    ("restaurante", "restaurante"),
    ("restaurante", "lanchonete"),
    ("cafeteria", "cafeteria"),
    ("supermercado", "supermercado"),
    ("supermercado", "conveniencia"),
    ("farmacia", "farmacia"),
    ("saude", "hospital"),
    ("saude", "clinica"),
    ("saude", "consultorio"),
    ("educacao", "escola"),
    ("educacao", "universidade"),
    ("loja", "roupas"),
    ("loja", "centro_comercial"),
    ("parque", "parque"),
    ("parque", "playground"),
    ("banco", "banco"),
    ("publico", "prefeitura"),
    ("publico", "orgao_governamental"),
    ("outros", "biblioteca"),
    ("outros", "cinema"),
    ("outros", "teatro"),
    ("outros", "centro_comunitario"),
)


def main():
    present = set(Local.objects.filter(nome__startswith=PREFIX).values_list("osm_id", flat=True))
    rows = []
    for number in range(1, TOTAL + 1):
        osm_id = f"acessoja-performance-{number:08d}"
        if osm_id in present:
            continue
        category, subcategory = CATEGORIES[(number - 1) % len(CATEGORIES)]
        rows.append(
            Local(
                nome=f"{PREFIX}{number:05d}",
                endereco=f"Rua Sintetica {1 + number % 999}, Lote {number:05d}",
                distancia=float(number % 5000),
                latitude=-16.32 + ((number - 1) % 100) * 0.0001,
                longitude=-48.95 + ((number - 1) // 100) * 0.0001,
                aberto=number % 5 != 0,
                cao_guia=number % 2 == 0,
                mesa_acessivel=number % 3 == 0,
                banheiro_acessivel=number % 4 == 0,
                rampa_acesso=number % 3 != 0,
                cardapio_braille=number % 7 == 0,
                categoria=category,
                subcategoria=subcategory,
                osm_id=osm_id,
                accessibility_information={},
            )
        )
    for offset in range(0, len(rows), 1000):
        Local.objects.bulk_create(rows[offset:offset + 1000], batch_size=1000)
    count = Local.objects.filter(nome__startswith=PREFIX).count()
    if count != TOTAL:
        raise SystemExit(f"Expected {TOTAL} fixture places, found {count}.")
    print(f"synthetic_places={count}; seed=127; idempotent=true")


if __name__ == "__main__":
    main()
