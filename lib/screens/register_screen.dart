import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' show ClientException;

import '../services/api_client.dart';
import 'feed_screen.dart';

/// Registro: crea la cuenta en Firebase y en el backend socialnetwork con el
/// mismo correo y contraseña, para que el login funcione en ambos.
class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _usernameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();

  bool _isObscure = true;
  bool _isLoading = false;
  String? _error;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _usernameCtrl.dispose();
    _emailCtrl.dispose();
    _passCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------ Validaciones

  String? _validateUsername(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return 'Elige un nombre de usuario';
    if (v.length < 3 || v.length > 50) return 'Entre 3 y 50 caracteres';
    if (!RegExp(r'^[A-Za-z0-9_.]+$').hasMatch(v)) {
      return 'Solo letras, números, punto y guion bajo';
    }
    return null;
  }

  String? _validateEmail(String? value) {
    final v = value?.trim() ?? '';
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(v)) {
      return 'Email no válido';
    }
    return null;
  }

  // Las reglas de complejidad van aquí (registro), no en el login.
  String? _validatePassword(String? value) {
    final v = value ?? '';
    if (v.length < 8) return 'Mínimo 8 caracteres';
    if (!RegExp(r'[a-z]').hasMatch(v) || !RegExp(r'[A-Z]').hasMatch(v)) {
      return 'Usa mayúsculas y minúsculas';
    }
    if (!RegExp(r'\d').hasMatch(v)) return 'Incluye al menos un número';
    if (!RegExp(r'[^A-Za-z0-9]').hasMatch(v)) {
      return 'Incluye al menos un símbolo';
    }
    return null;
  }

  String? _validateConfirm(String? value) =>
      value == _passCtrl.text ? null : 'Las contraseñas no coinciden';

  // ------------------------------------------------------------ Registro

  Future<void> _onRegister() async {
    if (_isLoading) return;
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) return;

    final name = _nameCtrl.text.trim();
    final username = _usernameCtrl.text.trim();
    final email = _emailCtrl.text.trim();
    final pass = _passCtrl.text;
    final api = ApiClient.instance;

    setState(() {
      _isLoading = true;
      _error = null;
    });

    UserCredential? firebaseUser;
    try {
      // 1. Cuenta en Firebase.
      firebaseUser = await FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: email,
        password: pass,
      );
      if (name.isNotEmpty) {
        await firebaseUser.user?.updateDisplayName(name);
      }

      // 2. Cuenta en el backend: se envía el ID token de Firebase (no la
      // contraseña). Si el correo ya existía en el backend (p. ej. un usuario de
      // los datos de prueba), solo se vincula; si no, se crea con este username.
      final idToken = await firebaseUser.user!.getIdToken();
      await api.loginWithFirebase(
        idToken!,
        email: email,
        username: username,
        name: name,
      );

      if (!mounted) return;
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute<void>(builder: (_) => const FeedScreen()),
        (_) => false,
      );
    } on FirebaseAuthException catch (error) {
      _fail(switch (error.code) {
        'email-already-in-use' =>
          'Ya existe una cuenta con este correo. Inicia sesión.',
        'invalid-email' => 'El correo no es válido',
        'weak-password' => 'La contraseña es demasiado débil',
        'network-request-failed' => 'Sin conexión. Revisa tu internet',
        'operation-not-allowed' =>
          'El registro con correo no está habilitado en Firebase',
        _ => 'No se pudo crear la cuenta. Inténtalo de nuevo',
      });
    } on ApiException catch (error) {
      await _rollbackFirebase(firebaseUser);
      _fail(switch (error.statusCode) {
        409 => 'Ese nombre de usuario ya está ocupado. Elige otro.',
        400 => error.message, // p. ej. formato de username inválido
        _ => 'No se pudo crear la cuenta. Inténtalo de nuevo',
      });
    } on ClientException {
      await _rollbackFirebase(firebaseUser);
      _fail(
        'No se pudo conectar con el servidor de fotos (${api.baseUrl}). '
        '¿Está corriendo el backend?',
      );
    } on TimeoutException {
      await _rollbackFirebase(firebaseUser);
      _fail('El servidor de fotos tardó demasiado en responder');
    } catch (error) {
      await _rollbackFirebase(firebaseUser);
      debugPrint('Error inesperado al registrarse: $error');
      _fail('Ocurrió un error inesperado');
    }
  }

  /// Si el backend falló, borrar la cuenta recién creada en Firebase para
  /// que las dos cuentas no queden desincronizadas y se pueda reintentar.
  Future<void> _rollbackFirebase(UserCredential? credential) async {
    ApiClient.instance.logout();
    try {
      await credential?.user?.delete();
    } catch (error) {
      debugPrint('No se pudo deshacer la cuenta de Firebase: $error');
    }
    await FirebaseAuth.instance.signOut();
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _isLoading = false;
      _error = message;
    });
  }

  // ------------------------------------------------------------ UI

  InputDecoration _decoration(String label, IconData icon, {Widget? suffix}) =>
      InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon),
        suffixIcon: suffix,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Crear cuenta')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Form(
            key: _formKey,
            child: AutofillGroup(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    controller: _nameCtrl,
                    textInputAction: TextInputAction.next,
                    textCapitalization: TextCapitalization.words,
                    autofillHints: const [AutofillHints.name],
                    decoration: _decoration('Nombre (opcional)', Icons.badge),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _usernameCtrl,
                    textInputAction: TextInputAction.next,
                    autocorrect: false,
                    autofillHints: const [AutofillHints.newUsername],
                    validator: _validateUsername,
                    decoration: _decoration('Usuario', Icons.alternate_email),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    autocorrect: false,
                    autofillHints: const [AutofillHints.email],
                    validator: _validateEmail,
                    decoration: _decoration('Email', Icons.email),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _passCtrl,
                    obscureText: _isObscure,
                    textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.newPassword],
                    validator: _validatePassword,
                    decoration: _decoration(
                      'Contraseña',
                      Icons.lock,
                      suffix: IconButton(
                        tooltip: _isObscure ? 'Mostrar' : 'Ocultar',
                        icon: Icon(
                          _isObscure ? Icons.visibility : Icons.visibility_off,
                        ),
                        onPressed: () =>
                            setState(() => _isObscure = !_isObscure),
                      ),
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.only(left: 12, top: 4),
                    child: Text(
                      'Mínimo 8 caracteres, con mayúscula, minúscula, número y símbolo',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _confirmCtrl,
                    obscureText: _isObscure,
                    textInputAction: TextInputAction.done,
                    validator: _validateConfirm,
                    onFieldSubmitted: (_) => _onRegister(),
                    decoration: _decoration(
                      'Confirmar contraseña',
                      Icons.lock_outline,
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: _isLoading ? null : _onRegister,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(50),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: _isLoading
                        ? const SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(strokeWidth: 2.5),
                          )
                        : const Text('Crear cuenta'),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: _isLoading ? null : () => Navigator.pop(context),
                    child: const Text('Ya tengo cuenta, iniciar sesión'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
