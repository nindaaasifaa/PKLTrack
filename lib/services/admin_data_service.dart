import '../models/user_model.dart';
import 'local_persistence_sqlite.dart';

class AdminDataService {
  AdminDataService._();

  static final List<String> kelas = [];
  static final List<UserModel> _users = [];

  static Future<void> initialize({LocalDatabase? database}) async {
    final localDatabase = await (database ?? LocalDatabase.instance).database;
    final classes = await localDatabase.query(
      'local_classes',
      orderBy: 'nama COLLATE NOCASE',
    );
    final accounts = await localDatabase.query(
      'offline_accounts',
      orderBy: 'name COLLATE NOCASE',
    );
    kelas
      ..clear()
      ..addAll(classes.map((item) => item['nama']! as String));
    _users
      ..clear()
      ..addAll(
        accounts.map(
          (item) => UserModel(
            idUser: item['id_user'] as int,
            name: item['name'] as String,
            username: item['username'] as String,
            email: item['email'] as String?,
            role: item['role'] as String,
            classId: item['kelas_id'] as int?,
            className: item['class_name'] as String?,
            profilePhotoPath: item['foto_profil'] as String?,
          ),
        ),
      );
  }

  static List<UserModel> get users => List.unmodifiable(_users);

  static List<UserModel> get students =>
      _users.where((user) => user.role == 'siswa').toList(growable: false);

  static String? classForStudent(String studentName) {
    for (final user in students) {
      if (user.name == studentName) return user.className;
    }
    return null;
  }
}
