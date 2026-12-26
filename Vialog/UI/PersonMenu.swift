import SwiftUI

/// Shows whose results these are at the top of every tab, and switches to another person.
struct PersonMenu: ToolbarContent {
    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) { PersonButton() }
    }
}

private struct PersonButton: View {
    @Environment(Store.self) private var store
    @State private var edited: Profile?
    @State private var isAdding = false

    var body: some View {
        Menu {
            Picker("Person", selection: Binding(
                get: { store.profile?.id },
                set: { id in if let profile = store.data.profiles.first(where: { $0.id == id }) { store.select(profile) } }
            )) {
                ForEach(store.data.profiles) { Text($0.name).tag(Optional($0.id)) }
            }
            Divider()
            Button("Edit \(store.profile?.name ?? "")", systemImage: "pencil") { edited = store.profile }
            Button("Add a person", systemImage: "plus") { isAdding = true }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "person.crop.circle.fill")
                Text(store.profile?.name ?? "").fontWeight(.semibold).lineLimit(1)
                Image(systemName: "chevron.down").font(.caption2.bold())
            }
            .padding(.horizontal, 6)
        }
        .accessibilityLabel("Person, \(store.profile?.name ?? "")")
        .sheet(item: $edited) { ProfileEditor(profile: $0) }
        .sheet(isPresented: $isAdding) { ProfileEditor(profile: nil) }
    }
}
