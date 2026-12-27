import 'dart:convert';
import 'package:http/http.dart' as http;
import '../core/coach.dart';

/// Météo Open-Meteo (gratuit, sans clé). Position arrondie à ~1 km.
Future<Weather?> fetchWeather(double lat, double lon) async {
  try {
    final r = await http
        .get(Uri.parse('https://api.open-meteo.com/v1/forecast?latitude=${lat.toStringAsFixed(2)}&longitude=${lon.toStringAsFixed(2)}'
            '&current=temperature_2m,wind_speed_10m,weather_code&daily=precipitation_probability_max&forecast_days=1&timezone=auto'))
        .timeout(const Duration(seconds: 12));
    final j = jsonDecode(r.body), c = j['current'];
    return Weather(
        temp: (c['temperature_2m'] as num).toDouble(), wind: (c['wind_speed_10m'] as num).toDouble(), code: (c['weather_code'] as num).toInt(),
        rainProb: ((j['daily']['precipitation_probability_max'][0] ?? 0) as num).toInt());
  } catch (_) {
    return null;
  }
}
