import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class ApiConfig {
  ApiConfig._();

  static http.Client? _client;

  static http.Client get client => _client ??= http.Client();

  @visibleForTesting
  static set client(http.Client value) {
    if (!identical(_client, value)) _client?.close();
    _client = value;
  }

  @visibleForTesting
  static void resetClient() {
    final previousClient = _client;
    _client = null;
    previousClient?.close();
  }

  static String get _host =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android
      ? '10.0.2.2'
      : 'localhost';

  static Uri endpoint(String path) =>
      Uri.parse('http://$_host/pkltrack_api/$path');
}
