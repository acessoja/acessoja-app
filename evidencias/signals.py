from django.db.models import F
from django.db.models.signals import post_delete, post_save
from django.dispatch import receiver

from django.contrib.auth import get_user_model
from django.db import transaction
from locais.models import Local
from locais.catalog_models import CatalogScope
from locais.services.catalog_rules import MUNICIPALITY
from modal_avaliacao.models import ModalAvaliacao
from .capture import capture_registration, capture_review
from .models import ContentReport, EvidenceConfirmation, EvidenceOperation, EvidenceRevision, ResourceEvidence


def bump_public_map_revision():
    CatalogScope.objects.filter(pk=MUNICIPALITY).update(revision=F("revision") + 1)


def schedule_public_map_revision_bump():
    # Never hold the shared scope row lock while the source transaction is open.
    transaction.on_commit(bump_public_map_revision)


def schedule_public_map_revision_bump_for_source(sender, **kwargs):
    schedule_public_map_revision_bump()


@receiver(post_save, sender=ModalAvaliacao)
def capture_review_write(sender, instance, raw=False, **kwargs):
    if not raw:
        capture_review(instance)
        schedule_public_map_revision_bump()


@receiver(post_save, sender=Local)
def capture_registration_write(sender, instance, raw=False, created=False, update_fields=None, **kwargs):
    if not raw and (update_fields is None or "accessibility_information" in update_fields):
        if instance.accessibility_information or not created:
            capture_registration(instance)


@receiver(post_delete, sender=ModalAvaliacao)
def review_removed_from_public_index(sender, instance, **kwargs):
    schedule_public_map_revision_bump()


@receiver(post_save, sender=get_user_model())
def public_review_visibility_changed(sender, instance, update_fields=None, **kwargs):
    watched = {"is_active", "mostrar_avaliacoes"}
    if update_fields is None or watched.intersection(update_fields):
        schedule_public_map_revision_bump()


for _model in (ResourceEvidence, EvidenceOperation, EvidenceRevision, EvidenceConfirmation, ContentReport):
    post_save.connect(
        schedule_public_map_revision_bump_for_source,
        sender=_model,
        dispatch_uid=f"public_map_revision_save_{_model.__name__}",
        weak=False,
    )
    post_delete.connect(
        schedule_public_map_revision_bump_for_source,
        sender=_model,
        dispatch_uid=f"public_map_revision_delete_{_model.__name__}",
        weak=False,
    )
