import XCTest

/// Fingers and keyboard on the form page of probe.dart. It only reports what it sees, to the same file as
/// the page; check_probe.py decides. The app must have run before: then its start page does nothing by itself.
@MainActor
final class UiTest: XCTestCase {
  private let environment = ProcessInfo.processInfo.environment

  private func report(_ name: String, _ value: Any) {
    guard let file = FileHandle(forWritingAtPath: environment["RESULTS"] ?? "") else { return XCTFail("no results file") }
    file.seekToEndOfFile()
    file.write(Data("\(name)=\(value)\n".utf8))
    file.closeFile()
  }

  private func picture(_ name: String) {
    let file = URL(fileURLWithPath: environment["OUT"] ?? "/tmp").appendingPathComponent("ui-\(name).png")
    try? XCUIScreen.main.screenshot().pngRepresentation.write(to: file)
  }

  /// In one snapshot: elements read one by one can disappear in between.
  private func buttonLabels(_ app: XCUIApplication) -> [String] {
    func labels(_ element: XCUIElementSnapshot) -> [String] {
      (element.elementType == .button ? [element.label] : []) + element.children.flatMap(labels)
    }
    return ((try? app.snapshot()).map(labels) ?? []).filter { !$0.isEmpty }
  }

  func testForm() throws {
    let app = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["BUNDLE_ID"]))
    app.launch()
    let formLink = app.links["form"]
    guard formLink.waitForExistence(timeout: 60) else {
      picture("no-start-page")
      return XCTFail("no start page:\n\(app.debugDescription)")
    }
    formLink.tap()
    let field = app.textFields["message"]
    let header = app.staticTexts["header"]
    guard field.waitForExistence(timeout: 20) else {
      picture("no-form")
      return XCTFail("no form:\n\(app.debugDescription)")
    }
    report("ui.header.before", Int(header.frame.minY))

    let keyboard = app.keyboards.firstMatch
    field.tap()
    let keyboardShown = keyboard.waitForExistence(timeout: 15)
    sleep(2)  // Its animation, and the new size of the page.
    report("ui.keyboard", keyboardShown)
    picture("keyboard")
    if keyboardShown {
      report("ui.header.typing", Int(header.frame.minY))
      report("ui.gap", Int(keyboard.frame.minY - field.frame.maxY))
      field.typeText("probe")
    }
    header.tap()
    sleep(2)
    report("ui.keyboard.closed", !keyboard.exists)
    report("ui.header.after", Int(header.frame.minY))
    picture("after-keyboard")

    let before = Set(buttonLabels(app))
    app.buttons["picture"].tap()
    sleep(3)
    // The menu speaks the language of the app, so any new button counts.
    let menu = buttonLabels(app).filter { !before.contains($0) }
    report("ui.file.menu", menu.joined(separator: ", "))
    picture("file-menu")
    // The first tap outside only closes the menu.
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).tap()
    sleep(2)

    // The app is right to left; the edge that goes back is not known in advance.
    var edge = "none"
    for (name, from, to) in [("left", 0.0, 0.9), ("right", 0.999, 0.1)] where edge == "none" {
      let start = app.coordinate(withNormalizedOffset: CGVector(dx: from, dy: 0.5))
      start.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: to, dy: 0.5)))
      if formLink.waitForExistence(timeout: 5) { edge = name }
    }
    report("ui.swipe.back", edge)
    picture("after-swipe")
  }
}
