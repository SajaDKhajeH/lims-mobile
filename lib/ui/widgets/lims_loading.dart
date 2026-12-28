import 'package:flutter/material.dart';

import 'looping_animation.dart';

/// The portal's loading animation: the LIMS wordmark with a dot over the "I"
/// that moves down and up.
///
/// Shapes, colors, size and timing are those of the portal
/// (`src/components/Loading/Loading.tsx` and `index.module.scss`). The colors
/// belong to the LIMS logo, so an academy's own color does not change them.
/// Android shows the same picture before the first Flutter frame
/// (`res/drawable/lims_splash.xml`).
class LimsLoading extends StatefulWidget {
  const LimsLoading({super.key, this.animate = true});

  static const size = Size(136, 48);

  /// The way of the dot, in units of the drawing (68 x 24).
  static const dotTravel = 5.0;

  final bool animate;

  /// How far down the dot is at [t] (0 to 1) of one round.
  static double dotOffset(double t) =>
      dotTravel * Curves.easeInOut.transform(t < 0.5 ? t * 2 : 2 - t * 2);

  @override
  State<LimsLoading> createState() => _LimsLoadingState();
}

class _LimsLoadingState extends State<LimsLoading> with SingleTickerProviderStateMixin, LoopingAnimation {
  @override
  bool get animate => widget.animate;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: animate ? 'در حال بارگذاری' : 'لیمس',
      child: RepaintBoundary(
        child: CustomPaint(size: LimsLoading.size, painter: _LimsPainter(loop)),
      ),
    );
  }
}

class _LimsPainter extends CustomPainter {
  _LimsPainter(this.loop) : super(repaint: loop);

  final Animation<double> loop;

  static const _viewBox = Size(68, 24);
  static final _letterPaint = Paint()..color = const Color(0xFF009EAA);
  static final _dotPaint = Paint()..color = const Color(0xFFE87E3C);

  static final Path _dot = parseSvgPath(
    'M10.0044 2.48968e-10C10.5347 8.36631e-06 11.0433 0.21065 11.4183 0.585584'
    'C11.7933 0.960518 12.0039 1.46903 12.0039 1.99927'
    'C12.0039 2.39469 11.8866 2.78122 11.6669 3.11'
    'C11.4472 3.43878 11.1349 3.69503 10.7696 3.84635'
    'C10.4042 3.99767 10.0022 4.03726 9.61431 3.96011'
    'C9.22644 3.88297 8.87015 3.69256 8.59052 3.41295'
    'C8.31088 3.13335 8.12045 2.77711 8.0433 2.38928'
    'C7.96615 2.00146 8.00576 1.59948 8.1571 1.23416'
    'C8.30844 0.868841 8.56473 0.556601 8.89355 0.336923'
    'C9.22238 0.117245 9.60897 -6.23871e-06 10.0044 2.48968e-10Z',
  );

  static final List<Path> _letters = const [
    'M16.0146 0.39986V23.5913C16.0146 23.8578 16.1479 23.9911 16.4146 23.9911H19.6138'
        'C19.8804 23.9911 20.0137 23.8578 20.0137 23.5913V0.39986'
        'C20.0137 0.133287 19.8804 0 19.6138 0H16.4146C16.1479 0 16.0146 0.133287 16.0146 0.39986'
        'Z',
    'M24.4133 0H27.6125C27.7461 0 27.8646 0.0665295 27.9374 0.167788L27.9383 0.16889'
        'L27.9487 0.18441L27.9494 0.184885L27.9543 0.193053L27.9594 0.201382L27.9596 0.201854'
        'L27.9628 0.207281L36.0106 14.1445L44.0584 0.207281L44.0616 0.201854L44.0618 0.201382'
        'L44.0667 0.193053L44.0718 0.184885L44.0724 0.18441L44.0829 0.16889L44.0838 0.167788'
        'C44.1566 0.0665295 44.2751 0 44.4087 0H47.6079'
        'C47.8279 0 48.0078 0.180405 48.0078 0.399703V23.5915'
        'C48.0078 23.8107 47.8277 23.9911 47.6079 23.9911H44.4087'
        'C44.1889 23.9911 44.0088 23.8109 44.0088 23.5915V8.29056L36.3571 21.542'
        'C36.2836 21.6691 36.1576 21.7419 36.0107 21.7419'
        'C35.8639 21.7419 35.7378 21.6691 35.6644 21.542L28.0127 8.29056V23.5915'
        'C28.0127 23.8107 27.8326 23.9911 27.6128 23.9911H24.4136'
        'C24.1938 23.9911 24.0137 23.8109 24.0137 23.5915V0.399703'
        'C24.0137 0.180247 24.1934 0 24.4133 0Z',
    'M4.0063 18.845V0.400144C4.0063 0.180562 3.82558 0 3.60641 0H0.399941'
        'C0.180142 0 0 0.18113 0 0.400144L6.7395e-05 18.0633'
        'C1.30981 18.4363 2.65236 18.6985 4.0063 18.845Z',
    'M0.00157902 19.1055L4.6601e-08 22.8785'
        'C-9.45992e-05 23.0911 0.143987 23.2702 0.351735 23.3155'
        'C4.53908 24.2294 9.4699 24.2294 13.6573 23.3155'
        'C13.8652 23.2702 14.0091 23.0911 14.0091 22.8785L14.0078 19.6827'
        'C14.0077 19.5408 13.9483 19.4187 13.8365 19.3311'
        'C13.7248 19.2434 13.592 19.2149 13.4541 19.2487'
        'C9.20859 20.2908 4.1747 20.243 0.00157902 19.1055Z',
    'M68 0.39986V3.5987C68 3.81857 67.8202 3.99853 67.6001 3.99853H57.1002'
        'C56.4959 3.99853 56.0029 4.49135 56.0029 5.09565V8.89911'
        'C56.0029 9.50344 56.4959 9.99626 57.1002 9.99626H62.8794'
        'C65.6998 9.99626 68 12.2962 68 15.1163C68 16.3679 68 17.6195 68 18.8711'
        'C68 21.6911 65.6998 23.9912 62.8794 23.9912H52.4038'
        'C52.1837 23.9912 52.0039 23.8112 52.0039 23.5913V20.3925'
        'C52.0039 20.1726 52.1837 19.9926 52.4038 19.9926H62.9037'
        'C63.5081 19.9926 64.001 19.4998 64.001 18.8955V15.0919'
        'C64.001 14.4876 63.5081 13.9948 62.9037 13.9948H57.1246'
        'C54.3042 13.9948 52.0039 11.6948 52.0039 8.87476'
        'C52.0039 8.24901 52.0039 7.6232 52.0039 6.99738'
        'C52.0039 6.37157 52.0039 5.74585 52.0039 5.12004C52.0039 2.29998 54.3042 0 57.1246 0'
        'H67.6001C67.8202 0 68 0.179931 68 0.39986Z',
  ].map(parseSvgPath).toList();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / _viewBox.width, size.height / _viewBox.height);
    for (final letter in _letters) {
      canvas.drawPath(letter, _letterPaint);
    }
    canvas.translate(0, LimsLoading.dotOffset(loop.value));
    canvas.drawPath(_dot, _dotPaint);
  }

  @override
  bool shouldRepaint(_LimsPainter oldDelegate) => oldDelegate.loop != loop;
}

/// Reads the path commands of the logo: absolute M, L, H, V, C and Z.
@visibleForTesting
Path parseSvgPath(String data) {
  final path = Path()..fillType = PathFillType.evenOdd;
  var x = 0.0, y = 0.0;
  for (final command in RegExp('([A-Z])([^A-Z]*)').allMatches(data)) {
    final n = [
      for (final number in RegExp(r'-?\d+(?:\.\d+)?(?:e[-+]?\d+)?').allMatches(command[2]!)) double.parse(number[0]!),
    ];
    switch (command[1]) {
      case 'M':
        path.moveTo(x = n[0], y = n[1]);
      case 'L':
        path.lineTo(x = n[0], y = n[1]);
      case 'H':
        path.lineTo(x = n[0], y);
      case 'V':
        path.lineTo(x, y = n[0]);
      case 'C':
        for (var i = 0; i < n.length; i += 6) {
          path.cubicTo(n[i], n[i + 1], n[i + 2], n[i + 3], x = n[i + 4], y = n[i + 5]);
        }
      case 'Z':
        path.close();
      default:
        throw FormatException('Unsupported path command', command[1]);
    }
  }
  return path;
}
