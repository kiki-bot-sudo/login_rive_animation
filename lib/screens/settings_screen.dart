import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../services/api_client.dart';
import 'login_screen.dart';

/// Pantalla de Configuración con el gafete de perfil del usuario autenticado
/// (datos de FirebaseAuth.instance.currentUser) y la opción de cerrar sesión.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, this.photoCount});

  /// Número de fotos publicadas por el usuario (opcional).
  final int? photoCount;

  static String _formatDate(DateTime? date) {
    if (date == null) return '—';
    const months = [
      'ene', 'feb', 'mar', 'abr', 'may', 'jun',
      'jul', 'ago', 'sep', 'oct', 'nov', 'dic',
    ];
    final local = date.toLocal();
    return '${local.day} ${months[local.month - 1]} ${local.year}';
  }

  static String _providerName(User user) {
    final ids = user.providerData.map((p) => p.providerId).toSet();
    if (ids.contains('google.com')) return 'Google';
    if (ids.contains('password')) return 'Correo y contraseña';
    return ids.isEmpty ? '—' : ids.join(', ');
  }

  Future<void> _logout(BuildContext context) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('¿Cerrar sesión?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Cerrar sesión'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    ApiClient.instance.logout();
    await FirebaseAuth.instance.signOut();
    try {
      // Para que la próxima vez se pueda elegir otra cuenta de Google.
      await GoogleSignIn.instance.signOut();
    } catch (_) {
      // No se había iniciado sesión con Google (o es web).
    }
    if (!context.mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    if (user == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Configuración')),
        body: const Center(child: Text('No hay una sesión activa.')),
      );
    }

    final name = (user.displayName?.isNotEmpty ?? false)
        ? user.displayName!
        : (user.email ?? 'Usuario').split('@').first;
    final initial = name.characters.first.toUpperCase();

    return Scaffold(
      appBar: AppBar(title: const Text('Configuración')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // ------------------------------------------------ Gafete de perfil
          Card(
            elevation: 0,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
            child: Column(
              children: [
                Container(
                  height: 64,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [scheme.primary, scheme.tertiary],
                    ),
                  ),
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Text(
                    'GAFETE DE PERFIL',
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: scheme.onPrimary,
                      letterSpacing: 2,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Container(
                  color: scheme.surfaceContainerHigh,
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
                  child: Column(
                    children: [
                      CircleAvatar(
                        radius: 44,
                        backgroundColor: scheme.primaryContainer,
                        backgroundImage:
                            user.photoURL != null ? NetworkImage(user.photoURL!) : null,
                        child: user.photoURL == null
                            ? Text(
                                initial,
                                style: theme.textTheme.headlineLarge?.copyWith(
                                  color: scheme.onPrimaryContainer,
                                ),
                              )
                            : null,
                      ),
                      const SizedBox(height: 12),
                      Text(name, style: theme.textTheme.titleLarge),
                      Text(user.email ?? '—', style: theme.textTheme.bodyMedium),
                      if (photoCount != null) ...[
                        const SizedBox(height: 8),
                        Chip(
                          avatar: const Icon(Icons.photo_library_outlined, size: 18),
                          label: Text(
                            '$photoCount ${photoCount == 1 ? 'foto publicada' : 'fotos publicadas'}',
                          ),
                        ),
                      ],
                      const Divider(height: 28),
                      _BadgeRow(
                        icon: Icons.fingerprint,
                        label: 'UID',
                        value: user.uid,
                        copyable: true,
                      ),
                      _BadgeRow(
                        icon: Icons.event_outlined,
                        label: 'Miembro desde',
                        value: _formatDate(user.metadata.creationTime),
                      ),
                      _BadgeRow(
                        icon: Icons.login,
                        label: 'Último acceso',
                        value: _formatDate(user.metadata.lastSignInTime),
                      ),
                      _BadgeRow(
                        icon: Icons.verified_user_outlined,
                        label: 'Proveedor',
                        value: _providerName(user),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          // ------------------------------------------------ Preferencias
          Text('Cuenta', style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          Card(
            elevation: 0,
            color: scheme.surfaceContainerLow,
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.dns_outlined),
                  title: const Text('Servidor'),
                  subtitle: Text(ApiClient.instance.baseUrl),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: Icon(Icons.logout, color: scheme.error),
                  title: Text('Cerrar sesión', style: TextStyle(color: scheme.error)),
                  onTap: () => _logout(context),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BadgeRow extends StatelessWidget {
  const _BadgeRow({
    required this.icon,
    required this.label,
    required this.value,
    this.copyable = false,
  });

  final IconData icon;
  final String label;
  final String value;
  final bool copyable;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: theme.colorScheme.primary),
          const SizedBox(width: 12),
          SizedBox(
            width: 104,
            child: Text(label, style: theme.textTheme.labelLarge),
          ),
          Expanded(
            child: Text(
              value,
              style: theme.textTheme.bodyMedium,
              softWrap: true,
            ),
          ),
          if (copyable)
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'Copiar',
              icon: const Icon(Icons.copy, size: 18),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: value));
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('$label copiado')),
                );
              },
            ),
        ],
      ),
    );
  }
}
