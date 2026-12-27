import 'dart:async';

import 'package:flutter/foundation.dart';

/// Closes the top open dialog, sheet or menu of the portal, the way the student
/// would, and reports whether it closed.
///
/// The portal does not put its dialogs in the browser history, so without this
/// the back button leaves the page behind the dialog. It uses these components:
///
/// * `@uikit/core` and `ui-kit` (Radix, vaul): `data-state="open"`, closed by Escape.
/// * `@ui-kit/components`: `.modal__wrapper--open`, `.bottom-sheet.is-open` and
///   `.popover--visible`. Only some of them listen to Escape, so they are closed
///   by their close button or backdrop.
///
/// Escape is a last resort for the second group: in the chat it also closes the
/// open conversation. For Radix it is stopped before it reaches the chat.
const String closeTopDialogScript = r'''
const OPEN = [
  '[data-state="open"][role="dialog"]',
  '[data-state="open"][role="alertdialog"]',
  '[data-state="open"][role="menu"]',
  '[data-state="open"][role="listbox"]',
  '.modal__wrapper--open',
  '.bottom-sheet.is-open',
  '.popover--visible',
].join(',');

const top = [...document.querySelectorAll(OPEN)].pop();
if (!top) return false;

const pressEscape = (target) => target.dispatchEvent(new KeyboardEvent('keydown', {
  key: 'Escape', code: 'Escape', keyCode: 27, which: 27, bubbles: true, cancelable: true,
}));

if (top.matches('.bottom-sheet')) {
  top.previousElementSibling?.click();
} else if (top.matches('.popover--visible')) {
  top.querySelector('.popover__wrapper')?.click();
} else if (top.matches('.modal__wrapper--open')) {
  // The chat's image and video viewers have their own button instead of the icon.
  const button = top.querySelector('.modal__close-icon')?.parentElement ??
    top.querySelector('button[class*="modal-back-button"], button[aria-label="بستن"]');
  if (button) button.click(); else pressEscape(document.body);
} else {
  // Radix listens on the document in the capture phase, so it has already seen the key here.
  const root = document.documentElement;
  const stop = (event) => event.stopPropagation();
  root.addEventListener('keydown', stop, true);
  pressEscape(top);
  root.removeEventListener('keydown', stop, true);
}

for (let i = 0; i < 10; i++) {
  await new Promise((resolve) => setTimeout(resolve, 50));
  if (!top.isConnected || !top.matches(OPEN)) return true;
}
return false;
''';

/// Runs [closeTopDialogScript] with [runScript]. False when nothing was open, the
/// dialog must stay open, or the page does not answer: then back works as usual.
Future<bool> closeTopDialog(
  Future<Object?> Function(String script) runScript, {
  Duration timeout = const Duration(milliseconds: 1500),
}) async {
  try {
    return await runScript(closeTopDialogScript).timeout(timeout) == true;
  } catch (e) {
    debugPrint('WebShell: closing a portal dialog failed: ${e.runtimeType}');
    return false;
  }
}
