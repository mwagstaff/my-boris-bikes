//
//  BikeSpot_London_WidgetLiveActivity.swift
//  BikeSpot London Widget
//
//  Live Activity UI for real-time dock availability tracking
//

import ActivityKit
import AppIntents
import WidgetKit
import SwiftUI

private struct DockUpdatedLabel: View {
    let timestamp: Int?

    var body: some View {
        if let timestamp, timestamp > 0 {
            Text("Updated \(DockUpdateTime.string(from: Date(timeIntervalSince1970: Double(timestamp))))")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }
}

// MARK: - Helper Functions

private func extractInitials(from text: String) -> String {
    let words = text.split(separator: " ").filter { !$0.isEmpty }
    if words.isEmpty {
        return String(text.prefix(1)).uppercased()
    }
    let initials = words.prefix(2).compactMap { $0.first }.map { String($0).uppercased() }
    return initials.joined()
}


private func displayDockId(attributes: DockActivityAttributes, state: DockActivityAttributes.ContentState) -> String {
    state.activeDockId?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        ? state.activeDockId!
        : attributes.dockId
}

private func displayDockName(attributes: DockActivityAttributes, state: DockActivityAttributes.ContentState) -> String {
    state.activeDockName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        ? state.activeDockName!
        : attributes.dockName
}

private func displayAlias(attributes: DockActivityAttributes, state: DockActivityAttributes.ContentState) -> String? {
    let fallback = state.resolvedAlias ?? (state.resolvedDockId == nil ? attributes.alias : nil)
    return LiveActivityDockNames.alias(
        for: displayDockId(attributes: attributes, state: state), fallback: fallback)
}

private func displayTitle(attributes: DockActivityAttributes, state: DockActivityAttributes.ContentState) -> String {
    displayAlias(attributes: attributes, state: state) ?? displayDockName(attributes: attributes, state: state)
}

private func activeJourneyPhase(attributes: DockActivityAttributes, state: DockActivityAttributes.ContentState) -> String? {
    if let phase = state.activeJourneyPhase?.trimmingCharacters(in: .whitespacesAndNewlines), !phase.isEmpty {
        return phase
    }
    if let phase = attributes.scheduledJourneyPhase?.trimmingCharacters(in: .whitespacesAndNewlines), !phase.isEmpty {
        return phase
    }
    return nil
}

private enum JourneyAvailabilityMetric {
    case standardBikes
    case eBikes
    case allBikes
    case spaces

    static func journeyMetric(
        attributes: DockActivityAttributes,
        state: DockActivityAttributes.ContentState,
        bikeDataFilter: BikeDataFilter
    ) -> JourneyAvailabilityMetric? {
        guard let phase = activeJourneyPhase(attributes: attributes, state: state) else {
            return nil
        }

        if phase == "end" {
            return .spaces
        }

        guard phase == "start" else {
            return nil
        }

        switch state.primaryDisplay {
        case LiveActivityPrimaryDisplay.bikes.rawValue:
            return .standardBikes
        case LiveActivityPrimaryDisplay.eBikes.rawValue:
            return .eBikes
        case "allBikes":
            return .allBikes
        default:
            switch bikeDataFilter {
            case .bikesOnly:
                return .standardBikes
            case .eBikesOnly:
                return .eBikes
            case .both:
                return .allBikes
            }
        }
    }

    var queryValue: String {
        switch self {
        case .standardBikes:
            return "bikes"
        case .eBikes:
            return "eBikes"
        case .allBikes:
            return "allBikes"
        case .spaces:
            return "spaces"
        }
    }
}

private struct JourneyAvailabilitySummary {
    let count: Int
    let label: String
    let threshold: Int

    init(
        metric: JourneyAvailabilityMetric,
        counts: BikeAvailabilityCounts,
        minBikes: Int,
        minEBikes: Int,
        minSpaces: Int
    ) {
        switch metric {
        case .standardBikes:
            count = counts.standardBikes
            label = counts.standardBikes == 1 ? "bike" : "bikes"
            threshold = minBikes
        case .eBikes:
            count = counts.eBikes
            label = counts.eBikes == 1 ? "e-bike" : "e-bikes"
            threshold = minEBikes
        case .allBikes:
            count = counts.totalBikes
            label = counts.totalBikes == 1 ? "bike" : "bikes"
            threshold = minBikes + minEBikes
        case .spaces:
            count = counts.emptySpaces
            label = counts.emptySpaces == 1 ? "space" : "spaces"
            threshold = minSpaces
        }
    }

    var color: Color {
        if count == 0 { return .red }
        if threshold > 0 && count < threshold { return .orange }
        return .green
    }

    var text: String {
        "\(count) \(label)"
    }
}

private struct AlternativeJourneyDockRow: View {
    let alternative: DockActivityAttributes.AlternativeDock
    let summary: JourneyAvailabilitySummary

    private var alternativeDisplayName: String {
        guard let id = alternative.id else { return alternative.displayName }
        return LiveActivityDockNames.alias(for: id, fallback: alternative.alias) ?? alternative.name
    }

    var body: some View {
        HStack(spacing: 6) {
            WidgetDonutChart(
                standardBikes: alternative.standardBikes,
                eBikes: alternative.eBikes,
                emptySpaces: alternative.emptySpaces,
                size: 30,
                strokeWidth: 5,
                centerText: extractInitials(from: alternativeDisplayName)
            )
            .fixedSize()

            VStack(alignment: .leading, spacing: 2) {
                Text(alternativeDisplayName)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                Text(summary.text)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(summary.color)
                    .lineLimit(1)
            }
        }
    }
}

// MARK: - Live Activity Legend Item (local to this file)

private struct LiveActivityLegendItem: View {
    let color: Color
    let count: Int
    let label: String
    let threshold: Int

    private var textColor: Color {
        if count == 0 {
            return Color.red
        } else if count >= threshold {
            return Color.green
        } else {
            return Color.orange
        }
    }

    var body: some View {
        HStack(spacing: 3) {
            Text("\(count) \(label)")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(textColor)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }
}

// MARK: - Watch Smart Stack View (.small family, watchOS 11+ / iOS 18+)

@available(iOS 18.0, watchOS 11.0, *)
private struct WatchLiveActivityView: View {
    let attributes: DockActivityAttributes
    let state: DockActivityAttributes.ContentState
    let isStale: Bool

    @AppStorage(BikeDataFilter.userDefaultsKey, store: BikeDataFilter.userDefaultsStore)
    private var bikeDataFilterRawValue: String = BikeDataFilter.both.rawValue

    @AppStorage(AlternativeDockSettings.minBikesKey, store: AlternativeDockSettings.userDefaultsStore)
    private var minBikes: Int = AlternativeDockSettings.defaultMinBikes

    @AppStorage(AlternativeDockSettings.minEBikesKey, store: AlternativeDockSettings.userDefaultsStore)
    private var minEBikes: Int = AlternativeDockSettings.defaultMinEBikes

    @AppStorage(AlternativeDockSettings.minSpacesKey, store: AlternativeDockSettings.userDefaultsStore)
    private var minSpaces: Int = AlternativeDockSettings.defaultMinSpaces

    private var bikeDataFilter: BikeDataFilter {
        BikeDataFilter(rawValue: bikeDataFilterRawValue) ?? .both
    }

    private var filteredCounts: BikeAvailabilityCounts {
        bikeDataFilter.filteredCounts(
            standardBikes: state.standardBikes,
            eBikes: state.eBikes,
            emptySpaces: state.emptySpaces
        )
    }

    private let standardBikeColor = Color(red: 236/255, green: 0/255, blue: 0/255)
    private let eBikeColor        = Color(red: 12/255,  green: 17/255, blue: 177/255)
    private let emptySpaceColor   = Color(red: 117/255, green: 117/255, blue: 117/255)

    private var displayedAlternatives: [DockActivityAttributes.AlternativeDock] {
        Array(state.alternatives.prefix(3))
    }

    private var journeySummary: JourneyAvailabilitySummary? {
        guard let metric = JourneyAvailabilityMetric.journeyMetric(
            attributes: attributes,
            state: state,
            bikeDataFilter: bikeDataFilter
        ) else {
            return nil
        }
        return JourneyAvailabilitySummary(
            metric: metric,
            counts: filteredCounts,
            minBikes: minBikes,
            minEBikes: minEBikes,
            minSpaces: minSpaces
        )
    }

    private var journeyMetric: JourneyAvailabilityMetric? {
        JourneyAvailabilityMetric.journeyMetric(
            attributes: attributes,
            state: state,
            bikeDataFilter: bikeDataFilter
        )
    }

    private var journeyHandoff: JourneyActivityHandoff? {
        guard let phase = JourneyRun.Phase(rawValue: activeJourneyPhase(attributes: attributes, state: state) ?? ""),
              let timestamp = state.availabilityUpdatedAtEpochSeconds else { return nil }
        let id = attributes.scheduledJourneyId ?? attributes.adHocJourneyId ?? attributes.dockId
        let cached = JourneyStore.snapshot.active
        let start = cached?.id == id ? cached?.startDock : nil
        let destination = cached?.id == id ? cached?.destinationDock : nil
        let startDock = start ?? JourneyDock(id: attributes.dockId, name: attributes.dockName, alias: attributes.alias,
            coordinate: attributes.latitude.flatMap { lat in attributes.longitude.map { JourneyCoordinate(latitude: lat, longitude: $0) } })
        guard let destinationDock = destination ?? attributes.destinationDockId.map({ dockId in
            JourneyDock(id: dockId, name: attributes.destinationDockName ?? dockId,
                        alias: phase == .riding ? displayAlias(attributes: attributes, state: state) : nil,
                        coordinate: attributes.destinationLatitude.flatMap { lat in
                            attributes.destinationLongitude.map { JourneyCoordinate(latitude: lat, longitude: $0) }
                        })
        }) else { return nil }
        let date = Date(timeIntervalSince1970: Double(timestamp))
        let run = JourneyRun(id: id, phase: phase, startDock: startDock, destinationDock: destinationDock,
                             startedAt: cached?.id == id ? cached!.startedAt : date,
                             expiresAt: cached?.id == id ? cached!.expiresAt : date.addingTimeInterval(8 * 3600),
                             progress: state.journeyProgress,
                             rideStartedAt: state.rideStartedAtEpochSeconds.map { Date(timeIntervalSince1970: $0) }
                                ?? (cached?.id == id ? cached?.rideStartedAt : nil))
        return JourneyActivityHandoff(run: run,
            availability: JourneyAvailability(standardBikes: state.standardBikes, eBikes: state.eBikes, spaces: state.emptySpaces, updatedAt: date),
            bikeMetric: JourneyMetric(rawValue: journeyMetric?.queryValue ?? "bikes") ?? .bikes)
    }

    private var watchDetailURL: URL? {
        var components = URLComponents()
        components.scheme = "myborisbikes"
        components.host = "dock"
        components.path = "/\(displayDockId(attributes: attributes, state: state))"
        components.queryItems = [
            URLQueryItem(name: "bikeFilter", value: bikeDataFilter.rawValue),
            URLQueryItem(name: "minBikes", value: String(minBikes)),
            URLQueryItem(name: "minEBikes", value: String(minEBikes)),
            URLQueryItem(name: "minSpaces", value: String(minSpaces))
        ]
        if let journeyMetric {
            components.host = "journey"
            components.path = ""
            components.queryItems?.append(URLQueryItem(name: "view", value: "alternatives"))
            components.queryItems?.append(URLQueryItem(name: "journeyMetric", value: journeyMetric.queryValue))
            if let item = journeyHandoff?.activityContext.queryItem {
                components.queryItems?.append(item)
            }
        }
        return components.url
    }


    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Primary dock row: donut left, name + legend right
            if let journeySummary, let journeyMetric {
                JourneySmartStackCard(dockName: displayTitle(attributes: attributes, state: state),
                    availability: JourneyAvailability(standardBikes: state.standardBikes, eBikes: state.eBikes,
                        spaces: state.emptySpaces,
                        updatedAt: Date(timeIntervalSince1970: Double(state.availabilityUpdatedAtEpochSeconds ?? 0))),
                    metric: JourneyMetric(rawValue: journeyMetric.queryValue) ?? .bikes,
                    threshold: journeySummary.threshold,
                    phase: journeyMetric.queryValue == "spaces" ? .riding : .pickup,
                    progress: state.journeyProgress,
                    isStale: isStale,
                    destination: LiveActivityDockNames.destination(state.destinationAvailability, officialName: attributes.destinationDockName))
            } else {
                HStack(spacing: 10) {
                    WidgetDonutChart(
                        standardBikes: state.standardBikes,
                        eBikes: state.eBikes,
                        emptySpaces: state.emptySpaces,
                        size: 36,
                        strokeWidth: 7,
                        centerText: extractInitials(from: displayTitle(attributes: attributes, state: state))
                    )
                    .fixedSize()

                    VStack(alignment: .leading, spacing: 2) {
                        // Alias (or dock name if no alias)
                        Text(displayTitle(attributes: attributes, state: state))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)

                        // Full dock name shown in caption when alias is set
                        if let alias = displayAlias(attributes: attributes, state: state), alias != displayDockName(attributes: attributes, state: state) {
                            Text(displayDockName(attributes: attributes, state: state))
                                .font(.system(size: 10))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }

                        HStack(spacing: 8) {
                            if bikeDataFilter.showsStandardBikes {
                                SmallLegendItem(
                                    color: standardBikeColor,
                                    count: filteredCounts.standardBikes,
                                    label: filteredCounts.standardBikes == 1 ? "bike" : "bikes",
                                    threshold: minBikes
                                )
                            }
                            if bikeDataFilter.showsEBikes {
                                SmallLegendItem(
                                    color: eBikeColor,
                                    count: filteredCounts.eBikes,
                                    label: filteredCounts.eBikes == 1 ? "e-bike" : "e-bikes",
                                    threshold: minEBikes
                                )
                            }
                            SmallLegendItem(
                                color: emptySpaceColor,
                                count: filteredCounts.emptySpaces,
                                label: filteredCounts.emptySpaces == 1 ? "space" : "spaces",
                                threshold: minSpaces
                            )
                        }
                    }

                    Spacer(minLength: 0)
                }
            }

            if journeyMetric == nil {
                DockUpdatedLabel(timestamp: state.availabilityUpdatedAtEpochSeconds)
            }

            // Nearby alternatives: up to 3 donut charts centered horizontally
            if journeyMetric == nil && !displayedAlternatives.isEmpty {
                Divider()
                    .background(Color.white.opacity(0.3))

                HStack {
                    Spacer(minLength: 0)
                    ForEach(displayedAlternatives, id: \.stableIdentifier) { alt in
                        WidgetDonutChart(
                            standardBikes: alt.standardBikes,
                            eBikes: alt.eBikes,
                            emptySpaces: alt.emptySpaces,
                            size: 27,
                            strokeWidth: 4.5,
                            centerText: extractInitials(from: alt.displayName)
                        )
                        .fixedSize()
                        Spacer(minLength: 0)
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        // Explicit dark background so content is readable on the white Smart Stack card
        .background(Color.black)
        .foregroundColor(.white)
        // Tap opens the watch app and routes to WatchWidgetDetailView via the dock deep link
        .widgetURL(watchDetailURL)
    }
}

private struct SmallLegendItem: View {
    let color: Color
    let count: Int
    let label: String
    var threshold: Int = 0

    private var textColor: Color {
        if count == 0 { return .red }
        if threshold > 0 && count < threshold { return .orange }
        return .green
    }

    var body: some View {
        HStack(spacing: 3) {
            Text(label.isEmpty ? "\(count)" : "\(count) \(label)")
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(textColor)
                .lineLimit(1)
        }
    }
}

// MARK: - Lock Screen / Banner View

@available(iOS 18.0, *)
private struct DockLiveActivityView: View {
    let attributes: DockActivityAttributes
    let state: DockActivityAttributes.ContentState
    let isStale: Bool

    @Environment(\.activityFamily) private var activityFamily

    @AppStorage(BikeDataFilter.userDefaultsKey, store: BikeDataFilter.userDefaultsStore)
    private var bikeDataFilterRawValue: String = BikeDataFilter.both.rawValue

    @AppStorage(AlternativeDockSettings.minSpacesKey, store: AlternativeDockSettings.userDefaultsStore)
    private var minSpaces: Int = AlternativeDockSettings.defaultMinSpaces

    @AppStorage(AlternativeDockSettings.minBikesKey, store: AlternativeDockSettings.userDefaultsStore)
    private var minBikes: Int = AlternativeDockSettings.defaultMinBikes

    @AppStorage(AlternativeDockSettings.minEBikesKey, store: AlternativeDockSettings.userDefaultsStore)
    private var minEBikes: Int = AlternativeDockSettings.defaultMinEBikes

    private var bikeDataFilter: BikeDataFilter {
        BikeDataFilter(rawValue: bikeDataFilterRawValue) ?? .both
    }

    private var filteredCounts: BikeAvailabilityCounts {
        bikeDataFilter.filteredCounts(
            standardBikes: state.standardBikes,
            eBikes: state.eBikes,
            emptySpaces: state.emptySpaces
        )
    }

    private let standardBikeColor = Color(red: 236/255, green: 0/255, blue: 0/255)
    private let eBikeColor = Color(red: 12/255, green: 17/255, blue: 177/255)
    private let emptySpaceColor = Color(red: 117/255, green: 117/255, blue: 117/255)

    var body: some View {
        Group {
            // .small = Apple Watch Smart Stack (iOS 18+ / watchOS 11+)
            // .medium = iOS Lock Screen (default behaviour)
            if #available(iOS 18.0, watchOS 11.0, *), activityFamily == .small {
                WatchLiveActivityView(attributes: attributes, state: state, isStale: isStale)
                    .activityBackgroundTint(Color.black)
            } else {
                lockScreenContent
                    // Keep the card and its text in the same appearance on the Lock Screen.
                    .environment(\.colorScheme, .dark)
                    .activityBackgroundTint(.black)
                    .activitySystemActionForegroundColor(.white)
                    .widgetURL(lockScreenDetailURL)
            }
        }
        .overlay(alignment: .topTrailing) {
            if isStale && activityFamily == .small && journeyMetric == nil {
                Label("Updating…", systemImage: "clock.arrow.circlepath")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.orange)
                    .padding(7)
                    .accessibilityLabel("Dock availability is updating")
            }
        }
    }

    private var lockScreenAlternatives: [DockActivityAttributes.AlternativeDock] {
        Array(state.alternatives.prefix(3))
    }

    private var journeySummary: JourneyAvailabilitySummary? {
        guard let metric = JourneyAvailabilityMetric.journeyMetric(
            attributes: attributes,
            state: state,
            bikeDataFilter: bikeDataFilter
        ) else {
            return nil
        }
        return JourneyAvailabilitySummary(
            metric: metric,
            counts: filteredCounts,
            minBikes: minBikes,
            minEBikes: minEBikes,
            minSpaces: minSpaces
        )
    }

    private var journeyMetric: JourneyAvailabilityMetric? {
        JourneyAvailabilityMetric.journeyMetric(
            attributes: attributes,
            state: state,
            bikeDataFilter: bikeDataFilter
        )
    }

    private var lockScreenDetailURL: URL? {
        URL(string: "myborisbikes://journeys")
    }

    private func journeySummary(for alternative: DockActivityAttributes.AlternativeDock) -> JourneyAvailabilitySummary? {
        guard let journeyMetric else { return nil }
        let counts = bikeDataFilter.filteredCounts(
            standardBikes: alternative.standardBikes,
            eBikes: alternative.eBikes,
            emptySpaces: alternative.emptySpaces
        )
        return JourneyAvailabilitySummary(
            metric: journeyMetric,
            counts: counts,
            minBikes: minBikes,
            minEBikes: minEBikes,
            minSpaces: minSpaces
        )
    }

    @ViewBuilder
    private var lockScreenContent: some View {
        VStack(spacing: 0) {
            // Leave room for the full footer within the Lock Screen's 160-point height limit.
            VStack(alignment: .leading, spacing: 4) {
                // Primary dock row
                if let journeySummary, let journeyMetric {
                    JourneyActivityCard(dockName: displayTitle(attributes: attributes, state: state),
                        availability: JourneyAvailability(standardBikes: state.standardBikes, eBikes: state.eBikes,
                            spaces: state.emptySpaces,
                            updatedAt: Date(timeIntervalSince1970: Double(state.availabilityUpdatedAtEpochSeconds ?? 0))),
                        metric: JourneyMetric(rawValue: journeyMetric.queryValue) ?? .bikes,
                        threshold: journeySummary.threshold, progress: state.journeyProgress, isStale: isStale, compact: true,
                        destination: journeyMetric.queryValue == "spaces" ? nil : LiveActivityDockNames.destination(state.destinationAvailability, officialName: attributes.destinationDockName))
                } else {
                    HStack(spacing: 14) {
                        WidgetDonutChart(
                            standardBikes: state.standardBikes,
                            eBikes: state.eBikes,
                            emptySpaces: state.emptySpaces,
                            size: 36,
                            strokeWidth: 8,
                            centerText: extractInitials(from: displayTitle(attributes: attributes, state: state))
                        )
                        .padding(4) // Include the chart's outward stroke in its layout size.
                        .fixedSize()

                        VStack(alignment: .leading, spacing: 4) {
                            Text(displayTitle(attributes: attributes, state: state))
                                .font(.system(size: 16, weight: .semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)

                            HStack(spacing: 10) {
                                if bikeDataFilter.showsStandardBikes {
                                    LiveActivityLegendItem(
                                        color: standardBikeColor,
                                        count: filteredCounts.standardBikes,
                                        label: filteredCounts.standardBikes == 1 ? "bike" : "bikes",
                                        threshold: minBikes
                                    )
                                }
                                if bikeDataFilter.showsEBikes {
                                    LiveActivityLegendItem(
                                        color: eBikeColor,
                                        count: filteredCounts.eBikes,
                                        label: filteredCounts.eBikes == 1 ? "e-bike" : "e-bikes",
                                        threshold: minEBikes
                                    )
                                }
                                LiveActivityLegendItem(
                                    color: emptySpaceColor,
                                    count: filteredCounts.emptySpaces,
                                    label: filteredCounts.emptySpaces == 1 ? "space" : "spaces",
                                    threshold: minSpaces
                                )
                            }
                        }

                        Spacer()
                    }
                }

                // Nearby alternatives: donut + name + vertical counts
                if !lockScreenAlternatives.isEmpty {
                    Divider()
                    HStack(spacing: 8) {
                        ForEach(lockScreenAlternatives, id: \.stableIdentifier) { alt in
                            let altFiltered = bikeDataFilter.filteredCounts(
                                standardBikes: alt.standardBikes,
                                eBikes: alt.eBikes,
                                emptySpaces: alt.emptySpaces
                            )
                            if let summary = journeySummary(for: alt) {
                                AlternativeJourneyDockRow(
                                    alternative: alt,
                                    summary: summary
                                )
                                .frame(maxWidth: .infinity, alignment: .leading)
                            } else {
                                HStack(spacing: 6) {
                                    WidgetDonutChart(
                                        standardBikes: alt.standardBikes,
                                        eBikes: alt.eBikes,
                                        emptySpaces: alt.emptySpaces,
                                        size: 30,
                                        strokeWidth: 5,
                                        centerText: extractInitials(from: alt.displayName)
                                    )
                                    .fixedSize()

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(alt.displayName)
                                        .font(.system(size: 11, weight: .semibold))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.8)
                                    if bikeDataFilter.showsStandardBikes {
                                        LiveActivityLegendItem(
                                            color: standardBikeColor,
                                            count: altFiltered.standardBikes,
                                            label: altFiltered.standardBikes == 1 ? "bike" : "bikes",
                                            threshold: minBikes
                                        )
                                    }
                                    if bikeDataFilter.showsEBikes {
                                        LiveActivityLegendItem(
                                            color: eBikeColor,
                                            count: altFiltered.eBikes,
                                            label: altFiltered.eBikes == 1 ? "e-bike" : "e-bikes",
                                            threshold: minEBikes
                                        )
                                    }
                                    LiveActivityLegendItem(
                                        color: emptySpaceColor,
                                        count: altFiltered.emptySpaces,
                                        label: altFiltered.emptySpaces == 1 ? "space" : "spaces",
                                        threshold: minSpaces
                                    )
                                }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)

            HStack(spacing: 8) {
                DockUpdatedLabel(timestamp: state.availabilityUpdatedAtEpochSeconds)
                if isStale {
                    Label("Updating…", systemImage: "clock.arrow.circlepath")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .accessibilityLabel("Dock availability is updating")
                }
            }
            .lineLimit(1)
            .padding(.bottom, 2)

            Text("Tap to manage")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.9)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity)
                .background(standardBikeColor)
        }
        // Keep the compact card, alternatives and footer within the system's 160pt limit.
        .dynamicTypeSize(...DynamicTypeSize.large)
    }
}

// MARK: - Primary Display Number Views

private struct PrimaryDisplayText: View {
    let attributes: DockActivityAttributes
    let state: DockActivityAttributes.ContentState
    let fontSize: CGFloat
    let fontWeight: Font.Weight
    var isStale = false

    @AppStorage(LiveActivityPrimaryDisplay.userDefaultsKey, store: LiveActivityPrimaryDisplay.userDefaultsStore)
    private var globalPrimaryDisplayRawValue: String = LiveActivityPrimaryDisplay.bikes.rawValue

    @AppStorage(AlternativeDockSettings.minSpacesKey, store: AlternativeDockSettings.userDefaultsStore)
    private var minSpaces: Int = AlternativeDockSettings.defaultMinSpaces

    @AppStorage(AlternativeDockSettings.minBikesKey, store: AlternativeDockSettings.userDefaultsStore)
    private var minBikes: Int = AlternativeDockSettings.defaultMinBikes

    @AppStorage(AlternativeDockSettings.minEBikesKey, store: AlternativeDockSettings.userDefaultsStore)
    private var minEBikes: Int = AlternativeDockSettings.defaultMinEBikes

    private var primaryDisplay: LiveActivityPrimaryDisplay {
        if let rawValue = state.primaryDisplay,
           let display = LiveActivityPrimaryDisplay(rawValue: rawValue) {
            return display
        }
        // Check for per-dock override first, then fall back to global setting
        if let override = LiveActivityDockSettings.getPrimaryDisplay(for: displayDockId(attributes: attributes, state: state)) {
            return override
        }
        return LiveActivityPrimaryDisplay(rawValue: globalPrimaryDisplayRawValue) ?? .bikes
    }

    private var currentValue: Int {
        if state.primaryDisplay == "allBikes" {
            return state.standardBikes + state.eBikes
        }
        return primaryDisplay.primaryValue(standardBikes: state.standardBikes, eBikes: state.eBikes, emptySpaces: state.emptySpaces)
    }

    private var threshold: Int {
        if state.primaryDisplay == "allBikes" {
            return minBikes + minEBikes
        }
        switch primaryDisplay {
        case .bikes:
            return minBikes
        case .eBikes:
            return minEBikes
        case .spaces:
            return minSpaces
        }
    }

    private var displayColor: Color {
        if isStale {
            return .orange
        }
        if currentValue == 0 {
            return Color.red
        } else if currentValue >= threshold {
            return Color.green
        } else {
            return Color.orange
        }
    }

    var body: some View {
        Text("\(currentValue)")
            .font(.system(size: fontSize, weight: fontWeight))
            .foregroundColor(displayColor)
    }
}

// MARK: - Dynamic Island Views

private struct ExpandedLeadingView: View {
    let attributes: DockActivityAttributes
    let state: DockActivityAttributes.ContentState

    var body: some View {
        WidgetDonutChart(
            standardBikes: state.standardBikes,
            eBikes: state.eBikes,
            emptySpaces: state.emptySpaces,
            size: 32,
            strokeWidth: 7,
            centerText: extractInitials(from: displayTitle(attributes: attributes, state: state))
        )
    }
}

private struct ExpandedBottomView: View {
    let attributes: DockActivityAttributes
    let state: DockActivityAttributes.ContentState

    @AppStorage(BikeDataFilter.userDefaultsKey, store: BikeDataFilter.userDefaultsStore)
    private var bikeDataFilterRawValue: String = BikeDataFilter.both.rawValue

    @AppStorage(AlternativeDockSettings.minSpacesKey, store: AlternativeDockSettings.userDefaultsStore)
    private var minSpaces: Int = AlternativeDockSettings.defaultMinSpaces

    @AppStorage(AlternativeDockSettings.minBikesKey, store: AlternativeDockSettings.userDefaultsStore)
    private var minBikes: Int = AlternativeDockSettings.defaultMinBikes

    @AppStorage(AlternativeDockSettings.minEBikesKey, store: AlternativeDockSettings.userDefaultsStore)
    private var minEBikes: Int = AlternativeDockSettings.defaultMinEBikes

    private var bikeDataFilter: BikeDataFilter {
        BikeDataFilter(rawValue: bikeDataFilterRawValue) ?? .both
    }

    private var filteredCounts: BikeAvailabilityCounts {
        bikeDataFilter.filteredCounts(
            standardBikes: state.standardBikes,
            eBikes: state.eBikes,
            emptySpaces: state.emptySpaces
        )
    }

    private let standardBikeColor = Color(red: 236/255, green: 0/255, blue: 0/255)
    private let eBikeColor = Color(red: 12/255, green: 17/255, blue: 177/255)
    private let emptySpaceColor = Color(red: 117/255, green: 117/255, blue: 117/255)

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            DockUpdatedLabel(timestamp: state.availabilityUpdatedAtEpochSeconds)

            Text(displayTitle(attributes: attributes, state: state))
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)

            HStack(spacing: 10) {
                if bikeDataFilter.showsStandardBikes {
                    LiveActivityLegendItem(
                        color: standardBikeColor,
                        count: filteredCounts.standardBikes,
                        label: filteredCounts.standardBikes == 1 ? "bike" : "bikes",
                        threshold: minBikes
                    )
                }
                if bikeDataFilter.showsEBikes {
                    LiveActivityLegendItem(
                        color: eBikeColor,
                        count: filteredCounts.eBikes,
                        label: filteredCounts.eBikes == 1 ? "e-bike" : "e-bikes",
                        threshold: minEBikes
                    )
                }
                LiveActivityLegendItem(
                    color: emptySpaceColor,
                    count: filteredCounts.emptySpaces,
                    label: filteredCounts.emptySpaces == 1 ? "space" : "spaces",
                    threshold: minSpaces
                )
            }
        }
    }
}

private struct CompactDonutView: View {
    let attributes: DockActivityAttributes
    let state: DockActivityAttributes.ContentState

    var body: some View {
        WidgetDonutChart(
            standardBikes: state.standardBikes,
            eBikes: state.eBikes,
            emptySpaces: state.emptySpaces,
            size: 22,
            strokeWidth: 4.5,
            centerText: extractInitials(from: displayTitle(attributes: attributes, state: state))
        )
        .padding(3)
    }
}

private struct ReturnJourneyCard: View {
    let offer: ReturnJourneyOffer

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Arrived at \(LiveActivityDockNames.alias(for: offer.pickup.id, fallback: nil) ?? offer.pickup.name)")
                .font(.headline)
                .lineLimit(2)
            HStack {
                if offer.expiresAt > Date() {
                    Link(destination: URL(string: "myborisbikes://return-journey")!.appendingPathComponent(offer.activityID)) {
                        Text("Start return journey")
                            .font(.subheadline.bold())
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .foregroundStyle(.white)
                            .background(Color(red: 0.77, green: 0, blue: 0), in: Capsule())
                    }
                    .accessibilityHint("Ride back to \(offer.destination.name)")
                }
                Spacer()
                Button(intent: CloseReturnJourneyIntent(activityID: offer.activityID)) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close journey")
            }
        }
    }
}

// MARK: - Live Activity Widget

@available(iOS 18.0, *)
struct BikeSpot_London_WidgetLiveActivity: Widget {
    private var appLaunchURL: URL? {
        URL(string: "myborisbikes://journeys")
    }

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DockActivityAttributes.self) { context in
            if let offer = context.state.returnOffer ?? ReturnJourneyOffer.current(for: context.activityID) {
                ReturnJourneyCard(offer: offer)
                    .padding()
                    .foregroundStyle(.white)
                    .activityBackgroundTint(.black)
            } else {
                DockLiveActivityView(attributes: context.attributes, state: context.state, isStale: context.isStale)
                    .activitySystemActionForegroundColor(Color.primary)
            }
        } dynamicIsland: { context in
            let offer = context.state.returnOffer ?? ReturnJourneyOffer.current(for: context.activityID)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    if offer == nil { ExpandedLeadingView(attributes: context.attributes, state: context.state) }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if offer == nil {
                        PrimaryDisplayText(
                            attributes: context.attributes,
                            state: context.state,
                            fontSize: 20,
                            fontWeight: .bold,
                            isStale: context.isStale
                        )
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if let offer {
                        ReturnJourneyCard(offer: offer)
                    } else {
                        HStack(spacing: 12) {
                            ExpandedBottomView(attributes: context.attributes, state: context.state)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            if activeJourneyPhase(attributes: context.attributes, state: context.state) == "start",
                               let destination = LiveActivityDockNames.destination(context.state.destinationAvailability, officialName: context.attributes.destinationDockName) {
                                JourneyDestinationSummary(destination: destination, isStale: context.isStale)
                                    .frame(maxWidth: .infinity, alignment: .trailing)
                            }
                        }
                    }
                }
            } compactLeading: {
                if offer != nil {
                    Image(systemName: "checkmark")
                } else {
                    CompactDonutView(attributes: context.attributes, state: context.state)
                }
            } compactTrailing: {
                if offer != nil {
                    Image(systemName: "bicycle")
                } else {
                    PrimaryDisplayText(attributes: context.attributes, state: context.state,
                                       fontSize: 14, fontWeight: .bold, isStale: context.isStale)
                }
            } minimal: {
                if offer != nil {
                    Image(systemName: "checkmark")
                } else {
                    PrimaryDisplayText(attributes: context.attributes, state: context.state,
                                       fontSize: 12, fontWeight: .bold, isStale: context.isStale)
                }
            }
            .widgetURL(appLaunchURL)
        }
        .supplementalActivityFamilies([.small])
    }
}

// MARK: - Previews

extension DockActivityAttributes {
    fileprivate static var preview: DockActivityAttributes {
        DockActivityAttributes(
            dockId: "BikePoints_1",
            dockName: "Hyde Park Corner, Hyde Park",
            alias: "Hyde Park"
        )
    }
}

extension DockActivityAttributes.ContentState {
    fileprivate static var sample: DockActivityAttributes.ContentState {
        DockActivityAttributes.ContentState(
            standardBikes: 5,
            eBikes: 3,
            emptySpaces: 12,
            alternatives: [
                DockActivityAttributes.AlternativeDock(name: "Warwick Row", standardBikes: 2, eBikes: 1, emptySpaces: 7),
                DockActivityAttributes.AlternativeDock(name: "Victoria Station", standardBikes: 0, eBikes: 3, emptySpaces: 14),
                DockActivityAttributes.AlternativeDock(name: "Eccleston Square", standardBikes: 4, eBikes: 0, emptySpaces: 4),
            ]
        )
    }

    fileprivate static var lowBikes: DockActivityAttributes.ContentState {
        DockActivityAttributes.ContentState(
            standardBikes: 1,
            eBikes: 0,
            emptySpaces: 19
        )
    }
}

#Preview("Notification", as: .content, using: DockActivityAttributes.preview) {
    BikeSpot_London_WidgetLiveActivity()
} contentStates: {
    DockActivityAttributes.ContentState.sample
    DockActivityAttributes.ContentState.lowBikes
}

#Preview("Journey · collection", as: .content, using: DockActivityAttributes.preview) {
    BikeSpot_London_WidgetLiveActivity()
} contentStates: {
    DockActivityAttributes.ContentState(standardBikes: 6, eBikes: 4, emptySpaces: 12,
        alternatives: DockActivityAttributes.ContentState.sample.alternatives,
        activeJourneyPhase: "start", primaryDisplay: "allBikes",
        availabilityUpdatedAtEpochSeconds: Int(Date().timeIntervalSince1970),
        destinationAvailability: JourneyDestinationAvailability(id: "BikePoints_2", name: "Victoria Station",
            spaces: 8, updatedAtEpochSeconds: Date().timeIntervalSince1970))
}
