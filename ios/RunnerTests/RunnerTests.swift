import XCTest

@testable import Runner

class RunnerTests: XCTestCase {
  private var folder: URL!

  override func setUpWithError() throws {
    folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  }

  override func tearDownWithError() throws {
    try FileManager.default.removeItem(at: folder)
  }

  private func write(_ name: String) throws -> URL {
    let file = folder.appendingPathComponent(name)
    try Data("unit".utf8).write(to: file)
    return file
  }

  private var names: [String] {
    ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
  }

  func testOnlyFilesOfTheOldAppAreDeleted() throws {
    for name in ["LIMS_Student.db", "LIMS_Student.db-wal", "123", "teacher_45", "جزوه.pdf", "123.pdf", "teacher_x"] {
      _ = try write(name)
    }
    StartupCleanup.removeLegacyFiles(in: folder)
    XCTAssertEqual(Set(names), ["جزوه.pdf", "123.pdf", "teacher_x"])
  }

  func testInstallationIsNewOnlyOnce() throws {
    let suite = "unit.\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    XCTAssertTrue(StartupCleanup.isNewInstallation(defaults))
    XCTAssertFalse(StartupCleanup.isNewInstallation(defaults))
  }

  func testSavedFileNeverReplacesAnother() throws {
    let source = try write("source")
    let first = try DownloadsChannel.save(source, name: "جزوه.pdf", mimeType: "application/pdf", to: folder)
    let second = try DownloadsChannel.save(source, name: "جزوه.pdf", mimeType: "application/pdf", to: folder)
    XCTAssertEqual(first.lastPathComponent, "جزوه.pdf")
    XCTAssertEqual(second.lastPathComponent, "جزوه (1).pdf")
  }

  func testNameWithoutExtensionGetsItFromTheType() throws {
    let source = try write("source")
    let saved = try DownloadsChannel.save(source, name: "report", mimeType: "application/pdf", to: folder)
    XCTAssertEqual(saved.lastPathComponent, "report.pdf")
  }

  private func cookie(_ name: String, _ more: [HTTPCookiePropertyKey: Any] = [:]) throws -> HTTPCookie {
    var base: [HTTPCookiePropertyKey: Any] = [
      .name: name, .value: "unit", .domain: "my.example.com", .path: "/", .secure: "TRUE",
    ]
    // Next to .discard, even "FALSE", iOS dropped the date of .expires.
    if more[.expires] == nil { base[.discard] = "TRUE" }
    return try XCTUnwrap(HTTPCookie(properties: base.merging(more) { $1 }))
  }

  func testLoginCookieWithoutDateGetsOne() throws {
    let now = Date()
    for (name, days) in ["access_token": 7.0, "refresh_token": 30.0, "branch_id": 7.0] {
      let kept = try XCTUnwrap(LoginCookie.withExpiryDate(cookie(name), now: now))
      let expires = try XCTUnwrap(kept.expiresDate)
      XCTAssertEqual(expires.timeIntervalSince(now), days * 86400, accuracy: 2)
      XCTAssertFalse(kept.isSessionOnly)
      // Anything else would be a second cookie next to the one of the portal.
      XCTAssertEqual([kept.name, kept.value, kept.domain, kept.path], [name, "unit", "my.example.com", "/"])
      XCTAssertTrue(kept.isSecure)
    }
  }

  func testOtherCookiesStayAsTheyAre() throws {
    let dated = try cookie("access_token", [.expires: Date(timeIntervalSinceNow: 60)])
    XCTAssertNotNil(dated.expiresDate)
    XCTAssertNil(LoginCookie.withExpiryDate(dated))
    XCTAssertNil(LoginCookie.withExpiryDate(try cookie("access_token", [.value: ""])))
    XCTAssertNil(LoginCookie.withExpiryDate(try cookie("session")))
  }
}
