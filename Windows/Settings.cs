using System;
using System.Diagnostics;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;

partial class Room
{
    Canvas pane = new();
    bool popup;
    bool Editing => popup || Keyboard.FocusedElement is TextBox || Mouse.Captured != null && IsMouseCaptureWithin;
    TextBox Field(Canvas host, Rect rect, string value, string hint, int length = 140)
    {
        var box = Place(host, new TextBox
        {
            Text = value,
            FontSize = 11,
            VerticalContentAlignment = VerticalAlignment.Center,
            Padding = new Thickness(4, 0, 4, 0),
            CaretBrush = Ink,
            Background = Card,
            BorderBrush = Line,
            Foreground = Ink,
            ToolTip = hint,
            MaxLength = length
        }, rect);
        var prompt = Caption(host, new Rect(rect.X + 6, rect.Y, rect.Width - 10, rect.Height), hint, 10.5, false, Subtle);
        ((Border)prompt.Parent).IsHitTestVisible = false;
        void ShowHint() => prompt.Visibility = box.Text.Length == 0 ? Visibility.Visible : Visibility.Hidden;
        box.TextChanged += (_, _) => ShowHint();
        ShowHint();
        box.PreviewMouseDown += (_, _) => Activate();
        box.GotKeyboardFocus += (_, _) => box.SelectAll();
        box.KeyDown += (_, e) => { if (e.Key == Key.Escape) { Keyboard.ClearFocus(); e.Handled = true; } };
        return box;
    }

    void Settings()
    {
        Layer(body, "side-" + page, new Rect(0, 0, 112, 204));
        foreach (var (id, title) in new[] {("settings",T("通用与外观","General")),("weather",T("窗外天气","Weather")),
            ("calendar",T("日历与提醒","Calendar")),("routine",T("陪伴与作息","Routine")),("updates",T("软件更新","Updates"))})
            Hit(body, "side." + id, title, () => Open(id));
        pane = Place(body, new Canvas { Background = Paper, ClipToBounds = true }, new Rect(112, 0, 424, 204));
        switch (page)
        {
            case "weather": WeatherPane(); return;
            case "routine": RoutinePane(); return;
            case "calendar": CalendarPane(); return;
            case "updates":
                Caption(pane, new Rect(20, 16, 370, 28), T("软件更新", "Software updates"), 15, true);
                Caption(pane, new Rect(20, 46, 365, 22), "Naifrog  ·  " + current, 12, false, Subtle);
                Switch(pane, 20, 85, T("自动检查更新", "Automatically check for updates"), prefs.Auto, v => prefs.Auto = v, 348);
                Pill(pane, new Rect(20, 129, 145, 30), T("检查更新", "Check for updates"), async () => await Check(true), true);
                Pill(pane, new Rect(176, 129, 118, 30), T("历史版本", "Release history"), () => Process.Start(new ProcessStartInfo(Releases) { UseShellExecute = true }));
                Pill(pane, new Rect(306, 129, 88, 30), T("退出奶蛙", "Quit"), Close);
                return;
        }
        Layer(pane, "general", new Rect(0, 0, 424, 204));
        foreach (var (id, name) in new[] { ("dark", T("深色刘海", "Dark Milano")), ("light", T("小屋同色", "Light Wood")) })
            Hit(pane, "general." + id, name, () => { prefs.Dark = id == "dark"; Changed(); });
        foreach (var (id, title) in new[] { ("zh", "简体中文"), ("en", "English") })
            Hit(pane, "general." + id, title, () => { prefs.English = id == "en"; if (!testing) MenuItems(); Changed(); });
        Hit(pane, "general.flow", T("到点心流正计时", "Extend focus time"), () => { prefs.Flow = !prefs.Flow; Changed(); }, "flow" + Toggle(prefs.Flow));
        Hit(pane, "general.pin", T("移开鼠标保持展开", "Keep room open"), () => { pinned = !pinned; if (!testing) MenuItems(); Open(page); }, "pin" + Toggle(pinned));
        Hit(pane, "general.hover", T("悬停自动展开", "Open on hover"), () => { prefs.Hover = !prefs.Hover; Changed(); }, "hover" + Toggle(prefs.Hover));
        foreach (int w in new[] { 512, 560, 640 })
            Hit(pane, "general." + w, w.ToString(), () => { prefs.Size = w; Changed(); }, w + Toggle(prefs.Size == w));
        foreach (string id in new[] { "hidden", "head" })
            Hit(pane, "general." + id, id, () => { prefs.CollapsedMode = id; Changed(); }, id + Toggle(prefs.CollapsedMode == id));
        var options = new[]{("esc_space",T("Esc / 空格","Esc / Space")),("esc",T("仅 Esc","Esc only")),("alt_space","Alt + Space"),
            ("off",T("关闭","Off")),("custom",T("自定义","Custom"))};
        var titleText = FormatDismissKey(prefs);
        foreach (var (key, label) in options) if (key == prefs.DismissKey && key != "custom") titleText = label;
        var menu = new ContextMenu();
        menu.Opened += (_, _) => popup = true;
        menu.Closed += (_, _) => popup = false;
        foreach (var (key, label) in options)
        {
            var item = new MenuItem { Header = label, IsChecked = prefs.DismissKey == key };
            item.Click += (_, _) =>
            {
                recordingShortcut = key == "custom";
                if (!recordingShortcut) prefs.DismissKey = key;
                Changed();
                if (recordingShortcut) Activate();
            };
            menu.Items.Add(item);
        }
        var shortcut = Pill(pane, Box("general.shortcut"), recordingShortcut ? T("请按键…", "Press a key…") : titleText + " ▾", () => menu.IsOpen = true, false, 10);
        menu.PlacementTarget = shortcut;
        menu.Placement = System.Windows.Controls.Primitives.PlacementMode.Bottom;
    }
    void Switch(Canvas host, double x, double y, string label, bool on, Action<bool> set, double width)
    {
        Caption(host, new Rect(x, y, width - 36, 20), label, 11, true);
        Layer(host, "flow" + Toggle(on), new Rect(x + width - 28, y, 28, 18));
        Place(host, Control(label, () => { set(!on); Changed(); }, clear: true), new Rect(x, y, width, 20));
    }
    void RoutinePane()
    {
        Layer(pane, "routine", new Rect(0, 0, 424, 204));
        void ToggleRow(string id, string label, bool on, Action<bool> set)
            => Hit(pane, "routine." + id, label, () => { set(!on); activeSince = Now; idleShown = false; Changed(); }, "flow" + Toggle(on));
        ToggleRow("idle", T("久置提醒", "Idle alert"), prefs.Idle > 0, v => prefs.Idle = v ? prefs.IdleInterval : 0);
        ToggleRow("typing", T("键盘输入重置计时", "Typing resets timer"), prefs.Typing, v => prefs.Typing = v);
        ToggleRow("quiet", T("久置免打扰", "Quiet hours"), prefs.Quiet, v => prefs.Quiet = v);
        ToggleRow("mute", T("敲玻璃静音", "Mute knocks"), prefs.Mute, v => prefs.Mute = v);
        ToggleRow("sleep", T("奶蛙自动作息", "Auto bedtime"), prefs.Sleep, v => prefs.Sleep = v);
        void SetIdle(int n)
        {
            prefs.IdleInterval = Math.Clamp(n, 1, 1440);
            if (prefs.Idle > 0) prefs.Idle = prefs.IdleInterval;
            activeSince = Now;
            idleShown = false;
        }
        foreach (int n in new[] { 3, 5, 10, 15, 30 })
            Pill(pane, Box("routine." + n), n.ToString(), () => { SetIdle(n); Changed(); }, n == prefs.IdleInterval);
        foreach (var (id, delta) in new[] { ("minus", -1), ("plus", 1) })
            Pill(pane, Box("routine." + id), delta < 0 ? "−" : "+", () => { SetIdle(prefs.IdleInterval + delta); Changed(); });
        foreach (string id in new[] { "minutes", "bed", "wake" })
        {
            string Value() => id == "minutes" ? prefs.IdleInterval.ToString() :
                TimeSpan.FromMinutes(id == "bed" ? prefs.Bed : prefs.Wake).ToString(@"hh\:mm");
            var field = Field(pane, Box("routine." + id), Value(), id == "minutes" ? "1–1440" : "HH:mm", 5);
            field.TextAlignment = TextAlignment.Center;
            field.BorderThickness = new Thickness(0);
            field.LostKeyboardFocus += (_, _) =>
            {
                if (field.Text == Value()) return;
                if (id == "minutes") { if (int.TryParse(field.Text, out int n)) SetIdle(n); }
                else if (TimeOnly.TryParseExact(field.Text, "HH:mm", out var time))
                {
                    int m = time.Hour * 60 + time.Minute;
                    if (id == "bed") prefs.Bed = m; else prefs.Wake = m;
                }
                field.Text = Value();
                Save();
            };
            field.KeyDown += (_, e) => { if (e.Key == Key.Enter) { Keyboard.ClearFocus(); Open("routine"); } };
        }
        var demo = Pill(pane, Box("routine.preview"), T("立即试播", "Preview"), () => StartShow(true), true);
        demo.IsEnabled = !Away && !asleep;
        if (!demo.IsEnabled) demo.Opacity = .45;
        if (Away) Caption(pane, new Rect(14, 149, 308, 20), T("奶蛙自由活动中，回座后重新计时", "Roaming · Timers restart on return"), 11, true).Background = Card;
    }
}
