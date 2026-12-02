import SwiftUI

struct PaywallView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: StoreAccess
    var body: some View {
        Page {
            PremiumHero()
            if let legacyStatus = store.legacyStatus {
                Label(legacyStatus, systemImage: "clock")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(D.muted)
            }
            benefits
            comparison
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack {
                Wordmark()
                Spacer()
                Button {
                    self.dismiss()
                } label: {
                    Label(L.t(store.entitlement.purchasedPro ? "common.done" : "store.continueFree"),
                          systemImage: "xmark")
                        .font(.subheadline.weight(.semibold))
                        .multilineTextAlignment(.trailing)
                        .padding(.leading, 8)
                         .frame(minWidth: 44, minHeight: 44)
                         .contentShape(Rectangle())
                }
                .accessibilityIdentifier("paywall.close")
                .disabled(store.busy)
            }
            .padding(.horizontal, D.inset)
            .foregroundStyle(store.theme.accent)
            .background(D.paper)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { purchaseActions }
        .interactiveDismissDisabled(store.busy)
        .task { if store.items.isEmpty { await store.loadProducts() } }
    }

    private var benefits: some View {
        VStack(alignment: .leading, spacing: 13) {
            benefit("wins", icon: "books.vertical.fill", color: .blue)
            benefit("review", icon: "doc.text.fill", color: D.amber)
            benefit("insights", icon: "chart.bar.xaxis", color: .teal)
            benefit("widgets", icon: "rectangle.on.rectangle", color: .blue)
            benefit("roles", icon: "person.crop.rectangle", color: .teal)
            benefit("theme", icon: "paintpalette.fill", color: D.amber)
        }
        .journalCard()
    }

    private func benefit(_ name: String, icon: String, color: Color) -> some View {
        HStack(alignment: .center, spacing: 11) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 38, height: 38)
                .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 11))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(L.t("store.benefit." + name)).font(.subheadline.weight(.semibold))
                Text(L.t("store.detail." + name)).font(.footnote).foregroundStyle(D.muted)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var comparison: some View {
        Grid(alignment: .leading, horizontalSpacing: 11, verticalSpacing: 10) {
            GridRow {
                Color.clear.frame(width: 1, height: 1).accessibilityHidden(true)
                Text(L.t("store.freeTier")).foregroundStyle(D.muted)
                Text(L.t("store.proTier")).foregroundStyle(store.theme.accent)
            }
            .font(.caption.weight(.bold))
            .accessibilityAddTraits(.isHeader)
            Divider()
            row("store.compareWins", free: L.f("store.upTo", Journal.freeWinLimit), pro: "store.unlimited")
            row("tab.history", free: L.t("history.recent"), pro: "history.allDates")
            row("store.compareRoles", free: L.f("store.upTo", Journal.freeRoleLimit), pro: "store.unlimited")
            row("store.compareWidgets", free: L.t("store.widgetSmall"), pro: "store.widgetAll")
            row("reminder.title", free: L.t("store.reminderBasic"), pro: "store.reminderExtra")
        }
        .journalCard()
    }

    private func row(_ key: String, free: String, pro: String) -> some View {
        GridRow {
            Text(L.t(key)).fontWeight(.semibold)
            Text(free).foregroundStyle(D.muted)
            Text(L.t(pro)).foregroundStyle(store.theme.accent)
        }
        .font(.caption)
    }

    private var purchaseActions: some View {
        VStack(spacing: 3) {
            if store.entitlement.purchasedPro {
                Label(L.t("store.owned"), systemImage: "checkmark.seal.fill")
                    .font(.headline).foregroundStyle(store.theme.accent)
                    .accessibilityIdentifier("paywall.owned")
            } else if let price = store.price {
                Button {
                    Task { await store.purchase() }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "lock.open.fill").accessibilityHidden(true)
                        VStack(spacing: 2) {
                            Text(L.f("store.oneTime", price)).font(.headline)
                            Text(L.t("store.permanent")).font(.caption.weight(.medium))
                        }
                    }
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .foregroundStyle(.white)
                    .background(store.theme.accent, in: RoundedRectangle(cornerRadius: 14))
                    .opacity(store.busy || !store.ready ? 0.6 : 1)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("paywall.buy")
                .disabled(store.busy || !store.ready)
            } else if store.loadingPrice {
                ProgressView().accessibilityLabel(L.t("common.loading"))
            } else {
                Text(L.t("store.priceMissing")).font(.footnote).foregroundStyle(D.muted)
                TextButton(key: "common.retry", id: "paywall.reload") {
                    Task { await store.foreground() }
                }
            }
            Text(L.t("store.noRenewal")).font(.caption).foregroundStyle(D.muted)
            TextButton(key: "store.restore", id: "paywall.restore", symbol: "arrow.clockwise") {
                Task { await store.restore() }
            }
            .disabled(store.busy || !store.ready)
            if let message = store.message {
                Text(L.t(message)).font(.footnote).foregroundStyle(D.muted)
                    .accessibilityIdentifier("paywall.message")
            }
        }
        .padding(.horizontal, D.inset)
        .padding(.top, 8)
        .background {
            D.card.ignoresSafeArea(edges: .bottom)
                .shadow(color: D.ink.opacity(0.08), radius: 12, y: -4)
        }
    }
}

struct PremiumHero: View {
    @Environment(\.journalTheme) private var theme
    var compact = false

    var body: some View {
        HStack(spacing: 13) {
            VStack(alignment: .leading, spacing: 7) {
                Text(L.t("store.paywallTitle"))
                    .font(.system(compact ? .title2 : .largeTitle, design: .serif).bold())
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier(compact ? "settings.premiumTitle" : "paywall.title")
                Text(L.t(compact ? "store.heroSettings" : "store.heroHint"))
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.93))
            }
            Spacer(minLength: 0)
            ZStack(alignment: .bottomTrailing) {
                RoundedRectangle(cornerRadius: 17).fill(.white.opacity(0.15))
                    .rotationEffect(.degrees(-9))
                Image(systemName: "book.closed.fill")
                    .font(.system(size: compact ? 27 : 38, weight: .semibold))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Image(systemName: compact ? "chevron.right" : "checkmark.seal.fill")
                    .font(.system(size: compact ? 12 : 20, weight: .bold))
                    .foregroundStyle(Color(red: 1, green: 0.84, blue: 0.55))
                    .padding(5)
            }
            .frame(width: compact ? 47 : 68, height: compact ? 48 : 75)
            .accessibilityHidden(true)
        }
        .multilineTextAlignment(.leading)
        .foregroundStyle(.white)
        .padding(compact ? 14 : 20)
        .frame(maxWidth: .infinity, minHeight: compact ? 0 : 144, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 19)
                .fill(LinearGradient(colors: [theme.accent, Color(red: 0.27, green: 0.37, blue: 0.55)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .shadow(color: theme.accent.opacity(0.12), radius: 11, y: 4)
    }
}
