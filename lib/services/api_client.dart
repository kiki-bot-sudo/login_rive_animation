import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Convierte cualquier error en un mensaje claro para el usuario, sin
/// detalles técnicos (excepciones, trazas, etc.).
String friendlyError(Object error) {
  if (error is ApiException) {
    final translated = _translateBackendMessage(error.message);
    return switch (error.statusCode) {
      401 => 'Your session expired. Please sign in again.',
      403 => translated ?? 'You do not have permission to do this.',
      404 => 'It no longer exists. Pull down to refresh.',
      413 => 'The image is larger than 10 MB.',
      400 => translated ?? 'Some of the data is not valid. Please check it and try again.',
      409 => translated ?? 'This conflicts with existing data.',
      _ => 'The server had a problem. Please try again.',
    };
  }
  if (error is TimeoutException) {
    return 'The server took too long to respond. Please try again.';
  }
  if (error is http.ClientException) {
    return 'Could not reach the server. Check your connection.';
  }
  return 'Something went wrong. Please try again.';
}

/// El backend responde en español; la app se muestra en inglés. Traduce los
/// mensajes conocidos del backend (o devuelve null si no lo reconoce).
String? _translateBackendMessage(String message) {
  final m = message.toLowerCase();
  const translations = <String, String>{
    'categoría': 'Choose a valid category.',
    'título no puede estar vacío': 'The title cannot be empty.',
    'solo se permiten imágenes': 'Only JPG, PNG, WEBP or GIF images are allowed.',
    'imagen está vacía': 'The image is empty.',
    'url de imagen': 'The photo needs an image.',
    'pesa más de 10 mb': 'The image is larger than 10 MB.',
    'falta la imagen': 'The image is missing or the upload was incomplete.',
    'ya dio like': 'You already liked this photo.',
    'username ya está registrado': 'That username is already taken.',
    'email ya está registrado': 'That email is already registered.',
    'username debe tener': 'The username must have 3 to 50 letters, numbers, dots or underscores.',
    'username no puede estar vacío': 'The username cannot be empty.',
    'comentario no puede estar vacío': 'The comment cannot be empty.',
    'solo el dueño puede editar': 'Only the owner can edit this photo.',
    'solo el dueño puede borrar': 'Only the owner can delete this photo.',
    'tus propios likes': 'You can only remove your own likes.',
    'tu propia cuenta': 'You can only delete your own account.',
    'correo o contraseña incorrectos': 'Incorrect email or password.',
    'supabase': 'The image could not be saved. Please try again.',
  };
  for (final entry in translations.entries) {
    if (m.contains(entry.key)) return entry.value;
  }
  return null;
}

/// Nombre en inglés de cada categoría. En la base de datos se guardan en
/// español (Paisaje, Retrato…); aquí solo se traducen para mostrarlas.
String categoryLabel(String category) => const {
      'Paisaje': 'Landscape',
      'Retrato': 'Portrait',
      'Urbano': 'Urban',
      'Naturaleza': 'Nature',
      'Animales': 'Animals',
      'Arquitectura': 'Architecture',
      'Comida': 'Food',
      'Atardecer': 'Sunset',
    }[category] ??
    category;

/// Error devuelto por el backend socialnetwork, con el mensaje que envía
/// `GlobalExceptionHandler` en el campo "message".
class ApiException implements Exception {
  ApiException(this.statusCode, this.message);

  final int statusCode;
  final String message;

  @override
  String toString() => message;
}

class Author {
  Author({
    required this.id,
    required this.username,
    this.name,
    this.email,
    this.profilePicture,
  });

  factory Author.fromJson(Map<String, dynamic> json) => Author(
        id: (json['id'] as num).toInt(),
        username: json['username']?.toString() ?? '',
        name: json['name']?.toString(),
        email: json['email']?.toString(),
        profilePicture: json['profilePicture']?.toString(),
      );

  final int id;
  final String username;
  final String? name;
  final String? email;
  final String? profilePicture;

  String get displayName => (name == null || name!.isEmpty) ? username : name!;
}

class Photo {
  Photo({
    required this.id,
    required this.title,
    required this.imageUrl,
    this.description,
    this.category,
    this.author,
  });

  factory Photo.fromJson(Map<String, dynamic> json) => Photo(
        id: (json['id'] as num).toInt(),
        title: json['title']?.toString() ?? '',
        description: json['description']?.toString(),
        imageUrl: json['imageUrl']?.toString() ?? '',
        category: json['category']?.toString(),
        author: json['user'] is Map<String, dynamic>
            ? Author.fromJson(json['user'] as Map<String, dynamic>)
            : null,
      );

  final int id;
  final String title;
  final String? description;
  final String imageUrl;
  final String? category;
  final Author? author;
}

class PhotoComment {
  PhotoComment({required this.id, required this.content, this.author});

  factory PhotoComment.fromJson(Map<String, dynamic> json) => PhotoComment(
        id: (json['id'] as num).toInt(),
        content: json['content']?.toString() ?? '',
        author: json['user'] is Map<String, dynamic>
            ? Author.fromJson(json['user'] as Map<String, dynamic>)
            : null,
      );

  final int id;
  final String content;
  final Author? author;
}

/// Likes de una foto: cuántos tiene y, si el usuario actual ya dio like,
/// el ID de ese like (necesario para quitarlo).
class LikeInfo {
  LikeInfo({required this.count, this.myLikeId});

  final int count;
  final int? myLikeId;

  bool get likedByMe => myLikeId != null;
}

/// Cliente del backend socialnetwork (Spring Boot + JWT).
///
/// El token se guarda en memoria mientras la app está abierta; al cerrarla
/// hay que volver a iniciar sesión (el JWT del backend dura 1 hora).
class ApiClient {
  ApiClient._();

  static final ApiClient instance = ApiClient._();

  static const Duration _timeout = Duration(seconds: 15);

  String? _token;
  String? _email;

  bool get isLoggedIn => _token != null;
  String? get email => _email;

  /// URL del backend. Se puede cambiar con
  /// `flutter run --dart-define=API_BASE_URL=http://mi-servidor:8090`.
  /// En el emulador de Android, 10.0.2.2 es la computadora donde corre Spring Boot.
  String get baseUrl {
    const configured = String.fromEnvironment('API_BASE_URL');
    if (configured.isNotEmpty) return configured;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:8090';
    }
    // 127.0.0.1 en vez de localhost: en Windows, localhost puede resolverse
    // primero a IPv6 y la conexión se queda colgada.
    return 'http://127.0.0.1:8090';
  }

  Map<String, String> get _headers => {
        'Content-Type': 'application/json; charset=utf-8',
        if (_token != null) 'Authorization': 'Bearer $_token',
      };

  Uri _uri(String path) => Uri.parse('$baseUrl$path');

  Future<dynamic> _send(
    Future<http.Response> request, {
    Duration timeout = _timeout,
  }) async {
    final response = await request.timeout(timeout);
    final body = response.bodyBytes.isEmpty
        ? null
        : jsonDecode(utf8.decode(response.bodyBytes));

    if (response.statusCode >= 200 && response.statusCode < 300) return body;

    if (response.statusCode == 401) logout();
    final message = body is Map && body['message'] != null
        ? body['message'].toString()
        : 'The server responded with HTTP ${response.statusCode}';
    throw ApiException(response.statusCode, message);
  }

  Future<dynamic> _get(String path) => _send(http.get(_uri(path), headers: _headers));

  Future<dynamic> _post(String path, Object body) =>
      _send(http.post(_uri(path), headers: _headers, body: jsonEncode(body)));

  Future<dynamic> _delete(String path) =>
      _send(http.delete(_uri(path), headers: _headers));

  // ---------------------------------------------------------------- Sesión

  /// Cambia el ID token de Firebase por un JWT del backend.
  ///
  /// El backend verifica la firma de Google, así que la contraseña nunca se
  /// envía al backend: Firebase es quien la valida (y la recupera). Si el correo
  /// aún no tiene cuenta en el backend, se crea con [username] y [name]; si no
  /// se indica username, el backend lo deriva del correo.
  ///
  /// Lanza [ApiException] 401 si el token no es válido y 409 si el username
  /// pedido ya está ocupado.
  Future<void> loginWithFirebase(
    String idToken, {
    required String email,
    String? username,
    String? name,
  }) async {
    final data = await _post('/auth/firebase', {
      'idToken': idToken,
      if (username != null && username.isNotEmpty) 'username': username,
      if (name != null && name.isNotEmpty) 'name': name,
    });
    _token = (data as Map<String, dynamic>)['token'] as String;
    _email = email.trim().toLowerCase();
  }

  void logout() {
    _token = null;
    _email = null;
  }
  // ---------------------------------------------------------------- Fotos

  Future<List<Photo>> getPhotos() async {
    final data = await _get('/api/photographs') as List<dynamic>;
    final photos = data.whereType<Map<String, dynamic>>().map(Photo.fromJson).toList();
    // Las más recientes primero.
    photos.sort((a, b) => b.id.compareTo(a.id));
    return photos;
  }

  /// Categorías válidas, definidas por el backend.
  Future<List<String>> getCategories() async {
    final data = await _get('/api/photographs/categories') as List<dynamic>;
    return data.map((c) => c.toString()).toList();
  }

  /// Publica una foto subiendo el archivo de imagen (JPG, PNG, WEBP o GIF,
  /// máximo 10 MB). El backend la guarda y la sirve en /uploads/….
  Future<Photo> uploadPhoto({
    required Uint8List bytes,
    required String filename,
    required String title,
    required String category,
    String? description,
  }) async {
    final request = http.MultipartRequest('POST', _uri('/api/photographs/upload'))
      ..headers.addAll({if (_token != null) 'Authorization': 'Bearer $_token'})
      ..fields['title'] = title
      ..fields['category'] = category
      ..files.add(http.MultipartFile.fromBytes('file', bytes, filename: filename));
    if (description != null && description.isNotEmpty) {
      request.fields['description'] = description;
    }

    final data = await _send(
      request.send().then(http.Response.fromStream),
      // Subir una foto puede tardar más que una petición normal.
      timeout: const Duration(seconds: 90),
    );
    return Photo.fromJson(data as Map<String, dynamic>);
  }

  /// Las imágenes subidas se guardan como rutas del servidor (/uploads/…);
  /// aquí se convierten en direcciones completas. Las URLs externas no cambian.
  String resolveImageUrl(String url) => url.startsWith('/') ? '$baseUrl$url' : url;

  /// true si la foto es del usuario que inició sesión (puede editarla o borrarla).
  bool isMine(Photo photo) {
    final email = photo.author?.email?.toLowerCase();
    return email != null && email == _email;
  }

  /// Edita una foto propia (PUT). [bytes] es opcional: solo si se cambia la imagen.
  Future<Photo> updatePhoto({
    required int id,
    required String title,
    required String category,
    String? description,
    Uint8List? bytes,
    String filename = 'photo.jpg',
  }) async {
    final request = http.MultipartRequest('PUT', _uri('/api/photographs/$id'))
      ..headers.addAll({if (_token != null) 'Authorization': 'Bearer $_token'})
      ..fields['title'] = title
      ..fields['category'] = category
      ..fields['description'] = description ?? '';
    if (bytes != null) {
      request.files.add(http.MultipartFile.fromBytes('file', bytes, filename: filename));
    }
    final data = await _send(
      request.send().then(http.Response.fromStream),
      timeout: const Duration(seconds: 90),
    );
    return Photo.fromJson(data as Map<String, dynamic>);
  }

  /// Borra una foto propia (DELETE). El backend también borra su imagen.
  Future<void> deletePhoto(int id) => _delete('/api/photographs/$id');

  // ---------------------------------------------------------------- Likes

  Future<LikeInfo> getLikes(int photoId) async {
    final data = await _get('/api/likes/photograph/$photoId') as List<dynamic>;
    int? mine;
    for (final like in data.whereType<Map<String, dynamic>>()) {
      final user = like['user'];
      if (user is Map && user['email'] == _email) {
        mine = (like['id'] as num).toInt();
        break;
      }
    }
    return LikeInfo(count: data.length, myLikeId: mine);
  }

  Future<void> like(int photoId) => _post('/api/likes', {
        'photograph': {'id': photoId},
      });

  Future<void> unlike(int likeId) => _delete('/api/likes/$likeId');

  // ---------------------------------------------------------------- Comentarios

  Future<List<PhotoComment>> getComments(int photoId) async {
    final data = await _get('/api/comments/photograph/$photoId') as List<dynamic>;
    return data.whereType<Map<String, dynamic>>().map(PhotoComment.fromJson).toList();
  }

  Future<PhotoComment> addComment(int photoId, String content) async {
    final data = await _post('/api/comments', {
      'content': content,
      'photograph': {'id': photoId},
    });
    return PhotoComment.fromJson(data as Map<String, dynamic>);
  }
}
