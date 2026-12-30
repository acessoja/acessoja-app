import '../widgets/comparison_selection.dart';
import '../widgets/notification_bell.dart';

import 'dart:math' as math;

import '../services/discovery_controller.dart';
import '../services/current_position.dart';
import '../models/place_distance.dart';
import '../models/discovery_query.dart';
import '../models/geo_candidate.dart';
import 'geographic_search_screen.dart';
import 'map_point_picker.dart';
import 'manual_registration_screen.dart';
import '../widgets/responsive_navigation_bar.dart';
import '../widgets/accessibility_host.dart';
import '../models/discovery_filters.dart';
import '../models/accessibility_catalog.dart';
import '../services/accessibility_preferences_service.dart';
import '../l10n/accessibility_strings.dart';
import '../widgets/accessibility_filter_panel.dart';
import '../widgets/active_discovery_filters.dart';
import 'accessibility_preferences_screen.dart';
import '../widgets/adaptive_place_layer.dart';
import '../widgets/navigation_panel.dart';
import 'route_planning_screen.dart';
import '../l10n/route_strings.dart';
import '../models/navigation_route.dart';
import '../models/route_history.dart';
import '../services/route_history_service.dart';
import '../services/route_history_recorder.dart';
import '../l10n/contribution_strings.dart';
import '../services/navigation_controller.dart';
import '../services/route_service.dart';
import 'contributions_screen.dart';
import 'review_editor_screen.dart';
import 'place_reviews_screen.dart';
import '../navigation.dart';
import '../widgets/safe_state.dart';
import '../l10n/strings.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';

import '../services/app_http.dart';
import '../services/auth_session_controller.dart';
import '../services/review_changes.dart';
import '../services/card127_performance_probe.dart';
import '../services/places_service.dart';
import '../services/map_discovery_cache.dart';
import '../services/map_index_repository.dart';
import '../services/offline_status.dart';
import '../models/map_place.dart';
import '../services/location_service.dart';
import '../widgets/external_place_registration.dart';
import '../widgets/persistent_place_panel.dart';
import '../widgets/place_share_sheet.dart';

import 'package:flutter/services.dart';

import '../widgets/catalog_status.dart';
import '../widgets/map_results_sheet.dart';
import '../services/place_preview_controller.dart';
import '../l10n/map_strings.dart';
import '../widgets/map_search_sheet.dart';
import '../app_theme.dart';
import '../config.dart';
import '../widgets/stadia_map_surface.dart';
import 'saved_places_screen.dart';
import 'login_screen.dart';
import '../widgets/guest_access.dart';
import 'explorar_screen.dart';
import 'sugestoes_screen.dart';
import 'settings_screen.dart';
import '../media/media_cache.dart';
import 'rights_screen.dart';

class MainScreen extends StatefulWidget {
  final String userName;
  final MapPlace? publicPlace;

  /// Injection points for deterministic tests without GPS or tile requests.
  final bool trackLocation;
  final TileProvider? tileProvider;
  final LocationService? locationService;
  final RouteService? routeService;
  final ExternalNavigation? externalNavigation;
  final DateTime Function()? clock;
  final bool isGuest;
  final bool openSavedOnStart;
  final bool openContributionsOnStart;
  final AccessibilityPreferencesService preferencesService;
  final RouteHistoryService routeHistoryService;

  const MainScreen({
    super.key,
    required this.userName,
    this.publicPlace,
    this.trackLocation = true,
    this.locationService,
    this.routeService,
    this.externalNavigation,
    this.clock,
    this.isGuest = false,
    this.openSavedOnStart = false,
    this.openContributionsOnStart = false,
    this.preferencesService = const AccessibilityPreferencesService(),
    this.routeHistoryService = const RouteHistoryService(),
    this.tileProvider,
  });

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends SafeState<MainScreen>
    with WidgetsBindingObserver {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final PlacesService _placesService = const PlacesService();
  final _mapDiscoveryCache = MapDiscoveryCache();
  final _mapIndexRepository = MapIndexRepository();
  bool _mapIndexReady = false;
  int _mapIndexGeneration = 0;
  late final _externalDiscovery = ExternalDiscoveryController(
    service: _placesService,
    clock: widget.clock,
  );
  late final _catalog = DiscoveryController(
    service: _placesService,
    catalog: true,
  );
  void _externalChanged() {
    if (!mounted) {
      return;
    }
    setState(() {});
    _placesRevision.value++;
  }

  late final PlacePreviewController _preview = PlacePreviewController(
    service: _placesService,
  );
  final _mapResultsFocus = FocusNode(debugLabel: 'map-results');
  FocusNode? _panelReturnFocus;
  final _mapSurfaceKey = GlobalKey();
  final _searchControlKey = GlobalKey();
  final _countAreaKey = GlobalKey();
  final _menuAreaKey = GlobalKey();
  final _recenterAreaKey = GlobalKey();
  // Atualiza os detalhes da busca exibidos dentro da folha de busca.
  final _statusUpdates = ValueNotifier<int>(0);
  Rect? _panelRect;
  List<Rect> _controlRects = [];
  AccessibilityControlsHandle? _accessibilityControls;
  Animation<double>? _mapRouteAnimation;
  bool _panelActionBusy = false, _measureScheduled = false;
  MapPlace? _lastPreviewRecord;
  PlacePanelContext? _routePanelReturn;
  int _routeOperation = 0, _cameraRevision = 0, _externalRequest = 0;
  bool _openingRoute = false, _routeCameraMoved = false;
  final _routeUiUpdates = ValueNotifier<int>(0);
  Route<void>? _routePresentation;
  DialogRoute<bool>? _exitDialog;
  ({
    int operation,
    int account,
    int cameraRevision,
    int searchRevision,
    int filterRevision,
    LatLng center,
    double zoom,
    double rotation,
    PlacePanelContext? panel,
  })?
  _routeReturn;

  late final LocationService _locationService =
      widget.locationService ?? const LocationService();

  String get _activeUserName => AppHttp.userName ?? widget.userName;
  String get _distanceUnit =>
      PositionScope.read(context)?.unit ?? _unidadeDistancia;
  String _unidadeDistancia = 'KM';
  bool _allowSuggestions = true;
  bool _hasLocation = false;
  String _nomeCompleto = '';
  String _fotoPerfil = '';

  int _profileRequest = 0;
  Future<void> _loadUserProfile() async {
    if (widget.isGuest && !AppHttp.authenticated) {
      return;
    }
    final request = ++_profileRequest;
    final session = AppHttp.sessionRevision.value;
    try {
      final uri = Uri.parse(
        '${Config.baseUrl}/api/usuarios/perfil/?nome=${Uri.encodeComponent(_activeUserName)}',
      );
      final resp = await AppHttp.get(uri);
      if (!mounted ||
          request != _profileRequest ||
          session != AppHttp.sessionRevision.value) {
        return;
      }
      if (resp.statusCode == 200) {
        final data = json.decode(utf8.decode(resp.bodyBytes));
        setState(() {
          _unidadeDistancia = data['unidade_distancia'] ?? 'KM';
          PositionScope.read(context)?.unit = _unidadeDistancia;
          _allowSuggestions = data['permitir_sugestoes'] != false;
          _visitConsent =
              data['historico_visivel'] == true &&
              data['compartilhar_localizacao'] == true;
          _nomeCompleto = (data['nome_completo'] ?? '').toString().isNotEmpty
              ? data['nome_completo']
              : _activeUserName;
          _fotoPerfil = (data['foto_perfil'] ?? '').toString();
        });
      }
    } catch (e) {
      if (!mounted) {
        return;
      }
      debugPrint('Request failed');
    }
  }

  ImageProvider? _avatarImage() => MediaSessionCache.legacyAvatar(_fotoPerfil);

  String _formatDistance(dynamic value) {
    final km = value is num
        ? value.toDouble()
        : double.tryParse(
                value
                    .toString()
                    .replaceAll(RegExp(r'[^0-9.,]'), '')
                    .replaceAll(',', '.'),
              ) ??
              0;
    final miles = _distanceUnit == 'Milha';
    return '${context.number(miles ? km * 0.621371 : km)} ${miles ? 'mi' : 'km'}';
  }

  LatLng _currentLocation = const LatLng(
    -16.3267,
    -48.9528,
  ); // Default: AnÃƒÂ¡polis, GO
  LatLng? _destinationLocation;
  String _currentAddress = 'AnÃƒÂ¡polis, GoiÃƒÂ¡s, Brasil';
  String _destinationAddress = '';
  String _destinationStreet = '';
  List<LatLng> _routePoints = [];
  NavigationRoute? _displayedRoute;
  bool _routeFitPending = false;
  bool _foreground = true;
  int _locationRequest = 0;
  int _streamGeneration = 0;
  LocationIssue _locationIssue = LocationIssue.notRequested;
  bool _permissionRequested = false;
  bool _isRouting = false;
  bool _visitConsent = false;
  bool _arrivalRecorded = false;
  int? _routeLocalId;
  int _routeRequest = 0;
  Timer? _viewportTimer;
  // Recarrega os locais da ÃƒÂ¡rea visÃƒÂ­vel quando o mapa para de mover.
  Timer? _navigationTimer;
  LatLng _viewportCenter = const LatLng(-16.3267, -48.9528);
  LatLng? _pendingViewportCenter;
  bool _pendingViewportGesture = false;
  NavigationFix? _lastFix;
  late final NavigationController _navigation = NavigationController(
    recalculate: (widget.routeService ?? const RouteService()).calculate,
    clock: widget.clock,
  );
  RouteHistoryDestination? _historyDestination;
  bool _navigationSessionStarted = false;
  late final RouteHistoryRecorder _historyRecorder = RouteHistoryRecorder(
    widget.routeHistoryService,
    onFailure: () {
      if (mounted) {
        _showErrorSnackBar(context.l10n.historyRecordingFailed);
      }
    },
  );

  bool get _freshLocation =>
      _hasLocation &&
      _lastFix != null &&
      _lastFix!.problem(_navigation.now()) == null;

  void _onNavigationChanged() {
    if (!mounted) {
      return;
    }
    _routeUiUpdates.value++;
    if (_navigation.phase == NavigationPhase.ended) _restoreRouteOrigin();
    _historyRecorder.observe(_navigation);
    final currentRoute = _navigation.route;
    final changedRoute = !identical(_displayedRoute, currentRoute);
    _displayedRoute = currentRoute;
    setState(() {
      _isRouting = _navigation.phase != NavigationPhase.ended;
      _routePoints = currentRoute?.points ?? [];
      _destinationLocation = _navigation.destination;
    });
    if (_navigation.phase == NavigationPhase.running && _foreground) {
      _navigationTimer ??= Timer.periodic(const Duration(seconds: 10), (_) {
        if (!mounted || !_foreground) {
          return;
        }
        _navigation.checkFreshness();
        if (_navigation.phase == NavigationPhase.running &&
            widget.trackLocation) {
          unawaited(_initLocationTracking(requestPermission: false));
        }
      });
      if (_routePresentation == null &&
          _navigation.follow &&
          _mapReady &&
          _freshLocation) {
        _routeCameraMoved = true;
        _mapController.move(_currentLocation, 17);
      }
    } else {
      _navigationTimer?.cancel();
      _navigationTimer = null;
    }
    if (_routePresentation == null &&
        changedRoute &&
        currentRoute != null &&
        _navigation.phase != NavigationPhase.running) {
      _routeFitPending = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && identical(currentRoute, _navigation.route)) {
          _fitRouteBounds();
        }
      });
    }
    if (_navigation.phase == NavigationPhase.arrived && !_arrivalRecorded) {
      _arrivalRecorded = true;
      if (_visitConsent && _routeLocalId != null) {
        _registraVisita(_routeLocalId!);
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground) {
      _routeRequest++;
      _locationRequest++;
      _streamGeneration++;
      _positionStream?.cancel();
      _positionStream = null;
      _locating = false;
      _lastFix = null;
      _navigation.interrupt('tab_inactive');
      if (mounted) {
        setState(() {
          _hasLocation = false;
          PositionScope.read(context)?.clear();
          _locationIssue = LocationIssue.stale;
          _locationMessage = context.locationIssue(_locationIssue);
        });
      }
    }
    // Returning never resumes guidance or requests permission automatically.
  }

  Future<void> _beginNavigation() async {
    final request = ++_routeRequest;
    if (!_freshLocation && widget.trackLocation) {
      await _initLocationTracking();
    }
    if (!mounted || !_foreground || request != _routeRequest) {
      return;
    }
    final alreadyStarted = _navigationSessionStarted;
    if (_navigation.start(_freshLocation ? _lastFix : null) &&
        !alreadyStarted) {
      _navigationSessionStarted = true;
      final destination = _historyDestination;
      if (destination != null) {
        _historyRecorder.begin(
          destination,
          _navigation,
          originIsCurrent:
              widget.trackLocation && _freshLocation && _foreground,
        );
      }
    }
  }

  void _endNavigation({bool preservePlanning = false}) {
    if (_navigation.phase == NavigationPhase.ended) return;
    final destination = _navigation.destination;
    final origin = _navigation.origin;
    final manualOrigin = _navigation.manualOrigin;
    _routeRequest++;
    _locationRequest++;
    _locating = false;
    _navigation.end();
    _historyDestination = null;
    _navigationSessionStarted = false;
    setState(() {
      _routePoints = [];
      _destinationLocation = null;
      _destinationAddress = '';
      _destinationStreet = '';
      _routeLocalId = null;
      _arrivalRecorded = false;
      _displayedRoute = null;
      _routeFitPending = false;
    });
    if (preservePlanning && destination != null) {
      _navigation.selectDestination(destination);
      if (origin != null) {
        _navigation.chooseOrigin(origin, manual: manualOrigin);
      }
    }
  }

  void _reviewRouteOrigin() {
    _routeRequest++;
    _navigation.reviewOrigin();
  }

  void _chooseMapOrigin([LatLng? selected]) {
    if (selected == null && !_mapReady || _navigation.destination == null) {
      return;
    }
    _routeRequest++;
    _navigation.chooseOrigin(selected ?? _mapController.camera.center);
  }

  Future<void> _calculateChosenOrigin() async {
    final request = ++_routeRequest;
    if (_navigation.manualOrigin) {
      await _navigation.calculateOrigin();
      return;
    }
    if (!_freshLocation && widget.trackLocation) {
      await _initLocationTracking();
    }
    if (!mounted || !_foreground || request != _routeRequest) {
      return;
    }
    await _navigation.calculateFromFix(_freshLocation ? _lastFix : null);
  }

  Future<void> _refreshRouteOrigin() async {
    final request = ++_routeRequest;
    if (widget.trackLocation) {
      await _initLocationTracking();
    }
    if (!mounted ||
        !_foreground ||
        request != _routeRequest ||
        !_freshLocation) {
      return;
    }
    if (_navigation.phase == NavigationPhase.choosingOrigin ||
        _navigation.phase == NavigationPhase.failed) {
      _navigation.chooseOrigin(_lastFix!.point, manual: false);
      _navigation.update(_lastFix!);
    }
  }

  Future<void> _recalculateRoute() async {
    if (_navigation.busy) {
      return;
    }
    final request = ++_routeRequest;
    if (!_freshLocation && widget.trackLocation) {
      await _initLocationTracking();
    }
    if (!mounted || !_foreground || request != _routeRequest) {
      return;
    }
    await _navigation.reroute(_freshLocation ? _lastFix : null);
  }

  Future<void> _openLocationSettings() async {
    final opened = await _locationService.openSettings(
      location: _locationIssue == LocationIssue.disabled,
    );
    if (mounted && !opened) {
      _showErrorSnackBar(
        context.routeText(
          'NÃƒÂ£o foi possÃƒÂ­vel abrir as configuraÃƒÂ§ÃƒÂµes. Revise as permissÃƒÂµes do dispositivo.',
          'Unable to open settings. Review your device permissions.',
        ),
      );
    }
  }

  Future<void> _externalNavigation(
    LatLng point,
    ExternalNavigator provider, {
    ExternalRouteAction action = ExternalRouteAction.navigate,
  }) async {
    final request = ++_externalRequest;
    final operation = _routeOperation, account = AppHttp.sessionRevision.value;
    // Launch before the first await: the browser still has the tap activation.
    final opening = (widget.externalNavigation ?? const ExternalNavigation())
        .open(point, provider, origin: _navigation.origin, action: action);
    final opened = await opening;
    if (!mounted ||
        request != _externalRequest ||
        operation != _routeOperation ||
        account != AppHttp.sessionRevision.value) {
      return;
    }
    if (!opened) {
      _showErrorSnackBar(
        context.routeText(
          'N\u00e3o foi poss\u00edvel abrir o aplicativo externo. Continue no AcessoJ\u00e1 ou tente novamente.',
          'Unable to open the external app. Continue in AcessoJ\u00e1 or try again.',
        ),
      );
    }
  }

  Future<void> _openContributions() async {
    if (!AppHttp.canReadDevicePrivateData) {
      await _showGuestAccess(saved: false);
      return;
    }
    final account = AppHttp.sessionRevision.value;
    final result = await Navigator.push<Object?>(
      context,
      MaterialPageRoute(
        builder: (_) => ContributionsScreen(
          userName: _activeUserName,
          location: _hasLocation ? _currentLocation : null,
          mapCenter: _mapReady ? _mapController.camera.center : _viewportCenter,
          distanceUnit: _distanceUnit,
        ),
      ),
    );
    if (!mounted || account != AppHttp.sessionRevision.value) {
      return;
    }
    _preview.invalidate();
    if (_mapIndexReady) {
      await _refreshPublicMapIndex();
    } else {
      await _fetchEstablishments();
    }
    if (!mounted || account != AppHttp.sessionRevision.value) {
      return;
    }
    if (result is Map<String, dynamic>) {
      if (result['_action'] == 'route') {
        await _startRoute(result);
      } else {
        await _openLocalPreview(result);
      }
    }
  }

  Future<bool?> _evaluatePlace(Map<String, dynamic> local) =>
      Navigator.push<bool>(
        context,
        MaterialPageRoute(builder: (_) => ReviewEditorScreen(place: local)),
      );

  DiscoveryFilterState _filterState = DiscoveryFilterState();
  int _filterRevision = 0, _preferencesRequest = 0;
  bool _personalizationLoading = false;
  String? _preferencesMessage;
  String _searchText = '';

  void _manualFilters(
    DiscoveryFilters filters, [
    Set<String> touched = const {},
  ]) {
    _filterRevision++;
    setState(() {
      _filterState = _filterState.commitDraft(filters, touched);
      _preferencesMessage = null;
    });
    _placesRevision.value++;
    unawaited(_fetchEstablishments());
  }

  void _clearFilters() {
    _filterRevision++;
    setState(() {
      _filterState = _filterState.clear();
      _preferencesMessage = null;
    });
    _placesRevision.value++;
    unawaited(_fetchEstablishments());
  }

  void _deactivatePreferences() {
    _filterRevision++;
    setState(() {
      _filterState = _filterState.deactivate();
      _preferencesMessage = null;
    });
    _placesRevision.value++;
    unawaited(_fetchEstablishments());
  }

  Future<void> _usePreferences() async {
    if (_personalizationLoading) {
      return;
    }
    if (!AppHttp.authenticated) {
      setState(
        () => _preferencesMessage = context.accessibilityText(
          'Entre para usar prefer\u00eancias. A busca e os filtros manuais continuam dispon\u00edveis.',
          'Sign in to use preferences. Search and manual filters remain available.',
        ),
      );
      _placesRevision.value++;
      return;
    }
    final request = ++_preferencesRequest;
    final revision = _filterRevision;
    final session = AppHttp.sessionRevision.value;
    setState(() {
      _personalizationLoading = true;
      _preferencesMessage = null;
    });
    _placesRevision.value++;
    try {
      final preferences = await widget.preferencesService.load();
      if (!mounted ||
          request != _preferencesRequest ||
          session != AppHttp.sessionRevision.value) {
        return;
      }
      if (revision != _filterRevision) {
        setState(
          () => _preferencesMessage = context.accessibilityText(
            'Os filtros mudaram durante a consulta. Use a a\u00e7\u00e3o novamente para aplicar as prefer\u00eancias.',
            'Filters changed during the request. Use the action again to apply preferences.',
          ),
        );
        return;
      }
      if (preferences.catalogVersion != resourceCatalogVersion ||
          preferences.unavailable.isNotEmpty) {
        throw const PreferencesException(400, 'unavailable_resources');
      }
      if (preferences.resources.isEmpty) {
        setState(
          () => _preferencesMessage = context.accessibilityText(
            'Sem prefer\u00eancias cadastradas. Voc\u00ea pode configur\u00e1-las; os filtros atuais foram preservados.',
            'No saved preferences. You can configure them; current filters were preserved.',
          ),
        );
        return;
      }
      _filterRevision++;
      setState(
        () => _filterState = _filterState.applyPreferences(
          preferences.resources,
          catalogVersion: preferences.catalogVersion,
        ),
      );
      unawaited(_fetchEstablishments());
    } catch (error) {
      if (mounted && request == _preferencesRequest) {
        setState(() => _preferencesMessage = context.preferenceFailure(error));
      }
    } finally {
      if (mounted && request == _preferencesRequest) {
        setState(() => _personalizationLoading = false);
        _placesRevision.value++;
      }
    }
  }

  Future<void> _configurePreferences() async {
    if (!AppHttp.authenticated) {
      await _usePreferences();
      return;
    }
    _preferencesRequest++;
    setState(() => _personalizationLoading = false);
    // Editing the profile never applies its choices to this search.
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            AccessibilityPreferencesScreen(service: widget.preferencesService),
      ),
    );
    if (mounted) {
      setState(() => _preferencesMessage = null);
      _placesRevision.value++;
    }
  }

  Widget _activeFilters() => ActiveDiscoveryFilters(
    state: _filterState,
    onChange: _manualFilters,
    onClear: _clearFilters,
    onUsePreferences: _usePreferences,
    onDeactivate: _deactivatePreferences,
    onConfigure: _configurePreferences,
    onPersonalResource: (id) {
      _filterRevision++;
      setState(
        () =>
            _filterState = _filterState.commitDraft(_filterState.filters, {id}),
      );
      _placesRevision.value++;
      unawaited(_fetchEstablishments());
    },
    onPersonalMode: (mode) {
      _filterRevision++;
      setState(() => _filterState = _filterState.withPersonalMode(mode));
      _placesRevision.value++;
      unawaited(_fetchEstablishments());
    },
    onPersonalUnknown: (value) {
      _filterRevision++;
      setState(
        () => _filterState = _filterState.withPersonalMode(
          _filterState.personalMode,
          includeUnknown: value,
        ),
      );
      _placesRevision.value++;
      unawaited(_fetchEstablishments());
    },
    loading: _personalizationLoading,
    message: _preferencesMessage,
  );

  void _beginFilters() {
    _preferencesRequest++;
    setState(() => _personalizationLoading = false);
  }

  void _sessionChanged() {
    _internalDebounce?.cancel();
    _locationRequest++;
    _streamGeneration++;
    _positionStream?.cancel();
    _positionStream = null;
    _locating = false;
    _searchRequest++;
    _internalNext = null;
    _internalPages.clear();
    if (!_mapIndexReady) _internalQuery = null;
    _mapDiscoveryCache.clear();

    if (!mounted) {
      return;
    }
    _routeOperation++;
    _externalRequest++;
    _routePanelReturn = null;
    _routeReturn = null;
    final dialog = _exitDialog;
    _exitDialog = null;
    if (dialog?.isActive == true) dialog!.navigator?.removeRoute(dialog);
    _historyRecorder.clearSession();
    _endNavigation();
    _lastFix = null;
    _hasLocation = false;
    PositionScope.read(context)?.clear();
    if (AppHttp.authenticated) {
      unawaited(_historyRecorder.refresh());
    }
    _preferencesRequest++;
    _profileRequest++;
    _filterRevision++;
    _internalRequest++;

    _preview.invalidate();
    _routePanelReturn = null;
    setState(() {
      _filterState = _filterState.deactivate();
      _preferencesMessage = !AppHttp.authenticated
          ? context.accessibilityText(
              'SessÃƒÂ£o encerrada. Entre novamente para usar suas preferÃƒÂªncias. Os filtros manuais continuam disponÃƒÂ­veis.',
              'Session ended. Sign in again to use preferences. Manual filters remain available.',
            )
          : null;
      _personalizationLoading = false;
      _nomeCompleto = '';
      _fotoPerfil = '';
      _visitConsent = false;
      if (!_mapIndexReady) _internalLocals = [];
    });
    _placesRevision.value++;
    _fetchEstablishments();
    _loadUserProfile();
  }

  @override
  void didUpdateWidget(covariant MainScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userName != widget.userName) {
      _preferencesRequest++;
      _profileRequest++;
      _filterState = _filterState.deactivate();
      if (!_mapIndexReady) _internalLocals = [];
      _nomeCompleto = '';
      _fotoPerfil = '';
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _sessionChanged();
          _loadUserProfile();
        }
      });
    }
  }

  // List of filtered establishments from backend
  List<MapPlace> _internalLocals = [];
  List<MapPlace> get _externalLocals => _externalDiscovery.places;
  String? _locationMessage;
  String? get _selectedPlaceId => _preview.selectedId;
  LatLng? _selectedPoint;
  String? _selectedPointName;
  String? get _externalError => _externalDiscovery.error == null
      ? null
      : context.externalFailure(_externalDiscovery.error!);
  bool get _isLoadingExternal => _externalDiscovery.loading;
  bool get _externalTruncated => _externalDiscovery.truncated;
  bool _discoveryDetails = false;
  bool _areaMoved = false;
  bool _mapReady = false;
  bool _locating = false;
  int _internalRequest = 0;
  Timer? _internalDebounce;
  int _searchRequest = 0;

  LatLng _externalCenter = const LatLng(-16.3267, -48.9528);
  int _externalRadius = 1500;

  List<Map<String, dynamic>> get _matchingLocals {
    final origin =
        PositionScope.read(context)?.point ??
        (_freshLocation ? _currentLocation : null);
    final external = <String, MapPlace>{
      for (final place in _externalLocals) place.id: place,
      for (final place in _catalog.places) place.id: place,
    };
    final models =
        (_regionalScope
                ? mergeMapPlaces([], _externalLocals)
                : _unifiedLoaded && !_localsLoadFailed
                ? _internalLocals
                : mergeMapPlaces(_internalLocals, external.values.toList()))
            .where(
              (place) =>
                  _filterState.matches(place) && place.matches(_searchText),
            )
            .toList();
    if (!_unifiedLoaded || _regionalScope) {
      models.sort((a, b) {
        final score = _filterState.score(b).compareTo(_filterState.score(a));
        if (score != 0) {
          return score;
        }
        final ordering = _filterState.filters.ordering;
        if (ordering == 'proximity' && origin != null) {
          return comparePlaceDistance(a, b, origin);
        }
        if (ordering == 'rating') {
          final rating = (b.rating ?? 0).compareTo(a.rating ?? 0);
          if (rating != 0) {
            return rating;
          }
        }
        final name = normalizePlaceText(
          a.name,
        ).compareTo(normalizePlaceText(b.name));
        return name != 0 ? name : a.id.compareTo(b.id);
      });
    }
    return models
        .map(
          (place) => {
            ...place.toMap(),
            'missing_resources': _filterState.filters.missing(place),
          },
        )
        .toList();
  }

  bool _discoveryNeedsRefresh = false;
  bool _unifiedLoaded = false,
      _discoveryRestartRequired = false,
      _regionalScope = false;
  Map<String, dynamic> _discoveryScope = const {};
  String? _internalNext;
  int _internalCount = 0;
  bool _internalFirstPending = true;
  DiscoveryQuery? _internalQuery;
  List<double>? _internalBounds;
  final _internalPages = <String>{};
  bool _localsLoadFailed = false;
  bool _isLoadingLocals = false;

  final MapController _mapController = MapController();
  final ValueNotifier<int> _placesRevision = ValueNotifier(0);
  StreamSubscription<Position>? _positionStream;

  void _showWelcomeBanner() {
    final colors = AppColors.of(context);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: colors.primary,
        content: Row(
          children: [
            Icon(
              Icons.check_circle_outline_rounded,
              color: colors.onPrimary,
              size: 28,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.l10n.loginSuccess,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                      color: colors.onPrimary,
                    ),
                  ),
                  Text(
                    context.l10n.welcome(_activeUserName),
                    style: TextStyle(fontSize: 12, color: colors.onPrimary),
                  ),
                ],
              ),
            ),
          ],
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        duration: const Duration(seconds: 4),
        margin: const EdgeInsets.all(16),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    OfflineStatus.instance.retries.addListener(_retryOffline);
    if (widget.publicPlace != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _presentSuggestedPlace(widget.publicPlace!.toMap());
      });
    }
    Card127PerformanceProbe.mark('main_screen_enter', once: true);
    WidgetsBinding.instance.addObserver(this);
    _externalDiscovery.addListener(_externalChanged);
    unawaited(_externalDiscovery.restore());
    _catalog.addListener(_externalChanged);
    _preview.addListener(_previewChanged);
    AppHttp.sessionRevision.addListener(_sessionChanged);
    MediaSessionCache.avatarChanged.addListener(_loadUserProfile);
    reviewChanges.addListener(_onReviewChanged);
    _navigation.addListener(_onNavigationChanged);
    unawaited(_historyRecorder.refresh());
    _loadUserProfile();
    if (widget.openSavedOnStart) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_navigateToSavedPlaces());
      });
    } else if (widget.openContributionsOnStart) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_openContributions());
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Visitante nÃƒÂ£o fez login: nÃƒÂ£o exibir "Login realizado com sucesso".
      if (mounted && !widget.isGuest) {
        _showWelcomeBanner();
      }
    });
  }

  CurrentPosition? _sharedPosition;
  String _sharedOrigin = '';
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _accessibilityControls ??= AccessibilityControlsHandle.of(context);
    final routeAnimation = ModalRoute.of(context)?.animation;
    if (_mapRouteAnimation != routeAnimation) {
      _mapRouteAnimation?.removeStatusListener(_onMapRouteAnimationStatus);
      _mapRouteAnimation = routeAnimation;
      _mapRouteAnimation?.addStatusListener(_onMapRouteAnimationStatus);
    }
    final position = PositionScope.maybeOf(context);
    if (!identical(position, _sharedPosition)) {
      _sharedPosition?.removeListener(_sharedPositionChanged);
      _sharedPosition = position;
      _sharedPosition?.addListener(_sharedPositionChanged);
      final point = position?.point;
      _sharedOrigin = '${point?.latitude}:${point?.longitude}';
    }
  }

  void _sharedPositionChanged() {
    final point = _sharedPosition?.point;
    final identity = '${point?.latitude}:${point?.longitude}';
    if (!mounted || identity == _sharedOrigin) {
      return;
    }
    _sharedOrigin = identity;
    unawaited(_fetchEstablishments());
  }

  @override
  void dispose() {
    OfflineStatus.instance.retries.removeListener(_retryOffline);
    _mapRouteAnimation?.removeStatusListener(_onMapRouteAnimationStatus);
    _accessibilityControls?.dispose();
    _externalDiscovery.removeListener(_externalChanged);
    _externalDiscovery.dispose();
    _catalog.removeListener(_externalChanged);
    _catalog.dispose();
    _internalDebounce?.cancel();
    _sharedPosition?.removeListener(_sharedPositionChanged);
    _routeOperation++;
    _routeReturn = null;
    _routeUiUpdates.dispose();
    WidgetsBinding.instance.removeObserver(this);
    AppHttp.sessionRevision.removeListener(_sessionChanged);
    MediaSessionCache.avatarChanged.removeListener(_loadUserProfile);
    reviewChanges.removeListener(_onReviewChanged);
    _preferencesRequest++;
    _profileRequest++;
    _viewportTimer?.cancel();
    _navigationTimer?.cancel();
    _navigation.removeListener(_onNavigationChanged);
    _historyRecorder.dispose();
    _navigation.dispose();
    _routeRequest++;
    _internalRequest++;

    _searchRequest++;
    _locationRequest++;
    _streamGeneration++;
    _positionStream?.cancel();
    _lastFix = null;
    _displayedRoute = null;
    _mapController.dispose();
    _preview.dispose();
    _mapResultsFocus.dispose();
    _statusUpdates.dispose();
    _placesRevision.dispose();
    super.dispose();
  }

  void _onReviewChanged() {
    // Refresh the selected record only. Geometry/camera/filter changes have no
    // network side effect and a contribution cannot reset discovery state.
    if (_preview.place != null) {
      _discoveryNeedsRefresh = true;
      _preview.changedReview();
    }
    if (_mapIndexReady) unawaited(_refreshPublicMapIndex());
  }

  int _lastResourceRevision = 0;
  void _previewChanged() {
    if (!mounted) {
      return;
    }
    final selected = _preview.place;
    if (selected?.id == _lastPreviewRecord?.id &&
        _preview.resourceRevision != _lastResourceRevision) {
      _discoveryNeedsRefresh = true;
    }
    _lastResourceRevision = _preview.resourceRevision;
    final changed = !identical(selected, _lastPreviewRecord);
    _lastPreviewRecord = selected;
    setState(() {
      if (selected == null || !_preview.visible) {
        _panelRect = null;
      }
      if (changed &&
          selected != null &&
          !_preview.loading &&
          !_preview.failed &&
          selected.internalId != null) {
        final record = selected.isExternal
            ? selected.linkedLocal
            : selected.toMap();
        if (record.isNotEmpty) {
          _internalLocals = [
            for (final existing in _internalLocals)
              if (existing.internalId == selected.internalId)
                MapPlace.internal(record)
              else
                existing,
          ];
        }
      }
    });
    if (changed) {
      _placesRevision.value++;
    }
  }

  void _closePlacePanel() {
    _preview.close();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      final target = _panelReturnFocus;
      if (target?.context != null && target!.canRequestFocus) {
        target.requestFocus();
      } else {
        _mapResultsFocus.requestFocus();
      }
    });
  }

  void _onMapRouteAnimationStatus(AnimationStatus status) {
    // A transiÃƒÂ§ÃƒÂ£o muda as coordenadas globais sem reconstruir o mapa.
    if (status == AnimationStatus.completed) _measureMapAreas();
  }

  void _measureMapAreas() {
    if (_measureScheduled) {
      return;
    }
    _measureScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureScheduled = false;
      if (!mounted) {
        return;
      }
      final surface = _mapSurfaceKey.currentContext?.findRenderObject();
      if (surface is! RenderBox || !surface.hasSize) {
        return;
      }
      final rects = <Rect>[];
      final protected = <Rect>[];
      for (final key in [
        _countAreaKey,
        _searchControlKey,
        _menuAreaKey,
        _recenterAreaKey,
      ]) {
        final box = key.currentContext?.findRenderObject();
        if (box is RenderBox && box.hasSize) {
          final rect =
              (box.localToGlobal(Offset.zero, ancestor: surface) & box.size)
                  .intersect(Offset.zero & surface.size);
          rects.add(rect);
          // O botÃƒÂ£o flutuante de acessibilidade nÃƒÂ£o pode cobrir estes controles.
          protected.add(rect);
        }
      }
      if (rects.length != _controlRects.length ||
          List.generate(
            rects.length,
            (i) => rects[i] != _controlRects[i],
          ).any((v) => v)) {
        setState(() => _controlRects = rects);
      }
      final origin = surface.localToGlobal(Offset.zero);
      _accessibilityControls?.update([
        for (final rect in protected) rect.shift(origin),
      ]);
    });
  }

  Widget _buildMapResultsBadge(BuildContext context, {required bool compact}) {
    final colors = AppColors.of(context);
    Widget content(Widget icon, String label, Color color, double fontSize) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          icon,
          if (!compact) ...[
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color,
                  fontSize: fontSize,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ],
      );
    }

    final count = context.l10n.placeCount(_visiblePlaceCount);
    final resultsLabel = context.mapText(
      'Lista dos resultados do mapa',
      'Map results list',
    );
    final retry = context.l10n.retry;
    final loading = context.l10n.loadingPlaces;
    return Semantics(
      key: _countAreaKey,
      liveRegion: true,
      child: Container(
        constraints: compact
            ? const BoxConstraints.tightFor(width: 48, height: 48)
            : const BoxConstraints(maxWidth: 170),
        padding: compact
            ? EdgeInsets.zero
            : const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: colors.border),
          boxShadow: [
            BoxShadow(
              color: colors.shadow,
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: _isLoadingLocals
            ? content(
                SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: colors.primary,
                    semanticsLabel: compact ? loading : null,
                  ),
                ),
                loading,
                colors.text,
                11,
              )
            : _localsLoadFailed
            ? Tooltip(
                message: retry,
                child: InkWell(
                  key: const ValueKey('map-retry-places'),
                  onTap: _fetchEstablishments,
                  child: content(
                    Icon(Icons.refresh_rounded, color: colors.danger, size: 18),
                    retry,
                    colors.danger,
                    12,
                  ),
                ),
              )
            : Semantics(
                button: true,
                label: resultsLabel,
                value: count,
                excludeSemantics: true,
                onTap: _openVisiblePlaceList,
                child: Tooltip(
                  message: resultsLabel,
                  excludeFromSemantics: true,
                  child: InkWell(
                    key: const ValueKey('map-results'),
                    focusNode: _mapResultsFocus,
                    onTap: _openVisiblePlaceList,
                    child: content(
                      Icon(
                        Icons.place_outlined,
                        color: colors.primaryDark,
                        size: 17,
                      ),
                      count,
                      colors.text,
                      11,
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  /// Aberta ao tocar no selo com a contagem de locais.
  Future<void> _openVisiblePlaceList() async {
    final members = _matchingLocals
        .map(
          (p) => p['source'] == 'openstreetmap'
              ? MapPlace.external(p)
              : MapPlace.internal(p),
        )
        .toList();
    final selected = await showModalBottomSheet<MapPlace>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: BoxConstraints(
        maxWidth: 680,
        maxHeight: MediaQuery.sizeOf(context).height * .85,
      ),
      builder: (_) =>
          MapResultsSheet(places: members, selectedId: _selectedPlaceId),
    );
    if (mounted && selected != null) {
      await _openLocalPreview(selected.toMap(), origin: 'results');
    }
  }

  Future<void> _loadPublicMapIndex() async {
    final generation = ++_mapIndexGeneration;
    MapIndexSnapshot? cached;
    try {
      final clock = Stopwatch()..start();
      cached = await _mapIndexRepository.readCached();
      Card127PerformanceProbe.duration(
        'map_index_local_read',
        clock,
        fields: {
          'cache_hit': cached != null,
          'place_count': cached?.places.length ?? 0,
        },
      );
    } on Object catch (error) {
      Card127PerformanceProbe.mark(
        'map_index_local_read_failed',
        fields: {'error_type': error.runtimeType.toString()},
      );
    }
    if (!mounted || generation != _mapIndexGeneration) return;
    if (cached != null) _applyPublicMapIndex(cached);
    setState(() => _isLoadingLocals = true);
    try {
      final refreshed = await _mapIndexRepository.refresh(cached: cached);
      if (!mounted || generation != _mapIndexGeneration) return;
      _applyPublicMapIndex(refreshed);
      OfflineStatus.instance.success();
      if (!_mapIndexReady) _loadLegacyVisibleArea();
    } on Object catch (error) {
      if (!mounted || generation != _mapIndexGeneration) return;
      OfflineStatus.instance.failure(error, hasSaved: cached != null);
      if (cached == null) {
        _loadLegacyVisibleArea();
      } else {
        setState(() {
          _localsLoadFailed = true;
          _isLoadingLocals = false;
        });
      }
      Card127PerformanceProbe.mark(
        'map_index_refresh_failed',
        fields: {
          'error_type': error.runtimeType.toString(),
          'using_cached_index': cached != null,
        },
      );
    }
  }

  void _applyPublicMapIndex(MapIndexSnapshot snapshot) {
    setState(() {
      _mapIndexReady = snapshot.complete;
      _internalLocals = snapshot.places;
      _internalCount = snapshot.places.length;
      _internalNext = null;
      _internalPages.clear();
      _internalQuery = DiscoveryQuery(unified: true, mapProjection: true);
      _internalBounds = null;
      _discoveryScope = {
        ...snapshot.coverage,
        'index_complete': snapshot.complete,
        'catalog_version': snapshot.version,
      };
      _unifiedLoaded = true;
      _localsLoadFailed = false;
      _isLoadingLocals = false;
    });
    _placesRevision.value++;
    Card127PerformanceProbe.mark(
      'map_index_ready',
      fields: {
        'place_count': snapshot.places.length,
        'catalog_version': snapshot.version,
        'complete': snapshot.complete,
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Card127PerformanceProbe.mark(
        'map_first_markers_visible',
        once: true,
        fields: {'place_count': snapshot.places.length},
      );
    });
  }

  void _loadLegacyVisibleArea() {
    if (!mounted || !_mapReady || _mapIndexReady) return;
    final area = _mapController.camera.visibleBounds;
    _internalBounds = [area.south, area.west, area.north, area.east];
    unawaited(_fetchEstablishments());
    unawaited(_fetchExternalPlaces(_mapController.camera.center));
  }

  Future<void> _refreshPublicMapIndex() => _loadPublicMapIndex();

  void _retryOffline() {
    if (!mounted || _isLoadingLocals) return;
    unawaited(_loadPublicMapIndex());
    if (_mapReady && _externalDiscovery.canRetry) {
      unawaited(
        _fetchExternalPlaces(_mapController.camera.center, force: true),
      );
    }
  }

  Future<void> _fetchEstablishments({bool more = false}) async {
    _internalDebounce?.cancel();
    more = more && !_internalFirstPending;
    if (more && (_isLoadingLocals || _internalNext == null)) {
      return;
    }
    final origin =
        PositionScope.read(context)?.point ??
        (_freshLocation ? _currentLocation : null);
    final query = more
        ? _internalQuery!
        : DiscoveryQuery(
            filters: _filterState.filters,
            search: _searchText,
            ordering: _filterState.filters.ordering,
            state: _filterState,
            unified: true,
            mapProjection: true,
            origin: origin,
            bounds: _internalBounds,
          );
    if (_mapIndexReady && !more) {
      setState(() {
        _internalQuery = query;
        _internalCount = _internalLocals.length;
        _internalNext = null;
        _localsLoadFailed = false;
        _isLoadingLocals = false;
      });
      _placesRevision.value++;
      return;
    }
    final changed = _internalQuery?.identity != query.identity;
    final sameCriteria = _sameMapCriteria(_internalQuery, query);
    final keepKnownPlaces = changed && sameCriteria && !query.personal;

    final request = ++_internalRequest;
    final session = AppHttp.sessionRevision.value;
    final cached = !more && !query.personal
        ? _mapDiscoveryCache.get(query.identity, session: session)
        : null;
    final link = more ? _internalNext : null;
    if (!more) {
      _internalFirstPending = true;
      _discoveryRestartRequired = false;
      _discoveryNeedsRefresh = false;
      _internalQuery = query;
      if (changed) _internalPages.clear();
    }
    if (mounted) {
      setState(() {
        _isLoadingLocals = true;
        _localsLoadFailed = false;
        if (changed) {
          _internalNext = null;
          _internalCount = 0;
          _internalPages.clear();
          if (cached != null) {
            _internalLocals = cached.places;
          } else if (!keepKnownPlaces) {
            _internalLocals = [];
          }
          if (cached != null) {
            _internalCount = cached.count;
            _discoveryScope = cached.scope;
            _unifiedLoaded = cached.scope.isNotEmpty;
          }
        }
      });
    }
    try {
      final page = await _placesService.fetchDiscoveryPage(
        query: query,
        next: link,
      );
      if (!mounted ||
          request != _internalRequest ||
          session != AppHttp.sessionRevision.value) {
        return;
      }
      final uri = Uri.parse('${Config.baseUrl}/api/locais/');
      final identity = query.personal
          ? (link ?? 'first')
          : pageIdentity(
              link == null
                  ? uri.replace(queryParameters: query.parameters)
                  : uri.resolve(link),
            );
      if (!_internalPages.add(identity)) {
        throw const FormatException('Cyclic map page');
      }
      setState(() {
        _internalLocals = {
          for (final p in [
            ...(more || keepKnownPlaces ? _internalLocals : <MapPlace>[]),
            ...page.places,
          ])
            p.id: p,
        }.values.toList();
        _unifiedLoaded = page.scope.isNotEmpty;
        _discoveryScope = page.scope;
        _internalNext = page.next;
        _internalCount = page.count;
        _internalFirstPending = false;
      });
      if (page.next == null &&
          page.scope['limited'] != true &&
          page.catalogVersion != null &&
          !query.personal) {
        _mapDiscoveryCache.put(
          query.identity,
          MapDiscoverySnapshot(
            places: List.unmodifiable(_internalLocals),
            count: _internalCount,
            version: page.catalogVersion!,
            scope: Map.unmodifiable(_discoveryScope),
            session: session,
            storedAt: DateTime.now(),
          ),
        );
      }
    } catch (failure) {
      if (!mounted ||
          request != _internalRequest ||
          session != AppHttp.sessionRevision.value) {
        return;
      }
      setState(() {
        _localsLoadFailed = true;
        _discoveryRestartRequired =
            failure is PlacesException && failure.status == 409;
        // Keep a previously useful map snapshot on network/server failure.
        // A successful empty page, handled above, is the only authoritative empty result.
      });
    } finally {
      if (mounted && request == _internalRequest) {
        setState(() => _isLoadingLocals = false);
        _placesRevision.value++;
        if (!more &&
            !_localsLoadFailed &&
            _internalNext != null &&
            _internalNext != link) {
          unawaited(_loadRemainingEstablishments(request));
        }
      }
    }
  }

  bool _sameMapCriteria(DiscoveryQuery? previous, DiscoveryQuery next) {
    if (previous == null || previous.unified != next.unified) return false;
    final previousParameters = {...previous.parameters}..remove('bbox');
    final nextParameters = {...next.parameters}..remove('bbox');
    return previousParameters.length == nextParameters.length &&
        previousParameters.entries.every(
          (entry) => nextParameters[entry.key] == entry.value,
        ) &&
        jsonEncode(previous.privateBody) == jsonEncode(next.privateBody);
  }

  bool _boundsCover(
    List<double> known,
    List<double> requested, {
    required double padding,
  }) {
    if (known.length != 4 || requested.length != 4) return false;
    final height = known[2] - known[0];
    var west = known[1], east = known[3];
    if (east < west) east += 360;
    var requestedWest = requested[1], requestedEast = requested[3];
    if (requestedEast < requestedWest) requestedEast += 360;
    if (requestedWest < west - 180) {
      requestedWest += 360;
      requestedEast += 360;
    }
    final width = east - west;
    return requested[0] >= known[0] - height * padding &&
        requested[2] <= known[2] + height * padding &&
        requestedWest >= west - width * padding &&
        requestedEast <= east + width * padding;
  }

  Future<void> _loadRemainingEstablishments(int initialRequest) async {
    var expectedRequest = initialRequest;
    while (mounted &&
        expectedRequest == _internalRequest &&
        _internalNext != null &&
        !_localsLoadFailed) {
      final previous = _internalNext;
      final previousCount = _internalLocals.length;
      await _fetchEstablishments(more: true);
      if (_internalRequest != expectedRequest + 1 ||
          _internalNext == previous ||
          _internalLocals.length == previousCount) {
        break;
      }
      expectedRequest = _internalRequest;
    }
  }

  Future<void> _fetchExternalPlaces(LatLng center, {bool force = false}) async {
    setState(() {
      _externalCenter = center;
      _areaMoved = false;
    });
    final requested = ExternalAreaQuery(center, _externalRadius);
    await _externalDiscovery.load(requested, force: force);
  }

  void _scheduleInternalSearch(String value) {
    if (value == _searchText) {
      return;
    }
    if (value.trim() == _searchText.trim()) {
      setState(() => _searchText = value);
      _placesRevision.value++;
      return;
    }
    if (_mapIndexReady) {
      setState(() => _searchText = value);
      _placesRevision.value++;
      return;
    }
    _internalDebounce?.cancel();
    _internalRequest++;
    setState(() {
      _searchText = value;
      _internalLocals = [];
      _internalNext = null;
      _internalCount = 0;
      _localsLoadFailed = false;
      _isLoadingLocals = true;
    });
    _placesRevision.value++;
    final session = AppHttp.sessionRevision.value;
    _internalDebounce = Timer(const Duration(milliseconds: 300), () {
      if (mounted && session == AppHttp.sessionRevision.value) {
        unawaited(_fetchEstablishments());
      }
    });
  }

  void _removeSearchArea() {
    setState(() => _internalBounds = null);
    unawaited(_fetchEstablishments());
    _placesRevision.value++;
  }

  Future<void> _searchVisibleArea({bool announce = true}) async {
    final camera = _mapController.camera;
    final corner = camera.visibleBounds.northEast;
    final radius = mapDistanceMeters(
      camera.center.latitude,
      camera.center.longitude,
      corner.latitude,
      corner.longitude,
    );
    _externalRadius = radius.ceil().clamp(100, 3000).toInt();
    final bounds = camera.visibleBounds;
    final requestedBounds = [
      bounds.south,
      bounds.west,
      bounds.north,
      bounds.east,
    ];
    if (_mapIndexReady) {
      setState(() {
        _externalCenter = camera.center;
        _areaMoved = false;
      });
      await _fetchExternalPlaces(camera.center);
      return;
    }
    final previousBounds = _internalBounds;
    final origin =
        PositionScope.read(context)?.point ??
        (_freshLocation ? _currentLocation : null);
    final requestedQuery = DiscoveryQuery(
      filters: _filterState.filters,
      search: _searchText,
      ordering: _filterState.filters.ordering,
      state: _filterState,
      unified: true,
      mapProjection: true,
      origin: origin,
      bounds: requestedBounds,
    );
    const precision = 2;
    bool sameRegion(List<double>? a, List<double> b) =>
        a != null &&
        a.length == b.length &&
        List.generate(a.length, (i) => i).every(
          (i) =>
              a[i].toStringAsFixed(precision) ==
              b[i].toStringAsFixed(precision),
        );
    final sameCriteria = _sameMapCriteria(_internalQuery, requestedQuery);
    final alreadyCovered =
        previousBounds != null &&
        sameCriteria &&
        !requestedQuery.personal &&
        _boundsCover(previousBounds, requestedBounds, padding: .25);
    if (alreadyCovered ||
        (sameRegion(previousBounds, requestedBounds) && sameCriteria)) {
      setState(() => _areaMoved = false);
      if (radius <= 3000) await _fetchExternalPlaces(camera.center);
      return;
    }
    _internalBounds = requestedBounds;
    setState(() => _areaMoved = false);
    await Future.wait([
      _fetchEstablishments(),
      if (radius <= 3000) _fetchExternalPlaces(camera.center),
    ]);
    if (announce && radius > 3000 && mounted) {
      _showErrorSnackBar(
        'CatÃƒÂ¡logo consultado nesta ÃƒÂ¡rea. Aproxime atÃƒÂ© 3 km para a busca externa complementar.',
      );
    }
  }

  Future<void> _initLocationTracking({bool requestPermission = true}) async {
    if (!mounted || !widget.trackLocation || !_foreground || _locating) {
      return;
    }
    final request = ++_locationRequest;
    setState(() {
      _locating = true;
      if (requestPermission) {
        _permissionRequested = true;
        _locationIssue = LocationIssue.obtaining;
        _locationMessage = context.locationIssue(_locationIssue);
      }
    });
    _routeUiUpdates.value++;
    try {
      final position = await _locationService.currentPosition(
        requestPermission: requestPermission,
      );
      if (!mounted || !_foreground || request != _locationRequest) {
        return;
      }
      _updateLocation(position);
      if (_positionStream == null) {
        _watchPositions();
      }
    } catch (error) {
      if (!mounted || !_foreground || request != _locationRequest) {
        return;
      }
      var issue = error is LocationFailure
          ? error.issue
          : LocationIssue.unavailable;
      if (issue == LocationIssue.notRequested && _permissionRequested) {
        issue = LocationIssue.denied;
      }
      _locationFailed(issue);
    } finally {
      if (mounted && request == _locationRequest) {
        setState(() {
          _locating = false;
          if (_locationIssue == LocationIssue.obtaining) {
            _locationIssue = LocationIssue.stale;
            _locationMessage = context.locationIssue(_locationIssue);
          }
        });
        _routeUiUpdates.value++;
      }
    }
  }

  void _watchPositions() {
    final generation = ++_streamGeneration;
    _positionStream = _locationService.positions().listen(
      (position) {
        if (mounted && _foreground && generation == _streamGeneration) {
          _updateLocation(position);
        }
      },
      onError: (_) {
        if (mounted && _foreground && generation == _streamGeneration) {
          _locationFailed(LocationIssue.unavailable);
        }
      },
      onDone: () {
        if (generation == _streamGeneration) {
          _positionStream = null;
        }
      },
    );
  }

  void _locationFailed(LocationIssue issue) {
    PositionScope.read(context)?.clear();
    _lastFix = null;
    _navigation.interrupt('location_${issue.name}');
    setState(() {
      _hasLocation = false;
      PositionScope.read(context)?.clear();
      _locationIssue = issue;
      _locationMessage = context.locationIssue(issue);
    });
    unawaited(_fetchEstablishments());
  }

  void _updateLocation(Position position) {
    if (!mounted || !_foreground) {
      return;
    }
    final valid = routePlace({
      'latitude': position.latitude,
      'longitude': position.longitude,
    });
    if (valid == null) {
      _locationFailed(LocationIssue.invalid);
      return;
    }
    if (_lastFix != null && position.timestamp.isBefore(_lastFix!.timestamp)) {
      return;
    }
    final point = LatLng(position.latitude, position.longitude);
    final fix = NavigationFix(point, position.accuracy, position.timestamp);
    final issue = fix.problem(_navigation.now());
    final firstFix = !_hasLocation;
    setState(() {
      _lastFix = fix;
      _currentLocation = point;
      _hasLocation = issue == null || issue == 'gps_imprecise';
      _currentAddress =
          '${position.latitude.toStringAsFixed(5)}, ${position.longitude.toStringAsFixed(5)}';
      _locationIssue = switch (issue) {
        'gps_stale' => LocationIssue.stale,
        'gps_imprecise' => LocationIssue.imprecise,
        'gps_invalid' => LocationIssue.invalid,
        _ => LocationIssue.notRequested,
      };
      _locationMessage = issue == null
          ? null
          : context.locationIssue(_locationIssue);
    });
    if (firstFix && issue == null && !_isRouting && _mapReady) {
      _mapController.move(point, 14.5);
    }
    PositionScope.read(context)?.accept(fix);
    if (issue == null && PositionScope.read(context) == null) {
      unawaited(_fetchEstablishments());
    }
    _navigation.update(fix);
  }

  Future<void> _searchAndRoute(String destinationText) async {
    final request = ++_searchRequest;
    final result = await Navigator.push<GeoCandidate>(
      context,
      MaterialPageRoute(
        builder: (_) => GeographicSearchScreen(
          initial: destinationText,
          submitInitial: true,
        ),
      ),
    );
    if (!mounted || request != _searchRequest || result == null) {
      return;
    }
    if (result.kind == GeoKind.region) {
      if (_mapReady) {
        final bounds = result.bounds;
        if (bounds != null) {
          _mapController.fitCamera(
            CameraFit.bounds(
              bounds: LatLngBounds(
                LatLng(bounds[0], bounds[1]),
                LatLng(bounds[2], bounds[3]),
              ),
              padding: const EdgeInsets.all(32),
            ),
          );
        } else {
          _mapController.move(result.point, 12);
        }
      }
      setState(() => _areaMoved = true);
    } else if (result.kind == GeoKind.place && result.place != null) {
      await _openLocalPreview(result.place!.toMap());
    } else {
      await _openPoint(result.point, name: result.name);
    }
  }

  Future<void> _choosePoint({LatLng? initial}) async {
    final account = AppHttp.sessionRevision.value;
    final point = await Navigator.push<LatLng>(
      context,
      MaterialPageRoute(
        builder: (_) => MapPointPicker(
          initial: initial ?? (_mapReady ? _mapController.camera.center : null),
          tileProvider: widget.tileProvider,
          locationService: _locationService,
        ),
      ),
    );
    if (mounted && account == AppHttp.sessionRevision.value && point != null) {
      await _openPoint(point);
    }
  }

  Future<void> _manualRegister({LatLng? point}) async {
    final account = AppHttp.sessionRevision.value;
    final place = await Navigator.push<Map<String, dynamic>>(
      context,
      MaterialPageRoute(builder: (_) => ManualRegistrationScreen(point: point)),
    );
    if (!mounted || account != AppHttp.sessionRevision.value || place == null) {
      return;
    }
    await _fetchEstablishments();
    if (mounted && account == AppHttp.sessionRevision.value) {
      await _openLocalPreview(place);
    }
  }

  Future<void> _openPoint(LatLng point, {String? name}) async {
    final account = AppHttp.sessionRevision.value;
    setState(() {
      _selectedPoint = point;
      _selectedPointName = name;
    });
    if (_mapReady) {
      _mapController.move(point, 16);
    }
    final selection = {
      'nome': name ?? context.mapText('Ponto selecionado', 'Selected point'),
      'source': 'manual',
      'latitude': point.latitude,
      'longitude': point.longitude,
    };
    final action = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      constraints: BoxConstraints(
        maxWidth: 680,
        maxHeight: MediaQuery.sizeOf(context).height * .85,
      ),
      builder: (sheet) => SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              selection['nome'] as String,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            Text(
              '${point.latitude.toStringAsFixed(6)}, ${point.longitude.toStringAsFixed(6)}',
            ),
            Text(
              context.mapText(
                'Ponto temporÃƒÂ¡rio. Planejar uma rota nÃƒÂ£o cadastra nem avalia um local.',
                'Temporary point. Planning a route does not register or review a place.',
              ),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.pop(sheet, 'route'),
              icon: const Icon(Icons.directions),
              label: Text(context.l10n.route),
            ),
            OutlinedButton(
              onPressed: () => Navigator.pop(sheet, 'register'),
              child: Text(context.mapText('Cadastrar local', 'Register place')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(sheet, 'replace'),
              child: Text(context.mapText('Substituir ponto', 'Replace point')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(sheet, 'clear'),
              child: Text(context.mapText('Descartar ponto', 'Discard point')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(sheet),
              child: Text(context.mapText('Fechar', 'Close')),
            ),
          ],
        ),
      ),
    );
    if (!mounted || account != AppHttp.sessionRevision.value) {
      return;
    }
    if (action == 'clear') {
      setState(() => _selectedPoint = null);
    } else if (action == 'route') {
      await _startRoute(selection);
    } else if (action == 'register') {
      await _manualRegister(point: point);
    } else if (action == 'replace') {
      await _choosePoint(initial: point);
    }
  }

  Future<void> _recoverPoint(Map<String, dynamic> local) async {
    final account = AppHttp.sessionRevision.value;
    final panel = _routePanelReturn;
    final point = await Navigator.push<LatLng>(
      context,
      MaterialPageRoute(
        builder: (_) => MapPointPicker(
          tileProvider: widget.tileProvider,
          locationService: _locationService,
        ),
      ),
    );
    if (mounted && account == AppHttp.sessionRevision.value && point != null) {
      await _startRoute(
        PlaceRouteRequest(
          {
            'nome': local['nome'],
            'source': 'manual',
            'latitude': point.latitude,
            'longitude': point.longitude,
          },
          returnContext: RouteReturnContext(
            account: account,
            panel: panel,
            path: const [RouteEntrySource.manual],
          ),
        ),
      );
    }
  }

  double _routePanelMaxHeight(BuildContext context) {
    final media = MediaQuery.of(context);
    final available =
        (media.size.height -
                media.viewInsets.bottom -
                media.padding.vertical -
                88)
            .clamp(0.0, 10000.0)
            .toDouble();
    return (available * .45).clamp(0.0, 480.0).toDouble();
  }

  void _fitRouteBounds() {
    if (_routePresentation != null) return;
    _routeCameraMoved = true;
    if (!_mapReady || _navigation.route == null || !_routeFitPending) {
      return;
    }
    final size = _mapController.camera.nonRotatedSize;
    if (size.x < 96 || size.y < 64) {
      return;
    }
    _routeFitPending = false;
    _mapController.fitCamera(
      CameraFit.coordinates(
        coordinates: [
          if (_navigation.origin != null) _navigation.origin!,
          ..._navigation.route!.points,
          if (_navigation.destination != null) _navigation.destination!,
        ],
        padding: EdgeInsets.fromLTRB(
          (size.x * .2).clamp(24.0, 96.0).toDouble(),
          (size.y * .3).clamp(8.0, 80.0).toDouble(),
          (size.x * .2).clamp(24.0, 96.0).toDouble(),
          (size.y * .25).clamp(8.0, 64.0).toDouble(),
        ),
        maxZoom: 18,
      ),
    );
  }

  void _showErrorSnackBar(String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  void _openSearchBottomSheet(BuildContext context) {
    _routeRequest++;
    _navigation.interrupt('screen_changed');
    final colors = AppColors.of(context);
    String sheetView = 'route'; // 'route' ou 'filters'
    final previousFocus = FocusManager.instance.primaryFocus;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: BoxConstraints(
        maxWidth: 680,
        maxHeight: MediaQuery.sizeOf(context).height * .94,
      ),
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(24),
          topRight: Radius.circular(24),
        ),
      ),
      builder: (context) {
        return MapSearchSheet(
          initialText: _searchText,
          onTextChanged: _scheduleInternalSearch,
          onQueryChanged: (value) {
            if (!mounted) {
              return;
            }
            _placesRevision.value++;
          },
          builder: (context, destinationController) => ValueListenableBuilder<int>(
            valueListenable: _placesRevision,
            builder: (context, revision, child) => StatefulBuilder(
              builder: (context, sheetSetState) {
                void closeSearchSheet() {
                  FocusManager.instance.primaryFocus?.unfocus();
                  Navigator.of(context).pop();
                }

                if (sheetView == 'route') {
                  // 1. TELA DE ROTA
                  return SingleChildScrollView(
                    child: Padding(
                      padding: EdgeInsets.only(
                        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
                        top: 16,
                        left: 20,
                        right: 20,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Center(
                            child: Container(
                              width: 50,
                              height: 4,
                              decoration: BoxDecoration(
                                color: colors.border,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                          Row(
                            children: [
                              Expanded(
                                child: Semantics(
                                  header: true,
                                  child: Text(
                                    context.mapText(
                                      'Pesquisar locais',
                                      'Search places',
                                    ),
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleLarge,
                                  ),
                                ),
                              ),
                              IconButton(
                                key: const ValueKey('map-search-close'),
                                tooltip: context.mapText(
                                  'Fechar pesquisa e voltar ao mapa',
                                  'Close search and return to map',
                                ),
                                onPressed: closeSearchSheet,
                                icon: const Icon(Icons.close),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          // Origem: sÃƒÂ³ informa de onde a rota parte.
                          Row(
                            key: const ValueKey('search-origin'),
                            children: [
                              Icon(
                                _hasLocation
                                    ? Icons.my_location
                                    : Icons.location_disabled,
                                size: 20,
                                color: _hasLocation
                                    ? colors.primary
                                    : colors.warning,
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                child: Text(
                                  _hasLocation
                                      ? _currentAddress
                                      : context.mapText(
                                          'Localização indisponível',
                                          'Location unavailable',
                                        ),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: AppTypography.caption,
                                    color: colors.muted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.md),
                          // Destino: busca com limpar e filtros dentro do campo.
                          TextField(
                            key: const ValueKey('map-place-search'),
                            controller: destinationController,
                            textInputAction: TextInputAction.search,
                            decoration: InputDecoration(
                              hintText: context.l10n.destinationHint,
                              prefixIcon: IconButton(
                                tooltip: context.mapText('Pesquisar', 'Search'),
                                onPressed: () => _fetchEstablishments(),
                                icon: Icon(Icons.search, color: colors.primary),
                              ),
                              suffixIcon: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  ValueListenableBuilder<TextEditingValue>(
                                    valueListenable: destinationController,
                                    builder: (_, value, child) =>
                                        value.text.isEmpty
                                        ? const SizedBox.shrink()
                                        : IconButton(
                                            key: const ValueKey(
                                              'clear-discovery-search',
                                            ),
                                            tooltip: context.accessibilityText(
                                              'Limpar busca',
                                              'Clear search',
                                            ),
                                            onPressed:
                                                destinationController.clear,
                                            icon: const Icon(Icons.close),
                                          ),
                                  ),
                                  IconButton(
                                    key: const ValueKey(
                                      'open-discovery-filters',
                                    ),
                                    onPressed: () {
                                      _beginFilters();
                                      sheetSetState(
                                        () => sheetView = 'filters',
                                      );
                                    },
                                    icon: Badge(
                                      isLabelVisible:
                                          _filterState.filters.active ||
                                          _filterState.personalized,
                                      child: const Icon(Icons.tune, size: 20),
                                    ),
                                    tooltip: context.l10n.filters,
                                  ),
                                ],
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.lg,
                                vertical: AppSpacing.lg,
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(28),
                                borderSide: BorderSide(
                                  color: colors.primary,
                                  width: 1.5,
                                ),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(28),
                                borderSide: BorderSide(
                                  color: colors.primary,
                                  width: 2.0,
                                ),
                              ),
                              filled: true,
                              fillColor: colors.fieldBackground,
                            ),
                            onSubmitted: (value) {
                              Navigator.pop(context);
                              _searchAndRoute(value);
                            },
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          _activeFilters(),
                          if (_internalBounds != null)
                            LayoutBuilder(
                              builder: (context, bounds) {
                                final label = Row(
                                  children: [
                                    Icon(
                                      Icons.crop_free,
                                      size: 18,
                                      color: colors.muted,
                                    ),
                                    const SizedBox(width: AppSpacing.sm),
                                    Expanded(
                                      child: Text(
                                        context.mapText(
                                          'Mostrando a área visível do mapa',
                                          'Showing the visible map area',
                                        ),
                                        style: TextStyle(
                                          fontSize: AppTypography.caption,
                                          color: colors.muted,
                                        ),
                                      ),
                                    ),
                                  ],
                                );
                                final wholeCity = TextButton(
                                  key: const ValueKey('remove-search-area'),
                                  onPressed: _removeSearchArea,
                                  child: Text(
                                    context.mapText(
                                      'Buscar em toda a cidade',
                                      'Search the whole city',
                                    ),
                                  ),
                                );
                                final scale =
                                    MediaQuery.textScalerOf(context).scale(16) /
                                    16;
                                if (bounds.maxWidth < 380 * scale) {
                                  return Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [label, wholeCity],
                                  );
                                }
                                return Row(
                                  children: [
                                    Expanded(child: label),
                                    wholeCity,
                                  ],
                                );
                              },
                            ),
                          const SizedBox(height: AppSpacing.sm),
                          if (_isLoadingLocals)
                            const Center(
                              child: Padding(
                                padding: EdgeInsets.symmetric(vertical: 8.0),
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            ),
                          if (!_isLoadingLocals ||
                              _matchingLocals.isNotEmpty) ...[
                            (() {
                              final text = destinationController.text
                                  .trim()
                                  .toLowerCase();
                              final list = _matchingLocals.where((local) {
                                final place = local['source'] == 'openstreetmap'
                                    ? MapPlace.external(local)
                                    : MapPlace.internal(local);
                                return place.matches(text);
                              }).toList();

                              if (list.isEmpty) {
                                return Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: AppSpacing.md,
                                  ),
                                  child: Text(
                                    _localsLoadFailed
                                        ? context.mapText(
                                            'Não foi possível carregar os locais. Tente novamente.',
                                            'Could not load places. Try again.',
                                          )
                                        : context.l10n.noResults,
                                    style: TextStyle(
                                      color: colors.muted,
                                      fontWeight: FontWeight.w600,
                                    ),
                                    textAlign: TextAlign.center,
                                  ),
                                );
                              }

                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(
                                    context.mapText(
                                      'Locais encontrados (${list.length})',
                                      'Places found (${list.length})',
                                    ),
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: colors.text,
                                    ),
                                  ),
                                  const SizedBox(height: AppSpacing.xs),
                                  Container(
                                    constraints: BoxConstraints(
                                      maxHeight:
                                          MediaQuery.sizeOf(context).height *
                                          .4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: colors.surfaceElevated,
                                      borderRadius: BorderRadius.circular(
                                        AppGeometry.panelRadius,
                                      ),
                                      border: Border.all(color: colors.border),
                                    ),
                                    child: ListView.separated(
                                      shrinkWrap: true,
                                      itemCount: list.length,
                                      separatorBuilder: (_, index) =>
                                          const SizedBox(height: 10),
                                      itemBuilder: (context, index) {
                                        final local = list[index];
                                        final external =
                                            local['source'] == 'openstreetmap';
                                        final place = external
                                            ? MapPlace.external(local)
                                            : MapPlace.internal(local);
                                        final missing =
                                            (local['missing_resources']
                                                    as List?)
                                                ?.cast<String>() ??
                                            const <String>[];
                                        final address =
                                            (local['endereco'] ?? '')
                                                .toString()
                                                .trim();
                                        final distance = _hasLocation
                                            ? _distanceLabelForLocal(local)
                                            : null;
                                        final inlineDistance =
                                            MediaQuery.sizeOf(context).width <
                                                480 ||
                                            MediaQuery.textScalerOf(
                                                  context,
                                                ).scale(AppTypography.caption) >
                                                AppTypography.caption * 1.3;
                                        return Material(
                                          color: colors.surfaceElevated,
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              16,
                                            ),
                                            side: BorderSide(
                                              color: colors.border,
                                            ),
                                          ),
                                          clipBehavior: Clip.antiAlias,
                                          child: ListTile(
                                            minVerticalPadding: 16,
                                            leading: CircleAvatar(
                                              backgroundColor:
                                                  colors.primarySoft,
                                              foregroundColor: colors.primary,
                                              child: Icon(
                                                external
                                                    ? Icons.public
                                                    : Icons.location_on,
                                              ),
                                            ),
                                            title: Text(
                                              local['nome'],
                                              style: TextStyle(
                                                fontWeight: FontWeight.w700,
                                                color: colors.text,
                                              ),
                                            ),
                                            subtitle: Text(
                                              [
                                                    context.placeCategory(
                                                      place,
                                                    ),
                                                    if (address.isNotEmpty)
                                                      address,
                                                  ].join(' · ') +
                                                  (external
                                                      ? '\n${context.mapText('Fonte: OpenStreetMap', 'Source: OpenStreetMap')}'
                                                      : '') +
                                                  (missing.isNotEmpty
                                                      ? '\n${context.accessibilityText('Informações incompletas: ', 'Incomplete information: ')}'
                                                            '${missing.map(context.featureLabel).join(', ')}'
                                                      : '') +
                                                  (inlineDistance &&
                                                          distance != null
                                                      ? '\n$distance'
                                                      : ''),
                                              style: TextStyle(
                                                fontSize: AppTypography.caption,
                                                color: colors.muted,
                                              ),
                                            ),
                                            // Sem localizaÃƒÂ§ÃƒÂ£o nÃƒÂ£o hÃƒÂ¡ distÃƒÂ¢ncia
                                            // a mostrar; evita "DistÃƒÂ¢ncia..." cortado.
                                            trailing:
                                                !inlineDistance &&
                                                    distance != null
                                                ? Text(
                                                    distance,
                                                    style: TextStyle(
                                                      fontSize:
                                                          AppTypography.caption,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: colors.text,
                                                    ),
                                                  )
                                                : null,
                                            onTap: () {
                                              Navigator.pop(context);
                                              _openLocalPreview(
                                                local,
                                                origin: 'search',
                                              );
                                            },
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                ],
                              );
                            }()),
                          ],
                          if (_internalNext != null)
                            TextButton(
                              onPressed: _isLoadingLocals
                                  ? null
                                  : () => _fetchEstablishments(more: true),
                              child: Text(
                                context.mapText(
                                  'Ver mais locais',
                                  'Show more places',
                                ),
                              ),
                            ),
                          if (_localsLoadFailed)
                            OutlinedButton(
                              onPressed: () => _fetchEstablishments(
                                more:
                                    _internalLocals.isNotEmpty &&
                                    !_discoveryRestartRequired,
                              ),
                              child: Text(context.l10n.retry),
                            ),
                          const SizedBox(height: AppSpacing.md),
                          // Alternativas quando o local nÃƒÂ£o aparece na lista.
                          Text(
                            context.mapText(
                              'Não encontrou o local?',
                              'Can\'t find the place?',
                            ),
                            style: TextStyle(
                              fontSize: AppTypography.caption,
                              fontWeight: FontWeight.w600,
                              color: colors.muted,
                            ),
                          ),
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              Icons.add_location_alt,
                              color: colors.primary,
                            ),
                            title: Text(
                              context.mapText(
                                'Escolher ponto no mapa',
                                'Choose point on map',
                              ),
                            ),
                            onTap: () {
                              Navigator.pop(context);
                              _choosePoint();
                            },
                          ),
                          // Contagens, fontes e estado da fonte externa ficam
                          // recolhidos; nÃƒÂ£o sÃƒÂ£o o que a pessoa procura.
                          ExpansionTile(
                            key: const ValueKey('discovery-details'),
                            tilePadding: EdgeInsets.zero,
                            title: Text(
                              context.mapText(
                                'Detalhes da busca',
                                'Search details',
                              ),
                              style: TextStyle(
                                fontSize: AppTypography.caption,
                                color: colors.muted,
                              ),
                            ),
                            children: [
                              ValueListenableBuilder<int>(
                                valueListenable: _statusUpdates,
                                builder: (_, value, child) => Align(
                                  alignment: Alignment.centerLeft,
                                  child: _discoveryContents(),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          Divider(
                            height: 1,
                            thickness: 1,
                            color: colors.border,
                          ),
                          const SizedBox(height: 16),
                        ],
                      ),
                    ),
                  );
                } else {
                  return Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(
                          left: 16,
                          top: 8,
                          right: 8,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Semantics(
                                header: true,
                                child: Text(
                                  context.l10n.filters,
                                  style: Theme.of(context).textTheme.titleLarge,
                                ),
                              ),
                            ),
                            IconButton(
                              key: const ValueKey('map-search-close'),
                              tooltip: context.mapText(
                                'Fechar pesquisa e voltar ao mapa',
                                'Close search and return to map',
                              ),
                              onPressed: closeSearchSheet,
                              icon: const Icon(Icons.close),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: AccessibilityFilterPanel(
                          key: ValueKey(
                            'filter-draft-${AppHttp.sessionRevision.value}-$_activeUserName',
                          ),
                          initial: _filterState.filters,
                          personalState: _filterState,
                          onCancel: () =>
                              sheetSetState(() => sheetView = 'route'),
                          onApply: (filters, touched) {
                            _manualFilters(filters, touched);
                            sheetSetState(() => sheetView = 'route');
                          },
                        ),
                      ),
                    ],
                  );
                }
              },
            ),
          ),
        );
      },
    ).whenComplete(() {
      if (mounted &&
          previousFocus != null &&
          previousFocus.context != null &&
          previousFocus.canRequestFocus) {
        previousFocus.requestFocus();
      }
    });
  }

  bool _ownsRoute(int operation, int account) =>
      mounted &&
      operation == _routeOperation &&
      account == AppHttp.sessionRevision.value &&
      _navigation.phase != NavigationPhase.ended;

  void _handleMapBack() {
    if (ModalRoute.of(context)?.isCurrent != true) return;
    if (_isRouting) {
      unawaited(_requestRouteExit(_routeOperation));
    } else if (_preview.level == PlacePanelLevel.compact) {
      _closePlacePanel();
    } else {
      _preview.back();
    }
  }

  Future<bool> _confirmRouteExit(int operation) async {
    final account = AppHttp.sessionRevision.value;
    if (!_ownsRoute(operation, account)) return false;
    if (_navigation.phase == NavigationPhase.arrived ||
        !_navigationSessionStarted) {
      return true;
    }
    if (_exitDialog != null) return false;
    final dialog = DialogRoute<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          context.routeText('Encerrar navega\u00e7\u00e3o?', 'End navigation?'),
        ),
        content: SingleChildScrollView(
          child: Text(
            context.routeText(
              'Voc\u00ea pode continuar com este percurso ou encerr\u00e1-lo e voltar.',
              'You can continue this route or end it and return.',
            ),
          ),
        ),
        actions: [
          TextButton(
            key: const ValueKey('route-continue'),
            autofocus: true,
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(
              context.routeText('Continuar navegando', 'Continue navigating'),
            ),
          ),
          FilledButton(
            key: const ValueKey('route-confirm-end'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(
              context.routeText('Encerrar e voltar', 'End and return'),
            ),
          ),
        ],
      ),
    );
    _exitDialog = dialog;
    final answer = await Navigator.of(context).push(dialog);
    if (identical(_exitDialog, dialog)) _exitDialog = null;
    return _ownsRoute(operation, account) && answer == true;
  }

  Future<void> _requestRouteExit(int operation) async {
    final account = AppHttp.sessionRevision.value;
    if (await _confirmRouteExit(operation) && _ownsRoute(operation, account)) {
      // Arrival may have happened while the confirmation was open. Its recorder
      // is already terminal; clearing presentation must never turn it cancelled.
      _endNavigation();
    }
  }

  void _restoreRouteOrigin() {
    final ticket = _routeReturn, presentation = _routePresentation;
    _routeReturn = null;
    _routePanelReturn = null;
    final moved = _routeCameraMoved;
    final operation = _routeOperation, account = AppHttp.sessionRevision.value;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          operation != _routeOperation ||
          account != AppHttp.sessionRevision.value ||
          _navigation.phase != NavigationPhase.ended) {
        return;
      }
      if (presentation?.isActive == true) {
        presentation!.navigator?.removeRoute(presentation);
      }
      if (ticket == null ||
          ticket.operation != operation ||
          ticket.account != account) {
        return;
      }
      if (_preview.unavailable && _preview.owns(ticket.panel)) {
        _preview.close();
        _showErrorSnackBar(
          context.routeText(
            'Local indispon\u00edvel. Volte \u00e0 busca para atualizar os resultados.',
            'Place unavailable. Return to search to update results.',
          ),
        );
      } else {
        _preview.restore(ticket.panel);
      }
      if (moved &&
          _mapReady &&
          ticket.cameraRevision == _cameraRevision &&
          ticket.searchRevision == _searchRequest &&
          ticket.filterRevision == _filterRevision) {
        _mapController.moveAndRotate(
          ticket.center,
          ticket.zoom,
          ticket.rotation,
        );
      }
    });
  }

  RouteRequestHandler _requestsFrom(int account) => (request) async {
    if (!mounted) return;
    if (account != AppHttp.sessionRevision.value ||
        request.returnContext.account != account) {
      _showErrorSnackBar(
        context.routeText(
          'SessÃƒÂ£o alterada. Reabra a tela de origem para planejar a rota.',
          'Session changed. Reopen the source screen to plan the route.',
        ),
      );
      return;
    }
    await _presentRouteRequest(request);
  };

  Future<void> _presentRouteRequest(PlaceRouteRequest request) async {
    if (_openingRoute ||
        _routePresentation != null ||
        !mounted ||
        request.returnContext.account != AppHttp.sessionRevision.value) {
      return;
    }
    _openingRoute = true;
    try {
      if (!await _startRoute(request) || !mounted) return;
      final operation = _routeOperation,
          account = AppHttp.sessionRevision.value;
      final route = MaterialPageRoute<void>(
        builder: (_) => RoutePlanningScreen(
          controller: _navigation,
          updates: _routeUiUpdates,
          tileProvider: widget.tileProvider,
          onRequestClose: () {
            if (_ownsRoute(operation, account)) {
              unawaited(_requestRouteExit(operation));
            }
          },
          panelBuilder: (context, center) =>
              _buildRoutePanel(context, center: center),
        ),
      );
      _routePresentation = route;
      _routeFitPending = false;
      await Navigator.of(context).push(route);
      if (mounted && identical(_routePresentation, route)) {
        _routePresentation = null;
        if (_ownsRoute(operation, account)) _endNavigation();
      }
    } finally {
      _openingRoute = false;
    }
  }

  Widget _buildRoutePanel(BuildContext panelContext, {LatLng? center}) {
    final operation = _routeOperation, account = AppHttp.sessionRevision.value;
    VoidCallback guarded(VoidCallback action) => () {
      if (_ownsRoute(operation, account)) action();
    };
    return NavigationPanel(
      controller: _navigation,
      destination: _destinationAddress,
      destinationAddress: _destinationStreet,
      sessionStarted: _navigationSessionStarted,
      maxHeight: _routePanelMaxHeight(panelContext),
      distanceUnit: _distanceUnit,
      distanceLabel: _formatDistance(_navigation.remainingDistance / 1000),
      onStart: guarded(_beginNavigation),
      onEnd: guarded(() {
        final phase = _navigation.phase;
        final active =
            phase == NavigationPhase.running ||
            phase == NavigationPhase.interrupted ||
            phase == NavigationPhase.arrived;
        _endNavigation(preservePlanning: active);
      }),
      onRequestClose: guarded(() => unawaited(_requestRouteExit(operation))),
      onCalculate: guarded(_calculateChosenOrigin),
      onMapOrigin: guarded(() => _chooseMapOrigin(center)),
      onReviewOrigin: guarded(_reviewRouteOrigin),
      onUpdateLocation: guarded(_refreshRouteOrigin),
      onRecalculate: guarded(_recalculateRoute),
      locating: _locating,
      locationIssue: _locationIssue,
      onSettings: _locationService.canOpenSettings
          ? guarded(_openLocationSettings)
          : null,
      onGoogleMaps: guarded(() {
        if (_destinationLocation != null) {
          _externalNavigation(
            _destinationLocation!,
            ExternalNavigator.googleMaps,
            action: ExternalRouteAction.preview,
          );
        }
      }),
      onGoogleNavigate: guarded(() {
        if (_destinationLocation != null) {
          _externalNavigation(
            _destinationLocation!,
            ExternalNavigator.googleMaps,
          );
        }
      }),
      onWaze: guarded(() {
        if (_destinationLocation != null) {
          _externalNavigation(_destinationLocation!, ExternalNavigator.waze);
        }
      }),
    );
  }

  Future<bool> _startRoute(Object value) async {
    final PlaceRouteRequest request;
    if (value is PlaceRouteRequest) {
      request = value;
    } else if (routePlace(value) != null) {
      request = PlaceRouteRequest(routePlace(value)!);
    } else {
      _showErrorSnackBar(context.routeProblem('route_invalidDestination'));
      return false;
    }
    if (!mounted ||
        request.returnContext.account != AppHttp.sessionRevision.value) {
      return false;
    }
    if (_navigation.phase != NavigationPhase.ended &&
        _navigationSessionStarted) {
      final previous = _routeOperation;
      if (!await _confirmRouteExit(previous) ||
          !mounted ||
          request.returnContext.account != AppHttp.sessionRevision.value ||
          previous != _routeOperation) {
        return false;
      }
      _endNavigation();
    }
    final valid = request.place;
    final operation = ++_routeOperation;
    _routeRequest++;
    if (_mapReady) {
      final camera = _mapController.camera;
      _routeReturn = (
        operation: operation,
        account: request.returnContext.account,
        cameraRevision: _cameraRevision,
        searchRevision: _searchRequest,
        filterRevision: _filterRevision,
        center: camera.center,
        zoom: camera.zoom,
        rotation: camera.rotation,
        panel: request.returnContext.panel ?? _routePanelReturn,
      );
    }
    _routeCameraMoved = false;
    final point = LatLng(
      (valid['latitude'] as num).toDouble(),
      (valid['longitude'] as num).toDouble(),
    );
    final model = valid['source'] == 'openstreetmap'
        ? MapPlace.external(valid)
        : MapPlace.internal(valid);
    _historyRecorder.cancel();
    _navigationSessionStarted = false;
    _historyDestination = RouteHistoryDestination(
      name: model.name,
      point: point,
      source: model.isExternal && model.externalId != null
          ? 'openstreetmap'
          : model.internalId != null
          ? 'acessoja'
          : 'manual',
      localId: model.isExternal ? null : model.internalId,
      externalId: model.isExternal ? model.externalId : null,
    );
    setState(() {
      _destinationAddress = valid['nome'] is String
          ? valid['nome'] as String
          : '';
      _destinationStreet = valid['endereco'] is String
          ? valid['endereco'] as String
          : '';
      _routeLocalId = model.isExternal ? null : model.internalId;
      _arrivalRecorded = false;
    });
    _navigation.selectDestination(point);
    if (_freshLocation) {
      unawaited(_navigation.calculateFromFix(_lastFix));
    }
    return true;
  }

  Future<void> _registraVisita(int localId) async {
    final fix = _lastFix;
    final request = _routeRequest;
    if (fix == null ||
        !_visitConsent ||
        _navigation.phase != NavigationPhase.arrived) {
      return;
    }
    try {
      await _placesService.registerVisit(
        localId: localId,
        userName: _activeUserName,
        latitude: fix.point.latitude,
        longitude: fix.point.longitude,
        accuracy: fix.accuracy,
      );
    } catch (_) {
      if (mounted && request == _routeRequest) {
        _showErrorSnackBar(context.l10n.routeVisitFailed);
      }
    }
  }

  double? _asDouble(dynamic value) {
    if (value is num) {
      return value.toDouble();
    }
    return double.tryParse(value?.toString() ?? '');
  }

  LatLng? _localPoint(Map<String, dynamic> local) {
    final lat = _asDouble(local['latitude']);
    final lon = _asDouble(local['longitude']);
    if (lat == null || lon == null) {
      return null;
    }
    if (!lat.isFinite || !lon.isFinite || lat.abs() > 90 || lon.abs() > 180) {
      return null;
    }
    return LatLng(lat, lon);
  }

  String _distanceLabelForLocal(Map<String, dynamic> local) =>
      placeDistanceLabel(
        context,
        local['source'] == 'openstreetmap'
            ? MapPlace.external(local)
            : MapPlace.internal(local),
        fallback: _freshLocation ? _currentLocation : null,
        unit: _unidadeDistancia,
      );

  Future<void> _presentSuggestedPlace(Map<String, dynamic> value) async {
    final account = AppHttp.sessionRevision.value;
    final previous = _preview.capture();
    final previousPlace = _preview.place;
    await _preview.select(
      value['source'] == 'openstreetmap'
          ? MapPlace.external(value)
          : MapPlace.internal(value),
      entryOrigin: 'suggestions',
    );
    if (!mounted ||
        account != AppHttp.sessionRevision.value ||
        _preview.place?.hasCoordinates != true) {
      return;
    }
    _preview.expand();
    final place = _preview.place!;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (mapContext) => MapPointPicker(
          initial: LatLng(place.latitude!, place.longitude!),
          selectedPlaceName: place.name,
          tileProvider: widget.tileProvider,
          panelBuilder: (_) => AnimatedBuilder(
            animation: _preview,
            builder: (_, child) => PersistentPlacePanel(
              onPlanRouteRequested: _requestsFrom(account),
              controller: _preview,
              distanceLabel: _distanceLabelForLocal,
              preferredResources: _filterState.appliedPreferences,
              matchResources: _filterState.filters.resources,
              onGeometry: (_) {},
              onClose: () => Navigator.pop(mapContext),
              onAction: (action) {
                if (account != AppHttp.sessionRevision.value) return;
                if (action == 'route') {
                  _presentRouteRequest(
                    PlaceRouteRequest(
                      place.toMap(),
                    ).through(RouteEntrySource.suggestions),
                  );
                } else {
                  _placePanelAction(action);
                }
              },
            ),
          ),
        ),
      ),
    );
    if (mounted && account == AppHttp.sessionRevision.value) {
      if (previous != null && previousPlace != null) {
        await _preview.select(previousPlace, entryOrigin: previous.origin);
        if (!mounted || account != AppHttp.sessionRevision.value) return;
        _preview.level = previous.level;
        _preview.section = previous.section;
        _preview.rememberOffset(previous.offset);
        setState(() {});
      } else {
        _preview.close();
      }
    }
  }

  Future<void> _openLocalPreview(
    Map<String, dynamic> local, {
    String origin = 'map',
  }) async {
    final selected = local['source'] == 'openstreetmap'
        ? MapPlace.external(local)
        : MapPlace.internal(local);
    if (_mapReady && selected.hasCoordinates) {
      final point = LatLng(selected.latitude!, selected.longitude!);
      if (!_mapController.camera.visibleBounds.contains(point)) {
        _mapController.move(point, math.max(16, _mapController.camera.zoom));
      }
    }
    await _preview.select(selected, entryOrigin: origin);
  }

  Future<void> _placePanelAction(String action) async {
    if (_panelActionBusy) {
      return;
    }
    var ticket = _preview.capture();
    final selected = _preview.place;
    if (ticket == null || selected == null || _preview.unavailable) {
      return;
    }
    final focus = FocusManager.instance.primaryFocus;
    _panelActionBusy = true;
    try {
      if (action == 'share') {
        await showPlaceShareSheet(context, selected);
        return;
      }
      if (action == 'route' || action == 'recover') {
        _routePanelReturn = ticket;
        _preview.suspend();
        if (action == 'recover') {
          await _recoverPoint(selected.toMap());
          return;
        }
        final request = PlaceRouteRequest(
          selected.toMap(),
          returnContext: RouteReturnContext(
            panel: ticket,
            origin: ticket.origin,
            path: const [RouteEntrySource.map],
          ),
        );
        final accepted = await _startRoute(request);
        if (!accepted && mounted) {
          _preview.restore(ticket);
          _routePanelReturn = null;
        }
        return;
      }
      var target = _preview.reviewTarget;
      if ((action == 'evaluate' || action == 'contribute') &&
          target == null &&
          selected.isExternal) {
        final local = await showDialog<Map<String, dynamic>>(
          context: context,
          barrierDismissible: false,
          builder: (_) => ExternalPlaceRegistration(
            place: selected.toMap(),
            userName: _activeUserName,
          ),
        );
        if (!mounted || !_preview.owns(ticket) || local == null) {
          return;
        }
        final linked = MapPlace.internal(local);
        if (linked.internalId == null) {
          return;
        }
        ticket = await _preview.reconcile(linked, ticket);
        target = _preview.reviewTarget;
      }
      if (!mounted || !_preview.owns(ticket)) {
        return;
      }
      if (action == 'evaluate' && target != null) {
        final revision = _preview.reviewsRevision;
        final changed = await _evaluatePlace(target);
        if (mounted &&
            _preview.owns(ticket) &&
            changed == true &&
            revision == _preview.reviewsRevision) {
          _preview.changedReview();
        }
      } else if (action == 'reviews' && target != null) {
        await Navigator.push<void>(
          context,
          MaterialPageRoute(builder: (_) => PlaceReviewsScreen(place: target!)),
        );
      }
    } finally {
      _panelActionBusy = false;
      if (mounted &&
          action != 'route' &&
          action != 'recover' &&
          _preview.restore(ticket)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && focus?.context != null && focus!.canRequestFocus) {
            focus.requestFocus();
          }
        });
      } else if (mounted &&
          (action == 'route' || action == 'recover') &&
          _navigation.phase == NavigationPhase.ended) {
        _preview.restore(_routePanelReturn);
        _routePanelReturn = null;
      }
    }
  }

  Future<void> _navigateToSavedPlaces() async {
    if (!AppHttp.canReadDevicePrivateData) {
      await _showGuestAccess(saved: true);
      return;
    }
    final account = AppHttp.sessionRevision.value;
    final selectedLocal = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => SavedPlacesScreen(
          userName: _activeUserName,
          onRouteRequested: _requestsFrom(account),
          unidadeDistancia: _distanceUnit,
          currentLocation: _freshLocation ? _currentLocation : null,
        ),
      ),
    );
    if (mounted &&
        account == AppHttp.sessionRevision.value &&
        selectedLocal is PlaceRouteRequest) {
      await _startRoute(selectedLocal);
    }
  }

  Future<void> _showGuestAccess({required bool saved}) async {
    final expired = AppHttp.session.status == AuthStatus.expired;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (pageContext) => Scaffold(
          appBar: AppBar(title: Text(saved ? 'Locais Salvos' : 'Avaliar')),
          body: GuestAccess(
            icon: saved ? Icons.bookmark_outline : Icons.rate_review_outlined,
            title: expired
                ? 'Sua sessÃƒÂ£o expirou'
                : saved
                ? 'Seus lugares favoritos, em um sÃƒÂ³ lugar'
                : 'Compartilhe sua experiÃƒÂªncia',
            description: expired
                ? 'Entre novamente para continuar nesta ÃƒÂ¡rea.'
                : saved
                ? 'Entre na sua conta para salvar estabelecimentos, organizar suas listas e encontrar seus lugares favoritos sempre que precisar.'
                : 'Entre na sua conta para avaliar a acessibilidade dos estabelecimentos e ajudar outras pessoas a encontrar lugares mais inclusivos.',
            onLogin: () => _openGuestLogin(saved: saved, review: !saved),
            onRegister: () =>
                _openGuestLogin(saved: saved, review: !saved, register: true),
            onExplore: () => Navigator.pop(pageContext),
          ),
        ),
      ),
    );
  }

  void _openGuestLogin({
    bool saved = false,
    bool review = false,
    bool register = false,
  }) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => LoginScreen(
          openRegister: register,
          onLoginSuccess: (loginContext, user) {
            Navigator.of(loginContext).pushAndRemoveUntil(
              MaterialPageRoute<void>(
                builder: (_) => MainScreen(
                  userName: user['nome'] as String? ?? AppHttp.userName ?? '',
                  openSavedOnStart: saved,
                  openContributionsOnStart: review,
                ),
              ),
              (_) => false,
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ComparisonScope.maybeOf(context)?.routeHandler = _requestsFrom(
      AppHttp.sessionRevision.value,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _statusUpdates.value++;
    });
    final colors = AppColors.of(context);
    final markerHeight =
        (48 +
                MediaQuery.textScalerOf(context).scale(14) *
                    (Theme.of(context).textTheme.bodyMedium?.height ?? 1.4))
            .clamp(80.0, double.infinity)
            .toDouble();
    final markerWidth = (24 + MediaQuery.textScalerOf(context).scale(14))
        .clamp(56.0, double.infinity)
        .toDouble();

    final searchText = context.l10n.mapSearchAction;
    final searchStyle = Theme.of(
      context,
    ).textTheme.bodyMedium!.copyWith(fontSize: 15, color: colors.muted);
    final searchMeasure =
        TextPainter(
          text: TextSpan(text: searchText, style: searchStyle),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(
          maxWidth: (MediaQuery.sizeOf(context).width - 98).clamp(
            40.0,
            double.infinity,
          ),
        );
    final searchHeight = (searchMeasure.height + 24)
        .clamp(56.0, double.infinity)
        .toDouble();
    searchMeasure.dispose();
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): _handleMapBack,
      },
      child: Focus(
        autofocus: true,
        child: PopScope(
          canPop: !_isRouting && !_preview.visible,
          onPopInvokedWithResult: (didPop, result) {
            if (!didPop) _handleMapBack();
          },
          child: Scaffold(
            onDrawerChanged: (opened) {
              if (opened) {
                _routeRequest++;
                _navigation.interrupt('screen_changed');
              }
            },
            key: _scaffoldKey,
            backgroundColor: colors.pageBackground,
            drawer: Drawer(
              backgroundColor: colors.surface,
              child: SafeArea(
                child: Column(
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(20, 24, 20, 22),
                      decoration: BoxDecoration(
                        color: colors.primaryDark,
                        borderRadius: const BorderRadius.only(
                          bottomRight: Radius.circular(28),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          CircleAvatar(
                            radius: 32,
                            backgroundColor: colors.onPrimary.withValues(
                              alpha: 0.24,
                            ),
                            backgroundImage: _avatarImage(),
                            child: _avatarImage() == null
                                ? Icon(
                                    Icons.person_outline_rounded,
                                    size: 34,
                                    color: colors.onPrimary,
                                  )
                                : null,
                          ),
                          const SizedBox(height: 14),
                          Text(
                            context.l10n.yourAccount,
                            style: TextStyle(
                              color: colors.onPrimary,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            _nomeCompleto.isNotEmpty
                                ? _nomeCompleto
                                : _activeUserName,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colors.onPrimary,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
                        children: [
                          ListTile(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            leading: Icon(
                              Icons.bookmark_outline_rounded,
                              color: colors.primaryDark,
                            ),
                            title: Text(
                              context.l10n.savedPlacesTitle,
                              style: TextStyle(
                                color: colors.text,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            onTap: () {
                              Navigator.pop(context); // Fecha o drawer
                              _navigateToSavedPlaces();
                            },
                          ),
                          ListTile(
                            leading: Icon(
                              Icons.balance_rounded,
                              color: colors.primary,
                            ),
                            title: Text(context.l10n.rightsTitle),
                            onTap: () {
                              Navigator.pop(context);
                              Navigator.push(context, RightsScreen.route());
                            },
                          ),
                          if (!AppHttp.authenticated) ...[
                            ListTile(
                              leading: Icon(
                                Icons.login_rounded,
                                color: colors.primary,
                              ),
                              title: const Text('Entrar'),
                              onTap: () {
                                Navigator.pop(context);
                                _openGuestLogin();
                              },
                            ),
                            ListTile(
                              leading: Icon(
                                Icons.person_add_alt_1_rounded,
                                color: colors.primary,
                              ),
                              title: const Text('Criar conta'),
                              onTap: () {
                                Navigator.pop(context);
                                _openGuestLogin(register: true);
                              },
                            ),
                          ],
                          const SizedBox(height: 4),
                          ListTile(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            leading: Icon(
                              Icons.logout_rounded,
                              color: colors.danger,
                            ),
                            title: Text(
                              context.l10n.signOut,
                              style: TextStyle(
                                color: colors.danger,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            onTap: () {
                              Navigator.pop(context);
                              logOut(context);
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            body: LayoutBuilder(
              builder: (context, bodyBounds) {
                final content = Column(
                  children: [
                    Expanded(
                      child: StadiaMapSurface(
                        tileProvider: widget.tileProvider,
                        builder: (context, tiles) => LayoutBuilder(
                          builder: (context, mapBounds) {
                            // Credits consume real layout space. On short canvases,
                            // keep actions in the top row instead of overlaying the
                            // status panel with the full-width search field.
                            final compactMapControls =
                                mapBounds.maxHeight <
                                searchHeight + 82 + 64 + 56 + 32;
                            _measureMapAreas();
                            return Stack(
                              key: _mapSurfaceKey,
                              children: [
                                // Shared Stadia cartography; place sources stay independent.
                                Semantics(
                                  label: context.mapText(
                                    'Mapa interativo de locais',
                                    'Interactive places map',
                                  ),
                                  child: FlutterMap(
                                    mapController: _mapController,
                                    options: MapOptions(
                                      backgroundColor: colors.pageBackground,
                                      initialCenter:
                                          _currentLocation, // AnÃƒÂ¡polis, GO default
                                      initialZoom: 14.5,
                                      interactionOptions:
                                          const InteractionOptions(
                                            flags:
                                                InteractiveFlag.all &
                                                ~InteractiveFlag.rotate,
                                          ),
                                      onMapReady: () {
                                        _mapReady = true;
                                        Card127PerformanceProbe.mark(
                                          'map_ready',
                                          once: true,
                                        );
                                        WidgetsBinding.instance
                                            .addPostFrameCallback((_) {
                                              if (!mounted) {
                                                return;
                                              }
                                              unawaited(_loadPublicMapIndex());
                                            });
                                        if (_routeFitPending) {
                                          WidgetsBinding.instance
                                              .addPostFrameCallback((_) {
                                                if (mounted) {
                                                  _fitRouteBounds();
                                                }
                                              });
                                        }
                                        if (_hasLocation) {
                                          _mapController.move(
                                            _currentLocation,
                                            14.5,
                                          );
                                        }
                                      },
                                      onLongPress: (_, point) =>
                                          _choosePoint(initial: point),
                                      onPositionChanged:
                                          (position, hasGesture) {
                                            if (hasGesture) _cameraRevision++;
                                            if (_routeFitPending) {
                                              WidgetsBinding.instance
                                                  .addPostFrameCallback((_) {
                                                    if (mounted) {
                                                      _fitRouteBounds();
                                                    }
                                                  });
                                            }
                                            if (hasGesture &&
                                                _navigation.phase ==
                                                    NavigationPhase.running &&
                                                _navigation.follow) {
                                              _navigation.setFollow(false);
                                            }
                                            _pendingViewportCenter =
                                                position.center;
                                            _pendingViewportGesture =
                                                _pendingViewportGesture ||
                                                hasGesture;
                                            if (_viewportTimer?.isActive ==
                                                true) {
                                              return;
                                            }
                                            _viewportTimer = Timer(
                                              const Duration(milliseconds: 100),
                                              () {
                                                if (!mounted) {
                                                  return;
                                                }
                                                if (_pendingViewportCenter !=
                                                    null) {
                                                  _viewportCenter =
                                                      _pendingViewportCenter!;
                                                }
                                                if (_pendingViewportGesture) {
                                                  if (!_areaMoved) {
                                                    setState(
                                                      () => _areaMoved = true,
                                                    );
                                                  }
                                                  if (!_mapIndexReady) {
                                                    unawaited(
                                                      _searchVisibleArea(
                                                        announce: false,
                                                      ),
                                                    );
                                                  }
                                                }
                                                _pendingViewportGesture = false;
                                              },
                                            );
                                          },
                                    ),
                                    children: [
                                      tiles,
                                      if (_isRouting && _routePoints.isNotEmpty)
                                        PolylineLayer(
                                          polylines: [
                                            Polyline(
                                              points: _routePoints,
                                              strokeWidth: 5.0,
                                              color: colors.primary,
                                              borderStrokeWidth: 2.0,
                                              borderColor: colors.surface,
                                            ),
                                          ],
                                        ),
                                      if (_navigation.phase !=
                                          NavigationPhase.running)
                                        AdaptivePlaceLayer(
                                          places: [
                                            ..._matchingLocals.map(
                                              (p) =>
                                                  p['source'] == 'openstreetmap'
                                                  ? MapPlace.external(p)
                                                  : MapPlace.internal(p),
                                            ),
                                            if (_preview.visible &&
                                                _preview.place != null &&
                                                _filterState.matches(
                                                  _preview.place!,
                                                ) &&
                                                _preview.place!.matches(
                                                  _searchText,
                                                ) &&
                                                !_matchingLocals.any(
                                                  (p) =>
                                                      (p['source'] ==
                                                                  'openstreetmap'
                                                              ? MapPlace.external(
                                                                  p,
                                                                )
                                                              : MapPlace.internal(
                                                                  p,
                                                                ))
                                                          .id ==
                                                      _preview.place!.id,
                                                ))
                                              _preview.place!,
                                          ],
                                          selectedId: _selectedPlaceId,
                                          onReturnFocusTarget: (node) =>
                                              _panelReturnFocus = node,
                                          reservedRects: [
                                            ..._controlRects,
                                            if (_preview.visible &&
                                                _panelRect != null)
                                              _panelRect!,
                                          ],
                                          reservedInsets: const EdgeInsets.only(
                                            right: 64,
                                          ),
                                          onSelect: (place) =>
                                              _openLocalPreview(place.toMap()),
                                        ),
                                      if (_selectedPoint != null)
                                        MarkerLayer(
                                          markers: [
                                            Marker(
                                              point: _selectedPoint!,
                                              width: 56,
                                              height: 56,
                                              child: IconButton(
                                                tooltip: context.mapText(
                                                  'Abrir ponto selecionado',
                                                  'Open selected point',
                                                ),
                                                onPressed: () => _openPoint(
                                                  _selectedPoint!,
                                                  name: _selectedPointName,
                                                ),
                                                icon: const Icon(
                                                  Icons.add_location_alt,
                                                  color: Colors.red,
                                                  size: 36,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      IgnorePointer(
                                        child: MarkerLayer(
                                          markers: [
                                            if (_isRouting &&
                                                _navigation.origin != null)
                                              Marker(
                                                point: _navigation.origin!,
                                                width: markerWidth,
                                                height: markerHeight,
                                                child: Semantics(
                                                  label: context.routeText(
                                                    'Origem da rota',
                                                    'Route origin',
                                                  ),
                                                  excludeSemantics: true,
                                                  child: Column(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      Icon(
                                                        Icons.trip_origin,
                                                        color: colors.primary,
                                                        size: 30,
                                                      ),
                                                      Text(
                                                        'O',
                                                        style: TextStyle(
                                                          color: colors.text,
                                                          backgroundColor:
                                                              colors.surface,
                                                          fontWeight:
                                                              FontWeight.bold,
                                                          fontSize: 14,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            // SÃƒÂ³ mostra o ponto azul quando a localizaÃƒÂ§ÃƒÂ£o real foi
                                            // obtida. Antes disso, AnÃƒÂ¡polis ÃƒÂ© apenas o centro de
                                            // referÃƒÂªncia do mapa e nÃƒÂ£o deve parecer a posiÃƒÂ§ÃƒÂ£o do usuÃƒÂ¡rio.
                                            if (_hasLocation)
                                              Marker(
                                                point: _currentLocation,
                                                width: 60,
                                                height: 60,
                                                child: Semantics(
                                                  label: context
                                                      .l10n
                                                      .currentLocation,
                                                  child: Stack(
                                                    alignment: Alignment.center,
                                                    children: [
                                                      Container(
                                                        width: 24,
                                                        height: 24,
                                                        decoration:
                                                            BoxDecoration(
                                                              color: colors
                                                                  .primary
                                                                  .withValues(
                                                                    alpha: 0.3,
                                                                  ),
                                                              shape: BoxShape
                                                                  .circle,
                                                            ),
                                                      ),
                                                      Container(
                                                        width: 14,
                                                        height: 14,
                                                        decoration:
                                                            BoxDecoration(
                                                              color: colors
                                                                  .primary,
                                                              shape: BoxShape
                                                                  .circle,
                                                              border: Border.all(
                                                                color: colors
                                                                    .surface,
                                                                width: 2,
                                                              ),
                                                            ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            if (_isRouting &&
                                                _destinationLocation != null)
                                              Marker(
                                                point: _destinationLocation!,
                                                width: markerWidth,
                                                height: markerHeight,
                                                child: Semantics(
                                                  label:
                                                      context.routeText(
                                                        'Destino: ',
                                                        'Destination: ',
                                                      ) +
                                                      _destinationAddress,
                                                  excludeSemantics: true,
                                                  child: Column(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      Icon(
                                                        Icons
                                                            .location_on_rounded,
                                                        color: colors.danger,
                                                        size: 30,
                                                      ),
                                                      Text(
                                                        'D',
                                                        style: TextStyle(
                                                          color: colors.text,
                                                          backgroundColor:
                                                              colors.surface,
                                                          fontWeight:
                                                              FontWeight.bold,
                                                          fontSize: 14,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (!_isRouting && !_preview.visible)
                                  Positioned(
                                    top:
                                        MediaQuery.of(context).padding.top + 16,
                                    left: compactMapControls ? 80 : null,
                                    right: compactMapControls ? null : 16,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (mapBounds.maxWidth >= 600 &&
                                            !compactMapControls) ...[
                                          Material(
                                            color: colors.surface,
                                            borderRadius: BorderRadius.circular(
                                              16,
                                            ),
                                            child: NotificationBell(
                                              onRouteRequested: _requestsFrom(
                                                AppHttp.sessionRevision.value,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                        ],
                                        _buildMapResultsBadge(
                                          context,
                                          compact: compactMapControls,
                                        ),
                                      ],
                                    ),
                                  ),
                                Positioned(
                                  top: MediaQuery.of(context).padding.top + 16,
                                  left: 16,
                                  child: InkWell(
                                    key: _menuAreaKey,
                                    onTap: () async {
                                      if (!AppHttp.authenticated) {
                                        _scaffoldKey.currentState?.openDrawer();
                                        return;
                                      }
                                      final account =
                                          AppHttp.sessionRevision.value;
                                      _routeRequest++;
                                      _navigation.interrupt('screen_changed');
                                      final result = await Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) => SettingsScreen(
                                            userName: _activeUserName,
                                            onRouteRequested: _requestsFrom(
                                              account,
                                            ),
                                          ),
                                        ),
                                      );
                                      if (!mounted ||
                                          account !=
                                              AppHttp.sessionRevision.value) {
                                        return;
                                      }
                                      await _loadUserProfile();
                                      await _historyRecorder.refresh();
                                      if (!mounted ||
                                          account !=
                                              AppHttp.sessionRevision.value) {
                                        return;
                                      }
                                      if (mounted &&
                                          result is PlaceRouteRequest) {
                                        await _startRoute(result);
                                      } else if (mounted &&
                                          routePlace(result) != null) {
                                        await _startRoute(routePlace(result)!);
                                      }
                                    },
                                    child: Semantics(
                                      button: true,
                                      label: context.l10n.openSettings,
                                      child: Container(
                                        width: 52,
                                        height: 52,
                                        decoration: BoxDecoration(
                                          color: colors.primary,
                                          borderRadius: BorderRadius.circular(
                                            16,
                                          ),
                                          border: Border.all(
                                            color: colors.surface,
                                            width: 2,
                                          ),
                                          boxShadow: [
                                            BoxShadow(
                                              color: colors.shadow,
                                              blurRadius: 12,
                                              offset: const Offset(0, 4),
                                            ),
                                          ],
                                        ),
                                        child: _avatarImage() != null
                                            ? ClipRRect(
                                                borderRadius:
                                                    BorderRadius.circular(14),
                                                child: Image(
                                                  image: _avatarImage()!,
                                                  fit: BoxFit.cover,
                                                ),
                                              )
                                            : Icon(
                                                Icons.menu_rounded,
                                                color: colors.onPrimary,
                                                size: 28,
                                              ),
                                      ),
                                    ),
                                  ),
                                ),
                                // Floating Action Button para recentralizar o mapa
                                Positioned(
                                  top: compactMapControls ? 16 : null,
                                  bottom: compactMapControls
                                      ? null
                                      : _isRouting
                                      ? 8
                                      : searchHeight + 32,
                                  right: compactMapControls ? 80 : 16,
                                  child: KeyedSubtree(
                                    key: _recenterAreaKey,
                                    child: FloatingActionButton(
                                      key: const ValueKey(
                                        'map-location-refresh',
                                      ),
                                      mini: false,
                                      backgroundColor: colors.surface,
                                      foregroundColor: colors.primary,
                                      tooltip: context.l10n.centerLocation,
                                      elevation: 3,
                                      onPressed: () async {
                                        if (_freshLocation) {
                                          if (_navigation.phase ==
                                              NavigationPhase.running) {
                                            _navigation.setFollow(true);
                                          }
                                          _mapController.move(
                                            _currentLocation,
                                            14.5,
                                          );
                                          return;
                                        }
                                        if (widget.trackLocation) {
                                          await _initLocationTracking();
                                        }
                                        if (!context.mounted) {
                                          return;
                                        }
                                        if (_freshLocation) {
                                          if (_navigation.phase ==
                                              NavigationPhase.running) {
                                            _navigation.setFollow(true);
                                          }
                                          _mapController.move(
                                            _currentLocation,
                                            14.5,
                                          );
                                        } else if (_locationMessage == null) {
                                          _showErrorSnackBar(
                                            context.l10n.locationUnavailable,
                                          );
                                        }
                                      },
                                      child: const Icon(Icons.my_location),
                                    ),
                                  ),
                                ),
                                if (_isRouting &&
                                    _navigation.phase ==
                                        NavigationPhase.choosingOrigin)
                                  const IgnorePointer(
                                    child: Center(
                                      child: Icon(Icons.add, size: 28),
                                    ),
                                  ),
                                if (_isRouting ||
                                    _preview.visible ||
                                    compactMapControls)
                                  Positioned(
                                    top:
                                        MediaQuery.of(context).padding.top + 16,
                                    right:
                                        _preview.visible &&
                                            mapBounds.maxWidth >= 1000
                                        ? (_panelRect?.width ?? 460) + 16
                                        : 16,
                                    child: Material(
                                      key: _searchControlKey,
                                      color: colors.surface,
                                      borderRadius: BorderRadius.circular(16),
                                      child: IconButton(
                                        key: const ValueKey('map-open-search'),
                                        tooltip: context.l10n.searchDestination,
                                        constraints: const BoxConstraints(
                                          minWidth: 48,
                                          minHeight: 48,
                                        ),
                                        onPressed: () =>
                                            _openSearchBottomSheet(context),
                                        icon: const Icon(Icons.search),
                                      ),
                                    ),
                                  ),
                                if (!_isRouting &&
                                    !_preview.visible &&
                                    !compactMapControls)
                                  // Campo de busca flutuante sobreposto ao mapa
                                  Positioned(
                                    bottom: 16,
                                    left: 16,
                                    right: 16,
                                    child: Semantics(
                                      key: _searchControlKey,
                                      button: true,
                                      label: context.l10n.searchDestination,
                                      child: InkWell(
                                        key: const ValueKey('map-open-search'),
                                        focusNode: _mapResultsFocus,
                                        onTap: () =>
                                            _openSearchBottomSheet(context),
                                        child: Container(
                                          constraints: const BoxConstraints(
                                            minHeight: 56,
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 20,
                                            vertical: 12,
                                          ),
                                          decoration: BoxDecoration(
                                            color: colors.surface,
                                            borderRadius: BorderRadius.circular(
                                              18,
                                            ),
                                            border: Border.all(
                                              color: colors.border,
                                            ),
                                            boxShadow: [
                                              BoxShadow(
                                                color: colors.shadow,
                                                blurRadius: 18,
                                                offset: const Offset(0, 6),
                                              ),
                                            ],
                                          ),
                                          child: IgnorePointer(
                                            child: Row(
                                              children: [
                                                Expanded(
                                                  child: ExcludeSemantics(
                                                    child: Text(
                                                      searchText,
                                                      style: searchStyle,
                                                    ),
                                                  ),
                                                ),
                                                Icon(
                                                  Icons.search_rounded,
                                                  color: colors.primary,
                                                  size: 26,
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                if (_preview.visible)
                                  PersistentPlacePanel(
                                    onPlanRouteRequested: _requestsFrom(
                                      AppHttp.sessionRevision.value,
                                    ),
                                    externalNavigation:
                                        widget.externalNavigation ??
                                        const ExternalNavigation(),
                                    controller: _preview,
                                    distanceLabel: _distanceLabelForLocal,
                                    preferredResources:
                                        _filterState.appliedPreferences,
                                    matchResources:
                                        _filterState.filters.resources,
                                    outsideResults: !_matchingLocals.any(
                                      (p) => p['id'] == _selectedPlaceId,
                                    ),
                                    onClose: _closePlacePanel,
                                    onAction: (action) =>
                                        _placePanelAction(action),
                                    onSearch: () =>
                                        _openSearchBottomSheet(context),
                                    onGeometry: (rect) {
                                      if (mounted && _panelRect != rect) {
                                        setState(() => _panelRect = rect);
                                      }
                                    },
                                  ),
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                    AccessibilityBottomBoundary(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_isRouting)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                              child: _buildRoutePanel(context),
                            ),
                          ResponsiveNavigationBar(
                            destinations: [
                              NavigationDestination(
                                icon: const Icon(Icons.explore_rounded),
                                label: context.l10n.explore,
                              ),
                              NavigationDestination(
                                icon: const Icon(Icons.rate_review_outlined),
                                label: context.contributionText(
                                  'Avaliar',
                                  'Review',
                                ),
                              ),
                              NavigationDestination(
                                icon: const Icon(Icons.bookmark_outline),
                                label: context.l10n.savedPlacesTitle,
                              ),
                              NavigationDestination(
                                icon: const Icon(Icons.public_rounded),
                                label: context.l10n.suggestions,
                              ),
                            ],
                            onSelected: (index) async {
                              final account = AppHttp.sessionRevision.value;
                              if (index == 1) {
                                await _openContributions();
                                return;
                              }
                              if (index == 2) {
                                await _navigateToSavedPlaces();
                                return;
                              }
                              final selectedLocal =
                                  await Navigator.push<Object?>(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => index == 0
                                          ? ExplorarScreen(
                                              onRouteRequested: _requestsFrom(
                                                account,
                                              ),
                                              userName: _activeUserName,
                                              currentLocation: _currentLocation,
                                              hasCurrentLocation:
                                                  _freshLocation,
                                              unidadeDistancia: _distanceUnit,
                                            )
                                          : SugestoesScreen(
                                              onMapRequested:
                                                  _presentSuggestedPlace,
                                              onRefreshLocation: () =>
                                                  _initLocationTracking(),
                                              onRouteRequested: _requestsFrom(
                                                account,
                                              ),
                                              allowSuggestions:
                                                  _allowSuggestions,
                                              userName: _activeUserName,
                                              unidadeDistancia: _distanceUnit,
                                            ),
                                    ),
                                  );
                              if (!mounted ||
                                  account != AppHttp.sessionRevision.value) {
                                return;
                              }
                              if (mounted &&
                                  selectedLocal is PlaceRouteRequest) {
                                await _startRoute(selectedLocal);
                              } else if (mounted &&
                                  routePlace(selectedLocal) != null) {
                                await _startRoute(routePlace(selectedLocal)!);
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                );
                if ((_isRouting ||
                        MediaQuery.viewInsetsOf(context).bottom > 0) &&
                    bodyBounds.maxHeight < 400) {
                  return SingleChildScrollView(
                    child: SizedBox(height: 400, child: content),
                  );
                }
                return content;
              },
            ),
          ),
        ),
      ),
    );
  }

  int get _visiblePlaceCount => !_mapReady
      ? 0
      : _matchingLocals.where((local) {
          final point = _localPoint(local);
          return point != null &&
              _mapController.camera.visibleBounds.contains(point);
        }).length;

  int get _missingCoordinateCount =>
      _matchingLocals.where((local) => _localPoint(local) == null).length;
  String get _externalObtainedTime {
    final date = _externalDiscovery.obtainedAt?.toLocal();
    return date == null ? 'Ã¢â‚¬â€' : _formatDiscoveryTime(date);
  }

  String _formatDiscoveryTime(DateTime value) {
    final date = value.toLocal();
    return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')} '
        '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
  }

  String get _osmCoverageLabel {
    final sources = _discoveryScope['sources'];
    final status = sources is Map ? sources['openstreetmap'] : null;
    return switch (status) {
      'complete' => context.mapText(
        'cobertura completa do catÃƒÂ¡logo',
        'complete catalog coverage',
      ),
      'partial' => context.mapText(
        'cobertura parcial do catÃƒÂ¡logo',
        'partial catalog coverage',
      ),
      _ => context.mapText(
        'catÃƒÂ¡logo indisponÃƒÂ­vel',
        'catalog unavailable',
      ),
    };
  }

  Widget _discoveryContents() => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        context.mapText(
          _unifiedLoaded
              ? 'Carregados: ${_internalLocals.length} / $_internalCount da descoberta consolidada; ${_externalLocals.length} no lote regional separado.'
              : 'Carregados: ${_internalLocals.length} / $_internalCount internos; ${_externalLocals.length} externos.',
          _unifiedLoaded
              ? 'Loaded: ${_internalLocals.length} / $_internalCount consolidated; ${_externalLocals.length} in the separate regional batch.'
              : 'Loaded: ${_internalLocals.length} / $_internalCount internal; ${_externalLocals.length} external.',
        ),
      ),
      if (_internalBounds != null)
        Text(
          context.mapText(
            'Locais sem coordenadas ficam fora desta consulta por ÃƒÂ¡rea.',
            'Places without coordinates are excluded from this area query.',
          ),
        ),
      Text(context.l10n.mapStatusSources, style: const TextStyle(fontSize: 12)),
      TextButton(
        key: const ValueKey('toggle-regional-scope'),
        onPressed: () {
          setState(() => _regionalScope = !_regionalScope);
          _placesRevision.value++;
        },
        child: Text(
          context.mapText(
            _regionalScope
                ? 'Ver descoberta consolidada'
                : 'Ver consulta regional externa',
            _regionalScope
                ? 'View consolidated discovery'
                : 'View external regional query',
          ),
        ),
      ),
      if (_regionalScope)
        Text(
          context.mapText(
            'Lote regional de atÃƒÂ© $_externalRadius m; pode ser limitado pelo provedor. Filtros e priorizaÃƒÂ§ÃƒÂ£o valem neste lote, sem contagem global da cidade.',
            'Regional batch within $_externalRadius m; may be provider-limited. Filters and prioritization apply to this batch, without a city-wide total.',
          ),
        ),
      Text(
        context.mapText(
          '$_visiblePlaceCount locais carregados nesta visualizaÃƒÂ§ÃƒÂ£o',
          '$_visiblePlaceCount loaded places in this view',
        ),
      ),
      if (!_unifiedLoaded) CatalogStatus(controller: _catalog, compact: true),
      if (_unifiedLoaded && !_regionalScope)
        Text(
          context.mapText(
            '${_internalLocals.length} / $_internalCount da descoberta consolidada. OSM: $_osmCoverageLabel.',
            '${_internalLocals.length} / $_internalCount consolidated results. OSM: $_osmCoverageLabel.',
          ),
        ),
      if (_unifiedLoaded && _discoveryScope['limited'] == true)
        Text(
          context.mapText(
            'Recorte limitado no servidor; esta contagem nÃƒÂ£o representa toda a cidade. Refine a ÃƒÂ¡rea ou os filtros.',
            'Server scope limit reached; this count does not cover the whole city. Refine area or filters.',
          ),
        ),
      if (_filterState.filters.ordering == 'proximity' &&
          _internalQuery?.origin == null)
        Text(
          context.mapText(
            'Sem origem vÃƒÂ¡lida: desempate por nome.',
            'No valid origin: name is used for tie-breaking.',
          ),
        ),
      if (_discoveryNeedsRefresh)
        TextButton(
          key: const ValueKey('refresh-discovery-after-contribution'),
          onPressed: () => _fetchEstablishments(),
          child: Text(
            context.mapText(
              'InformaÃƒÂ§ÃƒÂµes atualizadas. Atualizar a ordem da busca',
              'Information updated. Refresh search ordering',
            ),
          ),
        ),
      if (_discoveryRestartRequired)
        TextButton(
          key: const ValueKey('restart-discovery'),
          onPressed: () => _fetchEstablishments(),
          child: Text(
            context.mapText(
              'As informaÃƒÂ§ÃƒÂµes mudaram. Reiniciar busca',
              'Information changed. Restart search',
            ),
          ),
        ),
      TextButton(
        onPressed: () => setState(() => _discoveryDetails = !_discoveryDetails),
        child: Text(
          context.mapText(
            _discoveryDetails
                ? 'Ocultar alcance dos resultados'
                : 'Entender resultados',
            _discoveryDetails ? 'Hide result scope' : 'Understand results',
          ),
        ),
      ),
      if (_discoveryDetails) ...[
        Text(
          context.mapText(
            'Descoberta persistente: ${_internalLocals.length} / $_internalCount carregados da consulta atual.',
            'AcessoJÃƒÂ¡: ${_internalLocals.length} / $_internalCount loaded from the current query.',
          ),
        ),
        Text(
          context.mapText(
            'Carregados sem coordenadas: $_missingCoordinateCount. Consulte a lista de pesquisa.',
            'Loaded without coordinates: $_missingCoordinateCount. Open the search list.',
          ),
        ),
        Text(
          context.mapText(
            'Consulta regional externa separada: ${_externalLocals.length}; raio $_externalRadius m. NÃƒÂ£o compÃƒÂµe o total consolidado.',
            'External places loaded: ${_externalLocals.length}; queried radius: $_externalRadius m. This batch may be limited.',
          ),
        ),
        if (_areaMoved)
          TextButton(
            key: const ValueKey('map-search-visible-area'),
            onPressed: () => _searchVisibleArea(),
            child: Text(
              context.mapText(
                'Buscar locais externos nesta ?rea',
                'Search external places in this area',
              ),
            ),
          ),
      ],
      if (_isLoadingExternal)
        Text(
          context.mapText(
            'Buscando locais externos\u2026',
            'Loading external places\u2026',
          ),
        ),
      if (_localsLoadFailed)
        Semantics(
          liveRegion: true,
          child: Text(
            context.mapText(
              'N\u00e3o foi poss\u00edvel atualizar os locais do AcessoJ\u00e1. Abra a pesquisa para tentar novamente.',
              'Could not refresh AcessoJ\u00e1 places. Open search to retry.',
            ),
          ),
        ),
      if (_externalError != null)
        Semantics(liveRegion: true, child: Text(_externalError!)),
      if (_locationMessage != null)
        Semantics(liveRegion: true, child: Text(_locationMessage!)),
      if (!_hasLocation && _locationMessage == null)
        Text(
          context.routeText(
            'AnÃƒÂ¡polis ÃƒÂ© o centro de referÃƒÂªncia. Sua localizaÃƒÂ§ÃƒÂ£o ainda nÃƒÂ£o foi solicitada.',
            'AnÃƒÂ¡polis is the reference center. Your location has not been requested yet.',
          ),
        ),
      if (_externalTruncated)
        Text(
          context.accessibilityText(
            'Resultados limitados antes dos filtros. Aproxime o mapa ou busque outra ÃƒÂ¡rea.',
            'Results are limited before filtering. Zoom in or search another area.',
          ),
        ),
      if (!_isLoadingLocals &&
          !_localsLoadFailed &&
          !_isLoadingExternal &&
          _externalError == null &&
          _matchingLocals.isEmpty)
        Text(
          context.accessibilityText(
            'Nenhum local corresponde aos dados e filtros atuais. Isso nÃƒÂ£o comprova ausÃƒÂªncia de recursos.',
            'No place matches the available data and current filters. This does not prove features are absent.',
          ),
        ),
      if (_internalBounds != null)
        Text(
          context.mapText(
            'ÃƒÂrea pesquisada ativa; sem coordenadas ficam fora da consulta.',
            'Searched area active; places without coordinates are outside this query.',
          ),
        ),
      if (_internalBounds != null)
        TextButton(
          key: const ValueKey('status-remove-search-area'),
          onPressed: _removeSearchArea,
          child: Text(
            context.mapText(
              'Remover ÃƒÂ¡rea pesquisada',
              'Remove searched area',
            ),
          ),
        ),
      if (_externalDiscovery.usable &&
          (_externalDiscovery.stale || _externalError != null))
        Text(
          context.mapText(
                'Mostrando dados externos anteriores; \u00faltima obten\u00e7\u00e3o: ',
                'Showing earlier external data; last fetched: ',
              ) +
              _externalObtainedTime,
        ),
      if (!_externalDiscovery.canRetry && _externalDiscovery.waitSeconds > 0)
        Text(
          context.mapText(
            'Nova tentativa a partir de ${_formatDiscoveryTime(_externalDiscovery.retryUntil!)}.',
            'Retry available after ${_formatDiscoveryTime(_externalDiscovery.retryUntil!)}.',
          ),
        ),
      // Os filtros ativos jÃƒÂ¡ aparecem no topo da folha de busca.
      Wrap(
        spacing: 8,
        children: [
          TextButton(
            key: const ValueKey('map-refresh-external'),
            onPressed: _isLoadingExternal || !_externalDiscovery.canRetry
                ? null
                : () => _fetchExternalPlaces(_externalCenter, force: true),
            child: Text(
              _externalError != null
                  ? context.mapText(
                      'Tentar fonte externa novamente',
                      'Retry external source',
                    )
                  : context.mapText(
                      'Atualizar ÃƒÂ¡rea consultada',
                      'Refresh searched area',
                    ),
            ),
          ),
          if (!_isLoadingLocals &&
              !_isLoadingExternal &&
              _matchingLocals.isEmpty &&
              !_filterState.filters.active)
            TextButton(
              onPressed: _clearFilters,
              child: Text(
                context.accessibilityText('Limpar filtros', 'Clear filters'),
              ),
            ),
        ],
      ),
    ],
  );
}
