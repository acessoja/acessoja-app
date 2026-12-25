from django.urls import path
from .views import InboxView, CountView, ReadView, ReadAllView, PreferencesView, MuteView, DestinationView

urlpatterns = [
    path("", InboxView.as_view()),
    path("nao-lidas/", CountView.as_view()),
    path("ler-todas/", ReadAllView.as_view()),
    path("preferencias/", PreferencesView.as_view()),
    path("locais/<int:local_id>/", MuteView.as_view()),
    path("<uuid:identifier>/ler/", ReadView.as_view()),
    path("<uuid:identifier>/destino/", DestinationView.as_view()),
]
