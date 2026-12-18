import '../models/user_model.dart';
import 'offline_auth_service.dart';

class LoginService {
  static Future<UserModel> login({
    required String username,
    required String password,
  }) => OfflineAuthService.instance.loginOffline(
    username: username,
    password: password,
  );
}
