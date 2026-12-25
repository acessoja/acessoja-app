from django.db import transaction
from django.shortcuts import get_object_or_404
from django.utils import timezone
from rest_framework import serializers
from rest_framework.exceptions import NotFound, ValidationError
from rest_framework.pagination import PageNumberPagination
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView
from drf_spectacular.utils import extend_schema, extend_schema_view
from drf_spectacular.types import OpenApiTypes

from acessoja.accessibility_catalog import RESOURCE_IDS
from evidencias.views import PrivateResponseMixin
from usuarios.account_services import locked_request_user
from .models import MutedPlace, Notification, NotificationPreferences
from .services import cutoff, saved


class PrivateView(PrivateResponseMixin, APIView):
    permission_classes = [IsAuthenticated]

    def rows(self):
        return Notification.objects.filter(
            user=self.request.user, created_at__gte=cutoff()
        ).select_related('event__local')


def document(row):
    event = row.event
    return dict(id=str(row.pk), kind=event.kind, resource=event.resource,
                previous_state=event.previous_state, state=event.state,
                local_id=event.local_id, local_name=event.local.nome if event.local_id else None,
                created_at=row.created_at, read_at=row.read_at)


@extend_schema_view(get=extend_schema(tags=['Notificações'], responses=OpenApiTypes.OBJECT))
class InboxView(PrivateView):
    def get(self, request):
        if set(request.query_params) - {'page', 'category', 'unread', 'format'}:
            raise ValidationError('Identity comes from the authenticated session.')
        rows = self.rows()
        category = request.query_params.get('category', 'all')
        if category not in {'all', 'place', 'contributions'}:
            raise ValidationError('Invalid category.')
        if category == 'place':
            rows = rows.filter(event__kind='place')
        elif category == 'contributions':
            rows = rows.exclude(event__kind='place')
        if request.query_params.get('unread') == 'true':
            rows = rows.filter(read_at=None)
        paginator = PageNumberPagination()
        paginator.page_size = 30
        page = paginator.paginate_queryset(rows, request, view=self)
        return paginator.get_paginated_response([document(row) for row in page])


@extend_schema_view(get=extend_schema(tags=['Notificações'], responses=OpenApiTypes.OBJECT))
class CountView(PrivateView):
    def get(self, request):
        return Response({'count': self.rows().filter(read_at=None).count()})


@extend_schema_view(post=extend_schema(tags=['Notificações'], request=None, responses=OpenApiTypes.OBJECT))
class ReadView(PrivateView):
    def post(self, request, identifier):
        row = get_object_or_404(self.rows(), pk=identifier)
        self.rows().filter(pk=row.pk, read_at=None).update(read_at=timezone.now())
        return Response({'count': self.rows().filter(read_at=None).count()})


@extend_schema_view(post=extend_schema(tags=['Notificações'], request=None, responses=OpenApiTypes.OBJECT))
class ReadAllView(PrivateView):
    def post(self, request):
        stamp = timezone.now()
        self.rows().filter(read_at=None, created_at__lte=stamp).update(read_at=stamp)
        return Response({'count': self.rows().filter(read_at=None).count()})


class PreferenceInput(serializers.Serializer):
    followed_places = serializers.BooleanField(required=False)
    contributions = serializers.BooleanField(required=False)
    resources = serializers.ListField(
        child=serializers.ChoiceField(choices=RESOURCE_IDS), required=False, max_length=100
    )


@extend_schema_view(
    get=extend_schema(tags=['Notificações'], responses=OpenApiTypes.OBJECT),
    patch=extend_schema(tags=['Notificações'], request=PreferenceInput, responses=OpenApiTypes.OBJECT),
)
class PreferencesView(PrivateView):
    def get(self, request):
        preference, _ = NotificationPreferences.objects.get_or_create(user=request.user)
        return Response({
            'followed_places': preference.followed_places, 'contributions': preference.contributions,
            'resources': preference.resources,
            'muted_places': list(
                MutedPlace.objects.filter(user=request.user, muted=True).values('local_id', 'local__nome')
            ),
        })

    @transaction.atomic
    def patch(self, request):
        locked_request_user(request)
        data = PreferenceInput(data=request.data)
        data.is_valid(raise_exception=True)
        if set(request.data) - set(data.fields):
            raise ValidationError('Unknown preference.')
        preference, _ = NotificationPreferences.objects.get_or_create(user=request.user)
        preference = NotificationPreferences.objects.select_for_update().get(pk=preference.pk)
        if data.validated_data.get('contributions') is True and not preference.contributions:
            preference.contributions_since = timezone.now()
        for key, value in data.validated_data.items():
            setattr(preference, key, value)
        preference.updated_at = timezone.now()
        preference.save()
        return self.get(request)


@extend_schema_view(put=extend_schema(
    tags=['Notificações'], request=OpenApiTypes.OBJECT, responses=OpenApiTypes.OBJECT
))
class MuteView(PrivateView):
    @transaction.atomic
    def put(self, request, local_id):
        locked_request_user(request)
        if not saved(request.user.pk, local_id) and not MutedPlace.objects.filter(
            user=request.user, local_id=local_id
        ).exists():
            raise NotFound()
        if set(request.data) != {'muted'} or not isinstance(request.data['muted'], bool):
            raise ValidationError('Expected muted boolean.')
        MutedPlace.objects.update_or_create(
            user=request.user, local_id=local_id,
            defaults={'muted': request.data['muted'], 'updated_at': timezone.now()},
        )
        return Response({'muted': request.data['muted']})


@extend_schema_view(get=extend_schema(tags=['Notificações'], responses=OpenApiTypes.OBJECT))
class DestinationView(PrivateView):
    def get(self, request, identifier):
        event = get_object_or_404(self.rows(), pk=identifier).event
        if event.kind == 'place' and event.local_id:
            return Response({'kind': 'place', 'local_id': event.local_id, 'resource': event.resource})
        if event.kind == 'report':
            from evidencias.models import ContentReport
            if ContentReport.objects.filter(pk=event.target, reporter=request.user).exists():
                return Response({'kind': 'reports'})
        if event.kind == 'revision':
            from evidencias.models import ModerationDecision
            decision = ModerationDecision.objects.filter(pk=event.target, action='request_review').first()
            if decision:
                report = decision.report
                owner = (report.review_revision.owner_id if report.review_revision else
                         report.photo_revision.owner_id if report.photo_revision else
                         report.evidence.owner_id if report.evidence_id else None)
                if owner == request.user.pk and report.state == 'revision_requested':
                    return Response({'kind': 'revisions'})
        if event.kind == 'photo':
            from midia.models import ReviewPhoto
            photo = (ReviewPhoto.objects.filter(pk=event.target, owner=request.user, deleted_at=None).first()
                     if event.target else None)
            if photo:
                return Response({'kind': 'photo', 'photo_id': str(photo.pk), 'review_id': photo.review_id})
        raise NotFound('Content unavailable.')
