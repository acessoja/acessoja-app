import pytest
from rest_framework.test import APIClient
from .test_personal_lists import make_user
from .models import PlanoVisita, EstadoPessoalLocal, Favorito
from locais.models import Local, VisitaRecente
from usuarios.privacy_services import export_queries

pytestmark = pytest.mark.django_db
URL = '/api/favoritos/planos-visita/'


def test_plan_lifecycle_is_private_and_independent():
    user, api = make_user('plan-owner')
    _, other = make_user('plan-other')
    local = Local.objects.create(nome='Teatro', endereco='Rua 1', distancia=0)
    EstadoPessoalLocal.objects.create(user=user, local=local, nota='Nota privada', status='want')
    payload = {'local': local.pk, 'recursos': ['rampa_acesso'], 'essenciais': ['rampa_acesso'],
               'checklist': [{'texto': 'Telefonar', 'feito': False}]}
    response = api.post(URL, payload, format='json')
    assert response.status_code == 201, response.data
    plan = response.json()
    assert plan['data'] is None and plan['horario'] is None
    assert 'no-store' in response['Cache-Control']
    detail = f"{URL}{plan['id']}/"
    assert api.post(URL, payload, format='json').status_code == 409
    assert other.get(detail).status_code == 404
    assert other.patch(detail, {'revisao': 1}, format='json').status_code == 404
    assert APIClient().get(URL).status_code == 401
    assert api.patch(detail, {
        'revisao': 1, 'data': '2027-01-15', 'checklist': [{'texto': 'Telefonar', 'feito': True}],
    }, format='json').status_code == 200
    assert api.patch(detail, {'revisao': 1, 'estado': 'completed'}, format='json').status_code == 409
    assert api.patch(detail, {'revisao': 2, 'estado': 'completed'}, format='json').status_code == 200
    assert not VisitaRecente.objects.filter(user=user).exists()
    assert not Favorito.objects.filter(user=user).exists()
    state = EstadoPessoalLocal.objects.get(user=user, local=local)
    assert state.nota == 'Nota privada' and state.status == 'want'
    assert list(export_queries(user)['visit_plans'])[0]['estado'] == 'completed'
    assert api.delete(detail, {'revisao': 2}, format='json').status_code == 409
    assert api.delete(detail, {'revisao': 3}, format='json').status_code == 204
    assert EstadoPessoalLocal.objects.filter(pk=state.pk).exists()


@pytest.mark.parametrize('extra', [
    {'user': 1}, {'recursos': ['not-a-resource']}, {'essenciais': ['rampa_acesso']},
    {'data': 'invalid'}, {'checklist': [{'texto': 'x' * 241, 'feito': False}]},
])
def test_invalid_plan_fields(extra):
    _, api = make_user('invalid-plan')
    local = Local.objects.create(nome='Local', endereco='Rua', distancia=0)
    assert api.post(URL, {'local': local.pk, **extra}, format='json').status_code == 400


def test_account_and_place_deletion_cascade():
    user, _ = make_user('deleted-plan')
    local = Local.objects.create(nome='Local', endereco='Rua', distancia=0)
    PlanoVisita.objects.create(user=user, local=local)
    local.delete()
    assert not PlanoVisita.objects.exists()
    local = Local.objects.create(nome='Outro', endereco='Rua', distancia=0)
    PlanoVisita.objects.create(user=user, local=local)
    user.delete()
    assert not PlanoVisita.objects.exists()
