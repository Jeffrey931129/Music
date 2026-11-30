import 'dart:math';

import 'package:material_ui/material_ui.dart';

class EqBars extends StatefulWidget {
  final bool playing;
  final Color color;
  final double size;
  const EqBars({
    super.key,
    required this.playing,
    required this.color,
    this.size = 24,
  });

  @override
  State<EqBars> createState() => _EqBarsState();
}

class _EqBarsState extends State<EqBars> with SingleTickerProviderStateMixin {
  static const _phases = [0.0, 1.7, 3.1, 4.6];
  static const _speeds = [1.0, 1.4, 0.8, 1.2];

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 5),
  );

  @override
  void initState() {
    super.initState();
    if (widget.playing) _controller.repeat();
  }

  @override
  void didUpdateWidget(EqBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.playing && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.playing && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    final barWidth = size / 7;
    return SizedBox(
      width: size,
      height: size,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final t = _controller.value * 2 * pi * 5;
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < _phases.length; i++)
                Container(
                  width: barWidth,
                  height:
                      size *
                      (widget.playing
                          ? 0.25 +
                                0.75 *
                                    (0.5 +
                                        0.5 * sin(t * _speeds[i] + _phases[i]))
                          : 0.25),
                  decoration: BoxDecoration(
                    color: widget.color,
                    borderRadius: BorderRadius.circular(barWidth / 2),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
