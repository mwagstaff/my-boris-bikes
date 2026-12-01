//
//  LiveActivityModels.swift
//  BikeSpot London
//
//  Shared between the main app and widget extension for Live Activity support
//

import AppIntents
import ActivityKit
import Foundation

/// The time availability was fetched, in the device's current time zone.
enum DockUpdateTime {
    static func string(from date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
}

#if DEBUG
/// Separate activity type so the simulator never registers a real server session or arrival monitor.
struct JourneyDemoAttributes: ActivityAttributes {
    typealias ContentState = DockActivityAttributes.ContentState
}
#endif

/// The phone's saved preferences remain authoritative when a push omits an alias.
/// Decode only the fields needed by the extension, without loading app services.
enum LiveActivityDockNames {
    private struct Preferences: Decodable {
        let aliases: [String: String]
    }

    static func alias(for dockID: String, fallback: String?, defaults: UserDefaults = JourneyStore.defaults) -> String? {
        if let data = defaults.data(forKey: "dockPreferences.v1"),
           let preferences = try? JSONDecoder().decode(Preferences.self, from: data) {
            // An absent entry in a saved snapshot means the alias was removed.
            return preferences.aliases[dockID]?.nilIfBlank
        }
        return fallback?.nilIfBlank
    }

    static func destination(_ destination: JourneyDestinationAvailability?, officialName: String?, defaults: UserDefaults = JourneyStore.defaults) -> JourneyDestinationAvailability? {
        guard var destination else { return nil }
        if let data = defaults.data(forKey: "dockPreferences.v1"),
           let preferences = try? JSONDecoder().decode(Preferences.self, from: data) {
            destination.name = preferences.aliases[destination.id]?.nilIfBlank
                ?? officialName?.nilIfBlank ?? destination.name
        }
        return destination
    }
}

struct ReturnJourneyOffer: Codable, Hashable {
    let activityID: String
    let pickup: ScheduledJourneyDock
    let destination: ScheduledJourneyDock
    let expiresAt: Date

    static let storageKey = "arrivalReturnJourney"
    static func current(for activityID: String) -> Self? {
        let saved = JourneyStore.read(Self.self, key: storageKey)
        return saved?.activityID == activityID ? saved : nil
    }

    @MainActor
    func dismiss() async {
        if let activity = Activity<DockActivityAttributes>.activities.first(where: { $0.id == activityID }) {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        if Self.current(for: activityID) != nil {
            JourneyStore.defaults.removeObject(forKey: Self.storageKey)
        }
    }
}

struct CloseReturnJourneyIntent: LiveActivityIntent {
    static var isDiscoverable: Bool { false }
    static var title: LocalizedStringResource = "Close journey"
    @Parameter(title: "Activity") var activityID: String
    init() {}
    init(activityID: String) { self.activityID = activityID }

    func perform() async throws -> some IntentResult {
        await ReturnJourneyOffer.current(for: activityID)?.dismiss()
        return .result()
    }
}

struct DockActivityAttributes: ActivityAttributes {
    /// Fixed properties set at activity creation
    let dockId: String
    let dockName: String
    let alias: String?
    let scheduledJourneyId: String?
    let scheduledJourneyPhase: String?
    let adHocJourneyId: String?
    let latitude: Double?
    let longitude: Double?
    let destinationDockId: String?
    let destinationDockName: String?
    let destinationLatitude: Double?
    let destinationLongitude: Double?

    init(
        dockId: String,
        dockName: String,
        alias: String?,
        scheduledJourneyId: String? = nil,
        scheduledJourneyPhase: String? = nil,
        adHocJourneyId: String? = nil,
        latitude: Double? = nil,
        longitude: Double? = nil,
        destinationDockId: String? = nil,
        destinationDockName: String? = nil,
        destinationLatitude: Double? = nil,
        destinationLongitude: Double? = nil
    ) {
        self.dockId = dockId
        self.dockName = dockName
        self.alias = alias?.liveActivityDisplayText
        self.scheduledJourneyId = scheduledJourneyId
        self.scheduledJourneyPhase = scheduledJourneyPhase
        self.adHocJourneyId = adHocJourneyId
        self.latitude = latitude
        self.longitude = longitude
        self.destinationDockId = destinationDockId
        self.destinationDockName = destinationDockName
        self.destinationLatitude = destinationLatitude
        self.destinationLongitude = destinationLongitude
    }

    struct ContentState: Codable, Hashable {
        /// Dynamic properties updated via push notification
        let standardBikes: Int
        let eBikes: Int
        let emptySpaces: Int
        /// Nearby favourite docks shown inline on the watch Smart Stack card
        var alternatives: [AlternativeDock]
        /// Mutable dock identity for journey Live Activities. Regular dock activities leave these nil.
        let activeDockId: String?
        let activeDockName: String?
        let activeDockAlias: String?
        let activeJourneyPhase: String?
        let primaryDisplay: String?
        var destinationAvailability: JourneyDestinationAvailability?
        var returnOffer: ReturnJourneyOffer?
        var journeyProgress: JourneyProgress?
        var journeyActivityContext: JourneyActivityContext?
        /// Actual bike collection time, distinct from the pickup activity's start time.
        var rideStartedAtEpochSeconds: Double?
        /// Unix timestamp for the availability snapshot shown in this content state.
        /// Older server payloads omit it, so it remains optional for compatibility.
        let availabilityUpdatedAtEpochSeconds: Int?

        init(
            standardBikes: Int,
            eBikes: Int,
            emptySpaces: Int,
            alternatives: [AlternativeDock] = [],
            activeDockId: String? = nil,
            activeDockName: String? = nil,
            activeDockAlias: String? = nil,
            activeJourneyPhase: String? = nil,
            primaryDisplay: String? = nil,
            availabilityUpdatedAtEpochSeconds: Int? = nil,
            journeyProgress: JourneyProgress? = nil,
            journeyActivityContext: JourneyActivityContext? = nil,
            rideStartedAtEpochSeconds: Double? = nil,
            destinationAvailability: JourneyDestinationAvailability? = nil
        ) {
            self.destinationAvailability = destinationAvailability
            self.standardBikes = standardBikes
            self.eBikes = eBikes
            self.emptySpaces = emptySpaces
            self.alternatives = alternatives
            self.activeDockId = activeDockId
            self.activeDockName = activeDockName
            self.activeDockAlias = activeDockAlias?.liveActivityDisplayText
            self.activeJourneyPhase = activeJourneyPhase
            self.primaryDisplay = primaryDisplay
            self.journeyProgress = journeyProgress
            self.journeyActivityContext = journeyActivityContext
            self.rideStartedAtEpochSeconds = rideStartedAtEpochSeconds
            self.availabilityUpdatedAtEpochSeconds = availabilityUpdatedAtEpochSeconds
        }

        // Custom decoding so push payloads that omit `alternatives` still decode successfully
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            standardBikes = try container.decode(Int.self, forKey: .standardBikes)
            eBikes = try container.decode(Int.self, forKey: .eBikes)
            emptySpaces = try container.decode(Int.self, forKey: .emptySpaces)
            alternatives = try container.decodeIfPresent([AlternativeDock].self, forKey: .alternatives) ?? []
            activeDockId = try container.decodeIfPresent(String.self, forKey: .activeDockId)
            activeDockName = try container.decodeIfPresent(String.self, forKey: .activeDockName)
            activeDockAlias = try container.decodeIfPresent(String.self, forKey: .activeDockAlias)?.liveActivityDisplayText
            activeJourneyPhase = try container.decodeIfPresent(String.self, forKey: .activeJourneyPhase)
            primaryDisplay = try container.decodeIfPresent(String.self, forKey: .primaryDisplay)
            destinationAvailability = try container.decodeIfPresent(JourneyDestinationAvailability.self, forKey: .destinationAvailability)
            returnOffer = try container.decodeIfPresent(ReturnJourneyOffer.self, forKey: .returnOffer)
            journeyProgress = try container.decodeIfPresent(JourneyProgress.self, forKey: .journeyProgress)
            journeyActivityContext = try container.decodeIfPresent(JourneyActivityContext.self, forKey: .journeyActivityContext)
            rideStartedAtEpochSeconds = try container.decodeIfPresent(Double.self, forKey: .rideStartedAtEpochSeconds)
            availabilityUpdatedAtEpochSeconds = try container.decodeIfPresent(
                Int.self,
                forKey: .availabilityUpdatedAtEpochSeconds
            )
        }

        var resolvedDockId: String? {
            activeDockId?.nilIfBlank
        }

        var resolvedDockName: String? {
            activeDockName?.nilIfBlank
        }

        var resolvedAlias: String? {
            activeDockAlias?.nilIfBlank
        }
    }

    /// Compact representation of a nearby alternative dock for the watch Smart Stack
    struct AlternativeDock: Codable, Hashable {
        /// Older activity payloads omit identity and alias; keep decoding them by name.
        let id: String?
        let name: String
        let alias: String?
        let standardBikes: Int
        let eBikes: Int
        let emptySpaces: Int

        init(
            name: String,
            standardBikes: Int,
            eBikes: Int,
            emptySpaces: Int,
            id: String? = nil,
            alias: String? = nil
        ) {
            self.id = id
            self.name = name.liveActivityDisplayText
            self.alias = alias?.liveActivityDisplayText
            self.standardBikes = standardBikes
            self.eBikes = eBikes
            self.emptySpaces = emptySpaces
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.init(
                name: try container.decode(String.self, forKey: .name),
                standardBikes: try container.decode(Int.self, forKey: .standardBikes),
                eBikes: try container.decode(Int.self, forKey: .eBikes),
                emptySpaces: try container.decode(Int.self, forKey: .emptySpaces),
                id: try container.decodeIfPresent(String.self, forKey: .id),
                alias: try container.decodeIfPresent(String.self, forKey: .alias)
            )
        }

        var displayName: String { alias?.nilIfBlank ?? name }
        var stableIdentifier: String { id?.nilIfBlank ?? name }

        var serverPayload: [String: Any] {
            var payload: [String: Any] = [
                "name": name,
                "standardBikes": standardBikes,
                "eBikes": eBikes,
                "emptySpaces": emptySpaces,
            ]
            payload["id"] = id
            payload["alias"] = alias
            return payload
        }
    }
}


private extension String {
    /// The complete name stays in dock preferences. Live Activity content has a 4KB budget.
    var liveActivityDisplayText: String {
        var result = ""
        var byteCount = 0
        for scalar in unicodeScalars {
            let scalarBytes = String(scalar).utf8.count
            guard byteCount + scalarBytes <= 120 else { break }
            result.unicodeScalars.append(scalar)
            byteCount += scalarBytes
        }
        return result
    }

    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
