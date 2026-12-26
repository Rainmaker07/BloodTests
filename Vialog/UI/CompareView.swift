import SwiftUI

/// A table with one column per test. The marker names stay in place while the columns scroll.
struct CompareView: View {
    @Environment(Store.self) private var store
    @State private var showsOnlyOutside = false
    @ScaledMetric private var rowHeight: CGFloat = 52
    @ScaledMetric private var headHeight: CGFloat = 64
    @ScaledMetric private var columnWidth: CGFloat = 92

    var body: some View {
        ScrollView {
            if let profile = store.profile {
                let table = Comparison.make(profile: profile, store: store)
                let rows = showsOnlyOutside ? table.rows.filter(\.isEverOutside) : table.rows
                VStack(alignment: .leading, spacing: 14) {
                    Toggle("Only markers that were outside", isOn: $showsOnlyOutside)
                    if rows.isEmpty {
                        Text("No markers to show.").foregroundStyle(.secondary)
                    } else {
                        HStack(alignment: .top, spacing: 0) {
                            names(rows)
                            ScrollView(.horizontal) {
                                HStack(alignment: .top, spacing: 0) {
                                    ForEach(Array(table.tests.enumerated()), id: \.element.id) { index, test in
                                        column(test, index: index, rows: rows)
                                    }
                                }
                            }
                        }
                    }
                    Text("Arrows show values above or below the range that applied to that test. Empty fields were not measured.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .card()
                .padding(.horizontal, 12)
                .padding(.bottom, 24)
            }
        }
        .background(AppBackground())
        .navigationTitle("Compare tests")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func names(_ rows: [Comparison.Row]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: headHeight)
            ForEach(rows) { row in
                NavigationLink { MarkerDetailView(markerID: row.id) } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(row.marker.name).font(.subheadline.weight(.medium)).lineLimit(2).minimumScaleFactor(0.75)
                        Text(row.unit).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, minHeight: rowHeight, maxHeight: rowHeight, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .overlay(alignment: .top) { Divider() }
            }
        }
        .frame(width: 124)
    }

    private func column(_ test: BloodTest, index: Int, rows: [Comparison.Row]) -> some View {
        let date = test.date.formatted(date: .abbreviated, time: .omitted)
        return VStack(spacing: 0) {
            VStack(spacing: 2) {
                Text(date).font(.caption.bold()).multilineTextAlignment(.center)
                Text(test.country.label).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(width: columnWidth, height: headHeight)
            ForEach(rows) { row in
                cell(row.cells[index])
                    .frame(width: columnWidth, height: rowHeight)
                    .overlay(alignment: .top) { Divider() }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(row.marker.name), \(date), \(row.cells[index].map { "\($0.text) \(row.unit), \($0.status.label)" } ?? tr("not measured"))")
            }
        }
    }

    @ViewBuilder
    private func cell(_ cell: Comparison.Cell?) -> some View {
        if let cell {
            HStack(spacing: 3) {
                Text(cell.text).font(.subheadline.weight(cell.status.isOutside ? .bold : .regular)).lineLimit(1).minimumScaleFactor(0.6)
                if cell.status.isOutside { Image(systemName: cell.status == .high ? "arrow.up" : "arrow.down").font(.caption2.bold()) }
            }
            .foregroundStyle(cell.status.isOutside ? Color.outside : Color.primary)
        } else {
            Color.clear
        }
    }
}
