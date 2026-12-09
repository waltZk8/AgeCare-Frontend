part of 'entertainment.dart';

// Five evenly spaced columns and rows keep the numbered targets separated.
const _dotFigures = [
  (
    name: 'Casa',
    points: [
      Offset(0, 4),
      Offset(0, 2),
      Offset(2, 0),
      Offset(4, 2),
      Offset(4, 4)
    ]
  ),
  (
    name: 'Cometa',
    points: [
      Offset(2, 0),
      Offset(4, 2),
      Offset(2, 3),
      Offset(1, 4),
      Offset(0, 2),
      Offset(1, 1)
    ]
  ),
  (
    name: 'Velero',
    points: [
      Offset(0, 3),
      Offset(1, 4),
      Offset(3, 4),
      Offset(4, 3),
      Offset(2, 3),
      Offset(2, 0),
      Offset(1, 2)
    ]
  ),
  (
    name: 'Pez',
    points: [
      Offset(0, 1),
      Offset(1, 2),
      Offset(2, 1),
      Offset(3, 1),
      Offset(4, 2),
      Offset(3, 3),
      Offset(2, 3),
      Offset(0, 3)
    ]
  ),
  (
    name: 'Corona',
    points: [
      Offset(0, 4),
      Offset(0, 1),
      Offset(1, 2),
      Offset(2, 0),
      Offset(3, 2),
      Offset(4, 1),
      Offset(4, 4),
      Offset(3, 4),
      Offset(1, 4)
    ]
  ),
  (
    name: 'Robot',
    points: [
      Offset(1, 0),
      Offset(3, 0),
      Offset(3, 1),
      Offset(4, 2),
      Offset(4, 3),
      Offset(3, 4),
      Offset(1, 4),
      Offset(0, 3),
      Offset(0, 2),
      Offset(1, 1)
    ]
  ),
];

class _DotPath extends CustomPainter {
  const _DotPath(this.points, this.connected, this.won, this.color);
  final Color color;
  final List<Offset> points;
  final int connected;
  final bool won;

  Offset position(int index, Size size) => Offset(
        32 + points[index].dx * (size.width - 64) / 4,
        32 + points[index].dy * (size.height - 64) / 4,
      );

  @override
  void paint(Canvas canvas, Size size) {
    if (connected < 2) return;
    final first = position(0, size);
    final path = Path()..moveTo(first.dx, first.dy);
    for (var index = 1; index < connected; index++) {
      final point = position(index, size);
      path.lineTo(point.dx, point.dy);
    }
    if (won) path.close();
    canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 5);
  }

  @override
  bool shouldRepaint(covariant _DotPath oldDelegate) =>
      points != oldDelegate.points ||
      connected != oldDelegate.connected ||
      won != oldDelegate.won ||
      color != oldDelegate.color;
}

const _puzzleScenes = [
  'Laguna de la cordillera',
  'Faro de la costa',
  'Huerta de primavera'
];

class _Landscape extends CustomPainter {
  const _Landscape(this.scene, this.rows, this.cols,
      {this.piece, required this.dark});
  final bool dark;
  final int scene, rows, cols;
  final int? piece;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    if (piece case final index?) {
      canvas.translate(
          -(index % cols) * size.width, -(index ~/ cols) * size.height);
      canvas.scale(size.width * cols, size.height * rows);
    } else {
      canvas.scale(size.width, size.height);
    }

    Color shade(Color color) =>
        dark ? Color.lerp(color, const Color(0xff121823), .44)! : color;

    void rectangle(double x, double y, double w, double h, Color color) =>
        canvas.drawRect(
            Rect.fromLTWH(x, y, w, h), Paint()..color = shade(color));
    void oval(double x, double y, double w, double h, Color color) => canvas
        .drawOval(Rect.fromLTWH(x, y, w, h), Paint()..color = shade(color));
    void polygon(List<Offset> points, Color color) {
      final path = Path()..addPolygon(points, true);
      canvas.drawPath(path, Paint()..color = shade(color));
    }

    switch (scene) {
      case 0:
        rectangle(0, 0, 1, 1, const Color(0xffb8e1ee));
        oval(.12, .12, .12, .12, const Color(0xfff8c868));
        polygon(const [
          Offset(0, .64),
          Offset(.27, .23),
          Offset(.47, .54),
          Offset(.68, .18),
          Offset(1, .59),
          Offset(1, .77),
          Offset(0, .77)
        ], const Color(0xff566a86));
        polygon(const [
          Offset(.54, .42),
          Offset(.68, .18),
          Offset(.84, .40),
          Offset(.72, .36),
          Offset(.64, .43)
        ], Colors.white);
        rectangle(0, .66, 1, .34, const Color(0xff369baf));
        polygon(const [
          Offset(0, .80),
          Offset(.32, .77),
          Offset(.53, 1),
          Offset(0, 1)
        ], const Color(0xff446d52));
        oval(.62, .79, .24, .025, const Color(0xffcdf1f3));
      case 1:
        rectangle(0, 0, 1, 1, const Color(0xfff7dcb4));
        rectangle(0, .49, 1, .51, const Color(0xff3d8da4));
        polygon(const [
          Offset(.53, 1),
          Offset(.75, .72),
          Offset(1, .67),
          Offset(1, 1)
        ], const Color(0xff92725e));
        rectangle(.78, .32, .10, .40, Colors.white);
        rectangle(.78, .49, .10, .10, const Color(0xffb44447));
        polygon(const [Offset(.74, .32), Offset(.83, .19), Offset(.92, .32)],
            const Color(0xffb44447));
        polygon(const [Offset(.76, .35), Offset(.21, .22), Offset(.21, .46)],
            const Color(0xfffff0c9));
        oval(.16, .73, .26, .025, Colors.white);
        oval(.27, .86, .17, .025, Colors.white);
      default:
        rectangle(0, 0, 1, 1, const Color(0xffcde9dd));
        rectangle(0, .52, 1, .48, const Color(0xff568d68));
        polygon(const [
          Offset(.10, 1),
          Offset(.40, .55),
          Offset(.57, .55),
          Offset(.87, 1)
        ], const Color(0xffe8c693));
        rectangle(.63, .31, .24, .26, const Color(0xfff7e1b4));
        polygon(const [Offset(.59, .33), Offset(.75, .17), Offset(.91, .33)],
            const Color(0xffa55458));
        rectangle(.72, .45, .07, .12, const Color(0xff55738b));
        for (var index = 0; index < 5; index++) {
          final x = .07 + index * .060;
          final y = .53 + index * .083;
          oval(x, y, .065, .065,
              index.isEven ? const Color(0xffbd5384) : const Color(0xfff5bb4b));
        }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _Landscape oldDelegate) =>
      scene != oldDelegate.scene ||
      rows != oldDelegate.rows ||
      cols != oldDelegate.cols ||
      piece != oldDelegate.piece ||
      dark != oldDelegate.dark;
}

typedef _Prop = ({String name, String before, String? after});

const _scenes = [
  (
    name: 'Jardín',
    props: <_Prop>[
      (name: 'Sol', before: '☀️', after: '🌙'),
      (name: 'Flor izquierda', before: '🌷', after: '🌻'),
      (name: 'Mariposa', before: '🦋', after: '🐝'),
      (name: 'Árbol', before: '🌳', after: null),
      (name: 'Sendero', before: '🪨', after: null),
      (name: 'Flor derecha', before: '🌼', after: null),
    ]
  ),
  (
    name: 'Playa',
    props: <_Prop>[
      (name: 'Embarcación', before: '⛵', after: null),
      (name: 'Sombrilla', before: '⛱️', after: '🌂'),
      (name: 'Concha', before: '🐚', after: null),
      (name: 'Balde', before: '🪣', after: '🧺'),
      (name: 'Junto al agua', before: '🦀', after: '🐟'),
      (name: 'Palmera', before: '🌴', after: null),
    ]
  ),
  (
    name: 'Cocina',
    props: <_Prop>[
      (name: 'Para beber', before: '☕', after: '🥛'),
      (name: 'Cucharón', before: '🥄', after: null),
      (name: 'Pan', before: '🍞', after: '🥐'),
      (name: 'Olla', before: '🍲', after: null),
      (name: 'Fruta', before: '🍐', after: '🍌'),
      (name: 'Plato', before: '🍽️', after: null),
    ]
  ),
  (
    name: 'Feria',
    props: <_Prop>[
      (name: 'Canasto', before: '🧺', after: null),
      (name: 'Verdura', before: '🥕', after: '🥦'),
      (name: 'Flores', before: '💐', after: null),
      (name: 'Fruta roja', before: '🍎', after: '🍓'),
      (name: 'Puesto del pan', before: '🥖', after: null),
      (name: 'Al fondo', before: '🚲', after: '🛴'),
    ]
  ),
  (
    name: 'Patio de lluvia',
    props: <_Prop>[
      (name: 'Cielo', before: '🌧️', after: '🌈'),
      (name: 'Botas', before: '🥾', after: null),
      (name: 'Bajo la lluvia', before: '🐌', after: '🐸'),
      (name: 'Paraguas', before: '☔', after: null),
      (name: 'En el jardín', before: '🌱', after: '🌿'),
      (name: 'Regadera', before: '🚿', after: null),
    ]
  ),
];
