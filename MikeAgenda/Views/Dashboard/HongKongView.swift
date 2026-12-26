import SwiftUI

struct HongKongView: View {
    var body: some View {
        Section("交通") {
            NavigationLink {
                ShenzhenTrainListView()
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "tram.fill")
                        .foregroundStyle(.blue)
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("去深圳")
                            .foregroundStyle(.primary)
                        Text("香港西九龙 → 深圳北")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }
            NavigationLink {
                MTRDoorListView()
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "door.left.hand.open")
                        .foregroundStyle(.teal)
                        .frame(width: 24)
                    Text("MTR车门管理")
                        .foregroundStyle(.primary)
                }
            }
        }

        Section("点餐") {
            Button { openURL("https://csd.order.place/store/112871/mode/prekiosk?_aigens_source=scan&onpremise=true") } label: {
                HStack(spacing: 12) {
                    Image(systemName: "fork.knife")
                        .foregroundStyle(.blue)
                        .frame(width: 24)
                    Text("学校点餐")
                        .foregroundStyle(.primary)
                }
            }
            Button { openURL("https://h5.xiaonoodles.com/materialQrcodeId=1839797535331319808") } label: {
                HStack(spacing: 12) {
                    Image(systemName: "fork.knife")
                        .foregroundStyle(.blue)
                        .frame(width: 24)
                    Text("遇见小面点餐")
                        .foregroundStyle(.primary)
                }
            }
        }

        ServiceToolsSection()
    }

    private func openURL(_ urlString: String) {
        guard let url = URL(string: urlString) else { return }
        UIApplication.shared.open(url)
    }
}

#Preview {
    NavigationStack { List { HongKongView() } }
}
