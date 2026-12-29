part of 'main.dart';

class _AvatarPreview extends CustomPainter {
  final Json v;
  _AvatarPreview(this.v);
  @override
  bool shouldRepaint(_AvatarPreview old) =>
      !const DeepCollectionEquality().equals(v, old.v);
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 120, size.height / 120);
    canvas.clipPath(Path()..addOval(const Rect.fromLTWH(0, 0, 120, 120)));
    const dark = Color(0xff2e2733);
    Color color(String key) {
      final options = _avatarOptions[key]!;
      final i = options.indexOf(v[key]);
      final palette = switch (key) {
        'skinColors' => [
          0xfd9841,
          0xf8d25c,
          0xffdbb4,
          0xedb98a,
          0xd08b5b,
          0xae5d29,
          0x614335,
        ],
        'hairColor' || 'facialHairColor' => [
          0xa55728,
          0x2c1b18,
          0xb58143,
          0xd6b370,
          0x724133,
          0x4a2c20,
          0xff8ac0,
          0xe8e1e1,
          0xc93305,
          0xbab8be,
        ],
        _ => [
          0x262e33,
          0x65c9ff,
          0x5199e4,
          0x25557c,
          0xe6e6e6,
          0x929598,
          0x3c4f5c,
          0xb1e2ff,
          0xa7ffc4,
          0xffdeb5,
          0xffafb9,
          0xffffb1,
          0xff488e,
          0xff5c5c,
          0xffffff,
        ],
      };
      return i < 0 || i >= palette.length
          ? dark
          : Color(0xff000000 | palette[i]);
    }

    void oval(double x, double y, double w, double h, Color c) =>
        canvas.drawOval(
          Rect.fromCenter(center: Offset(x, y), width: w, height: h),
          Paint()..color = c,
        );
    void arc(
      double x,
      double y,
      double w,
      double h,
      bool down,
      Color c,
      double stroke,
    ) => canvas.drawArc(
      Rect.fromCenter(center: Offset(x, y), width: w, height: h),
      down ? 0 : math.pi,
      math.pi,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..color = c,
    );
    final top = v['top'].toString(),
        hat = !top.contains('Hair') && top != 'Eyepatch',
        skin = color('skinColors'),
        hair = color(hat ? 'hatColor' : 'hairColor');
    oval(60, 60, 120, 120, const Color(0xffd7e9f9));
    if (top.startsWith('Long') || top == 'Hijab') oval(60, 62, 88, 102, hair);
    oval(60, 121, 96, 59, color('colorFabric'));
    oval(60, 88, 25, 26, skin);
    oval(60, 57, 79, 16, skin);
    oval(60, 55, 66, 79, skin);
    if (top != 'NoHair' && top != 'Eyepatch') {
      oval(60, 28, 76, 37, hair);
      if (hat) oval(60, 40, top == 'Hat' ? 100 : 76, 11, hair);
      if (top.endsWith('Bun')) oval(60, 12, 29, 25, hair);
    }
    for (final x in [46.0, 74.0]) {
      arc(x, 49, 12, 4, v['eyebrows'].toString().contains('Sad'), dark, 2);
      if (['Close', 'Happy', 'Squint'].contains(v['eyes']) ||
          x == 46 && v['eyes'] == 'Wink') {
        arc(x, 59, 9, 5, false, dark, 2);
      } else {
        oval(x, 58, 6, 6, v['eyes'] == 'Hearts' ? Colors.red : dark);
      }
      if (top == 'Eyepatch' && x == 46 ||
          v['topAccessory'] != 'Blank' && top != 'Eyepatch') {
        arc(x, 58, 22, 18, true, dark, 2);
        arc(x, 58, 22, 18, false, dark, 2);
        if (top == 'Eyepatch' ||
            ['Sunglasses', 'Wayfarers'].contains(v['topAccessory'])) {
          oval(x, 58, 21, 17, dark);
        }
      }
    }
    if (v['facialHair'].toString().startsWith('Beard')) {
      arc(60, 66, 57, 51, true, color('facialHairColor'), 9);
    }
    if (v['facialHair'].toString().startsWith('Moustache')) {
      oval(60, 71, 26, 6, color('facialHairColor'));
    }
    final mouth = v['mouthTypes'];
    arc(
      60,
      77,
      16,
      mouth == 'Serious' ? 1 : 10,
      !['Concerned', 'Sad', 'Disbelief'].contains(mouth),
      dark,
      2.4,
    );
    canvas.restore();
  }
}
