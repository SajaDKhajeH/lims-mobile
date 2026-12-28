import Foundation
import Security

/// Deletes data that must not reach this app: a session kept by the keychain
/// after an uninstall, and what the old Xamarin app left behind after an update.
///
/// The old app kept the student's user name and password as plain text in
/// `LIMS_Student.db`. Only names the old app is known to write are deleted.
enum StartupCleanup {
  private static let installedKey = "student_shell.installed"

  /// The default `kSecAttrService` of the flutter_secure_storage plugin.
  private static let secureStorageService = "flutter_secure_storage_service"

  private static let legacyDefaults = [
    "Cookie", "FullName", "PortalPath", "UserImage", "StandardCode", "IsMultiAcademy", "CurrentBranch",
  ]

  private static let legacyFiles: Set<String> = [
    "LIMS_Student.db", "LIMS_Student.db-journal", "LIMS_Student.db-wal", "LIMS_Student.db-shm",
    "workbook",
  ]

  /// While the phone is locked the settings can read as empty, which would look
  /// like a new installation and sign the student out.
  static func run(isProtectedDataAvailable: Bool) {
    guard isProtectedDataAvailable else { return }
    let defaults = UserDefaults.standard
    if isNewInstallation(defaults) { clearSecureStorage() }
    legacyDefaults.forEach(defaults.removeObject(forKey:))
    if let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
      removeLegacyFiles(in: documents)
    }
  }

  /// True once. iOS deletes the settings with the app, but not the keychain.
  static func isNewInstallation(_ defaults: UserDefaults) -> Bool {
    if defaults.bool(forKey: installedKey) { return false }
    defaults.set(true, forKey: installedKey)
    return true
  }

  /// Lesson files are named by their id: `123` or `teacher_123`.
  static func isLegacyFile(_ name: String) -> Bool {
    legacyFiles.contains(name) || name.range(of: "^(teacher_)?[0-9]+$", options: .regularExpression) != nil
  }

  static func removeLegacyFiles(in folder: URL) {
    let files = FileManager.default
    for name in (try? files.contentsOfDirectory(atPath: folder.path)) ?? [] where isLegacyFile(name) {
      do {
        try files.removeItem(at: folder.appendingPathComponent(name))
      } catch {
        // No name: it can point to a class or a person. The next start tries again.
        NSLog("StartupCleanup: an old file could not be deleted")
      }
    }
  }

  private static func clearSecureStorage() {
    let query: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: secureStorageService]
    let status = SecItemDelete(query as CFDictionary)
    if status != errSecSuccess && status != errSecItemNotFound {
      NSLog("StartupCleanup: the old session could not be deleted (\(status))")
    }
  }
}
