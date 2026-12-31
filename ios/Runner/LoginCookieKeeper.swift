import UIKit
import WebKit

/// Keeps the student signed in after the app is closed.
///
/// The portal renews an expired token in two ways, and one of them writes the
/// login cookies without an expiry date. Android's WebView keeps such a cookie,
/// iOS drops it when the app is closed. So the app gives them the lifetime the
/// portal's login page uses. Request 05 asks the portal to do it itself; once it
/// does, nothing here has work to do.
final class LoginCookieKeeper: NSObject, WKHTTPCookieStoreObserver {
  private let store: WKHTTPCookieStore

  /// The store does not retain its observer: the owner must keep this object.
  init(store: WKHTTPCookieStore) {
    self.store = store
    super.init()
    store.add(self)
    // In case a change was not reported, for example after WebKit restarted its network process.
    NotificationCenter.default.addObserver(
      self, selector: #selector(keep), name: UIApplication.willResignActiveNotification, object: nil)
  }

  func cookiesDidChange(in cookieStore: WKHTTPCookieStore) {
    keep()
  }

  @objc private func keep() {
    store.getAllCookies { [store] cookies in
      // Writing one reports a change again. That one has a date, so it ends there.
      for cookie in cookies.compactMap({ LoginCookie.withExpiryDate($0) }) {
        store.setCookie(cookie)
      }
    }
  }
}

enum LoginCookie {
  /// In days, the same as in the portal's `Login.tsx`.
  private static let lifetimes = ["access_token": 7.0, "refresh_token": 30.0, "branch_id": 7.0]

  /// Nil when the cookie is not a login cookie or already has a date.
  static func withExpiryDate(_ cookie: HTTPCookie, now: Date = Date()) -> HTTPCookie? {
    guard cookie.expiresDate == nil, !cookie.value.isEmpty, let days = lifetimes[cookie.name],
      var properties = cookie.properties
    else { return nil }
    properties[.discard] = nil
    properties[.maximumAge] = nil
    properties[.expires] = now.addingTimeInterval(days * 24 * 60 * 60)
    return HTTPCookie(properties: properties)
  }
}
