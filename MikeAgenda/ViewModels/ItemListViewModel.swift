import SwiftUI
import Combine

@MainActor
final class ItemListViewModel: ObservableObject {
    @Published var items: [Item] = []
    @Published var categories: [Category] = []
    @Published var isLoading = true
    private var generation = 0
    @Published var searchText = ""
    @Published var selectedCategory: Int?

    var filteredItems: [Item] {
        var result = items
        if let catID = selectedCategory {
            result = result.filter { $0.categoryIDs.contains(String(catID)) }
        }
        if !searchText.isEmpty {
            result = result.filter { $0.title.localizedCaseInsensitiveContains(searchText) }
        }
        return result
    }

    func load() async {
        generation += 1
        let request = generation
        async let cats = APIClient.shared.getCategories()
        async let its = APIClient.shared.getItems()
        let (freshCategories, freshItems) = await (try? cats, try? its)
        guard generation == request, !Task.isCancelled else { return }
        if let freshCategories {
            categories = freshCategories
            if let selectedCategory, !categories.contains(where: { $0.id == selectedCategory }) {
                self.selectedCategory = nil
            }
        }
        if let freshItems { items = freshItems; isLoading = false }
    }

    func toggleDone(_ item: Item) async {
        do {
            try await APIClient.shared.markItemAsDone(id: item.id)
            generation += 1
            items.removeAll { $0.id == item.id }
        } catch { OperationFeedback.failed(error) }
    }

    func delete(_ item: Item) async {
        do {
            try await APIClient.shared.deleteItem(id: item.id)
            generation += 1
            items.removeAll { $0.id == item.id }
        } catch { OperationFeedback.failed(error) }
    }
}
