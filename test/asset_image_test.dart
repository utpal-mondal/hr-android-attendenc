import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:office_management/controllers/app_controller.dart';
import 'package:office_management/models/models.dart';
import 'package:office_management/repositories/mock_app_repository.dart';

void main() {
  test('an asset added with a photo keeps it; one without has none', () async {
    final app = AppController(MockAppRepository());
    await app.start(UserRole.manager);
    final bytes = Uint8List.fromList(List.generate(64, (i) => i));

    expect(await app.addAsset(name: 'Camera', type: 'Accessory', serial: 'CAM-0001', imageBytes: bytes, imageName: 'cam.jpg'), isTrue);
    final withPhoto = app.assets.last;
    expect(withPhoto.hasImage, isTrue);
    expect(await app.assetImage(withPhoto), bytes);

    expect(await app.addAsset(name: 'Mouse', type: 'Accessory', serial: 'MOU-0001'), isTrue);
    final plain = app.assets.last;
    expect(plain.hasImage, isFalse);
    expect(await app.assetImage(plain), isNull);
  });
}
