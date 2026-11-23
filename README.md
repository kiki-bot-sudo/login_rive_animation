# login_rive_animation

App Flutter con un login animado (Rive) que autentica con Firebase Auth y,
tras iniciar sesión, muestra los productos del backend Spring Boot
`market-backend-2026-3-b`.

## Requisitos

- Flutter (SDK de Dart ^3.13.5)
- Un proyecto de Firebase con Authentication (correo y contraseña) habilitado
- El backend `market-backend-2026-3-b` corriendo en el puerto 8080

## Configurar Firebase

`lib/firebase_options.dart` no se sube al repositorio (está en `.gitignore`).
Antes de ejecutar la app por primera vez:

1. Copia la plantilla:

   ```bash
   cp lib/firebase_options.example.dart lib/firebase_options.dart
   ```

2. Rellena `apiKey`, `appId`, `messagingSenderId` y `projectId` con los datos
   de tu proyecto (Consola de Firebase > Configuración del proyecto > Tus apps).

## Ejecutar

```bash
flutter pub get
flutter run
```

En Windows, `ejecutar-android.cmd` arranca el emulador `Gaxiola_API_36` y
lanza la app en él.

La URL del backend se elige automáticamente (`http://10.0.2.2:8080` en el
emulador de Android, `http://localhost:8080` en el resto). Para usar otra:

```bash
flutter run --dart-define=API_BASE_URL=http://mi-servidor:8080
```

## Pruebas

```bash
flutter test integration_test
```
