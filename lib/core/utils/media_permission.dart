import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';

/// Makes sure the app may use the camera / photo library before picking an
/// image. Explains why first, then shows the system prompt; if the user has
/// blocked it ("Don't ask again"), offers to open the app's settings.
///
/// Android's gallery uses the system photo picker, which needs no permission.
Future<bool> ensureMediaPermission(BuildContext context, ImageSource source) async {
  try {
    return await _ensure(context, source);
  } on MissingPluginException {
    // Plugin not in this build (e.g. hot restart after adding the package).
    // Let image_picker open the picker; it asks the OS for access itself.
    return true;
  }
}

Future<bool> _ensure(BuildContext context, ImageSource source) async {
  if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return true;
  final camera = source == ImageSource.camera;
  final Permission? permission = camera ? Permission.camera : (Platform.isIOS ? Permission.photos : null);
  if (permission == null) return true;

  var status = await permission.status;
  if (_ok(status)) return true;

  final what = camera ? 'camera' : 'photos';
  if (!status.isPermanentlyDenied && !status.isRestricted) {
    if (!context.mounted) return false;
    final allow = await _ask(
      context,
      icon: camera ? Icons.photo_camera_outlined : Icons.photo_library_outlined,
      title: camera ? 'Allow camera access' : 'Allow photo access',
      message:
          camera ? 'HRM Matainja needs the camera to take a photo of this asset.' : 'HRM Matainja needs access to your photos to attach one to this asset.',
      confirm: 'Allow',
    );
    if (allow != true) return false;
    status = await permission.request();
    if (_ok(status)) return true;
    if (!status.isPermanentlyDenied) {
      if (context.mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('Permission to use the $what was not given.')));
      }
      return false;
    }
  }
  if (context.mounted) await showPermissionSettingsDialog(context, source);
  return false;
}

/// "Permission blocked" popup with a button that opens the app's settings.
Future<void> showPermissionSettingsDialog(BuildContext context, ImageSource source) async {
  final camera = source == ImageSource.camera;
  final open = await _ask(
    context,
    icon: Icons.lock_outline,
    title: camera ? 'Camera permission needed' : 'Photo permission needed',
    message: camera
        ? 'Camera access is turned off for HRM Matainja. Open Settings > Permissions and allow Camera, then try again.'
        : 'Photo access is turned off for HRM Matainja. Open Settings and allow Photos, then try again.',
    confirm: 'Open Settings',
  );
  if (open == true) await openAppSettings();
}

bool _ok(PermissionStatus s) => s.isGranted || s.isLimited;

Future<bool?> _ask(BuildContext context, {required IconData icon, required String title, required String message, required String confirm}) {
  return showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      icon: Icon(icon, size: 32),
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Not now')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(confirm)),
      ],
    ),
  );
}
