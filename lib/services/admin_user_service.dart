import '../models/user_model.dart';
import 'admin_data_service.dart';
import 'offline_auth_service.dart';

class AdminClassOption {
  const AdminClassOption({required this.id, required this.name});

  final int id;
  final String name;
}

class AdminUserService {
  AdminUserService._();

  static OfflineAuthService get _auth => OfflineAuthService.instance;

  static Future<List<UserModel>> listUsers(String token) =>
      _auth.listLocalAccounts();

  static Future<List<AdminClassOption>> listClasses(String token) async {
    final classes = await _auth.listLocalClasses();
    return classes
        .map(
          (item) => AdminClassOption(
            id: item['id_kelas']! as int,
            name: item['nama']! as String,
          ),
        )
        .toList(growable: false);
  }

  static Future<AdminClassOption> createClass({
    required String token,
    required String name,
  }) async {
    final id = await _auth.createLocalClass(name);
    await AdminDataService.initialize();
    return AdminClassOption(id: id, name: name.trim());
  }

  static Future<void> updateClass({
    required String token,
    required int classId,
    required String name,
  }) async {
    await _auth.updateLocalClass(classId: classId, name: name);
    await AdminDataService.initialize();
  }

  static Future<void> deleteClass({
    required String token,
    required int classId,
  }) async {
    await _auth.deleteLocalClass(classId);
    await AdminDataService.initialize();
  }

  static Future<UserModel> createUser({
    required String token,
    required String name,
    required String username,
    required String email,
    required String password,
    required String role,
    int? classId,
  }) async {
    if (role != 'siswa' && role != 'guru') {
      throw const FormatException(
        'Admin hanya dapat menambahkan akun Siswa atau Guru.',
      );
    }
    if (role == 'siswa' && classId == null) {
      throw const FormatException('Siswa wajib memilih kelas.');
    }
    final user = await _auth.registerLocalAccount(
      name: name,
      username: username,
      email: email,
      password: password,
      role: role,
      classId: classId,
    );
    await AdminDataService.initialize();
    return user;
  }

  static Future<UserModel> updateUser({
    required String token,
    required int userId,
    required String name,
    required String username,
    required String email,
    required String role,
    required String password,
    int? classId,
  }) async {
    if (role == 'siswa' && classId == null) {
      throw const FormatException('Siswa wajib memilih kelas.');
    }
    final user = await _auth.updateLocalAccount(
      userId: userId,
      name: name,
      username: username,
      email: email,
      role: role,
      classId: classId,
      password: password,
    );
    await AdminDataService.initialize();
    return user;
  }

  static Future<void> deleteUser({
    required String token,
    required int userId,
  }) async {
    await _auth.deleteLocalAccount(userId);
    await AdminDataService.initialize();
  }
}
