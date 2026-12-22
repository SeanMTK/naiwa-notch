import AppKit

@main
struct MusicTests {
    static func main() throws {
        let now = Date(timeIntervalSince1970: 105)
        let json = """
        {"type":"data","diff":false,"payload":{"bundleIdentifier":"com.netease.163music",
         "title":"雨天","artist":"奶蛙","album":"小屋","playing":true,"durationMicros":210000000,
         "elapsedTimeMicros":20000000,"timestampEpochMicros":100000000,"artworkData":"AQID",
         "supportedCommands":[{"id":1,"enabled":true},{"id":4,"enabled":false},{"id":5,"enabled":true}]}}
        """
        let track = try MusicTrack.remote(Data(json.utf8), now: now)!
        precondition(track.player == .netease && track.artwork == Data([1,2,3]))
        precondition(track.position(at:now) == 25 && track.position(at:now.addingTimeInterval(500)) == 210)
        precondition(track.remoteCommand(.toggle) == 1 && track.remoteCommand(.previous) == 5)
        precondition(!track.supports(.next) && !track.supports(.shuffle) && !track.supports(.seek(12)))
        let advanced = """
        {"bundleIdentifier":"com.tencent.QQMusicMac","title":"A","playing":true,
         "durationMicros":66000000,"shuffleMode":3,"repeatMode":2,
         "supportedCommands":[{"id":6,"enabled":true},{"id":7,"enabled":true},
         {"id":45,"name":"ChangePlaybackPosition","enabled":true}]}
        """
        let full = try MusicTrack.remote(Data(advanced.utf8), now:now)!
        precondition(full.supports(.shuffle) && full.supports(.cycle) && full.supports(.seek(32)))
        precondition(full.shuffled && full.loop == .one && !full.supports(.seek(76)))
        let paused = """
        {"bundleIdentifier":"helper","parentApplicationBundleIdentifier":"com.tencent.QQMusicMac",
         "title":"慢慢","playing":false,"elapsedTimeMicros":13000000}
        """
        let qq = try MusicTrack.remote(Data(paused.utf8), now:now)!
        precondition(qq.player == .qq && qq.position(at:now.addingTimeInterval(100)) == 13)
        precondition(qq.remoteCommand(.toggle) == 2 && qq.supports(.next) && !qq.supports(.cycle))
        for invalid in ["null", "{}", #"{"payload":{}}"#, #"{"bundleIdentifier":"browser","title":"video","playing":true}"#] {
            let empty = try MusicTrack.remote(Data(invalid.utf8), now:now)
            precondition(empty == nil)
        }
        let apple = MusicTrack(player:.apple, title:"A", playing:true, duration:80, elapsed:5)
        precondition(apple.supports(.shuffle) && apple.supports(.cycle) && apple.supports(.seek(50)))
        precondition(!apple.supports(.seek(.nan)) && !apple.supports(.seek(90)))
        precondition(MusicTrack.selected(apple:apple, remote:qq)?.player == .apple)
        precondition(MusicTrack.selected(apple:apple, remote:track)?.player == .netease)
        precondition(MusicTrack.selected(apple:nil, remote:qq)?.player == .qq)
        for source in [AppleMusicBridge.readScript, AppleMusicBridge.artScript] +
            [MusicAction.toggle,.previous,.next,.shuffle,.cycle,.seek(65.5)].map({ AppleMusicBridge.commandScript($0) }) {
            var error: NSDictionary?
            guard NSAppleScript(source:source)?.compileAndReturnError(&error) == true else {
                fatalError("Invalid Music script: \(String(describing:error))")
            }
        }
        print("PASS music sources, command support, timeline, routing and AppleScript compilation")
    }
}
