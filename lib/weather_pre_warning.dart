import 'package:flutter/material.dart';
import 'smartslope_operations.dart';

class WeatherPreWarning extends StatefulWidget {
  const WeatherPreWarning({super.key, this.soilPct});
  final double? soilPct;
  @override
  State<WeatherPreWarning> createState() => _WeatherPreWarningState();
}

class _WeatherPreWarningState extends State<WeatherPreWarning> {
  late Future<Map<String, dynamic>> forecast;
  @override
  void initState() { super.initState(); forecast = SmartSlopeWeather.load(); }
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(padding: const EdgeInsets.all(14), child:
      FutureBuilder<Map<String, dynamic>>(future: forecast,
        builder: (context, snapshot) {
          final result = snapshot.data;
          final rain = result?['six_hour_precipitation_mm'];
          final valid = result?['available'] == true && rain is num;
          final preWarning = valid && rain >= 20 &&
              widget.soilPct != null && widget.soilPct! >= 60;
          final label = !valid ? 'Forecast unavailable' :
              preWarning ? 'Experimental rain pre-warning' : 'Next 6 hours · rain forecast';
          final subtitle = snapshot.hasError
              ? 'Weather Edge Function unavailable: ${snapshot.error}'
              : !valid ? '${result?['reason'] ?? 'Awaiting confirmed, recent GPS fix'}'
              : '${(rain).toStringAsFixed(1)} mm predicted precipitation · Open-Meteo';
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(Icons.cloud_outlined, color: preWarning ? Colors.deepOrange : const Color(0xFF7759D9)),
              const SizedBox(width: 8),
              Expanded(child: Text(label, style: const TextStyle(fontWeight: FontWeight.w800))),
              IconButton(tooltip: 'Refresh weather', icon: const Icon(Icons.refresh),
                onPressed: () => setState(() {forecast = SmartSlopeWeather.load(force: true);}),
              ),
            ]),
            Text(subtitle, style: const TextStyle(fontSize: 12)),
            if (preWarning) const Padding(padding: EdgeInsets.only(top: 8), child:
                Text('High forecast rainfall and elevated measured soil moisture coincide. '
                  'Review the site: this is a prototype rule, NOT a landslide probability.',
                  style: TextStyle(color: Colors.deepOrange, fontWeight: FontWeight.w600, fontSize: 12))),
            if (valid) ...[
              const SizedBox(height: 8),
              Wrap(spacing: 7, runSpacing: 7, children: [
                for (final item in (result!['hourly'] as List).take(6))
                  Chip(label: Text('${(item as Map)['at'].toString().substring(11, 16)} UTC · ${item['mm']} mm',
                    style: const TextStyle(fontSize: 10))),
              ]),
            ],
            const Padding(padding: EdgeInsets.only(top: 6), child:
              Text('Forecast is weather-model output, not a slope-failure prediction.',
                  style: TextStyle(fontSize: 10, color: Colors.grey))),
          ]);
        })),
  );
}
