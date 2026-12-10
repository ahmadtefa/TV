import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'design.dart';

/// The exit password pad: digits, backspace and enter, all driven by a
/// television remote. A TV has no keyboard on screen, so the pad is the
/// keyboard: the arrow keys move the highlight, OK presses the highlighted
/// key, and a hardware keyboard or a touch screen work the same pad.
class KioskKeypad extends StatefulWidget {
  const KioskKeypad({
    required this.length,
    required this.onDigit,
    required this.onBackspace,
    required this.onSubmit,
    super.key,
  });

  /// How many digits are typed so far, drawn as dots.
  final int length;
  final ValueChanged<String> onDigit;
  final VoidCallback onBackspace;
  final VoidCallback onSubmit;

  @override
  State<KioskKeypad> createState() => _KioskKeypadState();
}

class _KioskKeypadState extends State<KioskKeypad> {
  static const _rows = [
    ['1', '2', '3'],
    ['4', '5', '6'],
    ['7', '8', '9'],
    ['مسح', '0', 'دخول'],
  ];

  static final _ok = {
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.numpadEnter,
    LogicalKeyboardKey.select,
    LogicalKeyboardKey.gameButtonA,
    LogicalKeyboardKey.space,
  };

  int _row = 0;
  int _column = 0;

  void _activate() {
    final label = _rows[_row][_column];
    if (label == 'مسح') {
      widget.onBackspace();
      return;
    }
    if (label == 'دخول') {
      widget.onSubmit();
      return;
    }
    widget.onDigit(label);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (_ok.contains(key)) {
      _activate();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      setState(() => _row = (_row + _rows.length - 1) % _rows.length);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      // The last row hands the remote over to the buttons under the pad, so
      // nothing on this window is out of reach.
      if (_row == _rows.length - 1) return KeyEventResult.ignored;
      setState(() => _row++);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      setState(() => _column = (_column + 1) % 3);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      setState(() => _column = (_column + 2) % 3);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.backspace) {
      widget.onBackspace();
      return KeyEventResult.handled;
    }
    final label = event.character;
    if (label != null && label.length == 1 && '0123456789'.contains(label)) {
      widget.onDigit(label);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Widget _cell(String label) {
    final row = _rows.indexWhere((cells) => cells.contains(label));
    final column = _rows[row].indexOf(label);
    final focused = row == _row && column == _column;
    final enter = label == 'دخول';
    return Container(
      width: 108,
      height: 62,
      margin: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: enter ? KayanDesign.bar : const Color(0xFFFFFFFF),
        border: Border.all(
          color: focused ? const Color(0xFF2755F3) : KayanDesign.edgeDark,
          width: focused ? 4 : 1,
        ),
        borderRadius: const BorderRadius.all(Radius.circular(10)),
      ),
      alignment: Alignment.center,
      child: Text(
        label,
        style: KayanDesign.style(
          28,
          weight: 700,
          color: enter ? KayanDesign.panel : KayanDesign.ink,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Focus(
        autofocus: true,
        onKeyEvent: _onKey,
        child: Directionality(
          // The digits read 1 2 3 across, the way a phone pad does.
          textDirection: TextDirection.ltr,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                height: 64,
                width: 354,
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFFFF),
                  border: Border.all(color: KayanDesign.edgeDark),
                  borderRadius: const BorderRadius.all(Radius.circular(10)),
                ),
                alignment: Alignment.center,
                child: Text(
                  widget.length == 0 ? '••••' : '•' * widget.length,
                  style: KayanDesign.style(30, weight: 700),
                ),
              ),
              for (final row in _rows)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [for (final label in row) _cell(label)],
                ),
            ],
          ),
        ),
      );
}
