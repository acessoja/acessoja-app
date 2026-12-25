import secrets

from django.conf import settings
from django.core.management.base import BaseCommand, CommandError
from django.db import transaction

from favoritos.models import Favorito
from locais.models import Local
from notificacoes.models import NotificationEvent, NotificationPreferences
from notificacoes.services import process_batch
from usuarios.models import Usuario


class Command(BaseCommand):
    help = 'Create a synthetic notification demo account in a DEBUG local database (never resets passwords).'

    @transaction.atomic
    def handle(self, *args, **options):
        if not settings.DEBUG:
            raise CommandError('Only available with DEBUG=True in an isolated local database.')
        if Usuario.objects.filter(nome='evo05-demo').exists():
            raise CommandError('Demo already exists. Existing credentials were preserved.')
        password = secrets.token_urlsafe(18)
        user = Usuario.objects.create_user(nome='evo05-demo', email='evo05-demo@example.invalid', password=password)
        local = Local.objects.create(nome='Biblioteca Exemplo — demonstração EVO-05',
                                     endereco='Local fictício para homologação', distancia=0,
                                     latitude=-16.3281, longitude=-48.9534)
        Favorito.objects.create(user=user, local=local)
        NotificationPreferences.objects.create(user=user, followed_places=True)
        NotificationEvent.objects.create(
            key='demo:v1:divergence', kind='place', local=local, resource='banheiro_acessivel',
            previous_state='presence_reported', state='divergent',
        )
        NotificationEvent.objects.create(key='demo:v1:unavailable', kind='photo', recipient=user)
        while process_batch():
            pass
        self.stdout.write(f'Demo account: evo05-demo\nTemporary local password: {password}')
