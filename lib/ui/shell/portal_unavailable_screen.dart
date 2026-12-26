import 'package:flutter/material.dart';

import '../../core/portal/portal_resolver.dart';
import '../../core/tenant/tenant_config.dart';
import '../../networking/connectivity_service.dart';
import '../widgets/offline_overlay.dart';

/// Shown by a dedicated app that does not know its portal address: the first
/// start without network, or an academy without a student portal.
class PortalUnavailableScreen extends StatefulWidget {
  const PortalUnavailableScreen({
    super.key,
    required this.reason,
    required this.connectivity,
    required this.resolve,
    required this.onFound,
  });

  final PortalNotFoundReason reason;
  final ConnectivityService connectivity;
  final Future<PortalResolution> Function() resolve;
  final void Function(PortalTarget target) onFound;

  @override
  State<PortalUnavailableScreen> createState() => _PortalUnavailableScreenState();
}

class _PortalUnavailableScreenState extends State<PortalUnavailableScreen> {
  late PortalNotFoundReason _reason = widget.reason;
  bool _retrying = false;

  @override
  void initState() {
    super.initState();
    widget.connectivity.addListener(_onConnectivityChanged);
  }

  @override
  void dispose() {
    widget.connectivity.removeListener(_onConnectivityChanged);
    super.dispose();
  }

  void _onConnectivityChanged() {
    setState(() {});
    if (widget.connectivity.isOnline) _retry();
  }

  Future<void> _retry() async {
    if (_retrying) return;
    setState(() => _retrying = true);
    final resolution = await widget.resolve();
    if (!mounted) return;
    switch (resolution) {
      case PortalFound(:final target):
        widget.onFound(target);
      case PortalNotFound(:final reason):
        setState(() {
          _reason = reason;
          _retrying = false;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDeviceOffline = !widget.connectivity.isOnline;
    return Scaffold(
      body: SafeArea(
        child: OfflineOverlay(
          isDeviceOffline: isDeviceOffline,
          isRetrying: _retrying,
          onRetry: _retry,
          serverMessage: _reason == PortalNotFoundReason.notConfigured
              ? 'پورتال این آموزشگاه در دسترس نیست. لطفاً با آموزشگاه تماس بگیرید.'
              : null,
        ),
      ),
    );
  }
}
