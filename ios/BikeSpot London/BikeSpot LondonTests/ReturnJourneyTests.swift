import ActivityKit
import Foundation
import Testing
@testable import BikeSpot_London

@MainActor
struct ReturnJourneyTests {
    @Test func confirmedArrivalCanBeClosedOrReversed() async throws {
        let defaults = AppConstants.UserDefaults.sharedDefaults
        let devKey = AppConstants.UserDefaults.liveActivityUseDevAPIKey
        let oldEnvironment = defaults.object(forKey: devKey)
        let recent = defaults.data(forKey: "recentAdHocJourneys")
        let history = defaults.data(forKey: "journeyRunHistory")
        let oldOffer = JourneyStore.defaults.data(forKey: ReturnJourneyOffer.storageKey)
        defaults.set(true, forKey: devKey)
        defer {
            defaults.set(recent, forKey: "recentAdHocJourneys")
            defaults.set(history, forKey: "journeyRunHistory")
            defaults.set(oldEnvironment, forKey: devKey)
            JourneyStore.defaults.set(oldOffer, forKey: ReturnJourneyOffer.storageKey)
        }
        let service = LiveActivityService.shared
        let origin = ScheduledJourneyDock(id: "test-origin", name: "Origin", latitude: 51.50, longitude: -0.12)
        let dock = DockArrivalMonitoringService.MonitoredDock(dockId: "test-arrival", dockName: "Arrival",
                                                              latitude: 51.51, longitude: -0.14)
        enum Action { case expire, close, start }
        for action in [Action.expire, .close, .start] {
            let id = UUID().uuidString
            let attributes = DockActivityAttributes(dockId: origin.id, dockName: origin.name, alias: nil,
                scheduledJourneyPhase: "start", adHocJourneyId: id, latitude: origin.latitude, longitude: origin.longitude)
            let state = DockActivityAttributes.ContentState(standardBikes: 2, eBikes: 1, emptySpaces: 5,
                activeDockId: dock.dockId, activeDockName: dock.dockName, activeJourneyPhase: "end")
            let activity = try Activity.request(attributes: attributes, content: .init(state: state, staleDate: nil))
            let now = action == .expire ? Date().addingTimeInterval(-1801) : Date()
            let offer = try #require(service.returnOffer(for: dock, scheduledID: nil, adHocID: id, arrivedAt: now))
            #expect(offer.destination == origin)
            #expect(offer.pickup.id == dock.dockId)
            #expect(offer.expiresAt == now.addingTimeInterval(1800))
            await service.showReturnOffer(offer)
            #expect(!service.isActivityActive(for: dock.dockId))
            switch action {
            case .expire:
                #expect(!(await service.startReturn(activityID: activity.id)))
                for _ in 0..<40 where Activity<DockActivityAttributes>.activities.contains(where: { $0.id == activity.id }) {
                    try await Task.sleep(for: .milliseconds(50))
                }
                #expect(!Activity<DockActivityAttributes>.activities.contains(where: { $0.id == activity.id }))
            case .close:
                #expect(ReturnJourneyOffer.current(for: activity.id) == offer)
                // ActivityKit delivers the updated content to other handles asynchronously.
                for _ in 0..<40 where activity.content.state.returnOffer != offer {
                    try await Task.sleep(for: .milliseconds(50))
                }
                #expect(activity.content.state.returnOffer == offer)
                _ = try await CloseReturnJourneyIntent(activityID: activity.id).perform()
                #expect(!(await service.startReturn(activityID: activity.id)))
            case .start:
                #expect(await service.startReturn(activityID: activity.id))
                let reversed = try #require(AdHocJourneyService.shared.recentJourneys.first)
                #expect(reversed.startDock == offer.pickup)
                #expect(reversed.endDock == origin)
                #expect(reversed.activePhase == .start)
                #expect(!(await service.startReturn(activityID: activity.id)))
                await AdHocJourneyService.shared.stop(reversed)
            }
        }
    }
}
