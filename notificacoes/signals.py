from django.db.models.signals import post_save
from django.dispatch import receiver

from evidencias.models import ModerationDecision
from midia.models import ImageDecision
from .models import NotificationEvent


@receiver(post_save, sender=ModerationDecision)
def report_decision(sender, instance, created, raw=False, **kwargs):
    if raw or not created or instance.action == "start" or instance.previous_state == instance.next_state:
        return
    if instance.report.reporter_id:
        NotificationEvent.objects.get_or_create(key=f"report:v1:{instance.pk}", defaults={
            "kind": "report", "recipient_id": instance.report.reporter_id,
            "target": str(instance.report_id), "created_at": instance.created_at,
        })
    if instance.action == 'request_review':
        report = instance.report
        owner = (report.review_revision.owner_id if report.review_revision else
                 report.photo_revision.owner_id if report.photo_revision else
                 report.evidence.owner_id if report.evidence_id else None)
        if owner:
            NotificationEvent.objects.get_or_create(key=f"revision:v1:{instance.pk}", defaults={
                'kind': 'revision', 'recipient_id': owner, 'target': str(instance.pk),
                'created_at': instance.created_at,
            })


@receiver(post_save, sender=ImageDecision)
def image_decision(sender, instance, created, raw=False, **kwargs):
    if raw or not created or instance.previous_state == instance.next_state or not instance.revision.owner_id:
        return
    NotificationEvent.objects.get_or_create(key=f"photo:v1:{instance.pk}", defaults={
        "kind": "photo", "recipient_id": instance.revision.owner_id,
        "target": str(instance.revision.photo_id or ""), "created_at": instance.created_at,
    })
