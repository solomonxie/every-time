import SwiftUI

/// Typical rain and first snow by month for a place, from the last five years.
struct RainOrShineView: View {
    @Stored("weather.places") private var places: [Place] = []
    @Stored("weather.place") private var placeID = ""
    @State private var store = WeatherStore()
    @State private var picking = false
    @State private var detail: MonthPick?

    private var place: Place? { places.first { $0.id == placeID } ?? places.first }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.spacing) {
                placeButton
                content
            }
            .screen()
            .padding(.vertical, 8)
        }
        .overlay { if place == nil { emptyState } }
        .refreshable { if let place { await store.load(place, force: true) } }
        .task(id: place?.id) { if let place { await store.load(place) } }
        .navigationTitle("Historical weather")
        .sheet(item: $detail) { MonthDetailView(month: $0.month, climate: $0.climate) }
        .sheet(isPresented: $picking) {
            PlacePicker(places: places) { picked in
                if !places.contains(picked) { places = ([picked] + places).prefix(8).map { $0 } }
                placeID = picked.id
            }
        }
    }

    private var placeButton: some View {
        Button { picking = true } label: {
            HStack(spacing: 6) {
                Image(systemName: "mappin.and.ellipse")
                Text(place?.name ?? "Choose a place")
                Image(systemName: "chevron.down").font(.caption2)
            }
        }
        .buttonStyle(.soft)
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("Historical weather", systemImage: "cloud.sun.rain")
        } description: {
            Text("Pick a place to see when it's usually rainy, and when the first snow comes.")
        } actions: {
            Button("Choose a place") { picking = true }.buttonStyle(.soft)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch store.phase {
        case .loading:
            if place != nil { ProgressView().frame(maxWidth: .infinity).padding(.top, 60) }
        case .failed(let message):
            ContentUnavailableView(message, systemImage: "wifi.slash")
        case .loaded(let climate):
            HStack(spacing: 10) {
                snowBanner(climate)
                rainBanner(climate)
            }
            tiles(climate)
            Text(footnote(climate)).font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4)
        }
    }

    private func footnote(_ climate: Climate) -> String {
        var parts = ["Tap a month for each day. Last \(climate.years) years."]
        if let snow = climate.firstSnow, snow.snowyWinters > 0 {
            parts.append("Snowed in \(snow.snowyWinters) of \(snow.winters) winters; this winter: \(climate.thisWinter?.text ?? "not yet").")
        }
        if let saved = store.savedCopyDate { parts.append("Offline, saved \(saved.formatted(date: .abbreviated, time: .omitted)).") }
        return parts.joined(separator: " ")
    }

    // MARK: Banners

    private func banner(_ symbol: String, _ tint: Color, _ label: String, _ value: String, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label).font(.label).tracking(0.6).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Image(systemName: symbol).foregroundStyle(tint)
            }
            Text(value).font(.clock(24, weight: .regular)).minimumScaleFactor(0.7).lineLimit(1)
            Text(note).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }

    private func snowBanner(_ climate: Climate) -> some View {
        if let snow = climate.firstSnow, snow.snowyWinters > 0 {
            banner("snowflake", .cyan, "FIRST SNOW", snow.typical.text, "\(snow.earliest.text) – \(snow.latest.text)")
        } else {
            banner("snowflake", .cyan, "SNOW", "Rare here", "none in \(climate.years) winters")
        }
    }

    private func rainBanner(_ climate: Climate) -> some View {
        if let season = climate.rainySeason {
            banner("cloud.rain.fill", .blue, "RAINY SEASON", "\(Calendar.monthNames[season.lowerBound % 12]) – \(Calendar.monthNames[season.upperBound % 12])",
                   "\(Int(season.map { climate.months[$0 % 12].rainDays }.reduce(0, +).rounded())) rainy days")
        } else {
            banner("cloud.rain.fill", .blue, "RAINY SEASON", "None clear", "rain is spread out")
        }
    }

    // MARK: Tiles

    private func tiles(_ climate: Climate) -> some View {
        let now = Calendar.current.component(.month, from: .now) - 1
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
            ForEach(0..<12, id: \.self) { i in
                Button { detail = MonthPick(month: i, climate: climate) } label: {
                    MonthTile(month: i, stat: climate.months[i]).overlay {
                        if i == now { RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.primary, lineWidth: 2) }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .sensoryFeedback(.selection, trigger: detail?.month)
    }
}

struct MonthPick: Identifiable {
    let month: Int
    let climate: Climate
    var id: Int { month }
}

private struct MonthTile: View {
    let month: Int
    let stat: Climate.Month

    private var rainShare: Double { stat.rainDays / Double(Climate.monthLengths[month]) }

    private var look: (symbol: String, tint: Color) {
        if stat.snowDays >= 3 { return ("snowflake", .cyan) }
        if rainShare > 0.3 { return ("cloud.heavyrain.fill", .blue) }
        if rainShare > 0.15 { return ("cloud.sun.fill", .gray) }
        return ("sun.max.fill", .orange)
    }

    var body: some View {
        let look = look
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(Calendar.monthNames[month]).font(.label).foregroundStyle(.secondary)
                Spacer()
                Image(systemName: look.symbol).symbolRenderingMode(.multicolor)
            }
            Text(detail).font(.system(.caption, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
        }
        .padding(11)
        .frame(maxWidth: .infinity, minHeight: 68, alignment: .topLeading)
        .background(look.tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        let rain = Int(stat.rainDays.rounded()), snow = Int(stat.snowDays.rounded())
        return snow > 0 ? "\(rain) rain · \(snow) snow" : "\(rain) rain"
    }
}

private struct PlacePicker: View {
    let places: [Place]
    let onPick: (Place) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [Place] = []
    @State private var locating = false
    @State private var error: String?
    @State private var finder = LocationFinder()

    var body: some View {
        NavigationStack {
            List {
                if query.isEmpty {
                    Button { Task { await locate() } } label: {
                        Label(locating ? "Locating…" : "Use current location", systemImage: "location")
                    }
                    .disabled(locating)
                    if let error { Text(error).font(.footnote).foregroundStyle(.secondary) }
                    if !places.isEmpty { Section("Recent") { ForEach(places, content: row) } }
                } else {
                    ForEach(results, content: row)
                }
            }
            .overlay { if !query.isEmpty && results.isEmpty { ContentUnavailableView.search(text: query) } }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "City")
            .task(id: query) {
                guard !query.isEmpty else { results = []; return }
                try? await Task.sleep(for: .milliseconds(300))
                if !Task.isCancelled { results = (try? await WeatherStore.search(query)) ?? [] }
            }
            .navigationTitle("Place")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }

    private func row(_ place: Place) -> some View {
        Button { onPick(place); dismiss() } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(place.name).foregroundStyle(.primary)
                if let country = place.country, !country.isEmpty { Text(country).font(.caption).foregroundStyle(.secondary) }
            }
        }
    }

    private func locate() async {
        locating = true
        error = nil
        do {
            onPick(try await finder.place())
            dismiss()
        } catch {
            self.error = "Couldn't get your location. Search for a city instead."
        }
        locating = false
    }
}
