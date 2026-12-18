import 'package:flutter/material.dart';

import '../../services/admin_user_service.dart';
import '../../theme/app_theme.dart';

class KelolaKelas extends StatefulWidget {
  const KelolaKelas({required this.adminToken, super.key});

  final String adminToken;

  @override
  State<KelolaKelas> createState() => _KelolaKelasState();
}

class _KelolaKelasState extends State<KelolaKelas> {
  late Future<List<AdminClassOption>> _classesFuture;
  List<AdminClassOption> _classes = [];

  @override
  void initState() {
    super.initState();
    _classesFuture = _loadClasses();
  }

  Future<List<AdminClassOption>> _loadClasses() async =>
      _classes = await AdminUserService.listClasses(widget.adminToken);

  void _reloadClasses() {
    setState(() {
      _classesFuture = _loadClasses();
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppTheme.background,
    appBar: AppBar(
      title: const Text('Kelola Kelas'),
      backgroundColor: AppTheme.primary,
      foregroundColor: AppTheme.onPrimary,
    ),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: () => _editClass(),
      icon: const Icon(Icons.add),
      label: const Text('Tambah Kelas'),
    ),
    body: FutureBuilder<List<AdminClassOption>>(
      future: _classesFuture,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          final error = snapshot.error;
          final message = error is FormatException
              ? error.message
              : error.toString();
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Gagal memuat kelas: $message'),
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed: _reloadClasses,
                    child: const Text('Coba lagi'),
                  ),
                ],
              ),
            ),
          );
        }
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }

        final classes = snapshot.data ?? const <AdminClassOption>[];
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (classes.isEmpty)
              const Center(child: Text('Belum ada kelas di database.')),
            for (var index = 0; index < classes.length; index++)
              Card(
                color: AppTheme.surface,
                child: ListTile(
                  leading: const Icon(
                    Icons.class_outlined,
                    color: AppTheme.accent,
                  ),
                  title: Text(classes[index].name),
                  trailing: PopupMenuButton<String>(
                    onSelected: (action) {
                      if (action == 'edit') {
                        _editClass(index: index, name: classes[index].name);
                      }
                      if (action == 'delete') {
                        _deleteClass(index);
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'edit', child: Text('Ubah')),
                      PopupMenuItem(value: 'delete', child: Text('Hapus')),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );

  Future<void> _editClass({int? index, String? name}) async {
    final value = await showDialog<String>(
      context: context,
      builder: (_) => _ClassNameDialog(initialName: name),
    );
    if (value == null || value.isEmpty || !mounted) return;
    final duplicate = _classes.indexed.any(
      (entry) =>
          entry.$2.name.toLowerCase() == value.toLowerCase() &&
          entry.$1 != index,
    );
    if (duplicate) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nama kelas sudah tersedia.')),
      );
      return;
    }
    if (index == null) {
      try {
        await AdminUserService.createClass(
          token: widget.adminToken,
          name: value,
        );
        if (!mounted) return;
        _reloadClasses();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Kelas berhasil ditambahkan.')),
        );
      } on FormatException catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Kelas gagal ditambahkan: ${error.message}'),
            ),
          );
        }
      }
    } else {
      try {
        await AdminUserService.updateClass(
          token: widget.adminToken,
          classId: _classes[index].id,
          name: value,
        );
        if (!mounted) return;
        _reloadClasses();
      } on FormatException catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Kelas gagal diperbarui: ${error.message}')),
          );
        }
      }
    }
  }

  Future<void> _deleteClass(int index) async {
    final name = _classes[index].name;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hapus Kelas'),
        content: Text('Hapus kelas $name?'),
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
    if (confirm == true && mounted) {
      try {
        await AdminUserService.deleteClass(
          token: widget.adminToken,
          classId: _classes[index].id,
        );
        if (mounted) _reloadClasses();
      } on FormatException catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Kelas gagal dihapus: ${error.message}')),
          );
        }
      }
    }
  }
}

class _ClassNameDialog extends StatefulWidget {
  const _ClassNameDialog({required this.initialName});

  final String? initialName;

  @override
  State<_ClassNameDialog> createState() => _ClassNameDialogState();
}

class _ClassNameDialogState extends State<_ClassNameDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName ?? '');
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.initialName == null ? 'Tambah Kelas' : 'Ubah Kelas'),
    content: TextField(
      controller: _controller,
      autofocus: true,
      textCapitalization: TextCapitalization.characters,
      decoration: const InputDecoration(labelText: 'Nama kelas'),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Batal'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _controller.text.trim()),
        child: const Text('Simpan'),
      ),
    ],
  );
}
