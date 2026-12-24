using System;
using System.IO;
using System.Linq;
using System.Collections.Generic;
using System.Diagnostics;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Animation;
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
    public int Focus { get; set; } = 30;
    public int WaterInterval { get; set; } = 45;
    public int MoveInterval { get; set; } = 60;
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
    Image? floatingHead;
    bool pinned, busy, confirm, autoExpanded, recordingShortcut, draggingHead, headMoved;
    DateTime end, water, move, leave, checkAt, start, edgeHoverSince;
    double headDragStartX, headDragOrigLeft;
    static DateTime Now => DateTime.UtcNow;
    string T(string cn, string en) => prefs.English ? en : cn;

    static string Asset(string name) => Path.Combine(AppContext.BaseDirectory, "Scenes", name + ".png");
    string Theme => prefs.Dark ? "dark" : "light";
    static string Delta(string name) => Path.ChangeExtension(Asset(name), "frame");
    // Apply sparse premultiplied BGRA runs before device scaling. Reuse the CPU
    // buffer on the UI thread, then freeze the WPF copy so adjacent frames never mix.
    static readonly byte[] pixels = new byte[1120 * 408 * 4];
    static BitmapSource Load(string name)
    {
        string path = Delta(name);
        if (!File.Exists(path)) return new BitmapImage(new Uri(Asset(name)));
        var data = File.ReadAllBytes(path);
        int Word(int at) => BitConverter.ToInt32(data, at);
        if (data.Length < 8 || Word(0) != 1120 || Word(4) != 408) throw new InvalidDataException(name);
        Array.Clear(pixels);
        for (int pos = 8; pos < data.Length;)
        {
            if (data.Length - pos < 8) throw new InvalidDataException(name);
            int offset = checked(Word(pos) * 4), count = checked(Word(pos + 4) * 4);
            pos += 8;
            if (offset < 0 || count <= 0 || count > data.Length - pos || offset > pixels.Length - count)
                throw new InvalidDataException(name);
            Buffer.BlockCopy(data, pos, pixels, offset, count);
            pos += count;
        }
        var frame = BitmapSource.Create(1120, 408, 192, 192, PixelFormats.Pbgra32, null, pixels, 1120 * 4);
        frame.Freeze();
        return frame;
    }

    [STAThread]
    public static int Main(string[] args)
    {
        if (args.Length == 3 && args[0] == "--verify")
            return Valid(File.ReadAllBytes(args[1]), Convert.FromBase64String(File.ReadAllText(args[2]))) ? 0 : 1;
        var app = new Application();
        if (Array.IndexOf(args, "--test") >= 0)
        {
            try
            {
                var test = new Room(true);
                test.Show();
                test.CheckFeatures();
                test.CheckParity();
                test.Close();
                return 0;
            }
            catch (Exception error)
            {
                File.WriteAllText("failure.txt", error.ToString());
                return 1;
            }
        }
        // Create the signal before taking the mutex so a second launch during startup is remembered.
        using var showRoom = new System.Threading.EventWaitHandle(false,
            System.Threading.EventResetMode.AutoReset, @"Local\Naifrog.Notch.ShowRoom");
        using var mutex = new System.Threading.Mutex(true, @"Local\Naifrog.Notch", out bool first);
        if (!first) { showRoom.Set(); return 0; }
        var room = new Room(false);
        room.ShowFromLaunch();
        room.timer.Tick += (_, _) =>
        {
            if (showRoom.WaitOne(0)) room.ShowFromLaunch();
        };
        return app.Run(room);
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
        prefs.Focus = Math.Clamp(prefs.Focus, 1, 180);
        if (prefs.Size is not (512 or 560 or 640)) prefs.Size = 560;
        if (prefs.Water > 0) prefs.WaterInterval = prefs.Water;
        if (prefs.Move > 0) prefs.MoveInterval = prefs.Move;
        if (prefs.Idle > 0) prefs.IdleInterval = prefs.Idle;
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
            leave = Now.AddMilliseconds(250);
        };
        PreviewKeyDown += OnWindowPreviewKeyDown;
        SourceInitialized += (_, _) => HookHotKeys();
        Closed += (_, _) => { ClearDismissHotKeys(); timer.Stop(); StopRain(); stage?.Close(); tray.Dispose(); foreach (var tap in taps) tap.Dispose(); };
        water = Now.AddMinutes(prefs.Water);
        move = Now.AddMinutes(prefs.Move);
        PreviewMouseWheel += (_, e) =>
        {
            if (!testing && page is "home" or "settings" && e.Delta > 0 && !busy && !confirm && alert == null)
                Open("");
        };
        if (test) { Open(""); return; }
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

    bool launchAfterShow;

    void ShowFromLaunch()
    {
        if (stage != null)
        {
            launchAfterShow = true;
            ReturnHome();
            return;
        }
        // Keep active reminders, animations and unsaved edits intact.
        if (page != "home" && !Editing && !recordingShortcut && !busy && !confirm && alert == null)
            Open("home");
        // A launch may happen while the pointer is nowhere near the room.
        // MouseLeave restores normal collapse behavior without changing the pin setting.
        leave = DateTime.MaxValue;
    }

    void MenuItems()
    {
        tray.ContextMenuStrip?.Dispose();
        var menu = new Forms.ContextMenuStrip();
        menu.Items.Add(T("展开奶蛙小屋", "Open room"), null, (_, _) => Open("home"));
        menu.Items.Add(T("专注时长", "Focus timer"), null, (_, _) => Open("focus"));
        menu.Items.Add(T("待办清单与日历", "Tasks and Calendar"), null, (_, _) => Open("tasks"));
        menu.Items.Add(T("事件提醒", "Reminders"), null, (_, _) => Open("reminders"));
        menu.Items.Add(T("试播庆祝", "Preview celebration"), null, (_, _) =>
        {
            if (!busy && !confirm && !Away && !asleep && alert == null && stage == null)
            {
                celebrationLabel = T("庆祝试播 ✦", "Celebration preview ✦"); Play("jump", true);
            }
        });
        menu.Items.Add(T("移开鼠标保持展开", "Keep room open"), null, (_, _) =>
        {
            pinned = !pinned; MenuItems(); if (page == "settings") Open(page);
        }).Text = (pinned ? "✓ " : "") + T("移开鼠标保持展开", "Keep room open");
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

    double HeadLeftFor(double fraction)
    {
        var area = SystemParameters.WorkArea;
        double minX = area.Left + 6;
        double maxX = Math.Max(minX, area.Right - 6 - 28);
        return Math.Round(minX + (maxX - minX) * Math.Clamp(fraction, 0, 1));
    }

    double HeadFractionFor(double left)
    {
        var area = SystemParameters.WorkArea;
        double minX = area.Left + 6;
        double maxX = Math.Max(minX, area.Right - 6 - 28);
        return maxX > minX ? Math.Clamp((left - minX) / (maxX - minX), 0, 1) : 0.5;
    }

    void Open(string tab)
    {
        if (stage != null) return;
        if (busy && tab != "home" && animation is "bed" or "wake" or "disturbed")
        {
            // Complete the transition without redrawing the hidden room.
            asleep = animation == "bed";
            busy = autoExpanded = false;
            ResetSeat();
        }
        if ((busy || confirm || alert != null) && tab != "home") return;
        if (tab != "music") seek = null;
        if (tab != "settings") recordingShortcut = false;
        if (tab != "home") autoExpanded = false;
        question = -1;
        motionClock.Reset();
        string previous = page;
        if (tab != "home") forecastVisible = false;
        if (tab != "focus") cancelUntil = default;
        floatingHead = null;
        lastPose = null;
        lastSkyFrame = -1;
        buttons.Clear();
        progressRing = null;
        displayTime = null;
        page = tab;
        if (tab != "home") SettleVisit();
        edgeHoverSince = default;
        leave = Now.AddSeconds(2);
        stack.Children.Clear();
        if (clock.Parent is Border parent) parent.Child = null;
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
                stack.LayoutTransform = Transform.Identity;
                Width = 2;
                Left = SystemParameters.WorkArea.Left + (SystemParameters.WorkArea.Width - Width) / 2;
                Top = SystemParameters.WorkArea.Top;
                if (!testing) Visibility = Visibility.Hidden;
                return;
            }
            border.Background = Brushes.Transparent;
            border.Padding = new Thickness(0);
            stack.LayoutTransform = Transform.Identity;
            Width = 28;
            Left = HeadLeftFor(prefs.HeadX);
            Top = SystemParameters.WorkArea.Top;
            var head = new Image
            {
                Source = Load("head"),
                Width = 26,
                Height = 20,
                Margin = new Thickness(1, 2, 1, 2),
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
            floatingHead = head;
            UpdateHead();
            stack.Children.Add(head);
            if (!testing) Visibility = Visibility.Visible;
            return;
        }
        if (!busy) timer.Interval = TimeSpan.FromMilliseconds(page is "home" or "music" ? 50 : 100);
        Expanded(previous);
    }

    void UpdateHead()
    {
        if (floatingHead is not { } head) return;
        head.Source = Load(playing == null ? "head" : "music-head");
        head.Height = playing == null ? 20 : 24;
        head.Width = playing == null ? 26 : 24;
        head.Margin = playing == null ? new Thickness(1, 2, 1, 2) : new Thickness(2, 0, 2, 0);
        head.RenderTransformOrigin = new Point(.5, .5);
        var rotation = new RotateTransform();
        head.RenderTransform = rotation;
        if (playing == true && SystemParameters.ClientAreaAnimation)
            rotation.BeginAnimation(RotateTransform.AngleProperty, new DoubleAnimation(0, 360, TimeSpan.FromSeconds(6)) { RepeatBehavior = RepeatBehavior.Forever });
    }

    string Clock()
    {
        if (end == default) return "Naifrog";
        var left = end - (paused ?? Now);
        int total = (int)(left < TimeSpan.Zero ? Math.Floor(-left.TotalSeconds) : Math.Ceiling(left.TotalSeconds));
        return (left < TimeSpan.Zero ? "+" : "") + $"{total / 60:00}:{total % 60:00}";
    }
    string? completed;
    void CompleteFocus()
    {
        if (!shortBreak)
        {
            string day = DateTime.Today.ToString("yyyyMMdd");
            if (prefs.FocusDay != day) { prefs.FocusDay = day; prefs.Sessions = prefs.TotalMinutes = 0; }
            prefs.Sessions++;
            finishedMinutes = planned + (int)Math.Round(Math.Max(0, ((paused ?? Now) - end).TotalMinutes), MidpointRounding.AwayFromZero);
            prefs.TotalMinutes += finishedMinutes;
            celebrationLabel = T($"专注 {finishedMinutes} 分钟完成 ✦", $"Focus complete · {finishedMinutes} min ✦");
            Save();
        }
        end = default; paused = null;
        if (shortBreak) { shortBreak = false; if (!testing) tray.ShowBalloonTip(3500, "Naifrog", T("休息结束啦", "Break complete"), Forms.ToolTipIcon.Info); }
        else { pending.Enqueue("jump"); completed = focusId; }
        focusId = null;
    }
    static readonly Dictionary<string, double> times = JsonSerializer.Deserialize<Dictionary<string, double>>(
        File.ReadAllText(Path.ChangeExtension(Asset("times"), "json")))!;
    static int Count(string a) => (int)Math.Ceiling(times[a] * (a == "sleep" ? 10 : 24));
    void Play(string action, bool automatic = false)
    {
        if (action == "jump" && celebrationLabel.Length == 0) celebrationLabel = T("庆祝试播 ✦", "Celebration preview ✦");
        animation = action;
        busy = true;
        autoExpanded = automatic;
        Open("home");
        start = Now;
        Frame(0);
        timer.Interval = TimeSpan.FromSeconds(1.0 / 24);
    }

    void Frame(int i)
    {
        var key = animation + i;
        if (prefs.English && animation == "move" && File.Exists(Delta(Theme + "en" + key))) key = "en" + key;
        overlay.Source = Load(Theme + key);
        if (animation == "jump" && celebrationBanner != null)
        {
            var t = i / 24.0;
            celebrationBanner.RenderTransform = new TranslateTransform(0, 2 * Math.Sin(t * 4.2));
            celebrationBanner.Opacity = Math.Clamp(Math.Min(t, times["jump"] - t) / .3, 0, 1);
        }
    }

    void Done()
    {
        if (confirm && animation == "water") water = Now.AddMinutes(prefs.Water);
        if (confirm && animation == "move") move = Now.AddMinutes(prefs.Move);
        if (animation is "bed" or "wake" or "disturbed") SleepNow(animation == "bed");
        confirm = busy = autoExpanded = false;
        Open("home");
    }

    void Tick()
    {
        if (stage != null)
        {
            if (prefs.Plans.Any(p => Due(p, Now) != null) || (end != default && paused == null && Now >= end && !prefs.Flow)) ReturnHome();
            StageTick(); return;
        }
        clock.Text = Clock();
        UpdateDials();
        UpdateTimeline();
        UpdateBackdrop();
        if (!testing)
        {
            if (prefs.Auto && Now >= checkAt && end == default && !busy && alert == null && !confirm && page is "" or "home") { checkAt = Now.AddDays(1); _ = Check(false); }
            if (prefs.Outlook && Now >= syncAt && !syncing) _ = Sync();
            if ((page is "music" or "home" || floatingHead != null) && Now >= musicAt) _ = Music();
            if (prefs.City != null && prefs.Mode == "auto" && Now >= weatherAt) _ = RefreshWeather();
        }
        if (paused == null && end != default && Now >= end && (shortBreak || !prefs.Flow))
        {
            CompleteFocus();
            if (page == "focus" || page == "home" && !busy && !confirm && alert == null) Open("home");
        }
        if (!QuietHours) woke = false;
        var shouldSleep = manualNap || (prefs.Sleep && QuietHours && !woke);
        if (asleep && !busy && !confirm && alert == null && (pending.Contains("jump") || prefs.Plans.Any(p => Due(p, Now) != null)))
        {
            manualNap = false;
            woke = QuietHours;
            Play("wake");
        }
        if (Away && shouldSleep && page == "home" && alert == null && !busy)
        {
            if (visit != Visit.Bed && CanAsk) VisitPlace(Visit.Bed);
        }
        else if (!busy && !confirm && alert == null && !(Away && !CanAsk && page == "home") && shouldSleep != asleep)
        {
            if (page == "home") Play(shouldSleep ? "bed" : "wake");
            else SleepNow(shouldSleep);
        }
        TickVisit();
        if (!Away && !asleep && !busy && !confirm && prefs.Water > 0 && Now >= water) { water = DateTime.MaxValue; pending.Enqueue("water"); }
        if (!Away && !asleep && !busy && !confirm && prefs.Move > 0 && Now >= move) { move = DateTime.MaxValue; pending.Enqueue("move"); }
        if (busy)
        {
            if (animation is "bed" or "wake" or "disturbed" && !testing && !IsMouseOver && !pinned && Now > leave) { Open(""); return; }
            int i = (int)Math.Max(0, (Now - start).TotalSeconds * 24);
            if (i < Count(animation)) Frame(i);
            else if (!autoExpanded || animation is not ("water" or "move")) Done();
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
            if (pending.Count == 0 && !prefs.Plans.Any(p => Due(p, Now) != null))
            {
                if (!pinned && !IsMouseOver && Now > leave && !recordingShortcut && !Editing) Open("");
                return;
            }
            if (!IsMouseOver && !Editing && Now > leave) Open("home");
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
            var idle = InactiveSeconds();
            if (idle < 2) idleShown = false;
            if (!idleShown && idle >= prefs.Idle * 60 && (Now - activeSince).TotalSeconds >= prefs.Idle * 60 &&
               !(prefs.Quiet && QuietHours) && !FullScreen() && !IsMouseOver) { StartShow(false); return; }
        }
        if (pending.Count > 0 && !asleep)
        {
            var action = pending.Dequeue();
            if (Away && action == "jump")
            {
                // Keep the actor at its roaming position when a focus session ends.
                tray.ShowBalloonTip(3500, "Naifrog", T("专注完成啦", "Focus complete"), Forms.ToolTipIcon.Info);
                if (completed != null)
                {
                    alert = prefs.Plans.Find(p => p.Id == completed);
                    completed = null;
                    if (alert != null) { autoExpanded = true; Open("home"); SyncDismissHotKeys(); }
                }
            }
            else Play(action, automatic: true);
            return;
        }
        if (!pinned && page == "home" && !IsMouseOver && Now > leave) Open("");

    }
}
