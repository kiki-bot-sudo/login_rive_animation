import 'package:firebase_core/firebase_core.dart';

// PLANTILLA: copia este archivo como lib/firebase_options.dart y rellena los
// valores con los de tu proyecto de Firebase (Consola de Firebase >
// Configuración del proyecto > Tus apps).
// lib/firebase_options.dart está en .gitignore para no subir las credenciales.
const FirebaseOptions firebaseOptions = FirebaseOptions(
  apiKey: 'TU_API_KEY',
  appId: 'TU_APP_ID',
  messagingSenderId: 'TU_SENDER_ID',
  projectId: 'TU_PROJECT_ID',
);

// App ANDROID registrada en Firebase (paquete + huella SHA-1).
const FirebaseOptions androidFirebaseOptions = FirebaseOptions(
  apiKey: 'TU_API_KEY',
  appId: 'TU_ANDROID_APP_ID',
  messagingSenderId: 'TU_SENDER_ID',
  projectId: 'TU_PROJECT_ID',
  authDomain: 'TU_PROJECT_ID.firebaseapp.com',
);
