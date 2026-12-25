import 'package:flutter/material.dart';

import '../l10n/map_strings.dart';
import '../models/map_place.dart';
import '../navigation.dart';
import '../services/app_http.dart';
import '../services/places_service.dart';
import '../services/visit_plans_service.dart';
import 'visit_plan_screen.dart';

class VisitPlansScreen extends StatefulWidget {
  const VisitPlansScreen({super.key, this.onRouteRequested});
  final RouteRequestHandler? onRouteRequested;
  @override
  State<VisitPlansScreen> createState() => _VisitPlansScreenState();
}

class _VisitPlansScreenState extends State<VisitPlansScreen> {
  final _session = AppHttp.sessionRevision.value;
  List<dynamic> _rows = [];
  bool _busy = true, _failed = false;
  @override
  void initState() {
    super.initState();
    AppHttp.sessionRevision.addListener(_changed);
    _load();
  }

  void _changed() {
    if (mounted) setState(() => _rows = []);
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
      final rows = <dynamic>[];
      int page = 1;
      while (true) {
        final raw = await VisitPlansService.request(_session, page: page);
        rows.addAll(raw is List ? raw : raw['results'] as List);
        if (raw is List || raw['next'] == null) break;
        page++;
      }
      if (mounted && _session == AppHttp.sessionRevision.value) {
        setState(
          () => _rows = rows.where((e) => e['estado'] == 'active').toList(),
        );
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(context.mapText('Visitas planejadas', 'Planned visits')),
    ),
    body: _session != AppHttp.sessionRevision.value
        ? Center(
            child: Text(context.mapText('A sessão mudou.', 'Session changed.')),
          )
        : _busy
        ? const Center(child: CircularProgressIndicator())
        : _failed
        ? Center(
            child: TextButton(
              onPressed: _load,
              child: Text(context.mapText('Tentar novamente', 'Retry')),
            ),
          )
        : ListView(
            children: [
              if (_rows.isEmpty)
                ListTile(
                  title: Text(
                    context.mapText(
                      'Nenhuma visita planejada.',
                      'No planned visits.',
                    ),
                  ),
                ),
              for (final row in _rows)
                ListTile(
                  leading: const Icon(Icons.event_note_outlined),
                  title: Text(row['nome'] as String),
                  subtitle: Text(
                    '${row['data'] ?? context.mapText('Sem data definida', 'No date set')} · ${(row['checklist'] as List).where((e) => e['feito'] == true).length}/${(row['checklist'] as List).length} · ${row['pendencias_essenciais'] ?? 0} ${context.mapText('pendências essenciais', 'essential issues')}',
                  ),
                  trailing: Text(context.mapText('Abrir plano', 'Open plan')),
                  onTap: () async {
                    try {
                      final place = await const PlacesService().fetchPlace(
                        row['local'] as int,
                      );
                      if (!context.mounted ||
                          _session != AppHttp.sessionRevision.value) {
                        return;
                      }
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => VisitPlanScreen(
                            place: MapPlace.internal(place),
                            onRouteRequested: widget.onRouteRequested,
                          ),
                        ),
                      );
                      if (mounted) _load();
                    } catch (_) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              context.mapText(
                                'Local indisponível.',
                                'Place unavailable.',
                              ),
                            ),
                          ),
                        );
                      }
                    }
                  },
                ),
            ],
          ),
  );
}
