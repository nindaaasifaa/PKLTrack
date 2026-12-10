class UserModel {
  const UserModel({
    required this.name,
    required this.username,
    required this.role,
    this.idUser,
    this.email,
    this.classId,
    this.className,
    this.profilePhotoPath,
    this.authToken,
  });

  final int? idUser;
  final String name;
  final String username;
  final String? email;
  final String role;
  final int? classId;
  final String? className;
  final String? profilePhotoPath;
  final String? authToken;

  factory UserModel.fromJson(Map<String, dynamic> json) {
    final nameValue = json['nama'] ?? json['name'];

    return UserModel(
      idUser: _parseNullableInt(json['id_user'] ?? json['idUser']),
      name: nameValue?.toString() ?? '',
      username: json['username']?.toString() ?? '',
      email: json['email']?.toString(),
      role: json['role']?.toString().toLowerCase() ?? '',
      classId: _parseNullableInt(json['kelas_id'] ?? json['classId']),
      className: json['className']?.toString(),
      profilePhotoPath: json['foto_profil']?.toString(),
      authToken: json['access_token']?.toString(),
    );
  }

  Map<String, dynamic> toJson() => {
    'id_user': idUser,
    'name': name,
    'username': username,
    'email': email,
    'role': role,
    'kelas_id': classId,
    'className': className,
    'foto_profil': profilePhotoPath,
  };

  static int? _parseNullableInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '');
  }
}
