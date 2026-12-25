import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../app_theme.dart';
import '../models/accessibility_catalog.dart';
import '../services/app_http.dart';
import '../services/notifications_service.dart';
import '../services/places_service.dart';
import '../media/photo_gallery_screen.dart';
import 'own_reports_screen.dart';
import 'place_detail_screen.dart';
import 'login_screen.dart';
import '../navigation.dart';
import 'package:flutter/foundation.dart' show setEquals;
import '../widgets/accessibility_category_carousel.dart';

String notificationText(BuildContext context, String pt, String en) =>
    Localizations.localeOf(context).languageCode == 'en' ? en : pt;

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key, this.onRouteRequested});
  final RouteRequestHandler? onRouteRequested;
  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen>
    with WidgetsBindingObserver {
  final _service = NotificationsService();
  final _scroll = ScrollController();
  List<Map<String, dynamic>> _rows = [];
  String _filter = 'all';
  bool _busy = false, _failed = false, _more = false, _actionBusy = false;
  int _page = 1, _generation = 0;
  String t(String pt, String en) => notificationText(context, pt, en);
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AppHttp.sessionRevision.addListener(_account);
    _load();
  }

  void _account() {
    _generation++;
    setState(() {
      _rows = [];
      _busy = false;
      _failed = false;
      _more = false;
    });
    _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  @override
  void dispose() {
    _generation++;
    WidgetsBinding.instance.removeObserver(this);
    AppHttp.sessionRevision.removeListener(_account);
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load({bool more = false}) async {
    if (!AppHttp.authenticated || _busy) return;
    final generation = ++_generation;
    final account = AppHttp.sessionRevision.value;
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      final page = more ? _page + 1 : 1;
      final category = _filter == 'unread' ? 'all' : _filter;
      final data = await _service.request(
        '?page=$page&category=$category&unread=${_filter == 'unread'}',
      );
      if (!mounted ||
          generation != _generation ||
          account != AppHttp.sessionRevision.value) {
        return;
      }
      setState(() {
        final rows = (data['results'] as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        _rows = more ? [..._rows, ...rows] : rows;
        _page = page;
        _more = data['next'] != null;
      });
    } catch (_) {
      if (mounted && generation == _generation) setState(() => _failed = true);
    } finally {
      if (mounted && generation == _generation) setState(() => _busy = false);
    }
  }

  Future<void> _action(Future<void> Function() work) async {
    if (_actionBusy) return;
    setState(() => _actionBusy = true);
    try {
      await work();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is NotificationException && error.status == 404
                  ? t(
                      'Conteúdo indisponível ou acesso removido. Você pode voltar ao histórico.',
                      'Content unavailable or access removed. You can return to the history.',
                    )
                  : t(
                      'Não foi possível concluir. Tente novamente.',
                      'Could not complete. Try again.',
                    ),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _actionBusy = false);
    }
  }

  Future<void> _read(String path) async {
    await _service.request(path, method: 'POST');
    await _load();
  }

  Future<void> _open(Map<String, dynamic> row) async {
    final account = AppHttp.sessionRevision.value;
    final destination = await _service.request('${row['id']}/destino/');
    if (!mounted || account != AppHttp.sessionRevision.value) return;
    Widget screen;
    if (destination['kind'] == 'place') {
      final place = await const PlacesService().fetchPlace(
        destination['local_id'] as int,
      );
      if (!mounted || account != AppHttp.sessionRevision.value) return;
      screen = PlaceDetailScreen(
        place: place,
        userName: AppHttp.userName ?? '',
        onRouteRequested: widget.onRouteRequested,
      );
    } else if (destination['kind'] == 'photo') {
      screen = PhotoGalleryScreen(
        reviewId: destination['review_id'] as int?,
        manage: true,
      );
    } else {
      screen = OwnReportsScreen(
        showRequests: destination['kind'] == 'revisions',
      );
    }
    if (!mounted) return;
    final result = await Navigator.of(
      context,
    ).push<Object?>(MaterialPageRoute<Object?>(builder: (_) => screen));
    if (mounted &&
        account == AppHttp.sessionRevision.value &&
        result is PlaceRouteRequest) {
      await dispatchRouteRequest(context, result, widget.onRouteRequested);
    }
    // The route remains mounted: retain pagination, filter, focus and scroll.
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Scaffold(
      backgroundColor: colors.pageBackground,
      appBar: AppBar(
        title: Text(t('Notificações', 'Notifications')),
        actions: [
          IconButton(
            tooltip: t('Marcar todas como lidas', 'Mark all as read'),
            onPressed: !AppHttp.authenticated || _actionBusy
                ? null
                : () => _action(() => _read('ler-todas/')),
            icon: const Icon(Icons.done_all, size: 22),
          ),
          IconButton(
            tooltip: t('Preferências', 'Preferences'),
            onPressed: !AppHttp.authenticated
                ? null
                : () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => const NotificationPreferencesScreen(),
                    ),
                  ),
            icon: const Icon(Icons.tune, size: 22),
          ),
        ],
      ),
      body: !AppHttp.authenticated
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      t(
                        'Entre para consultar seus avisos privados. Mapa e busca continuam disponíveis.',
                        'Sign in to view private notices. Map and search remain available.',
                      ),
                    ),
                    TextButton(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => const LoginScreen(),
                        ),
                      ),
                      child: Text(t('Entrar', 'Sign in')),
                    ),
                  ],
                ),
              ),
            )
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 850),
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          for (final entry in {
                            'all': t('Todas', 'All'),
                            'unread': t('Não lidas', 'Unread'),
                            'place': t(
                              'Locais acompanhados',
                              'Followed places',
                            ),
                            'contributions': t(
                              'Minhas contribuições',
                              'My contributions',
                            ),
                          }.entries)
                            FilterChip(
                              label: Text(entry.value),
                              selected: _filter == entry.key,
                              onSelected: _busy
                                  ? null
                                  : (_) {
                                      setState(() {
                                        _filter = entry.key;
                                        _rows = [];
                                      });
                                      _load();
                                    },
                            ),
                        ],
                      ),
                    ),
                    if (_failed)
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          children: [
                            Text(
                              _rows.isEmpty
                                  ? t('Falha de rede.', 'Network error.')
                                  : t(
                                      'Dados anteriores. Não foi possível atualizar.',
                                      'Previous data. Refresh failed.',
                                    ),
                            ),
                            TextButton(
                              onPressed: () => _load(),
                              child: Text(t('Tentar novamente', 'Retry')),
                            ),
                          ],
                        ),
                      ),
                    if (_busy) const LinearProgressIndicator(),
                    if (!_busy && !_failed && _rows.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          _filter == 'unread'
                              ? t(
                                  'Nenhuma não lida.',
                                  'No unread notifications.',
                                )
                              : t(
                                  'Nenhuma notificação nesta categoria.',
                                  'No notifications in this category.',
                                ),
                        ),
                      ),
                    Expanded(
                      child: RefreshIndicator(
                        onRefresh: _load,
                        child: ListView.builder(
                          controller: _scroll,
                          key: const PageStorageKey('notifications'),
                          physics: const AlwaysScrollableScrollPhysics(),
                          itemCount: _rows.length + (_more ? 1 : 0),
                          itemBuilder: (context, index) {
                            if (index == _rows.length) {
                              return TextButton(
                                onPressed: _busy
                                    ? null
                                    : () => _load(more: true),
                                child: Text(t('Carregar mais', 'Load more')),
                              );
                            }
                            final row = _rows[index];
                            final place = row['kind'] == 'place';
                            final resource = AccessibilityCatalog.find(
                              row['resource'] as String? ?? '',
                            );
                            final stamp = DateTime.parse(
                              row['created_at'] as String,
                            ).toLocal();
                            final date = DateFormat.yMd(
                              Localizations.localeOf(context).toString(),
                            ).add_Hm().format(stamp);
                            return Card(
                              margin: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 5,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Icon(
                                          place
                                              ? Icons.place_outlined
                                              : Icons.fact_check_outlined,
                                          size: 22,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            place
                                                ? row['local_name']
                                                          as String? ??
                                                      t(
                                                        'Local indisponível',
                                                        'Place unavailable',
                                                      )
                                                : row['kind'] == 'photo'
                                                ? t(
                                                    'Sua foto foi analisada',
                                                    'Your photo was reviewed',
                                                  )
                                                : row['kind'] == 'revision'
                                                ? t(
                                                    'Sua contribuição precisa de revisão',
                                                    'Your contribution needs revision',
                                                  )
                                                : t(
                                                    'Sua denúncia foi analisada',
                                                    'Your report was reviewed',
                                                  ),
                                            style: Theme.of(
                                              context,
                                            ).textTheme.titleSmall,
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (place)
                                      Text(
                                        resource?.name(context) ??
                                            row['resource'] as String,
                                      ),
                                    Text(
                                      place
                                          ? t(
                                              'A informação passou de ${_state(row['previous_state'])} para ${_state(row['state'])}. Consulte as fontes antes da visita.',
                                              'Information changed from ${_state(row['previous_state'])} to ${_state(row['state'])}. Check sources before visiting.',
                                            )
                                          : t(
                                              'Consulte o resultado da análise.',
                                              'View the review outcome.',
                                            ),
                                    ),
                                    Text(date),
                                    if (row['read_at'] == null)
                                      Text(
                                        t('Não lida', 'Unread'),
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          color: colors.primary,
                                        ),
                                      ),
                                    Wrap(
                                      spacing: 8,
                                      children: [
                                        TextButton(
                                          onPressed: _actionBusy
                                              ? null
                                              : () => _action(() => _open(row)),
                                          child: Text(
                                            place
                                                ? t(
                                                    'Ver informações',
                                                    'View information',
                                                  )
                                                : t(
                                                    'Ver resultado',
                                                    'View result',
                                                  ),
                                          ),
                                        ),
                                        if (row['read_at'] == null)
                                          TextButton(
                                            onPressed: _actionBusy
                                                ? null
                                                : () => _action(
                                                    () => _read(
                                                      '${row['id']}/ler/',
                                                    ),
                                                  ),
                                            child: Text(
                                              t(
                                                'Marcar como lida',
                                                'Mark as read',
                                              ),
                                            ),
                                          ),
                                        if (place && row['local_id'] != null)
                                          TextButton(
                                            onPressed: _actionBusy
                                                ? null
                                                : () => _action(() async {
                                                    await _service.request(
                                                      'locais/${row['local_id']}/',
                                                      method: 'PUT',
                                                      data: {'muted': true},
                                                    );
                                                    if (mounted) {
                                                      ScaffoldMessenger.of(
                                                        this.context,
                                                      ).showSnackBar(
                                                        SnackBar(
                                                          content: Text(
                                                            t(
                                                              'Avisos silenciados. Seus salvos foram preservados.',
                                                              'Notices muted. Your saved places were preserved.',
                                                            ),
                                                          ),
                                                        ),
                                                      );
                                                    }
                                                  }),
                                            child: Text(
                                              t(
                                                'Silenciar local',
                                                'Mute place',
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  String _state(dynamic state) => switch (state) {
    'presence_reported' => t('presença relatada', 'reported presence'),
    'absence_reported' => t('ausência relatada', 'reported absence'),
    'divergent' => t('divergente', 'conflicting'),
    'limited' => t('limitado', 'limited'),
    'not_applicable' => t('não aplicável', 'not applicable'),
    _ => t('desconhecido', 'unknown'),
  };
}

class NotificationPreferencesScreen extends StatefulWidget {
  const NotificationPreferencesScreen({super.key});
  @override
  State<NotificationPreferencesScreen> createState() =>
      _NotificationPreferencesScreenState();
}

class _NotificationPreferencesScreenState
    extends State<NotificationPreferencesScreen> {
  final _service = NotificationsService();
  Map<String, dynamic>? _data;
  bool _busy = false, _failed = false;
  bool _resourcesLoaded = false, _saveFailed = false;
  bool _allowExit = false, _exitDialog = false;
  Set<String> _resources = {}, _savedResources = {};
  Map<String, dynamic>? _retryUpdate;
  String _category = AccessibilityCatalog.dimensions.keys.first;
  bool get _dirty => !setEquals(_resources, _savedResources);
  int _generation = 0;
  String t(String pt, String en) => notificationText(context, pt, en);
  @override
  void initState() {
    super.initState();
    AppHttp.sessionRevision.addListener(_account);
    _load();
  }

  void _account() {
    _generation++;
    setState(() {
      _data = null;
      _busy = false;
      _failed = false;
      _saveFailed = false;
      _resourcesLoaded = false;
      _retryUpdate = null;
      _resources = {};
      _savedResources = {};
      _allowExit = false;
      _category = AccessibilityCatalog.dimensions.keys.first;
    });
    _load();
  }

  @override
  void dispose() {
    _generation++;
    AppHttp.sessionRevision.removeListener(_account);
    super.dispose();
  }

  Future<void> _load({Map<String, dynamic>? update}) async {
    final generation = ++_generation;
    if (!AppHttp.authenticated) return;
    setState(() {
      _busy = true;
      _failed = false;
      _saveFailed = false;
    });
    try {
      final data = await _service.request(
        'preferencias/',
        method: update == null ? 'GET' : 'PATCH',
        data: update,
      );
      if (mounted && generation == _generation) {
        setState(() {
          _data = data;
          _retryUpdate = null;
          _savedResources = Set<String>.from(data['resources'] as List);
          if (!_resourcesLoaded || update?.containsKey('resources') == true) {
            _resources = {..._savedResources};
          }
          _resourcesLoaded = true;
        });
      }
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() {
          _failed = true;
          _saveFailed = update != null;
          _retryUpdate = update;
        });
      }
    } finally {
      if (mounted && generation == _generation) setState(() => _busy = false);
    }
  }

  Future<void> _saveResources() async {
    final account = AppHttp.sessionRevision.value, generation = _generation + 1;
    await _load(update: {'resources': _resources.toList()});
    if (mounted &&
        !_failed &&
        AppHttp.authenticated &&
        account == AppHttp.sessionRevision.value &&
        generation == _generation) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(t('Preferências salvas.', 'Preferences saved.')),
        ),
      );
    }
  }

  Future<void> _confirmLeave() async {
    if (_exitDialog) return;
    _exitDialog = true;
    final account = AppHttp.sessionRevision.value;
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(t('Alterações não salvas', 'Unsaved changes')),
        content: Text(
          t(
            'Suas escolhas ainda não foram salvas.',
            'Your selections have not been saved yet.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(t('Continuar editando', 'Keep editing')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(t('Descartar alterações', 'Discard changes')),
          ),
        ],
      ),
    );
    _exitDialog = false;
    if (!mounted ||
        account != AppHttp.sessionRevision.value ||
        discard != true) {
      return;
    }
    setState(() => _allowExit = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && account == AppHttp.sessionRevision.value) {
        Navigator.pop(context);
      }
    });
  }

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop: !_dirty || (!_busy && _allowExit),
    onPopInvokedWithResult: (didPop, result) {
      if (!didPop && !_busy) _confirmLeave();
    },
    child: Scaffold(
      appBar: AppBar(
        title: Text(t('Preferências de avisos', 'Notification preferences')),
      ),
      bottomNavigationBar: _data == null || !AppHttp.authenticated
          ? null
          : SafeArea(
              child: Container(
                decoration: BoxDecoration(
                  color: AppColors.of(context).surface,
                  border: Border(
                    top: BorderSide(color: AppColors.of(context).border),
                  ),
                ),
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Center(
                  heightFactor: 1,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 818),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        key: const ValueKey('notification-resources-save'),
                        onPressed: _busy || !_dirty ? null : _saveResources,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(48, 48),
                        ),
                        icon: const Icon(Icons.check_outlined, size: 22),
                        label: Text(
                          t('Salvar preferências', 'Save preferences'),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
      body: !AppHttp.authenticated
          ? Center(
              child: Text(
                t(
                  'Entre para alterar preferências.',
                  'Sign in to change preferences.',
                ),
              ),
            )
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 850),
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (_busy) const LinearProgressIndicator(),
                    if (_failed) ...[
                      Text(
                        t(
                          _saveFailed
                              ? 'Não foi possível salvar. Suas escolhas foram mantidas.'
                              : 'Preferências indisponíveis. Alterações não confirmadas.',
                          _saveFailed
                              ? 'Could not save. Your selections were kept.'
                              : 'Preferences unavailable. Changes not confirmed.',
                        ),
                      ),
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () =>
                                  _retryUpdate?.containsKey('resources') == true
                                  ? _saveResources()
                                  : _load(update: _retryUpdate),
                        child: Text(t('Tentar novamente', 'Retry')),
                      ),
                    ],
                    if (_data != null) ...[
                      SwitchListTile(
                        key: const ValueKey('notification-followed-toggle'),
                        title: Text(
                          t(
                            'Avisos de locais acompanhados',
                            'Followed place notices',
                          ),
                        ),
                        subtitle: Text(
                          t(
                            'Ao ativar, você concorda em receber mudanças de acessibilidade dos locais salvos.',
                            'Enable to opt in to accessibility changes at saved places.',
                          ),
                        ),
                        value: _data!['followed_places'] == true,
                        onChanged: _busy
                            ? null
                            : (value) =>
                                  _load(update: {'followed_places': value}),
                      ),
                      SwitchListTile(
                        title: Text(
                          t(
                            'Resultados das minhas contribuições',
                            'My contribution outcomes',
                          ),
                        ),
                        subtitle: Text(
                          t(
                            'Receba resultados de análise das suas fotos e denúncias.',
                            'Receive review outcomes for your photos and reports.',
                          ),
                        ),
                        value: _data!['contributions'] == true,
                        onChanged: _busy
                            ? null
                            : (value) =>
                                  _load(update: {'contributions': value}),
                      ),
                      Text(
                        t('Recursos de interesse', 'Features of interest'),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        t(
                          'Nenhum selecionado: avisar sobre todos. A seleção é opcional e não altera suas preferências de busca.',
                          'None selected: notify about all. Optional selection does not change search preferences.',
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          t(
                            '${_resources.length} selecionados',
                            '${_resources.length} selected',
                          ),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      AccessibilityCategoryCarousel(
                        categories: AccessibilityCatalog.dimensions.keys
                            .toList(),
                        selected: _category,
                        keyPrefix: 'notification-category',
                        onSelected: (value) =>
                            setState(() => _category = value),
                      ),
                      for (final resource
                          in AccessibilityCatalog.resources.where(
                            (resource) => resource.dimension == _category,
                          ))
                        CheckboxListTile(
                          key: ValueKey('notification-resource-${resource.id}'),
                          title: Text(resource.name(context)),
                          value: _resources.contains(resource.id),
                          onChanged: _busy
                              ? null
                              : (value) {
                                  setState(() {
                                    value == true
                                        ? _resources.add(resource.id)
                                        : _resources.remove(resource.id);
                                  });
                                },
                        ),
                      const Divider(),
                      Text(
                        t('Locais silenciados', 'Muted places'),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      if ((_data!['muted_places'] as List).isEmpty)
                        Text(t('Nenhum local silenciado.', 'No muted places.')),
                      for (final place in _data!['muted_places'] as List)
                        ListTile(
                          title: Text(place['local__nome'] as String),
                          trailing: IconButton(
                            tooltip: t('Reativar avisos', 'Unmute'),
                            icon: const Icon(
                              Icons.notifications_active_outlined,
                            ),
                            onPressed: _busy
                                ? null
                                : () async {
                                    try {
                                      await _service.request(
                                        'locais/${place['local_id']}/',
                                        method: 'PUT',
                                        data: {'muted': false},
                                      );
                                      await _load();
                                    } catch (_) {
                                      if (mounted) {
                                        setState(() => _failed = true);
                                      }
                                    }
                                  },
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ),
    ),
  );
}
