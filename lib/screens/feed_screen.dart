import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../services/api_client.dart';
import 'login_screen.dart';

/// Feed de fotografías del backend socialnetwork.
class FeedScreen extends StatefulWidget {
  const FeedScreen({super.key});

  @override
  State<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends State<FeedScreen> {
  final _api = ApiClient.instance;
  late Future<List<Photo>> _photos;

  /// Categorías que define el backend y la elegida en el filtro (null = todas).
  List<String> _categories = const [];
  String? _selectedCategory;

  @override
  void initState() {
    super.initState();
    _photos = _api.getPhotos();
    _loadCategories();
  }

  Future<void> _loadCategories() async {
    try {
      final categories = await _api.getCategories();
      if (mounted) setState(() => _categories = categories);
    } catch (_) {
      // Sin categorías el feed sigue funcionando; solo no se muestra el filtro.
    }
  }

  Future<void> _reload() async {
    final next = _api.getPhotos();
    // Con llaves: setState no puede recibir una función que devuelva un Future.
    setState(() {
      _photos = next;
    });
    await next.catchError((_) => <Photo>[]);
  }

  Future<void> _logout() async {
    _api.logout();
    await FirebaseAuth.instance.signOut();
    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
    );
  }

  /// Si el token venció (el JWT dura 1 hora), regresar al login.
  void _handleError(Object error) {
    if (error is ApiException && error.statusCode == 401) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Tu sesión expiró. Inicia sesión de nuevo.')),
      );
      _logout();
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(friendlyError(error))),
    );
  }

  Future<void> _openNewPhoto() async {
    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _NewPhotoSheet(
        categories: _categories,
        initialCategory: _selectedCategory,
        onError: _handleError,
      ),
    );
    if (created == true) await _reload();
  }

  /// Fila deslizable con "Todas" y una opción por categoría, con su conteo.
  Widget _buildCategoryFilter(List<Photo> all) {
    int countFor(String? category) => category == null
        ? all.length
        : all.where((p) => p.category == category).length;

    Widget chip(String? category) {
      final label = category ?? 'Todas';
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          label: Text('$label (${countFor(category)})'),
          selected: _selectedCategory == category,
          onSelected: (_) => setState(() => _selectedCategory = category),
        ),
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(12, 12, 4, 4),
      child: Row(
        children: [chip(null), for (final c in _categories) chip(c)],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Fotos'),
        actions: [
          IconButton(
            tooltip: 'Cerrar sesión',
            icon: const Icon(Icons.logout),
            onPressed: _logout,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openNewPhoto,
        icon: const Icon(Icons.add_a_photo),
        label: const Text('Publicar'),
      ),
      body: FutureBuilder<List<Photo>>(
        future: _photos,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            final error = snapshot.error;
            if (error is ApiException && error.statusCode == 401) {
              WidgetsBinding.instance.addPostFrameCallback((_) => _handleError(error));
            }
            return _ErrorView(
              message: 'No se pudieron cargar las fotos.\n${friendlyError(error!)}',
              onRetry: _reload,
            );
          }

          final all = snapshot.data ?? const <Photo>[];
          final photos = _selectedCategory == null
              ? all
              : all.where((p) => p.category == _selectedCategory).toList();

          // El primer elemento de la lista es la fila de filtros.
          return RefreshIndicator(
            onRefresh: _reload,
            child: ListView.builder(
              padding: const EdgeInsets.only(bottom: 96),
              itemCount: photos.length + 1,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_categories.isNotEmpty) _buildCategoryFilter(all),
                      if (photos.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 120),
                          child: Center(
                            child: Text(
                              _selectedCategory == null
                                  ? 'Todavía no hay fotos. ¡Publica la primera!'
                                  : 'No hay fotos en "$_selectedCategory".',
                            ),
                          ),
                        ),
                    ],
                  );
                }
                final photo = photos[index - 1];
                return _PhotoCard(
                  key: ValueKey(photo.id),
                  photo: photo,
                  onError: _handleError,
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off, size: 48),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Reintentar'),
            ),
          ],
        ),
      ),
    );
  }
}

class _PhotoCard extends StatefulWidget {
  const _PhotoCard({super.key, required this.photo, required this.onError});

  final Photo photo;
  final void Function(Object error) onError;

  @override
  State<_PhotoCard> createState() => _PhotoCardState();
}

class _PhotoCardState extends State<_PhotoCard> {
  final _api = ApiClient.instance;
  LikeInfo? _likes;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _loadLikes();
  }

  Future<void> _loadLikes() async {
    try {
      final likes = await _api.getLikes(widget.photo.id);
      if (mounted) setState(() => _likes = likes);
    } catch (error) {
      if (mounted) widget.onError(error);
    }
  }

  Future<void> _toggleLike() async {
    final likes = _likes;
    if (likes == null || _busy) return;

    // Actualización optimista: el corazón cambia al instante.
    setState(() {
      _busy = true;
      _likes = LikeInfo(
        count: likes.count + (likes.likedByMe ? -1 : 1),
        myLikeId: likes.likedByMe ? null : -1,
      );
    });
    try {
      if (likes.likedByMe) {
        await _api.unlike(likes.myLikeId!);
      } else {
        await _api.like(widget.photo.id);
      }
    } catch (error) {
      if (mounted) {
        setState(() => _likes = likes);
        widget.onError(error);
      }
    } finally {
      // Recargar para tener el ID real del like (necesario para quitarlo).
      await _loadLikes();
      if (mounted) setState(() => _busy = false);
    }
  }

  void _openComments() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _CommentsSheet(photo: widget.photo, onError: widget.onError),
    );
  }

  @override
  Widget build(BuildContext context) {
    final photo = widget.photo;
    final author = photo.author;
    final likes = _likes;
    final theme = Theme.of(context);

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            leading: CircleAvatar(
              backgroundImage: author?.profilePicture != null
                  ? NetworkImage(_api.resolveImageUrl(author!.profilePicture!))
                  : null,
              child: author?.profilePicture == null ? const Icon(Icons.person) : null,
            ),
            title: Text(author?.displayName ?? 'Usuario'),
            subtitle: author != null ? Text('@${author.username}') : null,
          ),
          AspectRatio(
            aspectRatio: 4 / 3,
            child: Image.network(
              _api.resolveImageUrl(photo.imageUrl),
              fit: BoxFit.cover,
              loadingBuilder: (context, child, progress) => progress == null
                  ? child
                  : const Center(child: CircularProgressIndicator()),
              errorBuilder: (context, error, stack) => Container(
                color: theme.colorScheme.surfaceContainerHighest,
                alignment: Alignment.center,
                child: const Icon(Icons.broken_image, size: 48),
              ),
            ),
          ),
          Row(
            children: [
              IconButton(
                tooltip: likes?.likedByMe == true ? 'Quitar like' : 'Me gusta',
                onPressed: likes == null ? null : _toggleLike,
                icon: Icon(
                  likes?.likedByMe == true ? Icons.favorite : Icons.favorite_border,
                  color: likes?.likedByMe == true ? Colors.red : null,
                ),
              ),
              Text(likes == null ? '…' : '${likes.count}'),
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'Comentarios',
                onPressed: _openComments,
                icon: const Icon(Icons.chat_bubble_outline),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Text(photo.title, style: theme.textTheme.titleMedium),
                    ),
                    if (photo.category != null)
                      Chip(
                        avatar: const Icon(Icons.sell_outlined, size: 16),
                        label: Text(photo.category!),
                        visualDensity: VisualDensity.compact,
                      ),
                  ],
                ),
                if (photo.description != null && photo.description!.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(photo.description!),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CommentsSheet extends StatefulWidget {
  const _CommentsSheet({required this.photo, required this.onError});

  final Photo photo;
  final void Function(Object error) onError;

  @override
  State<_CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends State<_CommentsSheet> {
  final _api = ApiClient.instance;
  final _controller = TextEditingController();
  late Future<List<PhotoComment>> _comments;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _comments = _api.getComments(widget.photo.id);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await _api.addComment(widget.photo.id, text);
      _controller.clear();
      setState(() {
        _comments = _api.getComments(widget.photo.id);
      });
    } catch (error) {
      if (mounted) widget.onError(error);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.6,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'Comentarios · ${widget.photo.title}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            Expanded(
              child: FutureBuilder<List<PhotoComment>>(
                future: _comments,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snapshot.hasError) {
                    return Center(child: Text(friendlyError(snapshot.error!)));
                  }
                  final comments = snapshot.data ?? const <PhotoComment>[];
                  if (comments.isEmpty) {
                    return const Center(child: Text('Sé el primero en comentar.'));
                  }
                  return ListView.builder(
                    itemCount: comments.length,
                    itemBuilder: (context, index) {
                      final comment = comments[index];
                      return ListTile(
                        leading: const Icon(Icons.person_outline),
                        title: Text(comment.author?.displayName ?? 'Usuario'),
                        subtitle: Text(comment.content),
                      );
                    },
                  );
                },
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _controller,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _send(),
                        decoration: const InputDecoration(
                          hintText: 'Escribe un comentario…',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      tooltip: 'Enviar',
                      onPressed: _sending ? null : _send,
                      icon: const Icon(Icons.send),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NewPhotoSheet extends StatefulWidget {
  const _NewPhotoSheet({
    required this.categories,
    required this.onError,
    this.initialCategory,
  });

  final List<String> categories;
  final String? initialCategory;
  final void Function(Object error) onError;

  @override
  State<_NewPhotoSheet> createState() => _NewPhotoSheetState();
}

class _NewPhotoSheetState extends State<_NewPhotoSheet> {
  static const _maxBytes = 10 * 1024 * 1024; // mismo límite que el backend

  final _picker = ImagePicker();
  final _title = TextEditingController();
  final _description = TextEditingController();
  late String? _category = widget.initialCategory;

  Uint8List? _imageBytes;
  String _imageName = 'foto.jpg';
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      // Se reduce la foto para que suba rápido y pese menos en el servidor.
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
    if (bytes == null || title.isEmpty || category == null) {
      setState(() => _error = 'Elige una imagen y escribe el título y la categoría');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ApiClient.instance.uploadPhoto(
        bytes: bytes,
        filename: _imageName,
        title: title,
        category: category,
        description: _description.text.trim(),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      if (error is ApiException && error.statusCode == 401) {
        widget.onError(error);
      } else {
        setState(() => _error = friendlyError(error));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bytes = _imageBytes;

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Publicar foto', style: theme.textTheme.titleLarge),
            const SizedBox(height: 12),

            // Vista previa o espacio para elegir la imagen
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: AspectRatio(
                aspectRatio: 4 / 3,
                child: bytes != null
                    ? Image.memory(bytes, fit: BoxFit.cover)
                    : InkWell(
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
                      ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _saving ? null : () => _pickImage(ImageSource.gallery),
                    icon: const Icon(Icons.photo_library_outlined),
                    label: Text(bytes == null ? 'Galería' : 'Cambiar'),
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
              onChanged: (value) => setState(() => _category = value),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _description,
              maxLines: 2,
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
              child: _saving
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Publicar'),
            ),
          ],
        ),
      ),
    );
  }
}
