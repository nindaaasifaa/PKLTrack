import '../models/user_model.dart';
import 'offline_auth_service.dart';

class RegistrationService {
  static Future<UserModel> register({
    required String name,
    required String username,
    required String email,
    required String password,
    required String role,
  }) => OfflineAuthService.instance.registerLocalAccount(
    name: name,
    username: username,
    email: email,
    password: password,
    role: role,
  );
}
