import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct NotebookSettings: View {
    @ObservedObject var store: NotebookStore
    let close: () -> Void

    @State private var importer = false
    @State private var backup: NotebookData?
    @State private var message: String?

    var body: some View {
        PanelFrame(title: "Settings", close: close) {
            ScrollView {
                VStack(spacing: 0) {
                    GroupLabel("Appearance")
                    HStack(spacing: 0) {
                        ForEach(NotebookAppearance.allCases, id: \.self) { appearance in
                            let selected = store.data.settings.appearance == appearance
                            Button {
                                store.change { $0.settings.appearance = appearance }
                            } label: {
                                Text(appearance.rawValue.capitalized)
                                    .font(.custom(selected ? "GillSans-SemiBold" : "GillSans", size: 17, relativeTo: .subheadline))
                                    .lineLimit(1).minimumScaleFactor(0.65)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .background(selected ? Color(uiColor: Ink.accent).opacity(0.11) : Color.clear)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 3))
                    .overlay { RoundedRectangle(cornerRadius: 3).strokeBorder(Color(uiColor: Ink.border)).allowsHitTesting(false) }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 7)
                    size("Text size", value: store.setting(\.textSize), range: 14...26)
                    size("Code text size", value: store.setting(\.codeSize), range: 12...24)
                    GroupLabel("Editor")
                    toggle("Auto-capitalization for prose", store.setting(\.capitalization))
                    toggle("Auto-correction for prose", store.setting(\.correction))
                    toggle("Spell checking for prose", store.setting(\.spelling))
                    toggle("Show keyboard toolbar", store.setting(\.toolbar))
                    toggle("Wrap long code lines", store.setting(\.wrapCode))
                    GroupLabel("Storage")
                    ShareLink(item: ExportBackup(data: store.data), preview: SharePreview("Kanōn backup")) {
                        ActionLabel("Export all notes")
                    }
                    .buttonStyle(.plain)
                    ActionRow("Restore notes from backup") { importer = true }
                    GroupLabel("About")
                    HStack(spacing: 10) {
                        Image("KanonEmblem").resizable().scaledToFit().frame(width: 36, height: 36)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Kanōn").font(.custom("Baskerville-SemiBold", size: 20, relativeTo: .headline))
                            Text("JellyFangThunderBucket").font(.footnote).foregroundStyle(Color(uiColor: Ink.markup))
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 6)
                    .overlay(alignment: .bottom) { Rule().padding(.leading, 16) }
                    InfoRow("Version", Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                }
                .padding(.bottom, 16)
            }
        }
        .fileImporter(isPresented: $importer, allowedContentTypes: [.json]) { result in
            do { backup = try NotebookData.importBackup(from: result.get()) }
            catch {
                if (error as? CocoaError)?.code != .userCancelled { message = error.localizedDescription }
            }
        }
        .alert("Restore notes?", isPresented: Binding(get: { backup != nil }, set: { if !$0 { backup = nil } }),
               presenting: backup) { validated in
            Button("Cancel", role: .cancel) { backup = nil }
            Button("Restore notes") {
                store.change { $0.merge(validated) }
                self.backup = nil
                message = "Backup restored."
            }
        } message: { validated in
            Text("This backup contains \(validated.notes.count) notes. Conflicting notes are imported as copies.")
        }
        .alert("Backup", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) { message = nil }
        } message: { Text(message ?? "") }
    }

    private func toggle(_ title: String, _ value: Binding<Bool>) -> some View {
        Toggle(title, isOn: value).font(.subheadline)
            .tint(Color(uiColor: Ink.accent))
            .frame(minHeight: 46)
            .padding(.horizontal, 16)
            .overlay(alignment: .bottom) { Rule().padding(.leading, 16) }
    }

    private func size(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        HStack(spacing: 4) {
            Text(title).lineLimit(1).minimumScaleFactor(0.55)
            Spacer(minLength: 4)
            Text("\(Int(value.wrappedValue)) pt")
                .font(.custom("Menlo-Regular", size: 13, relativeTo: .footnote))
                .foregroundStyle(Color(uiColor: Ink.markup))
                .fixedSize()
            Button { value.wrappedValue = max(range.lowerBound, value.wrappedValue - 1) } label: { Image(systemName: "minus") }
                .accessibilityLabel("Decrease \(title.lowercased())")
                .disabled(value.wrappedValue <= range.lowerBound)
            Button { value.wrappedValue = min(range.upperBound, value.wrappedValue + 1) } label: { Image(systemName: "plus") }
                .accessibilityLabel("Increase \(title.lowercased())")
                .disabled(value.wrappedValue >= range.upperBound)
        }
        .buttonStyle(RectangularButton())
        .font(.subheadline)
        .frame(minHeight: 46)
        .padding(.horizontal, 16)
        .overlay(alignment: .bottom) { Rule().padding(.leading, 16) }
    }
}
