import '../services/current_position.dart';
import '../widgets/load_error.dart';
import '../widgets/accessibility_panel.dart';
import '../app_preferences.dart';
import '../navigation.dart';
import '../widgets/safe_state.dart';
import '../l10n/strings.dart';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'own_reports_screen.dart';
import 'notifications_screen.dart';
import '../widgets/notification_bell.dart';
import '../services/app_http.dart';
import '../media/media_cache.dart';

import '../app_theme.dart';
import '../config.dart';
import 'ajuda_screen.dart';
import 'configuracoes_gerais_screen.dart';
import 'informacoes_pessoais_screen.dart';
import 'personal_data_screen.dart';
import '../l10n/account_strings.dart';
import 'saved_places_screen.dart';
import 'rights_screen.dart';
import 'accessibility_preferences_screen.dart';
import 'route_history_screen.dart';
import '../l10n/accessibility_strings.dart';

class SettingsScreen extends StatefulWidget {
  final String userName;
  final RouteRequestHandler? onRouteRequested;
  const SettingsScreen({
    super.key,
    required this.userName,
    this.onRouteRequested,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends SafeState<SettingsScreen> {
  String _nomeCompleto = '';
  String _unit = 'KM';
  String _fotoPerfil = '';
  bool _isLoading = true;
  bool _loadFailed = false;

  @override
  void initState() {
    super.initState();
    AppHttp.sessionRevision.addListener(_sessionChanged);
    MediaSessionCache.avatarChanged.addListener(_loadProfile);
    _loadProfile();
  }

  int _profileGeneration = 0;
  @override
  void dispose() {
    _profileGeneration++;
    AppHttp.sessionRevision.removeListener(_sessionChanged);
    MediaSessionCache.avatarChanged.removeListener(_loadProfile);
    super.dispose();
  }

  void _sessionChanged() {
    _profileGeneration++;
    setState(() {
      _fotoPerfil = '';
      _nomeCompleto = '';
      _isLoading = false;
      _loadFailed = true;
    });
  }

  Future<void> _loadProfile() async {
    final generation = ++_profileGeneration,
        session = AppHttp.sessionRevision.value;
    setState(() {
      _isLoading = true;
      _loadFailed = false;
    });
    try {
      final uri = Uri.parse(
        '${Config.baseUrl}/api/usuarios/perfil/?nome=${Uri.encodeComponent(widget.userName)}',
      );
      final resp = await AppHttp.get(uri);
      if (!mounted ||
          generation != _profileGeneration ||
          session != AppHttp.sessionRevision.value) {
        return;
      }
      if (resp.statusCode == 200) {
        final data = json.decode(utf8.decode(resp.bodyBytes));
        setState(() {
          _nomeCompleto = (data['nome_completo'] ?? '').toString().isNotEmpty
              ? data['nome_completo']
              : widget.userName;
          _fotoPerfil = (data['foto_perfil'] ?? '').toString();
          _unit = data['unidade_distancia'] ?? 'KM';
          PositionScope.read(context)?.unit = _unit;
        });
      } else {
        _loadFailed = true;
      }
    } catch (_) {
      _loadFailed = true;
    }

    setState(() => _isLoading = false);
  }

  ImageProvider? _avatarImage() => MediaSessionCache.legacyAvatar(_fotoPerfil);

  void _navigateTo(Widget screen) async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => screen),
    );
    if (!mounted) return;
    if (result is PlaceRouteRequest ||
        screen is RouteHistoryScreen && routePlace(result) != null) {
      await dispatchRouteRequest(
        context,
        result is PlaceRouteRequest
            ? result.through(RouteEntrySource.settings)
            : PlaceRouteRequest(
                routePlace(result)!,
              ).through(RouteEntrySource.settings),
        widget.onRouteRequested,
      );
      return;
    }
    _loadProfile();
  }

  Widget _buildBackButton() {
    final colors = AppColors.of(context);

    return Semantics(
      button: true,
      label: context.l10n.back,
      child: InkWell(
        onTap: () => Navigator.pop(context),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: colors.primarySoft,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(
            Icons.arrow_back_rounded,
            color: colors.primaryDark,
            size: 21,
          ),
        ),
      ),
    );
  }

  Widget _buildProfileHeader() {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final avatarImage = _avatarImage();
    final displayName = _nomeCompleto.isNotEmpty
        ? _nomeCompleto
        : widget.userName;
    final headerBackground = isDark ? colors.primarySoft : colors.primaryDark;
    final headerText = isDark ? colors.primaryDark : colors.onPrimary;
    final headerMuted = headerText;

    return Semantics(
      button: true,
      label: context.l10n.profileOf(displayName),
      child: InkWell(
        onTap: () =>
            _navigateTo(InformacoesPessoaisScreen(userName: widget.userName)),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: headerBackground,
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: colors.shadow,
                blurRadius: 18,
                offset: const Offset(0, 7),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: colors.surface.withValues(alpha: 0.9),
                  shape: BoxShape.circle,
                ),
                child: CircleAvatar(
                  radius: 34,
                  backgroundColor: colors.primarySoft,
                  backgroundImage: avatarImage,
                  child: avatarImage == null
                      ? Icon(
                          Icons.person_outline_rounded,
                          color: colors.primaryDark,
                          size: 36,
                        )
                      : null,
                ),
              ),
              const SizedBox(width: 15),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.l10n.yourAccount,
                      style: TextStyle(
                        color: headerMuted,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      displayName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: headerText,
                        fontSize: 19,
                        height: 1.2,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      context.l10n.editProfileHint,
                      style: TextStyle(
                        color: headerMuted,
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.arrow_forward_ios_rounded,
                color: headerMuted,
                size: 17,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _menuTile({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    String? description,
  }) {
    final colors = AppColors.of(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Semantics(
        button: true,
        label: description == null ? label : '$label. $description',
        child: Material(
          color: colors.surface,
          borderRadius: BorderRadius.circular(17),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(17),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(17),
                border: Border.all(color: colors.border),
                boxShadow: [
                  BoxShadow(
                    color: colors.shadow,
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: colors.primarySoft,
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Icon(icon, color: colors.primaryDark, size: 23),
                  ),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          style: TextStyle(
                            color: colors.text,
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (description != null) ...[
                          const SizedBox(height: 3),
                          Text(
                            description,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colors.muted,
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: colors.muted,
                    size: 23,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLogoutButton() {
    final colors = AppColors.of(context);

    return Semantics(
      button: true,
      label: context.l10n.signOutAccount,
      child: SizedBox(
        width: double.infinity,
        height: 50,
        child: OutlinedButton.icon(
          onPressed: () {
            // Preserved existing logout navigation behavior.
            logOut(context);
          },
          icon: const Icon(Icons.logout_rounded, size: 19),
          label: Text(
            context.l10n.signOut,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
          ),
          style: OutlinedButton.styleFrom(
            foregroundColor: colors.danger,
            side: BorderSide(color: colors.danger),
            backgroundColor: colors.dangerSoft,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(15),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLoadingState() {
    final colors = AppColors.of(context);

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(
            valueColor: AlwaysStoppedAnimation<Color>(colors.primary),
          ),
          const SizedBox(height: 14),
          Text(
            context.l10n.loadingProfile,
            style: TextStyle(
              color: colors.muted,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Scaffold(
      backgroundColor: colors.pageBackground,
      appBar: AppBar(
        actions: [
          NotificationBell(onRouteRequested: widget.onRouteRequested),
          // Com o botão flutuante visível, este atalho seria repetido.
          if (PreferencesScope.maybeOf(context)?.showAccessibilityButton ==
              false)
            IconButton(
              key: const ValueKey('settings-reading-open'),
              tooltip: context.l10n.readingOpen,
              onPressed: () => showAccessibilityPanel(context),
              icon: const Icon(Icons.accessibility_new),
            ),
        ],
        backgroundColor: colors.pageBackground,
        elevation: 0,
        automaticallyImplyLeading: false,
        centerTitle: true,
        toolbarHeight:
            (MediaQuery.textScalerOf(context).scale(19) *
                        (Theme.of(context).appBarTheme.titleTextStyle?.height ??
                            1.2) +
                    16)
                .clamp(70.0, double.infinity),
        leadingWidth: 72,
        leading: Padding(
          padding: const EdgeInsets.only(left: 12),
          child: Center(child: _buildBackButton()),
        ),
        title: Text(
          context.l10n.menu,
          style: TextStyle(
            color: colors.text,
            fontSize: 19,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      body: SafeArea(
        top: false,
        child: _loadFailed
            ? LoadError(onRetry: _loadProfile)
            : _isLoading
            ? _buildLoadingState()
            : LayoutBuilder(
                builder: (context, constraints) {
                  final horizontalPadding = constraints.maxWidth < 360
                      ? 16.0
                      : 24.0;

                  return Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 560),
                      child: SingleChildScrollView(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: EdgeInsets.fromLTRB(
                          horizontalPadding,
                          8,
                          horizontalPadding,
                          24,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const ReadingSettingsEntry(),
                            _buildProfileHeader(),
                            const SizedBox(height: 24),
                            Text(
                              context.l10n.manageAccount,
                              style: TextStyle(
                                color: colors.text,
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 12),
                            _menuTile(
                              icon: Icons.accessibility_new,
                              label: context.preferencesTitle,
                              description: context.accessibilityText(
                                'Recursos importantes para minha busca',
                                'Features important to my search',
                              ),
                              onTap: () => _navigateTo(
                                const AccessibilityPreferencesScreen(),
                              ),
                            ),
                            _menuTile(
                              icon: Icons.settings_outlined,
                              label: context.l10n.generalSettings,
                              description: context.l10n.settingsDescription,
                              onTap: () => _navigateTo(
                                ConfiguracoesGeraisScreen(
                                  userName: widget.userName,
                                ),
                              ),
                            ),
                            _menuTile(
                              icon: Icons.history_rounded,
                              label: context.l10n.routeHistoryTitle,
                              description: context.l10n.routeHistoryHint,
                              onTap: () => _navigateTo(
                                RouteHistoryScreen(
                                  onRouteRequested:
                                      widget.onRouteRequested == null
                                      ? null
                                      : (request) => widget.onRouteRequested!(
                                          request.through(
                                            RouteEntrySource.settings,
                                          ),
                                        ),
                                ),
                              ),
                            ),
                            _menuTile(
                              icon: Icons.bookmark_border_rounded,
                              label: context.l10n.savedPlacesTitle,
                              description: context.l10n.savedDescription,
                              onTap: () => _navigateTo(
                                SavedPlacesScreen(
                                  userName: widget.userName,
                                  unidadeDistancia: _unit,
                                  onRouteRequested:
                                      widget.onRouteRequested == null
                                      ? null
                                      : (request) => widget.onRouteRequested!(
                                          request.through(
                                            RouteEntrySource.settings,
                                          ),
                                        ),
                                ),
                              ),
                            ),
                            _menuTile(
                              icon: Icons.flag_outlined,
                              label: accountText(
                                context,
                                'Denúncias e revisões',
                                'Reports and revisions',
                              ),
                              description: accountText(
                                context,
                                'Meus protocolos e orientações recebidas',
                                'My protocols and received guidance',
                              ),
                              onTap: () =>
                                  _navigateTo(const OwnReportsScreen()),
                            ),
                            _menuTile(
                              icon: Icons.notifications_outlined,
                              label: notificationText(
                                context,
                                'Notificações',
                                'Notifications',
                              ),
                              description: notificationText(
                                context,
                                'Avisos privados e preferências',
                                'Private notices and preferences',
                              ),
                              onTap: () => _navigateTo(
                                NotificationsScreen(
                                  onRouteRequested: widget.onRouteRequested,
                                ),
                              ),
                            ),
                            _menuTile(
                              icon: Icons.lock_outline_rounded,
                              label: accountText(
                                context,
                                'Privacidade e meus dados',
                                'Privacy and my data',
                              ),
                              description: context.l10n.privacyDescription,
                              onTap: () => _navigateTo(
                                PersonalDataScreen(userName: widget.userName),
                              ),
                            ),
                            _menuTile(
                              icon: Icons.person_outline_rounded,
                              label: context.l10n.personalInformation,
                              description: context.l10n.personalDescription,
                              onTap: () => _navigateTo(
                                InformacoesPessoaisScreen(
                                  userName: widget.userName,
                                ),
                              ),
                            ),
                            _menuTile(
                              icon: Icons.balance_rounded,
                              label: context.l10n.rightsTitle,
                              description: context.l10n.rightsDescription,
                              onTap: () => Navigator.of(
                                context,
                              ).push(RightsScreen.route()),
                            ),
                            _menuTile(
                              icon: Icons.help_outline_rounded,
                              label: context.l10n.help,
                              description: context.l10n.helpDescription,
                              onTap: () => _navigateTo(const AjudaScreen()),
                            ),
                            const SizedBox(height: 14),
                            _buildLogoutButton(),
                            const SizedBox(height: 8),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }
}
