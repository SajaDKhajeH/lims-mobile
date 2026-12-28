import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/academy/academy.dart';
import '../../core/academy/academy_lookup_service.dart';
import '../../core/academy/academy_qr_parser.dart';
import '../../core/academy/national_code.dart';
import '../../core/academy/qr_academy_resolver.dart';
import '../../core/tenant/tenant_config.dart';
import '../theme/app_tokens.dart';
import '../widgets/busy_button.dart';
import '../widgets/lims_loading.dart';
import '../widgets/tenant_logo.dart';
import 'academy_picker_sheet.dart';
import 'qr_scanner_view.dart';

enum _DiscoveryMode { nationalCode, qr }

/// Academy Discovery (MIGRATION_SPEC.md §3.2, public mode only).
///
/// Option A: national code → lookup API → auto-select (1) or picker (many).
/// Option B: scan the academy's registration-desk QR code.
/// The chosen academy is handed to [onAcademySelected], which persists it and
/// opens the portal.
class AcademyDiscoveryScreen extends StatefulWidget {
  const AcademyDiscoveryScreen({
    super.key,
    required this.tenant,
    required this.lookupService,
    required this.qrResolver,
    required this.onAcademySelected,
  });

  final TenantConfig tenant;
  final AcademyLookupService lookupService;
  final QrAcademyResolver qrResolver;
  final Future<void> Function(Academy academy) onAcademySelected;

  @override
  State<AcademyDiscoveryScreen> createState() => _AcademyDiscoveryScreenState();
}

class _AcademyDiscoveryScreenState extends State<AcademyDiscoveryScreen> with SingleTickerProviderStateMixin {
  late final _tabs = TabController(length: _DiscoveryMode.values.length, vsync: this);
  _DiscoveryMode _mode = _DiscoveryMode.nationalCode;
  bool _selecting = false;

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _select(Academy academy) async {
    if (_selecting) return;
    setState(() => _selecting = true);
    try {
      await widget.onAcademySelected(academy);
    } finally {
      if (mounted) setState(() => _selecting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Scaffold(
      body: SafeArea(
        child: AbsorbPointer(
          absorbing: _selecting,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.xl, AppSpacing.lg, AppSpacing.lg),
            children: [
              const Center(child: TenantLogo()),
              const SizedBox(height: AppSpacing.md),
              Text(
                'انتخاب آموزشگاه',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'برای ورود، کد ملی خود را وارد کنید یا کیوآر کد آموزشگاه را اسکن کنید.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: AppSpacing.lg),
              TabBar(
                controller: _tabs,
                onTap: (index) => setState(() => _mode = _DiscoveryMode.values[index]),
                tabs: const [
                  _ModeTab(icon: Icons.badge_outlined, label: 'ورود با کدملی'),
                  _ModeTab(icon: Icons.qr_code_scanner_rounded, label: 'اسکن کیوآر کد'),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              // The scanner widget is only built while its tab is active, so
              // the camera is released as soon as the user leaves the tab.
              switch (_mode) {
                _DiscoveryMode.nationalCode => _NationalCodeForm(
                    lookupService: widget.lookupService,
                    onSelected: _select,
                  ),
                _DiscoveryMode.qr => QrScannerView(
                    parser: AcademyQrParser(widget.tenant.publicConfig!),
                    resolver: widget.qrResolver,
                    onAcademy: _select,
                  ),
              },
              // The button of the national code form shows its own progress.
              if (_selecting && _mode == _DiscoveryMode.qr) ...[
                const SizedBox(height: AppSpacing.lg),
                const Center(child: LimsLoading()),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ModeTab extends StatelessWidget {
  const _ModeTab({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Tab(
        height: 54,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: AppSpacing.sm,
          children: [Icon(icon, size: 20), Flexible(child: Text(label, overflow: TextOverflow.ellipsis))],
        ),
      );
}

class _NationalCodeForm extends StatefulWidget {
  const _NationalCodeForm({required this.lookupService, required this.onSelected});

  final AcademyLookupService lookupService;
  final Future<void> Function(Academy academy) onSelected;

  @override
  State<_NationalCodeForm> createState() => _NationalCodeFormState();
}

class _NationalCodeFormState extends State<_NationalCodeForm> {
  final _formKey = GlobalKey<FormState>();
  final _controller = TextEditingController();
  AutovalidateMode _autovalidate = AutovalidateMode.disabled;
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _error = null;
      _autovalidate = AutovalidateMode.onUserInteraction;
    });
    if (!_formKey.currentState!.validate()) return;

    setState(() => _loading = true);
    try {
      final academies = await widget.lookupService.lookup(NationalCode.normalize(_controller.text));
      if (!mounted) return;
      switch (academies) {
        case []:
          setState(() => _error = 'آموزشگاهی با این کد ملی یافت نشد. کیوآر کد آموزشگاه را اسکن کنید.');
        case [final only]:
          await widget.onSelected(only);
        default:
          final picked = await showAcademyPicker(context, academies);
          if (picked != null) await widget.onSelected(picked);
      }
    } on AcademyLookupException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Form(
      key: _formKey,
      autovalidateMode: _autovalidate,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: _controller,
            enabled: !_loading,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            // Digits read left-to-right even inside the RTL layout.
            textDirection: TextDirection.ltr,
            textAlign: TextAlign.right,
            style: theme.textTheme.bodyMedium,
            inputFormatters: const [_NationalCodeInputFormatter()],
            decoration: const InputDecoration(
              hintText: 'کد ملی خود را وارد کنید',
              hintTextDirection: TextDirection.rtl,
              prefixIcon: Icon(Icons.badge_outlined),
            ),
            validator: NationalCode.validate,
            onFieldSubmitted: (_) => _submit(),
          ),
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: AppColors.error),
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          BusyButton(label: 'ورود', isBusy: _loading, onPressed: _submit),
        ],
      ),
    );
  }
}

/// Accepts Persian/Arabic/ASCII digits (normalized to ASCII), max 10.
class _NationalCodeInputFormatter extends TextInputFormatter {
  const _NationalCodeInputFormatter();

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    var digits = NationalCode.normalize(newValue.text);
    if (digits.length > 10) digits = digits.substring(0, 10);
    return TextEditingValue(
      text: digits,
      selection: TextSelection.collapsed(offset: digits.length),
    );
  }
}
