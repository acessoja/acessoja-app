import 'widgets/offline_notice.dart';
import 'services/offline_contributions.dart';
import 'services/network_hint.dart';
import 'services/offline_status.dart';
import 'services/comparison_controller.dart';
import 'widgets/comparison_selection.dart';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'screens/session_gate.dart';
import 'screens/public_place_screen.dart';
import 'services/public_link_observer.dart';

import 'package:shared_preferences/shared_preferences.dart';

import 'app_preferences.dart';
import 'reading_presentation.dart';
import 'widgets/accessibility_host.dart';
import 'l10n/generated/app_localizations.dart';

import 'app_theme.dart';
import 'services/favorites_controller.dart';
import 'services/current_position.dart';
import 'services/app_http.dart';
import 'widgets/favorites_scope.dart';
import 'screens/login_screen.dart'; // Certifique-se de que o caminho está correto
import 'screens/place_detail_screen.dart';
import 'screens/onboarding_screen.dart';
import 'screens/password_recovery_screen.dart';
import 'services/account_service.dart';
import 'services/card127_performance_probe.dart';

Future<void> main() async {
  Card127PerformanceProbe.mark('app_bootstrap_start', once: true);
  WidgetsFlutterBinding.ensureInitialized();

  final preferencesStarted = Stopwatch()..start();
  final preferences = AppPreferences(await SharedPreferences.getInstance());
  Card127PerformanceProbe.duration(
    'app_preferences_restore_end',
    preferencesStarted,
  );
  OfflineContributions.instance.start();
  watchOnline(() {
    OfflineStatus.instance.requestRetry();
    OfflineContributions.instance.sync();
  });
  runApp(
    MyApp(preferences: preferences, sessionBootstrap: AppHttp.restoreSession()),
  );
}

class MyApp extends StatefulWidget {
  const MyApp({
    super.key,
    required this.preferences,
    this.initialRoute,
    this.sessionBootstrap,
  });
  final AppPreferences preferences;
  final String? initialRoute;
  final Future<void>? sessionBootstrap;
  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  late final AppThemeController _themeController;
  final _comparison = ComparisonController();
  final _favorites = FavoritesController();
  final _position = CurrentPosition();
  final _navigator = GlobalKey<NavigatorState>();
  final _publicLinks = PublicLinkObserver();
  final _accessibilityRoutes = AccessibilityRouteObserver();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(_publicLinks);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Card127PerformanceProbe.mark('flutter_first_frame', once: true);
    });
    _themeController = AppThemeController(
      initialMode: widget.preferences.themeMode,
      onChanged: widget.preferences.setThemeMode,
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(_publicLinks);
    _comparison.dispose();
    _position.dispose();
    _favorites.dispose();
    _themeController.dispose();
    _accessibilityRoutes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: AppHttp.session,
      child: AnimatedBuilder(
        animation: Listenable.merge([_themeController, widget.preferences]),
        builder: (context, child) {
          return PositionScope(
            controller: _position,
            child: FavoritesScope(
              controller: _favorites,
              child: PreferencesScope(
                preferences: widget.preferences,
                child: AppThemeScope(
                  controller: _themeController,
                  child: MaterialApp(
                    debugShowCheckedModeBanner: false,
                    title: 'Acesso Já',
                    navigatorKey: _navigator,
                    navigatorObservers: [_accessibilityRoutes, _publicLinks],
                    theme: readingTheme(
                      AppThemes.light(),
                      widget.preferences.reading,
                    ),
                    darkTheme: readingTheme(
                      AppThemes.dark(),
                      widget.preferences.reading,
                    ),
                    highContrastTheme: readingTheme(
                      AppThemes.highContrast(Brightness.light),
                      widget.preferences.reading,
                    ),
                    highContrastDarkTheme: readingTheme(
                      AppThemes.highContrast(Brightness.dark),
                      widget.preferences.reading,
                    ),
                    themeMode: _themeController.themeMode,
                    locale: widget.preferences.locale,
                    supportedLocales: AppLocalizations.supportedLocales,
                    localizationsDelegates:
                        AppLocalizations.localizationsDelegates,
                    builder: (context, navigator) {
                      final media = MediaQuery.of(context);
                      final scaler = ReadingTextScaler(
                        media.textScaler,
                        widget.preferences.reading.textSize,
                      );
                      final theme = Theme.of(context);
                      return MediaQuery(
                        data: media.copyWith(
                          textScaler: ReadingTextScaler(
                            media.textScaler,
                            widget.preferences.reading.textSize,
                          ),
                        ),
                        child: Theme(
                          data: theme.copyWith(
                            appBarTheme: theme.appBarTheme.copyWith(
                              toolbarHeight:
                                  (scaler.scale(19) *
                                              widget
                                                  .preferences
                                                  .reading
                                                  .lineHeight +
                                          24)
                                      .clamp(56.0, double.infinity),
                            ),
                          ),
                          child: AccessibilityHost(
                            navigatorKey: _navigator,
                            preferences: widget.preferences,
                            observer: _accessibilityRoutes,
                            child: ComparisonScope(
                              controller: _comparison,
                              child: Column(
                                children: [
                                  const OfflineNotice(),
                                  Expanded(child: navigator!),
                                  ComparisonBar(
                                    controller: _comparison,
                                    navigator: _navigator,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                    initialRoute:
                        widget.initialRoute ??
                        (Uri.base.fragment.startsWith('/p/')
                            ? Uri.base.fragment
                            : Uri.base.path.startsWith('/p/')
                            ? Uri.base.path
                            : Uri.base.fragment.startsWith('/recuperar-senha')
                            ? Uri.base.fragment
                            : Uri.base.path.startsWith('/recuperar-senha')
                            ? Uri.base.path
                            : null),
                    onGenerateInitialRoutes: (name) {
                      if (name.startsWith('/p/')) {
                        return [
                          MaterialPageRoute<void>(
                            settings: RouteSettings(name: name),
                            builder: (_) => PublicPlaceScreen(route: name),
                          ),
                        ];
                      }
                      if (name.startsWith('/recuperar-senha')) {
                        final link = PasswordResetLink.fromRoute(name);
                        return [
                          MaterialPageRoute<void>(
                            settings: RouteSettings(name: name),
                            builder: (_) => PasswordRecoveryScreen(
                              link: link,
                              invalidLink: link == null,
                            ),
                          ),
                        ];
                      }
                      return [
                        MaterialPageRoute<void>(
                          settings: const RouteSettings(name: '/'),
                          builder: (_) => widget.preferences.hasSeenOnboarding
                              ? (widget.sessionBootstrap == null
                                    ? const LoginScreen()
                                    : SessionGate(
                                        bootstrap: widget.sessionBootstrap!,
                                      ))
                              : OnboardingScreen(
                                  preferences: widget.preferences,
                                ),
                        ),
                      ];
                    },
                    routes: {
                      '/login': (context) => const LoginScreen(),
                      '/': (context) => widget.preferences.hasSeenOnboarding
                          ? (widget.sessionBootstrap == null
                                ? const LoginScreen()
                                : SessionGate(
                                    bootstrap: widget.sessionBootstrap!,
                                  ))
                          : OnboardingScreen(preferences: widget.preferences),
                      // Legacy bookmarks return to the entry point instead of opening
                      // demo data with a fabricated account.
                      '/places': (context) => const LoginScreen(),
                    },
                    onGenerateRoute: (settings) {
                      if (settings.name?.startsWith('/p/') ?? false) {
                        return MaterialPageRoute<void>(
                          settings: settings,
                          builder: (_) =>
                              PublicPlaceScreen(route: settings.name!),
                        );
                      }
                      if (settings.name?.startsWith('/recuperar-senha') ??
                          false) {
                        final link = PasswordResetLink.fromRoute(
                          settings.name!,
                        );
                        return MaterialPageRoute<void>(
                          settings: settings,
                          builder: (_) => PasswordRecoveryScreen(
                            link: link,
                            invalidLink: link == null,
                          ),
                        );
                      }
                      if (settings.name == '/placeDetails') {
                        final args = settings.arguments;
                        final place = args is Map<String, dynamic>
                            ? args['place']
                            : null;
                        final user = args is Map<String, dynamic>
                            ? args['userName']
                            : null;
                        if (place is Map<String, dynamic> &&
                            place['id_local'] is int &&
                            user is String &&
                            user.isNotEmpty) {
                          return MaterialPageRoute(
                            builder: (context) =>
                                PlaceDetailScreen(place: place, userName: user),
                          );
                        } else {
                          return MaterialPageRoute(
                            builder: (context) => const LoginScreen(),
                          );
                        }
                      }
                      return null;
                    },
                    onUnknownRoute: (_) =>
                        MaterialPageRoute(builder: (_) => const LoginScreen()),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
