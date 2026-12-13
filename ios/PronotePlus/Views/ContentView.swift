import SwiftUI

struct ContentView: View {
    @EnvironmentObject var api: APIClient
    @State private var showSettings = false

    var body: some View {
        TabView {
            HomeView(showSettings: $showSettings)
                .tabItem {
                    Label("Accueil", systemImage: "house.fill")
                }

            GradesView()
                .tabItem {
                    Label("Notes", systemImage: "chart.line.uptrend.xyaxis")
                }

            TimetableView()
                .tabItem {
                    Label("Emploi du temps", systemImage: "calendar")
                }

            NotificationsView()
                .tabItem {
                    Label("Notifications", systemImage: "bell.badge.fill")
                }
        }
        .tint(.indigo)
        .sheet(isPresented: $showSettings) {
            QRLoginView()
        }
        .task {
            await api.checkStatus()
        }
    }
}
