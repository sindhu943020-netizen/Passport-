import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'screens/studio_screen.dart';
import 'theme/app_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      systemNavigationBarColor: AppColors.bg,
      systemNavigationBarIconBrightness: Brightness.dark,
    ),
  );
  runApp(const PassportProKeApp());
}

class PassportProKeApp extends StatelessWidget {
  const PassportProKeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PassportPro',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      home: const StudioScreen(),
    );
  }
}
