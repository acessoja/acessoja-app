import 'package:flutter/material.dart';
import '../services/app_http.dart';
import '../services/notifications_service.dart';
import '../screens/notifications_screen.dart';
import '../services/review_changes.dart';
import '../navigation.dart';

class NotificationBell extends StatefulWidget {
  const NotificationBell({super.key, this.onRouteRequested});
  final RouteRequestHandler? onRouteRequested;
  @override
  State<NotificationBell> createState() => _NotificationBellState();
}

class _NotificationBellState extends State<NotificationBell>
    with WidgetsBindingObserver {
  int? _count;
  bool _failed = false, _busy = false;
  int _generation = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AppHttp.sessionRevision.addListener(_account);
    NotificationsService.changed.addListener(_load);
    reviewChanges.addListener(_load);
    _load();
  }

  void _account() {
    _generation++;
    setState(() {
      _count = null;
      _failed = false;
      _busy = false;
    });
    _load();
  }

  @override
  void dispose() {
    _generation++;
    WidgetsBinding.instance.removeObserver(this);
    AppHttp.sessionRevision.removeListener(_account);
    NotificationsService.changed.removeListener(_load);
    reviewChanges.removeListener(_load);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    if (!AppHttp.authenticated || _busy) return;
    final generation = ++_generation;
    _busy = true;
    try {
      final data = await NotificationsService().request('nao-lidas/');
      if (mounted && generation == _generation) {
        setState(() {
          _count = data['count'] as int;
          _failed = false;
        });
      }
    } catch (_) {
      if (mounted && generation == _generation) setState(() => _failed = true);
    } finally {
      if (generation == _generation) _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final label = notificationText(context, 'Notificações', 'Notifications');
    final status = _failed
        ? notificationText(
            context,
            'contagem indisponível',
            'count unavailable',
          )
        : _count == null
        ? notificationText(
            context,
            'contagem não consultada',
            'count not loaded',
          )
        : notificationText(context, '$_count não lidas', '$_count unread');
    return IconButton(
      tooltip: '$label: $status',
      onPressed: () async {
        final result = await Navigator.push<Object?>(
          context,
          MaterialPageRoute<Object?>(
            builder: (_) =>
                NotificationsScreen(onRouteRequested: widget.onRouteRequested),
          ),
        );
        if (mounted && result is PlaceRouteRequest) {
          await dispatchRouteRequest(this.context, result, widget.onRouteRequested);
        }
        if (mounted) _load();
      },
      icon: Badge(
        isLabelVisible: _failed || (_count ?? 0) > 0,
        label: Text(_failed ? '!' : '${_count ?? 0}'),
        child: const Icon(Icons.notifications_outlined, size: 22),
      ),
    );
  }
}
