import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class ApiConfig {
  ApiConfig._();

  static http.Client _client = http.Client();

  static http.Client get client => _client;

  @visibleForTesting
  static set client(http.Client value) {
    _client = value;
  }

  @visibleForTesting
  static void resetClient() {
    _client.close();
    _client = http.Client();
  }

  static String get _host =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android
      ? '10.0.2.2'
      : 'localhost';

  static Uri endpoint(String path) =>
      Uri.parse('http://$_host/pkltrack_api/$path');
}
