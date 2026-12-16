import 'dart:convert';

import 'package:flutter/material.dart';

import '../../models/user_model.dart';
import '../../services/admin_user_service.dart';
import '../../theme/app_theme.dart';

class KelolaUser extends StatefulWidget {
  const KelolaUser({required this.adminToken, super.key});

  final String adminToken;

  @override
  State<KelolaUser> createState() => _KelolaUserState();
}

class _KelolaUserState extends State<KelolaUser> {
  late Future<List<UserModel>> _usersFuture;

  @override
  void initState() {
    super.initState();
    _usersFuture = AdminUserService.listUsers(widget.adminToken);
  }

  void _reloadUsers() {
    setState(() {
      _usersFuture = AdminUserService.listUsers(widget.adminToken);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: const Text('Kelola User'),
        backgroundColor: AppTheme.primary,
        foregroundColor: AppTheme.onPrimary,
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _editUser(),
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('Tambah User'),
      ),
      body: FutureBuilder<List<UserModel>>(
        future: _usersFuture,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Gagal memuat pengguna: ${snapshot.error}'),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: _reloadUsers,
                      child: const Text('Coba lagi'),
                    ),
                  ],
                ),
              ),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          final users = snapshot.data!;
          if (users.isEmpty) {
            return const Center(child: Text('Belum ada user.'));
          }

          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: users.length,
            itemBuilder: (context, index) {
              final user = users[index];
              return Card(
                color: AppTheme.surface,
                child: ListTile(
                  leading: const CircleAvatar(
                    child: Icon(Icons.person_outline),
                  ),
                  title: Text(user.name),
                  subtitle: Text(
                    '@${user.username} · ${_roleName(user.role)}'
                    '${user.className == null ? '' : ' · ${user.className}'}',
                  ),
                  trailing: PopupMenuButton<String>(
                    onSelected: (action) {
                      if (action == 'edit') _editUser(user: user);
                      if (action == 'delete') _deleteUser(user);
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'edit', child: Text('Ubah')),
                      PopupMenuItem(value: 'delete', child: Text('Hapus')),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _editUser({UserModel? user}) async {
    late final List<AdminClassOption> classes;
    late final List<UserModel> users;
    try {
      users = await _usersFuture;
      classes = await AdminUserService.listClasses(widget.adminToken);
    } on FormatException catch (error) {
      if (mounted) _showError(error.message);
      return;
    }
    if (!mounted) return;

    final result = await showDialog<_UserFormData>(
      context: context,
      builder: (_) =>
          _UserFormDialog(user: user, classes: classes, existingUsers: users),
    );
    if (result == null || !mounted) return;

    try {
      if (user == null) {
        await AdminUserService.createUser(
          token: widget.adminToken,
          name: result.name,
          username: result.username,
          email: result.email,
          password: result.password,
          role: result.role,
          classId: result.classId,
        );
      } else {
        final userId = user.idUser;
        if (userId == null) {
          throw const FormatException('ID pengguna tidak valid.');
        }
        await AdminUserService.updateUser(
          token: widget.adminToken,
          userId: userId,
          name: result.name,
          username: result.username,
          email: result.email,
          password: result.password,
          role: result.role,
          classId: result.classId,
        );
      }
      if (!mounted) return;
      _reloadUsers();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            user == null
                ? 'Pengguna berhasil ditambahkan.'
                : 'Pengguna berhasil diperbarui.',
          ),
        ),
      );
    } on FormatException catch (error) {
      if (mounted) _showError(error.message);
    }
  }

  Future<void> _deleteUser(UserModel user) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hapus User'),
        content: Text('Hapus ${user.name} dari daftar user?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    try {
      final userId = user.idUser;
      if (userId == null) {
        throw const FormatException('ID pengguna tidak valid.');
      }
      await AdminUserService.deleteUser(
        token: widget.adminToken,
        userId: userId,
      );
      if (!mounted) return;
      _reloadUsers();
    } on FormatException catch (error) {
      if (mounted) _showError(error.message);
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  String _roleName(String role) => switch (role) {
    'siswa' => 'Siswa',
    'guru' => 'Guru',
    _ => 'Admin',
  };
}

class _UserFormData {
  const _UserFormData({
    required this.name,
    required this.username,
    required this.email,
    required this.password,
    required this.role,
    required this.classId,
  });

  final String name;
  final String username;
  final String email;
  final String password;
  final String role;
  final int? classId;
}

class _UserFormDialog extends StatefulWidget {
  const _UserFormDialog({
    required this.classes,
    required this.existingUsers,
    this.user,
  });

  final UserModel? user;
  final List<AdminClassOption> classes;
  final List<UserModel> existingUsers;

  @override
  State<_UserFormDialog> createState() => _UserFormDialogState();
}

class _UserFormDialogState extends State<_UserFormDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _usernameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  String _role = 'siswa';
  int? _classId;

  @override
  void initState() {
    super.initState();
    final user = widget.user;
    _nameController.text = user?.name ?? '';
    _usernameController.text = user?.username ?? '';
    _emailController.text = user?.email ?? '';
    _role = user?.role ?? 'siswa';
    if (_role == 'siswa' && widget.classes.isNotEmpty) {
      final existingClassId = user?.classId;
      _classId = widget.classes.any((item) => item.id == existingClassId)
          ? existingClassId
          : widget.classes.first.id;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _usernameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.user == null ? 'Tambah User' : 'Ubah User'),
    content: Form(
      key: _formKey,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _nameController,
              decoration: const InputDecoration(labelText: 'Nama'),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Nama wajib diisi.'
                  : null,
            ),
            TextFormField(
              controller: _usernameController,
              autocorrect: false,
              decoration: const InputDecoration(labelText: 'Username'),
              validator: (value) {
                final username = value?.trim() ?? '';
                if (username.isEmpty || RegExp(r'\s').hasMatch(username)) {
                  return 'Masukkan username tanpa spasi.';
                }
                final duplicate = widget.existingUsers.any(
                  (item) =>
                      item.idUser != widget.user?.idUser &&
                      item.username.toLowerCase() == username.toLowerCase(),
                );
                return duplicate ? 'Username sudah digunakan.' : null;
              },
            ),
            TextFormField(
              controller: _emailController,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              decoration: const InputDecoration(labelText: 'Email'),
              validator: (value) => _validateEmail(value),
            ),
            DropdownButtonFormField<String>(
              initialValue: _role,
              decoration: const InputDecoration(labelText: 'Role'),
              items: [
                const DropdownMenuItem(value: 'siswa', child: Text('Siswa')),
                const DropdownMenuItem(value: 'guru', child: Text('Guru')),
                if (widget.user?.role == 'admin')
                  const DropdownMenuItem(value: 'admin', child: Text('Admin')),
              ],
              onChanged: (value) {
                if (value == null) return;
                setState(() {
                  _role = value;
                  _classId = _role == 'siswa' && widget.classes.isNotEmpty
                      ? widget.classes.first.id
                      : null;
                });
              },
            ),
            if (_role == 'siswa')
              if (widget.classes.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 16),
                  child: Text('Belum ada kelas di database.'),
                )
              else
                DropdownButtonFormField<int>(
                  initialValue: _classId,
                  decoration: const InputDecoration(labelText: 'Kelas'),
                  items: widget.classes
                      .map(
                        (item) => DropdownMenuItem<int>(
                          value: item.id,
                          child: Text(item.name),
                        ),
                      )
                      .toList(),
                  validator: (value) => _role == 'siswa' && value == null
                      ? 'Pilih kelas siswa.'
                      : null,
                  onChanged: (value) => setState(() => _classId = value),
                ),
            TextFormField(
              controller: _passwordController,
              obscureText: true,
              decoration: InputDecoration(
                labelText: widget.user == null
                    ? 'Password'
                    : 'Password baru (opsional)',
              ),
              validator: (value) {
                final password = value ?? '';
                if (widget.user == null && password.length < 6) {
                  return 'Password minimal 6 karakter.';
                }
                if (password.isNotEmpty && password.length < 6) {
                  return 'Password minimal 6 karakter.';
                }
                if (utf8.encode(password).length > 72) {
                  return 'Password maksimal 72 byte.';
                }
                return null;
              },
            ),
            TextFormField(
              controller: _confirmPasswordController,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Konfirmasi password',
              ),
              validator: (value) {
                if (_passwordController.text.isEmpty &&
                    widget.user != null &&
                    (value ?? '').isEmpty) {
                  return null;
                }
                return value == _passwordController.text
                    ? null
                    : 'Konfirmasi password tidak sama.';
              },
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Batal'),
      ),
      FilledButton(
        onPressed: () {
          if (!_formKey.currentState!.validate()) return;
          if (_role == 'siswa' && _classId == null) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Siswa wajib memilih kelas.')),
            );
            return;
          }
          Navigator.pop(
            context,
            _UserFormData(
              name: _nameController.text.trim(),
              username: _usernameController.text.trim(),
              email: _emailController.text.trim(),
              password: _passwordController.text,
              role: _role,
              classId: _role == 'siswa' ? _classId : null,
            ),
          );
        },
        child: const Text('Simpan'),
      ),
    ],
  );

  String? _validateEmail(String? value) {
    final email = value?.trim() ?? '';
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      return 'Masukkan alamat email yang valid.';
    }
    final duplicate = widget.existingUsers.any(
      (item) =>
          item.idUser != widget.user?.idUser &&
          (item.email?.toLowerCase() ?? '') == email.toLowerCase(),
    );
    return duplicate ? 'Email sudah digunakan.' : null;
  }
}
