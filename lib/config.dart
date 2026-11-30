/// Configuración pública de la app (no contiene secretos).
///
/// "ID de cliente web" de Google (Firebase → Authentication → Sign-in method →
/// Google → Configuración del SDK web). No es secreto: identifica a la app ante
/// Google. Se puede cambiar con
/// `flutter run --dart-define=GOOGLE_SERVER_CLIENT_ID=...`.
const String googleServerClientId = String.fromEnvironment(
  'GOOGLE_SERVER_CLIENT_ID',
  defaultValue: '97670749554-g4i7ii0bqmgmf1q1qhjaae5ph1kj8fai.apps.googleusercontent.com',
);
