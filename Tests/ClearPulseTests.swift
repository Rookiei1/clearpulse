import XCTest
@testable import ClearPulse

final class ClearPulseTests: XCTestCase {

    func testSleepNightNormalizesOverlapsAndComputesEfficiency() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        let wakeDate = cal.date(from: DateComponents(year: 2026, month: 12, day: 17))!
        let bedStart = cal.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 23, minute: 0))!

        let segments: [SleepStageSegment] = [
            // In-bed covers full 8 hours (480 min)
            SleepStageSegment(stage: .inBed, startDate: bedStart, endDate: bedStart.addingTimeInterval(480 * 60)),
            // Core 0..180 min
            SleepStageSegment(stage: .core, startDate: bedStart, endDate: bedStart.addingTimeInterval(180 * 60)),
            // Overlapping deep 60..120 min (must win over core, not double-count!)
            SleepStageSegment(stage: .deep, startDate: bedStart.addingTimeInterval(60 * 60), endDate: bedStart.addingTimeInterval(120 * 60)),
            // REM 180..300 min (120 min)
            SleepStageSegment(stage: .rem, startDate: bedStart.addingTimeInterval(180 * 60), endDate: bedStart.addingTimeInterval(300 * 60)),
            // Awake 300..330 min (30 min)
            SleepStageSegment(stage: .awake, startDate: bedStart.addingTimeInterval(300 * 60), endDate: bedStart.addingTimeInterval(330 * 60)),
            // Core 330..450 min (120 min)
            SleepStageSegment(stage: .core, startDate: bedStart.addingTimeInterval(330 * 60), endDate: bedStart.addingTimeInterval(450 * 60))
        ]

        let night = HealthAnalyticsEngine.buildSleepNight(from: segments, wakeDate: wakeDate, calendar: cal)
        XCTAssertEqual(night.deepMinutes, 60, accuracy: 0.1)
        XCTAssertEqual(night.coreMinutes, 240, accuracy: 0.1)
        XCTAssertEqual(night.remMinutes, 120, accuracy: 0.1)
        XCTAssertEqual(night.awakeMinutes, 30, accuracy: 0.1)
        XCTAssertEqual(night.totalAsleepMinutes, 420, accuracy: 0.1)
        XCTAssertEqual(night.efficiencyPercent, 420.0 / 480.0 * 100.0, accuracy: 0.2)
    }

    func testHeartRateZonesAndPaceCalculation() {
        let samples = [
            HeartRatePoint(offsetSeconds: 0, bpm: 105),   // Z1 (<114)
            HeartRatePoint(offsetSeconds: 60, bpm: 125),  // Z2 (114-133)
            HeartRatePoint(offsetSeconds: 120, bpm: 145), // Z3 (133-152)
            HeartRatePoint(offsetSeconds: 180, bpm: 162), // Z4 (152-171)
            HeartRatePoint(offsetSeconds: 240, bpm: 176)  // Z5 (>=171)
        ]
        let zones = HealthAnalyticsEngine.computeHeartRateZones(samples: samples, estimatedMaxHR: 190)
        XCTAssertEqual(zones.count, 5)
        let ratioSum = zones.reduce(0.0) { $0 + $1.ratio }
        XCTAssertEqual(ratioSum, 1.0, accuracy: 0.001)
        XCTAssertTrue(zones.allSatisfy { $0.minutes > 0 })

        let run = WorkoutRecord(
            kind: .running,
            startDate: Date(),
            endDate: Date().addingTimeInterval(1500),
            durationSeconds: 1500,
            activeEnergyKcal: 300,
            distanceKm: 5.0
        )
        XCTAssertEqual(run.formattedPace, "5'00\"/km")
    }

    func testReadinessIsHonestNilWhenInsufficientData() {
        let report = HealthAnalyticsEngine.analyze(
            todayActivity: DailyActivitySummary(date: Date()),
            recentActivities: [],
            lastSleep: nil,
            recentSleeps: [],
            todayRecovery: nil,
            recentRecoveries: [],
            workouts: [],
            guidedSessions: [],
            goals: UserGoals(),
            latestCheckIn: nil
        )
        XCTAssertNil(report.score)
        XCTAssertEqual(report.level, .collecting)
        XCTAssertFalse(report.insights.isEmpty)
    }

    func testPushUpsAndSquatsAnalyticsAndPRTracking() {
        let now = Date()
        let pushSession1 = GuidedWorkoutSession(
            mode: .pushUps,
            startDate: now.addingTimeInterval(-3600),
            endDate: now.addingTimeInterval(-3000),
            durationSeconds: 600,
            sets: [
                ExerciseSetRecord(setNumber: 1, reps: 25, durationSeconds: 50),
                ExerciseSetRecord(setNumber: 2, reps: 20, durationSeconds: 45)
            ],
            sourceDevice: .appleWatch
        )
        let squatSession = GuidedWorkoutSession(
            mode: .squats,
            startDate: now.addingTimeInterval(-1800),
            endDate: now.addingTimeInterval(-1200),
            durationSeconds: 600,
            sets: [
                ExerciseSetRecord(setNumber: 1, reps: 30, durationSeconds: 55, weightKg: 10),
                ExerciseSetRecord(setNumber: 2, reps: 28, durationSeconds: 52, weightKg: 10)
            ],
            sourceDevice: .appleWatch
        )

        XCTAssertEqual(pushSession1.totalReps, 45)
        XCTAssertEqual(pushSession1.bestSetReps, 25)
        XCTAssertEqual(squatSession.totalReps, 58)
        XCTAssertEqual(squatSession.bestSetReps, 30)
        XCTAssertGreaterThan(squatSession.estimatedKcal, 20)

        let dataset = SampleDataProvider.makeDataset(referenceDate: now)
        let report = HealthAnalyticsEngine.analyze(
            todayActivity: dataset.activities.last!,
            recentActivities: dataset.activities,
            lastSleep: dataset.sleeps.last,
            recentSleeps: dataset.sleeps,
            todayRecovery: dataset.recoveries.last,
            recentRecoveries: dataset.recoveries,
            workouts: dataset.workouts,
            guidedSessions: [pushSession1, squatSession],
            goals: UserGoals(),
            latestCheckIn: WatchCheckIn(feeling: .energized, timestamp: now, source: .appleWatch),
            rangeDays: 7,
            now: now
        )

        XCTAssertNotNil(report.score)
        XCTAssertLessThanOrEqual(report.insights.count, 3)
        let pushStat = report.featuredModeStats.first(where: { $0.mode == .pushUps })
        let squatStat = report.featuredModeStats.first(where: { $0.mode == .squats })
        XCTAssertEqual(pushStat?.totalReps, 45)
        XCTAssertEqual(pushStat?.bestSetReps, 25)
        XCTAssertEqual(squatStat?.totalReps, 58)
        XCTAssertEqual(squatStat?.bestSetReps, 30)
    }

    func testWatchBridgeMessageRoundTripEncoding() {
        let payload = WatchSyncPayload(
            readinessScore: 86,
            readinessLevel: "状态充沛",
            headline: "恢复良好",
            steps: 8500,
            stepsGoal: 8000,
            activeKcal: 480,
            activeKcalGoal: 450,
            exerciseMinutes: 40,
            exerciseMinutesGoal: 30,
            sleepMinutes: 460,
            sleepTargetMinutes: 450,
            deepMinutes: 98,
            remMinutes: 105,
            sleepEfficiency: 93,
            restingHeartRate: 56,
            hrvSDNN: 64,
            latestHeartRate: 68,
            waterCups: 5,
            waterGoal: 8,
            todayPushUps: 80,
            todaySquats: 72,
            latestWorkoutTitle: "俯卧撑",
            latestWorkoutSubtitle: "4 组 · 共 80 次",
            latestFeeling: .energized
        )

        let messages: [WatchBridgeMessage] = [
            .syncSummary(payload),
            .requestRefresh,
            .submitCheckIn(WatchCheckIn(feeling: .steady, source: .appleWatch)),
            .logWaterDelta(1),
            .liveWorkoutUpdate(LiveWorkoutState(
                sessionId: UUID(),
                mode: .squats,
                sourceDevice: .appleWatch,
                startedAt: Date(),
                currentSetNumber: 2,
                currentReps: 15,
                completedReps: 25,
                completedSets: 1,
                isResting: false,
                restRemainingSeconds: 0
            )),
            .phoneNudge("起来动一动")
        ]

        for msg in messages {
            guard let dict = msg.encodedDictionary(),
                  let decoded = WatchBridgeMessage.decode(from: dict) else {
                XCTFail("Failed round-trip encoding for \(msg)")
                continue
            }
            XCTAssertNotNil(decoded)
        }
    }

    func testLocalDataStorePersistsAndReloadsGuidedSessions() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ClearPulseTest-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let store = LocalDataStore(inMemory: false, directoryURL: tmp)
        var state = store.load()
        state.goals.dailySteps = 10000
        state.guidedSessions.append(GuidedWorkoutSession(
            mode: .pushUps,
            startDate: Date().addingTimeInterval(-300),
            endDate: Date(),
            durationSeconds: 300,
            sets: [ExerciseSetRecord(setNumber: 1, reps: 30, durationSeconds: 60)],
            sourceDevice: .iPhone
        ))
        store.save(state)

        let reloaded = LocalDataStore(inMemory: false, directoryURL: tmp).load()
        XCTAssertEqual(reloaded.goals.dailySteps, 10000)
        XCTAssertEqual(reloaded.guidedSessions.count, 1)
        XCTAssertEqual(reloaded.guidedSessions.first?.totalReps, 30)
    }

    func testSampleDatasetProvidesComplete30DayCoverage() {
        let ds = SampleDataProvider.makeDataset()
        XCTAssertEqual(ds.activities.count, 30)
        XCTAssertEqual(ds.sleeps.count, 30)
        XCTAssertEqual(ds.recoveries.count, 30)
        XCTAssertFalse(ds.workouts.isEmpty)
        XCTAssertTrue(ds.guidedSessions.contains(where: { $0.mode == .pushUps }))
        XCTAssertTrue(ds.guidedSessions.contains(where: { $0.mode == .squats }))
    }

    func testNavigationDirectionInferenceAndPayloadRoundTrip() {
        XCTAssertEqual(NavigationTurnDirection.infer(from: "前方 120 米右转进入深南大道"), .right)
        XCTAssertEqual(NavigationTurnDirection.infer(from: "向左前方进入中山东一路"), .slightLeft)
        XCTAssertEqual(NavigationTurnDirection.infer(from: "前方路口掉头"), .uTurn)
        XCTAssertEqual(NavigationTurnDirection.infer(from: "到达目的地"), .arrive)
        XCTAssertEqual(WatchNavigationPayload.formatMeters(180), "180 米")
        XCTAssertEqual(WatchNavigationPayload.formatMeters(1450), "1.5 公里")
        XCTAssertEqual(WatchNavigationPayload.formatETA(900), "15 分钟")

        let navPayload = WatchNavigationPayload(
            isActive: true,
            destinationName: "滨江慢跑公园",
            travelMode: .walking,
            direction: .right,
            instruction: "前方 180 米右转",
            distanceToNextTurnMeters: 180,
            remainingDistanceMeters: 1350,
            remainingSeconds: 960,
            bearingDegrees: 84,
            currentLocation: NavCoord(lat: 31.2304, lon: 121.4737),
            destinationLocation: NavCoord(lat: 31.2382, lon: 121.4820),
            routePoints: [NavCoord(lat: 31.2304, lon: 121.4737), NavCoord(lat: 31.2382, lon: 121.4820)],
            stepIndex: 0,
            totalSteps: 3
        )
        let msg = WatchBridgeMessage.navigationUpdate(navPayload)
        guard let dict = msg.encodedDictionary(),
              let decoded = WatchBridgeMessage.decode(from: dict),
              case .navigationUpdate(let restored) = decoded else {
            XCTFail("Navigation payload round-trip failed")
            return
        }
        XCTAssertEqual(restored.destinationName, "滨江慢跑公园")
        XCTAssertEqual(restored.direction, .right)
        XCTAssertEqual(restored.routePoints.count, 2)
    }

    func testPrecisionPreDisconnectFixSelection() {
        let dropTime = Date()
        let samples = [
            PrecisionFixSample(timestamp: dropTime.addingTimeInterval(-25), latitude: 31.20, longitude: 121.40, horizontalAccuracy: 5.0),
            PrecisionFixSample(timestamp: dropTime.addingTimeInterval(-3.0), latitude: 31.2361, longitude: 121.4790, horizontalAccuracy: 18.0),
            PrecisionFixSample(timestamp: dropTime.addingTimeInterval(-0.9), latitude: 31.2368, longitude: 121.4795, horizontalAccuracy: 3.6, altitude: 16.0, floorLevel: 3),
            PrecisionFixSample(timestamp: dropTime.addingTimeInterval(-0.2), latitude: 31.2370, longitude: 121.4799, horizontalAccuracy: 22.0)
        ]

        let best = PrecisionFixSample.selectBestPreDisconnect(from: samples, disconnectTime: dropTime)
        XCTAssertNotNil(best)
        XCTAssertEqual(best?.horizontalAccuracy ?? 99, 3.6, accuracy: 0.01)
        XCTAssertEqual(best?.floorLevel, 3)

        let pin = WatchDisconnectPin(
            disconnectedAt: dropTime,
            locationCapturedAt: best!.timestamp,
            latitude: best!.latitude,
            longitude: best!.longitude,
            horizontalAccuracyMeters: best!.horizontalAccuracy,
            floorLevel: best!.floorLevel
        )
        XCTAssertTrue(pin.precisionBadge.contains("极精准"))
        XCTAssertEqual(pin.floorLabel, "3 楼")
        XCTAssertTrue(pin.captureTimingLabel.contains("断连前"))
    }

    func testWatchPetProgressionAndBridgeRoundTrip() {
        let now = Date()
        var pet = WatchPetState(species: .orangeCat, name: "橘子", hunger: 55, happiness: 60, energy: 70, level: 1, xp: 85, lastUpdatedAt: now)
        pet = pet.applying(.eat, at: now)
        XCTAssertEqual(pet.level, 2) // 85 + 18 = 103 -> lv 2, xp 3
        XCTAssertEqual(pet.xp, 3)
        XCTAssertEqual(pet.hunger, 81, accuracy: 0.1)

        pet = pet.applying(.sleep, at: now.addingTimeInterval(60))
        XCTAssertTrue(pet.isSleeping)

        let cmd = WatchPetCommand(state: pet, action: .summon, summonToWatch: true, foodLabel: "小鱼干")
        let encoded = WatchBridgeMessage.petCommand(cmd).encodedDictionary()
        XCTAssertNotNil(encoded)
        if let decoded = encoded.flatMap(WatchBridgeMessage.decode(from:)),
           case .petCommand(let restored) = decoded {
            XCTAssertTrue(restored.summonToWatch)
            XCTAssertEqual(restored.state.name, "橘子")
            XCTAssertEqual(restored.state.level, 2)
        } else {
            XCTFail("WatchPetCommand round-trip failed")
        }
    }

    func testSilentWatchAlarmNextFireDateAndAckRoundTrip() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        // Saturday 2026-12-19 10:00 -> next weekday alarm at 07:30 must jump to Monday 2026-12-21 07:30
        let saturdayMorning = cal.date(from: DateComponents(year: 2026, month: 12, day: 19, hour: 10, minute: 0))!
        let weekdayAlarm = SilentWatchAlarm(hour: 7, minute: 30, label: "工作日纯震动", isEnabled: true, repeatRule: .weekdays, intensity: .strong)
        let nextFire = weekdayAlarm.nextFireDate(after: saturdayMorning, calendar: cal)
        XCTAssertNotNil(nextFire)
        let comps = cal.dateComponents([.year, .month, .day, .hour, .minute, .weekday], from: nextFire!)
        XCTAssertEqual(comps.day, 21)
        XCTAssertEqual(comps.weekday, 2) // Monday
        XCTAssertEqual(comps.hour, 7)
        XCTAssertEqual(comps.minute, 30)

        let syncMsg = WatchBridgeMessage.alarmSync([weekdayAlarm])
        guard let dict = syncMsg.encodedDictionary(),
              let decoded = WatchBridgeMessage.decode(from: dict),
              case .alarmSync(let restored) = decoded else {
            XCTFail("Alarm sync round-trip failed")
            return
        }
        XCTAssertEqual(restored.count, 1)
        XCTAssertEqual(restored.first?.intensity, .strong)
    }

    func testSilentHapticAudioResourceIsBundled() {
        let url = Bundle.main.url(forResource: "silent_haptic", withExtension: "wav")
        XCTAssertNotNil(url, "silent_haptic.wav must be bundled in ClearPulse.app root for zero-sound vibration notifications")
    }
}
