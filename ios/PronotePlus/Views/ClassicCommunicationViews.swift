import SwiftUI

struct ClassicInformationView: View {
    @EnvironmentObject var api: APIClient
    @EnvironmentObject var style: ClassicStyle
    @State private var items: [SchoolInformation]?
    @State private var selected: SchoolInformation?
    @State private var paragraphs: [String] = []
    @State private var search = ""
    @State private var unread = false
    @State private var failure = false
    var body: some View {
        VStack(spacing: 10) {
            HStack {
                TextField("Rechercher", text: $search).textFieldStyle(.roundedBorder)
                Toggle("Non lus", isOn: $unread).labelsHidden()
                Image(systemName: "envelope.badge")
            }
            if let items {
                let filtered = items.filter {
                    (!unread || !$0.read) && (search.isEmpty || $0.title.localizedCaseInsensitiveContains(search))
                }
                if filtered.isEmpty { Text("Aucune information disponible.").foregroundStyle(style.muted).padding() }
                ForEach(filtered) { item in
                    Button { paragraphs = []; selected = item } label: {
                        HStack(alignment: .top) {
                            if !item.read { Circle().fill(style.accent).frame(width: 8, height: 8).padding(.top, 6) }
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.title).font(.headline)
                                Text([item.category, item.author].filter { !$0.isEmpty }.joined(separator: " · "))
                                Text(String(item.date.prefix(10))).font(.caption).foregroundStyle(style.muted)
                            }
                            Spacer()
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(14).modifier(ClassicSurface())
                    }.buttonStyle(.plain)
                }
            } else if failure {
                Text("Informations indisponibles.").foregroundStyle(style.muted)
            } else { ProgressView() }
        }
        .task {
            do { let response: SchoolInformationList = try await api.fetch("/information"); items = response.items }
            catch { failure = true }
        }
        .sheet(item: $selected) { item in
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(item.title).font(.title2.bold())
                        Text(item.author).foregroundStyle(.secondary)
                        if paragraphs.isEmpty { Text("Aucun contenu textuel disponible.").foregroundStyle(.secondary) }
                        ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, paragraph in Text(paragraph) }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding()
                }
                .navigationTitle("Information")
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { selected = nil } } }
                .task(id: item.id) {
                    let id = item.id.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? item.id
                    if let response: SchoolInformationDetail = try? await api.fetch("/information/detail?id=" + id) {
                        paragraphs = response.paragraphs
                    }
                }
            }
        }
    }
}

struct ClassicMealsView: View {
    @EnvironmentObject var api: APIClient
    @EnvironmentObject var style: ClassicStyle
    @State private var meals: [SchoolMeal]?
    @State private var failure = false
    var body: some View {
        VStack(spacing: 10) {
            if let meals {
                if meals.isEmpty { Text("Aucun menu disponible cette semaine.").foregroundStyle(style.muted) }
                ForEach(meals) { meal in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(meal.date).font(.headline).foregroundStyle(style.accent)
                        if !meal.name.isEmpty { Text(meal.name).font(.subheadline) }
                        ForEach(Array(meal.dishes.enumerated()), id: \.offset) { _, dish in Text(dish) }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(14).modifier(ClassicSurface())
                }
            } else if failure { Text("Menus indisponibles.").foregroundStyle(style.muted) }
            else { ProgressView() }
        }
        .task {
            do { let response: SchoolMeals = try await api.fetch("/meals"); meals = response.meals }
            catch { failure = true }
        }
    }
}
