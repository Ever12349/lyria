import LyriaCore
import SwiftUI

/// Prepared genres only. Checking appends a genre to the chip order; dragging reorders the ones on display.
struct CatalogGenreEditor: View {
    @State private var rows: [CatalogGenreDraft]
    @State private var dropTarget: String?
    let onCancel: () -> Void
    let onCommit: ([String]) -> Void

    init(visibleNames: [String], onCancel: @escaping () -> Void, onCommit: @escaping ([String]) -> Void) {
        _rows = State(initialValue: CatalogGenreSelection.editorRows(visibleNames: visibleNames))
        self.onCancel = onCancel
        self.onCommit = onCommit
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    shownSection
                    hiddenSection
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
            }
            footer
        }
        .frame(width: 460, height: 600)
        .background(LyriaTheme.panel)
        .preferredColorScheme(.dark)
        .presentationBackground(LyriaTheme.panel)
    }

    private var shownRows: [CatalogGenreDraft] {
        rows.filter(\.shown)
    }

    private var hiddenRows: [CatalogGenreDraft] {
        rows.filter { !$0.shown }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("编辑分类")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(LyriaTheme.foreground)
            Text("拖动已显示的分类来排序。点一下可以显示或隐藏。")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(LyriaTheme.text2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .padding(.bottom, 14)
    }

    private var shownSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionLabel("正在显示", count: shownRows.count)
            if shownRows.isEmpty {
                Text("分类行里只剩下「全部」")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(LyriaTheme.text3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
            } else {
                VStack(spacing: 6) {
                    ForEach(shownRows) { row in
                        shownRow(row)
                    }
                }
            }
        }
    }

    private var hiddenSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionLabel("未显示", count: hiddenRows.count)
            if hiddenRows.isEmpty {
                Text("没有隐藏的分类")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(LyriaTheme.text3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
            } else {
                CatalogGenreFlow(spacing: 8) {
                    ForEach(hiddenRows) { row in
                        Button {
                            rows = CatalogGenreSelection.settingShown(true, name: row.name, in: rows)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "plus")
                                    .font(.system(size: 9, weight: .bold))
                                Text(row.name)
                                    .font(.system(size: 12, weight: .semibold))
                            }
                            .foregroundStyle(LyriaTheme.text2)
                            .padding(.horizontal, 12)
                            .frame(height: 30)
                            .background {
                                Capsule(style: .continuous)
                                    .fill(Color.white.opacity(0.04))
                            }
                            .overlay {
                                Capsule(style: .continuous)
                                    .strokeBorder(LyriaTheme.border, lineWidth: 1)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func shownRow(_ row: CatalogGenreDraft) -> some View {
        HStack(spacing: 10) {
            Button {
                rows = CatalogGenreSelection.settingShown(false, name: row.name, in: rows)
            } label: {
                ZStack {
                    Circle()
                        .fill(LyriaTheme.selectedPillGradient)
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                }
                .frame(width: 18, height: 18)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("隐藏\(row.name)")
            Text(row.name)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(LyriaTheme.foreground)
            Spacer(minLength: 8)
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(LyriaTheme.text3)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
                .draggable(row.name) {
                    Text(row.name)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(height: 32)
                        .background(Capsule().fill(LyriaTheme.selectedPillGradient))
                }
                .accessibilityLabel("拖动\(row.name)")
        }
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .frame(height: 40)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(dropTarget == row.name ? LyriaTheme.primary.opacity(0.16) : LyriaTheme.panel2)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(dropTarget == row.name ? LyriaTheme.primary.opacity(0.7) : LyriaTheme.border, lineWidth: 1)
        }
        .dropDestination(for: String.self) { items, _ in
            guard let source = items.first else { return false }
            move(source, before: row.name)
            dropTarget = nil
            return true
        } isTargeted: { targeted in
            dropTarget = targeted ? row.name : (dropTarget == row.name ? nil : dropTarget)
        }
    }

    private func sectionLabel(_ title: String, count: Int) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(LyriaTheme.text3)
            Text("\(count)")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(LyriaTheme.primary)
                .padding(.horizontal, 6)
                .frame(height: 18)
                .background(Capsule().fill(LyriaTheme.primary.opacity(0.16)))
            Spacer(minLength: 0)
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Button("恢复默认", action: restoreDefaults)
                .buttonStyle(.plain)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(LyriaTheme.primary)
            Spacer(minLength: 8)
            editorButton("取消", filled: false, action: onCancel)
                .keyboardShortcut(.cancelAction)
            editorButton("完成", filled: true) {
                onCommit(rows.filter(\.shown).map(\.name))
            }
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(LyriaTheme.panel)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(LyriaTheme.border)
                .frame(height: 1)
        }
    }

    private func editorButton(_ title: String, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(filled ? Color.white : LyriaTheme.text2)
                .padding(.horizontal, 16)
                .frame(height: 32)
                .background {
                    Capsule(style: .continuous)
                        .fill(filled ? AnyShapeStyle(LyriaTheme.selectedPillGradient) : AnyShapeStyle(Color.white.opacity(0.06)))
                }
                .overlay {
                    if !filled {
                        Capsule(style: .continuous)
                            .strokeBorder(LyriaTheme.border, lineWidth: 1)
                    }
                }
        }
        .buttonStyle(.plain)
    }

    private func move(_ name: String, before target: String) {
        guard name != target,
              let from = rows.firstIndex(where: { $0.name == name }),
              let to = rows.firstIndex(where: { $0.name == target })
        else { return }
        rows.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
        rows = CatalogGenreSelection.normalized(rows)
    }

    private func restoreDefaults() {
        rows = CatalogGenreSelection.editorRows(
            visibleNames: CatalogGenreSelection.visibleNames(stored: nil)
        )
    }
}

/// Wraps genre capsules onto as many lines as the editor width needs.
private struct CatalogGenreFlow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 420
        let rows = lines(in: width, subviews: subviews)
        let height = rows.reduce(CGFloat(0)) { $0 + $1.height } + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = lines(in: bounds.width, subviews: subviews)
        var y = bounds.minY
        var index = 0
        for row in rows {
            var x = bounds.minX
            for size in row.sizes {
                subviews[index].place(
                    at: CGPoint(x: x, y: y),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(size)
                )
                x += size.width + spacing
                index += 1
            }
            y += row.height + spacing
        }
    }

    private func lines(in width: CGFloat, subviews: Subviews) -> [(height: CGFloat, sizes: [CGSize])] {
        var rows: [(height: CGFloat, sizes: [CGSize])] = []
        var current: [CGSize] = []
        var rowWidth: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            let nextWidth = current.isEmpty ? size.width : rowWidth + spacing + size.width
            if !current.isEmpty, nextWidth > width {
                rows.append((rowHeight, current))
                current = [size]
                rowWidth = size.width
                rowHeight = size.height
            } else {
                current.append(size)
                rowWidth = nextWidth
                rowHeight = max(rowHeight, size.height)
            }
        }
        if !current.isEmpty {
            rows.append((rowHeight, current))
        }
        return rows
    }
}
