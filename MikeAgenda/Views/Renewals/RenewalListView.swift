import SwiftUI

struct RenewalListView: View {
    @State private var renewals: [Renewal] = []
    @State private var categories: [RenewalCategory] = []
    @State private var isLoading = true
    @State private var latest = LatestRead()
    @State private var showForm = false

    var body: some View {
        List {
            if isLoading {
                HStack { Spacer(); ProgressView(); Spacer() }
            } else if renewals.isEmpty {
                EmptyStateView(icon: "bell", message: "暂无续订提醒", action: { showForm = true }, actionLabel: "创建续订")
            } else {
                ForEach(RenewalCategory.groups(renewals, categories: categories), id: \.category.id) { group in
                    let cat = group.category
                    let items = group.items
                    if !items.isEmpty {
                        Section(cat.name) {
                            ForEach(items) { renewal in
                                NavigationLink {
                                    RenewalEditView(renewal: renewal, categories: categories, onSaved: { Task { await load() } })
                                } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(renewal.name)
                                            .font(.system(size: 15, weight: .medium))
                                            .foregroundColor(.primary)
                                        if let expiry = renewal.expiryDate?.prefix(10) {
                                            HStack {
                                                Text("到期: \(String(expiry))")
                                                if let days = renewal.reminderDays {
                                                    Text("(提前\(days)天提醒)")
                                                }
                                            }
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                        }
                                    }
                                }
                                .swipeActions(edge: .trailing) {
                                    Button(role: .destructive) {
                                        Task {
                                            do {
                                                try await APIClient.shared.deleteRenewal(id: renewal.id)
                                                await load()
                                            } catch { OperationFeedback.failed(error) }
                                        }
                                    } label: { Label("删除", systemImage: "trash") }
                                }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("续订提醒")
        .toolbar {
            NavigationLink { RenewalCategoryListView() } label: { Image(systemName: "tag") }
            Button { showForm = true } label: { Image(systemName: "plus") }
        }
        .task {
            await OperationFeedback.initialRead(while: { isLoading }) { await load() }
        }
        .refreshable { await load() }
        .sheet(isPresented: $showForm) {
            NavigationStack { RenewalFormView(onSaved: { Task { await load() } }) }
        }
    }

    private func load() async {
        do {
            // A failed category fetch is not evidence that all renewals are unassigned.
            let (rows, groups) = try await latest.value {
                async let rows = APIClient.shared.getAllRenewals()
                async let groups = APIClient.shared.getAllRenewalCategories()
                return try await (rows, groups)
            }
            categories = groups
            renewals = rows
            isLoading = false
        } catch { OperationFeedback.failed(error) }
    }
}
