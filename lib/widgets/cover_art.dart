import 'package:material_ui/material_ui.dart';

import 'music_glyph.dart';

const _gradientStart = Color(0xFF03A9F4);
const _gradientEnd = Color(0xFF7E57C2);

class CoverArt extends StatelessWidget {
  final double radius;
  final double glyphSize;
  const CoverArt({super.key, required this.radius, required this.glyphSize});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [_gradientStart, _gradientEnd],
        ),
      ),
      child: Center(
        child: MusicGlyph(size: glyphSize, color: Colors.white),
      ),
    );
  }
}
