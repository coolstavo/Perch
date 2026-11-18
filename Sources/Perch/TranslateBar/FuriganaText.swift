import SwiftUI

/// Draws Japanese with furigana above the kanji, wrapping like normal text.
struct FuriganaText: View {
    let reading: JapaneseReading
    let size: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(reading.lines.enumerated()), id: \.offset) { _, line in
                FlowLayout {
                    ForEach(line) { unit in
                        HStack(alignment: .bottom, spacing: 0) {
                            ForEach(unit.cells) { cell(for: $0) }
                        }
                    }
                }
            }
        }
    }

    private func cell(for cell: RubyCell) -> some View {
        VStack(spacing: 0) {
            Text(cell.ruby ?? " ")
                .font(.system(size: max(size * 0.6, 9)))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize()
            Text(cell.base)
                .font(.system(size: size, weight: .medium))
                .lineLimit(1)
                .fixedSize()
        }
    }
}

/// Places children left to right and wraps to the next line when the width runs out.
struct FlowLayout: Layout {
    var lineSpacing: CGFloat = 3

    private func rows(_ subviews: Subviews, width: CGFloat) -> [(indices: [Int], height: CGFloat)] {
        var rows: [(indices: [Int], height: CGFloat)] = []
        var current: [Int] = []
        var x: CGFloat = 0
        var height: CGFloat = 0
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            if x + size.width > width, !current.isEmpty {
                rows.append((current, height))
                current = []
                x = 0
                height = 0
            }
            current.append(index)
            x += size.width
            height = max(height, size.height)
        }
        if !current.isEmpty { rows.append((current, height)) }
        return rows
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 380
        let rows = rows(subviews, width: width)
        let height = rows.reduce(0) { $0 + $1.height } + lineSpacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: width, height: max(height, 1))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y + row.height - size.height), proposal: .unspecified)
                x += size.width
            }
            y += row.height + lineSpacing
        }
    }
}
