import uuid
from datetime import timedelta
from unittest.mock import patch
from concurrent.futures import ThreadPoolExecutor
from threading import Barrier

import pytest
from django.db import transaction, connection, close_old_connections
from django.utils import timezone
from django.core.management import call_command
from django.core.management.base import CommandError
from rest_framework.test import APIClient

from favoritos.models import Favorito, ItemLista, ListaPessoal
from favoritos.test_favorites import user, place, client
from evidencias.capture import capture_batch
from .models import MutedPlace, Notification, NotificationEvent, NotificationPreferences
from .services import process_batch, retain
from evidencias.test_flow import report_review, decision
from midia.test_images import send_photo, approve

pytest_plugins = ['evidencias.test_flow', 'midia.test_images']

pytestmark = pytest.mark.django_db
URL = '/api/notificacoes/'


@pytest.fixture
def setup():
    a, b, local = user(), user('bruno'), place()
    favorite = Favorito.objects.create(user=a, local=local)
    # These tests start with an established subscription, not a link created
    # in the same coarse Windows clock tick as a notification event.
    Favorito.objects.filter(pk=favorite.pk).update(criado_em=timezone.now() - timedelta(seconds=2))
    NotificationPreferences.objects.create(
        user=a, followed_places=True, updated_at=timezone.now() - timedelta(seconds=1)
    )
    return a, b, local, client(a), client(b)


def event(local=None, **kwargs):
    # A committed source event precedes later preference/link mutations.
    kwargs.setdefault('created_at', timezone.now() - timedelta(milliseconds=100))
    return NotificationEvent.objects.create(key=str(uuid.uuid4()), kind='place', local=local, **kwargs)


def drain():
    while process_batch(batch_size=1):
        pass


def test_opt_in_deduplicated_lists_and_replay(setup):
    a, b, local, api, other = setup
    for index in range(2):
        listing = ListaPessoal.objects.create(user=a, nome=str(index))
        ItemLista.objects.create(lista=listing, local=local)
    Favorito.objects.create(user=b, local=local)
    event(local)
    drain()
    drain()
    assert Notification.objects.filter(user=a).count() == 1
    assert not Notification.objects.filter(user=b).exists()
    assert api.get(URL + 'nao-lidas/').data == {'count': 1}
    assert other.get(URL).data['count'] == 0


@pytest.mark.parametrize('mode', ['mute', 'optout', 'remove', 'resource'])
def test_revalidate_delivery(setup, mode):
    a, _, local, api, _ = setup
    event(local, resource='rampa_acesso')
    if mode == 'mute':
        assert api.put(URL + f'locais/{local.pk}/', {'muted': True}, format='json').status_code == 200
        assert Favorito.objects.filter(user=a, local=local).exists()
    elif mode == 'optout':
        api.patch(URL + 'preferencias/', {'followed_places': False}, format='json')
    elif mode == 'remove':
        Favorito.objects.filter(user=a).delete()
    else:
        api.patch(URL + 'preferencias/', {'resources': ['banheiro_acessivel']}, format='json')
    drain()
    assert not Notification.objects.exists()


def test_read_pagination_privacy_and_destinations(setup):
    a, _, local, api, other = setup
    for _ in range(32):
        event(local)
    drain()
    response = api.get(URL)
    assert response.data['count'] == 32
    assert len(response.data['results']) == 30
    identifier = response.data['results'][0]['id']
    assert other.post(URL + f'{identifier}/ler/').status_code == 404
    assert other.get(URL + f'{identifier}/destino/').status_code == 404
    assert api.get(URL + f'{identifier}/destino/').data['local_id'] == local.pk
    assert api.post(URL + f'{identifier}/ler/').data['count'] == 31
    assert api.post(URL + f'{identifier}/ler/').data['count'] == 31
    assert api.post(URL + 'ler-todas/').data['count'] == 0
    assert api.get(URL + '?unread=true').data['count'] == 0
    assert api.get(URL + '?category=contributions').data['count'] == 0
    assert api.get(URL + '?category=invalid').status_code == 400
    assert 'recipient' not in str(response.data)


def test_guest_invalid_preferences_and_no_fake_history(setup):
    a, _, local, api, _ = setup
    assert APIClient().get(URL).status_code == 401
    assert api.patch(URL + 'preferencias/', {'resources': ['fake']}, format='json').status_code == 400
    assert api.patch(URL + 'preferencias/', {'user_id': 2}, format='json').status_code == 400
    assert api.put(URL + f'locais/{local.pk}/', {'muted': 'false'}, format='json').status_code == 400
    NotificationPreferences.objects.filter(user=a).update(followed_places=False)
    event(local)
    api.patch(URL + 'preferencias/', {'followed_places': True}, format='json')
    drain()
    assert not Notification.objects.exists()


def spec(a, local, state='presence_reported'):
    return dict(key=f'observation:{a.pk}:local:{local.pk}:rampa_acesso', kind='observation',
                source='user', local_id=local.pk, owner_id=a.pk, resource='rampa_acesso',
                state=state, received_at=timezone.now())


def test_semantic_changes_repetition_divergence_and_reversal(setup):
    a, b, local, _, _ = setup
    capture_batch([spec(a, local)])
    assert NotificationEvent.objects.count() == 1
    capture_batch([spec(a, local)])
    assert NotificationEvent.objects.count() == 1
    capture_batch([spec(b, local, 'absence_reported')])
    assert NotificationEvent.objects.order_by('created_at').last().state == 'divergent'
    capture_batch([spec(b, local)])
    assert NotificationEvent.objects.order_by('created_at').last().state == 'presence_reported'
    assert NotificationEvent.objects.count() == 3


def test_rollback_and_worker_recovery(setup):
    a, _, local, _, _ = setup
    with pytest.raises(RuntimeError), transaction.atomic():
        capture_batch([spec(a, local)])
        raise RuntimeError('rollback')
    assert not NotificationEvent.objects.exists()
    e = event(local)
    with patch.object(Notification.objects, 'get_or_create', side_effect=RuntimeError('delivery failed')):
        with pytest.raises(RuntimeError):
            process_batch()
    e.refresh_from_db()
    assert e.processed_at is None
    drain()
    assert Notification.objects.count() == 1


def test_backfill_retention_and_account_delete(setup, settings):
    a, _, local, api, _ = setup
    capture_batch([spec(a, local)], create_only=True)
    assert not NotificationEvent.objects.exists()
    event(local, created_at=timezone.now() - timedelta(days=91))
    event(local)
    drain()
    assert api.get(URL).data['count'] == 1
    retain()
    assert NotificationEvent.objects.count() == 1
    a.delete()
    assert not Notification.objects.exists()
    assert not MutedPlace.objects.exists()


def test_contribution_categories_and_ownership(setup):
    a, b, _, api, other = setup
    NotificationEvent.objects.create(key='own-photo', kind='photo', recipient=a, target=str(uuid.uuid4()))
    NotificationEvent.objects.create(key='other-photo', kind='photo', recipient=b, target=str(uuid.uuid4()))
    drain()
    assert api.get(URL + '?category=contributions').data['count'] == 1
    assert other.get(URL).data['count'] == 1
    identifier = api.get(URL).data['results'][0]['id']
    assert api.get(URL + f'{identifier}/destino/').status_code == 404
    api.patch(URL + 'preferencias/', {'contributions': False}, format='json')
    NotificationEvent.objects.create(key='optout-photo', kind='photo', recipient=a)
    drain()
    assert api.get(URL).data['count'] == 1


def test_real_report_and_author_revision_delivery(scenario):
    a, b, mod, _, review, _ = scenario
    report = report_review(b, review)
    result = decision(mod, report, action='request_review', author_message='overall_review')
    drain()
    assert Notification.objects.filter(user=b, event__kind='report').count() == 1
    assert Notification.objects.filter(user=a, event__kind='revision').count() == 1
    assert not Notification.objects.filter(user=mod).exists()
    data = client(a).get(URL).data
    assert 'Synthetic moderation justification' not in str(data)
    identifier = data['results'][0]['id']
    assert client(a).get(URL + f'{identifier}/destino/').data == {'kind': 'revisions'}
    assert NotificationEvent.objects.filter(key=f'revision:v1:{result.pk}').count() == 1


def test_real_photo_decision_and_destination(scene):
    a, b, mod, _, review = scene
    photo, _ = send_photo(scene)
    approve(scene, photo)
    drain()
    rows = Notification.objects.filter(user=a, event__kind='photo')
    assert rows.count() == 1
    assert not Notification.objects.filter(user=b).exists()
    destination = client(a).get(URL + f'{rows.first().pk}/destino/').data
    assert destination['review_id'] == review.pk
    assert client(b).get(URL + f'{rows.first().pk}/destino/').status_code == 404


def test_grouping_resets_read_without_hiding_reversals(setup):
    a, b, local, api, _ = setup
    capture_batch([spec(a, local)])
    drain()
    api.post(URL + 'ler-todas/')
    capture_batch([spec(b, local, 'absence_reported')])
    drain()
    assert Notification.objects.count() == 1
    assert api.get(URL + 'nao-lidas/').data['count'] == 1
    assert Notification.objects.first().event.state == 'divergent'
    capture_batch([spec(b, local)])
    drain()
    assert Notification.objects.count() == 2
    assert NotificationEvent.objects.count() == 3


def test_unmute_and_resave_never_replay_backlog(setup):
    a, _, local, api, _ = setup
    api.put(URL + f'locais/{local.pk}/', {'muted': True}, format='json')
    event(local)
    api.put(URL + f'locais/{local.pk}/', {'muted': False}, format='json')
    drain()
    assert not Notification.objects.exists()
    pending = event(local)
    MutedPlace.objects.filter(user=a, local=local).update(
        updated_at=pending.created_at - timedelta(milliseconds=1)
    )
    Favorito.objects.filter(user=a).delete()
    Favorito.objects.create(user=a, local=local)
    drain()
    assert not Notification.objects.exists(), {
        'links': list(Favorito.objects.values_list('criado_em', flat=True)),
        'events': list(NotificationEvent.objects.values_list('created_at', flat=True)),
    }


def test_equal_link_event_timestamps_do_not_create_retrospective_notice(setup):
    a, _, local, _, _ = setup
    pending = event(local)
    Favorito.objects.filter(user=a, local=local).update(criado_em=pending.created_at)
    drain()
    assert not Notification.objects.exists()


@pytest.mark.django_db(transaction=True)
def test_postgresql_concurrent_workers_deliver_once(setup):
    if connection.vendor != 'postgresql':
        pytest.skip('Requires real PostgreSQL row locks; SQLite is not concurrency evidence.')
    a, _, local, _, _ = setup
    event(local)
    barrier = Barrier(2)

    def work():
        close_old_connections()
        try:
            barrier.wait(timeout=10)
            process_batch()
        finally:
            close_old_connections()

    with ThreadPoolExecutor(max_workers=2) as executor:
        futures = [executor.submit(work) for _ in range(2)]
        for future in futures:
            future.result(timeout=20)
    assert Notification.objects.filter(user=a).count() == 1


def test_operational_commands_and_bulk_suppression(setup, settings):
    from io import StringIO
    from .services import suppress_notifications
    a, _, local, _, _ = setup
    with suppress_notifications():
        capture_batch([spec(a, local)])
    assert not NotificationEvent.objects.exists()
    event(local)
    call_command('process_notifications', batches=2, stdout=StringIO())
    assert Notification.objects.count() == 1
    settings.DEBUG = False
    with pytest.raises(CommandError):
        call_command('prepare_notification_demo', stdout=StringIO())
    settings.DEBUG = True
    output = StringIO()
    call_command('prepare_notification_demo', stdout=output)
    assert 'Demo account: evo05-demo' in output.getvalue()
    with pytest.raises(CommandError):
        call_command('prepare_notification_demo', stdout=StringIO())


def test_authenticated_public_map_index_never_uses_private_projection(setup):
    from django.core.cache import cache
    from modal_avaliacao.models import ModalAvaliacao
    a, _, local, api, _ = setup
    local.latitude, local.longitude = -16.3281, -48.9534
    local.save(update_fields=['latitude', 'longitude'])
    a.mostrar_avaliacoes = False
    a.save(update_fields=['mostrar_avaliacoes'])
    ModalAvaliacao.objects.create(user=a, local=local, estrelas=5, answers={'rampa_acesso': 'yes'})
    cache.clear()
    response = api.get('/api/locais/indice-mapa/')
    assert response.status_code == 200
    row = next(item for item in response.data['results'] if item['id_local'] == local.pk)
    assert row['quantidade_avaliacoes'] == 0
    assert row['accessibility']['rampa_acesso']['state'] == 'unknown'


def test_semantic_projection_includes_linked_osm_without_import_storm(setup):
    a, _, local, _, _ = setup
    local.osm_id = 'node/987654321'
    local.save(update_fields=['osm_id'])
    capture_batch([{
        'key': 'remote:node/987654321:rampa_acesso', 'kind': 'osm', 'source': 'openstreetmap',
        'external_id': local.osm_id, 'resource': 'rampa_acesso', 'state': 'presence_reported',
    }])
    assert not NotificationEvent.objects.exists()
    capture_batch([spec(a, local, 'absence_reported')])
    result = NotificationEvent.objects.get(kind='place', resource='rampa_acesso')
    assert result.previous_state == 'presence_reported'
    assert result.state == 'divergent'


def test_reading_default_preferences_does_not_discard_pending_own_result(setup):
    a, _, _, api, _ = setup
    NotificationPreferences.objects.filter(user=a).delete()
    NotificationEvent.objects.create(key='pending:v1:photo', kind='photo', recipient=a)
    assert api.get(URL + 'preferencias/').status_code == 200
    drain()
    assert Notification.objects.filter(user=a).count() == 1
