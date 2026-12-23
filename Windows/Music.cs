using System;
using System.Linq;
using System.IO;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media.Imaging;
using Windows.Media;
using Windows.Media.Control;
using Session = Windows.Media.Control.GlobalSystemMediaTransportControlsSession;

partial class Room
{
    GlobalSystemMediaTransportControlsSessionManager? sessions;
    DateTime musicAt;
    string? player;
    bool readingSong;
    string? track;
    BitmapImage? art;
    Timeline? seek;
    bool? playing;
    void MusicPane()
    {
        MusicMessage("");
        if (!testing) _ = Music();
    }
    void MusicState(bool? state)
    {
        if (playing == state) return;
        playing = state;
        UpdateHead();
        if (page == "home" && !busy && !confirm && !Away && alert == null && question < 0) Open("home");
    }
    async Task Music()
    {
        if (readingSong || seek?.IsMouseCaptureWithin == true) return;
        readingSong = true;
        musicAt = Now.AddSeconds(3);
        try
        {
            sessions ??= await GlobalSystemMediaTransportControlsSessionManager.RequestAsync();
            var options = sessions.GetSessions();
            var s = options.FirstOrDefault(x => x.SourceAppUserModelId == player) ?? sessions.GetCurrentSession();
            if (s == null) { MusicState(null); MusicMessage(""); return; }
            var song = await s.TryGetMediaPropertiesAsync();
            var info = s.GetPlaybackInfo();
            MusicState(info.PlaybackStatus switch
            {
                GlobalSystemMediaTransportControlsSessionPlaybackStatus.Playing => true,
                GlobalSystemMediaTransportControlsSessionPlaybackStatus.Paused => false,
                _ => (bool?)null
            });
            if (page != "music") return;
            var controls = info.Controls;
            var timeline = s.GetTimelineProperties();
            var id = s.SourceAppUserModelId + song.Artist + "\n" + song.Title;
            if (track != id)
            {
                track = id;
                art = null;
                if (song.Thumbnail != null) try
                    {
                        using var data = await song.Thumbnail.OpenReadAsync();
                        if (data.Size < 10000000)
                        {
                            using var stream = data.AsStreamForRead();
                            var cover = new BitmapImage();
                            cover.BeginInit(); cover.CacheOption = BitmapCacheOption.OnLoad;
                            cover.DecodePixelWidth = 96; cover.StreamSource = stream; cover.EndInit();
                            cover.Freeze(); art = cover;
                        }
                    }
                    catch { art = null; }
            }
            if (page != "music" || seek?.IsMouseCaptureWithin == true) return;
            body.Children.Clear();
            seek = null;
            Place(body, new Image { Source = art ?? Load("head") }, new Rect(24, 10, 77, 77));
            string source = s.SourceAppUserModelId.Split('!')[0].Split('_')[0];
            var playerButton = Pill(body, new Rect(121, 11, 154, 20), source, () =>
            {
                var ids = options.Select(x => x.SourceAppUserModelId).ToList();
                player = ids[(ids.IndexOf(s.SourceAppUserModelId) + 1) % ids.Count]; musicAt = default;
            }, true, 10);
            playerButton.ToolTip = s.SourceAppUserModelId;
            Caption(body, new Rect(121, 32, 390, 32), song.Title, 20, true).ToolTip = song.Title;
            Caption(body, new Rect(121, 65, 390, 22), string.Join(" · ", new[] { song.Artist, song.AlbumTitle }.Where(v => !string.IsNullOrEmpty(v))), 13, false, Subtle);
            async Task Send(Func<Task<bool>> send)
            {
                try { if (!await send()) throw new InvalidOperationException(); musicAt = default; }
                catch { MusicMessage(T("播放器未响应", "Player unavailable")); }
            }
            if (timeline.EndTime > timeline.StartTime)
            {
                var pos = timeline.Position;
                if (info.PlaybackStatus == GlobalSystemMediaTransportControlsSessionPlaybackStatus.Playing)
                    pos += DateTimeOffset.UtcNow - timeline.LastUpdatedTime;
                var bar = Place(body, new Timeline(this, timeline.StartTime.TotalSeconds, timeline.EndTime.TotalSeconds,
                    pos.TotalSeconds, controls.IsPlaybackPositionEnabled), new Rect(24, 95, 488, 24));
                seek = bar;
                bar.Commit = async value => await Send(async () => await s.TryChangePlaybackPositionAsync(TimeSpan.FromSeconds(value).Ticks));
            }
            AddBars();
            int[] order = { 1, 2, 3, 0, 4 };
            int index = 0;
            void Control(string text, bool enabled, Func<Task<bool>> action)
            {
                int id = order[index++];
                double w = id == 2 ? 40 : 35;
                var b = Pill(body, new Rect(268 + (id - 2) * 49 - w / 2, 147 - w / 2, w, w), text, async () => await Send(action), id == 2, id == 2 ? 16 : 11);
                b.IsEnabled = enabled;
                if (!enabled) b.Opacity = .4;
            }
            Control("◀◀", controls.IsPreviousEnabled, async () => await s.TrySkipPreviousAsync());
            Control(info.PlaybackStatus == GlobalSystemMediaTransportControlsSessionPlaybackStatus.Playing ? "Ⅱ" : "▶",
                controls.IsPlayPauseToggleEnabled, async () => await s.TryTogglePlayPauseAsync());
            Control("▶▶", controls.IsNextEnabled, async () => await s.TrySkipNextAsync());
            Control(info.IsShuffleActive == true ? "✓ ⤨" : "⤨", controls.IsShuffleEnabled,
                async () => await s.TryChangeShuffleActiveAsync(info.IsShuffleActive != true));
            var repeat = info.AutoRepeatMode ?? MediaPlaybackAutoRepeatMode.None;
            var next = repeat switch
            {
                MediaPlaybackAutoRepeatMode.None => MediaPlaybackAutoRepeatMode.List,
                MediaPlaybackAutoRepeatMode.List => MediaPlaybackAutoRepeatMode.Track,
                _ => MediaPlaybackAutoRepeatMode.None
            };
            Control(repeat == MediaPlaybackAutoRepeatMode.Track ? T("单曲", "One") : repeat == MediaPlaybackAutoRepeatMode.List ? T("列表", "All") : "↻",
                controls.IsRepeatEnabled, async () => await s.TryChangeAutoRepeatModeAsync(next));
        }
        catch { MusicMessage(T("暂时无法读取系统媒体会话", "System media session unavailable")); }
        finally { readingSong = false; }
    }
    void MusicMessage(string message)
    {
        if (page != "music") return;
        seek = null;
        body.Children.Clear();
        Layer(body, "music-empty", new Rect(0, 0, 536, 204));
        Pill(body, new Rect(121, 113, 96, 26), T("重新检测", "Retry"), () => { sessions = null; musicAt = default; }, true);
        if (message.Length > 0) Caption(body, new Rect(121, 142, 389, 23), message, 11, false, Subtle);
    }

    sealed class Timeline : FrameworkElement
    {
        readonly Room room;
        readonly double low, high;
        readonly bool supported;
        readonly DateTime sample;
        double value;
        internal Action<double>? Commit;
        internal Timeline(Room owner, double minimum, double maximum, double initial, bool canSeek)
        {
            room = owner;
            low = minimum; high = maximum; supported = canSeek; sample = Now;
            value = Math.Clamp(initial, low, high);
            if (!supported) return;
            Cursor = System.Windows.Input.Cursors.Hand;
            void Move(Point p)
            {
                value = low + (high - low) * Math.Clamp((p.X - 44) / 400, 0, 1);
                InvalidateVisual();
            }
            MouseLeftButtonDown += (_, e) => { CaptureMouse(); Move(e.GetPosition(this)); };
            MouseMove += (_, e) => { if (IsMouseCaptured) Move(e.GetPosition(this)); };
            MouseLeftButtonUp += (_, e) =>
            {
                if (!IsMouseCaptured) return;
                Move(e.GetPosition(this)); ReleaseMouseCapture(); Commit?.Invoke(value);
            };
        }
        protected override void OnRender(System.Windows.Media.DrawingContext dc)
        {
            double t = (Now - sample).TotalSeconds;
            double current = Math.Clamp(value + (room.playing == true && !IsMouseCaptured ? t : 0), low, high);
            double tip = 44 + 400 * (current - low) / (high - low);
            dc.DrawRectangle(System.Windows.Media.Brushes.Transparent, null, new Rect(0, 0, 488, 24));
            void Time(double seconds, double x, string prefix)
            {
                string label = prefix + $"{(int)seconds / 60}:{(int)seconds % 60:00}";
                var text = new System.Windows.Media.FormattedText(label, System.Globalization.CultureInfo.CurrentCulture,
                    FlowDirection.LeftToRight, new System.Windows.Media.Typeface(room.FontFamily, FontStyles.Normal, FontWeights.SemiBold, FontStretches.Normal),
                    11, room.Ink, System.Windows.Media.VisualTreeHelper.GetDpi(this).PixelsPerDip);
                dc.DrawText(text, new Point(x, 4));
            }
            Time(current - low, 0, "");
            Time(Math.Ceiling(high - current), 451, "−");
            dc.DrawLine(new System.Windows.Media.Pen(room.Subtle, 1.7) { DashStyle = System.Windows.Media.DashStyles.Dash }, new Point(tip, 12), new Point(444, 12));
            var wave = new System.Windows.Media.StreamGeometry();
            using (var path = wave.Open())
            {
                path.BeginFigure(new Point(44, 12), false, false);
                for (int i = 0; i < tip - 44; i++)
                {
                    double taper = Math.Min(1, Math.Min(i, tip - 44 - i) / 5);
                    path.LineTo(new Point(44 + i, 12 + (room.playing == true ? 4.5 : 0) * taper * Math.Sin(i * .28 - t * 2.8)), true, true);
                }
                path.LineTo(new Point(tip, 12), true, true);
            }
            dc.DrawGeometry(null, new System.Windows.Media.Pen(room.Ink, 2.9), wave);
            if (supported) dc.DrawRoundedRectangle(room.Gold, new System.Windows.Media.Pen(ColorOf(0x221F1A), 1.2), new Rect(tip - 3.5, 3, 7, 18), 2, 2);
        }
    }
    System.Windows.Shapes.Path? bars;
    void AddBars()
    {
        bars = Place(body, new System.Windows.Shapes.Path { Stroke = Ink, StrokeThickness = 2.2, Opacity = .6 }, new Rect(24, 171, 488, 26));
        UpdateTimeline();
    }
    void UpdateTimeline()
    {
        if (page != "music") return;
        seek?.InvalidateVisual();
        if (bars?.Parent != body) return;
        var shape = new System.Windows.Media.StreamGeometry();
        double t = Now.TimeOfDay.TotalSeconds;
        using (var path = shape.Open())
        {
            for (int i = 0; i <= 97; i++)
            {
                double f = i / 97.0;
                double h = 1.2 + (playing == true && SystemParameters.ClientAreaAnimation ? 11.6 : 0) * Math.Min(1, Math.Min(f, 1 - f) * 10) *
                    (.52 + .24 * Math.Sin(f * 37 + t * 4) + .20 * Math.Cos(f * 61 - t * 2.3));
                path.BeginFigure(new Point(f * 488, 13 - h), false, false);
                path.LineTo(new Point(f * 488, 13 + h), true, false);
            }
        }
        bars.Data = shape;
    }
}
