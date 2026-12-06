import 'package:material_ui/material_ui.dart';

import '../services/screen_service.dart';
import '../theme.dart';

/// Asks for the exit password before anything behind the screen opens.
Future<bool> showPasswordDialog(BuildContext context, String expected) async {
  final controller = TextEditingController();
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: KayanColors.surface,
      title: const Text('كلمة السر'),
      content: TextField(
        controller: controller,
        obscureText: true,
        keyboardType: TextInputType.number,
        autofocus: true,
        decoration: const InputDecoration(hintText: 'كلمة سر الخروج'),
        onSubmitted: (value) => Navigator.of(context).pop(value == expected),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(controller.text == expected),
          child: const Text('دخول'),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Settings the technician needs on site: the name, the pairing PIN, the exit
/// password and leaving kiosk mode.
Future<void> showSettingsSheet(BuildContext context, ScreenService service) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: KayanColors.surface,
    isScrollControlled: true,
    builder: (context) => _SettingsSheet(service: service),
  );
}

class _SettingsSheet extends StatefulWidget {
  const _SettingsSheet({required this.service});

  final ScreenService service;

  @override
  State<_SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends State<_SettingsSheet> {
  late final TextEditingController _name =
      TextEditingController(text: widget.service.deviceName);
  late final TextEditingController _password =
      TextEditingController(text: widget.service.exitPassword);

  @override
  Widget build(BuildContext context) {
    final service = widget.service;
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
        left: 24,
        right: 24,
        top: 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'إعدادات الشاشة',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _name,
            decoration: const InputDecoration(
              labelText: 'اسم الشاشة في الشبكة',
              helperText: 'ده الاسم اللي برنامج المدير وبرنامج العرض بيشوفوه',
            ),
            onSubmitted: service.setDeviceName,
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Text(
                  'كود الربط (PIN): ${service.pin}',
                  style: const TextStyle(fontSize: 16),
                ),
              ),
              TextButton(
                onPressed: () async {
                  await service.resetPin();
                  setState(() {});
                },
                child: const Text('كود جديد'),
              ),
            ],
          ),
          Text(
            'العنوان على الشبكة: ${service.localIp}:47800',
            style: const TextStyle(fontSize: 13, color: KayanColors.textDim),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _password,
            obscureText: true,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'كلمة سر الخروج من الكشك'),
            onSubmitted: service.setExitPassword,
          ),
          const SizedBox(height: 20),
          FilledButton.tonal(
            onPressed: () async {
              await service.setDeviceName(_name.text);
              await service.setExitPassword(_password.text);
              await service.leaveKiosk();
              if (context.mounted) Navigator.of(context).pop();
            },
            child: const Text('حفظ وخروج من الكشك'),
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }
}
