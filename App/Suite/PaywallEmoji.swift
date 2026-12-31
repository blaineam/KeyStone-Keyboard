//
//  PaywallEmoji.swift
//
//  The emoji in the paywall's pictures. They are text laid over the picture, so every device shows its own set and none is stored
//  in a picture file.
//

import SwiftUI

/// Goes over a picture that fills its frame, and follows it: the same scale and the same trimmed edges as `SuiteFill`.
struct PaywallEmojiLayer: View {
    /// The picture's name in the asset catalog. One without emoji draws nothing.
    let picture: String
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        if let sheet = PaywallEmoji.sheets[picture] {
            let marks = sheet.marks
            // A picture that shows GIFs moves. It keeps still under Reduce Motion.
            let moves: Bool = picture.contains("-gif") && !still
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !moves)) { time in
                let clock: Double = !moves ? 0 : time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.4) / 2.4
                Canvas { context, size in
                    let scale: CGFloat = max(size.width / sheet.size.width, size.height / sheet.size.height)
                    let left: CGFloat = (size.width - sheet.size.width * scale) / 2
                    let top: CGFloat = (size.height - sheet.size.height * scale) / 2
                    for (index, mark) in marks.enumerated() {
                        let font: CGFloat = mark.size * scale
                        let text = context.resolve(Text(verbatim: mark.emoji).font(.system(size: font)))
                        // Emoji sets differ in width, so each is brought to the width the picture was drawn for.
                        let width: CGFloat = text.measure(in: CGSize(width: 2000, height: 2000)).width
                        guard width > 0 else { continue }
                        var layer = context
                        layer.translateBy(x: left + mark.x * scale, y: top + mark.y * scale)
                        // Both waves end where they began, so the loop has no jump.
                        let phase: Double = 2 * Double.pi * clock + Double(index) * Double.pi / 2
                        let hop: CGFloat = CGFloat(moves ? abs(sin(phase)) : 0) * font * 0.13
                        let sway: Double = moves ? 9 * sin(phase) : 0
                        layer.translateBy(x: 0, y: -hop)
                        layer.rotate(by: .degrees(mark.angle + sway))
                        layer.scaleBy(x: font * 1.2 / width, y: font * 1.2 / width)
                        layer.draw(text, at: .zero, anchor: .center)
                    }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

struct PaywallEmojiMark: Sendable {
    let emoji: String, x: CGFloat, y: CGFloat, size: CGFloat, angle: Double
}

struct PaywallEmojiSheet: Sendable {
    /// The picture's size in points.
    let size: CGSize
    /// One mark after another, split by "|": emoji, x, y, size and angle, split by spaces.
    let list: String

    var marks: [PaywallEmojiMark] {
        list.split(separator: "|").compactMap { entry in
            let part = entry.split(separator: " ")
            guard part.count == 5, let x = Double(part[1]), let y = Double(part[2]), let size = Double(part[3]), let angle = Double(part[4]) else { return nil }
            return PaywallEmojiMark(emoji: String(part[0]), x: x, y: y, size: size, angle: angle)
        }
    }
}

enum PaywallEmoji {
    static let sheets: [String: PaywallEmojiSheet] = [
        "Paywall-gifs-as-you-type": PaywallEmojiSheet(size: CGSize(width: 300, height: 168),
            list: "🥳 115.2 47.5 36.9 0|🙌 184.8 47.5 36.9 0|🤩 115.2 120.5 36.9 0|🐶 184.8 120.5 36.9 0"),
        "Paywall-gifs-as-you-type-wide": PaywallEmojiSheet(size: CGSize(width: 700, height: 168),
            list: "🥳 280.5 47.5 39 0|🙌 419.5 47.5 39 0|🤩 280.5 120.5 39 0|🐶 419.5 120.5 39 0"),
    ]
}
