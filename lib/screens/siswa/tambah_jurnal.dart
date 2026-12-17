import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../models/user_model.dart';
import '../../services/api_exceptions.dart';
import '../../services/jurnal_api_service.dart';
import '../../services/jurnal_service.dart';
import '../../services/jurnal_sync_service.dart';
import '../../services/journal_operation_id.dart';
import '../../theme/app_theme.dart';

class TambahJurnal extends StatefulWidget {
  const TambahJurnal({required this.user, super.key});

  final UserModel user;

  @override
  State<TambahJurnal> createState() => _TambahJurnalState();
}

class _TambahJurnalState extends State<TambahJurnal> {
  static const List<String> _monthNames = [
    'Januari',
    'Februari',
    'Maret',
    'April',
    'Mei',
    'Juni',
    'Juli',
    'Agustus',
    'September',
    'Oktober',
    'November',
    'Desember',
  ];

  final _formKey = GlobalKey<FormState>();
  final _activityController = TextEditingController();
  final _imagePicker = ImagePicker();
  late final Future<List<JurnalClassOption>> _classesFuture;
  DateTime? _selectedDate = DateTime.now();
  int? _selectedClassId;
  XFile? _selectedImage;
  Uint8List? _selectedImageBytes;
  bool _isPickingImage = false;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _selectedClassId = widget.user.classId;
    final token = widget.user.authToken;
    _classesFuture = _loadClasses(token);
  }

  Future<List<JurnalClassOption>> _loadClasses(String? token) async {
    if (token != null && token.isNotEmpty) {
      try {
        return await JurnalApiService.listClasses(token: token);
      } on ApiUnavailableException {
        return _cachedClassOptions;
      }
    }
    return _cachedClassOptions;
  }

  List<JurnalClassOption> get _cachedClassOptions {
    final id = widget.user.classId;
    final name = widget.user.className?.trim();
    if (id == null || id < 1 || name == null || name.isEmpty) return const [];
    return [JurnalClassOption(id: id, name: name)];
  }

  @override
  void dispose() {
    _activityController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        backgroundColor: AppTheme.primary,
        foregroundColor: AppTheme.onPrimary,
        title: const Text('Tambah Jurnal'),
      ),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              _buildDateField(),
              const SizedBox(height: 18),
              _buildClassField(),
              const SizedBox(height: 18),
              _buildActivityField(),
              const SizedBox(height: 18),
              _buildPhotoField(),
              const SizedBox(height: 28),
              SizedBox(
                height: 52,
                child: ElevatedButton.icon(
                  onPressed: _isSaving ? null : _saveJournal,
                  icon: _isSaving
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation(
                              AppTheme.onPrimary,
                            ),
                          ),
                        )
                      : const Icon(Icons.save_outlined),
                  label: const Text('Simpan Jurnal'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primary,
                    foregroundColor: AppTheme.onPrimary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDateField() {
    return FormField<DateTime>(
      initialValue: _selectedDate,
      validator: (value) =>
          value == null ? 'Tanggal kegiatan wajib dipilih.' : null,
      builder: (field) => _FormSection(
        title: 'Tanggal Kegiatan',
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => _selectDate(field),
          child: InputDecorator(
            decoration: InputDecoration(
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 15,
              ),
              errorText: field.errorText,
              suffixIcon: const Icon(Icons.calendar_month_outlined),
            ),
            child: Text(
              field.value == null
                  ? 'Pilih tanggal kegiatan'
                  : _formatDate(field.value!),
              style: TextStyle(
                color: field.value == null
                    ? AppTheme.muted
                    : AppTheme.onSurface,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActivityField() {
    return _FormSection(
      title: 'Kegiatan PKL',
      child: TextFormField(
        controller: _activityController,
        minLines: 5,
        maxLines: 8,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(
          hintText: 'Tuliskan kegiatan yang dilakukan hari ini...',
          alignLabelWithHint: true,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
          contentPadding: const EdgeInsets.all(14),
        ),
        validator: (value) => value == null || value.trim().isEmpty
            ? 'Kegiatan PKL wajib diisi.'
            : null,
      ),
    );
  }

  Widget _buildClassField() {
    return _FormSection(
      title: 'Kelas',
      child: FutureBuilder<List<JurnalClassOption>>(
        future: _classesFuture,
        builder: (context, snapshot) {
          final classes = snapshot.data ?? const <JurnalClassOption>[];
          final isLoading = snapshot.connectionState != ConnectionState.done;
          final hasClasses = classes.isNotEmpty;
          final selectedClassId =
              classes.any((classOption) => classOption.id == _selectedClassId)
              ? _selectedClassId
              : null;
          final helperText = snapshot.hasError
              ? 'Daftar kelas tidak dapat dimuat. Periksa koneksi server.'
              : !isLoading && !hasClasses
              ? 'Kelas akun belum ditetapkan. Hubungi Admin.'
              : null;

          return DropdownButtonFormField<int>(
            key: ValueKey<int?>(selectedClassId),
            initialValue: selectedClassId,
            isExpanded: true,
            decoration: InputDecoration(
              hintText: isLoading ? 'Memuat kelas...' : 'Pilih kelas',
              enabled: !isLoading && hasClasses,
              helperText: helperText,
              suffixIcon: isLoading
                  ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : null,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 15,
              ),
            ),
            items: classes
                .map(
                  (classOption) => DropdownMenuItem(
                    value: classOption.id,
                    child: Text(classOption.name),
                  ),
                )
                .toList(growable: false),
            validator: (value) => snapshot.hasError
                ? 'Daftar kelas gagal dimuat.'
                : value == null
                ? 'Kelas wajib dipilih.'
                : null,
            onChanged: isLoading || !hasClasses
                ? null
                : (value) => setState(() => _selectedClassId = value),
          );
        },
      ),
    );
  }

  Widget _buildPhotoField() {
    return FormField<XFile>(
      validator: (value) =>
          value == null ? 'Foto dokumentasi wajib dipilih.' : null,
      builder: (field) => _FormSection(
        title: 'Foto Dokumentasi',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (field.value != null && _selectedImageBytes != null) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.memory(
                  _selectedImageBytes!,
                  height: 190,
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(height: 10),
            ],
            OutlinedButton.icon(
              onPressed: _isPickingImage ? null : () => _pickImage(field),
              icon: _isPickingImage
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      field.value == null
                          ? Icons.add_photo_alternate_outlined
                          : Icons.edit,
                    ),
              label: Text(
                field.value == null ? 'Pilih Foto dari Galeri' : 'Ganti Foto',
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppTheme.accent,
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            if (field.errorText != null) ...[
              const SizedBox(height: 8),
              Text(
                field.errorText!,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.error,
                  fontSize: 12,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _selectDate(FormFieldState<DateTime> field) async {
    final now = DateTime.now();
    final selectedDate = await showDatePicker(
      context: context,
      initialDate: field.value ?? now,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (selectedDate != null) {
      field.didChange(selectedDate);
      _selectedDate = selectedDate;
    }
  }

  Future<void> _pickImage(FormFieldState<XFile> field) async {
    setState(() => _isPickingImage = true);
    try {
      final image = await _imagePicker.pickImage(source: ImageSource.gallery);
      if (image != null && mounted) {
        final imageBytes = await image.readAsBytes();
        if (!mounted) return;
        field.didChange(image);
        setState(() {
          _selectedImage = image;
          _selectedImageBytes = imageBytes;
        });
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Foto tidak dapat dibuka. Silakan coba lagi.'),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isPickingImage = false);
      }
    }
  }

  Future<void> _saveJournal() async {
    final isValid = _formKey.currentState?.validate() ?? false;
    if (!isValid) {
      if (kDebugMode) {
        debugPrint(
          '[PKLTrack journal] Save blocked by form validation; '
          'check required fields.',
        );
      }
      return;
    }
    final classId = _selectedClassId;
    final photo = _selectedImage;
    final photoBytes = _selectedImageBytes;
    if (classId == null || photo == null || photoBytes == null) {
      if (kDebugMode) {
        debugPrint(
          '[PKLTrack journal] Save blocked: class or photo is missing.',
        );
      }
      _showSaveError('Data jurnal belum lengkap. Periksa kelas dan foto.');
      return;
    }
    if (!kIsWeb && (widget.user.idUser == null || widget.user.idUser! < 1)) {
      _showSaveError('Identitas akun tidak tersedia untuk menyimpan jurnal.');
      return;
    }

    setState(() => _isSaving = true);
    var isSynced = false;
    var syncFailed = false;
    try {
      final date = _selectedDate ?? DateTime.now();
      if (kIsWeb) {
        final token = widget.user.authToken;
        if (token == null || token.isEmpty) {
          throw const FormatException(
            'Sesi login tidak tersedia. Silakan login kembali.',
          );
        }
        await JurnalService.simpanKeApi(
          token: token,
          clientRequestId: newJournalOperationId(),
          date: date,
          activity: _activityController.text,
          classId: classId,
          photoBytes: photoBytes,
          photoName: photo.name,
        );
        isSynced = true;
      } else {
        final localJournal = await JurnalService.simpanLokal(
          userId: widget.user.idUser!,
          studentName: widget.user.name,
          classId: classId,
          className: widget.user.className,
          date: date,
          activity: _activityController.text,
          photoBytes: photoBytes,
          photoName: photo.name,
        );
        final token = widget.user.authToken;
        if (token != null && token.isNotEmpty) {
          isSynced = await JurnalSyncService.instance.syncOperation(
            userId: widget.user.idUser!,
            token: token,
            operationId: localJournal.localId!,
          );
          syncFailed =
              await JurnalService.statusSinkronisasi(
                userId: widget.user.idUser!,
                localId: localJournal.localId!,
              ) ==
              'failed';
        }
      }
    } on FormatException catch (error) {
      if (mounted) {
        if (kDebugMode) {
          debugPrint('[PKLTrack journal] Save failed: ${error.message}');
        }
        setState(() => _isSaving = false);
        _showSaveError(error.message);
      }
      return;
    } on ApiUnavailableException catch (error) {
      if (kIsWeb) {
        if (mounted) {
          setState(() => _isSaving = false);
          _showSaveError(error.message);
        }
        return;
      }
      if (kDebugMode) {
        debugPrint('[PKLTrack journal] Sync deferred: ${error.message}');
      }
    } catch (error) {
      if (mounted) {
        if (kDebugMode) {
          debugPrint(
            '[PKLTrack journal] Save failed unexpectedly: '
            '${error.runtimeType}',
          );
        }
        setState(() => _isSaving = false);
        _showSaveError('Jurnal gagal disimpan. Periksa koneksi server.');
      }
      return;
    }

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          isSynced
              ? 'Jurnal berhasil disimpan'
              : syncFailed
              ? 'Jurnal tersimpan di perangkat, tetapi ditolak server.'
              : 'Jurnal tersimpan offline. Akan disinkronkan saat internet tersedia.',
        ),
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 900));
    if (mounted) Navigator.pop(context, true);
  }

  void _showSaveError(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Jurnal gagal disimpan: $message')));
  }

  String _formatDate(DateTime date) =>
      '${date.day} ${_monthNames[date.month - 1]} ${date.year}';
}

class _FormSection extends StatelessWidget {
  const _FormSection({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}
