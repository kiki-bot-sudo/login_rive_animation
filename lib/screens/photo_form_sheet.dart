import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../services/api_client.dart';

/// Formulario para publicar una foto nueva (POST) o editar una existente (PUT).
///
/// Devuelve `true` al cerrarse si se guardó algo.
Future<bool> showPhotoForm(
  BuildContext context, {
  required List<String> categories,
  Photo? editing,
  String? initialCategory,
}) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _PhotoFormSheet(
      categories: categories,
      editing: editing,
      initialCategory: editing?.category ?? initialCategory,
    ),
  );
  return saved == true;
}

class _PhotoFormSheet extends StatefulWidget {
  const _PhotoFormSheet({
    required this.categories,
    this.editing,
    this.initialCategory,
  });

  final List<String> categories;
  final Photo? editing;
  final String? initialCategory;

  @override
  State<_PhotoFormSheet> createState() => _PhotoFormSheetState();
}

class _PhotoFormSheetState extends State<_PhotoFormSheet> {
  static const _maxBytes = 10 * 1024 * 1024; // mismo límite que el backend

  final _picker = ImagePicker();
  late final _title = TextEditingController(text: widget.editing?.title ?? '');
  late final _description =
      TextEditingController(text: widget.editing?.description ?? '');
  late String? _category = widget.categories.contains(widget.initialCategory)
      ? widget.initialCategory
      : null;

  Uint8List? _imageBytes;
  String _imageName = 'foto.jpg';
  bool _saving = false;
  String? _error;

  bool get _isEditing => widget.editing != null;

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      // Se reduce la foto para que suba rápido y pese menos en el almacenamiento.
      final file = await _picker.pickImage(
        source: source,
        maxWidth: 1920,
        maxHeight: 1920,
        imageQuality: 85,
      );
      if (file == null) return; // el usuario canceló
      final bytes = await file.readAsBytes();
      if (bytes.length > _maxBytes) {
        setState(() => _error = 'La imagen pesa más de 10 MB. Elige otra.');
        return;
      }
      setState(() {
        _imageBytes = bytes;
        _imageName = file.name.isEmpty ? 'foto.jpg' : file.name;
        _error = null;
      });
    } catch (error) {
      debugPrint('No se pudo abrir la imagen: $error');
      setState(() => _error = source == ImageSource.camera
          ? 'No se pudo abrir la cámara. Revisa los permisos de la app.'
          : 'No se pudo abrir la galería. Revisa los permisos de la app.');
    }
  }

  Future<void> _save() async {
    final title = _title.text.trim();
    final category = _category;
    final bytes = _imageBytes;
    if (title.isEmpty || category == null || (!_isEditing && bytes == null)) {
      setState(() => _error = _isEditing
          ? 'Escribe el título y elige la categoría'
          : 'Elige una imagen y escribe el título y la categoría');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final api = ApiClient.instance;
      if (_isEditing) {
        await api.updatePhoto(
          id: widget.editing!.id,
          title: title,
          category: category,
          description: _description.text.trim(),
          bytes: bytes,
          filename: _imageName,
        );
      } else {
        await api.uploadPhoto(
          bytes: bytes!,
          filename: _imageName,
          title: title,
          category: category,
          description: _description.text.trim(),
        );
      }
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = friendlyError(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bytes = _imageBytes;
    final existingUrl = widget.editing?.imageUrl;

    Widget preview;
    if (bytes != null) {
      preview = Image.memory(bytes, fit: BoxFit.cover);
    } else if (existingUrl != null) {
      preview = Image.network(
        ApiClient.instance.resolveImageUrl(existingUrl),
        fit: BoxFit.cover,
        errorBuilder: (context, error, stack) => const Center(
          child: Icon(Icons.broken_image_outlined, size: 48),
        ),
      );
    } else {
      preview = InkWell(
        onTap: _saving ? null : () => _pickImage(ImageSource.gallery),
        child: Container(
          color: theme.colorScheme.surfaceContainerHighest,
          alignment: Alignment.center,
          child: const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.add_photo_alternate_outlined, size: 48),
              SizedBox(height: 8),
              Text('Toca para elegir una imagen'),
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _isEditing ? 'Editar foto' : 'Publicar foto',
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: AspectRatio(aspectRatio: 4 / 3, child: preview),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _saving ? null : () => _pickImage(ImageSource.gallery),
                    icon: const Icon(Icons.photo_library_outlined),
                    label: Text(bytes == null && existingUrl == null ? 'Galería' : 'Cambiar'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _saving ? null : () => _pickImage(ImageSource.camera),
                    icon: const Icon(Icons.photo_camera_outlined),
                    label: const Text('Cámara'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _title,
              textInputAction: TextInputAction.next,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Título',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              initialValue: _category,
              decoration: const InputDecoration(
                labelText: 'Categoría',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final c in widget.categories)
                  DropdownMenuItem(value: c, child: Text(c)),
              ],
              onChanged: _saving ? null : (value) => setState(() => _category = value),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _description,
              maxLines: 2,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Descripción (opcional)',
                border: OutlineInputBorder(),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            ],
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _saving ? null : _save,
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              child: _saving
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(_isEditing ? 'Guardar cambios' : 'Publicar'),
            ),
          ],
        ),
      ),
    );
  }
}
