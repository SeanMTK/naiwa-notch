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

record Plan(string Title, DateTime? At, bool Event = false, bool Remote = false, string? Key = null)
{
    public string Id { get; init; } = Guid.NewGuid().ToString("N");
    public int LastLead { get; set; } = int.MaxValue;
}

partial class Preferences
{
    public List<Plan> Plans { get; set; } = new();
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
            entry.Duration = 30;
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
            if (allDay) local = local.Date.AddHours(9);
            var at = local.ToUniversalTime();
            var title = (string?)item.Subject ?? "–";
            result.Add(new Plan(title, at, true, true, (string)item.EntryID + ":" + at.Ticks));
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
                entry.LastLead = prefs.Plans.FirstOrDefault(p => p.Remote && p.Key == entry.Key)?.LastLead ?? int.MaxValue;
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
            if (page == "agenda") Open("agenda");
        }
    }

    static string CalendarFile(Plan p)
    {
        static string Stamp(DateTime t) => t.ToUniversalTime().ToString("yyyyMMdd'T'HHmmss'Z'", CultureInfo.InvariantCulture);
        var name = p.Title.Replace("\\", "\\\\").Replace(",", "\\,").Replace(";", "\\;").Replace("\r", "").Replace("\n", "\\n");
        return string.Join("\r\n", new[]{"BEGIN:VCALENDAR","VERSION:2.0","PRODID:-//Naifrog//Calendar//EN","BEGIN:VEVENT",
            "UID:"+p.Id+"@naifrog","DTSTAMP:"+Stamp(Now),"DTSTART:"+Stamp(p.At!.Value),"DTEND:"+Stamp(p.At.Value.AddMinutes(30)),
            "SUMMARY:"+name,"END:VEVENT","END:VCALENDAR",""});
    }
    void Export(Plan p)
    {
        var dialog = new Microsoft.Win32.SaveFileDialog { FileName = "Naifrog.ics", Filter = "Calendar|*.ics" };
        if (dialog.ShowDialog(this) == true) File.WriteAllText(dialog.FileName, CalendarFile(p), new UTF8Encoding(false));
    }

    void AgendaPane(bool events)
    {
        var row = Row();
        ButtonOn(row, T("待办", "Tasks"), () => Open("tasks"));
        ButtonOn(row, T("日历", "Calendar"), () => Open("agenda"));
        if (events)
        {
            ButtonOn(row, prefs.Outlook ? T("断开 Outlook", "Disconnect Outlook") : T("连接经典 Outlook", "Connect classic Outlook"), () =>
            {
                prefs.Outlook = !prefs.Outlook;
                if (!prefs.Outlook) { prefs.Plans.RemoveAll(p => p.Remote); syncStatus = ""; }
                Save(); Open("agenda");
                if (prefs.Outlook) _ = Sync();
            });
            if (prefs.Outlook) ButtonOn(row, T("刷新", "Sync"), () => _ = Sync());
            row = Row();
            void Lead(string label, bool enabled, Action<bool> set)
            {
                var b = new CheckBox { Content = label, IsChecked = enabled, Foreground = Ink, Margin = new Thickness(5) };
                b.Click += (_, _) => { set(b.IsChecked == true); Save(); };
                row.Children.Add(b);
            }
            row.Children.Add(LabelOf(T("提前", "Before")));
            Lead(T("一天", "1d"), prefs.DayBefore, v => prefs.DayBefore = v);
            Lead(T("一小时", "1h"), prefs.HourBefore, v => prefs.HourBefore = v);
            Lead(T("半小时", "30m"), prefs.HalfHour, v => prefs.HalfHour = v);
            row.Children.Add(LabelOf(syncing ? T("同步中", "Syncing") : syncStatus));
        }
        var input = new TextBox { Width = 230, MaxLength = 140, Padding = new Thickness(4), ToolTip = T("输入标题", "Enter title") };
        var date = new DatePicker { SelectedDate = DateTime.Today, Width = 140 };
        var time = new TextBox
        {
            Width = 65,
            Text = events ? DateTime.Now.AddMinutes(30).ToString("HH:mm") : "",
            Padding = new Thickness(4),
            ToolTip = T("HH:mm，待办可留空", "HH:mm, optional for tasks")
        };
        if (events) date.SelectedDate = DateTime.Now.AddMinutes(30).Date;
        row = Row();
        row.Children.Add(input); row.Children.Add(date); row.Children.Add(time);
        bool ReadTime(out DateTime? at)
        {
            at = null;
            if (!events && time.Text.Trim() == "") return true;
            if (!TimeOnly.TryParseExact(time.Text.Trim(), "HH:mm", out var hour) || date.SelectedDate == null)
            {
                time.Background = System.Windows.Media.Brushes.MistyRose; return false;
            }
            at = date.SelectedDate.Value.Date.Add(hour.ToTimeSpan()).ToUniversalTime();
            return true;
        }
        void Add(bool remote)
        {
            if (input.Text.Trim() == "" || !ReadTime(out var at)) return;
            var plan = new Plan(input.Text.Trim(), at, events);
            if (remote) { if (!syncing) { _ = Sync(plan); Open("agenda"); } return; }
            prefs.Plans.Add(plan); Save(); Open(page);
        }
        ButtonOn(row, T("添加", "Add"), () => Add(false));
        input.KeyDown += (_, e) => { if (e.Key == System.Windows.Input.Key.Enter) Add(false); };
        if (events && prefs.Outlook && !syncing) ButtonOn(Row(), T("新建到 Outlook（30 分钟）", "Create in Outlook (30 min)"), () => Add(true));
        if (!events) Row().Children.Add(LabelOf(T("右侧填 HH:mm 设提醒，点铃铛将所选时间应用到已有待办", "Enter HH:mm for alerts. Apply the chosen time with ⏱.")));
        var list = new StackPanel();
        foreach (var p in prefs.Plans.Where(p => p.Event == events).OrderBy(p => p.At ?? DateTime.MaxValue))
        {
            var line = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 2, 0, 2) };
            var label = LabelOf((p.Remote ? "◉ " : "") + (p.At?.ToLocalTime().ToString("MM/dd HH:mm ") ?? "") + p.Title);
            label.Width = events ? 325 : 267; label.TextTrimming = TextTrimming.CharacterEllipsis; label.ToolTip = p.Title;
            line.Children.Add(label);
            if (!events)
            {
                ButtonOn(line, "⏱", () => { if (ReadTime(out var at)) { prefs.Plans[prefs.Plans.IndexOf(p)] = p with { At = at, LastLead = int.MaxValue }; Save(); Open(page); } });
                ButtonOn(line, T("专注", "Focus"), () => { if (end == default) { focusId = p.Id; Open("focus"); } });
                ButtonOn(line, T("明天", "Tomorrow"), () => { prefs.Plans[prefs.Plans.IndexOf(p)] = p with { At = DateTime.Today.AddDays(1).Add(p.At?.ToLocalTime().TimeOfDay ?? TimeSpan.FromHours(9)).ToUniversalTime(), LastLead = int.MaxValue }; Save(); Open(page); });
            }
            else ButtonOn(line, ".ics", () => Export(p));
            if (!p.Remote) ButtonOn(line, events ? "×" : "✓", () => { prefs.Plans.Remove(p); Save(); Open(page); });
            list.Children.Add(line);
        }
        stack.Children.Add(new ScrollViewer { Content = list, Height = 145, Width = 524, VerticalScrollBarVisibility = ScrollBarVisibility.Auto });
    }
    int? Due(Plan p, DateTime now)
    {
        if (!p.At.HasValue) return null;
        double left = (p.At.Value - now).TotalMinutes;
        if (p.Event && left < -30) return null;
        if (left <= 0) return p.LastLead > 0 ? 0 : null;
        if (!p.Event) return null;
        foreach (var (m, on) in new[] { (30, prefs.HalfHour), (60, prefs.HourBefore), (1440, prefs.DayBefore) })
            if (on && left <= m && p.LastLead > m) return m;
        return null;
    }
    void AlertPane()
    {
        var p = alert!;
        var title = LabelOf(p.At?.ToLocalTime().ToString("MM/dd HH:mm ") + p.Title);
        title.Width = 310; title.TextTrimming = TextTrimming.CharacterEllipsis; title.ToolTip = p.Title;
        var row = Row();
        row.Children.Add(title);
        void Finish() { alert = null; Save(); Open("home"); }
        ButtonOn(row, p.Event ? T("知道了", "OK") : T("完成", "Done"), () => { if (!p.Event) prefs.Plans.Remove(p); Finish(); });
        if (!p.Event)
        {
            ButtonOn(row, "+10 min", () => { prefs.Plans[prefs.Plans.IndexOf(p)] = p with { At = Now.AddMinutes(10), LastLead = int.MaxValue }; Finish(); });
            ButtonOn(row, "×", Finish);
        }
    }
}
