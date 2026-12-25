"""Transactional outbox. Workers deliver bounded recipient batches after commit."""
from datetime import timedelta
import uuid
from contextlib import contextmanager
from contextvars import ContextVar

from django.conf import settings
from django.db import transaction
from django.db.models import Q, Subquery
from django.utils import timezone

from favoritos.models import Favorito, ItemLista
from usuarios.models import Usuario
from .models import MutedPlace, Notification, NotificationEvent, NotificationPreferences

tracking = ContextVar('notification_public_transition', default=False)


@contextmanager
def suppress_notifications():
    """Explicit bulk import/backfill policy; never used by normal user writes."""
    token = tracking.set(True)
    try:
        yield
    finally:
        tracking.reset(token)


@contextmanager
def public_transition(local_ids):
    """One semantic comparison around a full source transaction, including signals."""
    if tracking.get():
        yield
        return
    from locais.models import Local
    with transaction.atomic():
        list(Local.objects.filter(pk__in=local_ids).order_by('pk').select_for_update())
        before = public_states(local_ids)
        token = tracking.set(True)
        try:
            yield
        finally:
            tracking.reset(token)
        changed(before, local_ids)


def saved(user_id, local_id, at=None, lock=False):
    favorites = delivery_rows(Favorito, lock).filter(user_id=user_id, local_id=local_id)
    lists = delivery_rows(ItemLista, lock).filter(lista__user_id=user_id, local_id=local_id)
    if at:
        # Equal timestamps are ambiguous on coarse-resolution system clocks:
        # prefer no retrospective notice to attributing a new link to an old event.
        favorites = favorites.filter(criado_em__lt=at)
        lists = lists.filter(criado_em__lt=at)
    return favorites.exists() or lists.exists()


def public_states(local_ids):
    from locais.models import Local
    from locais.services.accessibility import populate_accessibility_context, local_accessibility
    locals_ = list(Local.objects.filter(pk__in=local_ids).order_by('pk'))
    context = populate_accessibility_context(locals_, {})
    return {
        (local.pk, resource): value['state']
        for local in locals_
        for resource, value in local_accessibility(local, context).items()
    }


def changed(before, local_ids):
    after = public_states(local_ids)
    for local, resource in sorted(set(before) | set(after)):
        old, new = before.get((local, resource), "unknown"), after.get((local, resource), "unknown")
        if old != new:
            recent = NotificationEvent.objects.filter(
                kind='place', local_id=local, resource=resource,
                created_at__gte=timezone.now() - timedelta(hours=24),
            ).order_by('-created_at', '-id').first()
            group = uuid.uuid4()
            if recent and recent.state == old:
                # A return to any earlier state starts a new group: never hide reversals.
                reversal = NotificationEvent.objects.filter(group_id=recent.group_id, previous_state=new).exists()
                first = NotificationEvent.objects.filter(group_id=recent.group_id).order_by('created_at').first()
                if not reversal and first.created_at >= timezone.now() - timedelta(hours=24):
                    group = recent.group_id
            NotificationEvent.objects.create(
                key=f"resource:v1:{uuid.uuid4()}", group_id=group, kind="place", local_id=local,
                resource=resource, previous_state=old, state=new,
            )


def cutoff():
    return timezone.now() - timedelta(days=getattr(settings, "NOTIFICATION_RETENTION_DAYS", 90))


@transaction.atomic
def process_batch(batch_size=200):
    batch_size = max(1, min(batch_size, 200))
    event = NotificationEvent.objects.select_for_update().filter(processed_at=None).order_by("created_at", "id").first()
    if event is None:
        return False
    if event.created_at < cutoff():
        event.processed_at = timezone.now()
        event.save(update_fields=["processed_at"])
        return True
    if event.kind == "place":
        favorites = Favorito.objects.filter(local_id=event.local_id).values("user_id")
        lists = ItemLista.objects.filter(local_id=event.local_id).values("lista__user_id")
        recipients = Usuario.objects.filter(
            Q(pk__in=Subquery(favorites)) | Q(pk__in=Subquery(lists)),
            pk__gt=event.cursor, is_active=True,
        ).order_by("pk")
    else:
        recipients = Usuario.objects.filter(pk=event.recipient_id, pk__gt=event.cursor, is_active=True)
    users = list(recipients.order_by('pk').select_for_update()[:batch_size])
    for user in users:
        preference = NotificationPreferences.objects.filter(user=user).first()
        eligible = (preference.contributions and (
            preference.contributions_since is None or preference.contributions_since <= event.created_at
        )) if preference else True
        if event.kind == "place":
            eligible = bool(preference and preference.followed_places and preference.updated_at <= event.created_at
                            and saved(user.pk, event.local_id, at=event.created_at, lock=True)
                            and not MutedPlace.objects.filter(user=user, local_id=event.local_id).filter(
                                Q(muted=True) | Q(updated_at__gt=event.created_at)
                            ).exists()
                            and (not preference.resources or event.resource in preference.resources))
        if eligible:
            row, created = Notification.objects.get_or_create(
                user=user, group_id=event.group_id,
                defaults={"event": event, "created_at": event.created_at},
            )
            if not created and row.created_at < event.created_at:
                row.event = event
                row.created_at = event.created_at
                row.read_at = None
                row.save(update_fields=['event', 'created_at', 'read_at'])
    if users:
        event.cursor = users[-1].pk
    if len(users) < batch_size:
        event.processed_at = timezone.now()
    event.save(update_fields=["cursor", "processed_at"])
    return True


def retain():
    # Official evidence and moderation histories are never touched.
    return NotificationEvent.objects.filter(created_at__lt=cutoff()).delete()


def delivery_rows(model, lock):
    # Keep a surviving saving link locked until delivery commits. This also
    # serializes with existing favorite-removal paths that do not lock users.
    return model.objects.select_for_update() if lock else model.objects.all()
