import CoreLocation
import MapKit
import SwiftUI

/// The name of a place on a post, with its pin.
struct PlaceText: View {
    let name: String
    init(_ name: String) { self.name = name }

    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: "mappin").imageScale(.small).accessibilityLabel("Miejsce")
            Text(verbatim: name).lineLimit(1).truncationMode(.tail)
        }
    }
}

struct FoundPlace: Hashable, Identifiable {
    let name: String
    let detail: String
    var id: String { name + "\n" + detail }
}

/// Looks for places by their name, and round the phone when it may. Where the phone is never leaves this page: only the
/// name that is chosen goes on.
@MainActor
final class PlaceFinder: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var found: [FoundPlace] = []
    @Published private(set) var near: [FoundPlace] = []
    @Published private(set) var searching = false
    @Published private(set) var locating = false
    @Published private(set) var access: CLAuthorizationStatus
    private let manager = CLLocationManager()
    private var here: CLLocation?

    override init() {
        access = manager.authorizationStatus
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    private var allowed: Bool { access == .authorizedWhenInUse || access == .authorizedAlways }

    /// Asks the first time; after that it only looks.
    func locate() {
        if access == .notDetermined { manager.requestWhenInUseAuthorization(); return }
        guard allowed, here == nil, !locating else { return }
        locating = true
        manager.requestLocation()
    }

    func search(_ words: String) async {
        let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard words.count > 1 else { found = []; searching = false; return }
        searching = true
        // Not a question for every letter.
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = words
        request.resultTypes = [.pointOfInterest, .address]
        if let here { request.region = MKCoordinateRegion(center: here.coordinate, latitudinalMeters: 30_000, longitudinalMeters: 30_000) }
        let items = (try? await MKLocalSearch(request: request).start())?.mapItems ?? []
        guard !Task.isCancelled else { return }
        found = Self.names(items)
        searching = false
    }

    private func look(round place: CLLocation) async {
        here = place
        var names: [FoundPlace] = []
        if let mark = try? await CLGeocoder().reverseGeocodeLocation(place).first {
            // The town first: most people want to say no more than that.
            if let town = mark.locality { names.append(FoundPlace(name: town, detail: mark.country ?? "")) }
            if let part = mark.subLocality, part != mark.locality { names.append(FoundPlace(name: part, detail: mark.locality ?? "")) }
        }
        let request = MKLocalPointsOfInterestRequest(center: place.coordinate, radius: 600)
        let items = (try? await MKLocalSearch(request: request).start())?.mapItems ?? []
        near = names + Self.names(items).filter { !names.contains($0) }
        locating = false
    }

    private static func names(_ items: [MKMapItem]) -> [FoundPlace] {
        var seen = Set<FoundPlace>()
        return items.compactMap { item in
            guard let name = item.name, !name.isEmpty else { return nil }
            let mark = item.placemark
            let detail = [mark.thoroughfare, mark.locality, mark.country].compactMap { $0 }.filter { $0 != name }
            let place = FoundPlace(name: String(name.prefix(80)), detail: detail.prefix(2).joined(separator: ", "))
            return seen.insert(place).inserted ? place : nil
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            let asked = access == .notDetermined
            access = status
            if asked { locate() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let place = locations.last else { return }
        Task { @MainActor in await look(round: place) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in locating = false }
    }
}

/// The window in which a place is chosen, for the picture or for the post.
struct PlacePicker: View {
    let chosen: String?
    /// The name, or nil when the place is to be taken off.
    let done: (String?) -> Void
    @StateObject private var finder = PlaceFinder()
    @ObservedObject private var clock = ClockColumn.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var words = ""

    private var typed: String { String(words.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80)) }

    var body: some View {
        VStack(spacing: 12) {
            SheetHead(title: Text("Miejsce"), symbol: "xmark", label: "Zamknij") { dismiss() } middle: {
                if chosen != nil {
                    Button { pick(nil) } label: { Image(systemName: "trash").frame(width: 40, height: 38).contentShape(Rectangle()) }
                        .buttonStyle(.plain).accessibilityLabel("Usuń miejsce")
                }
            }
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.76))
                TextField("Miasto, lokal, adres…", text: $words, prompt: Text("Miasto, lokal, adres…").foregroundStyle(.white.opacity(0.7))).autocorrectionDisabled().submitLabel(.search)
                if !words.isEmpty {
                    Button { words = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.white.opacity(0.6)).accessibilityLabel("Wyczyść wyszukiwanie")
                }
            }
            .font(.subheadline)
            .padding(.horizontal, 14).frame(height: 38)
            .background(.white.opacity(0.1), in: Capsule())
            .padding(.horizontal, 16)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if typed.isEmpty { nearby } else { results }
                    Text("Na poście będzie tylko nazwa, którą wybierzesz. Nie zapisujemy, gdzie jesteś.")
                        .font(.caption).foregroundStyle(.white.opacity(0.76)).padding(.vertical, 12)
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .foregroundStyle(.white).tint(.white)
        .task(id: typed) { await finder.search(typed) }
        .onAppear { if finder.access != .notDetermined { finder.locate() } }
        .presentationDetents([OptionSheet.tall])
        .optionSheet(.dark)
    }

    @ViewBuilder private var nearby: some View {
        switch finder.access {
        case .notDetermined:
            wide("Pokaż miejsca w pobliżu", "location.fill") { finder.locate() }
        case .denied, .restricted:
            wide("Włącz lokalizację w Ustawieniach", "gearshape.fill") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
        default:
            if finder.locating { TrendyLoader(size: 28, ink: .white).frame(maxWidth: .infinity).padding(.vertical, 24) }
            ForEach(finder.near) { row($0) }
        }
    }

    @ViewBuilder private var results: some View {
        ForEach(finder.found) { row($0) }
        // Something no map knows: "u babci".
        if !finder.found.contains(where: { $0.name.caseInsensitiveCompare(typed) == .orderedSame }) {
            row(FoundPlace(name: typed, detail: String(localized: "Użyj własnej nazwy")), symbol: "pencil")
        }
        if finder.searching, finder.found.isEmpty {
            TrendyLoader(size: 28, ink: .white).frame(maxWidth: .infinity).padding(.vertical, 24)
        }
    }

    private func wide(_ title: LocalizedStringKey, _ symbol: String, act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Label(title, systemImage: symbol).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity).frame(height: 46)
                .background(.white.opacity(0.12), in: Capsule()).contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func row(_ place: FoundPlace, symbol: String = "mappin") -> some View {
        Button { pick(place.name) } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.subheadline.weight(.semibold))
                    .frame(width: 38, height: 38).background(.white.opacity(0.12), in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: place.name).font(.subheadline.weight(.semibold))
                    if !place.detail.isEmpty { Text(verbatim: place.detail).font(.caption).foregroundStyle(.white.opacity(0.76)) }
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 52).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func pick(_ name: String?) {
        done(name)
        dismiss()
    }
}

/// Where the caption is written: a page of its own over the studio, so that nothing under it has to move or go away.
struct CaptionWriter: View {
    @EnvironmentObject private var store: SocialStore
    @Binding var caption: String
    let place: String?
    /// The window of the places is open: the keyboard is only away for that long.
    @Binding var picking: Bool
    /// The picture it is for.
    let picture: CGImage
    let title: LocalizedStringKey
    /// Where it can go, asked by the button itself. With none it goes at once.
    let question: LocalizedStringResource
    let ways: [Choice]
    /// Back to the picture.
    let done: () -> Void
    /// On, to everybody.
    let next: () -> Void
    @State private var focused = true
    @State private var closed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Opis").font(.heading(17)).frame(minHeight: StagePlan.line).accessibilityAddTraits(.isHeader)
            HStack(alignment: .top, spacing: 12) {
                Avatar(person: store.viewer, size: 40)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 6) {
                        Text(store.nick(store.viewer)).font(.footnote.weight(.semibold)).layoutPriority(1)
                        if let place { PlaceText(place).font(.caption) }
                    }
                    .foregroundStyle(Color.textSecondary).lineLimit(1)
                    TagField(placeholder: "Dodaj opis…", text: $caption, focused: $focused, maxLines: 7).modifier(CaptionLimit(text: $caption))
                }
                Image(decorative: picture, scale: 1).resizable().scaledToFill().frame(width: 64, height: 80)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)).accessibilityHidden(true)
            }
            Spacer(minLength: 0)
            MentionSuggestions(text: $caption).padding(.horizontal, -14)
            TagSuggestions(text: $caption).padding(.horizontal, -14)
            HStack(spacing: 8) {
                Button(action: close) {
                    Image(systemName: "chevron.left").font(.system(size: 17, weight: .semibold)).frame(width: 36, height: 36)
                        .liquidGlass(Tile(), interactive: true).contentShape(Tile())
                }
                .buttonStyle(.plain).accessibilityLabel("Wstecz")
                MentionButton(text: $caption)
                TagButton(text: $caption)
                Button { picking = true } label: {
                    Image(systemName: "mappin").font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(place == nil ? Color.brand : .white)
                        .frame(width: 36, height: 36)
                        .liquidGlass(Tile(), tint: place == nil ? nil : Color.brand, interactive: true)
                        .contentShape(Tile())
                }
                .buttonStyle(.plain).accessibilityLabel("Dodaj miejsce").accessibilityValue(place ?? "")
                Spacer(minLength: 0)
                Group {
                    if ways.isEmpty {
                        Button { close(); next() } label: { onward }
                    } else {
                        ChoiceMenu(title: question, pose: "studio-place") {
                            for way in ways { Choice(way.title, way.symbol, detail: way.detail) { close(); way.action() } }
                        } label: { onward }
                    }
                }
                .buttonStyle(.plain)
            }
            .padding(.bottom, 10)
        }
        .padding(.horizontal, 14).padding(.top, 10)
        .frame(maxWidth: 620, maxHeight: .infinity, alignment: .top)
        .frame(maxWidth: .infinity)
        .background(Color(white: 0.07).ignoresSafeArea().onTapGesture { if focused { focused = false } else { close() } })
        .foregroundStyle(.white)
        .onChange(of: picking) { _, now in if !now { focused = true } }
    }

    private var onward: some View {
        Text(title).font(.heading(15)).lineLimit(1).fixedSize().padding(.horizontal, 20).frame(height: 40)
            .background(Color.brand, in: Tile()).contentShape(Tile())
    }

    private func close() {
        guard !closed else { return }
        closed = true
        focused = false
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        done()
    }
}
