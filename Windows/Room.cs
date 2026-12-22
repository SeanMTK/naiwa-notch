using System;
using System.IO;
using System.Collections.Generic;
using System.Diagnostics;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using Forms = System.Windows.Forms;

class Preferences
{
    public bool English { get; set; }
    public bool Dark { get; set; }
    public bool Auto { get; set; } = true;
    public int Water { get; set; }
    public int Move { get; set; }
    public int Focus { get; set; } = 25;
    public List<string> Tasks { get; set; } = new();
}

partial class Room : Window
{
    static readonly string folder = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Naifrog");
    static readonly string file = Path.Combine(folder, "settings.json");
    readonly Preferences prefs;
    readonly Forms.NotifyIcon tray = new();
    readonly DispatcherTimer timer = new();
    readonly StackPanel stack = new();
    readonly Image overlay = new();
    readonly TextBlock clock = new() { VerticalAlignment = VerticalAlignment.Center };
    readonly Queue<string> pending = new();
    string page = "", animation = "";
    bool pinned, busy, confirm;
    DateTime end, water, move, leave, checkAt, start;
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
        if (Array.IndexOf(args, "--test") >= 0) {
            var test = new Room(true);
            test.Show();
            foreach (bool en in new[]{true,false}) foreach (bool dark in new[]{true,false}) {
                test.prefs.English = en;
                test.prefs.Dark = dark;
                foreach (string tab in new[]{"", "home", "tasks", "settings", "focus"}) {
                    test.Open(tab);
                    test.UpdateLayout();
                }
                foreach (string act in new[]{"water","move","jump"}) {
                    test.Play(act);
                    for (int i=0; i<Count(act); i++) test.Frame(i);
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
        prefs = new();
        if (!test && File.Exists(file)) {
            try { prefs = JsonSerializer.Deserialize<Preferences>(File.ReadAllText(file)) ?? new(); }
            catch (Exception) { MessageBox.Show("无法读取设置 / Could not read settings"); }
        }
        WindowStyle = WindowStyle.None;
        AllowsTransparency = Topmost = true;
        ShowInTaskbar = ShowActivated = false;
        Background = Brushes.Transparent;
        SizeToContent = SizeToContent.Height;
        FontFamily = new FontFamily("Segoe UI, Microsoft YaHei UI");
        FontSize = 13;
        Content = new Border { Child = stack, CornerRadius = new CornerRadius(0,0,14,14), Padding = new Thickness(0,0,0,5) };
        MouseEnter += (_,_) => { if (page == "") Open("home"); };
        MouseLeave += (_,_) => leave = Now.AddMilliseconds(520);
        Closed += (_,_) => { timer.Stop(); tray.Dispose(); };
        water = Now.AddMinutes(prefs.Water);
        move = Now.AddMinutes(prefs.Move);
        Open("");
        if (test) return;
        tray.Icon = System.Drawing.Icon.ExtractAssociatedIcon(Environment.ProcessPath!);
        tray.Text = "Naifrog";
        tray.Visible = true;
        tray.MouseClick += (_,e) => Dispatcher.InvokeAsync(() => {
            if (e.Button == Forms.MouseButtons.Left) { Open("home"); Activate(); }
        });
        MenuItems();
        checkAt = Now.AddSeconds(15);
        timer.Tick += (_,_) => Tick();
        timer.Interval = TimeSpan.FromMilliseconds(250);
        timer.Start();
    }

    void MenuItems()
    {
        tray.ContextMenuStrip?.Dispose();
        var menu = new Forms.ContextMenuStrip();
        menu.Items.Add(T("设置","Settings"), null, (_,_) => Open("settings"));
        menu.Items.Add(T("检查更新","Check for Updates"), null, async (_,_) => await Check(true));
        menu.Items.Add(T("退出","Quit"), null, (_,_) => Close());
        tray.ContextMenuStrip = menu;
    }

    void Save()
    {
        Directory.CreateDirectory(folder);
        File.WriteAllText(file + ".tmp", JsonSerializer.Serialize(prefs));
        File.Move(file + ".tmp", file, true);
    }

    StackPanel Row()
    {
        var row = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Center,
                                  Margin = new Thickness(0,4,0,4) };
        stack.Children.Add(row);
        return row;
    }

    static void ButtonOn(Panel row, string title, Action action)
    {
        var b = new Button { Content = title, Margin = new Thickness(3,0,3,0), BorderThickness = new Thickness(0),
            Padding = new Thickness(9,5,9,5), Background = Gold, Foreground = Brushes.SaddleBrown,
            Cursor = System.Windows.Input.Cursors.Hand };
        b.Click += (_,_) => action();
        row.Children.Add(b);
    }

    void Minutes(string label, int value, Action<int> apply, int min = 0)
    {
        var row = Row();
        row.Children.Add(new TextBlock { Text = label, Width = 190, Foreground = Ink, VerticalAlignment = VerticalAlignment.Center });
        var box = new TextBox { Text = value.ToString(), Width = 55, MaxLength = 3, Padding = new Thickness(4) };
        row.Children.Add(box);
        box.TextChanged += (_,_) => {
            bool ok = int.TryParse(box.Text, out int n) && n >= min && n <= 240;
            box.Background = ok ? Brushes.White : Brushes.MistyRose;
            if (ok) { apply(n); Save(); }
        };
        box.LostFocus += (_,_) => {
            if (box.Background == Brushes.MistyRose) box.Text = value.ToString();
        };
    }

    void Open(string tab)
    {
        if ((busy || confirm) && tab != "home") return;
        page = tab;
        leave = Now.AddSeconds(2);
        stack.Children.Clear();
        if (clock.Parent is Panel parent) parent.Children.Remove(clock);
        if (overlay.Parent is Panel old) old.Children.Remove(overlay);
        ((Border)Content).Background = prefs.Dark ? new SolidColorBrush(Color.FromRgb(35,30,26)) : Brushes.FloralWhite;
        Width = tab == "" ? 124 : 560;
        Left = SystemParameters.WorkArea.Left + (SystemParameters.WorkArea.Width - Width) / 2;
        Top = SystemParameters.WorkArea.Top;
        var nav = Row();
        nav.Children.Add(new Image { Source = Load("head"), Width = 37, Margin = new Thickness(6,0,7,0) });
        clock.Foreground = Ink;
        clock.Text = Clock();
        nav.Children.Add(clock);
        if (tab == "") return;
        if (confirm) ButtonOn(nav, animation == "water" ? T("喝过水了吗？ ✓","Had some water? ✓") : T("运动好了吗？ ✓","Moved a little? ✓"), Done);
        else if (busy) ButtonOn(nav, T("结束动作","Finish"), Done);
        else {
            ButtonOn(nav,T("小屋","Home"),()=>Open("home"));
            ButtonOn(nav,T("专注","Focus"),()=>Open("focus"));
            ButtonOn(nav,T("待办","Tasks"),()=>Open("tasks"));
            ButtonOn(nav,T("设置","Settings"),()=>Open("settings"));
            ButtonOn(nav,pinned ? T("取消固定","Unpin") : T("固定","Pin"),()=>{ pinned = !pinned; Open(tab); });
            ButtonOn(nav,"−",()=>Open(""));
        }
        if (tab == "home") {
            var room = new Grid { Width = 560, Height = 204 };
            room.Children.Add(new Image { Source = Load(Theme) });
            overlay.Source = confirm ? Load(Theme+"look") : null;
            room.Children.Add(overlay);
            room.MouseLeftButtonDown += (_,e) => {
                if (busy || confirm) return;
                double x = e.GetPosition(room).X;
                if (x < 174) overlay.Source = overlay.Source == null ? Load(Theme+"sleep") : null;
                else if (x < 288) Play("move");
                else if (x < 380) Play("water");
                else Open("focus");
            };
            stack.Children.Add(room);
        } else if (tab == "focus") {
            Minutes(T("专注时长（分钟）","Focus minutes"),prefs.Focus,n=>prefs.Focus=n,1);
            ButtonOn(Row(), end == default ? T("开始专注","Start focus") : T("停止计时","Stop timer"),()=>{
                end = end == default ? Now.AddMinutes(prefs.Focus) : default;
                Open("home");
            });
            ButtonOn(Row(),T("试播庆祝","Preview celebration"),()=>Play("jump"));
        } else if (tab == "tasks") {
            var input = new TextBox { Width = 385, MaxLength = 140, Padding = new Thickness(4) };
            var row = Row();
            row.Children.Add(input);
            void Add() {
                if (input.Text.Trim() == "") return;
                prefs.Tasks.Add(input.Text.Trim()); Save(); Open("tasks");
            }
            ButtonOn(row, T("添加","Add"), Add);
            input.KeyDown += (_,e) => { if (e.Key == System.Windows.Input.Key.Enter) Add(); };
            var list = new StackPanel();
            foreach (var task in prefs.Tasks) {
                var box = new CheckBox { Foreground = Ink, Content = new TextBlock { Text = task, TextWrapping = TextWrapping.Wrap, Width = 412 }, Margin = new Thickness(4) };
                box.Checked += (_,_)=> { prefs.Tasks.Remove(task); Save(); Open("tasks"); };
                list.Children.Add(box);
            }
            stack.Children.Add(new ScrollViewer { Content = list, Height = 150, Width = 474, VerticalScrollBarVisibility = ScrollBarVisibility.Auto });
        } else {
            var row = Row();
            ButtonOn(row,prefs.English ? "简体中文" : "English",()=>{ prefs.English = !prefs.English; Save(); MenuItems(); Open(tab); });
            ButtonOn(row,prefs.Dark ? T("原木小屋","Light room") : T("深色小屋","Dark room"),()=>{ prefs.Dark = !prefs.Dark; Save(); Open(tab); });
            ButtonOn(row,T("退出","Quit"),Close);
            Minutes(T("喝水间隔（分钟，0 关闭）","Water (min, 0 off)"),prefs.Water,n=>{ prefs.Water=n; water=Now.AddMinutes(n); });
            Minutes(T("运动间隔（分钟，0 关闭）","Move (min, 0 off)"),prefs.Move,n=>{ prefs.Move=n; move=Now.AddMinutes(n); });
            row = Row();
            var auto = new CheckBox { Content = T("自动检查更新","Auto-check updates"), Foreground=Ink, IsChecked=prefs.Auto, VerticalAlignment=VerticalAlignment.Center };
            auto.Click += (_,_)=>{ prefs.Auto=auto.IsChecked==true; Save(); };
            row.Children.Add(auto);
            ButtonOn(row,T("检查更新","Check updates")+" · "+current,async ()=>await Check(true));
            ButtonOn(row,T("历史版本","History"),()=>Process.Start(new ProcessStartInfo(Releases){ UseShellExecute=true }));
        }
    }

    string Clock() => end == default ? "Naifrog" : TimeSpan.FromSeconds(Math.Max(0,Math.Ceiling((end-Now).TotalSeconds))).ToString(@"hh\:mm\:ss");
    static int Count(string a) => a == "move" ? 168 : a == "water" ? 120 : 63;
    void Play(string action)
    {
        animation = action;
        busy = true;
        Open("home");
        start = Now;
        timer.Interval = TimeSpan.FromSeconds(1.0/12);
    }

    void Frame(int i)
    {
        var key = animation + i;
        if (prefs.English && animation=="move" && File.Exists(Asset(Theme+"en"+key))) key="en"+key;
        overlay.Source = Load(Theme+key);
    }

    void Done()
    {
        if (animation=="water") water=Now.AddMinutes(prefs.Water);
        if (animation=="move") move=Now.AddMinutes(prefs.Move);
        confirm = busy = false;
        timer.Interval = TimeSpan.FromMilliseconds(250);
        Open("home");
    }

    void Tick()
    {
        clock.Text = Clock();
        if (end != default && Now >= end) { end = default; pending.Enqueue("jump"); }
        if (prefs.Water>0 && Now>=water) { water=DateTime.MaxValue; pending.Enqueue("water"); }
        if (prefs.Move>0 && Now>=move) { move=DateTime.MaxValue; pending.Enqueue("move"); }
        if (busy) {
            int i=(int)Math.Max(0,(Now-start).TotalSeconds*12);
            if (i < Count(animation)) Frame(i);
            else if (animation=="jump") Done();
            else { busy=false; confirm=true; timer.Interval=TimeSpan.FromMilliseconds(250); Open("home"); }
            return;
        }
        if (confirm || page is "tasks" or "settings" or "focus") return;
        if (pending.Count>0) { Play(pending.Dequeue()); return; }
        if (!pinned && page=="home" && !IsMouseOver && Now>leave) Open("");
        if (prefs.Auto && Now>=checkAt && end == default) { checkAt=Now.AddDays(1); _=Check(false); }
    }
}
