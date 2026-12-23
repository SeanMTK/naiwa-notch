using System;
using System.IO;
using System.Linq;
using System.Collections.Generic;
using System.Diagnostics;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using Forms = System.Windows.Forms;

partial class Preferences
{
    public bool English { get; set; }
    public bool Dark { get; set; }
    public bool Auto { get; set; } = true;
    public int Water { get; set; }
    public int Move { get; set; }
    public string FocusDay { get; set; } = "";
    public int Sessions { get; set; }
    public int TotalMinutes { get; set; }
    public int Focus { get; set; } = 25;
    public List<string> Tasks { get; set; } = new();
    public string CollapsedMode { get; set; } = "hidden";
    public double HeadX { get; set; } = 0.5;
    public bool Guided { get; set; }
    public string DismissKey { get; set; } = "esc_space";
    public uint DismissVk { get; set; } = 0x1B;
    public uint DismissMod { get; set; }
    public string DismissLabel { get; set; } = "";
}

partial class Room : Window
{
    static readonly string folder = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Naifrog");
    static readonly string file = Path.Combine(folder, "settings.json");
    readonly Preferences prefs;
    readonly bool testing;
    bool shortBreak;
    DateTime? paused;
    DateTime bannerAt;
    int planned;
    static readonly int[] ReminderMinutes = { 5, 15, 30, 60 };
    static readonly int[] FocusMinutes = { 15, 30, 45, 60 };
    TextBlock LabelOf(string text) => new() { Text = text, Foreground = Ink, Margin = new Thickness(4), VerticalAlignment = VerticalAlignment.Center };
    readonly Forms.NotifyIcon tray = new();
    readonly DispatcherTimer timer = new();
    readonly StackPanel stack = new();
    readonly Image overlay = new();
    readonly TextBlock clock = new() { VerticalAlignment = VerticalAlignment.Center };
    readonly Queue<string> pending = new();
    string page = "", animation = "";
    bool pinned, busy, confirm, autoExpanded, recordingShortcut, draggingHead, headMoved;
    DateTime end, water, move, leave, checkAt, start, edgeHoverSince;
    double headDragStartX, headDragOrigLeft;
    static DateTime Now => DateTime.UtcNow;
    string T(string cn, string en) => prefs.English ? en : cn;
    Brush Ink => prefs.Dark ? Brushes.Ivory : Brushes.SaddleBrown;
    static Brush Gold => Brushes.Moccasin;
    static string Asset(string name) => Path.Combine(AppContext.BaseDirectory, "Scenes", name + ".png");
    string Theme => prefs.Dark ? "dark" : "light";
    static BitmapImage Load(string name) => new(new Uri(Asset(name)));

    [STAThread]
    public static int Main(string[] args)
    {
        if (args.Length == 3 && args[0] == "--verify")
            return Valid(File.ReadAllBytes(args[1]), Convert.FromBase64String(File.ReadAllText(args[2]))) ? 0 : 1;
        var app = new Application();
        if (Array.IndexOf(args, "--test") >= 0)
        {
            var test = new Room(true);
            test.Show();
            test.CheckFeatures();
            foreach (bool en in new[] { true, false }) foreach (bool dark in new[] { true, false })
            {
                test.prefs.English = en;
                test.prefs.Dark = dark;
                foreach (string tab in new[] { "", "home", "tasks", "settings", "focus", "agenda", "weather", "routine", "music" })
                {
                    test.Open(tab);
                    test.UpdateLayout();
                }
                foreach (string act in new[] { "water", "move", "jump" })
                {
                    test.Play(act);
                    for (int i = 0; i < Count(act); i++) test.Frame(i);
                    test.start = Now.AddMinutes(-1);
                    test.Tick();
                    if (act != "jump" && !test.confirm) return 2;
                    test.Done();
                }
            }
            test.Close();
            return 0;
        }
        using var mutex = new System.Threading.Mutex(true, @"Local\Naifrog.Notch", out bool first);
        if (!first) return 0;
        return app.Run(new Room(false));
    }

    Room(bool test)
    {
        testing = test;
        prefs = new();
        if (!test && File.Exists(file))
        {
            try { prefs = JsonSerializer.Deserialize<Preferences>(File.ReadAllText(file)) ?? new(); }
            catch (Exception) { MessageBox.Show("无法读取设置 / Could not read settings"); }
        }
        if (prefs.Tasks.Count > 0)
        {
            prefs.Plans.AddRange(prefs.Tasks.Select(t => new Plan(t, null)));
            prefs.Tasks.Clear();
            Save();
        }
        WindowStyle = WindowStyle.None;
        AllowsTransparency = Topmost = true;
        ShowInTaskbar = ShowActivated = false;
        Background = Brushes.Transparent;
        SizeToContent = SizeToContent.Height;
        FontFamily = new FontFamily("Segoe UI, Microsoft YaHei UI");
        FontSize = 13;
        Content = new Border { Child = stack, CornerRadius = new CornerRadius(0, 0, 14, 14), Padding = new Thickness(0, 0, 0, 5) };
        MouseEnter += (_, _) =>
        {
            if (page == "" && prefs.CollapsedMode == "head" && !draggingHead && prefs.Hover && stage == null && !FullScreen())
                edgeHoverSince = Now;
        };
        MouseLeave += (_, _) =>
        {
            edgeHoverSince = default;
            leave = Now.AddMilliseconds(520);
        };
        PreviewKeyDown += OnWindowPreviewKeyDown;
        SourceInitialized += (_, _) => HookHotKeys();
        Closed += (_, _) => { ClearDismissHotKeys(); timer.Stop(); stage?.Close(); tray.Dispose(); foreach (var tap in taps) tap.Dispose(); };
        water = Now.AddMinutes(prefs.Water);
        move = Now.AddMinutes(prefs.Move);
        Open("");
        if (test) return;
        tray.Icon = System.Drawing.Icon.ExtractAssociatedIcon(Environment.ProcessPath!);
        tray.Text = "Naifrog";
        tray.Visible = true;
        tray.MouseClick += (_, e) => Dispatcher.InvokeAsync(() =>
        {
            if (e.Button == Forms.MouseButtons.Left)
            {
                if (page == "") { Open("home"); Activate(); }
                else Open("");
            }
        });
        MenuItems();
        if (!prefs.Guided && prefs.CollapsedMode == "hidden")
        {
            prefs.Guided = true;
            Save();
            tray.ShowBalloonTip(4500, "Naifrog",
                T("鼠标移到屏幕最上方正中，或点击托盘图标即可呼出奶蛙",
                  "Move cursor to top center or click the tray icon to open Naifrog"),
                Forms.ToolTipIcon.Info);
        }
        checkAt = Now.AddSeconds(15);
        timer.Tick += (_, _) => Tick();
        timer.Interval = TimeSpan.FromMilliseconds(100);
        timer.Start();
    }

    void MenuItems()
    {
        tray.ContextMenuStrip?.Dispose();
        var menu = new Forms.ContextMenuStrip();
        menu.Items.Add(T("日历", "Calendar"), null, (_, _) => Open("agenda"));
        menu.Items.Add(T("音乐", "Music"), null, (_, _) => Open("music"));
        menu.Items.Add(T("天气", "Weather"), null, (_, _) => Open("weather"));
        menu.Items.Add(T("作息", "Routine"), null, (_, _) => Open("routine"));
        menu.Items.Add(T("设置", "Settings"), null, (_, _) => Open("settings"));
        menu.Items.Add(T("检查更新", "Check for Updates"), null, async (_, _) => await Check(true));
        menu.Items.Add(T("退出", "Quit"), null, (_, _) => Close());
        tray.ContextMenuStrip = menu;
    }

    void Save()
    {
        if (testing) return;
        Directory.CreateDirectory(folder);
        File.WriteAllText(file + ".tmp", JsonSerializer.Serialize(prefs));
        File.Move(file + ".tmp", file, true);
    }

    StackPanel Row()
    {
        var row = new StackPanel
        {
            Orientation = Orientation.Horizontal,
            HorizontalAlignment = HorizontalAlignment.Center,
            Margin = new Thickness(0, 4, 0, 4)
        };
        stack.Children.Add(row);
        return row;
    }

    static void ButtonOn(Panel row, string title, Action action)
    {
        var b = new Button
        {
            Content = title,
            Margin = new Thickness(3, 0, 3, 0),
            BorderThickness = new Thickness(0),
            Padding = new Thickness(7, 5, 7, 5),
            Background = Gold,
            Foreground = Brushes.SaddleBrown,
            Cursor = System.Windows.Input.Cursors.Hand
        };
        b.Click += (_, _) => action();
        row.Children.Add(b);
    }

    void Minutes(string label, int value, Action<int> apply, int min = 0, int max = 240, int[]? choices = null)
    {
        var row = Row();
        row.Children.Add(new TextBlock { Text = label, Width = 190, Foreground = Ink, VerticalAlignment = VerticalAlignment.Center });
        var box = new TextBox { Text = value.ToString(), Width = 55, MaxLength = 4, Padding = new Thickness(4) };
        row.Children.Add(box);
        box.TextChanged += (_, _) =>
        {
            bool ok = int.TryParse(box.Text, out int n) && n >= min && n <= max;
            box.Background = ok ? Brushes.White : Brushes.MistyRose;
            if (ok) { apply(n); Save(); }
        };
        if (choices != null)
        {
            foreach (var m in choices) ButtonOn(row, m + "m", () => { box.Text = m.ToString(); });
        }
        box.LostFocus += (_, _) =>
        {
            if (box.Background == Brushes.MistyRose) box.Text = value.ToString();
        };
    }

    double HeadLeftFor(double fraction)
    {
        var area = SystemParameters.WorkArea;
        double minX = area.Left + 6;
        double maxX = Math.Max(minX, area.Right - 6 - 34);
        return Math.Round(minX + (maxX - minX) * Math.Clamp(fraction, 0, 1));
    }

    double HeadFractionFor(double left)
    {
        var area = SystemParameters.WorkArea;
        double minX = area.Left + 6;
        double maxX = Math.Max(minX, area.Right - 6 - 34);
        return maxX > minX ? Math.Clamp((left - minX) / (maxX - minX), 0, 1) : 0.5;
    }

    void Open(string tab)
    {
        if (stage != null || ((busy || confirm || alert != null) && tab != "home")) return;
        if (tab != "music") seek = null;
        if (tab != "settings") recordingShortcut = false;
        if (tab != "home") autoExpanded = false;
        question = -1;
        motionClock.Reset();
        page = tab;
        if (tab != "home") SettleVisit();
        edgeHoverSince = default;
        leave = Now.AddSeconds(2);
        stack.Children.Clear();
        if (clock.Parent is Panel parent) parent.Children.Remove(clock);
        if (overlay.Parent is Panel old) old.Children.Remove(overlay);
        var border = (Border)Content;
        if (tab == "")
        {
            SyncDismissHotKeys();
            if (!busy && stage == null) timer.Interval = TimeSpan.FromMilliseconds(prefs.Hover ? 100 : 250);
            if (prefs.CollapsedMode != "head")
            {
                border.Background = Brushes.Transparent;
                border.Padding = new Thickness(0);
                Width = 2;
                Left = SystemParameters.WorkArea.Left + (SystemParameters.WorkArea.Width - Width) / 2;
                Top = SystemParameters.WorkArea.Top;
                if (!testing) Visibility = Visibility.Hidden;
                return;
            }
            border.Background = Brushes.Transparent;
            border.Padding = new Thickness(0);
            stack.LayoutTransform = Transform.Identity;
            Width = 34;
            Left = HeadLeftFor(prefs.HeadX);
            Top = SystemParameters.WorkArea.Top;
            var head = new Image
            {
                Source = Load("head"),
                Width = 26,
                Height = 20,
                Margin = new Thickness(4, 3, 4, 3),
                Opacity = Away ? 0.55 : 1.0,
                Cursor = System.Windows.Input.Cursors.Hand,
                ToolTip = T("点击展开奶蛙，按住可左右拖动位置", "Click to open · Drag along top edge")
            };
            head.MouseLeftButtonDown += (_, e) =>
            {
                draggingHead = true;
                headMoved = false;
                edgeHoverSince = default;
                headDragStartX = PointToScreen(e.GetPosition(this)).X;
                headDragOrigLeft = Left;
                head.CaptureMouse();
                e.Handled = true;
            };
            head.MouseMove += (_, e) =>
            {
                if (!draggingHead) return;
                var screenX = PointToScreen(e.GetPosition(this)).X;
                double scale = PresentationSource.FromVisual(this)?.CompositionTarget?.TransformFromDevice.M11 ?? 1.0;
                double dx = (screenX - headDragStartX) * scale;
                if (!headMoved && Math.Abs(dx) >= 4) headMoved = true;
                if (!headMoved) return;
                double frac = HeadFractionFor(headDragOrigLeft + dx);
                prefs.HeadX = frac;
                Left = HeadLeftFor(frac);
            };
            head.MouseLeftButtonUp += (_, e) =>
            {
                if (!draggingHead) return;
                draggingHead = false;
                head.ReleaseMouseCapture();
                e.Handled = true;
                if (headMoved) Save();
                else Open("home");
            };
            stack.Children.Add(head);
            if (!testing) Visibility = Visibility.Visible;
            return;
        }
        if (!testing) Visibility = Visibility.Visible;
        if (!busy && stage == null) timer.Interval = TimeSpan.FromMilliseconds(250);
        border.Padding = new Thickness(0, 0, 0, 5);
        border.Background = prefs.Dark ? new SolidColorBrush(Color.FromRgb(35, 30, 26)) : Brushes.FloralWhite;
        stack.LayoutTransform = new ScaleTransform(prefs.Size / 560.0, prefs.Size / 560.0);
        Width = prefs.Size;
        Left = SystemParameters.WorkArea.Left + (SystemParameters.WorkArea.Width - Width) / 2;
        Top = SystemParameters.WorkArea.Top;
        var nav = Row();
        nav.Children.Add(new Image { Source = Load("head"), Width = 37, Margin = new Thickness(6, 0, 7, 0) });
        clock.Foreground = Ink;
        clock.Text = Clock();
        nav.Children.Add(clock);
        SyncDismissHotKeys();
        if (alert != null) AlertPane();
        else if (confirm) ButtonOn(nav, animation == "water" ? T("喝过水了吗？ ✓", "Had some water? ✓") : T("运动好了吗？ ✓", "Moved a little? ✓"), Done);
        else if (busy) ButtonOn(nav, T("结束动作", "Finish"), Done);
        else
        {
            ButtonOn(nav, T("小屋", "Home"), () => Open("home"));
            ButtonOn(nav, T("专注", "Focus"), () => Open("focus"));
            ButtonOn(nav, T("待办", "Tasks"), () => Open("tasks"));
            ButtonOn(nav, "♫", () => Open("music"));
            ButtonOn(nav, T("设置", "Settings"), () => Open("settings"));
            ButtonOn(nav, pinned ? T("取消固定", "Unpin") : T("固定", "Pin"), () => { pinned = !pinned; Open(tab); });
            ButtonOn(nav, "−", () => Open(""));
        }
        if (tab == "home")
        {
            var room = new Grid { Width = 560, Height = 204 };
            room.Children.Add(new Image { Source = Load(WeatherImage()) });
            overlay.Source = confirm || alert != null ? Load(Theme + "look") : asleep ? Load(Theme + "sleep") : null;
            room.Children.Add(overlay);
            AttachWalker(room);
            if (Away && !busy && alert == null) motionClock.Restart();
            room.MouseLeftButtonDown += (_, e) =>
            {
                if (busy || confirm || alert != null) return;
                if (ClickWalker(e.GetPosition(room))) return;
                double x = e.GetPosition(room).X;
                if (x < 174 && e.GetPosition(room).Y < (prefs.Dark ? 110 : 78)) Open("weather");
                else if (x < 174) { woke = asleep && QuietHours; manualNap = !asleep; SleepNow(!asleep); }
                else if (asleep) { manualNap = false; woke = QuietHours; SleepNow(false); }
                else if (x < 288) Play("move");
                else if (x < 380) Play("water");
                else Open("focus");
            };
            stack.Children.Add(room);
        }
        else if (tab == "focus")
        {
            if (focusId != null)
            {
                var task = LabelOf(prefs.Plans.Find(x => x.Id == focusId)?.Title ?? "");
                task.MaxWidth = 430; task.TextTrimming = TextTrimming.CharacterEllipsis;
                Row().Children.Add(task);
            }
            if (end == default) Minutes(T("专注时长（分钟）", "Focus minutes"), prefs.Focus, n => prefs.Focus = n, 1, 240, FocusMinutes);
            var today = prefs.FocusDay == DateTime.Today.ToString("yyyyMMdd");
            Row().Children.Add(LabelOf(T("今日专注", "Today") + "   " + (today ? prefs.TotalMinutes : 0) + " min  ·  " + (today ? prefs.Sessions : 0) + " ×"));
            var buttons = Row();
            ButtonOn(buttons, end == default ? T("开始专注", "Start focus") : T("停止计时", "Stop timer"), () =>
            {
                if (end != default)
                {
                    if (!shortBreak && end <= (paused ?? Now)) CompleteFocus();
                    else { end = default; focusId = null; paused = null; }
                }
                else { shortBreak = false; planned = prefs.Focus; end = Now.AddMinutes(planned); }
                Open("home");
            });
            if (end != default) ButtonOn(buttons, paused == null ? T("暂停", "Pause") : T("继续", "Resume"), () =>
            {
                if (paused is DateTime since) { end += Now - since; paused = null; } else paused = Now;
                Open("focus");
            });
            if (end == default) ButtonOn(buttons, T("短休 5 分钟", "5 min break"), () =>
            {
                focusId = null; shortBreak = true; end = Now.AddMinutes(5); Open("home");
            });
            ButtonOn(Row(), T("试播庆祝", "Preview celebration"), () => Play("jump"));
        }
        else if (tab == "tasks" || tab == "agenda") AgendaPane(tab == "agenda");
        else if (tab == "weather") WeatherPane();
        else if (tab == "routine") RoutinePane();
        else if (tab == "music")
        {
            if (testing) MusicMessage("Test");
            else { Row().Children.Add(LabelOf("♫")); _ = Music(); }
        }
        else
        {
            var links = Row();
            ButtonOn(links, T("窗外天气", "Weather"), () => Open("weather"));
            ButtonOn(links, T("日历与提醒", "Calendar"), () => Open("agenda"));
            ButtonOn(links, T("陪伴与作息", "Routine"), () => Open("routine"));
            var row = Row();
            ButtonOn(row, prefs.English ? "简体中文" : "English", () => { prefs.English = !prefs.English; Save(); MenuItems(); Open(tab); });
            ButtonOn(row, prefs.Dark ? T("原木小屋", "Light room") : T("深色小屋", "Dark room"), () => { prefs.Dark = !prefs.Dark; Save(); Open(tab); });
            ButtonOn(row, T("退出", "Quit"), Close);
            AwayNote();
            Minutes(T("喝水间隔（分钟，0 关闭）", "Water (min, 0 off)"), prefs.Water, n => { prefs.Water = n; water = Away || asleep || n == 0 ? DateTime.MaxValue : Now.AddMinutes(n); }, choices: ReminderMinutes);
            Minutes(T("运动间隔（分钟，0 关闭）", "Move (min, 0 off)"), prefs.Move, n => { prefs.Move = n; move = Away || asleep || n == 0 ? DateTime.MaxValue : Now.AddMinutes(n); }, choices: ReminderMinutes);
            var collapsedRow = Row();
            collapsedRow.Children.Add(LabelOf(T("收起方式", "Collapsed")));
            foreach (var (mode, label) in new[] { ("hidden", T("完全隐藏", "Hidden")), ("head", T("顶部露头", "Top Head")) })
                ButtonOn(collapsedRow, (prefs.CollapsedMode == mode ? "✓ " : "") + label, () =>
                {
                    prefs.CollapsedMode = mode;
                    Save();
                    Open(tab);
                });
            var keyRow = Row();
            keyRow.Children.Add(LabelOf(T("秒缩快捷键", "Quick dismiss")));
            foreach (var (id, label) in new[]
            {
                ("esc_space", T("Esc/空格", "Esc/Space")),
                ("esc", T("仅 Esc", "Esc")),
                ("alt_space", "Alt+Space"),
                ("off", T("关闭", "Off"))
            })
                ButtonOn(keyRow, (prefs.DismissKey == id ? "✓ " : "") + label, () =>
                {
                    recordingShortcut = false;
                    prefs.DismissKey = id;
                    Save();
                    SyncDismissHotKeys();
                    Open(tab);
                });
            var customLabel = recordingShortcut
                ? T("请按键…", "Press key…")
                : (prefs.DismissKey == "custom" ? "✓ " + FormatDismissKey(prefs) : T("自定义", "Custom"));
            ButtonOn(keyRow, customLabel, () =>
            {
                recordingShortcut = !recordingShortcut;
                SyncDismissHotKeys();
                Open(tab);
                if (recordingShortcut) Activate();
            });
            row = Row();
            var auto = new CheckBox { Content = T("自动检查更新", "Auto-check updates"), Foreground = Ink, IsChecked = prefs.Auto, VerticalAlignment = VerticalAlignment.Center };
            auto.Click += (_, _) => { prefs.Auto = auto.IsChecked == true; Save(); };
            row.Children.Add(auto);
            ButtonOn(row, T("检查更新", "Check updates") + " · " + current, async () => await Check(true));
            ButtonOn(row, T("历史版本", "History"), () => Process.Start(new ProcessStartInfo(Releases) { UseShellExecute = true }));
        }
    }

    string Clock()
    {
        if (end == default) return "Naifrog";
        var left = end - (paused ?? Now);
        return (left < TimeSpan.Zero ? "+" : "") + left.Duration().ToString(@"hh\:mm\:ss");
    }
    string? completed;
    void CompleteFocus()
    {
        if (!shortBreak)
        {
            string day = DateTime.Today.ToString("yyyyMMdd");
            if (prefs.FocusDay != day) { prefs.FocusDay = day; prefs.Sessions = prefs.TotalMinutes = 0; }
            prefs.Sessions++;
            prefs.TotalMinutes += planned + (int)Math.Max(0, ((paused ?? Now) - end).TotalMinutes);
            Save();
        }
        end = default; paused = null;
        if (shortBreak) { shortBreak = false; if (!testing) tray.ShowBalloonTip(3500, "Naifrog", T("休息结束啦", "Break complete"), Forms.ToolTipIcon.Info); }
        else { pending.Enqueue("jump"); completed = focusId; }
        focusId = null;
    }
    static int Count(string a) => a == "move" ? 168 : a == "water" ? 120 : 63;
    void Play(string action, bool automatic = false)
    {
        animation = action;
        busy = true;
        if (automatic) autoExpanded = true;
        Open("home");
        SyncDismissHotKeys();
        start = Now;
        timer.Interval = TimeSpan.FromSeconds(1.0 / 12);
    }

    void Frame(int i)
    {
        var key = animation + i;
        if (prefs.English && animation == "move" && File.Exists(Asset(Theme + "en" + key))) key = "en" + key;
        overlay.Source = Load(Theme + key);
    }

    void Done()
    {
        if (animation == "water") water = Now.AddMinutes(prefs.Water);
        if (animation == "move") move = Now.AddMinutes(prefs.Move);
        if (animation == "jump" && completed != null)
        {
            alert = prefs.Plans.Find(x => x.Id == completed);
            completed = null;
        }
        confirm = busy = autoExpanded = false;
        SyncDismissHotKeys();
        timer.Interval = TimeSpan.FromMilliseconds(250);
        Open("home");
    }

    void Tick()
    {
        if (stage != null) { StageTick(); return; }
        clock.Text = Clock();
        if (!testing)
        {
            if (prefs.Auto && Now >= checkAt && end == default && !busy && alert == null && !confirm && page is "" or "home") { checkAt = Now.AddDays(1); _ = Check(false); }
            if (prefs.Outlook && Now >= syncAt && !syncing) _ = Sync();
            if (page == "music" && Now >= musicAt) _ = Music();
            if (prefs.City != null && prefs.Mode == "auto" && Now >= weatherAt) _ = RefreshWeather();
        }
        if (paused == null && end != default && Now >= end && (shortBreak || !prefs.Flow))
        {
            CompleteFocus();
            if (page == "focus") Open("home");
        }
        if (!QuietHours) woke = false;
        var shouldSleep = manualNap || (prefs.Sleep && QuietHours && !woke);
        if (Away && shouldSleep && page == "home" && alert == null && !busy) {
            if (visit != Visit.Bed && CanAsk) VisitPlace(Visit.Bed);
        } else if (!busy && !confirm && alert == null && !(Away && !CanAsk && page == "home")) SleepNow(shouldSleep);
        TickVisit();
        if (!Away && !asleep && !busy && !confirm && prefs.Water > 0 && Now >= water) { water = DateTime.MaxValue; pending.Enqueue("water"); }
        if (!Away && !asleep && !busy && !confirm && prefs.Move > 0 && Now >= move) { move = DateTime.MaxValue; pending.Enqueue("move"); }
        if (busy)
        {
            int i = (int)Math.Max(0, (Now - start).TotalSeconds * 12);
            if (i < Count(animation)) Frame(i);
            else if (animation == "jump") Done();
            else { busy = false; confirm = true; timer.Interval = TimeSpan.FromMilliseconds(250); Open("home"); }
            return;
        }
        if (page == "" && !testing && prefs.Hover && stage == null && !draggingHead)
        {
            if (prefs.CollapsedMode == "head")
            {
                if (edgeHoverSince != default && (Now - edgeHoverSince).TotalMilliseconds >= 200)
                {
                    edgeHoverSince = default;
                    if (!FullScreen()) Open("home");
                    return;
                }
            }
            else if (IsCursorAtTopCenterEdge() && !FullScreen())
            {
                if (edgeHoverSince == default) edgeHoverSince = Now;
                else if ((Now - edgeHoverSince).TotalMilliseconds >= 200)
                {
                    edgeHoverSince = default;
                    Open("home");
                    return;
                }
            }
            else
            {
                edgeHoverSince = default;
            }
        }
        if (confirm || alert != null || testing) return;
        if (page != "" && page != "home")
        {
            if (pending.Count == 0 && !prefs.Plans.Any(p => Due(p, Now) != null)) return;
            if (!IsMouseOver && !IsKeyboardFocusWithin && Now > leave) Open("home");
            else
            {
                if (Now >= bannerAt)
                {
                    tray.ShowBalloonTip(4000, "Naifrog", T("有新提醒，点小屋查看", "Open Home for a reminder"), Forms.ToolTipIcon.Info);
                    bannerAt = Now.AddMinutes(5);
                }
                return;
            }
        }
        if (page == "home" && !CanAsk) return;
        foreach (var p in prefs.Plans)
        {
            if (Due(p, Now) is not int lead) continue;
            p.LastLead = lead; alert = p; autoExpanded = true; Save(); Open("home"); SyncDismissHotKeys(); return;
        }
        if (prefs.Idle > 0 && !asleep && !Away)
        {
            var idle = IdleSeconds();
            if (idle < 2) idleShown = false;
            if (!idleShown && idle >= prefs.Idle * 60 && (Now - activeSince).TotalSeconds >= prefs.Idle * 60 &&
               !(prefs.Quiet && QuietHours) && !FullScreen() && !IsMouseOver) { StartShow(false); return; }
        }
        if (pending.Count > 0 && !asleep) {
            var action = pending.Dequeue();
            if (Away && action == "jump") {
                // Keep the actor at its roaming position when a focus session ends.
                tray.ShowBalloonTip(3500, "Naifrog", T("专注完成啦", "Focus complete"), Forms.ToolTipIcon.Info);
                if (completed != null) {
                    alert = prefs.Plans.Find(p => p.Id == completed);
                    completed = null;
                    if (alert != null) { autoExpanded = true; Open("home"); SyncDismissHotKeys(); }
                }
            } else Play(action, automatic: true);
            return;
        }
        if (!pinned && page == "home" && !IsMouseOver && Now > leave) Open("");

    }
}
