using System;
using System.IO;
using System.Text.Json;
using System.Linq;

partial class Room
{
    void CheckFeatures()
    {
        static void Require(bool ok, string name) { if (!ok) throw new InvalidOperationException(name); }
        Require(ReminderMinutes.SequenceEqual(new[] { 5, 15, 30, 60 }), "reminder presets");
        Require(Night(23 * 60, 1320, 480) && Night(1, 1320, 480) && !Night(480, 1320, 480), "night");
        var t = Now;
        var meeting = new Plan("Team, review", t.AddHours(2), true);
        Require(Due(meeting, t) == 1440, "day");
        meeting.LastLead = 1440;
        Require(Due(meeting, t) == null && Due(meeting, t.AddMinutes(60)) == 60 && Due(meeting, t.AddMinutes(91)) == 30, "heads up");
        Require(CalendarFile(meeting).Contains(@"Team\, review"), "calendar");
        var todo = new Plan("清单", t);
        Require(Due(todo, t) == 0, "task");
        prefs.Plans.Add(todo);
        prefs.Plans.Add(meeting);
        var saved = JsonSerializer.Deserialize<Preferences>(JsonSerializer.Serialize(prefs))!;
        Require(saved.Plans[0].Id == todo.Id && saved.Plans[1].LastLead == 1440, "restore");
        using var sample = JsonDocument.Parse("""
            {"current":{"time":"2026-01-01T22:00","temperature_2m":1.2,"weather_code":71,"is_day":0},
            "hourly":{"time":["2026-01-01T22:00","2026-01-01T23:00"],"temperature_2m":[1.2,0]}}
            """);
        var w = Decode(sample.RootElement);
        Require(w.Night && w.Sky == 3 && w.Hours.Contains("23:00"), "weather");
        foreach (var theme in new[] { "dark", "light" })
        {
            foreach (var day in new[] { "d", "n" }) for (int i = 0; i < 5; i++) Require(Load(theme + "sky" + i + day).PixelWidth == 560, "window");
            for (int i = 0; i < 25; i++) Require(Load(theme + "exit" + i).PixelHeight == 204, "exit");
        }
        for (int i = 0; i < 180; i++) Require(Load("knock" + i).PixelWidth == 336, "tap");
        foreach (var prefix in new[] { "light", "dark" })
            foreach (var (clip,count) in new[] { ("leave",63), ("return",20), ("sip",71), ("lift",164), ("tuck",57) })
                for (int i = 0; i < count; i++) Require(File.Exists(Asset(prefix + clip + i)), clip);
        foreach (var (clip,count) in new[] { ("idle",92), ("window",63), ("rest",64), ("turn",13), ("step",32) })
            for (int i = 0; i < count; i++) Require(File.Exists(Asset("roam"+clip+i)), clip);
        foreach (var sound in taps) sound.Load();
        prefs.Flow = true; end = Now.AddSeconds(-2); Tick();
        Require(Clock().StartsWith("+"), "flow");
        prefs.Flow = false; shortBreak = true; Tick();
        Require(end == default && pending.Count == 0, "break");
        StartShow(true); StageTick(); ReturnHome(); returning = 0; returnFrom = 0; StageTick();
        Require(stage == null && Opacity == 1, "return");
        Open("home");
        prefs.Water = 30;
        pending.Enqueue("water");
        pending.Enqueue("move");
        Require(ClickWalker(new System.Windows.Point(425,115)) && !Away && question == 0, "ask seat");
        VisitPlace(Visit.Leave);
        Require(Away && pending.Count == 0 && water == DateTime.MaxValue, "leave");
        elapsed=4; RenderVisit();
        Require(visit == Visit.Rest && hold >= 5 && hold <= 15, "pause");
        VisitPlace(Visit.Window);
        elapsed=1; RenderVisit();
        var x = frogX;
        Open("settings"); TickVisit(); Open("home");
        Require(frogX == x && Away, "pause on page switch");
        elapsed=30; RenderVisit();
        Require(ClickWalker(new System.Windows.Point(350,120)) && visit == Visit.Water, "manual sip");
        elapsed=30; RenderVisit();
        Require(visit == Visit.Rest && water == DateTime.MaxValue, "stay by water");
        Require(ClickWalker(new System.Windows.Point(425,115)) && visit == Visit.Return, "chair");
        elapsed=walkSeconds+0.9; RenderVisit();
        Require(Away && water == DateTime.MaxValue, "remain paused while hopping");
        elapsed=30; RenderVisit();
        Require(!Away && water > Now.AddSeconds(1799) && move == DateTime.MaxValue, "restart");
        // Return to seat interrupted by collapse or page switch must settle and restart timers.
        VisitPlace(Visit.Leave);
        Open("settings");
        Require(Away && visit == Visit.Rest && water == DateTime.MaxValue, "settle leave on page switch");
        Open("home");
        Require(ClickWalker(new System.Windows.Point(425,115)) && visit == Visit.Return, "return before collapse");
        Open("");
        Require(!Away && water > Now.AddSeconds(1799) && move == DateTime.MaxValue, "settle return on collapse");
        Open("home");
        VisitPlace(Visit.Leave); elapsed=4; RenderVisit();
        Require(ClickWalker(new System.Windows.Point(425,115)) && visit == Visit.Return, "return before page switch");
        Open("settings");
        Require(!Away && water > Now.AddSeconds(1799) && move == DateTime.MaxValue, "settle return on page switch");
        // Heading to bed interrupted by collapse or page switch must settle into sleep.
        Open("home");
        VisitPlace(Visit.Leave); elapsed=4; RenderVisit();
        Require(ClickWalker(new System.Windows.Point(100,140)) && visit == Visit.Bed && manualNap, "bed walk before collapse");
        Open("");
        Require(asleep && !Away && water == DateTime.MaxValue, "settle bed on collapse");
        manualNap = false; SleepNow(false);
        Open("home");
        VisitPlace(Visit.Leave); elapsed=4; RenderVisit();
        Require(ClickWalker(new System.Windows.Point(100,140)) && visit == Visit.Bed && manualNap, "bed walk before page switch");
        Open("focus");
        Require(asleep && !Away && water == DateTime.MaxValue, "settle bed on page switch");
        manualNap = false; SleepNow(false);
        prefs.Water = 0;
        ResetSeat();
        Require(prefs.CollapsedMode == "hidden" && prefs.DismissKey == "esc_space", "collapsed & shortcut defaults");
        Require(DismissBindings(prefs).Length == 2, "esc+space bindings");
        prefs.DismissKey = "esc"; Require(DismissBindings(prefs).Length == 1, "esc binding");
        prefs.DismissKey = "alt_space"; Require(DismissBindings(prefs).Length == 1, "alt+space binding");
        prefs.DismissKey = "off"; Require(DismissBindings(prefs).Length == 0, "off bindings");
        prefs.DismissKey = "esc_space";
        Require(HeadLeftFor(0) < HeadLeftFor(0.5) && HeadLeftFor(0.5) < HeadLeftFor(1), "draggable head bounds");
        prefs.Water = 30; Play("water", automatic: true);
        Require(autoExpanded && busy && page == "home", "auto expanded");
        DismissAutoExpanded();
        Require(!autoExpanded && !busy && !confirm && page == "", "instant dismiss collapsed");
        Require(water > Now.AddMinutes(25), "water countdown reset on dismiss");
        prefs.Water = 0;
    }
}
