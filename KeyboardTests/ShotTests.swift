import XCTest
import UIKit
import KeyStoneCore
final class ShotTests: KeyboardTestCase {
    func testShot() throws {
        for (n, style) in [(1, UIUserInterfaceStyle.light), (2, .dark)] {
            let p = SettingsPanel(); p.overrideUserInterfaceStyle = style; p.backgroundColor = .systemBackground
            p.frame = CGRect(x: 0, y: 0, width: 402, height: 1500); window.addSubview(p); p.build(); p.layoutIfNeeded()
            let png = UIGraphicsImageRenderer(size: p.bounds.size).pngData { _ in p.drawHierarchy(in: p.bounds, afterScreenUpdates: true) }
            try png.write(to: URL(fileURLWithPath: "/tmp/ks-\(n).png")); p.removeFromSuperview()
        }
    }
}
