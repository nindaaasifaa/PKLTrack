import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../models/jurnal_model.dart';
import '../../models/user_model.dart';
import '../../services/admin_user_service.dart';
import '../../services/jurnal_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/jurnal_photo.dart';

class TambahJurnal extends StatefulWidget {
  const TambahJurnal({required this.user, this.jurnal, super.key});

  final UserModel user;
  final JurnalModel? jurnal;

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
  late final Future<List<AdminClassOption>> _classesFuture;
  DateTime? _selectedDate = DateTime.now();
  int? _selectedClassId;
  XFile? _selectedImage;
  Uint8List? _selectedImageBytes;
  String? _existingPhotoPath;
  Uint8List? _existingPhotoBytes;
  bool _isPickingImage = false;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _selectedClassId = widget.user.classId;
    final journal = widget.jurnal;
    if (journal != null) {
      _activityController.text = journal.activity;
      _selectedDate = _parseStoredDate(journal.date) ?? DateTime.now();
      _existingPhotoPath = journal.imagePath;
      _existingPhotoBytes = journal.imageBytes;
    }
    _classesFuture = _loadClasses();
  }

  DateTime? _parseStoredDate(String value) {
    final parts = value.split(' ');
    if (parts.length != 3) return DateTime.tryParse(value);
    final day = int.tryParse(parts[0]);
    final month = _monthNames.indexOf(parts[1]);
    final year = int.tryParse(parts[2]);
    if (day == null || month < 0 || year == null) return null;
    return DateTime(year, month + 1, day);
  }

  Future<List<AdminClassOption>> _loadClasses() =>
      AdminUserService.listClasses('');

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
        title: Text(widget.jurnal == null ? 'Tambah Jurnal' : 'Ubah Jurnal'),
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
                  label: Text(
                    widget.jurnal == null ? 'Simpan Jurnal' : 'Perbarui Jurnal',
                  ),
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
      child: FutureBuilder<List<AdminClassOption>>(
        future: _classesFuture,
        builder: (context, snapshot) {
          final classes = snapshot.data ?? const <AdminClassOption>[];
          final isLoading = snapshot.connectionState != ConnectionState.done;
          final hasClasses = classes.isNotEmpty;
          final selectedClassId =
              classes.any((classOption) => classOption.id == _selectedClassId)
              ? _selectedClassId
              : null;
          final helperText = snapshot.hasError
              ? 'Daftar kelas tidak dapat dimuat dari penyimpanan lokal.'
              : !isLoading && !hasClasses
              ? 'Kelas akun belum ditetapkan. Hubungi Admin.'
              : !isLoading && widget.user.classId == null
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
          value == null &&
              _existingPhotoPath == null &&
              _existingPhotoBytes == null
          ? 'Foto dokumentasi wajib dipilih.'
          : null,
      builder: (field) => _FormSection(
        title: 'Foto Dokumentasi',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_selectedImageBytes != null ||
                _existingPhotoPath != null ||
                _existingPhotoBytes != null) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: JurnalPhoto(
                  imagePath: _existingPhotoPath,
                  imageBytes: _selectedImageBytes ?? _existingPhotoBytes,
                  height: 190,
                  errorMessage: 'Foto dokumentasi tidak dapat ditampilkan.',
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
    if (classId == null ||
        (photo == null && widget.jurnal == null) ||
        (photoBytes == null &&
            widget.jurnal == null &&
            _existingPhotoPath == null &&
            _existingPhotoBytes == null)) {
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
    try {
      final date = _selectedDate ?? DateTime.now();
      final classes = await _classesFuture;
      final selectedClass = classes.where((item) => item.id == classId);
      final className = selectedClass.isEmpty ? null : selectedClass.first.name;
      final journal = widget.jurnal;
      if (journal == null) {
        await JurnalService.simpanLokal(
          userId: widget.user.idUser!,
          studentName: widget.user.name,
          classId: classId,
          className: className ?? widget.user.className,
          date: date,
          activity: _activityController.text,
          photoBytes: photoBytes!,
          photoName: photo!.name,
        );
      } else {
        await JurnalService.ubahJurnal(
          userId: widget.user.idUser!,
          jurnal: journal,
          date: date,
          activity: _activityController.text,
          photoBytes: photoBytes,
          photoName: photo?.name ?? 'journal.jpg',
        );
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
    } catch (error) {
      if (mounted) {
        if (kDebugMode) {
          debugPrint(
            '[PKLTrack journal] Save failed unexpectedly: '
            '${error.runtimeType}',
          );
        }
        setState(() => _isSaving = false);
        _showSaveError('Jurnal gagal disimpan ke penyimpanan lokal.');
      }
      return;
    }

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: const Text('Jurnal berhasil disimpan di perangkat.')),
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
