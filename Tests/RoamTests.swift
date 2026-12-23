import AppKit

@main struct RoamTests {
    @MainActor static func main() {
        let suite = "roam-\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let manager = ReminderManager(defaults: defaults)
        manager.setInterval(30, for: .water)
        manager.setEnabled(true, for: .water)
        manager.deferTrigger(for: .water, by: 1)
        manager.setAway(true)
        manager.setEnabled(true, for: .exercise)
        manager.setInterval(15, for: .exercise)
        manager.resetCountdown(for: .water)
        precondition(ReminderKind.allCases.allSatisfy { manager.remainingSeconds(for: $0) == nil })
        manager.setSleeping(true)
        manager.setAway(false)
        precondition(manager.remainingSeconds(for: .water) == nil)
        manager.setSleeping(false)
        precondition(manager.remainingSeconds(for: .water)! > 1799)
        precondition(manager.remainingSeconds(for: .exercise)! > 899)
        manager.setEnabled(false, for: .exercise)
        manager.setAway(true)
        manager.setAway(false)
        precondition(manager.remainingSeconds(for: .exercise) == nil)
        manager.stop()
        let monitor = IdleMonitor(defaults: defaults)
        monitor.setAway(true)
        precondition(!monitor.preview())
        monitor.setAway(false)
        precondition(monitor.preview())
        monitor.stop()
        var pose = WanderPose(.rest,0)
        for angle in stride(from: -2.0, through: 2.0, by: 0.05) {
            pose.yaw = angle
            precondition(abs(pose.yaw - angle) < 0.00001)
        }
        for gap in [0.0,146,185] {
            let chair = 786+gap+384
            var session = RoamSession()
            session.ask()
            precondition(session.advance(3.3) == nil && session.question == nil && !session.away)
            session.start(.leaving, gap:gap)
            session.ask()
            precondition(session.question == nil && !session.enabled)
            precondition(session.advance(3.3) == nil && session.motion?.action == .wait)
            precondition((5...15).contains(session.motion!.duration))
            session.start(.walk, gap:gap)
            _ = session.advance(1.25)
            let paused = session.position
            session.ask()
            _ = session.advance(2)
            precondition(session.position == paused && session.question != nil)
            _ = session.advance(1.2)
            precondition(session.question == nil && session.time == 1.25)
            _ = session.advance(0.1)
            precondition(session.position != paused)
            for (action, target) in [(RoamAction.water,chair-210), (.exercise,DumbbellFly.rackCenterX), (.window,361)] {
                session.start(action, gap:gap)
                _ = session.advance(30)
                precondition(session.motion?.action == .wait && session.position == target)
            }
            // Task 3: new independent free roam actions (.stretch, .yawn, .peek) pause cleanly when hidden & finish into .wait.
            for act in [RoamAction.stretch, .yawn, .peek] {
                session.start(act, gap:gap)
                precondition(session.away && session.enabled && !session.isTransitioning)
                _ = session.advance(1.5)
                let savedPos = session.position
                let savedTime = session.time
                precondition(session.settle() == nil && session.motion?.action == act && session.position == savedPos && session.time == savedTime)
                _ = session.advance(20)
                precondition(session.motion?.action == .wait && (5...15).contains(session.motion!.duration))
            }
            session.start(.returning, gap:gap)
            _ = session.advance(session.motion!.duration-0.01)
            precondition(session.away && !session.enabled)
            precondition(session.advance(0.02) == .returning && !session.away)
            session.start(.leaving, gap:gap)
            session.start(.bed, gap:gap)
            precondition(session.motion?.target == BedtimeSleep.bedStandX)
            precondition(session.advance(40) == .bed && !session.away)
            // Committed transitions settle immediately when hidden; ordinary free roam pauses in place.
            session.start(.leaving, gap:gap)
            precondition(session.isTransitioning)
            precondition(session.settle() == nil && session.away && session.enabled && session.motion?.action == .wait)
            session.start(.walk, gap:gap)
            _ = session.advance(0.9)
            let walkPos = session.position
            let walkTime = session.time
            session.ask()
            precondition(!session.isTransitioning)
            precondition(session.settle() == nil && session.away && session.question == nil)
            precondition(session.motion?.action == .walk && session.position == walkPos && session.time == walkTime)
            session.start(.water, gap:gap)
            precondition(session.isTransitioning)
            precondition(session.settle() == nil && session.away && session.enabled && session.position == chair - 210)
            session.start(.exercise, gap:gap)
            precondition(session.isTransitioning)
            precondition(session.settle() == nil && session.away && session.enabled && session.position == DumbbellFly.rackCenterX)
            session.start(.returning, gap:gap)
            _ = session.advance(0.4)
            precondition(session.isTransitioning)
            precondition(session.settle() == .returning && !session.away && session.enabled && session.position == nil)
            session.start(.leaving, gap:gap)
            _ = session.settle()
            session.start(.bed, gap:gap)
            _ = session.advance(0.4)
            precondition(session.isTransitioning)
            precondition(session.settle() == .bed && !session.away && session.enabled && session.position == nil)
            for action in RoamAction.allCases {
                for origin in [308.0,345,646.5,850,chair] {
                    let route = RoamMotion(action, from:origin, gap:gap)
                    var last = origin
                    for i in 0...Int(ceil(route.duration*30)) {
                        let t = min(Double(i)/30,route.duration)
                        let x = route.position(at:t)
                        precondition(x.isFinite && abs(x-last)<12 && x >= 290 && x <= chair+1)
                        last=x
                        if case let .standing(p) = route.frame(at:t) {
                            precondition(p.feet.allSatisfy { abs($0) <= WaterBreak.legLength } && p.dip.isFinite)
                        }
                    }
                    if action == .returning { precondition(abs(last-chair)<0.01) }
                }
            }
        }
        let weights = RoamAction.randomWeights
        precondition(weights.reduce(0) { $0 + $1.1 } == 100)
        precondition(weights.map(\.0) == [.walk, .window, .idle, .stretch, .yawn, .peek])
        precondition(weights.map(\.1) == [30, 25, 20, 10, 10, 5])
        precondition(WanderPose(.fullStretch, 1.9).bellyPush > 0.7 && WanderPose(.fullStretch, 1.9).happyEyes > 0.8)
        precondition(WanderPose(.yawn, 2.0).mouthOpen > 0.7 && WanderPose(.yawn, 2.0).coverMouth > 0.7 && WanderPose(.yawn, 4.0).rubEye > 0.7)
        precondition(WanderPose(.peek, 1.2).gaze > 0.8 && WanderPose(.peek, 3.0).tilt > 0.15)
        for previous in [RoamAction.walk, .window, .idle, .stretch, .yawn, .peek] {
            for _ in 0..<200 { precondition(RoamAction.random(excluding:previous) != previous) }
        }
        print("PASS free roam paths, stretch/yawn/peek gestures, weights, handoffs, no repeats, idle suspension and timer reset")
    }
}
