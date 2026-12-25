from django.core.management.base import BaseCommand
from notificacoes.services import process_batch, retain


class Command(BaseCommand):
    help = "Process recoverable notification outbox batches and enforce inbox retention."

    def add_arguments(self, parser):
        parser.add_argument("--batches", type=int, default=100)

    def handle(self, *args, **options):
        count = 0
        for _ in range(max(0, min(options["batches"], 10000))):
            if not process_batch():
                break
            count += 1
        retain()
        self.stdout.write(f"Processed {count} batches.")
