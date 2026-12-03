import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';

import 'firebase_options.dart';
import 'screens/login_screen.dart';

Future<void> main() async {
  // Encender el puente nativo antes de usar Firebase
  WidgetsFlutterBinding.ensureInitialized();

  // Inicializar Firebase usando las credenciales de firebase_options.dart.
  // En Android se usa la app Android registrada en Firebase (paquete + SHA-1),
  // necesaria para proveedores como Apple; en web, la app web.
  final isAndroid = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  await Firebase.initializeApp(
    options: isAndroid ? androidFirebaseOptions : firebaseOptions,
  );

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Social Network',
      theme: ThemeData(colorScheme: .fromSeed(seedColor: Colors.deepPurple)),
      // El login obtiene el token de Firebase y el JWT del backend socialnetwork.
      // El JWT vive en memoria, así que al abrir la app se inicia sesión de nuevo.
      home: const LoginScreen(),
    );
  }
}
