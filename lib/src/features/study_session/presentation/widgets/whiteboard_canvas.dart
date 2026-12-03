import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/l10n/generated/app_localizations.dart';
import '../controllers/whiteboard_controller.dart';

class _LiveStrokeNotifier extends ChangeNotifier
    implements ValueListenable<WhiteboardStroke?> {
  WhiteboardStroke? _stroke;
  List<Offset>? _points;

  @override
  WhiteboardStroke? get value => _stroke;

  void start(Offset point, Color color, double strokeWidth) {
    _points = <Offset>[point];
    _stroke = WhiteboardStroke(
      points: _points!,
      color: color,
      strokeWidth: strokeWidth,
    );
    notifyListeners();
  }

  void addPoint(Offset point) {
    final pts = _points;
    if (pts == null) return;
    pts.add(point);
    notifyListeners();
  }

  WhiteboardStroke? finish() {
    final completed = _stroke;
    _stroke = null;
    _points = null;
    if (completed != null) {
      notifyListeners();
    }
    return completed;
  }
}

/// Interactive drawing canvas overlay for active motor recall during study.
class WhiteboardCanvas extends ConsumerStatefulWidget {
  const WhiteboardCanvas({super.key});

  static const List<Color> _palette = [
    Colors.deepPurple,
    Colors.blue,
    Colors.teal,
    Colors.amber,
    Colors.deepOrange,
    Colors.pink,
  ];

  @override
  ConsumerState<WhiteboardCanvas> createState() => _WhiteboardCanvasState();
}

class _WhiteboardCanvasState extends ConsumerState<WhiteboardCanvas> {
  final _liveStroke = _LiveStrokeNotifier();

  @override
  void dispose() {
    _liveStroke.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final whiteboard = ref.watch(whiteboardControllerProvider);
    final notifier = ref.read(whiteboardControllerProvider.notifier);
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);

    if (!whiteboard.isOpen) {
      return const SizedBox.shrink();
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: Container(
        key: const Key('whiteboard_container'),
        color: theme.colorScheme.surface.withValues(alpha: 0.94),
        child: Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                key: const Key('whiteboard_gesture_detector'),
                behavior: HitTestBehavior.opaque,
                onPanStart: (details) => _liveStroke.start(
                  details.localPosition,
                  whiteboard.selectedColor,
                  whiteboard.strokeWidth,
                ),
                onPanUpdate: (details) =>
                    _liveStroke.addPoint(details.localPosition),
                onPanEnd: (_) {
                  final finished = _liveStroke.finish();
                  if (finished != null) notifier.commitStroke(finished);
                },
                onPanCancel: () {
                  final finished = _liveStroke.finish();
                  if (finished != null) notifier.commitStroke(finished);
                },
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: WhiteboardPainter(
                      strokes: whiteboard.strokes,
                      activeStroke: whiteboard.activeStroke,
                      liveStrokeNotifier: _liveStroke,
                    ),
                    size: Size.infinite,
                  ),
                ),
              ),
            ),
            Positioned(
              top: 8,
              left: 12,
              right: 12,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest.withValues(
                    alpha: 0.85,
                  ),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.08),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.draw_rounded,
                      size: 20,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: WhiteboardCanvas._palette.map((color) {
                            final isSelected =
                                whiteboard.selectedColor.toARGB32() ==
                                color.toARGB32();
                            return Semantics(
                              button: true,
                              selected: isSelected,
                              label:
                                  'Ink color #${color.toARGB32().toRadixString(16).padLeft(8, '0').substring(2)}',
                              child: GestureDetector(
                                key: Key(
                                  'whiteboard_color_${color.toARGB32().toRadixString(16)}',
                                ),
                                behavior: HitTestBehavior.opaque,
                                onTap: () => notifier.setColor(color),
                                child: SizedBox(
                                  width: 44,
                                  height: 44,
                                  child: Center(
                                    child: Container(
                                      width: 24,
                                      height: 24,
                                      decoration: BoxDecoration(
                                        color: color,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: isSelected
                                              ? theme.colorScheme.onSurface
                                              : Colors.transparent,
                                          width: 2,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    ),
                    IconButton(
                      key: const Key('whiteboard_undo_button'),
                      icon: const Icon(Icons.undo, size: 20),
                      tooltip: l10n?.undoReview ?? 'Undo',
                      onPressed: whiteboard.strokes.isNotEmpty
                          ? () => notifier.undo()
                          : null,
                    ),
                    IconButton(
                      key: const Key('whiteboard_clear_button'),
                      icon: const Icon(Icons.delete_outline, size: 20),
                      tooltip: l10n?.clearWhiteboard ?? 'Clear',
                      onPressed: !whiteboard.isEmpty
                          ? () => notifier.clear()
                          : null,
                    ),
                    IconButton(
                      key: const Key('whiteboard_close_button'),
                      icon: const Icon(Icons.close, size: 20),
                      tooltip: l10n?.close ?? 'Close',
                      onPressed: () => notifier.close(),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class WhiteboardPainter extends CustomPainter {
  WhiteboardPainter({
    required this.strokes,
    this.activeStroke,
    ValueListenable<WhiteboardStroke?>? liveStrokeNotifier,
  }) : _liveStrokeNotifier = liveStrokeNotifier,
       super(repaint: liveStrokeNotifier);

  final List<WhiteboardStroke> strokes;
  final WhiteboardStroke? activeStroke;
  final ValueListenable<WhiteboardStroke?>? _liveStrokeNotifier;

  @override
  void paint(Canvas canvas, Size size) {
    final live = _liveStrokeNotifier?.value ?? activeStroke;
    final allStrokes = [...strokes, ?live];

    for (final stroke in allStrokes) {
      if (stroke.points.isEmpty) continue;
      final paint = Paint()
        ..color = stroke.color
        ..strokeWidth = stroke.strokeWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;

      if (stroke.points.length == 1) {
        canvas.drawCircle(
          stroke.points.first,
          stroke.strokeWidth / 2,
          paint..style = PaintingStyle.fill,
        );
      } else {
        final path = Path();
        path.moveTo(stroke.points.first.dx, stroke.points.first.dy);
        for (int i = 1; i < stroke.points.length; i++) {
          path.lineTo(stroke.points[i].dx, stroke.points[i].dy);
        }
        canvas.drawPath(path, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant WhiteboardPainter oldDelegate) =>
      strokes != oldDelegate.strokes ||
      activeStroke != oldDelegate.activeStroke;
}
