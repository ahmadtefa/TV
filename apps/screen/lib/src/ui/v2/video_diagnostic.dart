import 'package:flutter/widgets.dart';

import 'design.dart';

/// What the screen knows about the video it is supposed to be playing: the
/// engine, the device, where it looked, what it found, what the decoder said,
/// and the exact error. Written on the screen's own face so it can be
/// photographed, not fetched from a log.
class VideoDiagnostic {
  const VideoDiagnostic({
    required this.lines,
    this.errorLine = '',
    this.collapsed = false,
    this.summary = '',
  });

  final List<String> lines;

  /// The newest failure, whole. Empty when nothing failed.
  final String errorLine;

  /// True once the picture is moving: the full panel folds into one thin
  /// strip so it cannot hide the video it is reporting on.
  final bool collapsed;

  /// The one line the thin strip shows while the video plays.
  final String summary;

  bool get hasError => errorLine.isNotEmpty;
}

/// The diagnosis, full screen, over everything else.
class VideoDiagnosticPanel extends StatelessWidget {
  const VideoDiagnosticPanel({super.key, required this.diagnostic});

  final VideoDiagnostic diagnostic;

  static const String title = 'تشخيص الفيديو';
  static const String hint = 'صوّر الشاشة دي وابعتها';

  @override
  Widget build(BuildContext context) =>
      diagnostic.collapsed ? _strip(context) : _panel(context);

  /// One line at the top of the picture while the video plays: the picture is
  /// what matters, and this stays readable in a photograph.
  Widget _strip(BuildContext context) => Align(
        alignment: Alignment.topCenter,
        child: Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          color: const Color(0xCC000000),
          child: Text(
            diagnostic.summary,
            style: KayanDesign.style(22, color: const Color(0xFF9CFF9C)),
          ),
        ),
      );

  Widget _panel(BuildContext context) => ColoredBox(
        color: const Color(0xF7000000),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(48, 32, 48, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    title,
                    style: KayanDesign.style(46,
                        weight: 700, color: const Color(0xFFFFFFFF)),
                  ),
                  const SizedBox(width: 24),
                  Expanded(
                    child: Text(
                      hint,
                      style: KayanDesign.style(24,
                          color: const Color(0xFFFFD54F)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Expanded(
                // A scroll view that never scrolls: a very long diagnosis is
                // clipped instead of throwing an overflow on the screen the
                // whole build exists to photograph.
                child: SingleChildScrollView(
                  physics: const NeverScrollableScrollPhysics(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final line in diagnostic.lines)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Text(
                            line,
                            style: KayanDesign.style(28,
                                color: const Color(0xFFEDEDED)),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (diagnostic.hasError)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0x33FF0000),
                    border: Border.all(color: const Color(0xFFFF8A80)),
                    borderRadius: const BorderRadius.all(Radius.circular(8)),
                  ),
                  child: Text(
                    diagnostic.errorLine,
                    style: KayanDesign.style(26, color: const Color(0xFFFF8A80)),
                  ),
                ),
            ],
          ),
        ),
      );
}
