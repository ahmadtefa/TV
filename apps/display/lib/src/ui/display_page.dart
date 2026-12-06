import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:kayan_tv_protocol/kayan_tv_protocol.dart';
import 'package:material_ui/material_ui.dart';

import '../controller.dart';
import '../theme.dart';

class DisplayPage extends StatefulWidget {
  const DisplayPage({super.key, required this.controller});

  final DisplayController controller;

  @override
  State<DisplayPage> createState() => _DisplayPageState();
}

class _DisplayPageState extends State<DisplayPage> {
  String _note = '';

  DisplayController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    controller.addListener(_refresh);
  }

  @override
  void dispose() {
    controller.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _pickFiles() async {
    final result = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      type: FileType.custom,
      allowedExtensions: const [
        'jpg', 'jpeg', 'png', 'webp', 'bmp',
        'mp4', 'webm', 'mkv', 'mov',
      ],
    );
    if (result == null) return;
    final paths =
        result.files.map((file) => file.path).whereType<String>().toList();
    final refused = controller.addFiles(paths);
    setState(() => _note = refused);
  }

  Future<void> _pair() async {
    final pinController = TextEditingController();
    final pin = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: KayanColors.surface,
        title: const Text('كود الربط'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'الكود اللي ظاهر على الشاشة في الإعدادات (6 أرقام)',
              style: TextStyle(fontSize: 13, color: KayanColors.textDim),
            ),
            TextField(
              controller: pinController,
              autofocus: true,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(hintText: '123456'),
            ),
            if (controller.pairingError.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  controller.pairingError,
                  style: const TextStyle(color: KayanColors.danger, fontSize: 12),
                ),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(pinController.text),
            child: const Text('ربط'),
          ),
        ],
      ),
    );
    if (pin == null || pin.isEmpty) return;
    await controller.pair(pin);
  }

  Future<void> _send() async {
    final result = await controller.send();
    if (!mounted) return;
    setState(() => _note = result);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          _TopBar(
            controller: controller,
            onPair: _pair,
            onSend: _send,
            note: _note,
          ),
          if (controller.busy)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                children: [
                  LinearProgressIndicator(
                    value: controller.progress,
                    minHeight: 6,
                    backgroundColor: KayanColors.border,
                    valueColor:
                        const AlwaysStoppedAnimation<Color>(KayanColors.accent),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    controller.progressLabel,
                    style: const TextStyle(fontSize: 12, color: KayanColors.textDim),
                  ),
                ],
              ),
            ),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(width: 320, child: _SchedulePanel(controller: controller)),
                SizedBox(width: 360, child: _PreviewPanel(controller: controller)),
                Expanded(
                  child: _FilesPanel(controller: controller, onPick: _pickFiles),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.controller,
    required this.onPair,
    required this.onSend,
    required this.note,
  });

  final DisplayController controller;
  final Future<void> Function() onPair;
  final Future<void> Function() onSend;
  final String note;

  @override
  Widget build(BuildContext context) {
    final screen = controller.screen;
    final status = controller.status;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: const BoxDecoration(
        color: KayanColors.surface,
        border: Border(bottom: BorderSide(color: KayanColors.border)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              const Text(
                'برنامج العرض',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 8),
              const Text(
                '— شاشة الريسبشن',
                style: TextStyle(fontSize: 13, color: KayanColors.textDim),
              ),
              const SizedBox(width: 20),
              _StatusChip(
                label: screen == null ? 'مفيش شاشة' : screen.name,
                ok: screen != null,
              ),
              const SizedBox(width: 8),
              _StatusChip(
                label: controller.paired ? 'مربوط' : 'مش مربوط',
                ok: controller.paired,
              ),
              const SizedBox(width: 8),
              _StatusChip(
                label: status?.usbPresent == true
                    ? 'الفلاشة راكبة — فاضي ${formatBytes(status!.usbFreeBytes)}'
                    : 'الفلاشة مش راكبة',
                ok: status?.usbPresent == true,
                warning: status?.spaceLow ?? false,
              ),
              if (screen != null && !controller.paired)
                TextButton(onPressed: onPair, child: const Text('ربط بالـPIN')),
              const Spacer(),
              DropdownButton<LayoutSpec>(
                value: controller.layout,
                dropdownColor: KayanColors.surfaceHigh,
                underline: const SizedBox.shrink(),
                items: LayoutSpec.presets
                    .map((preset) => DropdownMenuItem<LayoutSpec>(
                          value: preset,
                          child: Text(preset.label,
                              style: const TextStyle(fontSize: 13)),
                        ))
                    .toList(),
                onChanged: (value) {
                  if (value != null) controller.setLayout(value);
                },
              ),
              const SizedBox(width: 12),
              FilledButton.icon(
                onPressed: controller.busy ? null : onSend,
                icon: const Icon(Icons.send, size: 18),
                label: const Text('إرسال للشاشة'),
              ),
            ],
          ),
          if (note.isNotEmpty || controller.message.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Align(
                alignment: Alignment.centerRight,
                child: Text(
                  note.isNotEmpty ? note : controller.message,
                  style: TextStyle(
                    fontSize: 12,
                    color: note.contains('تم') ? KayanColors.accent : KayanColors.gold,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({
    required this.label,
    required this.ok,
    this.warning = false,
  });

  final String label;
  final bool ok;
  final bool warning;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: KayanColors.surfaceHigh,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: KayanColors.border),
      ),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: warning
                  ? KayanColors.gold
                  : ok
                      ? KayanColors.accent
                      : KayanColors.danger,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Text(label,
              style: const TextStyle(fontSize: 11, color: KayanColors.textDim)),
        ],
      ),
    );
  }
}

class _FilesPanel extends StatelessWidget {
  const _FilesPanel({required this.controller, required this.onPick});

  final DisplayController controller;
  final Future<void> Function() onPick;

  @override
  Widget build(BuildContext context) {
    return _Panel(
      title: 'ملفات العرض',
      action: TextButton.icon(
        onPressed: onPick,
        icon: const Icon(Icons.add, size: 18),
        label: const Text('إضافة صور وفيديو'),
      ),
      child: controller.items.isEmpty
          ? const Center(
              child: Text(
                'ضيف صور المنتجات والفيديوهات من الزرار فوق',
                style: TextStyle(color: KayanColors.textDim),
              ),
            )
          : ReorderableListView.builder(
              padding: const EdgeInsets.all(10),
              itemCount: controller.items.length,
              onReorderItem: controller.moveItem,
              itemBuilder: (context, index) {
                final item = controller.items[index];
                return Card(
                  key: ValueKey('${item.path}-$index'),
                  color: KayanColors.surfaceHigh,
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    leading: Icon(
                      item.kind == MediaKind.image ? Icons.image : Icons.movie,
                      color: item.kind == MediaKind.image
                          ? KayanColors.accent
                          : KayanColors.gold,
                    ),
                    title: Text(item.title, style: const TextStyle(fontSize: 14)),
                    subtitle: Text(
                      '${item.kind == MediaKind.image ? 'صورة' : 'فيديو'} — ${formatBytes(item.bytes)}',
                      style:
                          const TextStyle(fontSize: 11, color: KayanColors.textDim),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (item.kind == MediaKind.image) ...[
                          IconButton(
                            icon: const Icon(Icons.remove_circle_outline, size: 18),
                            onPressed: () => controller.setDuration(
                                index, item.durationMs - 1000),
                          ),
                          Text('${(item.durationMs / 1000).round()} ث',
                              style: const TextStyle(fontSize: 12)),
                          IconButton(
                            icon: const Icon(Icons.add_circle_outline, size: 18),
                            onPressed: () => controller.setDuration(
                                index, item.durationMs + 1000),
                          ),
                        ],
                        IconButton(
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () => controller.removeAt(index),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}

class _PreviewPanel extends StatelessWidget {
  const _PreviewPanel({required this.controller});

  final DisplayController controller;

  @override
  Widget build(BuildContext context) {
    final layout = controller.layout;
    final images = controller.images;
    final videos = controller.videos;
    final columns = layout.imageSlots <= 2
        ? layout.imageSlots
        : (layout.imageSlots == 6 ? 3 : 2);
    return _Panel(
      title: 'معاينة على الشاشة',
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: const Color(0xFF060B14),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: KayanColors.border),
                ),
                padding: const EdgeInsets.all(6),
                child: Row(
                  children: [
                    if (layout.videoSlots > 0)
                      Expanded(
                        flex: 3,
                        child: Container(
                          margin: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            color: KayanColors.surfaceHigh,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Center(
                            child: Text(
                              videos.isEmpty ? 'مفيش فيديو' : videos.first.title,
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 11),
                            ),
                          ),
                        ),
                      ),
                    if (layout.imageSlots > 0)
                      Expanded(
                        flex: 4,
                        child: GridView.count(
                          crossAxisCount: columns <= 0 ? 1 : columns,
                          mainAxisSpacing: 6,
                          crossAxisSpacing: 6,
                          physics: const NeverScrollableScrollPhysics(),
                          children: List<Widget>.generate(layout.imageSlots, (index) {
                            if (index >= images.length) {
                              return Container(
                                decoration: BoxDecoration(
                                  color: KayanColors.surfaceHigh,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: const Icon(
                                  Icons.image_outlined,
                                  color: KayanColors.textDim,
                                  size: 18,
                                ),
                              );
                            }
                            return ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: Image.file(
                                File(images[index].path),
                                fit: BoxFit.cover,
                                errorBuilder: (context, error, stack) =>
                                    Container(color: KayanColors.surfaceHigh),
                              ),
                            );
                          }),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              decoration: const InputDecoration(
                labelText: 'شريط التعميمات',
                helperText: 'افصل بين كل تعميم و«|»',
                isDense: true,
              ),
              maxLines: 2,
              onChanged: controller.setTicker,
            ),
            const SizedBox(height: 8),
            TextFormField(
              initialValue: controller.senderName,
              decoration: const InputDecoration(
                labelText: 'مين بيبعت',
                helperText: 'بيتسجل في سجل الإرسال',
                isDense: true,
              ),
              onFieldSubmitted: controller.setSender,
            ),
          ],
        ),
      ),
    );
  }
}

class _SchedulePanel extends StatelessWidget {
  const _SchedulePanel({required this.controller});

  final DisplayController controller;

  @override
  Widget build(BuildContext context) {
    return _Panel(
      title: 'التشغيل والسجل',
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title:
                const Text('إطفاء وتشغيل بمواعيد', style: TextStyle(fontSize: 13)),
            subtitle: Text(
              'من ${controller.power.onTime} لـ${controller.power.offTime}',
              style: const TextStyle(fontSize: 11, color: KayanColors.textDim),
            ),
            value: controller.power.enabled,
            onChanged: (value) => controller.setPower(enabled: value),
          ),
          const Divider(color: KayanColors.border),
          const Text('سجل الإرسال',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          if (controller.log.isEmpty)
            const Text(
              'مفيش إرسال لسه',
              style: TextStyle(fontSize: 12, color: KayanColors.textDim),
            ),
          ...controller.log.map(
            (entry) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    entry.ok ? Icons.check_circle : Icons.error,
                    size: 14,
                    color: entry.ok ? KayanColors.accent : KayanColors.danger,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${entry.by} — ${entry.summary}',
                            style: const TextStyle(fontSize: 12)),
                        Text(
                          '${entry.at.hour.toString().padLeft(2, '0')}:${entry.at.minute.toString().padLeft(2, '0')}',
                          style: const TextStyle(
                              fontSize: 10, color: KayanColors.textDim),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.title, required this.child, this.action});

  final String title;
  final Widget child;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: KayanColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: KayanColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Row(
              children: [
                Text(title,
                    style:
                        const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                const Spacer(),
                if (action != null) action!,
              ],
            ),
          ),
          Expanded(child: child),
        ],
      ),
    );
  }
}
