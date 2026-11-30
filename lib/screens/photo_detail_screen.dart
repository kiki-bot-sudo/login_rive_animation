import 'package:flutter/material.dart';

import '../services/api_client.dart';
import 'photo_form_sheet.dart';

/// Detalle de una foto: imagen grande, likes, comentarios y, si es tuya,
/// editar (PUT) o eliminar (DELETE).
///
/// Devuelve `true` al cerrarse si la foto se editó o se eliminó, para que el
/// catálogo se recargue.
class PhotoDetailScreen extends StatefulWidget {
  const PhotoDetailScreen({
    super.key,
    required this.photo,
    required this.categories,
  });

  final Photo photo;
  final List<String> categories;

  @override
  State<PhotoDetailScreen> createState() => _PhotoDetailScreenState();
}

class _PhotoDetailScreenState extends State<PhotoDetailScreen> {
  final _api = ApiClient.instance;
  final _commentCtrl = TextEditingController();

  late Photo _photo = widget.photo;
  LikeInfo? _likes;
  List<PhotoComment>? _comments;
  bool _busy = false;
  bool _sending = false;
  bool _changed = false;

  bool get _mine => _api.isMine(_photo);

  @override
  void initState() {
    super.initState();
    _loadLikes();
    _loadComments();
  }

  @override
  void dispose() {
    _commentCtrl.dispose();
    super.dispose();
  }

  void _showError(Object error) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(friendlyError(error))),
    );
  }

  Future<void> _loadLikes() async {
    try {
      final likes = await _api.getLikes(_photo.id);
      if (mounted) setState(() => _likes = likes);
    } catch (error) {
      _showError(error);
    }
  }

  Future<void> _loadComments() async {
    try {
      final comments = await _api.getComments(_photo.id);
      if (mounted) setState(() => _comments = comments);
    } catch (error) {
      _showError(error);
    }
  }

  Future<void> _toggleLike() async {
    final likes = _likes;
    if (likes == null || _busy) return;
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
        await _api.like(_photo.id);
      }
      _changed = true;
    } catch (error) {
      if (mounted) setState(() => _likes = likes);
      _showError(error);
    } finally {
      await _loadLikes();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendComment() async {
    final text = _commentCtrl.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await _api.addComment(_photo.id, text);
      _commentCtrl.clear();
      await _loadComments();
    } catch (error) {
      _showError(error);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _edit() async {
    final saved = await showPhotoForm(
      context,
      categories: widget.categories,
      editing: _photo,
    );
    if (!saved || !mounted) return;
    _changed = true;
    // Recargar la foto editada desde el backend.
    try {
      final photos = await _api.getPhotos();
      final updated = photos.where((p) => p.id == _photo.id);
      if (updated.isNotEmpty && mounted) setState(() => _photo = updated.first);
    } catch (error) {
      _showError(error);
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cambios guardados')),
      );
    }
  }

  Future<void> _delete() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.delete_outline),
        title: const Text('¿Eliminar esta foto?'),
        content: const Text(
          'También se borrarán sus likes y comentarios. Esta acción no se puede deshacer.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      await _api.deletePhoto(_photo.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Foto eliminada')),
      );
      Navigator.pop(context, true);
    } catch (error) {
      _showError(error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final author = _photo.author;
    final likes = _likes;
    final comments = _comments;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _changed);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_photo.title, overflow: TextOverflow.ellipsis),
          actions: [
            if (_mine) ...[
              IconButton(
                tooltip: 'Editar',
                icon: const Icon(Icons.edit_outlined),
                onPressed: _edit,
              ),
              IconButton(
                tooltip: 'Eliminar',
                icon: const Icon(Icons.delete_outline),
                onPressed: _delete,
              ),
            ],
          ],
        ),
        body: Column(
          children: [
            Expanded(
              child: ListView(
                children: [
                  Hero(
                    tag: 'photo-${_photo.id}',
                    child: AspectRatio(
                      aspectRatio: 4 / 3,
                      child: Image.network(
                        _api.resolveImageUrl(_photo.imageUrl),
                        fit: BoxFit.cover,
                        loadingBuilder: (context, child, progress) => progress == null
                            ? child
                            : const Center(child: CircularProgressIndicator()),
                        errorBuilder: (context, error, stack) => Container(
                          color: theme.colorScheme.surfaceContainerHighest,
                          alignment: Alignment.center,
                          child: const Icon(Icons.broken_image_outlined, size: 56),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: Row(
                      children: [
                        CircleAvatar(
                          backgroundImage: author?.profilePicture != null
                              ? NetworkImage(_api.resolveImageUrl(author!.profilePicture!))
                              : null,
                          child: author?.profilePicture == null
                              ? Text(
                                  (author?.displayName ?? '?').characters.first.toUpperCase(),
                                )
                              : null,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(author?.displayName ?? 'Usuario',
                                  style: theme.textTheme.titleSmall),
                              if (author != null)
                                Text('@${author.username}',
                                    style: theme.textTheme.bodySmall),
                            ],
                          ),
                        ),
                        if (_photo.category != null)
                          Chip(
                            avatar: const Icon(Icons.sell_outlined, size: 16),
                            label: Text(_photo.category!),
                            visualDensity: VisualDensity.compact,
                          ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 4, 16, 0),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: likes?.likedByMe == true ? 'Quitar like' : 'Me gusta',
                          onPressed: likes == null ? null : _toggleLike,
                          icon: Icon(
                            likes?.likedByMe == true ? Icons.favorite : Icons.favorite_border,
                            color: likes?.likedByMe == true ? Colors.red : null,
                          ),
                        ),
                        Text(likes == null ? '…' : '${likes.count} me gusta'),
                        const Spacer(),
                        const Icon(Icons.chat_bubble_outline, size: 18),
                        const SizedBox(width: 4),
                        Text(comments == null ? '…' : '${comments.length}'),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_photo.title, style: theme.textTheme.titleLarge),
                        if (_photo.description != null && _photo.description!.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(_photo.description!),
                        ],
                      ],
                    ),
                  ),
                  const Divider(),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                    child: Text('Comentarios', style: theme.textTheme.titleMedium),
                  ),
                  if (comments == null)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (comments.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: Text('Sé el primero en comentar.')),
                    )
                  else
                    for (final comment in comments)
                      ListTile(
                        leading: const CircleAvatar(child: Icon(Icons.person_outline)),
                        title: Text(comment.author?.displayName ?? 'Usuario'),
                        subtitle: Text(comment.content),
                      ),
                  const SizedBox(height: 16),
                ],
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _commentCtrl,
                        textInputAction: TextInputAction.send,
                        textCapitalization: TextCapitalization.sentences,
                        onSubmitted: (_) => _sendComment(),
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
                      onPressed: _sending ? null : _sendComment,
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
