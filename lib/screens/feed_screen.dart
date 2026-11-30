import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' show ClientException;

import '../services/api_client.dart';
import 'login_screen.dart';
import 'photo_detail_screen.dart';
import 'photo_form_sheet.dart';
import 'settings_screen.dart';

/// Catálogo de fotos: cuadrícula de tarjetas con buscador, filtros por
/// categoría y CRUD (crear aquí; leer, editar y eliminar en el detalle).
class FeedScreen extends StatefulWidget {
  const FeedScreen({super.key});

  @override
  State<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends State<FeedScreen> {
  final _api = ApiClient.instance;
  final _searchCtrl = TextEditingController();
  late Future<List<Photo>> _photos;

  /// Categorías que define el backend y la elegida en el filtro (null = todas).
  List<String> _categories = const [];
  String? _selectedCategory;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _photos = _api.getPhotos();
    _loadCategories();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadCategories() async {
    try {
      final categories = await _api.getCategories();
      if (mounted) setState(() => _categories = categories);
    } catch (_) {
      // Sin categorías el catálogo sigue funcionando; solo no se muestran los chips.
    }
  }

  Future<void> _reload() async {
    final next = _api.getPhotos();
    // Con llaves: setState no puede recibir una función que devuelva un Future.
    setState(() {
      _photos = next;
    });
    if (_categories.isEmpty) unawaited(_loadCategories());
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

  Future<void> _openSettings() async {
    int? count;
    try {
      final photos = await _photos;
      count = photos.where(_api.isMine).length;
    } catch (_) {}
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => SettingsScreen(photoCount: count)),
    );
  }

  Future<void> _create() async {
    final saved = await showPhotoForm(
      context,
      categories: _categories,
      initialCategory: _selectedCategory,
    );
    if (saved) {
      await _reload();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Photo posted!')),
        );
      }
    }
  }

  Future<void> _openDetail(Photo photo) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => PhotoDetailScreen(photo: photo, categories: _categories),
      ),
    );
    if (changed == true) await _reload();
  }

  List<Photo> _filter(List<Photo> all) {
    final q = _query.trim().toLowerCase();
    return all.where((p) {
      if (_selectedCategory != null && p.category != _selectedCategory) return false;
      if (q.isEmpty) return true;
      return p.title.toLowerCase().contains(q) ||
          (p.description?.toLowerCase().contains(q) ?? false) ||
          (p.author?.username.toLowerCase().contains(q) ?? false);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Photo catalog'),
        actions: [
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: _openSettings,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _categories.isEmpty ? null : _create,
        icon: const Icon(Icons.add_a_photo),
        label: const Text('Post'),
      ),
      body: FutureBuilder<List<Photo>>(
        future: _photos,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            final error = snapshot.error!;
            if (error is ApiException && error.statusCode == 401) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Your session expired. Please sign in again.')),
                );
                _logout();
              });
            }
            return _ErrorView(error: error, onRetry: _reload);
          }

          final all = snapshot.data ?? const <Photo>[];
          final photos = _filter(all);

          return RefreshIndicator(
            onRefresh: _reload,
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverToBoxAdapter(child: _buildSearchAndFilters(all)),
                if (photos.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: _EmptyView(
                      message: all.isEmpty
                          ? 'No photos yet.\nPost the first one!'
                          : 'No photos match your search.',
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 96),
                    sliver: SliverGrid(
                      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 260,
                        mainAxisSpacing: 12,
                        crossAxisSpacing: 12,
                        childAspectRatio: 0.72,
                      ),
                      delegate: SliverChildBuilderDelegate(
                        (context, index) => _PhotoTile(
                          key: ValueKey(photos[index].id),
                          photo: photos[index],
                          onTap: () => _openDetail(photos[index]),
                        ),
                        childCount: photos.length,
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildSearchAndFilters(List<Photo> all) {
    int countFor(String? category) => category == null
        ? all.length
        : all.where((p) => p.category == category).length;

    Widget chip(String? category) => Padding(
          padding: const EdgeInsets.only(right: 8),
          child: ChoiceChip(
            label: Text(
              '${category == null ? 'All' : categoryLabel(category)} (${countFor(category)})',
            ),
            selected: _selectedCategory == category,
            onSelected: (_) => setState(() => _selectedCategory = category),
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: SearchBar(
            controller: _searchCtrl,
            hintText: 'Search by title, description or username',
            leading: const Icon(Icons.search),
            elevation: const WidgetStatePropertyAll(0),
            trailing: [
              if (_query.isNotEmpty)
                IconButton(
                  tooltip: 'Clear',
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    _searchCtrl.clear();
                    setState(() => _query = '');
                  },
                ),
            ],
            onChanged: (value) => setState(() => _query = value),
          ),
        ),
        if (_categories.isNotEmpty)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
            child: Row(children: [chip(null), for (final c in _categories) chip(c)]),
          ),
      ],
    );
  }
}

/// Tarjeta del catálogo: imagen, nombre, categoría, autor y likes.
/// En una red social, en lugar de precio y stock se muestran los likes y una
/// etiqueta naranja "Popular" cuando la foto tiene 3 o más.
class _PhotoTile extends StatefulWidget {
  const _PhotoTile({super.key, required this.photo, required this.onTap});

  final Photo photo;
  final VoidCallback onTap;

  @override
  State<_PhotoTile> createState() => _PhotoTileState();
}

class _PhotoTileState extends State<_PhotoTile> {
  static const _popularFrom = 3;
  int? _likes;

  @override
  void initState() {
    super.initState();
    ApiClient.instance.getLikes(widget.photo.id).then((info) {
      if (mounted) setState(() => _likes = info.count);
    }).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final photo = widget.photo;
    final theme = Theme.of(context);
    final likes = _likes;
    final popular = (likes ?? 0) >= _popularFrom;

    return Card(
      elevation: 0,
      color: theme.colorScheme.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: InkWell(
        onTap: widget.onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Hero(
                    tag: 'photo-${photo.id}',
                    child: Image.network(
                      ApiClient.instance.resolveImageUrl(photo.imageUrl),
                      fit: BoxFit.cover,
                      loadingBuilder: (context, child, progress) => progress == null
                          ? child
                          : Container(
                              color: theme.colorScheme.surfaceContainerHighest,
                              alignment: Alignment.center,
                              child: const CircularProgressIndicator(strokeWidth: 2),
                            ),
                      errorBuilder: (context, error, stack) => Container(
                        color: theme.colorScheme.surfaceContainerHighest,
                        alignment: Alignment.center,
                        child: const Icon(Icons.broken_image_outlined, size: 40),
                      ),
                    ),
                  ),
                  if (popular)
                    Positioned(
                      top: 8,
                      left: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.orange.shade700,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.local_fire_department, size: 14, color: Colors.white),
                            SizedBox(width: 2),
                            Text(
                              'Popular',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    photo.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '@${photo.author?.username ?? 'user'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      if (photo.category != null)
                        Flexible(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.secondaryContainer,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              categoryLabel(photo.category!),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onSecondaryContainer,
                              ),
                            ),
                          ),
                        ),
                      const Spacer(),
                      Icon(
                        Icons.favorite,
                        size: 16,
                        color: popular ? Colors.orange.shade700 : Colors.red.shade300,
                      ),
                      const SizedBox(width: 2),
                      Text(likes == null ? '…' : '$likes',
                          style: theme.textTheme.labelMedium),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Vista amigable cuando falla la carga: "Servidor no disponible" + Reintentar.
class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.error, required this.onRetry});

  final Object error;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final offline = error is ClientException || error is TimeoutException;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              offline ? Icons.cloud_off_rounded : Icons.error_outline,
              size: 72,
              color: theme.colorScheme.error,
            ),
            const SizedBox(height: 16),
            Text(
              offline ? 'Server unavailable' : 'Could not load the photos',
              style: theme.textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              offline
                  ? 'We could not reach the server. Make sure it is running '
                      'and check your connection, then try again.'
                  : friendlyError(error),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyView extends StatelessWidget {
  const _EmptyView({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.photo_library_outlined,
                size: 64, color: Theme.of(context).colorScheme.outline),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}
