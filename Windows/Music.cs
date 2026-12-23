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
    bool? playing;
    void MusicPane()
    {
        MusicMessage(T("在播放器里开始播放，这里就会显示歌曲和控制键。","Start music in a player to see the track and controls here."));
        if (!testing) _=Music();
    }
    void MusicState(bool? state)
    {
        if (playing==state) return;
        playing=state;
        if (page=="home" && !busy && !confirm && !Away && alert==null && question<0) Open("home");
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
            if (s == null) { MusicState(null); MusicMessage(T("请先在播放器里播放一首歌", "Start playback in a compatible player")); return; }
            var song = await s.TryGetMediaPropertiesAsync();
            var info = s.GetPlaybackInfo();
            MusicState(info.PlaybackStatus switch {
                GlobalSystemMediaTransportControlsSessionPlaybackStatus.Playing=>true,
                GlobalSystemMediaTransportControlsSessionPlaybackStatus.Paused=>false,
                _=>(bool?)null
            });
            if (page!="music") return;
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
            seek=null;
            Place(body,new Image { Source=art ?? Load("head") },new Rect(24,10,77,77));
            string source=s.SourceAppUserModelId.Split('!')[0].Split('_')[0];
            var playerButton=Pill(body,new Rect(121,11,154,20),source,()=>{
                var ids = options.Select(x => x.SourceAppUserModelId).ToList();
                player = ids[(ids.IndexOf(s.SourceAppUserModelId) + 1) % ids.Count]; musicAt = default;
            },true,10);
            playerButton.ToolTip=s.SourceAppUserModelId;
            Caption(body,new Rect(121,32,390,32),song.Title,20,true).ToolTip=song.Title;
            Caption(body,new Rect(121,65,390,22),string.Join(" · ",new[]{song.Artist,song.AlbumTitle}.Where(v=>!string.IsNullOrEmpty(v))),13,false,Subtle);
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
                Caption(body,new Rect(24,95,44,24),TimeSpan.FromSeconds(bar.Value).ToString(@"mm\:ss"),10);
                Place(body,bar,new Rect(68,95,400,24));
                Caption(body,new Rect(475,95,44,24),timeline.EndTime.ToString(@"mm\:ss"),10);
            }
            int[] order={1,2,3,0,4};
            int index=0;
            void Control(string text, bool enabled, Func<Task<bool>> action)
            {
                int id=order[index++];
                double w=id==2 ? 40 : 35;
                var b=Pill(body,new Rect(268+(id-2)*49-w/2,147-w/2,w,w),text,async()=>await Send(action),id==2,id==2 ? 16 : 11);
                b.IsEnabled=enabled;
                if(!enabled) b.Opacity=.4;
            }
            Control("◀◀", controls.IsPreviousEnabled, async () => await s.TrySkipPreviousAsync());
            Control(info.PlaybackStatus == GlobalSystemMediaTransportControlsSessionPlaybackStatus.Playing ? "Ⅱ" : "▶",
                controls.IsPlayPauseToggleEnabled, async () => await s.TryTogglePlayPauseAsync());
            Control("▶▶", controls.IsNextEnabled, async () => await s.TrySkipNextAsync());
            Control(info.IsShuffleActive==true ? "✓ ⤨" : "⤨", controls.IsShuffleEnabled,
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
        if (page!="music") return;
        seek=null;
        body.Children.Clear();
        Place(body,Picture("head"),new Rect(24,55,77,77));
        Caption(body,new Rect(121,51,390,30),T("放首歌吧","Play something"),20,true);
        Caption(body,new Rect(121,85,390,21),message,11.5,false,Subtle);
        Pill(body,new Rect(121,113,96,26),T("重新检测","Retry"),()=>{sessions=null;musicAt=default;},true);
        for(int i=0;i<65;i++) {
            double h=4+Math.Abs(Math.Sin(i*.4)*Math.Cos(i*.16))*15;
            Place(body,new Border { Background=i%3==0 ? Gold : Line },new Rect(26+i*7.5,177-h,4,h));
        }
    }
}
