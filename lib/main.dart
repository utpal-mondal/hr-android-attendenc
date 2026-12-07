import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/app.dart';
import 'controllers/auth_controller.dart';
import 'core/theme/app_colors.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Open in the saved mode (Settings > Dark mode) instead of flashing light.
  try {
    final prefs = await SharedPreferences.getInstance();
    AppColors.isDark = prefs.getBool(AuthController.darkModeKey) ?? false;
  } catch (_) {}
  runApp(const HrmMatainjaApp());
}
