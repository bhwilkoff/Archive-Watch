#if os(tvOS)
import SwiftUI

/// The filter panel beside a grid (tvOS-DESIGN §5.5): the facets and their
/// current values, each opening its own list in place.
struct FilterPanel: View {
    static let width: CGFloat = 400

    let facets: [CatalogFacet]
    /// The values of a facet that still give results under the other facets.
    let options: (CatalogFacet) -> [FacetOption]
    @Binding var selection: CatalogFacets
    let close: () -> Void

    private enum Row: Hashable { case facet(CatalogFacet), any, value(String), clear }
    @State private var open: CatalogFacet?
    @State private var values: [FacetOption] = []
    @FocusState private var focus: Row?

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(open?.label ?? "Filters")
                .scaledFont(TVType.heading, weight: .bold)
                .foregroundStyle(.white)
                .padding(.leading, 20)
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 6) {
                    if let open { valueRows(open) } else { facetRows }
                }
                .padding(.vertical, 12)
            }
        }
        .frame(width: Self.width)
        .focusSection()
        .onExitCommand { if let open { back(to: open) } else { close() } }
        .task {
            try? await Task.sleep(for: .milliseconds(60))
            focus = facets.first.map(Row.facet)
        }
    }

    @ViewBuilder private var facetRows: some View {
        ForEach(facets) { facet in
            let value = selection[facet].map(facet.title(for:))
            Button { show(facet) } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(facet.label).scaledFont(TVType.meta)
                            .opacity(0.65)
                        Text(value ?? "Any").scaledFont(TVType.body, weight: value == nil ? .regular : .semibold)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 12)
                    Image(systemName: "chevron.right").scaledFont(TVType.meta).opacity(0.5)
                }
            }
            .buttonStyle(FilterRowStyle())
            .focusEffectDisabled()
            .focused($focus, equals: .facet(facet))
            .accessibilityLabel("\(facet.label): \(value ?? "Any")")
        }
        if !selection.isEmpty {
            Button {
                selection = CatalogFacets()
                focus = facets.first.map(Row.facet)
            } label: {
                Text("Clear all").scaledFont(TVType.body)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(FilterRowStyle())
            .focusEffectDisabled()
            .focused($focus, equals: .clear)
        }
    }

    @ViewBuilder private func valueRows(_ facet: CatalogFacet) -> some View {
        valueRow("Any", count: nil, isOn: selection[facet] == nil) { choose(nil, for: facet) }
            .focused($focus, equals: .any)
        ForEach(values) { option in
            valueRow(facet.title(for: option.value), count: option.count,
                     isOn: selection[facet] == option.value) { choose(option.value, for: facet) }
                .focused($focus, equals: .value(option.value))
        }
    }

    private func valueRow(_ title: String, count: Int?, isOn: Bool,
                          action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: "checkmark").scaledFont(TVType.meta, weight: .bold)
                    .opacity(isOn ? 1 : 0)
                Text(title).scaledFont(TVType.body, weight: isOn ? .semibold : .regular)
                    .lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 8)
                if let count {
                    Text(count.formatted()).scaledFont(TVType.meta).monospacedDigit().opacity(0.6)
                }
            }
        }
        .buttonStyle(FilterRowStyle())
        .focusEffectDisabled()
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func show(_ facet: CatalogFacet) {
        values = options(facet)
        open = facet
        move(to: selection[facet].map(Row.value) ?? .any)
    }

    private func choose(_ value: String?, for facet: CatalogFacet) {
        selection[facet] = value
        back(to: facet)
    }

    private func back(to facet: CatalogFacet) {
        open = nil
        move(to: .facet(facet))
    }

    /// The rows are replaced in the same update, so focus is claimed once they exist.
    private func move(to row: Row) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(60))
            focus = row
        }
    }
}

/// A row in the filter panel: quiet at rest, the white fill when focused.
struct FilterRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { StyleBody(configuration: configuration) }

    struct StyleBody: View {
        @Environment(\.isFocused) private var isFocused
        let configuration: ButtonStyleConfiguration

        var body: some View {
            configuration.label
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .foregroundStyle(isFocused ? Color.black : Color.white)
                .background(Color.white.opacity(isFocused ? 1 : 0), in: .rect(cornerRadius: 14))
                .animation(Motion.focus, value: isFocused)
        }
    }
}

/// The page header every filterable grid shares.
struct FilterButton: View {
    let count: Int
    let isOpen: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(isOpen ? "Hide Filters" : count == 0 ? "Filters" : "Filters (\(count))",
                  systemImage: "line.3.horizontal.decrease")
        }
        .buttonStyle(BarButtonStyle())
        .focusEffectDisabled()
    }
}
#endif
