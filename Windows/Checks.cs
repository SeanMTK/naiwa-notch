using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System;
using System.IO;
using System.Text.Json;
using System.Linq;

partial class Room
{
    void CheckFeatures()
    {
        static void Require(bool ok, string name) { if (!ok) throw new InvalidOperationException(name); }
        ShowFromLaunch();
        Require(page == "home" && leave == DateTime.MaxValue && !pinned, "visible until first visit");
        Open("");
        prefs.CollapsedMode = "head";
        Open("");
        ShowFromLaunch();
        Require(page == "home" && prefs.CollapsedMode == "head", "launch from top head");
        prefs.CollapsedMode = "hidden";
        Open("");
        Require(leave != DateTime.MaxValue, "normal collapse after launch");
        Require(ReminderMinutes.SequenceEqual(new[] { 5, 15, 30, 60 }), "reminder presets");
        Require(Night(23 * 60, 1320, 480) && Night(1, 1320, 480) && !Night(480, 1320, 480), "night");
        var t = Now;
        var meeting = new Plan("Team, review", t.AddHours(2), true) { Seen = t.AddDays(-1) };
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
            foreach (var day in new[] { "d", "n" }) for (int i = 0; i < 5; i++) Require(Load(theme + "sky" + i + day).PixelWidth == 1120, "window");
            for (int i = 0; i < 25; i++) Require(Load(theme + "exit" + i).PixelHeight == 408, "exit");
        }
        for (int i = 0; i < 180; i++) Require(Load("knock" + i).PixelWidth == 336, "tap");
        foreach (var prefix in new[] { "light", "dark" })
            foreach (var (clip, count) in new[] { ("leave", 63), ("return", 20), ("sip", 71), ("lift", 164), ("tuck", 57) })
                for (int i = 0; i < count; i++) Require(File.Exists(Delta(prefix + clip + i)), clip);
        foreach (var (clip, count) in new[] { ("idle", 92), ("peek", 112), ("stretch", 92), ("yawn", 104), ("window", 63), ("rest", 64), ("turn", 13), ("step", 32) })
            for (int i = 0; i < count; i++) Require(File.Exists(Asset("roam" + clip + i)), clip);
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
        Require(ClickWalker(new System.Windows.Point(425, 115)) && !Away && question == 0, "ask seat");
        question = .4; RenderVisit();
        Require(!ClickWalker(new Point(300, 60)) && seatChoice?.Visibility == Visibility.Collapsed && overlay.Source == null, "cancel seat");
        VisitPlace(Visit.Leave);
        Require(Away && pending.Count == 0 && water == DateTime.MaxValue, "leave");
        elapsed = 4; RenderVisit();
        Require(visit == Visit.Rest && hold >= 5 && hold <= 15, "pause");
        VisitPlace(Visit.Window);
        elapsed = 1; RenderVisit();
        var x = frogX;
        Open("settings"); TickVisit(); Open("home");
        Require(frogX == x && Away, "pause on page switch");
        elapsed = 30; RenderVisit();
        Require(ClickWalker(new System.Windows.Point(350, 120)) && visit == Visit.Water, "manual sip");
        elapsed = 30; RenderVisit();
        Require(visit == Visit.Rest && water == DateTime.MaxValue, "stay by water");
        Require(ClickWalker(new System.Windows.Point(425, 115)) && visit == Visit.Return, "chair");
        elapsed = walkSeconds + 0.9; RenderVisit();
        Require(Away && water == DateTime.MaxValue, "remain paused while hopping");
        elapsed = 30; RenderVisit();
        Require(!Away && water > Now.AddSeconds(1799) && move == DateTime.MaxValue, "restart");
        // Return to seat interrupted by collapse or page switch must settle and restart timers.
        VisitPlace(Visit.Leave);
        Open("settings");
        Require(Away && visit == Visit.Rest && water == DateTime.MaxValue, "settle leave on page switch");
        Open("home");
        // The frog stands in front of the chair just after getting up. As on Mac,
        // clicking the actor asks a question. Only the exposed chair returns directly.
        var chair = Box("room.seat");
        var exposed = new Point(chair.Left + 6, chair.Top + 8);
        Require(ClickWalker(new Point(425, 115)) && question == 0 && visit == Visit.Rest, "actor above chair");
        Require(!FrogAt(exposed) && ClickWalker(exposed) && visit == Visit.Return, "return before collapse");
        Open("");
        Require(!Away && water > Now.AddSeconds(1799) && move == DateTime.MaxValue, "settle return on collapse");
        Open("home");
        VisitPlace(Visit.Leave); elapsed = 4; RenderVisit();
        Require(ClickWalker(exposed) && visit == Visit.Return, "return before page switch");
        Open("settings");
        Require(!Away && water > Now.AddSeconds(1799) && move == DateTime.MaxValue, "settle return on page switch");
        // Heading to bed interrupted by collapse or page switch must settle into sleep.
        Open("home");
        VisitPlace(Visit.Leave); elapsed = 4; RenderVisit();
        Require(ClickWalker(new System.Windows.Point(100, 140)) && visit == Visit.Bed && manualNap, "bed walk before collapse");
        Open("");
        Require(asleep && !Away && water == DateTime.MaxValue, "settle bed on collapse");
        manualNap = false; SleepNow(false);
        Open("home");
        VisitPlace(Visit.Leave); elapsed = 4; RenderVisit();
        Require(ClickWalker(new System.Windows.Point(100, 140)) && visit == Visit.Bed && manualNap, "bed walk before page switch");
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

    void CheckParity()
    {
        static void Require(bool ok, string name) { if (!ok) throw new InvalidOperationException(name); }
        void Click(string id)
        {
            UpdateLayout();
            var b = buttons[id];
            Require(b.IsEnabled && b.ActualWidth > 0 && b.ActualHeight > 0, id);
            var center = new Point(b.ActualWidth / 2, b.ActualHeight / 2);
            var hit = InputHitTest(b.TranslatePoint(center, this)) as DependencyObject;
            Require(hit == b || hit != null && b.IsAncestorOf(hit), "obstructed " + id);
            b.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        }
        void Snapshot(string suffix)
        {
            UpdateLayout();
            Require(Math.Abs(ActualWidth - prefs.Size) < 2 && Math.Abs(ActualHeight - (prefs.Size == 512 ? 224 : prefs.Size == 640 ? 272 : 236)) < 2,
                $"window bounds {ActualWidth}x{ActualHeight} {Skin}{suffix}");
            var bmp = new RenderTargetBitmap((int)ActualWidth * 2, (int)ActualHeight * 2, 192, 192, PixelFormats.Pbgra32);
            bmp.Render((Border)Content);
            var png = new PngBitmapEncoder();
            png.Frames.Add(BitmapFrame.Create(bmp));
            using var file = File.Create(Skin + suffix + ".png");
            png.Save(file);
        }
        prefs.HintShown = true;
        prefs.Mode = "sun";
        foreach (bool en in new[] { false, true }) foreach (bool dark in new[] { false, true })
        {
            prefs.English = en; prefs.Dark = dark; prefs.Mode = dark ? "night" : "sun";
            prefs.Plans.Clear();
            foreach (int size in new[] { 512, 640, 560 })
            {
                prefs.Size = size;
                Open("home");
                Snapshot("home" + size);
                Require(Target(new Point(302, 100)) == "" && Target(new Point(274, 24)) == "", "blank wall");
                Require(Target(new Point(340, 120)) == "water" && Target(new Point(214, 144)) == "move", "props");
                Require(Target(new Point(425, 115)) == "frog" && Target(new Point(498, 124)) == "desk", "frog and desk");
                Require(Target(new Point(99, 40)) == "window" && Target(new Point(102, 138)) == "bed", "window and bed");
            }
            Click("nav-home.focus");
            Snapshot("focus");
            Click("focus.45");
            Require(prefs.Focus == 45, "focus preset");
            Click("focus.start");
            Require(end > Now.AddMinutes(44), "start");
            Snapshot("active");
            PauseTimer(); Require(paused != null, "pause"); PauseTimer();
            StopTimer(); Require(end != default, "confirm before cancelling"); StopTimer();
            Require(end == default, "stop");
            Click("focus.30");
            Click("nav-focus.reminders");
            Snapshot("reminders");
            Click("reminders.move");
            Click("reminders.15");
            Click("toggle.move");
            Require(prefs.Move == 15 && move > Now.AddMinutes(14), "set disabled interval then enable");
            Snapshot("exercise");
            Click("toggle.move");
            Click("reminders.water");
            Click("nav-reminders.settings");
            Snapshot("settings");
            Click("general.pin"); Require(pinned, "pin"); Click("general.pin");
            foreach (var tab in new[] { "weather", "routine", "calendar", "updates" })
            {
                Click("side." + tab);
                Snapshot(tab);
            }
            Click("nav-settings.tasks");
            Snapshot("tasks");
            prefs.Plans.Add(new Plan("Design review", Now.AddMinutes(30)));
            prefs.Plans.Add(new Plan("Weekly planning", Now.AddHours(2), true));
            foreach (var page in new[] { "tasks", "agenda", "music" }) { Open(page); Snapshot(page + "-populated"); }
            Open("agenda");
            Click("date.1"); Click("date.all");
            body.Children.OfType<TextBox>().First(f => f.MaxLength == 140 && Canvas.GetTop(f) == 35).Text = "Trip";
            Click("date.save");
            Require(prefs.Plans.Last() is { Title: "Trip", AllDay: true, Duration: 1440 } trip &&
                trip.At?.ToLocalTime().Date == DateTime.Today.AddDays(1), "all day event tomorrow");
            Open("home");
            RoomClick(new Point(340, 125));
            Require(busy && !autoExpanded, "manual action");
            start = Now.AddMinutes(-1); Tick();
            Require(!busy && !confirm, "manual action has no prompt");
            celebrationLabel = T("专注 30 分钟完成 ✦", "Focus complete · 30 min ✦");
            foreach (var action in new[] { "water", "move", "jump", "bed", "wake", "disturbed", "sleep" })
            {
                if (action != "sleep") Play(action, true);
                animation = action;
                for (int i = 0; i < Count(action); i++)
                {
                    Frame(i);
                    if (i == Count(action) / 2) Snapshot(action);
                }
                if (action == "sleep") continue;
                start = Now.AddMinutes(-1); Tick();
                if (action is "water" or "move")
                {
                    Require(confirm, "reminder confirmation " + action);
                    Snapshot("ok" + action);
                    var r = Box(action == "move" ? "room.okMove" : "room.ok");
                    RoomClick(new Point(r.X + 5, r.Y + 5));
                    Require(!confirm, "bubble click");
                }
            }
            prefs.Mode = "rain";
            Open("home"); UpdateBackdrop(); Snapshot("rain");
            MusicState(true); UpdateBackdrop(); Snapshot("headphones"); MusicState(null);
            Play("bed"); Open("settings");
            Require(asleep && !busy, "settle on switch during bedtime");
            Open("home"); Play("disturbed"); Open("");
            Require(!asleep && !busy, "settle wake on collapse");
            Open("home");
            foreach (var gesture in new[] { Visit.Stretch, Visit.Peek, Visit.Yawn })
            {
                VisitPlace(gesture); elapsed = 2; RenderVisit(); Snapshot(gesture.ToString());
                elapsed = 10; RenderVisit(); Require(visit == Visit.Rest, "rest after " + gesture); ResetSeat();
            }
        }
    }
}
