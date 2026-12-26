import UIKit
import XCTest
@testable import Runner

final class RunnerTests: XCTestCase {
  func testSuggestedFileNameMustBeASingleComponent() {
    XCTAssertTrue(SelectedDocument.validName("同人作品 01.png"))
    for name in ["", ".", "..", "../download", "a/b", "a\\b", "a:b", "test\nfile",
                 String(repeating: "中", count: 86)] {
      XCTAssertFalse(SelectedDocument.validName(name))
    }
  }

  func testPickerProducesBoundedAvatarAndBannerJPEG() throws {
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let size = CGSize(width: 1920, height: 1080)
    let input = UIGraphicsImageRenderer(size: size, format: format).pngData { ctx in
      UIColor.blue.setFill()
      ctx.fill(CGRect(origin: .zero, size: size))
    }
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
    try input.write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }
    for (banner, expected) in [(false, CGSize(width: 512, height: 512)),
                               (true, CGSize(width: 1600, height: 500))] {
      let data = try XCTUnwrap(NativePickers.thumbnail(url, banner: banner))
      XCTAssertEqual(Array(data.prefix(2)), [0xff, 0xd8])
      let image = try XCTUnwrap(UIImage(data: data))
      XCTAssertEqual(image.size, expected)
    }
  }
}
