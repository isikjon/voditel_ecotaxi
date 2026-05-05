import 'dart:io';
import 'dart:async';
import 'dart:ui'; // Добавили для PlatformDispatcher

import 'package:flutter/foundation.dart'; // Добавили для kDebugMode
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:dgis_mobile_sdk_full/dgis.dart' as sdk;
import 'package:flutter/services.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:geolocator/geolocator.dart';
import 'services/auth_service.dart';
import 'services/firebase_messaging_service.dart';
import 'services/websocket_service.dart';
import 'services/location_service.dart';
import 'services/navigation_service.dart';
import 'styles/app_theme.dart';
import 'screens/auth/phone_auth_screen.dart';
import 'screens/main/main_app_screen.dart';

// Импортируем navigatorKey
import 'services/firebase_messaging_service.dart' show navigatorKey;

late sdk.Context sdkContext;

void main() async {
  // 1. Глобальный перехват ошибок Flutter (Rendering, UI)
  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    print('⚠️ Flutter Error: ${details.exception}');
    // Здесь в будущем можно добавить отправку в Sentry/Crashlytics
  };

  // 2. Перехват ошибок платформы и асинхронных вызовов
  PlatformDispatcher.instance.onError = (error, stack) {
    print('⚠️ Platform Error: $error');
    return true; // Ошибка обработана
  };

  // Используем runZonedGuarded для отлова всех остальных ошибок
  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();
    
    // Кастомный экран ошибки вместо красного экрана смерти
    ErrorWidget.builder = (FlutterErrorDetails details) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(20.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.error_outline, color: Colors.red, size: 60),
                const SizedBox(height: 16),
                const Text(
                  'Произошла ошибка в приложении',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Мы уже работаем над исправлением. Попробуйте перезапустить приложение.',
                  textAlign: TextAlign.center,
                ),
                if (kDebugMode) ...[
                  const SizedBox(height: 16),
                  Text(details.exception.toString(), style: const TextStyle(color: Colors.grey, fontSize: 12)),
                ],
                const SizedBox(height: 24),
                ElevatedButton(
                  onPressed: () => exit(0),
                  child: const Text('Закрыть'),
                ),
              ],
            ),
          ),
        ),
      );
    };
    
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.white,
        statusBarIconBrightness: Brightness.dark,
      ),
    );

    // 1. Безопасная инициализация Firebase
    try {
      /*
      // Пытаемся инициализировать без DefaultFirebaseOptions, 
      // так как файла firebase_options.dart нет в проекте.
      // На Android это будет работать, если есть google-services.json
      await Firebase.initializeApp();
      print('✅ Firebase инициализирован');

      await FirebaseMessagingService().initialize();
      print('✅ Firebase Messaging инициализирован');
      */
      print('⚠️ Firebase initialization skipped (google-services.json missing)');
    } catch (e) {
      print('❌ Ошибка Firebase (пропускаем): $e');
    }

    // 2. Инициализация 2GIS SDK
    try {
      final keyData = await rootBundle.loadString('assets/dgissdk.key');
      final apiKey = keyData.trim();

      final iosKey = const sdk.KeyFromAsset('dgissdk_ios.key');
      final androidKey = const sdk.KeyFromAsset('dgissdk.key');
      final keySource = sdk.KeySource.fromAsset(Platform.isAndroid ? androidKey : iosKey);

      // Просто инициализируем без таймаута в коде, чтобы избежать ошибок компиляции
      sdkContext = await sdk.DGis.initialize(keySource: keySource);
      print('✅ 2GIS SDK инициализирован успешно');
      
      NavigationService().initialize(sdkContext);
    } catch (e) {
      print('⚠️ Ошибка 2GIS SDK: $e');
      // Пытаемся инициализировать пустой контекст как запасной вариант
      try {
        sdkContext = await sdk.DGis.initialize();
      } catch (_) {}
    }

    runApp(const TaxiApp());
  }, (error, stack) {
    print('❌ Глобальная ошибка: $error');
  });
}

class TaxiApp extends StatelessWidget {
  const TaxiApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowMaterialGrid: false,
      title: 'Eco Такси',
      theme: AppTheme.lightTheme,
      home: const AuthWrapper(),
      debugShowCheckedModeBanner: false,
      navigatorKey: navigatorKey,
    );
  }
}

class AuthWrapper extends StatefulWidget {
  const AuthWrapper({super.key});

  @override
  State<AuthWrapper> createState() => _AuthWrapperState();
}

class _AuthWrapperState extends State<AuthWrapper> {
  bool _isLoading = true;
  bool _isLoggedIn = false;

  @override
  void initState() {
    super.initState();
    _checkAuthStatus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      requestPermission();
      requestLocationPermission();
    });
  }

  Future<void> _checkAuthStatus() async {
    try {
      final isLoggedIn = await AuthService.isLoggedIn();
      if (mounted) {
        setState(() {
          _isLoggedIn = isLoggedIn;
          _isLoading = false;
        });
      }
      if (isLoggedIn) {
        _initializeServices();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoggedIn = false;
          _isLoading = false;
        });
      }
    }
  }

  void _initializeServices() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        WebSocketService().connect();
        LocationService().requestLocationPermission();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    if (_isLoggedIn) {
      return const MainAppScreen();
    } else {
      return const PhoneAuthScreen();
    }
  }

  void requestPermission() async {
    try {
      /*
      FirebaseMessaging messaging = FirebaseMessaging.instance;
      await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      */
      print('⚠️ Requesting notifications skipped (Firebase uninitialized)');
    } catch (e) {
      print('Ошибка разрешений уведомлений: $e');
    }
  }

  Future<void> requestLocationPermission() async {
    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) return;

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.whileInUse || permission == LocationPermission.always) {
        print('Разрешение на геолокацию получено');
      }
    } catch (e) {
      print('Ошибка разрешений локации: $e');
    }
  }
}
