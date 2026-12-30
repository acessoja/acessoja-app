import 'package:flutter/material.dart';

import '../l10n/map_strings.dart';
import '../models/public_place_link.dart';
import '../models/map_place.dart';
import '../services/places_service.dart';
import '../services/app_http.dart';
import 'main_screen.dart';

class PublicPlaceScreen extends StatefulWidget {
  final String route;
  const PublicPlaceScreen({super.key, required this.route});
  @override
  State<PublicPlaceScreen> createState() => _PublicPlaceScreenState();
}

class _PublicPlaceScreenState extends State<PublicPlaceScreen> {
  late final String? _id = PublicPlaceLink.parseRoute(widget.route);
  late Future<MapPlace>? _place = _id == null
      ? null
      : const PlacesService().resolvePublicPlace(_id);
  @override
  Widget build(BuildContext context) => FutureBuilder<MapPlace>(
    future: _place,
    builder: (context, snapshot) {
      if (snapshot.hasData) {
        return MainScreen(
          userName: AppHttp.userName ?? '',
          isGuest: !AppHttp.authenticated,
          publicPlace: snapshot.data,
        );
      }
      final error = snapshot.error;
      final missing = error is PlacesException && error.status == 404;
      final service = error is PlacesException && error.status >= 500;
      final loading =
          _id != null && snapshot.connectionState != ConnectionState.done;
      return Scaffold(
        appBar: AppBar(
          title: Text(context.mapText('Estabelecimento', 'Place')),
        ),
        body: Center(
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (loading) const CircularProgressIndicator(),
                  Text(
                    loading
                        ? context.mapText(
                            'Abrindo estabelecimento',
                            'Opening place',
                          )
                        : _id == null ||
                              error is PlacesException && error.status == 400
                        ? context.mapText('Link inválido', 'Invalid link')
                        : missing
                        ? context.mapText(
                            'Local indisponível',
                            'Place unavailable',
                          )
                        : service
                        ? context.mapText(
                            'Serviço temporariamente indisponível',
                            'Service temporarily unavailable',
                          )
                        : context.mapText(
                            'Sem conexão. Verifique sua rede.',
                            'No connection. Check your network.',
                          ),
                  ),
                  if (!loading && error != null && !missing)
                    Text(
                      context.mapText(
                        'Este local não está salvo neste dispositivo. Abra-o com conexão para consultar depois.',
                        'This place is not saved on this device. Open it online to read it later.',
                      ),
                    ),
                  if (!loading && _id != null && !missing)
                    TextButton(
                      onPressed: () => setState(() {
                        _place = const PlacesService().resolvePublicPlace(_id);
                      }),
                      child: Text(
                        context.mapText('Tentar novamente', 'Try again'),
                      ),
                    ),
                  TextButton(
                    onPressed: () {
                      if (Navigator.canPop(context)) {
                        Navigator.pop(context);
                      } else {
                        Navigator.pushReplacement(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => MainScreen(
                              userName: AppHttp.userName ?? '',
                              isGuest: !AppHttp.authenticated,
                            ),
                          ),
                        );
                      }
                    },
                    child: Text(
                      context.mapText(
                        'Voltar ou pesquisar locais',
                        'Back or search places',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
