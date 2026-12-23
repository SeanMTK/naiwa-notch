using System;
using System.Collections.Generic;
using System.IO;
using System.Text.Json;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Media.Imaging;

partial class Room
{
    readonly Dictionary<string, Dictionary<string, double[]>> layouts = new();
    readonly Dictionary<string, Button> buttons = new();
    string Skin => Theme + (prefs.English ? "en-" : "zh-");
    Canvas panel = new(), body = new();
    Image? backdrop, weatherLayer;
    string skyKey = "";
    static SolidColorBrush ColorOf(uint hex)
    {
        var brush = new SolidColorBrush(Color.FromRgb((byte)(hex >> 16), (byte)(hex >> 8), (byte)hex));
        brush.Freeze();
        return brush;
    }
    Brush Ink => ColorOf(prefs.Dark ? 0xF5F2EBu : 0x221F1Au);
    Brush Subtle => ColorOf(prefs.Dark ? 0xA9A396u : 0x6E6559u);
    Brush Card => ColorOf(prefs.Dark ? 0x201F1Cu : 0xFFFEFAu);
    Brush Line => ColorOf(prefs.Dark ? 0x39352Fu : 0x221F1Au);
    Brush Gold => ColorOf(prefs.Dark ? 0xF4C858u : 0xF6D65Fu);
    Brush Paper => prefs.Dark ? ColorOf(0x161513) : new ImageBrush(Load(Skin + "paper"))
    { TileMode = TileMode.Tile, ViewportUnits = BrushMappingMode.Absolute, Viewport = new Rect(0, 0, 536, 204) };

    Rect Box(string key)
    {
        if (!layouts.TryGetValue(Skin, out var boxes))
            layouts[Skin] = boxes = JsonSerializer.Deserialize<Dictionary<string, double[]>>(
                File.ReadAllText(Path.ChangeExtension(Asset(Skin + "layout"), "json")))!;
        var b = boxes[key];
        return new Rect(b[0], b[1], b[2], b[3]);
    }

    static TView Place<TView>(Canvas parent, TView view, Rect r) where TView : FrameworkElement
    {
        view.Width = r.Width;
        view.Height = r.Height;
        Canvas.SetLeft(view, r.X);
        Canvas.SetTop(view, r.Y);
        parent.Children.Add(view);
        return view;
    }

    static Image Picture(string asset) => new() { Source = Load(asset), Stretch = Stretch.Fill, IsHitTestVisible = false };
    Image Layer(Canvas parent, string name, Rect r) => Place(parent, Picture(Skin + name), r);
    TextBlock Caption(Canvas parent, Rect rect, string text, double size = 11, bool bold = false, Brush? ink = null)
    {
        var label = new TextBlock
        {
            Text = text,
            TextTrimming = TextTrimming.CharacterEllipsis,
            Foreground = ink ?? Ink,
            FontWeight = bold ? FontWeights.Bold : FontWeights.Medium,
            FontSize = size,
            VerticalAlignment = VerticalAlignment.Center
        };
        Place(parent, new Border { Child = label }, rect);
        return label;
    }

    // The hit surface is a native button, including keyboard activation and UI Automation.
    static readonly ControlTemplate PlainButton = new(typeof(Button))
    {
        VisualTree = new FrameworkElementFactory(typeof(ContentPresenter))
    };
    Button Control(string label, Action click, bool primary = false, bool clear = false, double size = 11)
    {
        var face = new Border
        {
            BorderThickness = new Thickness(clear ? 0 : prefs.Dark ? 1 : 1.45),
            CornerRadius = new CornerRadius(prefs.Dark ? 7 : 0),
            BorderBrush = Line,
            Background = clear ? Brushes.Transparent : primary ? Gold : Card,
            Child = clear ? null : new TextBlock
            {
                Text = label,
                TextAlignment = TextAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center,
                FontWeight = primary ? FontWeights.Bold : FontWeights.SemiBold,
                FontSize = size,
                TextTrimming = TextTrimming.CharacterEllipsis,
                Foreground = primary ? ColorOf(0x221F1A) : Ink,
                Padding = new Thickness(2, 0, 2, 0)
            }
        };
        var button = new Button
        {
            Content = face,
            Cursor = Cursors.Hand,
            Template = PlainButton,
            HorizontalContentAlignment = HorizontalAlignment.Stretch,
            VerticalContentAlignment = VerticalAlignment.Stretch
        };
        AutomationProperties.SetName(button, label);
        button.MouseEnter += (_, _) => { if (clear) face.Background = new SolidColorBrush(Color.FromArgb(30, 145, 132, 90)); else face.Opacity = 0.8; };
        button.MouseLeave += (_, _) => { if (clear) face.Background = Brushes.Transparent; else face.Opacity = 1; };
        button.Click += (_, _) => click();
        return button;
    }
    Button Hit(Canvas host, string key, string label, Action click, string? image = null)
    {
        var r = Box(key);
        if (image != null) Layer(host, image, r);
        var b = Place(host, Control(label, click, clear: true), r);
        b.ToolTip = label;
        buttons[key] = b;
        return b;
    }
    Button Pill(Canvas host, Rect box, string label, Action click, bool on = false, double size = 11)
        => Place(host, Control(label, click, on, size: size), box);
    void ButtonOn(Panel row, string text, Action click)
    {
        var b = Control(text, click);
        b.Height = 24;
        b.MinWidth = 32;
        ((Border)b.Content).Padding = new Thickness(6, 0, 6, 0);
        b.Margin = new Thickness(2, 0, 2, 0);
        row.Children.Add(b);
    }
    void Changed() { Save(); Open(page); }
    static string Toggle(bool on) => on ? "-on" : "-off";

    void Expanded(string previous)
    {
        var outer = (Border)Content;
        outer.Background = Brushes.Transparent;
        outer.Padding = new Thickness(0);
        var area = SystemParameters.WorkArea;
        double w = Math.Min(prefs.Size, area.Width - 24);
        double h = prefs.Size switch { 512 => 224, 640 => 272, _ => 236 };
        Width = w;
        Top = area.Top;
        Left = area.Left + (area.Width - w) / 2;
        stack.LayoutTransform = new ScaleTransform(w / 560, h / 236);
        panel = new Canvas
        {
            Width = 560,
            Height = 236,
            Background = Paper,
            Clip = Geometry.Parse("M0,0 H560 C548,0 548,5.4 548,12 V210 C548,228.2 540.2,236 522,236 H38 C19.8,236 12,228.2 12,210 V12 C12,5.4 12,0 0,0 Z")
        };
        stack.Children.Add(panel);
        if (!testing && SystemParameters.ClientAreaAnimation && previous != page)
        {
            if (previous == "")
            {
                var open = new ScaleTransform(1, 1, 280, 0);
                panel.RenderTransform = open;
                foreach (var axis in new[] { ScaleTransform.ScaleXProperty, ScaleTransform.ScaleYProperty })
                    open.BeginAnimation(axis, new DoubleAnimation(axis == ScaleTransform.ScaleXProperty ? .48 : .02, 1,
                        TimeSpan.FromSeconds(.23))
                    { EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut } });
            }
            panel.BeginAnimation(OpacityProperty, new DoubleAnimation(0, 1, TimeSpan.FromSeconds(.16)));
        }
        var group = page switch { "weather" or "calendar" or "routine" or "updates" => "settings", "agenda" => "tasks", _ => page };
        Layer(panel, "nav-" + group, new Rect(0, 0, 560, 32));
        var locked = (busy && animation is not ("bed" or "wake" or "disturbed")) || confirm || alert != null;
        if (!locked)
        {
            Place(panel, Control(T("收起小屋", "Close room"), () => Open(""), clear: true), new Rect(0, 0, 560, 32));
            void Nav(string id, string name, bool lit = false)
            {
                Hit(panel, "nav-" + group + "." + id, name, () => Open(id == group ? "home" : id),
                    group == "home" && lit ? "lit-" + id : null);
            }
            Nav("focus", T("专注时长", "Focus Timer"), end != default);
            Nav("tasks", T("待办清单与日历", "Tasks and Calendar"));
            Nav("reminders", T("事件提醒（喝水 / 运动）", "Water and exercise reminders"), prefs.Water > 0 || prefs.Move > 0);
            Nav("music", T("音乐控制", "Music Controls"), playing == true);
            Nav("settings", T("设置", "Settings"));
            if (group != "home") Nav("home", T("返回奶蛙小屋", "Back to Naifrog's room"));
        }
        if (group == "home" && end != default)
        {
            clock.Text = Clock();
            clock.Foreground = ColorOf(0x221F1A);
            clock.TextAlignment = TextAlignment.Center;
            clock.FontWeight = FontWeights.Bold;
            clock.FontSize = 10.5;
            var chip = Pill(panel, Box("clock"), "", () => Open("focus"), true);
            ((Border)chip.Content).Child = clock;
            chip.IsEnabled = !locked;
        }
        body = Place(panel, new Canvas { ClipToBounds = true, Background = Paper }, new Rect(12, 32, 536, 204));
        SyncDismissHotKeys();
        switch (group)
        {
            case "home": Home(); break;
            case "focus": FocusPane(); break;
            case "reminders": ReminderPane(); break;
            case "tasks": AgendaPane(page == "agenda"); break;
            case "music": MusicPane(); break;
            case "settings": Settings(); break;
            default: throw new ArgumentOutOfRangeException(nameof(page));
        }
        if (!testing) Visibility = Visibility.Visible;
    }

    Border? celebrationBanner;
    void Home()
    {
        var room = Place(body, new Grid { Background = Brushes.Transparent }, new Rect(-12, 0, 560, 204));
        // Both rasters share an exact pixel grid. Filtering the transparent
        // difference layer separately leaves an outline of the seated frog.
        RenderOptions.SetBitmapScalingMode(room, BitmapScalingMode.NearestNeighbor);
        celebrationBanner = null;
        skyKey = WeatherImage();
        room.Children.Add(backdrop = Picture(skyKey));
        room.Children.Add(weatherLayer = new Image { Stretch = Stretch.Fill, IsHitTestVisible = false });
        overlay.Stretch = Stretch.Fill;
        overlay.Source = confirm ? Load(Skin.TrimEnd('-') + "ok" + animation) : alert != null ? Load(Theme + "look") :
            asleep ? Load(Theme + "sleep0") : playing != null ? Load(Theme + (playing == true ? "beat0" : "paused")) : null;
        room.Children.Add(overlay);
        AttachWalker(room);
        if (Away && !busy && alert == null) motionClock.Restart();
        if (alert != null) AlertPane();
        else if (busy && animation == "jump")
        {
            var badge = Control(celebrationLabel, () => { Done(); Open("focus"); }, true, size: 10.5);
            var chip = celebrationBanner = (Border)badge.Content;
            chip.CornerRadius = new CornerRadius(11);
            chip.Background = ColorOf(0xF8D56B);
            chip.BorderBrush = ColorOf(0xBA9051);
            chip.Measure(new Size(360, 22));
            double w = Math.Clamp(chip.DesiredSize.Width + 16, 76, 366);
            Place(body, badge, new Rect(277 - w / 2, 13, w, 22));
        }
        else if (!busy && !confirm) WindowHint();
        room.MouseMove += (_, e) => room.Cursor = Target(e.GetPosition(room)) != "" ? Cursors.Hand : Cursors.Arrow;
        room.MouseLeftButtonDown += (_, e) => RoomClick(e.GetPosition(room));
    }
    string Target(Point point)
    {
        if (confirm) return Box(animation == "move" ? "room.okMove" : "room.ok").Contains(point) ? "ok" : "";
        if (busy || alert != null || !CanAsk) return "";
        if (Box("room.window").Contains(point)) return "window";
        if (Box("room.bed").Contains(point)) return "bed";
        if (asleep) return "";
        if (FrogAt(point)) return "frog";
        if (Away && Box("room.seat").Contains(point)) return "seat";
        foreach (string id in new[] { "move", "water", "desk" }) if (Box("room." + id).Contains(point)) return id;
        return "";
    }
    void RoomClick(Point p)
    {
        string target = Target(p);
        if (target == "ok") { Done(); return; }
        if (busy || confirm || alert != null) return;
        if (ClickWalker(p)) return;
        switch (target)
        {
            case "window":
                if (prefs.City == null) Open("weather");
                else { forecastVisible = !forecastVisible; Open("home"); }
                break;
            case "bed":
                woke = asleep && QuietHours;
                manualNap = !asleep;
                Play(asleep ? "disturbed" : "bed");
                break;
            case "move": case "water": Play(target); break;
            case "desk": Open("focus"); break;
        }
    }
}
