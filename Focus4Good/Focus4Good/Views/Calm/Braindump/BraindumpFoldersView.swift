import SwiftUI

struct BraindumpFoldersView: View {

    @Environment(UserStore.self) private var userStore
    @Environment(CalmCentreStore.self) private var store

    @State private var isEditing = false
    @State private var showNewFolderAlert = false
    @State private var newFolderName = ""

    private var userId: UUID? {
        userStore.currentUser?.id
    }

    private var folders: [BrainDumpFolder] {
        guard let userId else { return [] }
        return store.brainDumpFolders.filter { $0.userId == userId }
    }

    var body: some View {
        List {
            Section {
                ForEach(folders) { folder in
                    NavigationLink {
                        BraindumpEntriesView(folder: folder)
                    } label: {
                        Label {
                            HStack {
                                Text(folder.name)
                                Spacer()
                                Text("\(store.brainDumpEntries(in: folder).count)")
                                    .foregroundStyle(.secondary)
                                    .font(.subheadline)
                            }
                        } icon: {
                            Image(systemName: "folder.fill")
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                    .listRowBackground(Color(hex: "FFF7ED"))
                }
                .onDelete(perform: deleteFolder)
            } header: {
                if !store.brainDumpFolders.isEmpty {
                    Text("My Folders")
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(AppTheme.appGradient.ignoresSafeArea())
        .environment(\.editMode, .constant(isEditing ? .active : .inactive))
        .tint(.accentColor)
        .navigationTitle("Folders")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    newFolderName = ""
                    showNewFolderAlert = true
                } label: {
                    Image(systemName: "folder.badge.plus")
                        .foregroundStyle(Color.accentColor)
                }
            }

            if !store.brainDumpFolders.isEmpty {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        withAnimation { isEditing.toggle() }
                    } label: {
                        Text(isEditing ? "Done" : "Edit")
                            .foregroundStyle(Color.accentColor)
                    }
                }
            }
        }
        .alert("New Folder", isPresented: $showNewFolderAlert) {
            TextField("Folder name", text: $newFolderName)
            Button("Cancel", role: .cancel) {}
            Button("Create") {
                guard let userId, !newFolderName.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                store.addBrainDumpFolder(name: newFolderName, userId: userId)
            }
        } message: {
            Text("Enter a name for the new folder.")
        }
        .tint(.primary)
        .overlay {
            if folders.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "folder")
                        .font(.system(size: 44))
                        .foregroundStyle(.secondary)
                    Text("No Folders")
                        .font(.headline)
                    Text("Tap the folder icon above to create one.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .task(id: userId) {
            guard let userId else { return }
            await store.fetchBrainDumpFolders(userId: userId)
            await store.fetchBrainDumpEntries(userId: userId)
        }
    }

    private func deleteFolder(at offsets: IndexSet) {
        for index in offsets {
            store.deleteBrainDumpFolder(folders[index])
        }
    }
}

#Preview {
    NavigationStack {
        BraindumpFoldersView()
            .environment(CalmCentreStore.shared)
    }
}
