import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:google_fonts/google_fonts.dart';
import 'core/app_colors.dart';
import 'data/local/session_manager.dart';
import 'page/beranda.dart';
import 'page/login.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  try {
    await Firebase.initializeApp();
  } catch (_) {
    // Zero crash policy fallback
  }

  try {
    await dotenv.load(fileName: ".env");
    debugPrint("✅ [Dotenv] File .env berhasil dimuat.");
  } catch (e) {
    debugPrint("⚠️ [Dotenv] Gagal memuat .env ($e), mencoba assets/app.env...");
    try {
      await dotenv.load(fileName: "assets/app.env");
      debugPrint("✅ [Dotenv] File assets/app.env berhasil dimuat.");
    } catch (e2) {
      debugPrint("❌ [Dotenv] assets/app.env juga gagal: $e2");
    }
  }

  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: AppColors.backgroundPrimary,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );

  final isLoggedIn = await SessionManager.isLoggedIn();

  runApp(MyApp(isLoggedIn: isLoggedIn));
}

class MyApp extends StatelessWidget {
  final bool isLoggedIn;
  const MyApp({super.key, required this.isLoggedIn});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Rotten Bananas',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: AppColors.backgroundPrimary,
        textTheme: GoogleFonts.plusJakartaSansTextTheme(
          ThemeData.dark().textTheme,
        ),
        colorScheme: const ColorScheme.dark(
          primary: AppColors.accentYellow,
          surface: AppColors.surfaceCard,
        ),
      ),
      home: isLoggedIn ? const BerandaPage() : const LoginPage(),
    );
  }
}

