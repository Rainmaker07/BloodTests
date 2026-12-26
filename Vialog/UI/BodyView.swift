import Charts
import SwiftUI

/// Blood pressure, weight and waist of the selected person.
struct BodyView: View {
    @Environment(Store.self) private var store
    @State private var added: BodyValue.Kind?

    var body: some View {
        ScrollView {
            if let profile = store.profile {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(BodyValue.Kind.allCases) { kind in card(kind, items: store.bodyValues(for: profile, kind), profile: profile) }
                    if profile.heightCm == nil {
                        Text("Enter your height under Edit \(profile.name) to see what weight and waist mean.").font(.footnote).foregroundStyle(.secondary)
                    }
                    DisclaimerNote(profile: profile)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
        }
        .background(AppBackground())
        .navigationTitle("Body values")
        .sheet(item: $added) { BodyValueEditor(kind: $0) }
    }

    private func card(_ kind: BodyValue.Kind, items: [BodyValue], profile: Profile) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(kind.label, systemImage: kind.symbol).font(.headline)
                Spacer()
                Button("Add \(kind.label.asNoun)", systemImage: "plus") { added = kind }.labelStyle(.iconOnly).buttonStyle(.glass)
            }
            if let last = items.last {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(last.text).font(.system(size: 34, weight: .bold))
                    Text(kind.unit).foregroundStyle(.secondary)
                    Spacer()
                    Text(last.date.formatted(date: .abbreviated, time: .omitted)).font(.subheadline).foregroundStyle(.secondary)
                }
                if let note = BodyNote.of(last, profile: profile) { NoteText(note: note) }
                if items.count > 1 { chart(items) }
                NavigationLink("All entries (\(items.count))") { BodyList(kind: kind) }.font(.subheadline.weight(.semibold))
            } else {
                Text("Nothing entered yet.").foregroundStyle(.secondary)
            }
        }
        .card()
    }

    private func chart(_ items: [BodyValue]) -> some View {
        let values = items.map(\.value) + items.compactMap(\.second)
        let low = values.min() ?? 0, high = values.max() ?? 1, space = max((high - low) * 0.15, 2)
        return Chart {
            ForEach(items) { item in
                LineMark(x: .value("Date", item.date), y: .value("Value", item.value), series: .value("Line", "first")).foregroundStyle(Color.brand)
                PointMark(x: .value("Date", item.date), y: .value("Value", item.value)).foregroundStyle(Color.brand)
                if let second = item.second {
                    LineMark(x: .value("Date", item.date), y: .value("Value", second), series: .value("Line", "second")).foregroundStyle(Color.secondary)
                    PointMark(x: .value("Date", item.date), y: .value("Value", second)).foregroundStyle(Color.secondary)
                }
            }
        }
        .chartYScale(domain: (low - space)...(high + space))
        .frame(height: 150)
    }
}

private struct NoteText: View {
    let note: BodyNote
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(note.title, systemImage: note.level == .fine ? "checkmark.circle.fill" : note.level == .look ? "info.circle" : "exclamationmark.triangle.fill")
                .fontWeight(.semibold).foregroundStyle(note.level == .fine ? Color.inRange : note.level == .look ? Color.primary : Color.outside)
            Text(note.text).font(.subheadline)
            if let link = note.link { Link(destination: link.url) { Label(link.title, systemImage: "safari") }.font(.subheadline) }
        }
    }
}

private struct BodyList: View {
    @Environment(Store.self) private var store
    let kind: BodyValue.Kind

    var body: some View {
        let items = store.profile.map { Array(store.bodyValues(for: $0, kind).reversed()) } ?? []
        List {
            ForEach(items) { item in
                LabeledContent(item.date.formatted(date: .abbreviated, time: .shortened), value: "\(item.text) \(kind.unit)")
            }
            .onDelete { offsets in
                let ids = Set(offsets.map { items[$0].id })
                store.update { $0.bodyValues?.removeAll { ids.contains($0.id) } }
            }
        }
        .formBackground()
        .navigationTitle(kind.label)
        .toolbar { EditButton() }
    }
}

struct BodyValueEditor: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let kind: BodyValue.Kind
    @State private var first = ""
    @State private var second = ""
    @State private var date = Date.now

    private var entry: BodyValue? {
        guard let profile = store.profile, let value = Num.parse(first, commaDecimal: true) else { return nil }
        let item = BodyValue(profileID: profile.id, kind: kind, date: date, value: value,
                             second: kind == .bloodPressure ? Num.parse(second, commaDecimal: true) : nil)
        return item.isValid ? item : nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent(kind == .bloodPressure ? tr("Upper number") : kind.label) { field($first) }
                    if kind == .bloodPressure { LabeledContent("Lower number") { field($second) } }
                    DatePicker("When", selection: $date, in: ...Date.now)
                } footer: {
                    Text(kind == .waist ? tr("Measure halfway between the lowest rib and the top of the hip, after breathing out.")
                         : kind == .bloodPressure ? tr("Sit quietly for five minutes first, with your arm supported at the height of your heart.") : tr("Best measured at the same time of day."))
                }
            }
            .formBackground()
            .navigationTitle(kind.label)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let entry else { return }
                        if store.update({ $0.bodyValues = ($0.bodyValues ?? []) + [entry] }) { dismiss() }
                    }
                    .disabled(entry == nil)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func field(_ text: Binding<String>) -> some View {
        HStack {
            TextField(kind.unit, text: text).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
            Text(kind.unit).foregroundStyle(.secondary)
        }
    }
}
