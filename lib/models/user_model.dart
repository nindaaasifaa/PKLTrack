class UserModel {
  const UserModel({
    required this.name,
    required this.username,
    required this.role,
    this.className,
  });

  final String name;
  final String username;
  final String role;
  final String? className;

  factory UserModel.fromJson(Map<String, dynamic> json) {
    final nameValue = json['nama'] ?? json['name'];
    final classNameValue = json['className'] ?? json['kelas_id'];

    return UserModel(
      name: nameValue?.toString() ?? '',
      username: json['username']?.toString() ?? '',
      role: json['role']?.toString().toLowerCase() ?? '',
      className: classNameValue?.toString(),
    );
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'username': username,
    'role': role,
    'className': className,
  };
}
