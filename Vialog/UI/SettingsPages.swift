import SwiftUI
import UniformTypeIdentifiers

// The pages behind the rows in Settings.

struct RangeBarSettings: View {
    @AppStorage(BarStyle.settingKey) private var barStyle = BarStyle.sections
    private let exampleUnit = UnitOption(symbol: "", factor: 1, offset: 0)
    private let example = RangeScale(Evaluation(value: 91, range: ValueRange(low: 80, high: 100), origin: .automatic))

    var body: some View {
        Form {
            Section {
                ForEach(BarStyle.allCases) { style in
                    Button { barStyle = style } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(style.label)
                                Spacer()
                                if barStyle == style { Image(systemName: "checkmark").foregroundStyle(Color.brand) }
                            }
                            if let example { RangeBar(scale: example, unit: exampleUnit, style: style).accessibilityHidden(true) }
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(barStyle == style ? .isSelected : [])
                }
            } footer: {
                Text("Green is the middle of the normal range. Yellow is still normal, but near a limit. Orange is outside.")
            }
        }
        .formBackground()
        .navigationTitle("Range bar")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct AppIconSettings: View {
    @Binding var chosen: String?

    private static let icons: [(name: String?, label: String)] = [(nil, tr("Two drops")), ("IconDrop", tr("Glass drop")), ("IconVial", tr("Vial"))]

    static func label(of name: String?) -> String { icons.first { $0.name == name }?.label ?? "" }

    var body: some View {
        Form {
            ForEach(Self.icons, id: \.label) { option in
                Button {
                    Task {
                        try? await UIApplication.shared.setAlternateIconName(option.name)
                        chosen = UIApplication.shared.alternateIconName
                    }
                } label: {
                    HStack {
                        Text(option.label).foregroundStyle(Color.primary)
                        Spacer()
                        if chosen == option.name { Image(systemName: "checkmark").accessibilityLabel("Selected") }
                    }
                }
            }
        }
        .formBackground()
        .navigationTitle("App icon")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct SharingSettings: View {
    @Environment(Store.self) private var store
    @State private var sharedProfile: Profile?
    @State private var receives = false
    @State private var incoming: IncomingFile?
    @State private var receiveError: String?

    var body: some View {
        Form {
            Section {
                ForEach(store.data.profiles) { profile in
                    Button("Send \(profile.name)", systemImage: "square.and.arrow.up") { sharedProfile = profile }
                }
                Button("Open a received file", systemImage: "square.and.arrow.down") { receives = true }
            } footer: {
                Text(receiveError ?? tr("Sends one person as an encrypted file, for example by AirDrop. The other phone merges it with what it already has."))
                    .foregroundStyle(receiveError == nil ? Color.secondary : Color.outside)
            }
        }
        .formBackground()
        .navigationTitle("Share with another phone")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $sharedProfile) { SharePersonView(profile: $0) }
        .sheet(item: $incoming) { ReceivePersonView(file: $0) }
        .fileImporter(isPresented: $receives, allowedContentTypes: [.data]) { result in
            do {
                incoming = try IncomingFile(url: result.get())
                receiveError = nil
            } catch {
                receiveError = error.localizedDescription
            }
        }
    }
}

struct ExportSettings: View {
    @Environment(Store.self) private var store
    @State private var table: SharedFile?

    var body: some View {
        Form {
            Section {
                ForEach(store.data.profiles) { profile in
                    Button("Table of \(profile.name)'s results", systemImage: "tablecells") {
                        do { table = SharedFile(url: try CSVExport.file(profile: profile, store: store)) } catch { store.saveError = error.localizedDescription }
                    }
                }
            } header: {
                Text("Export for Numbers or Excel")
            } footer: {
                Text("This CSV file is not encrypted. Anyone who gets it can read it.")
            }
        }
        .formBackground()
        .navigationTitle("Export as a table")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $table) { file in
            ShareSheet(url: file.url).onDisappear { try? FileManager.default.removeItem(at: file.url) }
        }
    }
}

struct OwnMarkerSettings: View {
    @Environment(Store.self) private var store
    @State private var editedMarker: CustomMarker?

    var body: some View {
        Form {
            ForEach(store.data.customMarkers) { marker in
                Button { editedMarker = marker } label: { LabeledContent(marker.name, value: marker.unit).foregroundStyle(Color.primary) }
            }
        }
        .formBackground()
        .navigationTitle("Your own markers")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editedMarker) { CustomMarkerEditor(marker: $0) }
    }
}

struct AboutRanges: View {
    var body: some View {
        Form {
            Text("Automatic ranges are typical adult values and common decision limits by sex and age. They are not checked against your lab, and do not cover children or pregnancy. The range on your lab report always takes priority.")
            Text("Vialog does not diagnose or recommend treatment.")
        }
        .formBackground()
        .navigationTitle("About ranges")
        .navigationBarTitleDisplayMode(.inline)
    }
}
