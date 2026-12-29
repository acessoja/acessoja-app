import pytest
from rest_framework.test import APIClient
from locais.models import Local, VisitaRecente

pytestmark = pytest.mark.django_db


def test_internal_and_osm_links_are_public_and_read_only():
    local = Local.objects.create(nome='Public', endereco='Rua', distancia=0, osm_id='osm:node:12')
    client = APIClient()
    for identity in [f'local:{local.pk}', 'osm:node:12']:
        response = client.get(f'/api/locais/publicos/{identity}/')
        assert response.status_code == 200
        assert response.data['id_local'] == local.pk
        assert 'token' not in response.data
    assert Local.objects.count() == 1
    assert VisitaRecente.objects.count() == 0
    local.delete()
    assert client.get(f'/api/locais/publicos/local:{local.pk or 999}/').status_code == 404


@pytest.mark.parametrize('identity', ['local:0', 'local:01', 'osm:foo:1', 'local:99999999999999999999'])
def test_invalid_identity(identity):
    assert APIClient().get(f'/api/locais/publicos/{identity}/').status_code == 400


def test_query_payload_is_not_accepted():
    assert APIClient().get('/api/locais/publicos/local:1/?redirect=https://example.test').status_code == 400


def test_unknown_osm_never_creates_local():
    assert APIClient().get('/api/locais/publicos/osm:way:789/').status_code == 404
    assert not Local.objects.exists()


def test_catalog_link_tracks_current_association_without_import():
    from locais.services.catalog_seed_demo import import_public_catalog, read_seed
    from locais.catalog_models import CatalogPOI
    import_public_catalog(read_seed('dados_iniciais/catalogo_anapolis.json'))
    poi = CatalogPOI.objects.first()
    client = APIClient()
    url = f'/api/locais/publicos/{poi.external_id}/'
    response = client.get(url)
    assert response.status_code == 200
    assert response.data['external_id'] == poi.external_id
    assert not Local.objects.exists()
    local = Local.objects.create(nome='Canonical', endereco='Rua', distancia=0)
    poi.local = local
    poi.save(update_fields=['local'])
    assert client.get(url).data['id_local'] == local.pk
    poi.local = None
    poi.save(update_fields=['local'])
    assert client.get(url).data['external_id'] == poi.external_id
    assert Local.objects.count() == 1
