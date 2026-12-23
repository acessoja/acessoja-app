import '../models/accessibility_catalog.dart';
import '../models/map_place.dart';
import '../models/accessibility_compatibility.dart';

/// An auditable recommendation result. Reasons are generated only from data
/// present in the place payload; no visit history is used as a proxy for need.
class PlaceRecommendation {
  final MapPlace place;
  final int score;
  final List<String> matchedResources;

  const PlaceRecommendation({
    required this.place,
    required this.score,
    required this.matchedResources,
  });
}

class RecommendationEngine {
  const RecommendationEngine();

  List<PlaceRecommendation> rank(
    Iterable<MapPlace> candidates, {
    Iterable<String> preferences = const [],
    Iterable<String> essential = const [],
    String? category,
  }) {
    final required = essential.toSet();
    final selected = {...preferences, ...required};
    final ranked = <PlaceRecommendation>[];
    for (final place in candidates) {
      final matched = selected
          .where(
            (id) => place.accessibility(id) == AccessibilityValue.available,
          )
          .toList(growable: false);
      var score = matched.length * 100;
      if (category != null &&
          category.isNotEmpty &&
          place.category == category) {
        score += 20;
      }
      if (place.hasCommunityReviews) {
        score += 1;
      }
      ranked.add(
        PlaceRecommendation(
          place: place,
          score: score,
          matchedResources: matched,
        ),
      );
    }
    ranked.sort((a, b) {
      if (required.isNotEmpty) {
        final ac = AccessibilityCompatibility.forPlace(
          a.place,
          selected,
          essential: required,
        );
        final bc = AccessibilityCompatibility.forPlace(
          b.place,
          selected,
          essential: required,
        );
        final barrierOrder = (ac.essentialBarrier ? 1 : 0).compareTo(
          bc.essentialBarrier ? 1 : 0,
        );
        if (barrierOrder != 0) return barrierOrder;
        final aEssential = ac.items
            .where(
              (item) =>
                  item.essential && item.state == CompatibilityState.present,
            )
            .length;
        final bEssential = bc.items
            .where(
              (item) =>
                  item.essential && item.state == CompatibilityState.present,
            )
            .length;
        final essentialOrder = bEssential.compareTo(aEssential);
        if (essentialOrder != 0) return essentialOrder;
      }
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      final aRating = a.place.rating ?? -1;
      final bRating = b.place.rating ?? -1;
      final byRating = bRating.compareTo(aRating);
      if (byRating != 0) return byRating;
      final byName = a.place.name.toLowerCase().compareTo(
        b.place.name.toLowerCase(),
      );
      return byName != 0 ? byName : a.place.id.compareTo(b.place.id);
    });
    return ranked;
  }

  List<String> reasons(
    PlaceRecommendation recommendation, {
    bool english = false,
  }) {
    final reasons = <String>[];
    final place = recommendation.place;
    if (recommendation.matchedResources.isNotEmpty) {
      reasons.add(
        '${english ? 'Reported presence of' : 'Possui presença relatada de'}: ${recommendation.matchedResources.map((id) => AccessibilityCatalog.find(id)?.labels[english ? 'en' : 'pt']?.toString() ?? id).join(', ')}.',
      );
    } else {
      reasons.add(
        english
            ? 'General suggestion based on available public data.'
            : 'Indicação geral baseada nos dados públicos disponíveis.',
      );
    }
    if (place.hasCommunityReviews) {
      reasons.add(
        english
            ? 'Has real AcessoJá community reviews.'
            : 'Tem avaliações reais do AcessoJá.',
      );
    }
    return reasons;
  }
}
