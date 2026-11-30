import 'package:material_ui/material_ui.dart';

class MusicGlyph extends StatelessWidget {
  final double size;
  final Color color;
  const MusicGlyph({super.key, required this.size, required this.color});

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      'assets/images/note.png',
      width: size,
      height: size,
      color: color,
      colorBlendMode: BlendMode.modulate,
    );
  }
}
