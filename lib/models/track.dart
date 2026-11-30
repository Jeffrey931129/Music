class Track {
  final String id;
  final String name;
  final int? size;
  final String? md5Checksum;

  const Track({
    required this.id,
    required this.name,
    this.size,
    this.md5Checksum,
  });

  String get title {
    final dot = name.lastIndexOf('.');
    return dot > 0 ? name.substring(0, dot) : name;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'size': size,
    'md5Checksum': md5Checksum,
  };

  factory Track.fromJson(Map<String, dynamic> json) => Track(
    id: json['id'] as String,
    name: json['name'] as String,
    size: switch (json['size']) {
      final int v => v,
      final String v => int.tryParse(v),
      _ => null,
    },
    md5Checksum: json['md5Checksum'] as String?,
  );
}

String formatDuration(Duration d) {
  final m = d.inMinutes;
  final s = (d.inSeconds % 60).toString().padLeft(2, '0');
  return '$m:$s';
}
