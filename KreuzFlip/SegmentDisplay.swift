import SwiftUI

/// Numbers as a mechanical seven-segment display: every segment is a small plate
/// that flips around its long axis out of or into the surface.
struct SegmentDisplay: View {
    let text: String            // digits and colon
    var height: CGFloat = 20

    var body: some View {
        let characters = Array(text)
        HStack(spacing: height * 0.17) {
            // Counted from the right, so the ones place stays the same as the number grows.
            ForEach((0..<characters.count).reversed(), id: \.self) { place in
                let character = characters[characters.count - 1 - place]
                if character == ":" {
                    colon
                } else {
                    SegmentDigit(value: character.wholeNumberValue ?? 0, height: height)
                }
            }
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityLabel(text)
    }

    private var colon: some View {
        VStack(spacing: height * 0.24) {
            ForEach(0..<2, id: \.self) { _ in
                Circle().frame(width: height * 0.12, height: height * 0.12)
            }
        }
        .frame(height: height)
    }
}

private struct SegmentDigit: View {
    let value: Int
    let height: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // Segments: top, upper right, lower right, bottom, lower left, upper left, middle.
    private static let digits: [[Int]] = [
        [0, 1, 2, 3, 4, 5], [1, 2], [0, 1, 6, 4, 3], [0, 1, 6, 2, 3], [5, 6, 1, 2],
        [0, 5, 6, 2, 3], [0, 5, 6, 4, 2, 3], [0, 1, 2], [0, 1, 2, 3, 4, 5, 6], [0, 1, 2, 3, 5, 6]
    ]

    var body: some View {
        let width = height * 0.55
        let thick = height * 0.12
        let across = width - thick * 0.7                 // length of the horizontal segments
        let upright = height / 2 - thick * 0.45          // length of the vertical ones
        let middles: [CGPoint] = [
            CGPoint(x: width / 2, y: thick / 2),
            CGPoint(x: width - thick / 2, y: height * 0.27),
            CGPoint(x: width - thick / 2, y: height * 0.73),
            CGPoint(x: width / 2, y: height - thick / 2),
            CGPoint(x: thick / 2, y: height * 0.73),
            CGPoint(x: thick / 2, y: height * 0.27),
            CGPoint(x: width / 2, y: height / 2)
        ]
        ZStack {
            ForEach(0..<7, id: \.self) { i in
                let flat = i == 0 || i == 3 || i == 6
                let on = Self.digits[value].contains(i)
                let shape = SegmentShape(horizontal: flat)
                ZStack {
                    shape.opacity(0.07)                  // the recess, only hinted
                    shape
                        .rotation3DEffect(.degrees(on ? 0 : 88),
                                          axis: (x: flat ? 1 : 0, y: flat ? 0 : 1, z: 0),
                                          perspective: 0.6)
                        .opacity(on ? 1 : 0)
                        .animation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.35)
                            .delay(Double(i) * 0.022), value: on)
                }
                .frame(width: flat ? across : thick, height: flat ? thick : upright)
                .position(middles[i])
            }
        }
        .frame(width: width, height: height)
    }
}

/// Elongated hexagon with pointed ends.
private struct SegmentShape: Shape {
    let horizontal: Bool

    func path(in r: CGRect) -> Path {
        var path = Path()
        let tip = min(r.width, r.height) / 2
        if horizontal {
            path.addLines([CGPoint(x: r.minX, y: r.midY), CGPoint(x: r.minX + tip, y: r.minY),
                           CGPoint(x: r.maxX - tip, y: r.minY), CGPoint(x: r.maxX, y: r.midY),
                           CGPoint(x: r.maxX - tip, y: r.maxY), CGPoint(x: r.minX + tip, y: r.maxY)])
        } else {
            path.addLines([CGPoint(x: r.midX, y: r.minY), CGPoint(x: r.maxX, y: r.minY + tip),
                           CGPoint(x: r.maxX, y: r.maxY - tip), CGPoint(x: r.midX, y: r.maxY),
                           CGPoint(x: r.minX, y: r.maxY - tip), CGPoint(x: r.minX, y: r.minY + tip)])
        }
        path.closeSubpath()
        return path
    }
}
