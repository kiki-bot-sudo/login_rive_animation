import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' show ClientException;
import 'package:rive/rive.dart';

import '../config.dart';
import '../services/api_client.dart';
import 'feed_screen.dart';
import 'register_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  // Control para mostrar/ocultar contraseña
  bool _isObscure = true;
  bool _isLoading = false;

  // 1.1 Controlador de la animación
  StateMachineController? _controller;

  // 1.2 Entradas de la máquina de estados
  SMIBool? _isChecking;
  SMIBool? _isHandsUp;
  SMITrigger? _trigSuccess;
  SMITrigger? _trigFail;
  SMINumber? _numLook;

  // Momento en que el oso subió o bajó las manos por última vez.
  DateTime _handsChangedAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// Sube o baja las manos del oso y recuerda cuándo cambió.
  void _setHandsUp(bool value) {
    if (_isHandsUp != null && _isHandsUp!.value != value) {
      _handsChangedAt = DateTime.now();
    }
    _isHandsUp?.change(value);
  }

  /// Medido en el celular con el archivo .riv: trigSuccess se ignora durante
  /// ~2 s después de que el oso sube o baja las manos (con 1.5 s no celebra,
  /// con 2.0 s siempre). Por eso se espera lo que falte para llegar a 2.1 s
  /// antes de disparar la celebración.
  Future<void> _celebrate() async {
    _setHandsUp(false);
    const settle = Duration(milliseconds: 2100);
    final remaining = settle - DateTime.now().difference(_handsChangedAt);
    if (remaining > Duration.zero) await Future<void>.delayed(remaining);
    if (mounted) _trigSuccess?.fire();
  }

  // 3.2 Timer para detener la mirada
  Timer? _typingDebounce;

  // 2.1 FocusNodes
  final _emailFocusNode = FocusNode();
  final _passwordFocusNode = FocusNode();

  // 4.1 Controladores de texto
  final emailCtrl = TextEditingController();
  final passCtrl = TextEditingController();

  // 4.2 Errores de validación
  String? emailError;
  String? passError;

  // Mensaje global de error del login (credenciales, red, servidor).
  String? _globalError;

  // 4.3 Validar correo electrónico
  bool isValidEmail(String email) {
    final re = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');
    return re.hasMatch(email);
  }

  // Validar contraseña al iniciar sesión: solo se exige que no esté vacía.
  // Las reglas de complejidad corresponden al registro; aplicarlas aquí
  // bloquearía a usuarios con contraseñas creadas con otras reglas.
  bool isValidPassword(String pass) => pass.isNotEmpty;

  // 4.4 Acción del botón Login
  Future<void> _onLogin() async {
    if (_isLoading) return;

    final email = emailCtrl.text.trim();
    final pass = passCtrl.text;

    // Recalcular errores
    final emailTypedError = isValidEmail(email) ? null : 'Invalid email';

    final passwordTypedError = isValidPassword(pass)
        ? null
        : 'Enter your password';

    // 4.5 Actualizar la interfaz
    setState(() {
      emailError = emailTypedError;
      passError = passwordTypedError;
    });

    // 4.6 Cerrar teclado y bajar manos
    FocusScope.of(context).unfocus();
    _typingDebounce?.cancel();

    _setHandsUp(false);
    _isChecking?.change(false);
    _numLook?.value = 50;

    // 4.9 Si el formato es inválido, mostrar error y detener aquí.
    if (emailTypedError != null || passwordTypedError != null) {
      _trigFail?.fire();
      return;
    }

    setState(() {
      _isLoading = true;
      _globalError = null;
    });

    try {
      final credential = await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: email,
        password: pass,
      );

      // Firebase validó la contraseña; el backend recibe solo su ID token
      // firmado por Google y entrega su propio JWT.
      try {
        final idToken = await credential.user!.getIdToken();
        await ApiClient.instance.loginWithFirebase(idToken!, email: email);
      } catch (_) {
        // Sin token del backend no se puede usar la app: deshacer el login de Firebase.
        await FirebaseAuth.instance.signOut();
        rethrow;
      }

      if (!mounted) return;
      // El indicador de carga sigue visible mientras el oso termina de bajar las manos.
      await _celebrate();
      if (!mounted) return;
      setState(() => _isLoading = false);
      await Future<void>.delayed(const Duration(seconds: 2));

      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute<void>(builder: (_) => const FeedScreen()),
      );
    } on FirebaseAuthException catch (error) {
      _failLogin(switch (error.code) {
        // OWASP: mismo mensaje genérico para correo inexistente o contraseña
        // incorrecta, para no revelar qué cuentas existen.
        'user-not-found' ||
        'wrong-password' ||
        'invalid-credential' ||
        'invalid-email' ||
        'user-disabled' => _genericLoginError,
        'too-many-requests' =>
          'Too many attempts. Wait a few minutes and try again',
        'network-request-failed' =>
          'No connection. Check your internet and try again',
        _ => 'Could not sign in. Please try again',
      });
    } on ApiException catch (error) {
      _failLogin(
        error.statusCode == 401
            ? _genericLoginError
            : 'Could not sign in. Please try again',
      );
    } on ClientException {
      _failLogin(_serverUnavailableError);
    } on TimeoutException {
      _failLogin(_serverUnavailableError);
    } catch (error) {
      debugPrint('Unexpected sign-in error: $error');
      _failLogin('Could not sign in. Please try again');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  static const _genericLoginError = 'Incorrect email or password';
  static const _serverUnavailableError =
      'Could not reach the server. Please try again later';

  /// Inicio de sesión con Apple, integrado al flujo del osito.
  ///
  /// Usa el proveedor de Apple de Firebase: en iOS es nativo y en Android/web
  /// abre la página de Apple. Después, igual que con Google: el backend recibe
  /// el ID token de Firebase, el oso celebra y la app navega al catálogo.
  Future<void> _onAppleLogin() async {
    if (_isLoading) return;
    FocusScope.of(context).unfocus();
    _typingDebounce?.cancel();
    _isChecking?.change(false);
    _setHandsUp(false);
    setState(() {
      _isLoading = true;
      _globalError = null;
      emailError = null;
      passError = null;
    });

    try {
      final provider = AppleAuthProvider()
        ..addScope('email')
        ..addScope('name');
      final credential = kIsWeb
          ? await FirebaseAuth.instance.signInWithPopup(provider)
          : await FirebaseAuth.instance.signInWithProvider(provider);

      final user = credential.user!;
      try {
        final firebaseToken = await user.getIdToken();
        await ApiClient.instance.loginWithFirebase(
          firebaseToken!,
          email: user.email ?? '',
          name: user.displayName,
        );
      } catch (_) {
        await FirebaseAuth.instance.signOut();
        rethrow;
      }

      if (!mounted) return;
      await _celebrate();
      if (!mounted) return;
      setState(() => _isLoading = false);
      await Future<void>.delayed(const Duration(seconds: 2));
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute<void>(builder: (_) => const FeedScreen()),
      );
    } on FirebaseAuthException catch (error) {
      debugPrint('Firebase (Apple): ${error.code} ${error.message}');
      const cancelled = {
        'canceled',
        'web-context-canceled',
        'web-context-cancelled',
        'popup-closed-by-user',
        'cancelled-popup-request',
      };
      if (cancelled.contains(error.code)) {
        // El usuario cerró la ventana de Apple: no es un error.
        if (mounted) setState(() => _isLoading = false);
        return;
      }
      _failLogin(switch (error.code) {
        'operation-not-allowed' => 'Sign in with Apple is not enabled yet',
        'network-request-failed' => 'No connection. Check your internet and try again',
        'account-exists-with-different-credential' =>
          'This email is already linked to another sign-in method',
        _ => 'Could not sign in with Apple. Please try again',
      });
    } on ApiException catch (_) {
      _failLogin('Could not sign in. Please try again');
    } on ClientException {
      _failLogin(_serverUnavailableError);
    } on TimeoutException {
      _failLogin(_serverUnavailableError);
    } catch (error) {
      debugPrint('Unexpected Apple error: $error');
      _failLogin('Could not sign in with Apple. Please try again');
    } finally {
      if (mounted && _isLoading) setState(() => _isLoading = false);
    }
  }

  static bool _googleInitialized = false;

  /// Inicio de sesión con Google, integrado al flujo del osito: mismo indicador
  /// de carga, el oso celebra al entrar y la app navega al catálogo.
  ///
  /// - Web: ventana emergente de Firebase (signInWithPopup).
  /// - Android/iOS: paquete google_sign_in → idToken de Google → Firebase.
  /// Después, igual que con correo: el backend recibe el ID token de Firebase.
  Future<void> _onGoogleLogin() async {
    if (_isLoading) return;
    FocusScope.of(context).unfocus();
    _typingDebounce?.cancel();
    _isChecking?.change(false);
    _setHandsUp(false);
    setState(() {
      _isLoading = true;
      _globalError = null;
      emailError = null;
      passError = null;
    });

    try {
      final UserCredential credential;
      if (kIsWeb) {
        credential = await FirebaseAuth.instance.signInWithPopup(GoogleAuthProvider());
      } else {
        final google = GoogleSignIn.instance;
        if (!_googleInitialized) {
          await google.initialize(
            serverClientId: googleServerClientId.isEmpty ? null : googleServerClientId,
          );
          _googleInitialized = true;
        }
        final account = await google.authenticate();
        final idToken = account.authentication.idToken;
        if (idToken == null) throw StateError('Google did not return an idToken');
        credential = await FirebaseAuth.instance.signInWithCredential(
          GoogleAuthProvider.credential(idToken: idToken),
        );
      }

      final user = credential.user!;
      try {
        final firebaseToken = await user.getIdToken();
        await ApiClient.instance.loginWithFirebase(
          firebaseToken!,
          email: user.email ?? '',
          name: user.displayName,
        );
      } catch (_) {
        await FirebaseAuth.instance.signOut();
        rethrow;
      }

      if (!mounted) return;
      await _celebrate();
      if (!mounted) return;
      setState(() => _isLoading = false);
      await Future<void>.delayed(const Duration(seconds: 2));
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute<void>(builder: (_) => const FeedScreen()),
      );
    } on GoogleSignInException catch (error) {
      debugPrint('Google Sign-In: ${error.code} | ${error.description} | ${error.details}');
      final description = (error.description ?? '').toLowerCase();
      // En Android, una configuración incorrecta (SHA-1 o ID de cliente) también
      // llega como "canceled", con un detalle como "[16] Account reauth failed"
      // o "[10] Developer console is not set up correctly".
      final realCancel = error.code == GoogleSignInExceptionCode.canceled &&
          !description.contains('reauth') &&
          !description.contains('developer') &&
          !description.contains('[10]') &&
          !description.contains('[16]');
      if (realCancel) {
        // El usuario cerró la ventana de Google: no es un error.
        if (mounted) setState(() => _isLoading = false);
        return;
      }
      _failLogin('Could not sign in with Google. Please try again');
    } on FirebaseAuthException catch (error) {
      if (error.code == 'popup-closed-by-user' || error.code == 'cancelled-popup-request') {
        if (mounted) setState(() => _isLoading = false);
        return;
      }
      debugPrint('Firebase (Google): ${error.code}');
      _failLogin(error.code == 'network-request-failed'
          ? 'No connection. Check your internet and try again'
          : 'Could not sign in with Google. Please try again');
    } on ApiException catch (_) {
      _failLogin('Could not sign in. Please try again');
    } on ClientException {
      _failLogin(_serverUnavailableError);
    } on TimeoutException {
      _failLogin(_serverUnavailableError);
    } catch (error) {
      debugPrint('Unexpected Google error: $error');
      _failLogin('Could not sign in with Google. Please try again');
    } finally {
      if (mounted && _isLoading) setState(() => _isLoading = false);
    }
  }

  /// Muestra el mensaje global de error y la animación de fallo del oso.
  void _failLogin(String message) {
    if (!mounted) return;
    _trigFail?.fire();
    setState(() => _globalError = message);
  }

  /// Recuperación de contraseña con Firebase.
  ///
  /// OWASP: siempre se muestra el mismo mensaje, exista o no la cuenta, para no
  /// revelar qué correos están registrados.
  Future<void> _openForgotPassword() async {
    final sent = await showDialog<bool>(
      context: context,
      builder: (_) => _ForgotPasswordDialog(
        initialEmail: emailCtrl.text.trim(),
        isValidEmail: isValidEmail,
      ),
    );

    if (sent == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          duration: Duration(seconds: 6),
          content: Text(
            'If an account exists for that email, we sent you a link to '
            'reset your password. Check your spam folder too.',
          ),
        ),
      );
    }
  }

  // Inicializar la animación de Rive
  void _onRiveInit(Artboard artboard) {
    _controller = StateMachineController.fromArtboard(
      artboard,
      'Login Machine',
    );

    if (_controller == null) {
      debugPrint('Login Machine was not found');
      return;
    }

    artboard.addController(_controller!);

    _isChecking = _controller!.findSMI<SMIBool>('isChecking');

    _isHandsUp = _controller!.findSMI<SMIBool>('isHandsUp');

    _trigSuccess = _controller!.findSMI<SMITrigger>('trigSuccess');

    _trigFail = _controller!.findSMI<SMITrigger>('trigFail');

    _numLook = _controller!.findSMI<SMINumber>('numLook');

    // Estado inicial
    _isChecking?.change(false);
    _setHandsUp(false);
    _numLook?.value = 50;
  }

  // 2.2 Listeners
  @override
  void initState() {
    super.initState();

    _emailFocusNode.addListener(() {
      if (_emailFocusNode.hasFocus) {
        // El personaje mira el correo
        _setHandsUp(false);
        _numLook?.value = 50;
      } else {
        _typingDebounce?.cancel();
        _isChecking?.change(false);
      }
    });

    _passwordFocusNode.addListener(() {
      final hasFocus = _passwordFocusNode.hasFocus;

      // Levantar manos al escribir contraseña
      _setHandsUp(hasFocus);

      if (hasFocus) {
        _typingDebounce?.cancel();
        _isChecking?.change(false);
      }
    });
  }

  // Animación al escribir Email
  void _onEmailChanged(String value) {
    if (emailError != null || _globalError != null) {
      setState(() {
        emailError = null;
        _globalError = null;
      });
    }

    _setHandsUp(false);
    _isChecking?.change(true);

    // 3.4 Movimiento de los ojos
    final double look = (value.length / 50.0 * 100).clamp(0.0, 100.0);

    _numLook?.value = look;

    // 3.5 Reiniciar temporizador
    _typingDebounce?.cancel();

    _typingDebounce = Timer(const Duration(seconds: 3), () {
      if (!mounted) return;
      _isChecking?.change(false);
    });
  }

  // Animación al escribir Password
  void _onPasswordChanged(String value) {
    if (passError != null || _globalError != null) {
      setState(() {
        passError = null;
        _globalError = null;
      });
    }

    _isChecking?.change(false);
    _setHandsUp(true);
  }

  @override
  Widget build(BuildContext context) {
    final Size size = MediaQuery.sizeOf(context);

    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
          child: Column(
            children: [
              // Animación Rive
              SizedBox(
                width: size.width,
                height: 200,
                child: RiveAnimation.asset(
                  'assets/OS0g0RdO.riv',
                  onInit: _onRiveInit,
                  fit: BoxFit.contain,
                ),
              ),

              const SizedBox(height: 10),

              // Campo Email
              TextField(
                controller: emailCtrl,
                focusNode: _emailFocusNode,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.email],
                autocorrect: false,
                onChanged: _onEmailChanged,
                onSubmitted: (_) => _passwordFocusNode.requestFocus(),
                decoration: InputDecoration(
                  errorText: emailError,
                  hintText: 'Email',
                  prefixIcon: const Icon(Icons.email),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),

              const SizedBox(height: 10),

              // Campo Contraseña
              TextField(
                controller: passCtrl,
                focusNode: _passwordFocusNode,
                obscureText: _isObscure,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.password],
                onChanged: _onPasswordChanged,
                onSubmitted: (_) => _onLogin(),
                decoration: InputDecoration(
                  errorText: passError,
                  hintText: 'Password',
                  prefixIcon: const Icon(Icons.lock),
                  suffixIcon: IconButton(
                    icon: Icon(
                      _isObscure ? Icons.visibility : Icons.visibility_off,
                    ),
                    onPressed: () {
                      setState(() {
                        _isObscure = !_isObscure;
                      });
                    },
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),

              const SizedBox(height: 10),

              // Recuperar contraseña
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: _isLoading ? null : _openForgotPassword,
                  child: const Text(
                    'Forgot Password?',
                    style: TextStyle(decoration: TextDecoration.underline),
                  ),
                ),
              ),

              // Mensaje global de error (OWASP: genérico, sin revelar la causa)
              if (_globalError != null) ...[
                Container(
                  width: size.width,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.error_outline,
                        color: Theme.of(context).colorScheme.onErrorContainer,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _globalError!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.onErrorContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
              ],

              const SizedBox(height: 10),

              // Botón Login
              MaterialButton(
                minWidth: size.width,
                height: 50,
                color: Colors.blueAccent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                onPressed: _isLoading ? null : _onLogin,
                child: _isLoading
                    ? const SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2.5,
                        ),
                      )
                    : const Text(
                        'Login',
                        style: TextStyle(color: Colors.white),
                      ),
              ),

              const SizedBox(height: 12),

              // Separador "o"
              const Row(
                children: [
                  Expanded(child: Divider()),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12),
                    child: Text('o'),
                  ),
                  Expanded(child: Divider()),
                ],
              ),

              const SizedBox(height: 12),

              // Botón Continuar con Google
              SizedBox(
                width: size.width,
                height: 50,
                child: OutlinedButton(
                  onPressed: _isLoading ? null : _onGoogleLogin,
                  style: OutlinedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.black87,
                    side: const BorderSide(color: Colors.black26),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _GoogleLogo(),
                      SizedBox(width: 12),
                      Text(
                        'Continue with Google',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 12),

              // Botón Continuar con Apple (estilo negro de Apple)
              SizedBox(
                width: size.width,
                height: 50,
                child: FilledButton(
                  onPressed: _isLoading ? null : _onAppleLogin,
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.black,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.apple, size: 24),
                      SizedBox(width: 10),
                      Text(
                        'Continue with Apple',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 20),

              // Registro
              SizedBox(
                width: size.width,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Text("Don't have an account?"),
                    TextButton(
                      onPressed: _isLoading
                          ? null
                          : () => Navigator.push(
                                context,
                                MaterialPageRoute<void>(
                                  builder: (_) => const RegisterScreen(),
                                ),
                              ),
                      child: const Text(
                        'register',
                        style: TextStyle(
                          color: Colors.black,
                          decoration: TextDecoration.underline,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _typingDebounce?.cancel();
    _controller?.dispose();

    emailCtrl.dispose();
    passCtrl.dispose();

    _emailFocusNode.dispose();
    _passwordFocusNode.dispose();

    super.dispose();
  }
}

/// Diálogo de recuperación de contraseña.
///
/// Es un widget con estado propio para que su TextEditingController se libere
/// en dispose(), cuando el diálogo ya terminó de cerrarse (liberarlo antes, en
/// plena animación de cierre, provoca un error de Flutter).
class _ForgotPasswordDialog extends StatefulWidget {
  const _ForgotPasswordDialog({
    required this.initialEmail,
    required this.isValidEmail,
  });

  final String initialEmail;
  final bool Function(String email) isValidEmail;

  @override
  State<_ForgotPasswordDialog> createState() => _ForgotPasswordDialogState();
}

class _ForgotPasswordDialogState extends State<_ForgotPasswordDialog> {
  late final _controller = TextEditingController(text: widget.initialEmail);
  String? _fieldError;
  bool _sending = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final email = _controller.text.trim();
    if (!widget.isValidEmail(email)) {
      setState(() => _fieldError = 'Invalid email');
      return;
    }
    setState(() {
      _fieldError = null;
      _sending = true;
    });

    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
    } on FirebaseAuthException catch (error) {
      if (error.code == 'network-request-failed' || error.code == 'too-many-requests') {
        if (!mounted) return;
        setState(() {
          _sending = false;
          _fieldError = error.code == 'too-many-requests'
              ? 'Too many attempts. Wait a few minutes'
              : 'No connection. Check your internet';
        });
        return;
      }
      // OWASP: user-not-found, invalid-email, etc. se responden igual que si
      // la cuenta existiera, para no revelar qué correos están registrados.
      debugPrint('Password reset: ${error.code}');
    } catch (error) {
      debugPrint('Unexpected password reset error: $error');
      if (!mounted) return;
      setState(() {
        _sending = false;
        _fieldError = 'Could not send it. Please try again';
      });
      return;
    }

    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Reset password'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Enter your email and we will send you a link to create a '
            'new password.',
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _controller,
            autofocus: true,
            enabled: !_sending,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            onSubmitted: (_) => _send(),
            decoration: InputDecoration(
              labelText: 'Email',
              prefixIcon: const Icon(Icons.email),
              errorText: _fieldError,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _sending ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _sending ? null : _send,
          child: _sending
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Send link'),
        ),
      ],
    );
  }
}

/// Logo "G" de Google dibujado con texto (sin imágenes externas).
class _GoogleLogo extends StatelessWidget {
  const _GoogleLogo();

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      shaderCallback: (bounds) => const SweepGradient(
        colors: [
          Color(0xFF4285F4),
          Color(0xFF34A853),
          Color(0xFFFBBC05),
          Color(0xFFEA4335),
          Color(0xFF4285F4),
        ],
      ).createShader(bounds),
      child: const Text(
        'G',
        style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.white),
      ),
    );
  }
}
