import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_application_1/models/user_model.dart';
import 'package:flutter_application_1/services/admin_data_service.dart';

void main() {
  test(
    'user yang ditambahkan tetap tersedia setelah data dimuat ulang',
    () async {
      SharedPreferences.setMockInitialValues({});
      await AdminDataService.initialize();
      const user = UserModel(
        name: 'User Uji',
        username: 'user.uji',
        role: 'siswa',
        className: 'RPL',
      );

      await AdminDataService.addUser(user);
      await AdminDataService.initialize();

      final restoredUser = AdminDataService.users.singleWhere(
        (item) => item.username == user.username,
      );
      expect(restoredUser.name, user.name);
      expect(restoredUser.role, user.role);
      expect(restoredUser.className, user.className);

      final index = AdminDataService.users.indexWhere(
        (item) => item.username == user.username,
      );
      await AdminDataService.removeUser(index);
    },
  );
}
