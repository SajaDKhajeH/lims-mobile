import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../core/academy/academy.dart';
import '../../core/academy/academy_qr_parser.dart';
import '../../core/academy/qr_academy_resolver.dart';
import '../theme/app_tokens.dart';

/// Camera view for academy QR codes (MIGRATION_SPEC.md §3.2 option B).
///
/// Owns its [MobileScannerController]; disposing this widget (switching tabs,
/// leaving the screen) releases the camera.
class QrScannerView extends StatefulWidget {
  const QrScannerView({super.key, required this.parser, required this.resolver, required this.onAcademy});

  final AcademyQrParser parser;
  final QrAcademyResolver resolver;
  final Future<void> Function(Academy academy) onAcademy;

  @override
  State<QrScannerView> createState() => _QrScannerViewState();
}

class _QrScannerViewState extends State<QrScannerView> {
  final _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
  );

  static const _retryPause = Duration(seconds: 3);

  bool _handled = false;
  bool _working = false;
  String? _error;
  String? _lastRejected;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_handled) return;
    final raw = capture.barcodes.map((b) => b.rawValue).whereType<String>().firstOrNull;
    if (raw == null || raw == _lastRejected) return;

    switch (widget.parser.parse(raw)) {
      case AcademyQrInvalid(:final message):
        setState(() {
          _lastRejected = raw;
          _error = message;
        });
      case AcademyQrValid(:final academy):
        await _whileStopped(() => widget.onAcademy(academy));
      case final AcademyQrCustomer customer:
        await _whileStopped(() async {
          final (academy, error) = await widget.resolver.resolve(customer);
          if (!mounted) return;
          if (academy != null) return widget.onAcademy(academy);
          setState(() {
            _working = false;
            _error = error;
          });
          // The code is probably still in front of the camera. A final answer is
          // not asked again; without an answer, not again at once.
          if (error == QrAcademyResolver.noPortal) {
            _lastRejected = raw;
          } else {
            await Future<void>.delayed(_retryPause);
          }
        });
    }
  }

  /// The camera rests during [work]. If this screen is still there afterwards
  /// (it failed or was cancelled), another scan is possible, also of the same code.
  Future<void> _whileStopped(Future<void> Function() work) async {
    _handled = true;
    setState(() {
      _error = null;
      _working = true;
    });
    await _controller.stop();
    await work();
    if (!mounted) return;
    setState(() => _working = false);
    _handled = false;
    await _controller.start();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AspectRatio(
          aspectRatio: 1,
          child: ClipRRect(
            borderRadius: AppRadii.field,
            child: Stack(
              fit: StackFit.expand,
              children: [
                MobileScanner(
                  controller: _controller,
                  onDetect: _onDetect,
                  errorBuilder: (context, error) => _ScannerError(error: error),
                ),
                IgnorePointer(
                  child: Center(
                    child: FractionallySizedBox(
                      widthFactor: 0.65,
                      heightFactor: 0.65,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: AppRadii.field,
                          border: Border.all(color: Colors.white, width: 3),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Text(
          _error ?? (_working ? 'در حال دریافت اطلاعات آموزشگاه…' : 'کیوآر کد آموزشگاه را داخل کادر قرار دهید.'),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: _error == null ? scheme.onSurfaceVariant : AppColors.error,
          ),
        ),
      ],
    );
  }
}

class _ScannerError extends StatelessWidget {
  const _ScannerError({required this.error});

  final MobileScannerException error;

  @override
  Widget build(BuildContext context) {
    final message = switch (error.errorCode) {
      MobileScannerErrorCode.permissionDenied =>
        'دسترسی به دوربین داده نشده است. از تنظیمات دستگاه، اجازه دسترسی به دوربین را فعال کنید.',
      MobileScannerErrorCode.unsupported => 'این دستگاه از اسکن کیوآر کد پشتیبانی نمی‌کند.',
      _ => 'راه‌اندازی دوربین ممکن نشد. دوباره تلاش کنید.',
    };
    return ColoredBox(
      color: AppColors.textPrimary,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.no_photography_outlined, color: Colors.white, size: 40),
              const SizedBox(height: AppSpacing.md),
              Text(message, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
            ],
          ),
        ),
      ),
    );
  }
}
