import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:camera/camera.dart' show CameraException;
import 'package:flutter/services.dart' show MissingPluginException, PlatformException;
import 'package:office_management/core/common.dart';
import 'package:office_management/core/utils/media_permission.dart';
import 'package:office_management/features/assets/assets_screen.dart';
import 'package:office_management/features/assets/camera_capture_screen.dart';

class AdminAssetsScreen extends StatefulWidget {
  const AdminAssetsScreen({super.key});

  @override
  State<AdminAssetsScreen> createState() => _AdminAssetsScreenState();
}

class _AdminAssetsScreenState extends State<AdminAssetsScreen> {
  String _status = 'All';
  String _query = '';

  void _add(BuildContext context) {
    final formKey = GlobalKey<FormState>();
    final name = TextEditingController();
    final serial = TextEditingController();
    String type = 'Laptop';
    Uint8List? image;
    String? imageName;
    var busy = false;
    final app = context.read<AppController>();
    showAppSheet<void>(
      context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          Future<void> pickImage(ImageSource source) async {
            if (!await ensureMediaPermission(ctx, source)) return;
            if (!ctx.mounted) return;
            if (source == ImageSource.camera) {
              // In-app camera: the phone's own camera app crashes after the
              // shot on some devices (MIUI) and the photo is lost.
              try {
                final shot = await CameraCaptureScreen.open(ctx);
                if (shot != null) {
                  setS(() {
                    image = shot.bytes;
                    imageName = shot.name;
                  });
                }
                return;
              } on CameraException {
                // No usable camera here: fall back to the system camera below.
              } on MissingPluginException {
                // Old build without the camera plugin.
              }
              if (!ctx.mounted) return;
            }
            final XFile? f;
            try {
              // Resize/re-encode so phone camera shots stay well under 5 MB.
              f = await _picker.pickImage(source: source, maxWidth: 1920, maxHeight: 1920, imageQuality: 85);
            } on PlatformException catch (e) {
              // Access revoked in the meantime (e.g. camera_access_denied on iOS).
              if (ctx.mounted && e.code.contains('access_denied')) {
                await showPermissionSettingsDialog(ctx, source);
              } else if (ctx.mounted) {
                showAppSnack(ctx, source == ImageSource.camera ? 'Could not open the camera.' : 'Could not open the photo gallery.', error: true);
              }
              return;
            } catch (e) {
              if (ctx.mounted) {
                showAppSnack(ctx, source == ImageSource.camera ? 'Could not open the camera. Check camera permission.' : 'Could not open the photo gallery.',
                    error: true);
              }
              return;
            }
            if (f == null) return; // cancelled
            final bytes = await f.readAsBytes();
            if (bytes.length > _maxImageBytes) {
              if (ctx.mounted) showAppSnack(ctx, 'Image is larger than 5 MB. Please choose a smaller photo.', error: true);
              return;
            }
            setS(() {
              image = bytes;
              imageName = f!.name;
            });
          }

          final canUseCamera = _picker.supportsImageSource(ImageSource.camera);

          Future<void> chooseSource() async {
            if (!canUseCamera) return pickImage(ImageSource.gallery);
            final source = await showModalBottomSheet<ImageSource>(
              context: ctx,
              showDragHandle: true,
              builder: (c) => SafeArea(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  ListTile(
                      leading: const Icon(Icons.photo_camera_outlined), title: const Text('Take photo'), onTap: () => Navigator.pop(c, ImageSource.camera)),
                  ListTile(
                      leading: const Icon(Icons.photo_library_outlined),
                      title: const Text('Choose from gallery'),
                      onTap: () => Navigator.pop(c, ImageSource.gallery)),
                ]),
              ),
            );
            if (source != null) await pickImage(source);
          }

          Future<void> submit() async {
            if (!formKey.currentState!.validate()) return;
            setS(() => busy = true);
            final ok = await app.addAsset(
              name: name.text.trim(),
              type: type,
              serial: serial.text.trim(),
              imageBytes: image,
              imageName: imageName,
            );
            if (!ctx.mounted) return;
            if (!ok) {
              setS(() => busy = false); // error already shown; keep the form
              return;
            }
            Navigator.pop(ctx);
            if (context.mounted) showAppSnack(context, 'Asset added to inventory.');
          }

          final img = image;
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Form(
              key: formKey,
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Add asset', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                const SizedBox(height: 16),
                const Text('Asset image (optional)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                InkWell(
                  onTap: busy ? null : chooseSource,
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    width: double.infinity,
                    height: img == null ? null : 180,
                    padding: img == null ? const EdgeInsets.symmetric(vertical: 22, horizontal: 16) : EdgeInsets.zero,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: AppColors.surfaceMuted,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: img != null ? AppColors.success : AppColors.border),
                    ),
                    child: img == null
                        ? Column(children: [
                            Icon(Icons.add_photo_alternate_outlined, size: 34, color: AppColors.teal),
                            const SizedBox(height: 8),
                            Text(canUseCamera ? 'Take a photo or upload one' : 'Tap to upload a photo', style: const TextStyle(fontWeight: FontWeight.w600)),
                            const SizedBox(height: 2),
                            Text('JPG, PNG or WebP - up to 5 MB', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                            if (canUseCamera) ...[
                              const SizedBox(height: 12),
                              Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
                                OutlinedButton.icon(
                                  onPressed: busy ? null : () => pickImage(ImageSource.camera),
                                  icon: const Icon(Icons.photo_camera_outlined, size: 18),
                                  label: const Text('Camera'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: busy ? null : () => pickImage(ImageSource.gallery),
                                  icon: const Icon(Icons.photo_library_outlined, size: 18),
                                  label: const Text('Gallery'),
                                ),
                              ]),
                            ],
                          ])
                        : Stack(fit: StackFit.expand, children: [
                            Image.memory(img, fit: BoxFit.cover),
                            Positioned(
                              top: 6,
                              right: 6,
                              child: Material(
                                color: Colors.black54,
                                shape: const CircleBorder(),
                                child: IconButton(
                                  tooltip: 'Remove image',
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(Icons.close, color: Colors.white, size: 18),
                                  onPressed: busy
                                      ? null
                                      : () => setS(() {
                                            image = null;
                                            imageName = null;
                                          }),
                                ),
                              ),
                            ),
                            Positioned(
                              left: 0,
                              right: 0,
                              bottom: 0,
                              child: Container(
                                color: Colors.black45,
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                child: Text('${imageName ?? 'Photo'}  ·  tap to change',
                                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 12)),
                              ),
                            ),
                          ]),
                  ),
                ),
                const SizedBox(height: 14),
                AppTextField(label: 'Asset name', controller: name, validator: (v) => (v == null || v.trim().length < 3) ? 'Enter a name' : null),
                const SizedBox(height: 14),
                AppDropdown<String>(
                    label: 'Type',
                    items: const ['Laptop', 'Monitor', 'Access Card', 'Phone', 'Accessory'],
                    value: type,
                    onChanged: (v) => setS(() => type = v ?? 'Laptop')),
                const SizedBox(height: 14),
                AppTextField(
                  label: 'Serial number',
                  controller: serial,
                  validator: (v) {
                    if (v == null || v.trim().length < 4) return 'Enter a serial number';
                    if (app.assets.any((a) => a.serial.toLowerCase() == v.trim().toLowerCase())) return 'Serial already registered';
                    return null;
                  },
                ),
                const SizedBox(height: 20),
                AppButton(label: 'Add asset', expand: true, loading: busy, onPressed: busy ? null : submit),
              ]),
            ),
          );
        },
      ),
    );
  }

  static const _maxImageBytes = 5 * 1024 * 1024;
  static final _picker = ImagePicker();

  void _assign(BuildContext context, Asset a) {
    final app = context.read<AppController>();
    String? emp;
    showAppSheet<void>(
      context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Assign ${a.name}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 16),
            AppDropdown<String>(
              label: 'Employee',
              hint: 'Select employee',
              items: app.employees.where((e) => e.active).map((e) => e.id).toList(),
              itemLabel: (id) => '${app.nameOf(id)} - ${app.employeeById(id)?.department ?? ''}',
              value: emp,
              onChanged: (v) => setS(() => emp = v),
            ),
            const SizedBox(height: 20),
            AppButton(
              label: 'Assign',
              expand: true,
              onPressed: emp == null
                  ? null
                  : () {
                      app.assignAsset(a, emp);
                      Navigator.pop(ctx);
                      showAppSnack(context, 'Asset assigned to ${app.nameOf(emp!)}.');
                    },
            ),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      title: 'Asset Management',
      subtitle: 'Company equipment inventory',
      shimmer: ShimmerLayout.list,
      actions: [
        AppButton(label: 'Add', icon: Icons.add, compact: true, onPressed: () => _add(context)),
        const SizedBox(width: 8),
      ],
      builder: (context) {
        final app = context.watch<AppController>();
        final q = _query.toLowerCase();
        int count(String s) => app.assets.where((a) => a.status == s).length;
        final list = app.assets
            .where((a) => (_status == 'All' || a.status == _status) && (q.isEmpty || a.name.toLowerCase().contains(q) || a.serial.toLowerCase().contains(q)))
            .toList();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ResponsiveGrid(minTileWidth: 150, spacing: 10, children: [
              StatCard(label: 'Total assets', value: '${app.assets.length}', icon: Icons.inventory_2_outlined, color: AppColors.navy),
              StatCard(label: 'Assigned', value: '${count('Assigned')}', icon: Icons.person_outline, color: AppColors.info),
              StatCard(label: 'Available', value: '${count('Available')}', icon: Icons.check_circle_outline, color: AppColors.success),
              StatCard(label: 'Under repair', value: '${count('Under Repair')}', icon: Icons.build_outlined, color: AppColors.warning),
            ]),
            const Gap(16),
            SearchField(hint: 'Search by name or serial', onChanged: (v) => setState(() => _query = v)),
            const Gap(12),
            AppFilterChips<String>(
                options: const ['All', 'Assigned', 'Available', 'Under Repair'], selected: _status, onSelected: (v) => setState(() => _status = v)),
            const Gap(16),
            if (list.isEmpty)
              const AppCard(child: EmptyState(title: 'No assets found', icon: Icons.inventory_2_outlined))
            else
              ResponsiveGrid(minTileWidth: 340, spacing: 12, children: [
                for (final a in list)
                  AppCard(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        AssetPhoto(asset: a, size: 52, color: assetColor(a.status)),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(a.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                            Text('${a.type}  -  ${a.serial}', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                          ]),
                        ),
                        StatusBadge(label: a.status, color: assetColor(a.status)),
                      ]),
                      const SizedBox(height: 10),
                      IconText(Icons.person_outline, a.assignedTo == null ? 'Unassigned' : app.nameOf(a.assignedTo!)),
                      const SizedBox(height: 8),
                      Wrap(spacing: 8, children: [
                        if (a.status == 'Assigned')
                          AppButton(
                              label: 'Unassign',
                              type: AppButtonType.text,
                              compact: true,
                              onPressed: () {
                                app.assignAsset(a, null);
                                showAppSnack(context, 'Asset returned to inventory.');
                              })
                        else if (a.status == 'Available')
                          AppButton(
                              label: 'Assign',
                              icon: Icons.person_add_alt_outlined,
                              type: AppButtonType.text,
                              compact: true,
                              onPressed: () => _assign(context, a)),
                        if (a.status != 'Under Repair')
                          AppButton(
                              label: 'Send to repair',
                              icon: Icons.build_outlined,
                              type: AppButtonType.text,
                              compact: true,
                              onPressed: () {
                                app.setAssetStatus(a, 'Under Repair');
                                showAppSnack(context, 'Marked as under repair.');
                              })
                        else
                          AppButton(
                              label: 'Mark repaired',
                              icon: Icons.check,
                              type: AppButtonType.text,
                              compact: true,
                              onPressed: () {
                                app.setAssetStatus(a, 'Available');
                                showAppSnack(context, 'Asset is available again.');
                              }),
                      ]),
                    ]),
                  ),
              ]),
          ],
        );
      },
    );
  }
}
