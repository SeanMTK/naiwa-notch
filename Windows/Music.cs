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
    Slider? seek;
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
            if (s == null) { MusicMessage(T("请先在播放器里播放一首歌", "Start playback in a compatible player")); return; }
            var song = await s.TryGetMediaPropertiesAsync();
            var info = s.GetPlaybackInfo();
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
            ClearMusic();
            var row = Row();
            row.Children.Add(new Image { Width = 62, Height = 62, Source = art ?? Load("head"), Margin = new Thickness(6) });
            var title = LabelOf(song.Title + "\n" + song.Artist + "\n" + s.SourceAppUserModelId);
            title.Width = 352; title.TextTrimming = TextTrimming.CharacterEllipsis;
            row.Children.Add(title);
            if (options.Count > 1) ButtonOn(row, "⇄", () =>
            {
                var ids = options.Select(x => x.SourceAppUserModelId).ToList();
                player = ids[(ids.IndexOf(s.SourceAppUserModelId) + 1) % ids.Count]; musicAt = default;
            });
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
                seek = new Slider
                {
                    Width = 380,
                    Minimum = timeline.StartTime.TotalSeconds,
                    Maximum = timeline.EndTime.TotalSeconds,
                    Value = pos.TotalSeconds,
                    IsEnabled = controls.IsPlaybackPositionEnabled,
                    IsMoveToPointEnabled = true
                };
                var bar = seek;
                bar.PreviewMouseLeftButtonUp += async (_, _) => await Send(async () => await s.TryChangePlaybackPositionAsync(TimeSpan.FromSeconds(bar.Value).Ticks));
                row = Row();
                row.Children.Add(LabelOf(TimeSpan.FromSeconds(bar.Value).ToString(@"mm\:ss")));
                row.Children.Add(bar);
                row.Children.Add(LabelOf(timeline.EndTime.ToString(@"mm\:ss")));
            }
            var buttons = Row();
            void Control(string text, bool enabled, Func<Task<bool>> action)
            {
                ButtonOn(buttons, text, async () => await Send(action));
                buttons.Children[buttons.Children.Count - 1].IsEnabled = enabled;
            }
            Control("◀◀", controls.IsPreviousEnabled, async () => await s.TrySkipPreviousAsync());
            Control(info.PlaybackStatus == GlobalSystemMediaTransportControlsSessionPlaybackStatus.Playing ? "Ⅱ" : "▶",
                controls.IsPlayPauseToggleEnabled, async () => await s.TryTogglePlayPauseAsync());
            Control("▶▶", controls.IsNextEnabled, async () => await s.TrySkipNextAsync());
            Control((info.IsShuffleActive == true ? "✓ " : "") + T("随机", "Shuffle"), controls.IsShuffleEnabled,
                async () => await s.TryChangeShuffleActiveAsync(info.IsShuffleActive != true));
            var repeat = info.AutoRepeatMode ?? MediaPlaybackAutoRepeatMode.None;
            var next = repeat switch
            {
                MediaPlaybackAutoRepeatMode.None => MediaPlaybackAutoRepeatMode.List,
                MediaPlaybackAutoRepeatMode.List => MediaPlaybackAutoRepeatMode.Track,
                _ => MediaPlaybackAutoRepeatMode.None
            };
            Control(repeat == MediaPlaybackAutoRepeatMode.Track ? T("单曲", "One") : repeat == MediaPlaybackAutoRepeatMode.List ? T("列表", "All") : T("不循环", "Repeat off"),
                controls.IsRepeatEnabled, async () => await s.TryChangeAutoRepeatModeAsync(next));
        }
        catch { MusicMessage(T("暂时无法读取系统媒体会话", "System media session unavailable")); }
        finally { readingSong = false; }
    }
    void ClearMusic()
    {
        seek = null;
        while (stack.Children.Count > 1) stack.Children.RemoveAt(1);
    }
    void MusicMessage(string message)
    {
        if (page != "music") return;
        ClearMusic();
        Row().Children.Add(LabelOf(message));
        ButtonOn(Row(), T("重新检测", "Retry"), () => { sessions = null; musicAt = default; });
    }
}
