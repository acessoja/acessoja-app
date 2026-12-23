import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/models/map_place.dart';
import 'package:flutter_application_1/services/recommendation_engine.dart'
    as current;

import 'evo02_benchmark_base.dart' as base;

import 'package:flutter_application_1/services/card127_performance_probe.dart';

void main() {
  test('Card127 comparable ranking microbenchmark', () {
    final candidates = List.generate(
      20,
      (i) => MapPlace.internal({
        'id_local': i + 1,
        'nome': 'Fixture $i',
        'categoria': 'cafeteria',
        'media_estrelas': 4,
        'quantidade_avaliacoes': 3,
        'accessibility': {
          'rampa_acesso': {'state': i.isEven ? 'presence_reported' : 'unknown'},
        },
      }),
    );
    void oldRank() {
      const base.RecommendationEngine().rank(
        candidates,
        preferences: ['rampa_acesso'],
      );
    }

    void newRank() {
      const current.RecommendationEngine().rank(
        candidates,
        preferences: ['rampa_acesso'],
      );
    }

    for (var i = 0; i < 200; i++) {
      oldRank();
      newRank();
    }
    final oldTimes = <double>[], newTimes = <double>[];
    void measure(void Function() work, List<double> samples) {
      final clock = Stopwatch()..start();
      for (var i = 0; i < 100; i++) {
        work();
      }
      samples.add(clock.elapsedMicroseconds / 100);
    }

    for (var i = 0; i < 50; i++) {
      if (i.isEven) {
        measure(oldRank, oldTimes);
        measure(newRank, newTimes);
      } else {
        measure(newRank, newTimes);
        measure(oldRank, oldTimes);
      }
    }
    Map<String, double> stats(List<double> samples) {
      samples.sort();
      return {'p50_us': samples[25], 'p95_us': samples[47]};
    }

    final report = {
      'base': '3ae0290a0760c355dca76441dc523fc1577772ca',
      'mode': 'flutter test debug/JIT; synthetic 20-candidate fixture; not device/GPS/network/frame measurements',
      'warmup': 200,
      'samples': 50,
      'rankings_per_sample': 100,
      'baseline': stats(oldTimes),
      'current': stats(newTimes),
    };
    Card127PerformanceProbe.mark('evo02_ranking_comparison', fields: report);
    File('../docs/entregas/EVO02_METRICAS.json')
        .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(report));
    expect(const current.RecommendationEngine().rank(candidates).length, 20);
  });
}
