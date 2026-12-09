import SwiftUI

// MARK: - كل الخدمات

struct ServicesScreen: View {
    @ObservedObject private var data = ServicesData.shared
    @ObservedObject private var native = TebyanNative.shared
    @Environment(\.tbEnglish) private var en
    @State private var query = ""
    @State private var category: String?

    var body: some View {
        TStack {
            KitResourceView(resource: data.list, skeletonRows: 5, retry: { Task { await data.load(force: true) } }) { payload in
                ScrollView {
                    VStack(alignment: .leading, spacing: KitTheme.Space.l) {
                        header
                        TSearchField(text: $query, prompt: en ? "Search the services…" : "ابحث في الخدمات…")
                        chips(payload)
                        results(payload)
                    }
                    .padding(KitTheme.Space.l).tReadable(980)
                }
                .scrollDismissesKeyboard(.interactively)
                .refreshable { await data.load(force: true) }
            }
            .navigationTitle(en ? "All services" : "كل الخدمات")
            .tInlineTitle()
            .toolbar { TMenu(screen: .services) { Task { await data.load(force: true) } } }
        }
        .task(id: native.english) { await data.load() }
    }

    private var header: some View {
        THero {
            VStack(alignment: .leading, spacing: 8) {
                Text(en ? "Every door in Tebyan" : "كل أبواب تبيان").font(.system(.title2, design: .serif).weight(.bold)).accessibilityAddTraits(.isHeader)
                Text(en ? "Describe what you need in your own words, and we will point you to the right one." : "صِف ما تحتاجه بكلماتك، وسندلّك على الباب المناسب.")
                    .font(.subheadline).foregroundStyle(Color.white.opacity(0.86)).fixedSize(horizontal: false, vertical: true)
            }
        }.kitReveal()
    }

    private func chips(_ p: TServicesPayload) -> some View {
        THScroll {
            HStack(spacing: 8) {
                TPill(title: en ? "All" : "الكل", symbol: TServices.categorySymbol(nil), selected: category == nil) { category = nil }
                ForEach(p.categories) { c in TPill(title: c.title, symbol: TServices.categorySymbol(c.id), selected: category == c.id) { category = category == c.id ? nil : c.id } }
            }.padding(.vertical, 2)
        }
    }

    @ViewBuilder private func results(_ p: TServicesPayload) -> some View {
        let hits = TServices.filter(p.services, query: query, category: category)
        let searching = !query.trimmingCharacters(in: .whitespaces).isEmpty
        if hits.isEmpty {
            KitEmptyView(symbol: "square.grid.2x2", title: en ? "No matching result" : "لا توجد نتيجة بهذه العبارة",
                         message: en ? "Try a simpler word such as decision, explain, plan or idea." : "جرّب كلمة أبسط مثل: قرار، شرح، خطة أو فكرة.",
                         actionTitle: en ? "Clear" : "امسح") { query = ""; category = nil }.frame(minHeight: 240)
        } else if searching {
            TSectionHeader(title: (en ? "Results for “" : "نتائج “") + TText.clamp(query.trimmingCharacters(in: .whitespaces), 40) + "”", detail: TText.latin(hits.count))
            grid(hits)
        } else {
            ForEach(p.categories.filter { c in hits.contains { $0.category == c.id } }) { c in
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Label { Text(c.title) } icon: { Image(systemName: TServices.categorySymbol(c.id)).foregroundStyle(KitTheme.accent) }
                            .font(KitTheme.headline()).foregroundStyle(KitTheme.textPrimary).accessibilityAddTraits(.isHeader)
                        if !c.description.isEmpty { Text(c.description).font(.footnote).foregroundStyle(KitTheme.textSecondary) }
                    }
                    grid(hits.filter { $0.category == c.id })
                }
            }
        }
    }

    private func grid(_ list: [TService]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: KitTheme.Space.m)], spacing: KitTheme.Space.m) {
            ForEach(Array(list.enumerated()), id: \.element.id) { i, s in
                ServiceCard(service: s) { native.openInPage(s.id) }.kitReveal(delay: Double(min(i, 8)) * 0.025)
            }
        }
    }
}

struct ServiceCard: View {
    let service: TService
    var open: () -> Void
    @Environment(\.tbEnglish) private var en

    var body: some View {
        let tint = TTheme.service(service)
        Button(action: open) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: TServices.symbol(service.id, category: service.category)).font(.title3.weight(.semibold)).foregroundStyle(tint)
                    .frame(width: 46, height: 46).background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(tint.opacity(0.14)))
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(service.title).font(.headline).foregroundStyle(KitTheme.textPrimary).multilineTextAlignment(.leading)
                        if service.featured { Image(systemName: "star.fill").font(.caption2).foregroundStyle(TTheme.gold).accessibilityLabel(en ? "Featured" : "مميّز") }
                    }
                    if !service.brand.isEmpty, service.brand != service.title { Text(service.brand).font(.caption.weight(.semibold)).foregroundStyle(tint) }
                    Text(service.description).font(.subheadline).foregroundStyle(KitTheme.textSecondary).multilineTextAlignment(.leading).lineLimit(3)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .kitCard(padding: KitTheme.Space.m)
        }
        .buttonStyle(KitPress())
        .accessibilityElement(children: .combine)
        .accessibilityHint(en ? "Opens this service" : "يفتح هذه الخدمة")
    }
}
