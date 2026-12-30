import ActivityKit
import SwiftUI
import WidgetKit

@main
struct SluipWidgetsBundle: WidgetBundle {
    var body: some Widget {
        SluipLiveActivity()
    }
}

private let accent = Color(red: 0.176, green: 0.831, blue: 0.749)

// Vergrendelscherm (medium) en CarPlay-dashboard / Apple Watch (small).
struct SluipActivityView: View {
    @Environment(\.activityFamily) var family
    let context: ActivityViewContext<SluipAttributes>

    var body: some View {
        if family == .small {
            HStack(spacing: 10) {
                Image(systemName: context.state.symbol)
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(accent)
                VStack(alignment: .leading, spacing: 1) {
                    Text(context.state.dist).font(.title2.weight(.bold)).minimumScaleFactor(0.7).lineLimit(1)
                    Text(context.state.road).font(.caption).lineLimit(1)
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(context.state.eta).font(.headline).foregroundStyle(accent).lineLimit(1)
                    Text(context.state.left).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .padding(.horizontal, 10)
        } else {
            HStack(spacing: 14) {
                Image(systemName: context.state.symbol)
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(Color(red: 0.012, green: 0.129, blue: 0.114))
                    .frame(width: 58, height: 58)
                    .background(accent, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.state.dist).font(.title.weight(.bold)).lineLimit(1)
                    Text(context.state.road).font(.subheadline.weight(.semibold)).lineLimit(1)
                }
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(context.state.eta).font(.title3.weight(.bold)).foregroundStyle(accent).lineLimit(1)
                    Text(context.state.left).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .padding(16)
            .activityBackgroundTint(Color(red: 0.06, green: 0.08, blue: 0.09))
            .activitySystemActionForegroundColor(.white)
        }
    }
}

struct SluipLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SluipAttributes.self) { context in
            SluipActivityView(context: context)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: context.state.symbol)
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(accent)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 2) {
                        Text(context.state.dist).font(.title2.weight(.bold)).lineLimit(1)
                        Text(context.state.road).font(.caption).lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(context.state.eta).font(.headline).foregroundStyle(accent)
                        Text(context.state.left).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            } compactLeading: {
                Image(systemName: context.state.symbol).foregroundStyle(accent)
            } compactTrailing: {
                Text(context.state.dist).font(.caption.weight(.bold)).lineLimit(1)
            } minimal: {
                Image(systemName: context.state.symbol).foregroundStyle(accent)
            }
        }
        .supplementalActivityFamilies([.small])
    }
}
