import '../models/user_model.dart';
import 'offline_auth_service.dart';

class AkunLokalService {
  AkunLokalService._();

  static Future<void> daftar({
    required String nama,
    required String username,
    required String email,
    required String password,
    required String role,
  }) async {
    try {
      await OfflineAuthService.instance.registerLocalAccount(
        name: nama,
        username: username,
        email: email,
        password: password,
        role: role,
      );
    } on FormatException catch (error) {
      throw ArgumentError(error.message);
    }
  }

  static Future<UserModel?> autentikasi({
    required String username,
    required String password,
  }) async {
    try {
      return await OfflineAuthService.instance.loginOffline(
        username: username,
        password: password,
      );
    } on FormatException {
      return null;
    }
  }
}
