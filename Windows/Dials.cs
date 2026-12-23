using System;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Shapes;

partial class Room
{
    bool exerciseSelected;
    int finishedMinutes;
    string celebrationLabel = "";
    DateTime cancelUntil;
    Path? progressRing;
    TextBlock? displayTime, finishHint;
    bool flowDisplay;
    static int Step => Keyboard.Modifiers.HasFlag(ModifierKeys.Shift) ? 5 : 1;
    static int Preset(int n, int[] list) => list.Contains(n) ? n : 1;

    void Dial(string group, int value, int revolution, int max, Action<int> set)
    {
        bool focus = group == "focus";
        Rect r = Box(group + ".dial");
        var skin = Place(body, new Image { Stretch = Stretch.Fill, Cursor = Cursors.Hand }, r);
        var baseLayer = (Image)body.Children[0];
        var kind = exerciseSelected ? "move" : "water";
        var id = focus ? "focus" : prefs.Dark ? kind + Toggle(exerciseSelected ? prefs.Move > 0 : prefs.Water > 0) : "water-on";
        void Apply(int n)
        {
            n = Math.Clamp(n, 1, max);
            if (value != n)
            {
                value = n;
                set(n);
                Save();
            }
            skin.Source = Load(Theme + "zh-dial-" + id + "-" + value);
            baseLayer.Source = Load(Skin + (focus ? "focus" : kind) + Preset(value, focus ? FocusMinutes : ReminderMinutes));
        }
        Apply(value);
        Hit(body, group + ".minus", T("减少时长", "Decrease"), () => Apply(value - Step));
        Hit(body, group + ".plus", T("增加时长", "Increase"), () => Apply(value + Step));
        foreach (int m in focus ? FocusMinutes : ReminderMinutes)
            Hit(body, group + "." + m, m + "m", () => Apply(m));
        double last = 0, exact = 0;
        double Angle(Point p) => (Math.Atan2(p.Y - r.Height / 2, p.X - r.Width / 2) + Math.PI * 2.5) % Math.Tau;
        skin.MouseLeftButtonDown += (_, e) =>
        {
            var point = e.GetPosition(skin);
            var distance = (point - new Point(r.Width / 2, r.Height / 2)).Length;
            if (Math.Abs(distance - (r.Width / 2 - (focus ? 11 : 9))) > (focus ? 18 : 16)) return;
            last = Angle(point);
            exact = Math.Clamp(last / Math.Tau * revolution, 1, revolution);
            skin.CaptureMouse();
            Apply((int)Math.Round(exact, MidpointRounding.AwayFromZero));
        };
        skin.MouseMove += (_, e) =>
        {
            if (!skin.IsMouseCaptured) return;
            var a = Angle(e.GetPosition(skin));
            exact = Math.Clamp(exact + Math.IEEERemainder(a - last, Math.Tau) * revolution / Math.Tau, 1, max);
            last = a;
            Apply((int)Math.Round(exact, MidpointRounding.AwayFromZero));
        };
        skin.MouseLeftButtonUp += (_, _) => skin.ReleaseMouseCapture();
        skin.MouseWheel += (_, e) => { Apply(value + Math.Sign(e.Delta)); e.Handled = true; };
    }

    void SetReminder(bool exercise, int interval, bool enabled)
    {
        var next = enabled && !Away && !asleep ? Now.AddMinutes(interval) : DateTime.MaxValue;
        if (exercise) { prefs.MoveInterval = interval; prefs.Move = enabled ? interval : 0; move = next; }
        else { prefs.WaterInterval = interval; prefs.Water = enabled ? interval : 0; water = next; }
        for (int i = pending.Count; i > 0; i--)
        {
            string item = pending.Dequeue();
            if (item != (exercise ? "move" : "water")) pending.Enqueue(item);
        }
    }
    void ReminderPane()
    {
        var name = exerciseSelected ? "move" : "water";
        Layer(body, name + "1", new Rect(0, 0, 536, 204));
        foreach (bool exercise in new[] { false, true })
        {
            var id = exercise ? "move" : "water";
            var label = exercise ? T("运动提醒", "Exercise") : T("喝水提醒", "Water");
            bool on = (exercise ? prefs.Move : prefs.Water) > 0;
            var card = Hit(body, "reminders." + id, label, () => { exerciseSelected = exercise; Open(page); });
            if (on) card.ToolTip = Away ? T("回座后重新计时", "Restarts on return") : asleep ? T("起床后重新计时", "Restarts on waking") :
                T("下次提醒 ", "Next alert ") + (exercise ? move : water).ToLocalTime().ToString("HH:mm");
            Hit(body, "toggle." + id, label, () => { SetReminder(exercise, exercise ? prefs.MoveInterval : prefs.WaterInterval, !on); Changed(); }, "toggle-" + id + Toggle(on));
        }
        Dial("reminders", exerciseSelected ? prefs.MoveInterval : prefs.WaterInterval, 120, 240,
            n => SetReminder(exerciseSelected, n, (exerciseSelected ? prefs.Move : prefs.Water) > 0));
        var preview = Hit(body, "reminders.preview", T("立即试播", "Preview"), () =>
        {
            if (asleep) { manualNap = false; woke = QuietHours; SleepNow(false); }
            Play(name, true);
        });
        if (Away)
        {
            preview.IsEnabled = false;
            ((Border)preview.Content).Background = new SolidColorBrush(Color.FromArgb(130, 140, 140, 140));
        }
    }

    void StartTimer(bool rest)
    {
        finishedMinutes = 0;
        completed = null;
        shortBreak = rest;
        if (rest) focusId = null;
        planned = rest ? 5 : prefs.Focus;
        paused = null;
        end = Now.AddMinutes(planned);
        Open("focus");
    }
    void PauseTimer()
    {
        if (paused is DateTime since) { end += Now - since; paused = null; } else paused = Now;
        cancelUntil = default;
        Open("focus");
    }
    void StopTimer()
    {
        if (!shortBreak && end <= (paused ?? Now)) { CompleteFocus(); Open("home"); return; }
        if (Now >= cancelUntil) { cancelUntil = Now.AddSeconds(3); Open("focus"); return; }
        end = default; paused = null; focusId = null; shortBreak = false; cancelUntil = default;
        Open("focus");
    }
    void FocusPane()
    {
        bool active = end != default;
        bool done = !active && finishedMinutes > 0;
        var tasks = TodayTasks().Where(p => !p.Done).ToList();
        var linked = tasks.Find(p => p.Id == focusId);
        if (!active && !done)
        {
            Layer(body, "focus1", new Rect(0, 0, 536, 204));
            Dial("focus", prefs.Focus, 60, 180, n => prefs.Focus = n);
            string text = linked != null ? T("关联：", "Task: ") + linked.Title + " ▾" :
                tasks.Count == 0 ? T("暂无今日计划可关联（去待办添加）", "Add a task to link it here") :
                T("◎ 关联一条今日计划（点击切换）", "◎ Link a task");
            Pill(body, Box("focus.task"), text, () =>
            {
                int i = tasks.FindIndex(x => x.Id == focusId) + 1;
                focusId = i >= tasks.Count ? null : tasks[i].Id;
                Open(page);
            });
            Hit(body, "focus.start", T("开始专注", "Start focus"), () => StartTimer(false));
        }
        else
        {
            Place(body, new Border { Background = Line }, new Rect(230, 12, 2, 180));
            Place(body, new Ellipse { Stroke = ColorOf(prefs.Dark ? 0x322F29u : 0xE8DFD1u), StrokeThickness = 7, Fill = Card }, new Rect(60.5, 29.5, 121, 121));
            progressRing = Place(body, new Path { Stroke = Gold, StrokeThickness = 6, StrokeEndLineCap = PenLineCap.Round }, new Rect(0, 0, 220, 170));
            displayTime = Caption(body, new Rect(60, 65, 122, 36), "", 24, true);
            displayTime.TextAlignment = TextAlignment.Center;
            finishHint = Caption(body, new Rect(18, 163, 206, 18), "", 10, false, Subtle);
            finishHint.TextAlignment = TextAlignment.Center;
            flowDisplay = active && (paused ?? Now) >= end;
            string state = done ? T("已完成", "Complete") : paused != null ? T("已暂停", "Paused") :
                shortBreak ? T("短休中", "Break") : flowDisplay ? T("心流正计时", "Flow") : T("专注中", "Focusing");
            Caption(body, new Rect(63, 101, 116, 21), state, 10, false, Subtle).TextAlignment = TextAlignment.Center;
            if (active)
            {
                Caption(body, Box("active.task"), linked?.Title ?? state, 12, true);
                string toggle = paused == null ? T("暂停", "Pause") : T("继续", "Resume");
                string stop = flowDisplay ? T("结束心流", "Finish") : Now < cancelUntil ? T("确认取消？", "Confirm?") : T("取消", "Cancel");
                Pill(body, Box("active.start"), flowDisplay ? stop : toggle, flowDisplay ? StopTimer : PauseTimer, true, 13);
                Pill(body, Box("active.stop"), flowDisplay ? toggle : stop, flowDisplay ? PauseTimer : StopTimer);
                if (!shortBreak)
                {
                    Caption(body, new Rect(244, 99, 223, 31), T("到点后进入心流正计时", "Continue after time is up"));
                    Hit(body, "active.flow", T("心流", "Flow"), () => { prefs.Flow = !prefs.Flow; Changed(); }, "flow" + Toggle(prefs.Flow));
                }
            }
            else
            {
                var item = tasks.Find(p => p.Id == completed);
                Caption(body, new Rect(240, 16, 274, 24), T($"✦ 专注完成！共 {finishedMinutes} 分钟", $"✦ Focus complete · {finishedMinutes} min"), 13, true);
                Caption(body, new Rect(240, 40, 274, 20), item?.Title ?? T("奶蛙已经在小屋里为你庆祝啦", "Naifrog is celebrating in the room"), 11, false, Subtle);
                Pill(body, new Rect(238, 74, 174, 35), item == null ? T("再来一轮", "Start again") : T("完成关联待办", "Complete task"), () =>
                {
                    if (item == null) StartTimer(false);
                    else { item.Done = true; finishedMinutes = 0; completed = null; Changed(); }
                }, true);
                Pill(body, new Rect(420, 74, 98, 35), T("短休 5 分钟", "5 min break"), () => StartTimer(true));
                Pill(body, new Rect(238, 120, 280, 25), T("调整时长", "Adjust duration"), () => { finishedMinutes = 0; Open(page); });
            }
            UpdateDials();
        }
        bool today = prefs.FocusDay == DateTime.Today.ToString("yyyyMMdd");
        int minutes = today ? prefs.TotalMinutes : 0, count = today ? prefs.Sessions : 0;
        Caption(body, new Rect(354, prefs.Dark || active || done ? 172 : 148, 164, 18),
            T($"今日专注 {minutes} 分钟 · {count} 次", $"Today: {minutes}m · {count}×"), 10, false, Subtle).TextAlignment = TextAlignment.Right;
    }
    void UpdateDials()
    {
        if (page != "focus" || displayTime == null || progressRing == null) return;
        if (end != default && ((cancelUntil != default && Now >= cancelUntil) ||
            (!flowDisplay && prefs.Flow && !shortBreak && end <= (paused ?? Now))))
        {
            cancelUntil = default; Open("focus"); return;
        }
        var text = end == default ? $"{finishedMinutes:00}:00" : Clock();
        if (displayTime.Text == text) return;
        displayTime.Text = text;
        double fraction = end == default || flowDisplay ? 1 : Math.Clamp((end - (paused ?? Now)).TotalMinutes / planned, 0, 1);
        if (finishHint != null)
        {
            var estimate = (end + (paused is DateTime since ? Now - since : TimeSpan.Zero)).ToLocalTime().ToString("HH:mm");
            finishHint.Text = end == default ? T($"本次完成 {finishedMinutes} 分钟", $"{finishedMinutes} min focused") :
                flowDisplay ? T("已达目标时长 · 正在心流正计时", "Goal reached · Flow time") :
                T($"预计 {estimate} 结束 · 剩余 {fraction:0%}", $"Ends {estimate} · {fraction:0%} left");
        }
        double a = Math.Tau * Math.Clamp(fraction, .002, .99999);
        var arc = new StreamGeometry();
        using (var g = arc.Open())
        {
            g.BeginFigure(new Point(121, 33), false, false);
            g.ArcTo(new Point(121 + 57 * Math.Sin(a), 90 - 57 * Math.Cos(a)), new Size(57, 57), 0, a > Math.PI, SweepDirection.Clockwise, true, false);
        }
        progressRing.Data = arc;
    }
}
