// AI rescue advisor: sends the rule engine's assessment to the `smartslope-rescue-ai` Edge Function (Gemini).
// The Gemini key stays on the server; only signed-in users can call it. The rule engine remains the authority –
// the function refuses any AI pick that the safety rules blocked.
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'incident_decision.dart';

class RescueAi {
  RescueAi._();

  /// Latest advice (shared by the Flutter lab and the 3D twin). null = none yet; {'pending': true} = waiting.
  static final ValueNotifier<Map<String, dynamic>?> latest = ValueNotifier(null);

  static Future<Map<String, dynamic>> ask(Map<String, dynamic> payload) async {
    latest.value = const {'pending': true};
    Map<String, dynamic> out;
    try {
      final res = await Supabase.instance.client.functions
          .invoke('smartslope-rescue-ai', body: payload)
          .timeout(const Duration(seconds: 70));
      final d = res.data;
      out = d is Map ? Map<String, dynamic>.from(d) : {'available': false, 'reason': 'Unexpected answer from the AI function'};
    } on FunctionException catch (e) {
      out = {'available': false, 'reason': 'AI function error ${e.status}: ${e.details ?? e.reasonPhrase ?? ''}'.trim()};
    } catch (e) {
      out = {'available': false, 'reason': 'AI adviser unreachable ($e) – deploy smartslope-rescue-ai and set GEMINI_API_KEY'};
    }
    latest.value = out;
    return out;
  }

  /// Same shape as the 3D twin's aiPayload() (web/engineering/simlab.js).
  static Map<String, dynamic> payload(IncidentAssessment a, {List<String> detectedFrom = const []}) {
    final c = a.c;
    return {
      'site': 'SmartSlope station, Jalan Tanjung Bungah, Penang',
      'severity': a.severity,
      'secondary_failure_risk': a.secondaryRisk,
      'conditions': {
        'hazards': c.hazards, 'weather': c.weather, 'raining': c.raining, 'night': c.night, 'fos': c.fos, 'wetness': c.wetness,
        'trapped': c.trapped, 'minutesSince': c.minutesSince, 'runout': c.runout, 'width': c.width, 'blocksRoad': c.blocksRoad,
        'traffic': c.traffic, 'detour': c.detour, 'passable': c.passable, 'smartSlope': c.smartSlope,
        'available': {'sar': c.sar, 'excavators': c.excavators, 'ambulances': c.ambulances},
      },
      'detected_from': detectedFrom,
      'strategies': [
        for (final s in a.strategies)
          {'id': s.id, 'name': s.name, 'ok': s.ok, 'why': s.ok ? '' : s.reason, 'saved': s.saved, 'responderRisk': s.responderRisk,
           'closureH': s.closureH, 'accessMin': s.accessMin.round(), 'score': s.score},
      ],
      'best_id': a.best?.id ?? '',
      'approach': {'side': a.approach.sideName, 'notes': a.approach.otherNotes, 'staging_m': a.approach.stagingM,
        'lane': Approach.lane, 'lookout': Approach.lookout, 'stop_work': Approach.stopWork},
      'shortages': [for (final s in a.shortages) {'item': s.item, 'need': s.need, 'have': s.have}],
      'extra_resources': a.extras,
      'rule_plan': a.plan.take(14).toList(),
      'no_action': {'publicInjuries': a.publicInjuriesNoAction, 'trappedSurviving6h': a.trappedSurviving6h},
      'simulation': false,
    };
  }
}
