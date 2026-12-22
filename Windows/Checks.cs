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
        foreach (var sound in taps) sound.Load();
        prefs.Flow = true; end = Now.AddSeconds(-2); Tick();
        Require(Clock().StartsWith("+"), "flow");
        prefs.Flow = false; shortBreak = true; Tick();
        Require(end == default && pending.Count == 0, "break");
        StartShow(true); StageTick(); ReturnHome(); returning = 0; returnFrom = 0; StageTick();
        Require(stage == null && Opacity == 1, "return");
    }
}
