import 'package:flutter/material.dart';

import '../l10n/map_strings.dart';
import '../models/map_place.dart';
import '../models/accessibility_compatibility.dart';
import '../navigation.dart';
import '../services/app_http.dart';
import '../services/favorites_service.dart';
import '../services/visit_plans_service.dart';
import '../services/places_service.dart';
import '../widgets/visit_criteria_dialog.dart';
import '../widgets/visit_compatibility_details.dart';
import '../widgets/personal_save_dialog.dart';
import '../services/personal_lists_service.dart';
import 'login_screen.dart';
import '../widgets/external_place_registration.dart';

class VisitPlanScreen extends StatefulWidget {
  const VisitPlanScreen({
    super.key,
    required this.place,
    this.onRouteRequested,
  });
  final MapPlace place;
  final RouteRequestHandler? onRouteRequested;
  @override
  State<VisitPlanScreen> createState() => _VisitPlanScreenState();
}

class _VisitPlanScreenState extends State<VisitPlanScreen> {
  int _session = AppHttp.sessionRevision.value;
  bool _loggingIn = false;
  late MapPlace _place = widget.place;
  Map<String, dynamic>? _plan;
  DateTime? _date;
  TimeOfDay? _time;
  VisitCriteria _criteria = (VisitSource.temporary, <String>{}, <String>{});
  List<Map<String, dynamic>> _items = [];
  bool _busy = false, _failed = false, _loaded = false;
  String _note = '';
  bool _stale = false;
  bool get _valid => _session == AppHttp.sessionRevision.value;
  String t(String pt, String en) => context.mapText(pt, en);

  @override
  void initState() {
    super.initState();
    AppHttp.sessionRevision.addListener(_changed);
    _load();
  }

  void _changed() {
    if (_loggingIn) return;
    if (mounted) {
      setState(() {
        _plan = null;
        _items = [];
      });
    }
  }

  @override
  void dispose() {
    AppHttp.sessionRevision.removeListener(_changed);
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      final local = _place.internalId;
      if (local != null) {
        try {
          final fresh = await const PlacesService().fetchPlace(local);
          if (!mounted || !_valid) return;
          _place = MapPlace.internal(fresh);
          _stale = false;
        } catch (_) { _stale = true; }
      }
      if (local != null && AppHttp.authenticated) {
        final personal = await const PersonalListsService().state(
          local,
          session: _session,
        );
        if (!mounted || !_valid) return;
        _note = personal?.note ?? '';
        final raw = await VisitPlansService.request(_session, local: local);
        final rows = raw is List ? raw : raw['results'] as List;
        if (!_valid || !mounted) return;
        if (rows.isNotEmpty) {
          _plan = Map<String, dynamic>.from(rows.first as Map);
          _date = DateTime.tryParse(_plan!['data'] ?? '');
          final parts = (_plan!['horario'] as String?)?.split(':');
          _time = parts == null
              ? null
              : TimeOfDay(
                  hour: int.parse(parts[0]),
                  minute: int.parse(parts[1]),
                );
          _criteria = (
            VisitSource.values.firstWhere(
              (v) => v.name == _plan!['origem'],
              orElse: () => VisitSource.temporary,
            ),
            Set<String>.from(_plan!['recursos']),
            Set<String>.from(_plan!['essenciais']),
          );
          _items = (_plan!['checklist'] as List)
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();
        }
      }
      _loaded = true;
    } catch (_) {
      _failed = true;
    } finally {
      if (mounted && _valid) setState(() => _busy = false);
    }
  }

  Future<void> _save({String state = 'active', bool remove = false}) async {
    if (_busy || !_valid) return;
    if (!AppHttp.authenticated) {
      _loggingIn = true;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) =>
              LoginScreen(onLoginSuccess: (c, user) => Navigator.pop(c, true)),
        ),
      );
      _loggingIn = false;
      if (!mounted) return;
      if (!AppHttp.authenticated) {
        setState(() {});
        return;
      }
      _session = AppHttp.sessionRevision.value;
      if (_place.internalId != null) {
        try {
          final fresh = await const PlacesService().fetchPlace(
            _place.internalId!,
          );
          if (!mounted || !_valid) return;
          _place = MapPlace.internal(fresh);
        } catch (_) {
          if (mounted) setState(() => _loaded = false);
          return;
        }
      }
      if (!mounted || !_valid) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(t('Revisar planejamento', 'Review plan')),
          content: Text(
            t(
              'Salvar este rascunho na conta que acabou de entrar? Nenhum dado foi salvo ainda.',
              'Save this draft to the account you just signed into? Nothing has been saved yet.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(t('Agora não', 'Not now')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(t('Confirmar', 'Confirm')),
            ),
          ],
        ),
      );
      if (!mounted || !_valid || confirmed != true) return;
    }
    if (_place.internalId == null) {
      final linked = await Navigator.push<Map<String, dynamic>>(
        context,
        MaterialPageRoute(
          builder: (_) =>
              ExternalPlaceRegistration(place: _place.data, userName: ''),
        ),
      );
      if (!mounted || !_valid || linked == null) return;
      setState(() => _place = MapPlace.internal(linked));
    }
    if (!AppHttp.authenticated || _place.internalId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            t(
              'Entre na conta e vincule o local explicitamente para salvar. O plano continua temporário.',
              'Sign in and explicitly link the place to save. This plan remains temporary.',
            ),
          ),
        ),
      );
      return;
    }
    if (!_loaded) return;
    if (remove &&
        await showDialog<bool>(
              context: context,
              builder: (c) => AlertDialog(
                title: Text(t('Remover plano?', 'Remove plan?')),
                content: Text(
                  t(
                    'Favoritos, listas e nota pessoal serão preservados.',
                    'Favorites, lists and personal note will be preserved.',
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(c, false),
                    child: Text(t('Voltar', 'Back')),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(c, true),
                    child: Text(t('Remover', 'Remove')),
                  ),
                ],
              ),
            ) !=
            true) {
      return;
    }
    setState(() => _busy = true);
    try {
      final id = _plan?['id'] as int?;
      final data = <String, dynamic>{
        if (id == null) 'local': _place.internalId,
        if (id != null) 'revisao': _plan!['revisao'],
        if (!remove) ...{
          'data': _date?.toIso8601String().split('T').first,
          'horario': _time == null
              ? null
              : '${_time!.hour.toString().padLeft(2, '0')}:${_time!.minute.toString().padLeft(2, '0')}:00',
          'recursos': _criteria.$2.toList(),
          'essenciais': _criteria.$3.toList(),
          'origem': _criteria.$1.name,
          'checklist': _items,
          'estado': state,
        },
      };
      final result = await VisitPlansService.request(
        _session,
        method: remove
            ? 'DELETE'
            : id == null
            ? 'POST'
            : 'PATCH',
        id: id,
        data: data,
      );
      if (!mounted || !_valid) return;
      if (remove || state != 'active') {
        Navigator.pop(context);
        return;
      }
      setState(() => _plan = Map<String, dynamic>.from(result as Map));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(t('Planejamento salvo.', 'Plan saved.'))),
      );
    } catch (e) {
      if (!mounted || !_valid) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e is FavoriteException && e.status == 409
                ? t(
                    'Conflito: o plano mudou. Seu rascunho foi preservado; reabra para comparar.',
                    'Conflict: the plan changed. Your draft was preserved; reopen to compare.',
                  )
                : t(
                    'Não foi possível salvar. Tente novamente.',
                    'Unable to save. Try again.',
                  ),
          ),
        ),
      );
    } finally {
      if (mounted && _valid) setState(() => _busy = false);
    }
  }

  Future<void> _add() async {
    final controller = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t('Item pessoal', 'Personal item')),
        content: TextField(
          controller: controller,
          maxLength: 240,
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: Text(t('Cancelar', 'Cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, controller.text.trim()),
            child: Text(t('Adicionar', 'Add')),
          ),
        ],
      ),
    );
    if (mounted &&
        _valid &&
        text != null &&
        text.isNotEmpty &&
        _items.length < 40) {
      setState(() => _items.add({'texto': text, 'feito': false}));
    }
  }

  @override
  Widget build(BuildContext context) {
    final compatibility = AccessibilityCompatibility.forPlace(
      _place,
      _criteria.$2,
      essential: _criteria.$3,
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(t('Planejar visita', 'Plan a visit')),
        actions: [
          if (_plan != null && _valid)
            PopupMenuButton<String>(
              onSelected: (v) => _save(state: v, remove: v == 'remove'),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'completed',
                  child: Text(t('Concluir plano', 'Complete plan')),
                ),
                PopupMenuItem(
                  value: 'cancelled',
                  child: Text(t('Cancelar plano', 'Cancel plan')),
                ),
                PopupMenuItem(
                  value: 'remove',
                  child: Text(t('Remover plano', 'Remove plan')),
                ),
              ],
            ),
        ],
      ),
      body: !_valid
          ? Center(
              child: Text(
                t(
                  'A sessão mudou. Reabra o planejamento.',
                  'Session changed. Reopen the plan.',
                ),
              ),
            )
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Text(
                      _place.name,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    Text(_place.categoryLabel),
                    if (_place.address.isNotEmpty) Text(_place.address),
                    if (_busy) const LinearProgressIndicator(),
                    if (_failed)
                      TextButton(
                        onPressed: _busy ? null : _load,
                        child: Text(
                          t(
                            'Falha ao carregar. Tentar novamente',
                            'Loading failed. Retry',
                          ),
                        ),
                      ),
                    const SizedBox(height: 16),
                    Text(
                      t('Quando visitar', 'When to visit'),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        TextButton.icon(
                          icon: const Icon(Icons.calendar_today_outlined),
                          label: Text(
                            _date == null
                                ? t('Data opcional', 'Optional date')
                                : MaterialLocalizations.of(
                                    context,
                                  ).formatMediumDate(_date!),
                          ),
                          onPressed: () async {
                            final value = await showDatePicker(
                              context: context,
                              initialDate: _date ?? DateTime.now(),
                              firstDate: DateTime(2000),
                              lastDate: DateTime(2100),
                            );
                            if (mounted && _valid && value != null) {
                              setState(() => _date = value);
                            }
                          },
                        ),
                        TextButton.icon(
                          icon: const Icon(Icons.schedule),
                          label: Text(
                            _time?.format(context) ??
                                t('Horário opcional', 'Optional time'),
                          ),
                          onPressed: () async {
                            final value = await showTimePicker(
                              context: context,
                              initialTime: _time ?? TimeOfDay.now(),
                            );
                            if (mounted && _valid && value != null) {
                              setState(() => _time = value);
                            }
                          },
                        ),
                        TextButton(
                          onPressed: () => setState(() {
                            _date = null;
                            _time = null;
                          }),
                          child: Text(t('Sem data definida', 'No date set')),
                        ),
                      ],
                    ),
                    Text(
                      t('Antes de ir', 'Before you go'),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    if (_stale) Text(t('Informações anteriores: não foi possível atualizar. Confirme antes de ir.', 'Previous information: unable to refresh. Confirm before you go.')),
                    TextButton(
                      onPressed: () async {
                        final value = await showDialog<VisitCriteria>(
                          context: context,
                          builder: (_) => VisitCriteriaDialog(
                            categorized: true,
                            initial: _criteria,
                            search: const {},
                          ),
                        );
                        if (mounted && _valid && value != null) {
                          setState(() => _criteria = value);
                        }
                      },
                      child: Text(
                        t(
                          'Escolher recursos e essenciais',
                          'Choose resources and essentials',
                        ),
                      ),
                    ),
                    if (compatibility.items.any(
                      (e) =>
                          e.essential && e.state != CompatibilityState.present,
                    ))
                      Text(
                        t(
                          'Há recursos essenciais a confirmar antes da visita.',
                          'Essential resources need confirmation before your visit.',
                        ),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    VisitCompatibilityDetails(
                      essentialFirst: true,
                      place: _place,
                      result: compatibility,
                      source: _criteria.$1,
                    ),
                    Text(
                      t('Meu checklist', 'My checklist'),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(
                      '${_items.where((e) => e['feito'] == true).length}/${_items.length}',
                    ),
                    Text(
                      t(
                        'Organização privada: marcar itens não confirma acessibilidade nem registra visita.',
                        'Private organization: checking items does not confirm accessibility or record a visit.',
                      ),
                    ),
                    for (final item in _items)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(item['texto'] as String),
                        value: item['feito'] == true,
                        onChanged: (v) =>
                            setState(() => item['feito'] = v == true),
                      ),
                    TextButton(
                      onPressed: _items.length < 40 ? _add : null,
                      child: Text(
                        t('Adicionar item pessoal', 'Add personal item'),
                      ),
                    ),
                    TextButton(
                      onPressed: () => setState(() {
                        for (final pair in [
                          (
                            'Confirmar horário de funcionamento',
                            'Confirm opening hours',
                          ),
                          (
                            'Consultar entrada acessível',
                            'Check accessible entrance',
                          ),
                          (
                            'Verificar informações do banheiro',
                            'Check restroom information',
                          ),
                          ('Confirmar atendimento', 'Confirm service'),
                        ]) {
                          final text = t(pair.$1, pair.$2);
                          if (_items.length < 40 &&
                              !_items.any((e) => e['texto'] == text)) {
                            _items.add({'texto': text, 'feito': false});
                          }
                        }
                      }),
                      child: Text(t('Adicionar sugestões', 'Add suggestions')),
                    ),
                    Text(
                      t('Minha anotação', 'My note'),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(
                      _note.isEmpty
                          ? t('Sem anotação pessoal.', 'No personal note.')
                          : _note,
                    ),
                    Text(
                      t(
                        'A edição altera a nota privada compartilhada com Meus lugares. O checklist permanece separado.',
                        'Editing changes the private note shared with My places. The checklist stays separate.',
                      ),
                    ),
                    TextButton(
                      onPressed:
                          AppHttp.authenticated && _place.internalId != null
                          ? () async {
                              await showPersonalSaveDialog(
                                context,
                                _place.internalId!,
                                placeName: _place.name,
                              );
                              if (!mounted || !_valid) return;
                              final state = await const PersonalListsService()
                                  .state(_place.internalId!, session: _session);
                              if (mounted && _valid) {
                                setState(() => _note = state?.note ?? '');
                              }
                            }
                          : null,
                      child: Text(
                        t(
                          'Editar nota e estado pessoal',
                          'Edit note and personal status',
                        ),
                      ),
                    ),
                    FilledButton(
                      onPressed: _busy || !_loaded ? null : () => _save(),
                      child: Text(t('Salvar planejamento', 'Save plan')),
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.route_outlined),
                      label: Text(t('Traçar rota', 'Get directions')),
                      onPressed: _place.hasCoordinates
                          ? () async {
                              await dispatchRouteRequest(
                                context,
                                PlaceRouteRequest({
                                  ..._place.data,
                                  'latitude': _place.latitude,
                                  'longitude': _place.longitude,
                                }),
                                widget.onRouteRequested,
                              );
                              if (mounted &&
                                  _valid &&
                                  _place.internalId != null) {
                                try {
                                  final fresh = await const PlacesService()
                                      .fetchPlace(_place.internalId!);
                                  if (mounted && _valid) {
                                    setState(
                                      () => _place = MapPlace.internal(fresh),
                                    );
                                  }
                                } catch (_) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          t(
                                            'Informações anteriores: atualização indisponível.',
                                            'Previous information: refresh unavailable.',
                                          ),
                                        ),
                                      ),
                                    );
                                  }
                                }
                              }
                            }
                          : null,
                    ),
                    if (!_place.hasCoordinates)
                      Text(
                        t(
                          'Sem coordenadas: a rota está indisponível, mas você pode continuar planejando.',
                          'No coordinates: directions are unavailable, but you can keep planning.',
                        ),
                      ),
                  ],
                ),
              ),
            ),
    );
  }
}
