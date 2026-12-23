using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;

record Plan(string Title, DateTime? At, bool Event = false, bool Remote = false, string? Key = null)
{
    public string Id { get; init; } = Guid.NewGuid().ToString("N");
    public bool Done { get; set; }
    public DateTime Day { get; set; } = DateTime.Today;
    public bool AllDay { get; init; }
    public int Duration { get; init; } = 30;
    public DateTime Seen { get; set; } = DateTime.UtcNow;
    public int LastLead { get; set; } = int.MaxValue;
}

partial class Preferences
{
    public List<Plan> Plans { get; set; } = new();
    public int[] Leads { get; set; } = { 1440, 60, 30 };
    public bool AllDayAlerts { get; set; } = true;
    public bool Outlook { get; set; }
    public bool DayBefore { get; set; } = true;
    public bool HourBefore { get; set; } = true;
    public bool HalfHour { get; set; } = true;
}

partial class Room
{
    DateTime syncAt;
    bool syncing;
    string syncStatus = "";
    Plan? alert;
    string? focusId;
    static List<Plan> OutlookAgenda(Plan? add)
    {
        var type = Type.GetTypeFromProgID("Outlook.Application") ?? throw new InvalidOperationException();
        dynamic outlook = Activator.CreateInstance(type)!;
        dynamic calendar = outlook.GetNamespace("MAPI").GetDefaultFolder(9);
        if (add != null)
        {
            dynamic entry = calendar.Items.Add(1);
            entry.Subject = add.Title;
            entry.Start = add.At!.Value.ToLocalTime();
            entry.Duration = add.Duration;
            entry.AllDayEvent = add.AllDay;
            entry.Save();
        }
        dynamic items = calendar.Items;
        items.Sort("[Start]");
        items.IncludeRecurrences = true;
        string first = DateTime.Today.ToString("g"), last = DateTime.Today.AddDays(8).ToString("g");
        dynamic filtered = items.Restrict($"[Start] >= '{first}' AND [Start] < '{last}'");
        var result = new List<Plan>();
        foreach (dynamic item in filtered)
        {
            DateTime local = item.Start;
            bool allDay = item.AllDayEvent;
            if (allDay) local = local.Date;
            var at = local.ToUniversalTime();
            var title = (string?)item.Subject ?? "–";
            result.Add(new Plan(title, at, true, true, (string)item.EntryID + ":" + at.Ticks) { AllDay = allDay, Duration = (int)item.Duration });
            if (result.Count >= 500) break;
        }
        return result;
    }

    async Task Sync(Plan? add = null)
    {
        if (syncing || !prefs.Outlook) return;
        syncing = true;
        var completion = new TaskCompletionSource<List<Plan>>(TaskCreationOptions.RunContinuationsAsynchronously);
        var worker = new Thread(() =>
        {
            try { completion.SetResult(OutlookAgenda(add)); }
            catch (Exception e) { completion.SetException(e); }
        })
        { IsBackground = true };
        worker.SetApartmentState(ApartmentState.STA);
        worker.Start();
        try
        {
            var events = await completion.Task;
            if (!prefs.Outlook) return;
            foreach (var entry in events)
            {
                var known = prefs.Plans.FirstOrDefault(p => p.Remote && p.Key == entry.Key);
                if (known != null) { entry.LastLead = known.LastLead; entry.Seen = known.Seen; }
            }
            prefs.Plans.RemoveAll(p => p.Remote);
            prefs.Plans.AddRange(events);
            Save();
            syncStatus = T("已同步", "Synced") + " " + DateTime.Now.ToString("HH:mm");
        }
        catch
        {
            syncStatus = T("无法连接经典 Outlook", "Classic Outlook unavailable");
            if (add != null) MessageBox.Show(this, T("请在 Outlook 中核对日程是否保存。", "Check Outlook to see whether the event was saved."));
        }
        finally
        {
            syncAt = Now.AddMinutes(5);
            syncing = false;
            if (page is "calendar" or "tasks" && !Editing) Open(page);
        }
    }

    static string CalendarFile(Plan p)
    {
        static string Stamp(DateTime t) => t.ToUniversalTime().ToString("yyyyMMdd'T'HHmmss'Z'", CultureInfo.InvariantCulture);
        var name = p.Title.Replace("\\", "\\\\").Replace(",", "\\,").Replace(";", "\\;").Replace("\r", "").Replace("\n", "\\n");
        return string.Join("\r\n", new[]{"BEGIN:VCALENDAR","VERSION:2.0","PRODID:-//Naifrog//Calendar//EN","BEGIN:VEVENT",
            "UID:"+p.Id+"@naifrog","DTSTAMP:"+Stamp(Now),p.AllDay ? "DTSTART;VALUE=DATE:"+p.At!.Value.ToLocalTime().ToString("yyyyMMdd") : "DTSTART:"+Stamp(p.At!.Value),
            p.AllDay ? "DTEND;VALUE=DATE:"+p.At.Value.ToLocalTime().AddDays(1).ToString("yyyyMMdd") : "DTEND:"+Stamp(p.At.Value.AddMinutes(p.Duration)),
            "SUMMARY:"+name,"END:VEVENT","END:VCALENDAR",""});
    }
    void Export(Plan p)
    {
        var dialog = new Microsoft.Win32.SaveFileDialog { FileName = "Naifrog.ics", Filter = "Calendar|*.ics" };
        if (dialog.ShowDialog(this) == true) File.WriteAllText(dialog.FileName, CalendarFile(p), new UTF8Encoding(false));
    }

    IEnumerable<Plan> TodayTasks() => prefs.Plans.Where(p => !p.Event && p.Day.Date == DateTime.Today);
    void CalendarPane()
    {
        Caption(pane, new Rect(12, 8, 196, 24), T("日程提醒", "Calendar alerts"), 13, true);
        Place(pane, new Border { Background = Line }, new Rect(222, 9, 1, 184));
        var flags = new[] { prefs.DayBefore, prefs.HourBefore, prefs.HalfHour };
        for (int i = 0; i < 3; i++)
        {
            int index = i;
            Switch(pane, 12, 38 + i * 33, T("提前（分钟）", "Before (min)"), flags[i], v =>
            {
                if (index == 0) prefs.DayBefore = v;
                else if (index == 1) prefs.HourBefore = v;
                else prefs.HalfHour = v;
            }, 196);
            var f = Field(pane, new Rect(103, 36 + i * 33, 60, 23), prefs.Leads[i].ToString(), "1–10080", 5);
            f.LostKeyboardFocus += (_, _) =>
            {
                if (int.TryParse(f.Text, out var n) && n >= 1 && n <= 10080) { prefs.Leads[index] = n; Save(); }
                f.Text = prefs.Leads[index].ToString();
            };
            f.KeyDown += (_, e) => { if (e.Key == System.Windows.Input.Key.Enter) System.Windows.Input.Keyboard.ClearFocus(); };
        }
        Switch(pane, 12, 141, T("全天日程", "All-day events"), prefs.AllDayAlerts, v => prefs.AllDayAlerts = v, 196);
        Caption(pane, new Rect(235, 8, 175, 24), T("参与提醒的日历", "Calendars with alerts"), 13, true);
        Caption(pane, new Rect(236, 40, 176, 25), "Outlook  ·  " + T("默认日历", "Default"), 11, true);
        Pill(pane, new Rect(236, 74, 171, 26), prefs.Outlook ? T("断开 Outlook", "Disconnect Outlook") : T("连接经典 Outlook", "Connect classic Outlook"), () =>
        {
            prefs.Outlook = !prefs.Outlook;
            if (!prefs.Outlook) { prefs.Plans.RemoveAll(p => p.Remote); syncStatus = ""; }
            Changed();
            if (prefs.Outlook) _ = Sync();
        }, true);
        if (prefs.Outlook) Pill(pane, new Rect(236, 108, 171, 24), T("刷新", "Sync"), () => _ = Sync());
        Caption(pane, new Rect(236, 138, 176, 26), syncing ? T("同步中", "Syncing") : syncStatus, 10, false, Subtle);
    }

    void Strike(Canvas row, Plan task, TextBlock label)
    {
        task.Done = !task.Done;
        if (!task.Done || !SystemParameters.ClientAreaAnimation) { Changed(); return; }
        Save();
        row.IsHitTestVisible = false;
        var length = Math.Min(label.ActualWidth, Math.Max(12, label.DesiredSize.Width));
        var line = Place(row, new Border { Background = Ink }, new Rect(25, 15, 0, 1.5));
        var runner = Place(row, Picture("strike0"), new Rect(10, 1, 30, 30));
        var watch = System.Diagnostics.Stopwatch.StartNew();
        var tick = new System.Windows.Threading.DispatcherTimer { Interval = TimeSpan.FromMilliseconds(25) };
        tick.Tick += (_, _) =>
        {
            var t = Math.Min(1, watch.Elapsed.TotalSeconds / .82);
            var distance = t * t * (3 - 2 * t) * length;
            line.Width = distance;
            Canvas.SetLeft(runner, 10 + distance);
            runner.Source = Load("strike" + ((int)distance % 34));
            runner.Opacity = Math.Min(1, Math.Min(t * 14, (1 - t) * 8));
            if (t >= 1 || !row.IsLoaded)
            {
                tick.Stop();
                if (row.IsLoaded && !Editing) Open(page);
                else { row.IsHitTestVisible = true; label.TextDecorations = TextDecorations.Strikethrough; }
            }
        };
        tick.Start();
    }

    void AgendaPane(bool create)
    {
        double w = prefs.Dark ? 274 : 245;
        double x = w + 30, rw = 521 - x;
        Place(body, new Border { Background = Line }, new Rect(x - 8, 10, 1.5, 182));
        var today = TodayTasks().ToList();
        var earlier = prefs.Plans.Where(p => !p.Event && !p.Done && p.Day.Date < DateTime.Today).ToList();
        Caption(body, new Rect(16, 7, 105, 20), T("今日计划", "Today's Tasks"), 13, true);
        Caption(body, new Rect(w - 14, 8, 32, 19), $"{today.Count(p => p.Done)}/{today.Count}", 10, true);
        if (today.Any(p => p.Done)) Pill(body, new Rect(w - 62, 7, 43, 20), T("清除", "Clear"), () =>
        {
            prefs.Plans.RemoveAll(p => !p.Event && p.Done && p.Day.Date == DateTime.Today); Changed();
        }, false, 10);
        if (earlier.Count > 0) Pill(body, new Rect(w - 117, 7, 52, 20), T("转入", "Carry") + " " + earlier.Count, () =>
        {
            foreach (var p in earlier) p.Day = DateTime.Today;
            Changed();
        }, false, 10);
        var list = new StackPanel();
        Place(body, new ScrollViewer { Content = list, VerticalScrollBarVisibility = ScrollBarVisibility.Auto }, new Rect(15, 31, w, 128));
        if (today.Count == 0)
        {
            Place(body, Picture("head"), new Rect(15 + w / 2 - 15, 55, 30, 24));
            Caption(body, new Rect(15, 85, w, 22), T("还没有今日计划，在下方输入回车添加", "Type below and press Enter to add a task"), 10.5, false, Subtle).TextAlignment = TextAlignment.Center;
        }
        var input = Field(body, new Rect(15, 166, w - 89, 26), "", T("+ 添加一条今日计划…", "+ Add a task…"));
        var time = Field(body, new Rect(17 + w - 89, 166, 57, 26), "", "HH:mm", 5);
        Plan? editing = null;
        void Submit()
        {
            if (input.Text.Trim() == "") return;
            DateTime? due = null;
            if (time.Text.Trim() != "")
            {
                if (!TimeOnly.TryParseExact(time.Text.Trim(), "HH:mm", out var stamp)) { time.Focus(); return; }
                due = DateTime.Today.Add(stamp.ToTimeSpan()).ToUniversalTime();
            }
            if (editing == null) prefs.Plans.Add(new Plan(input.Text.Trim(), due));
            else prefs.Plans[prefs.Plans.IndexOf(editing)] = editing with { Title = input.Text.Trim(), At = due, LastLead = int.MaxValue };
            Changed();
        }
        Pill(body, new Rect(w - 11, 166, 26, 26), "+", Submit, true, 14);
        foreach (var f in new[] { input, time }) f.KeyDown += (_, e) => { if (e.Key == System.Windows.Input.Key.Enter) Submit(); };
        foreach (var p in today.OrderBy(p => p.Done))
        {
            var row = new Canvas { Height = 32 };
            list.Children.Add(row);
            var title = Caption(row, new Rect(25, 3, w - 154, 24), p.Title, 11, true, p.Done ? Subtle : Ink);
            Pill(row, new Rect(0, 4, 20, 20), p.Done ? "✓" : "", () => Strike(row, p, title), p.Done);
            title.ToolTip = p.Title;
            if (p.Done) title.TextDecorations = TextDecorations.Strikethrough;
            void Edit() { editing = p; input.Text = p.Title; time.Text = p.At?.ToLocalTime().ToString("HH:mm") ?? ""; Activate(); time.Focus(); }
            title.MouseLeftButtonDown += (_, _) => Edit();
            var action = Pill(row, new Rect(w - 126, 3, 39, 22), T("专注", "Focus"), () =>
            {
                if (end == default) { finishedMinutes = 0; focusId = p.Id; }
                Open("focus");
            }, false, 10);
            action.IsEnabled = !p.Done;
            Pill(row, new Rect(w - 84, 3, 20, 22), "×", () => { prefs.Plans.Remove(p); Changed(); });
            Pill(row, new Rect(w - 61, 3, 43, 22), p.At?.ToLocalTime().ToString("HH:mm") ?? "◷", Edit, false, 10);
        }
        Caption(body, new Rect(x, 7, rw - 25, 21), create ? T("新建日历事件", "New Event") : T("近期日程", "Upcoming Events"), 13, true);
        Pill(body, new Rect(501, 7, 20, 20), create ? "×" : "+", () => Open(create ? "tasks" : "agenda"), true, 14);
        if (create) { CreateEvent(x, rw); return; }
        var events = prefs.Plans.Where(p => p.Event && p.At?.ToLocalTime().Date >= DateTime.Today).OrderBy(p => p.At).ToList();
        if (events.Count == 0)
        {
            Caption(body, new Rect(x, 67, rw, 24), prefs.Outlook ? T("未来暂无日历日程", "No upcoming events") : T("连接系统日历", "Connect Calendar"), 12, true).TextAlignment = TextAlignment.Center;
            Pill(body, new Rect(x + rw / 2 - 64, 126, 128, 25), prefs.Outlook ? T("刷新", "Sync") : T("授权连接系统日历", "Allow Calendar access"), () =>
            {
                if (prefs.Outlook) _ = Sync(); else Open("calendar");
            }, true);
            return;
        }
        var upcoming = new StackPanel();
        Place(body, new ScrollViewer { Content = upcoming, VerticalScrollBarVisibility = ScrollBarVisibility.Auto }, new Rect(x, 31, rw, 161));
        foreach (var p in events)
        {
            var row = new Canvas { Height = 48, Background = Card, Margin = new Thickness(0, 0, 0, 4) };
            upcoming.Children.Add(row);
            Caption(row, new Rect(6, 2, rw - 84, 22), p.Title, 11, true).ToolTip = p.Title;
            Caption(row, new Rect(6, 24, rw - 84, 18), p.At?.ToLocalTime().ToString(p.AllDay ? "MM/dd" : "MM/dd HH:mm") ?? "", 10, false, Subtle);
            Pill(row, new Rect(rw - 75, 2, 54, 20), T("加到今天", "To tasks"), () => { prefs.Plans.Add(new Plan(p.Title, null)); Changed(); }, false, 10);
            Pill(row, new Rect(rw - 75, 24, 30, 20), ".ics", () => Export(p), false, 10);
            if (!p.Remote) Pill(row, new Rect(rw - 43, 24, 22, 20), "×", () => { prefs.Plans.Remove(p); Changed(); });
        }
    }

    void CreateEvent(double x, double width)
    {
        var day = DateTime.Today;
        var startAt = day.AddHours(Math.Min(22, DateTime.Now.Hour + 1));
        var title = Field(body, new Rect(x, 35, width, 25), "", T("输入事件名称（如：组会、交报告）", "Event title"));
        var dates = Place(body, new Canvas(), new Rect(x, 67, width, 24));
        var calendar = new System.Windows.Controls.Calendar { SelectedDate = day };
        var picker = new Popup { Child = calendar, PlacementTarget = dates, Placement = PlacementMode.Bottom, StaysOpen = false };
        picker.Opened += (_, _) => popup = true;
        picker.Closed += (_, _) => popup = false;
        dates.Unloaded += (_, _) => picker.IsOpen = false;
        void DateChoices()
        {
            dates.Children.Clear();
            var index = (day - DateTime.Today).Days;
            var labels = new[] { T("今天", "Today"), T("明天", "Tomorrow"), T("后天", "In 2 days"),
                index is >= 0 and <= 2 ? T("选日 ▾", "Date ▾") : day.ToString("MM/dd") + " ▾" };
            var unit = (width - 12) / 4;
            for (int i = 0; i < 4; i++)
            {
                int n = i;
                buttons["date." + n] = Pill(dates, new Rect(n * (unit + 4), 0, unit, 22), labels[n], () =>
                {
                    if (n == 3) { calendar.DisplayDate = day; picker.IsOpen = true; }
                    else calendar.SelectedDate = DateTime.Today.AddDays(n);
                }, n == index || n == 3 && index is < 0 or > 2, prefs.English ? 9 : 10);
            }
        }
        calendar.SelectedDatesChanged += (_, _) =>
        {
            if (calendar.SelectedDate is not DateTime chosen) return;
            day = chosen.Date;
            picker.IsOpen = false;
            DateChoices();
        };
        DateChoices();
        var from = Field(body, new Rect(x, 100, 64, 24), startAt.ToString("HH:mm"), "HH:mm", 5);
        Caption(body, new Rect(x + 68, 100, 13, 24), "–");
        var until = Field(body, new Rect(x + 82, 100, 64, 24), startAt.AddHours(1).ToString("HH:mm"), "HH:mm", 5);
        bool allDay = false;
        var toggle = Place(body, new Canvas(), new Rect(x + 153, 100, width - 153, 24));
        void AllDay()
        {
            toggle.Children.Clear();
            from.IsEnabled = until.IsEnabled = !allDay;
            from.Opacity = until.Opacity = allDay ? .45 : 1;
            buttons["date.all"] = Pill(toggle, new Rect(0, 0, width - 153, 24), T("全天", "All day"),
                () => { allDay = !allDay; AllDay(); }, allDay);
        }
        AllDay();
        var error = Caption(body, new Rect(x, 130, width, 20), "", 10, false, Subtle);
        void Add(bool remote)
        {
            if (title.Text.Trim() == "") { error.Text = T("请先输入日程名称", "Enter an event title"); title.Focus(); return; }
            if (!TimeOnly.TryParseExact(allDay ? "00:00" : from.Text, "HH:mm", out var a) ||
               !TimeOnly.TryParseExact(allDay ? "00:00" : until.Text, "HH:mm", out var b))
            {
                error.Text = T("请输入 HH:mm", "Enter HH:mm"); return;
            }
            var p = new Plan(title.Text.Trim(), day.Add(a.ToTimeSpan()).ToUniversalTime(), true)
            { AllDay = allDay, Duration = allDay ? 1440 : Math.Max(5, (int)(b - a).TotalMinutes) };
            if (remote) { if (syncing) { error.Text = T("同步中", "Syncing"); return; } _ = Sync(p); }
            else { prefs.Plans.Add(p); Save(); }
            Open("tasks");
        }
        title.KeyDown += (_, e) => { if (e.Key == System.Windows.Input.Key.Enter) Add(prefs.Outlook); };
        if (!testing) { Activate(); title.Focus(); }
        Pill(body, new Rect(x, 154, 62, 26), T("取消", "Cancel"), () => Open("tasks"));
        buttons["date.save"] = Pill(body, new Rect(x + 66, 154, width - 66, 26), prefs.Outlook ? T("写入 Outlook", "Save to Outlook") : T("保存日程", "Save event"), () => Add(prefs.Outlook), true);
        if (prefs.Outlook) Pill(body, new Rect(x + width - 78, 128, 78, 20), T("本地保存", "Save locally"), () => Add(false), false, 10);
    }

    int? Due(Plan p, DateTime now)
    {
        if (p.Done || p.At is not DateTime at) return null;
        if (!p.Event) return at <= now && p.LastLead > 0 ? 0 : null;
        if (p.AllDay) return prefs.AllDayAlerts && p.LastLead > 0 && at.ToLocalTime().Date == now.ToLocalTime().Date &&
            now >= activeSince.AddSeconds(4) ? 0 : null;
        if (at <= now) return null;
        var enabled = new[] { prefs.DayBefore, prefs.HourBefore, prefs.HalfHour };
        foreach (var lead in prefs.Leads.Where((_, i) => enabled[i]).OrderBy(m => m))
        {
            DateTime fire = lead % 1440 == 0 ? at.ToLocalTime().AddDays(-lead / 1440).ToUniversalTime() : at.AddMinutes(-lead);
            if (fire >= p.Seen && fire <= now && p.LastLead > lead) return lead;
        }
        return null;
    }

    void AlertPane()
    {
        var p = alert!;
        var balloon = Place(body, new Canvas { Background = ColorOf(0xFFFEFA) }, new Rect(Away ? Math.Clamp(frogX - 140, 12, 254) : 126, 6, 264, 64));
        var darkInk = ColorOf(0x221F1A);
        Caption(balloon, new Rect(8, 3, 246, 25), p.Event ? p.Title : T($"「{p.Title}」做完了嘛？", $"Finished “{p.Title}”?"), 12, true, darkInk).ToolTip = p.Title;
        Caption(balloon, new Rect(8, 33, 120, 22), p.At?.ToLocalTime().ToString("MM/dd HH:mm") ?? "", 10, false, darkInk);
        void Finish() { alert = null; autoExpanded = false; Save(); Open("home"); }
        void Reschedule(DateTime? due)
        {
            int i = prefs.Plans.IndexOf(p);
            if (i >= 0) prefs.Plans[i] = p with { At = due, LastLead = int.MaxValue };
            Finish();
        }
        void ClearActions()
        {
            while (balloon.Children.Count > 1) balloon.Children.RemoveAt(1);
        }
        void ActionButton(int x, int w, string label, Action action, bool primary = false) =>
            Pill(balloon, new Rect(x, 33, w, 22), label, action, primary, 10);
        void Custom()
        {
            ClearActions();
            var f = Field(balloon, new Rect(8, 33, 80, 22), DateTime.Now.AddMinutes(30).ToString("HH:mm"), "HH:mm", 5);
            void Set()
            {
                if (!TimeOnly.TryParseExact(f.Text, "HH:mm", out var time)) { f.Focus(); return; }
                var next = DateTime.Today.Add(time.ToTimeSpan());
                Reschedule((next <= DateTime.Now ? next.AddDays(1) : next).ToUniversalTime());
            }
            f.KeyDown += (_, e) => { if (e.Key == System.Windows.Input.Key.Enter) Set(); };
            ActionButton(96, 74, T("确认", "Set"), Set, true);
            ActionButton(177, 76, T("返回", "Back"), Postpone);
            Activate(); f.Focus();
        }
        void Postpone()
        {
            ClearActions();
            ActionButton(8, 42, T("+15分", "+15m"), () => Reschedule(Now.AddMinutes(15)));
            ActionButton(54, 42, T("+30分", "+30m"), () => Reschedule(Now.AddMinutes(30)));
            ActionButton(100, 42, T("+1小时", "+1 hr"), () => Reschedule(Now.AddHours(1)));
            ActionButton(146, 45, T("自定义", "Custom"), Custom);
            ActionButton(195, 58, T("取消提醒", "Clear alert"), () => Reschedule(null));
        }
        if (!p.Event)
        {
            ActionButton(178, 36, "✓", () => { p.Done = true; Finish(); }, true);
            ActionButton(219, 34, "✕", Postpone);
        }
        else
        {
            if (!p.AllDay && prefs.Leads.Any(m => m < p.LastLead))
                ActionButton(127, 64, T("跳过后续", "Skip next"), () => { p.LastLead = 0; Finish(); });
            ActionButton(195, 58, T("知道了 ✓", "Got it ✓"), Finish, true);
        }
    }
}
