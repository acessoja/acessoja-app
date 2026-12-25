import uuid

from django.conf import settings
from django.db import models
from django.utils import timezone


class NotificationPreferences(models.Model):
    def __str__(self):
        return f"Notification preferences {self.pk}"

    user = models.OneToOneField(settings.AUTH_USER_MODEL, on_delete=models.CASCADE)
    followed_places = models.BooleanField(default=False)
    contributions = models.BooleanField(default=True)
    contributions_since = models.DateTimeField(null=True)
    resources = models.JSONField(default=list)
    updated_at = models.DateTimeField(default=timezone.now)


class MutedPlace(models.Model):
    def __str__(self):
        return f"Muted place {self.pk}"

    user = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE)
    local = models.ForeignKey("locais.Local", on_delete=models.CASCADE)
    muted = models.BooleanField(default=True)
    updated_at = models.DateTimeField(default=timezone.now)

    class Meta:
        constraints = [models.UniqueConstraint(fields=["user", "local"], name="notification_mute_unique")]


class NotificationEvent(models.Model):
    def __str__(self):
        return f"Notification event {self.pk}"

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    key = models.CharField(max_length=200, unique=True)
    group_id = models.UUIDField(default=uuid.uuid4, db_index=True)
    kind = models.CharField(max_length=24)
    local = models.ForeignKey("locais.Local", null=True, on_delete=models.CASCADE)
    recipient = models.ForeignKey(settings.AUTH_USER_MODEL, null=True, on_delete=models.CASCADE)
    resource = models.CharField(max_length=80, blank=True)
    previous_state = models.CharField(max_length=30, blank=True)
    state = models.CharField(max_length=30, blank=True)
    target = models.CharField(max_length=80, blank=True)
    created_at = models.DateTimeField(default=timezone.now)
    processed_at = models.DateTimeField(null=True)
    cursor = models.PositiveBigIntegerField(default=0)


class Notification(models.Model):
    def __str__(self):
        return f"Notification {self.pk}"

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    user = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE)
    event = models.ForeignKey(NotificationEvent, on_delete=models.CASCADE)
    group_id = models.UUIDField(default=uuid.uuid4)
    created_at = models.DateTimeField(default=timezone.now)
    read_at = models.DateTimeField(null=True)

    class Meta:
        constraints = [
            models.UniqueConstraint(fields=["user", "event"], name="notification_delivery_unique"),
            models.UniqueConstraint(fields=["user", "group_id"], name="notification_group_unique"),
        ]
        indexes = [models.Index(fields=["user", "-created_at"], name="notification_inbox_idx")]
        ordering = ["-created_at", "-id"]
