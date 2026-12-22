using System;
using System.Diagnostics;
using System.IO;
using System.Media;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Interop;

partial class Preferences
{
    public bool Sleep { get; set; }
    public int Bed { get; set; } = 1320;
    public int Wake { get; set; } = 480;
    public bool Quiet { get; set; } = true;
    public int Idle { get; set; }
    public bool Mute { get; set; }
    public bool Flow { get; set; }
    public bool Hover { get; set; } = true;
    public int Size { get; set; } = 560;
}

partial class Room
{
    [StructLayout(LayoutKind.Sequential)] struct Input { public uint size, tick; }
    [StructLayout(LayoutKind.Sequential)] struct Rect32 { public int left, top, right, bottom; }
    [DllImport("user32.dll")] static extern bool GetLastInputInfo(ref Input input);
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr window, out Rect32 bounds);
    [DllImport("user32.dll")] static extern IntPtr GetShellWindow();
    [DllImport("user32.dll")] static extern int GetSystemMetrics(int index);
    static bool FullScreen()
    {
        var win = GetForegroundWindow();
        return win != IntPtr.Zero && win != GetShellWindow() && GetWindowRect(win, out var r) &&
            r.left <= 0 && r.top <= 0 && r.right >= GetSystemMetrics(0) && r.bottom >= GetSystemMetrics(1);
    }
    static double IdleSeconds()
    {
        var state = new Input { size = 8 };
        return GetLastInputInfo(ref state) ? unchecked((uint)Environment.TickCount - state.tick) / 1000.0 : 0;
    }
    static bool Night(int now, int bed, int wake) => bed < wake ? now >= bed && now < wake : now >= bed || now < wake;
    bool QuietHours => Night((int)DateTime.Now.TimeOfDay.TotalMinutes, prefs.Bed, prefs.Wake);
    bool asleep, woke, manualNap, preview, idleShown;
    Window? stage;
    Image actor = new();
    TextBlock speech = new();
    readonly Stopwatch show = new();
    readonly SoundPlayer[] taps = { new(Path.ChangeExtension(Asset("tap0"), ".wav")), new(Path.ChangeExtension(Asset("tap1"), ".wav")) };
    double returning = -1, returnFrom;
    int lastTap = -1;
    DateTime activeSince = Now;

    void RoutinePane()
    {
        var row = Row();
        void Toggle(string label, bool enabled, Action<bool> set)
        {
            var box = new CheckBox { Content = label, IsChecked = enabled, Foreground = Ink, Margin = new Thickness(8, 3, 8, 3) };
            box.Click += (_, _) => { set(box.IsChecked == true); Save(); };
            row.Children.Add(box);
        }
        Toggle(T("自动作息", "Sleep"), prefs.Sleep, v => prefs.Sleep = v);
        Toggle(T("夜间免打扰", "Quiet hours"), prefs.Quiet, v => prefs.Quiet = v);
        Toggle(T("敲击静音", "Mute taps"), prefs.Mute, v => prefs.Mute = v);
        row = Row();
        void TimeField(string label, int value, Action<int> set)
        {
            row.Children.Add(LabelOf(label));
            var b = new TextBox { Width = 70, Text = TimeSpan.FromMinutes(value).ToString(@"hh\:mm"), Margin = new Thickness(5) };
            b.LostFocus += (_, _) =>
            {
                if (TimeOnly.TryParseExact(b.Text, "HH:mm", out var time)) { value = time.Hour * 60 + time.Minute; set(value); Save(); }
                b.Text = TimeSpan.FromMinutes(value).ToString(@"hh\:mm");
            };
            row.Children.Add(b);
        }
        TimeField(T("入睡", "Bedtime"), prefs.Bed, v => prefs.Bed = v);
        TimeField(T("起床", "Wake up"), prefs.Wake, v => prefs.Wake = v);
        Minutes(T("离席敲屏（分钟，0 关闭）", "Idle minutes (0 off)"), prefs.Idle, n => prefs.Idle = n, 0, 1440);
        row = Row();
        Toggle(T("悬停展开", "Hover"), prefs.Hover, v => prefs.Hover = v);
        Toggle(T("心流超时", "Overtime"), prefs.Flow, v => prefs.Flow = v);
        ButtonOn(row, T("试播敲屏", "Preview taps"), () => StartShow(true));
        row = Row();
        foreach (var (size, text) in new[] { (512, T("紧凑", "Small")), (560, T("标准", "Regular")), (640, T("宽敞", "Large")) })
            ButtonOn(row, (prefs.Size == size ? "✓ " : "") + text, () => { prefs.Size = size; Save(); Open("routine"); });
    }

    void SleepNow(bool sleep)
    {
        if (sleep == asleep) return;
        asleep = sleep;
        water = Now.AddMinutes(prefs.Water);
        move = Now.AddMinutes(prefs.Move);
        if (page == "home" && !busy && !confirm) Open("home");
    }

    void StartShow(bool demo)
    {
        if (stage != null || busy || confirm) return;
        preview = demo;
        idleShown = true;
        returning = -1;
        lastTap = -1;
        Open("home");
        var area = SystemParameters.WorkArea;
        var canvas = new Canvas { Background = null };
        stage = new Window
        {
            WindowStyle = WindowStyle.None,
            Topmost = true,
            ShowInTaskbar = false,
            ShowActivated = false,
            AllowsTransparency = true,
            Background = Brushes.Transparent,
            Content = canvas,
            Width = area.Width,
            Height = area.Height,
            Left = area.Left,
            Top = area.Top
        };
        actor = new Image();
        RenderOptions.SetBitmapScalingMode(actor, BitmapScalingMode.NearestNeighbor);
        speech = new TextBlock
        {
            FontSize = 18,
            Background = Brushes.Cornsilk,
            Foreground = Brushes.SaddleBrown,
            Padding = new Thickness(15, 9, 15, 9),
            Visibility = Visibility.Hidden
        };
        canvas.Children.Add(actor); canvas.Children.Add(speech);
        stage.MouseLeftButtonDown += (_, _) => ReturnHome();
        stage.Show();
        timer.Interval = TimeSpan.FromMilliseconds(50);
        show.Restart();
    }
    void ReturnHome()
    {
        if (returning >= 0) return;
        returning = show.Elapsed.TotalSeconds;
        returnFrom = Math.Min(3, returning);
    }

    void StageTick()
    {
        if (stage == null) return;
        double t = show.Elapsed.TotalSeconds;
        if ((preview && t >= 7.25) || (!preview && (IdleSeconds() < 0.6 || FullScreen() || (prefs.Quiet && QuietHours))) || t > 120)
            ReturnHome();
        if (returning >= 0)
        {
            t = returnFrom - (t - returning) * 2.5;
            if (t <= 0)
            {
                Opacity = 1; stage.Close(); stage = null; show.Stop();
                timer.Interval = TimeSpan.FromMilliseconds(250);
                Open(preview ? "routine" : "home"); return;
            }
        }
        int frame = (int)(t * 20);
        if (frame >= 180) frame = 60 + (frame - 60) % 120;
        Opacity = t > 1.85 ? 0 : 1;
        overlay.Source = Load(Theme + "exit" + Math.Min(24, frame));
        actor.Visibility = t < 1.05 ? Visibility.Hidden : Visibility.Visible;
        actor.Source = Load("knock" + frame);
        var u = Math.Clamp((t - 1.2) / 1.8, 0, 1);
        var depth = u * u * (3 - 2 * u);
        var scale = depth * (0.32 + 0.68 * depth);
        double h = stage.Height, w = stage.Width, small = Width * 0.12;
        var height = small + (Math.Min(Math.Sqrt(w * h * 0.34 / 0.91), Math.Min(h * 0.77, w * 0.82)) - small) * scale;
        actor.Width = height * 1.68; actor.Height = height * 1.2;
        Canvas.SetLeft(actor, w / 2 + Width * 0.47 * (1 - depth) - actor.Width / 2);
        Canvas.SetTop(actor, (ActualHeight - small / 2) * (1 - depth) + h * 0.51 * depth - actor.Height / 2);
        var cycle = (t - 3) % 6;
        speech.Visibility = cycle >= 2.02 && cycle < 4.13 ? Visibility.Visible : Visibility.Hidden;
        speech.Text = (int)((t - 3) / 6) % 2 == 0 ? T("抓到你玩手机了！", "Caught you on your phone!") : T("电脑都要凉啦", "Your PC is getting cold!");
        Canvas.SetLeft(speech, Math.Min(w - 280, w / 2 + height * 0.20)); Canvas.SetTop(speech, h * 0.12);
        if (cycle >= 0.83 && returning < 0)
        {
            var cue = (int)((t - 3) / 6) * 2 + (cycle >= 1.39 ? 1 : 0);
            if (cue != lastTap && !prefs.Mute && cycle - (cue % 2 == 0 ? 0.83 : 1.39) < 0.14)
            {
                try { taps[cue % 2].Play(); } catch { }
            }
            lastTap = cue;
        }
    }
}
