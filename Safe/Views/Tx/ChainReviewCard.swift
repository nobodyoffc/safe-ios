import SwiftUI
import FCCore
import FCDomain
import FCUI

/// The review of a BCH, BTC, DOGE, ETH, USDT or USDC request before it is
/// signed: the chain, the key, each payment on a highlighted card with the
/// whole address, then change, coins spent and fee. Android's
/// `SignTxActivity` for other chains.
struct ChainReviewCard: View {
    let session: SafeSession
    let review: ChainReview

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Chain: \(review.banner)")
                .font(.title3.bold())
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.secondary.opacity(0.5)))
                .accessibilityIdentifier("chain.banner")

            HStack(spacing: 10) {
                FidAvatarView(fid: review.key.fid, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(review.key.displayName).font(.callout.weight(.medium))
                    Text(review.key.fid).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
                }
            }
            labelled("Address", review.senderAddress)

            Text("Send to:").font(.headline)
            ForEach(review.payments, id: \.self) { payment in
                PaymentHighlight(payment: payment)
            }
            ForEach(review.change, id: \.self) { change in
                VStack(alignment: .leading, spacing: 2) {
                    UnbrokenText(change.address).font(.system(.footnote, design: .monospaced))
                    Text("\(change.amount)  (change, back to sender)").font(.footnote).foregroundStyle(.secondary)
                }
            }
            ForEach(review.dataLines, id: \.self) { line in
                labelled("Data (OP_RETURN)", line)
            }

            if !review.spending.isEmpty {
                Text("Spending cash IDs").font(.headline)
                ForEach(review.spending, id: \.self) { coin in
                    HStack(alignment: .firstTextBaseline) {
                        UnbrokenText(coin.address).font(.system(.caption, design: .monospaced))
                        Spacer(minLength: 8)
                        Text(coin.amount).font(.callout.monospacedDigit())
                    }
                }
            }
            ForEach(review.details, id: \.0) { row in
                HStack(alignment: .firstTextBaseline) {
                    Text(row.0).font(.callout).foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    UnbrokenText(row.1).font(.callout.monospacedDigit()).multilineTextAlignment(.trailing)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
    }

    private func labelled(_ title: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            UnbrokenText(value).font(.system(.callout, design: .monospaced))
        }
    }
}

/// A payment about to be signed: the amount large and the whole address,
/// never shortened, on a highlighted card. Tap the address to copy it.
struct PaymentHighlight: View {
    let payment: ChainReview.Payment
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(payment.amount)
                .font(.title2.bold())
            Button {
                UIPasteboard.general.string = payment.address
                copied = true
            } label: {
                UnbrokenText(payment.address)
                    .font(.system(.body, design: .monospaced).weight(.semibold))
                    .multilineTextAlignment(.leading)
                    .foregroundStyle(.primary)
            }
            .buttonStyle(.plain)
            if copied {
                Text("Copied").font(.caption).foregroundStyle(.green)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.yellow.opacity(0.18), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.orange, lineWidth: 2))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chain.payment")
    }
}

/// An address or ID that may wrap anywhere but is never hyphenated: a
/// hyphen at the cut would read as part of the address. A zero-width
/// space between characters gives the line breaker a place to break.
func unbroken(_ text: String) -> String {
    text.map(String.init).joined(separator: "\u{200B}")
}

/// `unbroken` text that VoiceOver and UI tests read as the plain text.
func UnbrokenText(_ text: String) -> Text {
    Text(unbroken(text)).accessibilityLabel(Text(verbatim: text))
}
