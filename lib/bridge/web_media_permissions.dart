import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:permission_handler/permission_handler.dart';

import '../core/tenant/tenant_config.dart';

/// Outcome of asking Android for one runtime permission.
enum RuntimePermissionResult { granted, denied, permanentlyDenied }

/// Asks Android for a runtime permission. Injected so the policy is testable.
typedef RuntimePermissionRequester = Future<RuntimePermissionResult> Function(Permission permission);

/// Decides WebView media requests (`getUserMedia`, e.g. the voice recorder on
/// the messaging page).
///
/// Android WebView denies `getUserMedia` unless the app answers
/// `WebChromeClient.onPermissionRequest`, AND the app itself holds the
/// matching runtime permission (RECORD_AUDIO / CAMERA). This class does both:
///
///   1. Only pages on the current portal's allowed hosts may get media access.
///      A third-party page or iframe in the WebView (payment widget, ad, link
///      that slipped through) is always denied.
///   2. Only microphone and camera are supported; anything else is denied.
///   3. Each resource is granted only if Android grants the runtime
///      permission. The system prompt appears on first use, not at startup.
class WebMediaPermissions {
  WebMediaPermissions({
    required this.target,
    RuntimePermissionRequester? requester,
    this.onPermanentlyDenied,
  }) : _requester = requester ?? _requestFromSystem;

  final PortalTarget target;
  final RuntimePermissionRequester _requester;

  /// Called when the user has permanently denied a permission, so the UI can
  /// point them to the app settings (Android will not prompt again).
  final void Function(Set<Permission> permissions)? onPermanentlyDenied;

  /// Serializes requests: permission_handler rejects a request while another
  /// is in progress, and pages may ask for audio and video back to back.
  Future<void> _queue = Future.value();

  static final _runtimePermissionFor = {
    PermissionResourceType.MICROPHONE: Permission.microphone,
    PermissionResourceType.CAMERA: Permission.camera,
  };

  Future<PermissionResponse> handle(PermissionRequest request) {
    final result = _queue.then((_) => _decide(request));
    _queue = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<PermissionResponse> _decide(PermissionRequest request) async {
    if (!target.isAllowedHost(request.origin)) return _deny(request);

    final granted = <PermissionResourceType>[];
    final permanentlyDenied = <Permission>{};

    for (final resource in _expand(request.resources)) {
      final permission = _runtimePermissionFor[resource];
      if (permission == null) continue; // unsupported resource: never granted
      switch (await _requester(permission)) {
        case RuntimePermissionResult.granted:
          granted.add(resource);
        case RuntimePermissionResult.permanentlyDenied:
          permanentlyDenied.add(permission);
        case RuntimePermissionResult.denied:
          break;
      }
    }

    if (permanentlyDenied.isNotEmpty) onPermanentlyDenied?.call(permanentlyDenied);
    if (granted.isEmpty) return _deny(request);
    // iOS answers the combined resource as a whole, so half a permission is none.
    if (request.resources.contains(PermissionResourceType.CAMERA_AND_MICROPHONE) && granted.length < 2) {
      return _deny(request);
    }
    // Android accepts a subset of the requested resources.
    return PermissionResponse(resources: granted, action: PermissionResponseAction.GRANT);
  }

  /// iOS reports a combined CAMERA_AND_MICROPHONE resource; Android sends them
  /// separately. Normalize to individual resources, without duplicates.
  static List<PermissionResourceType> _expand(List<PermissionResourceType> resources) => {
        for (final r in resources)
          if (r == PermissionResourceType.CAMERA_AND_MICROPHONE) ...[
            PermissionResourceType.MICROPHONE,
            PermissionResourceType.CAMERA,
          ] else
            r,
      }.toList();

  static PermissionResponse _deny(PermissionRequest request) =>
      PermissionResponse(resources: request.resources, action: PermissionResponseAction.DENY);

  static Future<RuntimePermissionResult> _requestFromSystem(Permission permission) async {
    final status = await permission.request();
    if (status.isGranted || status.isLimited) return RuntimePermissionResult.granted;
    if (status.isPermanentlyDenied) return RuntimePermissionResult.permanentlyDenied;
    return RuntimePermissionResult.denied;
  }
}
