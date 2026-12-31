#if os(iOS)
import SwiftUI

/// The row above a filterable grid (iOS-DESIGN §4.2a): Filters, Sort, and a
/// chip for each filter that is set, which removes it.
struct FilterBar: View {
    @Binding var facets: CatalogFacets
    /// nil where the order is the page's own (Search ranks by the match).
    var sort: Binding<CatalogDB.Sort>?
    @Binding var showsFilters: Bool

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button { showsFilters.toggle() } label: {
                    Label("Filters", systemImage: "line.3.horizontal.decrease")
                }
                .buttonStyle(ChipStyle(isOn: !facets.isEmpty))
                if let sort {
                    Menu {
                        Picker("Sort", selection: sort) {
                            ForEach(CatalogDB.Sort.allCases, id: \.self) { Text($0.label).tag($0) }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text("Sort: \(sort.wrappedValue.label)")
                            Image(systemName: "chevron.down").font(.caption.weight(.semibold))
                        }
                    }
                    .buttonStyle(ChipStyle())
                }
                ForEach(CatalogFacet.allCases) { facet in
                    if let value = facets[facet] {
                        let name = facet.title(for: value)
                        Button { facets[facet] = nil } label: {
                            HStack(spacing: 6) {
                                Text(name)
                                Image(systemName: "xmark").font(.caption2.weight(.bold))
                            }
                        }
                        .buttonStyle(ChipStyle())
                        .accessibilityLabel("Remove \(name)")
                    }
                }
            }
            .padding(.horizontal)
        }
    }
}

/// The one chip (iOS-DESIGN §7.1a): neutral, filled when it is on, 44pt to touch.
struct ChipStyle: ButtonStyle {
    var isOn = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.medium))
            .lineLimit(1)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .foregroundStyle(isOn ? Color(.systemBackground) : Color.primary)
            .background(isOn ? Color.primary : Color(.secondarySystemBackground), in: .capsule)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .frame(minHeight: 44)
            .contentShape(.rect)
    }
}

extension View {
    /// The filters themselves: a panel beside the films at regular width, a
    /// sheet over them on a phone. `inspector` is both.
    func filterInspector(isPresented: Binding<Bool>, facets: [CatalogFacet],
                         selection: Binding<CatalogFacets>, total: Int, noun: String,
                         options: @escaping (CatalogFacet) -> [FacetOption]) -> some View {
        modifier(FilterInspector(isPresented: isPresented, facets: facets, selection: selection,
                                 total: total, noun: noun, options: options))
    }
}

private struct FilterInspector: ViewModifier {
    @Environment(\.horizontalSizeClass) private var width
    @Binding var isPresented: Bool
    let facets: [CatalogFacet]
    @Binding var selection: CatalogFacets
    let total: Int
    let noun: String
    let options: (CatalogFacet) -> [FacetOption]

    func body(content: Content) -> some View {
        content.inspector(isPresented: $isPresented) {
            FilterList(isPresented: $isPresented, facets: facets, selection: $selection,
                       showTitle: width == .regular ? nil : "Show \(total.formatted()) \(noun)", options: options)
                .inspectorColumnWidth(min: 280, ideal: 300, max: 340)
                .presentationDetents([.fraction(0.64), .large])
                // Posters behind clear glass washed out the counts.
                .presentationBackground(.thickMaterial)
                .presentationBackgroundInteraction(.enabled(upThrough: .fraction(0.64)))
        }
    }
}

/// The facets, each opening its values in place. No NavigationStack: inside an
/// inspector its bar and its pushed pages belong to the page underneath, so
/// "Filters" and "Done" sat over Browse and a list opened behind the sheet.
private struct FilterList: View {
    @Binding var isPresented: Bool
    let facets: [CatalogFacet]
    @Binding var selection: CatalogFacets
    /// The button that closes a sheet; a panel beside the films needs none.
    let showTitle: String?
    let options: (CatalogFacet) -> [FacetOption]
    @State private var open: CatalogFacet?
    @State private var values: [FacetOption] = []

    var body: some View {
        VStack(spacing: 0) {
            header
            List {
                if let open { valueRows(open) } else { facetRows }
            }
            .scrollContentBackground(.hidden)
            .contentMargins(.top, 4, for: .scrollContent)
            if let showTitle, open == nil {
                Button { isPresented = false } label: { Text(showTitle).frame(maxWidth: .infinity) }
                    .primaryButton()
                    .controlSize(.large)
                    .padding([.horizontal, .bottom])
            }
        }
    }

    private var header: some View {
        ZStack {
            Text(open?.label ?? "Filters").font(.headline).accessibilityAddTraits(.isHeader)
            HStack {
                if open != nil {
                    Button("Filters", systemImage: "chevron.left") { open = nil }
                        .labelStyle(.iconOnly).accessibilityLabel("Back to filters")
                } else if !selection.isEmpty {
                    Button("Clear All") { selection = CatalogFacets() }
                }
                Spacer()
                // A sheet closes with its Show button; the panel needs a Done.
                if showTitle == nil { Button("Done") { isPresented = false }.fontWeight(.semibold) }
            }
            .tint(.primary)
        }
        .frame(minHeight: 44)
        .padding(.horizontal, 20)
        .padding(.top, 14)
    }

    private var facetRows: some View {
        ForEach(facets) { facet in
            let value = selection[facet].map(facet.title(for:))
            Button { values = options(facet); open = facet } label: {
                HStack {
                    Text(facet.label)
                    Spacer()
                    Text(value ?? "Any").fontWeight(value == nil ? .regular : .semibold)
                        .foregroundStyle(value == nil ? .secondary : .primary)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(.rect)
            }
            .foregroundStyle(.primary)
            .accessibilityLabel("\(facet.label), \(value ?? "Any")")
        }
    }

    @ViewBuilder private func valueRows(_ facet: CatalogFacet) -> some View {
        row(facet, "Any", count: nil, value: nil)
        ForEach(values) { row(facet, facet.title(for: $0.value), count: $0.count, value: $0.value) }
    }

    private func row(_ facet: CatalogFacet, _ title: String, count: Int?, value: String?) -> some View {
        let isOn = selection[facet] == value
        return Button {
            selection[facet] = value
            open = nil
        } label: {
            HStack {
                Text(title).fontWeight(isOn ? .semibold : .regular)
                Spacer()
                if let count { Text(count.formatted()).foregroundStyle(.secondary).monospacedDigit() }
                Image(systemName: "checkmark").foregroundStyle(Brand.primary)
                    .fontWeight(.semibold).opacity(isOn ? 1 : 0).accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .foregroundStyle(.primary)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

#if DEBUG && SHOTS
// The screenshot copy's Gallery opens these; the views stay private to the app.
@MainActor func shotsFilterList(_ options: @escaping (CatalogFacet) -> [(String, Int)]) -> some View {
    FilterList(isPresented: .constant(true), facets: CatalogFacet.allCases,
               selection: .constant(CatalogFacets()), showTitle: "Show titles", options: options)
}
#endif

#endif
